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
// - Linear TMA multicast of 128-byte panels, using SW64 for X and SW32 for W.
// - Direct STG.E.128.CS epilogue.
// - Shared W5 fragment and one 8 KiB reduction per group in the fused projection
// - Precomputed 11-round PrgMidstate & 10-round DigestMidstate + async aux-stream weight PRG overlap
// - BlockingSync and optional ordered AMX work on a suffix of large batches.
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
#include <type_traits>
#if defined(__linux__)
#include <sys/mman.h>
#include <time.h>
#endif

#include "tpow_solver.h"
#include "amx.h"
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"
#include "block_tour.cuh"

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
constexpr bool kFourRows = TPOW_SIDE_TOPO == 2 && TPOW_STATIONARY_W && TPOW_EMBED_V4;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
// Bundle 2 K=2 super-grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 2;
constexpr int kBatchUnits = kBundle * (kRows / 16);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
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

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = 1376256;
template<bool Preload = false, int Ahead = 4, bool Reset = true>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    int tid = threadIdx.x;
    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && g == 0 && j < Ahead) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                if constexpr (Preload && Reset) {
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
            int8_t* dst = y + (Preload ? act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u : act_offset(channel/128,r&~63))
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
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

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    int lane = threadIdx.x % 128;
    int rank = M == 3 ? int(blockIdx.x & 15u) : int(blockIdx.x % (M * N));
    if (lane >= 32) return;
    // A group can finish slot 1 while another still reads slot 0.
    // Count their first warps independently per slot, then signal peers once.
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
// Ballastbank positive-domain L5 head projection (adapted from d2301313):
// each 256-wide K32 slice is bounded by |S_m| <= 4,194,304, so seeding
// h = 6,291,456 keeps all 16 partial sums strictly positive across registers,
// shared memory, and L2 atomic bulk reductions; 16 * 6,291,456 * Q_MUL is
// subtracted once per CTA in head_digest_kernel (leaving S.layers[5].b & CPU untouched).
constexpr uint32_t kHeadSliceOrigin = 6291456u;
constexpr uint32_t kHeadTotalOrigin = 16u * kHeadSliceOrigin;

__device__ __forceinline__ void head_epilogue(uint32_t* c, int row, int col, const uint32_t* bias,
                                              const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                              unsigned stage) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    const uint2* wp = w5p + size_t(col / 32) * 128 + lane;
    uint32_t h[16];
    #pragma unroll
    for (auto& v : h) v = kHeadSliceOrigin;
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

// wgmma variant: when SplitW5 is true, WG2 stages kc=0..3 (4 KiB) in its own
// retired Panel-1 A slab (2*8192) and WG1 stages kc=4..7 (4 KiB) in its own
// disjoint retired Panel-1 A slab (1*8192), eliminating per-tile L2 cp.async.
template<bool SplitW5 = false>
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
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
    for (auto& x : h) x = kHeadSliceOrigin;
    const unsigned bsm0 = stage + kPanelBytes + 2 * 8192;
    const unsigned bsm1 = SplitW5 ? (stage + kPanelBytes + 1 * 8192) : (bsm0 + 4096);
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], descriptor(bsm0 + kc * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    #pragma unroll
    for (int kc = 4; kc < 8; ++kc) {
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
    if constexpr (SplitW5) wait_stage(hbar + 8, parity);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 4; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], descriptor(bsm1 + (kc - 4) * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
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
        uint64_t part_hint;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_hint));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab), "l"(part_hint) : "memory");
    }
    __syncwarp();
}

#include "first_product.cuh"
#include "projected_pair.cuh"
#include "opening_pair.cuh"

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD, bool Feed = false,
         projected::Pass Pass = projected::Pass::None>
__device__ __forceinline__ void hidden_body(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length,
       uint32_t* gates = nullptr) {
    static_assert(!Feed || (Full && !HEAD));

    constexpr bool paired = Pass != projected::Pass::None;
    constexpr bool main_pair = Pass == projected::Pass::Main;
    constexpr bool reader = main_pair && M == 2;
    constexpr bool end = Pass == projected::Pass::End;
    constexpr bool small = Pass == projected::Pass::Small;
    constexpr bool concurrent = Pass == projected::Pass::Side;
    constexpr bool retry = Pass == projected::Pass::Retry;
    static_assert(!paired || (Full && !Feed));
    static_assert(!main_pair || HEAD == reader);
    const auto plan = projected::plan(blockIdx.x, length);
    constexpr bool four = paired || (Feed ? M == 4 : Full && kFourRows);
    const unsigned steps = end ? length >> 25 : Full ? kTilesPerBlock : length;
    unsigned iterations = steps;
    if constexpr (main_pair) iterations = plan.steps();
    if constexpr (concurrent) iterations = projected::consumer_steps;
    if constexpr (small) iterations = HEAD ? 320 : 160;
    if constexpr (retry) iterations = length;
    if constexpr (Feed) iterations = (N == 8 || M == 4) ? 276 : N == 4 ? 272 : 256;
    if constexpr ((!Full || end) && trim_tail && M == 1 && N == 2) {
        // Keep steps for tile_at's row origin. Both blocks of each
        // tail cluster either leave here or run the same loop count.
        if (blockIdx.x >= kSideBlocks - 4) iterations = steps & ~3u;
        if (!iterations) return;
    }
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 4 && N == 4 && four) || (M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8 || (small && N == 4))));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    const int consumers = reader ? __popc(plan.peers()) : M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset + 8));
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
    auto locate = [&](unsigned i, auto source) {
        if constexpr (main_pair) {
            return plan.template locate<decltype(source)::value>(i);
        } else if constexpr (retry) {
            return projected::retry(blockIdx.x, i, length);
        } else if constexpr (small) {
            return projected::small<HEAD>(blockIdx.x, i);
        } else if constexpr (concurrent) {
            return projected::side(blockIdx.x, i);
        } else if constexpr (end) {
            if constexpr (M == 1) {
                auto tile = tile_at<1, 2>(blockIdx.x, i, steps);
                if (blockIdx.x < 8) tile.phase = (length >> 20) & 30u;
                return tile;
            } else {
                constexpr unsigned mid = M == 2 ? kMainBlocks : 0;
                return four_tile<M, N>(blockIdx.x + mid, i, length & 0x01ffffffu);
            }
        } else if constexpr (Feed) {
            return first_layer::tile<M, N>(i, length);
        } else {
            const unsigned mid = M == 2 && N == 4 && gridDim.x < kMainBlocks ? kMainBlocks : 0;
            if constexpr (four) return four_tile<M, N>(blockIdx.x + mid, i, length);
            else return tile_at<M, N>(blockIdx.x + mid, i, steps);
        }
    };
    // Only the issuing lane retains this state. A pair still drains
    // both multicasts after a miss. The affected block uses an already
    // complete input. The replay will clear its provisional sums.
    bool missed = false;
    auto issue = [&](unsigned it, unsigned t) {
        if (((concurrent || (small && HEAD)) ? tid == 0 : tid < 32 && elected) && it < iterations) {
            if constexpr (concurrent) {
                if (t == 0 && blockIdx.x < 16) {
                    if (!missed && it >= projected::side_lead) {
                        auto* word = gates + projected::fourth + it - projected::side_lead;
                        if (!projected::available(word)) {
                            missed = true;
                            atomicMax(gates + projected::retry_count, projected::consumer_steps - it);
                        }
                    }
                }
            }
            if constexpr (reader) {
                if (t == 0 && plan.shared_row(it)) first_layer::wait(gates + plan.key(it), 48);
            } else if constexpr (main_pair) {
                if (t == 14 && plan.shared_row(it) && plan.wave(it) >= projected::ring_waves)
                    first_layer::wait(gates + projected::returns + 3u * (plan.wave(it) - projected::ring_waves) + plan.r, 16);
            }
            const auto tile = locate(it, std::true_type{});
            if constexpr (small && HEAD) {
                if (t == 0 && it >= 160u && ((it - 160u) & 31u) < 8u)
                    first_layer::wait(gates + projected::gear_credits + (tile.row - 520u), 48);
            }
            if constexpr (Feed && M > 1) {
                if (t == 0 && (M == 4 || N == 8 || !(it & 3)))
                    first_layer::wait(gates + tile.row / 2, 2);
            }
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
            if constexpr (reader) {
                projected::fetch(plan, it, t, tile, tx, dst, bar, x, w);
                return;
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
                unsigned source = concurrent && missed ? 0u : tile.row;
                if constexpr (Feed && M > 1)
                    source = 2 * first_layer::slot(tile.row / 2) + (tile.row & 1);
                if constexpr (Feed && M == 1) source -= first_layer::main_tiles;
                const int8_t* input = x + act_offset_tile(tx.panel, source);
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                        "r"(bar), "l"(activation) : "memory");
                    }
                } else {
                    // A 1 by 2 pair shares two full panels. A 4 by 4 group
                    // uses two senders per panel. The 2 by 8 layout uses four.
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    constexpr unsigned perPanel = four ? N / 2 : (N == 2 ? 1 : 4);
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
                if constexpr (M == 4) {
                    // Ranks 0/1 send the two halves of panel 0.
                    // Ranks 2/3 do likewise for panel 1.
                    const unsigned p = r >> 1;
                    const unsigned off = (r & 1u) * 16384u;
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128 + off;
                    const unsigned b = dst + p * kPanelBytes + kXBytes + off;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 16384, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(15u << (4 * c))), "l"(policy) : "memory");
                } else {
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
        }
    };
    issue(0, 0);

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    constexpr bool pin_w5 = HEAD && TPOW_HEAD_WGMMA && (reader || concurrent);
    uint4 w5_reg[2]{};
    if constexpr (pin_w5) {
        const unsigned fcol = reader ? plan.template locate<false>(0).col : blockIdx.x;
        const char* src5 = reinterpret_cast<const char*>(w5p) + size_t(fcol) * 8192u;
        if (wg == 2) {
            w5_reg[0] = *reinterpret_cast<const uint4*>(src5 + (tid & 127) * 16);
            w5_reg[1] = *reinterpret_cast<const uint4*>(src5 + 2048 + (tid & 127) * 16);
        } else if (wg == 1) {
            w5_reg[0] = *reinterpret_cast<const uint4*>(src5 + 4096 + (tid & 127) * 16);
            w5_reg[1] = *reinterpret_cast<const uint4*>(src5 + 6144 + (tid & 127) * 16);
        }
    }
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < iterations; ++iter) {
        const auto tile = locate(iter, std::false_type{});
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        // The extra reader shape in feed_first needs a shorter loop
        // body to keep all 128 accumulators in registers.
        #pragma unroll ((main_pair || (Feed && M > 1)) ? 2 : 4)
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if constexpr (Feed && M > 1) {
                // All 16 reads are now in shared memory. The producer
                // can overwrite the global slot during the last dot.
                if (t == 15 && tid == 0) {
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + first_layer::credits + tile.row / 2);
                }
            }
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
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if constexpr (main_pair && !reader) {
                if (t == 0 && iter != 0 && plan.publish(iter - 1)) {
                    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    if ((tid & 127) == 0) first_layer::post(gates + plan.publication(iter - 1));
                }
            }
            if constexpr (reader) {
                // Step 11 is the last read overlapping the next writer.
                // Its transfer was requested at step 10. Let one lane wait
                // for it while the current matrix operations are in flight.
                constexpr unsigned last = 15 - projected::tail;
                static_assert(last > 0 && last % kStages == 1);
                if (t == last - 1 && tid == 128 && plan.shared_row(iter)) {
                    wait_stage(ready + 8 * (last % kStages), (last / kStages) & 1);
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + projected::returns + plan.key(iter));
                }
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // Group 2 can retire an even stage after submitting the next
            // odd stage. Groups 0 and 1 drain after each stage.
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                if constexpr (reader) projected::release(release, 0, plan.peers());
                else release_stage<M, N>(release, 0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                if constexpr (pin_w5) {
                    const unsigned off0 = (tid & 127) * 16;
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(dst5 + off0), "r"(w5_reg[0].x), "r"(w5_reg[0].y),
                                    "r"(w5_reg[0].z), "r"(w5_reg[0].w) : "memory");
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(dst5 + 2048 + off0), "r"(w5_reg[1].x), "r"(w5_reg[1].y),
                                    "r"(w5_reg[1].z), "r"(w5_reg[1].w) : "memory");
                } else {
                    const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
                    #pragma unroll
                    for (int n = 0; n < 4; ++n) {
                        const unsigned off = n * 2048 + (tid & 127) * 16;
                        asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                     :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                    }
                    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                }
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
#endif
            if (!HEAD && !main_pair && t == 15) {
                #pragma unroll
                for (int j = 0; j < ((Feed && M > 1) ? 2 : 4); ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
#if TPOW_HEAD_WGMMA
            if constexpr (pin_w5) {
                if (t == 15 && wg == 1) {
                    const unsigned dst5 = base + kStageBytes + kPanelBytes + 1 * 8192;
                    const unsigned off0 = (tid & 127) * 16;
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(dst5 + off0), "r"(w5_reg[0].x), "r"(w5_reg[0].y),
                                    "r"(w5_reg[0].z), "r"(w5_reg[0].w) : "memory");
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(dst5 + 2048 + off0), "r"(w5_reg[1].x), "r"(w5_reg[1].y),
                                    "r"(w5_reg[1].z), "r"(w5_reg[1].w) : "memory");
                    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                    asm volatile("barrier.sync 2, 128;" ::: "memory");
                    if (tid == 128)
                        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                     :: "r"(base + kHeadBarOffset + 8) : "memory");
                }
            }
#endif
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if (!HEAD || TPOW_HEAD_RED || t != 15) {
                if constexpr (reader) projected::release(release, s, plan.peers());
                else release_stage<M, N>(release, s);
            }
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg<pin_w5>(c, row, col, tile_bias, part, base + kStageBytes,
                                     base + kHeadBarOffset, iter & 1, wg);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            if (!TPOW_HEAD_RED) {
                if constexpr (reader) projected::release(release, 1, plan.peers());
                else release_stage<M, N>(release, 1);
            }
        } else {
            if constexpr (main_pair) {
                epilogue<true, 0, false>(c, tile.row, col, tile_bias, y);
                #pragma unroll
                for (int j = 0; j < 128; ++j)
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[j]) : "n"(kOffset));
                if (!reader && iter + 1 == iterations && plan.publish(iter)) {
                    // There is no following tile to overlap the last release.
                    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    if ((tid & 127) == 0) first_layer::post(gates + plan.publication(iter));
                }
            } else {
                epilogue<true, (Feed && M > 1) ? 2 : 4>(c, tile.row, col, tile_bias, y, first_bias, next);
            }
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

template<bool Full, int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    hidden_body<Full, M, N, HEAD>(x, w, bias, y, w5p, part, length);
}

#if TPOW_EMBED_V4
__global__ void __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
feed_first(const tpow_embed_v4::EmbedInput* input, const __grid_constant__ CUtensorMap tmap,
           const uint32_t* __restrict__ b0, unsigned row_base, int8_t* x,
           const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
           int8_t* y, uint32_t* gates, unsigned layout) {
    // Only the logical group moves. The rank within each cluster
    // is unchanged, so multicast masks keep the same recipients.
    const unsigned group = (layout >> (3 * (blockIdx.x / 16))) & 7u;
    if (group < 4) {
        hidden_body<true, 4, 4, false, true>(x, w, bias, y, nullptr, nullptr, layout, gates);
    } else if (group < 6) {
        hidden_body<true, 2, 8, false, true>(x, w, bias, y, nullptr, nullptr, layout, gates);
    } else if ((blockIdx.x & 15u) < 8) {
        hidden_body<true, 2, 4, false, true>(x, w, bias, y, nullptr, nullptr, layout, gates);
    } else {
        // Match the cluster-wide setup and drain in hidden_body.
        asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        first_layer::feed(gates, input, &tmap, b0, x, row_base);
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}

__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
feed_side(const int8_t* x, const int8_t* w, const uint32_t* bias, int8_t* y) {
    hidden_body<true, 1, 2, false, true>(x, w, bias, y, nullptr, nullptr, 0);
}
#endif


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

// Preserve the 16-group channel order and repacking convention of
// 0x471 (754938a1) and dadon (dadd2447). A common K permutation does
// not change a Hamming distance, so all four layers can use raw rows.
// Count each row once. The result is at most 32768, so it fits in
// the permutation scratch before chain1024_u8 overwrites that storage.
// As in 3125f8d0, |A xor B| = |A| + |B| - 2*|A and B|. This avoids
// sm_90a's out-of-line implementation of the XOR binary matrix product.
__global__ void row_popcounts(const int8_t* __restrict__ raw, uint16_t* __restrict__ ones) {
    const unsigned row = blockIdx.x * 8 + threadIdx.x / 32;
    const unsigned lane = threadIdx.x % 32;
    const uint4* src = reinterpret_cast<const uint4*>(raw) + row * 256;
    unsigned sum = 0;
    #pragma unroll
    for (unsigned i = 0; i < 8; ++i) {
        const uint4 v = src[32*i + lane];
        sum += __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
    }
    sum = __reduce_add_sync(0xffffffffu, sum);
    if (!lane) ones[row] = uint16_t(sum);
}

__global__ void __launch_bounds__(128)
bmma_dist1024_u8(const int8_t* __restrict__ packed, const uint16_t* __restrict__ ones,
                  uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ raw_out) {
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
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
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
    uint16_t* raw = raw_out + size_t(grp) * 1024u * 1024u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r0 = row0 + wy * 32 + mi * 16 + g;
            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            const int a = ones[g0+r0], b = ones[g0+r0+8];
            const int x = ones[g0+c0], y = ones[g0+c0+1];
            const int d0 = a + x - 2*acc[mi][nj][0], d1 = a + y - 2*acc[mi][nj][1];
            const int d2 = b + x - 2*acc[mi][nj][2], d3 = b + y - 2*acc[mi][nj][3];
            uint8_t v0 = q8(d0), v1 = q8(d1), v2 = q8(d2), v3 = q8(d3);
            if (r0 >= c0) {
                size_t p = size_t(r0)*1024+c0, q = size_t(c0)*1024+r0;
                dst[p] = dst[q] = v0; raw[p] = raw[q] = uint16_t(d0);
            }
            if (r0 >= c0+1) {
                size_t p = size_t(r0)*1024+c0+1, q = size_t(c0+1)*1024+r0;
                dst[p] = dst[q] = v1; raw[p] = raw[q] = uint16_t(d1);
            }
            if (r0+8 >= c0) {
                size_t p = size_t(r0+8)*1024+c0, q = size_t(c0)*1024+r0+8;
                dst[p] = dst[q] = v2; raw[p] = raw[q] = uint16_t(d2);
            }
            if (r0+8 >= c0+1) {
                size_t p = size_t(r0+8)*1024+c0+1, q = size_t(c0+1)*1024+r0+8;
                dst[p] = dst[q] = v3; raw[p] = raw[q] = uint16_t(d3);
            }
        }
    }
}

// 32-start greedy nearest-neighbor chains per 1024-block (fed into tour::rank_walks / elect / orient).
__global__ void __launch_bounds__(64)
chain1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0;
    int cur = blockIdx.y * 32;
    perm += blockIdx.y * 16384;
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

// A thread writes one 32-byte PRG block. Each consecutive pair of
// source bytes maps to the same lane as three more pairs 8 bytes apart.
// The PRG words are big endian. Select bytes 3,2,7,6 or 1,0,5,4
// so each PRMT both swaps the words and gathers pairs for one lane.
__global__ void __launch_bounds__(256)
direct_hidden(PrgMidstate mid, int8_t* __restrict__ out) {
    // Each CTA covers 128 outputs and 64 K positions. Adjacent threads
    // fill adjacent halves of the same swizzled 16-byte vector.
    const unsigned row = blockIdx.x / 64 * 128 + threadIdx.x / 2;
    const unsigned k = blockIdx.x % 64 * 64 + (threadIdx.x & 1) * 32;
    uint32_t w[8];
    tpow::prg_block_mid(mid, uint64_t(row) * 128 + k / 32, w);
    #pragma unroll
    for (unsigned i = 0; i < 4; ++i) {
        const unsigned p = i / 2;
        const unsigned pick = (i & 1) ? 0x4501 : 0x6723;
        const uint2 v = make_uint2(__byte_perm(w[p], w[p+2], pick),
                                  __byte_perm(w[p+4], w[p+6], pick));
        const unsigned offset = wire::address<TPOW_W_SWIZZLE>(row, wire::packed(k + 2*i));
        *reinterpret_cast<uint2*>(out + offset) = v;
    }
}

__global__ void canonical_order(uint16_t* perm) {
    const unsigned i = blockIdx.x * blockDim.x + threadIdx.x;
    perm[i] = uint16_t(i & 4095u);
}

// Stage one canonical W row in shared memory, then gather the preceding
// layer order directly into the selected weight swizzle.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = 3 - int(blockIdx.y); // 3->0 -> W4..W1 (W1 stays warm in L2)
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
    if (tid == 0) dst_b[t] = raw_b[src_row];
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
    if (tid < 32) sb[tid] = b5[tid] - kHeadTotalOrigin * tpow::Q_MUL;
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

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    bool use_host = false;
    bool host_registered = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr;
    cudaStream_t host_stream = nullptr;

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
    // One hexadecimal digit per physical cluster, lowest first.
    unsigned strip_order = 0x3654210u;
    bool use_feed = false;
    bool use_projected = false;
    bool use_opening = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in[kBuffers] = {};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;        // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;      // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;        // 16 x 1024 x 1024 clipped distances
    uint16_t* raw_distance = nullptr; // 16 x 1024 x 1024 exact uint16 Hamming distances
    tour::Link* arcs = nullptr;     // 16 x 256 x 64 Schooner/Tillerhead DP scratch
    uint16_t* perm = nullptr;       // 32 x 4 x 4096 multi-start P1..P4 permutations
    uint32_t* part[kBuffers] = {};  // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;           // packed W5 m16n8k32 B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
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

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events, bool order_channels = true) {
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

    if (order_channels) {
        row_popcounts<<<2048, 256, 0, st>>>(S.raw_w, S.perm);
        bmma_dist1024_u8<<<dim3(16, 16, 16), 128, 0, st>>>(S.raw_w, S.perm, S.dist, S.raw_distance);
        chain1024_u8<<<dim3(16, 32), 64, 0, st>>>(S.dist, S.perm);
        tour::rank_walks<<<dim3(16, 32), 256, 0, st>>>(S.raw_distance, S.perm, S.arcs);
        tour::elect<<<16, 256, 0, st>>>(S.arcs, S.perm);
        tour::prices<<<dim3(64, 16), 256, 0, st>>>(S.raw_distance, S.perm, S.arcs);
        tour::orient<<<16, 64, 0, st>>>(S.arcs, S.perm);
    } else {
        canonical_order<<<64, 256, 0, st>>>(S.perm);
    }
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}

#if TPOW_EMBED_V4
#if TPOW_EMBED_V4 && TPOW_SIDE_TOPO == 2
namespace opening {
bool supported() {
    constexpr int embed_smem = tpow_embed_v4::embed_panel_v4_smem_bytes<2>();
    if (cudaFuncSetAttribute(embed_opening_prefill, cudaFuncAttributeMaxDynamicSharedMemorySize, embed_smem) != cudaSuccess)
        return false;
    if (cudaFuncSetAttribute(co_prefill<4, 4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(co_end<4, 4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess)
        return false;
    for (auto k : {co_prefill<4, 4>, co_prefill<2, 4>, co_prefill<1, 2>,
                   co_end<4, 4>, co_end<2, 4>, co_end<1, 2>}) {
        if (cudaFuncSetAttribute(k, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
            return false;
    }
    if (cudaFuncSetAttribute(again16, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(co_side, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess) return false;
    auto check = [](auto fn) {
        if (cudaFuncSetAttribute(fn, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
            cudaFuncSetAttribute(fn, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess) return false;
        cudaLaunchAttribute attrs[2]{};
        attrs[0].id = cudaLaunchAttributeClusterDimension;
        attrs[0].val.clusterDim = {16, 1, 1};
        attrs[1].id = cudaLaunchAttributeCooperative;
        attrs[1].val.cooperative = 1;
        cudaLaunchConfig_t cfg{};
        cfg.gridDim = 112;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = kSmem;
        cfg.attrs = attrs;
        cfg.numAttrs = 2;
        int n = 0;
        return cudaOccupancyMaxActiveClusters(&n, fn, &cfg) == cudaSuccess && n >= 7;
    };
    return check(co_pair);
}

// K=2 opening (2,112 tile-rows): 1-wave L2 embed (72 CTAs) produces 16 prefill
// rows + pre-warms co_pair Bands 0..3; 2-step 128-SM co_prefill produces H1[0..15];
// 524-step co_pair + co_side produces H2[0..2,095]; 2-step 128-SM co_end gathers the
// remaining 16 rows. All intermediate buffers sit in S.act[1] (max row 760 << 2,112).
int run(int buf, int grid) {
    constexpr size_t stride = size_t(192) * 4096;
    constexpr size_t scratch = 736 * stride;
    constexpr size_t size = size_t(kRows) * 4096;
    constexpr size_t counters = 6400 * sizeof(uint32_t);
    constexpr int embed_smem = tpow_embed_v4::embed_panel_v4_smem_bytes<2>();
    static_assert(scratch + 24 * stride + counters <= size);
    static_assert(early::ex_slots <= 8 && early::exc + 2 * first_layer::credits <= 6400);
    auto* y = S.act[0];
    auto* inter = S.act[1];
    auto* x_prefill = inter + scratch;
    auto* x_copair = x_prefill + early::prefill_tiles * stride;
    auto* gates_copair = reinterpret_cast<uint32_t*>(inter + size - counters);
    auto op = S.embed_op[buf];
    const unsigned layout = four_layout(S.strip_order, 8, 0);
    const auto& l1 = S.layers[1];
    const auto& l2 = S.layers[2];

    CK(cudaMemsetAsync(gates_copair, 0, counters, S.stream));
    embed_opening_prefill<<<72, 384, embed_smem, S.stream>>>(
        op.input, op.tmap_w0, S.layers[0].b, unsigned(grid) * kRows, x_prefill, x_copair, gates_copair);
    CK(cudaGetLastError());

    // 2-step 128-SM H1 prefill: x_prefill[0..15] -> inter[0..15].
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    cudaLaunchAttribute attrs[2]{};
    attrs[0].id = cudaLaunchAttributeLaunchCompletionEvent;
    attrs[0].val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = 112;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.attrs = attrs;
    cfg.numAttrs = 1;
    cfg.stream = S.stream;
    CK(cudaLaunchKernelEx(&cfg, co_prefill<4, 4>, x_prefill, l1.w, l1.b, inter, layout));
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    attrs[0].val.launchCompletionEvent.event = S.mid_launched;
    cfg.gridDim = 8;
    cfg.stream = S.side_mid;
    CK(cudaLaunchKernelEx(&cfg, co_prefill<2, 4>, x_prefill, l1.w, l1.b, inter, layout));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    co_prefill<1, 2><<<8, 384, kSmem, S.side>>>(x_prefill, l1.w, l1.b, inter, layout);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));

    // 524-step cooperative H1+H2 pair + 20-CTA independent side stream.
    attrs[0] = {};
    attrs[0].id = cudaLaunchAttributeCooperative;
    attrs[0].val.cooperative = 1;
    attrs[1].id = cudaLaunchAttributeLaunchCompletionEvent;
    attrs[1].val.launchCompletionEvent.event = S.launched;
    cfg.gridDim = 112;
    cfg.stream = S.stream;
    cfg.numAttrs = 2;
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    CK(cudaLaunchKernelEx(&cfg, co_pair, op.input, op.tmap_w0, S.layers[0].b,
                          unsigned(grid) * kRows + early::prefill_tiles * 192u,
                          x_copair, l1.w, l1.b, l2.w, l2.b, inter, y, gates_copair, layout));
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
    co_side<<<20, 384, kSmem, S.side>>>(inter, l2.w, l2.b, y, gates_copair);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));

    // Any missing independent rows can be recovered now. The remaining
    // 16 rows have distinct destinations and need no further credits.
    again16<<<32, 384, kSmem, S.stream>>>(inter, l2.w, l2.b, y, gates_copair);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    attrs[0] = {};
    attrs[0].id = cudaLaunchAttributeLaunchCompletionEvent;
    attrs[0].val.launchCompletionEvent.event = S.launched;
    cfg.numAttrs = 1;
    CK(cudaLaunchKernelEx(&cfg, co_end<4, 4>, inter, l2.w, l2.b, y, layout));
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    attrs[0].val.launchCompletionEvent.event = S.mid_launched;
    cfg.gridDim = 8;
    cfg.stream = S.side_mid;
    CK(cudaLaunchKernelEx(&cfg, co_end<2, 4>, inter, l2.w, l2.b, y, layout));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    co_end<1, 2><<<8, 384, kSmem, S.side>>>(inter, l2.w, l2.b, y, layout);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}
} // namespace opening
#endif

// S.act[0] holds the two rings, the independent side input and two
// arrays of counters. Only the original full-size output is materialized.
int first_product(int buf, int g) {
#if TPOW_SIDE_TOPO == 2
    if (S.use_opening) return opening::run(buf, g);
#endif
    constexpr int main_rows = first_layer::main_tiles * 192;
    constexpr int side_rows = kRows - main_rows;
    constexpr size_t offset = first_layer::slots * 384 * 4096;
    constexpr size_t gate_bytes = 2 * first_layer::credits * sizeof(uint32_t);
    static_assert(offset + side_rows * 4096 + gate_bytes <= size_t(kRows) * 4096);
    auto op = S.embed_op[buf];
    op.y_panel = S.act[0] + offset;
    op.n_pairs = 10;
    auto* gates = reinterpret_cast<uint32_t*>(S.act[0] + size_t(kRows) * 4096 - gate_bytes);
    CK(cudaMemsetAsync(gates, 0, gate_bytes, S.stream));
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));

    cudaLaunchAttribute a[2]{};
    a[0].id = cudaLaunchAttributeCooperative;
    a[0].val.cooperative = 1;
    a[1].id = cudaLaunchAttributeLaunchCompletionEvent;
    a[1].val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = 112;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = a;
    cfg.numAttrs = 2;
    CK(cudaLaunchKernelEx(&cfg, feed_first, op.input, op.tmap_w0, S.layers[0].b, unsigned(g) * kRows,
                          S.act[0], S.layers[1].w, S.layers[1].b, S.act[1], gates,
                          four_layout(S.strip_order, 8, 0)));

    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
    if (op.run(S.side, g * kRows + main_rows, side_rows)) return -1;
    feed_side<<<20, 384, kSmem, S.side>>>(op.y_panel, S.layers[1].w, S.layers[1].b, S.act[1]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}
#endif

namespace projected {
template<int M, int N, bool Last>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
ends(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, unsigned length,
     const uint2* w5p, uint32_t* part) {
    hidden_body<true, M, N, Last, false, Pass::End>(x, w, b, y, w5p, part, length);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
extra(const int8_t* x, const int8_t* w, const uint32_t* b, const uint2* w5p,
      uint32_t* part, unsigned* gates) {
    hidden_body<true, 1, 2, true, false, Pass::Side>(x, w, b, nullptr, w5p, part, 0, gates);
}

template<bool Project>
__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
short_run(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y,
          const uint2* w5p, uint32_t* part, uint32_t* gates = nullptr) {
    hidden_body<true, 1, 2, Project, false, Pass::Small>(x, w, b, y, w5p, part, 0, gates);
}

// The projection accumulates by addition. Clear every row that any
// independent reader may have contributed to with an incomplete
// multicast. No other launch contributes to those rows after the join.
__global__ void clear_suffix(uint32_t* part, const unsigned* gates) {
    const unsigned count = gates[retry_count];
    if (!count) return;
    constexpr unsigned size = 192u * 32u;
    auto* out = reinterpret_cast<uint4*>(part + size_t(520u - count) * size);
    for (unsigned i = blockIdx.x * blockDim.x + threadIdx.x; i < count * (size / 4u);
         i += gridDim.x * blockDim.x) out[i] = make_uint4(0, 0, 0, 0);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
finish(const int8_t* x, const int8_t* w, const uint32_t* b, const uint2* w5p,
       uint32_t* part, unsigned* gates) {
    const unsigned count = gates[retry_count];
    if (!count) return;
    hidden_body<true, 1, 2, true, false, Pass::Retry>(x, w, b, nullptr, w5p, part, count, gates);
}

// A producer reads the output of layer 2, and writes its layer 3
// result into intermediate. The consumers include the projection.
// Intermediate, input, partial sums and credits have disjoint ranges.
__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
together(const int8_t* act, int8_t* intermediate, const int8_t* w3, const uint32_t* b3,
         const int8_t* w4, const uint32_t* b4, uint32_t* gates, unsigned layout,
         const uint2* w5p, uint32_t* part) {
    if (plan(blockIdx.x, layout).consumer()) {
        hidden_body<true, 2, 8, true, false, Pass::Main>(
            intermediate, w4, b4, nullptr, w5p, part, layout, gates);
    } else {
        hidden_body<true, 4, 4, false, false, Pass::Main>(
            act, w3, b3, intermediate, nullptr, nullptr, layout, gates);
    }
}
} // namespace projected

#if TPOW_SIDE_TOPO == 2
namespace projected {
bool supported() {
    if (!kFourRows || !TPOW_BLOCK384 || !TPOW_KREUSE || !S.use_cluster16) return false;
    int cooperative = 0;
    if (cudaDeviceGetAttribute(&cooperative, cudaDevAttrCooperativeLaunch, 0) != cudaSuccess ||
        !cooperative) return false;
    if (cudaFuncSetAttribute(together, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(together, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(short_run<false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(short_run<true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(extra, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(finish, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
        return false;
    for (auto f : {ends<4, 4, false>, ends<2, 4, false>, ends<1, 2, false>,
                   ends<4, 4, true>, ends<2, 4, true>, ends<1, 2, true>})
        if (cudaFuncSetAttribute(f, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
            return false;
    cudaLaunchAttribute a[2]{};
    a[0].id = cudaLaunchAttributeClusterDimension;
    a[0].val.clusterDim = {16, 1, 1};
    a[1].id = cudaLaunchAttributeCooperative;
    a[1].val.cooperative = 1;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.attrs = a;
    cfg.numAttrs = 2;
    int active = 0;
    return cudaOccupancyMaxActiveClusters(&active, together, &cfg) == cudaSuccess && active >= 7;
}

template<bool Last>
int ordinary(const int8_t* x, const LayerDev& layer, int8_t* y, unsigned layout, uint32_t* part) {
    constexpr unsigned steps = Last ? last_steps : first_steps;
    const uint2* w5p = Last ? S.w5p : nullptr;
    const unsigned arg = (steps << 25) | (layout & 0x01ffffffu);
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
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
    CK(cudaLaunchKernelEx(&cfg, ends<4, 4, Last>, x, layer.w, layer.b, y, arg, w5p, part));
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    attr.val.launchCompletionEvent.event = S.mid_launched;
    cfg.gridDim = kMidBlocks;
    cfg.stream = S.side_mid;
    CK(cudaLaunchKernelEx(&cfg, ends<2, 4, Last>, x, layer.w, layer.b, y, arg, w5p, part));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    ends<1, 2, Last><<<kSideBlocks, 384, kSmem, S.side>>>(x, layer.w, layer.b, y, arg, w5p, part);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

int run(uint32_t* part) {
    constexpr size_t gate_bytes = 2 * returns * sizeof(uint32_t);
    constexpr size_t offset = size_t(last_start) * 192 * 4096;
    static_assert(624ull * 192 * 4096 + gate_bytes <= size_t(kRows) * 4096);
    const auto* act = S.act[0];
    auto* tmp = S.act[1];
    auto* gates = reinterpret_cast<uint32_t*>(tmp + size_t(kRows) * 4096 - gate_bytes);
    const unsigned layout = four_layout(S.strip_order, 8, 0);
    const auto& a = S.layers[3];
    const auto& b = S.layers[4];
    CK(cudaMemsetAsync(gates, 0, gate_bytes, S.stream));
    if (ordinary<false>(act, a, tmp, layout, nullptr)) return -1;

    cudaLaunchAttribute attrs[2]{};
    attrs[0].id = cudaLaunchAttributeCooperative;
    attrs[0].val.cooperative = 1;
    attrs[1].id = cudaLaunchAttributeLaunchCompletionEvent;
    attrs[1].val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = attrs;
    cfg.numAttrs = 2;
    CK(cudaLaunchKernelEx(&cfg, together, act, tmp, a.w, a.b, b.w, b.b, gates, layout, S.w5p, part));
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    extra<<<16, 384, kSmem, S.side>>>(tmp, b.w, b.b, S.w5p, part, gates);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    short_run<false><<<4, 384, kSmem, S.side_mid>>>(act, a.w, a.b, tmp, nullptr, nullptr, nullptr);
    CK(cudaGetLastError());
    short_run<true><<<4, 384, kSmem, S.side_mid>>>(tmp, b.w, b.b, nullptr, S.w5p, part, gates);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    clear_suffix<<<128, 256, 0, S.stream>>>(part, gates);
    CK(cudaGetLastError());
    finish<<<16, 384, kSmem, S.stream>>>(tmp, b.w, b.b, S.w5p, part, gates);
    CK(cudaGetLastError());
    // The suffix addresses its rows relative to the compacted input.
    return ordinary<true>(tmp + offset, b, nullptr, layout, part + last_start * 192u * 32u);
}
} // namespace projected
#endif

#include "select_layout.cuh"

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full, bool tail_only = false>
int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    const unsigned off = unsigned(g) * (kRows / 16);
    const bool fed = Full && S.use_feed && S.use_cluster16;
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_EMBED_V4
    const unsigned rows = (grid_units(steps) * 16 + 127) & ~127u;
    if (fed) {
        if (wait_weights && g == 0) CK(cudaStreamWaitEvent(S.stream, S.w_ready[1], 0));
        if (wait_weights && g == 0 && S.use_opening) CK(cudaStreamWaitEvent(S.stream, S.w_ready[2], 0));
        if constexpr (!tail_only) {
            if (first_product(buf, g)) return -1;
        }
    } else if (S.embed_op[buf].run(S.stream, g * kRows, rows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    for (int j = fed ? (S.use_opening ? 2 : 1) : 0; j < 4; ++j) {
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }

#if TPOW_SIDE_TOPO == 2
        if (Full && j == 2 && S.use_projected && S.use_cluster16) {
            if (wait_weights && g == 0) {
                CK(cudaStreamWaitEvent(S.stream, S.w_ready[4], 0));
                CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
            }
            if (projected::run(S.part[buf] + size_t(off) * 512u)) return -1;
            ++j;
            continue;
        }
#endif
        CK(cudaEventRecord(S.input_ready, S.stream));
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
#endif
        const bool head = j == 3;
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = S.part[buf] + size_t(off) * 512u;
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
        // Full kernels know their length at compile time. Pass the
        // assignment in its place. A partial grid needs its step count.
        const unsigned arg = Full ? four_layout(S.strip_order, 8, 0) : steps;
        constexpr int m = Full && kFourRows ? 4 : 2;
        auto mainK = S.use_cluster16 ? (head ? hidden<Full, m, 16 / m, true> : hidden<Full, m, 16 / m, false>)
                                     : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, arg));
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
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, arg));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, arg);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}

int run_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    return steps==kTilesPerBlock ? specialized_grid<true>(buf,g,wait_weights,kTilesPerBlock)
                                  : specialized_grid<false>(buf,g,wait_weights,steps);
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& bundle : S.grid_graph) {
        for (auto& ge : bundle) {
            if (ge) cudaGraphExecDestroy(ge);
            ge = nullptr;
        }
    }
    S.has_grid_graphs = false;
}

bool capture_grid(int buf, int g) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    // Launch the cooperative part separately. Capturing it together
    // with the remaining layers can serialize their three streams.
    bool ok = specialized_grid<true, true>(buf, g, false) == 0;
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

__device__ __forceinline__ void st_cs_u32(uint32_t* addr, uint32_t val) {
    asm volatile("st.global.cs.u32 [%0], %1;" :: "l"(addr), "r"(val) : "memory");
}

// AMX fallback: reformat canonical GPU weights into [N/32][K/64][2][16][16][4].
__global__ void __launch_bounds__(256)
host_panels(const uint32_t* __restrict__ w, const uint32_t* __restrict__ b,
            unsigned K, unsigned N, uint32_t adjust,
            uint32_t* __restrict__ dst, uint32_t* __restrict__ bias) {
    const unsigned idx = blockIdx.x * blockDim.x + threadIdx.x;
    const unsigned q = idx & 511u, group = idx >> 9;
    const unsigned row = (group / (K >> 6)) * 32u + (q >> 8) * 16u + (q & 15u);
    const unsigned k = (group % (K >> 6)) * 16u + ((q >> 4) & 15u);
    if (idx < (K * N) >> 2) st_cs_u32(dst + idx, w[row * (K >> 2) + k]);
    if (idx < N) bias[idx] = b[idx] + adjust;
}

// VNNI L0 (64 -> 4096): [64][16][64][4] + folded (-128*sum)*Q_MUL + 0x80000000u.
__global__ void __launch_bounds__(256)
vnni_wide_l0_kernel(const uint32_t* __restrict__ w, const uint32_t* __restrict__ b,
                    uint32_t* __restrict__ dst, uint32_t* __restrict__ out) {
    __shared__ uint32_t words[64][17];
    const unsigned t = threadIdx.x, j = blockIdx.x * 64u;
    #pragma unroll
    for (unsigned i = t; i < 1024u; i += 256u)
        words[i >> 4][i & 15u] = w[(j + (i >> 4)) * 16u + (i & 15u)];
    __syncthreads();
    #pragma unroll
    for (unsigned i = t; i < 1024u; i += 256u)
        st_cs_u32(dst + j * 16u + i, words[i & 63u][i >> 6]);
    const unsigned rl = t >> 2, lane4 = t & 3u;
    int sum = 0;
    #pragma unroll
    for (unsigned q = lane4; q < 16u; q += 4u)
        sum = __dp4a(int(words[rl][q]), 0x01010101, sum);
    sum += __shfl_xor_sync(0xffffffffu, sum, 1);
    sum += __shfl_xor_sync(0xffffffffu, sum, 2);
    if (lane4 == 0u)
        out[j + rl] = b[j + rl] - (128u * uint32_t(sum)) * tpow::Q_MUL + 0x80000000u;
}

// VNNI L1..L4 batched (4 x 4096 -> 4096): [64][1024][64][4] + (kOffset - 128*sum)*Q_MUL + 0x80000000u.
__global__ void __launch_bounds__(256)
vnni_wide_hidden_4_kernel(const uint32_t* __restrict__ raw_w, const uint32_t* __restrict__ raw_b,
                          uint32_t* __restrict__ dst_w1, uint32_t* __restrict__ dst_b1) {
    __shared__ uint32_t words[64][17];
    const unsigned t = threadIdx.x, j = blockIdx.x * 64u, k = blockIdx.y * 16u, l = blockIdx.z;
    const uint32_t* w = raw_w + size_t(l) * (4096u * 1024u);
    uint32_t* dst = dst_w1 + size_t(l) * (4096u * 1024u);
    #pragma unroll
    for (unsigned i = t; i < 1024u; i += 256u)
        words[i >> 4][i & 15u] = w[size_t(j + (i >> 4)) * 1024u + k + (i & 15u)];
    __syncthreads();
    #pragma unroll
    for (unsigned i = t; i < 1024u; i += 256u)
        st_cs_u32(dst + size_t(j) * 1024u + k * 64u + i, words[i & 63u][i >> 6]);
    if (blockIdx.y < 8u) {
        const unsigned r = j + blockIdx.y * 8u + (t >> 5);
        int sum = 0;
        #pragma unroll
        for (int x = int(t & 31u); x < 1024; x += 32)
            sum = __dp4a(int(w[size_t(r) * 1024u + x]), 0x01010101, sum);
        sum = __reduce_add_sync(0xffffffffu, sum);
        if ((t & 31u) == 0u) {
            const uint32_t br = raw_b[size_t(l) * 4096u + r];
            dst_b1[size_t(l) * amx::width + r] =
                br + (kOffset - 128u * uint32_t(sum)) * tpow::Q_MUL + 0x80000000u;
        }
    }
}

// VNNI L5 (4096 -> 32): [1][1024][32][4] + (-128*sum)*Q_MUL (no +0x80000000u).
__global__ void __launch_bounds__(256)
vnni_wide_l5_kernel(const uint32_t* __restrict__ w, const uint32_t* __restrict__ b,
                    uint32_t* __restrict__ dst, uint32_t* __restrict__ out) {
    __shared__ uint32_t words[32][17];
    const unsigned t = threadIdx.x, k = blockIdx.x * 16u;
    #pragma unroll
    for (unsigned i = t; i < 512u; i += 256u)
        words[i >> 4][i & 15u] = w[(i >> 4) * 1024u + k + (i & 15u)];
    __syncthreads();
    #pragma unroll
    for (unsigned i = t; i < 512u; i += 256u)
        st_cs_u32(dst + k * 32u + i, words[i & 31u][i >> 5]);
    if (blockIdx.x < 4u) {
        const unsigned r = blockIdx.x * 8u + (t >> 5);
        int sum = 0;
        #pragma unroll
        for (int x = int(t & 31u); x < 1024; x += 32)
            sum = __dp4a(int(w[size_t(r) * 1024u + x]), 0x01010101, sum);
        sum = __reduce_add_sync(0xffffffffu, sum);
        if ((t & 31u) == 0u)
            out[r] = b[r] - (128u * uint32_t(sum)) * tpow::Q_MUL;
    }
}

int prepare_host(bool fork) {
    if (fork) CK(cudaStreamWaitEvent(S.host_stream, S.w_ready[0], 0));
    if (amx::wide_image()) {
        vnni_wide_l0_kernel<<<64, 256, 0, S.host_stream>>>(
            reinterpret_cast<const uint32_t*>(S.layers[0].w), S.layers[0].b,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(0)),
            S.device_model->b);
        CK(cudaGetLastError());
        vnni_wide_hidden_4_kernel<<<dim3(64, 64, 4), 256, 0, S.host_stream>>>(
            reinterpret_cast<const uint32_t*>(S.raw_w), S.raw_b,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(1)),
            S.device_model->b + amx::width);
        CK(cudaGetLastError());
        vnni_wide_l5_kernel<<<64, 256, 0, S.host_stream>>>(
            reinterpret_cast<const uint32_t*>(S.layers[5].w), S.layers[5].b,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(5)),
            S.device_model->b + 5 * amx::width);
        CK(cudaGetLastError());
    } else {
        for (int l = 0; l < 6; ++l) {
            const unsigned K = amx::in_width(l), N = amx::out_width(l);
            const bool edge = (l == 0 || l == 5);
            const auto* raw = edge ? S.layers[l].w : S.raw_w + size_t(l - 1) * 4096u * 4096u;
            const auto* bias = edge ? S.layers[l].b : S.raw_b + size_t(l - 1) * 4096u;
            host_panels<<<(K * N) / 1024u, 256, 0, S.host_stream>>>(
                reinterpret_cast<const uint32_t*>(raw), bias, K, N,
                (!edge ? kOffset * tpow::Q_MUL : 0u),
                reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)),
                S.device_model->b + l * amx::width);
            CK(cudaGetLastError());
        }
    }
    CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                       cudaMemcpyDeviceToHost, S.host_stream));
    CK(cudaEventRecord(S.host_ready, S.host_stream));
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
    // Clear all slots the selected schedule can touch, including any
    // extra rows beyond the last valid unit. The host suffix can only
    // shrink a prepared batch and the capacity function is monotone.
#if TPOW_EMBED_V4
    *S.h_embed_in[buf] = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], S.h_embed_in[buf], sizeof(tpow_embed_v4::EmbedInput),
                       cudaMemcpyHostToDevice, st));
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    constexpr unsigned grid = kRows / 16;
    const unsigned last = valid % grid;
    const unsigned padded = TPOW_EMBED_V4 ? valid - last + grid_units(grid_steps(last))
                                           : (valid + grid - 1) / grid * grid;
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids_range(int buf, int g_begin, int g_end, unsigned valid, bool wait_weights) {
    for (int g = g_begin; g < g_end && unsigned(g) * (kRows / 16) < valid; ++g) {
        const unsigned left = valid - unsigned(g) * (kRows / 16);
        if (left < kRows / 16 && TPOW_EMBED_V4) {
            static_assert(kTilesPerBlock == 256 && kRows == 405504);
            if (run_grid(buf, g, wait_weights, grid_steps(left))) return -1;
            continue;
        }
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && !(wait_weights && g == 0)) {
#if TPOW_EMBED_V4
            if (S.use_cluster16 && S.use_feed && first_product(buf, g)) return -1;
#endif
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g, wait_weights)) return -1;
    }
    return 0;
}

int run_grids(int buf, unsigned valid, bool wait_weights) {
    return run_grids_range(buf, 0, kBundle, valid, wait_weights);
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
    CK(cudaMalloc(&S.dist, size_t(16) * 1024 * 1024 * sizeof(uint8_t)));
    CK(cudaMalloc(&S.raw_distance, size_t(16) * 1024 * 1024 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.arcs, size_t(16) * 256 * 64 * sizeof(tour::Link)));
    CK(cudaMalloc(&S.perm, size_t(32) * 4 * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
        CK(cudaMallocHost(&S.h_embed_in[buf], sizeof(tpow_embed_v4::EmbedInput)));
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
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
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

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
    S.use_feed = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    constexpr int m = kFourRows ? 4 : 2;
    if (cudaFuncSetAttribute(hidden<true, m, 16 / m>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, m, 16 / m>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, m, 16 / m, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, m, 16 / m, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, m, 16 / m>, &probe_cfg) == cudaSuccess &&
            num_clusters >= (kMainBlocks / 16)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

#if TPOW_EMBED_V4
    // The ring addresses use the 384-row panel layout. Other
    // layouts and portable clusters keep the separate embedding.
    if (S.use_cluster16 && TPOW_BLOCK384) {
        int cooperative = 0;
        if (cudaDeviceGetAttribute(&cooperative, cudaDevAttrCooperativeLaunch, 0) == cudaSuccess &&
            cooperative &&
            cudaFuncSetAttribute(feed_first, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
            cudaFuncSetAttribute(feed_first, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
            cudaFuncSetAttribute(feed_side, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
            cudaLaunchConfig_t cfg{};
            cfg.gridDim = 112;
            cfg.blockDim = 384;
            cfg.dynamicSmemBytes = kSmem;
            cudaLaunchAttribute a[2]{};
            a[0].id = cudaLaunchAttributeClusterDimension;
            a[0].val.clusterDim = {16, 1, 1};
            a[1].id = cudaLaunchAttributeCooperative;
            a[1].val.cooperative = 1;
            cfg.attrs = a;
            cfg.numAttrs = 2;
            int active = 0;
            S.use_feed = cudaOccupancyMaxActiveClusters(&active, feed_first, &cfg) == cudaSuccess && active >= 7;
        }
        (void)cudaGetLastError();
    }
#endif

#if TPOW_SIDE_TOPO == 2
    S.use_projected = projected::supported();
#if TPOW_EMBED_V4
    S.use_opening = S.use_feed && S.use_projected && opening::supported();
#endif
    (void)cudaGetLastError();
#endif
    // Warm up kernels and initialize padding rows with a disposable seed.
    // A failed 16-block launch falls back to the portable 8-block cluster.
#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int buf = 0; buf < kBuffers; ++buf) {
            if (S.embed_op[buf].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                    S.layers[0].b, S.act[0], sm_count) != 0) return -1;
        }
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    // Exercise both the partial-grid worker and one complete captured
    // grid. Only the first buffer is executed here. The other graph
    // captures pointers and every real request prepares its own input.
    constexpr unsigned probe = TPOW_EMBED_V4 ? grid_units(4) : kRows / 16;
    static_assert(probe >= amx::threads * TPOW_AMX_CHUNK * TPOW_AMX_BATCH + amx::drain);
    if (make_model(sw, S.stream, false)) return -1;
    if (prepare_batch(sw, 0, probe, 0, S.stream)) return -1;
    if (run_grids(0, probe, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        S.use_feed = false;
        if (prepare_batch(sw, 0, probe, 0, S.stream) || run_grids(0, probe, false)) return -1;
    }
    if (digest_batch(dmid, 0, probe, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_EMBED_V4
    if (choose_strips()) return -1;
#endif
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs) {
        // Initialize all input counters and partial sums for this full
        // grid independently of the shorter arithmetic check above.
        if (prepare_batch(sw, 0, kRows / 16, 0, S.stream)) return -1;
#if TPOW_EMBED_V4
        if (S.use_cluster16 && S.use_feed && first_product(0, 0)) return -1;
#endif
        if (cudaGraphLaunch(S.grid_graph[0][0], S.stream) != cudaSuccess ||
            cudaStreamSynchronize(S.stream) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
            S.use_feed = false;
            S.use_projected = false;
        }
    }
#endif
    if (amx::supported()) {
        // The untimed dummy model checks both GPU streaming VNNI packing and the
        // two-thread arithmetic before either is trusted for a real seed.
        constexpr size_t kHpAlign = 2ull << 20;
        const size_t hp_bytes = (sizeof(amx::Model) + kHpAlign - 1u) & ~(kHpAlign - 1u);
        bool host_ok = false;
        S.host_registered = false;
#if defined(__linux__)
        void* hp_mem = std::aligned_alloc(kHpAlign, hp_bytes);
        if (hp_mem) {
            (void)madvise(hp_mem, hp_bytes, MADV_HUGEPAGE);
            if (cudaHostRegister(hp_mem, hp_bytes, cudaHostRegisterDefault) == cudaSuccess) {
                S.host_model = static_cast<amx::Model*>(hp_mem);
                S.host_registered = true;
                host_ok = true;
            } else {
                (void)cudaGetLastError();
                std::free(hp_mem);
            }
        }
#endif
        if (!host_ok) {
            host_ok = (cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess);
        }
        if (host_ok &&
            cudaStreamCreateWithPriority(&S.host_stream, cudaStreamNonBlocking, least_prio) == cudaSuccess &&
            cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
                == cudaSuccess) {
            if (prepare_host(false)) return -1;
            CK(cudaEventSynchronize(S.host_ready));
            S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
        }
        if (!S.use_host) {
            (void)cudaGetLastError();
            if (S.host_ready) { (void)cudaEventDestroy(S.host_ready); S.host_ready = nullptr; }
            if (S.host_stream) { (void)cudaStreamDestroy(S.host_stream); S.host_stream = nullptr; }
            if (S.host_model) {
                if (S.host_registered) {
                    (void)cudaHostUnregister(S.host_model);
                    std::free(S.host_model);
                } else {
                    (void)cudaFreeHost(S.host_model);
                }
                S.host_model = nullptr;
                S.host_registered = false;
            }
            if (S.device_model) { (void)cudaFree(S.device_model); S.device_model = nullptr; }
        }
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

#if defined(__linux__)
    uint64_t t_run0 = 0;
    {
        timespec ts0{};
        if (clock_gettime(CLOCK_MONOTONIC, &ts0) == 0)
            t_run0 = uint64_t(ts0.tv_sec) * 1000000000ull + uint64_t(ts0.tv_nsec);
    }
#endif
    HostTail host;
    const bool assist = S.use_host && n_units >= 4 * kBatchUnits;
    if (assist) amx::begin(seed, first_unit + n_units, n_units);
    unsigned suffix = 0;
    uint64_t gpu_units = n_units;
    uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = gpu_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
#if TPOW_AUX_OVERLAP
    // Prepare Batch 0 input on aux while the model is built on S.stream.
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
#endif
    constexpr uint64_t kOrderFrom = kRows / 16;
    if (make_model(sw, S.stream, assist, n_units >= kOrderFrom)) return -1;
    if (assist && prepare_host(true)) return -1;

    constexpr unsigned kGridUnits = kRows / 16;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        // A prepared but unlaunched last batch may shrink. Launches that
        // already own GPU output are never shortened retrospectively.
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
                // Late final-grid fast path: launch guaranteed leading K=2 super-grid (25,344 units),
                // emit batch b-1 while CPU keeps computing, sleep at 0 CPU, then join CPU (<0.2 ms)
                // and size only the remaining short tail grid.
                if (b > 0 && kBundle >= 2 && left <= kBatchUnits &&
                    left > kGridUnits + amx::completed() + 1536u) {
                    const uint64_t first = first_unit + b * kBatchUnits;
                    const int slot = int(b & 1), buf = slot % kBuffers;
                    constexpr int n_pre = 1;
#if TPOW_AUX_OVERLAP
                    CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
                    if (prepare_batch(sw, first, unsigned(left), buf, S.stream)) return -1;
#endif
                    if (run_grids_range(buf, 0, n_pre, unsigned(left), false)) return -1;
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
                    if (run_grids_range(buf, n_pre, kBundle, valid, false)) return -1;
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
                const unsigned done = host.finish();
                suffix = done > left ? unsigned(left) : done;
                gpu_units = n_units - suffix;
                n_batches = b + (gpu_units > b * kBatchUnits);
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
            if (assist && !b) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }
#if TPOW_AUX_OVERLAP
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1, S.aux))
                return -1;
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
#else
            if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
        }
        // Drain one iteration late. Host slot b-1 is consumed before digest b+1
        // can be submitted, including the single-bundle and short-tail cases.
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            if (host.running) amx::observe(n_units, (pb + 1) * kBatchUnits, kBatchUnits, kRows / 16);
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
