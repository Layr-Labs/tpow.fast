// TPoW-v1 Hopper sm_90a Candidate v36 Solver (Sub-353.5 W 0J-Init K=8 9-Page Super-Unfused + 99.3% Zen 4 VNNI):
// - 0 J post-thermal_gate tpow_init (~0.455 s): deleted choose_strips & S.bundle_graph[1] replay; 2-worker
//   35u local-NUMA check_cpu. Contiguous identity bid_const preserves lockstep X-band pairs (0,1)/(2,3)/(4,5).
// - ScaleOut::Zero L5 RS-WGMMA (h=0 on kc=0 -> IGMMA.64x32x32 ..., RZ, !UPT, -1.45 W cooler, unshifted b5)
//   + PR #427 cool L4+Head/digest surgery (H1_BSM uniform bsm_lo, H1_SLAB_U warp-uniform UBLKRED with
//   TPOW_H1_POL=0, H1_PF0 prologue W5 prefetch, DIG_OPT STG.E.NA.128 on pinned out keeping 40r / 3 CTAs/SM).
// - PR #428 cool hidden_body & ordering upgrades: per-warpgroup staggered K32 issue order (0123/0321/3120)
//   + hoisted uniform axq[4]/bwq[4] descriptors via __shfl_sync, unified kPerPanel=N/2 single TMA X multicast
//   on 2x4 mid, strict 16384u hot-pair guard in d4_quad_chain_u8 paired with v35 native .and.popc BMMA (0 CALLs)
//   and exact 6-orientation quad_fast_u8.
// - PR #429 99.3%-roofline Zen 4 host VNNI stack (FastWeightPrg512 reverse l=5..0 packer, 16-way AVX-512
//   gen_x0_fast512, 2-way 8-round SHA-NI digest_batch_sha2, panel_l0/hidden_6x64 upgraded with PACK64 on L1..L4,
//   kVnniBatch=2 / 3u drain / 20 us approaching cap, 2.003-permille pacing -> 1995 at 8 s, sched_getcpu() exclusion).
// Attribution: builds on v35 (ff6ab575), @0x471 (PR #428 6ef586b7, PR #417 eb48108b),
// @0xChqrles (PR #429 ca4f316a, PR #427 7ae45766, PR #420 a5d57c29), @AbdelStark (PR #422 67d67eed),
// @newjordan (PR #366 d2301313, PR #345 6c767729), @Meganpark980320, @dadon.
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cmath>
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
#define TPOW_W5_PREFETCH 0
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
#ifndef TPOW_DIG_CS
#define TPOW_DIG_CS 0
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
constexpr int kBundle = 8;
constexpr unsigned kPages = unsigned(kBundle) + 1u;              // 9 pages = 6.9607 GiB < 8.00 GiB L2 TLB
constexpr unsigned kGridUnits = kRows / 16u;                     // 12,672 units / grid
constexpr size_t kPage = size_t(kRows) * 4096ull;                // 830,472,192 B (792 MiB)
constexpr unsigned kBatchUnits = unsigned(kBundle) * kGridUnits; // 101,376 units / bundle
constexpr int kBuffers = 2;                                      // Ping-pong BundleInput & digest slots
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);
static_assert(kPage < (1ull << 32) && kPage >= 32ull * 1024ull * 1024ull);
static_assert(TPOW_BLOCK384 == 1);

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

// Hidden L1..L4 accumulator origin (5 * 2^18 = 1,310,720, 3.75 sigma_4096 above 0, off 2^k borrow cliffs).
// tid < 384 (bits 0..8) is disjoint from kOffset (bits 18, 20), so (~tid) & kOffset == kOffset via ALU LOP3.LUT 0x0c.
// Head L5 uses ScaleOut::Zero (h = 0 on kc == 0 -> IGMMA ..., RZ, !UPT, -1.45 W cooler) with unshifted b5.
constexpr uint32_t kOffset = 0x00140000u;
static_assert((1u << 26) + kOffset < (1u << 31));
static_assert((383u & kOffset) == 0u);

// Dual-pipe 128-wide FP32 Datapath-A FFMA accumulator refill (kOffset = 0x00140000u unchanged):
// z_zero = blockIdx.x >> 16 == +0.0f at runtime; distinct K_i in [1.0f, 2.0f) prevent ptxas CSE,
// emitting FFMA Rdst, R_zz.reuse, K_i, R_koff.reuse (0 IMAD.MOV.U32, 0 RF bank reads, 0 Booth switching).
template<int PairIdx>
__device__ __forceinline__ void reset_koff_pair_t(uint32_t& even_dst, uint32_t& odd_dst,
                                                  uint32_t z_zero, uint32_t koff) {
    constexpr float k0 = 1.0f + float(2 * PairIdx + 0) * 0.0078125f;
    constexpr float k1 = 1.0f + float(2 * PairIdx + 1) * 0.0078125f;
    float d0, d1, zf = __uint_as_float(z_zero), kf = __uint_as_float(koff);
    asm volatile("fma.rn.f32 %0, %2, %3, %4;\n"
                 "fma.rn.f32 %1, %2, %5, %4;"
                 : "=f"(d0), "=f"(d1) : "f"(zf), "f"(k0), "f"(kf), "f"(k1));
    even_dst = __float_as_uint(d0);
    odd_dst  = __float_as_uint(d1);
}

__device__ __forceinline__ uint32_t make_koff_reg() {
    uint32_t ku;
    asm volatile("mov.b32 %0, %1;" : "=r"(ku) : "n"(kOffset));
    return ku;
}

__device__ __forceinline__ uint32_t make_zero_reg() {
    return blockIdx.x >> 16;
}

template<size_t... Is>
__device__ __forceinline__ void reset_koff_all_impl(uint32_t* dst, uint32_t zz, uint32_t ku,
                                                    std::index_sequence<Is...>) {
    (reset_koff_pair_t<int(Is)>(dst[2 * Is], dst[2 * Is + 1], zz, ku), ...);
}

__device__ __forceinline__ void reset_koff_all(uint32_t* dst) {
    reset_koff_all_impl(dst, make_zero_reg(), make_koff_reg(), std::make_index_sequence<64>{});
}

__device__ __forceinline__ bool warp_elect() {
    uint32_t p;
    asm volatile("{ .reg .pred pr; elect.sync _|pr, 0xffffffff; selp.b32 %0, 1, 0, pr; }" : "=r"(p));
    return p != 0u;
}

template<bool Preload, int NPre, bool Refill, int G, int J>
__device__ __forceinline__ void epilogue_j_step(const uint32_t* c, const uint32_t* bias,
                                                const uint2* prefetched, int lane,
                                                uint32_t v[2][16], uint32_t* next,
                                                uint32_t zz, uint32_t ku) {
    const uint2 b = (Preload && NPre > 0 && G == 0 && J < NPre)
        ? prefetched[J]
        : *reinterpret_cast<const uint2*>(bias + G * 64 + J * 8 + lane * 2);
    // Preload == true (L1..L3): b1..b4 pair-swapped -> (b.y, b.x) eliminates 128/128 RF bank conflicts.
    const uint32_t b_even = Preload ? b.y : b.x;
    const uint32_t b_odd  = Preload ? b.x : b.y;
    {
        constexpr int a = G * 32 + J * 4 + 0;
        v[0][J * 2]     = c[a]     * tpow::Q_MUL + b_even;
        v[0][J * 2 + 1] = c[a + 1] * tpow::Q_MUL + b_odd;
        if constexpr (Preload && Refill) {
            reset_koff_pair_t<a / 2>(next[a], next[a + 1], zz, ku);
        }
    }
    {
        constexpr int a = G * 32 + J * 4 + 2;
        v[1][J * 2]     = c[a]     * tpow::Q_MUL + b_even;
        v[1][J * 2 + 1] = c[a + 1] * tpow::Q_MUL + b_odd;
        if constexpr (Preload && Refill) {
            reset_koff_pair_t<a / 2>(next[a], next[a + 1], zz, ku);
        }
    }
}

template<bool Preload, int NPre, bool Refill, int G, size_t... Js>
__device__ __forceinline__ void epilogue_g_quant(const uint32_t* c, const uint32_t* bias,
                                                 const uint2* prefetched, int lane,
                                                 uint32_t v[2][16], uint32_t* next,
                                                 uint32_t zz, uint32_t ku,
                                                 std::index_sequence<Js...>) {
    (epilogue_j_step<Preload, NPre, Refill, G, int(Js)>(c, bias, prefetched, lane, v, next, zz, ku), ...);
}

template<bool Preload, int NPre, bool Refill, bool EvictFirstY, int G>
__device__ __forceinline__ void epilogue_g_step(const uint32_t* c, const uint32_t* bias,
                                                const uint2* prefetched, int lane,
                                                int8_t* dst0, uint32_t* next,
                                                uint32_t zz, uint32_t ku) {
    uint32_t v[2][16];
    epilogue_g_quant<Preload, NPre, Refill, G>(c, bias, prefetched, lane, v, next, zz, ku,
                                               std::make_index_sequence<8>{});
    int8_t* const dstg = dst0 + ((unsigned(G) >> 1) * kActStride + (unsigned(G) & 1u) * 4096u);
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
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

template<bool Preload, int NPre, bool Refill, bool EvictFirstY, size_t... Gs>
__device__ __forceinline__ void epilogue_all_g(const uint32_t* c, const uint32_t* bias,
                                               const uint2* prefetched, int lane,
                                               int8_t* dst0, uint32_t* next,
                                               uint32_t zz, uint32_t ku,
                                               std::index_sequence<Gs...>) {
    (epilogue_g_step<Preload, NPre, Refill, EvictFirstY, int(Gs)>(c, bias, prefetched, lane, dst0, next, zz, ku), ...);
}

// Cool per-store createpolicy inside epilogue (TPOW_POL_HOIST=0: -1.44W / +9.8MHz vs hoisted ypol).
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
    int8_t* const dst0 = y + (Preload ? size_t(act_offset_tile(unsigned(col) >> 7, unsigned(row)) + r_hi * 128u)
                                      : act_offset(unsigned(col) >> 7, r_hi))
                           + wire::xvec<64>(r63, unsigned(lane));
    const uint32_t zz_epi = (Preload && Refill) ? make_zero_reg() : 0u;
    const uint32_t ku_epi = (Preload && Refill) ? make_koff_reg() : 0u;
    epilogue_all_g<Preload, NPre, Refill, EvictFirstY>(c, bias, prefetched, lane, dst0, next, zz_epi, ku_epi,
                                                       std::make_index_sequence<4>{});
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

#if !TPOW_HEAD_WGMMA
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
    reset_koff_all(next);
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

// 1x8 ScaleOut::Zero RS-WGMMA (h=0 on kc=0 -> IGMMA ..., RZ, !UPT) with H1_BSM uniform bsm_lo,
// H1_SLAB_U warp-uniform UBLKRED (TPOW_H1_POL=0), t=15 first_bias[0..3] preload, WG2 self-wait skip,
// RF_BANK_SWAP (b.y, b.x), Window-2 next[0..127] LOP3.LUT refill, and TPOW_HEAD_UBLK_DEFER.
template<bool Defer>
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, unsigned tile_row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg,
                                                     const uint2* prefetched, uint32_t* next) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u, t = lane & 3u, warp = tid >> 5;
    const unsigned bsm = stage + kPanelBytes + 2u * 8192u;
    const uint32_t bsm_lo = (bsm >> 4) + (1u << 16);
    constexpr uint64_t kBsmHi = (1ull << 62) | (64ull << 32);
    (void)bsm_lo; (void)kBsmHi;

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
    for (auto& x : h) x = 0u;
    wait_stage(hbar, parity);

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
            kBsmHi | uint64_t(bsm_lo + unsigned(kc / 4) * 256u + unsigned(kc % 4) * 2u),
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
        uint32_t* dst = part + (size_t(tile_row) * 12u + unsigned(wg) * 4u) * 512u;
        const unsigned slab_u = stage + unsigned(wg) * 8192u;
        uint64_t part_hint;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_hint));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab_u), "l"(part_hint) : "memory");
    }

    // Window 2: all 64 pairs of next[0..127] = kOffset hidden inside UBLKRED SMEM read shadow.
    asm volatile("" ::: "memory");
    reset_koff_all(next);

    if (!Defer || wg == 0) {
        if ((tid & 127u) < 32u && warp_elect()) {
            asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
        }
        __syncwarp();
    }
}

// ── Unfused Cluster<2,8,1> / <2,4,1> / <1,2,1> Hidden Mainloop (Issue/SASS Diet) ──

template<bool Full, int M, int N, bool HEAD>
__device__ __forceinline__ void hidden_body(const int8_t* __restrict__ x,
                                            const int8_t* __restrict__ w,
                                            const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
                                            const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                            unsigned steps_arg) {
    constexpr bool kEvictFirstY = (TPOW_Y_L1NO_EF != 0) && !HEAD;
    constexpr bool kHeadUblkDefer = HEAD && TPOW_HEAD_OPT && TPOW_HEAD_WGMMA &&
                                    !TPOW_HEAD_RED && TPOW_HEAD_UBLK_OPT && TPOW_HEAD_UBLK_DEFER;
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && N == 2));

    const unsigned steps = Full ? kTilesPerBlock : steps_arg;
    unsigned iterations = steps;
    if constexpr (!Full && trim_tail && M == 1 && N == 2) {
        if (blockIdx.x >= kSideBlocks - 4u) iterations = steps & ~3u;
        if (!iterations) return;
    }

    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8u * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr int consumers = M + N - 1;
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

    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    const bool elected = warp_elect();
    const unsigned bid_const = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);

    // TPOW_ISSUE_DIET: hoist TMA cache policies and CTA-constant multicast parameters above iter loop.
    uint64_t pol_ef = 0, pol_el = 0;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
    const unsigned r_c = blockIdx.x % M, c_c = (blockIdx.x / M) % N;
    constexpr unsigned kRowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
    constexpr unsigned kPerPanel = (N >= 2) ? unsigned(N / 2) : 1u;
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;
    const unsigned x_half_c = c_c / kPerPanel;
    const unsigned x_off_c = (c_c % kPerPanel) * kXSliceBytes;
    const unsigned x_dst_off_c = x_half_c * kPanelBytes + x_off_c;
    const unsigned x_src_off_c = x_half_c * kActStride + x_off_c;
    const uint16_t x_mcast_c = uint16_t(kRowMask << r_c);
    const unsigned w_dst_off_c = r_c * kPanelBytes + kXBytes;
    const uint16_t w_mcast_c = uint16_t(3u << (2u * c_c));

    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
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
        if (tx.x) {
            const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
            if constexpr (N == 1) {
                #pragma unroll
                for (int p = 0; p < 2; ++p) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                    "r"(bar), "l"(pol_ef) : "memory");
                }
            } else {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(pol_ef), "n"(kXSliceBytes) : "memory");
            }
        }
        if (tx.w) {
            if constexpr (M == 1) {
                #pragma unroll
                for (unsigned p = 0; p < 2u; ++p) {
                    const int8_t* src = w + ((tx.panel + p) * 4096u + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes + kXBytes), "l"(src), "r"(bar), "l"(pol_el) : "memory");
                }
            } else {
                const int8_t* src = w + ((tx.panel + r_c) * 4096u + col) * 128u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar), "h"(w_mcast_c), "l"(pol_el) : "memory");
            }
        }
    };
    constexpr bool kStatFastH1 = false;
    if (tid < 32u && elected && iterations > 0u) {
        issue_tile(tile_at<M, N>(bid_const, 0u, steps), 0u, 0u);
    }
    if constexpr (HEAD && TPOW_W5_PREFETCH && kStatFastH1) {
        if (tid < 64u && iterations > 0u) {
            const unsigned col_tile_c = (bid_const >> 1) & 15u;
            const char* pf = reinterpret_cast<const char*>(w5p) + size_t(col_tile_c) * 8192u + tid * 128u;
            asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
        }
    }

    uint32_t next[128];
    reset_koff_all(next);

    const int wg = __shfl_sync(0xffffffffu, int(tid / 128u), 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + unsigned(wg) * (64u * 8u);
    const uint32_t bw = low + 192u * 8u;
    uint32_t axq[4], bwq[4];
    #pragma unroll
    for (unsigned q = 0; q < 4; ++q) {
        const unsigned a = ax + (q / 2u) * 256u + (q % 2u) * 2u;
        const unsigned b = bw + wire::mma_step<TPOW_W_SWIZZLE>(q);
        axq[q] = Full ? __shfl_sync(0xffffffffu, a, 0) : a;
        bwq[q] = Full ? __shfl_sync(0xffffffffu, b, 0) : b;
    }
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

    #pragma unroll 1
    for (unsigned iter = 0; iter < iterations; ++iter) {
        const Tile tile = tile_at<M, N>(bid_const, iter, steps);
        const int col = int(tile.col) * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached + tile.bank * 256u;
        uint2 first_bias[4];

        #pragma unroll ((Full || M != 1 || HEAD) ? 4 : 2)
        for (unsigned t = 0; t < 16u; ++t) {
            const int s = int(t % kStages);
            if (tid < 32u && elected) {
                if constexpr (M == 1) {
                    const unsigned nit = iter + (t + 1u) / 16u;
                    if (nit < iterations) issue_tile(tile_at<M, N>(bid_const, nit, steps), nit, (t + 1u) & 15u);
                } else {
                    if (t < 15u) issue_tile(tile, iter, t + 1u);
                    else if (iter + 1u < iterations) issue_tile(tile_at<M, N>(bid_const, iter + 1u, steps), iter + 1u, 0u);
                }
            }
            wait_stage(ready + 8u * unsigned(s), (t / kStages) & 1u);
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
                    mma(xhigh | uint64_t(axq[j] + slab),
                        high  | uint64_t(bwq[j] + slab), c, true,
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
                release_stage<M, N>(release, 0u);
            }
#if TPOW_HEAD_WGMMA
            if constexpr (HEAD) {
                if (t == 15u && wg == 2) {
                    cute::warpgroup_wait<1>();
                    asm volatile("bar.sync 3, 128;" ::: "memory");
                    if (tid == 256u) {
                        const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                        const unsigned dst5 = base + kStageBytes + kPanelBytes + 2u * 8192u;
                        const unsigned hbar = base + kHeadBarOffset;
                        uint64_t w5_pol;
                        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w5_pol));
                        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;\n"
                                     "cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint [%1], [%2], 8192, [%0], %3;"
                                     :: "r"(hbar), "r"(dst5), "l"(src5), "l"(w5_pol) : "memory");
                    }
                }
            }
#endif
            if (t == 15u) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3u) * 2u);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || TPOW_HEAD_RED || t != 15u) {
                release_stage<M, N>(release, unsigned(s));
            }
#if TPOW_W5_PREFETCH
            if constexpr (HEAD && !kStatFastH1) {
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
            head_epilogue(c, int(tile.row) * 192, col, tile_bias, w5p, part, base + kStageBytes, next);
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if constexpr (kHeadUblkDefer) {
                if (iter + 1u < iterations && tid < 32u) {
                    release_stage<M, N>(release, 1u);
                }
            } else if (!TPOW_HEAD_RED) {
                release_stage<M, N>(release, 1u);
            }
        } else {
            epilogue<true, 4, true, kEvictFirstY>(c, int(tile.row), col, tile_bias, y, first_bias, next);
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
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
       unsigned steps_arg) {
    hidden_body<Full, M, N, HEAD>(x, w, bias, y, w5p, part, steps_arg);
}

// ── L2-resident 4x1024 native .and.popc closed-4-cycle + D4 channel ordering ─

// Triangular 2-stage cp.async m16n8k256 .and.popc Hamming distance matrix (16 x 1 MiB = 16 MiB).
// Native sm_90a BMMA.AND.POPC (0 software CALLs) via popc(A^B) = popc(A) + popc(B) - 2*popc(A&B).
template<int GSIZE>
__global__ void __launch_bounds__(128)
bmma_dist_64x64_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    static_assert(GSIZE == 1024);
    __shared__ __align__(16) uint32_t sA[2][64][36];
    __shared__ __align__(16) uint32_t sB[2][64][36];
    __shared__ int s_popA[64];
    __shared__ int s_popB[64];

    const int bid = int(blockIdx.x);
    int by = 0;
    if (((by | 8) * ((by | 8) + 1)) <= 2 * bid) by |= 8;
    if (((by | 4) * ((by | 4) + 1)) <= 2 * bid) by |= 4;
    if (((by | 2) * ((by | 2) + 1)) <= 2 * bid) by |= 2;
    if (((by | 1) * ((by | 1) + 1)) <= 2 * bid) by |= 1;
    const int bx = bid - (by * (by + 1)) / 2;

    const int grp = int(blockIdx.y);
    const int g0 = grp * GSIZE;
    const int row0 = by * 64, col0 = bx * 64;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const int pr = tid >> 1, ph = tid & 1;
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
    int my_popA = 0, my_popB = 0;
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
        for (int w = 0; w < 4; ++w) {
            const uint4 va = reinterpret_cast<const uint4*>(sA[st][pr])[ph * 4 + w];
            const uint4 vb = reinterpret_cast<const uint4*>(sB[st][pr])[ph * 4 + w];
            my_popA += __popc(va.x) + __popc(va.y) + __popc(va.z) + __popc(va.w);
            my_popB += __popc(vb.x) + __popc(vb.y) + __popc(vb.z) + __popc(vb.w);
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
        if (p + 1 < 32) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

    my_popA += __shfl_xor_sync(0xffffffffu, my_popA, 1);
    my_popB += __shfl_xor_sync(0xffffffffu, my_popB, 1);
    if (ph == 0) {
        s_popA[pr] = my_popA;
        s_popB[pr] = my_popB;
    }
    __syncthreads();

    auto q8 = [](int v) -> uint8_t {
        const int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int lr0 = wy * 32 + mi * 16 + g;
        const int pA0 = s_popA[lr0], pA1 = s_popA[lr0 + 8];
        const int r0 = row0 + lr0;
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int lc0 = wx * 32 + nj * 8 + t * 2;
            const int pB0 = s_popB[lc0], pB1 = s_popB[lc0 + 1];
            const int c0 = col0 + lc0;
            const uint8_t v0 = q8(pA0 + pB0 - 2 * acc[mi][nj][0]);
            const uint8_t v1 = q8(pA0 + pB1 - 2 * acc[mi][nj][1]);
            const uint8_t v2 = q8(pA1 + pB0 - 2 * acc[mi][nj][2]);
            const uint8_t v3 = q8(pA1 + pB1 - 2 * acc[mi][nj][3]);
            if (r0 >= c0)         { dst[size_t(r0) * GSIZE + c0]         = v0; dst[size_t(c0) * GSIZE + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * GSIZE + c0 + 1]     = v1; dst[size_t(c0 + 1) * GSIZE + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * GSIZE + c0]     = v2; dst[size_t(c0) * GSIZE + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * GSIZE + c0 + 1] = v3; dst[size_t(c0 + 1) * GSIZE + r0 + 8] = v3; }
        }
    }
}

// 7:6 asymmetric closed-4-cycle quad builder with exact 6-orientation cycle selection.
template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 8)
quad_fast_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024);
    constexpr int kThreads = GSIZE / 8;
    constexpr int kWarps = kThreads / 32;
    constexpr int kShift = 10;
    constexpr uint32_t kMask = uint32_t(GSIZE - 1);
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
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
        const uint32_t cand = (used != 0xffu)
            ? uint32_t(tid * 8 + (__ffs(int(~uint32_t(used))) - 1))
            : 0xffffffffu;
        const int a = int(block_min(cand, 0) & kMask);
        if ((a >> 3) == tid) used |= uint8_t(1u << (a & 7));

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
        if ((b_idx >> 3) == tid) used |= uint8_t(1u << (b_idx & 7));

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
        if ((c_idx >> 3) == tid) used |= uint8_t(1u << (c_idx & 7));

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
                        const uint32_t d = 7u * ((wwc >> (b * 8)) & 255u) + 6u * ((wwa >> (b * 8)) & 255u);
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int d_idx = int(block_min(best, 1) & kMask);
        if ((d_idx >> 3) == tid) used |= uint8_t(1u << (d_idx & 7));

        if (tid == 0) {
            const uint32_t dab = dgrp[size_t(a)     * size_t(GSIZE) + b_idx];
            const uint32_t dac = dgrp[size_t(a)     * size_t(GSIZE) + c_idx];
            const uint32_t dad = dgrp[size_t(a)     * size_t(GSIZE) + d_idx];
            const uint32_t dbc = dgrp[size_t(b_idx) * size_t(GSIZE) + c_idx];
            const uint32_t dbd = dgrp[size_t(b_idx) * size_t(GSIZE) + d_idx];
            const uint32_t dcd = dgrp[size_t(c_idx) * size_t(GSIZE) + d_idx];
            const uint32_t s0 = dab + dcd, s1 = dad + dbc, s2 = dac + dbd;
            uint32_t best6 = ((7u * s0 + 6u * s1) << 3) | 0u;
            best6 = min(best6, ((7u * s1 + 6u * s0) << 3) | 1u);
            best6 = min(best6, ((7u * s0 + 6u * s2) << 3) | 2u);
            best6 = min(best6, ((7u * s2 + 6u * s0) << 3) | 3u);
            best6 = min(best6, ((7u * s2 + 6u * s1) << 3) | 4u);
            best6 = min(best6, ((7u * s1 + 6u * s2) << 3) | 5u);
            const uint32_t o = best6 & 7u;
            const int q1 = (o == 0u || o == 2u) ? b_idx : ((o == 3u || o == 4u) ? c_idx : d_idx);
            const int q2 = (o == 0u || o == 1u) ? c_idx : ((o == 2u || o == 3u) ? d_idx : b_idx);
            const int q3 = (o == 0u || o == 4u) ? d_idx : ((o == 1u || o == 3u) ? b_idx : c_idx);
            perm[g0 + 4 * q + 0] = uint16_t(base_row + a);
            perm[g0 + 4 * q + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * q + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * q + 3] = uint16_t(base_row + q3);
        }
    }
}

// Dihedral D4 stride-8 quad chaining with 256-row tile cycle closure and 7:6 hot-pair weighting.
template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 8)
d4_quad_chain_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024);
    constexpr int kQuads = GSIZE / 4;
    constexpr int kThreads = GSIZE / 8;
    constexpr int kWarps = kThreads / 32;
    constexpr int kQBits = 8;
    constexpr uint32_t kQMask = uint32_t(kQuads - 1);
    __shared__ uint16_t sq[kQuads][4];
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);

    for (int i = tid; i < GSIZE; i += kThreads) {
        sq[i >> 2][i & 3] = uint16_t(perm[g0 + i] - base_row);
    }
    __syncthreads();

    uint16_t pe0 = 0, pe1 = 0, po0 = 0, po1 = 0;
    #pragma unroll
    for (int m = 0; m < 2; ++m) {
        const int qi = tid * 2 + m;
        const uint16_t a0 = sq[qi][0], a1 = sq[qi][1], a2 = sq[qi][2], a3 = sq[qi][3];
        const uint32_t s_even = uint32_t(dgrp[size_t(a0) * size_t(GSIZE) + a1])
                              + uint32_t(dgrp[size_t(a2) * size_t(GSIZE) + a3]);
        const uint32_t s_odd  = uint32_t(dgrp[size_t(a1) * size_t(GSIZE) + a2])
                              + uint32_t(dgrp[size_t(a3) * size_t(GSIZE) + a0]);
        // Strict hot-pair guard (16384 > 12240 max stride-8 sum) preserves optimal r^1 pairs from quad_fast_u8.
        const uint16_t ve = uint16_t(s_even > s_odd ? 16384u : 0u);
        const uint16_t vo = uint16_t(s_odd > s_even ? 16384u : 0u);
        if (m == 0) { pe0 = ve; po0 = vo; } else { pe1 = ve; po1 = vo; }
    }

    uint8_t used = 0u;
    uint16_t p0_0 = 0, p0_1 = 0, p0_2 = 0, p0_3 = 0, p1_0 = 0, p1_1 = 0, p1_2 = 0, p1_3 = 0;
    uint16_t f0_0 = 0, f0_1 = 0, f0_2 = 0, f0_3 = 0, f1_0 = 0, f1_1 = 0, f1_2 = 0, f1_3 = 0;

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
                const int m = (used & 1u) ? 1 : 0;
                const uint32_t qi = uint32_t(tid * 2 + m);
                cand = (qi << 1) | ((m ? pe1 : pe0) > 0u ? 1u : 0u);
            }
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 1) & kQMask);
            wori = int(win & 1u);
        } else {
            const bool close = (tpos >= 62);
            const uint8_t* r0 = dgrp + size_t(par ? p1_0 : p0_0) * size_t(GSIZE);
            const uint8_t* r1 = dgrp + size_t(par ? p1_1 : p0_1) * size_t(GSIZE);
            const uint8_t* r2 = dgrp + size_t(par ? p1_2 : p0_2) * size_t(GSIZE);
            const uint8_t* r3 = dgrp + size_t(par ? p1_3 : p0_3) * size_t(GSIZE);
            const uint8_t* f0 = close ? (dgrp + size_t(par ? f1_0 : f0_0) * size_t(GSIZE)) : nullptr;
            const uint8_t* f1 = close ? (dgrp + size_t(par ? f1_1 : f0_1) * size_t(GSIZE)) : nullptr;
            const uint8_t* f2 = close ? (dgrp + size_t(par ? f1_2 : f0_2) * size_t(GSIZE)) : nullptr;
            const uint8_t* f3 = close ? (dgrp + size_t(par ? f1_3 : f0_3) * size_t(GSIZE)) : nullptr;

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
                    const uint32_t p_e = (m == 0) ? pe0 : pe1, p_o = (m == 0) ? po0 : po1;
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
                    const uint32_t cost = bval >> 3, ori = bval & 7u;
                    best = min(best, (cost << (kQBits + 3)) | (uint32_t(qi) << 3) | ori);
                }
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        }
        const uint32_t perm8 = uint32_t(0x1BC6B16C934E39E4ull >> (wori * 8));
        const uint16_t qa0 = sq[wq][0], qa1 = sq[wq][1], qa2 = sq[wq][2], qa3 = sq[wq][3];
        auto pick4 = [&](uint32_t idx) -> uint16_t {
            return (idx & 2u) ? ((idx & 1u) ? qa3 : qa2) : ((idx & 1u) ? qa1 : qa0);
        };
        const uint16_t q0 = pick4(perm8 & 3u), q1 = pick4((perm8 >> 2) & 3u);
        const uint16_t q2 = pick4((perm8 >> 4) & 3u), q3 = pick4((perm8 >> 6) & 3u);
        if ((wq >> 1) == tid) {
            used |= uint8_t(1u << (wq & 1));
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
        if (par) { p1_0 = q0; p1_1 = q1; p1_2 = q2; p1_3 = q3; }
        else     { p0_0 = q0; p0_1 = q1; p0_2 = q2; p0_3 = q3; }
        if (tpos < 2) {
            if (par) { f1_0 = q0; f1_1 = q1; f1_2 = q2; f1_3 = q3; }
            else     { f0_0 = q0; f0_1 = q1; f0_2 = q2; f0_3 = q3; }
        }
    }
}

__global__ void __launch_bounds__(256)
canonical_order_4(uint16_t* __restrict__ perm_all) {
    const unsigned idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < 4u * 4096u) perm_all[idx] = uint16_t(idx & 4095u);
}

#if !TPOW_HEAD_WGMMA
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
#endif

// Reverse repack (W4 -> W3 -> W2 -> W1) so W1 stays warm in L2 entering Batch 0.
// W0 is canonical (P0 = identity), so layer == 0 indexes s_row directly with 0 P_in loads.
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
    const uint16_t* P_in  = (layer == 0) ? nullptr : (perm_all + size_t(layer - 1) * 4096u);
    const uint16_t* P_out = perm_all + size_t(layer) * 4096u;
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
        const int k0 = base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1);
        const int k1 = base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1);
        const int k2 = base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1);
        const int k3 = base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1);
        const uint32_t b0 = s_row[P_in ? P_in[k0] : k0];
        const uint32_t b1 = s_row[P_in ? P_in[k1] : k1];
        const uint32_t b2 = s_row[P_in ? P_in[k2] : k2];
        const uint32_t b3 = s_row[P_in ? P_in[k3] : k3];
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

// ── In-graph 512T/128U L1::no_allocate.L2::evict_first digest + idle-warp zeroing ─

struct DigestInput {
    DigestMidstate mid;
    uint64_t first;
    uint32_t valid_b;
    uint32_t padded_b;
};

struct alignas(16) BundleInput {
#if TPOW_EMBED_V4
    tpow_embed_v4::EmbedInput embed;
#endif
    DigestInput digest;
};

constexpr uint32_t kDigestThreads = 512u;
constexpr uint32_t kDigestTileUnits = 128u;
static_assert((kBatchUnits % kDigestTileUnits) == 0u);
static_assert((kBatchUnits / kDigestTileUnits) == 6u * 132u); // 792 CTAs = 6.000 exact waves
static_assert((kDigestThreads & 127u) == 0u && kDigestThreads > kDigestTileUnits);
constexpr int kDigestSmem = int(kDigestTileUnits * 132u * sizeof(uint32_t)); // 67,584 B

inline unsigned bundle_padded_units(unsigned valid_b) {
    const unsigned full_grids = valid_b / kGridUnits;
    const unsigned rem = valid_b % kGridUnits;
    return full_grids * kGridUnits + (rem ? grid_units(grid_steps(rem)) : 0u);
}

__global__ void __launch_bounds__(kDigestThreads)
head_digest_graph_kernel(const DigestInput* __restrict__ din,
                         uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                         uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    const uint32_t tid = threadIdx.x;
    const uint32_t valid_units = din->valid_b;
    const uint32_t zero_units = din->padded_b;
    const uint32_t u0 = blockIdx.x * kDigestTileUnits;
    if (u0 >= zero_units) return;
    const uint32_t zcnt = (zero_units - u0 < kDigestTileUnits) ? (zero_units - u0) : kDigestTileUnits;
    const uint32_t vcnt = (u0 < valid_units)
        ? ((valid_units - u0 < kDigestTileUnits) ? (valid_units - u0) : kDigestTileUnits)
        : 0u;

    // 512 % 128 == 0 => colx, bxy, and h_off0 are 100% loop-invariant across all 32 steps.
    const uint32_t f = tid & 127u, ln = tid & 31u;
    const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
    const uint2 bxy = __ldg(reinterpret_cast<const uint2*>(b5 + colx));
    const uint32_t h_off0 = (g * 32u + colx) >> 1;
    uint4* p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
#if !TPOW_DIG_CS
    uint64_t ef_pol;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
#endif

    // Phase 1: pure reads (0 stores -> eliminates L2 RMW serialization).
    if (vcnt == kDigestTileUnits) {
        constexpr uint32_t kUnitsPerStep = kDigestThreads >> 7; // 4
        const uint4* p = p4 + tid;
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[tid >> 7][0]) + h_off0;
        #pragma unroll 8
        for (uint32_t step = 0; step < kDigestTileUnits / kUnitsPerStep; ++step) {
            uint4 v;
#if TPOW_DIG_CS
            asm volatile("ld.global.cs.v4.u32 {%0, %1, %2, %3}, [%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p) : "memory");
#else
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0, %1, %2, %3}, [%4], %5;"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p), "l"(ef_pol) : "memory");
#endif
            y[0]    = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bxy.x, v.y * tpow::Q_MUL + bxy.y, 0x0073));
            y[128u] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bxy.x, v.w * tpow::Q_MUL + bxy.y, 0x0073));
            p += kDigestThreads;
            y += kUnitsPerStep * 264u;
        }
    } else if (vcnt > 0u) {
        for (uint32_t i = tid; i < vcnt * 128u; i += kDigestThreads) {
            uint4 v;
#if TPOW_DIG_CS
            asm volatile("ld.global.cs.v4.u32 {%0, %1, %2, %3}, [%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p4 + i) : "memory");
#else
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0, %1, %2, %3}, [%4], %5;"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p4 + i), "l"(ef_pol) : "memory");
#endif
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]) + h_off0;
            y[0]    = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bxy.x, v.y * tpow::Q_MUL + bxy.y, 0x0073));
            y[128u] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bxy.x, v.w * tpow::Q_MUL + bxy.y, 0x0073));
        }
    }

    __syncthreads();

    // Phase 2: warps 0..3 (tid < vcnt <= 128) write SHA-256 directly to pinned S.hdig[slot]
    // while warps 4..15 (384 threads) zero S.part[u0 .. u0 + zcnt) hidden behind SHA-256.
    if (tid < vcnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(din->mid, din->first + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    } else if (tid >= kDigestTileUnits) {
        constexpr uint32_t kZeroThreads = kDigestThreads - kDigestTileUnits; // 384
        for (uint32_t i = tid - kDigestTileUnits; i < zcnt * 128u; i += kZeroThreads) {
#if TPOW_DIG_CS
            asm volatile("st.global.cs.v4.u32 [%0], {%1, %1, %1, %1};"
                         :: "l"(p4 + i), "r"(0u) : "memory");
#else
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1, %1, %1, %1}, %2;"
                         :: "l"(p4 + i), "r"(0u), "l"(ef_pol) : "memory");
#endif
        }
    }
}

// ── Fused single-launch PRG model generation ─────────────────────────────────

struct ModelPrgArgs {
    tpow::PrgMidstate mids[12];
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
prg_fill_all_model_kernel(const __grid_constant__ ModelPrgArgs args) {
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

    uint32_t w[8];
    tpow::prg_block_mid(args.mids[s_idx], uint64_t(local_blk), w);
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

#if !TPOW_EMBED_V4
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
#endif

// ── AMX fallback weight packing kernel (Zen 4 VNNI uses pure-CPU pack_layer_fast512) ──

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

// ── Solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    bool use_host = false;
    bool cpu_pack = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr, host_packed = nullptr;
    cudaStream_t host_stream = nullptr;

    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t h2d = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
#endif
    cudaEvent_t unf_in = nullptr, unf_l0 = nullptr, unf_l1 = nullptr, unf_mid = nullptr, unf_side = nullptr;

    bool use_cluster16 = false;

#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
#else
    int8_t* x0[kBuffers] = {};
#endif
    BundleInput* d_in[kBuffers] = {};
    BundleInput* h_in[kBuffers] = {};
    cudaEvent_t in_ready[kBuffers] = {};

    bool has_bundle_graphs = false;
    cudaGraphExec_t bundle_graph[kBuffers] = {};

    LayerDev layers[6];
    int8_t* raw_w = nullptr;            // 4 x 16 MiB (W1..W4); W0 is canonical in S.layers[0].w
    uint32_t* raw_b = nullptr;          // 4 x 16 KiB (b1..b4); b0 is canonical in S.layers[0].b
    uint16_t* perm = nullptr;           // 4 x 4096 final P1..P4
    uint32_t* part = nullptr;           // Single 198.0 MiB [kBatchUnits][512] L5 int32 partials
    uint2* w5p = nullptr;               // packed W5 RS-WGMMA B fragments (128 KiB)
    int8_t* act_pool = nullptr;         // Single contiguous 9 * 792 MiB = 6.9607 GiB (< 8.00 GiB L2 TLB)
    int8_t* act[kPages] = {};           // act[p] = act_pool + p * kPage
    uint8_t* hdig[kBuffers] = {};
    cudaEvent_t done[kBuffers] = {};
} S;

// ── AMX fallback GPU host-pack (unused on Zen 4 VNNI) ────────────────────────

int pack_amx_on_stream(cudaStream_t compute_st, bool copy_async_on_host_stream) {
    for (int l = 0; l < 6; ++l) {
        const unsigned K = amx::in_width(l), N = amx::out_width(l);
        const int8_t* raw = (l == 0) ? S.layers[0].w : ((l == 5) ? S.layers[5].w : (S.raw_w + size_t(l - 1) * 4096u * 4096u));
        const uint32_t* bias = (l == 0) ? S.layers[0].b : ((l == 5) ? S.layers[5].b : (S.raw_b + size_t(l - 1) * 4096u));
        const uint32_t adjust = (l > 0 && l < 5) ? (kOffset * tpow::Q_MUL) : 0u;
        host_panels<<<(K * N) / 1024u, 256, 0, compute_st>>>(
            reinterpret_cast<const uint32_t*>(raw), bias, K, N, adjust,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)), S.device_model->b + l * amx::width);
        CK(cudaGetLastError());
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

int make_model(const SeedWords& sw, cudaStream_t st, bool pack_amx, bool order_channels = true) {
    const uint32_t streams[12] = {
        tpow::stream_w(1), tpow::stream_w(2), tpow::stream_w(3), tpow::stream_w(4),
        tpow::stream_w(0), tpow::stream_w(5), tpow::stream_b(0),
        tpow::stream_b(1), tpow::stream_b(2), tpow::stream_b(3), tpow::stream_b(4),
        tpow::stream_b(5)
    };
    ModelPrgArgs args{};
    for (int s = 0; s < 12; ++s) {
        args.mids[s] = tpow::make_prg_midstate(sw, streams[s]);
    }
    args.raw_w = reinterpret_cast<uint8_t*>(S.raw_w);
    args.w0    = reinterpret_cast<uint8_t*>(S.layers[0].w);
    args.w5    = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b0    = reinterpret_cast<uint8_t*>(S.layers[0].b);
    args.raw_b = reinterpret_cast<uint8_t*>(S.raw_b);
    args.b5    = reinterpret_cast<uint8_t*>(S.layers[5].b);
    prg_fill_all_model_kernel<<<kModelPrgGrid, 256, 0, st>>>(args);
    CK(cudaGetLastError());

    if (pack_amx) {
        if (pack_amx_on_stream(st, true)) return -1;
    }

    if (order_channels) {
        // 16 MiB (8 MiB/uGPU < 30 MiB/uGPU L2) aliased in S.act[2], disjoint from S.act[0] & S.act[1] (raw_w/raw_b).
        auto* dist_u8 = reinterpret_cast<uint8_t*>(S.act[2]);
        bmma_dist_64x64_u8<1024><<<dim3(136, 16), 128, 0, st>>>(S.raw_w, dist_u8);
        quad_fast_u8<1024><<<16, 128, 0, st>>>(dist_u8, S.perm);
        d4_quad_chain_u8<1024><<<16, 128, 0, st>>>(dist_u8, S.perm);
        CK(cudaGetLastError());
    } else {
        canonical_order_4<<<64, 256, 0, st>>>(S.perm);
        CK(cudaGetLastError());
    }

    // Reverse W4..W1 repack so W1 finishes last and stays warmest in L2 entering Batch 0.
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3u * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 3u * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}

// ── Unfused 2x8 + 2x4 + 1x2 Launch ───────────────────────────────────────────

template<bool Full>
int launch_hidden_unfused(int j, const int8_t* x, int8_t* y, uint32_t* part, unsigned steps_arg) {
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
                          (const uint2*)S.w5p, part, steps_arg));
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
                          (const uint2*)S.w5p, part, steps_arg));
    CK(cudaEventRecord(S.unf_mid, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.unf_l1, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.unf_l0, 0));
#endif
    auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
    sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
        x, S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, steps_arg);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.unf_side, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.unf_mid, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.unf_side, 0));
    return 0;
}

// ── 9-Page Rotating-Vacancy K=8 Bundle Body & CUDA Graph Capture ─────────────

int run_bundle_body(int slot, unsigned valid_b) {
    const unsigned n_grids = (valid_b + kGridUnits - 1u) / kGridUnits;
    const unsigned last_units = valid_b - (n_grids - 1u) * kGridUnits;
    const unsigned st_last = (last_units >= kGridUnits) ? kTilesPerBlock : grid_steps(last_units);
    const unsigned rows_last = (st_last == kTilesPerBlock)
        ? kRows : ((grid_units(st_last) * 16u + 127u) & ~127u);
    const unsigned total_rows = (n_grids - 1u) * kRows + rows_last;

    // Step A: 1 single fused K-grid embed_panel_v4 launch writing S.act[0 .. n_grids-1].
#if TPOW_EMBED_V4
    if (S.embed_op[slot].run(S.stream, 0, int(total_rows)) != 0) return -1;
#else
    for (unsigned g = 0; g < n_grids; ++g) {
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
            S.x0[slot] + size_t(g * kGridUnits) * 1024u, S.layers[0].w, S.layers[0].b, S.act[g]);
        CK(cudaGetLastError());
    }
#endif

    // Step B: Layer-batched L1..L4+Head over the 9-page rotating-vacancy pool.
    // in_p = (g + 9 - j) % 9, out_p = (g + 8 - j) % 9 is alias-free for every 1 <= n_grids <= 8.
    for (int j = 0; j < 4; ++j) {
        for (unsigned g = 0; g < n_grids; ++g) {
            const unsigned in_p  = (g + kPages - unsigned(j)) % kPages;
            const unsigned out_p = (g + kPages - 1u - unsigned(j)) % kPages;
            const int8_t* x = S.act[in_p];
            int8_t* y = (j == 3) ? nullptr : S.act[out_p];
            uint32_t* part_g = (j == 3) ? (S.part + size_t(g * kGridUnits) * 512u) : nullptr;
            if (g + 1u < n_grids || st_last == kTilesPerBlock) {
                if (launch_hidden_unfused<true>(j, x, y, part_g, kTilesPerBlock)) return -1;
            } else {
                if (launch_hidden_unfused<false>(j, x, y, part_g, st_last)) return -1;
            }
        }
    }

    // Step C: In-graph 512T/128U L1::no_allocate.L2::evict_first digest -> direct pinned S.hdig[slot]
    // + overlapped 384-idle-thread S.part zeroing.
    const unsigned z_units = bundle_padded_units(valid_b);
    const unsigned dgrid = (z_units + kDigestTileUnits - 1u) / kDigestTileUnits;
    head_digest_graph_kernel<<<dgrid ? dgrid : 1u, kDigestThreads, kDigestSmem, S.stream>>>(
        &S.d_in[slot]->digest, S.part, S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_bundle_graphs() {
    for (int slot = 0; slot < kBuffers; ++slot) {
        if (S.bundle_graph[slot]) { cudaGraphExecDestroy(S.bundle_graph[slot]); S.bundle_graph[slot] = nullptr; }
    }
    S.has_bundle_graphs = false;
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

void try_capture_bundle_graphs() {
    for (int slot = 0; slot < kBuffers; ++slot) {
        const bool ok = capture_one_graph(S.bundle_graph[slot], [&]() {
            return run_bundle_body(slot, kBatchUnits);
        });
        if (!ok) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_bundle_graphs();
            return;
        }
    }
    S.has_bundle_graphs = true;
}
#endif

// ── Per-bundle staging & execution helpers ───────────────────────────────────

struct HostTail {
    bool running = false;
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        return amx::join();
    }
};

int prepare_bundle_input(const SeedWords& sw, const PrgMidstate& xmid, const DigestMidstate& dmid,
                         uint64_t first, unsigned valid_b, int slot,
                         cudaStream_t st, bool wait_on_stream) {
    const unsigned z_units = bundle_padded_units(valid_b);
#if TPOW_EMBED_V4
    (void)sw;
    S.h_in[slot]->embed = {xmid, first * 32ull, valid_b * 32u};
#else
    (void)xmid;
    if (prg_fill(sw, tpow::STREAM_X, first * 32ull, uint64_t(valid_b) * 1024ull, S.x0[slot], S.stream)) return -1;
#endif
    S.h_in[slot]->digest = {dmid, first, valid_b, z_units};
    CK(cudaMemcpyAsync(S.d_in[slot], S.h_in[slot], sizeof(BundleInput), cudaMemcpyHostToDevice, st));
    if (st != S.stream) {
        CK(cudaEventRecord(S.in_ready[slot], st));
        if (wait_on_stream) {
            CK(cudaStreamWaitEvent(S.stream, S.in_ready[slot], 0));
        }
    }
    return 0;
}

int run_bundle(int slot, unsigned valid_b) {
#if TPOW_GRID_GRAPHS
    if (valid_b == kBatchUnits && S.has_bundle_graphs && S.bundle_graph[slot]) {
        CK(cudaGraphLaunch(S.bundle_graph[slot], S.stream));
        return 0;
    }
#endif
    return run_bundle_body(slot, valid_b);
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
    CK(cudaStreamCreateWithPriority(&S.h2d, cudaStreamNonBlocking, greatest_prio));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
#endif

    auto mk_ev = [](cudaEvent_t* e) { return cudaEventCreateWithFlags(e, cudaEventDisableTiming); };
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
    CK(cudaMalloc(&S.perm, size_t(4) * 4096u * sizeof(uint16_t)));

    CK(cudaFuncSetAttribute(head_digest_graph_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));

    for (int buf = 0; buf < kBuffers; ++buf) {
#if !TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[buf], size_t(kBatchUnits) * 1024ull));
#endif
        CK(cudaMalloc(&S.d_in[buf], sizeof(BundleInput)));
        CK(cudaMallocHost(&S.h_in[buf], sizeof(BundleInput)));
        CK(mk_ev(&S.in_ready[buf]));
        CK(cudaMallocHost(&S.hdig[buf], size_t(kBatchUnits) * 16ull));
        CK(cudaEventCreateWithFlags(&S.done[buf], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048ull));
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048ull, S.stream));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));

    // Single contiguous 9-page activation pool (6.9607 GiB < 8.00 GiB GMMU L2 TLB).
    // Alias raw_w (64 MiB) + raw_b (64 KiB) in S.act[1] (disjoint from S.act[0] warm embed & S.act[2] dist_u8).
    CK(cudaMalloc(&S.act_pool, size_t(kPages) * kPage));
    for (unsigned p_idx = 0; p_idx < kPages; ++p_idx) {
        S.act[p_idx] = S.act_pool + size_t(p_idx) * kPage;
    }
    S.raw_w = S.act[1];
    S.raw_b = reinterpret_cast<uint32_t*>(S.act[1] + size_t(4) * 4096u * 4096u);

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

#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int buf = 0; buf < kBuffers; ++buf) {
            if (S.embed_op[buf].init(int(kBundle * kRows), int(kBatchUnits * 16u),
                                     reinterpret_cast<const int8_t*>(&S.d_in[buf]->embed),
                                     S.layers[0].w, S.layers[0].b, S.act_pool, sm_count) != 0) return -1;
        }
    }
#endif

    // 396-unit warm probe on slot 0: validates 2x8 clusters and produces reference digests in S.hdig[0].
    uint8_t warm[32] = {0};
    const SeedWords sw = tpow::seed_words(warm);
    const PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);
    constexpr unsigned kWarmUnits = TPOW_EMBED_V4 ? grid_units(4) : kGridUnits;
    static_assert(kWarmUnits >= amx::threads * TPOW_AMX_CHUNK * TPOW_AMX_BATCH + amx::drain);
    if (make_model(sw, S.stream, false, true)) return -1;
    if (prepare_bundle_input(sw, xmid, dmid, 0, kWarmUnits, 0, S.stream, false)) return -1;
    if (run_bundle_body(0, kWarmUnits) != 0 ||
        cudaEventRecord(S.done[0], S.stream) != cudaSuccess ||
        cudaEventSynchronize(S.done[0]) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        CK(cudaMemsetAsync(S.part, 0, size_t(bundle_padded_units(kWarmUnits)) * 2048ull, S.stream));
        if (prepare_bundle_input(sw, xmid, dmid, 0, kWarmUnits, 0, S.stream, false) ||
            run_bundle_body(0, kWarmUnits)) return -1;
        CK(cudaEventRecord(S.done[0], S.stream));
        CK(cudaEventSynchronize(S.done[0]));
    }

#if TPOW_GRID_GRAPHS
    try_capture_bundle_graphs();
#endif

    if (amx::supported()) {
        if (amx::wide_image()) {
            // Pure-CPU 16-way AVX-512 VNNI packer: 2 MiB hugepage host model, 0 cudaHostRegister, 0 S.device_model.
            constexpr size_t kHpAlign = 2ull << 20;
            const size_t hp_bytes = (sizeof(amx::Model) + kHpAlign - 1u) & ~(kHpAlign - 1u);
            S.host_model = static_cast<amx::Model*>(std::aligned_alloc(kHpAlign, hp_bytes));
#if defined(__linux__) && defined(MADV_HUGEPAGE)
            if (S.host_model) (void)madvise(S.host_model, hp_bytes, MADV_HUGEPAGE);
#endif
            if (S.host_model) {
                S.use_host = amx::check_cpu(S.host_model, warm, S.hdig[0]);
                S.cpu_pack = S.use_host;
            }
            if (!S.use_host && S.host_model) {
                std::free(S.host_model);
                S.host_model = nullptr;
            }
        } else {
            if (cudaStreamCreateWithPriority(&S.host_stream, cudaStreamNonBlocking, least_prio) == cudaSuccess &&
                cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.host_packed, cudaEventDisableTiming) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess) {
                if (pack_amx_on_stream(S.stream, false)) return -1;
                CK(cudaStreamSynchronize(S.stream));
                S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host) {
                (void)cudaGetLastError();
                if (S.host_ready)   { (void)cudaEventDestroy(S.host_ready);   S.host_ready = nullptr; }
                if (S.host_packed)  { (void)cudaEventDestroy(S.host_packed);  S.host_packed = nullptr; }
                if (S.host_stream)  { (void)cudaStreamDestroy(S.host_stream); S.host_stream = nullptr; }
                if (S.host_model)   { (void)cudaFreeHost(S.host_model);       S.host_model = nullptr; }
                if (S.device_model) { (void)cudaFree(S.device_model);         S.device_model = nullptr; }
            }
        }
    }

    CK(cudaStreamSynchronize(S.stream));
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    const SeedWords sw = tpow::seed_words(seed);
    const PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    const DigestMidstate dmid = tpow::make_digest_midstate(sw);

    HostTail host;
    const bool assist = S.use_host && n_units >= 16ull * kGridUnits;
    const bool cpu_pack = assist && S.cpu_pack;
    if (assist) {
        amx::begin(seed, first_unit + n_units, n_units);
        if (cpu_pack) {
            amx::launch_cpu(S.host_model, seed);
            host.running = true;
        }
    }

    // Overlap Bundle 0's 160 B H2D staging on S.h2d with make_model on S.stream.
    const unsigned b0_valid = (n_units < uint64_t(kBatchUnits)) ? unsigned(n_units) : kBatchUnits;
    bool b0_staged = false;
    if (prepare_bundle_input(sw, xmid, dmid, first_unit, b0_valid, 0, S.h2d, false) == 0) {
        b0_staged = true;
    }

    if (make_model(sw, S.stream, assist && !cpu_pack, true)) return -1;

    struct PendingEmit {
        bool valid = false;
        int slot = 0;
        unsigned count = 0;
        uint64_t confirmed_end = 0;
    } pending;

    auto drain_pending = [&]() -> int {
        if (!pending.valid) return 0;
        CK(cudaEventSynchronize(S.done[pending.slot]));
        if (host.running) amx::observe(n_units, pending.confirmed_end, kBatchUnits, kGridUnits);
        if (emit(emit_ctx, S.hdig[pending.slot], pending.count) != 0) return -1;
        pending.valid = false;
        return 0;
    };

    unsigned suffix = 0;
    uint64_t gpu_units = n_units;
    uint64_t gpu_done_scheduled = 0;
    uint64_t bundle_idx = 0;

    while (gpu_done_scheduled < gpu_units) {
        uint64_t left = gpu_units - gpu_done_scheduled;
        uint64_t want = left < uint64_t(kBatchUnits) ? left : uint64_t(kBatchUnits);

        if (host.running) {
            const uint64_t comp = amx::completed();
            if (left <= uint64_t(kBatchUnits) + uint64_t(amx::max_units) &&
                left <= uint64_t(kBatchUnits) + comp) {
                const uint64_t reserve = comp + 2048ull;
                if (left > uint64_t(kGridUnits) + reserve) {
                    // Launch all safe full grids as one layer-batched pre-final bundle so CPU
                    // continues computing right up to the final ~1-grid tail with 0 ms GPU bubble.
                    uint64_t safe_grids = (left - reserve - 1ull) / uint64_t(kGridUnits);
                    if (safe_grids > uint64_t(kBundle)) safe_grids = uint64_t(kBundle);
                    if (safe_grids > 1ull && left <= uint64_t(3u * kGridUnits) + reserve) safe_grids -= 1ull;
                    want = safe_grids * uint64_t(kGridUnits);
                } else {
                    const unsigned done = host.finish();
                    suffix = done > left ? unsigned(left) : done;
                    gpu_units = n_units - suffix;
                    if (gpu_done_scheduled >= gpu_units) break;
                    left = gpu_units - gpu_done_scheduled;
                    want = left < uint64_t(kBatchUnits) ? left : uint64_t(kBatchUnits);
                }
            }
        }

        const unsigned valid_b = unsigned(want);
        const uint64_t bundle_first = first_unit + gpu_done_scheduled;
        const int buf = int(bundle_idx & 1ull);

        if (bundle_idx == 0 && b0_staged && valid_b == b0_valid) {
            CK(cudaStreamWaitEvent(S.stream, S.in_ready[0], 0));
        } else {
            if (prepare_bundle_input(sw, xmid, dmid, bundle_first, valid_b, buf, S.h2d, true)) return -1;
        }
        if (run_bundle(buf, valid_b)) return -1;

        if (assist && !cpu_pack && bundle_idx == 0 && gpu_done_scheduled + valid_b < gpu_units) {
            CK(cudaEventSynchronize(S.host_ready));
            amx::launch(S.host_model);
            host.running = true;
        }

        CK(cudaEventRecord(S.done[buf], S.stream));

        // Drain predecessor bundle while GPU executes the newly queued bundle (~170 ms).
        if (drain_pending()) return -1;
        pending = {true, buf, valid_b, gpu_done_scheduled + valid_b};

        gpu_done_scheduled += valid_b;
        ++bundle_idx;
    }

    if (drain_pending()) return -1;
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
