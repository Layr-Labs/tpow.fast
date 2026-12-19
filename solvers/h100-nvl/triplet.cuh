#pragma once

// With SW32 a 128-column half of W starts exactly 4096 bytes into
// each K32 plane. Other layouts retain the original 384-thread kernel.
constexpr bool kTripletSupported = TPOW_W_SWIZZLE == 32 && TPOW_SIDE_TOPO == 2 &&
                                    TPOW_STATIONARY_W && TPOW_BLOCK384;

__device__ __forceinline__ unsigned triplet_band(unsigned wg, unsigned g) {
    return wg ? 2u - g : g;
}

template<size_t... I>
__device__ __forceinline__ void triplet_mma(uint64_t a, uint64_t b, uint32_t* c, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
#if TPOW_USE_SAT
    MMA_64x128x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., ScaleOut::One);
#else
    MMA_64x128x32_S32S8S8_SS_TN::fma(a, b, c[I]..., ScaleOut::One);
#endif
#else
    (void)a; (void)b; (void)c;
#endif
}

template<int M, int N>
__device__ __forceinline__ void triplet_release(unsigned empty, unsigned slot) {
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    // A group can finish slot 1 while another still reads slot 0.
    // Count their first warps independently per slot, then signal peers once.
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 64;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 64;" :: "r"(gate) : "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

// Each contiguous set of 64 accumulators covers a physical 64x128 band.
// All three bands share the same 128 bias entries for this warpgroup.
__device__ __forceinline__ void triplet_epilogue(uint32_t* c, int row, int col,
        const uint32_t* bias, int8_t* y, const uint2* prefetched, uint32_t* next) {
    const unsigned wg = threadIdx.x / 128, tid = threadIdx.x % 128;
    const int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 6; ++g) {
        const unsigned r = 64 * triplet_band(wg, g / 2) + tid / 32 * 16 + (tid & 31) / 4;
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (g == 0 && j < 4) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + (g % 2) * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            int channel = col + (g % 2) * 64;
            int8_t* dst = y + act_offset_tile(unsigned(channel) >> 7, row) + (r & ~63u) * 128u
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

// The 256-thread CTA uses the same TMA masks, two slots and producer
// lookahead as hidden. Only the native full ordinary path can select it.
template<int M, int N>
__global__ void __launch_bounds__(256) __cluster_dims__(M * N, 1, 1)
triplet(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
        const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
        const uint2*, uint32_t*, unsigned) {
    constexpr unsigned steps = kTilesPerBlock;
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    extern __shared__ __align__(1024) unsigned char storage[];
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
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < steps) {
            const unsigned bid = blockIdx.x + (N == 4 ? kMainBlocks : 0u);
            const auto tile = tile_at<M, N>(bid, it, steps);
            const auto tx = transfer<false>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            // Keep every slot's arrival/empty protocol intact even when a
            // resident operand survives. Each tile advances each parity 8 times.
            if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
            if (tx.x) {
                uint64_t activation;
                if constexpr (TPOW_X_HINT) {
                    if (tile.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    else
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                } else {
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                }
                const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
                // A 1x2 pair shares one row: rank c sends *all* of X panel c
                // to mask 3. Larger clusters distribute eight 48-row slices.
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                constexpr unsigned perPanel = N == 2 ? 1 : 4;
                constexpr unsigned bytes = kXBytes / perPanel;
                #pragma unroll
                for (unsigned slice = c; slice < 2 * perPanel; slice += N) {
                    unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + half * kPanelBytes + offset),
                                    "l"(input + half * kActStride + offset), "r"(bar),
                                    "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                }
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                #pragma unroll
                for (unsigned p = r; p < 2; p += M) {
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
    issue(0, 0);

    uint32_t next[192];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t bw = low + 192 * 8 + wg * 256;
    constexpr uint64_t high = wire::descriptor_high<32>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const unsigned bid = blockIdx.x + (N == 4 ? kMainBlocks : 0u);
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int col = tile.col * 256 + wg * 128;
        uint32_t c[192];
        #pragma unroll
        for (int i = 0; i < 192; ++i) c[i] = next[i];
        const auto* tile_bias = cached + tile.bank * 256 + wg * 128;
        uint2 first_bias[4]{};
        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const unsigned s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const unsigned b = bw + slab + wire::mma_step<32>(j);
                    #pragma unroll
                    for (int g = 0; g < 3; ++g) {
                        const unsigned a = low + slab + triplet_band(wg, g) * 512 + (j / 2) * 256 + (j % 2) * 2;
                        triplet_mma((2ull << 62 | 32ull << 32) | a, high | b, c + 64 * g,
                                    std::make_index_sequence<64>{});
                    }
                }
                cute::warpgroup_commit_batch();
            }
            // WG1 may have four groups pending. Retire the older two
            // before gate 6, then retire the remaining two before gate 7.
            if (wg == 1) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                triplet_release<M, N>(release, 0);
            }
            if (t == 15) {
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
            triplet_release<M, N>(release, s);
        }
        triplet_epilogue(c, tile.row, col, tile_bias, y, first_bias, next);
        if constexpr (M == 1) {
            // Only the final four CTAs reload the two bias banks.
            if (blockIdx.x >= kSideBlocks - 4 && (iter == 31 || iter == 63)) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                __syncthreads();
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
