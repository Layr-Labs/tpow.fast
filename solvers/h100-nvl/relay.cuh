#pragma once

// Gate 6 also publishes the preceding tile's scratch stores on selected
// iterations. The 384-thread phase includes every writer. In all phases
// only the first warp waits and forwards release arrivals to its peers.
template<int M, int N>
__device__ __forceinline__ void relay_release(unsigned empty, unsigned slot, bool expand) {
    const unsigned tid = threadIdx.x;
    if (!expand && (tid & 127) >= 32) return;
    const unsigned gate = 6 + slot;
    const unsigned count = expand ? 384 : 96;
    if (tid >= 32) {
        asm volatile("barrier.arrive %0, %1;" :: "r"(gate), "r"(count) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, %1;" :: "r"(gate), "r"(count) : "memory");
    const unsigned rank = blockIdx.x % (M * N);
    if (tid < M * N && (tid % M == rank % M || tid / M == rank / M)) {
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, tid);
        if (expand)
            asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                         :: "r"(peer) : "memory");
        else
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

__device__ __forceinline__ void relay_acquire(unsigned bar, unsigned parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

// Four dense products over the same row segment. Each cluster owns its
// scratch rows for the entire launch, including the transition to a new segment.
template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
relay(const int8_t* x, int8_t* scratch, RelayWeights weights, const uint2* w5p, uint32_t* part) {
    constexpr unsigned steps = 4 * kTilesPerBlock;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr int consumers = M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto issue = [&](unsigned it, unsigned t, const RelayTile& current) {
        if (tid < 32 && elected && it < steps) {
            const auto rt = t == 0 ? relay_tile<M, N>(blockIdx.x, it) : current;
            const auto tile = rt.tile;
            const auto tx = rt.layer == 3 ? transfer<true>(tile, it, t) : transfer<false>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            // Keep every slot's arrival/empty protocol intact even when a
            // resident operand survives. Each tile advances each parity 8 times.
            // A widened release at t0 publishes to this same issuer at t2.
            if (t == 2 && rt.expand)
                relay_acquire(empty, 0);
            else if (it != 0 || t >= kStages)
                wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                const uint32_t* bias = rt.layer == 0 ? weights.b[0] :
                                       rt.layer == 1 ? weights.b[1] :
                                       rt.layer == 2 ? weights.b[2] : weights.b[3];
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
            if (tx.x) {
                uint64_t activation;
                if (rt.layer != 0)
                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(activation));
                else if constexpr (N == 8)
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                else
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                const int8_t* image = rt.layer == 0 ? x : scratch + relay_base<M, N>(rt.in_row, rt.layer - 1);
                const int8_t* input = image + act_offset_tile(tx.panel, rt.in_row);
                // A 1x2 pair shares one row: rank c sends *all* of X panel c
                // to mask 3. Larger clusters distribute eight 48-row slices.
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                constexpr unsigned perPanel = N == 2 ? 1 : 4;
                constexpr unsigned bytes = kXBytes / perPanel;
                #pragma unroll
                for (unsigned j = 0; j < 2 * perPanel / N; ++j) {
                    const unsigned slice = c + j * N;
                    unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + half * kPanelBytes + offset),
                                    "l"(input + half * kActStride + offset), "r"(bar),
                                    "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                }
            }
            if (tx.w) {
                const int8_t* w = rt.layer == 0 ? weights.w[0] :
                                  rt.layer == 1 ? weights.w[1] :
                                  rt.layer == 2 ? weights.w[2] : weights.w[3];
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(policy));
                #pragma unroll
                for (unsigned j = 0; j < 2 / M; ++j) {
                    const unsigned p = r + j * M;
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                    unsigned b = dst + p * kPanelBytes + kXBytes;
                    if constexpr (M == 1) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                    } else {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3, %4;"
                                     :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c))), "l"(policy) : "memory");
                    }
                }
            }
        }
    };
    issue(0, 0, {});

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto rt = relay_tile<M, N>(blockIdx.x, iter);
        const bool head = rt.layer == 3;
        const int col = rt.tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached + rt.tile.bank * 256;
        uint2 first_bias[4]{};
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16, rt);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                // Retire the high half first so WG2 can use its A rows for W5.
                unsigned slab = (s * kStageBytes + (i ^ 1) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // WG2 returns the even slot after the next pair of commits.
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                relay_release<M, N>(release, 0, t == 1 && rt.expand);
            }
            if (head && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                // Use the L1-prefetched projection and distribute exactly 8 KiB
                // over the 128 lanes that retired this A slab.
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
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
            if (!head && t == 15) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!head || t != 15)
                relay_release<M, N>(release, s, t == 0 && rt.expand);
#if TPOW_W5_PREFETCH
            if (head && t == 12 && rt.tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if (head) {
            // Both the projection run and the preceding three products
            // have even lengths. Each segment starts at W5 parity zero.
            const int row = rt.tile.row * 192;
            head_epilogue_wg(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            relay_release<M, N>(release, 1, false);
            #pragma unroll
            for (int i = 0; i < 128; ++i)
                asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset));
        } else {
            int8_t* output = scratch + relay_base<M, N>(rt.out_row, rt.layer);
            epilogue<true, true>(c, rt.out_row, col, tile_bias, output, first_bias, next);
            // The penultimate publication covers the two early prefetches.
            if (rt.publish) asm volatile("fence.proxy.async.global;" ::: "memory");
        }
        // The same bias bank may be filled again two tiles later. After
        // the last use, order every reader before its group's release warp.
        if (N != 8 || (iter & 1)) {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
        }
    }
    if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
