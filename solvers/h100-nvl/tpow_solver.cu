// TPoW-v1 Hopper sm_90a Candidate v30 Solver:
// - Pure unfused calibrated 4x4 dual-uGPU architecture (T=128, K=4, 5-page 3.87 GiB rotating ring)
//   Active per-layer working set: 1.5625 GiB < 2.00 GiB GPC L2 uTLB; L4+Head W4+S.part: 28.38 < 30 MiB/uGPU L2.
// - 3-stream choose_strips_unfused() (112x 4x4 + 8x 2x4 mid + 12x 1x2 side) locking {0,1,2,3}/{4,5,6} onto uGPUs.
// - Unified 4x4 1-step trim_tail partial grid (four_tail_arg).
// - Zero-spill Hopper sm_90a SASS/PTX diet (<=156r): TPOW_ISSUE_DIET (generalized for M=4,2,1),
//   TPOW_RF_BANK_SWAP (0/128 Q_MUL IMAD RF bank conflicts), TPOW_KOFF_DUAL (0x00140000u),
//   1x8 ScaleOut::Zero RS-WGMMA + synchronous L2::evict_first Cool UBLKRED.
// - 5-layer L2-resident 4,096-wide .and.popc Longshore + Tillerhead + Ripple tour (pi_0..pi_4)
//   aliased in S.act_pool (32 MiB = 16 MiB/uGPU < 30 MiB/uGPU L2, -48 MiB VRAM), with isolated
//   canonical raw_w0/raw_b0 for zero-race host Zen 4 2-core AVX-512 VNNI suffix overlap.
// Attribution: builds on @0x471 (PR #342 four_tile & select_layout), @newjordan (PR #345 Wharf,
// PR #358 Ripple, PR #362 Longshore), and @0xChqrles (PR #373 SASS diet, PR #381 ScaleOut::Zero UBLKRED).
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
#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1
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
constexpr bool kFourRows = TPOW_SIDE_TOPO == 2 && TPOW_STATIONARY_W && TPOW_EMBED_V4;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
constexpr int kBundle = 4;
constexpr int kActPages = kBundle + 1;
constexpr unsigned kGridUnits = kRows / 16u;
constexpr size_t kPage = size_t(kRows) * 4096ull;
constexpr int kBatchUnits = kBundle * int(kGridUnits);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);
static_assert(size_t(kBundle) * kPage < (1ull << 32));
static_assert(kPage >= 32ull * 1024ull * 1024ull);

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

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// 2 set bits (1,310,720): keeps >99.99% of intermediate partial sums positive (bit 31 == 0).
constexpr uint32_t kOffset = 0x00140000u;
static_assert((1u << 26) + kOffset < (1u << 31));

__device__ __forceinline__ void reset_koff_pair(uint32_t& even_dst, uint32_t& odd_dst, uint32_t ukoff) {
    asm volatile("mov.b32 %0, %1;" : "=r"(even_dst) : "n"(kOffset));
    asm volatile("lop3.b32 %0, %1, 0, 0, 0xf0;" : "=r"(odd_dst) : "r"(ukoff));
}

template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint2* prefetched = nullptr,
                                         uint32_t* next = nullptr, uint32_t ukoff = kOffset) {
    const int tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + (tid / 32) * 16 + ((tid & 31) >> 2);
    const int lane = tid & 3;
    const unsigned r63 = unsigned(r) & 63u;
    const unsigned r_hi = unsigned(r) & ~63u;
    int8_t* const dst0 = y + (Preload ? (act_offset_tile(unsigned(col) >> 7, unsigned(row)) + r_hi * 128u)
                                      : act_offset(unsigned(col) >> 7, r_hi))
                           + wire::xvec<64>(r63, unsigned(lane));
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            const uint2 b = (Preload && g == 0 && j < 4)
                ? prefetched[j]
                : *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            // Preload == true (L1..L3): b1..b4 pair-swapped -> (b.y, b.x) eliminates 128/128 RF bank conflicts.
            const uint32_t b_even = Preload ? b.y : b.x;
            const uint32_t b_odd  = Preload ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2]     = c[a]     * tpow::Q_MUL + b_even;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b_odd;
                if constexpr (Preload) {
                    reset_koff_pair(next[a], next[a + 1], ukoff);
                }
            }
        }
        int8_t* const dstg = dst0 + ((unsigned(g) >> 1) * kActStride + (unsigned(g) & 1u) * 4096u);
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            const uint32_t* p = v[i];
            const uint4 z = make_uint4(pack_top(p[0],  p[1],  p[2],  p[3]),
                                       pack_top(p[4],  p[5],  p[6],  p[7]),
                                       pack_top(p[8],  p[9],  p[10], p[11]),
                                       pack_top(p[12], p[13], p[14], p[15]));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dstg + i * 512), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
// K=64 fallback embed (used only when TPOW_EMBED_V4 == 0).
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
    epilogue<false>(c, row, col, bias + col, y);
}
#endif

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    const int lane = threadIdx.x & 127;
    const int rank = int(blockIdx.x % (M * N));
    if (lane >= 32) return;
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        const unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;
constexpr int kSmem = kHeadBarOffset + 16; // Single hbar (230,480 B)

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

#if !TPOW_HEAD_WGMMA
__device__ __forceinline__ void head_epilogue(uint32_t* c, int row, int col, const uint32_t* bias,
                                              const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                              unsigned stage) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid >> 5;
    const uint2* wp = w5p + size_t(col / 32) * 128 + lane;
    uint32_t h[16] = {};
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        const uint32_t a0 = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        const uint32_t a1 = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        const uint32_t a2 = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        const uint32_t a3 = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
        #pragma unroll
        for (int n = 0; n < 4; ++n) mma16832(h + 4 * n, a0, a1, a2, a3, __ldg(wp + (kc * 4 + n) * 32));
    }
#if TPOW_HEAD_RED
    (void)stage;
    {
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
        #pragma unroll
        for (int n = 0; n < 4; ++n)
            #pragma unroll
            for (int e = 0; e < 4; ++e)
                asm volatile("red.global.add.u32 [%0], %1;" :: "l"(dst + (n * 32 + lane) * 4 + e), "r"(h[4 * n + e]) : "memory");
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
        uint64_t part_hint;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_hint));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 2048, %2;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab), "l"(part_hint) : "memory");
    }
    __syncwarp();
}
#endif

// 1x8 RS-WGMMA with ScaleOut::Zero on kc == 0, WG2 self-wait skip, RF_BANK_SWAP,
// and synchronous L2::evict_first Cool UBLKRED (zero SplitW5 stall, zero Ballastbank tax).
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid >> 5;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) asm volatile("" : "=r"(x));
    if (wg != 2) wait_stage(hbar, parity);

    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        const auto scale = (kc == 0) ? cute::SM90::GMMA::ScaleOut::Zero
                                     : cute::SM90::GMMA::ScaleOut::One;
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            descriptor(bsm + (kc / 4) * 4096 + (kc % 4) * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15], scale);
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
                     :: "r"(slab + (n * 32 + lane) * 16),
                        "r"(h[4 * n]), "r"(h[4 * n + 1]), "r"(h[4 * n + 2]), "r"(h[4 * n + 3])
                     : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127) == 0) {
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

// Pure unfused hidden kernel: Four=true uses four_tile<M,N>, Four=false uses portable tile_at<2,4>.
template<bool Full, int M, int N, bool HEAD = false, bool Four = true>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    static_assert((M == 4 && N == 4 && Four) || (M == 2 && (N == 1 || N == 4)) || (M == 1 && N == 2));
    const unsigned steps = Full ? kTilesPerBlock : (Four ? (length >> 21) : length);
    const unsigned layout_code = Full ? length : ((8u << 21) | (length & 0x1fffffu));
    unsigned iterations = steps;
    if constexpr (!Full && trim_tail && M == 1 && N == 2) {
        if (blockIdx.x >= kSideBlocks - 4u) iterations = steps & ~3u;
        if (!iterations) return;
    }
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
                         :: "r"(empty + s * 8), "n"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;

    // Hoist CTA-invariant geometry and multicast masks into UR outside the iter loop.
    // Keep createpolicy local to predicated 1-thread TMA blocks (0 GPRs live across WGMMA).
    const unsigned bid_const = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    const unsigned r_cta = blockIdx.x % M, c_cta = (blockIdx.x / M) % N;
    const uint32_t ukoff = __shfl_sync(0xffffffffu, kOffset, 0);

    constexpr unsigned kRowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
    constexpr unsigned kPerPanel = (N == 2) ? 1u : (Four ? (N / 2u) : 4u);
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;
    const uint16_t x_mcast_c = uint16_t(kRowMask << r_cta);
    const unsigned x_half_c = c_cta / kPerPanel;
    const unsigned x_off_c = (c_cta % kPerPanel) * kXSliceBytes;
    const unsigned x_dst_off_c = x_half_c * kPanelBytes + x_off_c;
    const unsigned x_src_off_c = x_half_c * kActStride + x_off_c;

    const uint16_t w_mcast_c = uint16_t(((1u << M) - 1u) << (M * c_cta));
    const unsigned w_p_c = (M == 4) ? (r_cta >> 1) : r_cta;
    const unsigned w_off_c = (M == 4) ? ((r_cta & 1u) * 16384u) : 0u;
    const unsigned w_dst_off_c = w_p_c * kPanelBytes + kXBytes + w_off_c;

    auto locate = [&](unsigned i) {
        if constexpr (Four) return four_tile<M, N>(bid_const, i, layout_code, steps);
        else                return tile_at<M, N>(bid_const, i, steps);
    };

    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256u;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8u * s;
        if (it != 0u || t >= kStages) wait_empty(empty + 8u * s, 1 ^ ((t / kStages) & 1u));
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
            } else {
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
            }
            const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
            if constexpr (N == 1) {
                #pragma unroll
                for (int p = 0; p < 2; ++p) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                    "r"(bar), "l"(activation) : "memory");
                }
            } else if constexpr (2 * kPerPanel == N) {
                // (1,2) with perPanel=1 (24576 B) and (4,4)/(2,4) with Four=true perPanel=2 (12288 B): 1 TMA/CTA.
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
            } else {
                // Portable (2,4) with Four=false perPanel=4 (6144 B): 2 TMAs/CTA.
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_off_c), "l"(input + x_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + kPanelBytes + x_off_c), "l"(input + kActStride + x_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
            }
        }
        if (tx.w) {
            uint64_t policy_el;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy_el));
            if constexpr (M == 4) {
                const int8_t* src = w + ((tx.panel + w_p_c) * 4096u + col) * 128u + w_off_c;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 16384, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar), "h"(w_mcast_c), "l"(policy_el) : "memory");
            } else if constexpr (M == 2) {
                const int8_t* src = w + ((tx.panel + w_p_c) * 4096u + col) * 128u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar), "h"(w_mcast_c), "l"(policy_el) : "memory");
            } else {
                #pragma unroll
                for (unsigned p = 0; p < 2u; ++p) {
                    const int8_t* src = w + ((tx.panel + p) * 4096u + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes + kXBytes), "l"(src), "r"(bar), "l"(policy_el) : "memory");
                }
            }
        }
    };

    if (tid < 32u && elected) issue_tile(locate(0u), 0u, 0u);

    uint32_t next[128];
    if constexpr (!HEAD) {
        #pragma unroll
        for (int i = 0; i < 128; i += 2) reset_koff_pair(next[i], next[i + 1], ukoff);
    }
    const int wg = __shfl_sync(0xffffffffu, int(tid / 128u), 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + unsigned(wg) * (64u * 8u);
    const uint32_t bw = low + 192u * 8u;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

    #pragma unroll 1
    for (unsigned iter = 0; iter < iterations; ++iter) {
        const auto tile = locate(iter);
        const int row = int(tile.row) * 192, col = int(tile.col) * 256;
        uint32_t c[128];
        if constexpr (HEAD) {
            #pragma unroll
            for (int i = 0; i < 128; i += 2) reset_koff_pair(c[i], c[i + 1], ukoff);
        } else {
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = next[i];
        }
        const auto* tile_bias = cached + tile.bank * 256u;
        uint2 first_bias[4]; // Uninitialized: drops 4x CS2R RZ and t=0..14 live-range extension.
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll (M == 1 ? 2 : 4)
#endif
        for (unsigned t = 0; t < 16u; ++t) {
            const int s = int(t % kStages);
            if (tid < 32u && elected) {
                if (t < 15u) issue_tile(tile, iter, t + 1u);
                else if (iter + 1u < iterations) issue_tile(locate(iter + 1u), iter + 1u, 0u);
            }
            wait_stage(ready + 8u * unsigned(s), (t / kStages) & 1u);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                const unsigned slab = (unsigned(s) * kStageBytes + unsigned(i ^ int(reversed)) * kPanelBytes) >> 4;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma((2ull << 62 | 32ull << 32) | (ax + slab + unsigned(j / 2) * 256u + unsigned(j % 2) * 2u),
                        high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1u)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M, N>(release, 0u);
            }
            if constexpr (HEAD && TPOW_HEAD_WGMMA) {
                if (t == 15u && wg == 2) {
                    cute::warpgroup_wait<1>();
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
                    const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                    const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                    #pragma unroll
                    for (int n = 0; n < 4; ++n) {
                        const unsigned off = unsigned(n) * 2048u + (tid & 127u) * 16u;
                        asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                     :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                    }
                    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
                    if (tid == 256u)
                        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                     :: "r"(base + kHeadBarOffset) : "memory");
                }
            } else {
                if (t == 15u) {
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        const unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3u) * 2u);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                    }
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || TPOW_HEAD_RED || t != 15u) release_stage<M, N>(release, unsigned(s));
            if constexpr (HEAD && TPOW_W5_PREFETCH) {
                if (t == 12u && tile.load_bias) {
                    const char* pf = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u + (tid & 63u) * 128u;
                    if (tid < 64u) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                }
            }
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg(c, row, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, int(iter & 1u), wg);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1u);
        } else {
            epilogue<true>(c, int(tile.row), col, tile_bias, y, first_bias, next, ukoff);
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
        }
    }
    if constexpr (HEAD) {
        if ((tid & 31u) == 0u) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// ── Weight packing, channel permutation & digest kernels ─────────────────────

#if !TPOW_HEAD_WGMMA
__global__ void __launch_bounds__(128)
pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint2* __restrict__ w5p) {
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;
    const int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    const int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + lane / 4) * 4096u;
    const uint32_t b0 = r[P4[k32 * 32 + 2 * t]] | (r[P4[k32 * 32 + 2 * t + 1]] << 8) |
                        (r[P4[k32 * 32 + 8 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 9 + 2 * t]]) << 24);
    const uint32_t b1 = r[P4[k32 * 32 + 16 + 2 * t]] | (r[P4[k32 * 32 + 17 + 2 * t]] << 8) |
                        (r[P4[k32 * 32 + 24 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 25 + 2 * t]]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}
#endif

__global__ void __launch_bounds__(256)
canonical_order_5(uint16_t* perm) {
    const unsigned i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < 5u * 4096u) perm[i] = uint16_t(i & 4095u);
}

// Permute W0 (4096 x 64) and b0 (4096, unswapped) from canonical raw_w0/raw_b0 via P0.
__global__ void __launch_bounds__(256)
repack_w0_kernel(const int8_t* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                 const uint16_t* __restrict__ P0,
                 int8_t* __restrict__ dst_w0, uint32_t* __restrict__ dst_b0) {
    const unsigned idx = blockIdx.x * blockDim.x + threadIdx.x; // 4096 * 4 uint4s = 16384 threads? 64 CTAs x 256
    const unsigned row = idx >> 2, v = idx & 3u;
    if (row >= 4096u) return;
    const unsigned src = P0[row];
    reinterpret_cast<uint4*>(dst_w0)[idx] = reinterpret_cast<const uint4*>(raw_w0)[size_t(src) * 4u + v];
    if (v == 0u) dst_b0[row] = raw_b0[src];
}

// Stage one canonical W row in shared memory, gather P_in = P_{l-1} (including P0 for W1),
// write SW32/SW128 weights, and pair-swap b1..b4 (dst_b[t ^ 1]) for 0/128 RF bank conflicts.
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
    const uint16_t* P_in  = perm_all  + size_t(layer) * 4096u;       // P0..P3
    const uint16_t* P_out = perm_all  + size_t(layer + 1) * 4096u;   // P1..P4
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) dst_b[t ^ 1] = raw_b[src_row]; // TPOW_RF_BANK_SWAP on b1..b4
    __syncthreads();

    const int panel = tid >> 3;
    const int vec = tid & 7;
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    const int base_k = (panel << 7) | (half64 << 6) | (lane4 << 1);

    uint32_t out_words[4];
    #pragma unroll
    for (int w = 0; w < 4; ++w) {
        const int u0 = w * 4;
        const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
        const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
        const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
        const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
        out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
    }
    *reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t, panel * 128 + vec * 16)) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;
    const int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    const int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    const int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    const int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    const int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
}

constexpr int kDigestThreads = TPOW_AUX_OVERLAP ? 512 : 64;
constexpr int kDigestUnits = TPOW_AUX_OVERLAP ? 128 : 64;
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
        const uint4 v = src[i];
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
constexpr uint32_t kModelPrgGrid = (kModelPrgBlocks + 255u) / 256u;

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
    unsigned strip_order = 0x3654210u;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in[kBuffers] = {};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t bundle_graph[kBuffers] = {};
    cudaGraphExec_t pair_graph[kBuffers] = {};
    cudaGraphExec_t one_graph[kBuffers] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;            // 4 x 16 MiB (W1..W4) + 256 KiB canonical raw_w0
    uint32_t* raw_b = nullptr;          // 4 x 16 KiB (b1..b4) + 16 KiB canonical raw_b0
    uint16_t* perm = nullptr;           // 5 x 4096 final P0..P4
    uint16_t* tour_walks = nullptr;     // 32 x 4096 multi-start scratch
    uint16_t* tour_ones = nullptr;      // 4096 row popcounts scratch
    uint32_t* tour_scores = nullptr;    // 32 walk scores + 4096 ripple offers
    tour4096::Link* arcs = nullptr;     // 4 x 256 x 64 Tillerhead DP scratch
    uint32_t* part[kBuffers] = {};      // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;               // packed W5 RS-WGMMA B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act_pool = nullptr;         // 5 x 792 MiB rotating activation pages (3,960 MiB)
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

#if !TPOW_EMBED_V4
int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    const uint64_t blocks = (n_bytes + 31) / 32;
    const unsigned grid = unsigned((blocks + 255) / 256);
    const PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}
#endif

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events, bool order_channels = true) {
    const uint32_t streams[12] = {
        tpow::stream_w(1), tpow::stream_w(2), tpow::stream_w(3), tpow::stream_w(4),
        tpow::stream_w(0), tpow::stream_w(5), tpow::stream_b(0),
        tpow::stream_b(1), tpow::stream_b(2), tpow::stream_b(3), tpow::stream_b(4),
        tpow::stream_b(5)
    };
    ModelPrgArgs args{};
    for (int s = 0; s < 12; ++s) {
        const PrgMidstate m = tpow::make_prg_midstate(sw, streams[s]);
        if (s == 0) {
            for (int i = 0; i < 10; ++i) args.w0_9[i] = m.w[i];
            args.w16 = m.w16;
        }
        args.sd[s].w10 = m.w[10];
        args.sd[s].w17 = m.w17;
        for (int i = 0; i < 8; ++i) args.sd[s].act[i] = m.act[i];
    }
    int8_t* raw_w0 = S.raw_w + size_t(4) * 4096u * 4096u;
    uint32_t* raw_b0 = S.raw_b + 4u * 4096u;
    args.raw_w = reinterpret_cast<uint8_t*>(S.raw_w);
    args.w0    = reinterpret_cast<uint8_t*>(raw_w0);
    args.w5    = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b0    = reinterpret_cast<uint8_t*>(raw_b0);
    args.raw_b = reinterpret_cast<uint8_t*>(S.raw_b);
    args.b5    = reinterpret_cast<uint8_t*>(S.layers[5].b);
    prg_fill_all_model_kernel<<<kModelPrgGrid, 256, 0, st>>>(args);
    CK(cudaGetLastError());
    if (record_events) CK(cudaEventRecord(S.w_ready[0], st));

    if (order_channels) {
        // 1-layer-at-a-time 32 MiB L2-resident exact uint16 Hamming table aliased in S.act_pool.
        auto* raw_d = reinterpret_cast<uint16_t*>(S.act_pool);
        uint32_t* offers = S.tour_scores + 32u;
        for (int l = 0; l < 5; ++l) {
            const int8_t* src_w = (l == 0) ? raw_w0 : (S.raw_w + size_t(l - 1) * 4096u * 4096u);
            uint16_t* dst_p = S.perm + size_t(l) * 4096u;
            tour4096::row_popcounts_layer<<<512, 256, 0, st>>>(src_w, S.tour_ones, l == 0 ? 4u : 256u);
            if (l == 0) tour4096::bmma_dist4096_u16<1><<<dim3(64, 64), 128, 0, st>>>(src_w, S.tour_ones, raw_d);
            else        tour4096::bmma_dist4096_u16<32><<<dim3(64, 64), 128, 0, st>>>(src_w, S.tour_ones, raw_d);
            tour4096::walk4096_4head<<<32, 512, 0, st>>>(raw_d, S.tour_walks, S.tour_scores);
            tour4096::elect4096<<<1, 256, 0, st>>>(S.tour_scores, S.tour_walks, dst_p);
            tour4096::prices<<<dim3(64, 4), 256, 0, st>>>(raw_d, dst_p, S.arcs);
            tour4096::orient<<<4, 64, 0, st>>>(S.arcs, dst_p);
            ripple::cuts<<<dim3(1007, 4), 256, 0, st>>>(raw_d, dst_p, offers);
            ripple::pack<<<4, 256, 0, st>>>(offers, dst_p);
        }
        CK(cudaGetLastError());
    } else {
        canonical_order_5<<<80, 256, 0, st>>>(S.perm);
        CK(cudaGetLastError());
    }

    repack_w0_kernel<<<64, 256, 0, st>>>(raw_w0, raw_b0, S.perm, S.layers[0].w, S.layers[0].b);
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 4u * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 4u * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}

#include "select_layout.cuh"

template<bool Full>
int launch_hidden_unfused(int j, const int8_t* x, int8_t* y, uint32_t* part, unsigned arg) {
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
#endif
    const bool head = (j == 3);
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
    auto mainK = S.use_cluster16
        ? (head ? hidden<Full, 4, 4, true, true>  : hidden<Full, 4, 4, false, true>)
        : (head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>);
    CK(cudaLaunchKernelEx(&cfg, mainK, x, S.layers[j + 1].w, S.layers[j + 1].b, y,
                          (const uint2*)S.w5p, part, arg));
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
    auto midK = S.use_cluster16
        ? (head ? hidden<Full, 2, 4, true, true>  : hidden<Full, 2, 4, false, true>)
        : (head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>);
    CK(cudaLaunchKernelEx(&mcfg, midK, x, S.layers[j + 1].w, S.layers[j + 1].b, y,
                          (const uint2*)S.w5p, part, arg));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
    auto sideK = S.use_cluster16
        ? (head ? hidden<Full, kSideM, kSideN, true, true>  : hidden<Full, kSideM, kSideN, false, true>)
        : (head ? hidden<Full, kSideM, kSideN, true, false> : hidden<Full, kSideM, kSideN, false, false>);
    sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
        x, S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, arg);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

// K=4 5-page rotating activation ring (fixed modulus R=5 works identically for n_pages in 1..4).
int layer_bundle_range(int buf, int g_begin, int g_end, unsigned valid, bool wait_weights) {
    int n_pages = 0;
    unsigned steps_arr[kBundle];
    for (int g = g_begin; g < g_end && unsigned(g) * kGridUnits < valid; ++g) {
        const unsigned left = valid - unsigned(g) * kGridUnits;
        steps_arr[n_pages++] = (left >= kGridUnits) ? kTilesPerBlock : grid_steps(left);
    }
    if (!n_pages) return 0;

    auto page = [&](int lg, int j) -> int8_t* {
        const int idx = (lg + 2 * kActPages - j) % kActPages;
        return S.act_pool + size_t(idx) * kPage;
    };

    if (wait_weights) CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
#if TPOW_EMBED_V4
    const unsigned last_st = steps_arr[n_pages - 1];
    const unsigned last_rows = (last_st == kTilesPerBlock)
        ? kRows : ((grid_units(last_st) * 16u + 127u) & ~127u);
    const int span_rows = (n_pages - 1) * int(kRows) + int(last_rows);
    if (S.embed_op[buf].run(S.stream, g_begin * int(kRows), span_rows) != 0) return -1;
#else
    for (int lg = 0; lg < n_pages; ++lg) {
        const unsigned off = unsigned(g_begin + lg) * kGridUnits;
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
            S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, page(lg, 0));
        CK(cudaGetLastError());
    }
#endif

    const unsigned full_arg = four_layout(S.strip_order, 8, 0);
    for (int j = 0; j < 4; ++j) {
        if (wait_weights) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }
        for (int lg = 0; lg < n_pages; ++lg) {
            const unsigned st = steps_arr[lg];
            uint32_t* part = S.part[buf] + size_t(unsigned(g_begin + lg) * kGridUnits) * 512u;
            const int8_t* x = page(lg, j);
            int8_t* y = page(lg, j + 1);
            if (st == kTilesPerBlock) {
                const unsigned arg = S.use_cluster16 ? full_arg : kTilesPerBlock;
                if (launch_hidden_unfused<true>(j, x, y, part, arg)) return -1;
            } else {
                const unsigned arg = S.use_cluster16 ? four_tail_arg(S.strip_order, st) : st;
                if (launch_hidden_unfused<false>(j, x, y, part, arg)) return -1;
            }
        }
    }
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& ge : S.bundle_graph) { if (ge) cudaGraphExecDestroy(ge); ge = nullptr; }
    for (auto& ge : S.pair_graph)   { if (ge) cudaGraphExecDestroy(ge); ge = nullptr; }
    for (auto& ge : S.one_graph)    { if (ge) cudaGraphExecDestroy(ge); ge = nullptr; }
    S.has_grid_graphs = false;
}

bool capture_range_graph(cudaGraphExec_t& ge, int buf, int n_pages) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = layer_bundle_range(buf, 0, n_pages, unsigned(n_pages) * kGridUnits, false) == 0;
    const cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (!capture_range_graph(S.bundle_graph[buf], buf, kBundle) ||
            !capture_range_graph(S.pair_graph[buf],   buf, 2) ||
            !capture_range_graph(S.one_graph[buf],    buf, 1)) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
    }
    S.has_grid_graphs = true;
}
#endif

// ── Host VNNI / AMX weight packing kernels ───────────────────────────────────

__device__ __forceinline__ void st_cs_u32(uint32_t* addr, uint32_t val) {
    asm volatile("st.global.cs.u32 [%0], %1;" :: "l"(addr), "r"(val) : "memory");
}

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
    // Read immutable canonical raw_w0/raw_b0 so S.host_stream never races with P0 repacking.
    const int8_t* raw_w0 = S.raw_w + size_t(4) * 4096u * 4096u;
    const uint32_t* raw_b0 = S.raw_b + 4u * 4096u;
    if (amx::wide_image()) {
        vnni_wide_l0_kernel<<<64, 256, 0, S.host_stream>>>(
            reinterpret_cast<const uint32_t*>(raw_w0), raw_b0,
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
            const int8_t* raw = (l == 0) ? raw_w0 : ((l == 5) ? S.layers[5].w : (S.raw_w + size_t(l - 1) * 4096u * 4096u));
            const uint32_t* bias = (l == 0) ? raw_b0 : ((l == 5) ? S.layers[5].b : (S.raw_b + size_t(l - 1) * 4096u));
            host_panels<<<(K * N) / 1024u, 256, 0, S.host_stream>>>(
                reinterpret_cast<const uint32_t*>(raw), bias, K, N,
                ((l > 0 && l < 5) ? kOffset * tpow::Q_MUL : 0u),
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
#if TPOW_EMBED_V4
    *S.h_embed_in[buf] = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], S.h_embed_in[buf], sizeof(tpow_embed_v4::EmbedInput),
                       cudaMemcpyHostToDevice, st));
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    const unsigned last = valid % kGridUnits;
    const unsigned padded = TPOW_EMBED_V4 ? (valid - last + (last ? grid_units(grid_steps(last)) : 0u))
                                           : ((valid + kGridUnits - 1u) / kGridUnits * kGridUnits);
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf, unsigned valid, bool wait_weights) {
#if TPOW_GRID_GRAPHS
    if (S.has_grid_graphs && valid == unsigned(kBatchUnits) && !wait_weights && S.bundle_graph[buf]) {
        CK(cudaGraphLaunch(S.bundle_graph[buf], S.stream));
        return 0;
    }
#endif
    return layer_bundle_range(buf, 0, kBundle, valid, wait_weights);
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
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096u * 4096u + 4096u * 64u));
    CK(cudaMalloc(&S.raw_b, (size_t(4) * 4096u + 4096u) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.perm, size_t(5) * 4096u * sizeof(uint16_t)));
    CK(cudaMalloc(&S.tour_walks, size_t(32) * 4096u * sizeof(uint16_t)));
    CK(cudaMalloc(&S.tour_ones, size_t(4096) * sizeof(uint16_t)));
    CK(cudaMalloc(&S.tour_scores, (32u + 4096u) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.arcs, size_t(4) * 256u * 64u * sizeof(tour4096::Link)));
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
    CK(cudaMalloc(&S.act_pool, size_t(kActPages) * kPage));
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

    // Configure dynamic shared memory for all unfused kernel instantiations.
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, false, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, false, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true,  true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true,  true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, false, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, false, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true,  true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, true,  true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true,  false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true,  false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, false, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, false, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true,  false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, true,  false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA 4x4 cluster support; cleanly fall back to portable 8-CTA (2,4) if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (kFourRows &&
        cudaFuncSetAttribute(hidden<true,  4, 4, false, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  4, 4, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  4, 4, true,  true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  4, 4, true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 4, 4, false, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 4, 4, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 4, 4, true,  true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 4, 4, true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, 4, 4, false, true>, &probe_cfg) == cudaSuccess &&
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
            if (S.embed_op[buf].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                     S.layers[0].b, S.act_pool, sm_count) != 0) return -1;
        }
    }
#endif

    uint8_t warm[32] = {0};
    const SeedWords sw = tpow::seed_words(warm);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);
    constexpr unsigned probe = TPOW_EMBED_V4 ? grid_units(4) : kGridUnits;
    static_assert(probe >= amx::threads * TPOW_AMX_CHUNK * TPOW_AMX_BATCH + amx::drain);
    if (make_model(sw, S.stream, false, true)) return -1;
    if (prepare_batch(sw, 0, probe, 0, S.stream)) return -1;
    if (layer_bundle_range(0, 0, 1, probe, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, 0, probe, 0, S.stream) || layer_bundle_range(0, 0, 1, probe, false)) return -1;
    }
    if (digest_batch(dmid, 0, probe, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));

#if TPOW_EMBED_V4
    if (choose_strips_unfused()) return -1;
#endif
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs) {
        if (prepare_batch(sw, 0, kGridUnits, 0, S.stream)) return -1;
        if (cudaGraphLaunch(S.one_graph[0], S.stream) != cudaSuccess ||
            cudaStreamSynchronize(S.stream) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
        }
    }
#endif

    if (amx::supported()) {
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
            cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess) {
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
    const SeedWords sw = tpow::seed_words(seed);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);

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
        const uint64_t left = gpu_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
#if TPOW_AUX_OVERLAP
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
#endif
    // Always run 5-layer 4096-wide tour so small conformance/host-test vectors exercise the exact ranked path.
    if (make_model(sw, S.stream, assist, true)) return -1;
    if (assist && prepare_host(true)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
                if (b > 0 && kBundle >= 2 && left <= kBatchUnits &&
                    left > kGridUnits + amx::completed() + 1536u) {
                    const uint64_t first = first_unit + b * kBatchUnits;
                    const int slot = int(b & 1), buf = slot % kBuffers;
                    const int n_pre = (kBundle >= 4 && left > 2u * kGridUnits + amx::completed() + 2048u) ? 2 : 1;
#if TPOW_AUX_OVERLAP
                    CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
                    if (prepare_batch(sw, first, unsigned(left), buf, S.stream)) return -1;
#endif
                    if (n_pre == 2) {
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs && S.pair_graph[buf]) {
                            CK(cudaGraphLaunch(S.pair_graph[buf], S.stream));
                        } else
#endif
                        {
                            if (layer_bundle_range(buf, 0, 2, 2u * kGridUnits, false)) return -1;
                        }
                    } else {
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs && S.one_graph[buf]) {
                            CK(cudaGraphLaunch(S.one_graph[buf], S.stream));
                        } else
#endif
                        {
                            if (layer_bundle_range(buf, 0, 1, kGridUnits, false)) return -1;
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
                    if (layer_bundle_range(buf, n_pre, kBundle, valid, false)) return -1;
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
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            if (host.running) amx::observe(n_units, (pb + 1) * kBatchUnits, kBatchUnits, kGridUnits);
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
