// TPoW-v1 Hopper sm_90a solver:
// - Three warpgroups, 192x256x256 Cluster<2,8,1> + Cluster<1,2,1> persistent WGMMA (with runtime portable Cluster<2,4,1> fallback)
// - Preswizzled 128-byte panels for linear TMA multicast, direct STG.E.128.CS epilogue
// - Shared W5 fragment and one 8 KiB reduction per group in the fused projection
// - Precomputed 11-round PrgMidstate & 10-round DigestMidstate + async aux-stream weight PRG overlap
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
#define TPOW_GRID_GRAPHS 1    // 1: per-grid CUDA graphs (embed + L1..L4/head), direct-launch fallback (from e0cda4e7)
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#ifndef TPOW_HEAD_RED
#define TPOW_HEAD_RED 0       // 1: per-element red.global.add (no smem staging, no deferred release)
#endif
#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1    // 1: prefetch the tile's 8 KiB W5 fragment slice into L1 during the mainloop
#endif
#ifndef TPOW_HEAD_WGMMA
#define TPOW_HEAD_WGMMA (!TPOW_HEAD_RED) // 1: head via async wgmma m64n32k32 RS (B = swizzled W5 slice bulk-copied to smem)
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

// Split rows across two concurrent grids on H100 NVL (132 SMs):
// - Main grid: 112 blocks = 7 x 16-block Cluster<2,8,1> (or portable fallback: 14 x 8-block Cluster<2,4,1>)
// - Side grid:  20 blocks = 10 x 2-block Cluster<1,2,1>
constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRows = kMainTiles / 16 * 192;
constexpr int kRows = kMainRows + kSideTiles / 16 * 192;
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * (kRows / 16);
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kMainBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

// Consumer suspension follows newjordan's PR100 (29e99a41). The hint
// changes waiting only. No data is read until the same parity succeeds.
__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

// A producer waiting on reuse must be able to submit the next transfer
// immediately after the last consumer releases this physical slot.
__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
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

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = 0x150000u;
__device__ __forceinline__ uint2 unpack_bias(const uint32_t* bias, int chunk, int lane) {
    const uint4 q = reinterpret_cast<const uint4*>(bias)[(chunk/2)*4+lane];
    return (chunk&1) ? make_uint2(q.z,q.w) : make_uint2(q.x,q.y);
}
// A hidden tile starts on a 192-row boundary, with remainder 0 or 192.
__device__ __forceinline__ unsigned hidden_row_base(unsigned row) {
    return row * 32u - (row & 64u) * 93u;
}
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    int tid = threadIdx.x;
    int r = row + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b;
            if constexpr (Preload) {
                b = g == 0 && j < 4 ? prefetched[j] : unpack_bias(bias, g * 8 + j, lane);
            } else {
                b = *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            }
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                if constexpr (Preload) {
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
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
            int channel = col + g * 64;
            size_t panel_row = (Preload ? hidden_row_base(row) : size_t(row / 384) * 12288 + row % 384) + ((channel / 256) + ((g >> 1) * 16)) * 384 + (r - row) + 8*i;
            int8_t* dst = y + panel_row * 128u + ((channel % 128 + lane * 16) ^ ((r & 7) * 16));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

// K=64 embed.
__global__ void __launch_bounds__(128) embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                             const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    __shared__ __align__(1024) unsigned char storage[(64 + 256) * 64];
    unsigned base = __cvta_generic_to_shared(storage);
    int tid = threadIdx.x;
    int row = blockIdx.x / 16 * 64;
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

// Precompute destination once, adapting RKursatV bdd48e07-c362-411e-84be-edadca0a9e06.
__device__ __forceinline__ void release_stage(unsigned slot, unsigned target) {
    if ((threadIdx.x & 127) >= 32) return;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(6 + slot) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(6 + slot) : "memory");
    if (target != 0) {
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(target + 8 * slot) : "memory");
    }
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kPanelBytes = (192 + 256) * 128;
constexpr int kStageBytes = kPanelBytes * 2;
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

// Fused L4 -> L5 head. The tile's 192x256 int8 L4 outputs never leave registers: each warp
// multiplies its 16x256 slice by W5[:, col..col+256) (pre-packed m16n8k32 B fragments,
// w5p[k32][n8][lane]) with 32 mma.m16n8k32, stages the 16x32 int32 partial (one unit) in its
// own already-consumed A rows of the last pipeline stage and adds it into part[unit] with one
// 2 KiB cp.reduce.async.bulk.add.u32 (exact mod 2^32, order-free). Partial layout per unit:
// uint4 index n8 * 32 + lane = {(g, 8n8+2t), (g, 8n8+2t+1), (g+8, 8n8+2t), (g+8, 8n8+2t+1)}.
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
            uint2 b = unpack_bias(bias, kc * 4 + jj, t);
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

// wgmma variant: the WG's own consumed panel-1 A rows (8 KiB) hold the tile's pre-swizzled W5
// slice (two 32x128 B SW128 K-major panels, same virtual-K order as w5p); 8 async RS wgmmas.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg, const uint2* primed) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = (kc * 4 + jj < 4) ? primed[kc*4+jj] : unpack_bias(bias, kc * 4 + jj, t);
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
    wait_stage(hbar, parity);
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

// Single-row clusters share X across all N peers. Each CTA holds its W privately.
// Two-row clusters use the normal bidirectional multicast.
template<int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 16)));
    constexpr int kTiles = N == 2 ? kSideTiles : kMainTiles;
    constexpr int kFirstRow = N == 2 ? kMainRows : 0;
    constexpr int kXPart = 48;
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
    // Each five side clusters compute four column pairs over 160 row tiles.
    // A CTA visits at most two columns, one per permanently resident bias slot.
    static_assert(N != 2 || (kTilesPerBlock == 128 && kSideBlocks == 20));
    const int q = (blockIdx.x / 2) % 5;
    const int turn = q * 32;
    static_assert(kMainBlocks == 112 && kSideBlocks == 20 && kTilesPerBlock % 4 == 0);
    constexpr int wide = 16;
    constexpr int narrow = N == 2 ? 4 : 8;
    constexpr int full = N == 2 ? 1 : M == 1 ? 7 : 3;
    constexpr int a = 1, b = 16 / narrow;
    const int band = blockIdx.x / (M * wide);
    const bool tail = N != 16 && band == full;

    const int r = blockIdx.x % M, ctaCol = blockIdx.x / M % N;
    // Producer setup adapted from RKursatV, bdd48e07-c362-411e-84be-edadca0a9e06.
    // This kernel stores preswizzled X in 384-row strips. A 1x2 cluster
    // multicasts a full activation half and loads both W halves locally.
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    static_assert(uint64_t(kRows)*4096 < (1ull << 30));
    auto uniform = [](unsigned v) { return __shfl_sync(0xffffffff, v, 0); };
    constexpr unsigned rowMask = ((1u << (M*N)) - 1u) / ((1u << M) - 1u);
    const uint16_t xMask = uint16_t(uniform(rowMask << r));
    const uint16_t wMask = uint16_t(uniform(((1u << M)-1u) << (M*ctaCol)));
    const unsigned xHalf = M == 1 ? ctaCol : ctaCol / 4;
    const unsigned xOff = M == 1 ? 0 : (ctaCol % 4)*kXPart;
    const unsigned xBase = uniform((xHalf*384u + xOff)*128u);
    const unsigned wBase = uniform(r*4096u*128u);
    const unsigned xDst = uniform(base + xHalf*kPanelBytes + xOff*128u);
    const unsigned wDst = uniform(base + r*kPanelBytes + 192u*128u);
    uint64_t activation, policy;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    const unsigned rank = blockIdx.x % (M*N);
    unsigned target0 = 0;
    if (tid < M*N && (tid % M == rank % M || tid / M == rank / M)) {
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(target0) : "r"(empty), "r"(tid));
    }
    auto coords = [&](int i) {
        if constexpr (N == 2) {
            const int p = q - int(i < turn);
            const int c = (blockIdx.x / 10) * 4 + ((p >> 1) * 2) + (p & 1) * 8 + ctaCol;
            // Eight clusters advance on a common row. Two clusters
            // traverse the last 32 rows twice each, reversing at the turn.
            const bool extra = q == (i < 64 ? 1 : 3);
            const int m = extra ? 128 + ((i & 31) ^ ((i & 32) ? 31 : 0)) : i;
            return make_int2(kFirstRow + m * 192, c * 256);
        }
        // Reverse each strip at the row turn. Within a row we can retain X,
        // and at a turn the same W column is used for both adjacent rows.
        const int pair = tail ? full * (kTilesPerBlock / a) + i / b : i / a * full + band;
        const int u = (i % a) ^ ((i / a & 1) ? a - 1 : 0);
        const int v = (i % b) ^ ((i / b & 1) ? b - 1 : 0);
        const int column = tail ? narrow * v + blockIdx.x / M % narrow
                                : wide * u + blockIdx.x / M % wide;
        return make_int2(kFirstRow + (M * pair + r) * 192, column * 256);
    };
    auto issue = [&](int i, int t, int2 xy, bool sameX) {
        if (tid < 32 && elected && i < kTilesPerBlock) {
            const unsigned row = xy.x, col = xy.y;
            const unsigned s = unsigned(t) % kStages;
            unsigned bar = ready + 8 * s;
            if (i != 0 || t >= kStages) {
                wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            }
            // Alternate the order of the eight stage pairs. The last two
            // slots from tile i-1 now hold exactly the first pair for tile i.
            // HEAD borrows stage 1's X storage for W5 and output partials.
            const bool reuse = i != 0 && t < kStages;
            // At the middle side turn both the row and column change.
            const bool keepX = reuse && sameX && !(N == 2 && i == 64) && !(HEAD && t == 1);
            const bool keepW = reuse && !sameX;
            const int bytes = (keepX ? 0 : 192 * 256) + (keepW ? 0 : 256 * 256);
            // The full main bands keep one column permanently. The tail
            // visits two alternate column halves and initializes each once.
            // The side grid reloads its slot only when changing column.
            const bool fetch_bias = t == kStages &&
                (i == 0 || (sameX && (N == 2 || i == 1)));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(bytes + (fetch_bias ? kBiasBytes : 0)) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(unsigned(__cvta_generic_to_shared(cached + (col / 2048 * 256)))),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned panel = (((unsigned(t >> 1) - unsigned(i))*4u) & 28u) + (t & 1)*2u;
            if (!keepX) {
                // row = 192*j, hence bit six of row is the low bit of j.
                const unsigned odd = M == 2 ? unsigned(r) : (row >> 6) & 1u;
                const unsigned xp = xBase + (row - odd*192u)*4096u
                                  + (panel*384u + odd*192u)*128u;
                constexpr int bytesX = M == 1 ? 24576 : 6144;
                #pragma unroll
                for (int p = 0; p < (N == 4 ? 2 : 1); ++p) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(xDst + s*kStageBytes + p*kPanelBytes),
                                    "l"(x + xp + p*(384*128)), "r"(bar), "h"(xMask),
                                    "l"(activation), "n"(bytesX) : "memory");
                }
            }
            if (!keepW) {
                const unsigned wp = wBase + panel*(4096u*128u) + col*128u;
                if constexpr (M == 1) {
                    #pragma unroll
                    for (int h = 0; h < 2; ++h) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(wDst + s*kStageBytes + h*kPanelBytes),
                                        "l"(w + wp + h*(4096*128)), "r"(bar), "l"(policy) : "memory");
                    }
                } else {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(wDst + s*kStageBytes), "l"(w + wp), "r"(bar),
                                    "h"(wMask), "l"(policy) : "memory");
                }
            }
        }
    };
    issue(0, 0, coords(0), false);
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    for (int iter = 0; iter < kTilesPerBlock; ++iter) {
        const int2 xy = coords(iter), following = coords(iter + 1);
        // For N=2 these predicates identify a column change.
        const bool sameX = N == 2 ? (iter == turn && iter != 0) : tail ? iter % b != 0 : iter % a != 0;
        const bool nextX = N == 2 ? iter + 1 == turn : tail ? (iter + 1) % b != 0 : (iter + 1) % a != 0;
        const int row = xy.x, col = xy.y;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const auto* tile_bias = cached + (col / 2048 * 256);
        uint2 first_bias[4]{};
        // Only the low descriptor word changes. Keep all offsets in 16-byte units.
        const uint32_t low = (base >> 4) + (1u << 16);
        const uint32_t ax = low + wg * (64 * 8);
        const uint32_t bw = low + 192 * 8;
        constexpr uint64_t high = (1ull << 62) | (64ull << 32);
        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16,
                  t == 15 ? following : xy, t == 15 ? nextX : sameX);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // The auxiliary group queues K15 while its K14 is pending.
            // WG0 issues K15 before waiting for any release of K14.
            const bool lead = t == 14 && (wg == 2);
            const bool follow = t == 15 && (wg == 2);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == 15 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high | (ax + slab + j * 2), high | (bw + slab + j * 2), c, true,
                        std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            if (t == 15 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (t == 15) {
                #pragma unroll
                for (int j = 0; j < 2; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 16 + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias[2*j].x), "=r"(first_bias[2*j].y),
                                   "=r"(first_bias[2*j+1].x), "=r"(first_bias[2*j+1].y)
                                 : "r"(src) : "memory");
                }
            }
            if (lead) continue;
            if (follow) {
                cute::warpgroup_wait<1>();
                release_stage(0, target0);
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage(s, target0);
#if TPOW_HEAD_WGMMA
            // WG 2 lends its retired A slab to all three groups until stage release.
            if (HEAD && t == 15 && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            if (HEAD && t == 15 && tid == 256) {
                const unsigned hb = base + kHeadBarOffset;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], 8192, [%2];"
                             :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
                                "l"(reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192), "r"(hb)
                             : "memory");
            }
#endif
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && (iter == 0 || sameX)) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg, first_bias);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            if (!TPOW_HEAD_RED) release_stage(1, target0);
        } else {
            epilogue<true>(c, row, col, tile_bias, y, first_bias, next);

        }
    }
    if constexpr (HEAD) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// Pack natural row-major W5[32][4096] into m16n8k32 B fragments matching head_epilogue's A
// packing: w5p[k32][n8][lane] = {W5[8n8+g][32k32 + {2t, 2t+1, 8+2t, 9+2t}],
//                                W5[8n8+g][32k32 + 16 + {2t, 2t+1, 8+2t, 9+2t}]}.
__global__ void __launch_bounds__(128) pack_w5_kernel(const int8_t* __restrict__ w5, uint2* __restrict__ w5p) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + lane / 4) * 4096 + k32 * 32;
    uint32_t b0 = r[2 * t] | (r[2 * t + 1] << 8) | (r[8 + 2 * t] << 16) | (uint32_t(r[9 + 2 * t]) << 24);
    uint32_t b1 = r[16 + 2 * t] | (r[17 + 2 * t] << 8) | (r[24 + 2 * t] << 16) | (uint32_t(r[25 + 2 * t]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}

// Swizzled W5 slices for the wgmma head: w5s[tile16][panel q][n][128 B SW128], virtual-K order as
// pack_w5_kernel (k32 chunk kc = 4q + j at bytes 32j..32j+31 of the unswizzled row).
__global__ void __launch_bounds__(256) pack_w5s_kernel(const int8_t* __restrict__ w5, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096 + tile * 256 + kc * 32 + lc];
}

// Head requant (bias5 * Q_MUL pre-folded) + SHA-256 digest over the reduced L5 partials.
// The block cooperates on the transpose. Its first warp hashes the tile.
constexpr int kDigestUnits = 32;
constexpr int kDigestThreads = 512;
__global__ void __launch_bounds__(kDigestThreads)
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
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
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

// PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    uint64_t counter = blk;
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        counter = (blk / 4 % 4096) * 128 + (blk / (4 * 4096)) * 4 + blk % 4;
    }
    tpow::prg_block_mid(mid, first_block + counter, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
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
            reinterpret_cast<uint2*>(out + (off & ~uint64_t(63)))[2 * i + (blk & 1)] = z;
        }
        return;
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// ── solver state ─────────────────────────────────────────────────────────────

// 4 symmetric 1024 by 1024 channel distance matrices. Quantization only affects the search.
__global__ void __launch_bounds__(128)
bmma_dist1024_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ uint32_t sA[64][32];
    __shared__ uint32_t sB[64][32];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // 0..3
    const int g0 = grp * 1024;
    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
    int acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
    for (int p = 0; p < 32; ++p) {
        const uint4* baseA = wp + (size_t(p) * 4096u + g0 + row0) * 8u;
        const uint4* baseB = wp + (size_t(p) * 4096u + g0 + col0) * 8u;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            int idx = tid + i * 128;
            int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(sA[r])[c] = baseA[idx];
            reinterpret_cast<uint4*>(sB[r])[c] = baseB[idx];
        }
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br][kw];
                b1[nj] = sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                int ar = wy * 32 + mi * 16 + g;
                uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw], a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                }
            }
        }
        __syncthreads();
    }
    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * 1024u * 1024u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r0 = row0 + wy * 32 + mi * 16 + g;
            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
            if (r0 >= c0) { dst[size_t(r0)*1024+c0] = v0; dst[size_t(c0)*1024+r0] = v0; }
            if (r0 >= c0+1) { dst[size_t(r0)*1024+c0+1] = v1; dst[size_t(c0+1)*1024+r0] = v1; }
            if (r0+8 >= c0) { dst[size_t(r0+8)*1024+c0] = v2; dst[size_t(c0)*1024+r0+8] = v2; }
            if (r0+8 >= c0+1) { dst[size_t(r0+8)*1024+c0+1] = v3; dst[size_t(c0+1)*1024+r0+8] = v3; }
        }
    }
}

// Each of the 4 channel groups gets a block of 64 threads. Each thread tracks 16 choices.
__global__ void __launch_bounds__(64)
chain1024_u8(const uint8_t* __restrict__ dist_u8, int* __restrict__ perm,
             const uint32_t* __restrict__ bias, uint32_t* __restrict__ target) {
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0; // each thread owns 16 contiguous cols: [tid*16 .. tid*16+15]
    int cur = 0;
    for (int t = 0; t < 1024; ++t) {
        if ((cur >> 4) == tid) {
            perm[g0 + t] = g0 + cur;
            // Pair adjacent m64n8 fragments into one aligned uint4 per lane.
            const int logical = (t & ~15) | (t & 1) | ((t & 6) << 1) | ((t & 8) >> 2);
            target[g0 + logical] = bias[g0 + cur];
            used |= uint16_t(1u << (cur & 15));
        }
        uint4 v = reinterpret_cast<const uint4*>(dgrp + size_t(cur) * 1024u)[tid];
        uint32_t words[4] = {v.x, v.y, v.z, v.w};
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = words[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_best[t & 1][warp] = best;
        __syncthreads();
        cur = int(min(s_best[t & 1][0], s_best[t & 1][1]) & 1023u);
    }
}

// Map a logical channel to its physical position in a packed row and back.
__device__ __forceinline__ int packed_channel(int k) {
    return (k & ~63) + (k & 6)*8 + ((k>>2)&14) + (k&1);
}
__device__ __forceinline__ int logical_channel(int k) {
    return (k & ~63) + (k & 14)*4 + ((k>>3)&6) + (k&1);
}
__global__ void reorder_weights(const int8_t* src, int8_t* dst,
                                const int* out_perm, const int* in_perm) {
    const int k0 = blockIdx.x*256 + threadIdx.x;
    const int row = blockIdx.y;
    // The producer writes all first halves of 16 N tiles before their
    // second halves. Read in physical K order and fold that change into W.
    const int plane = k0 >> 7;
    const int old_plane = (plane & ~31) | ((plane & 15) << 1) | ((plane >> 4) & 1);
    const int original = (old_plane << 7) | (k0 & 127);
    const int input = in_perm ? packed_channel(in_perm[logical_channel(original)]) : original;
    const int output = out_perm[row];
    dst[(k0/128*4096+row)*128 + ((k0%128) ^ ((row&7)*16))] =
        src[(input/128*4096+output)*128 + input%128];
}
__global__ void reorder_head(const int8_t* src, int8_t* dst, const int* perm) {
    const int k = blockIdx.x*256+threadIdx.x;
    const int row = blockIdx.y;
    dst[row*4096+k] = src[row*4096+perm[k]];
}

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

// Preserve the input and projection buffers across opposite-stream work.
// The two-slot protocol is adapted from newjordan's PR100 (29e99a41).
struct Batch {
    int8_t* x0 = nullptr;
    uint32_t* part = nullptr;
    uint8_t* hdig = nullptr;
    cudaEvent_t prepared = nullptr, reduced = nullptr, done = nullptr;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op{};
#endif
    cudaGraphExec_t grid_graph[kBundle] = {};
};

struct State {
    tpow_params_t p{};
    CUtensorMap main_x[2], side_x[2], wmap[4];
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t w_ready[6] = {};
    bool use_cluster16 = false;
    Batch batch[2];
    bool has_grid_graphs = false;
    LayerDev layers[6];
    uint8_t *distances;
    unsigned *tmpbias;
    int *perms[2];
    int8_t *raw;
    uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
    int8_t* act[2] = {nullptr, nullptr};
} S;

int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
    for (unsigned l = 0; l < 6; ++l) {
        const LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, l ? S.raw : L.w, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, (l && l < 5) ? S.tmpbias : L.b, st)) return -1;
        if (l > 0 && l < 5) {
            bmma_dist1024_u8<<<dim3(16,16,4),128,0,st>>>(S.raw,S.distances);
            chain1024_u8<<<4,64,0,st>>>(S.distances,S.perms[l & 1],S.tmpbias,L.b);
            reorder_weights<<<dim3(16,4096),256,0,st>>>(S.raw,L.w,S.perms[l & 1],l==1 ? nullptr : S.perms[(l-1)&1]);
            CK(cudaGetLastError());
        }
        if (l == 5) {
            reorder_head<<<dim3(16,32),256,0,st>>>(S.raw,L.w,S.perms[0]);
#if TPOW_HEAD_WGMMA
            pack_w5s_kernel<<<512, 256, 0, st>>>(L.w, reinterpret_cast<uint8_t*>(S.w5p));
#else
            pack_w5_kernel<<<128, 128, 0, st>>>(L.w, S.w5p);
#endif
            CK(cudaGetLastError());
        }
        if (record_events) {
            CK(cudaEventRecord(S.w_ready[l], st));
        }
    }
    return 0;
}

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
int run_grid(Batch& batch, int g, bool wait_weights) {
    const unsigned off = unsigned(g) * (kRows / 16);
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_EMBED_V4
    if (batch.embed_op.run(S.stream, g * kRows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        batch.x0 + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    for (int j = 0; j < 4; ++j) {
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }
        CK(cudaEventRecord(S.input_ready, S.stream));
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));

        const bool head = j == 3;
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = batch.part + size_t(off) * 512u;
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
        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true> : hidden<2, 8, false>)
                                     : (head ? hidden<2, 4, true> : hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part));
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
        auto sideK = head ? hidden<1, 2, true> : hidden<1, 2, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& batch : S.batch) {
        for (auto& ge : batch.grid_graph) {
            if (ge) cudaGraphExecDestroy(ge);
            ge = nullptr;
        }
    }
    S.has_grid_graphs = false;
}

bool capture_grid(Batch& batch, int g) {
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    cudaGraph_t graph = nullptr;
    bool ok = run_grid(batch, g, false) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    if (!graph) return false;
    ok = ok && end == cudaSuccess &&
         cudaGraphInstantiate(&batch.grid_graph[g], graph, nullptr, nullptr, 0) == cudaSuccess;
    cudaGraphDestroy(graph);
    return ok;
}

void try_capture_grid_graphs() {
    destroy_grid_graphs();
    // Both tensor-map inputs and projection destinations are captured.
    for (auto& batch : S.batch) {
        for (int g = 0; g < kBundle; ++g) {
            if (!capture_grid(batch, g)) {
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
        }
    }
    S.has_grid_graphs = true;
}
#endif

int prepare_batch(const SeedWords& sw, Batch& batch, uint64_t first, unsigned valid, cudaStream_t st) {
    // Only generate counters belonging to valid units. Full-grid padding
    // reads the slot's initialized storage and is excluded from the digest.
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, batch.x0, st)) return -1;
    constexpr unsigned grid = kRows / 16;
    const unsigned rounded = (valid + grid - 1) / grid * grid;
    CK(cudaMemsetAsync(batch.part, 0, size_t(rounded) * 2048u, st));
    CK(cudaEventRecord(batch.prepared, st));
    return 0;
}

int run_batch(Batch& batch, unsigned valid, bool wait_weights) {
    CK(cudaStreamWaitEvent(S.stream, batch.prepared, 0));
    for (int g = 0; unsigned(g) * (kRows / 16) < valid; ++g) {
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && !(wait_weights && g == 0)) {
            CK(cudaGraphLaunch(batch.grid_graph[g], S.stream));
            continue;
        }
#endif
        if (run_grid(batch, g, wait_weights) != 0) return -1;
    }
    CK(cudaEventRecord(batch.reduced, S.stream));
    return 0;
}

int digest_batch(const DigestMidstate& dmid, Batch& batch, uint64_t first, unsigned valid, cudaStream_t st) {
    CK(cudaStreamWaitEvent(st, batch.reduced, 0));
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, 0, st>>>(
        dmid, first, valid, batch.part, S.layers[5].b, batch.hdig);
    CK(cudaGetLastError());
    CK(cudaEventRecord(batch.done, st));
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
    // As in PR100, give the two concurrent grid launches equal priority
    // over model preparation. The existing events still order every read.
    int low, high;
    CK(cudaDeviceGetStreamPriorityRange(&low, &high));
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, high));
    CK(cudaStreamCreateWithPriority(&S.side, cudaStreamNonBlocking, high));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, low));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.distances, size_t(4096) * 1024));
    CK(cudaMalloc(&S.tmpbias, 4096*sizeof(unsigned)));
    for (auto& p : S.perms) CK(cudaMalloc(&p,4096*sizeof(int)));
    CK(cudaMalloc(&S.raw, 4096*4096));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (auto& batch : S.batch) {
        CK(cudaMalloc(&batch.part, size_t(kBatchUnits) * 2048));
        CK(cudaMalloc(&batch.x0, size_t(kBatchUnits) * 1024));
        CK(cudaMallocHost(&batch.hdig, size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&batch.prepared, cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&batch.reduced, cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&batch.done, cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<1, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8>, &probe_cfg) == cudaSuccess &&
            num_clusters >= 7) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    // Warm up kernels and initialize padding rows with a disposable seed.
    // A failed 16-block launch falls back to the portable 8-block cluster.
#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (auto& batch : S.batch)
            if (batch.embed_op.init(kRows, kBatchUnits * 16, batch.x0, S.layers[0].w,
                                    S.layers[0].b, S.act[0], sm_count) != 0) return -1;
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    for (auto& batch : S.batch)
        if (prepare_batch(sw, batch, 0, kBatchUnits, S.stream)) return -1;
    auto warm_up = [&]() {
        Batch& batch = S.batch[0];
        return !run_batch(batch, kBatchUnits, false) &&
               !digest_batch(dmid, batch, 0, kBatchUnits, S.stream) &&
               cudaStreamSynchronize(S.stream) == cudaSuccess;
    };
    if (!warm_up()) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, S.batch[0], 0, kBatchUnits, S.stream) || !warm_up()) return -1;
    }
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.batch[0].grid_graph[0], S.stream) != cudaSuccess ||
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

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto length = [&](uint64_t b) {
        uint64_t left = n_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
    if (prepare_batch(sw, S.batch[0], first_unit, length(0), S.aux)) return -1;
    if (make_model(sw, S.aux, true)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            Batch& batch = S.batch[b & 1];
            const uint64_t first = first_unit + b * kBatchUnits;
            if (run_batch(batch, length(b), b == 0)) return -1;
            // The auxiliary stream finishes the preceding digest before
            // reusing that slot. Publish the next input before waiting
            // for this batch's projection so the grid stream can proceed.
            if (b + 1 < n_batches && prepare_batch(sw, S.batch[(b + 1) & 1],
                                                 first + kBatchUnits, length(b + 1), S.aux)) return -1;
            if (digest_batch(dmid, batch, first, length(b), S.aux)) return -1;
        }
        if (b > 0) {
            Batch& previous = S.batch[(b - 1) & 1];
            CK(cudaEventSynchronize(previous.done));
            if (emit(emit_ctx, previous.hdig, length(b - 1)) != 0) return -1;
        }
    }
    return 0;
}
