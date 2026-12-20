#pragma once
// The two products share a row only after every column is ready.
// Each launch has fresh counters. No scheduling order between the
// four grids is assumed. The host can replay a bundle independently.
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
    unsigned* supply_ready;
    unsigned* supply_used;
};

__device__ __forceinline__ void flow_signal(unsigned* p) {
    [[maybe_unused]] unsigned prior;
    asm volatile("atom.release.gpu.global.add.u32 %0, [%1], 1;"
                 : "=r"(prior) : "l"(p) : "memory");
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

template<int M, int N, bool Writer, bool HEAD, bool First = false>
__device__ __forceinline__ void run_flow(flow::Job work, const FlowArgs& args) {
    static_assert(!Writer || !HEAD);
    static_assert(M == 4 || (M == 1 && N == 2));
    constexpr bool Full = true, rotate = (M == 4 && N == 4);
    static_assert(!(HEAD && First));
    constexpr bool Input = First && Writer;
    constexpr unsigned steps = First ? feed::total : flow::visits;
    const flow::Job job{(M == 4 || First) ? (work.code & ~2u) : work.code};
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
    constexpr bool stationary = M == 4;
#if TPOW_W5_PREFETCH
    if constexpr (HEAD && stationary) {
        const unsigned column = job.fixed_col();
        if (tid < 64u) {
            const char* pf = reinterpret_cast<const char*>(w5p) + size_t(column) * 8192u + tid * 128u;
            asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
        }
    }
#endif
    const unsigned rank = blockIdx.x & 15u;
    if (tid == 0) {
        if constexpr (Writer) asm volatile("st.shared.u32 [%0], 0;" :: "r"(state) : "memory");
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const unsigned consumers = rotate ? credit_count(rank, unsigned(s)) : M + N - 1;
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
    const unsigned w_half = r_c >> 1u;
    const unsigned w_seg = (r_c & 1u) * 16384u;
    const unsigned w_dst_off_c = w_half * kWStep + kXBytes + w_seg;
    const uint16_t w_mcast_c = uint16_t(15u << (4 * c_c));


    const int8_t* active = args.ring;
    const int8_t* supply = nullptr;
    auto await_supply = [&](unsigned i) {
        if constexpr (Input) {
            supply = args.source + feed::position(i);
            if (!feed::prepared(i)) {
                if (!flow_await(args.supply_ready + feed::seq(i), 8u, args.retry))
                    supply = args.ring + size_t(flow::reader_skip) * 192u * 4096u;
                asm volatile("fence.proxy.async.global;" ::: "memory");
            }
        }
    };
    auto await_input = [&](unsigned i) {
        if constexpr (!Writer) {
            if (job.starts(i)) {
                if (!flow_await(args.posted + job.index(i), job.publications(), args.retry))
                    active = args.ring + size_t(flow::reader_skip) * 192u * 4096u;
                // The preceding activation stores used the generic
                // proxy. The next reads use the async proxy.
                asm volatile("fence.proxy.async.global;" ::: "memory");
            }
        }
    };
    auto publish = [&](unsigned i, unsigned wg) {
        if constexpr (Writer) {
            if (job.ends(i)) {
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1u) : "memory");
                if (!(tid & 127u) && flow_state(state) == 0u)
                    flow_signal(args.posted + job.index(i));
            }
        }
    };
    auto issue_flow = [&](unsigned it, unsigned t) {
        const unsigned in = Writer ? (Input ? job.line() : job.page_row(it)) : job.buffer_row(it);
        const auto tile = job.tile(it, in);
        const int8_t* x = Input ? supply : Writer ? args.source + flow::page_offset(it) : active;
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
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
        if (tx.w) {
            if constexpr (M == 1) {
                const int8_t* src = w + (tx.panel * 4096u + col * 2u) * 128u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1], 65536, [%2], %3;"
                             :: "r"(dst + kXBytes), "l"(src), "r"(bar), "l"(pol_el) : "memory");
            } else if constexpr (rotate) {
                if (s == sender_slot(rank)) {
                    const unsigned offset_w = kXBytes + sender_half(rank) * kWStep;
                    const int8_t* src = w + (tx.panel * 4096u + col * 2u) * 128u +
                                         sender_half(rank) * kWBytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst + offset_w), "l"(src), "r"(bar),
                                "h"(w_mcast_c), "l"(pol_el) : "memory");
            }
            } else {
                const int8_t* src = w + (tx.panel * 4096u + col * 2u) * 128u + r_c * 16384u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 16384, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar),
                                "h"(w_mcast_c), "l"(pol_el) : "memory");
            }
        }
    };
    auto credit = [&](unsigned slot) {
        if constexpr (!rotate) {
            release_stage<M, N, Full>(release, slot);
        } else {
            const bool notify = tid < 16u && credit_edge(rank, tid, slot);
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
        await_supply(0u);
        await_input(0u);
        issue_flow(0u, 0u);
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
    constexpr bool kHeadUblkDefer = HEAD && TPOW_HEAD_WGMMA && (TPOW_HEAD_UBLK_DEFER != 0);

    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = job.tile(iter, First ? job.line() : job.page_row(iter));
#if TPOW_W5_PREFETCH
        if constexpr (HEAD && !stationary) {
            if (tile.load_bias && tid < 64u) {
                const char* pf = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u + tid * 128u;
                asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
        }
#endif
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
            const bool split = !Full || (HEAD && ((t & 3u) == 3u));
            if (tid < 32u && elected) {
                if (t < 15u) issue_flow(iter, t + 1u);
                else if (Writer && !Input && iter + 1u < steps) issue_flow(iter + 1u, 0u);
            }
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if constexpr (Input) {
                if (t == 15u && tid < 32u && elected) {
                    if (!feed::prepared(iter))
                        flow_signal(args.supply_used + feed::seq(iter));
                    if (iter + 1u < steps) issue_flow(iter + 1u, 0u);
                }
            } else if constexpr (!Writer) {
                if (t == 15u && tid < 32u && elected) {
                    // Retirement of the last global reads is enough
                    // for these blocks to return their old row.
                    if (job.ends(iter)) flow_signal(args.consumed + job.index(iter));
                    if (iter + 1u < steps) issue_flow(iter + 1u, 0u);
                }
            }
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
                if constexpr (kHeadUblkDefer) {
                    if (i == 0 && t == 0 && iter > 0 && wg == 1 && (tid & 127) < 32) {
                        if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                        __syncwarp();
                        asm volatile("barrier.arrive 7, 96;" ::: "memory");
                    }
                }
            }
            // Complete the input handoff before any group starts
            // storing. On timeout, the next ready arrival also
            // publishes the switch to a disjoint drain buffer.
            if constexpr (Writer) {
                if (t == 2u && iter != 0u) publish(iter - 1u, wg);
                if (t == 13u && tid < 32u && elected && job.starts(iter) && iter >= job.distance()) {
                    if (!flow_await(args.consumed + job.index(iter - job.distance()),
                                    job.returns(), args.retry)) flow_fail(state);
                }
                // The current band's last request has already issued.
                if constexpr (Input) {
                    if (t == 14u && tid < 32u && elected && iter + 1u < steps)
                        await_supply(iter + 1u);
                }
            } else {
                if (t == 13u && tid < 32u && elected && iter + 1u < steps)
                    await_input(iter + 1u);

            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if constexpr (kHeadUblkDefer) {
                if (t == 0 && iter > 0 && wg == 2 && (tid & 127) < 32) {
                    if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                    __syncwarp();
                    asm volatile("barrier.arrive 7, 96;" ::: "memory");
                }
            }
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
                const unsigned dst5 = base + kStageBytes + kXStep + 2 * 8192;
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
#endif
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // A mate can need the next request to order its return.
            // There is no next request and no receiver for that return
            // at the end of the grid. All groups still drain locally.
            if constexpr (rotate && !HEAD) {
                if (iter + 1u < steps || t != 15) credit(s);
            } else if (!HEAD || TPOW_HEAD_RED || t != 15) {
                credit(s);
            }
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg_opt(c, flow::global_row(job, iter), tile_bias, part, base + kStageBytes,
                                 base + kHeadBarOffset, iter & 1, wg, next, elected);
#else
            (void)row;
            head_epilogue(c, tile.row * 192, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if constexpr (kHeadUblkDefer) {
                if (iter + 1u < steps && tid < 32u) credit(1);
            } else {
                if (!TPOW_HEAD_RED) credit(1);
            }
        } else {
            (void)row;
            if constexpr (Writer) {
                unsigned out = job.buffer_row(iter) + flow_state(state);
                epilogue<true>(c, out, col, tile_bias, args.ring, next);
            } else {
                epilogue<true>(c, tile.row, col, tile_bias,
                               args.result + (First ? feed::output(iter) : flow::page_offset(iter)), next);
            }
        }
    }
    if constexpr (Writer) publish(steps - 1u, wg);
    if constexpr (HEAD) {
        if constexpr (kHeadUblkDefer) {
            if ((tid & 127u) < 32u && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        } else {
            if (elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        }
    }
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
    if constexpr (!Last && M == 4 && N == 4) {
        if (job.first()) run_flow<M, N, true, false, true>(job, args);
        else run_flow<M, N, false, false, true>(job, args);
    } else if constexpr (!Last) {
        // Only ranks 112 through 127. The last four blocks make W0.
        run_flow<M, N, false, false, true>(job, args);
    } else if constexpr (M == 4 && N == 2) {
        run_flow<M, N, true, false>(job, args);
    } else if constexpr (Last && M == 1) {
        // Only logical ranks 120 through 129 use this grid.
        run_flow<M, N, true, false>(job, args);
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
    const auto job = flow::station(130u + blockIdx.x);
    run_flow<1, 2, false, true>(job, args);
}
