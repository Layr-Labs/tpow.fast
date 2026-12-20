#pragma once
// The two products share a row only after every column is ready.
// Each launch has fresh counters. No scheduling order between the
// three grids is assumed. The host can replay a bundle independently.
struct FlowArgs {
    const int8_t* source;
    int8_t* result;
    int8_t* ring;
    const int8_t* weights[2];
    const uint32_t* bias[2];
    const uint2* projection;
    uint32_t* partial;
    unsigned* posted;
    unsigned* consumed;
    unsigned* retry;
};

__device__ __forceinline__ void flow_signal(unsigned* p) {
    asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                 :: "l"(p) : "memory");
}
__device__ __forceinline__ unsigned flow_read(const unsigned* p) {
    unsigned count;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                 : "=r"(count) : "l"(p) : "memory");
    return count;
}
__device__ __forceinline__ bool flow_await(const unsigned* p, unsigned target, unsigned* retry) {
    // CUDA can serialize the grids even after the launch completion
    // event. Stop on a missed handoff and use private drain storage.
    unsigned healthy;
    asm volatile("{ .reg .pred ready, cycle; .reg .b32 n, v;\n"
                 " mov.u32 n, 65536;\n"
                 " retry: ld.acquire.gpu.global.u32 v, [%1];\n"
                 " setp.eq.u32 ready, v, %2;\n"
                 " @ready bra finish;\n"
                 " sub.u32 n, n, 1;\n"
                 " and.b32 v, n, 31;\n"
                 " setp.ne.u32 cycle, v, 0;\n"
                 " @cycle bra retry;\n"
                 " ld.acquire.gpu.global.u32 v, [%3];\n"
                 " setp.ne.u32 cycle, v, 0;\n"
                 " @cycle bra finish;\n"
                 " setp.ne.u32 cycle, n, 0;\n"
                 " @cycle bra retry;\n"
                 " atom.release.gpu.global.exch.b32 v, [%3], 1;\n"
                 " finish: selp.u32 %0, 1, 0, ready; }"
                 : "=r"(healthy) : "l"(p), "r"(target), "l"(retry) : "memory");
    return healthy != 0u;
}
__device__ __forceinline__ unsigned flow_state(unsigned address) {
    unsigned value;
    asm volatile("ld.relaxed.cta.shared.u32 %0, [%1];"
                 : "=r"(value) : "r"(address) : "memory");
    return value;
}
__device__ __forceinline__ void flow_fail(unsigned address) {
    asm volatile("st.release.cta.shared.u32 [%0], %1;"
                 :: "r"(address), "n"(flow::writer_skip) : "memory");
}

// Two CTAs publish one half each of a 192-row region after
// joining their two computing groups, as in 71de2f3a. Each of the
// sixteen L1 readers returns its own credit on the final stage.
constexpr unsigned live_steps = flow::signals / 4u;
static_assert(live_steps == 2112 && live_steps * 4u == flow::signals);
struct InputGate {
    unsigned* produced;
    unsigned* consumed;
    unsigned* retry;
    __device__ __forceinline__ bool acquire(unsigned earlier) const {
        return flow_await(consumed + earlier, 16u, retry);
    }
    __device__ __forceinline__ void publish(unsigned row) const {
        flow_signal(produced + row);
    }
};
__device__ __forceinline__ InputGate gate_for(const FlowArgs& args) {
    return {args.consumed + flow::signals, args.consumed + 2u * flow::signals, args.retry};
}

template<int M, int N, bool Writer, bool HEAD, bool Live = false>
__device__ __forceinline__ void run_flow(flow::Job work, const FlowArgs& args) {
    static_assert(!Writer || !HEAD);
    static_assert(M == 4 || (M == 1 && N == 2));
    constexpr bool Full = true, fixed = (M == 4);
    const flow::Job job{M == 4 ? (work.code & ~2u) : work.code};
    static_assert(!Live || !HEAD);
    const unsigned steps = Live ? live_steps : job.length();
    const int8_t* w = args.weights[Writer ? 0 : 1];
    const uint32_t* bias = args.bias[Writer ? 0 : 1];
    const uint2* w5p = args.projection;
    auto* part = args.partial;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    const unsigned state = base + kHeadBarOffset + 8u;
    constexpr bool held = !HEAD && (M == 4);
    constexpr unsigned word_offset = kHeadBarOffset + 16u;
    static_assert(word_offset % 16 == 0 && word_offset + 16u == kSmem);
    const unsigned start_word = base + word_offset;
    const unsigned rank = blockIdx.x % (M * N);
    if (tid == 0) {
        if constexpr (held)
            asm volatile("st.shared.v4.u32 [%0], {%1,%1,%1,%1};"
                         :: "r"(start_word), "r"(kOffset) : "memory");
        asm volatile("st.shared.u32 [%0], 0;" :: "r"(state) : "memory");
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const unsigned consumers = fixed ? flow::returns(rank, N) : M + N - 1;
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;

    // Hoist L2 TMA cache-policy handles & CTA-constant multicast offsets outside the persistent iter loop.
    uint64_t pol_ef = 0, pol_el = 0;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;"  : "=l"(pol_el));
    const unsigned r_c = blockIdx.x % M, c_c = (blockIdx.x / M) % N;
    constexpr unsigned kRowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
    constexpr unsigned kPerPanel = N / 2; // N=8 -> 4 (6 KiB), N=4 -> 2 (12 KiB), N=2 -> 1 (24 KiB): 1 TMA X op/rank!
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;
    const unsigned x_half_c = c_c / kPerPanel;
    const unsigned x_off_c = (c_c % kPerPanel) * kXSliceBytes;
    const unsigned x_dst_off_c = x_half_c * kXStep + x_off_c;
    const size_t   x_src_off_c = size_t(x_half_c) * kActStride + x_off_c;
    const uint16_t x_mcast_c = uint16_t(kRowMask << r_c);
    const uint16_t w_mcast_c = uint16_t(15u << (4 * c_c));


    const bool sends = flow::publishes(rank);
    const unsigned half = flow::half_w(rank);
    const unsigned sw = kXBytes + half * kWStep;
    const int8_t* panel_w = w + job.fixed_col() * (2u * kWBytes) + half * kWBytes;

    // Only the elected issuer reads or writes this local value.
    // Failed input reads go to a separate, initialized region.
    unsigned input_skip = 0u;
    auto await_input = [&](unsigned i) {
        if constexpr (Writer && Live) {
            if (!flow_await(gate_for(args).produced + job.index(i), 2u, args.retry))
                input_skip = 32u;
            asm volatile("fence.proxy.async.global;" ::: "memory");
        }
        if constexpr (!Writer) {
            if (job.starts(i)) {
                if (!flow_await(args.posted + job.index(i), job.publications(), args.retry))
                    asm volatile("st.relaxed.cta.shared.u32 [%0], %1;" :: "r"(state), "n"(flow::reader_skip) : "memory");
                // The preceding activation stores used the generic
                // proxy. The next reads use the async proxy.
                asm volatile("fence.proxy.async.global;" ::: "memory");
            }
        }
    };
    auto publish = [&](unsigned i, unsigned) {
        if constexpr (Writer) {
            if (job.ends(i)) {
                // All 384 threads have finished their previous stores.
                // Only warp zero needs to wait for the other arrivals.
                if (tid < 32u)
                    asm volatile("barrier.sync 5, 384;" ::: "memory");
                else
                    asm volatile("barrier.arrive 5, 384;" ::: "memory");
                if (tid == 0u && flow_state(state) == 0u)
                    flow_signal(args.posted + job.index(i));
            }
        }
    };
    auto issue_flow = [&](unsigned it, unsigned t) {
        const unsigned in = Writer ? (Live ? job.buffer_row(it) + input_skip : job.page_row(it))
                                   : (job.buffer_row(it) + flow_state(state));
        const auto tile = job.tile(it, in);
        const int8_t* x = Writer ? args.source + (Live ? 0u : job.high(it)) : args.ring;
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned expected = tx.bytes + (fixed && !tx.w ? 2u * flow::payload(false) : 0u);
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(expected) : "memory");
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                            "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if (tx.x) {
            uint64_t activation = pol_ef;
            if constexpr (TPOW_X_HINT) {
                if (!tile.x_evict_first)
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
            }
            const int8_t* input = x + size_t(act_offset_tile(tx.panel, tile.row));
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(dst + x_dst_off_c),
                            "l"(input + x_src_off_c), "r"(bar),
                            "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
        }
        if constexpr (M == 1) {
            if (tx.w) {
                const int8_t* src = w + (tx.panel * 4096u + col * 2u) * 128u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1], 65536, [%2], %3;"
                             :: "r"(dst + kXBytes), "l"(src), "r"(bar), "l"(pol_el) : "memory");
            }
        } else {
            if (sends) {
                const unsigned offset_w = sw;
                const int8_t* src = panel_w + tx.panel * (4096u * 128u);
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + offset_w), "l"(src), "r"(bar),
                                "h"(w_mcast_c), "l"(pol_el), "r"(flow::payload(tx.w)) : "memory");
            }
        }
    };
    auto credit = [&](unsigned slot) {
        if constexpr (!fixed) {
            release_stage<M, N, Full>(release, slot);
        } else {
            const bool notify = tid < M * N && flow::notify(rank, tid);
            const unsigned gate = 6u + slot, addr = release + slot * 8u;
            const bool lead = tid < 32u;
            const bool other = (tid & 127u) < 32u && tid >= 128u;
            asm volatile("{ .reg .pred a, b, x;\n"
                         " setp.ne.u32 a, %2, 0;\n"
                         " setp.ne.u32 b, %3, 0;\n"
                         " setp.ne.u32 x, %4, 0;\n"
                         " @a barrier.arrive %0, 96;\n"
                         " @b barrier.sync %0, 96;\n"
                         " @x mbarrier.arrive.shared::cluster.b64 _, [%1]; }"
                         :: "r"(gate), "r"(addr), "r"(unsigned(other)), "r"(unsigned(lead)),
                            "r"(unsigned(notify)) : "memory");
        }
    };
    if (tid < 32u && elected) {
        await_input(0u);
        issue_flow(0u, 0u);
    }

    // Give each lane one of the four identical starting words.
    // The aligned vector is read once after the cluster rendezvous.
    uint32_t initial = kOffset;
    if constexpr (held) {
        const unsigned address = start_word + (tid & 3u) * sizeof(uint32_t);
        asm volatile("ld.volatile.shared.u32 %0, [%1];"
                     : "=r"(initial) : "r"(address) : "memory");
    }
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = job.tile(iter, job.page_row(iter));
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (!HEAD || TPOW_HEAD_WGMMA) ? next[i] : kOffset;
        const auto* tile_bias = cached + tile.bank * 256;
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            const bool split = !Full || (HEAD && ((t & 3u) == 3u || (t & 3u) == 0u));
            if (tid < 32u && elected) {
                if (t < 15u) issue_flow(iter, t + 1u);
            }
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // The final activation has arrived in this block.
            // One thread can now return the input while group zero
            // handles the first request for the next visit.
            if constexpr (!Writer) {
                if (t == 15u && tid == 128u && job.ends(iter))
                    flow_signal(args.consumed + job.index(iter));
            } else if constexpr (Live) {
                if (t == 15u && tid == 128u)
                    flow_signal(gate_for(args).consumed + job.index(iter));
            }
            if (t == 15u && tid < 32u && elected && iter + 1u < steps)
                issue_flow(iter + 1u, 0u);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned xs = (s * kStageBytes + (i ^ int(reversed)) * kXStep) / 16;
                unsigned ws = (s * kStageBytes + (i ^ int(reversed)) * kWStep) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                        mma(xhigh | uint64_t(ax + xs + (j / 2) * 256 + (j % 2) * 2),
                            high  | uint64_t(bw + ws + wire::mma_step<TPOW_W_SWIZZLE>(j)),
                            c, true, std::make_index_sequence<128>{});
                }
                if (split || i == 1) cute::warpgroup_commit_batch();
            }
            // Complete the input handoff before any group starts
            // storing. On timeout, the next ready arrival also
            // publishes the switch to a disjoint drain buffer.
            if constexpr (Writer) {
                if (t == 1u && iter != 0u) publish(iter - 1u, wg);
                // The polling warp contributes to the release of
                // this slot before group zero can refill it. The
                // following ready phase covers every output warp.
                constexpr bool handoff = fixed;
                if (t == 13u && (handoff ? (tid == 128u) : (tid < 32u && elected)) && job.starts(iter) && iter >= job.distance()) {
                    if (!flow_await(args.consumed + job.index(iter - job.distance()),
                                    job.returns(), args.retry)) flow_fail(state);
                }
                if constexpr (Live) {
                    if (t == 14u && tid < 32u && elected && iter + 1u < steps)
                        await_input(iter + 1u);
                }
            } else {
                if (t == 14u && tid < 32u && elected && iter + 1u < steps)
                    await_input(iter + 1u);
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1)) continue;
                if (split) cute::warpgroup_wait<2>();
                else cute::warpgroup_wait<1>();
                credit(0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                if (tid == 256) {
                    const unsigned hbar = base + kHeadBarOffset;
                    const unsigned dst = base + kStageBytes + kXStep + 2 * 8192;
                    const auto* src = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;"
                                 :: "r"(hbar) : "memory");
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                 "[%0], [%1], 8192, [%2];"
                                 :: "r"(dst), "l"(src), "r"(hbar) : "memory");
                }
            }
#endif
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // The final ordinary step has no successor to wake.
            if constexpr (fixed && !HEAD) {
                if (iter + 1u < steps || t != 15) credit(s);
            } else if (!HEAD || TPOW_HEAD_RED || t != 15) {
                credit(s);
            }
        }
        if constexpr (HEAD) {
            static_assert(TPOW_HEAD_WGMMA && !TPOW_HEAD_RED);
            head_epilogue_wg_opt<true>(c, flow::global_row(job, iter), tile_bias, part, base + kStageBytes,
                                       base + kHeadBarOffset, iter & 1, wg, next, elected,
                                       credit, iter + 1u < steps);
        } else {
            (void)row;
            if constexpr (Writer) {
                unsigned out = job.buffer_row(iter) + flow_state(state);
                epilogue<true, held>(c, out, col, tile_bias, args.ring, next, initial);
            } else {
                epilogue<true, held>(c, tile.row, col, tile_bias,
                               args.result + job.high(iter), next, initial);
            }
        }
    }
    if constexpr (Writer) publish(steps - 1u, wg);
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

template<int M, int N, bool Last>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
flow_kernel(const __grid_constant__ FlowArgs args) {
    const unsigned rank = M == 4 && N == 4 ? main_row_id(blockIdx.x, layer_order) :
                          blockIdx.x + (M == 4 ? kMainBlocks : kMainBlocks + kMidBlocks);
    flow::Job job = flow::station(rank);
    job.code = __shfl_sync(0xffffffffu, job.code, 0);
    // Whole clusters have one role. In the projection pair
    // the four square groups become the consumers.
    if constexpr (M == 4 && N == 2) {
        run_flow<M, N, Last, false>(job, args);
    } else if constexpr (Last && M == 1) {
        // Only logical ranks 120 through 129 use this grid.
        run_flow<M, N, true, false>(job, args);
    } else if constexpr (M == 1) {
        const flow::Job sweep{3u | ((blockIdx.x & 1u) << 4u)};
        if (blockIdx.x >= 10u) run_flow<1, 2, true, false>(sweep, args);
        else run_flow<1, 2, false, false>(job, args);
    } else if (job.first() != Last) {
        run_flow<M, N, true, false>(job, args);
    } else {
        run_flow<M, N, false, Last>(job, args);
    }
}

// The two remaining ranks make a complete 1x2 cluster. Their
// projection consumes the additional row produced by 128 and 129.
__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
flow_kernel_tail(const __grid_constant__ FlowArgs args) {
    const flow::Job job{3u | ((blockIdx.x & 1u) << 4u)};
    run_flow<1, 2, false, true>(job, args);
}

// The two final side pairs generate the input while the other
// 128 blocks consume it or perform L2. Each side role is uniform
// across both ranks of the cluster. See 71de2f3a by AbdelStark.
template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
live_flow(const __grid_constant__ FlowArgs args) {
    static_assert(M == 4);
    const unsigned rank = N == 4 ? main_row_id(blockIdx.x, layer_order)
                                 : kMainBlocks + blockIdx.x;
    flow::Job job = flow::station(rank);
    job.code = __shfl_sync(0xffffffffu, job.code, 0);
    if constexpr (N == 4) {
        if (job.first()) {
            run_flow<M, N, true, false, true>(job, args);
            return;
        }
    }
    run_flow<M, N, false, false, true>(job, args);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
live_side(const __grid_constant__ FlowArgs args, const tpow_embed_v4::EmbedInput* input,
          const __grid_constant__ CUtensorMap tmap, const uint32_t* b0, int8_t* panel) {
    if (blockIdx.x < 8u) {
        flow::Job job = flow::station(kMainBlocks + kMidBlocks + blockIdx.x);
        job.code = __shfl_sync(0xffffffffu, job.code, 0) & ~2u;
        run_flow<1, 2, false, false, true>(job, args);
    } else {
        static_assert(kSmem >= tpow_embed_v4::embed_panel_v4_smem_bytes<2>());
        tpow_embed_v4::embed_panel_body<2, 0u, true>(input, &tmap, b0, panel,
            int(live_steps * 6u), 0, gate_for(args));
    }
}
