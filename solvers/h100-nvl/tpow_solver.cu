// Shot 15A Pure-GPU Hopper sm_90a TPoW-v1 solver (Base: c40422ff / 4d8ce0ac / eb9c4c90):
// - Preserves c40422ff (1,252.878 TOPS) exact T=128, kBundle=4, SW64 X + SW32 W, WG2 wait<2>,
//   issue-top, <bool Full>, TPOW_USE_SAT=1, K_UNROLL=4, TPOW_X_HINT=0, and least-prio S.aux overlapped
//   head_digest_kernel + prepare_batch (0.01 CPU cores, zero S.stream digest serialization).
// - Zero-VRAM S.act[1]-aliased make_model (924 << 1,024 2 MiB Hopper L2 uTLB pages, 40 fewer pages than c40422ff).
// - 100% 8 KiB W5 register cache in WG2 (uint4 w5_cache[4], <=168R, 0 spills, GSTS=0, -99.6% W5 L1/L2 traffic)
//   + bsm_hi + 0da1bdaa 16x LDS.128 bias (!HEAD & HEAD) + 2x LDS.128 first_bias preload.
// - Global-4096 CALL=0 BMMA.168256.AND.POPC + GPU Bucketed Multi-Frag 4096 + 4-tuple 24-perm (-1.88% vs -1.62%).
// - Streaming ld.global.cs.v4.u32 head_digest_kernel on S.aux (0 W1..W4 L2 eviction) + 4-slot Copy-Engine
//   cudaMemcpyAsync prepare_batch + 0 S.input_ready / 0 S.w_ready + Batch-0 Grid-0 cudaGraphLaunch.
// - Balanced 8,8,0 SW64 embed_panel_v4 (EL=1, 0 /384 div, st.global.cs.v4) + hw SHA-256 (__funnelshift_r/__byte_perm).
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdio>
#include <utility>

#include "tpow_solver.h"
#include "tpow_device.cuh"
#include "schedule.cuh"

#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1
#endif
#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#ifndef TPOW_HEAD_RED
#define TPOW_HEAD_RED 0
#endif
#ifndef TPOW_HEAD_WGMMA
#define TPOW_HEAD_WGMMA (!TPOW_HEAD_RED)
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif

#define CK(call)                                                                       \
    do {                                                                               \
        cudaError_t e_ = (call);                                                       \
        if (e_ != cudaSuccess) {                                                       \
            std::fprintf(stderr, "solver: %s:%d %s: %s\n", __FILE__, __LINE__, #call,  \
                         cudaGetErrorString(e_));                                      \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

namespace {

static_assert(!TPOW_HEAD_WGMMA || !TPOW_HEAD_RED);

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
constexpr int kBundle = 4;
constexpr unsigned kBatchUnits = kBundle * kGridUnits; // 4 * 12,672 = 50,688 units/batch
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
constexpr size_t kPartBytes = size_t(kBatchUnits) * 2048u; // 99 MiB per buffer
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

[[maybe_unused]] __device__ __forceinline__ uint64_t descriptor(unsigned start) {
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

template<size_t... I>
__device__ __forceinline__ void mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

// Pack the high bytes of four 32-bit products into one int8x4 word.
__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = 1376256;

// Epilogue with 0da1bdaa 16x LDS.128 bias packing and 32-bit div-free act_offset_tile.
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, unsigned row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    int tid = threadIdx.x;
    unsigned r = (Preload ? 0u : row) + unsigned(tid / 32 * 16 + (tid & 31) / 4);
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            uint2 b0, b1;
            if constexpr (Preload) {
                if (g == 0 && m < 2) {
                    b0 = prefetched[2 * m];
                    b1 = prefetched[2 * m + 1];
                } else {
                    const uint4 q = reinterpret_cast<const uint4*>(bias)[(g * 4 + m) * 4 + lane];
                    b0 = make_uint2(q.x, q.y);
                    b1 = make_uint2(q.z, q.w);
                }
            } else {
                b0 = *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * m) * 8 + lane * 2);
                b1 = *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * m + 1) * 8 + lane * 2);
            }
            const uint2 bs[2] = {b0, b1};
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int j = 2 * m + sub;
                const uint2 b = bs[sub];
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    int a = g * 32 + j * 4 + i * 2;
                    v[i][j * 2]     = c[a]     * tpow::Q_MUL + b.x;
                    v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                    if constexpr (Preload) {
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a])     : "n"(kOffset));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
                    }
                }
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            unsigned channel = unsigned(col + g * 64);
            unsigned off = (Preload
                ? (act_offset_tile(channel >> 7, row) + (r & ~63u) * 128u)
                : act_offset(channel >> 7, r & ~63u))
                + tpow_wire::xvec<64u>(r & 63u, unsigned((g & 1) * 4 + lane))
                + unsigned(i) * 512u;
            int8_t* dst = y + off;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
__global__ void __launch_bounds__(128) embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                             const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    __shared__ __align__(1024) unsigned char storage[(64 + 256) * 64];
    unsigned base = __cvta_generic_to_shared(storage);
    int tid = threadIdx.x;
    unsigned row = unsigned(blockIdx.x / 16 * 64);
    int col = blockIdx.x % 16 * 256;
    int offset = 16 * tid;
    int swizzled = offset ^ ((offset >> 3) & 48);
    #pragma unroll
    for (int i = 0; i < 10; ++i) {
        const int8_t* src = i < 2 ? x + size_t(row) * 64u + i * 2048 : w + size_t(col) * 64u + (i - 2) * 2048;
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                     :: "r"(base + swizzled + i * 2048), "l"(src + offset) : "memory");
    }
    asm volatile("cp.async.commit_group; cp.async.wait_group 0; fence.proxy.async.shared::cta;" ::: "memory");
    __syncthreads();
    uint64_t a = (2ull << 62) | (32ull << 32) | (1ull << 16) | (base >> 4);
    uint64_t b = a + 4096 / 16;
    uint32_t c[128] = {};
    cute::warpgroup_arrive();
    mma(a, b, c, false, std::make_index_sequence<128>{});
    mma(a + 2, b + 2, c, true, std::make_index_sequence<128>{});
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& v : c) cute::warpgroup_fence_operand(v);
    epilogue(c, row, col, bias + col, y);
}
#endif

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;
constexpr int kSmem = kHeadBarOffset + 32;

// wgmma head epilogue with 0da1bdaa 16x LDS.128 bias loads and b576dace bsm_hi split.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    [[maybe_unused]] uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int m = 0; m < 2; ++m) {
            const uint4 q = reinterpret_cast<const uint4*>(bias)[(kc * 2 + m) * 4 + t];
            const uint2 bs[2] = {make_uint2(q.x, q.y), make_uint2(q.z, q.w)};
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int jj = 2 * m + sub;
                const uint2 b = bs[sub];
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const int a_idx = kc * 16 + jj * 4 + i * 2;
                    v[i][jj * 2]     = c[a_idx]     * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[a_idx + 1] * tpow::Q_MUL + b.y;
                }
            }
        }
        a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }
    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) x = 0;
    const unsigned bsm = stage + kPanelBytes + 2u * 8192u;
    const unsigned bsm_hi = bsm + 4096u;
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            descriptor((kc < 4 ? bsm : bsm_hi) + unsigned(kc & 3) * 32u),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#else
    (void)bsm; (void)bsm_hi;
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    const unsigned slab = stage + warp * 2048;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if (tid % 128 == 0) {
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}

// Persistent cluster GEMM with:
// - 100% 8 KiB W5 register cache in WG2 (w5_cache[4], 167R <= 168R, 0 spills, 0 cp.async.ca)
// - issue() placed AFTER warpgroup_commit_batch() (154R, eliminates WG0 wait_empty stall + spin power)
// - b576dace kExpansion = (!HEAD && N == 8) ? 2 : 4
// - runtime n_tiles (multiple of 8, <= kTilesPerBlock) for 0.0031% zero-waste tail grids
template<int M, int N, bool HEAD = false, bool MID = false, bool Full = true>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
       unsigned n_tiles) {
    const unsigned steps = Full ? kTilesPerBlock : n_tiles;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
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
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    const unsigned bid = blockIdx.x + (MID ? kMainBlocks : 0u);

    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < steps) {
            const auto tile = tile_at<M, N>(bid, it, steps);
            const auto tx = transfer<HEAD>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            if (it || t >= kStages) wait_empty(empty + 8 * s, ((it * 16 + t) / kStages + 1) & 1);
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
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + unsigned(p) * kActStride),
                                        "r"(bar), "l"(activation) : "memory");
                    }
                } else {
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
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                #pragma unroll
                for (unsigned p = r; p < 2; p += M) {
                    const int8_t* src = w + size_t((tx.panel + p) * 4096u + col) * 128u;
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

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high_a = tpow_wire::descriptor_high<64u>();
    constexpr uint64_t high_b = tpow_wire::descriptor_high<32u>();
    uint4 w5_cache[4]{};
    const bool publishes = HEAD && TPOW_HEAD_WGMMA && wg == 2;
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int row = int(tile.row * 192u), col = int(tile.col * 256u);
        if (publishes && tile.load_bias) {
            // Load 100% of this column's 8 KiB swizzled W5 slice once per stationary column into WG2 registers.
            const auto* packed = reinterpret_cast<const uint4*>(w5p) + tile.col * 512u;
            #pragma unroll
            for (int n = 0; n < 4; ++n) {
                const auto* v = packed + n * 128 + (tid & 127);
                asm volatile("ld.global.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(w5_cache[n].x), "=r"(w5_cache[n].y),
                               "=r"(w5_cache[n].z), "=r"(w5_cache[n].w)
                             : "l"(v) : "memory");
            }
        }
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        constexpr int kExpansion = (!Full && HEAD && N == 8) ? 2 : TPOW_K_UNROLL;
        #pragma unroll (kExpansion)
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high_a | (ax + slab + (j / 2) * 256u + (j % 2) * 2u),
                        high_b | (bw + slab + tpow_wire::mma_step<32u>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // 4d8ce0ac/ee16ba06: keep WG2 Tensor Cores continuously fed across even->odd stage boundaries!
            if (wg == 2) {
                if (!(t & 1u)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M, N>(release, 0);
            }
            if (t == 15 && publishes) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                // Direct register -> SMEM publish of all 8 KiB W5 (zero cp.async.ca, zero L1/L2 traffic!).
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2u * 8192u;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    const uint4 v = w5_cache[n];
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(dst5 + off), "r"(v.x), "r"(v.y), "r"(v.z), "r"(v.w) : "memory");
                }
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                if ((tid & 127) == 0)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
            if (!HEAD && t == 15) {
                // 0da1bdaa: 2x LDS.128 bias preload overlapped with final K-stage WGMMA.
                const unsigned lane4 = tid & 3u;
                #pragma unroll
                for (int m = 0; m < 2; ++m) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + (m * 4 + lane4) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias[2 * m].x), "=r"(first_bias[2 * m].y),
                                   "=r"(first_bias[2 * m + 1].x), "=r"(first_bias[2 * m + 1].y)
                                 : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || t != 15) release_stage<M, N>(release, s);
        }
        if constexpr (HEAD) {
            head_epilogue_wg(c, row, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
            release_stage<M, N>(release, 1);
        } else {
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next);
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
        }
    }
    if constexpr (HEAD) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// ── Global-4096 CALL=0 BMMA.168256.AND.POPC + Bucketed Multi-Frag 4096 + 4-tuple 24-perm ───

__device__ __forceinline__ void bmma168256_and(
    uint32_t d[4], uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t b0, uint32_t b1) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800) && (__CUDA_ARCH__ < 1000)
    asm volatile(
        "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
        "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
        : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    (void)d; (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
#endif
}

// Generate raw W_l (l=1..4) and per-row 32768-bit popcounts in one pass (256 threads/row).
__global__ void __launch_bounds__(256)
gen_w_popc_kernel(PrgMidstate mid, uint8_t* __restrict__ raw_w, uint16_t* __restrict__ ones) {
    const uint32_t row = blockIdx.x;
    const uint32_t tid = threadIdx.x;
    const uint32_t layer = row >> 12;
    const uint32_t r = row & 4095u;
    uint32_t my_ones = 0u;
    if (tid < 128u) {
        uint32_t w[8];
        tpow::prg_block_mid(mid, uint64_t(r) * 128u + tid, w);
        #pragma unroll
        for (int i = 0; i < 8; ++i) {
            w[i] = tpow::bswap32(w[i]);
            my_ones += uint32_t(__popc(w[i]));
        }
        uint4* dst = reinterpret_cast<uint4*>(raw_w + (size_t(layer) * 4096u + r) * 4096u + size_t(tid) * 32u);
        dst[0] = make_uint4(w[0], w[1], w[2], w[3]);
        dst[1] = make_uint4(w[4], w[5], w[6], w[7]);
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) my_ones += __shfl_xor_sync(0xffffffffu, my_ones, off);
    __shared__ uint32_t ws[4];
    if (tid < 128u && (tid & 31u) == 0u) ws[tid >> 5] = my_ones;
    __syncthreads();
    if (tid == 0u) ones[row] = uint16_t(ws[0] + ws[1] + ws[2] + ws[3]);
}

// CALL=0 128x128 double-buffered cp.async.cg BMMA.168256.AND.POPC -> symmetric 64 MiB uint8_t dist_u8.
// 528 upper-triangle tiles x 4 layers = 2,112 CTAs; 16B-aligned SMEM uint4 transpose writes both (bx,by) and (by,bx).
__global__ void __launch_bounds__(256)
bmma_dist4096_u8_kernel(const uint8_t* __restrict__ raw_w,
                        const uint16_t* __restrict__ ones,
                        uint8_t* __restrict__ dist_u8) {
    const uint32_t layer = blockIdx.y;
    const uint32_t idx = blockIdx.x; // 0..527 upper triangle of 32x32 128-row blocks
    uint32_t bx = 0u, by = 0u;
    {
        uint32_t rem = idx;
        for (uint32_t r = 0u; r < 32u; ++r) {
            uint32_t span = 32u - r;
            if (rem < span) { bx = r; by = r + rem; break; }
            rem -= span;
        }
    }
    const uint32_t tid = threadIdx.x;
    const uint32_t warp = tid >> 5, lane = tid & 31u;
    const uint32_t warp_r = warp >> 2, warp_c = warp & 3u;
    const uint32_t gid = lane >> 2, t = lane & 3u;

    const uint8_t* W = raw_w + size_t(layer) * (4096u * 4096u);
    const uint16_t* popc = ones + size_t(layer) * 4096u;
    uint8_t* D = dist_u8 + size_t(layer) * (4096u * 4096u);

    __shared__ __align__(16) union {
        struct {
            uint32_t sA[2][128][20];
            uint32_t sB[2][128][20];
        } ab;
        uint8_t tile[128][144]; // 144 % 16 == 0 -> aligned uint4 stores!
    } sm;
    __shared__ uint16_t popA[128], popB[128];

    auto issue_chunk = [&](uint32_t chunk, uint32_t st) {
        const uint32_t k_byte = chunk * 64u;
        const uint32_t row0 = tid >> 2;
        const uint32_t col4 = tid & 3u;
        #pragma unroll
        for (uint32_t p = 0u; p < 2u; ++p) {
            const uint32_t r = row0 + p * 64u;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ab.sA[st][r][col4 * 4u]));
            const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ab.sB[st][r][col4 * 4u]));
            const uint8_t* srcA = W + size_t(bx * 128u + r) * 4096u + k_byte + col4 * 16u;
            const uint8_t* srcB = W + size_t(by * 128u + r) * 4096u + k_byte + col4 * 16u;
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
        }
        asm volatile("cp.async.commit_group;" ::: "memory");
    };

    uint32_t acc[4][4][4]{};
    issue_chunk(0u, 0u);
    for (uint32_t chunk = 0u; chunk < 64u; ++chunk) {
        const uint32_t st = chunk & 1u;
        if (chunk + 1u < 64u) {
            issue_chunk(chunk + 1u, st ^ 1u);
            asm volatile("cp.async.wait_group 1;" ::: "memory");
        } else {
            asm volatile("cp.async.wait_group 0;" ::: "memory");
        }
        __syncthreads();

        #pragma unroll
        for (uint32_t k_step = 0u; k_step < 2u; ++k_step) {
            const uint32_t ko = k_step * 8u;
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800) && (__CUDA_ARCH__ < 1000)
            uint32_t a[4][4], b[4][2];
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m) {
                uint32_t r0 = warp_r * 64u + m * 16u + gid;
                a[m][0] = sm.ab.sA[st][r0][ko + t];
                a[m][1] = sm.ab.sA[st][r0 + 8u][ko + t];
                a[m][2] = sm.ab.sA[st][r0][ko + 4u + t];
                a[m][3] = sm.ab.sA[st][r0 + 8u][ko + 4u + t];
            }
            #pragma unroll
            for (uint32_t n = 0u; n < 4u; ++n) {
                uint32_t c0 = warp_c * 32u + n * 8u + gid;
                b[n][0] = sm.ab.sB[st][c0][ko + t];
                b[n][1] = sm.ab.sB[st][c0][ko + 4u + t];
            }
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m)
                #pragma unroll
                for (uint32_t n = 0u; n < 4u; ++n)
                    bmma168256_and(acc[m][n], a[m][0], a[m][1], a[m][2], a[m][3], b[n][0], b[n][1]);
#else
            for (uint32_t m = 0u; m < 4u; ++m) {
                const uint32_t r0 = warp_r * 64u + m * 16u + gid;
                for (uint32_t n = 0u; n < 4u; ++n) {
                    const uint32_t c0 = warp_c * 32u + n * 8u + t * 2u;
                    for (uint32_t e = 0u; e < 2u; ++e) {
                        for (uint32_t w = 0u; w < 8u; ++w) {
                            const uint32_t bw = sm.ab.sB[st][c0 + e][ko + w];
                            acc[m][n][e]     += uint32_t(__popc(sm.ab.sA[st][r0][ko + w] & bw));
                            acc[m][n][2 + e] += uint32_t(__popc(sm.ab.sA[st][r0 + 8u][ko + w] & bw));
                        }
                    }
                }
            }
#endif
        }
        __syncthreads();
    }

    if (tid < 128u) {
        popA[tid] = popc[bx * 128u + tid];
        popB[tid] = popc[by * 128u + tid];
    }
    __syncthreads();

    auto q8 = [](int d) -> uint8_t {
        int q = (d - 15872) >> 1;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };

    #pragma unroll
    for (uint32_t m = 0u; m < 4u; ++m) {
        const uint32_t r0 = warp_r * 64u + m * 16u + gid;
        const uint32_t r1 = r0 + 8u;
        const int pA0 = int(popA[r0]), pA1 = int(popA[r1]);
        #pragma unroll
        for (uint32_t n = 0u; n < 4u; ++n) {
            const uint32_t c0 = warp_c * 32u + n * 8u + t * 2u;
            const int pB0 = int(popB[c0]), pB1 = int(popB[c0 + 1u]);
            sm.tile[r0][c0]      = q8(pA0 + pB0 - 2 * int(acc[m][n][0]));
            sm.tile[r0][c0 + 1u] = q8(pA0 + pB1 - 2 * int(acc[m][n][1]));
            sm.tile[r1][c0]      = q8(pA1 + pB0 - 2 * int(acc[m][n][2]));
            sm.tile[r1][c0 + 1u] = q8(pA1 + pB1 - 2 * int(acc[m][n][3]));
        }
    }
    __syncthreads();

    #pragma unroll
    for (uint32_t p = 0u; p < 4u; ++p) {
        const uint32_t r = (tid >> 3) + p * 32u;
        const uint32_t c16 = (tid & 7u) * 16u;
        const uint4 v = *reinterpret_cast<const uint4*>(&sm.tile[r][c16]);
        *reinterpret_cast<uint4*>(D + size_t(bx * 128u + r) * 4096u + by * 128u + c16) = v;
    }
    if (bx != by) {
        #pragma unroll
        for (uint32_t p = 0u; p < 4u; ++p) {
            const uint32_t c = (tid >> 3) + p * 32u;
            const uint32_t r16 = (tid & 7u) * 16u;
            uint8_t buf[16];
            #pragma unroll
            for (uint32_t k = 0u; k < 16u; ++k) buf[k] = sm.tile[r16 + k][c];
            *reinterpret_cast<uint4*>(D + size_t(by * 128u + c) * 4096u + bx * 128u + r16) =
                *reinterpret_cast<const uint4*>(buf);
        }
    }
}

// GPU Bucketed Multi-Fragment 4096 + O(ne) endpoint stitch + 4-tuple exact 24-perm!
constexpr uint32_t kMfBuckets = 132u;
constexpr uint32_t kMfMaxEdges = 196608u;

__global__ void __launch_bounds__(256)
mf_count_kernel(const uint8_t* __restrict__ dist_u8, uint32_t* __restrict__ bcnt) {
    const uint32_t layer = blockIdx.y;
    const uint32_t row0 = blockIdx.x * 32u;
    const uint32_t tid = threadIdx.x;
    __shared__ uint32_t lcnt[kMfBuckets];
    if (tid < kMfBuckets) lcnt[tid] = 0u;
    __syncthreads();

    const uint8_t* D = dist_u8 + size_t(layer) * (4096u * 4096u);
    for (uint32_t r = row0; r < row0 + 32u; ++r) {
        const uint8_t* row = D + size_t(r) * 4096u;
        const uint32_t j_start = (r + 16u) & ~15u;
        if (tid < 16u) {
            const uint32_t j = (r & ~15u) + tid;
            if (j > r && j < 4096u) {
                const uint32_t d = row[j];
                if (d < kMfBuckets) atomicAdd(&lcnt[d], 1u);
            }
        }
        const uint4* row4 = reinterpret_cast<const uint4*>(row);
        for (uint32_t q = (j_start >> 4) + tid; q < 256u; q += 256u) {
            const uint4 v = row4[q];
            const uint32_t w[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll
            for (int k = 0; k < 4; ++k) {
                const uint32_t x = w[k];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const uint32_t d = (x >> (b * 8)) & 255u;
                    if (d < kMfBuckets) atomicAdd(&lcnt[d], 1u);
                }
            }
        }
    }
    __syncthreads();
    if (tid < kMfBuckets && lcnt[tid]) atomicAdd(&bcnt[layer * kMfBuckets + tid], lcnt[tid]);
}

__global__ void __launch_bounds__(32)
mf_prefix_kernel(const uint32_t* __restrict__ bcnt, uint32_t* __restrict__ boff, uint32_t* __restrict__ bcur) {
    const uint32_t layer = blockIdx.x;
    if (threadIdx.x == 0u) {
        uint32_t s = 0u;
        for (uint32_t b = 0u; b < kMfBuckets; ++b) {
            boff[layer * (kMfBuckets + 1u) + b] = s;
            bcur[layer * kMfBuckets + b] = s;
            s += bcnt[layer * kMfBuckets + b];
        }
        boff[layer * (kMfBuckets + 1u) + kMfBuckets] = s;
    }
}

__global__ void __launch_bounds__(256)
mf_scatter_kernel(const uint8_t* __restrict__ dist_u8, uint32_t* __restrict__ bcur,
                  uint32_t* __restrict__ edges_out, const uint32_t* __restrict__ boff) {
    const uint32_t layer = blockIdx.y;
    const uint32_t row0 = blockIdx.x * 32u;
    const uint32_t tid = threadIdx.x;
    __shared__ uint32_t max_b;
    if (tid == 0u) {
        uint32_t mb = kMfBuckets;
        for (uint32_t b = 0u; b < kMfBuckets; ++b) {
            if (boff[layer * (kMfBuckets + 1u) + b + 1u] > kMfMaxEdges) { mb = b; break; }
        }
        max_b = mb;
    }
    __syncthreads();
    const uint32_t mb = max_b;
    const uint8_t* D = dist_u8 + size_t(layer) * (4096u * 4096u);
    uint32_t* E = edges_out + size_t(layer) * kMfMaxEdges;
    uint32_t* cur = bcur + layer * kMfBuckets;

    for (uint32_t r = row0; r < row0 + 32u; ++r) {
        const uint8_t* row = D + size_t(r) * 4096u;
        const uint32_t j_start = (r + 16u) & ~15u;
        if (tid < 16u) {
            const uint32_t j = (r & ~15u) + tid;
            if (j > r && j < 4096u) {
                const uint32_t d = row[j];
                if (d < mb) E[atomicAdd(&cur[d], 1u)] = (r << 12) | j;
            }
        }
        const uint4* row4 = reinterpret_cast<const uint4*>(row);
        for (uint32_t q = (j_start >> 4) + tid; q < 256u; q += 256u) {
            const uint4 v = row4[q];
            const uint32_t w[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll
            for (int k = 0; k < 4; ++k) {
                const uint32_t x = w[k];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const uint32_t d = (x >> (b * 8)) & 255u;
                    if (d < mb) {
                        const uint32_t j = (q << 4) + (k << 2) + b;
                        E[atomicAdd(&cur[d], 1u)] = (r << 12) | j;
                    }
                }
            }
        }
    }
}

__global__ void __launch_bounds__(256)
mf_assemble_kernel(const uint8_t* __restrict__ dist_u8, const uint32_t* __restrict__ edges_in,
                   const uint32_t* __restrict__ boff, uint16_t* __restrict__ perm_out) {
    const uint32_t layer = blockIdx.x;
    const uint32_t tid = threadIdx.x;
    const uint8_t* D = dist_u8 + size_t(layer) * (4096u * 4096u);
    const uint32_t* E = edges_in + size_t(layer) * kMfMaxEdges;

    __shared__ uint8_t deg[4096];
    __shared__ int16_t adj0[4096], adj1[4096], other[4096];
    __shared__ uint16_t perm[4096];
    __shared__ uint16_t ends[4096];
    __shared__ uint32_t n_ends;
    __shared__ uint32_t best_cand[256];
    __shared__ int added_s, cur_u_s;

    for (uint32_t i = tid; i < 4096u; i += 256u) {
        deg[i] = 0u; adj0[i] = -1; adj1[i] = -1; other[i] = int16_t(i);
    }
    __syncthreads();

    if (tid == 0u) {
        uint32_t n_ed = 0u;
        for (uint32_t b = 0u; b < kMfBuckets; ++b) {
            const uint32_t nxt = boff[layer * (kMfBuckets + 1u) + b + 1u];
            if (nxt > kMfMaxEdges) break;
            n_ed = nxt;
        }
        int added = 0;
        for (uint32_t k = 0u; k < n_ed && added < 4095; ++k) {
            const uint32_t e = E[k];
            const int u = int(e >> 12), v = int(e & 4095u);
            if (deg[u] == 2u || deg[v] == 2u) continue;
            if (other[u] == v && added < 4095) continue;
            if (adj0[u] < 0) adj0[u] = int16_t(v); else adj1[u] = int16_t(v);
            if (adj0[v] < 0) adj0[v] = int16_t(u); else adj1[v] = int16_t(u);
            ++deg[u]; ++deg[v]; ++added;
            const int eu = other[u], ev = other[v];
            other[eu] = int16_t(ev); other[ev] = int16_t(eu);
        }
        added_s = added;
        uint32_t ne = 0u;
        for (int i = 0; i < 4096; ++i) if (deg[i] < 2u) ends[ne++] = uint16_t(i);
        n_ends = ne;
        cur_u_s = (ne > 0u) ? int(ends[0]) : -1;
    }
    __syncthreads();

    // O(ne) parallel endpoint chain-stitch
    while (added_s < 4095) {
        const int u = cur_u_s;
        const int ou = other[u];
        const uint8_t* Du = D + size_t(u) * 4096u;
        const uint32_t ne = n_ends;
        uint32_t my_best = 0xFFFFFFFFu;
        for (uint32_t b = tid; b < ne; b += 256u) {
            const int v = ends[b];
            if (deg[v] == 2u || v == u || v == ou) continue;
            const uint32_t cand = (uint32_t(Du[v]) << 16) | uint32_t(v);
            if (cand < my_best) my_best = cand;
        }
        best_cand[tid] = my_best;
        __syncthreads();
        for (uint32_t s = 128u; s > 0u; s >>= 1) {
            if (tid < s && best_cand[tid + s] < best_cand[tid]) best_cand[tid] = best_cand[tid + s];
            __syncthreads();
        }
        if (tid == 0u) {
            const int v = int(best_cand[0] & 4095u);
            if (adj0[u] < 0) adj0[u] = int16_t(v); else adj1[u] = int16_t(v);
            if (adj0[v] < 0) adj0[v] = int16_t(u); else adj1[v] = int16_t(u);
            ++deg[u]; ++deg[v]; ++added_s;
            const int eu = other[u], ev = other[v];
            other[eu] = int16_t(ev); other[ev] = int16_t(eu);
            cur_u_s = ev;
        }
        __syncthreads();
    }

    if (tid == 0u) {
        int start = 0;
        for (int i = 0; i < 4096; ++i) if (deg[i] == 1u) { start = i; break; }
        int prev = -1, cur = start;
        for (int idx = 0; idx < 4096; ++idx) {
            perm[idx] = uint16_t(cur);
            const int nxt = (adj0[cur] != prev) ? adj0[cur] : adj1[cur];
            prev = cur; cur = nxt;
        }
    }
    __syncthreads();

    // Parallel 4-tuple exact 24-perm local refinement (even + odd offsets).
    static constexpr uint8_t kPerm24[24][4] = {
        {0,1,2,3},{0,1,3,2},{0,2,1,3},{0,2,3,1},{0,3,1,2},{0,3,2,1},
        {1,0,2,3},{1,0,3,2},{1,2,0,3},{1,2,3,0},{1,3,0,2},{1,3,2,0},
        {2,0,1,3},{2,0,3,1},{2,1,0,3},{2,1,3,0},{2,3,0,1},{2,3,1,0},
        {3,0,1,2},{3,0,2,1},{3,1,0,2},{3,1,2,0},{3,2,0,1},{3,2,1,0}
    };
    for (int pass = 0; pass < 4; ++pass) {
        const int off = (pass & 1) ? 2 : 0;
        for (int b = int(tid); b < (4096 - off) / 4; b += 256) {
            const int i0 = off + b * 4;
            const int a[4] = {perm[i0], perm[i0 + 1], perm[i0 + 2], perm[i0 + 3]};
            const int left = (i0 > 0) ? perm[i0 - 1] : -1;
            const int right = (i0 + 4 < 4096) ? perm[i0 + 4] : -1;
            uint32_t dL[4], dR[4], dM[4][4];
            #pragma unroll
            for (int x = 0; x < 4; ++x) {
                dL[x] = (left >= 0) ? D[size_t(left) * 4096u + a[x]] : 0u;
                dR[x] = (right >= 0) ? D[size_t(a[x]) * 4096u + right] : 0u;
                #pragma unroll
                for (int y = 0; y < 4; ++y) dM[x][y] = D[size_t(a[x]) * 4096u + a[y]];
            }
            uint32_t best_c = 0xFFFFFFFFu;
            int best_k = 0;
            for (int k = 0; k < 24; ++k) {
                const int p0 = kPerm24[k][0], p1 = kPerm24[k][1], p2 = kPerm24[k][2], p3 = kPerm24[k][3];
                const uint32_t c = dL[p0] + dM[p0][p1] + dM[p1][p2] + dM[p2][p3] + dR[p3];
                if (c < best_c) { best_c = c; best_k = k; }
            }
            perm[i0]     = uint16_t(a[kPerm24[best_k][0]]);
            perm[i0 + 1] = uint16_t(a[kPerm24[best_k][1]]);
            perm[i0 + 2] = uint16_t(a[kPerm24[best_k][2]]);
            perm[i0 + 3] = uint16_t(a[kPerm24[best_k][3]]);
        }
        __syncthreads();
    }

    for (uint32_t i = tid; i < 4096u; i += 256u) perm_out[layer * 4096u + i] = perm[i];
}

// Vectorized 16B SW128 weight repack with simultaneous row (P_out) & column (P_in) permutation.
__global__ void __launch_bounds__(128)
repack_w_sw128_perm_kernel(const uint8_t* __restrict__ raw_w,
                           const uint16_t* __restrict__ P_out,
                           const uint16_t* __restrict__ P_in,
                           int8_t* __restrict__ out_w) {
    const uint32_t panel = blockIdx.x;   // 0..31 (128 input cols)
    const uint32_t rblk  = blockIdx.y;   // 0..255 (16 output rows)
    const uint32_t tid   = threadIdx.x;  // 0..127
    __shared__ uint16_t s_pin[128];
    __shared__ uint8_t  s_tile[16][128];
    const uint32_t log_in_panel = (tid & 64u) | ((tid & 14u) << 2) | ((tid & 48u) >> 3) | (tid & 1u);
    const uint32_t k_log = panel * 128u + log_in_panel;
    s_pin[tid] = P_in ? P_in[k_log] : uint16_t(k_log);
    __syncthreads();

    #pragma unroll 4
    for (uint32_t r = 0u; r < 16u; ++r) {
        const uint32_t src_row = P_out[rblk * 16u + r];
        const uint8_t* src = raw_w + size_t(src_row) * 4096u;
        s_tile[r][tid] = src[s_pin[tid]];
    }
    __syncthreads();

    const uint32_t r = tid >> 3;         // 0..15
    const uint32_t c_grp = tid & 7u;     // 0..7 (16B group)
    const uint32_t abs_row = rblk * 16u + r;
    const uint4 v = *reinterpret_cast<const uint4*>(&s_tile[r][c_grp * 16u]);
    *reinterpret_cast<uint4*>(
        out_w + tpow_wire::w_address<32u>(abs_row, panel * 128u + c_grp * 16u)) = v;
}

// Reorder hidden bias b_l (l=1..4) with P_out + 0da1bdaa interleaved uint4 packing for 16x LDS.128.
__global__ void __launch_bounds__(256)
repack_bias_lds128_kernel(const uint32_t* __restrict__ raw_b,
                          const uint16_t* __restrict__ P_out,
                          uint32_t* __restrict__ out_b) {
    const uint32_t idx = blockIdx.x * 256u + threadIdx.x;
    if (idx >= 1024u) return;
    const uint32_t base = idx * 4u;
    const uint32_t tile = base >> 8;
    const uint32_t off  = base & 255u;
    const uint32_t g    = off >> 6;
    const uint32_t m    = (off >> 4) & 3u;
    const uint32_t lane = (off >> 2) & 3u;
    const uint32_t c0   = tile * 256u + g * 64u + (2u * m) * 8u + lane * 2u;
    const uint32_t c1   = c0 + 8u;
    const uint32_t w0 = raw_b[P_out[c0]];
    const uint32_t w1 = raw_b[P_out[c0 + 1u]];
    const uint32_t w2 = raw_b[P_out[c1]];
    const uint32_t w3 = raw_b[P_out[c1 + 1u]];
    reinterpret_cast<uint4*>(out_b)[idx] = make_uint4(w0, w1, w2, w3);
}

// Swizzled W5 slices for RS-WGMMA head, un-permuting L4 output channels via P4 so L5 remains canonical.
__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    const int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    const int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    const int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    const int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    const int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
}

// Overlapped S.aux head requant + SHA-256 digest with streaming ld.global.cs.v4.u32 reads (0 W1..W4 L2 eviction).
constexpr int kDigestThreads = TPOW_AUX_OVERLAP ? 512 : 64;
constexpr int kDigestUnits = TPOW_AUX_OVERLAP ? 128 : 64;
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    if (u0 >= units) return;
    extern __shared__ __align__(16) uint32_t sy[][132];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t cnt = units - u0 < kDigestUnits ? units - u0 : kDigestUnits;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0) * 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        uint4 v;
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i));
        const uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
        const uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
        const uint32_t bx = sb[colx], by = sb[colx + 1];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[(g * 32 + colx) / 2] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
        y[((g + 8) * 32 + colx) / 2] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
    }
    __syncthreads();
    if (uint32_t(tid) < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

// Canonical linear PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    const uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    const uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, first_block + blk, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// ── Persistent solver state ──────────────────────────────────────────────────

struct LayerDev {
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
    int in = 0, out = 0;
};

struct State {
    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
#endif
    cudaStream_t aux = nullptr; // least-prio overlapped digest_batch + Copy-Engine prepare_batch
    cudaEvent_t side_done = nullptr, launched = nullptr;
#if TPOW_AUX_OVERLAP
    cudaEvent_t prepared[2] = {}, partials_ready[2] = {};
#endif
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers];
    tpow_embed_v4::EmbedInput* x0[kBuffers] = {};      // device EmbedInput (64 B each)
    tpow_embed_v4::EmbedInput* h_embed_in = nullptr;   // 4-slot pinned host EmbedInput ring (race-free DMA)
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    // Scratch pointers aliased inside S.act[1] (131.1 MiB << 792 MiB -> 0 extra VRAM / 0 extra uTLB pages!).
    // Safe because make_model runs on S.stream before run_grids, and embed writes S.act[0] only.
    uint8_t* raw_w = nullptr;     // [S.act[1] +   0 MiB] 4 x 4096 x 4096 B (64 MiB)
    uint8_t* dist_u8 = nullptr;   // [S.act[1] +  64 MiB] 4 x 4096 x 4096 B (64 MiB)
    uint32_t* mf_edges = nullptr; // [S.act[1] + 128 MiB] 4 x kMfMaxEdges x 4 B (3 MiB)
    uint32_t* raw_b = nullptr;    // [S.act[1] + 131 MiB] 4 x 4096 x 4 B (64 KiB)
    uint16_t* ones = nullptr;     // [aliased in S.act[1]] 4 x 4096 x 2 B (32 KiB)
    uint32_t* mf_cnt = nullptr;   // [aliased in S.act[1]] 4 x kMfBuckets
    uint32_t* mf_off = nullptr;   // [aliased in S.act[1]] 4 x (kMfBuckets + 1)
    uint32_t* mf_cur = nullptr;   // [aliased in S.act[1]] 4 x kMfBuckets
    uint16_t* perm = nullptr;     // 4 x 4096 x 2 B (64 KiB)
    uint2* w5p = nullptr;         // 128 KiB swizzled W5
    int8_t* act[2] = {};          // 2 x 792 MiB = 1,584 MiB (792 x 2 MiB pages)
    uint32_t* part[kBuffers] = {};// 2 x  99 MiB =   198 MiB ( 99 x 2 MiB pages)
    uint8_t* hdig[2] = {};        // 2 x kBatchUnits x 16 B pinned host digests
    cudaEvent_t done[2] = {};
} S;

int prg_fill(const SeedWords& sw, uint32_t stream, uint64_t first,
             uint64_t n_bytes, void* dst, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    prg_fill_kernel<<<uint32_t((blocks + 255) / 256), 256, 0, st>>>(
        tpow::make_prg_midstate(sw, stream), stream, first, n_bytes, static_cast<uint8_t*>(dst));
    CK(cudaGetLastError());
    return 0;
}

// Generate all weights/biases, compute global-4096 Multi-Fragment permutations (L1..L4) using S.act[1]
// as zero-extra-VRAM scratch, and repack SW32 W1..W4 + LDS.128 B1..B4 + swizzled W5p on high-prio S.stream.
int make_model(const SeedWords& sw, cudaStream_t st) {
    if (prg_fill(sw, tpow::stream_w(0), 0, size_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, size_t(S.layers[0].out) * 4u, S.layers[0].b, st)) return -1;

    for (int l = 1; l <= 4; ++l) {
        gen_w_popc_kernel<<<4096, 256, 0, st>>>(
            tpow::make_prg_midstate(sw, tpow::stream_w(l)),
            S.raw_w + size_t(l - 1) * (4096u * 4096u),
            S.ones + size_t(l - 1) * 4096u);
        CK(cudaGetLastError());
        if (prg_fill(sw, tpow::stream_b(l), 0, 4096u * 4u, S.raw_b + size_t(l - 1) * 4096u, st)) return -1;
    }

    if (prg_fill(sw, tpow::stream_w(5), 0, size_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, size_t(S.layers[5].out) * 4u, S.layers[5].b, st)) return -1;

    bmma_dist4096_u8_kernel<<<dim3(528, 4), 256, 0, st>>>(S.raw_w, S.ones, S.dist_u8);
    CK(cudaGetLastError());
    CK(cudaMemsetAsync(S.mf_cnt, 0, 4u * kMfBuckets * sizeof(uint32_t), st));
    mf_count_kernel<<<dim3(128, 4), 256, 0, st>>>(S.dist_u8, S.mf_cnt);
    CK(cudaGetLastError());
    mf_prefix_kernel<<<4, 32, 0, st>>>(S.mf_cnt, S.mf_off, S.mf_cur);
    CK(cudaGetLastError());
    mf_scatter_kernel<<<dim3(128, 4), 256, 0, st>>>(S.dist_u8, S.mf_cur, S.mf_edges, S.mf_off);
    CK(cudaGetLastError());
    mf_assemble_kernel<<<4, 256, 0, st>>>(S.dist_u8, S.mf_edges, S.mf_off, S.perm);
    CK(cudaGetLastError());

    for (int l = 1; l <= 4; ++l) {
        const uint16_t* P_out = S.perm + size_t(l - 1) * 4096u;
        const uint16_t* P_in  = (l > 1) ? (S.perm + size_t(l - 2) * 4096u) : nullptr;
        repack_w_sw128_perm_kernel<<<dim3(32, 256), 128, 0, st>>>(
            S.raw_w + size_t(l - 1) * (4096u * 4096u), P_out, P_in, S.layers[l].w);
        CK(cudaGetLastError());
        repack_bias_lds128_kernel<<<4, 256, 0, st>>>(
            S.raw_b + size_t(l - 1) * 4096u, P_out, S.layers[l].b);
        CK(cudaGetLastError());
    }

    pack_w5s_perm_kernel<<<16 * 8192 / 256, 256, 0, st>>>(
        S.layers[5].w, S.perm + 3u * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
    CK(cudaGetLastError());
    return 0;
}

// One 202,752-row (or short tail n_tiles % 8 == 0) grid: embed -> L1..L3 -> L4+HEAD into part[g * kGridUnits...].
template<bool Full>
int specialized_grid(int buf, int g, unsigned n_tiles) {
    const unsigned off = unsigned(g) * kGridUnits;
    const unsigned active_rows = Full ? kRows : rows_for_tiles(n_tiles);
#if TPOW_EMBED_V4
    if (S.embed_op[buf].run(S.stream, g * int(kRows), int(active_rows)) != 0) return -1;
#endif
    for (int j = 0; j < 4; ++j) {
        const bool head = (j == 3);
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = S.part[buf] + size_t(off) * 512u;

        // S.launched orders Mid/Side strictly after Main starts (0 S.input_ready event overhead).
        cudaLaunchAttribute attr{};
        attr.id = cudaLaunchAttributeLaunchCompletionEvent;
        attr.val.launchCompletionEvent.event = S.launched;
        cudaLaunchConfig_t cfg{};
        cfg.gridDim = kMainBlocks;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = kSmem;
        cfg.stream = S.stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;

        if (S.use_cluster16) {
            if (head) CK(cudaLaunchKernelEx(&cfg, hidden<2, 8, true, false, Full>,
                S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles));
            else      CK(cudaLaunchKernelEx(&cfg, hidden<2, 8, false, false, Full>,
                S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles));
        } else {
            if (head) CK(cudaLaunchKernelEx(&cfg, hidden<2, 4, true, false, Full>,
                S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles));
            else      CK(cudaLaunchKernelEx(&cfg, hidden<2, 4, false, false, Full>,
                S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles));
        }

#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
        cudaLaunchAttribute mattr{};
        mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
        mattr.val.launchCompletionEvent.event = S.mid_launched;
        cudaLaunchConfig_t mcfg{};
        mcfg.gridDim = kMidBlocks;
        mcfg.blockDim = 384;
        mcfg.dynamicSmemBytes = kSmem;
        mcfg.stream = S.side_mid;
        mcfg.attrs = &mattr;
        mcfg.numAttrs = 1;
        if (head) CK(cudaLaunchKernelEx(&mcfg, hidden<2, 4, true, true, Full>,
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles));
        else      CK(cudaLaunchKernelEx(&mcfg, hidden<2, 4, false, true, Full>,
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        if (head) hidden<kSideM, kSideN, true, false, Full><<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles);
        else      hidden<kSideM, kSideN, false, false, Full><<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, n_tiles);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (int buf = 0; buf < kBuffers; ++buf) {
        for (int g = 0; g < kBundle; ++g) {
            if (S.grid_graph[buf][g]) {
                (void)cudaGraphExecDestroy(S.grid_graph[buf][g]);
                S.grid_graph[buf][g] = nullptr;
            }
        }
    }
    S.has_grid_graphs = false;
}

bool capture_grid_graph(int buf, int g) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = specialized_grid<true>(buf, g, kTilesPerBlock) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    if (!ok || end != cudaSuccess || !graph) {
        if (graph) (void)cudaGraphDestroy(graph);
        (void)cudaGetLastError();
        return false;
    }
    cudaGraphExec_t& ge = S.grid_graph[buf][g];
    ok = cudaGraphInstantiate(&ge, graph, 0) == cudaSuccess;
    (void)cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    destroy_grid_graphs();
    for (int buf = 0; buf < kBuffers; ++buf) {
        for (int g = 0; g < kBundle; ++g) {
            if (!capture_grid_graph(buf, g)) {
                destroy_grid_graphs();
                (void)cudaGetLastError();
                return;
            }
        }
    }
    S.has_grid_graphs = true;
}
#endif

// Hardware Copy-Engine batch prep on S.aux (0 SM kernels -> 0 SM starvation of hidden clusters).
int prepare_batch(const PrgMidstate& x_mid, uint64_t first, unsigned valid, int buf, int hslot, cudaStream_t st) {
#if TPOW_EMBED_V4
    S.h_embed_in[hslot] = {x_mid, first * 32u, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], &S.h_embed_in[hslot], sizeof(tpow_embed_v4::EmbedInput),
                       cudaMemcpyHostToDevice, st));
#endif
    const unsigned full_grids = valid / kGridUnits;
    const unsigned rem = valid % kGridUnits;
    const unsigned padded = full_grids * kGridUnits + (rem ? ((rem + 791u) / 792u) * 792u : 0u);
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf, unsigned valid) {
    for (int g = 0; unsigned(g) * kGridUnits < valid; ++g) {
        const unsigned left = valid - unsigned(g) * kGridUnits;
        if (left < kGridUnits && TPOW_EMBED_V4) {
            static_assert(kTilesPerBlock == 128u && kRows == 202752u);
            const unsigned steps = 8u * ((left + 791u) / 792u);
            if (specialized_grid<false>(buf, g, steps)) return -1;
            continue;
        }
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (specialized_grid<true>(buf, g, kTilesPerBlock)) return -1;
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, cudaStream_t st) {
    head_digest_kernel<<<(valid + kDigestUnits - 1u) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
        dmid, first, valid, S.part[slot % kBuffers], S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.done[slot], st));
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    CK(cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync));
    CK(cudaSetDevice(0));
    int least_prio = 0, greatest_prio = 0;
    CK(cudaDeviceGetStreamPriorityRange(&least_prio, &greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side, cudaStreamNonBlocking, greatest_prio));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
#endif
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4u));
    }
    CK(cudaMalloc(&S.perm, size_t(4) * 4096u * sizeof(uint16_t)));
    CK(cudaMalloc(&S.w5p,  size_t(128) * 4u * 32u * sizeof(uint2)));
    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
#endif
        CK(cudaMalloc(&S.part[buf], kPartBytes));
#if TPOW_AUX_OVERLAP
        CK(cudaEventCreateWithFlags(&S.prepared[buf], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.partials_ready[buf], cudaEventDisableTiming));
#endif
    }
#if TPOW_EMBED_V4
    CK(cudaMallocHost(&S.h_embed_in, 4u * sizeof(tpow_embed_v4::EmbedInput)));
#endif
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));

    // Alias make_model scratch cleanly inside S.act[1] (131.1 MiB << 792 MiB -> 0 extra VRAM / uTLB pages!).
    {
        auto* base_p = reinterpret_cast<uint8_t*>(S.act[1]);
        size_t off = 0;
        auto alloc_alias = [&](size_t bytes) -> uint8_t* {
            off = (off + 255u) & ~size_t(255u);
            uint8_t* ptr = base_p + off;
            off += bytes;
            return ptr;
        };
        S.raw_w    = alloc_alias(size_t(4) * 4096u * 4096u);
        S.dist_u8  = alloc_alias(size_t(4) * 4096u * 4096u);
        S.mf_edges = reinterpret_cast<uint32_t*>(alloc_alias(size_t(4) * kMfMaxEdges * sizeof(uint32_t)));
        S.raw_b    = reinterpret_cast<uint32_t*>(alloc_alias(size_t(4) * 4096u * sizeof(uint32_t)));
        S.ones     = reinterpret_cast<uint16_t*>(alloc_alias(size_t(4) * 4096u * sizeof(uint16_t)));
        S.mf_cnt   = reinterpret_cast<uint32_t*>(alloc_alias(size_t(4) * kMfBuckets * sizeof(uint32_t)));
        S.mf_off   = reinterpret_cast<uint32_t*>(alloc_alias(size_t(4) * (kMfBuckets + 1u) * sizeof(uint32_t)));
        S.mf_cur   = reinterpret_cast<uint32_t*>(alloc_alias(size_t(4) * kMfBuckets * sizeof(uint32_t)));
        if (off > size_t(kRows) * p.d) return -1;
    }

    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16u));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO == 2
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
#endif
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, false, false, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, true,  false, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, false, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, true,  false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, false, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  false, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, false, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  false, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#if TPOW_SIDE_TOPO == 2
    CK(cudaFuncSetAttribute(hidden<2, 4, false, true, true>,             cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  true, true>,             cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, true, false>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  true, false>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif

    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8, false, false, true>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, false, false, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true,  false, true>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true,  false, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, false, false, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, false, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true,  false, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true,  false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
        cudaLaunchConfig_t probe_cfg{};
        probe_cfg.gridDim = kMainBlocks;
        probe_cfg.blockDim = 384;
        probe_cfg.dynamicSmemBytes = kSmem;
        cudaLaunchAttribute probe_attr{};
        probe_attr.id = cudaLaunchAttributeClusterDimension;
        probe_attr.val.clusterDim = {16, 1, 1};
        probe_cfg.attrs = &probe_attr;
        probe_cfg.numAttrs = 1;
        int num_clusters = 0;
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8, false, false, true>, &probe_cfg) == cudaSuccess &&
            num_clusters >= int(kMainBlocks / 16u)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int buf = 0; buf < kBuffers; ++buf) {
            if (S.embed_op[buf].init(int(kRows), int(kBatchUnits) * 16, S.x0[buf],
                                     S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0) return -1;
        }
    }
#endif

    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    PrgMidstate x_mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (prepare_batch(x_mid, 0, kBatchUnits, buf, buf, S.stream)) return -1;
    }
    if (run_grids(0, kBatchUnits) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(x_mid, 0, kBatchUnits, 0, 0, S.stream) || run_grids(0, kBatchUnits)) return -1;
    }
    if (digest_batch(dmid, 0, kBatchUnits, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0][0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
    }
#endif
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    const SeedWords sw = tpow::seed_words(seed);
    const PrgMidstate x_mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);

    const uint64_t n_batches = (n_units + kBatchUnits - 1u) / kBatchUnits;
    auto count = [&](uint64_t b) {
        const uint64_t left = n_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };

#if TPOW_AUX_OVERLAP
    // Prepare Batch 0 input/part via Copy-Engine on S.aux while make_model builds weights on S.stream.
    if (prepare_batch(x_mid, first_unit, count(0), 0, 0, S.aux)) return -1;
#endif
    if (make_model(sw, S.stream)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1u), buf = slot % kBuffers;
            const unsigned valid = count(b);
#if TPOW_AUX_OVERLAP
            CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
            if (prepare_batch(x_mid, first, valid, buf, int(b & 3u), S.stream)) return -1;
#endif
            if (run_grids(buf, valid)) return -1;
#if TPOW_AUX_OVERLAP
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            // FIFO on S.aux: digest(b-1) -> prepare(b+1) -> digest(b).
            // 4-slot pinned S.h_embed_in[(b+1)&3] keeps Copy-Engine DMA 100% race-free.
            if (b + 1u < n_batches &&
                prepare_batch(x_mid, first + kBatchUnits, count(b + 1u), buf ^ 1, int((b + 1u) & 3u), S.aux))
                return -1;
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
#else
            if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
        }
        // Drain one iteration late so host slot b-1 is emitted before digest(b+1) can overwrite it.
        if (b > 0) {
            const uint64_t pb = b - 1u;
            CK(cudaEventSynchronize(S.done[pb & 1u]));
            if (emit(emit_ctx, S.hdig[pb & 1u], count(pb)) != 0) return -1;
        }
    }
    return 0;
}

extern "C" void tpow_free(void) {
#if TPOW_GRID_GRAPHS
    destroy_grid_graphs();
#endif
    for (int l = 0; l < 6; ++l) {
        cudaFree(S.layers[l].w);
        cudaFree(S.layers[l].b);
    }
    // raw_w, dist_u8, mf_edges, raw_b, ones, mf_cnt, mf_off, mf_cur are aliased inside S.act[1].
    cudaFree(S.perm);
    cudaFree(S.w5p);
#if TPOW_EMBED_V4
    if (S.h_embed_in) cudaFreeHost(S.h_embed_in);
#endif
    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_EMBED_V4
        cudaFree(S.x0[buf]);
#endif
        cudaFree(S.part[buf]);
#if TPOW_AUX_OVERLAP
        if (S.prepared[buf]) cudaEventDestroy(S.prepared[buf]);
        if (S.partials_ready[buf]) cudaEventDestroy(S.partials_ready[buf]);
#endif
    }
    for (int i = 0; i < 2; ++i) {
        cudaFree(S.act[i]);
        cudaFreeHost(S.hdig[i]);
        if (S.done[i]) cudaEventDestroy(S.done[i]);
    }
    if (S.side_done) cudaEventDestroy(S.side_done);
    if (S.launched) cudaEventDestroy(S.launched);
#if TPOW_SIDE_TOPO == 2
    if (S.mid_launched) cudaEventDestroy(S.mid_launched);
    if (S.mid_done) cudaEventDestroy(S.mid_done);
    if (S.side_mid) cudaStreamDestroy(S.side_mid);
#endif
    if (S.aux) cudaStreamDestroy(S.aux);
    if (S.side) cudaStreamDestroy(S.side);
    if (S.stream) cudaStreamDestroy(S.stream);
    S = State{};
}
