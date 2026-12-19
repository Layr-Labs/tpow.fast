// TPoW-v1 Hopper sm_90a Candidate v31 Solver (Architecture #6A):
// - Stage 1: 138-step balanced cooperative first_product(Embed -> L1) keeping 84.85% of X_0
//   inside a 12 MiB L2 ring (22.25 MiB/uGPU < 30 MiB L2) with by-value monotonic epoch gating.
// - Stage 2: 256-step epoch-gated ch98 middle_pair(L2 -> L3) adapted from @0x471's projected_pair
//   (4+248+4, HEAD=false on both producer and consumer, lp69a7 per-WG t=0 delayed publish,
//   cr62a2 t=10 tid==128 early return, 2.81 MiB live L2 ring, 26.91/22.91 MiB/uGPU < 30 MiB L2,
//   3 disjoint 792 MiB activation pages -> 1.817 GiB < 2.00 GiB GPC L2 uTLB, 0 clear_suffix).
// - Stage 3: Non-cooperative S.tail_graph (finish + ordinary<true> + Unfused Calibrated 2x8 L4+Head
//   across all 132 SMs, #pragma unroll 4 + CTA-uniform UR-hoisted locate on 2x8/2x4/1x2,
//   aligned bar.sync/arrive, head_epilogue_wg_opt 2x4 ScaleOut::Zero RS-WGMMA + 2-window
//   kOffset=0x00140000u refill with genuine ALU LOP3.LUT (~tid)&kOffset, RF_BANK_SWAP, evict_first UBLKRED).
// - Stage 4: Zero-S.aux synchronous 1.000-wave head_digest_kernel<<<132,256>>> with in-place .cs
//   S.part zeroing (eliminating 8.0 GiB/trial cudaMemsetAsync and S.aux cluster preemption).
// - <1.1 ms make_model: pre-tour S.stream VNNI wide pack + Copy-Engine D2H on S.host_stream,
//   2-IMAD walk4096_4head, 8-b SMEM-staged ripple::cuts (skipped on W0), reverse W4..W1 -> W0 -> W5 repack,
//   and lean ~13 ms 2-stream cooperative choose_strips() with 0 redundant post-capture warmup.
// Attribution: builds on @0x471 (PR #342 first_product, ch98 projected_pair, lp69a7, cr62a2, select_layout),
// @newjordan (PR #345 Wharf, PR #358 Ripple, PR #362 Longshore, PR #366 Ballastbank, Capstan32 fine cut),
// @0xChqrles (PR #373 SASS diet, PR #381 ScaleOut::Zero, wide VNNI), @Meganpark980320 (7bc77a09), @dadon.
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
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
constexpr int kBundle = 1;
constexpr unsigned kGridUnits = kRows / 16u;
constexpr size_t kPage = size_t(kRows) * 4096ull;
constexpr int kBatchUnits = int(kGridUnits);
constexpr int kBuffers = 2; // Ping-pong host digest & EmbedInput slots only
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);
static_assert(kPage < (1ull << 32) && kPage >= 32ull * 1024ull * 1024ull);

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
// tid < 384 (bits 0..8) is disjoint from kOffset (bits 18, 20), so (~tid) & kOffset == kOffset identically,
// forcing genuine ALU-pipe LOP3.LUT (0x0c) with Ra = R0 (tid), Sb = 0x140000 (imm), Rc = RZ (0 extra GPR/UR).
constexpr uint32_t kOffset = 0x00140000u;
static_assert((1u << 26) + kOffset < (1u << 31));
static_assert((383u & kOffset) == 0u);

__device__ __forceinline__ void reset_koff_pair(uint32_t& even_dst, uint32_t& odd_dst, uint32_t tid) {
    asm volatile("mov.b32 %0, %1;" : "=r"(even_dst) : "n"(kOffset));
    asm volatile("lop3.b32 %0, %1, %2, 0, 0x0c;" : "=r"(odd_dst) : "r"(tid), "n"(kOffset));
}

template<bool Preload = false, int NPre = 4, bool Refill = true>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint2* prefetched = nullptr,
                                         uint32_t* next = nullptr) {
    const unsigned tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + int(tid >> 5) * 16 + int((tid & 31u) >> 2);
    const int lane = int(tid & 3u);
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
            const uint2 b = (Preload && NPre > 0 && g == 0 && j < NPre)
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
                if constexpr (Preload && Refill) {
                    reset_koff_pair(next[a], next[a + 1], tid);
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
    if (threadIdx.x >= 128) {
        if (slot == 0u) asm volatile("bar.arrive 6, 96;" ::: "memory");
        else            asm volatile("bar.arrive 7, 96;" ::: "memory");
        return;
    }
    if (slot == 0u) asm volatile("bar.sync 6, 96;" ::: "memory");
    else            asm volatile("bar.sync 7, 96;" ::: "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        const unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8u : map_peer(empty + slot * 8u, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;
constexpr int kSmem = kHeadBarOffset + 16; // Single hbar (231,472 B <= 232,448 B sm_90a limit)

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
                                              unsigned stage, uint32_t* next) {
    const unsigned tid = threadIdx.x;
    const int lane = int(tid & 31u), t = lane & 3, warp = int(tid >> 5);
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
    #pragma unroll
    for (int i = 0; i < 128; i += 2) reset_koff_pair(next[i], next[i + 1], tid);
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

// 2x4 RS-WGMMA with t=15 first_bias[0..3] preload, ScaleOut::Zero on kc == 0, WG2 self-wait skip,
// RF_BANK_SWAP (b.y, b.x), 2-window next[128] LOP3.LUT refill, and L2::evict_first Cool UBLKRED.
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, int row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg,
                                                     const uint2* prefetched, uint32_t* next) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u, t = lane & 3u, warp = tid >> 5;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;

    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const uint2 b = (kc == 0)
                ? prefetched[jj]
                : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        a0[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a0[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a0[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a0[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) asm volatile("" : "=r"(x));
    if (wg != 2) wait_stage(hbar, parity);

    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        const auto scale = (kc == 0) ? cute::SM90::GMMA::ScaleOut::Zero
                                     : cute::SM90::GMMA::ScaleOut::One;
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a0[kc][0], a0[kc][1], a0[kc][2], a0[kc][3], descriptor(bsm + kc * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15], scale);
    }
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const uint2 b = *reinterpret_cast<const uint2*>(bias + (kc + 4) * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[(kc + 4) * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[(kc + 4) * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        a1[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a1[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a1[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a1[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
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
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);

    #pragma unroll
    for (int i = 64; i < 128; i += 2) reset_koff_pair(next[i], next[i + 1], tid);

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    const unsigned slab = stage + warp * 2048u;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32u + lane) * 16u),
                        "r"(h[4 * n]), "r"(h[4 * n + 1]), "r"(h[4 * n + 2]), "r"(h[4 * n + 3])
                     : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127u) == 0u) {
        uint32_t* dst = part + size_t((unsigned(row) + warp * 16u) >> 4) * 512u;
        uint64_t part_hint;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_hint));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(part_hint) : "memory");
    }

    #pragma unroll
    for (int i = 0; i < 64; i += 2) reset_koff_pair(next[i], next[i + 1], tid);

    if ((tid & 127u) == 0u) {
        asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
    }
    __syncwarp();
}

#include "first_product.cuh"
#include "middle_pair.cuh"

// Unified hidden mainloop supporting:
// - Stage 1 (Feed == true): first_product (4x4, 2x8, 2x4, 1x2)
// - Stage 2 (Pass != None, HEAD == false): ch98 middle_pair (together 4x4 + 3x5+1, extra, short_run, finish, ends)
// - Stage 3 & fallback/partial (Pass == None, !Feed): calibrated 2x8 + 2x4 + 1x2 (with head_epilogue_wg_opt on HEAD)
template<bool Full, int M, int N, bool HEAD, bool Feed = false,
         middle_pair::Pass Pass = middle_pair::Pass::None>
__device__ __forceinline__ void hidden_body(const int8_t* __restrict__ x,
                                            const int8_t* __restrict__ w,
                                            const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
                                            const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                            unsigned length, uint32_t* gates = nullptr, uint32_t ep1 = 1u) {
    static_assert(!Feed || (Full && !HEAD));
    constexpr bool paired = Pass != middle_pair::Pass::None;
    constexpr bool main_pair = Pass == middle_pair::Pass::Main;
    constexpr bool reader = main_pair && M == 2;
    constexpr bool end = Pass == middle_pair::Pass::End;
    constexpr bool small = Pass == middle_pair::Pass::Small;
    constexpr bool concurrent = Pass == middle_pair::Pass::Side;
    constexpr bool retry = Pass == middle_pair::Pass::Retry;
    static_assert(!paired || (Full && !Feed && !HEAD));
    static_assert((M == 4 && N == 4) || (M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && N == 2));

    const unsigned steps = end ? (length >> 25) : (Full ? kTilesPerBlock : (length >> 21));
    const unsigned layout_code = end ? (length & 0x01ffffffu) : (Full ? length : (length & 0x1fffffu));
    const auto plan = middle_pair::plan(blockIdx.x, layout_code);
    unsigned iterations = steps;
    if constexpr (main_pair) iterations = plan.steps();
    if constexpr (concurrent) iterations = middle_pair::consumer_steps;
    if constexpr (small) iterations = 124u;
    if constexpr (retry) iterations = length;
    if constexpr (Feed) iterations = (N == 8 || M == 4) ? 138u : (N == 4 ? 136u : 128u);
    if constexpr ((!Full || end) && trim_tail && M == 1 && N == 2) {
        if (blockIdx.x >= kSideBlocks - 4u) iterations = steps & ~3u;
        if (!iterations) return;
    }

    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8u * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    const unsigned mp_peers = plan.peers();
    const int consumers = reader ? __popc(mp_peers) : (M + N - 1);
    if (tid == 0u) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(consumers));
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

    // Pre-hoist CTA-invariant multicast descriptors & middle_pair parts into UR outside for(iter).
    const middle_pair::Part mp_a = middle_pair::x_part(plan);
    const middle_pair::Part mp_b = middle_pair::w_part(plan);
    const uint16_t mp_xmask = uint16_t(plan.x_mask());
    const uint16_t mp_wmask = uint16_t(plan.w_mask());

    const unsigned bid_const = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    const unsigned r_cta = blockIdx.x % M, c_cta = (blockIdx.x / M) % N;
    constexpr unsigned kRowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
    constexpr unsigned kPerPanel = (N >= 2) ? (N / 2u) : 1u;
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;
    const uint16_t x_mcast_c = uint16_t(kRowMask << r_cta);
    const unsigned x_half_c = c_cta / kPerPanel;
    const unsigned x_off_c = (c_cta % kPerPanel) * kXSliceBytes;
    const unsigned x_dst_off_c = x_half_c * kPanelBytes + x_off_c;
    const unsigned x_src_off_c = x_half_c * kActStride + x_off_c;

    const uint16_t w_mcast_c = uint16_t(((1u << M) - 1u) << (M * c_cta));
    const unsigned w_dst_off_c = (M == 4) ? ((r_cta / 2u) * kPanelBytes + kXBytes + (r_cta & 1u) * 16384u)
                                          : (r_cta * kPanelBytes + kXBytes);
    const unsigned w_panel_c = (M == 4) ? (r_cta / 2u) : r_cta;
    const unsigned w_off_c   = (M == 4) ? ((r_cta & 1u) * 16384u) : 0u;

    const unsigned req_band   = 2u * ep1;
    const unsigned req_pub    = 48u * ep1;
    const unsigned req_return = 16u * ep1;

    auto locate = [&](unsigned i, auto source) {
        if constexpr (main_pair) {
            return plan.template locate<decltype(source)::value>(i);
        } else if constexpr (retry) {
            return middle_pair::retry(blockIdx.x, i, length);
        } else if constexpr (small) {
            return middle_pair::small(blockIdx.x, i);
        } else if constexpr (concurrent) {
            return middle_pair::side(blockIdx.x, i);
        } else if constexpr (end) {
            if constexpr (M == 1) {
                auto tile = tile_at<1, 2>(blockIdx.x, i, steps);
                if (blockIdx.x < 8u) tile.phase = (length >> 20) & 30u;
                return tile;
            } else {
                constexpr unsigned mid = (M == 2) ? kMainBlocks : 0u;
                return four_tile<M, N>(blockIdx.x + mid, i, layout_code, steps);
            }
        } else if constexpr (Feed) {
            return first_layer::tile<M, N>(i, layout_code);
        } else {
            return mapped_tile<M, N>(bid_const, i, layout_code, steps);
        }
    };

    bool missed = false;
    auto issue_tile_tx = [&](const Tile& tile, unsigned it, unsigned t) {
        if constexpr (concurrent) {
            if (tid != 0u) return;
        } else {
            if (!elected) return;
        }
        if constexpr (concurrent) {
            if (t == 0u && blockIdx.x < 16u) {
                if (!missed && it >= middle_pair::side_lead) {
                    auto* word = gates + middle_pair::fourth + it - middle_pair::side_lead;
                    if (!middle_pair::available(word, req_pub)) {
                        missed = true;
                        atomicMax(gates + middle_pair::retry_count, middle_pair::consumer_steps - it);
                    }
                }
            }
        }
        if constexpr (main_pair) {
            if (plan.shared_row(it)) {
                if constexpr (reader) {
                    if (t == 0u) first_layer::wait(gates + plan.key(it), req_pub);
                } else if (t == 14u && it != 0u) {
                    first_layer::wait(gates + middle_pair::returns + plan.key(it - 1u), req_return);
                }
            }
        }
        if constexpr (Feed && M > 1) {
            if (t == 0u && (M == 4 || N == 8 || !(it & 3u))) {
                first_layer::wait(gates + tile.row / 2u, req_band);
            }
        }
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256u;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8u * s;
        if (it != 0u || t >= kStages) wait_empty(empty + 8u * s, 1 ^ ((t / kStages) & 1));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                            "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if constexpr (reader) {
            middle_pair::fetch(plan, mp_a, mp_b, mp_xmask, mp_wmask, it, t, tile, tx, dst, bar, x, w);
            return;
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
            unsigned source = (concurrent && missed) ? 0u : tile.row;
            if constexpr (Feed && M > 1)
                source = 2u * first_layer::slot(tile.row / 2u) + (tile.row & 1u);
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
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
            }
        }
        if (tx.w) {
            uint64_t policy_el;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy_el));
            if constexpr (M == 4) {
                const int8_t* src = w + ((tx.panel + w_panel_c) * 4096u + col) * 128u + w_off_c;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 16384, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar), "h"(w_mcast_c), "l"(policy_el) : "memory");
            } else if constexpr (M == 2) {
                const int8_t* src = w + ((tx.panel + r_cta) * 4096u + col) * 128u;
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

    if (tid < 32u) {
        const Tile t0 = locate(0u, std::true_type{});
        issue_tile_tx(t0, 0u, 0u);
    }

    uint32_t next[128];
    #pragma unroll
    for (int i = 0; i < 128; i += 2) reset_koff_pair(next[i], next[i + 1], tid);

    const int wg = __shfl_sync(0xffffffffu, int(tid / 128u), 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + unsigned(wg) * (64u * 8u);
    const uint32_t bw = low + 192u * 8u;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

    #pragma unroll 1
    for (unsigned iter = 0; iter < iterations; ++iter) {
        // CTA-uniform scope: locate promotes to UR with 0 live GPRs across WGMMA.
        const Tile dst_tile = locate(iter, std::false_type{});
        const Tile src_tile = main_pair ? locate(iter, std::true_type{}) : dst_tile;
        const Tile next_src_tile = locate(iter + 1u, std::true_type{});
        const int row = int(dst_tile.row) * 192, col = int(dst_tile.col) * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached + dst_tile.bank * 256u;
        uint2 first_bias[4];

        #pragma unroll ((paired || (Feed && M > 1)) ? 2 : 4)
        for (unsigned t = 0; t < 16u; ++t) {
            const int s = int(t % kStages);
            if (tid < 32u) {
                if (t < 15u) {
                    issue_tile_tx(src_tile, iter, t + 1u);
                } else if (iter + 1u < iterations) {
                    issue_tile_tx(next_src_tile, iter + 1u, 0u);
                }
            }
            wait_stage(ready + 8u * unsigned(s), (t / kStages) & 1u);
            if constexpr (Feed && M > 1) {
                if (t == 15u && tid == 0u) {
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + first_layer::credits + dst_tile.row / 2u);
                }
            }
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("bar.sync 4, 256;" ::: "memory");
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
            // lp69a7: producer delays previous-row publication into t == 0 of iter + 1 while WGMMA is in flight.
            if constexpr (main_pair && !reader) {
                if (t == 0u && iter != 0u && plan.publish(iter - 1u)) {
                    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    if ((tid & 127u) == 0u) first_layer::post(gates + plan.publication(iter - 1u));
                }
            }
            // cr62a2: consumer returns ring slot at t == 10 (tid == 128) after waiting for t == 11 arrival.
            if constexpr (reader) {
                constexpr unsigned last = 15u - middle_pair::tail;
                static_assert(last > 0u && last % kStages == 1u);
                if (t == last - 1u && tid == 128u && plan.shared_row(iter)) {
                    wait_stage(ready + 8u * (last % kStages), (last / kStages) & 1u);
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + middle_pair::returns + plan.key(iter));
                }
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("bar.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1u)) continue;
                cute::warpgroup_wait<2>();
                if constexpr (reader) middle_pair::release(release, 0u, mp_peers);
                else release_stage<M, N>(release, 0u);
            }
#if TPOW_HEAD_WGMMA
            if constexpr (HEAD) {
                if (t == 15u && wg == 2) {
                    cute::warpgroup_wait<1>();
                    asm volatile("bar.sync 3, 128;" ::: "memory");
                    const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(dst_tile.col) * 8192u;
                    const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                    #pragma unroll
                    for (int n = 0; n < 4; ++n) {
                        const unsigned off = unsigned(n) * 2048u + (tid & 127u) * 16u;
                        asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                     :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                    }
                    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                    asm volatile("bar.sync 3, 128;" ::: "memory");
                    if (tid == 256u)
                        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                     :: "r"(base + kHeadBarOffset) : "memory");
                }
            }
#endif
            if constexpr (!main_pair) {
                if (t == 15u) {
                    #pragma unroll
                    for (int j = 0; j < ((Feed && M > 1) ? 2 : 4); ++j) {
                        const unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3u) * 2u);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                    }
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || TPOW_HEAD_RED || t != 15u) {
                if constexpr (reader) middle_pair::release(release, unsigned(s), mp_peers);
                else release_stage<M, N>(release, unsigned(s));
            }
#if TPOW_W5_PREFETCH
            if constexpr (HEAD) {
                if (t == 12u && dst_tile.load_bias) {
                    const char* pf = reinterpret_cast<const char*>(w5p) + size_t(dst_tile.col) * 8192u + (tid & 63u) * 128u;
                    if (tid < 64u) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                }
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg_opt(c, row, tile_bias, part, base + kStageBytes,
                                 base + kHeadBarOffset, int(iter & 1u), wg, first_bias, next);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes, next);
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1u);
        } else {
            if constexpr (main_pair) {
                epilogue<true, 0, false>(c, int(dst_tile.row), col, tile_bias, y);
                #pragma unroll
                for (int j = 0; j < 128; j += 2) reset_koff_pair(next[j], next[j + 1], tid);
                if (!reader && iter + 1u == iterations && plan.publish(iter)) {
                    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    if ((tid & 127u) == 0u) first_layer::post(gates + plan.publication(iter));
                }
            } else {
                epilogue<true, (Feed && M > 1) ? 2 : 4, true>(c, int(dst_tile.row), col, tile_bias, y, first_bias, next);
            }
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
        }
    }
    if constexpr (HEAD) {
        if ((tid & 31u) == 0u) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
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
           int8_t* y, uint32_t* gates, uint32_t ep1, unsigned layout) {
    const unsigned group = (layout >> (3u * (blockIdx.x / 16u))) & 7u;
    if (group < 4u) {
        hidden_body<true, 4, 4, false, true>(x, w, bias, y, nullptr, nullptr, layout, gates, ep1);
    } else if (group < 6u) {
        hidden_body<true, 2, 8, false, true>(x, w, bias, y, nullptr, nullptr, layout, gates, ep1);
    } else if ((blockIdx.x & 15u) < 8u) {
        hidden_body<true, 2, 4, false, true>(x, w, bias, y, nullptr, nullptr, layout, gates, ep1);
    } else {
        asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        first_layer::feed(gates, ep1, input, &tmap, b0, x, int(row_base));
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}

__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
feed_side(const int8_t* x, const int8_t* w, const uint32_t* bias, int8_t* y) {
    hidden_body<true, 1, 2, false, true>(x, w, bias, y, nullptr, nullptr, 0u);
}
#endif

// ── Channel ordering & weight repacking kernels ──────────────────────────────

__global__ void __launch_bounds__(128)
pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint2* __restrict__ w5p) {
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;
    const int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    const int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + (lane >> 2)) * 4096u;
    const uint32_t b0 = r[P4[k32 * 32 + 2 * t]] | (r[P4[k32 * 32 + 2 * t + 1]] << 8) |
                        (r[P4[k32 * 32 + 8 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 9 + 2 * t]]) << 24);
    const uint32_t b1 = r[P4[k32 * 32 + 16 + 2 * t]] | (r[P4[k32 * 32 + 17 + 2 * t]] << 8) |
                        (r[P4[k32 * 32 + 24 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 25 + 2 * t]]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}

__global__ void __launch_bounds__(256)
canonical_order_5(uint16_t* __restrict__ perm_all) {
    const unsigned idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < 5u * 4096u) perm_all[idx] = uint16_t(idx & 4095u);
}

__global__ void __launch_bounds__(256)
repack_w0_kernel(const int8_t* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                 const uint16_t* __restrict__ P0,
                 int8_t* __restrict__ dst_w0, uint32_t* __restrict__ dst_b0) {
    const unsigned idx = blockIdx.x * blockDim.x + threadIdx.x;
    const unsigned row = idx >> 2, v = idx & 3u;
    if (row >= 4096u) return;
    const unsigned src = P0[row];
    reinterpret_cast<uint4*>(dst_w0)[idx] = reinterpret_cast<const uint4*>(raw_w0)[size_t(src) * 4u + v];
    if (v == 0u) dst_b0[row] = raw_b0[src];
}

// Reverse repack (W4 -> W3 -> W2 -> W1) so W1 stays warm in L2 entering Batch 0.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = 3 - int(blockIdx.y);
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_in  = perm_all  + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer + 1) * 4096u;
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

// ── Synchronous 1.000-wave head_digest_kernel with in-place .cs S.part zeroing ─

constexpr uint32_t kDigestGrid = 132u;
constexpr uint32_t kDigestThreads = 256u;
constexpr uint32_t kDigestTileUnits = 32u;
constexpr int kDigestSmem = int(kDigestTileUnits * 132u * sizeof(uint32_t)); // 16,896 B

inline unsigned padded_units(unsigned valid) {
    if (valid >= kGridUnits) return kGridUnits;
    return valid ? grid_units(grid_steps(valid)) : 0u;
}

__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit,
                   uint32_t valid_units, uint32_t zero_units,
                   uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out, uint32_t* __restrict__ retry_word) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    __shared__ uint32_t sb[32];
    const uint32_t tid = threadIdx.x;
    if (tid < 32u) sb[tid] = b5[tid];
    if (retry_word && blockIdx.x == 0u && tid == 0u) *retry_word = 0u;
    __syncthreads();

    const uint32_t stride = gridDim.x * kDigestTileUnits;
    for (uint32_t u0 = blockIdx.x * kDigestTileUnits; u0 < zero_units; u0 += stride) {
        const uint32_t zcnt = (zero_units - u0 < kDigestTileUnits) ? (zero_units - u0) : kDigestTileUnits;
        const uint32_t vcnt = (u0 < valid_units)
            ? ((valid_units - u0 < kDigestTileUnits) ? (valid_units - u0) : kDigestTileUnits)
            : 0u;
        uint4* p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
        #pragma unroll 4
        for (uint32_t i = tid; i < zcnt * 128u; i += kDigestThreads) {
            uint4 v;
            asm volatile("ld.global.cs.v4.u32 {%0, %1, %2, %3}, [%4];\n\t"
                         "st.global.cs.v4.u32 [%4], {%5, %5, %5, %5};"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p4 + i), "r"(0u) : "memory");
            const uint32_t u = i >> 7;
            if (u < vcnt) {
                const uint32_t f = i & 127u, ln = f & 31u;
                const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
                const uint32_t bx = sb[colx], by = sb[colx + 1u];
                uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
                y[(g * 32u + colx) >> 1]        = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
                y[((g + 8u) * 32u + colx) >> 1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
            }
        }
        if (vcnt) {
            __syncthreads();
            if (tid < vcnt) {
                alignas(16) uint8_t dig[16];
                tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
                reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
            }
            if (u0 + stride < zero_units) __syncthreads();
        }
    }
}

// ── Fused single-launch PRG model generation ─────────────────────────────────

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
    } else {
        #pragma unroll
        for (auto& v : w) {
            if (c2 >= 8242u && c2 < 8250u) v -= kOffset;
            v *= tpow::Q_MUL;
        }
        if (c2 < 8242u)      dst = args.b0    + size_t(b2 - 2109440u) * 32u;
        else if (c2 < 8250u) dst = args.raw_b + size_t(b2 - 2109952u) * 32u;
        else                 dst = args.b5    + size_t(b2 - 2112000u) * 32u;
    }
    reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

__global__ void prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                                uint64_t n_bytes, uint8_t* out) {
    const uint64_t idx = uint64_t(blockIdx.x) * blockDim.x + threadIdx.x;
    const uint64_t off = idx * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, first_block + idx, w);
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

// ── Solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    bool use_host = false;
    bool host_registered = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr, host_packed = nullptr;
    cudaStream_t host_stream = nullptr;

    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
#endif
    // Distinct per-stage events to avoid CUDA Graph launchCompletionEvent aliasing.
    cudaEvent_t fp_in = nullptr, fp_launched = nullptr, fp_side_done = nullptr;
    cudaEvent_t mp_ord0_in = nullptr, mp_ord0_l0 = nullptr, mp_ord0_l1 = nullptr, mp_ord0_mid = nullptr, mp_ord0_side = nullptr;
    cudaEvent_t mp_tog_launched = nullptr, mp_mid_done = nullptr, mp_side_done = nullptr;
    cudaEvent_t mp_ord1_in = nullptr, mp_ord1_l0 = nullptr, mp_ord1_l1 = nullptr, mp_ord1_mid = nullptr, mp_ord1_side = nullptr;
    cudaEvent_t unf_in = nullptr, unf_l0 = nullptr, unf_l1 = nullptr, unf_mid = nullptr, unf_side = nullptr;

    bool use_cluster16 = false;
    bool use_feed = false;
    bool use_middle_pair = false;
    bool use_coop_pipeline = false;
    unsigned strip_order = 0x3654210u;

#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in[kBuffers] = {};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t ord0_graph = nullptr;
    cudaGraphExec_t tail_graph = nullptr;

    LayerDev layers[6];
    int8_t* raw_w = nullptr;            // 4 x 16 MiB (W1..W4) + 256 KiB canonical raw_w0
    uint32_t* raw_b = nullptr;          // 4 x 16 KiB (b1..b4) + 16 KiB canonical raw_b0
    uint16_t* perm = nullptr;           // 5 x 4096 final P0..P4
    uint16_t* tour_walks = nullptr;     // 32 x 4096 multi-start scratch
    uint16_t* tour_ones = nullptr;      // 4096 row popcounts scratch
    uint32_t* tour_scores = nullptr;    // 32 walk scores + 4096 ripple offers
    tour4096::Link* arcs = nullptr;     // 4 x 256 x 64 Tillerhead DP scratch
    uint32_t* part = nullptr;           // Single 24.75 MiB [kGridUnits][512] L5 int32 partials
    uint2* w5p = nullptr;               // packed W5 RS-WGMMA B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act[3] = {};                // 3 disjoint 792 MiB activation pages (2.32 GiB; active <= 1.817 GiB)
    uint32_t* coop_gates = nullptr;     // 3,072 words (12 KiB): [0..1023] first_ready, [1024..3071] mid_ready
    uint32_t* first_ready = nullptr;
    uint32_t* mid_ready = nullptr;
    uint32_t coop_epoch = 0;
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

// ── Host model pack (S.stream compute + S.host_stream pure Copy-Engine DMA) ──

int pack_host_on_stream(cudaStream_t compute_st, bool copy_async_on_host_stream) {
    const int8_t* raw_w0 = S.raw_w + size_t(4) * 4096u * 4096u;
    const uint32_t* raw_b0 = S.raw_b + 4u * 4096u;
    if (amx::wide_image()) {
        vnni_wide_l0_kernel<<<64, 256, 0, compute_st>>>(
            reinterpret_cast<const uint32_t*>(raw_w0), raw_b0,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(0)), S.device_model->b);
        CK(cudaGetLastError());
        vnni_wide_hidden_4_kernel<<<dim3(64, 64, 4), 256, 0, compute_st>>>(
            reinterpret_cast<const uint32_t*>(S.raw_w), S.raw_b,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(1)), S.device_model->b + amx::width);
        CK(cudaGetLastError());
        vnni_wide_l5_kernel<<<64, 256, 0, compute_st>>>(
            reinterpret_cast<const uint32_t*>(S.layers[5].w), S.layers[5].b,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(5)), S.device_model->b + 5 * amx::width);
        CK(cudaGetLastError());
    } else {
        for (int l = 0; l < 6; ++l) {
            const unsigned K = amx::in_width(l), N = amx::out_width(l);
            const int8_t* raw = (l == 0) ? raw_w0 : ((l == 5) ? S.layers[5].w : (S.raw_w + size_t(l - 1) * 4096u * 4096u));
            const uint32_t* bias = (l == 0) ? raw_b0 : ((l == 5) ? S.layers[5].b : (S.raw_b + size_t(l - 1) * 4096u));
            host_panels<<<(K * N) / 1024u, 256, 0, compute_st>>>(
                reinterpret_cast<const uint32_t*>(raw), bias, K, N,
                ((l > 0 && l < 5) ? kOffset * tpow::Q_MUL : 0u),
                reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)), S.device_model->b + l * amx::width);
            CK(cudaGetLastError());
        }
    }
    if (copy_async_on_host_stream) {
        CK(cudaEventRecord(S.host_packed, compute_st));
        CK(cudaStreamWaitEvent(S.host_stream, S.host_packed, 0));
        CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                           cudaMemcpyDeviceToHost, S.host_stream));
        CK(cudaEventRecord(S.host_ready, S.host_stream));
    } else {
        CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                           cudaMemcpyDeviceToHost, compute_st));
    }
    return 0;
}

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

int make_model(const SeedWords& sw, cudaStream_t st, bool pack_host, bool order_channels = true) {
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

    if (S.coop_gates) {
        CK(cudaMemsetAsync(S.coop_gates, 0, 3072u * sizeof(uint32_t), st));
        S.coop_epoch = 0u;
    }

    // Run VNNI wide packing on S.stream (~0.13 ms) before tour4096; D2H DMA runs purely on S.host_stream.
    if (pack_host) {
        if (pack_host_on_stream(st, true)) return -1;
    }

    if (order_channels) {
        auto* raw_d = reinterpret_cast<uint16_t*>(S.act[0]);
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
            if (l > 0) {
                ripple::cuts<<<dim3(126, 4), 256, ripple::kCutsSmem, st>>>(raw_d, dst_p, offers);
                ripple::pack<<<4, 256, 0, st>>>(offers, dst_p);
            }
        }
        CK(cudaGetLastError());
    } else {
        canonical_order_5<<<80, 256, 0, st>>>(S.perm);
        CK(cudaGetLastError());
    }

    // Reverse W4..W1 first, then W0 (256 KiB) + W5 (128 KiB) so W1 and W0 stay warm in L2 for Batch 0.
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    repack_w0_kernel<<<64, 256, 0, st>>>(raw_w0, raw_b0, S.perm, S.layers[0].w, S.layers[0].b);
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 4u * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 4u * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}

#include "select_layout.cuh"

// ── Stage 1: first_product (Embed -> L1, direct cooperative launch) ──────────

#if TPOW_EMBED_V4
int first_product(int slot, uint32_t ep1) {
    constexpr int main_rows = first_layer::main_tiles * 192;
    constexpr int side_rows = kRows - main_rows;
    constexpr size_t offset = first_layer::slots * 384ull * 4096ull;
    static_assert(offset + size_t(side_rows) * 4096ull <= kPage);
    auto op = S.embed_op[slot];
    op.y_panel = S.act[0] + offset;
    op.n_pairs = 10;

    CK(cudaEventRecord(S.fp_in, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.fp_in, 0));

    cudaLaunchAttribute a[2]{};
    a[0].id = cudaLaunchAttributeCooperative;
    a[0].val.cooperative = 1;
    a[1].id = cudaLaunchAttributeLaunchCompletionEvent;
    a[1].val.launchCompletionEvent.event = S.fp_launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = 112;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = a;
    cfg.numAttrs = 2;
    CK(cudaLaunchKernelEx(&cfg, feed_first, op.input, op.tmap_w0, S.layers[0].b, 0u,
                          S.act[0], S.layers[1].w, S.layers[1].b, S.act[1],
                          S.first_ready, ep1, four_layout(S.strip_order, 8, 0)));

    CK(cudaStreamWaitEvent(S.side, S.fp_launched, 0));
    if (op.run(S.side, main_rows, side_rows)) return -1;
    feed_side<<<20, 384, kSmem, S.side>>>(op.y_panel, S.layers[1].w, S.layers[1].b, S.act[1]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.fp_side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.fp_side_done, 0));
    return 0;
}
#endif

// ── Stage 2: ch98 middle_pair (L2 -> L3, HEAD = false, disjoint S.act[0..2]) ─

#if TPOW_SIDE_TOPO == 2
namespace mp_launch {
using namespace middle_pair;

template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
ends(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, unsigned length) {
    hidden_body<true, M, N, false, false, Pass::End>(x, w, b, y, nullptr, nullptr, length);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
extra(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, uint32_t* gates, uint32_t ep1) {
    hidden_body<true, 1, 2, false, false, Pass::Side>(x, w, b, y, nullptr, nullptr, 0u, gates, ep1);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
short_run(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y) {
    hidden_body<true, 1, 2, false, false, Pass::Small>(x, w, b, y, nullptr, nullptr, 0u);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
finish(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, uint32_t* gates) {
    const unsigned count = gates[retry_count];
    if (!count) return;
    hidden_body<true, 1, 2, false, false, Pass::Retry>(x, w, b, y, nullptr, nullptr, count, gates);
}

__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
together(const int8_t* h1, int8_t* tmp, int8_t* h3,
         const int8_t* w2, const uint32_t* b2,
         const int8_t* w3, const uint32_t* b3,
         uint32_t* gates, uint32_t ep1, unsigned layout) {
    if (plan(blockIdx.x, layout).consumer()) {
        hidden_body<true, 2, 8, false, false, Pass::Main>(tmp, w3, b3, h3, nullptr, nullptr, layout, gates, ep1);
    } else {
        hidden_body<true, 4, 4, false, false, Pass::Main>(h1, w2, b2, tmp, nullptr, nullptr, layout, gates, ep1);
    }
}

bool supported() {
    int cooperative = 0;
    if (cudaDeviceGetAttribute(&cooperative, cudaDevAttrCooperativeLaunch, 0) != cudaSuccess || !cooperative)
        return false;
    if (cudaFuncSetAttribute(together, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(together, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<1, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(short_run, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(extra, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(finish, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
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
int ordinary(const int8_t* x, const LayerDev& layer, int8_t* y, unsigned layout) {
    constexpr unsigned steps = Last ? last_steps : first_steps;
    const unsigned arg = (steps << 25) | (layout & 0x01ffffffu);
    cudaEvent_t ev_in   = Last ? S.mp_ord1_in   : S.mp_ord0_in;
    cudaEvent_t ev_l0   = Last ? S.mp_ord1_l0   : S.mp_ord0_l0;
    cudaEvent_t ev_l1   = Last ? S.mp_ord1_l1   : S.mp_ord0_l1;
    cudaEvent_t ev_mid  = Last ? S.mp_ord1_mid  : S.mp_ord0_mid;
    cudaEvent_t ev_side = Last ? S.mp_ord1_side : S.mp_ord0_side;

    CK(cudaEventRecord(ev_in, S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, ev_in, 0));
    CK(cudaStreamWaitEvent(S.side, ev_in, 0));
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event = ev_l0;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    CK(cudaLaunchKernelEx(&cfg, ends<4, 4>, x, layer.w, layer.b, y, arg));
    CK(cudaStreamWaitEvent(S.side_mid, ev_l0, 0));
    attr.val.launchCompletionEvent.event = ev_l1;
    cfg.gridDim = kMidBlocks;
    cfg.stream = S.side_mid;
    CK(cudaLaunchKernelEx(&cfg, ends<2, 4>, x, layer.w, layer.b, y, arg));
    CK(cudaEventRecord(ev_mid, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, ev_l1, 0));
    ends<1, 2><<<kSideBlocks, 384, kSmem, S.side>>>(x, layer.w, layer.b, y, arg);
    CK(cudaGetLastError());
    CK(cudaEventRecord(ev_side, S.side));
    CK(cudaStreamWaitEvent(S.stream, ev_mid, 0));
    CK(cudaStreamWaitEvent(S.stream, ev_side, 0));
    return 0;
}

int run_coop_core(uint32_t ep1) {
    const unsigned layout = four_layout(S.strip_order, 8, 0);
    const auto& l2 = S.layers[2];
    const auto& l3 = S.layers[3];
    const int8_t* h1 = S.act[1];
    int8_t* tmp = S.act[0];
    int8_t* h3 = S.act[2];

    cudaLaunchAttribute attrs[2]{};
    attrs[0].id = cudaLaunchAttributeCooperative;
    attrs[0].val.cooperative = 1;
    attrs[1].id = cudaLaunchAttributeLaunchCompletionEvent;
    attrs[1].val.launchCompletionEvent.event = S.mp_tog_launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = attrs;
    cfg.numAttrs = 2;
    CK(cudaLaunchKernelEx(&cfg, together, h1, tmp, h3, l2.w, l2.b, l3.w, l3.b, S.mid_ready, ep1, layout));
    CK(cudaStreamWaitEvent(S.side, S.mp_tog_launched, 0));
    CK(cudaStreamWaitEvent(S.side_mid, S.mp_tog_launched, 0));
    extra<<<16, 384, kSmem, S.side>>>(tmp, l3.w, l3.b, h3, S.mid_ready, ep1);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.mp_side_done, S.side));
    short_run<<<4, 384, kSmem, S.side_mid>>>(h1, l2.w, l2.b, tmp);
    CK(cudaGetLastError());
    short_run<<<4, 384, kSmem, S.side_mid>>>(tmp, l3.w, l3.b, h3);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.mp_mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.stream, S.mp_mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.mp_side_done, 0));
    return 0;
}

int run_suffix() {
    constexpr size_t offset = size_t(last_start) * 192ull * 4096ull;
    static_assert(326ull * 192ull * 4096ull <= kPage);
    const unsigned layout = four_layout(S.strip_order, 8, 0);
    const auto& l3 = S.layers[3];
    finish<<<16, 384, kSmem, S.stream>>>(S.act[0], l3.w, l3.b, S.act[2], S.mid_ready);
    CK(cudaGetLastError());
    return ordinary<true>(S.act[0] + offset, l3, S.act[2] + offset, layout);
}
} // namespace mp_launch
#endif

// ── Stage 3 & fallback: Unfused Calibrated 2x8 + 2x4 + 1x2 ───────────────────

template<bool Full>
int launch_hidden_unfused(int j, const int8_t* x, int8_t* y, uint32_t* part, unsigned arg) {
    CK(cudaEventRecord(S.unf_in, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.unf_in, 0));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.unf_in, 0));
#endif
    const bool head = (j == 3);
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event = S.unf_l0;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    auto mainK = S.use_cluster16
        ? (head ? hidden<Full, 2, 8, true> : hidden<Full, 2, 8, false>)
        : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
    CK(cudaLaunchKernelEx(&cfg, mainK, x, S.layers[j + 1].w, S.layers[j + 1].b, y,
                          (const uint2*)S.w5p, part, arg));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.unf_l0, 0));
    cudaLaunchAttribute mattr{};
    mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
    mattr.val.launchCompletionEvent.event = S.unf_l1;
    cudaLaunchConfig_t mcfg{};
    mcfg.gridDim = kMidBlocks;
    mcfg.blockDim = 384;
    mcfg.dynamicSmemBytes = kSmem;
    mcfg.stream = S.side_mid;
    mcfg.attrs = &mattr;
    mcfg.numAttrs = 1;
    auto midK = head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>;
    CK(cudaLaunchKernelEx(&mcfg, midK, x, S.layers[j + 1].w, S.layers[j + 1].b, y,
                          (const uint2*)S.w5p, part, arg));
    CK(cudaEventRecord(S.unf_mid, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.unf_l1, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.unf_l0, 0));
#endif
    auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
    sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
        x, S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, arg);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.unf_side, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.unf_mid, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.unf_side, 0));
    return 0;
}

// ── Non-cooperative CUDA Graph capture (S.ord0_graph + S.tail_graph) ─────────

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    if (S.ord0_graph) { cudaGraphExecDestroy(S.ord0_graph); S.ord0_graph = nullptr; }
    if (S.tail_graph) { cudaGraphExecDestroy(S.tail_graph); S.tail_graph = nullptr; }
    S.has_grid_graphs = false;
}

template<typename Fn>
bool capture_one_graph(cudaGraphExec_t& ge, Fn&& fn) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = (fn() == 0);
    const cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    if (!S.use_coop_pipeline) return;
#if TPOW_SIDE_TOPO == 2
    const unsigned layout = four_layout(S.strip_order, 8, 0);
    const bool ok0 = capture_one_graph(S.ord0_graph, [&]() {
        return mp_launch::ordinary<false>(S.act[1], S.layers[2], S.act[0], layout);
    });
    const bool ok1 = ok0 && capture_one_graph(S.tail_graph, [&]() {
        if (mp_launch::run_suffix()) return -1;
        return launch_hidden_unfused<true>(3, S.act[2], nullptr, S.part, layout);
    });
    if (!ok1) {
        (void)cudaStreamSynchronize(S.stream);
        (void)cudaGetLastError();
        destroy_grid_graphs();
        return;
    }
    S.has_grid_graphs = true;
#endif
}
#endif

// ── Per-batch execution & digest helpers ─────────────────────────────────────

struct HostTail {
    bool running = false;
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        return amx::join();
    }
};

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int slot) {
#if TPOW_EMBED_V4
    *S.h_embed_in[slot] = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[slot], S.h_embed_in[slot], sizeof(tpow_embed_v4::EmbedInput),
                       cudaMemcpyHostToDevice, S.stream));
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, S.x0[slot], S.stream)) return -1;
#endif
    return 0; // S.part is already zeroed by tpow_init / prior head_digest_kernel
}

int run_one_grid(int slot, unsigned valid, bool& used_coop) {
    used_coop = false;
#if TPOW_EMBED_V4 && TPOW_SIDE_TOPO == 2
    if (valid == kGridUnits && S.use_coop_pipeline) {
        const uint32_t ep1 = ++S.coop_epoch;
        if (first_product(slot, ep1)) return -1;
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && S.ord0_graph) {
            CK(cudaGraphLaunch(S.ord0_graph, S.stream));
        } else
#endif
        {
            if (mp_launch::ordinary<false>(S.act[1], S.layers[2], S.act[0], four_layout(S.strip_order, 8, 0)))
                return -1;
        }
        if (mp_launch::run_coop_core(ep1)) return -1;
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && S.tail_graph) {
            CK(cudaGraphLaunch(S.tail_graph, S.stream));
        } else
#endif
        {
            if (mp_launch::run_suffix()) return -1;
            if (launch_hidden_unfused<true>(3, S.act[2], nullptr, S.part, four_layout(S.strip_order, 8, 0)))
                return -1;
        }
        used_coop = true;
        return 0;
    }
#endif
    // Fallback / partial final grid: unfused Embed + 4 calibrated 2x8 (or portable 2x4) hidden layers.
    const unsigned st = (valid >= kGridUnits) ? kTilesPerBlock : grid_steps(valid);
    const unsigned rows = (st == kTilesPerBlock) ? kRows : ((grid_units(st) * 16u + 127u) & ~127u);
#if TPOW_EMBED_V4
    if (S.embed_op[slot].run(S.stream, 0, int(rows)) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(S.x0[slot], S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    const unsigned full_arg = four_layout(S.strip_order, 8, 0);
    const unsigned tail_arg = four_tail_arg(S.strip_order, st);
    for (int j = 0; j < 4; ++j) {
        const int8_t* x = S.act[j & 1];
        int8_t* y = (j == 3) ? nullptr : S.act[(j + 1) & 1];
        uint32_t* part = (j == 3) ? S.part : nullptr;
        if (st == kTilesPerBlock) {
            if (launch_hidden_unfused<true>(j, x, y, part, full_arg)) return -1;
        } else {
            if (launch_hidden_unfused<false>(j, x, y, part, tail_arg)) return -1;
        }
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, bool reset_retry) {
    const unsigned z_units = padded_units(valid);
    uint32_t* retry_ptr = (reset_retry && S.mid_ready) ? (S.mid_ready + middle_pair::retry_count) : nullptr;
    head_digest_kernel<<<kDigestGrid, kDigestThreads, kDigestSmem, S.stream>>>(
        dmid, first, valid, z_units, S.part, S.layers[5].b, S.hdig[slot], retry_ptr);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.done[slot], S.stream));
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

    auto mk_ev = [](cudaEvent_t* e) { return cudaEventCreateWithFlags(e, cudaEventDisableTiming); };
    CK(mk_ev(&S.fp_in)); CK(mk_ev(&S.fp_launched)); CK(mk_ev(&S.fp_side_done));
    CK(mk_ev(&S.mp_ord0_in)); CK(mk_ev(&S.mp_ord0_l0)); CK(mk_ev(&S.mp_ord0_l1));
    CK(mk_ev(&S.mp_ord0_mid)); CK(mk_ev(&S.mp_ord0_side));
    CK(mk_ev(&S.mp_tog_launched)); CK(mk_ev(&S.mp_mid_done)); CK(mk_ev(&S.mp_side_done));
    CK(mk_ev(&S.mp_ord1_in)); CK(mk_ev(&S.mp_ord1_l0)); CK(mk_ev(&S.mp_ord1_l1));
    CK(mk_ev(&S.mp_ord1_mid)); CK(mk_ev(&S.mp_ord1_side));
    CK(mk_ev(&S.unf_in)); CK(mk_ev(&S.unf_l0)); CK(mk_ev(&S.unf_l1));
    CK(mk_ev(&S.unf_mid)); CK(mk_ev(&S.unf_side));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096u * 4096u + 4096u * 64u));
    CK(cudaMalloc(&S.raw_b, (size_t(4) * 4096u + 4096u) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.perm, size_t(5) * 4096u * sizeof(uint16_t)));
    CK(cudaMalloc(&S.tour_walks, size_t(32) * 4096u * sizeof(uint16_t)));
    CK(cudaMalloc(&S.tour_ones, size_t(4096) * sizeof(uint16_t)));
    CK(cudaMalloc(&S.tour_scores, (32u + 4096u) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.arcs, size_t(4) * 256u * 64u * sizeof(tour4096::Link)));

    CK(cudaFuncSetAttribute(ripple::cuts, cudaFuncAttributeMaxDynamicSharedMemorySize, ripple::kCutsSmem));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));

    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
        CK(cudaMallocHost(&S.h_embed_in[buf], sizeof(tpow_embed_v4::EmbedInput)));
#else
        CK(cudaMalloc(&S.x0[buf], size_t(kBatchUnits) * 1024));
#endif
        CK(cudaMallocHost(&S.hdig[buf], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[buf], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaMalloc(&S.part, size_t(kGridUnits) * 2048u));
    CK(cudaMemsetAsync(S.part, 0, size_t(kGridUnits) * 2048u, S.stream));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    for (int i = 0; i < 3; ++i) CK(cudaMalloc(&S.act[i], kPage));
    CK(cudaMalloc(&S.coop_gates, 3072u * sizeof(uint32_t)));
    S.first_ready = S.coop_gates;
    S.mid_ready = S.coop_gates + 1024u;
    CK(cudaMemsetAsync(S.coop_gates, 0, 3072u * sizeof(uint32_t), S.stream));

    // Configure dynamic shared memory for all unfused 2x4 & 1x2 kernels.
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA (2x8) cluster support; cleanly fall back to portable 8-CTA (2x4) if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<true,  2, 8, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  2, 8, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  2, 8, true>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  2, 8, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, true>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, 2, 8, true>, &probe_cfg) == cudaSuccess &&
            num_clusters >= int(kMainBlocks / 16u)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    S.use_feed = false;
#if TPOW_EMBED_V4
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
            S.use_feed = (cudaOccupancyMaxActiveClusters(&active, feed_first, &cfg) == cudaSuccess && active >= 7);
        }
        (void)cudaGetLastError();
    }
#endif

    S.use_middle_pair = false;
#if TPOW_SIDE_TOPO == 2
    if (S.use_cluster16 && TPOW_BLOCK384) {
        S.use_middle_pair = mp_launch::supported();
        (void)cudaGetLastError();
    }
#endif
    S.use_coop_pipeline = S.use_cluster16 && S.use_feed && S.use_middle_pair;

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
    const SeedWords sw = tpow::seed_words(warm);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);
    constexpr unsigned probe = TPOW_EMBED_V4 ? grid_units(4) : kGridUnits;
    static_assert(probe >= amx::threads * TPOW_AMX_CHUNK * TPOW_AMX_BATCH + amx::drain);
    if (make_model(sw, S.stream, false, true)) return -1;
    if (prepare_batch(sw, 0, probe, 0)) return -1;
    bool dummy_coop = false;
    if (run_one_grid(0, probe, dummy_coop) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        S.use_coop_pipeline = false;
        CK(cudaMemsetAsync(S.part, 0, size_t(kGridUnits) * 2048u, S.stream));
        if (prepare_batch(sw, 0, probe, 0) || run_one_grid(0, probe, dummy_coop)) return -1;
    }
    if (digest_batch(dmid, 0, probe, 0, false)) return -1;
    CK(cudaStreamSynchronize(S.stream));

#if TPOW_EMBED_V4
    if (choose_strips()) return -1;
#endif
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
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
            cudaEventCreateWithFlags(&S.host_packed, cudaEventDisableTiming) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess) {
            if (pack_host_on_stream(S.stream, false)) return -1;
            CK(cudaStreamSynchronize(S.stream));
            S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
        }
        if (!S.use_host) {
            (void)cudaGetLastError();
            if (S.host_ready)  { (void)cudaEventDestroy(S.host_ready);  S.host_ready = nullptr; }
            if (S.host_packed) { (void)cudaEventDestroy(S.host_packed); S.host_packed = nullptr; }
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

    // Guarantee clean all-zero S.part entering Trial 0 (~7 us).
    CK(cudaMemsetAsync(S.part, 0, size_t(kGridUnits) * 2048u, S.stream));
    CK(cudaStreamSynchronize(S.stream));
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    const SeedWords sw = tpow::seed_words(seed);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);

    HostTail host;
    const bool assist = S.use_host && n_units >= 16ull * kGridUnits;
    if (assist) amx::begin(seed, first_unit + n_units, n_units);
    unsigned suffix = 0;
    uint64_t gpu_units = n_units;
    uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        const uint64_t left = gpu_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };

    if (make_model(sw, S.stream, assist, true)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        bool emitted_prev = false;
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
                // Let Batch b-1 finish on GPU while VNNI continues computing suffix units at 0% main-thread CPU.
                if (b > 0) {
                    const uint64_t pb = b - 1;
                    CK(cudaEventSynchronize(S.done[pb & 1]));
                    if (emit(emit_ctx, S.hdig[pb & 1], count(pb)) != 0) return -1;
                    emitted_prev = true;
                }
                const unsigned done = host.finish();
                suffix = done > left ? unsigned(left) : done;
                gpu_units = n_units - suffix;
                n_batches = b + (gpu_units > b * kBatchUnits);
            }
        }
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1);
            const unsigned valid = count(b);
            if (prepare_batch(sw, first, valid, slot)) return -1;
            bool used_coop = false;
            if (run_one_grid(slot, valid, used_coop)) return -1;
            if (assist && !b) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }
            if (digest_batch(dmid, first, valid, slot, used_coop)) return -1;
        }
        if (b > 0 && !emitted_prev) {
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
