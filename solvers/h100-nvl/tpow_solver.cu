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
#define TPOW_HEAD_OPT 1       // 1: 2-batch RS-WGMMA + first_bias preload + 64/64 next[128]=kOffset hiding
#endif
#ifndef TPOW_HEAD_MOV_SPLIT
#define TPOW_HEAD_MOV_SPLIT 64
#endif
#ifndef TPOW_SASS_DIET
#define TPOW_SASS_DIET 1      // 1: single base dst0 in epilogue + hoisted cur_tile in issue_tile
#endif
#ifndef TPOW_KOFFSET
#define TPOW_KOFFSET 0x00140000u // 1,310,720 (2 static 1-bits; silicon-proven Pareto optimum)
#endif
#ifndef TPOW_PERM_V7_SILOS
#define TPOW_PERM_V7_SILOS 2
#endif
#ifndef TPOW_PERM_V7_MODE
#define TPOW_PERM_V7_MODE 0   // Raw 8-bit 2's-complement Hamming (1-pass BMMA.AND.POPC)
#endif
#ifndef TPOW_PERM_V7_W30
#define TPOW_PERM_V7_W30 4    // Pure 4-cycle: d01 + d12 + d23 + d30 (matches Hopper 32:32:32:31 N-mux)
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif

#include "perm_v7_quad.cuh"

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

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
// Bundle grids so each host emit/SHA batch covers 50,688 units (4/2/1 grids for 128/256/512 tiles/block).
constexpr int kBundle = 512 / kTilesPerBlock;
constexpr unsigned kGridUnits = kRows / 16;
constexpr int kBatchUnits = kBundle * int(kGridUnits);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kBundle >= 1 && kBundle * kTilesPerBlock == 512 && kBatchUnits == 50688);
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

// Fold -kOffset into the bias before multiplying by Q_MUL. 0x00555555u acts as a 2-bit
// local carry/borrow firewall at every bit position without changing any output bit.
constexpr uint32_t kOffset = TPOW_KOFFSET;
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    const int lane = tid & 3;
    int8_t* dst0 = y + size_t(Preload ? (act_offset_tile(unsigned(col) >> 7, unsigned(row)) + unsigned(r & ~63) * 128u)
                                      : act_offset(unsigned(col) >> 7, unsigned(r & ~63)))
                     + wire::xvec<64>(unsigned(r & 63), unsigned(lane));
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t z0[4], z1[4];
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            const uint2 b0 = (Preload && g == 0 && q < 2) ? prefetched[2 * q + 0] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * q + 0) * 8 + lane * 2);
            const uint2 b1 = (Preload && g == 0 && q < 2) ? prefetched[2 * q + 1] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * q + 1) * 8 + lane * 2);
            const int a0 = g * 32 + q * 8;
            const uint32_t v00 = c[a0 + 0] * tpow::Q_MUL + b0.x;
            const uint32_t v01 = c[a0 + 1] * tpow::Q_MUL + b0.y;
            const uint32_t v10 = c[a0 + 2] * tpow::Q_MUL + b0.x;
            const uint32_t v11 = c[a0 + 3] * tpow::Q_MUL + b0.y;
            const uint32_t v02 = c[a0 + 4] * tpow::Q_MUL + b1.x;
            const uint32_t v03 = c[a0 + 5] * tpow::Q_MUL + b1.y;
            const uint32_t v12 = c[a0 + 6] * tpow::Q_MUL + b1.x;
            const uint32_t v13 = c[a0 + 7] * tpow::Q_MUL + b1.y;
            if constexpr (Preload) {
                #pragma unroll
                for (int k = 0; k < 8; ++k) {
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + k]) : "n"(kOffset));
                }
            }
            z0[q] = pack_top(v00, v01, v02, v03);
            z1[q] = pack_top(v10, v11, v12, v13);
        }
        int8_t* dst_g = dst0 + size_t(g >> 1) * kActStride + (g & 1) * 4096;
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
    }
}

#if !TPOW_EMBED_V4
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
    // Warp zero gates its own reuse via barrier.sync; skip self in 2-row clusters.
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (lane < M * N && (M == 1 ? (lane % M == rank % M || lane / M == rank / M)
                                : ((lane % M == rank % M) != (lane / M == rank / M)))) {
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
#endif

#if TPOW_HEAD_OPT && TPOW_HEAD_WGMMA
// 2-batch RS-WGMMA head epilogue: overlaps W5 cp.async.ca arrival with kc=0..3 quantization,
// kc=4..7 quantization with Batch 1, and hides all 128 next[i]=kOffset resets behind Batch 2 + UBLKRED.
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, int row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg, unsigned elected,
                                                     const uint2* prefetched, uint32_t* next) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u, t = lane & 3u, warp = tid >> 5;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    const uint32_t bsm16 = (bsm >> 4) + (1u << 16);
    constexpr uint64_t bhigh = (1ull << 62) | (64ull << 32);

    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            const uint2 b0 = (kc == 0) ? prefetched[2 * q + 0]
                                       : *reinterpret_cast<const uint2*>(bias + kc * 32 + (2 * q + 0) * 8 + t * 2);
            const uint2 b1 = (kc == 0) ? prefetched[2 * q + 1]
                                       : *reinterpret_cast<const uint2*>(bias + kc * 32 + (2 * q + 1) * 8 + t * 2);
            const int base_c = kc * 16 + q * 8;
            const uint32_t v00 = c[base_c + 0] * tpow::Q_MUL + b0.x;
            const uint32_t v01 = c[base_c + 1] * tpow::Q_MUL + b0.y;
            const uint32_t v10 = c[base_c + 2] * tpow::Q_MUL + b0.x;
            const uint32_t v11 = c[base_c + 3] * tpow::Q_MUL + b0.y;
            const uint32_t v02 = c[base_c + 4] * tpow::Q_MUL + b1.x;
            const uint32_t v03 = c[base_c + 5] * tpow::Q_MUL + b1.y;
            const uint32_t v12 = c[base_c + 6] * tpow::Q_MUL + b1.x;
            const uint32_t v13 = c[base_c + 7] * tpow::Q_MUL + b1.y;
            a0[kc][2 * q + 0] = pack_top(v00, v01, v02, v03);
            a0[kc][2 * q + 1] = pack_top(v10, v11, v12, v13);
        }
    }

    if (wg == 2) {
        asm volatile("cp.async.wait_group 0;" ::: "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("barrier.sync 3, 128;" ::: "memory");
        if (tid == 256u)
            asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(hbar) : "memory");
    }
    wait_stage(hbar, parity);

    uint32_t h[16];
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
            a0[kc][0], a0[kc][1], a0[kc][2], a0[kc][3], bhigh | uint64_t(bsm16 + kc * 2u),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#else
    (void)bsm16; (void)bhigh;
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        const int kc_full = kc + 4;
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            const uint2 b0 = *reinterpret_cast<const uint2*>(bias + kc_full * 32 + (2 * q + 0) * 8 + t * 2);
            const uint2 b1 = *reinterpret_cast<const uint2*>(bias + kc_full * 32 + (2 * q + 1) * 8 + t * 2);
            const int base_c = kc_full * 16 + q * 8;
            const uint32_t v00 = c[base_c + 0] * tpow::Q_MUL + b0.x;
            const uint32_t v01 = c[base_c + 1] * tpow::Q_MUL + b0.y;
            const uint32_t v10 = c[base_c + 2] * tpow::Q_MUL + b0.x;
            const uint32_t v11 = c[base_c + 3] * tpow::Q_MUL + b0.y;
            const uint32_t v02 = c[base_c + 4] * tpow::Q_MUL + b1.x;
            const uint32_t v03 = c[base_c + 5] * tpow::Q_MUL + b1.y;
            const uint32_t v12 = c[base_c + 6] * tpow::Q_MUL + b1.x;
            const uint32_t v13 = c[base_c + 7] * tpow::Q_MUL + b1.y;
            a1[kc][2 * q + 0] = pack_top(v00, v01, v02, v03);
            a1[kc][2 * q + 1] = pack_top(v10, v11, v12, v13);
        }
    }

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
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a1[kc][0], a1[kc][1], a1[kc][2], a1[kc][3], bhigh | uint64_t(bsm16 + 256u + kc * 2u),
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

    constexpr int kSplit = 128 - TPOW_HEAD_MOV_SPLIT;
    #pragma unroll
    for (int i = kSplit; i < 128; ++i) {
        asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset) : "memory");
    }

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    }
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
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 96u) == 0u && elected) {
        uint32_t* dst = part + size_t(unsigned(row) / 16u + warp) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab) : "memory");
    }

    #pragma unroll
    for (int i = 0; i < kSplit; ++i) {
        asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset) : "memory");
    }

    if ((tid & 96u) == 0u && elected) {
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
    const unsigned active_steps = (!Full && trim_tail && M == 1 && blockIdx.x >= kSideBlocks - 4)
        ? (steps & ~3u) : steps;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr int consumers = M + N - (M == 1 ? 1 : 2);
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
    const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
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
                                 :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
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
    };
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < active_steps) {
            issue_tile(tile_at<M, N>(bid, it, steps), it, t);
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
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    constexpr bool use_head_opt = (TPOW_HEAD_OPT && TPOW_HEAD_WGMMA);
    #pragma unroll 1
    for (unsigned iter = 0; iter < active_steps; ++iter) {
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (HEAD && !use_head_opt) ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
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
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if ((wg==2) && true) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M,N>(release,0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                if constexpr (use_head_opt) {
                    asm volatile("cp.async.commit_group;" ::: "memory");
                } else {
                    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
                    if (tid == 256)
                        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                     :: "r"(base + kHeadBarOffset) : "memory");
                }
            }
#endif
            if ((!HEAD || use_head_opt) && t == 15) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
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
                                 base + kHeadBarOffset, iter & 1, wg, elected, first_bias, next);
#else
            head_epilogue_wg(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
#endif
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1);
        } else {
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next);
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
        }
    }
    if constexpr (HEAD) {
        if (elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

#if !TPOW_HEAD_WGMMA
__global__ void __launch_bounds__(128) pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint2* __restrict__ w5p) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + lane / 4) * 4096;
    uint32_t b0 = r[P4[k32 * 32 + 2 * t]] | (r[P4[k32 * 32 + 2 * t + 1]] << 8) | (r[P4[k32 * 32 + 8 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 9 + 2 * t]]) << 24);
    uint32_t b1 = r[P4[k32 * 32 + 16 + 2 * t]] | (r[P4[k32 * 32 + 17 + 2 * t]] << 8) | (r[P4[k32 * 32 + 24 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 25 + 2 * t]]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}
#endif

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm0, const uint16_t* __restrict__ perm_all,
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
    const uint16_t* P_in  = (layer == 0) ? perm0 : (perm_all + size_t(layer - 1) * 4096u);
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
    #pragma unroll
    for (int w = 0; w < 4; ++w) {
        const int u0 = w * 4;
        const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
        const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
        const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
        const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
        out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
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
    if constexpr (kDigestThreads % 128 == 0) {
        const uint32_t f = uint32_t(tid) & 127u, ln = f & 31u;
        const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
        const uint32_t bx = sb[colx], by = sb[colx + 1u];
        const uint32_t idx0 = (g * 32u + colx) >> 1;
        const uint32_t idx1 = ((g + 8u) * 32u + colx) >> 1;
        #pragma unroll 8
        for (uint32_t i = uint32_t(tid); i < cnt * 128u; i += kDigestThreads) {
            uint4 v = __ldcs(src + i);
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]);
            y[idx0] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
            y[idx1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
        }
    } else {
        #pragma unroll 8
        for (uint32_t i = uint32_t(tid); i < cnt * 128u; i += kDigestThreads) {
            uint4 v = __ldcs(src + i);
            uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
            uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
            uint32_t bx = sb[colx], by = sb[colx + 1u];
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
            y[(g * 32u + colx) >> 1] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
            y[((g + 8u) * 32u + colx) >> 1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
        }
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
    cudaStream_t copy = nullptr;
    cudaEvent_t host_ready = nullptr, amx_raw_ready = nullptr, late_join = nullptr;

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
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in = nullptr;
    unsigned embed_slot = 0;
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w0 = nullptr;     // 256 KiB scratch for canonical W0 (feeds P0 + AMX/VNNI)
    uint32_t* raw_b0 = nullptr;   // 16 KiB scratch for canonical folded b0 (feeds P0 + AMX/VNNI)
    uint16_t* perm0 = nullptr;    // 8 KiB P0 permutation (W0 rows + W1 K-columns)
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act[2] = {nullptr, nullptr};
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
    args.w0    = reinterpret_cast<uint8_t*>(S.raw_w0);
    args.w5    = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b0    = reinterpret_cast<uint8_t*>(S.raw_b0);
    args.raw_b = reinterpret_cast<uint8_t*>(S.raw_b);
    args.b5    = reinterpret_cast<uint8_t*>(S.layers[5].b);
    prg_fill_all_model_kernel<<<kModelPrgGrid, 256, 0, st>>>(args);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.amx_raw_ready, st));

    // Layer-0 (W0: 4096x64) Isometric Booth16 quad ordering aliased in idle S.act[0] (~4.5 MiB).
    CK(tpow_perm_v7::launch_perm0_w0(S.raw_w0, S.raw_b0, S.act[0], S.perm0, S.layers[0].w, S.layers[0].b, st));
    if (record_events) CK(cudaEventRecord(S.w_ready[0], st));

    // L2-resident Mode 5 (Isometric Pure Booth16, W30=4, 2x2048) V7 permutation aliased in S.act[1] (~34 MiB).
    CK(tpow_perm_v7::launch_perm_v7_4layers(S.raw_w, S.act[1], S.perm, st));
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm0, S.perm,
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

// One grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full>
int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    const unsigned off = unsigned(g) * kGridUnits;
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_EMBED_V4
    const unsigned rows = (grid_units(steps) * 16 + 127) & ~127u;
    if (S.embed_op[buf].run(S.stream, g * kRows, rows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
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
        auto mainK = S.use_cluster16 ? (head ? hidden<Full, 2, 8, true> : hidden<Full, 2, 8, false>)
                                     : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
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
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, steps));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, steps);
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

// Single-launch GPU repack of canonical raw weights + folded VNNI biases into amx::Model (~0.045 ms).
struct PackAmxRawArgs {
    const int8_t* w0;
    const int8_t* raw_w;
    const int8_t* w5;
    const uint32_t* b0;
    const uint32_t* raw_b;
    const uint32_t* b5;
    amx::Model* dst;
};

__global__ void __launch_bounds__(256)
pack_amx_from_raw_kernel(PackAmxRawArgs args) {
    __shared__ uint32_t smem[32][17];
    const unsigned cta = blockIdx.x;  // 0..127: L0, 128..639: L1..L4, 640: L5
    const unsigned tid = threadIdx.x; // 0..255
    unsigned l, p, in_w;
    const int8_t* src_w;
    const uint32_t* src_b;
    uint32_t b_add, flip;
    if (cta < 128u) {
        l = 0u; p = cta; in_w = 64u;
        src_w = args.w0; src_b = args.b0;
        b_add = 0u; flip = 0x80000000u;
    } else if (cta < 640u) {
        const unsigned h = cta - 128u;
        l = 1u + (h >> 7); p = h & 127u; in_w = 4096u;
        src_w = args.raw_w + size_t(l - 1u) * (4096u * 4096u);
        src_b = args.raw_b + size_t(l - 1u) * 4096u;
        b_add = kOffset * tpow::Q_MUL;
        flip = 0x80000000u;
    } else {
        l = 5u; p = 0u; in_w = 4096u;
        src_w = args.w5; src_b = args.b5;
        b_add = 0u; flip = 0u;
    }
    const unsigned k_blocks = in_w >> 6;
    const unsigned row_in_p = tid >> 3;
    const unsigned q2 = tid & 7u;
    const unsigned out_q = tid >> 4;
    const unsigned out_ch = tid & 15u;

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
        S.raw_w0, S.raw_w, S.layers[5].w,
        S.raw_b0, S.raw_b, S.layers[5].b,
        S.device_model
    };
    CK(cudaStreamWaitEvent(S.copy, S.amx_raw_ready, 0));
    pack_amx_from_raw_kernel<<<641, 256, 0, S.copy>>>(args);
    CK(cudaGetLastError());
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

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
    // Only generate counters for valid units, even at the 2^59 boundary.
    // Clear all slots the selected schedule can touch; capacity is monotone in valid.
#if TPOW_EMBED_V4
    auto& in = S.h_embed_in[S.embed_slot++ & 3u];
    in = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], &in, sizeof(tpow_embed_v4::EmbedInput), cudaMemcpyHostToDevice, st));
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32ull, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    const unsigned full = valid / kGridUnits, last = valid % kGridUnits;
    const unsigned padded = full * kGridUnits + (last ? (TPOW_EMBED_V4 ? grid_units(grid_steps(last)) : kGridUnits) : 0u);
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids_from(int buf, unsigned valid, bool wait_weights, int g_start = 0) {
    for (int g = g_start; unsigned(g) * kGridUnits < valid; ++g) {
        const unsigned left = valid - unsigned(g) * kGridUnits;
        if (left < kGridUnits && TPOW_EMBED_V4) {
            static_assert(kRows == kTilesPerBlock * 1584u && kTilesPerBlock % 8 == 0);
            if (run_grid(buf, g, wait_weights, grid_steps(left))) return -1;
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
    CK(cudaMalloc(&S.raw_w0, size_t(4096) * 64));
    CK(cudaMalloc(&S.raw_b0, size_t(4096) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.perm0,  size_t(4096) * sizeof(uint16_t)));
    CK(cudaMalloc(&S.raw_w,  size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b,  size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.perm,   size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaEventCreateWithFlags(&S.amx_raw_ready, cudaEventDisableTiming));
    CK(tpow_perm_v7::init_perm_v7_attrs());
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
    constexpr unsigned probe = TPOW_EMBED_V4 ? grid_units(8) : kGridUnits;
    if (make_model(sw, S.stream, false)) return -1;
    if (prepare_batch(sw, 0, probe, 0, S.stream)) return -1;
    if (run_grids(0, probe, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, 0, probe, 0, S.stream) || run_grids(0, probe, false)) return -1;
    }
    if (digest_batch(dmid, 0, probe, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
    if (amx::supported()) {
        // Validate GPU repack + b_vnni folding + two-thread VNNI/AMX arithmetic against GPU probe digests.
        if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
            cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
            cudaStreamCreateWithPriority(&S.copy, cudaStreamNonBlocking, least_prio) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.late_join, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess &&
            cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess) {
            if (prepare_host()) return -1;
            CK(cudaEventSynchronize(S.host_ready));
            S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
        }
        if (!S.use_host) {
            (void)cudaGetLastError();
            if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
            if (S.late_join) (void)cudaEventDestroy(S.late_join);
            if (S.copy) (void)cudaStreamDestroy(S.copy);
            if (S.host_model) (void)cudaFreeHost(S.host_model);
            if (S.device_model) (void)cudaFree(S.device_model);
            S.host_ready = S.late_join = nullptr;
            S.copy = nullptr; S.host_model = S.device_model = nullptr;
        }
    }
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0][0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
    }
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMemsetAsync(S.part[buf], 0, size_t(kBatchUnits) * 2048u, S.stream));
    }
    CK(cudaStreamSynchronize(S.stream));
#endif
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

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
    // Prepare input on aux while the model is built on the high-priority stream.
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
#endif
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

    for (uint64_t b = 0; b <= n_batches; ++b) {
        // A prepared but unlaunched last batch may shrink. Launches that
        // already own GPU output are never shortened retrospectively.
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
                const unsigned u_now = amx::completed();
                const uint64_t rem_now = (left > u_now) ? (left - u_now) : 0ull;
                unsigned g_safe = (b > 0 && rem_now > 2048u) ? unsigned((rem_now - 2048u) / kGridUnits) : 0u;
                if (g_safe >= unsigned(kBundle)) g_safe = unsigned(kBundle - 1);
                if (uint64_t(g_safe) * kGridUnits >= left) g_safe = 0u;

                if (g_safe >= 1u) {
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
            if (host_pending) {
                if (try_launch_host(b == 0)) return -1;
            }
        }
        // Drain one iteration late. Host slot b-1 is consumed before digest b+1
        // can be submitted, including the single-bundle and short-tail cases.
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
