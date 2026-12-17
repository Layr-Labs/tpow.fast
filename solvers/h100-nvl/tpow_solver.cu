// TPoW-v1 Hopper sm_90a solver (xhigh-t1-v3):
// - Three warpgroups, 192x256x256 single-wave 7xCluster<2,8,1> (112) + 1xCluster<2,4,1> (8) + 6xCluster<1,2,1> (12)
//   (with clean portable Cluster<2,4,1> (112) + 10xCluster<1,2,1> (20) fallback)
// - Balanced 548-strip / 17,536-tile cross-launch 4-strip stationary-W schedule:
//   112 Main CTAs = 133 tiles, 20 Mid+Side CTAs = 132 tiles (eliminating 28 us side lag & 4M padding = 0.028%)
// - t^14 SMEM K-panel reuse (128/132 SMs fixed W + 4 tail CTAs 32/32/34/34 vertical serpentine), 384-row blocked SW128
// - Consumer-only NANOSLEEP.SYNCS, TPOW_K_UNROLL=4 (zero spills, <= 158 regs), gated W5 L2 prefetch, single-elect embed
// - Parallel 4-layer Booth-odd + Sign-weighted BMMA.168256.AND.POPC 4096-channel ordering synced once before Batch 0
// - Zero steady-state S.aux contention: per-batch PRG, cudaMemsetAsync, uploaded CUDA graphs, 106 us head_digest on S.stream
// - BlockingSync (<= 0.02 CPU cores) + CUDA 12.x/13.x versioned driver entry point (cuTensorMapEncodeTiled v12000)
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

#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1       // 1: 192x256x64 embed with resident W0 panels (adapted from e0cda4e7)
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1    // 1: per-grid CUDA graphs (embed + L1..L4/head), direct-launch fallback
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#ifndef TPOW_HEAD_RED
#define TPOW_HEAD_RED 0       // 1: per-element red.global.add (no smem staging, no deferred release)
#endif
#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1    // 1: gated prefetch.global.L2 for W5 slice only on first tile / tail epoch turns
#endif
#ifndef TPOW_HEAD_WGMMA
#define TPOW_HEAD_WGMMA (!TPOW_HEAD_RED) // 1: head via async wgmma m64n32k32 RS (B = swizzled W5 slice bulk-copied to smem)
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif
#ifndef TPOW_USE_MID24
#define TPOW_USE_MID24 1      // 1: 7x<2,8> (112) + 1x<2,4> (8) + 6x<1,2> (12) single-wave topology (-640 MiB/layer)
#endif
#ifndef TPOW_K_UNROLL
#define TPOW_K_UNROLL 4       // 4: optimal on 400W H100 NVL (+1.47 TOPS over 2, 0 spills)
#endif
#ifndef TPOW_BMMA_PERM
#define TPOW_BMMA_PERM 1      // 1: parallel 4-layer BMMA.168256.AND.POPC 4096-channel ordering
#endif
#ifndef TPOW_BMMA_WEIGHTED
#define TPOW_BMMA_WEIGHTED 1  // 1: Booth-odd + Sign-weighted distance (raw8 + odd4 + 2*b7), 0: unweighted raw8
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

// Balanced 548-strip (210,432-row, 17,536-tile) decomposition across 132 SMs:
// - Main grid: 112 blocks x 133 tiles = 14,896 tiles (sg=0,1,2 cols 0..15; sg=3 cols 0..7; strips 0..531)
// - Mid + Side: 20 blocks x 132 tiles =  2,640 tiles:
//   * 112+8+12 mode: 1x Cluster<2,4,1> (8 blocks, sg=3 cols 8..11, 132 tiles) +
//                    6x Cluster<1,2,1> (8 blocks sg=3 cols 12..15 + 4 tail blocks covering strip 531 cols 8..15 & strips 532..547)
//   * 112+0+20 mode: 10x Cluster<1,2,1> (16 blocks sg=3 cols 8..15 + 4 tail blocks, exact same 17,536-tile coverage!)
// Gives 133/132 = 1.0076 tile balance (matching side's ~0.75% per-tile rate) and 319 grids for 2^22 units (0.028% pad).
constexpr int kMainBlocks = 112;
constexpr int kMidBlocks = 8;
constexpr int kSide12Blocks = 12;
constexpr int kSide20Blocks = 20;
constexpr int kMainTilesPerBlock = 133;
constexpr int kSideTilesPerBlock = 132;
constexpr int kStrips = 548;
constexpr int kRows = kStrips * 384;      // 210,432 rows (1,096 x 192-row tiles)
constexpr int kGridUnits = kRows / 16;    // 13,152 units/grid
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * kGridUnits; // 52,608 units/batch
static_assert(kMainBlocks * kMainTilesPerBlock + kSide20Blocks * kSideTilesPerBlock == kStrips * 32);
static_assert(kMainBlocks + kMidBlocks + kSide12Blocks == 132);
static_assert(kRows == 210432 && kRows % 384 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

// Hot 3-operand mbarrier spin for warp-0 producer empty[] waits (zero TMA wakeup latency).
__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

// Consumer-only hardware-sleeping wait (compiles to NANOSLEEP.SYNCS) for ready[] / hbar.
__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    // K-major, 128 B swizzle, eight rows between core matrices. Offsets in units of 16 B.
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

template<size_t... I>
__device__ __forceinline__ void mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
    if constexpr (sizeof...(I) == 128) MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
    else MMA_64x32x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Tail serpentine coordinate map for the 4 tail CTAs (132 tiles = 32 + 32 + 34 + 34):
// - Epoch 0 (it 0..31,  cols 0..3):   rt 1064..1095 (strips 532..547 ascending)
// - Epoch 1 (it 32..63, cols 4..7):   rt 1095..1064 (strips 547..532 descending; turn at it=32)
// - Epoch 2 (it 64..97, cols 8..11):  rt 1064..1095, then 1063, 1062 (strip 531; turn at it=64)
// - Epoch 3 (it 98..131, cols 12..15): rt 1062..1095 (strip 531 + strips 532..547 ascending; turn at it=98)
// All 3 serpentine turns (32, 64, 98) are even, preserving exact t^14 SMEM slot parity for reuse_x!
__device__ __forceinline__ void tail_coord(unsigned it, unsigned& epoch, unsigned& rem, unsigned& rt) {
    if (it < 64u) {
        epoch = it >> 5;
        rem = it & 31u;
        rt = 1064u + ((epoch & 1u) ? (31u - rem) : rem);
    } else if (it < 98u) {
        epoch = 2u;
        rem = it - 64u;
        rt = (rem < 32u) ? (1064u + rem) : (1095u - rem);
    } else {
        epoch = 3u;
        rem = it - 98u;
        rt = 1062u + rem;
    }
}

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = 1376256;

// Register-tight epilogue (matches 65efaf4's zero-spill allocation) with 384-row blocked SW128 stores.
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, unsigned strip, unsigned row_half, unsigned col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const unsigned tid = threadIdx.x;
    const unsigned r = row_half + (tid >> 5) * 16u + ((tid & 31u) >> 2);
    const unsigned lane = tid & 3u;
    #pragma unroll
    for (unsigned g = 0; g < 4u; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (unsigned j = 0; j < 8u; ++j) {
            uint2 b = (Preload && g == 0u && j < 4u) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64u + j * 8u + lane * 2u);
            #pragma unroll
            for (unsigned i = 0; i < 2u; ++i) {
                const unsigned a = g * 32u + j * 4u + i * 2u;
                v[i][j * 2u]     = c[a]     * tpow::Q_MUL + b.x;
                v[i][j * 2u + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                if constexpr (Preload) {
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a])     : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
                }
            }
        }
        #pragma unroll
        for (unsigned i = 0; i < 2u; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            const unsigned channel = col + g * 64u;
            const size_t panel_row = size_t(strip) * 12288u + size_t(channel >> 7) * 384u + size_t(r + 8u * i);
            int8_t* dst = y + panel_row * 128u + (((channel & 127u) + (lane << 4)) ^ ((r & 7u) << 4));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

// K=64 embed fallback.
__global__ void __launch_bounds__(128) embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                             const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    __shared__ __align__(1024) unsigned char storage[(64 + 256) * 64];
    unsigned base = __cvta_generic_to_shared(storage);
    unsigned tid = threadIdx.x;
    unsigned row = (blockIdx.x >> 4) * 64u;
    unsigned col = (blockIdx.x & 15u) * 256u;
    unsigned offset = 16u * tid;
    unsigned swizzled = offset ^ ((offset >> 3) & 48u);
    #pragma unroll
    for (unsigned i = 0; i < 10u; ++i) {
        const int8_t* src = i < 2u ? x + size_t(row) * 64u + i * 2048u : w + size_t(col) * 64u + (i - 2u) * 2048u;
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                     :: "r"(base + swizzled + i * 2048u), "l"(src + offset) : "memory");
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
    epilogue(c, row / 384u, row % 384u, col, bias + col, y);
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kPanelBytes = (192 + 256) * 128;
constexpr int kStageBytes = kPanelBytes * 2;
constexpr unsigned kXStageBytes = 2u * 192u * 128u; // 49,152 B
constexpr unsigned kWStageBytes = 2u * 256u * 128u; // 65,536 B
static_assert(kXStageBytes + kWStageBytes == unsigned(kStageBytes));
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kBiasBytes = 256 * sizeof(uint32_t);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;   // Shared W5 slice arrival
constexpr int kSmem = kHeadBarOffset + 32;


__device__ __forceinline__ void mma16832(uint32_t* d, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                                         uint2 b) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 "
                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b.x), "r"(b.y));
#else
    (void)d; (void)a0; (void)a1; (void)a2; (void)a3; (void)b;
#endif
}

__device__ __forceinline__ void head_epilogue(uint32_t* c, int row, int col, const uint32_t* bias,
                                              const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                              unsigned stage) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    const uint2* wp = w5p + size_t(col / 32) * 128 + lane;
    uint32_t h[16];
    #pragma unroll
    for (auto& v : h) v = 0;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
            }
        }
        uint32_t a0 = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        uint32_t a1 = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        uint32_t a2 = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        uint32_t a3 = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
        #pragma unroll
        for (int n = 0; n < 4; ++n) mma16832(h + 4 * n, a0, a1, a2, a3, __ldg(wp + (kc * 4 + n) * 32));
    }
#if TPOW_HEAD_RED
    (void)stage;
    {
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
        #pragma unroll
        for (int n = 0; n < 4; ++n) {
            #pragma unroll
            for (int e = 0; e < 4; ++e) {
                asm volatile("red.global.add.u32 [%0], %1;" :: "l"(dst + (n * 32 + lane) * 4 + e), "r"(h[4 * n + e]) : "memory");
            }
        }
    }
    return;
#endif
    const unsigned slab = stage + warp * 2048;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    __syncwarp();
    if (lane == 0) {
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 2048;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}

// wgmma variant: Panel-0 W and Panel-1 W in stage 1 remain untouched so reuse_w on next tile t=0,1 is valid.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, unsigned row, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, unsigned parity, unsigned wg) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u, t = lane & 3u, warp = tid >> 5;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2u);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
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
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    wait_stage(hbar, int(parity));
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], descriptor(bsm + (kc / 4) * 4096 + (kc % 4) * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    const unsigned slab = stage + warp * 2048u;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32u + lane) * 16u), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1u) : "memory");
    if ((tid & 127u) == 0u) {
        uint32_t* dst = part + size_t((row + warp * 16u) >> 4) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}

// MODE:
//   0: Main 112 blocks (7x<2,8> or portable 14x<2,4>), 133 tiles/block (sg=0,1,2 cols 0..15; sg=3 cols 0..7)
//   1: Mid    8 blocks (1x<2,4>),                     132 tiles/block (sg=3 cols 8..11)
//   2: Side  12 blocks (6x<1,2>),                     132 tiles/block (cid 0..3: sg=3 cols 12..15; cid 4..5: tail)
//   3: Side  20 blocks (10x<1,2> fallback),           132 tiles/block (cid 0..7: sg=3 cols 8..15; cid 8..9: tail)
template<int M, int N, bool HEAD = false, int MODE = 0>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((MODE == 0 && M == 2 && (N == 4 || N == 8)) ||
                  (MODE == 1 && M == 2 && N == 4) ||
                  ((MODE == 2 || MODE == 3) && M == 1 && N == 2));
    constexpr unsigned kTiles = (MODE == 0) ? unsigned(kMainTilesPerBlock) : unsigned(kSideTilesPerBlock);
    constexpr unsigned kTailCid = (MODE == 2) ? 4u : 8u;
    constexpr unsigned kS3BaseCt = (MODE == 2) ? 12u : 8u;
    constexpr unsigned kXPart = 48u;
    constexpr int consumers = M + N - 1;
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes;
    const unsigned empty = ready + 8u * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);

    if (tid == 0u) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8u));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8u), "r"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    // Preload fixed bias (128/132 SMs) or epochs 0 & 1 bias (4 tail SMs) once at startup.
    if (tid < 256u) {
        const unsigned cid = blockIdx.x / unsigned(M * N);
        const unsigned c = (M == 1) ? (blockIdx.x & 1u) : ((blockIdx.x / unsigned(M)) % unsigned(N));
        if constexpr (MODE == 0) {
            const unsigned fixed_col = ((cid % (16u / unsigned(N))) * unsigned(N) + c) * 256u;
            cached[tid] = bias[fixed_col + tid];
        } else if constexpr (MODE == 1) {
            const unsigned fixed_col = (8u + c) * 256u;
            cached[tid] = bias[fixed_col + tid];
        } else {
            if (cid >= kTailCid) {
                const unsigned p_loc = cid - kTailCid;
                cached[tid]        = bias[(p_loc * 2u + c) * 256u + tid];
                cached[256u + tid] = bias[(4u + p_loc * 2u + c) * 256u + tid];
            } else {
                const unsigned fixed_col = (kS3BaseCt + (cid >> 1) * 2u + c) * 256u;
                cached[tid] = bias[fixed_col + tid];
            }
        }
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    __syncthreads();

    // Minimal hoisted state (wg, single peer_empty0 sentinel, elected) -> zero spills!
    const unsigned wg = __shfl_sync(0xffffffffu, tid >> 7, 0);
    unsigned peer_empty0 = 0u;
    if (tid < unsigned(M * N)) {
        const unsigned r = (M == 1) ? 0u : (blockIdx.x % unsigned(M));
        const unsigned c = (M == 1) ? (blockIdx.x & 1u) : ((blockIdx.x / unsigned(M)) % unsigned(N));
        if ((M == 1) || (tid % unsigned(M) == r) || (tid / unsigned(M) == c)) {
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_empty0) : "r"(empty), "r"(tid));
        }
    }

    auto release_slot = [&](unsigned s) {
        if ((tid & 127u) >= 32u) return;
        const unsigned gate = 6u + s;
        if (tid >= 128u) {
            asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
            return;
        }
        asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
        if (peer_empty0 != 0u) {
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer_empty0 + s * 8u) : "memory");
        }
    };

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));

    auto issue = [&](unsigned it, unsigned tt) {
        if (tid < 32u && elected && it < kTiles) {
            const unsigned cid = blockIdx.x / unsigned(M * N);
            const unsigned r = (M == 1) ? 0u : (blockIdx.x % unsigned(M));
            const unsigned c = (M == 1) ? (blockIdx.x & 1u) : ((blockIdx.x / unsigned(M)) % unsigned(N));

            unsigned strip, row_half, col, k_phase;
            bool reuse_w = false, reuse_x = false, fetch_bias = false;
            unsigned bias_dst = 0u, bias_col = 0u;

            if constexpr (MODE == 0) {
                const unsigned sg = cid / (16u / unsigned(N));
                strip = it * 4u + sg;
                row_half = r * 192u;
                col = ((cid % (16u / unsigned(N))) * unsigned(N) + c) * 256u;
                k_phase = (sg * 4u) & 15u;
                reuse_w = (it > 0u) && (tt < 2u);
            } else if constexpr (MODE == 1) {
                strip = it * 4u + 3u;
                row_half = r * 192u;
                col = (8u + c) * 256u;
                k_phase = 12u;
                reuse_w = (it > 0u) && (tt < 2u);
            } else {
                if (cid >= kTailCid) {
                    const unsigned p_loc = cid - kTailCid;
                    unsigned epoch, rem, rt;
                    tail_coord(it, epoch, rem, rt);
                    strip = rt >> 1;
                    row_half = (rt & 1u) * 192u;
                    col = (epoch * 4u + p_loc * 2u + c) * 256u;
                    k_phase = 0u;
                    reuse_w = (rem > 0u) && (tt < 2u);
                    reuse_x = (rem == 0u) && (epoch > 0u) && (HEAD ? (tt == 0u) : (tt < 2u));
                    if (tt == 2u && (it == 33u || it == 65u)) {
                        fetch_bias = true;
                        const unsigned next_ep = (it == 33u) ? 2u : 3u;
                        bias_dst = unsigned(__cvta_generic_to_shared(cached + (next_ep & 1u) * 256u));
                        bias_col = (next_ep * 4u + p_loc * 2u + c) * 256u;
                    }
                } else {
                    strip = it * 4u + 3u;
                    row_half = (cid & 1u) * 192u;
                    col = (kS3BaseCt + (cid >> 1) * 2u + c) * 256u;
                    k_phase = 12u;
                    reuse_w = (it > 0u) && (tt < 2u);
                }
            }

            const unsigned s = tt & 1u;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8u * s;
            if (it > 0u || tt >= unsigned(kStages)) {
                wait_empty(empty + 8u * s, 1 ^ int((tt >> 1) & 1u));
            }
            const unsigned tx_bytes = (reuse_x ? 0u : kXStageBytes) +
                                      (reuse_w ? 0u : kWStageBytes) +
                                      (fetch_bias ? unsigned(kBiasBytes) : 0u);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx_bytes) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(bias_dst), "l"(bias + bias_col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned k_idx = (it & 1u) ? (tt ^ 14u) : tt;
            const unsigned panel = ((k_phase + k_idx) & 15u) << 1;

            if (!reuse_x) {
                uint64_t act_policy;
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(act_policy));
                const int8_t* input = x + ((size_t(strip) * 12288u + size_t(panel) * 384u) + size_t(row_half)) * 128u;
                if constexpr (M == 1) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3, %4;"
                                 :: "r"(dst + c * kPanelBytes), "l"(input + size_t(c) * 384u * 128u),
                                    "r"(bar), "h"(uint16_t(0x3u)), "l"(act_policy) : "memory");
                } else {
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                    #pragma unroll
                    for (unsigned slice = c; slice < 8u; slice += unsigned(N)) {
                        const unsigned half = slice >> 2, offset = (slice & 3u) * kXPart;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 6144, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset * 128u),
                                        "l"(input + (size_t(half) * 384u + size_t(offset)) * 128u), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(act_policy) : "memory");
                    }
                }
            }
            if (!reuse_w) {
                uint64_t w_policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w_policy));
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2u; ++p) {
                        const int8_t* src = w + (size_t(panel + p) * 4096u + size_t(col)) * 128u;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes + 192u * 128u), "l"(src), "r"(bar),
                                        "l"(w_policy) : "memory");
                    }
                } else {
                    const int8_t* src = w + (size_t(panel + r) * 4096u + size_t(col)) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst + r * kPanelBytes + 192u * 128u), "l"(src), "r"(bar),
                                    "h"(uint16_t(((1u << M) - 1u) << (M * c))), "l"(w_policy) : "memory");
                }
            }
        }
    };
    issue(0u, 0u);

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;

    for (unsigned iter = 0; iter < kTiles; ++iter) {
        const unsigned cid = blockIdx.x / unsigned(M * N);
        const uint32_t* tile_bias = cached;
        if constexpr (MODE >= 2) {
            if (cid >= kTailCid) {
                unsigned ep = (iter < 64u) ? (iter >> 5) : ((iter < 98u) ? 2u : 3u);
                tile_bias = cached + (ep & 1u) * 256u;
            }
        }

        uint32_t c_acc[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c_acc[i] = HEAD ? kOffset : next[i];
        uint2 first_bias[4]{};

        const uint32_t low = (base >> 4) + (1u << 16);
        const uint32_t ax = low + wg * (64u * 8u);
        const uint32_t bw = low + 192u * 8u;
        constexpr uint64_t high = (1ull << 62) | (64ull << 32);

        #if TPOW_K_UNROLL == 4
        #pragma unroll 4
#else
        #pragma unroll 2
#endif
        for (unsigned t = 0; t < 16u; ++t) {
            const unsigned s = t & 1u;
            issue((t == 15u) ? (iter + 1u) : iter, (t + 1u) & 15u);
            wait_stage(ready + 8u * s, int((t >> 1) & 1u));
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == 15u && wg == 1u) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c_acc) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const unsigned slab = (s * unsigned(kStageBytes) + unsigned(i) * unsigned(kPanelBytes)) >> 4;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high | (ax + slab + unsigned(j * 2)), high | (bw + slab + unsigned(j * 2)),
                        c_acc, true, std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            if (t == 15u && wg == 2u) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (!HEAD && t == 15u) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3u) * 2u);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c_acc) cute::warpgroup_fence_operand(v);
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if (!HEAD || TPOW_HEAD_RED || t != 15u) release_slot(s);
#if TPOW_HEAD_WGMMA
            // WG 2 lends its retired A slab to all three groups until stage release.
            if (HEAD && t == 15u && wg == 2u) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1u) : "memory");
            if (HEAD && t == 15u && tid == 256u) {
                const unsigned c = (M == 1) ? (blockIdx.x & 1u) : ((blockIdx.x / unsigned(M)) % unsigned(N));
                unsigned ct;
                if constexpr (MODE == 0) {
                    ct = (cid % (16u / unsigned(N))) * unsigned(N) + c;
                } else if constexpr (MODE == 1) {
                    ct = 8u + c;
                } else if (cid >= kTailCid) {
                    const unsigned ep = (iter < 64u) ? (iter >> 5) : ((iter < 98u) ? 2u : 3u);
                    ct = ep * 4u + (cid - kTailCid) * 2u + c;
                } else {
                    ct = kS3BaseCt + (cid >> 1) * 2u + c;
                }
                const unsigned hb = base + kHeadBarOffset;
                uint64_t w5_pol;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w5_pol));
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1], 8192, [%2], %3;"
                             :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
                                "l"(reinterpret_cast<const char*>(w5p) + size_t(ct) * 8192u), "r"(hb),
                                "l"(w5_pol) : "memory");
            }
#endif
#if TPOW_W5_PREFETCH
            // Gated L2 prefetch: only on first tile (or tail epoch turns), eliminating 99.15% of redundant prefetches.
            if (HEAD && t == 12u && tid < 64u) {
                const bool need_pf = (MODE >= 2 && cid >= kTailCid)
                    ? (iter == 0u || iter == 32u || iter == 64u || iter == 98u)
                    : (iter == 0u);
                if (need_pf) {
                    const unsigned c = (M == 1) ? (blockIdx.x & 1u) : ((blockIdx.x / unsigned(M)) % unsigned(N));
                    unsigned ct;
                    if constexpr (MODE == 0) {
                        ct = (cid % (16u / unsigned(N))) * unsigned(N) + c;
                    } else if constexpr (MODE == 1) {
                        ct = 8u + c;
                    } else if (cid >= kTailCid) {
                        const unsigned ep = (iter < 64u) ? (iter >> 5) : ((iter < 98u) ? 2u : 3u);
                        ct = ep * 4u + (cid - kTailCid) * 2u + c;
                    } else {
                        ct = kS3BaseCt + (cid >> 1) * 2u + c;
                    }
                    const char* pf = reinterpret_cast<const char*>(w5p) + size_t(ct) * 8192u + tid * 128u;
                    asm volatile("prefetch.global.L2 [%0];" :: "l"(pf));
                }
            }
#endif
        }

        // Compute strip, row_half, col ONLY after K-loop finishes so they stay out of K-loop register pressure!
        const unsigned c = (M == 1) ? (blockIdx.x & 1u) : ((blockIdx.x / unsigned(M)) % unsigned(N));
        unsigned strip, row_half, col;
        if constexpr (MODE == 0) {
            strip = iter * 4u + (cid / (16u / unsigned(N)));
            row_half = (blockIdx.x % unsigned(M)) * 192u;
            col = ((cid % (16u / unsigned(N))) * unsigned(N) + c) * 256u;
        } else if constexpr (MODE == 1) {
            strip = iter * 4u + 3u;
            row_half = (blockIdx.x % unsigned(M)) * 192u;
            col = (8u + c) * 256u;
        } else {
            if (cid >= kTailCid) {
                unsigned epoch, rem, rt;
                tail_coord(iter, epoch, rem, rt);
                strip = rt >> 1;
                row_half = (rt & 1u) * 192u;
                col = (epoch * 4u + (cid - kTailCid) * 2u + c) * 256u;
            } else {
                strip = iter * 4u + 3u;
                row_half = (cid & 1u) * 192u;
                col = (kS3BaseCt + (cid >> 1) * 2u + c) * 256u;
            }
        }

        if constexpr (HEAD) {
            const unsigned row = strip * 384u + row_half;
#if TPOW_HEAD_WGMMA
            head_epilogue_wg(c_acc, row, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1u, wg);
#else
            head_epilogue(c_acc, int(row), int(col), tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1u) : "memory");
#endif
            if (!TPOW_HEAD_RED) release_slot(1u);
        } else {
            epilogue<true>(c_acc, strip, row_half, col, tile_bias, y, first_bias, next);
        }
    }
    if constexpr (HEAD) {
        if ((tid & 31u) == 0u) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// Pack natural row-major W5[32][4096] into m16n8k32 B fragments, un-permuting input channel k via perm4[k].
__global__ void __launch_bounds__(128)
pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ perm4, uint2* __restrict__ w5p) {
    uint32_t idx = blockIdx.x * blockDim.x + threadIdx.x;
    uint32_t lane = idx & 31u, n8 = (idx >> 5) & 3u, k32 = idx >> 7;
    uint32_t t = lane & 3u;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8u + (lane >> 2)) * 4096u;
    auto ld = [&](uint32_t off) -> uint32_t {
        uint32_t k = k32 * 32u + off;
        return r[perm4 ? uint32_t(perm4[k]) : k];
    };
    uint32_t b0 = ld(2u * t) | (ld(2u * t + 1u) << 8) | (ld(8u + 2u * t) << 16) | (ld(9u + 2u * t) << 24);
    uint32_t b1 = ld(16u + 2u * t) | (ld(17u + 2u * t) << 8) | (ld(24u + 2u * t) << 16) | (ld(25u + 2u * t) << 24);
    w5p[idx] = make_uint2(b0, b1);
}

// Swizzled W5 slices for wgmma head: w5s[tile16][panel q][n][128 B SW128], un-permuted by perm4.
__global__ void __launch_bounds__(256)
pack_w5s_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ perm4, uint8_t* __restrict__ w5s) {
    uint32_t idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    uint32_t tile = idx >> 13, q = (idx >> 12) & 1u, phys = idx & 4095u;
    uint32_t n = phys >> 7, o = ((((phys >> 4) & 7u) ^ (n & 7u)) << 4) | (phys & 15u);
    uint32_t kc = 4u * q + (o >> 5), vk = o & 31u, m = vk & 15u, b = m & 3u;
    uint32_t lc = (vk & 16u) + 8u * (b >> 1) + 2u * (m >> 2) + (b & 1u);
    uint32_t k = tile * 256u + kc * 32u + lc;
    uint32_t src_k = perm4 ? uint32_t(perm4[k]) : k;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + src_k];
}

// Blazing 106 us head_digest_kernel (exact 65efaf4 structure, 40 regs, high occupancy).
constexpr int kDigestUnits = 64;
__global__ void __launch_bounds__(kDigestUnits)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    __shared__ uint32_t sy[kDigestUnits][129];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    const uint32_t cnt = units - u0 < kDigestUnits ? units - u0 : kDigestUnits;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0) * 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestUnits) {
        uint4 v = src[i];
        uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
        uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
        uint32_t bx = sb[colx], by = sb[colx + 1];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[(g * 32 + colx) / 2] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
        y[((g + 8) * 32 + colx) / 2] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
    }
    __syncthreads();
    if (uint32_t(tid) < cnt) {
        uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

// Fast 32-register PRG fill kernel (exact 65efaf4 structure with __byte_perm bswap + linear_w option).
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out, bool linear_w) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    uint64_t counter = blk;
    if (!linear_w && stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        counter = (blk / 4 % 4096) * 128 + (blk / (4 * 4096)) * 4 + blk % 4;
    }
    tpow::prg_block_mid(mid, first_block + counter, w);
    #pragma unroll
    for (auto& v : w) v = __byte_perm(v, 0u, 0x0123u);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    if (!linear_w && stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        uint32_t packed[8];
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            packed[4 * i]     = __byte_perm(w[i],     w[2 + i], 0x5410);
            packed[4 * i + 1] = __byte_perm(w[4 + i], w[6 + i], 0x5410);
            packed[4 * i + 2] = __byte_perm(w[i],     w[2 + i], 0x7632);
            packed[4 * i + 3] = __byte_perm(w[4 + i], w[6 + i], 0x7632);
        }
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            uint2 z = make_uint2(packed[2 * i], packed[2 * i + 1]);
            // SW128 XORs the 16-byte vector index by the row modulo eight.
            uint64_t addr = ((off & ~uint64_t(63)) + 16 * i) ^ ((off >> 3) & 112);
            reinterpret_cast<uint2*>(out + addr)[blk & 1] = z;
        }
        return;
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// ── Parallel 4-layer Booth-odd + Sign-weighted BMMA.168256.AND.POPC ordering ──

__device__ __forceinline__ void bmma168256(uint32_t* d, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                                           uint32_t b0, uint32_t b1) {
#if defined(__CUDA_ARCH__) && __CUDA_ARCH__ >= 800
    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    (void)d; (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
#endif
}

// Grid: (512, 4), Block: 256 (8 warps = 8 rows per CTA, all 4 hidden layers W1..W4 in parallel).
__global__ void __launch_bounds__(256)
row_popc4_kernel(const int8_t* __restrict__ w_raw_all, uint16_t* __restrict__ popc_all) {
    const uint32_t layer = blockIdx.y;
    const uint32_t row = blockIdx.x * 8u + (threadIdx.x >> 5);
    const uint32_t lane = threadIdx.x & 31u;
    const uint32_t* row_u32 = reinterpret_cast<const uint32_t*>(
        w_raw_all + (size_t(layer) * 4096u + size_t(row)) * 4096u);
    uint32_t sum = 0u;
    for (uint32_t i = lane; i < 1024u; i += 32u) {
        uint32_t v = row_u32[i];
#if TPOW_BMMA_WEIGHTED
        sum += __popc(v) + __popc(v & 0xAAAAAAAAu) + 2u * __popc(v & 0x80808080u);
#else
        sum += __popc(v);
#endif
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) sum += __shfl_xor_sync(0xffffffffu, sum, off);
    if (lane == 0u) popc_all[layer * 4096u + row] = uint16_t(sum);
}

// Grid: (528, 4), Block: 256. Computes exact upper-triangle 128x128 weighted Hamming tiles across all 4 layers
// via native BMMA.168256.AND.POPC using in-place bitwise subset cascade (raw8 -> odd4 -> 2x sign, 0 extra regs)
// and writes BOTH upper and transposed lower tiles with 100% coalesced 16-byte uint4 stores through SMEM.
__global__ void __launch_bounds__(256)
bmma_dist4096_4_kernel(const int8_t* __restrict__ w_raw_all,
                       const uint16_t* __restrict__ popc_all,
                       uint16_t* __restrict__ dist_all) {
    __shared__ __align__(16) union {
        struct {
            uint32_t sA[2][128][20];
            uint32_t sB[2][128][20];
        } ab;
        uint16_t tile[128][136];
    } sm;
    __shared__ uint16_t popA[128], popB[128];

    const uint32_t layer = blockIdx.y;
    const int8_t* w_raw = w_raw_all + size_t(layer) * 4096u * 4096u;
    const uint16_t* popc = popc_all + size_t(layer) * 4096u;
    uint16_t* dist = dist_all + size_t(layer) * 4096u * 4096u;

    uint32_t bx = 0u, rem = blockIdx.x;
    while (rem >= 32u - bx) { rem -= 32u - bx; ++bx; }
    const uint32_t by = bx + rem;
    const uint32_t tid = threadIdx.x;
    const uint32_t warp = tid >> 5, lane = tid & 31u;
    const uint32_t warp_r = warp >> 2, warp_c = warp & 3u;
    const uint32_t gid = lane >> 2, t = lane & 3u;

    auto issue_chunk = [&](uint32_t chunk, uint32_t st) {
        const uint32_t lr = tid >> 2;
        const uint32_t lc = (tid & 3u) * 16u;
        const uint32_t woff = (tid & 3u) * 4u;
        #pragma unroll
        for (uint32_t h = 0; h < 2u; ++h) {
            uint32_t row = lr + h * 64u;
            const void* srcA = w_raw + size_t(bx * 128u + row) * 4096u + chunk * 64u + lc;
            const void* srcB = w_raw + size_t(by * 128u + row) * 4096u + chunk * 64u + lc;
            uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ab.sA[st][row][woff]));
            uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ab.sB[st][row][woff]));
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
                    bmma168256(acc[m][n], a[m][0], a[m][1], a[m][2], a[m][3], b[n][0], b[n][1]);
#if TPOW_BMMA_WEIGHTED
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m) {
                a[m][0] &= 0xAAAAAAAAu; a[m][1] &= 0xAAAAAAAAu;
                a[m][2] &= 0xAAAAAAAAu; a[m][3] &= 0xAAAAAAAAu;
            }
            #pragma unroll
            for (uint32_t n = 0u; n < 4u; ++n) {
                b[n][0] &= 0xAAAAAAAAu; b[n][1] &= 0xAAAAAAAAu;
            }
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m)
                #pragma unroll
                for (uint32_t n = 0u; n < 4u; ++n)
                    bmma168256(acc[m][n], a[m][0], a[m][1], a[m][2], a[m][3], b[n][0], b[n][1]);
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m) {
                a[m][0] &= 0x80808080u; a[m][1] &= 0x80808080u;
                a[m][2] &= 0x80808080u; a[m][3] &= 0x80808080u;
            }
            #pragma unroll
            for (uint32_t n = 0u; n < 4u; ++n) {
                b[n][0] &= 0x80808080u; b[n][1] &= 0x80808080u;
            }
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m)
                #pragma unroll
                for (uint32_t n = 0u; n < 4u; ++n) {
                    bmma168256(acc[m][n], a[m][0], a[m][1], a[m][2], a[m][3], b[n][0], b[n][1]);
                    bmma168256(acc[m][n], a[m][0], a[m][1], a[m][2], a[m][3], b[n][0], b[n][1]);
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

    #pragma unroll
    for (uint32_t m = 0u; m < 4u; ++m) {
        const uint32_t r0 = warp_r * 64u + m * 16u + gid;
        const uint32_t r1 = r0 + 8u;
        const uint32_t pA0 = popA[r0], pA1 = popA[r1];
        #pragma unroll
        for (uint32_t n = 0u; n < 4u; ++n) {
            const uint32_t c0 = warp_c * 32u + n * 8u + t * 2u;
            const uint32_t pB0 = popB[c0], pB1 = popB[c0 + 1u];
            sm.tile[r0][c0]      = uint16_t(pA0 + pB0 - 2u * acc[m][n][0]);
            sm.tile[r0][c0 + 1u] = uint16_t(pA0 + pB1 - 2u * acc[m][n][1]);
            sm.tile[r1][c0]      = uint16_t(pA1 + pB0 - 2u * acc[m][n][2]);
            sm.tile[r1][c0 + 1u] = uint16_t(pA1 + pB1 - 2u * acc[m][n][3]);
        }
    }
    __syncthreads();

    const uint32_t col8 = (tid & 15u) * 8u;
    const uint32_t row0 = tid >> 4;
    #pragma unroll
    for (uint32_t s = 0u; s < 8u; ++s) {
        const uint32_t rr = row0 + s * 16u;
        uint4 v = *reinterpret_cast<const uint4*>(&sm.tile[rr][col8]);
        *reinterpret_cast<uint4*>(&dist[size_t(bx * 128u + rr) * 4096u + by * 128u + col8]) = v;
    }
    if (bx != by) {
        #pragma unroll
        for (uint32_t s = 0u; s < 8u; ++s) {
            const uint32_t rr = row0 + s * 16u;
            uint32_t w0 = uint32_t(sm.tile[col8 + 0u][rr]) | (uint32_t(sm.tile[col8 + 1u][rr]) << 16);
            uint32_t w1 = uint32_t(sm.tile[col8 + 2u][rr]) | (uint32_t(sm.tile[col8 + 3u][rr]) << 16);
            uint32_t w2 = uint32_t(sm.tile[col8 + 4u][rr]) | (uint32_t(sm.tile[col8 + 5u][rr]) << 16);
            uint32_t w3 = uint32_t(sm.tile[col8 + 6u][rr]) | (uint32_t(sm.tile[col8 + 7u][rr]) << 16);
            *reinterpret_cast<uint4*>(&dist[size_t(by * 128u + rr) * 4096u + bx * 128u + col8]) =
                make_uint4(w0, w1, w2, w3);
        }
    }
}

// Grid: 4, Block: 512 (4 SMs walk P_1..P_4 concurrently, 1 barrier/step + 4-tuple swaps).
__global__ void __launch_bounds__(512)
chain4096_4_kernel(const uint16_t* __restrict__ dist_all, uint16_t* __restrict__ perm_all) {
    __shared__ uint16_t s_perm[4096];
    __shared__ uint32_t s_best[2][16];
    const uint32_t layer = blockIdx.x;
    const uint16_t* dist = dist_all + size_t(layer) * 4096u * 4096u;
    uint16_t* perm = perm_all + size_t(layer) * 4096u;
    const uint32_t tid = threadIdx.x;
    const uint32_t warp = tid >> 5, lane = tid & 31u;

    uint8_t vis_mask = (tid == 0u) ? 1u : 0u;
    uint32_t cur = 0u;
    if (tid == 0u) s_perm[0] = 0u;

    for (uint32_t step = 1u; step < 4096u; ++step) {
        const uint16_t* row = dist + size_t(cur) * 4096u;
        uint32_t best = 0xFFFFFFFFu;
        #pragma unroll
        for (uint32_t k = 0u; k < 8u; ++k) {
            if ((vis_mask & (1u << k)) == 0u) {
                uint32_t v = tid + k * 512u;
                uint32_t cand = (uint32_t(row[v]) << 16) | v;
                if (cand < best) best = cand;
            }
        }
        #pragma unroll
        for (int off = 16; off > 0; off >>= 1) {
            uint32_t o = __shfl_xor_sync(0xffffffffu, best, off);
            if (o < best) best = o;
        }
        const uint32_t buf = step & 1u;
        if (lane == 0u) s_best[buf][warp] = best;
        __syncthreads();

        uint32_t wb = (lane < 16u) ? s_best[buf][lane] : 0xFFFFFFFFu;
        #pragma unroll
        for (int off = 8; off > 0; off >>= 1) {
            uint32_t o = __shfl_xor_sync(0xffffffffu, wb, off);
            if (o < wb) wb = o;
        }
        const uint32_t w = __shfl_sync(0xffffffffu, wb, 0) & 0xFFFFu;
        cur = w;
        if ((w & 511u) == tid) vis_mask |= uint8_t(1u << (w >> 9));
        if (tid == 0u) s_perm[step] = uint16_t(w);
    }
    __syncthreads();

    static constexpr uint8_t kP24[24][4] = {
        {0,1,2,3},{0,1,3,2},{0,2,1,3},{0,2,3,1},{0,3,1,2},{0,3,2,1},
        {1,0,2,3},{1,0,3,2},{1,2,0,3},{1,2,3,0},{1,3,0,2},{1,3,2,0},
        {2,0,1,3},{2,0,3,1},{2,1,0,3},{2,1,3,0},{2,3,0,1},{2,3,1,0},
        {3,0,1,2},{3,0,2,1},{3,1,0,2},{3,1,2,0},{3,2,0,1},{3,2,1,0}
    };

    static constexpr uint32_t kStepW[4] = {1u, 3u, 5u, 7u};
    for (uint32_t pass = 0u; pass < 4u; ++pass) {
        if (tid < 341u) {
            const uint32_t off = pass % 3u;
            const uint32_t sw = kStepW[pass];
            uint32_t c[4], L[4], R[4], v[4];
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m) {
                uint32_t w = ((tid * 4u + m) * sw) % 1364u;
                uint32_t cm = off + 3u * w + 1u;
                c[m] = cm;
                L[m] = s_perm[cm - 1u];
                R[m] = s_perm[cm + 1u];
                v[m] = s_perm[cm];
            }
            uint32_t c4[4][4];
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m) {
                #pragma unroll
                for (uint32_t q = 0u; q < 4u; ++q) {
                    c4[m][q] = uint32_t(dist[size_t(L[m]) * 4096u + v[q]]) +
                               uint32_t(dist[size_t(v[q]) * 4096u + R[m]]);
                }
            }
            uint32_t best_cost = c4[0][0] + c4[1][1] + c4[2][2] + c4[3][3];
            uint32_t best_p = 0u;
            for (uint32_t p = 1u; p < 24u; ++p) {
                uint32_t cost = c4[0][kP24[p][0]] + c4[1][kP24[p][1]] +
                                c4[2][kP24[p][2]] + c4[3][kP24[p][3]];
                if (cost < best_cost) { best_cost = cost; best_p = p; }
            }
            if (best_p != 0u) {
                #pragma unroll
                for (uint32_t m = 0u; m < 4u; ++m) s_perm[c[m]] = uint16_t(v[kP24[best_p][m]]);
            }
        }
        __syncthreads();
    }

    for (uint32_t parity = 0u; parity < 2u; ++parity) {
        if (tid < 511u) {
            const uint32_t p0 = 1u + 4u * (2u * tid + parity);
            const uint32_t L = s_perm[p0 - 1u], R = s_perm[p0 + 4u];
            const uint32_t v[4] = {s_perm[p0], s_perm[p0 + 1u], s_perm[p0 + 2u], s_perm[p0 + 3u]};
            uint32_t dL[4], dR[4], dM[4][4];
            #pragma unroll
            for (uint32_t a = 0u; a < 4u; ++a) {
                dL[a] = dist[size_t(L) * 4096u + v[a]];
                dR[a] = dist[size_t(v[a]) * 4096u + R];
                #pragma unroll
                for (uint32_t b = 0u; b < 4u; ++b) dM[a][b] = dist[size_t(v[a]) * 4096u + v[b]];
            }
            uint32_t best_cost = dL[0] + dM[0][1] + dM[1][2] + dM[2][3] + dR[3];
            uint32_t best_p = 0u;
            for (uint32_t p = 1u; p < 24u; ++p) {
                uint32_t q0 = kP24[p][0], q1 = kP24[p][1], q2 = kP24[p][2], q3 = kP24[p][3];
                uint32_t cost = dL[q0] + dM[q0][q1] + dM[q1][q2] + dM[q2][q3] + dR[q3];
                if (cost < best_cost) { best_cost = cost; best_p = p; }
            }
            if (best_p != 0u) {
                #pragma unroll
                for (uint32_t m = 0u; m < 4u; ++m) s_perm[p0 + m] = uint16_t(v[kP24[best_p][m]]);
            }
        }
        __syncthreads();
    }

    for (uint32_t i = tid; i < 4096u; i += 512u) perm[i] = s_perm[i];
}

// Grid: (512, 4), Block: 256. Repacks all 4 hidden layers W1..W4 + b1..b4 into SW128 64-col-permuted layout in parallel.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ w_raw_all,
                             const uint32_t* __restrict__ b_raw_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, uint32_t* __restrict__ b1,
                             int8_t* __restrict__ w2, uint32_t* __restrict__ b2,
                             int8_t* __restrict__ w3, uint32_t* __restrict__ b3,
                             int8_t* __restrict__ w4, uint32_t* __restrict__ b4) {
    __shared__ uint8_t srow[8][4096];
    __shared__ uint16_t s_pin[4096];
    const uint32_t layer = blockIdx.y;
    const uint32_t tid = threadIdx.x;
    const uint32_t j_base = blockIdx.x * 8u;

    const int8_t* w_raw = w_raw_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* b_raw = b_raw_all + size_t(layer) * 4096u;
    const uint16_t* perm_out = perm_all + size_t(layer) * 4096u;
    const uint16_t* perm_in = (layer > 0u) ? (perm_all + size_t(layer - 1u) * 4096u) : nullptr;
    int8_t* w_sw_out = (layer == 0u) ? w1 : ((layer == 1u) ? w2 : ((layer == 2u) ? w3 : w4));
    uint32_t* b_out  = (layer == 0u) ? b1 : ((layer == 1u) ? b2 : ((layer == 2u) ? b3 : b4));

    if (perm_in) {
        const uint4* pin4 = reinterpret_cast<const uint4*>(perm_in);
        uint4* spin4 = reinterpret_cast<uint4*>(s_pin);
        spin4[tid] = pin4[tid];
        spin4[tid + 256u] = pin4[tid + 256u];
    }

    #pragma unroll
    for (uint32_t r = 0u; r < 8u; ++r) {
        uint32_t sj = perm_out[j_base + r];
        const uint4* src4 = reinterpret_cast<const uint4*>(w_raw + size_t(sj) * 4096u);
        reinterpret_cast<uint4*>(&srow[r][0])[tid] = src4[tid];
    }
    if (tid < 8u) b_out[j_base + tid] = b_raw[perm_out[j_base + tid]];
    __syncthreads();

    #pragma unroll 2
    for (uint32_t pg = 0u; pg < 8u; ++pg) {
        const uint32_t panel = pg * 4u + (tid >> 6);
        const uint32_t r = (tid >> 3) & 7u;
        const uint32_t seg = tid & 7u;
        const uint32_t logical_seg = seg ^ r;
        const uint32_t half_off = (logical_seg & 4u) << 4;
        const uint32_t i2 = (logical_seg & 3u) << 1;
        const uint32_t k_panel = panel * 128u;
        const uint8_t* sr = &srow[r][0];
        uint32_t v[4];
        if (perm_in) {
            #pragma unroll
            for (uint32_t q = 0u; q < 4u; ++q) {
                const uint32_t bk = k_panel + half_off + ((q >> 1) << 5) + ((q & 1u) << 4) + i2;
                uint32_t b0 = sr[s_pin[bk]];
                uint32_t b1 = sr[s_pin[bk + 1u]];
                uint32_t b2 = sr[s_pin[bk + 8u]];
                uint32_t b3 = sr[s_pin[bk + 9u]];
                v[q] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
            }
        } else {
            #pragma unroll
            for (uint32_t q = 0u; q < 4u; ++q) {
                const uint32_t bk = k_panel + half_off + ((q >> 1) << 5) + ((q & 1u) << 4) + i2;
                uint32_t b0 = sr[bk];
                uint32_t b1 = sr[bk + 1u];
                uint32_t b2 = sr[bk + 8u];
                uint32_t b3 = sr[bk + 9u];
                v[q] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
            }
        }
        *reinterpret_cast<uint4*>(w_sw_out + ((size_t(panel) * 4096u + size_t(j_base + r)) * 128u + size_t(seg) * 16u)) =
            make_uint4(v[0], v[1], v[2], v[3]);
    }
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t mid = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, launched = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr, side_done = nullptr;
    cudaEvent_t model_ready = nullptr;
    bool use_cluster16 = false;
    bool use_mid24 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op{};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    uint32_t* part = nullptr;   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 fragments (128 KiB)
    int8_t* w_raw_all = nullptr;   // 4 x 16 MiB scratch for parallel hidden weight PRG
    uint32_t* b_raw_all = nullptr; // 4 x 16 KiB scratch for raw hidden biases
    uint16_t* popc_all = nullptr;  // 4 x 8 KiB weighted row popcounts
    uint16_t* dist_all = nullptr;  // 4 x 32 MiB pairwise weighted Hamming matrices
    uint16_t* perm_all = nullptr;  // 4 x 8 KiB channel bijections P_1..P_4
    int8_t* x0 = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st, bool linear_w = false) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out), linear_w);
    CK(cudaGetLastError());
    return 0;
}

int make_model(const SeedWords& sw, cudaStream_t st) {
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4, S.layers[0].b, st)) return -1;
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4, S.layers[5].b, st)) return -1;

#if TPOW_BMMA_PERM
    for (unsigned l = 0; l < 4u; ++l) {
        const LayerDev& L = S.layers[l + 1u];
        if (prg_fill(sw, tpow::stream_w(l + 1u), 0, uint64_t(L.out) * L.in,
                     S.w_raw_all + size_t(l) * 4096u * 4096u, st, true)) return -1;
        if (prg_fill(sw, tpow::stream_b(l + 1u), 0, uint64_t(L.out) * 4,
                     S.b_raw_all + size_t(l) * 4096u, st)) return -1;
    }
    row_popc4_kernel<<<dim3(512u, 4u), 256, 0, st>>>(S.w_raw_all, S.popc_all);
    CK(cudaGetLastError());
    bmma_dist4096_4_kernel<<<dim3(528u, 4u), 256, 0, st>>>(S.w_raw_all, S.popc_all, S.dist_all);
    CK(cudaGetLastError());
    chain4096_4_kernel<<<4, 512, 0, st>>>(S.dist_all, S.perm_all);
    CK(cudaGetLastError());
    repack_hidden_sw128_4_kernel<<<dim3(512u, 4u), 256, 0, st>>>(
        S.w_raw_all, S.b_raw_all, S.perm_all,
        S.layers[1].w, S.layers[1].b, S.layers[2].w, S.layers[2].b,
        S.layers[3].w, S.layers[3].b, S.layers[4].w, S.layers[4].b);
    CK(cudaGetLastError());
    const uint16_t* perm4 = S.perm_all + 3u * 4096u;
#else
    for (unsigned l = 1u; l <= 4u; ++l) {
        const LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b, st)) return -1;
    }
    const uint16_t* perm4 = nullptr;
#endif

#if TPOW_HEAD_WGMMA
    pack_w5s_kernel<<<512, 256, 0, st>>>(S.layers[5].w, perm4, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, perm4, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}

// One 210,432-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
int run_grid(int g) {
    const unsigned off = unsigned(g) * unsigned(kGridUnits);
#if TPOW_EMBED_V4
    if (S.embed_op.run(S.stream, g * kRows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0 + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    for (int j = 0; j < 4; ++j) {
        CK(cudaEventRecord(S.input_ready, S.stream));
        if (S.use_mid24) {
            CK(cudaStreamWaitEvent(S.mid, S.input_ready, 0));
        }
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));

        const bool head = j == 3;
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = S.part + size_t(off) * 512u;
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
        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true, 0> : hidden<2, 8, false, 0>)
                                     : (head ? hidden<2, 4, true, 0> : hidden<2, 4, false, 0>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part));

        if (S.use_mid24) {
            // Single-wave 112 + 8 + 12 launch order: Main (7x<2,8>) -> Mid (1x<2,4>) -> Side (6x<1,2>).
            CK(cudaStreamWaitEvent(S.mid, S.launched, 0));
            cudaLaunchAttribute mid_attr{};
            mid_attr.id = cudaLaunchAttributeLaunchCompletionEvent;
            mid_attr.val.launchCompletionEvent.event = S.mid_launched;
            cudaLaunchConfig_t mid_cfg{};
            mid_cfg.gridDim = kMidBlocks;
            mid_cfg.blockDim = 384;
            mid_cfg.dynamicSmemBytes = kSmem;
            mid_cfg.stream = S.mid;
            mid_cfg.attrs = &mid_attr;
            mid_cfg.numAttrs = 1;
            auto midK = head ? hidden<2, 4, true, 1> : hidden<2, 4, false, 1>;
            CK(cudaLaunchKernelEx(&mid_cfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                                  (const uint2*)S.w5p, part));
            CK(cudaEventRecord(S.mid_done, S.mid));

            CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
            auto sideK = head ? hidden<1, 2, true, 2> : hidden<1, 2, false, 2>;
            sideK<<<kSide12Blocks, 384, kSmem, S.side>>>(
                S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
        } else {
            CK(cudaStreamWaitEvent(S.side, S.launched, 0));
            auto sideK = head ? hidden<1, 2, true, 3> : hidden<1, 2, false, 3>;
            sideK<<<kSide20Blocks, 384, kSmem, S.side>>>(
                S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
        }
    }
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& ge : S.grid_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    S.has_grid_graphs = false;
}

void try_capture_grid_graphs() {
    destroy_grid_graphs();
    for (int g = 0; g < kBundle; ++g) {
        cudaGraph_t graph = nullptr;
        if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        bool ok = run_grid(g) == 0;
        cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
        if (!ok || end != cudaSuccess || !graph ||
            cudaGraphInstantiate(&S.grid_graph[g], graph, nullptr, nullptr, 0) != cudaSuccess) {
            if (graph) cudaGraphDestroy(graph);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        cudaGraphDestroy(graph);
        (void)cudaGraphUpload(S.grid_graph[g], S.stream);
    }
    S.has_grid_graphs = true;
}
#endif

int compute_batch(const SeedWords& sw, const DigestMidstate& dmid,
                  uint64_t first_unit, int slot, unsigned valid, bool wait_model) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    CK(cudaMemsetAsync(S.part, 0, size_t(valid) * 2048u, S.stream));
    if (wait_model) {
        CK(cudaStreamWaitEvent(S.stream, S.model_ready, 0));
    }
    int g = 0;
    for (unsigned off = 0; off < valid; off += unsigned(kGridUnits), ++g) {
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[g], S.stream));
            continue;
        }
#endif
        if (run_grid(g) != 0) return -1;
    }
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestUnits, 0, S.stream>>>(
        dmid, first_unit, valid, S.part, S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    (void)cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    (void)cudaGetLastError();
    CK(cudaSetDevice(0));

    int least_prio = 0, greatest_prio = 0;
    (void)cudaDeviceGetStreamPriorityRange(&least_prio, &greatest_prio);
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.mid,    cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side,   cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.aux,    cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.w_raw_all, size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.b_raw_all, size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.popc_all,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.dist_all,  size_t(4) * 4096 * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.perm_all,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.x0, size_t(kBatchUnits) * 1024));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.model_ready, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<2, 4, false, 0>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  0>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, 1>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  1>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, false, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, true,  2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, false, 3>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, true,  3>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8, false, 0>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, false, 0>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true,  0>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true,  0>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8, false, 0>, &probe_cfg) == cudaSuccess &&
            num_clusters >= 7) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif
    S.use_mid24 = (TPOW_USE_MID24 != 0) && S.use_cluster16;

#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        if (S.embed_op.init(kRows, kBatchUnits * 16, S.x0, S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0)
            return -1;
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        S.use_mid24 = false;
        if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0], S.stream) != cudaSuccess ||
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
    if (first_unit >= limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    // Parallel 4-layer BMMA model prep runs once on S.aux and syncs once on S.model_ready before Batch 0 Grid 0.
    // Zero steady-state S.aux launches during the 132-SM persistent hidden kernels!
    if (make_model(sw, S.aux)) return -1;
    CK(cudaEventRecord(S.model_ready, S.aux));

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            uint64_t remaining = n_units - b * kBatchUnits;
            unsigned valid = remaining < kBatchUnits ? unsigned(remaining) : unsigned(kBatchUnits);
            if (compute_batch(sw, dmid, first_unit + b * kBatchUnits, int(b & 1), valid, b == 0)) return -1;
            CK(cudaEventRecord(S.done[b & 1], S.stream));
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t k = n_units - pb * kBatchUnits;
            if (k > kBatchUnits) k = kBatchUnits;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}
