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
#include <utility>

#include "tpow_solver.h"
#include "amx.h"
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"
#include "l0_ring.cuh"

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
#ifndef TPOW_BUNDLE
#define TPOW_BUNDLE 4
#endif
#ifndef TPOW_DIGEST_UNITS
#define TPOW_DIGEST_UNITS 128
#endif
#ifndef TPOW_EPI_PAIR_PACK
#define TPOW_EPI_PAIR_PACK 0
#endif
#ifndef TPOW_FUSED_ZERO
#define TPOW_FUSED_ZERO 0
#endif
#ifndef TPOW_DIGEST_THREADS
#define TPOW_DIGEST_THREADS 512
#endif
#ifndef TPOW_DIGEST_CORESIDENT
#define TPOW_DIGEST_CORESIDENT 0
#endif
#ifndef TPOW_BIAS_LDS128
#define TPOW_BIAS_LDS128 0
#endif
#ifndef TPOW_EPILOGUE_1PTR
#define TPOW_EPILOGUE_1PTR 1
#endif
#ifndef TPOW_HOIST_PEER
#define TPOW_HOIST_PEER 0
#endif
#ifndef TPOW_CLEAN_GDESC
#define TPOW_CLEAN_GDESC 0
#endif
#ifndef TPOW_HEAD_STREAM_RS
#define TPOW_HEAD_STREAM_RS 0
#endif
#ifndef TPOW_LDS128_KOFFSET
#define TPOW_LDS128_KOFFSET 0
#endif
#ifndef TPOW_SPAUC_4X
#define TPOW_SPAUC_4X 1
#endif
#ifndef TPOW_FUSED_MODEL_PRG
#define TPOW_FUSED_MODEL_PRG 1
#endif
#ifndef TPOW_PRE_READY_IDLE_S
#define TPOW_PRE_READY_IDLE_S 0
#endif
#ifndef TPOW_WARP8_EVEN_REL
#define TPOW_WARP8_EVEN_REL 0
#endif
#ifndef TPOW_ZERO_STALL_W0
#define TPOW_ZERO_STALL_W0 0  // 0: Warp 0 owns 0&1; 1: Warp 8 owns 0, Warp 0 owns 1; 2: Warp 8 owns 0, Warp 4 owns 1 (100% Zero-Stall W0)
#endif
#ifndef TPOW_BAR_ALIGNED
#define TPOW_BAR_ALIGNED 0    // 1: compile-time .aligned barrier.sync/arrive on warp-uniform barriers (eliminates WARPSYNC/BRA.DIV)
#endif
#ifndef TPOW_DENSE_PEER
#define TPOW_DENSE_PEER 0     // 1: dense-prefix lane < M+N-1 cluster empty arrive (9 contiguous lanes in <2,8>)
#endif
#ifndef TPOW_PANEL_CYCLE
#define TPOW_PANEL_CYCLE 0    // 0: V4-Pure issue(); 1: warp-uniform issue(); 2: UR ping-pong cursor; 3: stateless UR X/W bases (154r!)
#endif
// 2-line Config A (V5-Pipe-S8: 0, 0) <-> Config B (V5-U8U8-Zero Moonshot: 2, 1) switch:
// TPOW_IGMMA_U8: 0=S8xS8, 1=S8xU8, 2=U8xU8, 3=U8xS8 (0 runtime cost)
#ifndef TPOW_IGMMA_U8
#define TPOW_IGMMA_U8 0
#endif
// For TPOW_IGMMA_U8==2: 0=Mode 2A (fold kLayerOffset-128*S_u into next[128]), 1=Mode 2B (ScaleOut::Zero + epilogue corr)
#ifndef TPOW_U8U8_ZERO_INIT
#define TPOW_U8U8_ZERO_INIT 0
#endif
#ifndef TPOW_KOFFSET
#define TPOW_KOFFSET 0x00555555u  // 1,376,256 (#1 baseline); 0x00555555u also supported for S8
#endif
#ifndef TPOW_HEAD_2BATCH
#define TPOW_HEAD_2BATCH 1        // 1: split head_epilogue_wg RS-WGMMA into 2 overlapped 4-step batches
#endif
#ifndef TPOW_HEAD_ZERO_INIT
#define TPOW_HEAD_ZERO_INIT 1     // 1: also use hardware ScaleOut::Zero + row_sum corr on HEAD (L4) when U8U8_ZERO_INIT=1
#endif
#ifndef TPOW_HEAD_KOFF_HIDE
#define TPOW_HEAD_KOFF_HIDE 1     // 1: hide 64+64 kHeadLayerOffset resets behind Batch 2 RS-WGMMA & cp.reduce.async.bulk (S8)
#endif
#ifndef TPOW_HEAD_FIRST_BIAS
#define TPOW_HEAD_FIRST_BIAS 1    // 1: preload first_bias[0..3] (kc==0) behind t==15 WGMMA in HEAD
#endif
#ifndef TPOW_USE_PERM_V7
#define TPOW_USE_PERM_V7 1        // 1: 4-row-quad Booth perm_v7_quad.cuh; 0: #1 chain1024_u8 fallback
#endif
#ifndef TPOW_PERM_V7_SILOS
#define TPOW_PERM_V7_SILOS 4      // 4: 4x1024 (18 MiB, ~0.26 ms, default); 2: 2x2048 (34 MiB, ~0.43 ms)
#endif
#ifndef TPOW_PERM_V7_MODE
#define TPOW_PERM_V7_MODE 3       // 0:Raw8, 1:U8 r8+b7, 2:U8 r8+2b7, 3:S8 r8+Booth8 (default), 4:U8 r8+Booth8+b7
#endif
#ifndef TPOW_PERM_V7_W30
#define TPOW_PERM_V7_W30 2        // 0:Pure Quad-P4, 2:Quad-Hybrid (default), 4:Pure 4-Cycle
#endif
#ifndef TPOW_PERSIST_L234
#define TPOW_PERSIST_L234 1       // 1: 2-launch Full H-P (hidden_l0l1 + hidden_persist_l234); 0: 4-launch fallback
#endif
#ifndef TPOW_PERSIST_PROBE_T8
#define TPOW_PERSIST_PROBE_T8 1
#endif
#ifndef TPOW_PERSIST_PROBE_T24
#define TPOW_PERSIST_PROBE_T24 1
#endif
#ifndef TPOW_PERSIST_W_PREFETCH
#define TPOW_PERSIST_W_PREFETCH 0
#endif
#ifndef TPOW_PERSIST_UNROLL
#define TPOW_PERSIST_UNROLL 2
#endif
#ifndef TPOW_PERSIST_MAXNREG
#define TPOW_PERSIST_MAXNREG 168
#endif
#ifndef TPOW_PERSIST_BAR_BASE
#define TPOW_PERSIST_BAR_BASE 10
#endif
#if TPOW_USE_PERM_V7
#include "perm_v7_quad.cuh"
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
#define TPOW_USE_MEGA4 ((TPOW_MEGA4 != 0) && (TPOW_SIDE_TOPO == 2) && (TPOW_STATIONARY_W != 0))
#define TPOW_CAN_PERSIST_L234 ((TPOW_PERSIST_L234 != 0) && !TPOW_FORCE_PORTABLE_CLUSTER && !TPOW_USE_MEGA4 && (!TPOW_RING4 || (TPOW_RING4_WAIT1 == 1)))
// Bundle kBundle grids per host emit/SHA batch.
constexpr int kBundle = TPOW_BUNDLE;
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
#if TPOW_IGMMA_U8 == 1
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8U8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8U8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#elif TPOW_IGMMA_U8 == 2
#if TPOW_USE_SAT
    MMA_64x256x32_S32U8U8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32U8U8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#elif TPOW_IGMMA_U8 == 3
#if TPOW_USE_SAT
    MMA_64x256x32_S32U8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32U8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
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
constexpr uint32_t kOffset = uint32_t(TPOW_KOFFSET);
constexpr bool kAIsU8 = (TPOW_IGMMA_U8 == 2 || TPOW_IGMMA_U8 == 3);
constexpr bool kBIsU8 = (TPOW_IGMMA_U8 == 1 || TPOW_IGMMA_U8 == 2);
constexpr bool kU8ZeroInit = (TPOW_IGMMA_U8 == 2 && TPOW_U8U8_ZERO_INIT != 0);
constexpr bool kHeadZeroInit = kU8ZeroInit && (TPOW_HEAD_ZERO_INIT != 0);
static_assert(!kBIsU8 || TPOW_EMBED_V4);
constexpr int  kEmbedRowSumMode = (TPOW_IGMMA_U8 == 1) ? 1 : ((TPOW_IGMMA_U8 == 2) ? 2 : 0);
constexpr uint32_t kLayerOffset =
    (TPOW_IGMMA_U8 == 0) ? kOffset :
    (TPOW_IGMMA_U8 == 1) ? (kOffset > 2752512u ? kOffset : 2752512u) :
    (TPOW_IGMMA_U8 == 3) ? (kOffset > 2752512u ? kOffset : 2752512u) :
    (kU8ZeroInit ? 0u : 0x042A0000u); // 69,861,376: c_init ~ +3.0M, c_final ~ +69.6M, worst-case in [-63.8M, +336.2M]
constexpr uint32_t kHeadLayerOffset =
    (TPOW_IGMMA_U8 == 2) ? (kHeadZeroInit ? 0u : 0x042A0000u) : kLayerOffset;
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr,
                                         uint32_t* next = nullptr, unsigned koff_smem = 0u,
                                         uint32_t init0_next = kLayerOffset, uint32_t init1_next = kLayerOffset,
                                         uint32_t corr0 = 0u, uint32_t corr1 = 0u,
                                         uint32_t* __restrict__ row_sum_out = nullptr) {
    (void)koff_smem; (void)init0_next; (void)init1_next; (void)corr0; (void)corr1; (void)row_sum_out;
    int tid = threadIdx.x;
    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
#if TPOW_EPILOGUE_1PTR == 2
    // Caller pre-hoisted y_thr = y + (r&~63)*128 + wire::xvec<TPOW_X_SWIZZLE>(r&63, lane).
    static_assert(!Preload || TPOW_X_SWIZZLE == 32 || TPOW_X_SWIZZLE == 64);
    int8_t* p0_base = Preload ? (y + act_offset_tile(unsigned(col) >> 7, row)) : nullptr;
#elif TPOW_EPILOGUE_1PTR == 1
    // Compute 1 base pointer inside epilogue (0 extra live regs across mainloop!).
    static_assert(!Preload || TPOW_X_SWIZZLE == 32 || TPOW_X_SWIZZLE == 64);
    int8_t* p0_base = Preload ? (y + act_offset_tile(unsigned(col) >> 7, row)
                                 + (r & ~63) * 128u + wire::xvec<TPOW_X_SWIZZLE>(r & 63, lane)) : nullptr;
#endif
#if TPOW_EPI_PAIR_PACK >= 1 && TPOW_BIAS_LDS128 == 0 && TPOW_EPILOGUE_1PTR >= 1
    // V3 Pair-packed epilogue: progressively packs z0[4]/z1[4] (8 live temps vs 32 in v[2][16]),
    // keeping <=159r (0 spills, 0 stack, 0 C75) and 100% #1 sync/IGMMA/DEP/BAR skeleton!
    // PAIR_PACK==1: plain next[a]=kOffset (-128 static insns: 1,328i on 2x8_F, earlier STG).
    // PAIR_PACK==2: inline asm mov.b32 next[a] (preserves exact V2-Clean kOffset placement, 157r).
    uint32_t rsum0 = 0u, rsum1 = 0u;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t z0[4], z1[4];
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            uint32_t p0[2], p1[2];
            #pragma unroll
            for (int jj = 0; jj < 2; ++jj) {
                const int j = 2 * q + jj;
                const uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j]
                    : *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
                const int a0 = g * 32 + j * 4;
                const int a1 = a0 + 2;
                if constexpr (Preload && kU8ZeroInit) {
                    p0[jj] = __byte_perm(c[a0]     * tpow::Q_MUL + (b.x + corr0), c[a0 + 1] * tpow::Q_MUL + (b.y + corr0), 0x7373);
                    p1[jj] = __byte_perm(c[a1]     * tpow::Q_MUL + (b.x + corr1), c[a1 + 1] * tpow::Q_MUL + (b.y + corr1), 0x7373);
                } else {
                    p0[jj] = __byte_perm(c[a0]     * tpow::Q_MUL + b.x, c[a0 + 1] * tpow::Q_MUL + b.y, 0x7373);
                    p1[jj] = __byte_perm(c[a1]     * tpow::Q_MUL + b.x, c[a1 + 1] * tpow::Q_MUL + b.y, 0x7373);
                }
                if constexpr (Preload && !kU8ZeroInit) {
#if TPOW_LDS128_KOFFSET == 1 || TPOW_LDS128_KOFFSET == 4
                    asm volatile("ld.volatile.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(next[a0]), "=r"(next[a0 + 1]), "=r"(next[a1]), "=r"(next[a1 + 1])
                                 : "r"(koff_smem));
#elif TPOW_LDS128_KOFFSET == 2 || TPOW_LDS128_KOFFSET == 3
                    // c[0..127] loaded via 32x LDS.128 at top of iter; no next[] needed.
#elif TPOW_EPI_PAIR_PACK == 2
                    if constexpr (kBIsU8) {
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a0])     : "r"(init0_next));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + 1]) : "r"(init0_next));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a1])     : "r"(init1_next));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a1 + 1]) : "r"(init1_next));
                    } else {
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a0])     : "n"(kLayerOffset));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + 1]) : "n"(kLayerOffset));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a1])     : "n"(kLayerOffset));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a1 + 1]) : "n"(kLayerOffset));
                    }
#else
                    if constexpr (kBIsU8) {
                        next[a0] = init0_next;
                        next[a0 + 1] = init0_next;
                        next[a1] = init1_next;
                        next[a1 + 1] = init1_next;
                    } else {
                        next[a0] = kLayerOffset;
                        next[a0 + 1] = kLayerOffset;
                        next[a1] = kLayerOffset;
                        next[a1 + 1] = kLayerOffset;
                    }
#endif
                }
            }
            z0[q] = __byte_perm(p0[0], p0[1], 0x5410);
            z1[q] = __byte_perm(p1[0], p1[1], 0x5410);
        }
        const unsigned base_disp = (g >= 2 ? kActStride : 0u) + (g & 1 ? 4096u : 0u);
        int8_t* dst0;
        if constexpr (Preload) {
            dst0 = p0_base + base_disp;
        } else {
            int channel = col + g * 64;
            dst0 = y + act_offset(channel/128, r&~63) + wire::xvec<TPOW_X_SWIZZLE>(r&63, (g%2)*4+lane);
        }
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dst0), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dst0 + 8u * TPOW_X_SWIZZLE), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
        if constexpr (Preload && TPOW_IGMMA_U8 == 1) {
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[0]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[1]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[2]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[3]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[0]), "r"(0x01010101u), "r"(rsum1));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[1]), "r"(0x01010101u), "r"(rsum1));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[2]), "r"(0x01010101u), "r"(rsum1));
            asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[3]), "r"(0x01010101u), "r"(rsum1));
        } else if constexpr (Preload && TPOW_IGMMA_U8 == 2) {
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[0]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[1]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[2]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum0) : "r"(z0[3]), "r"(0x01010101u), "r"(rsum0));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[0]), "r"(0x01010101u), "r"(rsum1));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[1]), "r"(0x01010101u), "r"(rsum1));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[2]), "r"(0x01010101u), "r"(rsum1));
            asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rsum1) : "r"(z1[3]), "r"(0x01010101u), "r"(rsum1));
        }
    }
    if constexpr (Preload && kBIsU8) {
        __syncwarp();
        rsum0 += __shfl_xor_sync(0xffffffffu, rsum0, 1);
        rsum0 += __shfl_xor_sync(0xffffffffu, rsum0, 2);
        rsum1 += __shfl_xor_sync(0xffffffffu, rsum1, 1);
        rsum1 += __shfl_xor_sync(0xffffffffu, rsum1, 2);
        if (lane == 0) {
            const int r_abs = row * 192 + r;
            asm volatile("red.global.add.u32 [%0], %1;" :: "l"(row_sum_out + r_abs),     "r"(rsum0) : "memory");
            asm volatile("red.global.add.u32 [%0], %1;" :: "l"(row_sum_out + r_abs + 8), "r"(rsum1) : "memory");
        }
    } else { (void)rsum0; (void)rsum1; }
#else
    uint32_t rsum0 = 0u, rsum1 = 0u;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
#if TPOW_BIAS_LDS128 >= 1
        if constexpr (Preload) {
            #pragma unroll
            for (int j2 = 0; j2 < 4; ++j2) {
                uint4 bz = (g == 0 && j2 < 2)
                    ? make_uint4(prefetched[2 * j2].x, prefetched[2 * j2].y,
                                 prefetched[2 * j2 + 1].x, prefetched[2 * j2 + 1].y)
                    : reinterpret_cast<const uint4*>(bias + g * 64)[j2 * 4 + lane];
                const uint2 b0 = make_uint2(bz.x, bz.y);
                const uint2 b1 = make_uint2(bz.z, bz.w);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    int a0 = g * 32 + (2 * j2) * 4 + i * 2;
                    v[i][(2 * j2) * 2]         = c[a0]     * tpow::Q_MUL + b0.x;
                    v[i][(2 * j2) * 2 + 1]     = c[a0 + 1] * tpow::Q_MUL + b0.y;
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a0]) : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + 1]) : "n"(kOffset));
                    int a1 = g * 32 + (2 * j2 + 1) * 4 + i * 2;
                    v[i][(2 * j2 + 1) * 2]     = c[a1]     * tpow::Q_MUL + b1.x;
                    v[i][(2 * j2 + 1) * 2 + 1] = c[a1 + 1] * tpow::Q_MUL + b1.y;
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a1]) : "n"(kOffset));
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a1 + 1]) : "n"(kOffset));
                }
            }
        } else
#endif
        {
            #pragma unroll
            for (int j = 0; j < 8; ++j) {
                uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j] :
                    *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    int a = g * 32 + j * 4 + i * 2;
                    if constexpr (Preload && kU8ZeroInit) {
                        const uint32_t cr = (i == 0) ? corr0 : corr1;
                        v[i][j * 2]     = c[a]     * tpow::Q_MUL + (b.x + cr);
                        v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + (b.y + cr);
                    } else {
                        v[i][j * 2]     = c[a]     * tpow::Q_MUL + b.x;
                        v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                        if constexpr (Preload) {
                            if constexpr (kBIsU8) {
                                const uint32_t iv = (i == 0) ? init0_next : init1_next;
                                asm volatile("mov.b32 %0, %1;" : "=r"(next[a])     : "r"(iv));
                                asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "r"(iv));
                            } else {
                                asm volatile("mov.b32 %0, %1;" : "=r"(next[a])     : "n"(kLayerOffset));
                                asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kLayerOffset));
                            }
                        }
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
#if TPOW_EPILOGUE_1PTR
            int8_t* dst;
            if constexpr (Preload) {
                const unsigned disp = (g >= 2 ? kActStride : 0u) + (g & 1 ? 4096u : 0u) + i * (8u * TPOW_X_SWIZZLE);
                dst = p0_base + disp;
            } else {
                int channel = col + g * 64;
                dst = y + act_offset(channel/128, r&~63)
                    + wire::xvec<TPOW_X_SWIZZLE>(r&63, (g%2)*4+lane) + i*(8*TPOW_X_SWIZZLE);
            }
#else
            int channel = col + g * 64;
            int8_t* dst = y + (Preload ? act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u : act_offset(channel/128,r&~63))
                + wire::xvec<TPOW_X_SWIZZLE>(r&63,(g%2)*4+lane)+i*(8*TPOW_X_SWIZZLE);
#endif
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
            if constexpr (Preload && TPOW_IGMMA_U8 == 1) {
                uint32_t& rs = (i == 0) ? rsum0 : rsum1;
                asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.x), "r"(0x01010101u), "r"(rs));
                asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.y), "r"(0x01010101u), "r"(rs));
                asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.z), "r"(0x01010101u), "r"(rs));
                asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.w), "r"(0x01010101u), "r"(rs));
            } else if constexpr (Preload && TPOW_IGMMA_U8 == 2) {
                uint32_t& rs = (i == 0) ? rsum0 : rsum1;
                asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.x), "r"(0x01010101u), "r"(rs));
                asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.y), "r"(0x01010101u), "r"(rs));
                asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.z), "r"(0x01010101u), "r"(rs));
                asm("dp4a.u32.u32 %0, %1, %2, %3;" : "=r"(rs) : "r"(z.w), "r"(0x01010101u), "r"(rs));
            }
        }
    }
    if constexpr (Preload && kBIsU8) {
        __syncwarp();
        rsum0 += __shfl_xor_sync(0xffffffffu, rsum0, 1);
        rsum0 += __shfl_xor_sync(0xffffffffu, rsum0, 2);
        rsum1 += __shfl_xor_sync(0xffffffffu, rsum1, 1);
        rsum1 += __shfl_xor_sync(0xffffffffu, rsum1, 2);
        if (lane == 0) {
            const int r_abs = row * 192 + r;
            asm volatile("red.global.add.u32 [%0], %1;" :: "l"(row_sum_out + r_abs),     "r"(rsum0) : "memory");
            asm volatile("red.global.add.u32 [%0], %1;" :: "l"(row_sum_out + r_abs + 8), "r"(rsum1) : "memory");
        }
    } else { (void)rsum0; (void)rsum1; }
#endif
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

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = int(kRingStages);
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;   // Shared W5 slice arrival
constexpr int kSmem = kHeadBarOffset + 32;
constexpr int kOffsetSmem = kSmem - 16;
static_assert(kSmem <= 232448, "kSmem exceeds Hopper 227 KiB max dynamic SMEM");
static_assert(kOffsetSmem >= kBiasOffset + 2 * kBiasBytes);
static_assert(kOffsetSmem >= kHeadBarOffset + 8);
static_assert((kOffsetSmem & 15) == 0 && kOffsetSmem + 16 <= kSmem);

// Decoupled 2 x K256 SMEM layout for hidden_l0l1 (L0+L1) so TPOW_RING4_L234=1 can run
// 4 x K128 Ring4 on L2..L4 without any SMEM/stage/barrier conflict.
constexpr int kL0Stages = int(tpow_schedule::kL0RingStages);
constexpr int kL0StageBytes = int(tpow_schedule::kL0StageBytes);
constexpr int kL0BiasOffset = kL0Stages * (kL0StageBytes + 16);
constexpr int kL0HeadBarOffset = kL0BiasOffset + 2 * kBiasBytes;
constexpr int kL0Smem = kL0HeadBarOffset + 32;
static_assert(kL0Smem == 231488 && kL0Smem <= 232448, "kL0Smem must match 231,488 B <= 227 KiB");

template<int M, int N, unsigned Slot>
__device__ __forceinline__ void release_stage(unsigned empty, int wg) {
    static_assert(Slot < unsigned(kStages));
    const unsigned lane = threadIdx.x & 127u;
    if (lane >= 32u) return;
    // A group can finish slot s while another still reads an earlier slot.
    // Count their first warps independently per slot (named barriers 6..6+kStages-1), then signal peers once.
#if TPOW_ZERO_STALL_W0 == 2
    const bool is_owner = ((Slot & 1u) == 0u) ? (wg == 2) : (wg == 1);
#elif TPOW_ZERO_STALL_W0 == 1 || TPOW_WARP8_EVEN_REL
    const bool is_owner = ((Slot & 1u) == 0u) ? (wg == 2) : (wg == 0);
#else
    const bool is_owner = (wg == 0);
#endif
    if (!is_owner) {
#if TPOW_BAR_ALIGNED
        if constexpr (Slot == 0u)      asm volatile("barrier.arrive.aligned 6, 96;" ::: "memory");
        else if constexpr (Slot == 1u) asm volatile("barrier.arrive.aligned 7, 96;" ::: "memory");
        else if constexpr (Slot == 2u) asm volatile("barrier.arrive.aligned 8, 96;" ::: "memory");
        else                           asm volatile("barrier.arrive.aligned 9, 96;" ::: "memory");
#else
        if constexpr (Slot == 0u)      asm volatile("barrier.arrive 6, 96;" ::: "memory");
        else if constexpr (Slot == 1u) asm volatile("barrier.arrive 7, 96;" ::: "memory");
        else if constexpr (Slot == 2u) asm volatile("barrier.arrive 8, 96;" ::: "memory");
        else                           asm volatile("barrier.arrive 9, 96;" ::: "memory");
#endif
        return;
    }
#if TPOW_BAR_ALIGNED
    if constexpr (Slot == 0u)      asm volatile("barrier.sync.aligned 6, 96;" ::: "memory");
    else if constexpr (Slot == 1u) asm volatile("barrier.sync.aligned 7, 96;" ::: "memory");
    else if constexpr (Slot == 2u) asm volatile("barrier.sync.aligned 8, 96;" ::: "memory");
    else                           asm volatile("barrier.sync.aligned 9, 96;" ::: "memory");
#else
    if constexpr (Slot == 0u)      asm volatile("barrier.sync 6, 96;" ::: "memory");
    else if constexpr (Slot == 1u) asm volatile("barrier.sync 7, 96;" ::: "memory");
    else if constexpr (Slot == 2u) asm volatile("barrier.sync 8, 96;" ::: "memory");
    else                           asm volatile("barrier.sync 9, 96;" ::: "memory");
#endif
#if TPOW_DENSE_PEER
    constexpr unsigned kPeers = unsigned(M + N - 1);
    if (lane < kPeers) {
        unsigned peer;
        if constexpr (TPOW_HOIST_MAPA) {
            peer = empty + Slot * 8u;
        } else {
            const unsigned rank = blockIdx.x % unsigned(M * N);
            const unsigned r0 = rank % unsigned(M), c0 = rank / unsigned(M);
            const unsigned peer_rank = (lane < unsigned(M))
                ? (c0 * unsigned(M) + lane)
                : ((((c0 + 1u + lane - unsigned(M)) % unsigned(N)) * unsigned(M) + r0));
            peer = map_peer(empty + Slot * 8u, peer_rank);
        }
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
#else
    const int rank = blockIdx.x % (M * N);
    if (int(lane) < M * N && (int(lane) % M == rank % M || int(lane) / M == rank / M)) {
        unsigned peer = TPOW_HOIST_MAPA ? (empty + Slot * 8u) : map_peer(empty + Slot * 8u, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
#endif
}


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
                                              unsigned stage, uint32_t corr0 = 0u, uint32_t corr1 = 0u) {
    (void)corr0; (void)corr1;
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
                if constexpr (kHeadZeroInit) {
                    const uint32_t cr = (i == 0) ? corr0 : corr1;
                    v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + (b.x + cr);
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + (b.y + cr);
                } else {
                    v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
                }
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
        uint32_t* dst = part + size_t(unsigned(row) / 16u + unsigned(warp)) * 512u;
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
        uint32_t* dst = part + size_t(unsigned(row) / 16u + unsigned(warp)) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 2048;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}

// wgmma variant: the WG's own consumed panel-1 A rows (8 KiB at stage+72KiB..80KiB) hold the tile's
// pre-swizzled W5 slice (two 32x128 B SW128 K-major panels, same virtual-K order as w5p); 8 async RS wgmmas.
// Output partial staging uses slab = stage + warp * 2048 (stage+0..24KiB), strictly disjoint from W5.
template<bool HideKoff = false>
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg, unsigned elected,
                                                 uint32_t corr0 = 0u, uint32_t corr1 = 0u,
                                                 uint32_t* next = nullptr,
                                                 const uint2* prefetched = nullptr) {
    (void)corr0; (void)corr1; (void)next; (void)prefetched;
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    uint32_t h[16];
    const unsigned bsm = TPOW_RING4 ? (stage - kStageBytes + 2 * 8192) : (stage + kPanelBytes + 2 * 8192);
#if TPOW_HEAD_2BATCH
    // 2-batch split RS-WGMMA with strictly disjoint a0[4][4] / a1[4][4] operand registers:
    //   1) Quantize kc=0..3 -> a0 (overlapping W5 cp.async.ca arrival) -> wait_stage(hbar) -> Batch 1 RS-WGMMA.
    //   2) Quantize kc=4..7 -> a1 (overlapping Batch 1 on Tensor Cores!) -> Batch 2 RS-WGMMA.
    //   3) Optional HideKoff (S8): hide 64 next[0..63] resets behind Batch 2, and 64 next[64..127] behind cp.reduce.
    // Both a0 and a1 are warpgroup-fenced before arrive AND after wait<0> so Hopper RS-WGMMA never observes WAR clobber.
    auto pack_kc = [&](int kc, uint32_t out_a[4]) {
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            uint32_t p0[2], p1[2];
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int jj = 2 * q + sub;
                const uint2 b = (TPOW_HEAD_FIRST_BIAS && kc == 0 && prefetched)
                    ? prefetched[jj]
                    : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
                const int aidx = kc * 16 + jj * 4;
                if constexpr (kHeadZeroInit) {
                    p0[sub] = __byte_perm(c[aidx]     * tpow::Q_MUL + (b.x + corr0), c[aidx + 1] * tpow::Q_MUL + (b.y + corr0), 0x7373);
                    p1[sub] = __byte_perm(c[aidx + 2] * tpow::Q_MUL + (b.x + corr1), c[aidx + 3] * tpow::Q_MUL + (b.y + corr1), 0x7373);
                } else {
                    p0[sub] = __byte_perm(c[aidx]     * tpow::Q_MUL + b.x, c[aidx + 1] * tpow::Q_MUL + b.y, 0x7373);
                    p1[sub] = __byte_perm(c[aidx + 2] * tpow::Q_MUL + b.x, c[aidx + 3] * tpow::Q_MUL + b.y, 0x7373);
                }
            }
            out_a[2 * q + 0] = __byte_perm(p0[0], p0[1], 0x5410);
            out_a[2 * q + 1] = __byte_perm(p1[0], p1[1], 0x5410);
        }
    };
    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) pack_kc(kc, a0[kc]);
    wait_stage(hbar, parity);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    }
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    const uint64_t bdesc0 = (1ull << 62) | (64ull << 32) | (1ull << 16) | (bsm >> 4);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        const uint64_t bdesc = bdesc0 + kc * 2;
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a0[kc][0], a0[kc][1], a0[kc][2], a0[kc][3], bdesc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) pack_kc(kc + 4, a1[kc]);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    }
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        const uint64_t bdesc = bdesc0 + 256 + kc * 2;
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a1[kc][0], a1[kc][1], a1[kc][2], a1[kc][3], bdesc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    if constexpr (HideKoff) {
        #pragma unroll
        for (int i = 0; i < 64; ++i)
            asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kHeadLayerOffset));
    }
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) {
            cute::warpgroup_fence_operand(a0[kc][r]);
            cute::warpgroup_fence_operand(a1[kc][r]);
        }
    }
#elif TPOW_HEAD_STREAM_RS
    uint32_t a[8][4];
    // Stream packing + RS-WGMMA: pack kc=0,1 while W5 arrives, wait hbar, then interleave
    // kc=0..7 IGMMA.64x32x32 with packing kc+2 (each kc keeps distinct a[kc][0..3] until wait<0>!).
    auto pack_kc = [&](int kc) {
        uint32_t v[2][8];
#if TPOW_BIAS_LDS128 == 2
        #pragma unroll
        for (int j2 = 0; j2 < 2; ++j2) {
            uint4 bz = reinterpret_cast<const uint4*>(bias + kc * 32)[j2 * 4 + t];
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][(2 * j2) * 2]         = c[kc * 16 + (2 * j2) * 4 + i * 2]         * tpow::Q_MUL + bz.x;
                v[i][(2 * j2) * 2 + 1]     = c[kc * 16 + (2 * j2) * 4 + i * 2 + 1]     * tpow::Q_MUL + bz.y;
                v[i][(2 * j2 + 1) * 2]     = c[kc * 16 + (2 * j2 + 1) * 4 + i * 2]     * tpow::Q_MUL + bz.z;
                v[i][(2 * j2 + 1) * 2 + 1] = c[kc * 16 + (2 * j2 + 1) * 4 + i * 2 + 1] * tpow::Q_MUL + bz.w;
            }
        }
#else
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                if constexpr (kHeadZeroInit) {
                    const uint32_t cr = (i == 0) ? corr0 : corr1;
                    v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + (b.x + cr);
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + (b.y + cr);
                } else {
                    v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
                }
            }
        }
#endif
        a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    };
    pack_kc(0);
    pack_kc(1);
    wait_stage(hbar, parity);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        if (kc + 2 < 8) pack_kc(kc + 2);
        cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
        uint64_t bdesc = (1ull << 62) | (64ull << 32) | (1ull << 16)
                       | (((bsm >> 4) + (kc / 4) * 256 + (kc % 4) * 2) & 0x3fffu);
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], bdesc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
#endif
    }
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
#else
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_BIAS_LDS128 == 2
        uint32_t v[2][8];
        #pragma unroll
        for (int j2 = 0; j2 < 2; ++j2) {
            uint4 bz = reinterpret_cast<const uint4*>(bias + kc * 32)[j2 * 4 + t];
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][(2 * j2) * 2]         = c[kc * 16 + (2 * j2) * 4 + i * 2]         * tpow::Q_MUL + bz.x;
                v[i][(2 * j2) * 2 + 1]     = c[kc * 16 + (2 * j2) * 4 + i * 2 + 1]     * tpow::Q_MUL + bz.y;
                v[i][(2 * j2 + 1) * 2]     = c[kc * 16 + (2 * j2 + 1) * 4 + i * 2]     * tpow::Q_MUL + bz.z;
                v[i][(2 * j2 + 1) * 2 + 1] = c[kc * 16 + (2 * j2 + 1) * 4 + i * 2 + 1] * tpow::Q_MUL + bz.w;
            }
        }
        a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
#elif TPOW_EPI_PAIR_PACK >= 1
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            uint32_t p0[2], p1[2];
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int jj = 2 * q + sub;
                const uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
                const int a0 = kc * 16 + jj * 4;
                if constexpr (kHeadZeroInit) {
                    p0[sub] = __byte_perm(c[a0]     * tpow::Q_MUL + (b.x + corr0), c[a0 + 1] * tpow::Q_MUL + (b.y + corr0), 0x7373);
                    p1[sub] = __byte_perm(c[a0 + 2] * tpow::Q_MUL + (b.x + corr1), c[a0 + 3] * tpow::Q_MUL + (b.y + corr1), 0x7373);
                } else {
                    p0[sub] = __byte_perm(c[a0]     * tpow::Q_MUL + b.x, c[a0 + 1] * tpow::Q_MUL + b.y, 0x7373);
                    p1[sub] = __byte_perm(c[a0 + 2] * tpow::Q_MUL + b.x, c[a0 + 3] * tpow::Q_MUL + b.y, 0x7373);
                }
            }
            a[kc][2 * q + 0] = __byte_perm(p0[0], p0[1], 0x5410);
            a[kc][2 * q + 1] = __byte_perm(p1[0], p1[1], 0x5410);
        }
#else
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                if constexpr (kHeadZeroInit) {
                    const uint32_t cr = (i == 0) ? corr0 : corr1;
                    v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + (b.x + cr);
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + (b.y + cr);
                } else {
                    v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
                }
            }
        }
        a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
#endif
    }
    wait_stage(hbar, parity);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    const uint64_t bdesc0 = (1ull << 62) | (64ull << 32) | (1ull << 16) | (bsm >> 4);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint64_t bdesc = bdesc0 + (kc / 4) * 256 + (kc % 4) * 2;
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], bdesc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
#endif
    const unsigned slab = stage + warp * 2048;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
#if TPOW_BAR_ALIGNED
    asm volatile("barrier.sync.aligned %0, 128;" :: "r"(wg + 1) : "memory");
#else
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
    if constexpr (HideKoff) {
        if (tid % 128 < 32 && elected) {
            uint32_t* dst = part + size_t(unsigned(row) / 16u + unsigned(warp)) * 512u;
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                         "cp.async.bulk.commit_group;"
                         :: "l"(dst), "r"(slab) : "memory");
        }
        #pragma unroll
        for (int i = 64; i < 128; ++i)
            asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kHeadLayerOffset));
        if (tid % 128 < 32 && elected) {
            asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
        }
    } else {
        if (tid % 128 < 32 && elected) {
            uint32_t* dst = part + size_t(unsigned(row) / 16u + unsigned(warp)) * 512u;
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                         "cp.async.bulk.commit_group;\n"
                         "cp.async.bulk.wait_group.read 0;"
                         :: "l"(dst), "r"(slab) : "memory");
        }
    }
    __syncwarp();
}

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false, bool Mega4 = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length,
       const uint32_t* __restrict__ row_sum_in = nullptr,
       uint32_t* __restrict__ row_sum_out = nullptr) {
    (void)row_sum_in; (void)row_sum_out;
    const unsigned steps=Full ? kTilesPerBlock : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 4 && (N == 4 || N == 2)) || (M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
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
#if TPOW_LDS128_KOFFSET >= 1
        if constexpr (!HEAD || TPOW_LDS128_KOFFSET == 3 || TPOW_LDS128_KOFFSET == 4) {
            *reinterpret_cast<uint4*>(storage + kOffsetSmem) = make_uint4(kOffset, kOffset, kOffset, kOffset);
        }
#endif
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M+N-2 (dense) or 0..M*N-1 (sparse) send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
#if TPOW_DENSE_PEER
    constexpr unsigned kPeers = unsigned(M + N - 1);
    const unsigned lane32 = tid & 31u;
    const unsigned rank0 = blockIdx.x % unsigned(M * N);
    const unsigned r0_p = rank0 % unsigned(M), c0_p = rank0 / unsigned(M);
    const unsigned peer_rank = (lane32 < unsigned(M))
        ? (c0_p * unsigned(M) + lane32)
        : ((((c0_p + 1u + lane32 - unsigned(M)) % unsigned(N)) * unsigned(M) + r0_p));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, lane32 < kPeers ? peer_rank : 0u) : empty;
#elif TPOW_HOIST_PEER
    const int rank0 = blockIdx.x % (M * N);
    const unsigned lane32 = tid & 31u;
    const bool is_peer = (lane32 < unsigned(M * N)) && ((int(lane32) % M == rank0 % M) || (int(lane32) / M == rank0 / M));
    const unsigned release = is_peer ? map_peer(empty, lane32) : 0u;
#else
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, (tid & 31u) % (M * N)) : empty;
#endif
#if TPOW_PANEL_CYCLE >= 2
    // Fast loop-invariant uniform bases for M==2 stationary-W BLOCK384 (main <2,8> & mid <2,4>).
    // For !kFastM2 (<1,2> side/tail), zero extra state is kept live across c[128]!
    constexpr bool kFastM2 = (M == 2) && (N > 1) && !Mega4 && TPOW_BLOCK384 && TPOW_STATIONARY_W && (TPOW_SIDE_TOPO != 0);
    const unsigned bid_pc0 = kFastM2
        ? (blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u))
        : 0u;
    const Tile tile_pc0 = kFastM2 ? tile_at<M, N, Mega4>(bid_pc0, 0u, steps) : Tile{};
#if TPOW_PANEL_CYCLE == 2
    unsigned pc_pair = kFastM2 ? tile_pc0.phase : 0u;
    unsigned pc_step = 4u;
#endif
    const unsigned r_pc = kFastM2 ? (blockIdx.x % unsigned(M)) : 0u;
    const unsigned c_pc = kFastM2 ? ((blockIdx.x / unsigned(M)) % unsigned(N)) : 0u;
    const int8_t* const x_base_c = kFastM2
        ? (x + act_offset_tile(0u, tile_pc0.row)
             + (c_pc / unsigned(N / 2)) * kActStride
             + (c_pc % unsigned(N / 2)) * (kXBytes / unsigned(N / 2)))
        : nullptr;
    const int8_t* const w_base_c = kFastM2
        ? (w + (size_t(r_pc) * 4096u + size_t(tile_pc0.col) * 256u) * 128u)
        : nullptr;
    const unsigned dst_x_off_c = kFastM2
        ? ((c_pc / unsigned(N / 2)) * kPanelBytes + (c_pc % unsigned(N / 2)) * (kXBytes / unsigned(N / 2)))
        : 0u;
    const unsigned dst_w_off_c = kFastM2 ? (r_pc * kPanelBytes + kXBytes) : 0u;
    const uint16_t row_mask_c = kFastM2 ? uint16_t((((1u << (M * N)) - 1u) / ((1u << M) - 1u)) << r_pc) : 0u;
    const uint16_t col_mask_c = kFastM2 ? uint16_t(((1u << M) - 1u) << (M * c_pc)) : 0u;
#endif
    auto issue = [&](unsigned it, unsigned t) {
#if TPOW_PANEL_CYCLE >= 2
        if constexpr (kFastM2) {
            if (tid < 32u && it < steps) {
#if TPOW_PANEL_CYCLE == 2
                unsigned panel_now = pc_pair;
                if (it != 0u || t != 0u) {
                    if (t & 1u) {
                        panel_now = pc_pair | 2u;
                    } else if (t == 0u) {
                        if constexpr (TPOW_KREUSE) pc_step ^= 24u;
                        else pc_pair = (pc_pair + 4u) & 31u;
                        panel_now = pc_pair;
                    } else {
                        pc_pair = (pc_pair + pc_step) & 31u;
                        panel_now = pc_pair;
                    }
                }
#else
                const unsigned kt_now = (TPOW_KREUSE && (it & 1u)) ? (t ^ 14u) : t;
                const unsigned panel_now = (2u * kt_now + tile_pc0.phase) & 31u;
#endif
                const unsigned s = t % kStages;
                const unsigned dst = base + s * kStageBytes;
                const unsigned bar = ready + 8 * s;
                const bool tx_w = !(TPOW_KREUSE && t < 2u && it != 0u);
                const bool tx_bias = (t == 2u && it == 0u);
                const unsigned tx_bytes = 2u * kXBytes + (tx_w ? 2u * kWBytes : 0u) + (tx_bias ? kBiasBytes : 0u);
                const bool evict_x = (tile_pc0.x_evict_mode == 2u) || (tile_pc0.x_evict_mode == 1u && t >= 8u);
                const int8_t* input_x = x_base_c + (size_t(it) * 128u + size_t(panel_now)) * kActStride;
                const int8_t* src_w = w_base_c + (size_t(panel_now) << 19);
                if (elected) {
                    if (it != 0u || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                                 :: "r"(bar), "r"(tx_bytes) : "memory");
                    if (tx_bias) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                     "[%0], [%1], %3, [%2];"
                                     :: "r"(base + kBiasOffset),
                                        "l"(bias + tile_pc0.col * 256u), "r"(bar), "n"(kBiasBytes) : "memory");
                    }
                    uint64_t activation;
                    if constexpr (TPOW_X_HINT_SYM == 2) {
                        if (evict_x)
                            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                        else
                            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 0.5;" : "=l"(activation));
                    } else if constexpr (TPOW_X_HINT_SYM == 1 || TPOW_X_HINT) {
                        if (evict_x)
                            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                        else
                            asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                    } else {
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    }
                    constexpr unsigned bytes_x = kXBytes / (N / 2);
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + dst_x_off_c), "l"(input_x), "r"(bar),
                                    "h"(row_mask_c), "l"(activation), "n"(bytes_x) : "memory");
                    if (tx_w) {
                        uint64_t policy;
                        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + dst_w_off_c), "l"(src_w), "r"(bar),
                                        "h"(col_mask_c), "l"(policy), "n"(kWBytes) : "memory");
                    }
                }
            }
            return;
        }
#endif
#if TPOW_PANEL_CYCLE == 1
        // Warp-uniform coordinate computation in UR (no forced S2R), elected only guards side effects.
        if (tid < 32u && it < steps) {
            unsigned b_iss = blockIdx.x;
            unsigned bid = b_iss;
            if constexpr (M == 4 && N == 2) {
                bid = b_iss + kMainBlocks;
            } else if constexpr (M == 2 && N == 4) {
                if (gridDim.x < kMainBlocks) bid = b_iss + kMainBlocks;
            }
            const auto tile = tile_at<M, N, Mega4>(bid, it, steps);
            const auto tx = transfer<HEAD>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            const unsigned r = b_iss % M, c = b_iss / M % N;
            if (elected) {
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
                    if constexpr (TPOW_X_HINT_SYM == 2) {
                        if (tx.x_evict_first)
                            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                        else
                            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 0.5;" : "=l"(activation));
                    } else if constexpr (TPOW_X_HINT_SYM == 1 || TPOW_X_HINT) {
                        if (tx.x_evict_first)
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
                    } else {
                        constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                        constexpr unsigned perPanel = N / 2;
                        constexpr unsigned bytes = kXBytes / perPanel;
                        const unsigned half = c / perPanel;
                        const unsigned offset = (c % perPanel) * bytes;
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
                    if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p) {
                            const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                            unsigned b = dst + p * kPanelBytes + kXBytes;
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3;"
                                         :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                        }
                    } else {
                        constexpr unsigned wSplits = M / 2;
                        constexpr unsigned wBytes = kWBytes / wSplits;
                        constexpr unsigned colMask = (1u << M) - 1u;
                        const unsigned p = r / wSplits;
                        const unsigned woff = (r % wSplits) * wBytes;
                        const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128 + woff;
                        unsigned b = dst + p * kPanelBytes + kXBytes + woff;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(b), "l"(src), "r"(bar),
                                        "h"(uint16_t(colMask << (M * c))), "l"(policy), "n"(wBytes) : "memory");
                    }
                }
            }
        }
#else
        if (tid < 32 && elected && it < steps) {
            unsigned b_iss;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
            unsigned bid = b_iss;
            if constexpr (M == 4 && N == 2) {
                bid = b_iss + kMainBlocks;
            } else if constexpr (M == 2 && N == 4) {
                unsigned g_iss;
                asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_iss));
                if (g_iss < kMainBlocks) bid = b_iss + kMainBlocks;
            }
            const auto tile = tile_at<M, N, Mega4>(bid, it, steps);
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
            const unsigned r = b_iss % M, c = b_iss / M % N;
            if (tx.x) {
                uint64_t activation;
                if constexpr (TPOW_X_HINT_SYM == 2) {
                    if (tx.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    else
                        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 0.5;" : "=l"(activation));
                } else if constexpr (TPOW_X_HINT_SYM == 1 || TPOW_X_HINT) {
                    if (tx.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    else
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                } else {
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                }
                const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
                if constexpr (TPOW_RING4) {
                    if constexpr (N == 1) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst), "l"(input), "r"(bar), "l"(activation) : "memory");
                    } else {
                        // Distribute one 24 KiB X panel evenly across N row-peer CTAs:
                        // N=2: 12,288 B; N=4: 6,144 B; N=8: 3,072 B (single linear multicast TMA).
                        constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                        constexpr unsigned bytes = kXBytes / N;
                        const unsigned offset = c * bytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + offset), "l"(input + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                    }
                } else if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                        "r"(bar), "l"(activation) : "memory");
                    }
                } else {
                    // Distribute two 24 KiB X panels evenly across the N CTAs sharing a row:
                    // N=2: 1x 24,576 B; N=4: 1x 12,288 B; N=8: 1x 6,144 B (zero loop, 1 TMA).
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                    constexpr unsigned perPanel = N / 2;
                    constexpr unsigned bytes = kXBytes / perPanel;
                    const unsigned half = c / perPanel;
                    const unsigned offset = (c % perPanel) * bytes;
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
                if constexpr (TPOW_RING4) {
                    if constexpr (M == 1) {
                        const int8_t* src = w + (size_t(tx.panel) * 4096u + col) * 128u;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + kXBytes), "l"(src), "r"(bar), "l"(policy) : "memory");
                    } else {
                        // Distribute one 32 KiB W panel evenly across M col-peer CTAs:
                        // M=2: 16,384 B (mask 0x3<<(2c)); M=4: 8,192 B (mask 0xF<<(4c)).
                        constexpr unsigned wBytes = kWBytes / M;
                        constexpr unsigned colMask = (1u << M) - 1u;
                        const unsigned woff = r * wBytes;
                        const int8_t* src = w + (size_t(tx.panel) * 4096u + col) * 128u + woff;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + kXBytes + woff), "l"(src), "r"(bar),
                                        "h"(uint16_t(colMask << (M * c))), "l"(policy), "n"(wBytes) : "memory");
                    }
                } else if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2; ++p) {
                        const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                        unsigned b = dst + p * kPanelBytes + kXBytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                    }
                } else {
                    // Distribute two 32 KiB W panels evenly across the M CTAs sharing a col:
                    // M=2: 1x 32,768 B (mask 0x3<<(2c)); M=4: 1x 16,384 B (mask 0xF<<(4c)).
                    constexpr unsigned wSplits = M / 2;
                    constexpr unsigned wBytes = kWBytes / wSplits;
                    constexpr unsigned colMask = (1u << M) - 1u;
                    const unsigned p = r / wSplits;
                    const unsigned woff = (r % wSplits) * wBytes;
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128 + woff;
                    unsigned b = dst + p * kPanelBytes + kXBytes + woff;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar),
                                    "h"(uint16_t(colMask << (M * c))), "l"(policy), "n"(wBytes) : "memory");
                }
            }
        }
#endif
    };
    static_assert(!TPOW_RING4 || TPOW_PANEL_CYCLE == 0, "TPOW_RING4 requires TPOW_PANEL_CYCLE == 0");
    static_assert(!TPOW_RING4 || !TPOW_RING4_WAIT1 || TPOW_STAGGER_T == 31, "TPOW_RING4_WAIT1 expects TPOW_STAGGER_T == 31");
    if constexpr (TPOW_RING4) {
        issue(0, 0);
        issue(0, 1);
        if constexpr (!TPOW_RING4_WAIT1) {
            issue(0, 2);
        }
    } else {
        issue(0, 0);
    }

    // Repopulate each group of offset registers as the epilogue consumes it.
    constexpr bool kUseZeroInit = kU8ZeroInit && (!HEAD || kHeadZeroInit);
    constexpr bool kHeadHideKoff = HEAD && !kUseZeroInit && !kBIsU8 && (TPOW_HEAD_KOFF_HIDE != 0) && (TPOW_HEAD_WGMMA != 0) && (TPOW_HEAD_2BATCH != 0);
    uint32_t next[128];
#if TPOW_LDS128_KOFFSET == 1 || TPOW_LDS128_KOFFSET == 4
    if constexpr (!HEAD) {
        const unsigned koff_smem_init = base + kOffsetSmem;
        #pragma unroll
        for (int i = 0; i < 128; i += 4) {
            asm volatile("ld.volatile.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(next[i]), "=r"(next[i + 1]), "=r"(next[i + 2]), "=r"(next[i + 3])
                         : "r"(koff_smem_init));
        }
    }
#elif TPOW_LDS128_KOFFSET == 2 || TPOW_LDS128_KOFFSET == 3
    (void)next;
#else
    if constexpr (kUseZeroInit) {
        (void)next;
    } else if constexpr (kBIsU8 && !HEAD) {
        const unsigned bid0 = blockIdx.x + (((M == 4 && N == 2) || (M == 2 && N == 4 && gridDim.x < kMainBlocks)) ? kMainBlocks : 0u);
        const unsigned tr0 = tile_at<M, N, Mega4>(bid0, 0, steps).row;
        const int r_loc = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
        const uint32_t init0 = kLayerOffset - (__ldg(row_sum_in + tr0 * 192u + r_loc) << 7);
        const uint32_t init1 = kLayerOffset - (__ldg(row_sum_in + tr0 * 192u + r_loc + 8) << 7);
        #pragma unroll
        for (int i = 0; i < 128; i += 4) {
            next[i + 0] = init0; next[i + 1] = init0;
            next[i + 2] = init1; next[i + 3] = init1;
        }
    } else if constexpr (!HEAD || kHeadHideKoff) {
        #pragma unroll
        for (auto& v : next) v = HEAD ? kHeadLayerOffset : kLayerOffset;
    } else {
        (void)next;
    }
#endif
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high_c = wire::descriptor_high<TPOW_W_SWIZZLE>();
    constexpr uint64_t xhigh_c = wire::descriptor_high<TPOW_X_SWIZZLE>();
#if TPOW_EPILOGUE_1PTR == 2
    // Pre-hoist loop-invariant thread-local output byte offset once outside iter!
    const int r_thr = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
    int8_t* const y_thr = y + (r_thr & ~63) * 128u + wire::xvec<TPOW_X_SWIZZLE>(r_thr & 63, int(tid) & 3);
#endif
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const unsigned bid = blockIdx.x + (((M == 4 && N == 2) || (M == 2 && N == 4 && gridDim.x < kMainBlocks)) ? kMainBlocks : 0u);
        const auto tile = tile_at<M, N, Mega4>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
#if TPOW_LDS128_KOFFSET == 3
        {
            const unsigned koff_smem = base + kOffsetSmem;
            #pragma unroll
            for (int i = 0; i < 128; i += 4) {
                asm volatile("ld.volatile.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(c[i]), "=r"(c[i + 1]), "=r"(c[i + 2]), "=r"(c[i + 3])
                             : "r"(koff_smem));
            }
        }
#elif TPOW_LDS128_KOFFSET == 2
        if constexpr (!HEAD) {
            const unsigned koff_smem = base + kOffsetSmem;
            #pragma unroll
            for (int i = 0; i < 128; i += 4) {
                asm volatile("ld.volatile.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(c[i]), "=r"(c[i + 1]), "=r"(c[i + 2]), "=r"(c[i + 3])
                             : "r"(koff_smem));
            }
        } else {
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = kOffset;
        }
#elif TPOW_LDS128_KOFFSET == 4
        if constexpr (HEAD) {
            const unsigned koff_smem = base + kOffsetSmem;
            #pragma unroll
            for (int i = 0; i < 128; i += 4) {
                asm volatile("ld.volatile.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(c[i]), "=r"(c[i + 1]), "=r"(c[i + 2]), "=r"(c[i + 3])
                             : "r"(koff_smem));
            }
        } else {
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = next[i];
        }
#else
        if constexpr (kUseZeroInit) {
            // t==0, i==0, j==0 uses compile-time ScaleOut::Zero (IGMMA ..., RZ, !UPT) -> 0 init MOVs!
            (void)0;
        } else if constexpr (HEAD && kBIsU8) {
            const int r_loc = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
            const uint32_t init0 = kHeadLayerOffset - (__ldg(row_sum_in + row + r_loc) << 7);
            const uint32_t init1 = kHeadLayerOffset - (__ldg(row_sum_in + row + r_loc + 8) << 7);
            #pragma unroll
            for (int i = 0; i < 128; i += 4) {
                c[i + 0] = init0; c[i + 1] = init0;
                c[i + 2] = init1; c[i + 3] = init1;
            }
        } else if constexpr (HEAD && !kHeadHideKoff) {
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = kHeadLayerOffset;
        } else {
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = next[i];
        }
#endif
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        uint32_t init0_next = kLayerOffset, init1_next = kLayerOffset;
        uint32_t corr0 = 0u, corr1 = 0u;
        if constexpr (kUseZeroInit) {
            // Compile-time ScaleOut::Zero (IGMMA ..., RZ, !UPT) on peeled t=0,
            // 2x unrolled t=1..14, and peeled t=15 (exact 4-copy footprint, -14r on !HEAD, 0-spill HEAD_ZERO_INIT!).
            auto run_kstep = [&](unsigned t, bool is_t0, bool is_t15) {
                const int s = t % kStages;
                issue(iter + (is_t15 ? 1u : 0u), is_t15 ? 0u : (t + 1u));
                wait_stage(ready + 8 * s, (t / kStages) & 1);
                // Give group 2 a head start on the epilogue while group 1 finishes K.
#if TPOW_BAR_ALIGNED
                if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync.aligned 4, 256;" ::: "memory");
#else
                if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
#endif
                if (!is_t0) {
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);
                }
                cute::warpgroup_arrive();
#if TPOW_CLEAN_GDESC
                uint64_t da_b = (xhigh_c | ax) + s * (kStageBytes / 16);
                uint64_t db_b = (high_c  | bw) + s * (kStageBytes / 16);
                asm volatile("" : "+l"(da_b), "+l"(db_b));
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                    unsigned poff = ((i ^ int(reversed)) * kPanelBytes) / 16;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        const bool add_c = !(is_t0 && i == 0 && j == 0);
                        mma(da_b + (poff + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            db_b + (poff + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, add_c,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }
#else
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                    unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        const bool add_c = !(is_t0 && i == 0 && j == 0);
                        mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, add_c,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }
#endif
#if TPOW_BAR_ALIGNED
                if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive.aligned 4, 256;" ::: "memory");
#else
                if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
#endif
                if (wg == 2) {
                    if (!(t & 1)) return;
                    cute::warpgroup_wait<2>();
                    release_stage<M, N, 0u>(release, wg);
                }
#if TPOW_HEAD_WGMMA
                if (HEAD && is_t15 && wg == 2) {
                    cute::warpgroup_wait<1>();
#if TPOW_BAR_ALIGNED
                    asm volatile("barrier.sync.aligned 3, 128;" ::: "memory");
#else
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
#endif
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
#if TPOW_BAR_ALIGNED
                    asm volatile("barrier.sync.aligned 3, 128;" ::: "memory");
#else
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
#endif
                    if (tid == 256)
                        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                     :: "r"(base + kHeadBarOffset) : "memory");
                }
#endif
                if (is_t15) {
                    if constexpr (!HEAD || TPOW_HEAD_FIRST_BIAS) {
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                            asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                         : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                        }
                    }
                    const int r_loc = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
                    constexpr uint32_t kNeg128Q = uint32_t(0u - 128u) * tpow::Q_MUL;
                    corr0 = __ldg(row_sum_in + row + r_loc)     * kNeg128Q;
                    corr1 = __ldg(row_sum_in + row + r_loc + 8) * kNeg128Q;
                }
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                if (!HEAD || TPOW_HEAD_RED || !is_t15) {
                    if (s == 0) release_stage<M, N, 0u>(release, wg);
                    else        release_stage<M, N, 1u>(release, wg);
                }
#if TPOW_W5_PREFETCH
                if (HEAD && !is_t0 && !is_t15 && t == 12 && tile.load_bias) {
                    const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                    if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                }
#endif
            };
            run_kstep(0u, true, false);
            #pragma unroll 2
            for (unsigned t = 1; t < 15; ++t) run_kstep(t, false, false);
            run_kstep(15u, false, true);
        } else if constexpr (TPOW_RING4) {
            // 4 x K128 SMEM ring (32 k-steps, 56 KiB/stage, 4 IGMMAs/stage):
            //   WAIT1 == 0: wait<0> + L=3 prefetch lookahead (4,608 cyc = +50% over 2xK256).
            //   WAIT1 == 1: wait<1> continuous WGMMA overlap + L=2 prefetch lookahead (3,072 cyc).
            // NOTE: Keep c[128] strictly inside a plain unrolled for-loop (NEVER capture c[] in a lambda!),
            // so nvcc keeps all 128 accumulators in GPRs (0 stack, 0 spills, 128/0/128 MOVk!).
            static_assert(TPOW_RING4_UNROLL == 4 || TPOW_RING4_UNROLL == 8);
            auto release_s = [&](unsigned slot) {
                if      (slot == 0u) release_stage<M, N, 0u>(release, wg);
                else if (slot == 1u) release_stage<M, N, 1u>(release, wg);
                else if (slot == 2u) release_stage<M, N, 2u>(release, wg);
                else                 release_stage<M, N, 3u>(release, wg);
            };
            auto load_w5_slot2 = [&]() {
#if TPOW_HEAD_WGMMA
#if TPOW_BAR_ALIGNED
                asm volatile("barrier.sync.aligned 3, 128;" ::: "memory");
#else
                asm volatile("barrier.sync 3, 128;" ::: "memory");
#endif
                // Load 8 KiB W5 into WG2's own consumed X slab of slot 2 (base + 2*kStageBytes + 16 KiB).
                // Strictly disjoint from slot 2's WG0/WG1 X, slot 2's W, and slot 3's part staging!
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
                const unsigned dst5 = base + 2u * kStageBytes + 2u * 8192u;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048u + (tid & 127u) * 16u;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
#if TPOW_BAR_ALIGNED
                asm volatile("barrier.sync.aligned 3, 128;" ::: "memory");
#else
                asm volatile("barrier.sync 3, 128;" ::: "memory");
#endif
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
#endif
            };
            if constexpr (TPOW_RING4_WAIT1) {
                // Peel ONLY t=0 before loop, then run g=0..7 with 4 steps/iter (t=4g+1..4g+4),
                // breaking out of the loop at t=31 (g==7, u==2) after warpgroup_wait<0>()!
                // Result:
                //   - Loop header has STATICALLY INVARIANT gsb0 == 1 on BOTH entry and back-edge
                //     -> ptxas 13.4 emits true WARPGROUP.DEPBAR.LE gsb0, 0x1 (NOT 0x0 serialization!).
                //   - Only 1 + 4 = 5 code copies (20 IGMMAs) instead of 8 (32 IGMMAs) -> <= 158r, 0 spills!
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                // --- Peeled t = 0 (s = 0): gsb0 0 -> 1 ---
                {
                    issue(iter, 2u);
                    wait_stage(ready + 0u, 0u);
                    cute::warpgroup_arrive();
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }

                // --- Steady-state loop g = 0..7: t = 4g+1 (s=1), 4g+2 (s=2), 4g+3 (s=3), [if g<7: 4g+4 (s=0)] ---
                #pragma unroll 1
                for (unsigned g = 0u; g < 8u; ++g) {
                    const unsigned par = g & 1u;
                    // Step u=0: t = 4g+1 (s=1, prev_s=0)
                    {
                        const unsigned t = g * 4u + 1u;
                        issue(iter, t + 2u);
                        wait_stage(ready + 8u, par);
                        cute::warpgroup_arrive();
                        constexpr unsigned slab = (1u * kStageBytes) / 16u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 0u>(release, wg);
                    }
                    // Step u=1: t = 4g+2 (s=2, prev_s=1)
                    {
                        const unsigned t = g * 4u + 2u;
                        const unsigned nt = t + 2u;
                        issue(iter + (nt >> 5), nt & 31u);
                        wait_stage(ready + 16u, par);
                        cute::warpgroup_arrive();
                        constexpr unsigned slab = (2u * kStageBytes) / 16u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 1u>(release, wg);
                    }
                    // Step u=2: t = 4g+3 (s=3, prev_s=2) -- breaks out when g == 7 (t == 31)!
                    {
                        const unsigned t = g * 4u + 3u;
                        const unsigned nt = t + 2u;
                        issue(iter + (nt >> 5), nt & 31u);
                        wait_stage(ready + 24u, par);
#if TPOW_BAR_ALIGNED
                        if (g == 7u && wg == 1) asm volatile("barrier.sync.aligned 4, 256;" ::: "memory");
#else
                        if (g == 7u && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
#endif
                        cute::warpgroup_arrive();
                        constexpr unsigned slab = (3u * kStageBytes) / 16u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
#if TPOW_BAR_ALIGNED
                        if (g == 7u && wg == 2) asm volatile("barrier.arrive.aligned 4, 256;" ::: "memory");
#else
                        if (g == 7u && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
#endif
                        if (g == 7u) break;
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 2u>(release, wg);
                    }
                    // Step u=3: t = 4g+4 (s=0, prev_s=3, parity = par ^ 1; only reached for g < 7 -> t <= 28!)
                    {
                        const unsigned t = g * 4u + 4u;
                        issue(iter, t + 2u);
                        wait_stage(ready + 0u, par ^ 1u);
                        cute::warpgroup_arrive();
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 3u>(release, wg);
#if TPOW_W5_PREFETCH
                        if (HEAD && g == 5u && tile.load_bias) {
                            const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                            if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                        }
#endif
                    }
                }
                // Post-loop t == 31 tail (gsb0 == 2 on entry -> retire s=2 via wait<1>, then drain s=3 via wait<0>!)
                if constexpr (HEAD && !TPOW_HEAD_RED) {
                    if (wg == 2) {
                        cute::warpgroup_wait<1>();
                        load_w5_slot2();
                    }
                    if constexpr (TPOW_HEAD_FIRST_BIAS) {
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                            asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                         : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                        }
                    }
                } else {
                    cute::warpgroup_wait<1>();
                    release_stage<M, N, 2u>(release, wg);
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                    }
                    if constexpr (kBIsU8 && !kU8ZeroInit) {
                        const unsigned next_it = (iter + 1u < steps) ? (iter + 1u) : 0u;
                        const unsigned tr_next = tile_at<M, N, Mega4>(bid, next_it, steps).row;
                        const int r_loc = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
                        init0_next = kLayerOffset - (__ldg(row_sum_in + tr_next * 192u + r_loc) << 7);
                        init1_next = kLayerOffset - (__ldg(row_sum_in + tr_next * 192u + r_loc + 8) << 7);
                    }
                }
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                if constexpr (!HEAD || TPOW_HEAD_RED) {
                    release_stage<M, N, 3u>(release, wg);
                }
            } else {
                // WAIT1 == 0: wait<0> + L=3 (4,608 cyc = +50%) lookahead.
#if TPOW_RING4_UNROLL == 8
                #pragma unroll 8
#else
                #pragma unroll 4
#endif
                for (unsigned t = 0; t < 32u; ++t) {
                    const unsigned s = t & 3u;
                    // Under L=3 on HEAD, slot 2 stays held through head_epilogue_wg (W5),
                    // so t==31 skips issue(iter+1, 2) and emits it right after releasing slots 2&3.
                    if (!HEAD || TPOW_HEAD_RED || t != 31u) {
                        const unsigned next_t = t + 3u;
                        issue(iter + (next_t >> 5), next_t & 31u);
                    }
                    wait_stage(ready + 8u * s, (t >> 2) & 1u);
#if TPOW_BAR_ALIGNED
                    if (t == unsigned(TPOW_STAGGER_T) && wg == 1) asm volatile("barrier.sync.aligned 4, 256;" ::: "memory");
#else
                    if (t == unsigned(TPOW_STAGGER_T) && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
#endif
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);
                    cute::warpgroup_arrive();
                    const unsigned slab = (s * kStageBytes) / 16u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
#if TPOW_BAR_ALIGNED
                    if (t == unsigned(TPOW_STAGGER_T) && wg == 2) asm volatile("barrier.arrive.aligned 4, 256;" ::: "memory");
#else
                    if (t == unsigned(TPOW_STAGGER_T) && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
#endif
                    if (HEAD && !TPOW_HEAD_RED && t == 31u && wg == 2) {
                        // s=2 (t=30) already completed warpgroup_wait<0>() at t=30; overlap W5 load with t=31!
                        load_w5_slot2();
                    }
                    if (t == 31u) {
                        if constexpr (!HEAD || TPOW_HEAD_FIRST_BIAS) {
                            #pragma unroll
                            for (int j = 0; j < 4; ++j) {
                                unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                             : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                            }
                        }
                        if constexpr (!HEAD) {
                            if constexpr (kBIsU8 && !kU8ZeroInit) {
                                const unsigned next_it = (iter + 1u < steps) ? (iter + 1u) : 0u;
                                const unsigned tr_next = tile_at<M, N, Mega4>(bid, next_it, steps).row;
                                const int r_loc = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
                                init0_next = kLayerOffset - (__ldg(row_sum_in + tr_next * 192u + r_loc) << 7);
                                init1_next = kLayerOffset - (__ldg(row_sum_in + tr_next * 192u + r_loc + 8) << 7);
                            }
                        }
                    }
                    cute::warpgroup_wait<0>();
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);
                    if (!HEAD || TPOW_HEAD_RED || t < 30u) {
                        release_s(s);
                    }
#if TPOW_W5_PREFETCH
                    if (HEAD && t == 24u && tile.load_bias) {
                        const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                        if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                    }
#endif
                }
            }
        } else {
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
#if TPOW_BAR_ALIGNED
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync.aligned 4, 256;" ::: "memory");
#else
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
#endif
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
#if TPOW_CLEAN_GDESC
            uint64_t da_b = (xhigh_c | ax) + s * (kStageBytes / 16);
            uint64_t db_b = (high_c  | bw) + s * (kStageBytes / 16);
            asm volatile("" : "+l"(da_b), "+l"(db_b));
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned poff = ((i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(da_b + (poff + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                        db_b + (poff + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
#else
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                        high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
#endif
#if TPOW_BAR_ALIGNED
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive.aligned 4, 256;" ::: "memory");
#else
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
#endif
            // WG0 issues both stages. The other groups may retire an even
            // stage once the immediately following odd stage has been submitted.
            if ((wg == 2) && true) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M, N, 0u>(release, wg);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
#if TPOW_BAR_ALIGNED
                asm volatile("barrier.sync.aligned 3, 128;" ::: "memory");
#else
                asm volatile("barrier.sync 3, 128;" ::: "memory");
#endif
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
#if TPOW_BAR_ALIGNED
                asm volatile("barrier.sync.aligned 3, 128;" ::: "memory");
#else
                asm volatile("barrier.sync 3, 128;" ::: "memory");
#endif
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
#endif
            if (t == 15) {
                if constexpr (!HEAD || TPOW_HEAD_FIRST_BIAS) {
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                    }
                }
                if constexpr (!HEAD) {
                    if constexpr (kBIsU8 && !kU8ZeroInit) {
                        const unsigned next_it = (iter + 1u < steps) ? (iter + 1u) : 0u;
                        const unsigned tr_next = tile_at<M, N, Mega4>(bid, next_it, steps).row;
                        const int r_loc = int(tid) / 32 * 16 + (int(tid) & 31) / 4;
                        init0_next = kLayerOffset - (__ldg(row_sum_in + tr_next * 192u + r_loc) << 7);
                        init1_next = kLayerOffset - (__ldg(row_sum_in + tr_next * 192u + r_loc + 8) << 7);
                    }
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if (!HEAD || TPOW_HEAD_RED || t != 15) {
                if (s == 0) release_stage<M, N, 0u>(release, wg);
                else        release_stage<M, N, 1u>(release, wg);
            }
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        }
        if constexpr (HEAD) {
            const unsigned head_stage = base + (TPOW_RING4 ? (3u * kStageBytes) : unsigned(kStageBytes));
#if TPOW_HEAD_WGMMA
            head_epilogue_wg<kHeadHideKoff>(c, row, col, tile_bias, part, head_stage,
                                            base + kHeadBarOffset, iter & 1, wg, elected, corr0, corr1, next,
                                            TPOW_HEAD_FIRST_BIAS ? first_bias : nullptr);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, head_stage, corr0, corr1);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            if (!TPOW_HEAD_RED) {
                if constexpr (TPOW_RING4) {
                    release_stage<M, N, 2u>(release, wg);
                    release_stage<M, N, 3u>(release, wg);
                    if constexpr (!TPOW_RING4_WAIT1) {
                        issue(iter + 1u, 2u);
                    }
                } else {
                    release_stage<M, N, 1u>(release, wg);
                }
            }
        } else {
#if TPOW_EPILOGUE_1PTR == 2
            epilogue<true>(c, tile.row, col, tile_bias, y_thr, first_bias, next, base + kOffsetSmem,
                           init0_next, init1_next, corr0, corr1, row_sum_out);
#else
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next, base + kOffsetSmem,
                           init0_next, init1_next, corr0, corr1, row_sum_out);
#endif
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

#if TPOW_JIT_L0L1
// ── H-P Step 2: JIT L0(it+2) 17th-Stage inside L1 (<=160r, 0 spills, 0 stack) ─
//
// Register discipline (why this hits <=160r with 0 spills unlike naive versions):
//   1. All L0/L1 pointers live in __grid_constant__ L0L1Args (ULDC/c[0x0], 0 GPRs live across L1).
//   2. L0 reuses L1's single 128-reg accumulator array `c[128]` (ScaleOut::Zero -> 2 IGMMA ->
//      epilogue -> fused 128 MOVk reinit of `c[128] = kLayerOffset`). Never a second c0[128]!
//   3. L0 runs in a separate peeled gap block outside L1's steady-state t=0..15 k-loop.
//   4. Single unified loop (0..steps-1) runs L1 (t=0..15, peeled t=15) + pair-packed l1_epilogue_pp
//      + mark_l1_consumed, then either L0(iter+k_pro) (Reinit=true) or MOVk reinit (when iter+1<steps).
//      Point-of-use get_s1_p() / is_warp0_elected() keep all 6 instantiations <=160r, 0 spills, 8b.
template<bool Full, int M, int N>
#if defined(__CUDACC_VER_MAJOR__) && (__CUDACC_VER_MAJOR__ > 12 || (__CUDACC_VER_MAJOR__ == 12 && __CUDACC_VER_MINOR__ >= 5))
__global__ void __maxnreg__(160) __cluster_dims__(M * N, 1, 1)
#else
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
#endif
hidden_l0l1(const __grid_constant__ tpow_l0_ring::L0L1Args args) {
    static_assert((M == 2 && (N == 8 || N == 4)) || (M == 1 && N == 2));
    static_assert(TPOW_IGMMA_U8 == 0 && !kBIsU8 && !kU8ZeroInit, "H-P Step 2 targets S8xS8 baseline");
    static_assert(TPOW_X_SWIZZLE == 64 && TPOW_W_SWIZZLE == 32, "H-P Step 2 keeps X=SW64, W=SW32");
    static_assert(kL0Smem <= 232448, "SMEM must stay within 227 KiB Hopper max");

    using namespace tpow_l0_ring;
    const unsigned steps = Full ? kTilesPerBlock : args.steps;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned tid = threadIdx.x;
    constexpr int consumers = M + N - 1;

    if (tid == 0u) {
        const unsigned r_bar = base + kL0Stages * kL0StageBytes;
        const unsigned e_bar = r_bar + 8u * kL0Stages;
        #pragma unroll
        for (int s = 0; s < kL0Stages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(r_bar + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(e_bar + s * 8), "r"(consumers));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        // Atomic consensus admission handshake: single 32-bit word (bit 31 = kAbortBit, bits 0..30 = alive).
        // Guarantees all 132 CTAs unanimously COMMIT (alive==132, bit31==0) or unanimously ABORT (bit31==1).
        uint32_t* sb = args.sync_buf;
        uint32_t prev;
        asm volatile("atom.acq_rel.gpu.global.add.u32 %0, [%1], 1;"
                     : "=r"(prev) : "l"(sb + kAliveStateOff) : "memory");
        uint32_t ab = 0u;
        if (prev & kAbortBit) {
            ab = 1u;
        } else if (prev + 1u < 132u) {
            uint32_t spins = 0u;
            while (true) {
                uint32_t st;
                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];"
                             : "=r"(st) : "l"(sb + kAliveStateOff) : "memory");
                if (st & kAbortBit) { ab = 1u; break; }
                if (st >= 132u)     { ab = 0u; break; }
                if (++spins >= args.max_wait_iters) {
                    uint32_t cur = st;
                    while (true) {
                        if (cur & kAbortBit) { ab = 1u; break; }
                        if (cur >= 132u)     { ab = 0u; break; }
                        uint32_t old;
                        asm volatile("atom.cas.acq_rel.gpu.global.b32 %0, [%1], %2, %3;"
                                     : "=r"(old) : "l"(sb + kAliveStateOff), "r"(cur), "r"(cur | kAbortBit) : "memory");
                        if (old == cur) {
                            asm volatile("st.relaxed.gpu.global.u32 [%0], 1;" :: "l"(sb + kStickyAbortOff) : "memory");
                            ab = 1u;
                            break;
                        }
                        cur = old;
                    }
                    break;
                }
                asm volatile("nanosleep.u32 64;" ::: "memory");
            }
        }
        if (ab) {
            asm volatile("st.relaxed.gpu.global.u32 [%0], 1;" :: "l"(sb + kStickyAbortOff) : "memory");
        }
        *reinterpret_cast<uint32_t*>(storage + kL0HeadBarOffset) = ab;
    }
    asm volatile("barrier.sync 5, 384;" ::: "memory");
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    if (*reinterpret_cast<const uint32_t*>(storage + kL0HeadBarOffset) != 0u) return;

    auto is_warp0_elected = [&]() -> bool {
        unsigned t0;
        asm volatile("mov.u32 %0, %%tid.x;" : "=r"(t0));
        if (t0 >= 32u) return false;
        unsigned el;
        asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(el));
        return el != 0u;
    };
    const unsigned release = TPOW_HOIST_MAPA
        ? map_peer(base + kL0Stages * kL0StageBytes + 8u * kL0Stages, (tid & 31u) % (M * N))
        : (base + kL0Stages * kL0StageBytes + 8u * kL0Stages);
    const int wg = __shfl_sync(0xffffffffu, int(tid / 128u), 0);

    // Compute global CTA id on demand (0 live GPRs across c[128]!).
    auto get_bid = [&]() -> unsigned {
        unsigned b_iss;
        asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
        if constexpr (M == 1 && N == 2) {
            return b_iss + kMainBlocks + kMidBlocks;
        } else if constexpr (M == 2 && N == 4) {
            unsigned g_iss;
            asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_iss));
            return (g_iss < kMainBlocks) ? (b_iss + kMainBlocks) : b_iss;
        } else {
            return b_iss;
        }
    };

    // Only the low descriptor word changes for L1 (16-byte units).
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + unsigned(wg) * (64u * 8u);
    const uint32_t bw = low + 192u * 8u;
    constexpr uint64_t high_c  = wire::descriptor_high<TPOW_W_SWIZZLE>();
    constexpr uint64_t xhigh_c = wire::descriptor_high<TPOW_X_SWIZZLE>();

    // Helper: issue L0(k) TMA into Stage 1 (X_0: X_raw + b_0, X_1: W_0).
    // Preserves Stage 1 W_0/W_1 untouched for L1 KREUSE!
    auto issue_l0 = [&](unsigned k, bool do_wait_empty, unsigned empty_p) {
        if (is_warp0_elected()) {
            const unsigned r_bar = base + kL0Stages * kL0StageBytes;
            const unsigned e_bar = r_bar + 8u * kL0Stages;
            if (do_wait_empty) wait_empty(e_bar + 8u, int(empty_p));
            unsigned b_iss;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
            const unsigned bid = get_bid();
            const unsigned n_steps = Full ? kTilesPerBlock : args.steps;
            const auto l0 = l0_at<M, N>(bid, k, n_steps);
            const unsigned bar = r_bar + 8u;
            if (l0.pass >= 1u) {
                uint32_t* sb = args.sync_buf;
                bool ok;
                if (l0.is_tail) {
                    const unsigned chunk = l0_tail_chunk(n_steps);
                    const unsigned sub_slot = l0.slot_idx / chunk;
                    const unsigned off = (TPOW_L0_DISCARD ? kTailDiscardDoneOff : kTailConsumedOff)
                                       + sub_slot * kSyncStride;
                    ok = wait_sync_ge(sb + off, l0_war_target(l0.pass, chunk, true, TPOW_L0_DISCARD != 0),
                                      sb, args.max_wait_iters);
                } else {
                    const unsigned off = (TPOW_L0_DISCARD ? kDiscardDoneOff : kConsumedOff)
                                       + l0.slot_idx * kSyncStride;
                    ok = wait_sync_ge(sb + off, l0_war_target(l0.pass, 1u, false, TPOW_L0_DISCARD != 0),
                                      sb, args.max_wait_iters);
                }
                if (!ok) {
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 0;" :: "r"(bar) : "memory");
                    return;
                }
            }
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(kL0TxBytes) : "memory");
            const unsigned r = b_iss % unsigned(M), c_cl = (b_iss / unsigned(M)) % unsigned(N);
            // b_0 (1 KiB unicast)
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], 1024, [%2];"
                         :: "r"(base + kL0StageBytes + kL0BOff),
                            "l"(args.b0 + size_t(l0.col) * 256u), "r"(bar) : "memory");
            // X_raw (12 KiB SW64, multicast across N row-mates). Read-only source: evict_first only on final reader.
            uint64_t px;
            if (l0.evict_x_first)
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(px));
            else
                asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(px));
            constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
            constexpr unsigned xBytes = kL0XBytes / unsigned(N);
            const unsigned xoff = c_cl * xBytes;
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(base + kL0StageBytes + kL0XOff + xoff),
                            "l"(args.x_raw + size_t(l0.row) * kL0XBytes + xoff),
                            "r"(bar), "h"(uint16_t(rowMask << r)), "l"(px), "n"(xBytes) : "memory");
            // W_0 (16 KiB SW64, multicast across M col-mates for M==2, unicast for M==1).
            uint64_t pw;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pw));
            if constexpr (M == 1) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1], 16384, [%2], %3;"
                             :: "r"(base + kL0StageBytes + kL0WOff),
                                "l"(args.w0_sw64 + size_t(l0.col) * kL0WBytes),
                                "r"(bar), "l"(pw) : "memory");
            } else {
                constexpr unsigned colMask = (1u << M) - 1u;
                constexpr unsigned wBytes = kL0WBytes / unsigned(M);
                const unsigned woff = r * wBytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(base + kL0StageBytes + kL0WOff + woff),
                                "l"(args.w0_sw64 + size_t(l0.col) * kL0WBytes + woff),
                                "r"(bar), "h"(uint16_t(colMask << (M * c_cl))), "l"(pw), "n"(wBytes) : "memory");
            }
        }
    };

    // Helper: run L0(k) compute + .wb store + ready_l0 release + Stage 1 release.
    // Always reinit_next=true in Loop 1; prologue runs 128 MOVk once after the loop (0 runtime branch!).
    auto run_l0_body = [&](unsigned k, unsigned ready_p, uint32_t* acc, auto reinit_tag) {
        constexpr bool Reinit = decltype(reinit_tag)::value;
        wait_stage(base + kL0Stages * kL0StageBytes + 8u, ready_p);
        const uint64_t da = desc_sw64(base + kL0StageBytes + kL0XOff + unsigned(wg) * 4096u);
        const uint64_t db = desc_sw64(base + kL0StageBytes + kL0WOff);
        #pragma unroll
        for (int i = 0; i < 128; ++i) cute::warpgroup_fence_operand(acc[i]);
        cute::warpgroup_arrive();
        mma_l0_s8s8(da,        db,        acc, false);
        mma_l0_s8s8(da + 2ull, db + 2ull, acc, true);
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (int i = 0; i < 128; ++i) cute::warpgroup_fence_operand(acc[i]);

        const unsigned bid = get_bid();
        const unsigned n_steps = Full ? kTilesPerBlock : args.steps;
        const auto l0 = l0_at<M, N>(bid, k, n_steps);
        unsigned t_epi;
        asm volatile("mov.u32 %0, %%tid.x;" : "=r"(t_epi));
        const int r_loc = int(t_epi / 32u) * 16 + int(t_epi & 31u) / 4;
        const int lane  = int(t_epi & 3u);
        int8_t* p0_base = args.x_ring + act_offset_tile(l0.col << 1, l0.ring_row)
                          + unsigned(r_loc & ~63) * 128u + wire::xvec<TPOW_X_SWIZZLE>(r_loc & 63, lane);

        #pragma unroll
        for (int g = 0; g < 4; ++g) {
            uint32_t z0[4], z1[4];
            #pragma unroll
            for (int q = 0; q < 4; ++q) {
                uint32_t p0[2], p1[2];
                #pragma unroll
                for (int jj = 0; jj < 2; ++jj) {
                    const int j = 2 * q + jj;
                    uint2 bv;
                    const unsigned b_smem = base + kL0StageBytes + kL0BOff + unsigned((g * 64 + j * 8 + lane * 2) * 4);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(bv.x), "=r"(bv.y) : "r"(b_smem) : "memory");
                    const int a0 = g * 32 + j * 4;
                    const int a1 = a0 + 2;
                    p0[jj] = __byte_perm(acc[a0]     * tpow::Q_MUL + bv.x, acc[a0 + 1] * tpow::Q_MUL + bv.y, 0x7373);
                    p1[jj] = __byte_perm(acc[a1]     * tpow::Q_MUL + bv.x, acc[a1 + 1] * tpow::Q_MUL + bv.y, 0x7373);
                }
                z0[q] = __byte_perm(p0[0], p0[1], 0x5410);
                z1[q] = __byte_perm(p1[0], p1[1], 0x5410);
            }
            const unsigned base_disp = (g >= 2 ? kActStride : 0u) + (g & 1 ? 4096u : 0u);
            int8_t* dst0 = p0_base + base_disp;
            // Write-back L2 (.wb), NO .cs so dirty lines remain resident in L2!
            asm volatile("st.global.wb.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst0), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
            asm volatile("st.global.wb.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst0 + 8u * TPOW_X_SWIZZLE), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
        }
        // Compile-time barrier IDs 1,2,3 (keeps ptxas used barriers = 8, not 16!).
        if (wg == 0)      asm volatile("barrier.sync 1, 128;" ::: "memory");
        else if (wg == 1) asm volatile("barrier.sync 2, 128;" ::: "memory");
        else              asm volatile("barrier.sync 3, 128;" ::: "memory");
        if ((t_epi & 127u) == 0u) {
            const unsigned off = (l0.is_tail ? kTailReadyL0Off : kReadyL0Off) + l0.slot_idx * kSyncStride;
            asm volatile("fence.proxy.async.global;" ::: "memory");
            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(args.sync_buf + off) : "memory");
        }
        release_stage<M, N, 1u>(release, wg);
        // Reinitialize acc[0..127] = kLayerOffset when all epilogue temps are completely dead (0 extra regs!).
        if constexpr (Reinit) {
            #pragma unroll
            for (int i = 0; i < 128; ++i)
                asm volatile("mov.b32 %0, %1;" : "=r"(acc[i]) : "n"(kLayerOffset));
        }
    };

    // Helper: mark L1(iter) finished reading its ring slot (and optional 16th-reader L2 discard).
    auto mark_l1_consumed = [&](unsigned it) {
        unsigned t_mc;
        asm volatile("mov.u32 %0, %%tid.x;" : "=r"(t_mc));
        const unsigned bid = get_bid();
        const unsigned n_steps = Full ? kTilesPerBlock : args.steps;
        unsigned slot_idx, pass, sub_slot;
        bool is_tail;
        const unsigned ring_row = l1_ring_row<M, N>(bid, it, n_steps, slot_idx, pass, is_tail, sub_slot);
#if TPOW_L0_DISCARD
        if (t_mc == 0u) {
            uint32_t old;
            asm volatile("fence.proxy.async.global;" ::: "memory");
            if (is_tail) {
                const unsigned chunk = l0_tail_chunk(n_steps);
                asm volatile("atom.acq_rel.gpu.global.add.u32 %0, [%1], 1;"
                             : "=r"(old) : "l"(args.sync_buf + kTailConsumedOff + sub_slot * kSyncStride) : "memory");
                *reinterpret_cast<uint32_t*>(storage + kL0HeadBarOffset + 4u) =
                    (old == 16u * chunk * (pass + 1u) - 1u) ? 1u : 0u;
            } else {
                asm volatile("atom.acq_rel.gpu.global.add.u32 %0, [%1], 1;"
                             : "=r"(old) : "l"(args.sync_buf + kConsumedOff + slot_idx * kSyncStride) : "memory");
                *reinterpret_cast<uint32_t*>(storage + kL0HeadBarOffset + 4u) =
                    (old == 16u * (pass + 1u) - 1u) ? 1u : 0u;
            }
        }
        asm volatile("barrier.sync 5, 384;" ::: "memory");
        const bool is_last = *reinterpret_cast<const uint32_t*>(storage + kL0HeadBarOffset + 4u) != 0u;
        if (is_last) {
            if (is_tail) {
                const unsigned chunk = l0_tail_chunk(n_steps);
                for (unsigned u = 0u; u < chunk; ++u) {
                    discard_row_tile_l2(args.x_ring, kMainRingRows + sub_slot * chunk + u, t_mc);
                }
            } else {
                discard_row_tile_l2(args.x_ring, ring_row, t_mc);
            }
            asm volatile("barrier.sync 5, 384;" ::: "memory");
            if (t_mc == 0u) {
                const unsigned off = is_tail
                    ? (kTailDiscardDoneOff + sub_slot * kSyncStride)
                    : (kDiscardDoneOff + slot_idx * kSyncStride);
                asm volatile("fence.acq_rel.gpu;" ::: "memory");
                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(args.sync_buf + off) : "memory");
            }
        }
#else
        (void)ring_row;
        if (t_mc == 0u) {
            const unsigned off = is_tail
                ? (kTailConsumedOff + sub_slot * kSyncStride)
                : (kConsumedOff + slot_idx * kSyncStride);
            asm volatile("fence.proxy.async.global;" ::: "memory");
            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(args.sync_buf + off) : "memory");
        }
#endif
    };

    // Split t==0 (with L0 ready wait_sync_ge) from t==1..15 so wait_sync_ge is NEVER unrolled 4x inside the k-loop!
    auto issue_l1_t0 = [&](unsigned it) {
        const unsigned n_steps = Full ? kTilesPerBlock : args.steps;
        if (it < n_steps && is_warp0_elected()) {
            unsigned b_iss;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
            const unsigned bid = get_bid();
            const auto tile = l1_tile_l0l1<M, N>(bid, it, n_steps);
            unsigned slot_idx, pass, sub_slot;
            bool is_tail;
            const unsigned ring_row = l1_ring_row<M, N>(bid, it, n_steps, slot_idx, pass, is_tail, sub_slot);
            const unsigned r_bar = base + kL0Stages * kL0StageBytes;
            const unsigned e_bar = r_bar + 8u * kL0Stages;
            bool ok;
            {
                uint32_t* sb = args.sync_buf;
                const unsigned off = (is_tail ? kTailReadyL0Off : kReadyL0Off) + slot_idx * kSyncStride;
                ok = wait_sync_ge(sb + off, 48u * (pass + 1u), sb, args.max_wait_iters);
                if (ok) asm volatile("fence.proxy.async.global;" ::: "memory");
            }
            if (it != 0u) wait_empty(e_bar, 1);
            if (!ok) {
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 0;" :: "r"(r_bar) : "memory");
                return;
            }
            const auto tx = transfer_l0l1(tile, it, 0u);
            const unsigned col = tile.col * 256u;
            const unsigned dst = base;
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(r_bar), "r"(tx.bytes) : "memory");
            const unsigned r = b_iss % unsigned(M), c_cl = (b_iss / unsigned(M)) % unsigned(N);
            if (tx.x) {
                uint64_t activation;
#if TPOW_L0_USE_EVICT_LAST
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(activation));
#else
                asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
#endif
                const int8_t* input = args.x_ring + act_offset_tile(tx.panel, ring_row);
                constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                constexpr unsigned perPanel = unsigned(N) / 2u;
                constexpr unsigned bytes = kXBytes / perPanel;
                const unsigned half = c_cl / perPanel;
                const unsigned offset = (c_cl % perPanel) * bytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + half * kPanelBytes + offset),
                                "l"(input + half * kActStride + offset), "r"(r_bar),
                                "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2u; ++p) {
                        const int8_t* src = args.w1 + ((tx.panel + p) * 4096u + col) * 128u;
                        unsigned b_dst = dst + p * kPanelBytes + kXBytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b_dst), "l"(src), "r"(r_bar), "l"(policy) : "memory");
                    }
                } else {
                    constexpr unsigned colMask = (1u << M) - 1u;
                    const int8_t* src = args.w1 + ((tx.panel + r) * 4096u + col) * 128u;
                    unsigned b_dst = dst + r * kPanelBytes + kXBytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(b_dst), "l"(src), "r"(r_bar),
                                    "h"(uint16_t(colMask << (M * c_cl))), "l"(policy), "n"(kWBytes) : "memory");
                }
            }
        }
    };

    auto issue_l1_k = [&](unsigned it, unsigned t, unsigned s1_p) {
        if (is_warp0_elected()) {
            unsigned b_iss;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
            const unsigned bid = get_bid();
            const unsigned n_steps = Full ? kTilesPerBlock : args.steps;
            const auto tile = l1_tile_l0l1<M, N>(bid, it, n_steps);
            unsigned slot_idx, pass, sub_slot;
            bool is_tail;
            const unsigned ring_row = l1_ring_row<M, N>(bid, it, n_steps, slot_idx, pass, is_tail, sub_slot);
            const auto tx = transfer_l0l1(tile, it, t);
            const unsigned col = tile.col * 256u;
            const unsigned s = t & 1u;
            const unsigned dst = base + s * kL0StageBytes;
            const unsigned r_bar = base + kL0Stages * kL0StageBytes;
            const unsigned e_bar = r_bar + 8u * kL0Stages;
            const unsigned bar = r_bar + 8u * s;
            if (s == 0u) wait_empty(e_bar, int(1u ^ ((t / kL0Stages) & 1u)));
            else         wait_empty(e_bar + 8u, int(1u ^ ((t / kL0Stages) & 1u) ^ s1_p));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kL0BiasOffset + tile.bank * kBiasBytes),
                                "l"(args.b1 + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = b_iss % unsigned(M), c_cl = (b_iss / unsigned(M)) % unsigned(N);
            if (tx.x) {
                uint64_t activation;
#if TPOW_L0_USE_EVICT_LAST
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(activation));
#else
                asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
#endif
                const int8_t* input = args.x_ring + act_offset_tile(tx.panel, ring_row);
                constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                constexpr unsigned perPanel = unsigned(N) / 2u;
                constexpr unsigned bytes = kXBytes / perPanel;
                const unsigned half = c_cl / perPanel;
                const unsigned offset = (c_cl % perPanel) * bytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + half * kPanelBytes + offset),
                                "l"(input + half * kActStride + offset), "r"(bar),
                                "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2u; ++p) {
                        const int8_t* src = args.w1 + ((tx.panel + p) * 4096u + col) * 128u;
                        unsigned b_dst = dst + p * kPanelBytes + kXBytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b_dst), "l"(src), "r"(bar), "l"(policy) : "memory");
                    }
                } else {
                    constexpr unsigned colMask = (1u << M) - 1u;
                    const int8_t* src = args.w1 + ((tx.panel + r) * 4096u + col) * 128u;
                    unsigned b_dst = dst + r * kPanelBytes + kXBytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(b_dst), "l"(src), "r"(bar),
                                    "h"(uint16_t(colMask << (M * c_cl))), "l"(policy), "n"(kWBytes) : "memory");
                }
            }
        }
    };

    // Single 128-reg accumulator reused across prologue L0, L1, and gap L0 (0 duplicate c0[128]!).
    uint32_t c[128];

    // ── Prologue: compute L0(0..k_pro-1) (single loop, 0 code duplication!) ──
    {
        const unsigned k_pro0 = (M == 1 && N == 2) ? l0_prologue_count<M, N>(get_bid(), steps) : 2u;
        #pragma unroll 1
        for (unsigned j = 0u; j < k_pro0; ++j) {
            issue_l0(j, j != 0u, (j - 1u) & 1u);
            run_l0_body(j, j & 1u, c, std::false_type{});
        }
    }
    // Initialize c[0..127] = kLayerOffset once after prologue (128 MOVk, 0 live across issue_l1_t0!).
    issue_l1_t0(0u);
    #pragma unroll
    for (int i = 0; i < 128; ++i) asm volatile("mov.b32 %0, %1;" : "=r"(c[i]) : "n"(kLayerOffset));

    // Compute s1_p strictly at point-of-use (0 live GPR/predicate across t=0..15 or epilogue).
    auto get_s1_p = [&](unsigned it) -> unsigned {
        if constexpr (M == 1 && N == 2) {
            const unsigned ns = Full ? kTilesPerBlock : args.steps;
            const unsigned kp = l0_prologue_count<M, N>(get_bid(), ns);
            return (it < (ns - kp)) ? (it & 1u) : 0u;
        } else {
            const unsigned ns = Full ? kTilesPerBlock : args.steps;
            return (it < (ns - 2u)) ? (it & 1u) : 0u;
        }
    };

    // Exact baseline warpgroup_wait control flow (0 C7519, 0 stack frame!), peeling t=15 (issue_l1_t0)!
    auto run_l1_kstep = [&](unsigned iter, unsigned t, bool is_t15) {
        const unsigned s = t & 1u;
        if (is_t15) issue_l1_t0(iter + 1u);
        else        issue_l1_k(iter, t + 1u, (s == 0u) ? get_s1_p(iter) : 0u);
        const unsigned rp = (s == 0u) ? ((t / kL0Stages) & 1u) : (((t / kL0Stages) & 1u) ^ get_s1_p(iter));
        wait_stage(base + kL0Stages * kL0StageBytes + 8u * s, rp);
        if (is_t15 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            unsigned slab = (s * kL0StageBytes + unsigned(i) * kPanelBytes) / 16u;
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                    high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                    std::make_index_sequence<128>{});
            }
            cute::warpgroup_commit_batch();
        }
        if (is_t15 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
        if (wg == 2) {
            if (!(t & 1u)) return;
            cute::warpgroup_wait<2>();
            release_stage<M, N, 0u>(release, wg);
        }
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        if (s == 0u) release_stage<M, N, 0u>(release, wg);
        else         release_stage<M, N, 1u>(release, wg);
    };

    // Low-pressure pair-packed L1 epilogue (8 live temps vs 32 in v[2][16]; leaves baseline epilogue untouched!).
    auto l1_epilogue_pp = [&](uint32_t* acc, int row_tile, int col_chan, const uint32_t* tile_bias) {
        unsigned t_epi;
        asm volatile("mov.u32 %0, %%tid.x;" : "=r"(t_epi));
        const int r_loc = int(t_epi / 32u) * 16 + int(t_epi & 31u) / 4;
        const int lane  = int(t_epi & 3u);
        int8_t* p0_base = args.y1 + act_offset_tile(unsigned(col_chan) >> 7, unsigned(row_tile))
                          + unsigned(r_loc & ~63) * 128u + wire::xvec<TPOW_X_SWIZZLE>(r_loc & 63, lane);
        #pragma unroll
        for (int g = 0; g < 4; ++g) {
            uint32_t z0[4], z1[4];
            #pragma unroll
            for (int q = 0; q < 4; ++q) {
                uint32_t p0[2], p1[2];
                #pragma unroll
                for (int jj = 0; jj < 2; ++jj) {
                    const int j = 2 * q + jj;
                    uint2 bv;
                    const unsigned b_smem = __cvta_generic_to_shared(tile_bias + g * 64 + j * 8 + lane * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(bv.x), "=r"(bv.y) : "r"(b_smem) : "memory");
                    const int a0 = g * 32 + j * 4;
                    const int a1 = a0 + 2;
                    p0[jj] = __byte_perm(acc[a0]     * tpow::Q_MUL + bv.x, acc[a0 + 1] * tpow::Q_MUL + bv.y, 0x7373);
                    p1[jj] = __byte_perm(acc[a1]     * tpow::Q_MUL + bv.x, acc[a1 + 1] * tpow::Q_MUL + bv.y, 0x7373);
                }
                z0[q] = __byte_perm(p0[0], p0[1], 0x5410);
                z1[q] = __byte_perm(p1[0], p1[1], 0x5410);
            }
            const unsigned base_disp = (g >= 2 ? kActStride : 0u) + (g & 1 ? 4096u : 0u);
            int8_t* dst0 = p0_base + base_disp;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst0), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst0 + 8u * TPOW_X_SWIZZLE), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
        }
    };

    // ── Single unified L1 + peeled L0 gap loop (0 Loop1->Loop2 CSE, ~2.5 Ki instrs!) ──
    #pragma unroll 1
    for (unsigned iter = 0u; iter < steps; ++iter) {
        #pragma unroll 2
        for (unsigned t = 0u; t < 15u; ++t) {
            run_l1_kstep(iter, t, false);
        }
        run_l1_kstep(iter, 15u, true);
        {
            const unsigned bid = get_bid();
            const unsigned n_steps = Full ? kTilesPerBlock : args.steps;
            const auto tile = l1_tile_l0l1<M, N>(bid, iter, n_steps);
            const uint32_t* tile_bias = reinterpret_cast<const uint32_t*>(storage + kL0BiasOffset) + tile.bank * 256u;
            l1_epilogue_pp(c, int(tile.row), int(tile.col) * 256, tile_bias);
            mark_l1_consumed(iter);
            const unsigned b2 = get_bid();
            const unsigned ns2 = Full ? kTilesPerBlock : args.steps;
            const unsigned k_pro2 = (M == 1 && N == 2) ? l0_prologue_count<M, N>(b2, ns2) : 2u;
            if (iter < (ns2 - k_pro2)) {
                const unsigned k_l0 = iter + k_pro2;
                const unsigned p_l0 = iter & 1u;
                issue_l0(k_l0, true, 1u ^ p_l0);
                run_l0_body(k_l0, p_l0, c, std::true_type{});
            } else if (iter + 1u < ns2) {
                #pragma unroll
                for (int i = 0; i < 128; ++i)
                    asm volatile("mov.b32 %0, %1;" : "=r"(c[i]) : "n"(kLayerOffset));
            }
        }
    }

    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
#endif

#if TPOW_CAN_PERSIST_L234
__device__ __forceinline__ void wait_done_ge(const uint32_t* ptr, uint32_t target) {
    uint32_t v;
    do {
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(ptr) : "memory");
        if (v >= target) break;
        asm volatile("nanosleep.u32 64;" ::: "memory");
    } while (true);
}

__device__ __forceinline__ unsigned elect_one_lane() {
    unsigned e;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(e));
    return e;
}

#if !TPOW_RING4
template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden_persist_l234(const int8_t* __restrict__ act0,
               const int8_t* __restrict__ act1,
               const int8_t* __restrict__ w_all,
               const uint32_t* __restrict__ b_all,
               const uint2* __restrict__ w5p,
               uint32_t* __restrict__ part,
               uint32_t* __restrict__ done,
               uint32_t* __restrict__ meta) {
    constexpr unsigned steps = kTilesPerBlock;
    constexpr size_t kWLayerStride = size_t(4096) * 4096;
    constexpr size_t kBLayerStride = 4096u;
    constexpr unsigned kReadyOff = kStages * kStageBytes;
    constexpr unsigned kEmptyOff = kReadyOff + 8u * kStages;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    static_assert(TPOW_IGMMA_U8 == 0 && TPOW_HEAD_WGMMA != 0 && TPOW_EPILOGUE_1PTR != 2,
                  "hidden_persist requires S8xS8, HEAD_WGMMA=1, and TPOW_EPILOGUE_1PTR != 2");
    static_assert(TPOW_LDS128_KOFFSET == 0,
                  "hidden_persist aliases sm_meta_ptr() at storage + kOffsetSmem");
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned tid = threadIdx.x;
    auto sm_meta_ptr = [&]() -> volatile uint32_t* {
        return reinterpret_cast<volatile uint32_t*>(storage + kOffsetSmem); // [0]=epoch_base*48, [1]=probe_ok, [2]=aborted, [3]=layer
    };
    constexpr int consumers = M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kReadyOff + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(base + kEmptyOff + s * 8), "r"(consumers));
        }
        if constexpr (TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        // Single-word atomic admission consensus: bit 31 = kAbortBit, bits 0..30 = alive count.
        // Prevents intra- and inter-cluster split-brain between timeout abort and 132nd CTA commit.
        constexpr uint32_t kAbortBit = 0x80000000u;
        auto* sm = sm_meta_ptr();
        sm[0] = 0u; // persist_done & persist_meta zeroed by begin_l0l1_grid_kernel every grid
        sm[1] = 0u;
        sm[3] = 0u;
        uint32_t prev_alive;
        asm volatile("atom.acq_rel.gpu.global.add.u32 %0, [%1], 1;" : "=r"(prev_alive) : "l"(meta + 1) : "memory");
        (void)prev_alive;
        const uint64_t t_start = clock64();
        constexpr uint64_t kAdmissionTimeoutCycles = 300000000ull; // ~200 ms @ 1.5 GHz
        uint32_t aborted = 0u;
        while (true) {
            uint32_t cur;
            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(cur) : "l"(meta + 1) : "memory");
            if (cur & kAbortBit) { aborted = 1u; break; }
            if (cur >= 132u)     { aborted = 0u; break; }
            if (clock64() - t_start > kAdmissionTimeoutCycles) {
                uint32_t prev;
                asm volatile("atom.cas.acq_rel.gpu.global.b32 %0, [%1], %2, %3;"
                             : "=r"(prev) : "l"(meta + 1), "r"(cur), "r"(cur | kAbortBit) : "memory");
                if (prev == cur || (prev & kAbortBit)) { aborted = 1u; break; }
                if (prev >= 132u)                      { aborted = 0u; break; }
                continue;
            }
            asm volatile("nanosleep.u32 1000;" ::: "memory");
        }
        if (aborted) asm volatile("st.release.gpu.global.u32 [%0], 1;" :: "l"(meta + 2) : "memory");
        sm[2] = aborted;
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    if (sm_meta_ptr()[2]) return;

    const unsigned release = TPOW_HOIST_MAPA ? map_peer(base + kEmptyOff, (tid & 31u) % (M * N)) : (base + kEmptyOff);
    const int wg = __shfl_sync(0xffffffff, int(tid) / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    constexpr uint64_t high_c = wire::descriptor_high<TPOW_W_SWIZZLE>();
    constexpr uint64_t xhigh_c = wire::descriptor_high<TPOW_X_SWIZZLE>();

    // Helper: issue stage (it, t) for L1..L3 (is_head=false, lay=0..2) or L4 (is_head=true, lay=3).
    auto issue_stage = [&](auto is_head_tag, unsigned lay_arg, unsigned it, unsigned t) {
        constexpr bool kIsHead = decltype(is_head_tag)::value;
        if (tid < 32u && it < steps && elect_one_lane()) {
            unsigned b_iss;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
            unsigned bid = b_iss;
            if constexpr (M == 2 && N == 4) {
                unsigned g_iss;
                asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_iss));
                if (g_iss < kMainBlocks) bid = b_iss + kMainBlocks;
            }
            const unsigned lay = kIsHead ? 2u : lay_arg;
            const auto tile = tile_at<M, N, false>(bid, it, steps, kIsHead ? 0u : (lay & 1u));
            const auto tx = transfer<kIsHead>(tile, it, t);
            const unsigned col = tile.col * 256u;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = base + kReadyOff + 8u * s;
            if (kIsHead || lay > 0u || it != 0u || t >= kStages) {
                wait_empty(base + kEmptyOff + 8u * s, 1 ^ ((t / kStages) & 1));
            }
            if ((kIsHead || lay > 0u) && t == 0u) {
                auto* sm = sm_meta_ptr();
                const uint32_t target = kIsHead ? 96u : 48u * lay;
#if TPOW_PERSIST_PROBE_T8
                if (!sm[1]) wait_done_ge(done + tile.row, target);
                sm[1] = 0u;
#else
                wait_done_ge(done + tile.row, target);
#endif
                asm volatile("fence.proxy.async.global;" ::: "memory");
            }
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                const uint32_t* bp = b_all + size_t(lay) * kBLayerStride + col;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bp), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = b_iss % M, c_col = b_iss / M % N;
            if (tx.x) {
                uint64_t activation;
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                const int8_t* xp = kIsHead ? act1 : ((lay & 1u) ? act0 : act1);
                const int8_t* input = xp + act_offset_tile(tx.panel, tile.row);
                constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                constexpr unsigned perPanel = N / 2;
                constexpr unsigned bytes = kXBytes / perPanel;
                const unsigned half = c_col / perPanel;
                const unsigned offset = (c_col % perPanel) * bytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + half * kPanelBytes + offset),
                                "l"(input + half * kActStride + offset), "r"(bar),
                                "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                const int8_t* wp = w_all + size_t(lay) * kWLayerStride;
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2; ++p) {
                        const int8_t* src = wp + ((tx.panel + p) * 4096 + col) * 128;
                        unsigned b = dst + p * kPanelBytes + kXBytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                    }
                } else {
                    constexpr unsigned colMask = (1u << M) - 1u;
                    const int8_t* src = wp + ((tx.panel + r) * 4096 + col) * 128;
                    unsigned b = dst + r * kPanelBytes + kXBytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar),
                                    "h"(uint16_t(colMask << (M * c_col))), "l"(policy), "n"(kWBytes) : "memory");
                }
            }
        }
    };

    // ── SCOPE 1: L1, L2, L3 (!HEAD, layer = 0, 1, 2 driven by sm_meta[3] -> 0 GPRs for layer!) ──
    {
        uint32_t next[128];
        #pragma unroll
        for (auto& v : next) v = kLayerOffset;

        #pragma unroll 1
        for (;;) {
            issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), 0u, 0u);
            #pragma unroll 1
            for (unsigned iter = 0u; iter < steps; ++iter) {
                uint32_t c[128];
                #pragma unroll
                for (int i = 0; i < 128; ++i) c[i] = next[i];
                uint2 first_bias[4];
#if defined(TPOW_PERSIST_UNROLL) && (TPOW_PERSIST_UNROLL == 2)
                #pragma unroll 2
#else
                #pragma unroll 4
#endif
                for (unsigned t = 0u; t < 16u; ++t) {
                    const int s = int(t % kStages);
                    issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), iter + (t + 1u) / 16u, (t + 1u) % 16u);
                    wait_stage(base + kReadyOff + 8u * s, (t / kStages) & 1);
                    if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);
                    cute::warpgroup_arrive();
#if TPOW_CLEAN_GDESC
                    uint64_t da_b = (xhigh_c | ax) + s * (kStageBytes / 16);
                    uint64_t db_b = (high_c  | ((base >> 4) + (1u << 16) + 192u * 8u)) + s * (kStageBytes / 16);
                    asm volatile("" : "+l"(da_b), "+l"(db_b));
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        const unsigned poff = (i * kPanelBytes) / 16;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(da_b + (poff + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                db_b + (poff + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                    }
#else
                    const uint32_t bw = (base >> 4) + (1u << 16) + 192u * 8u;
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        const unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                    }
#endif
                    if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
                    if (wg == 2) {
                        if (!(t & 1u)) continue;
                        cute::warpgroup_wait<2>();
                        release_stage<M, N, 0u>(release, wg);
                    }
                    if (t == 15u) {
                        unsigned bank = 0u;
                        if constexpr (M == 1) {
                            unsigned b15;
                            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b15));
                            if (b15 >= kSideBlocks - 4u) bank = (iter / (steps / 4u)) & 1u;
                        }
                        const unsigned bbase = base + kBiasOffset + bank * kBiasBytes + (tid & 3u) * 8u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                         : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(bbase + j * 32u) : "memory");
                        }
                    }
#if TPOW_PERSIST_PROBE_T8
                    if (t == 8u && (iter + 1u) < steps && tid < 32u && elect_one_lane()) {
                        auto* sm = sm_meta_ptr();
                        const unsigned lay8 = static_cast<unsigned>(sm[3]);
                        if (lay8 > 0u) {
                            unsigned b8;
                            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b8));
                            unsigned bid8 = b8;
                            if constexpr (M == 2 && N == 4) {
                                unsigned g8;
                                asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g8));
                                if (g8 < kMainBlocks) bid8 = b8 + kMainBlocks;
                            }
                            const auto nt = tile_at<M, N, false>(bid8, iter + 1u, steps, lay8 & 1u);
                            uint32_t cur;
                            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(cur) : "l"(done + nt.row) : "memory");
                            sm[1] = (cur >= 48u * lay8) ? 1u : 0u;
                        }
                    }
#endif
#if TPOW_PERSIST_W_PREFETCH
                    if ((t == 4u || t == 6u || t == 8u || t == 10u) && (iter + 8u >= steps) && tid < 32u && elect_one_lane()) {
                        const unsigned lay_pf = static_cast<unsigned>(sm_meta_ptr()[3]);
                        unsigned b_pf;
                        asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_pf));
                        unsigned bid_pf = b_pf;
                        if constexpr (M == 2 && N == 4) {
                            unsigned g_pf;
                            asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_pf));
                            if (g_pf < kMainBlocks) bid_pf = b_pf + kMainBlocks;
                        }
                        const auto pf_tile = tile_at<M, N, false>(bid_pf, iter, steps, lay_pf & 1u);
                        const unsigned pf_panel = (iter - (steps - 8u)) * 4u + ((t - 4u) >> 1);
                        const int8_t* pf_w = w_all + size_t(lay_pf + 1u) * kWLayerStride + (size_t(pf_panel) * 4096u + size_t(pf_tile.col * 256u)) * 128u;
                        asm volatile("cp.async.bulk.prefetch.L2.global [%0], %1;" :: "l"(pf_w), "r"(32768u) : "memory");
                    }
#endif
                    cute::warpgroup_wait<0>();
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);
                    if (s == 0) release_stage<M, N, 0u>(release, wg);
                    else        release_stage<M, N, 1u>(release, wg);
                }
                unsigned b_ep;
                asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_ep));
                unsigned bid_ep = b_ep;
                if constexpr (M == 2 && N == 4) {
                    unsigned g_ep;
                    asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_ep));
                    if (g_ep < kMainBlocks) bid_ep = b_ep + kMainBlocks;
                }
                const unsigned lay_ep = static_cast<unsigned>(sm_meta_ptr()[3]);
                const auto tile = tile_at<M, N, false>(bid_ep, iter, steps, lay_ep & 1u);
                int8_t* yp = (lay_ep & 1u) ? const_cast<int8_t*>(act1) : const_cast<int8_t*>(act0);
                auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
                epilogue<true>(c, int(tile.row), int(tile.col * 256u), cached + tile.bank * 256u,
                               yp, first_bias, next);
                // Publish per-WG row-tile completion (48 total across 3 WGs x 16 col CTAs):
                asm volatile("fence.proxy.async.global;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(8 + wg) : "memory");
                if ((tid & 127u) == 0u) {
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(done + tile.row) : "memory");
                }
            }
            // Ensure all 3 WGs exit epilogue (done reading cached bias) before next layer overwrites cached[0] at t==2.
            __syncthreads();
            if (tid == 0u) sm_meta_ptr()[3] = static_cast<uint32_t>(sm_meta_ptr()[3]) + 1u;
            __syncthreads();
            if (static_cast<unsigned>(sm_meta_ptr()[3]) >= 2u) break;
        }
    }

    // ── SCOPE 2: L4 + W5 (HEAD, layer = 3) ───────────────────────────────────
    {
        constexpr bool kPersistHeadHideKoff = !kBIsU8 && (TPOW_HEAD_KOFF_HIDE != 0) && (TPOW_HEAD_WGMMA != 0) && (TPOW_HEAD_2BATCH != 0);
        uint32_t next[128];
        #pragma unroll
        for (auto& v : next) v = kHeadLayerOffset;
        issue_stage(std::true_type{}, 2u, 0u, 0u);
        #pragma unroll 1
        for (unsigned iter = 0u; iter < steps; ++iter) {
            uint32_t c[128];
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = next[i];
#if defined(TPOW_PERSIST_UNROLL) && (TPOW_PERSIST_UNROLL == 2)
            #pragma unroll 2
#else
            #pragma unroll 4
#endif
            for (unsigned t = 0u; t < 16u; ++t) {
                const int s = int(t % kStages);
                issue_stage(std::true_type{}, 2u, iter + (t + 1u) / 16u, (t + 1u) % 16u);
                wait_stage(base + kReadyOff + 8u * s, (t / kStages) & 1);
                if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                cute::warpgroup_arrive();
#if TPOW_CLEAN_GDESC
                uint64_t da_b = (xhigh_c | ax) + s * (kStageBytes / 16);
                uint64_t db_b = (high_c  | ((base >> 4) + (1u << 16) + 192u * 8u)) + s * (kStageBytes / 16);
                asm volatile("" : "+l"(da_b), "+l"(db_b));
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const unsigned poff = ((i ^ int(TPOW_HEAD_WGMMA)) * kPanelBytes) / 16;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(da_b + (poff + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            db_b + (poff + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }
#else
                const uint32_t bw = (base >> 4) + (1u << 16) + 192u * 8u;
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const unsigned slab = (s * kStageBytes + (i ^ int(TPOW_HEAD_WGMMA)) * kPanelBytes) / 16;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }
#endif
                if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
                if (wg == 2) {
                    if (!(t & 1u)) continue;
                    cute::warpgroup_wait<2>();
                    release_stage<M, N, 0u>(release, wg);
                }
#if TPOW_HEAD_WGMMA
                if (t == 15u && wg == 2) {
                    cute::warpgroup_wait<1>();
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
                    unsigned b15;
                    asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b15));
                    unsigned bid15 = b15;
                    if constexpr (M == 2 && N == 4) {
                        unsigned g15;
                        asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g15));
                        if (g15 < kMainBlocks) bid15 = b15 + kMainBlocks;
                    }
                    const auto t15 = tile_at<M, N, false>(bid15, iter, steps, 0u);
                    const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(t15.col) * 8192;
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
#if 0
                if (t == 15u) {
                    unsigned bank = 0u;
                    if constexpr (M == 1) {
                        unsigned b15;
                        asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b15));
                        if (b15 >= kSideBlocks - 4u) bank = (iter / (steps / 4u)) & 1u;
                    }
                    const unsigned bbase = base + kBiasOffset + bank * kBiasBytes + (tid & 3u) * 8u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(bbase + j * 32u) : "memory");
                    }
                }
#endif
#if TPOW_PERSIST_PROBE_T8
                if (t == 8u && (iter + 1u) < steps && tid < 32u && elect_one_lane()) {
                    auto* sm = sm_meta_ptr();
                    unsigned b8;
                    asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b8));
                    unsigned bid8 = b8;
                    if constexpr (M == 2 && N == 4) {
                        unsigned g8;
                        asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g8));
                        if (g8 < kMainBlocks) bid8 = b8 + kMainBlocks;
                    }
                    const auto nt = tile_at<M, N, false>(bid8, iter + 1u, steps, 0u);
                    uint32_t cur;
                    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(cur) : "l"(done + nt.row) : "memory");
                    sm[1] = (cur >= 96u) ? 1u : 0u;
                }
#endif
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                if (t != 15u) {
                    if (s == 0) release_stage<M, N, 0u>(release, wg);
                    else        release_stage<M, N, 1u>(release, wg);
                }
#if TPOW_W5_PREFETCH
                if (t == 12u) {
                    unsigned b12;
                    asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b12));
                    unsigned bid12 = b12;
                    if constexpr (M == 2 && N == 4) {
                        unsigned g12;
                        asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g12));
                        if (g12 < kMainBlocks) bid12 = b12 + kMainBlocks;
                    }
                    const auto t12 = tile_at<M, N, false>(bid12, iter, steps, 0u);
                    if (t12.load_bias) {
                        const char* pf = reinterpret_cast<const char*>(w5p + size_t(t12.col * 8u) * 128u) + (tid % 64) * 128;
                        if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                    }
                }
#endif
            }
            unsigned b_ep;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_ep));
            unsigned bid_ep = b_ep;
            if constexpr (M == 2 && N == 4) {
                unsigned g_ep;
                asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_ep));
                if (g_ep < kMainBlocks) bid_ep = b_ep + kMainBlocks;
            }
            const auto tile = tile_at<M, N, false>(bid_ep, iter, steps, 0u);
            auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
            head_epilogue_wg<kPersistHeadHideKoff>(c, int(tile.row * 192u), int(tile.col * 256u),
                                                   cached + tile.bank * 256u, part, base + kStageBytes,
                                                   base + kHeadBarOffset, iter & 1, wg, elect_one_lane(), 0u, 0u, next,
                                                   nullptr);
            release_stage<M, N, 1u>(release, wg);
        }
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

#else
template<int M, int N>
#if defined(__CUDACC_VER_MAJOR__) && (__CUDACC_VER_MAJOR__ >= 12)
__global__ void __maxnreg__(TPOW_PERSIST_MAXNREG) __cluster_dims__(M * N, 1, 1)
#else
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
#endif
hidden_persist_l234(const int8_t* __restrict__ act0,
               const int8_t* __restrict__ act1,
               const int8_t* __restrict__ w_all,
               const uint32_t* __restrict__ b_all,
               const uint2* __restrict__ w5p,
               uint32_t* __restrict__ part,
               uint32_t* __restrict__ done,
               uint32_t* __restrict__ meta) {
    static_assert(TPOW_RING4 == 1 && TPOW_RING4_WAIT1 == 1, "Ring4+HP1 requires RING4=1, WAIT1=1");
    static_assert(TPOW_IGMMA_U8 == 0 && TPOW_HEAD_WGMMA != 0 && TPOW_EPILOGUE_1PTR != 2,
                  "hidden_persist requires S8xS8, HEAD_WGMMA=1, and TPOW_EPILOGUE_1PTR != 2");
    static_assert(TPOW_LDS128_KOFFSET == 0, "sm_meta[4] aliases kOffsetSmem");
    static_assert(TPOW_ZERO_STALL_W0 == 0, "Ring4 baseline uses Warp 0 release owner");
    static_assert(TPOW_EPILOGUE_1PTR != 2, "hidden_persist expects TPOW_EPILOGUE_1PTR != 2");
    static_assert(TPOW_PERSIST_BAR_BASE >= 10 && TPOW_PERSIST_BAR_BASE + 2 <= 15, "barriers must stay in 10..15");
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    constexpr unsigned steps = kTilesPerBlock;
    constexpr size_t kWLayerStride = size_t(4096) * 4096;
    constexpr size_t kBLayerStride = 4096u;
    constexpr unsigned kReadyOff = kStages * kStageBytes;
    constexpr unsigned kEmptyOff = kReadyOff + 8u * kStages;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned tid = threadIdx.x;
    auto sm_meta_ptr = [&]() -> volatile uint32_t* {
        return reinterpret_cast<volatile uint32_t*>(storage + kOffsetSmem);
    };
    constexpr int consumers = M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kReadyOff + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(base + kEmptyOff + s * 8), "r"(consumers));
        }
        if constexpr (TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        auto* sm = sm_meta_ptr();
        sm[0] = 0u;
        sm[1] = 0u;
        sm[3] = 0u;
        // Single-word atomic admission consensus (meta[1] = aliveState, bit 31 = kAbortBit; meta[2] = sticky_abort).
        // Prevents both intra-cluster split (cluster barrier runs unconditionally) and inter-cluster timeout split.
        constexpr uint32_t kAbortBit = 0x80000000u;
        uint32_t prev_st;
        asm volatile("atom.acq_rel.gpu.global.add.u32 %0, [%1], 1;" : "=r"(prev_st) : "l"(meta + 1) : "memory");
        uint32_t cur = prev_st + 1u;
        const uint64_t t_start = clock64();
        constexpr uint64_t kAdmissionTimeoutCycles = 300000000ull; // ~200 ms @ 1.5 GHz
        uint32_t aborted = 0u;
        while (true) {
            if (cur & kAbortBit) { aborted = 1u; break; }
            if (cur >= 132u) break;
            if (clock64() - t_start > kAdmissionTimeoutCycles) {
                uint32_t old;
                asm volatile("atom.cas.acq_rel.gpu.global.b32 %0, [%1], %2, %3;"
                             : "=r"(old) : "l"(meta + 1), "r"(cur), "r"(cur | kAbortBit) : "memory");
                if (old == cur || (old & kAbortBit)) {
                    aborted = 1u;
                    break;
                }
                if (old >= 132u) break;
                cur = old;
                continue;
            }
            asm volatile("nanosleep.u32 1000;" ::: "memory");
            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(cur) : "l"(meta + 1) : "memory");
        }
        if (aborted) asm volatile("st.release.gpu.global.u32 [%0], 1;" :: "l"(meta + 2) : "memory");
        sm[2] = aborted;
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    if (sm_meta_ptr()[2]) return;

    const unsigned release = TPOW_HOIST_MAPA ? map_peer(base + kEmptyOff, (tid & 31u) % (M * N)) : (base + kEmptyOff);
    const int wg = __shfl_sync(0xffffffff, int(tid) / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high_c = wire::descriptor_high<TPOW_W_SWIZZLE>();
    constexpr uint64_t xhigh_c = wire::descriptor_high<TPOW_X_SWIZZLE>();

    auto issue_stage = [&](auto is_head_tag, unsigned lay_arg, unsigned it, unsigned t) {
        constexpr bool kIsHead = decltype(is_head_tag)::value;
        if (tid < 32u && it < steps && elect_one_lane()) {
            unsigned b_iss;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_iss));
            unsigned bid = b_iss;
            if constexpr (M == 2 && N == 4) {
                unsigned g_iss;
                asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_iss));
                if (g_iss < kMainBlocks) bid = b_iss + kMainBlocks;
            }
            const unsigned lay = kIsHead ? 2u : lay_arg;
            const auto tile = tile_at<M, N, false>(bid, it, steps, kIsHead ? 0u : (lay & 1u));
            const auto tx = transfer<kIsHead>(tile, it, t);
            const unsigned col = tile.col * 256u;
            const unsigned s = t & 3u;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = base + kReadyOff + 8u * s;
            // Across layers, steps*32 is a multiple of 8 (even), so each empty[s] completes phase 1
            // at the end of layer l; layer l+1 iter=0 t=0..3 waits on expected=1 and passes cleanly.
            if (kIsHead || lay > 0u || it != 0u || t >= kStages) {
                wait_empty(base + kEmptyOff + 8u * s, 1u ^ ((t >> 2) & 1u));
            }
            if ((kIsHead || lay > 0u) && t == 0u) {
                auto* sm = sm_meta_ptr();
                const uint32_t target = kIsHead ? 96u : 48u * lay;
#if TPOW_PERSIST_PROBE_T24
                if (!sm[1]) wait_done_ge(done + tile.row, target);
                sm[1] = 0u;
#else
                wait_done_ge(done + tile.row, target);
#endif
                asm volatile("fence.proxy.async.global;" ::: "memory");
            }
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                const uint32_t* bp = b_all + size_t(lay) * kBLayerStride + col;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bp), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = b_iss % M, c_col = b_iss / M % N;
            if (tx.x) {
                uint64_t activation;
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                const int8_t* xp = kIsHead ? act1 : ((lay & 1u) ? act0 : act1);
                const int8_t* input = xp + act_offset_tile(tx.panel, tile.row);
                constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                constexpr unsigned bytes = kXBytes / N;
                const unsigned offset = c_col * bytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + offset), "l"(input + offset), "r"(bar),
                                "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                const int8_t* wp = w_all + size_t(lay) * kWLayerStride;
                if constexpr (M == 1) {
                    const int8_t* src = wp + (size_t(tx.panel) * 4096u + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3;"
                                 :: "r"(dst + kXBytes), "l"(src), "r"(bar), "l"(policy) : "memory");
                } else {
                    constexpr unsigned wBytes = kWBytes / M;
                    constexpr unsigned colMask = (1u << M) - 1u;
                    const unsigned woff = r * wBytes;
                    const int8_t* src = wp + (size_t(tx.panel) * 4096u + col) * 128u + woff;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + kXBytes + woff), "l"(src), "r"(bar),
                                    "h"(uint16_t(colMask << (M * c_col))), "l"(policy), "n"(wBytes) : "memory");
                }
            }
        }
    };

    // ── SCOPE 1: L1, L2, L3 (!HEAD, lay = sm_meta[3] in {0, 1, 2}) ─────────────
    {
        uint32_t next[128];
        #pragma unroll
        for (auto& v : next) v = kLayerOffset;

        #pragma unroll 1
        for (;;) {
            issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), 0u, 0u);
            issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), 0u, 1u);
            #pragma unroll 1
            for (unsigned iter = 0u; iter < steps; ++iter) {
                uint32_t c[128];
                #pragma unroll
                for (int i = 0; i < 128; ++i) c[i] = next[i];
                uint2 first_bias[4];
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                // Peeled t = 0 (s = 0): gsb0 0 -> 1
                {
                    issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), iter, 2u);
                    wait_stage(base + kReadyOff + 0u, 0u);
                    cute::warpgroup_arrive();
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                }

                // Steady-state loop g = 0..7 (static gsb0 == 1 invariant -> DEPBAR.LE gsb0, 0x1!)
                #pragma unroll 1
                for (unsigned g = 0u; g < 8u; ++g) {
                    const unsigned par = g & 1u;
                    // u=0: t = 4g+1 (s=1, prev_s=0)
                    {
                        const unsigned t = g * 4u + 1u;
                        issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), iter, t + 2u);
                        wait_stage(base + kReadyOff + 8u, par);
                        cute::warpgroup_arrive();
                        constexpr unsigned slab = (1u * kStageBytes) / 16u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 0u>(release, wg);
                    }
                    // u=1: t = 4g+2 (s=2, prev_s=1)
                    {
                        const unsigned t = g * 4u + 2u;
                        const unsigned nt = t + 2u;
                        issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), iter + (nt >> 5), nt & 31u);
                        wait_stage(base + kReadyOff + 16u, par);
                        cute::warpgroup_arrive();
                        constexpr unsigned slab = (2u * kStageBytes) / 16u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 1u>(release, wg);
                    }
                    // u=2: t = 4g+3 (s=3, prev_s=2) -- breaks at g == 7 (t == 31)
                    {
                        const unsigned t = g * 4u + 3u;
                        const unsigned nt = t + 2u;
                        issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), iter + (nt >> 5), nt & 31u);
                        wait_stage(base + kReadyOff + 24u, par);
                        if (g == 7u && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
                        cute::warpgroup_arrive();
                        constexpr unsigned slab = (3u * kStageBytes) / 16u;
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        if (g == 7u && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
                        if (g == 7u) break;
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 2u>(release, wg);
                    }
                    // u=3: t = 4g+4 (s=0, prev_s=3, par^1; g < 7 -> t <= 28)
                    {
                        const unsigned t = g * 4u + 4u;
                        issue_stage(std::false_type{}, static_cast<unsigned>(sm_meta_ptr()[3]), iter, t + 2u);
                        wait_stage(base + kReadyOff + 0u, par ^ 1u);
                        cute::warpgroup_arrive();
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            mma(xhigh_c | (ax + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                                high_c  | (bw + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                                std::make_index_sequence<128>{});
                        }
                        cute::warpgroup_commit_batch();
                        cute::warpgroup_wait<1>();
                        release_stage<M, N, 3u>(release, wg);
#if TPOW_PERSIST_PROBE_T24
                        if (g == 5u && (iter + 1u) < steps && tid < 32u && elect_one_lane()) {
                            auto* sm = sm_meta_ptr();
                            const unsigned lay8 = static_cast<unsigned>(sm[3]);
                            if (lay8 > 0u) {
                                unsigned b8;
                                asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b8));
                                unsigned bid8 = b8;
                                if constexpr (M == 2 && N == 4) {
                                    unsigned g8;
                                    asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g8));
                                    if (g8 < kMainBlocks) bid8 = b8 + kMainBlocks;
                                }
                                const auto nt = tile_at<M, N, false>(bid8, iter + 1u, steps, lay8 & 1u);
                                uint32_t cur;
                                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(cur) : "l"(done + nt.row) : "memory");
                                sm[1] = (cur >= 48u * lay8) ? 1u : 0u;
                            }
                        }
#endif
                    }
                }
                // Post-loop t == 31 tail (gsb0 == 2 on entry -> retire s=2, bias preload, drain s=3)
                cute::warpgroup_wait<1>();
                release_stage<M, N, 2u>(release, wg);
                {
                    unsigned bank = 0u;
                    if constexpr (M == 1) {
                        unsigned b15;
                        asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b15));
                        if (b15 >= kSideBlocks - 4u) bank = (iter / (steps / 4u)) & 1u;
                    }
                    const unsigned bbase = base + kBiasOffset + bank * kBiasBytes + (tid & 3u) * 8u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(bbase + j * 32u) : "memory");
                    }
                }
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                release_stage<M, N, 3u>(release, wg);

                unsigned b_ep;
                asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_ep));
                unsigned bid_ep = b_ep;
                if constexpr (M == 2 && N == 4) {
                    unsigned g_ep;
                    asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_ep));
                    if (g_ep < kMainBlocks) bid_ep = b_ep + kMainBlocks;
                }
                const unsigned lay_ep = static_cast<unsigned>(sm_meta_ptr()[3]);
                const auto tile = tile_at<M, N, false>(bid_ep, iter, steps, lay_ep & 1u);
                int8_t* yp = (lay_ep & 1u) ? const_cast<int8_t*>(act1) : const_cast<int8_t*>(act0);
                auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
                epilogue<true>(c, int(tile.row), int(tile.col * 256u), cached + tile.bank * 256u,
                               yp, first_bias, next);
                asm volatile("fence.proxy.async.global;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(TPOW_PERSIST_BAR_BASE + wg) : "memory");
                if ((tid & 127u) == 0u) {
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(done + tile.row) : "memory");
                }
            }
            __syncthreads();
            if (tid == 0u) sm_meta_ptr()[3] = static_cast<uint32_t>(sm_meta_ptr()[3]) + 1u;
            __syncthreads();
            if (static_cast<unsigned>(sm_meta_ptr()[3]) >= 2u) break;
        }
    }

    // ── SCOPE 2: L4 + W5 (HEAD, lay = 3) ──────────────────────────────────────
    {
        constexpr bool kPersistHeadHideKoff = !kBIsU8 && (TPOW_HEAD_KOFF_HIDE != 0) && (TPOW_HEAD_WGMMA != 0) && (TPOW_HEAD_2BATCH != 0);
        uint32_t next[128];
        #pragma unroll
        for (auto& v : next) v = kHeadLayerOffset;
        issue_stage(std::true_type{}, 2u, 0u, 0u);
        issue_stage(std::true_type{}, 2u, 0u, 1u);
        #pragma unroll 1
        for (unsigned iter = 0u; iter < steps; ++iter) {
            uint32_t c[128];
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = next[i];
            uint2 first_bias[4]{};
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);

            // Peeled t = 0 (s = 0): gsb0 0 -> 1
            {
                issue_stage(std::true_type{}, 2u, iter, 2u);
                wait_stage(base + kReadyOff + 0u, 0u);
                cute::warpgroup_arrive();
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(xhigh_c | (ax + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                        high_c  | (bw + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }

            // Steady-state loop g = 0..7 (static gsb0 == 1 invariant -> DEPBAR.LE gsb0, 0x1!)
            #pragma unroll 1
            for (unsigned g = 0u; g < 8u; ++g) {
                const unsigned par = g & 1u;
                // u=0: t = 4g+1 (s=1, prev_s=0)
                {
                    const unsigned t = g * 4u + 1u;
                    issue_stage(std::true_type{}, 2u, iter, t + 2u);
                    wait_stage(base + kReadyOff + 8u, par);
                    cute::warpgroup_arrive();
                    constexpr unsigned slab = (1u * kStageBytes) / 16u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                    cute::warpgroup_wait<1>();
                    release_stage<M, N, 0u>(release, wg);
                }
                // u=1: t = 4g+2 (s=2, prev_s=1)
                {
                    const unsigned t = g * 4u + 2u;
                    const unsigned nt = t + 2u;
                    issue_stage(std::true_type{}, 2u, iter + (nt >> 5), nt & 31u);
                    wait_stage(base + kReadyOff + 16u, par);
                    cute::warpgroup_arrive();
                    constexpr unsigned slab = (2u * kStageBytes) / 16u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                    cute::warpgroup_wait<1>();
                    release_stage<M, N, 1u>(release, wg);
                }
                // u=2: t = 4g+3 (s=3, prev_s=2) -- breaks at g == 7 (t == 31)
                {
                    const unsigned t = g * 4u + 3u;
                    const unsigned nt = t + 2u;
                    issue_stage(std::true_type{}, 2u, iter + (nt >> 5), nt & 31u);
                    wait_stage(base + kReadyOff + 24u, par);
                    if (g == 7u && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
                    cute::warpgroup_arrive();
                    constexpr unsigned slab = (3u * kStageBytes) / 16u;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                    if (g == 7u && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
                    if (g == 7u) break;
                    cute::warpgroup_wait<1>();
                    release_stage<M, N, 2u>(release, wg);
                }
                // u=3: t = 4g+4 (s=0, prev_s=3, par^1; g < 7 -> t <= 28)
                {
                    const unsigned t = g * 4u + 4u;
                    issue_stage(std::true_type{}, 2u, iter, t + 2u);
                    wait_stage(base + kReadyOff + 0u, par ^ 1u);
                    cute::warpgroup_arrive();
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        mma(xhigh_c | (ax + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                            high_c  | (bw + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                            std::make_index_sequence<128>{});
                    }
                    cute::warpgroup_commit_batch();
                    cute::warpgroup_wait<1>();
                    release_stage<M, N, 3u>(release, wg);
#if TPOW_W5_PREFETCH
                    if (g == 5u) {
                        unsigned b12;
                        asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b12));
                        unsigned bid12 = b12;
                        if constexpr (M == 2 && N == 4) {
                            unsigned g12;
                            asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g12));
                            if (g12 < kMainBlocks) bid12 = b12 + kMainBlocks;
                        }
                        const auto t12 = tile_at<M, N, false>(bid12, iter, steps, 0u);
                        if (t12.load_bias) {
                            const char* pf = reinterpret_cast<const char*>(w5p + size_t(t12.col * 8u) * 128u) + (tid % 64) * 128;
                            if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
                        }
                    }
#endif
#if TPOW_PERSIST_PROBE_T24
                    if (g == 5u && (iter + 1u) < steps && tid < 32u && elect_one_lane()) {
                        auto* sm = sm_meta_ptr();
                        unsigned b8;
                        asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b8));
                        unsigned bid8 = b8;
                        if constexpr (M == 2 && N == 4) {
                            unsigned g8;
                            asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g8));
                            if (g8 < kMainBlocks) bid8 = b8 + kMainBlocks;
                        }
                        const auto nt = tile_at<M, N, false>(bid8, iter + 1u, steps, 0u);
                        uint32_t cur;
                        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(cur) : "l"(done + nt.row) : "memory");
                        sm[1] = (cur >= 96u) ? 1u : 0u;
                    }
#endif
                }
            }
            // Post-loop t == 31 tail: WG2 loads 8 KiB W5 into consumed slot 2 X slab; slot 3 stages partials.
            if (wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                unsigned b15;
                asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b15));
                unsigned bid15 = b15;
                if constexpr (M == 2 && N == 4) {
                    unsigned g15;
                    asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g15));
                    if (g15 < kMainBlocks) bid15 = b15 + kMainBlocks;
                }
                const auto t15 = tile_at<M, N, false>(bid15, iter, steps, 0u);
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(t15.col) * 8192u;
                const unsigned dst5 = base + 2u * kStageBytes + 2u * 8192u;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048u + (tid & 127u) * 16u;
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
            if constexpr (TPOW_HEAD_FIRST_BIAS) {
                unsigned bank = 0u;
                if constexpr (M == 1) {
                    unsigned b15;
                    asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b15));
                    if (b15 >= kSideBlocks - 4u) bank = (iter / (steps / 4u)) & 1u;
                }
                const unsigned bbase = base + kBiasOffset + bank * kBiasBytes + (tid & 3u) * 8u;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(bbase + j * 32u) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            unsigned b_ep;
            asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(b_ep));
            unsigned bid_ep = b_ep;
            if constexpr (M == 2 && N == 4) {
                unsigned g_ep;
                asm volatile("mov.u32 %0, %%nctaid.x;" : "=r"(g_ep));
                if (g_ep < kMainBlocks) bid_ep = b_ep + kMainBlocks;
            }
            const auto tile = tile_at<M, N, false>(bid_ep, iter, steps, 0u);
            auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
            head_epilogue_wg<kPersistHeadHideKoff>(c, int(tile.row * 192u), int(tile.col * 256u),
                                                   cached + tile.bank * 256u, part, base + 3u * kStageBytes,
                                                   base + kHeadBarOffset, iter & 1, wg, elect_one_lane(), 0u, 0u, next,
                                                   TPOW_HEAD_FIRST_BIAS ? first_bias : nullptr);
            release_stage<M, N, 2u>(release, wg);
            release_stage<M, N, 3u>(release, wg);
        }
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

#endif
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

#if !TPOW_USE_PERM_V7
// The following permutation, repacking kernels and model preprocessing come from
// 0x471 754938a1-adc3-40a6-beee-67c9b91812ac, with per-layer event publication.
// Ordering from dadon dadd2447-6a39-4f0b-a4e6-25a09dc3a398.
// Batch all 16 independent groups. Read canonical PRG rows directly.
// Applying a common K permutation to both operands leaves Hamming invariant.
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

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW32/SW64/SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = blockIdx.y; // 0..3 -> W1..W4
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer) * 4096u;
    const uint16_t* P_in  = (layer == 0) ? nullptr : (perm_all + size_t(layer - 1) * 4096u);
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    __shared__ int32_t s_wsum[8];
    const int src_row = P_out[t];
    const uint4 wv = reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    reinterpret_cast<uint4*>(s_row)[tid] = wv;
    if constexpr (kAIsU8) {
        int32_t wsum = 0;
        asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(wsum) : "r"(wv.x), "r"(0x01010101u), "r"(wsum));
        asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(wsum) : "r"(wv.y), "r"(0x01010101u), "r"(wsum));
        asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(wsum) : "r"(wv.z), "r"(0x01010101u), "r"(wsum));
        asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(wsum) : "r"(wv.w), "r"(0x01010101u), "r"(wsum));
        #pragma unroll
        for (int off = 16; off > 0; off >>= 1) wsum += __shfl_xor_sync(0xffffffffu, wsum, off);
        if ((tid & 31) == 0) s_wsum[tid >> 5] = wsum;
    }
    __syncthreads();
    if (tid == 0) {
        uint32_t b_val = raw_b[src_row];
        if constexpr (kAIsU8) {
            int32_t sw_tot = 0;
            #pragma unroll
            for (int w = 0; w < 8; ++w) sw_tot += s_wsum[w];
            b_val -= uint32_t(sw_tot * 128) * tpow::Q_MUL;
            if (layer < 3) b_val += 0x80000000u;
        }
#if TPOW_BIAS_LDS128 == 2
        const int bt = (t & ~15) | ((t & 6) << 1) | ((t & 8) >> 2) | (t & 1);
        dst_b[bt] = b_val;
#elif TPOW_BIAS_LDS128 == 1
        const int bt = (layer < 3) ? ((t & ~15) | ((t & 6) << 1) | ((t & 8) >> 2) | (t & 1)) : t;
        dst_b[bt] = b_val;
#else
        dst_b[t] = b_val;
#endif
    }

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
    if constexpr (kBIsU8) {
        out_words[0] ^= 0x80808080u;
        out_words[1] ^= 0x80808080u;
        out_words[2] ^= 0x80808080u;
        out_words[3] ^= 0x80808080u;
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
constexpr int kDigestThreads = TPOW_AUX_OVERLAP ? TPOW_DIGEST_THREADS : 64;
constexpr int kDigestUnits = TPOW_AUX_OVERLAP ? TPOW_DIGEST_UNITS : 64;
// Digest vectorization adapted from 4d577876-d770-4578-81dd-95222ae6c7e1.
static_assert(kDigestUnits <= kDigestThreads);
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
#if TPOW_DIGEST_CORESIDENT
__global__ void __launch_bounds__(kDigestThreads, 16)
#else
__global__ void __launch_bounds__(kDigestThreads)
#endif
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units, uint32_t dirty_units,
                   uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    const uint32_t cnt = u0 < units ? (units - u0 < kDigestUnits ? units - u0 : kDigestUnits) : 0u;
    const uint32_t zcnt = u0 < dirty_units ? (dirty_units - u0 < kDigestUnits ? dirty_units - u0 : kDigestUnits) : 0u;
    uint4* src = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
    const uint32_t zero = 0u;
    if constexpr (kDigestThreads % 128 == 0) {
        const uint32_t f = uint32_t(tid) & 127u, ln = f & 31u;
        const uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
        const uint2 bv = *reinterpret_cast<const uint2*>(&sb[colx]);
        const uint32_t y_off = (g * 32 + colx) / 2;
        #pragma unroll 8
        for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
            uint4 v;
            asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i));
#if TPOW_FUSED_ZERO
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};"
                         :: "l"(src + i), "r"(zero) : "memory");
#endif
            uint32_t u = i >> 7;
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
            y[y_off] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bv.x, v.y * tpow::Q_MUL + bv.y, 0x0073));
            y[y_off + 128] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bv.x, v.w * tpow::Q_MUL + bv.y, 0x0073));
        }
    } else {
        #pragma unroll 8
        for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
            uint4 v;
            asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i));
#if TPOW_FUSED_ZERO
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};"
                         :: "l"(src + i), "r"(zero) : "memory");
#endif
            uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
            uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
            uint2 bv = *reinterpret_cast<const uint2*>(&sb[colx]);
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
            y[(g * 32 + colx) / 2] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bv.x, v.y * tpow::Q_MUL + bv.y, 0x0073));
            y[((g + 8) * 32 + colx) / 2] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bv.x, v.w * tpow::Q_MUL + bv.y, 0x0073));
        }
    }
#if TPOW_FUSED_ZERO
    if (zcnt > cnt) {
        for (uint32_t i = cnt * 128u + tid; i < zcnt * 128u; i += kDigestThreads) {
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};"
                         :: "l"(src + i), "r"(zero) : "memory");
        }
    }
#else
    (void)zcnt; (void)zero;
#endif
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
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= (stream == tpow::stream_b(4) ? kHeadLayerOffset : kLayerOffset);
            v *= tpow::Q_MUL;
            if (kAIsU8 && stream == tpow::stream_b(0)) v += 0x80000000u;
        }
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

#if TPOW_FUSED_MODEL_PRG
// Single-launch fused PRG fill for all 12 model tensors (2,112,004 x 32 B = 67,584,128 B):
//   [0, 2097152):       W_1..W_4 (4 x 524,288 blks -> raw_w, mode=0, CTAs 0..8191)
//   [2097152, 2105344): W_0      (8,192 blks       -> w0,    mode=0, CTAs 8192..8223)
//   [2105344, 2109440): W_5      (4,096 blks       -> w5,    mode=0, CTAs 8224..8239)
//   [2109440, 2109952): b_0      (512 blks         -> b0,    mode=1, CTAs 8240..8241)
//   [2109952, 2112000): b_1..b_4 (4 x 512 blks     -> raw_b, mode=2, CTAs 8242..8249)
//   [2112000, 2112004): b_5      (4 blks           -> b5,    mode=1, CTA  8250, tid 0..3)
// Every CTA 0..8250 maps uniformly to a single stream/mode (zero warp divergence).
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

    // Uniform CTA-level stream dispatch BEFORE SHA-256; compute dst/mode AFTER SHA-256
    // so zero extra vector registers stay live across the 53-round SHA-256 state!
    uint32_t s_idx, base_cta;
    if (cta < 8192u)      { s_idx = cta >> 11;             base_cta = cta & ~2047u; }
    else if (cta < 8224u) { s_idx = 4u;                    base_cta = 8192u; }
    else if (cta < 8240u) { s_idx = 5u;                    base_cta = 8224u; }
    else if (cta < 8242u) { s_idx = 6u;                    base_cta = 8240u; }
    else if (cta < 8250u) { s_idx = 7u + ((cta - 8242u) >> 1); base_cta = cta & ~1u; }
    else                  { s_idx = 11u;                   base_cta = 8250u; }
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

    // Recompute CTA-uniform dst & bias mode AFTER SHA-256 (0 regs live across SHA!).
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
        for (auto& v : w) v = v * tpow::Q_MUL + (kAIsU8 ? 0x80000000u : 0u);
        dst = args.b0 + size_t(b2 - 2109440u) * 32u;
    } else if (c2 < 8250u) {
        const uint32_t loff = (c2 >= 8248u) ? kHeadLayerOffset : kLayerOffset;
        #pragma unroll
        for (auto& v : w) v = (v - loff) * tpow::Q_MUL;
        dst = args.raw_b + size_t(b2 - 2109952u) * 32u;
    } else {
        #pragma unroll
        for (auto& v : w) v *= tpow::Q_MUL;
        dst = args.b5 + size_t(b2 - 2112000u) * 32u;
    }
    reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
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
    cudaStream_t copy = nullptr;
    cudaEvent_t host_ready = nullptr, amx_packed = nullptr, late_join = nullptr;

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
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u, kEmbedRowSumMode> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in = nullptr; // 4-slot pinned ring for Copy-Engine H2D
    unsigned embed_slot = 0;
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;      // 16 MiB reused L2-hot 4096x4096 distance matrix
    uint32_t* sp_edge = nullptr;  // 512 KiB reused top-32 sparse neighbor list
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* w_hidden_all = nullptr;    // 4 x 16 MiB contiguous repacked W1..W4
    uint32_t* b_hidden_all = nullptr;  // 4 x 16 KiB contiguous folded b1..b4
#if TPOW_JIT_L0L1
    bool use_jit_l0l1 = false;
    int8_t* x_raw[kBuffers] = {};
    int8_t* w0_sw64 = nullptr;
    int8_t* x_ring = nullptr;
    uint32_t* l0_sync = nullptr;
#endif
#if TPOW_PERSIST_L234
    bool use_persist_l234 = false;
    uint32_t* persist_done = nullptr;  // [kRows/192 = 1056] monotonic row-tile readiness counters
    uint32_t* persist_meta = nullptr;  // [4]: 0, aliveState (bit31=abort), sticky_abort, pad
#endif
    int8_t* act[2] = {nullptr, nullptr};
    uint32_t* row_sum[2] = {nullptr, nullptr};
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

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
#if TPOW_FUSED_MODEL_PRG
    {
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
#if TPOW_JIT_L0L1
        tpow_l0_ring::swizzle_w0_kernel<<<16, 256, 0, st>>>(S.layers[0].w, S.w0_sw64);
        CK(cudaGetLastError());
#endif
        if (record_events) CK(cudaEventRecord(S.w_ready[0], st));
    }
#else
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4,              S.layers[0].b, st)) return -1;
#if TPOW_JIT_L0L1
    tpow_l0_ring::swizzle_w0_kernel<<<16, 256, 0, st>>>(S.layers[0].w, S.w0_sw64);
    CK(cudaGetLastError());
#endif
    if (record_events) CK(cudaEventRecord(S.w_ready[0], st));
    for (unsigned idx = 0; idx < 4; ++idx) {
        const LayerDev& L = S.layers[idx + 1];
        if (prg_fill(sw, tpow::stream_w(idx + 1), 0, uint64_t(L.out) * L.in, S.raw_w + size_t(idx) * 4096u * 4096u, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4,    S.raw_b + size_t(idx) * 4096u,         st)) return -1;
    }
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;
#endif

#if TPOW_USE_PERM_V7
    // 4-row-quad Booth permutation (perm_v7_quad.cuh, 18 MiB [4x1024] or 34 MiB [2x2048] inside unused S.act[1]).
    static_assert(size_t(kRows) * 4096u >= tpow_perm_v7::kTotalScratchBytes);
    CK(tpow_perm_v7::launch_perm_v7_4layers(S.raw_w, S.act[1], S.perm, st));
#else
    // Exact #1 4x1024 BMMA.XOR.POPC + greedy chain1024_u8 (0.40 ms, 16 MiB dist aliased inside unused S.act[1]).
    static_assert(size_t(kRows) * 4096u >= size_t(16) * 1024u * 1024u);
    {
        uint8_t* dist16 = reinterpret_cast<uint8_t*>(S.act[1]);
        bmma_dist1024_u8<<<dim3(16, 16, 16), 128, 0, st>>>(S.raw_w, dist16);
        CK(cudaGetLastError());
        chain1024_u8<<<16, 64, 0, st>>>(dist16, S.perm);
        CK(cudaGetLastError());
    }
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

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full>
int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    const unsigned off = unsigned(g) * (kRows / 16);
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
    const size_t rsum_bytes = size_t(Full ? kRows : (steps * 1584u)) * sizeof(uint32_t);
#if TPOW_CAN_PERSIST_L234
    const bool use_p234 = Full && S.use_persist_l234 && S.use_cluster16;
#else
    constexpr bool use_p234 = false;
#endif
#if TPOW_JIT_L0L1
    const bool use_l0 = S.use_jit_l0l1;
#else
    constexpr bool use_l0 = false;
#endif
#if TPOW_JIT_L0L1 || TPOW_CAN_PERSIST_L234
    if (use_l0 || use_p234) {
        tpow_l0_ring::begin_l0l1_grid_kernel<<<1, 128, 0, S.stream>>>(
#if TPOW_JIT_L0L1
            use_l0 ? S.l0_sync : nullptr,
#else
            nullptr,
#endif
#if TPOW_CAN_PERSIST_L234
            use_p234 ? S.persist_done : nullptr,
            use_p234 ? S.persist_meta : nullptr,
            use_p234 ? (kRows / 192u) : 0u
#else
            nullptr, nullptr, 0u
#endif
        );
        CK(cudaGetLastError());
    }
#endif
    if (!use_l0) {
        if constexpr (kBIsU8) {
            CK(cudaMemsetAsync(S.row_sum[0], 0, rsum_bytes, S.stream));
            CK(cudaMemsetAsync(S.row_sum[1], 0, rsum_bytes, S.stream));
        }
#if TPOW_EMBED_V4
        if (S.embed_op[buf].run(S.stream, g * kRows, steps * 1584) != 0) return -1;
#else
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
            S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
        CK(cudaGetLastError());
#endif
    }
    for (int j = 0; j < 4; ++j) {
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }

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
#if TPOW_JIT_L0L1
        if (S.use_jit_l0l1 && j == 0) {
            cfg.dynamicSmemBytes = kL0Smem;
            const tpow_l0_ring::L0L1Args l0args{
                S.x_raw[buf] + size_t(g) * kRows * 64u,
                S.w0_sw64,
                S.layers[0].b,
                S.x_ring,
                S.layers[1].w,
                S.layers[1].b,
                S.act[1],
                S.l0_sync,
                steps,
                TPOW_L0_MAX_WAIT_ITERS
            };
#if !TPOW_FORCE_PORTABLE_CLUSTER
            auto mainL0 = S.use_cluster16 ? hidden_l0l1<Full, 2, 8> : hidden_l0l1<Full, 2, 4>;
#else
            auto mainL0 = hidden_l0l1<Full, 2, 4>;
#endif
            CK(cudaLaunchKernelEx(&cfg, mainL0, l0args));
            CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
            cudaLaunchAttribute mattr{};
            mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
            mattr.val.launchCompletionEvent.event = S.mid_launched;
            cudaLaunchConfig_t mcfg{};
            mcfg.gridDim = kMidBlocks;
            mcfg.blockDim = 384;
            mcfg.dynamicSmemBytes = kL0Smem;
            mcfg.stream = S.side_mid;
            mcfg.attrs = &mattr;
            mcfg.numAttrs = 1;
            CK(cudaLaunchKernelEx(&mcfg, hidden_l0l1<Full, 2, 4>, l0args));
            CK(cudaEventRecord(S.mid_done, S.side_mid));
            CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
            hidden_l0l1<Full, kSideM, kSideN><<<kSideBlocks, 384, kL0Smem, S.side>>>(l0args);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
            continue;
        }
#endif
#if TPOW_CAN_PERSIST_L234
        if (use_p234 && j == 1) {
            if (wait_weights && g == 0) {
                for (int l = 2; l <= 5; ++l) CK(cudaStreamWaitEvent(S.stream, S.w_ready[l], 0));
            }
            const int8_t* w_l234 = S.w_hidden_all + size_t(4096) * 4096;
            const uint32_t* b_l234 = S.b_hidden_all + 4096u;
            CK(cudaLaunchKernelEx(&cfg, hidden_persist_l234<2, 8>,
                                  S.act[0], S.act[1], w_l234, b_l234,
                                  (const uint2*)S.w5p, part, S.persist_done, S.persist_meta));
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
            CK(cudaLaunchKernelEx(&mcfg, hidden_persist_l234<2, 4>,
                                  S.act[0], S.act[1], w_l234, b_l234,
                                  (const uint2*)S.w5p, part, S.persist_done, S.persist_meta));
            CK(cudaEventRecord(S.mid_done, S.side_mid));
            CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
            hidden_persist_l234<1, 2><<<kSideBlocks, 384, kSmem, S.side>>>(
                S.act[0], S.act[1], w_l234, b_l234,
                (const uint2*)S.w5p, part, S.persist_done, S.persist_meta);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
            break;
        }
#endif
#if TPOW_USE_MEGA4 && !TPOW_FORCE_PORTABLE_CLUSTER
        auto mainK = S.use_cluster16 ? (head ? hidden<Full, 4, 4, true, true>  : hidden<Full, 4, 4, false, true>)
                                     : (head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>);
#elif !TPOW_FORCE_PORTABLE_CLUSTER
        auto mainK = S.use_cluster16 ? (head ? hidden<Full, 2, 8, true, false> : hidden<Full, 2, 8, false, false>)
                                     : (head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>);
#else
        auto mainK = head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>;
#endif
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, steps, S.row_sum[j & 1], S.row_sum[1 - (j & 1)]));
        // Both branches fork from launch admission, not main completion or
        // each other. The next layer consumes all three grids' outputs.
#if TPOW_SIDE_TOPO == 2
        // Admit mid cluster (4x2 or 2x4) into GPC 7 before 6x(1x2) claims remaining pairs (prevents GPC-7 fragmentation).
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
#if TPOW_USE_MEGA4 && !TPOW_FORCE_PORTABLE_CLUSTER
        auto midK = S.use_cluster16 ? (head ? hidden<Full, 4, 2, true, true>  : hidden<Full, 4, 2, false, true>)
                                    : (head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>);
#else
        auto midK = head ? hidden<Full, 2, 4, true, false> : hidden<Full, 2, 4, false, false>;
#endif
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, steps, S.row_sum[j & 1], S.row_sum[1 - (j & 1)]));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
#if TPOW_USE_MEGA4 && !TPOW_FORCE_PORTABLE_CLUSTER
        auto sideK = S.use_cluster16 ? (head ? hidden<Full, kSideM, kSideN, true, true>  : hidden<Full, kSideM, kSideN, false, true>)
                                     : (head ? hidden<Full, kSideM, kSideN, true, false> : hidden<Full, kSideM, kSideN, false, false>);
#else
        auto sideK = head ? hidden<Full, kSideM, kSideN, true, false> : hidden<Full, kSideM, kSideN, false, false>;
#endif
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, steps, S.row_sum[j & 1], S.row_sum[1 - (j & 1)]);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
        if constexpr (kBIsU8) {
            if (j < 2) CK(cudaMemsetAsync(S.row_sum[j & 1], 0, rsum_bytes, S.stream));
        }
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

// Fast single-launch GPU repack from canonical raw weights/biases into amx::Model (~0.045 ms vs ~0.6 ms SHA-256).
// Produces bit-identical w[] & b[] for Intel AMX AND pre-folds b_vnni[] (-128*S_w*Q_MUL + flip) in registers via __dp4a
// so AMD EPYC AVX-512 VNNI workers skip CPU prepare_bias() entirely.
struct PackAmxRawArgs {
    const int8_t*   w0;
    const int8_t*   raw_w; // 4 x 16 MiB canonical W1..W4
    const int8_t*   w5;
    const uint32_t* b0;
    const uint32_t* raw_b; // 4 x 4096 folded (b - loff) * Q_MUL
    const uint32_t* b5;
    amx::Model*     dst;
};

__global__ void __launch_bounds__(256)
pack_amx_from_raw_kernel(PackAmxRawArgs args) {
    __shared__ uint32_t smem[32][17]; // +1 padding -> 0 bank conflicts on 32x16 transpose
    const unsigned cta = blockIdx.x;  // 0..127: L0, 128..639: L1..L4, 640: L5
    const unsigned tid = threadIdx.x; // 0..255
    unsigned l, p, in_w;
    const int8_t* src_w;
    const uint32_t* src_b;
    uint32_t b_add, flip;
    if (cta < 128u) {
        l = 0u; p = cta; in_w = 64u;
        src_w = args.w0; src_b = args.b0;
        b_add = kAIsU8 ? 0x80000000u : 0u;
        flip = 0x80000000u;
    } else if (cta < 640u) {
        const unsigned h = cta - 128u;
        l = 1u + (h >> 7); p = h & 127u; in_w = 4096u;
        src_w = args.raw_w + size_t(l - 1u) * (4096u * 4096u);
        src_b = args.raw_b + size_t(l - 1u) * 4096u;
        const uint32_t loff = (l == 4u) ? kHeadLayerOffset : kLayerOffset;
        b_add = loff * tpow::Q_MUL;
        flip = 0x80000000u;
    } else {
        l = 5u; p = 0u; in_w = 4096u;
        src_w = args.w5; src_b = args.b5;
        b_add = 0u; flip = 0u;
    }
    const unsigned k_blocks = in_w >> 6; // 1 for L0, 64 for L1..L5
    const unsigned row_in_p = tid >> 3;  // 0..31
    const unsigned q2 = tid & 7u;        // 0..7 (2 uint32s = 8 bytes per thread)
    const unsigned out_q = tid >> 4;     // 0..15
    const unsigned out_ch = tid & 15u;   // 0..15

    const int8_t* row_ptr = src_w + size_t(p * 32u + row_in_p) * size_t(in_w);
    const size_t w_off = (l == 0u) ? 0u : (size_t(64u) * 4096u + size_t(l - 1u) * (4096u * 4096u));
    uint32_t* dst_layer = reinterpret_cast<uint32_t*>(args.dst->w + w_off);
    uint32_t* dst_panel = dst_layer + size_t(p) * size_t(k_blocks) * 512u;

    int32_t my_sum = 0;
    #pragma unroll 1
    for (unsigned kb = 0; kb < k_blocks; ++kb) {
        const uint2 v = reinterpret_cast<const uint2*>(row_ptr + size_t(kb) * 64u)[q2];
#if defined(__CUDA_ARCH__)
        my_sum = __dp4a(int(v.x), 0x01010101, my_sum);
        my_sum = __dp4a(int(v.y), 0x01010101, my_sum);
#else
        for (int b = 0; b < 4; ++b) {
            my_sum += int32_t(int8_t((v.x >> (b * 8)) & 0xFFu));
            my_sum += int32_t(int8_t((v.y >> (b * 8)) & 0xFFu));
        }
#endif
        smem[row_in_p][q2 * 2u + 0u] = v.x;
        smem[row_in_p][q2 * 2u + 1u] = v.y;
        __syncthreads();

        uint32_t* dst_kb = dst_panel + size_t(kb) * 512u;
        dst_kb[tid]        = smem[out_ch][out_q];
        dst_kb[256u + tid] = smem[16u + out_ch][out_q];
        __syncthreads();
    }

    // 8-lane sub-warp butterfly reduction for each of the 32 rows in this panel.
    my_sum += __shfl_xor_sync(0xffffffffu, my_sum, 4);
    my_sum += __shfl_xor_sync(0xffffffffu, my_sum, 2);
    my_sum += __shfl_xor_sync(0xffffffffu, my_sum, 1);

    if (q2 == 0u) {
        constexpr uint32_t kNeg128Q = uint32_t(0u - 128u) * tpow::Q_MUL;
        const unsigned row = p * 32u + row_in_p;
        const uint32_t b_nat = src_b[row] + b_add;
        const unsigned boff = l * unsigned(amx::width) + row;
        args.dst->b[boff] = b_nat;
        args.dst->b_vnni[boff] = b_nat + uint32_t(my_sum) * kNeg128Q + flip;
    }
    if (cta == 0u && tid == 0u) {
        args.dst->has_b_vnni = 1u;
    }
}

int prepare_host() {
    PackAmxRawArgs args{
        S.layers[0].w, S.raw_w, S.layers[5].w,
        S.layers[0].b, S.raw_b, S.layers[5].b,
        S.device_model
    };
    pack_amx_from_raw_kernel<<<641, 256, 0, S.stream>>>(args);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.amx_packed, S.stream));
    CK(cudaStreamWaitEvent(S.copy, S.amx_packed, 0));
    CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                       cudaMemcpyDeviceToHost, S.copy));
    CK(cudaEventRecord(S.host_ready, S.copy));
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

unsigned dirty_units_for(unsigned valid);
int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
    // Only generate counters for valid units, even at the 2^59 boundary.
    // Full-grid padding reads initialized X0 and reduces into private, ignored partials.
#if TPOW_EMBED_V4
    auto& in = S.h_embed_in[S.embed_slot++ & 3u];
    in = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32u, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], &in, sizeof(tpow_embed_v4::EmbedInput), cudaMemcpyHostToDevice, st));
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
#if !TPOW_FUSED_ZERO
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(dirty_units_for(valid)) * 2048u, st));
#endif
    // When TPOW_FUSED_ZERO==1, S.part[buf] is pre-zeroed in tpow_init and fused-zeroed by head_digest_kernel.
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids_from(int buf, unsigned valid, bool wait_weights, int g_start = 0) {
    for (int g = g_start; unsigned(g) * (kRows / 16) < valid; ++g) {
        const unsigned left = valid - unsigned(g) * (kRows / 16);
        const unsigned steps = (left < kRows / 16 && TPOW_EMBED_V4) ? 8u * ((left + 791u) / 792u) : kTilesPerBlock;
        if (steps < kTilesPerBlock) {
            static_assert(kTilesPerBlock % 8 == 0 && kRows == 132u * kTilesPerBlock / 16u * 192u);
            if (run_grid(buf, g, wait_weights, steps)) return -1;
            continue;
        }
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs && !(wait_weights && g == 0)) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g, wait_weights)) return -1;
    }
    return 0;
}

int run_grids(int buf, unsigned valid, bool wait_weights) {
    return run_grids_from(buf, valid, wait_weights, 0);
}

unsigned dirty_units_for(unsigned valid) {
    constexpr unsigned grid = kRows / 16;
#if TPOW_EMBED_V4
    const unsigned full = (valid / grid) * grid;
    const unsigned left = valid - full;
    return full + (left ? 792u * ((left + 791u) / 792u) : 0u);
#else
    return (valid + grid - 1u) / grid * grid;
#endif
}

#if TPOW_JIT_L0L1
int launch_digest_and_xraw(const DigestMidstate& dmid, const PrgMidstate& xmid,
                           uint64_t first_prev, unsigned valid_prev, int slot_prev, int buf_prev,
                           uint64_t first_next, unsigned valid_next, int buf_next,
                           cudaStream_t st, bool record_done) {
    const unsigned dirty_prev = valid_prev ? dirty_units_for(valid_prev) : 0u;
    const unsigned dirty_next = valid_next ? dirty_units_for(valid_next) : 0u;
    const unsigned launch_dig_u = TPOW_INTERBATCH_ZERO ? dirty_prev : valid_prev;
    const unsigned n_dig_ctas = launch_dig_u ? (launch_dig_u + kDigestUnits - 1u) / kDigestUnits : 0u;
    constexpr unsigned kXBlksPerCta = unsigned(kDigestThreads) * unsigned(TPOW_XRAW_BLKS_PER_THR);
    const unsigned n_xraw_ctas = dirty_next ? (dirty_next * 32u + kXBlksPerCta - 1u) / kXBlksPerCta : 0u;
    const unsigned total_ctas = n_dig_ctas + n_xraw_ctas;
    if (total_ctas > 0u) {
        tpow_l0_ring::digest_and_xraw_kernel<kDigestThreads, kDigestUnits>
            <<<total_ctas, kDigestThreads, kDigestSmem, st>>>(
                dmid, first_prev, valid_prev, dirty_prev,
                S.part[buf_prev], S.layers[5].b, S.hdig[slot_prev],
                xmid, first_next, valid_next, dirty_next,
                reinterpret_cast<uint8_t*>(S.x_raw[buf_next]), n_dig_ctas);
        CK(cudaGetLastError());
    }
#if !TPOW_INTERBATCH_ZERO
    if (dirty_prev > 0u) {
        CK(cudaMemsetAsync(S.part[buf_prev], 0, size_t(dirty_prev) * 2048u, st));
    }
#endif
    if (record_done) CK(cudaEventRecord(S.done[slot_prev], st));
    return 0;
}
#endif

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, cudaStream_t st) {
    const unsigned dirty = dirty_units_for(valid);
    const unsigned launch_u = TPOW_FUSED_ZERO ? dirty : valid;
    head_digest_kernel<<<(launch_u + kDigestUnits - 1) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
        dmid, first, valid, dirty, S.part[slot % kBuffers], S.layers[5].b, S.hdig[slot]);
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

    CK(cudaMalloc(&S.w_hidden_all, size_t(p.hidden_layers) * p.d * p.d));
    CK(cudaMalloc(&S.b_hidden_all, size_t(p.hidden_layers) * p.d * sizeof(uint32_t)));
    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        if (l >= 1 && l <= int(p.hidden_layers)) {
            L.w = S.w_hidden_all + size_t(l - 1) * p.d * p.d;
            L.b = S.b_hidden_all + size_t(l - 1) * p.d;
        } else {
            CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
            CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        }
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
#if TPOW_JIT_L0L1
    CK(cudaFuncSetAttribute(tpow_l0_ring::digest_and_xraw_kernel<kDigestThreads, kDigestUnits>,
                            cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
    CK(cudaMalloc(&S.w0_sw64, size_t(16) * tpow_l0_ring::kL0WBytes));
    CK(cudaMalloc(&S.x_ring,  tpow_schedule::kL0RingBytes));
    CK(cudaMalloc(&S.l0_sync, size_t(tpow_l0_ring::kSyncTotalWords) * sizeof(uint32_t)));
    CK(cudaMemset(S.l0_sync, 0, size_t(tpow_l0_ring::kSyncTotalWords) * sizeof(uint32_t)));
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMalloc(&S.x_raw[buf], size_t(kBatchUnits) * 1024u));
    }
#endif
#if TPOW_PERSIST_L234
    CK(cudaMalloc(&S.persist_done, size_t(kRows / 192u) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.persist_meta, 4u * sizeof(uint32_t)));
    CK(cudaMemset(S.persist_done, 0, size_t(kRows / 192u) * sizeof(uint32_t)));
    CK(cudaMemset(S.persist_meta, 0, 4u * sizeof(uint32_t)));
#endif
#if TPOW_USE_PERM_V7
    CK(tpow_perm_v7::init_perm_v7_attrs());
#endif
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
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    if constexpr (kBIsU8) {
        CK(cudaMalloc(&S.row_sum[0], size_t(kRows) * sizeof(uint32_t)));
        CK(cudaMalloc(&S.row_sum[1], size_t(kRows) * sizeof(uint32_t)));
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

    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  2, 4, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#if TPOW_USE_MEGA4 && !TPOW_FORCE_PORTABLE_CLUSTER
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 4, 2, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  4, 2, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 4, 2, true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  4, 2, true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    {
        constexpr int kC16M = TPOW_USE_MEGA4 ? 4 : 2;
        constexpr int kC16N = TPOW_USE_MEGA4 ? 4 : 8;
        constexpr bool kC16Mega4 = TPOW_USE_MEGA4;
        if (cudaFuncSetAttribute(hidden<true,  kC16M, kC16N, false, kC16Mega4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<true,  kC16M, kC16N, false, kC16Mega4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<true,  kC16M, kC16N, true,  kC16Mega4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<true,  kC16M, kC16N, true,  kC16Mega4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<false, kC16M, kC16N, false, kC16Mega4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<false, kC16M, kC16N, false, kC16Mega4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<false, kC16M, kC16N, true,  kC16Mega4>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
            cudaFuncSetAttribute(hidden<false, kC16M, kC16N, true,  kC16Mega4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
            if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, kC16M, kC16N, false, kC16Mega4>, &probe_cfg) == cudaSuccess &&
                num_clusters >= (kMainBlocks / 16)) {
                S.use_cluster16 = true;
            }
        }
        (void)cudaGetLastError();
    }
#endif

#if TPOW_JIT_L0L1
    // Probe full 132-CTA residency for JIT L0-in-L1 (requires all 132 CTAs co-resident; uses kL0Smem).
    S.use_jit_l0l1 = false;
    {
        int sm_count = 0;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        const bool attrs_ok =
            cudaFuncSetAttribute(hidden_l0l1<false, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kL0Smem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden_l0l1<true,  kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kL0Smem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden_l0l1<false, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kL0Smem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden_l0l1<true,  2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kL0Smem) == cudaSuccess;
        bool c16_l0_ok = true;
#if !TPOW_FORCE_PORTABLE_CLUSTER
        if (S.use_cluster16) {
            c16_l0_ok =
                cudaFuncSetAttribute(hidden_l0l1<false, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_l0l1<false, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kL0Smem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_l0l1<true,  2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_l0l1<true,  2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kL0Smem) == cudaSuccess;
        }
#endif
        if (attrs_ok && c16_l0_ok && sm_count >= 132) {
            int n_main = 0, n_mid = 0, n_side = 0;
            cudaLaunchConfig_t pcfg{};
            pcfg.blockDim = 384;
            pcfg.dynamicSmemBytes = kL0Smem;
            cudaLaunchAttribute pattr{};
            pattr.id = cudaLaunchAttributeClusterDimension;
            pcfg.attrs = &pattr;
            pcfg.numAttrs = 1;

            auto* main_fn =
#if !TPOW_FORCE_PORTABLE_CLUSTER
                S.use_cluster16 ? hidden_l0l1<true, 2, 8> : hidden_l0l1<true, 2, 4>;
            const unsigned main_cl = S.use_cluster16 ? 16u : 8u;
#else
                hidden_l0l1<true, 2, 4>;
            const unsigned main_cl = 8u;
#endif
            pcfg.gridDim = kMainBlocks; pattr.val.clusterDim = {main_cl, 1, 1};
            bool ok_occ = cudaOccupancyMaxActiveClusters(&n_main, main_fn, &pcfg) == cudaSuccess && n_main >= int(kMainBlocks / main_cl);
            pcfg.gridDim = kMidBlocks;  pattr.val.clusterDim = {8, 1, 1};
            ok_occ = ok_occ && cudaOccupancyMaxActiveClusters(&n_mid, hidden_l0l1<true, 2, 4>, &pcfg) == cudaSuccess && n_mid >= 1;
            pcfg.gridDim = kSideBlocks; pattr.val.clusterDim = {2, 1, 1};
            ok_occ = ok_occ && cudaOccupancyMaxActiveClusters(&n_side, hidden_l0l1<true, kSideM, kSideN>, &pcfg) == cudaSuccess && n_side >= int(kSideBlocks / 2);
            if (ok_occ) S.use_jit_l0l1 = true;
        }
        (void)cudaGetLastError();
    }
#endif

#if TPOW_CAN_PERSIST_L234
    // Probe full 132-CTA residency for persistent L2->L3->L4 (requires cluster16 + WAIT1 if RING4).
    S.use_persist_l234 = false;
    if (S.use_cluster16) {
        int sm_count = 0;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        const bool p_attrs =
            cudaFuncSetAttribute(hidden_persist_l234<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
            cudaFuncSetAttribute(hidden_persist_l234<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden_persist_l234<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
            cudaFuncSetAttribute(hidden_persist_l234<1, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess;
        if (p_attrs && sm_count >= 132) {
            int n_main = 0, n_mid = 0, n_side = 0;
            cudaLaunchConfig_t pcfg{};
            pcfg.blockDim = 384;
            pcfg.dynamicSmemBytes = kSmem;
            cudaLaunchAttribute pattr{};
            pattr.id = cudaLaunchAttributeClusterDimension;
            pcfg.attrs = &pattr;
            pcfg.numAttrs = 1;
            pcfg.gridDim = kMainBlocks; pattr.val.clusterDim = {16, 1, 1};
            bool ok_p = cudaOccupancyMaxActiveClusters(&n_main, hidden_persist_l234<2, 8>, &pcfg) == cudaSuccess && n_main >= int(kMainBlocks / 16u);
            pcfg.gridDim = kMidBlocks;  pattr.val.clusterDim = {8, 1, 1};
            ok_p = ok_p && cudaOccupancyMaxActiveClusters(&n_mid, hidden_persist_l234<2, 4>, &pcfg) == cudaSuccess && n_mid >= 1;
            pcfg.gridDim = kSideBlocks; pattr.val.clusterDim = {2, 1, 1};
            ok_p = ok_p && cudaOccupancyMaxActiveClusters(&n_side, hidden_persist_l234<1, 2>, &pcfg) == cudaSuccess && n_side >= int(kSideBlocks / 2u);
            if (ok_p) S.use_persist_l234 = true;
        }
        (void)cudaGetLastError();
    }
#endif

    // Warm up kernels and initialize padding rows with a disposable seed.
    // A failed 16-block launch falls back to the portable 8-block cluster.
#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int buf = 0; buf < kBuffers; ++buf) {
            if (S.embed_op[buf].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                    S.layers[0].b, S.act[0], sm_count, S.row_sum[0]) != 0) return -1;
        }
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    const unsigned warm_units = TPOW_EMBED_V4 ? 792u : (kRows / 16);
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMemsetAsync(S.part[buf], 0, size_t(kBatchUnits) * 2048u, S.stream));
        if (prepare_batch(sw, 0, warm_units, buf, S.stream)) return -1;
    }
#if TPOW_JIT_L0L1
    if (S.use_jit_l0l1) {
        PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
        if (launch_digest_and_xraw(dmid, xmid, 0, 0u, 0, 0, 0, warm_units, 0, S.stream, false) != 0) return -1;
    }
#endif
    // Minimal 1-grid probe (steps=8 when EMBED_V4=1 -> ~0.5 J vs ~35 J for 4 full grids)
    // exercises hidden<false>, cluster16 admission, and head_digest for amx::check.
    if (run_grids(0, warm_units, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
#if TPOW_JIT_L0L1
        if (S.use_jit_l0l1) {
            (void)cudaGetLastError();
            S.use_jit_l0l1 = false;
            CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048u, S.stream));
            if (prepare_batch(sw, 0, warm_units, 0, S.stream)) return -1;
            if (run_grids(0, warm_units, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
                if (!S.use_cluster16) return -1;
                (void)cudaGetLastError();
                S.use_cluster16 = false;
                CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048u, S.stream));
                if (prepare_batch(sw, 0, warm_units, 0, S.stream) || run_grids(0, warm_units, false)) return -1;
            }
        } else
#endif
        {
            if (!S.use_cluster16) return -1;
            (void)cudaGetLastError();
            S.use_cluster16 = false;
            CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048u, S.stream));
            if (prepare_batch(sw, 0, warm_units, 0, S.stream) || run_grids(0, warm_units, false)) return -1;
        }
    }
#if TPOW_JIT_L0L1
    if (S.use_jit_l0l1) {
        uint32_t ab = 0u;
        CK(cudaMemcpy(&ab, S.l0_sync + tpow_l0_ring::kStickyAbortOff, sizeof(uint32_t), cudaMemcpyDeviceToHost));
        if (ab != 0u) {
            S.use_jit_l0l1 = false;
            CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048u, S.stream));
            if (prepare_batch(sw, 0, warm_units, 0, S.stream) || run_grids(0, warm_units, false)) return -1;
        }
    }
#endif
    if (digest_batch(dmid, 0, warm_units, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
#endif
    // Full-grid residency & abort probe OUTSIDE #if TPOW_GRID_GRAPHS so -DTPOW_GRID_GRAPHS=0 stays safe!
    {
#if TPOW_JIT_L0L1
        if (S.use_jit_l0l1) {
            PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
            if (launch_digest_and_xraw(dmid, xmid, 0, 0u, 0, 0, 0, kRows / 16u, 0, S.stream, false) != 0) return -1;
            CK(cudaMemsetAsync(S.l0_sync + tpow_l0_ring::kStickyAbortOff, 0, sizeof(uint32_t), S.stream));
        }
#endif
#if TPOW_CAN_PERSIST_L234
        if (S.use_persist_l234) {
            CK(cudaMemsetAsync(S.persist_done, 0, size_t(kRows / 192u) * sizeof(uint32_t), S.stream));
            CK(cudaMemsetAsync(S.persist_meta, 0, 4u * sizeof(uint32_t), S.stream));
        }
#endif
        bool probe_ok = false;
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs) {
            probe_ok = (cudaGraphLaunch(S.grid_graph[0][0], S.stream) == cudaSuccess &&
                        cudaStreamSynchronize(S.stream) == cudaSuccess);
            if (!probe_ok) {
                (void)cudaGetLastError();
                destroy_grid_graphs();
            }
        }
#endif
        if (!probe_ok) {
#if TPOW_JIT_L0L1
            if (S.use_jit_l0l1) {
                CK(cudaMemsetAsync(S.l0_sync + tpow_l0_ring::kStickyAbortOff, 0, sizeof(uint32_t), S.stream));
            }
#endif
#if TPOW_CAN_PERSIST_L234
            if (S.use_persist_l234) {
                CK(cudaMemsetAsync(S.persist_done, 0, size_t(kRows / 192u) * sizeof(uint32_t), S.stream));
                CK(cudaMemsetAsync(S.persist_meta, 0, 4u * sizeof(uint32_t), S.stream));
            }
#endif
            probe_ok = (specialized_grid<true>(0, 0, false) == 0 &&
                        cudaStreamSynchronize(S.stream) == cudaSuccess);
        }
        if (probe_ok) {
            bool any_abort = false;
#if TPOW_JIT_L0L1
            if (S.use_jit_l0l1) {
                uint32_t ab = 0u;
                CK(cudaMemcpy(&ab, S.l0_sync + tpow_l0_ring::kStickyAbortOff, sizeof(uint32_t), cudaMemcpyDeviceToHost));
                if (ab != 0u) { S.use_jit_l0l1 = false; any_abort = true; }
            }
#endif
#if TPOW_CAN_PERSIST_L234
            if (S.use_persist_l234) {
                uint32_t h_meta[4] = {};
                CK(cudaMemcpy(h_meta, S.persist_meta, sizeof(h_meta), cudaMemcpyDeviceToHost));
                if ((h_meta[1] & 0x80000000u) != 0u || h_meta[1] < 132u || h_meta[2] != 0u) {
                    S.use_persist_l234 = false;
                    any_abort = true;
                }
            }
#endif
#if TPOW_GRID_GRAPHS
            if (any_abort) destroy_grid_graphs();
#else
            (void)any_abort;
#endif
        } else {
            (void)cudaGetLastError();
#if TPOW_JIT_L0L1
            S.use_jit_l0l1 = false;
#endif
#if TPOW_CAN_PERSIST_L234
            S.use_persist_l234 = false;
#endif
        }
    }
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMemsetAsync(S.part[buf], 0, size_t(kBatchUnits) * 2048u, S.stream));
    }
    CK(cudaStreamSynchronize(S.stream));
    if (amx::supported()) {
        // The untimed dummy model checks both the packing path and the
        // two-thread arithmetic before either is trusted for a real seed.
        if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
            cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
            cudaStreamCreateWithPriority(&S.copy, cudaStreamNonBlocking, least_prio) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.amx_packed, cudaEventDisableTiming) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.late_join, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
                == cudaSuccess) {
            if (prepare_host()) return -1;
            CK(cudaEventSynchronize(S.host_ready));
            S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
        }
        if (!S.use_host) {
            (void)cudaGetLastError();
            if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
            if (S.late_join)  (void)cudaEventDestroy(S.late_join);
            if (S.amx_packed) (void)cudaEventDestroy(S.amx_packed);
            if (S.copy)       (void)cudaStreamDestroy(S.copy);
            if (S.host_model) (void)cudaFreeHost(S.host_model);
            if (S.device_model) (void)cudaFree(S.device_model);
            S.host_ready = S.late_join = S.amx_packed = nullptr;
            S.copy = nullptr; S.host_model = S.device_model = nullptr;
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
#if TPOW_CAN_PERSIST_L234
    if (S.use_persist_l234) {
        CK(cudaMemsetAsync(S.persist_meta + 2, 0, sizeof(uint32_t), S.stream));
    }
#endif

    HostTail host;
    const bool assist=S.use_host && n_units>=4*kBatchUnits;
    if (assist) amx::begin(seed,first_unit+n_units,n_units);
    unsigned suffix=0;
    uint64_t gpu_units=n_units;
    uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = gpu_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
#if TPOW_AUX_OVERLAP
    // Prepare input on aux while the model is built on the high-priority stream.
#if TPOW_JIT_L0L1
    if (!S.use_jit_l0l1)
#endif
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
#endif
    // make_model and run_grids execute FIFO on S.stream, so w_ready events are unneeded
    // and Batch 0 Grid 0 runs via pre-uploaded cudaGraphLaunch (100% full-grid graph coverage).
    if (make_model(sw, S.stream, false)) return -1;
    bool host_pending = false;
    if (assist) {
        if (prepare_host()) return -1;
        host_pending = true;
    }

    auto try_launch_host = [&](bool wait_if_needed) -> int {
        if (!host_pending) return 0;
        if (wait_if_needed) {
            CK(cudaEventSynchronize(S.host_ready));
        } else {
            cudaError_t q = cudaEventQuery(S.host_ready);
            if (q == cudaErrorNotReady) return 0;
            CK(q);
        }
        host_pending = false;
        amx::launch(S.host_model);
        host.running = true;
        return 0;
    };

#if TPOW_JIT_L0L1
    if (S.use_jit_l0l1) {
        PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
        CK(cudaMemsetAsync(S.l0_sync + tpow_l0_ring::kStickyAbortOff, 0, sizeof(uint32_t), S.stream));
        // Inter-batch schedule on S.stream: S.aux never starves behind persistent 132-CTA clusters.
        // pack_amx_from_raw_kernel already ran on S.stream (0.045 ms) and S.copy CE D2H overlaps Batch 0!
        if (launch_digest_and_xraw(dmid, xmid, 0, 0u, 0, 0, first_unit, count(0), 0, S.stream, false)) return -1;
        for (uint64_t b = 0; b <= n_batches; ++b) {
            if (host.running && b < n_batches) {
                const uint64_t left = n_units - b * kBatchUnits;
                if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
                    constexpr unsigned kGridUnits = kRows / 16;
                    const unsigned u_now = amx::completed();
                    const uint64_t rem_now = (left > u_now) ? (left - u_now) : 0ull;
                    unsigned g_safe = (b > 0 && rem_now > 2048u) ? unsigned((rem_now - 2048u) / kGridUnits) : 0u;
                    if (g_safe >= unsigned(kBundle)) g_safe = unsigned(kBundle - 1);
                    if (uint64_t(g_safe) * kGridUnits >= left) g_safe = 0u;

                    if (g_safe >= 1u) {
                        // Safe late-join final batch: S.x_raw[buf] already holds pre-shrink count(b) units
                        // prepared by batch b-1's inter-batch digest_and_xraw_kernel on S.stream.
                        const uint64_t first = first_unit + b * kBatchUnits;
                        const int slot = int(b & 1), buf = slot % kBuffers;
                        for (unsigned g = 0; g < g_safe; ++g) {
#if TPOW_GRID_GRAPHS
                            if (S.has_grid_graphs) {
                                CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
                            } else
#endif
                            {
                                if (run_grid(buf, int(g), false)) return -1;
                            }
                            if (g_safe >= 2u && g == g_safe - 2u) {
                                CK(cudaEventRecord(S.late_join, S.stream));
                            }
                        }
                        const uint64_t pb = b - 1;
                        CK(cudaEventSynchronize(S.done[pb & 1]));
                        if (emit(emit_ctx, S.hdig[pb & 1], count(pb)) != 0) return -1;
                        if (g_safe >= 2u) {
                            CK(cudaEventSynchronize(S.late_join));
                        }
                        const unsigned done = host.finish();
                        const unsigned max_suf = unsigned(left - uint64_t(g_safe) * kGridUnits);
                        suffix = done > max_suf ? max_suf : done;
                        gpu_units = n_units - suffix;
                        n_batches = b + 1;
                        const unsigned valid = count(b);
                        if (run_grids_from(buf, valid, false, int(g_safe))) return -1;
                        if (launch_digest_and_xraw(dmid, xmid, first, valid, slot, buf,
                                                   0, 0u, 0, S.stream, true)) return -1;
                        continue;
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
                if (run_grids(buf, valid, false)) return -1;
                const uint64_t next_first = first + kBatchUnits;
                const unsigned next_valid = (b + 1 < n_batches) ? count(b + 1) : 0u;
                const int next_buf = (kBuffers > 1) ? (buf ^ 1) : 0;
                if (launch_digest_and_xraw(dmid, xmid, first, valid, slot, buf,
                                           next_first, next_valid, next_buf, S.stream, true)) return -1;
                if (host_pending) {
                    if (try_launch_host(b == 0)) return -1;
                }
            }
            if (b > 0) {
                const uint64_t pb = b - 1;
                CK(cudaEventSynchronize(S.done[pb & 1]));
                if (host.running) amx::observe(n_units, (pb + 1) * kBatchUnits, kBatchUnits, kRows / 16);
                const unsigned k = count(pb);
                if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
            }
        }
        uint32_t ab = 0u;
        CK(cudaMemcpy(&ab, S.l0_sync + tpow_l0_ring::kStickyAbortOff, sizeof(uint32_t), cudaMemcpyDeviceToHost));
        if (ab != 0u) return -1;
#if TPOW_CAN_PERSIST_L234
        if (S.use_persist_l234) {
            uint32_t pm2 = 0u;
            CK(cudaMemcpy(&pm2, S.persist_meta + 2, sizeof(uint32_t), cudaMemcpyDeviceToHost));
            if (pm2 != 0u) return -1;
        }
#endif
        if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
        return 0;
    }
#endif

    for (uint64_t b = 0; b <= n_batches; ++b) {
        // A prepared but unlaunched last batch may shrink. Launches that
        // already own GPU output are never shortened retrospectively.
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
                constexpr unsigned kGridUnits = kRows / 16;
                const unsigned u_now = amx::completed();
                const uint64_t rem_now = (left > u_now) ? (left - u_now) : 0ull;
                unsigned g_safe = (b > 0 && rem_now > 2048u) ? unsigned((rem_now - 2048u) / kGridUnits) : 0u;
                if (g_safe >= unsigned(kBundle)) g_safe = unsigned(kBundle - 1);
                if (uint64_t(g_safe) * kGridUnits >= left) g_safe = 0u;

                if (g_safe >= 1u) {
                    // Late-join final batch: enqueue guaranteed full grids g = 0..g_safe-1 first so the GPU
                    // stays 100% busy while we emit batch b-1 (and optionally finish g_safe-2) before stopping CPU.
                    const uint64_t first = first_unit + b * kBatchUnits;
                    const int slot = int(b & 1), buf = slot % kBuffers;
#if TPOW_AUX_OVERLAP
                    CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
                    if (prepare_batch(sw, first, unsigned(left < kBatchUnits ? left : kBatchUnits), buf, S.stream)) return -1;
#endif
                    for (unsigned g = 0; g < g_safe; ++g) {
#if TPOW_GRID_GRAPHS
                        if (S.has_grid_graphs) {
                            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
                        } else
#endif
                        {
                            if (run_grid(buf, int(g), false)) return -1;
                        }
                        if (g_safe >= 2u && g == g_safe - 2u) {
                            CK(cudaEventRecord(S.late_join, S.stream));
                        }
                    }
                    // Drain and emit previous batch b-1 while CPU continues crunching!
                    const uint64_t pb = b - 1;
                    CK(cudaEventSynchronize(S.done[pb & 1]));
                    if (emit(emit_ctx, S.hdig[pb & 1], count(pb)) != 0) return -1;
                    if (g_safe >= 2u) {
                        CK(cudaEventSynchronize(S.late_join));
                    }
                    // Now g = g_safe-1 (~21.5 ms) is running on GPU; join CPU instantaneously and launch remaining grids.
                    const unsigned done = host.finish();
                    const unsigned max_suf = unsigned(left - uint64_t(g_safe) * kGridUnits);
                    suffix = done > max_suf ? max_suf : done;
                    gpu_units = n_units - suffix;
                    n_batches = b + 1;
                    const unsigned valid = count(b);
                    if (run_grids_from(buf, valid, false, int(g_safe))) return -1;
#if TPOW_AUX_OVERLAP
                    CK(cudaEventRecord(S.partials_ready[buf], S.stream));
                    CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
                    if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
#else
                    if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
                    continue;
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
#if TPOW_AUX_OVERLAP
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            // FIFO on aux: digest(b-1) -> prepare(b+1) -> digest(b).
            // Publish the next input BEFORE waiting on this bundle's head.
            // This also protects slot reuse without an extra host sync.
            if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1, S.aux))
                return -1;
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
#else
            if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
            // After queueing Batch 0 + prepare(1) + digest(0), wait on dedicated S.copy D2H (~2.5 ms)
            // while GPU runs Batch 0 (~86 ms) so CPU launches ~75 ms earlier with zero S.aux/GPU stall.
            if (host_pending) {
                if (try_launch_host(b == 0)) return -1;
            }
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
#if TPOW_CAN_PERSIST_L234
    if (S.use_persist_l234) {
        uint32_t pm2 = 0u;
        CK(cudaMemcpy(&pm2, S.persist_meta + 2, sizeof(uint32_t), cudaMemcpyDeviceToHost));
        if (pm2 != 0u) return -1;
    }
#endif
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
