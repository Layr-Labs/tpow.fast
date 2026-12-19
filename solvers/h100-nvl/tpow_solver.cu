// Adapted from akki-rock05 b0c27db4 (4730f27c098) and dadon dadd2447.
// Parent jd29i with dadon dadd2447 N ordering in parallel.
// Based on our 40c1092c-fcce-46cb-8f6f-16e1210fe09f.
// Starting point newjordan 29e99a41. Retire one 128-wide operand group before
// launching the shared W5 load. The other group stays in flight.
// Adapted from newjordan 29e99a41-ccbc-4bf0-b7ba-69a4b1938702 with 0x471 754938a1 channel permutations.
// Based on newjordan 29e99a41-ccbc-4bf0-b7ba-69a4b1938702 (eba83aab).
// Keep the dual-buffer preparation and digest protocol. A dedicated embedding
// warpgroup expands X directly into both CTAs' shared slots.
// TPoW-v1 Hopper sm_90a solver:
// - Three warpgroups per CTA. Four stationary-W strips span the main, mid and side grids.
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
#include <cstdlib>
#include <utility>
#if defined(__linux__)
#include <sys/mman.h>
#include <time.h>
#endif

#include "tpow_solver.h"
#include "amx.h"
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"

#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1
#endif
#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1       // 1: 128x256x64 embed with resident W0 panels (adapted from e0cda4e7)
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
#ifndef TPOW_HEAD_OPT
#define TPOW_HEAD_OPT 1       // 1: 2-batch RS-WGMMA + first_bias preload + zero-spill next[128]=kOffset carry in L4+head
#endif
#ifndef TPOW_HEAD_MOV_SPLIT
#define TPOW_HEAD_MOV_SPLIT 64 // count of next[128-split..127]=kOffset hidden behind batch-2 RS-WGMMA (rest behind cp.reduce)
#endif
#ifndef TPOW_LAYER_BATCH_K
#define TPOW_LAYER_BATCH_K 16 // 16: K=16 multi-grid layer-batched bundle_graph (202,752 units/batch at T=128)
#endif
#ifndef TPOW_MNN_D4_4096
#define TPOW_MNN_D4_4096 1    // 1: Per-layer 16 MiB L2-resident 4096 bmma128 + parallel MNN-6 + 4-CTA D4 (4:1)
#endif
#ifndef TPOW_D4_2048
#define TPOW_D4_2048 0        // 0: off (superseded by TPOW_MNN_D4_4096); 1: 32 MiB GSIZE=2048 D4_2048_asym
#endif
#ifndef TPOW_TORUS_DP
#define TPOW_TORUS_DP 0       // 0: off; 1: legacy GSIZE=2048 torus_dp2048_u8
#endif
#ifndef TPOW_PART_EVICT_FIRST
#define TPOW_PART_EVICT_FIRST 1 // 1: L2::evict_first cache hint on cp.reduce.async.bulk S.part writes (protects W4 across K=16)
#endif
#ifndef TPOW_M2_NO_SELF_EMPTY
#define TPOW_M2_NO_SELF_EMPTY 1 // 1: M==2 skips redundant self empty arrival (8 vs 9 cluster arrivals/stage)
#endif
#ifndef TPOW_WG_K32_SHFL
#define TPOW_WG_K32_SHFL 0    // 0: lockstep 0123 (avoids +3.4 Mcycles SMEM broadcast breakup on K>=8)
#endif
#ifndef TPOW_TAIL_X_CACHE
#define TPOW_TAIL_X_CACHE 0   // 0: 100% L2::evict_first on X (prevents uGPU L2 W_j eviction)
#endif
#ifndef TPOW_QUAD_PERM
#define TPOW_QUAD_PERM 2      // 2: fast 64x64 cp.async bmma + 128T uint2 quad_fast_u8<1024>; 1: 64T quad1024_u8; 0: chain1024_u8
#endif
#ifndef TPOW_QUAD_4096
#define TPOW_QUAD_4096 0      // 0: off; 1: 2x2048 bmma64 + 256T quad2048_u8; 2: 1x4096 bmma64 + 512T quad4096_u8
#endif
#ifndef TPOW_SASS_DIET
#define TPOW_SASS_DIET 1      // 1: zero-reg-cost epilogue single-base dst0 + tile reuse in issue (REG:160/158, STACK:0)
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
static_assert(0 <= TPOW_HEAD_MOV_SPLIT && TPOW_HEAD_MOV_SPLIT <= 96);
static_assert(1 <= TPOW_LAYER_BATCH_K && TPOW_LAYER_BATCH_K <= 16);
static_assert(0 <= TPOW_MNN_D4_4096 && TPOW_MNN_D4_4096 <= 1);
static_assert(0 <= TPOW_D4_2048 && TPOW_D4_2048 <= 1);
static_assert(0 <= TPOW_TORUS_DP && TPOW_TORUS_DP <= 1);
static_assert(0 <= TPOW_PART_EVICT_FIRST && TPOW_PART_EVICT_FIRST <= 1);
static_assert(0 <= TPOW_M2_NO_SELF_EMPTY && TPOW_M2_NO_SELF_EMPTY <= 1);
static_assert(0 <= TPOW_WG_K32_SHFL && TPOW_WG_K32_SHFL <= 1);
static_assert(0 <= TPOW_TAIL_X_CACHE && TPOW_TAIL_X_CACHE <= 1);
static_assert(0 <= TPOW_QUAD_PERM && TPOW_QUAD_PERM <= 2);
static_assert(0 <= TPOW_QUAD_4096 && TPOW_QUAD_4096 <= 2);
static_assert(0 <= TPOW_SASS_DIET && TPOW_SASS_DIET <= 1);

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
// Bundle grids so each host emit/SHA batch covers kBundle * kGridUnits (101,376 for T=128, K=8).
constexpr int kDefaultBundle = (512 / int(kTilesPerBlock) > 1) ? (512 / int(kTilesPerBlock)) : 1;
constexpr int kBundle = (TPOW_LAYER_BATCH_K > kDefaultBundle) ? TPOW_LAYER_BATCH_K : kDefaultBundle;
constexpr unsigned kGridUnits = kRows / 16;
constexpr int kBatchUnits = kBundle * int(kGridUnits);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kBundle >= 1 && kBundle <= 16 && kBatchUnits == kBundle * int(kGridUnits));
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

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
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Fold -kOffset into the bias before multiplying by Q_MUL. 0x00140000u (1,310,720, 2 static 1-bits)
// keeps >99.99% of intermediate dot products positive while minimizing accumulator Hamming weight.
#ifndef TPOW_KOFFSET
#define TPOW_KOFFSET 0x00140000u
#endif
constexpr uint32_t kOffset = TPOW_KOFFSET;
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint4* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    const int lane = tid & 3;
    const unsigned r63 = unsigned(r) & 63u;
    const unsigned r_hi = unsigned(r) & ~63u;
    int8_t* const dst0 = y + (Preload ? (act_offset_tile(unsigned(col) >> 7, unsigned(row)) + r_hi * 128u)
                                      : act_offset(unsigned(col) >> 7, r_hi))
                           + wire::xvec<64>(r63, unsigned(lane));
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t z0[4], z1[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const uint4 b = Preload
                ? ((g == 0 && j < 2) ? prefetched[j]
                                     : *reinterpret_cast<const uint4*>(bias + g * 64 + j * 16 + lane * 4))
                : make_uint4(bias[g * 64 + (2 * j) * 8 + lane * 2],
                             bias[g * 64 + (2 * j) * 8 + lane * 2 + 1],
                             bias[g * 64 + (2 * j + 1) * 8 + lane * 2],
                             bias[g * 64 + (2 * j + 1) * 8 + lane * 2 + 1]);
            const int a0 = g * 32 + (2 * j) * 4;
            const int a1 = g * 32 + (2 * j + 1) * 4;
            z0[j] = pack_top(c[a0]     * tpow::Q_MUL + b.x, c[a0 + 1] * tpow::Q_MUL + b.y,
                             c[a1]     * tpow::Q_MUL + b.z, c[a1 + 1] * tpow::Q_MUL + b.w);
            z1[j] = pack_top(c[a0 + 2] * tpow::Q_MUL + b.x, c[a0 + 3] * tpow::Q_MUL + b.y,
                             c[a1 + 2] * tpow::Q_MUL + b.z, c[a1 + 3] * tpow::Q_MUL + b.w);
            if constexpr (Preload) {
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a0])     : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + 1]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a1])     : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a1 + 1]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + 2]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + 3]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a1 + 2]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a1 + 3]) : "n"(kOffset));
            }
        }
        if constexpr (Preload) {
            asm volatile("" : "+r"(z0[0]) : "r"(next[g * 32 + 0]),  "r"(next[g * 32 + 8]),
                                            "r"(next[g * 32 + 16]), "r"(next[g * 32 + 24]));
            asm volatile("" : "+r"(z1[0]) : "r"(next[g * 32 + 2]),  "r"(next[g * 32 + 10]),
                                            "r"(next[g * 32 + 18]), "r"(next[g * 32 + 26]));
        }
        const int8_t* dstg = dst0 + ((unsigned(g) >> 1) * kActStride + (unsigned(g) & 1u) * 4096u);
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dstg), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dstg + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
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

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    static_assert(128 % (M * N) == 0);
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    // The three warp groups share the stage. One warp from each arrives on
    // a per-slot named barrier; only warp group zero waits and sends the
    // cluster arrivals so the other groups do not block on release.
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
#if TPOW_M2_NO_SELF_EMPTY
    if (lane < M * N && (M == 1 ? (lane % M == rank % M || lane / M == rank / M)
                                : ((lane % M == rank % M) != (lane / M == rank / M)))) {
#else
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
#endif
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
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

// wgmma variant: the WG's own consumed panel-1 A rows (8 KiB) hold the tile's pre-swizzled W5
// slice (two 32x128 B SW128 K-major panels, same virtual-K order as w5p); 8 async RS wgmmas.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    uint32_t a[8][4];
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
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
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

#if TPOW_HEAD_OPT && TPOW_HEAD_WGMMA
// Overlapped RS-WGMMA head epilogue:
// 1. Quantize kc=0..3 (consuming c[0..63] + preloaded first_bias) while cp.async.ca W5 arrives.
// 2. Wait on hbar and launch Batch 1 RS-WGMMA (kc=0..3); overlap kc=4..7 quantization (consuming c[64..127]).
// 3. Launch Batch 2 RS-WGMMA (kc=4..7), retire Batch 1 (warpgroup_wait<1>, freeing a0), and hide
//    next[128-split..127] = kOffset behind Batch 2 (leaving R0..R31 free for h[16]+a1[16] -> 0 spills).
// 4. Retire Batch 2, stage h[16] to slab, issue cp.reduce.async.bulk, hide next[0..128-split-1] = kOffset
//    behind the 24 KiB SMEM read, then wait_group.read 0 before releasing stage 1.
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, int row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg,
                                                     const uint2* prefetched, uint32_t* next) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;

    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = (kc == 0) ? prefetched[jj]
                                : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
            }
        }
        a0[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a0[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a0[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a0[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) x = 0;
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    }
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a0[kc][0], a0[kc][1], a0[kc][2], a0[kc][3], descriptor(bsm + kc * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + (kc + 4) * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[(kc + 4) * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[(kc + 4) * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
            }
        }
        a1[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a1[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a1[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a1[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    }
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a1[kc][0], a1[kc][1], a1[kc][2], a1[kc][3], descriptor(bsm + 4096 + kc * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    cute::warpgroup_wait<1>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    }

    // Window 1: repopulate high half of next[] while Batch 2 RS-WGMMA executes.
    constexpr int kSplit = 128 - TPOW_HEAD_MOV_SPLIT;
    #pragma unroll
    for (int i = kSplit; i < 128; ++i) {
        asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset));
    }

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    }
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
#if TPOW_PART_EVICT_FIRST
        uint64_t red_hint;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(red_hint));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(red_hint) : "memory");
#else
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab) : "memory");
#endif
    }

    // Window 2: repopulate low half of next[] while cp.reduce.async.bulk reads slab from SMEM.
    #pragma unroll
    for (int i = 0; i < kSplit; ++i) {
        asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset));
    }

    if (tid % 128 == 0) {
        asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
    }
    __syncwarp();
}
#endif

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    const unsigned steps = Full ? kTilesPerBlock : length;
    const unsigned active_steps = Full
        ? (kUseDioph ? (M == 1 ? kSideSteps : ((N == 4 && gridDim.x < kMainBlocks) ? kMidSteps : kMainSteps))
                     : kTilesPerBlock)
        : ((!trim_tail || M != 1 || blockIdx.x < kSideBlocks - 4) ? steps : (steps & ~3u));
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr int consumers = (TPOW_M2_NO_SELF_EMPTY && M == 2) ? (M + N - 2) : (M + N - 1);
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
    const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    constexpr bool kFastM2 = (M == 2 && (N == 8 || N == 4) && TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0 && TPOW_BLOCK384);
    const unsigned r_cta = blockIdx.x % M, c_cta = blockIdx.x / M % N;
    constexpr unsigned kPerPanelM2 = (N == 8) ? 4u : 2u;
    constexpr unsigned kBytesM2 = kXBytes / kPerPanelM2;
    const unsigned halfM2 = (N == 8) ? (c_cta >> 2) : (c_cta >> 1);
    const unsigned offM2 = (N == 8) ? ((c_cta & 3u) * kBytesM2) : ((c_cta & 1u) * kBytesM2);
    const unsigned x_slice_dst = kFastM2 ? (base + halfM2 * kPanelBytes + offM2) : 0u;
    const unsigned x_slice_src = kFastM2 ? (halfM2 * kActStride + offM2) : 0u;
    const unsigned row_cta_off = kFastM2 ? (((bid / 32u) * (32u * 384u) + r_cta * 192u) << 7) : 0u;
    const unsigned dst_w_cta   = kFastM2 ? (base + r_cta * kPanelBytes + kXBytes) : 0u;
    const unsigned w_cta_off   = kFastM2 ? ((r_cta * 4096u + ((bid / 2u) & 15u) * 256u) << 7) : 0u;
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
        const auto tx = transfer<HEAD>(tile, it, t);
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
        if (tx.x) {
            uint64_t activation;
            if constexpr (TPOW_X_HINT) {
                if (tile.x_evict_first)
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                else
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
            } else if constexpr (TPOW_TAIL_X_CACHE && M == 1) {
                if (blockIdx.x >= kSideBlocks - 4 && !tile.x_evict_first)
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                else
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
            } else {
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
            }
            if constexpr (kFastM2) {
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                const int8_t* input = x + row_cta_off + it * 6291456u + tx.panel * kActStride;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(x_slice_dst + s * kStageBytes),
                                "l"(input + x_slice_src), "r"(bar),
                                "h"(uint16_t(rowMask << r_cta)), "l"(activation), "n"(kBytesM2) : "memory");
            } else {
                const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                        "r"(bar), "l"(activation) : "memory");
                    }
                } else {
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    constexpr unsigned perPanel = N == 8 ? 4 : (N / 2);
                    constexpr unsigned bytes = kXBytes / perPanel;
                    if constexpr (N == 8) {
                        const unsigned half = c_cta >> 2, offset = (c_cta & 3u) * bytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset),
                                        "l"(input + half * kActStride + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r_cta)), "l"(activation), "n"(bytes) : "memory");
                    } else if constexpr (N == 4) {
                        const unsigned half = c_cta >> 1, offset = (c_cta & 1u) * bytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset),
                                        "l"(input + half * kActStride + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r_cta)), "l"(activation), "n"(bytes) : "memory");
                    } else {
                        #pragma unroll
                        for (unsigned slice = c_cta; slice < 2 * perPanel; slice += N) {
                            unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], %5, [%2], %3, %4;"
                                         :: "r"(dst + half * kPanelBytes + offset),
                                            "l"(input + half * kActStride + offset), "r"(bar),
                                            "h"(uint16_t(rowMask << r_cta)), "l"(activation), "n"(bytes) : "memory");
                        }
                    }
                }
            }
        }
        if (tx.w) {
            uint64_t policy;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
            if constexpr (kFastM2) {
                const int8_t* src = w + w_cta_off + (tx.panel << 19);
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst_w_cta + s * kStageBytes), "l"(src), "r"(bar),
                                "h"(uint16_t(3u << (2 * c_cta))), "l"(policy) : "memory");
            } else {
                #pragma unroll
                for (unsigned p = r_cta; p < 2; p += M) {
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                    unsigned b = dst + p * kPanelBytes + kXBytes;
                    if constexpr (M == 1) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                    } else {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3, %4;"
                                     :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c_cta))), "l"(policy) : "memory");
                    }
                }
            }
        }
    };
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < active_steps) {
            const auto tile = tile_at<M, N, Full>(bid, it, steps);
            issue_tile(tile, it, t);
        }
    };
    issue(0, 0);

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
#if TPOW_WG_K32_SHFL
    uint32_t axq[4], bwq[4];
    #pragma unroll
    for (unsigned q = 0; q < 4; ++q) {
        unsigned k = q;
        if constexpr (Full) {
            if (wg == 1 && (q & 1)) k = 4 - q;
            if (wg == 2 && (q == 0 || q == 3)) k = 3 - q;
        }
        const unsigned a = ax + (k / 2) * 256 + (k % 2) * 2;
        const unsigned b = bw + wire::mma_step<TPOW_W_SWIZZLE>(k);
        axq[q] = Full ? __shfl_sync(0xffffffff, a, 0) : a;
        bwq[q] = Full ? __shfl_sync(0xffffffff, b, 0) : b;
    }
#endif
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < active_steps; ++iter) {
        const auto tile = tile_at<M, N, Full>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (HEAD && !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA)) ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint4 first_bias4[2]{};
        uint2 first_bias2[4]{};
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
#if TPOW_SASS_DIET
            if (tid < 32 && elected) {
                if (t < 15) issue_tile(tile, iter, t + 1);
                else if (iter + 1 < active_steps) issue_tile(tile_at<M, N, Full>(bid, iter + 1, steps), iter + 1, 0);
            }
#else
            issue(iter + (t + 1) / 16, (t + 1) % 16);
#endif
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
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
#if TPOW_WG_K32_SHFL
                    const uint32_t a = axq[j], b = bwq[j];
                    mma((2ull<<62 | 32ull<<32) | (a + slab), high | (b + slab), c, true,
                        std::make_index_sequence<128>{});
#else
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2),
                        high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
#endif
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // WG0 issues both stages. The other groups may retire an even
            // stage once the immediately following odd stage has been submitted.
            if ((wg==2) && true) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M,N>(release,0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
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
#endif
            if constexpr (!HEAD) {
                if (t == 15) {
                    const unsigned bsrc = __cvta_generic_to_shared(tile_bias + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias4[0].x), "=r"(first_bias4[0].y),
                                   "=r"(first_bias4[0].z), "=r"(first_bias4[0].w)
                                 : "r"(bsrc) : "memory");
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4 + 64];"
                                 : "=r"(first_bias4[1].x), "=r"(first_bias4[1].y),
                                   "=r"(first_bias4[1].z), "=r"(first_bias4[1].w)
                                 : "r"(bsrc) : "memory");
                }
            } else if constexpr (TPOW_HEAD_OPT && TPOW_HEAD_WGMMA) {
                if (t == 15) {
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias2[j].x), "=r"(first_bias2[j].y) : "r"(src) : "memory");
                    }
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage<M, N>(release, s);
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
#if TPOW_HEAD_OPT
            head_epilogue_wg_opt(c, row, tile_bias, part, base + kStageBytes,
                                 base + kHeadBarOffset, iter & 1, wg, first_bias2, next);
#else
            head_epilogue_wg(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
#endif
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1);
        } else {
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias4, next);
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

// Pack natural row-major W5[32][4096] into m16n8k32 B fragments matching head_epilogue's A
// packing: w5p[k32][n8][lane] = {W5[8n8+g][32k32 + {2t, 2t+1, 8+2t, 9+2t}],
//                                W5[8n8+g][32k32 + 16 + {2t, 2t+1, 8+2t, 9+2t}]}.
__global__ void __launch_bounds__(128) pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint2* __restrict__ w5p) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + lane / 4) * 4096;
    uint32_t b0 = r[P4[k32 * 32 + 2 * t]] | (r[P4[k32 * 32 + 2 * t + 1]] << 8) | (r[P4[k32 * 32 + 8 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 9 + 2 * t]]) << 24);
    uint32_t b1 = r[P4[k32 * 32 + 16 + 2 * t]] | (r[P4[k32 * 32 + 17 + 2 * t]] << 8) | (r[P4[k32 * 32 + 24 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 25 + 2 * t]]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}

// The following permutation, repacking kernels and model preprocessing come from
// 0x471 754938a1-adc3-40a6-beee-67c9b91812ac, with per-layer event publication.
// Ordering from dadon dadd2447-6a39-4f0b-a4e6-25a09dc3a398.
// Batch all 16 independent groups. Read canonical PRG rows directly.
// Applying a common K permutation to both operands leaves Hamming invariant.
#if TPOW_MNN_D4_4096 || TPOW_D4_2048 || TPOW_TORUS_DP
constexpr int kBmma128Smem = 2 * 128 * 36 * int(sizeof(uint32_t)) * 2; // 73,728 B -> 2 CTAs/SM on H100

#if TPOW_MNN_D4_4096
// Single-layer 4096x4096 (16.0 MiB, 8 MiB/uGPU L2-resident) binary-XOR-popc distance matrix.
// 528 lower-triangle 128x128 CTAs (2 waves on 132 SMs @ 2 CTAs/SM) with PRMT transpose & uint4 stores.
__global__ void __launch_bounds__(256, 2)
bmma_dist_128x128_1layer(const int8_t* __restrict__ raw_w_layer, uint8_t* __restrict__ dist_4096) {
    extern __shared__ unsigned char smem_dyn[];
    uint32_t (*sA)[128][36] = reinterpret_cast<uint32_t (*)[128][36]>(smem_dyn);
    uint32_t (*sB)[128][36] = reinterpret_cast<uint32_t (*)[128][36]>(smem_dyn + 2u * 128u * 36u * sizeof(uint32_t));

    const int bid = int(blockIdx.x); // 0..527 (32*33/2 lower-triangle 128x128 tiles)
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int row0 = by * 128, col0 = bx * 128;
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_layer);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r = idx >> 3, c = idx & 7;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
            const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
            const uint4* srcA = wp + size_t(row0 + r) * 256u + size_t(p * 8 + c);
            const uint4* srcB = wp + size_t(col0 + r) * 256u + size_t(p * 8 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
#else
            reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
            reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
#endif
        }
    };

    int acc[2][8][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

    for (int p = 0; p < 32; ++p) {
        const int st = p & 1;
        if (p + 1 < 32) {
            load_stage(p + 1, st ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.commit_group;" ::: "memory");
#endif
        }
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t a0[2], a1[2], a2[2], a3[2];
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                a0[mi] = sA[st][ar][kw];
                a1[mi] = sA[st][ar + 8][kw];
                a2[mi] = sA[st][ar][kw + 4];
                a3[mi] = sA[st][ar + 8][kw + 4];
            }
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
                const int br = wx * 64 + nj * 8 + g;
                const uint32_t b0 = sB[st][br][kw];
                const uint32_t b1 = sB[st][br][kw + 4];
                #pragma unroll
                for (int mi = 0; mi < 2; ++mi) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0[mi]), "r"(a1[mi]), "r"(a2[mi]), "r"(a3[mi]), "r"(b0), "r"(b1));
#else
                    (void)d; (void)b0; (void)b1;
#endif
                }
            }
        }
        if (p + 1 < 32) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

    __syncthreads();
    uint8_t* sOut  = smem_dyn;
    uint8_t* sOutT = smem_dyn + 16384u;
    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int r_lo = wy * 32 + mi * 16 + g;
        const int r_hi = r_lo + 8;
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int c_lo = wx * 64 + nj * 8 + t * 2;
            const uint16_t p_lo = uint16_t(q8(acc[mi][nj][0])) | (uint16_t(q8(acc[mi][nj][1])) << 8);
            const uint16_t p_hi = uint16_t(q8(acc[mi][nj][2])) | (uint16_t(q8(acc[mi][nj][3])) << 8);
            *reinterpret_cast<uint16_t*>(&sOut[r_lo * 128 + c_lo]) = p_lo;
            *reinterpret_cast<uint16_t*>(&sOut[r_hi * 128 + c_lo]) = p_hi;
        }
    }
    __syncthreads();

    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int idx = tid + i * 256;
        const int r = idx >> 3, c = idx & 7;
        reinterpret_cast<uint4*>(dist_4096 + size_t(row0 + r) * 4096u + col0)[c] =
            reinterpret_cast<const uint4*>(&sOut[r * 128])[c];
    }

    if (by != bx) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int blk = tid + i * 256;
            const int br = blk >> 5, bc = blk & 31;
            const uint32_t w0 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 0) * 128 + bc * 4]);
            const uint32_t w1 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 1) * 128 + bc * 4]);
            const uint32_t w2 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 2) * 128 + bc * 4]);
            const uint32_t w3 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 3) * 128 + bc * 4]);
            const uint32_t t0 = __byte_perm(w0, w1, 0x5140u);
            const uint32_t t1 = __byte_perm(w2, w3, 0x5140u);
            const uint32_t t2 = __byte_perm(w0, w1, 0x7362u);
            const uint32_t t3 = __byte_perm(w2, w3, 0x7362u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 0) * 128 + br * 4]) = __byte_perm(t0, t1, 0x5410u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 1) * 128 + br * 4]) = __byte_perm(t0, t1, 0x7632u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 2) * 128 + br * 4]) = __byte_perm(t2, t3, 0x5410u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 3) * 128 + br * 4]) = __byte_perm(t2, t3, 0x7632u);
        }
        __syncthreads();
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(dist_4096 + size_t(col0 + r) * 4096u + row0)[c] =
                reinterpret_cast<const uint4*>(&sOutT[r * 128])[c];
        }
    }
}

struct MnnScratch {
    uint32_t used_hot[128];
    uint16_t nn_hot[4096];
    uint16_t pairs[2048][2];
    uint32_t pair_cnt;
    uint32_t used_cool[64];
    uint16_t nn_cool[2048];
    uint32_t quad_cnt;
    uint16_t quads[1024][4];
};

__global__ void __launch_bounds__(256)
mnn_init_scratch(MnnScratch* __restrict__ sc) {
    const int tid = int(threadIdx.x);
    if (tid < 128) sc->used_hot[tid] = 0u;
    if (tid < 64)  sc->used_cool[tid] = 0u;
    if (tid == 0) { sc->pair_cnt = 0u; sc->quad_cnt = 0u; }
}

__global__ void __launch_bounds__(256)
mnn_hot_scan_4096(const uint8_t* __restrict__ dist, MnnScratch* __restrict__ sc) {
    __shared__ uint32_t s_used[128];
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    if (tid < 128) s_used[tid] = sc->used_hot[tid];
    __syncthreads();

    const int wid = int(blockIdx.x) * 8 + warp;
    const int nwarps = int(gridDim.x) * 8;
    for (int u = wid; u < 4096; u += nwarps) {
        if (s_used[u >> 5] & (1u << (u & 31))) {
            if (lane == 0) sc->nn_hot[u] = 0xffffu;
            continue;
        }
        const uint4* row_v4 = reinterpret_cast<const uint4*>(dist + size_t(u) * 4096u);
        uint32_t best = 0xffffffffu;
        #pragma unroll
        for (int it = 0; it < 8; ++it) {
            const int col0 = (it * 32 + lane) * 16;
            const uint32_t um = s_used[col0 >> 5];
            uint32_t used16 = (col0 & 16) ? (um >> 16) : (um & 0xffffu);
            if ((u >> 4) == (col0 >> 4)) used16 |= (1u << (u & 15));
            if (used16 != 0xffffu) {
                const uint4 v = row_v4[it * 32 + lane];
                const uint32_t ws[4] = {v.x, v.y, v.z, v.w};
                #pragma unroll
                for (int w = 0; w < 4; ++w) {
                    const uint32_t ww = ws[w];
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        const int bit = w * 4 + b;
                        if (!(used16 & (1u << bit))) {
                            const uint32_t d = (ww >> (b * 8)) & 255u;
                            best = min(best, (d << 12) | uint32_t(col0 + bit));
                        }
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) sc->nn_hot[u] = (best == 0xffffffffu) ? 0xffffu : uint16_t(best & 4095u);
    }
}

__global__ void __launch_bounds__(256)
mnn_hot_commit_4096(MnnScratch* __restrict__ sc) {
    const int u = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (u >= 4096) return;
    if (sc->used_hot[u >> 5] & (1u << (u & 31))) return;
    const uint16_t v = sc->nn_hot[u];
    if (v != 0xffffu && u < int(v) && sc->nn_hot[v] == uint16_t(u)) {
        const uint32_t idx = atomicAdd(&sc->pair_cnt, 1u);
        sc->pairs[idx][0] = uint16_t(u);
        sc->pairs[idx][1] = v;
        atomicOr(&sc->used_hot[u >> 5], 1u << (u & 31));
        atomicOr(&sc->used_hot[v >> 5], 1u << (v & 31));
    }
}

__global__ void __launch_bounds__(256)
mnn_hot_cleanup_4096(const uint8_t* __restrict__ dist, MnnScratch* __restrict__ sc) {
    __shared__ uint32_t s_best[2][8];
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const uint32_t um = sc->used_hot[tid >> 1];
    uint16_t my_used = uint16_t((tid & 1) ? (um >> 16) : (um & 0xffffu));

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    const int start_p = int(sc->pair_cnt);
    for (int p = start_p; p < 2048; ++p) {
        const uint32_t cand = (my_used != 0xffffu)
            ? uint32_t(tid * 16 + (__ffs(int(~uint32_t(my_used))) - 1))
            : 0xffffffffu;
        const int a = int(block_min(cand, 0) & 4095u);
        if ((a >> 4) == tid) my_used |= uint16_t(1u << (a & 15));

        const uint4 v = reinterpret_cast<const uint4*>(dist + size_t(a) * 4096u)[tid];
        uint32_t best = 0xffffffffu;
        if (my_used != 0xffffu) {
            const uint32_t ws[4] = {v.x, v.y, v.z, v.w};
            const uint32_t col_base = uint32_t(tid * 16);
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                const uint32_t ww = ws[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(my_used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << 12) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int b_idx = int(block_min(best, 1) & 4095u);
        if ((b_idx >> 4) == tid) my_used |= uint16_t(1u << (b_idx & 15));
        if (tid == 0) {
            sc->pairs[p][0] = uint16_t(a);
            sc->pairs[p][1] = uint16_t(b_idx);
        }
    }
    if (tid == 0) sc->pair_cnt = 2048u;
}

__global__ void __launch_bounds__(256)
mnn_cool_scan_2048(const uint8_t* __restrict__ dist, MnnScratch* __restrict__ sc) {
    __shared__ uint32_t s_used[64];
    __shared__ uint16_t s_pairs[2048][2];
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    if (tid < 64) s_used[tid] = sc->used_cool[tid];
    for (int i = tid; i < 2048; i += 256) {
        s_pairs[i][0] = sc->pairs[i][0];
        s_pairs[i][1] = sc->pairs[i][1];
    }
    __syncthreads();

    const int wid = int(blockIdx.x) * 8 + warp;
    const int nwarps = int(gridDim.x) * 8;
    for (int p = wid; p < 2048; p += nwarps) {
        if (s_used[p >> 5] & (1u << (p & 31))) {
            if (lane == 0) sc->nn_cool[p] = 0xffffu;
            continue;
        }
        const uint8_t* ra = dist + size_t(s_pairs[p][0]) * 4096u;
        const uint8_t* rb = dist + size_t(s_pairs[p][1]) * 4096u;
        uint32_t best = 0xffffffffu;
        for (int q = lane; q < 2048; q += 32) {
            if (q == p || (s_used[q >> 5] & (1u << (q & 31)))) continue;
            const uint16_t c = s_pairs[q][0], d = s_pairs[q][1];
            const uint32_t c0 = uint32_t(rb[c]) + uint32_t(ra[d]);
            const uint32_t c1 = uint32_t(rb[d]) + uint32_t(ra[c]);
            best = min(best, (min(c0, c1) << 11) | uint32_t(q));
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) sc->nn_cool[p] = (best == 0xffffffffu) ? 0xffffu : uint16_t(best & 2047u);
    }
}

__global__ void __launch_bounds__(256)
mnn_cool_commit_2048(const uint8_t* __restrict__ dist, MnnScratch* __restrict__ sc) {
    const int p = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (p >= 2048) return;
    if (sc->used_cool[p >> 5] & (1u << (p & 31))) return;
    const uint16_t q = sc->nn_cool[p];
    if (q != 0xffffu && p < int(q) && sc->nn_cool[q] == uint16_t(p)) {
        const uint16_t a = sc->pairs[p][0], b = sc->pairs[p][1];
        const uint16_t c = sc->pairs[q][0], d = sc->pairs[q][1];
        const uint32_t c0 = uint32_t(dist[size_t(b) * 4096u + c]) + uint32_t(dist[size_t(a) * 4096u + d]);
        const uint32_t c1 = uint32_t(dist[size_t(b) * 4096u + d]) + uint32_t(dist[size_t(a) * 4096u + c]);
        const uint32_t idx = atomicAdd(&sc->quad_cnt, 1u);
        sc->quads[idx][0] = a;
        sc->quads[idx][1] = b;
        sc->quads[idx][2] = (c0 <= c1) ? c : d;
        sc->quads[idx][3] = (c0 <= c1) ? d : c;
        atomicOr(&sc->used_cool[p >> 5], 1u << (p & 31));
        atomicOr(&sc->used_cool[q >> 5], 1u << (q & 31));
    }
}

__global__ void __launch_bounds__(256)
mnn_cool_cleanup_2048(const uint8_t* __restrict__ dist, MnnScratch* __restrict__ sc) {
    __shared__ uint32_t s_best[2][8];
    __shared__ uint16_t s_pairs[2048][2];
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    for (int i = tid; i < 2048; i += 256) {
        s_pairs[i][0] = sc->pairs[i][0];
        s_pairs[i][1] = sc->pairs[i][1];
    }
    __syncthreads();

    const uint32_t um = sc->used_cool[tid >> 2];
    uint8_t my_used = uint8_t((um >> ((tid & 3) * 8)) & 0xffu);

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    const int start_q = int(sc->quad_cnt);
    for (int qi = start_q; qi < 1024; ++qi) {
        const uint32_t cand = (my_used != 0xffu)
            ? uint32_t(tid * 8 + (__ffs(int(~uint32_t(my_used))) - 1))
            : 0xffffffffu;
        const int p = int(block_min(cand, 0) & 2047u);
        if ((p >> 3) == tid) my_used |= uint8_t(1u << (p & 7));

        const uint16_t a = s_pairs[p][0], b = s_pairs[p][1];
        const uint8_t* ra = dist + size_t(a) * 4096u;
        const uint8_t* rb = dist + size_t(b) * 4096u;
        uint32_t best = 0xffffffffu;
        if (my_used != 0xffu) {
            #pragma unroll
            for (int bit = 0; bit < 8; ++bit) {
                if (!(my_used & (1u << bit))) {
                    const int q = tid * 8 + bit;
                    const uint16_t c = s_pairs[q][0], d = s_pairs[q][1];
                    const uint32_t c0 = uint32_t(rb[c]) + uint32_t(ra[d]);
                    const uint32_t c1 = uint32_t(rb[d]) + uint32_t(ra[c]);
                    best = min(best, (min(c0, c1) << 11) | uint32_t(q));
                }
            }
        }
        const int q_idx = int(block_min(best, 1) & 2047u);
        if ((q_idx >> 3) == tid) my_used |= uint8_t(1u << (q_idx & 7));
        if (tid == 0) {
            const uint16_t c = s_pairs[q_idx][0], d = s_pairs[q_idx][1];
            const uint32_t c0 = uint32_t(rb[c]) + uint32_t(ra[d]);
            const uint32_t c1 = uint32_t(rb[d]) + uint32_t(ra[c]);
            sc->quads[qi][0] = a;
            sc->quads[qi][1] = b;
            sc->quads[qi][2] = (c0 <= c1) ? c : d;
            sc->quads[qi][3] = (c0 <= c1) ? d : c;
        }
    }
    if (tid == 0) sc->quad_cnt = 1024u;
}

// 4-CTA parallel Dihedral D4 Stride-8 Quad Chaining over 4096-row MNN quads (4:1 ratio).
// Each CTA chains 256 quads (1 quad/thread, 4 tiles of 256 rows) into perm_layer[cta*1024 ..].
__global__ void __launch_bounds__(256)
d4_subchain_4096_u8(const uint8_t* __restrict__ dist_4096, const MnnScratch* __restrict__ sc,
                    uint16_t* __restrict__ perm_layer) {
    __shared__ uint16_t sq[256][4];
    __shared__ uint32_t s_best[2][8];
    __shared__ uint16_t s_prev[2][4];
    __shared__ uint16_t s_first[2][4];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int cta = int(blockIdx.x); // 0..3
    const int q_base = cta * 256;
    const uint16_t a0 = sc->quads[q_base + tid][0];
    const uint16_t a1 = sc->quads[q_base + tid][1];
    const uint16_t a2 = sc->quads[q_base + tid][2];
    const uint16_t a3 = sc->quads[q_base + tid][3];
    sq[tid][0] = a0; sq[tid][1] = a1; sq[tid][2] = a2; sq[tid][3] = a3;

    const uint32_t se = uint32_t(dist_4096[size_t(a0) * 4096u + a1])
                      + uint32_t(dist_4096[size_t(a2) * 4096u + a3]);
    const uint32_t so = uint32_t(dist_4096[size_t(a1) * 4096u + a2])
                      + uint32_t(dist_4096[size_t(a3) * 4096u + a0]);
    const uint32_t pe = (se > so) ? (se - so) : 0u;
    const uint32_t po = (so > se) ? (so - se) : 0u;
    bool used = false;
    __syncthreads();

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int slot = 0; slot < 256; ++slot) {
        const int par = slot & 1;
        const int tpos = slot & 63;
        int wq, wori = 0;
        if (tpos < 2) {
            const uint32_t cand = !used ? ((uint32_t(tid) << 1) | (pe > 0u ? 1u : 0u)) : 0xffffffffu;
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 1) & 255u);
            wori = int(win & 1u);
        } else {
            const bool close = (tpos >= 62);
            const uint8_t* r0 = dist_4096 + size_t(s_prev[par][0]) * 4096u;
            const uint8_t* r1 = dist_4096 + size_t(s_prev[par][1]) * 4096u;
            const uint8_t* r2 = dist_4096 + size_t(s_prev[par][2]) * 4096u;
            const uint8_t* r3 = dist_4096 + size_t(s_prev[par][3]) * 4096u;
            const uint8_t* f0 = close ? (dist_4096 + size_t(s_first[par][0]) * 4096u) : nullptr;
            const uint8_t* f1 = close ? (dist_4096 + size_t(s_first[par][1]) * 4096u) : nullptr;
            const uint8_t* f2 = close ? (dist_4096 + size_t(s_first[par][2]) * 4096u) : nullptr;
            const uint8_t* f3 = close ? (dist_4096 + size_t(s_first[par][3]) * 4096u) : nullptr;

            uint32_t best = 0xffffffffu;
            if (!used) {
                const uint32_t d00 = r0[a0] + (close ? f0[a0] : 0u);
                const uint32_t d01 = r0[a1] + (close ? f0[a1] : 0u);
                const uint32_t d02 = r0[a2] + (close ? f0[a2] : 0u);
                const uint32_t d03 = r0[a3] + (close ? f0[a3] : 0u);
                const uint32_t d10 = r1[a0] + (close ? f1[a0] : 0u);
                const uint32_t d11 = r1[a1] + (close ? f1[a1] : 0u);
                const uint32_t d12 = r1[a2] + (close ? f1[a2] : 0u);
                const uint32_t d13 = r1[a3] + (close ? f1[a3] : 0u);
                const uint32_t d20 = r2[a0] + (close ? f2[a0] : 0u);
                const uint32_t d21 = r2[a1] + (close ? f2[a1] : 0u);
                const uint32_t d22 = r2[a2] + (close ? f2[a2] : 0u);
                const uint32_t d23 = r2[a3] + (close ? f2[a3] : 0u);
                const uint32_t d30 = r3[a0] + (close ? f3[a0] : 0u);
                const uint32_t d31 = r3[a1] + (close ? f3[a1] : 0u);
                const uint32_t d32 = r3[a2] + (close ? f3[a2] : 0u);
                const uint32_t d33 = r3[a3] + (close ? f3[a3] : 0u);

                const uint32_t c0 = (d00 + d11 + d22 + d33) * 4u + pe;
                const uint32_t c1 = (d01 + d12 + d23 + d30) * 4u + po;
                const uint32_t c2 = (d02 + d13 + d20 + d31) * 4u + pe;
                const uint32_t c3 = (d03 + d10 + d21 + d32) * 4u + po;
                const uint32_t c4 = (d00 + d13 + d22 + d31) * 4u + po;
                const uint32_t c5 = (d01 + d10 + d23 + d32) * 4u + pe;
                const uint32_t c6 = (d02 + d11 + d20 + d33) * 4u + po;
                const uint32_t c7 = (d03 + d12 + d21 + d30) * 4u + pe;

                uint32_t bval = (c0 << 3) | 0u;
                bval = min(bval, (c1 << 3) | 1u);
                bval = min(bval, (c2 << 3) | 2u);
                bval = min(bval, (c3 << 3) | 3u);
                bval = min(bval, (c4 << 3) | 4u);
                bval = min(bval, (c5 << 3) | 5u);
                bval = min(bval, (c6 << 3) | 6u);
                bval = min(bval, (c7 << 3) | 7u);
                best = ((bval >> 3) << 11) | (uint32_t(tid) << 3) | (bval & 7u);
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & 255u);
            wori = int(win & 7u);
        }

        if (wq == tid) used = true;
        if (tid < 4) {
            const int idx_in_q = (wori < 4) ? ((tid + wori) & 3) : (((wori - 4) - tid) & 3);
            const uint16_t u = sq[wq][idx_in_q];
            s_prev[par][tid] = u;
            if (tpos < 2) s_first[par][tid] = u;
            const int tile = slot >> 6;
            const int s_in_tile = (slot & 63) >> 1;
            perm_layer[cta * 1024 + tile * 256 + s_in_tile * 8 + par * 4 + tid] = u;
        }
        __syncthreads();
    }
}
#endif // TPOW_MNN_D4_4096

#if TPOW_D4_2048 || TPOW_TORUS_DP

// 2-CTA/SM 128x128 2-stage cp.async.cg binary-XOR-popc distance matrix for GSIZE=2048 (32 MiB, L2-resident).
// Uses PRMT in-SMEM transpose + 100% coalesced uint4 (STG.E.128) global stores.
__global__ void __launch_bounds__(256, 2)
bmma_dist_128x128_vec2048(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    extern __shared__ unsigned char smem_dyn[];
    uint32_t (*sA)[128][36] = reinterpret_cast<uint32_t (*)[128][36]>(smem_dyn);
    uint32_t (*sB)[128][36] = reinterpret_cast<uint32_t (*)[128][36]>(smem_dyn + 2u * 128u * 36u * sizeof(uint32_t));

    const int bid = int(blockIdx.x); // 0..135 (16*17/2 lower-triangle 128x128 tiles)
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.y); // 0..7 (4 layers x 2 groups of 2048 rows)
    const int g0 = grp * 2048;
    const int row0 = by * 128, col0 = bx * 128;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r = idx >> 3, c = idx & 7;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
            const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
            const uint4* srcA = wp + size_t(g0 + row0 + r) * 256u + size_t(p * 8 + c);
            const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
#else
            reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
            reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
#endif
        }
    };

    int acc[2][8][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

    for (int p = 0; p < 32; ++p) {
        const int st = p & 1;
        if (p + 1 < 32) {
            load_stage(p + 1, st ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.commit_group;" ::: "memory");
#endif
        }
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t a0[2], a1[2], a2[2], a3[2];
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                a0[mi] = sA[st][ar][kw];
                a1[mi] = sA[st][ar + 8][kw];
                a2[mi] = sA[st][ar][kw + 4];
                a3[mi] = sA[st][ar + 8][kw + 4];
            }
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
                const int br = wx * 64 + nj * 8 + g;
                const uint32_t b0 = sB[st][br][kw];
                const uint32_t b1 = sB[st][br][kw + 4];
                #pragma unroll
                for (int mi = 0; mi < 2; ++mi) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0[mi]), "r"(a1[mi]), "r"(a2[mi]), "r"(a3[mi]), "r"(b0), "r"(b1));
#else
                    (void)d; (void)b0; (void)b1;
#endif
                }
            }
        }
        if (p + 1 < 32) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

    __syncthreads();
    uint8_t* sOut  = smem_dyn;
    uint8_t* sOutT = smem_dyn + 16384u;
    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int r_lo = wy * 32 + mi * 16 + g;
        const int r_hi = r_lo + 8;
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int c_lo = wx * 64 + nj * 8 + t * 2;
            const uint16_t p_lo = uint16_t(q8(acc[mi][nj][0])) | (uint16_t(q8(acc[mi][nj][1])) << 8);
            const uint16_t p_hi = uint16_t(q8(acc[mi][nj][2])) | (uint16_t(q8(acc[mi][nj][3])) << 8);
            *reinterpret_cast<uint16_t*>(&sOut[r_lo * 128 + c_lo]) = p_lo;
            *reinterpret_cast<uint16_t*>(&sOut[r_hi * 128 + c_lo]) = p_hi;
        }
    }
    __syncthreads();

    uint8_t* dst = dist_u8 + size_t(grp) * 2048u * 2048u;
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int idx = tid + i * 256;
        const int r = idx >> 3, c = idx & 7;
        reinterpret_cast<uint4*>(dst + size_t(row0 + r) * 2048u + col0)[c] =
            reinterpret_cast<const uint4*>(&sOut[r * 128])[c];
    }

    if (by != bx) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int blk = tid + i * 256;
            const int br = blk >> 5, bc = blk & 31;
            const uint32_t w0 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 0) * 128 + bc * 4]);
            const uint32_t w1 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 1) * 128 + bc * 4]);
            const uint32_t w2 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 2) * 128 + bc * 4]);
            const uint32_t w3 = *reinterpret_cast<const uint32_t*>(&sOut[(br * 4 + 3) * 128 + bc * 4]);
            const uint32_t t0 = __byte_perm(w0, w1, 0x5140u);
            const uint32_t t1 = __byte_perm(w2, w3, 0x5140u);
            const uint32_t t2 = __byte_perm(w0, w1, 0x7362u);
            const uint32_t t3 = __byte_perm(w2, w3, 0x7362u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 0) * 128 + br * 4]) = __byte_perm(t0, t1, 0x5410u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 1) * 128 + br * 4]) = __byte_perm(t0, t1, 0x7632u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 2) * 128 + br * 4]) = __byte_perm(t2, t3, 0x5410u);
            *reinterpret_cast<uint32_t*>(&sOutT[(bc * 4 + 3) * 128 + br * 4]) = __byte_perm(t2, t3, 0x7632u);
        }
        __syncthreads();
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(dst + size_t(col0 + r) * 2048u + row0)[c] =
                reinterpret_cast<const uint4*>(&sOutT[r * 128])[c];
        }
    }
}

#if TPOW_TORUS_DP
// L2-resident GSIZE=2048 Meet-in-the-Middle 4x32 Torus DP (C_4 x C_32):
// Jointly minimizes asymmetric 21:18 hot/cool intra-quad 4-cycle + 23 * inter-quad stride-8 32-cycle.
// Single-ballot Top-32 per lane guarantees 4 <= s_kc[ci] <= 32 unconditionally (Hall's Marriage Theorem).
__global__ void __launch_bounds__(256)
torus_dp2048_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    constexpr uint32_t kWHot = 21u;
    constexpr uint32_t kWCool = 18u;
    constexpr uint32_t kWStride8 = 23u;
    __shared__ uint32_t s_red[8];
    __shared__ uint32_t s_wpick[4][32];
    __shared__ uint16_t s_cand[4][32];
    __shared__ uint16_t s_scost[4][32];
    __shared__ int      s_kc[4];
    __shared__ uint8_t  s_d1[2][32][36];
    __shared__ uint8_t  s_d3[2][32][36];
    __shared__ uint16_t s_win_quad[4];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * 2048, in_layer_off = g0 & 4095;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 2048u * 2048u;
    const uint32_t col_base = uint32_t(tid * 8);
    uint8_t used = 0u;

    auto block_min = [&](uint32_t v) -> uint32_t {
        __syncthreads();
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_red[warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_red[lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int tor = 0; tor < 16; ++tor) {
        const int tile = tor >> 1, par = tor & 1;
        const int base_row = g0 + tile * 256 + par * 4;
        int first[4], prev[4];

        // Slot s = 0: seed 4-cycle (a, b, c, d)
        {
            const uint32_t cand = (used != 0xffu)
                ? (col_base + uint32_t(__ffs(int(~uint32_t(used))) - 1))
                : 0xffffffffu;
            const int a_idx = int(block_min(cand) & 2047u);
            if ((a_idx >> 3) == tid) used |= uint8_t(1u << (a_idx & 7));

            const uint2 va = reinterpret_cast<const uint2*>(dgrp + size_t(a_idx) * 2048u)[tid];
            uint32_t best = 0xffffffffu;
            if (used != 0xffu) {
                const uint32_t wa[2] = {va.x, va.y};
                #pragma unroll
                for (int w = 0; w < 2; ++w) {
                    const uint32_t ww = wa[w];
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        const int bit = w * 4 + b;
                        if (!(used & (1u << bit))) {
                            const uint32_t d = (ww >> (b * 8)) & 255u;
                            best = min(best, (d << 11) | (col_base + uint32_t(bit)));
                        }
                    }
                }
            }
            const int b_idx = int(block_min(best) & 2047u);
            if ((b_idx >> 3) == tid) used |= uint8_t(1u << (b_idx & 7));

            const uint2 vb = reinterpret_cast<const uint2*>(dgrp + size_t(b_idx) * 2048u)[tid];
            best = 0xffffffffu;
            if (used != 0xffu) {
                const uint32_t wb[2] = {vb.x, vb.y};
                #pragma unroll
                for (int w = 0; w < 2; ++w) {
                    const uint32_t ww = wb[w];
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        const int bit = w * 4 + b;
                        if (!(used & (1u << bit))) {
                            const uint32_t d = (ww >> (b * 8)) & 255u;
                            best = min(best, (d << 11) | (col_base + uint32_t(bit)));
                        }
                    }
                }
            }
            const int c_idx = int(block_min(best) & 2047u);
            if ((c_idx >> 3) == tid) used |= uint8_t(1u << (c_idx & 7));

            const uint2 vc = reinterpret_cast<const uint2*>(dgrp + size_t(c_idx) * 2048u)[tid];
            best = 0xffffffffu;
            if (used != 0xffu) {
                const uint32_t wc[2] = {vc.x, vc.y};
                const uint32_t wa[2] = {va.x, va.y};
                #pragma unroll
                for (int w = 0; w < 2; ++w) {
                    const uint32_t wwc = wc[w], wwa = wa[w];
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        const int bit = w * 4 + b;
                        if (!(used & (1u << bit))) {
                            const uint32_t d = ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
                            best = min(best, (d << 11) | (col_base + uint32_t(bit)));
                        }
                    }
                }
            }
            const int d_idx = int(block_min(best) & 2047u);
            if ((d_idx >> 3) == tid) used |= uint8_t(1u << (d_idx & 7));

            first[0] = prev[0] = a_idx;
            first[1] = prev[1] = b_idx;
            first[2] = prev[2] = c_idx;
            first[3] = prev[3] = d_idx;
            if (tid < 4) perm[base_row + tid] = uint16_t(in_layer_off + first[tid]);
        }

        // Slots s = 1..31: Top-32 per lane + exact Meet-in-the-Middle 4-cycle DP
        for (int s = 1; s < 32; ++s) {
            const bool close_wrap = (s == 31);
            #pragma unroll
            for (int ci = 0; ci < 4; ++ci) {
                const uint2 vp = reinterpret_cast<const uint2*>(dgrp + size_t(prev[ci]) * 2048u)[tid];
                const uint2 vf = close_wrap
                    ? reinterpret_cast<const uint2*>(dgrp + size_t(first[ci]) * 2048u)[tid]
                    : make_uint2(0u, 0u);
                uint32_t k8[8];
                #pragma unroll
                for (int b = 0; b < 8; ++b) {
                    if (used & (1u << b)) {
                        k8[b] = 0xffffffffu;
                    } else {
                        const uint32_t wvp = (b < 4) ? vp.x : vp.y;
                        uint32_t d = (wvp >> ((b & 3) * 8)) & 255u;
                        if (close_wrap) {
                            const uint32_t wvf = (b < 4) ? vf.x : vf.y;
                            d += (wvf >> ((b & 3) * 8)) & 255u;
                        }
                        k8[b] = (d << 11) | (col_base + uint32_t(b));
                    }
                }
                #pragma unroll
                for (int p = 0; p < 4; ++p) {
                    uint32_t best = 0xffffffffu;
                    #pragma unroll
                    for (int b = 0; b < 8; ++b) best = min(best, k8[b]);
                    const uint32_t wmin = __reduce_min_sync(0xffffffffu, best);
                    if (lane == 0) s_wpick[ci][p * 8 + warp] = wmin;
                    if (wmin != 0xffffffffu) {
                        #pragma unroll
                        for (int b = 0; b < 8; ++b) {
                            if (k8[b] == wmin) k8[b] = 0xffffffffu;
                        }
                    }
                }
            }
            __syncthreads();

            if (warp < 4) {
                const int ci = warp;
                const uint32_t v0 = s_wpick[ci][lane];
                const uint32_t m0 = __ballot_sync(0xffffffffu, v0 != 0xffffffffu);
                if (v0 != 0xffffffffu) {
                    const int pos = __popc(m0 & ((1u << lane) - 1u));
                    s_cand[ci][pos]  = uint16_t(v0 & 2047u);
                    s_scost[ci][pos] = uint16_t((v0 >> 11) * kWStride8);
                }
                if (lane == 0) s_kc[ci] = __popc(m0);
            }
            __syncthreads();

            const int i02 = tid >> 3;
            const int grp4 = (tid & 7) * 4;
            const int kc1 = s_kc[1], kc3 = s_kc[3];
            #pragma unroll
            for (int side = 0; side < 2; ++side) {
                const int kc02 = s_kc[side * 2];
                if (i02 < kc02) {
                    const uint8_t* rptr = dgrp + size_t(s_cand[side * 2][i02]) * 2048u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        const int idx = grp4 + j;
                        s_d1[side][idx][i02] = (idx < kc1) ? rptr[s_cand[1][idx]] : 0u;
                        s_d3[side][idx][i02] = (idx < kc3) ? rptr[s_cand[3][idx]] : 0u;
                    }
                }
            }
            __syncthreads();

            const int kc0 = s_kc[0], kc2 = s_kc[2];
            uint32_t my_best_key = 0xffffffffu;
            uint16_t my_q0 = 0, my_q1 = 0, my_q2 = 0, my_q3 = 0;
            #pragma unroll
            for (int half = 0; half < 4; ++half) {
                const int pair_idx = tid + half * 256;
                const int i0 = pair_idx >> 5;
                const int i2 = pair_idx & 31;
                if (i0 < kc0 && i2 < kc2) {
                    const uint16_t u0 = s_cand[0][i0];
                    const uint16_t u2 = s_cand[2][i2];
                    if (u0 != u2) {
                        uint32_t b1_a = 0xffffffffu, b1_b = 0xffffffffu;
                        for (int j = 0; j < kc1; ++j) {
                            const uint16_t u1 = s_cand[1][j];
                            if (u1 != u0 && u1 != u2) {
                                const uint32_t c1 = uint32_t(s_scost[1][j]) +
                                    kWHot * uint32_t(s_d1[0][j][i0]) + kWCool * uint32_t(s_d1[1][j][i2]);
                                const uint32_t val = (c1 << 11) | uint32_t(u1);
                                if (val < b1_a) { b1_b = b1_a; b1_a = val; }
                                else if (val < b1_b) { b1_b = val; }
                            }
                        }
                        uint32_t b3_a = 0xffffffffu, b3_b = 0xffffffffu;
                        for (int j = 0; j < kc3; ++j) {
                            const uint16_t u3 = s_cand[3][j];
                            if (u3 != u0 && u3 != u2) {
                                const uint32_t c3 = uint32_t(s_scost[3][j]) +
                                    kWCool * uint32_t(s_d3[0][j][i0]) + kWHot * uint32_t(s_d3[1][j][i2]);
                                const uint32_t val = (c3 << 11) | uint32_t(u3);
                                if (val < b3_a) { b3_b = b3_a; b3_a = val; }
                                else if (val < b3_b) { b3_b = val; }
                            }
                        }
                        const uint16_t u1_a = uint16_t(b1_a & 2047u);
                        const uint16_t u3_a = uint16_t(b3_a & 2047u);
                        uint32_t best13;
                        uint16_t w1, w3;
                        if (u1_a != u3_a) {
                            best13 = (b1_a >> 11) + (b3_a >> 11);
                            w1 = u1_a; w3 = u3_a;
                        } else {
                            const uint32_t c_ab = (b1_a >> 11) + (b3_b >> 11);
                            const uint32_t c_ba = (b1_b >> 11) + (b3_a >> 11);
                            if (c_ab <= c_ba) {
                                best13 = c_ab;
                                w1 = u1_a; w3 = uint16_t(b3_b & 2047u);
                            } else {
                                best13 = c_ba;
                                w1 = uint16_t(b1_b & 2047u); w3 = u3_a;
                            }
                        }
                        const uint32_t tot = uint32_t(s_scost[0][i0]) + uint32_t(s_scost[2][i2]) + best13;
                        const uint32_t cand_key = (tot << 10) | uint32_t(pair_idx);
                        if (cand_key < my_best_key) {
                            my_best_key = cand_key;
                            my_q0 = u0; my_q1 = w1; my_q2 = u2; my_q3 = w3;
                        }
                    }
                }
            }

            const uint32_t global_win = block_min(my_best_key);
            if (((global_win & 1023u) & 255u) == uint32_t(tid) && my_best_key == global_win) {
                s_win_quad[0] = my_q0;
                s_win_quad[1] = my_q1;
                s_win_quad[2] = my_q2;
                s_win_quad[3] = my_q3;
            }
            __syncthreads();
            #pragma unroll
            for (int ci = 0; ci < 4; ++ci) {
                const int q = int(s_win_quad[ci]);
                prev[ci] = q;
                if ((q >> 3) == tid) used |= uint8_t(1u << (q & 7));
            }
            if (tid < 4) perm[base_row + 8 * s + tid] = uint16_t(in_layer_off + prev[tid]);
        }
    }
}
#endif // TPOW_TORUS_DP
#endif // TPOW_D4_2048 || TPOW_TORUS_DP
#endif // TPOW_MNN_D4_4096 || TPOW_D4_2048 || TPOW_TORUS_DP

#if !TPOW_TORUS_DP
#if TPOW_QUAD_4096 == 0 && TPOW_QUAD_PERM < 2
__global__ void __launch_bounds__(128)
bmma_dist1024_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // 4 layers x 4 independent groups
    const int g0 = grp * 1024;
    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
    int acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            int idx = tid + i * 128;
            int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(g0+row0+r)*256u+p*8+c];
            reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(g0+col0+r)*256u+p*8+c];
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
#endif

#if TPOW_QUAD_4096 > 0 || TPOW_QUAD_PERM == 2
// High-occupancy 64x64 2-stage cp.async.cg binary-XOR-popc distance matrix (36 KiB static SMEM, ~56 regs -> 4-5 CTAs/SM).
// Triangular block mapping eliminates all dead upper-triangle CTAs.
template<int GSIZE>
__global__ void __launch_bounds__(128)
bmma_dist_64x64_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    __shared__ __align__(16) uint32_t sA[2][64][36];
    __shared__ __align__(16) uint32_t sB[2][64][36];

    const int bid = int(blockIdx.x);
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.y);
    const int g0 = grp * GSIZE;
    const int row0 = by * 64, col0 = bx * 64;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 128;
            const int r = idx >> 3, c = idx & 7;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
            const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
            const uint4* srcA = wp + size_t(g0 + row0 + r) * 256u + size_t(p * 8 + c);
            const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
#else
            reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
            reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
#endif
        }
    };

    int acc[2][4][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

    for (int p = 0; p < 32; ++p) {
        const int st = p & 1;
        if (p + 1 < 32) {
            load_stage(p + 1, st ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.commit_group;" ::: "memory");
#endif
        }
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[st][br][kw];
                b1[nj] = sB[st][br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[st][ar][kw], a1 = sA[st][ar + 8][kw];
                const uint32_t a2 = sA[st][ar][kw + 4], a3 = sA[st][ar + 8][kw + 4];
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
        if (p + 1 < 32) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int r0 = row0 + wy * 32 + mi * 16 + g;
            const int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            const uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            const uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
            if (r0 >= c0)         { dst[size_t(r0) * GSIZE + c0]         = v0; dst[size_t(c0) * GSIZE + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * GSIZE + c0 + 1]     = v1; dst[size_t(c0 + 1) * GSIZE + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * GSIZE + c0]     = v2; dst[size_t(c0) * GSIZE + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * GSIZE + c0 + 1] = v3; dst[size_t(c0 + 1) * GSIZE + r0 + 8] = v3; }
        }
    }
}

// High-parallelism 8-bytes/thread (uint2) 4-cycle quad builder:
// GSIZE=1024 -> 128 threads (4 warps, 256 quads x 8 bytes = 6,144 scans/thread -> ~250 us).
// GSIZE=2048 -> 256 threads (8 warps, 512 quads x 8 bytes = 12,288 scans/thread).
// GSIZE=4096 -> 512 threads (16 warps, 1024 quads x 8 bytes).
template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 8)
quad_fast_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    constexpr int kThreads = GSIZE / 8;
    constexpr int kWarps = kThreads / 32;
    constexpr int kShift = (GSIZE == 1024) ? 10 : ((GSIZE == 2048) ? 11 : 12);
    constexpr uint32_t kMask = uint32_t(GSIZE - 1);
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    uint8_t used = 0u;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int q = 0; q < GSIZE / 4; ++q) {
        // 0) Lowest unused seed a (zero global memory loads).
        const uint32_t cand = (used != 0xffu)
            ? uint32_t(tid * 8 + (__ffs(int(~uint32_t(used))) - 1))
            : 0xffffffffu;
        const int a = int(block_min(cand, 0) & kMask);
        if ((a >> 3) == tid) {
            perm[g0 + 4 * q + 0] = uint16_t((g0 & 4095) + a);
            used |= uint8_t(1u << (a & 7));
        }

        // 1) Pick unused b minimizing dist(a, b); keep row a in va for step 3.
        const uint2 va = reinterpret_cast<const uint2*>(dgrp + size_t(a) * size_t(GSIZE))[tid];
        uint32_t best = 0xffffffffu;
        if (used != 0xffu) {
            const uint32_t col_base = uint32_t(tid * 8);
            const uint32_t wa[2] = {va.x, va.y};
            #pragma unroll
            for (int w = 0; w < 2; ++w) {
                const uint32_t ww = wa[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int b_idx = int(block_min(best, 1) & kMask);
        if ((b_idx >> 3) == tid) {
            perm[g0 + 4 * q + 1] = uint16_t((g0 & 4095) + b_idx);
            used |= uint8_t(1u << (b_idx & 7));
        }

        // 2) Pick unused c minimizing dist(b, c).
        const uint2 vb = reinterpret_cast<const uint2*>(dgrp + size_t(b_idx) * size_t(GSIZE))[tid];
        best = 0xffffffffu;
        if (used != 0xffu) {
            const uint32_t col_base = uint32_t(tid * 8);
            const uint32_t wb[2] = {vb.x, vb.y};
            #pragma unroll
            for (int w = 0; w < 2; ++w) {
                const uint32_t ww = wb[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int c_idx = int(block_min(best, 0) & kMask);
        if ((c_idx >> 3) == tid) {
            perm[g0 + 4 * q + 2] = uint16_t((g0 & 4095) + c_idx);
            used |= uint8_t(1u << (c_idx & 7));
        }

        // 3) Pick unused d minimizing dist(c, d) + dist(d, a) reusing va in registers.
        const uint2 vc = reinterpret_cast<const uint2*>(dgrp + size_t(c_idx) * size_t(GSIZE))[tid];
        best = 0xffffffffu;
        if (used != 0xffu) {
            const uint32_t col_base = uint32_t(tid * 8);
            const uint32_t wc[2] = {vc.x, vc.y};
            const uint32_t wa[2] = {va.x, va.y};
            #pragma unroll
            for (int w = 0; w < 2; ++w) {
                const uint32_t wwc = wc[w], wwa = wa[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        // Hopper 4-cycle asymmetry: edges (0-1, 2-3) are +16% hotter than (1-2, 3-0).
                        const uint32_t d = 7u * ((wwc >> (b * 8)) & 255u) + 6u * ((wwa >> (b * 8)) & 255u);
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int d_idx = int(block_min(best, 1) & kMask);
        if ((d_idx >> 3) == tid) {
            perm[g0 + 4 * q + 3] = uint16_t((g0 & 4095) + d_idx);
            used |= uint8_t(1u << (d_idx & 7));
        }
    }
}

// Zero-stack Dihedral D4 Stride-8 Quad Chaining with 256-row tile cycle closure & 7:6 hot-pair asymmetry.
template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 8)
d4_quad_chain_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    constexpr int kQuads = GSIZE / 4;
    constexpr int kThreads = GSIZE / 8;     // 128, 256, 512 -> 2 quads per thread
    constexpr int kWarps = kThreads / 32;
    constexpr int kQBits = (GSIZE == 1024) ? 8 : ((GSIZE == 2048) ? 9 : 10);
    constexpr uint32_t kQMask = uint32_t(kQuads - 1);
    __shared__ uint16_t sq[kQuads][4];
    __shared__ uint32_t s_best[2][kWarps];
    __shared__ uint16_t s_prev[2][4];
    __shared__ uint16_t s_first[2][4];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);

    for (int i = tid; i < GSIZE; i += kThreads) {
        sq[i >> 2][i & 3] = uint16_t(perm[g0 + i] - base_row);
    }
    __syncthreads();

    uint16_t pe0, po0, pe1, po1;
    {
        const int qi0 = tid * 2;
        const uint16_t a0 = sq[qi0][0], a1 = sq[qi0][1], a2 = sq[qi0][2], a3 = sq[qi0][3];
        const uint32_t se0 = uint32_t(dgrp[size_t(a0) * size_t(GSIZE) + a1])
                           + uint32_t(dgrp[size_t(a2) * size_t(GSIZE) + a3]);
        const uint32_t so0 = uint32_t(dgrp[size_t(a1) * size_t(GSIZE) + a2])
                           + uint32_t(dgrp[size_t(a3) * size_t(GSIZE) + a0]);
        pe0 = uint16_t(se0 > so0 ? (se0 - so0) : 0u);
        po0 = uint16_t(so0 > se0 ? (so0 - se0) : 0u);

        const int qi1 = qi0 + 1;
        const uint16_t b0 = sq[qi1][0], b1 = sq[qi1][1], b2 = sq[qi1][2], b3 = sq[qi1][3];
        const uint32_t se1 = uint32_t(dgrp[size_t(b0) * size_t(GSIZE) + b1])
                           + uint32_t(dgrp[size_t(b2) * size_t(GSIZE) + b3]);
        const uint32_t so1 = uint32_t(dgrp[size_t(b1) * size_t(GSIZE) + b2])
                           + uint32_t(dgrp[size_t(b3) * size_t(GSIZE) + b0]);
        pe1 = uint16_t(se1 > so1 ? (se1 - so1) : 0u);
        po1 = uint16_t(so1 > se1 ? (so1 - se1) : 0u);
    }

    uint8_t used = 0u;
    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int slot = 0; slot < kQuads; ++slot) {
        const int par = slot & 1;
        const int tpos = slot & 63;
        int wq, wori = 0;
        if (tpos < 2) {
            uint32_t cand = 0xffffffffu;
            if (used != 3u) {
                const bool use1 = (used & 1u) != 0u;
                const uint32_t qi = uint32_t(tid * 2 + (use1 ? 1 : 0));
                const uint16_t p_e = use1 ? pe1 : pe0;
                cand = (qi << 1) | (p_e > 0u ? 1u : 0u);
            }
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 1) & kQMask);
            wori = int(win & 1u);
        } else {
            const bool close = (tpos >= 62);
            const uint8_t* r0 = dgrp + size_t(s_prev[par][0]) * size_t(GSIZE);
            const uint8_t* r1 = dgrp + size_t(s_prev[par][1]) * size_t(GSIZE);
            const uint8_t* r2 = dgrp + size_t(s_prev[par][2]) * size_t(GSIZE);
            const uint8_t* r3 = dgrp + size_t(s_prev[par][3]) * size_t(GSIZE);
            const uint8_t* f0 = close ? (dgrp + size_t(s_first[par][0]) * size_t(GSIZE)) : nullptr;
            const uint8_t* f1 = close ? (dgrp + size_t(s_first[par][1]) * size_t(GSIZE)) : nullptr;
            const uint8_t* f2 = close ? (dgrp + size_t(s_first[par][2]) * size_t(GSIZE)) : nullptr;
            const uint8_t* f3 = close ? (dgrp + size_t(s_first[par][3]) * size_t(GSIZE)) : nullptr;

            uint32_t best = 0xffffffffu;
            if (used != 3u) {
                #pragma unroll
                for (int m = 0; m < 2; ++m) {
                    if (used & (1u << m)) continue;
                    const int qi = tid * 2 + m;
                    const uint16_t a0 = sq[qi][0], a1 = sq[qi][1], a2 = sq[qi][2], a3 = sq[qi][3];
                    const uint32_t d00 = r0[a0] + (close ? f0[a0] : 0u);
                    const uint32_t d01 = r0[a1] + (close ? f0[a1] : 0u);
                    const uint32_t d02 = r0[a2] + (close ? f0[a2] : 0u);
                    const uint32_t d03 = r0[a3] + (close ? f0[a3] : 0u);
                    const uint32_t d10 = r1[a0] + (close ? f1[a0] : 0u);
                    const uint32_t d11 = r1[a1] + (close ? f1[a1] : 0u);
                    const uint32_t d12 = r1[a2] + (close ? f1[a2] : 0u);
                    const uint32_t d13 = r1[a3] + (close ? f1[a3] : 0u);
                    const uint32_t d20 = r2[a0] + (close ? f2[a0] : 0u);
                    const uint32_t d21 = r2[a1] + (close ? f2[a1] : 0u);
                    const uint32_t d22 = r2[a2] + (close ? f2[a2] : 0u);
                    const uint32_t d23 = r2[a3] + (close ? f2[a3] : 0u);
                    const uint32_t d30 = r3[a0] + (close ? f3[a0] : 0u);
                    const uint32_t d31 = r3[a1] + (close ? f3[a1] : 0u);
                    const uint32_t d32 = r3[a2] + (close ? f3[a2] : 0u);
                    const uint32_t d33 = r3[a3] + (close ? f3[a3] : 0u);

                    const uint32_t p_e = (m == 0) ? pe0 : pe1;
                    const uint32_t p_o = (m == 0) ? po0 : po1;
                    const uint32_t c0 = (d00 + d11 + d22 + d33) * 6u + p_e;
                    const uint32_t c1 = (d01 + d12 + d23 + d30) * 6u + p_o;
                    const uint32_t c2 = (d02 + d13 + d20 + d31) * 6u + p_e;
                    const uint32_t c3 = (d03 + d10 + d21 + d32) * 6u + p_o;
                    const uint32_t c4 = (d00 + d13 + d22 + d31) * 6u + p_o;
                    const uint32_t c5 = (d01 + d10 + d23 + d32) * 6u + p_e;
                    const uint32_t c6 = (d02 + d11 + d20 + d33) * 6u + p_o;
                    const uint32_t c7 = (d03 + d12 + d21 + d30) * 6u + p_e;

                    uint32_t bval = (c0 << 3) | 0u;
                    bval = min(bval, (c1 << 3) | 1u);
                    bval = min(bval, (c2 << 3) | 2u);
                    bval = min(bval, (c3 << 3) | 3u);
                    bval = min(bval, (c4 << 3) | 4u);
                    bval = min(bval, (c5 << 3) | 5u);
                    bval = min(bval, (c6 << 3) | 6u);
                    bval = min(bval, (c7 << 3) | 7u);
                    const uint32_t key = ((bval >> 3) << (kQBits + 3)) | (uint32_t(qi) << 3) | (bval & 7u);
                    best = min(best, key);
                }
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        }

        if ((wq >> 1) == tid) used |= uint8_t(1u << (wq & 1));
        if (tid < 4) {
            const int idx_in_q = (wori < 4) ? ((tid + wori) & 3) : (((wori - 4) - tid) & 3);
            const uint16_t u = sq[wq][idx_in_q];
            s_prev[par][tid] = u;
            if (tpos < 2) s_first[par][tid] = u;
            const int tile = slot >> 6;
            const int s_in_tile = (slot & 63) >> 1;
            perm[g0 + tile * 256 + s_in_tile * 8 + par * 4 + tid] = uint16_t(base_row + u);
        }
        __syncthreads();
    }
}
#elif TPOW_QUAD_PERM
// Greedy 4-cycle quad builder over 1024-row groups: packs aligned 4-row cycles (a, b, c, d)
// minimizing dist(a,b) + dist(b,c) + dist(c,d) + dist(d,a) to match Hopper 4-row B-operand quads.
// Uses only 3 global uint4 loads per quad (row a stays in registers for d) -> faster than chain1024_u8.
__global__ void __launch_bounds__(64)
quad1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0;
    for (int q = 0; q < 256; ++q) {
        // 0) Pick lowest unused seed a (zero global memory loads).
        uint32_t cand = (used != 0xffffu) ? uint32_t(tid * 16 + (__ffs(int(~uint32_t(used))) - 1)) : 0xffffffffu;
        cand = __reduce_min_sync(0xffffffffu, cand);
        if (lane == 0) s_best[0][warp] = cand;
        __syncthreads();
        const int a = int(min(s_best[0][0], s_best[0][1]) & 1023u);
        if ((a >> 4) == tid) {
            perm[g0 + 4 * q + 0] = uint16_t((g0 & 4095) + a);
            used |= uint16_t(1u << (a & 15));
        }

        // 1) Pick unused b minimizing dist(a, b); keep row a in va for step 3.
        const uint4 va = reinterpret_cast<const uint4*>(dgrp + size_t(a) * 1024u)[tid];
        const uint32_t wa[4] = {va.x, va.y, va.z, va.w};
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = wa[w];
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
        if (lane == 0) s_best[1][warp] = best;
        __syncthreads();
        const int b_idx = int(min(s_best[1][0], s_best[1][1]) & 1023u);
        if ((b_idx >> 4) == tid) {
            perm[g0 + 4 * q + 1] = uint16_t((g0 & 4095) + b_idx);
            used |= uint16_t(1u << (b_idx & 15));
        }

        // 2) Pick unused c minimizing dist(b, c).
        const uint4 vb = reinterpret_cast<const uint4*>(dgrp + size_t(b_idx) * 1024u)[tid];
        const uint32_t wb[4] = {vb.x, vb.y, vb.z, vb.w};
        best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = wb[w];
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
        if (lane == 0) s_best[0][warp] = best;
        __syncthreads();
        const int c_idx = int(min(s_best[0][0], s_best[0][1]) & 1023u);
        if ((c_idx >> 4) == tid) {
            perm[g0 + 4 * q + 2] = uint16_t((g0 & 4095) + c_idx);
            used |= uint16_t(1u << (c_idx & 15));
        }

        // 3) Pick unused d minimizing dist(c, d) + dist(d, a) (reusing wa in registers).
        const uint4 vc = reinterpret_cast<const uint4*>(dgrp + size_t(c_idx) * 1024u)[tid];
        const uint32_t wc[4] = {vc.x, vc.y, vc.z, vc.w};
        best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t wwc = wc[w];
                uint32_t wwa = wa[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        uint32_t d = ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
                        best = min(best, (d << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_best[1][warp] = best;
        __syncthreads();
        const int d_idx = int(min(s_best[1][0], s_best[1][1]) & 1023u);
        if ((d_idx >> 4) == tid) {
            perm[g0 + 4 * q + 3] = uint16_t((g0 & 4095) + d_idx);
            used |= uint16_t(1u << (d_idx & 15));
        }
    }
}
#else
__global__ void __launch_bounds__(64)
chain1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0;
    int cur = 0;
    for (int t = 0; t < 1024; ++t) {
        if ((cur >> 4) == tid) {
            perm[g0 + t] = uint16_t((g0 & 4095) + cur);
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
#endif
#endif // !TPOW_TORUS_DP

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = 3 - int(blockIdx.y); // 3->0 -> W4..W1 (W1 written last, stays warm in 60 MiB L2)
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer) * 4096u;
    const uint16_t* P_in  = (layer == 0) ? nullptr : (perm_all + size_t(layer - 1) * 4096u);
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) {
        const int b_dst = (layer < 3) ? ((t & ~15) | ((t & 8) >> 2) | ((t & 6) << 1) | (t & 1)) : t;
        dst_b[b_dst] = raw_b[src_row];
    }
    __syncthreads();

    const int panel = tid >> 3;        // 0..31
    const int vec = tid & 7;           // 0..7 (16 bytes each)
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    const int base_k = (panel << 7) | (half64 << 6) | (lane4 << 1);

    uint32_t out_words[4];
    if (P_in == nullptr) {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)];
            const uint32_t b1 = s_row[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)];
            const uint32_t b2 = s_row[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)];
            const uint32_t b3 = s_row[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    } else {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
            const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
            const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
            const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    }
    *reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t,panel*128+vec*16)) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

// Swizzled W5 slices for the RS-WGMMA head, un-permuting L4's output channels via P4 so L5 remains canonical.
__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
}

// Head requant (bias5 * Q_MUL pre-folded) + SHA-256 digest over the reduced L5 partials.
// Four producers per digest for the coalesced partial reads. Only the
// first kDigestUnits threads continue into the serial SHA compression chain.
constexpr int kDigestThreads = TPOW_AUX_OVERLAP ? 512 : 64;
constexpr int kDigestUnits = TPOW_AUX_OVERLAP ? 128 : 64;
// Digest vectorization adapted from 4d577876-d770-4578-81dd-95222ae6c7e1.
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy[][132];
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
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

// Single-launch uniform-CTA PRG fill for all 12 model streams (W1..W4, W0, W5, b0, b1..b4, b5).
struct ModelStreamDelta {
    uint32_t w10;
    uint32_t w17;
    uint32_t act[8];
};
struct ModelPrgArgs {
    uint32_t w0_9[10];
    uint32_t w16;
    ModelStreamDelta sd[12];
    uint8_t* raw_w;
    uint8_t* w0;
    uint8_t* w5;
    uint8_t* b0;
    uint8_t* raw_b;
    uint8_t* b5;
};
constexpr uint32_t kModelPrgBlocks = 2112004u;
constexpr uint32_t kModelPrgGrid = (kModelPrgBlocks + 255u) / 256u; // 8251

__global__ void __launch_bounds__(256)
prg_fill_all_model_kernel(ModelPrgArgs args) {
    const uint32_t cta = blockIdx.x;
    const uint32_t tid = threadIdx.x;
    const uint32_t blk = (cta << 8) | tid;
    if (blk >= kModelPrgBlocks) return;

    uint32_t s_idx, base_cta;
    if (cta < 8192u)      { s_idx = cta >> 11;                   base_cta = cta & ~2047u; }
    else if (cta < 8224u) { s_idx = 4u;                          base_cta = 8192u; }
    else if (cta < 8240u) { s_idx = 5u;                          base_cta = 8224u; }
    else if (cta < 8242u) { s_idx = 6u;                          base_cta = 8240u; }
    else if (cta < 8250u) { s_idx = 7u + ((cta - 8242u) >> 1);   base_cta = cta & ~1u; }
    else                  { s_idx = 11u;                         base_cta = 8250u; }
    const uint32_t local_blk = ((cta - base_cta) << 8) | tid;

    PrgMidstate mid;
    #pragma unroll
    for (int i = 0; i < 10; ++i) mid.w[i] = args.w0_9[i];
    mid.w16 = args.w16;
    const ModelStreamDelta& sd = args.sd[s_idx];
    mid.w[10] = sd.w10;
    mid.w17 = sd.w17;
    #pragma unroll
    for (int i = 0; i < 8; ++i) mid.act[i] = sd.act[i];

    uint32_t w[8];
    tpow::prg_block_mid(mid, uint64_t(local_blk), w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);

    uint32_t c2, t2;
    asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(c2));
    asm volatile("mov.u32 %0, %%tid.x;"   : "=r"(t2));
    const uint32_t b2 = (c2 << 8) | t2;
    uint8_t* dst;
    if (c2 < 8192u) {
        dst = args.raw_w + size_t(b2) * 32u;
    } else if (c2 < 8224u) {
        dst = args.w0 + size_t(b2 - 2097152u) * 32u;
    } else if (c2 < 8240u) {
        dst = args.w5 + size_t(b2 - 2105344u) * 32u;
    } else if (c2 < 8242u) {
        #pragma unroll
        for (auto& v : w) v *= tpow::Q_MUL;
        dst = args.b0 + size_t(b2 - 2109440u) * 32u;
    } else if (c2 < 8250u) {
        #pragma unroll
        for (auto& v : w) v = (v - kOffset) * tpow::Q_MUL;
        dst = args.raw_b + size_t(b2 - 2109952u) * 32u;
    } else {
        #pragma unroll
        for (auto& v : w) v *= tpow::Q_MUL;
        dst = args.b5 + size_t(b2 - 2112000u) * 32u;
    }
    reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

#if !TPOW_EMBED_V4
// Canonical linear PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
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
#endif

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    bool use_host = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr;

    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
#endif
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t w_ready[6] = {};
#if TPOW_AUX_OVERLAP
    cudaEvent_t prepared[2] = {}, partials_ready[2] = {};
#endif
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers][kBundle]{};
    tpow_embed_v4::EmbedInput* h_embed_in = nullptr;
    unsigned embed_slot = 0;
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t bundle_graph[kBuffers] = {};
    cudaGraphExec_t ten_graph[kBuffers] = {};
    cudaGraphExec_t pair_graph[kBuffers] = {};
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;      // 16 x 1024 x 1024 clipped distances
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act_pool = nullptr;
    int8_t* act[2][kBundle] = {};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

#if !TPOW_EMBED_V4
int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}
#endif

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
    const uint32_t streams[12] = {
        tpow::stream_w(1), tpow::stream_w(2), tpow::stream_w(3), tpow::stream_w(4),
        tpow::stream_w(0), tpow::stream_w(5), tpow::stream_b(0),
        tpow::stream_b(1), tpow::stream_b(2), tpow::stream_b(3), tpow::stream_b(4),
        tpow::stream_b(5)
    };
    ModelPrgArgs args{};
    for (int s = 0; s < 12; ++s) {
        PrgMidstate m = tpow::make_prg_midstate(sw, streams[s]);
        if (s == 0) {
            for (int i = 0; i < 10; ++i) args.w0_9[i] = m.w[i];
            args.w16 = m.w16;
        }
        args.sd[s].w10 = m.w[10];
        args.sd[s].w17 = m.w17;
        for (int i = 0; i < 8; ++i) args.sd[s].act[i] = m.act[i];
    }
    args.raw_w = reinterpret_cast<uint8_t*>(S.raw_w);
    args.w0    = reinterpret_cast<uint8_t*>(S.layers[0].w);
    args.w5    = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b0    = reinterpret_cast<uint8_t*>(S.layers[0].b);
    args.raw_b = reinterpret_cast<uint8_t*>(S.raw_b);
    args.b5    = reinterpret_cast<uint8_t*>(S.layers[5].b);
    prg_fill_all_model_kernel<<<kModelPrgGrid, 256, 0, st>>>(args);
    CK(cudaGetLastError());
    if (record_events) CK(cudaEventRecord(S.w_ready[0], st));

#if TPOW_MNN_D4_4096
    uint8_t* dist_buf = reinterpret_cast<uint8_t*>(S.act[1][0]);
    MnnScratch* mnn_sc = reinterpret_cast<MnnScratch*>(dist_buf + 16u * 1024u * 1024u);
    for (int l = 0; l < 4; ++l) {
        const int8_t* layer_w = S.raw_w + size_t(l) * 4096u * 4096u;
        uint16_t* layer_perm = S.perm + size_t(l) * 4096u;
        bmma_dist_128x128_1layer<<<dim3(528, 1), 256, kBmma128Smem, st>>>(layer_w, dist_buf);
        mnn_init_scratch<<<1, 256, 0, st>>>(mnn_sc);
        for (int r = 0; r < 6; ++r) {
            mnn_hot_scan_4096<<<128, 256, 0, st>>>(dist_buf, mnn_sc);
            mnn_hot_commit_4096<<<16, 256, 0, st>>>(mnn_sc);
        }
        mnn_hot_cleanup_4096<<<1, 256, 0, st>>>(dist_buf, mnn_sc);
        for (int r = 0; r < 6; ++r) {
            mnn_cool_scan_2048<<<128, 256, 0, st>>>(dist_buf, mnn_sc);
            mnn_cool_commit_2048<<<8, 256, 0, st>>>(dist_buf, mnn_sc);
        }
        mnn_cool_cleanup_2048<<<1, 256, 0, st>>>(dist_buf, mnn_sc);
        d4_subchain_4096_u8<<<4, 256, 0, st>>>(dist_buf, mnn_sc, layer_perm);
    }
#elif TPOW_D4_2048
    uint8_t* dist_buf = reinterpret_cast<uint8_t*>(S.act[1][0]);
    bmma_dist_128x128_vec2048<<<dim3(136, 8), 256, kBmma128Smem, st>>>(S.raw_w, dist_buf);
    quad_fast_u8<2048><<<8, 256, 0, st>>>(dist_buf, S.perm);
    d4_quad_chain_u8<2048><<<8, 256, 0, st>>>(dist_buf, S.perm);
#elif TPOW_TORUS_DP
    uint8_t* dist_buf = reinterpret_cast<uint8_t*>(S.act[1][0]);
    bmma_dist_128x128_vec2048<<<dim3(136, 8), 256, kBmma128Smem, st>>>(S.raw_w, dist_buf);
    torus_dp2048_u8<<<8, 256, 0, st>>>(dist_buf, S.perm);
#elif TPOW_QUAD_4096 == 1
    bmma_dist_64x64_u8<2048><<<dim3(528, 8), 128, 0, st>>>(S.raw_w, S.dist);
    quad_fast_u8<2048><<<8, 256, 0, st>>>(S.dist, S.perm);
#elif TPOW_QUAD_4096 == 2
    bmma_dist_64x64_u8<4096><<<dim3(2080, 4), 128, 0, st>>>(S.raw_w, S.dist);
    quad_fast_u8<4096><<<4, 512, 0, st>>>(S.dist, S.perm);
#elif TPOW_QUAD_PERM == 2
    bmma_dist_64x64_u8<1024><<<dim3(136, 16), 128, 0, st>>>(S.raw_w, S.dist);
    quad_fast_u8<1024><<<16, 128, 0, st>>>(S.dist, S.perm);
#elif TPOW_QUAD_PERM == 1
    bmma_dist1024_u8<<<dim3(16,16,16),128,0,st>>>(S.raw_w,S.dist);
    quad1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
#else
    bmma_dist1024_u8<<<dim3(16,16,16),128,0,st>>>(S.raw_w,S.dist);
    chain1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
#endif
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
    if (record_events) {
        for (int l = 1; l <= 4; ++l) CK(cudaEventRecord(S.w_ready[l], st));
    }
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    if (record_events) CK(cudaEventRecord(S.w_ready[5], st));
    return 0;
}

// Launch one hidden layer j (0..3) across 132 SMs:
// - 7-GPC die (use_cluster16): 112 CTAs (7 x Cluster<2,8,1>) + 8 mid (Cluster<2,4,1>) + 12 side (6 x Cluster<1,2,1>)
// - Portable fallback: 112 CTAs (14 x Cluster<2,4,1>) + 8 mid + 12 side
template<bool Full>
int launch_hidden_layer(int j, const int8_t* x_in, int8_t* y_out, uint32_t* part, unsigned steps) {
    const bool head = j == 3;
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
#endif
    cfg.gridDim = kMainBlocks;
    auto mainK = S.use_cluster16 ? (head ? hidden<Full, 2, 8, true> : hidden<Full, 2, 8, false>)
                                 : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
    CK(cudaLaunchKernelEx(&cfg, mainK, x_in, S.layers[j + 1].w, S.layers[j + 1].b, y_out,
                          (const uint2*)S.w5p, part, steps));
    // Both branches fork from launch admission, not main completion or
    // each other. The next layer consumes all three grids' outputs.
#if TPOW_SIDE_TOPO == 2
    // Admit 2x4 into GPC 7 before 6x(1x2) claims remaining pairs (prevents GPC-7 fragmentation).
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
    auto midK = head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>;
    CK(cudaLaunchKernelEx(&mcfg, midK, x_in, S.layers[j + 1].w, S.layers[j + 1].b, y_out,
                          (const uint2*)S.w5p, part, steps));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
    sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
        x_in, S.layers[j + 1].w, S.layers[j + 1].b, y_out, S.w5p, part, steps);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

// One grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full>
int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    const unsigned off = unsigned(g) * kGridUnits;
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_EMBED_V4
    const unsigned rows = Full ? kRows : ((grid_units(steps) * 16 + 127) & ~127u);
    if (S.embed_op[buf][g].run(S.stream, g * kRows, int(rows)) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0][g]);
    CK(cudaGetLastError());
#endif
    uint32_t* part = S.part[buf] + size_t(off) * 512u;
    for (int j = 0; j < 4; ++j) {
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }
        if (launch_hidden_layer<Full>(j, S.act[j & 1][g], S.act[1 - (j & 1)][g], part, steps)) return -1;
    }
    return 0;
}

int run_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    return steps==kTilesPerBlock ? specialized_grid<true>(buf,g,wait_weights,kTilesPerBlock)
                                  : specialized_grid<false>(buf,g,wait_weights,steps);
}

int run_grids_layer_batched(int buf, unsigned valid) {
    int n_grids = 0;
    unsigned steps_arr[kBundle];
    unsigned rows_arr[kBundle];
    for (int g = 0; g < kBundle && unsigned(g) * kGridUnits < valid; ++g) {
        const unsigned rem_g = valid - unsigned(g) * kGridUnits;
        const unsigned st = (rem_g < kGridUnits && TPOW_EMBED_V4) ? grid_steps(rem_g) : kTilesPerBlock;
        steps_arr[g] = st;
        rows_arr[g] = (st == kTilesPerBlock) ? kRows : ((grid_units(st) * 16 + 127) & ~127u);
        ++n_grids;
    }
    if (n_grids <= 1) {
        return (n_grids == 1) ? run_grid(buf, 0, false, steps_arr[0]) : 0;
    }
#if TPOW_EMBED_V4
    // Single-launch persistent embed across all n_grids (S.act[0][0..n_grids-1] contiguous, kRows % 384 == 0).
    const unsigned total_rows = unsigned(n_grids - 1) * kRows + rows_arr[n_grids - 1];
    if (S.embed_op[buf][0].run(S.stream, 0, int(total_rows)) != 0) return -1;
#else
    for (int g = 0; g < n_grids; ++g) {
        const unsigned off = unsigned(g) * kGridUnits;
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
            S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0][g]);
        CK(cudaGetLastError());
    }
#endif
    for (int j = 0; j < 4; ++j) {
        for (int g = 0; g < n_grids; ++g) {
            uint32_t* part = S.part[buf] + size_t(unsigned(g) * kGridUnits) * 512u;
            const int rc = (steps_arr[g] == kTilesPerBlock)
                ? launch_hidden_layer<true>(j, S.act[j & 1][g], S.act[1 - (j & 1)][g], part, kTilesPerBlock)
                : launch_hidden_layer<false>(j, S.act[j & 1][g], S.act[1 - (j & 1)][g], part, steps_arr[g]);
            if (rc) return -1;
        }
    }
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& ge : S.bundle_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    for (auto& ge : S.ten_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    for (auto& ge : S.pair_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    for (auto& bundle : S.grid_graph) {
        for (auto& ge : bundle) {
            if (ge) cudaGraphExecDestroy(ge);
            ge = nullptr;
        }
    }
    S.has_grid_graphs = false;
}

bool capture_bundle(int buf) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grids_layer_batched(buf, unsigned(kBatchUnits)) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.bundle_graph[buf];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

bool capture_ten(int buf) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grids_layer_batched(buf, 10u * kGridUnits) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.ten_graph[buf];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

bool capture_pair(int buf) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grids_layer_batched(buf, 2u * kGridUnits) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.pair_graph[buf];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

bool capture_grid(int buf, int g) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grid(buf, g, false) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.grid_graph[buf][g];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    // Both the X0 tensor map and the reduction destination are captured by
    // value. Never launch a graph against the opposite buffer's pointers.
    for (int buf = 0; buf < kBuffers; ++buf) {
        if constexpr (TPOW_LAYER_BATCH_K > 1) {
            if (!capture_bundle(buf)) {
                (void)cudaStreamSynchronize(S.stream);
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
            if constexpr (kBundle >= 12) {
                if (!capture_ten(buf)) {
                    (void)cudaStreamSynchronize(S.stream);
                    (void)cudaGetLastError();
                    destroy_grid_graphs();
                    return;
                }
            }
            if constexpr (kBundle >= 4) {
                if (!capture_pair(buf)) {
                    (void)cudaStreamSynchronize(S.stream);
                    (void)cudaGetLastError();
                    destroy_grid_graphs();
                    return;
                }
            }
        }
        for (int g = 0; g < kBundle; ++g) {
            if (!capture_grid(buf, g)) {
                (void)cudaStreamSynchronize(S.stream);
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
        }
    }
    S.has_grid_graphs = true;
}
#endif

// Generate AMX panels on the auxiliary stream. A half warp writes 16
// neighboring output channels of one 4-byte K group. This second PRG
// pass keeps the main GPU kernels and the non-AMX path unchanged.
__global__ void __launch_bounds__(256)
pack_amx(PrgMidstate mw, PrgMidstate mb, unsigned stripes, unsigned blocks, unsigned out,
         uint32_t* packed, uint32_t* bias) {
    const unsigned index = blockIdx.x * blockDim.x + threadIdx.x;
    uint32_t words[8];
    if (index < blocks) {
        const unsigned lane = index % 32;
        const unsigned tile = index / 32;
        const unsigned row = tile / stripes * 32 + lane;
        const unsigned counter = row * stripes + tile % stripes;
        tpow::prg_block_mid(mw, counter, words);
        const unsigned base = (tile / 2) * 512 + (lane / 16) * 256 +
                              (tile % 2) * 128 + lane % 16;
        #pragma unroll
        for (int i = 0; i < 8; ++i) packed[base + i * 16] = tpow::bswap32(words[i]);
    } else if (index - blocks < out / 8) {
        const unsigned counter = index - blocks;
        tpow::prg_block_mid(mb, counter, words);
        #pragma unroll
        for (int i = 0; i < 8; ++i) {
            uint32_t b=tpow::bswap32(words[i]);
            b*=tpow::Q_MUL;
            bias[counter*8+i]=b;
        }
    }
}

int prepare_host(const SeedWords& sw) {
    for (int l = 0; l < 6; ++l) {
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const unsigned blocks = in * out / 32;
        pack_amx<<<(blocks + out / 8 + 255) / 256, 256, 0, S.aux>>>(
            tpow::make_prg_midstate(sw, tpow::stream_w(l)),
            tpow::make_prg_midstate(sw, tpow::stream_b(l)),
            in / 32, blocks, out,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)),
            S.device_model->b + l * amx::width);
        CK(cudaGetLastError());
    }
    CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                       cudaMemcpyDeviceToHost, S.aux));
    CK(cudaEventRecord(S.host_ready, S.aux));
    return 0;
}

struct HostTail {
    bool running = false;
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        return amx::join();
    }
};

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
    // Only generate counters for valid units, even at the 2^59 boundary.
    // Full-grid padding reads initialized X0 and reduces into private, ignored partials.
#if TPOW_EMBED_V4
    auto& in = S.h_embed_in[S.embed_slot++ & 3u];
    in = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], &in, sizeof(tpow_embed_v4::EmbedInput), cudaMemcpyHostToDevice, st));
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32ull, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    const unsigned padded = (valid + kGridUnits - 1) / kGridUnits * kGridUnits;
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf, unsigned valid, bool wait_weights) {
    static_assert(kRows % 384u == 0 && kRows % 128u == 0);
    if constexpr (TPOW_LAYER_BATCH_K > 1) {
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && valid == unsigned(kBatchUnits) && !wait_weights && S.bundle_graph[buf]) {
            CK(cudaGraphLaunch(S.bundle_graph[buf], S.stream));
            return 0;
        }
#endif
        if (!wait_weights) return run_grids_layer_batched(buf, valid);
    }
    for (int g = 0; unsigned(g) * kGridUnits < valid; ++g) {
        const unsigned left = valid - unsigned(g) * kGridUnits;
        if (left < kGridUnits && TPOW_EMBED_V4) {
            const unsigned steps = grid_steps(left);
            if (steps < kTilesPerBlock) {
                if (run_grid(buf, g, wait_weights, steps)) return -1;
                continue;
            }
        }
#if TPOW_GRID_GRAPHS
        // The first grid alone consumes per-layer model readiness events.
        if (S.has_grid_graphs && !(wait_weights && g == 0)) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g, wait_weights)) return -1;
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, cudaStream_t st) {
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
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
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
#if TPOW_MNN_D4_4096
    // dist_buf (16 MiB) + MnnScratch (64 KiB) alias S.act[1][0] (>= 800 MiB); no S.dist allocation needed.
    CK(cudaFuncSetAttribute(bmma_dist_128x128_1layer, cudaFuncAttributeMaxDynamicSharedMemorySize, kBmma128Smem));
#elif TPOW_D4_2048 || TPOW_TORUS_DP
    // dist_buf (32 MiB) aliases S.act[1][0] (>= 858 MiB); no S.dist allocation needed.
    CK(cudaFuncSetAttribute(bmma_dist_128x128_vec2048, cudaFuncAttributeMaxDynamicSharedMemorySize, kBmma128Smem));
#elif TPOW_QUAD_4096 == 1
    CK(cudaMalloc(&S.dist, size_t(8) * 2048 * 2048 * sizeof(uint8_t)));
#elif TPOW_QUAD_4096 == 2
    CK(cudaMalloc(&S.dist, size_t(4) * 4096 * 4096 * sizeof(uint8_t)));
#else
    CK(cudaMalloc(&S.dist, size_t(16) * 1024 * 1024 * sizeof(uint8_t)));
#endif
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
#if TPOW_EMBED_V4
    CK(cudaMallocHost(&S.h_embed_in, 4 * sizeof(tpow_embed_v4::EmbedInput)));
#endif
    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
#else
        CK(cudaMalloc(&S.x0[buf], size_t(kBatchUnits) * 1024));
#endif
        CK(cudaMalloc(&S.part[buf], size_t(kBatchUnits) * 2048));
#if TPOW_AUX_OVERLAP
        CK(cudaEventCreateWithFlags(&S.prepared[buf], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.partials_ready[buf], cudaEventDisableTiming));
#endif
    }
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    const size_t grid_act_bytes = size_t(kRows) * p.d;
    CK(cudaMalloc(&S.act_pool, size_t(2 * kBundle) * grid_act_bytes));
    for (int p_idx = 0; p_idx < 2; ++p_idx) {
        for (int g = 0; g < kBundle; ++g) {
            S.act[p_idx][g] = S.act_pool + size_t(p_idx * kBundle + g) * grid_act_bytes;
        }
    }
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
#endif
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    CK(cudaFuncSetAttribute(hidden<true, 2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support (7-GPC 112-CTA);
    // cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, 2, 8>, &probe_cfg) == cudaSuccess &&
            num_clusters >= (kMainBlocks / 16)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    // Warm up kernels and initialize padding rows with a disposable seed.
    // A failed 16-block launch falls back to portable 8-block cluster.
#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int buf = 0; buf < kBuffers; ++buf) {
            for (int g = 0; g < kBundle; ++g) {
                if (S.embed_op[buf][g].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                            S.layers[0].b, S.act[0][g], sm_count) != 0) return -1;
            }
        }
    }
#endif
    constexpr unsigned kWarmUnits = (TPOW_FAST_WARMUP && TPOW_EMBED_V4) ? 792u : unsigned(kBatchUnits);
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (prepare_batch(sw, 0, kWarmUnits, buf, S.stream)) return -1;
    }
    if (run_grids(0, kWarmUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, 0, kWarmUnits, 0, S.stream) || run_grids(0, kWarmUnits, false)) return -1;
    }
    if (digest_batch(dmid, 0, kWarmUnits, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
#if TPOW_FAST_WARMUP
    if (S.has_grid_graphs && cudaStreamSynchronize(S.stream) != cudaSuccess) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
    }
#else
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0][0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
    }
#endif
#endif
    if (amx::supported()) {
        // The untimed dummy model checks both the packing path and the
        // two-thread arithmetic before either is trusted for a real seed.
        if (amx::uses_cpu_pack()) {
            constexpr size_t kHpAlign = 2u << 20;
            const size_t hp_bytes = (sizeof(amx::Model) + kHpAlign - 1u) & ~(kHpAlign - 1u);
            S.host_model = static_cast<amx::Model*>(std::aligned_alloc(kHpAlign, hp_bytes));
#if defined(__linux__) && defined(MADV_HUGEPAGE)
            if (S.host_model) (void)madvise(S.host_model, hp_bytes, MADV_HUGEPAGE);
#endif
            if (S.host_model) {
                S.use_host = amx::check_cpu(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host && S.host_model) {
                std::free(S.host_model);
                S.host_model = nullptr;
            }
        } else {
            if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
                    == cudaSuccess) {
                if (prepare_host(sw)) return -1;
                CK(cudaEventSynchronize(S.host_ready));
                S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host) {
                (void)cudaGetLastError();
                if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
                if (S.host_model) (void)cudaFreeHost(S.host_model);
                if (S.device_model) (void)cudaFree(S.device_model);
            }
        }
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
#if defined(__linux__)
    timespec ts0{};
    clock_gettime(CLOCK_MONOTONIC, &ts0);
    const uint64_t t_run0 = uint64_t(ts0.tv_sec) * 1000000000ull + uint64_t(ts0.tv_nsec);
#endif
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    HostTail host;
    const bool assist=S.use_host && n_units>=4*kBatchUnits;
    const bool cpu_pack = assist && amx::uses_cpu_pack();
    if (assist) {
        amx::begin(seed,first_unit+n_units,n_units);
        if (cpu_pack) {
            amx::launch_cpu(S.host_model, seed);
            host.running = true;
        }
    }
    unsigned suffix=0;
    uint64_t gpu_units=n_units;
    uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = gpu_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
#if TPOW_AUX_OVERLAP
    // Overlap initial Batch 0 & Batch 1 staging on S.aux (CE) with make_model on S.stream.
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
    if (n_batches > 1 && prepare_batch(sw, first_unit + kBatchUnits, count(1), 1, S.aux)) return -1;
#endif
    if (make_model(sw, S.stream, false)) return -1;
    if (assist && !cpu_pack && prepare_host(sw)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        // A prepared but unlaunched last batch may shrink. Launches that
        // already own GPU output are never shortened retrospectively.
        if (host.running && b<n_batches) {
            const uint64_t left=n_units-b*kBatchUnits;
            if (left<=kBatchUnits+amx::max_units && left<=kBatchUnits+amx::completed()) {
                // Late final-grid fast path: when the final batch spans multiple grids (e.g. 139,392u on 2^22 at K=16)
                // and the leading 10/2/1 grids are guaranteed to run on GPU, launch them first via ten_graph/pair_graph,
                // drain/emit batch b-1 while CPU keeps computing, sleep ~75% of pre-grid time at 0 CPU,
                // then join CPU (<0.2 ms) and size only the remaining short tail grid.
                if (b > 0 && kBundle >= 2 && left <= kBatchUnits &&
                    left > kGridUnits + amx::completed() + 1536u) {
                    const uint64_t first = first_unit + b * kBatchUnits;
                    const int slot = int(b & 1), buf = slot % kBuffers;
                    const int n_pre = (kBundle >= 12 && left > 10u * kGridUnits + amx::completed() + 2048u) ? 10
                                    : ((kBundle >= 4 && left > 2u * kGridUnits + amx::completed() + 2048u) ? 2 : 1);
#if TPOW_AUX_OVERLAP
                    CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
                    if (prepare_batch(sw, first, unsigned(left), buf, S.stream)) return -1;
#endif
                    if (n_pre == 10) {
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs && S.ten_graph[buf]) {
                            CK(cudaGraphLaunch(S.ten_graph[buf], S.stream));
                        } else
#endif
                        {
                            if (run_grids_layer_batched(buf, 10u * kGridUnits)) return -1;
                        }
                    } else if (n_pre == 2) {
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs && S.pair_graph[buf]) {
                            CK(cudaGraphLaunch(S.pair_graph[buf], S.stream));
                        } else
#endif
                        {
                            if (run_grids_layer_batched(buf, 2u * kGridUnits)) return -1;
                        }
                    } else {
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs) {
                            CK(cudaGraphLaunch(S.grid_graph[buf][0], S.stream));
                        } else
#endif
                        {
                            if (run_grid(buf, 0, false)) return -1;
                        }
                    }
                    const uint64_t pb = b - 1;
                    CK(cudaEventSynchronize(S.done[pb & 1]));
                    if (emit(emit_ctx, S.hdig[pb & 1], count(pb)) != 0) return -1;
#if defined(__linux__)
                    if (b >= 4) {
                        timespec tsn{};
                        if (clock_gettime(CLOCK_MONOTONIC, &tsn) == 0) {
                            const uint64_t elapsed_ns = uint64_t(tsn.tv_sec) * 1000000000ull + uint64_t(tsn.tv_nsec) - t_run0;
                            const uint64_t grid_ns = elapsed_ns / (b * uint64_t(kBundle));
                            const uint64_t pre_ns = uint64_t(n_pre) * grid_ns;
                            const uint64_t cushion_ns = (pre_ns / 4ull > 8000000ull) ? (pre_ns / 4ull) : 8000000ull;
                            uint64_t sleep_ns = (pre_ns > cushion_ns) ? (pre_ns - cushion_ns) : 0ull;
                            if (sleep_ns > 180000000ull) sleep_ns = 180000000ull;
                            if (sleep_ns >= 1000000ull) {
                                const timespec req = {0, long(sleep_ns)};
                                (void)nanosleep(&req, nullptr);
                            }
                        }
                    }
#endif
                    const unsigned done = host.finish();
                    const unsigned max_suf = unsigned(left - uint64_t(n_pre) * kGridUnits);
                    suffix = done > max_suf ? max_suf : done;
                    gpu_units = n_units - suffix;
                    const unsigned valid = unsigned(left) - suffix;
                    for (int g = n_pre; unsigned(g) * kGridUnits < valid; ++g) {
                        const unsigned rem_g = valid - unsigned(g) * kGridUnits;
                        if (rem_g < kGridUnits && TPOW_EMBED_V4) {
                            const unsigned steps = grid_steps(rem_g);
                            if (steps < kTilesPerBlock) {
                                if (run_grid(buf, g, false, steps)) return -1;
                                continue;
                            }
                        }
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs) {
                            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
                            continue;
                        }
#endif
                        if (run_grid(buf, g, false)) return -1;
                    }
#if TPOW_AUX_OVERLAP
                    CK(cudaEventRecord(S.partials_ready[buf], S.stream));
                    CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
                    if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
#else
                    if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
                    CK(cudaEventSynchronize(S.done[slot]));
                    if (emit(emit_ctx, S.hdig[slot], valid) != 0) return -1;
                    break;
                }
                const unsigned done=host.finish();
                suffix=done>left ? unsigned(left) : done;
                gpu_units=n_units-suffix;
                n_batches=b+(gpu_units>b*kBatchUnits);
            }
        }
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1), buf = slot % kBuffers;
            const unsigned valid = count(b);
#if TPOW_AUX_OVERLAP
            CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
            if (prepare_batch(sw, first, valid, buf, S.stream)) return -1;
#endif
            if (run_grids(buf, valid, false)) return -1;
            if (assist && !cpu_pack && !b) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running=true;
            }
#if TPOW_AUX_OVERLAP
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
            // Re-zero and re-stage buf for batch b+2 right after digest(b) finishes reading S.part[buf].
            if (b + 2 < n_batches &&
                prepare_batch(sw, first + 2ull * uint64_t(kBatchUnits), count(b + 2), buf, S.aux))
                return -1;
#else
            if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
        }
        // Drain one iteration late. Host slot b-1 is consumed before digest b+1
        // can be submitted, including the single-bundle and short-tail cases.
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            if(host.running) amx::observe(n_units,(pb+1)*kBatchUnits,kBatchUnits,kRows/16);
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
