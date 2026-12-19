// TPoW-v1 Hopper sm_90a Candidate v32 Solver (Architecture #6B):
// - Stage 1: 138-step balanced cooperative first_product(Embed -> L1) keeping 84.85% of X_0
//   inside a 24 MiB L2 ring with by-value monotonic epoch gating and TPOW_Y_L1NO_EF on H1.
// - Stage 2 + Stage 3 captured together in ONE static S.grid_graph[g] (g in 0..3, kBundle=4):
//   * Stage 2: Unfused Calibrated Cluster<2,8,1> (mapped_tile<2,8>) L2 (H1 -> H2, TPOW_Y_L1NO_EF=1).
//   * Stage 3: Upgraded ch98 projected_pair(L3 -> L4+Head) (H2 -> tmp in S.act[1] with st.global.cg
//     -> S.part + g*kGridUnits*512u), <=158r (no 384-thread locate hoisting), 1x8 RS-WGMMA
//     head_epilogue_wg_opt + TPOW_HEAD_UBLK_DEFER=1, zero-cudaMemsetAsync monotonic S.projected_gates
//     (atom.release.gpu in ends<4,4,false>), and 112-CTA gates[kStarted] co-residency handshake.
// - Stage 4 (once per 4-grid bundle, kBatchUnits=50,688): 132x256 kTile=96 (4.000 full-GPU waves)
//   8-warp invariant-b5 .cs load+zero + 3-SMSP parallel SHA-256 head_digest_kernel writing device
//   S.ddig[slot], followed by S.aux Copy-Engine D2H to S.hdig[slot] (0 cudaMemsetAsync, 0 SM PCIe).
// - Zero-bubble final bundle in tpow_run + 12x2 zero-prefetcht0 16-tap-prefetcht1 Zen 4 VNNI.
// Attribution: builds on @0x471 (PR #342 first_product, ch98 projected_pair, lp69a7, cr62a2, select_layout),
// @newjordan (PR #345 Wharf, PR #358 Ripple, PR #362 Longshore, PR #366 Ballastbank, Capstan32),
// @0xChqrles (PR #401 TPOW_Y_L1NO_EF, TPOW_HEAD_UBLK_DEFER, 12x2 VNNI, PR #373/#381), @Meganpark980320, @dadon.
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
#ifndef TPOW_HEAD_OPT
#define TPOW_HEAD_OPT 1
#endif
#ifndef TPOW_HEAD_UBLK_OPT
#define TPOW_HEAD_UBLK_OPT 1
#endif
#ifndef TPOW_HEAD_UBLK_DEFER
#define TPOW_HEAD_UBLK_DEFER 1
#endif
#ifndef TPOW_Y_L1NO_EF
#define TPOW_Y_L1NO_EF 1
#endif
#ifndef TPOW_TMP_L2_KEEP
#define TPOW_TMP_L2_KEEP 1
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
constexpr unsigned kGridUnits = kRows / 16u;
constexpr size_t kPage = size_t(kRows) * 4096ull;
constexpr int kBatchUnits = int(kBundle * kGridUnits); // 50,688 units / bundle
constexpr int kBuffers = 2; // Ping-pong digest & EmbedInput slots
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

__device__ __forceinline__ bool warp_elect() {
    uint32_t p;
    asm volatile("{ .reg .pred pr; elect.sync _|pr, 0xffffffff; selp.b32 %0, 1, 0, pr; }" : "=r"(p));
    return p != 0u;
}

template<bool Preload = false, int NPre = 4, bool Refill = true, bool EvictFirstY = false>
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
            int8_t* const dst = dstg + i * 512;
            if constexpr (EvictFirstY) {
                uint64_t ypol;
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol));
                asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w), "l"(ypol) : "memory");
            } else {
#if TPOW_TMP_L2_KEEP
                asm volatile("st.global.cg.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
#else
                asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
#endif
            }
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

// 1x8 RS-WGMMA with t=15 first_bias[0..3] preload, ScaleOut::Zero on kc == 0, WG2 self-wait skip,
// RF_BANK_SWAP (b.y, b.x), Window-2 next[0..127] LOP3.LUT refill, L2::evict_first Cool UBLKRED,
// and optional TPOW_HEAD_UBLK_DEFER (WG1/WG2 drain wait_group.read 0 behind iter+1 t=0 IGMMA).
template<bool Defer>
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, unsigned tile_row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg,
                                                     const uint2* prefetched, uint32_t* next) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u, t = lane & 3u, warp = tid >> 5;
    const unsigned bsm = stage + kPanelBytes + 2u * 8192u;

    auto quant_kc = [&](int kc, uint32_t out_a[4]) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const uint2 b = (kc == 0)
                ? prefetched[jj]
                : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2u);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        out_a[0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        out_a[1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        out_a[2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        out_a[3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    };

    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) quant_kc(kc, a[kc]);

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) asm volatile("" : "=r"(x));
    if (wg != 2) wait_stage(hbar, parity);

    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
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
            descriptor(bsm + unsigned(kc / 4) * 4096u + unsigned(kc % 4) * 32u),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    const unsigned slab = stage + warp * 2048u;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (unsigned(n) * 32u + lane) * 16u),
                        "r"(h[4 * n]), "r"(h[4 * n + 1]), "r"(h[4 * n + 2]), "r"(h[4 * n + 3])
                     : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127u) < 32u && warp_elect()) {
        uint32_t* dst = part + (size_t(tile_row) * 12u + warp) * 512u;
        uint64_t part_hint;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_hint));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(part_hint) : "memory");
    }

    // Window 2: all 64 pairs of next[0..127] = kOffset hidden inside UBLKRED SMEM read shadow.
    asm volatile("" ::: "memory");
    #pragma unroll
    for (int i = 0; i < 128; i += 2) reset_koff_pair(next[i], next[i + 1], tid);

    if (!Defer || wg == 0) {
        if ((tid & 127u) < 32u && warp_elect()) {
            asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
        }
        __syncwarp();
    }
}

#include "first_product.cuh"
#include "projected_pair.cuh"

// Unified hidden mainloop supporting:
// - Stage 1 (Feed == true): first_product (4x4, 2x8, 2x4, 1x2)
// - Stage 2 & fallback/partial (Pass == None, !Feed): calibrated 2x8 + 2x4 + 1x2
// - Stage 3 (Pass != None): ch98 projected_pair(L3 -> L4+Head)
template<bool Full, int M, int N, bool HEAD, bool Feed = false,
         projected::Pass Pass = projected::Pass::None>
__device__ __forceinline__ void hidden_body(const int8_t* __restrict__ x,
                                            const int8_t* __restrict__ w,
                                            const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
                                            const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                            unsigned length, uint32_t* gates = nullptr, uint32_t first_ep1 = 1u) {
    static_assert(!Feed || (Full && !HEAD));
    constexpr bool paired = Pass != projected::Pass::None;
    constexpr bool main_pair = Pass == projected::Pass::Main;
    constexpr bool reader = main_pair && M == 2;
    constexpr bool end = Pass == projected::Pass::End;
    constexpr bool small = Pass == projected::Pass::Small;
    constexpr bool concurrent = Pass == projected::Pass::Side;
    constexpr bool retry = Pass == projected::Pass::Retry;
    constexpr bool kEvictFirstY = (TPOW_Y_L1NO_EF != 0) && !paired && !HEAD;
    constexpr bool kHeadUblkDefer = HEAD && TPOW_HEAD_OPT && TPOW_HEAD_WGMMA &&
                                    !TPOW_HEAD_RED && TPOW_HEAD_UBLK_OPT && TPOW_HEAD_UBLK_DEFER;
    static_assert(!paired || (Full && !Feed));
    static_assert(!main_pair || HEAD == reader);
    static_assert((M == 4 && N == 4) || (M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && N == 2));

    const unsigned steps = end ? (length >> 25) : (Full ? kTilesPerBlock : (length >> 21));
    const unsigned layout_code = end ? (length & 0x01ffffffu) : (Full ? length : (length & 0x1fffffu));
    const auto plan = projected::plan(blockIdx.x, layout_code);
    unsigned iterations = steps;
    if constexpr (main_pair) iterations = plan.steps();
    if constexpr (concurrent) iterations = projected::consumer_steps;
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
    const int consumers = reader ? __popc(plan.peers()) : (M + N - 1);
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

    // 112-CTA co-residency publication (0 live GPRs across for(iter)).
    if constexpr (main_pair) {
        if (tid == 0u) first_layer::post(gates + projected::kStarted);
    }

    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto locate = [&](unsigned i, auto source) {
        if constexpr (main_pair) {
            return plan.template locate<decltype(source)::value>(i);
        } else if constexpr (retry) {
            return projected::retry(blockIdx.x, i, length);
        } else if constexpr (small) {
            return projected::small(blockIdx.x, i);
        } else if constexpr (concurrent) {
            return projected::side(blockIdx.x, i);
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
            const unsigned mid = (M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u;
            return mapped_tile<M, N>(blockIdx.x + mid, i, layout_code, steps);
        }
    };

    // Strict <= 158r rule: keep ALL source-tile, multicast, and epoch temporaries strictly
    // inside this single-elected-thread scope so 0 GPRs live across the 384-thread IGMMA loop.
    bool missed = false;
    auto issue = [&](unsigned it, unsigned t) {
        if ((concurrent ? (tid == 0u) : (tid < 32u && warp_elect())) && it < iterations) {
            if constexpr (concurrent) {
                if (t == 0u && blockIdx.x < 16u && !missed && it >= projected::side_lead) {
                    const unsigned ep1 = projected::load_epoch(gates);
                    auto* word = gates + projected::fourth + it - projected::side_lead;
                    if (!projected::available(word, 48u * ep1, gates + projected::kStarted, 112u * ep1)) {
                        missed = true;
                        atomicMax(gates + projected::retry_count, projected::consumer_steps - it);
                    }
                }
            }
            if constexpr (main_pair) {
                if (plan.shared_row(it)) {
                    if constexpr (reader) {
                        if (t == 0u) {
                            first_layer::wait(gates + plan.key(it), 48u * projected::load_epoch(gates));
                        }
                    } else if (t == 14u && it != 0u) {
                        first_layer::wait(gates + projected::returns + plan.key(it - 1u),
                                          16u * projected::load_epoch(gates));
                    }
                }
            }
            const auto tile = locate(it, std::true_type{});
            if constexpr (Feed && M > 1) {
                if (t == 0u && (M == 4 || N == 8 || !(it & 3u))) {
                    first_layer::wait(gates + tile.row / 2u, 2u * first_ep1);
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
                projected::fetch(plan, it, t, tile, tx, dst, bar, x, w);
                return;
            }
            const unsigned r = blockIdx.x % M, c = (blockIdx.x / M) % N;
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
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                    constexpr unsigned perPanel = N / 2u;
                    constexpr unsigned bytes = kXBytes / perPanel;
                    #pragma unroll
                    for (unsigned slice = c; slice < 2u * perPanel; slice += N) {
                        const unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset),
                                        "l"(input + half * kActStride + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                    }
                }
            }
            if (tx.w) {
                uint64_t policy_el;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy_el));
                if constexpr (M == 4) {
                    const unsigned p = r >> 1, off = (r & 1u) * 16384u;
                    const int8_t* src = w + ((tx.panel + p) * 4096u + col) * 128u + off;
                    const unsigned b = dst + p * kPanelBytes + kXBytes + off;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 16384, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(15u << (4 * c))), "l"(policy_el) : "memory");
                } else if constexpr (M == 2) {
                    const int8_t* src = w + ((tx.panel + r) * 4096u + col) * 128u;
                    const unsigned b = dst + r * kPanelBytes + kXBytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c))), "l"(policy_el) : "memory");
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
        }
    };
    issue(0u, 0u);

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
        const Tile tile = locate(iter, std::false_type{});
        const int row = int(tile.row) * 192, col = int(tile.col) * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached + tile.bank * 256u;
        uint2 first_bias[4];

        #pragma unroll ((main_pair || (M == 1 && !HEAD && !small) || (Feed && M > 1)) ? 2 : 4)
        for (unsigned t = 0; t < 16u; ++t) {
            const int s = int(t % kStages);
            issue(iter + (t + 1u) / 16u, (t + 1u) % 16u);
            wait_stage(ready + 8u * unsigned(s), (t / kStages) & 1u);
            if constexpr (Feed && M > 1) {
                if (t == 15u && tid == 0u) {
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + first_layer::credits + tile.row / 2u);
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
                if constexpr (kHeadUblkDefer) {
                    if (i == 0 && t == 0u && iter > 0u && wg == 1 && (tid & 127u) < 32u) {
                        if (warp_elect()) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                        __syncwarp();
                        asm volatile("bar.arrive 7, 96;" ::: "memory");
                    }
                }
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
                constexpr unsigned last = 15u - projected::tail;
                static_assert(last > 0u && last % kStages == 1u);
                if (t == last - 1u && tid == 128u && plan.shared_row(iter)) {
                    wait_stage(ready + 8u * (last % kStages), (last / kStages) & 1u);
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    first_layer::post(gates + projected::returns + plan.key(iter));
                }
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("bar.arrive 4, 256;" ::: "memory");
            if constexpr (kHeadUblkDefer) {
                if (t == 0u && iter > 0u && wg == 2 && (tid & 127u) < 32u) {
                    if (warp_elect()) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                    __syncwarp();
                    asm volatile("bar.arrive 7, 96;" ::: "memory");
                }
            }
            if (wg == 2) {
                if (!(t & 1u)) continue;
                cute::warpgroup_wait<2>();
                if constexpr (reader) projected::release(release, 0u, plan.peers());
                else release_stage<M, N>(release, 0u);
            }
#if TPOW_HEAD_WGMMA
            if constexpr (HEAD) {
                if (t == 15u && wg == 2) {
                    cute::warpgroup_wait<1>();
                    asm volatile("bar.sync 3, 128;" ::: "memory");
                    const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                    const unsigned dst5 = base + kStageBytes + kPanelBytes + 2u * 8192u;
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
            if constexpr (!main_pair || reader) {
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
                if constexpr (reader) projected::release(release, unsigned(s), plan.peers());
                else release_stage<M, N>(release, unsigned(s));
            }
#if TPOW_W5_PREFETCH
            if constexpr (HEAD) {
                if (t == 12u && tile.load_bias) {
                    const char* pf = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u + (tid & 63u) * 128u;
                    if (tid < 64u) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                }
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg_opt<kHeadUblkDefer>(c, tile.row, tile_bias, part, base + kStageBytes,
                                                 base + kHeadBarOffset, int(iter & 1u), wg, first_bias, next);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes, next);
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if constexpr (kHeadUblkDefer) {
                if (iter + 1u < iterations && tid < 32u) {
                    if constexpr (reader) projected::release(release, 1u, plan.peers());
                    else release_stage<M, N>(release, 1u);
                }
            } else if (!TPOW_HEAD_RED) {
                if constexpr (reader) projected::release(release, 1u, plan.peers());
                else release_stage<M, N>(release, 1u);
            }
        } else {
            if constexpr (main_pair) {
                epilogue<true, 0, false, kEvictFirstY>(c, int(tile.row), col, tile_bias, y);
                #pragma unroll
                for (int j = 0; j < 128; j += 2) reset_koff_pair(next[j], next[j + 1], tid);
                if (!reader && iter + 1u == iterations && plan.publish(iter)) {
                    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    if ((tid & 127u) == 0u) first_layer::post(gates + plan.publication(iter));
                }
            } else {
                epilogue<true, (Feed && M > 1) ? 2 : 4, true, kEvictFirstY>(
                    c, int(tile.row), col, tile_bias, y, first_bias, next);
            }
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
        }
    }
    if constexpr (HEAD && !TPOW_HEAD_RED) {
        if ((tid & 127u) < 32u && warp_elect()) {
            asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        }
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

// ── 1-pass 8-warp .cs load+zero + 3-SMSP parallel SHA-256 head_digest_kernel ─

constexpr uint32_t kDigestThreads = 256u;
constexpr uint32_t kDigestTileUnits = 96u;
static_assert(kGridUnits == 132u * kDigestTileUnits);
static_assert((kDigestThreads & 127u) == 0u && kDigestThreads >= kDigestTileUnits);
constexpr int kDigestSmem = int(kDigestTileUnits * 132u * sizeof(uint32_t)); // 50,688 B

inline unsigned bundle_padded_units(unsigned valid_b) {
    const unsigned full_grids = valid_b / kGridUnits;
    const unsigned rem = valid_b % kGridUnits;
    return full_grids * kGridUnits + (rem ? grid_units(grid_steps(rem)) : 0u);
}

__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit,
                   uint32_t valid_units, uint32_t zero_units,
                   uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    const uint32_t tid = threadIdx.x;
    const uint32_t u0 = blockIdx.x * kDigestTileUnits;
    if (u0 >= zero_units) return;
    const uint32_t zcnt = (zero_units - u0 < kDigestTileUnits) ? (zero_units - u0) : kDigestTileUnits;
    const uint32_t vcnt = (u0 < valid_units)
        ? ((valid_units - u0 < kDigestTileUnits) ? (valid_units - u0) : kDigestTileUnits)
        : 0u;

    // 256 % 128 == 0 => colx, bxy, and h_off0 are 100% loop-invariant across all 48 steps.
    const uint32_t f = tid & 127u, ln = tid & 31u;
    const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
    const uint2 bxy = __ldg(reinterpret_cast<const uint2*>(b5 + colx));
    const uint32_t h_off0 = (g * 32u + colx) >> 1;
    uint4* p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;

    if (vcnt == kDigestTileUnits) {
        constexpr uint32_t kUnitsPerStep = kDigestThreads >> 7; // 2
        uint4* p = p4 + tid;
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[tid >> 7][0]) + h_off0;
        #pragma unroll 8
        for (uint32_t step = 0; step < kDigestTileUnits / kUnitsPerStep; ++step) {
            uint4 v;
            asm volatile("ld.global.cs.v4.u32 {%0, %1, %2, %3}, [%4];\n\t"
                         "st.global.cs.v4.u32 [%4], {%5, %5, %5, %5};"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p), "r"(0u) : "memory");
            y[0]    = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bxy.x, v.y * tpow::Q_MUL + bxy.y, 0x0073));
            y[128u] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bxy.x, v.w * tpow::Q_MUL + bxy.y, 0x0073));
            p += kDigestThreads;
            y += kUnitsPerStep * 264u;
        }
    } else {
        for (uint32_t i = tid; i < vcnt * 128u; i += kDigestThreads) {
            uint4 v;
            asm volatile("ld.global.cs.v4.u32 {%0, %1, %2, %3}, [%4];\n\t"
                         "st.global.cs.v4.u32 [%4], {%5, %5, %5, %5};"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p4 + i), "r"(0u) : "memory");
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]) + h_off0;
            y[0]    = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bxy.x, v.y * tpow::Q_MUL + bxy.y, 0x0073));
            y[128u] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bxy.x, v.w * tpow::Q_MUL + bxy.y, 0x0073));
        }
        for (uint32_t i = vcnt * 128u + tid; i < zcnt * 128u; i += kDigestThreads) {
            asm volatile("st.global.cs.v4.u32 [%0], {%1, %1, %1, %1};"
                         :: "l"(p4 + i), "r"(0u) : "memory");
        }
    }

    if (vcnt) {
        __syncthreads();
        if (tid < vcnt) {
            alignas(16) uint8_t dig[16];
            tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
            reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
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
    cudaStream_t aux = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
#endif
    // Distinct per-stage events to avoid CUDA Graph launchCompletionEvent aliasing.
    cudaEvent_t fp_in = nullptr, fp_launched = nullptr, fp_side_done = nullptr;
    cudaEvent_t mp_ord0_in = nullptr, mp_ord0_l0 = nullptr, mp_ord0_l1 = nullptr, mp_ord0_mid = nullptr, mp_ord0_side = nullptr;
    cudaEvent_t mp_tog_launched = nullptr, mp_mid_done = nullptr, mp_side_done = nullptr;
    cudaEvent_t mp_ord1_in = nullptr, mp_ord1_l0 = nullptr, mp_ord1_l1 = nullptr, mp_ord1_mid = nullptr, mp_ord1_side = nullptr;
    cudaEvent_t unf_in = nullptr, unf_l0 = nullptr, unf_l1 = nullptr, unf_mid = nullptr, unf_side = nullptr;
    cudaEvent_t pre_tail_ev = nullptr;

    bool use_cluster16 = false;
    bool use_feed = false;
    bool use_projected = false;
    bool use_coop_pipeline = false;
    unsigned strip_order = 0x3654210u;

#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in[kBuffers] = {};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};

    LayerDev layers[6];
    int8_t* raw_w = nullptr;            // 4 x 16 MiB (W1..W4) + 256 KiB canonical raw_w0
    uint32_t* raw_b = nullptr;          // 4 x 16 KiB (b1..b4) + 16 KiB canonical raw_b0
    uint16_t* perm = nullptr;           // 5 x 4096 final P0..P4
    uint16_t* tour_walks = nullptr;     // 32 x 4096 multi-start scratch
    uint16_t* tour_ones = nullptr;      // 4096 row popcounts scratch
    uint32_t* tour_scores = nullptr;    // 32 walk scores + 4096 ripple offers
    tour4096::Link* arcs = nullptr;     // 4 x 256 x 64 Tillerhead DP scratch
    uint32_t* part = nullptr;           // Single 99.0 MiB [kBatchUnits][512] L5 int32 partials
    uint2* w5p = nullptr;               // packed W5 RS-WGMMA B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act[2] = {};                // 2 disjoint 792 MiB activation pages (1.547 GiB < 2.00 GiB uTLB)
    uint32_t* coop_gates = nullptr;     // 4,096 words (16 KiB): [0..1023] first_ready, [1024..3135] projected_gates
    uint32_t* first_ready = nullptr;
    uint32_t* projected_gates = nullptr;
    uint32_t first_epoch = 0;
    uint8_t* ddig[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t dig_ready[2] = {nullptr, nullptr};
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
        CK(cudaMemsetAsync(S.coop_gates, 0, 4096u * sizeof(uint32_t), st));
        S.first_epoch = 0u;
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
int first_product(int slot, int g, uint32_t ep1) {
    constexpr int main_rows = first_layer::main_tiles * 192;
    constexpr int side_rows = kRows - main_rows;
    constexpr size_t offset = first_layer::slots * 384ull * 4096ull;
    static_assert(offset + size_t(side_rows) * 4096ull <= kPage);
    const unsigned base_row = unsigned(g) * kRows;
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
    CK(cudaLaunchKernelEx(&cfg, feed_first, op.input, op.tmap_w0, S.layers[0].b, base_row,
                          S.act[0], S.layers[1].w, S.layers[1].b, S.act[1],
                          S.first_ready, ep1, four_layout(S.strip_order, 8, 0)));

    CK(cudaStreamWaitEvent(S.side, S.fp_launched, 0));
    if (op.run(S.side, int(base_row) + main_rows, side_rows)) return -1;
    feed_side<<<20, 384, kSmem, S.side>>>(op.y_panel, S.layers[1].w, S.layers[1].b, S.act[1]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.fp_side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.fp_side_done, 0));
    return 0;
}
#endif

// ── Stage 3: ch98 projected_pair (L3 -> L4+Head, zero-cudaMemsetAsync) ───────

#if TPOW_SIDE_TOPO == 2
namespace proj_launch {
using namespace projected;

template<int M, int N, bool Last>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
ends(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y, unsigned length,
     const uint2* w5p, uint32_t* part, uint32_t* gates) {
    if constexpr (!Last && M == 4 && N == 4) {
        if (blockIdx.x == 0u && threadIdx.x == 0u) {
            asm volatile("st.relaxed.gpu.global.u32 [%0], 0;" :: "l"(gates + retry_count) : "memory");
            unsigned prev;
            asm volatile("atom.release.gpu.global.add.u32 %0, [%1], 1;"
                         : "=r"(prev) : "l"(gates + kEpoch) : "memory");
        }
    }
    hidden_body<true, M, N, Last, false, Pass::End>(x, w, b, y, w5p, part, length);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
extra(const int8_t* x, const int8_t* w, const uint32_t* b, const uint2* w5p,
      uint32_t* part, uint32_t* gates) {
    hidden_body<true, 1, 2, true, false, Pass::Side>(x, w, b, nullptr, w5p, part, 0u, gates);
}

template<bool Project>
__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
short_run(const int8_t* x, const int8_t* w, const uint32_t* b, int8_t* y,
          const uint2* w5p, uint32_t* part) {
    hidden_body<true, 1, 2, Project, false, Pass::Small>(x, w, b, y, w5p, part, 0u);
}

__global__ void clear_suffix(uint32_t* part, const uint32_t* gates) {
    const unsigned count = gates[retry_count];
    if (!count) return;
    constexpr unsigned size = 192u * 32u;
    auto* out = reinterpret_cast<uint4*>(part + (287u - count) * size);
    for (unsigned i = blockIdx.x * blockDim.x + threadIdx.x; i < count * (size / 4u);
         i += gridDim.x * blockDim.x) out[i] = make_uint4(0u, 0u, 0u, 0u);
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
finish(const int8_t* x, const int8_t* w, const uint32_t* b, const uint2* w5p,
       uint32_t* part, uint32_t* gates) {
    const unsigned count = gates[retry_count];
    if (!count) return;
    hidden_body<true, 1, 2, true, false, Pass::Retry>(x, w, b, nullptr, w5p, part, count, gates);
}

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

bool supported() {
    int cooperative = 0;
    if (cudaDeviceGetAttribute(&cooperative, cudaDevAttrCooperativeLaunch, 0) != cudaSuccess || !cooperative)
        return false;
    if (cudaFuncSetAttribute(together, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(together, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4, true>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ends<4, 4, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<2, 4, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<2, 4, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<1, 2, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ends<1, 2, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(short_run<false>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(short_run<true>,   cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(extra,             cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(finish,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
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
int ordinary(const int8_t* x, const LayerDev& layer, int8_t* y, unsigned layout,
             uint32_t* part, uint32_t* gates) {
    constexpr unsigned steps = Last ? last_steps : first_steps;
    const uint2* w5p = Last ? S.w5p : nullptr;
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
    CK(cudaLaunchKernelEx(&cfg, ends<4, 4, Last>, x, layer.w, layer.b, y, arg, w5p, part, gates));
    CK(cudaStreamWaitEvent(S.side_mid, ev_l0, 0));
    attr.val.launchCompletionEvent.event = ev_l1;
    cfg.gridDim = kMidBlocks;
    cfg.stream = S.side_mid;
    CK(cudaLaunchKernelEx(&cfg, ends<2, 4, Last>, x, layer.w, layer.b, y, arg, w5p, part, gates));
    CK(cudaEventRecord(ev_mid, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, ev_l1, 0));
    ends<1, 2, Last><<<kSideBlocks, 384, kSmem, S.side>>>(x, layer.w, layer.b, y, arg, w5p, part, gates);
    CK(cudaGetLastError());
    CK(cudaEventRecord(ev_side, S.side));
    CK(cudaStreamWaitEvent(S.stream, ev_mid, 0));
    CK(cudaStreamWaitEvent(S.stream, ev_side, 0));
    return 0;
}

int run(uint32_t* part) {
    constexpr size_t offset = size_t(last_start) * 192ull * 4096ull;
    static_assert(326ull * 192ull * 4096ull <= kPage);
    const int8_t* act = S.act[0];
    int8_t* tmp = S.act[1];
    uint32_t* gates = S.projected_gates;
    const unsigned layout = four_layout(S.strip_order, 8, 0);
    const auto& l3 = S.layers[3];
    const auto& l4 = S.layers[4];
    if (ordinary<false>(act, l3, tmp, layout, nullptr, gates)) return -1;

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
    CK(cudaLaunchKernelEx(&cfg, together, act, tmp, l3.w, l3.b, l4.w, l4.b, gates, layout, S.w5p, part));
    CK(cudaStreamWaitEvent(S.side, S.mp_tog_launched, 0));
    CK(cudaStreamWaitEvent(S.side_mid, S.mp_tog_launched, 0));
    extra<<<16, 384, kSmem, S.side>>>(tmp, l4.w, l4.b, S.w5p, part, gates);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.mp_side_done, S.side));
    short_run<false><<<4, 384, kSmem, S.side_mid>>>(act, l3.w, l3.b, tmp, nullptr, nullptr);
    CK(cudaGetLastError());
    short_run<true><<<4, 384, kSmem, S.side_mid>>>(tmp, l4.w, l4.b, nullptr, S.w5p, part);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.mp_mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.stream, S.mp_mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.mp_side_done, 0));
    clear_suffix<<<128, 256, 0, S.stream>>>(part, gates);
    CK(cudaGetLastError());
    finish<<<16, 384, kSmem, S.stream>>>(tmp, l4.w, l4.b, S.w5p, part, gates);
    CK(cudaGetLastError());
    return ordinary<true>(tmp + offset, l4, nullptr, layout, part + last_start * 192u * 32u, gates);
}
} // namespace proj_launch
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

// ── Single CUDA Graph capture per sub-grid: Stage 2 (2x8 L2) + Stage 3 (projected_pair) ─

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (int g = 0; g < kBundle; ++g) {
        if (S.grid_graph[g]) { cudaGraphExecDestroy(S.grid_graph[g]); S.grid_graph[g] = nullptr; }
    }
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
    for (int g = 0; g < kBundle; ++g) {
        uint32_t* part_g = S.part + size_t(g * kGridUnits) * 512u;
        const bool ok = capture_one_graph(S.grid_graph[g], [&]() {
            if (launch_hidden_unfused<true>(1, S.act[1], S.act[0], nullptr, layout)) return -1;
            return proj_launch::run(part_g);
        });
        if (!ok) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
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

int run_subgrid(int slot, int g, unsigned valid_g) {
    uint32_t* part_g = S.part + size_t(g * kGridUnits) * 512u;
#if TPOW_EMBED_V4 && TPOW_SIDE_TOPO == 2
    if (valid_g == kGridUnits && S.use_coop_pipeline) {
        if (first_product(slot, g, ++S.first_epoch)) return -1;
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && S.grid_graph[g]) {
            CK(cudaGraphLaunch(S.grid_graph[g], S.stream));
            return 0;
        }
#endif
        const unsigned layout = four_layout(S.strip_order, 8, 0);
        if (launch_hidden_unfused<true>(1, S.act[1], S.act[0], nullptr, layout)) return -1;
        return proj_launch::run(part_g);
    }
#endif
    // Fallback / partial final sub-grid: unfused Embed + 4 calibrated 2x8 (or portable 2x4) hidden layers.
    const unsigned st = (valid_g >= kGridUnits) ? kTilesPerBlock : grid_steps(valid_g);
    const unsigned rows = (st == kTilesPerBlock) ? kRows : ((grid_units(st) * 16u + 127u) & ~127u);
#if TPOW_EMBED_V4
    if (S.embed_op[slot].run(S.stream, g * kRows, int(rows)) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[slot] + size_t(g * kGridUnits) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    const unsigned full_arg = four_layout(S.strip_order, 8, 0);
    const unsigned tail_arg = four_tail_arg(S.strip_order, st);
    for (int j = 0; j < 4; ++j) {
        const int8_t* x = S.act[j & 1];
        int8_t* y = (j == 3) ? nullptr : S.act[(j + 1) & 1];
        uint32_t* part = (j == 3) ? part_g : nullptr;
        if (st == kTilesPerBlock) {
            if (launch_hidden_unfused<true>(j, x, y, part, full_arg)) return -1;
        } else {
            if (launch_hidden_unfused<false>(j, x, y, part, tail_arg)) return -1;
        }
    }
    return 0;
}

int run_bundle(int slot, unsigned valid_b) {
    unsigned rem = valid_b;
    for (int g = 0; g < kBundle && rem > 0u; ++g) {
        const unsigned vg = (rem >= kGridUnits) ? kGridUnits : rem;
        if (run_subgrid(slot, g, vg)) return -1;
        rem -= vg;
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid_b, int slot) {
    const unsigned z_units = bundle_padded_units(valid_b);
    const unsigned grid = (z_units + kDigestTileUnits - 1u) / kDigestTileUnits;
    head_digest_kernel<<<grid ? grid : 1u, kDigestThreads, kDigestSmem, S.stream>>>(
        dmid, first, valid_b, z_units, S.part, S.layers[5].b, S.ddig[slot]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.dig_ready[slot], S.stream));
    CK(cudaStreamWaitEvent(S.aux, S.dig_ready[slot], 0));
    CK(cudaMemcpyAsync(S.hdig[slot], S.ddig[slot], size_t(valid_b) * 16ull,
                       cudaMemcpyDeviceToHost, S.aux));
    CK(cudaEventRecord(S.done[slot], S.aux));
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
    CK(cudaEventCreateWithFlags(&S.pre_tail_ev, cudaEventDisableTiming | cudaEventBlockingSync));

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
        CK(cudaMalloc(&S.ddig[buf], size_t(kBatchUnits) * 16ull));
        CK(cudaMallocHost(&S.hdig[buf], size_t(kBatchUnits) * 16ull));
        CK(cudaEventCreateWithFlags(&S.dig_ready[buf], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.done[buf], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048ull));
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048ull, S.stream));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    for (int i = 0; i < 2; ++i) CK(cudaMalloc(&S.act[i], kPage));
    CK(cudaMalloc(&S.coop_gates, 4096u * sizeof(uint32_t)));
    S.first_ready = S.coop_gates;
    S.projected_gates = S.coop_gates + 1024u;
    CK(cudaMemsetAsync(S.coop_gates, 0, 4096u * sizeof(uint32_t), S.stream));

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

    S.use_projected = false;
#if TPOW_SIDE_TOPO == 2
    if (S.use_cluster16 && TPOW_BLOCK384) {
        S.use_projected = proj_launch::supported();
        (void)cudaGetLastError();
    }
#endif
    S.use_coop_pipeline = S.use_cluster16 && S.use_feed && S.use_projected;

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
    if (run_bundle(0, probe) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        S.use_coop_pipeline = false;
        CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048ull, S.stream));
        if (prepare_batch(sw, 0, probe, 0) || run_bundle(0, probe)) return -1;
    }
    if (digest_batch(dmid, 0, probe, 0)) return -1;
    CK(cudaEventSynchronize(S.done[0]));

#if TPOW_EMBED_V4
    if (choose_strips()) return -1;
#endif
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
#endif
    // Verify 1 full cooperative sub-grid on slot 1 (preserving S.hdig[0] warm reference for amx::check).
    if (S.use_coop_pipeline) {
        if (prepare_batch(sw, 0, kGridUnits, 1) ||
            run_subgrid(1, 0, kGridUnits) != 0 ||
            digest_batch(dmid, 0, kGridUnits, 1) != 0 ||
            cudaEventSynchronize(S.done[1]) != cudaSuccess) {
            (void)cudaGetLastError();
            S.use_coop_pipeline = false;
#if TPOW_GRID_GRAPHS
            destroy_grid_graphs();
#endif
        }
    }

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

    // Guarantee clean all-zero S.part entering Trial 0 (~30 us).
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048ull, S.stream));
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
        bool launched_curr = false;
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            const unsigned comp = amx::completed();
            if (left <= uint64_t(kBatchUnits) + amx::max_units && left <= uint64_t(kBatchUnits) + comp) {
                const uint64_t first = first_unit + b * kBatchUnits;
                const int slot = int(b & 1);
                if (left > 2ull * kGridUnits + comp + 1024ull) {
                    // Zero-bubble final bundle: queue full cooperative sub-grids g=0 and g=1
                    // (~43 ms of GPU work) before draining predecessor bundle and joining VNNI.
                    const unsigned max_prep = left < uint64_t(kBatchUnits) ? unsigned(left) : unsigned(kBatchUnits);
                    if (prepare_batch(sw, first, max_prep, slot)) return -1;
                    if (run_subgrid(slot, 0, kGridUnits)) return -1;
                    CK(cudaEventRecord(S.pre_tail_ev, S.stream));
                    if (run_subgrid(slot, 1, kGridUnits)) return -1;
                    if (b > 0) {
                        const uint64_t pb = b - 1;
                        CK(cudaEventSynchronize(S.done[pb & 1]));
                        if (emit(emit_ctx, S.hdig[pb & 1], count(pb)) != 0) return -1;
                        emitted_prev = true;
                    }
                    CK(cudaEventSynchronize(S.pre_tail_ev));
                    const unsigned done = host.finish();
                    const uint64_t rem_after_two = left - 2ull * kGridUnits;
                    suffix = done > rem_after_two ? unsigned(rem_after_two) : done;
                    gpu_units = n_units - suffix;
                    n_batches = b + 1;
                    const unsigned valid = unsigned(gpu_units - b * kBatchUnits);
                    unsigned rem = valid - 2u * kGridUnits;
                    for (int g = 2; g < kBundle && rem > 0u; ++g) {
                        const unsigned vg = (rem >= kGridUnits) ? kGridUnits : rem;
                        if (run_subgrid(slot, g, vg)) return -1;
                        rem -= vg;
                    }
                    if (digest_batch(dmid, first, valid, slot)) return -1;
                    launched_curr = true;
                } else {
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
        }
        if (b < n_batches && !launched_curr) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1);
            const unsigned valid = count(b);
            if (prepare_batch(sw, first, valid, slot)) return -1;
            if (run_bundle(slot, valid)) return -1;
            if (assist && !b) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }
            if (digest_batch(dmid, first, valid, slot)) return -1;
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
