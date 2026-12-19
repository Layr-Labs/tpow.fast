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

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <utility>
#if defined(__linux__)
#include <sys/mman.h>
#endif

#include "tpow_solver.h"
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"

#ifndef TPOW_PRE_READY_IDLE_S
#define TPOW_PRE_READY_IDLE_S 0
#endif
#ifndef TPOW_FUSED_MODEL_PRG
#define TPOW_FUSED_MODEL_PRG 1
#endif
#ifndef TPOW_M2_NO_SELF_EMPTY
#define TPOW_M2_NO_SELF_EMPTY 1
#endif
#ifndef TPOW_ENABLE_HOST_AMX
#define TPOW_ENABLE_HOST_AMX 1
#endif
#ifndef TPOW_LATE_FINAL_GRID
#define TPOW_LATE_FINAL_GRID 0 // 0: strict early-finish host.finish() before final batch; 1: Grid-0 overlap (#291)
#endif

#if TPOW_ENABLE_HOST_AMX
#include "amx.h"
#endif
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
#define TPOW_HEAD_MOV_SPLIT 32 // count of next[128-split..127]=kOffset hidden behind batch-2 RS-WGMMA (rest behind cp.reduce)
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
#ifndef TPOW_CLUSTER_DESYNC2
#define TPOW_CLUSTER_DESYNC2 0       // 1: 2-phase antipodal cluster desync (64 SMs phase 0 vs 68 SMs delayed)
#endif
#ifndef TPOW_CLUSTER_DESYNC2_NS
#define TPOW_CLUSTER_DESYNC2_NS 15000 // ~half-tile delay (ns) for odd clusters + mid + side when DESYNC2=1
#endif
#ifndef TPOW_PANELS384
#define TPOW_PANELS384 0
#endif
#ifndef TPOW_PANELS384_SLOTS
#define TPOW_PANELS384_SLOTS 2
#endif
#define TPOW_USE_PANELS384 (TPOW_PANELS384 && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_HEAD_WGMMA && !TPOW_FORCE_PORTABLE_CLUSTER && TPOW_X_SWIZZLE == 64 && TPOW_W_SWIZZLE == 32)
#ifndef TPOW_HEAD_ZERO_SKIP
#define TPOW_HEAD_ZERO_SKIP 0
#endif
#ifndef TPOW_DIGEST_LDCS
#define TPOW_DIGEST_LDCS 0
#endif
#ifndef TPOW_BMMA_Q8_BASE
#define TPOW_BMMA_Q8_BASE 15744
#endif
#ifndef TPOW_AUTO_DUAL_MID
#define TPOW_AUTO_DUAL_MID 1
#endif
#ifndef TPOW_PER_GRID_DIGEST
#define TPOW_PER_GRID_DIGEST 0
#endif
#ifndef TPOW_SKIP_FIFO_WREADY
#define TPOW_SKIP_FIFO_WREADY 1
#endif
#ifndef TPOW_WG2_RELEASE
#define TPOW_WG2_RELEASE 0
#endif
#ifndef TPOW_WG1_K32_FLIP
#define TPOW_WG1_K32_FLIP 0
#endif
#ifndef TPOW_WG2_STAGGER
#define TPOW_WG2_STAGGER 0    // 0: #287 WG1 only; 1: 3-way disjoint K32; 2: !HEAD K128 half-flip on WG2
#endif
#ifndef TPOW_CUDA_H2D_INPUT
#define TPOW_CUDA_H2D_INPUT 1 // 1: 64B pinned H2D cudaMemcpyAsync for EmbedInput (#296)
#endif
#ifndef TPOW_DUAL_MID_SIDE_1X4
#define TPOW_DUAL_MID_SIDE_1X4 0
#endif
#ifndef TPOW_D4_QUAD_CHAIN
#ifdef TPOW_D4_CHAIN
#define TPOW_D4_QUAD_CHAIN TPOW_D4_CHAIN
#else
#define TPOW_D4_QUAD_CHAIN 1 // 1: Dihedral D4 stride-8 quad chaining (d4_quad_chain_u8, PR #291)
#endif
#endif
#ifndef TPOW_LAYER_BATCH_K
#define TPOW_LAYER_BATCH_K 4 // >1: layer-batch K grids per layer (embed..L4) so 16 MiB W1..W4 stay L2-resident
#endif
#ifndef TPOW_REVERSE_REPACK
#define TPOW_REVERSE_REPACK 1 // 1: repack W4..W1 in reverse order so W1 finishes hot in L2
#endif
#ifndef TPOW_HOIST_POLICY
#define TPOW_HOIST_POLICY 0 // 1: hoist createpolicy.fractional L2 hints before iter loop in hidden()
#endif
#ifndef TPOW_PART_EVICT_FIRST
#define TPOW_PART_EVICT_FIRST 1 // 1: L2::evict_first on cp.reduce.async.bulk S.part writes
#endif
#ifndef TPOW_SHUNT_2X8
#define TPOW_SHUNT_2X8 1 // 1: Brig complementary X/W checkerboard multicast + 50% fewer mbarrier arrives on 2x8
#endif
#ifndef TPOW_EPILOGUE_PACK2
#define TPOW_EPILOGUE_PACK2 1 // 1: j-pair packing in epilogue() (16 vs 32 live temp regs)
#endif
#ifndef TPOW_WG1_RELEASE_T15
#define TPOW_WG1_RELEASE_T15 1 // 1: !HEAD t==15 WG0+WG2 barrier.arrive 7 -> immediate epilogue(); WG1 syncs & signals barrier 5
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
static_assert(0 <= TPOW_QUAD_PERM && TPOW_QUAD_PERM <= 2);
static_assert(0 <= TPOW_QUAD_4096 && TPOW_QUAD_4096 <= 2);
static_assert(0 <= TPOW_SASS_DIET && TPOW_SASS_DIET <= 1);
static_assert(TPOW_PANELS384_SLOTS == 2 || TPOW_PANELS384_SLOTS == 3);

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
// Bundle grids so each batch processes kBundle grids (kLayerBatch>1 runs K grids per layer).
constexpr int kLayerBatch = TPOW_LAYER_BATCH_K;
constexpr int kBundle = (kLayerBatch > 1) ? kLayerBatch : (512 / kTilesPerBlock);
constexpr unsigned kGridUnits = kRows / 16;
constexpr int kBatchUnits = kBundle * int(kGridUnits);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kLayerBatch >= 1);
static_assert(kLayerBatch == 1 ? (kBundle >= 1 && kBundle * kTilesPerBlock == 512 && kBatchUnits == 50688)
                               : (kBundle == kLayerBatch && kBatchUnits == kLayerBatch * int(kGridUnits)));
static_assert(!TPOW_LATE_FINAL_GRID || kLayerBatch == 1);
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
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    int tid = threadIdx.x;
    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
#if TPOW_SASS_DIET
    int8_t* dst0 = Preload
        ? (y + act_offset_tile(unsigned(col) >> 7, row) + unsigned(r & ~63) * 128u + wire::xvec<64>(r & 63, lane))
        : nullptr;
#endif
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
#if TPOW_EPILOGUE_PACK2
        uint32_t z[2][4];
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            uint32_t v[2][4];
            #pragma unroll
            for (int jj = 0; jj < 2; ++jj) {
                const int j = q * 2 + jj;
                uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j] :
                    *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    int a = g * 32 + j * 4 + i * 2;
                    v[i][jj * 2] = c[a] * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                    if constexpr (Preload) {
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
                    }
                }
            }
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                z[i][q] = pack_top(v[i][0], v[i][1], v[i][2], v[i][3]);
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
#if TPOW_SASS_DIET
            int8_t* dst = Preload
                ? (dst0 + (g >= 2 ? kActStride : 0u) + ((g & 1) ? 4096u : 0u) + unsigned(i) * 512u)
                : (y + act_offset((col + g * 64) / 128, r & ~63) + wire::xvec<64>(r & 63, (g % 2) * 4 + lane) + i * 512);
#else
            int channel = col + g * 64;
            int8_t* dst = y + (Preload ? act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u : act_offset(channel/128,r&~63))
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
#endif
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z[i][0]), "r"(z[i][1]), "r"(z[i][2]), "r"(z[i][3]) : "memory");
        }
#else
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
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
#if TPOW_SASS_DIET
            int8_t* dst = Preload
                ? (dst0 + (g >= 2 ? kActStride : 0u) + ((g & 1) ? 4096u : 0u) + unsigned(i) * 512u)
                : (y + act_offset((col + g * 64) / 128, r & ~63) + wire::xvec<64>(r & 63, (g % 2) * 4 + lane) + i * 512);
#else
            int channel = col + g * 64;
            int8_t* dst = y + (Preload ? act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u : act_offset(channel/128,r&~63))
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
#endif
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
#endif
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

__device__ __forceinline__ bool shunt_send_row(unsigned rank, unsigned slot) {
    return ((rank ^ (rank >> 1) ^ slot) & 1u) != 0u;
}

template<int M, int N, bool Wg1Sync = false>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot, bool signal_next = false) {
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    // A group can finish slot 1 while another still reads slot 0.
    // Count their first warps independently per slot, then signal peers once.
    const unsigned gate = 6 + slot;
#if TPOW_WG2_RELEASE
    static_assert(!TPOW_SHUNT_2X8 || !(M == 2 && N == 8));
    if (threadIdx.x < 256) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
#else
    if constexpr (Wg1Sync) {
        static_assert(128 % (M * N) == 0);
        if (threadIdx.x < 128 || threadIdx.x >= 256) {
            asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
            return;
        }
    } else {
        if (threadIdx.x >= 128) {
            asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
            return;
        }
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    constexpr bool shunt = TPOW_SHUNT_2X8 && (M == 2 && N == 8);
    const bool want = shunt
        ? (shunt_send_row(unsigned(lane), slot) ? (lane % M == rank % M) : (lane / M == rank / M))
        : (lane % M == rank % M || lane / M == rank / M);
#if TPOW_M2_NO_SELF_EMPTY
    if (lane < M * N && (M == 1 ? want : (shunt ? (want && lane != rank) : ((lane % M == rank % M) != (lane / M == rank / M))))) {
#else
    if (lane < M * N && want) {
#endif
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
    if constexpr (Wg1Sync) {
        if (signal_next) asm volatile("barrier.arrive 5, 64;" ::: "memory");
    }
#endif
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;   // Shared W5 slice arrival
constexpr int kSmem = kHeadBarOffset + 32;

#if TPOW_USE_PANELS384
template<size_t... I>
__device__ __forceinline__ void mma_half(uint64_t a, uint64_t b, uint32_t* c, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    static_assert(sizeof...(I) == 64);
#if TPOW_USE_SAT
    MMA_64x128x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., ScaleOut::One);
#else
    MMA_64x128x32_S32S8S8_SS_TN::fma(a, b, c[I]..., ScaleOut::One);
#endif
#else
    (void)a; (void)b; (void)c;
#endif
}
#include "panels384.cuh"
#endif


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
#if TPOW_HEAD_ZERO_SKIP
    wait_stage(hbar, parity);
#ifdef __CUDA_ARCH__
    #pragma unroll
    for (auto& x : h) asm volatile("" : "=r"(x));
#else
    #pragma unroll
    for (auto& x : h) x = 0;
#endif
#else
    #pragma unroll
    for (auto& x : h) x = 0;
    wait_stage(hbar, parity);
#endif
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
        uint64_t part_pol;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_pol));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(part_pol) : "memory");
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
    const unsigned steps=Full ? kTilesPerBlock : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 4 || N == 8)));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
#if TPOW_WG2_RELEASE
    constexpr int consumers = M + N - 1;
#elif TPOW_M2_NO_SELF_EMPTY
    constexpr int consumers = M + N - (M == 1 ? 1 : 2);
#else
    constexpr int consumers = M + N - 1;
#endif
    constexpr bool shunt = TPOW_SHUNT_2X8 && (M == 2 && N == 8);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const int s_consumers = shunt
                ? ((shunt_send_row(blockIdx.x & 15u, unsigned(s)) ? N : M) - (TPOW_M2_NO_SELF_EMPTY ? 1 : 0))
                : consumers;
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(s_consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
#if TPOW_CLUSTER_DESYNC2
    {
        const bool delay = (M == 2 && gridDim.x == kMainBlocks) ? (((blockIdx.x >> 4) & 1u) != 0u) : true;
        if (delay) __nanosleep(TPOW_CLUSTER_DESYNC2_NS);
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
#endif

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, (TPOW_WG2_RELEASE ? (tid & 31u) : tid) % (M * N)) : empty;
#if TPOW_HOIST_POLICY
    uint64_t hoisted_policy_x = 0, hoisted_policy_w = 0;
    if (tid < 32 && elected) {
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(hoisted_policy_x));
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(hoisted_policy_w));
    }
#endif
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
        const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
        const bool send_x = !shunt || shunt_send_row(blockIdx.x & 15u, s);
        const bool send_w = !shunt || !shunt_send_row(blockIdx.x & 15u, s);
        if (tx.x && send_x) {
            uint64_t activation;
            if constexpr (TPOW_X_HINT) {
                if (tile.x_evict_first)
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                else
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
            } else {
#if TPOW_HOIST_POLICY
                activation = hoisted_policy_x;
#else
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
#endif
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
                // A 1x2 pair shares one row: rank c sends *all* of X panel c
                // to mask 3. Larger clusters distribute eight 48-row slices.
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                constexpr unsigned perPanel = N == 2 ? 1 : 4;
                constexpr unsigned bytes = kXBytes / perPanel;
                #pragma unroll
                for (unsigned slice = (shunt ? (c >> 1) : c); slice < 2 * perPanel; slice += (shunt ? (N >> 1) : N)) {
                    unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + half * kPanelBytes + offset),
                                    "l"(input + half * kActStride + offset), "r"(bar),
                                    "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                }
            }
        }
        if (tx.w && send_w) {
#if TPOW_HOIST_POLICY
            const uint64_t policy = hoisted_policy_w;
#else
            uint64_t policy;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
#endif
            #pragma unroll
            for (unsigned p = (shunt ? 0u : r); p < 2; p += (shunt ? 1u : M)) {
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
        if (tid < 32 && elected && it < steps) {
            const unsigned bid = blockIdx.x
                + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u)
                + ((TPOW_SIDE_TOPO == 2 && M == 1 && gridDim.x < kSideBlocks) ? (kSideBlocks - 4u) : 0u);
            const auto tile = tile_at<M, N>(bid, it, steps);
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
#if TPOW_WG1_K32_FLIP && (TPOW_WG2_STAGGER == 1)
    const uint32_t k32_mask = (wg == 1) ? 1u : ((wg == 2) ? 3u : 0u);
    uint32_t ax_j[4], bw_j[4];
    #pragma unroll
    for (unsigned j = 0; j < 4u; ++j) {
        const unsigned kj = Full ? (j ^ k32_mask) : j;
        ax_j[j] = __shfl_sync(0xffffffff, ax + (kj >> 1) * 256u + (kj & 1u) * 2u, 0);
        bw_j[j] = __shfl_sync(0xffffffff, bw + wire::mma_step<TPOW_W_SWIZZLE>(kj), 0);
    }
#elif TPOW_WG1_K32_FLIP
    const uint32_t first = unsigned(wg) & 1u;
    const uint32_t ax0 = Full ? __shfl_sync(0xffffffff, ax + first * 2u, 0) : ax;
    const uint32_t ax1 = Full ? __shfl_sync(0xffffffff, ax + (1u - first) * 2u, 0) : (ax + 2u);
    const uint32_t bw0 = Full ? __shfl_sync(0xffffffff, bw + first * wire::mma_step<TPOW_W_SWIZZLE>(1), 0) : bw;
    const uint32_t bw1 = Full ? __shfl_sync(0xffffffff, bw + (1u - first) * wire::mma_step<TPOW_W_SWIZZLE>(1), 0) : (bw + wire::mma_step<TPOW_W_SWIZZLE>(1));
#if TPOW_WG2_STAGGER == 2
    const unsigned wg2_half_flip = (!HEAD && Full) ? __shfl_sync(0xffffffff, unsigned(wg == 2), 0) : 0u;
#endif
#endif
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const unsigned bid = blockIdx.x
            + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u)
            + ((TPOW_SIDE_TOPO == 2 && M == 1 && gridDim.x < kSideBlocks) ? (kSideBlocks - 4u) : 0u);
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (HEAD && !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA)) ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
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
                else if (iter + 1 < steps) issue_tile(tile_at<M, N>(bid, iter + 1, steps), iter + 1, 0);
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
#if TPOW_WG1_K32_FLIP && (TPOW_WG2_STAGGER == 2)
                unsigned slab = (s * kStageBytes + (i ^ int(reversed) ^ int(wg2_half_flip)) * kPanelBytes) / 16;
#else
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
#endif
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
#if TPOW_WG1_K32_FLIP && (TPOW_WG2_STAGGER == 1)
                    mma((2ull<<62 | 32ull<<32) | (ax_j[j] + slab), high | (bw_j[j] + slab), c, true,
                        std::make_index_sequence<128>{});
#elif TPOW_WG1_K32_FLIP
                    const uint32_t a_base = (j & 1) ? ax1 : ax0;
                    const uint32_t b_base = (j & 1) ? bw1 : bw0;
                    mma((2ull<<62 | 32ull<<32) | (a_base + slab + (j/2)*256), high | (b_base + slab + wire::mma_step<TPOW_W_SWIZZLE>(j & 2)), c, true,
                        std::make_index_sequence<128>{});
#else
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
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
            if ((!HEAD || (TPOW_HEAD_OPT && TPOW_HEAD_WGMMA)) && t == 15) {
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
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
#if TPOW_WG1_RELEASE_T15 && !TPOW_WG2_RELEASE
            if constexpr (!HEAD) {
                if (t != 15) release_stage<M, N>(release, s);
                else release_stage<M, N, true>(release, 1u, iter + 1 < steps);
            } else {
                if (TPOW_HEAD_RED || t != 15) release_stage<M, N>(release, s);
            }
#else
            if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage<M, N>(release, s);
#endif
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
                                 base + kHeadBarOffset, iter & 1, wg, first_bias, next);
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
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next);
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
#if TPOW_WG1_RELEASE_T15 && !TPOW_WG2_RELEASE
            if (iter + 1 < steps && tid < 32) {
                asm volatile("barrier.sync 5, 64;" ::: "memory");
            }
#endif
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
        int q = (v - TPOW_BMMA_Q8_BASE) >> 2;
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
        int q = (v - TPOW_BMMA_Q8_BASE) >> 2;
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
                        const uint32_t d = ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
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
#if TPOW_D4_QUAD_CHAIN
// Dihedral D4 Stride-8 Quad Chaining with 256-row tile cycle closure:
// Preserves 100% of intra-quad 4-cycles from quad_fast_u8 while chaining quads along Hopper
// wgmma.m64n256k32's physical stride-8 (r -> r+8) B-operand transitions across all 8 dihedral
// orientations (4 rotations x 2 reversals) of each 4-cycle.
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

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);

    for (int i = tid; i < GSIZE; i += kThreads) {
        sq[i >> 2][i & 3] = uint16_t(perm[g0 + i] - base_row);
    }
    __syncthreads();

    uint8_t used = 0u; // 2 bits for quads (tid*2 + 0) and (tid*2 + 1)
    uint16_t prev[2][4]{}, first[2][4]{};

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    constexpr uint8_t kD4[8][4] = {
        {0,1,2,3}, {1,2,3,0}, {2,3,0,1}, {3,0,1,2},
        {0,3,2,1}, {1,0,3,2}, {2,1,0,3}, {3,2,1,0}
    };

    for (int slot = 0; slot < kQuads; ++slot) {
        const int par = slot & 1;
        const int tpos = slot & 63;
        int wq, wori = 0;
        if (tpos < 2) {
            const uint32_t cand = (used != 3u)
                ? uint32_t(tid * 2 + ((used & 1u) ? 1 : 0))
                : 0xffffffffu;
            wq = int(block_min(cand, par) & kQMask);
        } else {
            const bool close = (tpos >= 62);
            const uint8_t* r0 = dgrp + size_t(prev[par][0]) * size_t(GSIZE);
            const uint8_t* r1 = dgrp + size_t(prev[par][1]) * size_t(GSIZE);
            const uint8_t* r2 = dgrp + size_t(prev[par][2]) * size_t(GSIZE);
            const uint8_t* r3 = dgrp + size_t(prev[par][3]) * size_t(GSIZE);
            const uint8_t* f0 = close ? (dgrp + size_t(first[par][0]) * size_t(GSIZE)) : nullptr;
            const uint8_t* f1 = close ? (dgrp + size_t(first[par][1]) * size_t(GSIZE)) : nullptr;
            const uint8_t* f2 = close ? (dgrp + size_t(first[par][2]) * size_t(GSIZE)) : nullptr;
            const uint8_t* f3 = close ? (dgrp + size_t(first[par][3]) * size_t(GSIZE)) : nullptr;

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
                    const uint32_t c0 = d00 + d11 + d22 + d33;
                    const uint32_t c1 = d01 + d12 + d23 + d30;
                    const uint32_t c2 = d02 + d13 + d20 + d31;
                    const uint32_t c3 = d03 + d10 + d21 + d32;
                    const uint32_t c4 = d00 + d13 + d22 + d31;
                    const uint32_t c5 = d01 + d10 + d23 + d32;
                    const uint32_t c6 = d02 + d11 + d20 + d33;
                    const uint32_t c7 = d03 + d12 + d21 + d30;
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
        const uint16_t q0 = sq[wq][kD4[wori][0]], q1 = sq[wq][kD4[wori][1]];
        const uint16_t q2 = sq[wq][kD4[wori][2]], q3 = sq[wq][kD4[wori][3]];
        if ((wq >> 1) == tid) {
            used |= uint8_t(1u << (wq & 1));
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
        prev[par][0] = q0; prev[par][1] = q1; prev[par][2] = q2; prev[par][3] = q3;
        if (tpos < 2) {
            first[par][0] = q0; first[par][1] = q1; first[par][2] = q2; first[par][3] = q3;
        }
    }
}
#endif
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

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = TPOW_REVERSE_REPACK ? (3 - int(blockIdx.y)) : int(blockIdx.y); // 0..3 -> W1..W4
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
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    const uint32_t cnt = units - u0 < kDigestUnits ? units - u0 : kDigestUnits;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0) * 128u;
#if TPOW_DIGEST_LDCS && (TPOW_AUX_OVERLAP != 0)
    static_assert(kDigestThreads % 128 == 0);
    const uint32_t f0 = uint32_t(tid) & 127u, ln0 = f0 & 31u;
    const uint32_t colx = (f0 >> 5) * 8u + (ln0 & 3u) * 2u, g0 = ln0 >> 2;
    const uint2 b0 = reinterpret_cast<const uint2*>(sb)[colx >> 1];
    const uint32_t idx0 = (g0 * 32u + colx) >> 1, idx1 = idx0 + 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
#if defined(__CUDA_ARCH__)
        uint4 v = __ldcs(src + i);
#else
        uint4 v = src[i];
#endif
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]);
        y[idx0] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + b0.x, v.y * tpow::Q_MUL + b0.y, 0x0073));
        y[idx1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + b0.x, v.w * tpow::Q_MUL + b0.y, 0x0073));
    }
#else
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
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

#if TPOW_FUSED_MODEL_PRG
// Single-launch 12-stream model PRG (W1..W4, W0, W5, b0, b1..b4, b5).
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

    const uint32_t c2 = blockIdx.x, t2 = threadIdx.x;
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
#endif

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
#if TPOW_ENABLE_HOST_AMX
    bool use_host = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaStream_t copy = nullptr;
    cudaEvent_t amx_packed = nullptr, host_ready = nullptr, late_join = nullptr;
#endif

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
#if TPOW_PER_GRID_DIGEST
    cudaEvent_t grid_ready[2][kBundle] = {};
#endif
#endif
    bool use_cluster16 = false;
    bool dual_mid = false;
    bool use_panels384 = false;
#if TPOW_EMBED_V4
#if TPOW_LAYER_BATCH_K > 1
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers][kLayerBatch]{};
#else
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
#endif
#if TPOW_CUDA_H2D_INPUT
    tpow_embed_v4::EmbedInput* h_embed_in = nullptr;
    unsigned embed_slot = 0;
#endif
#endif
    bool has_grid_graphs = false;
#if TPOW_LAYER_BATCH_K > 1
    cudaGraphExec_t bundle_graph[kBuffers] = {};
#else
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
#endif
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;      // 16 x 1024 x 1024 clipped distances
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
#if TPOW_LAYER_BATCH_K > 1
    int8_t* act[2][kLayerBatch] = {};
#else
    int8_t* act[2] = {nullptr, nullptr};
#endif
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
        if (record_events) CK(cudaEventRecord(S.w_ready[0], st));
#if TPOW_ENABLE_HOST_AMX
        if (S.amx_packed) CK(cudaEventRecord(S.amx_packed, st));
#endif
    }
#else
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4,              S.layers[0].b, st)) return -1;
    if (record_events) CK(cudaEventRecord(S.w_ready[0], st));
    for (unsigned idx = 0; idx < 4; ++idx) {
        const LayerDev& L = S.layers[idx + 1];
        if (prg_fill(sw, tpow::stream_w(idx + 1), 0, uint64_t(L.out) * L.in, S.raw_w + size_t(idx) * 4096u * 4096u, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4,    S.raw_b + size_t(idx) * 4096u,         st)) return -1;
    }
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;
#if TPOW_ENABLE_HOST_AMX
    if (S.amx_packed) CK(cudaEventRecord(S.amx_packed, st));
#endif
#endif

#if TPOW_QUAD_4096 == 1
    bmma_dist_64x64_u8<2048><<<dim3(528, 8), 128, 0, st>>>(S.raw_w, S.dist);
    quad_fast_u8<2048><<<8, 256, 0, st>>>(S.dist, S.perm);
#if TPOW_D4_QUAD_CHAIN
    d4_quad_chain_u8<2048><<<8, 256, 0, st>>>(S.dist, S.perm);
#endif
#elif TPOW_QUAD_4096 == 2
    bmma_dist_64x64_u8<4096><<<dim3(2080, 4), 128, 0, st>>>(S.raw_w, S.dist);
    quad_fast_u8<4096><<<4, 512, 0, st>>>(S.dist, S.perm);
#if TPOW_D4_QUAD_CHAIN
    d4_quad_chain_u8<4096><<<4, 512, 0, st>>>(S.dist, S.perm);
#endif
#elif TPOW_QUAD_PERM == 2
    bmma_dist_64x64_u8<1024><<<dim3(136, 16), 128, 0, st>>>(S.raw_w, S.dist);
    quad_fast_u8<1024><<<16, 128, 0, st>>>(S.dist, S.perm);
#if TPOW_D4_QUAD_CHAIN
    d4_quad_chain_u8<1024><<<16, 128, 0, st>>>(S.dist, S.perm);
#endif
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
#if TPOW_USE_PANELS384
    if (S.use_panels384) {
        panels384::pack<<<dim3(4096, 4), 256, 0, st>>>(
            S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w, S.raw_w);
        CK(cudaGetLastError());
    }
#endif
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

template<bool Full>
int launch_hidden_layer(int j, const int8_t* x_in, int8_t* y_out, uint32_t* part, unsigned steps) {
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
#endif
    const bool head = j == 3;
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
#if TPOW_USE_PANELS384
    cfg.dynamicSmemBytes = (Full && S.use_panels384) ? panels384::bytes : kSmem;
#else
    cfg.dynamicSmemBytes = kSmem;
#endif
    cfg.stream = S.stream;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    auto mainK = S.use_cluster16 ? (head ? hidden<Full, 2, 8, true> : hidden<Full, 2, 8, false>)
                                 : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
    const int8_t* main_w = S.layers[j + 1].w;
#if TPOW_USE_PANELS384
    if constexpr (Full) {
        if (S.use_panels384) {
            mainK = head ? panels384::hidden<TPOW_PANELS384_SLOTS, true>
                         : panels384::hidden<TPOW_PANELS384_SLOTS, false>;
            main_w = S.raw_w + size_t(j) * panels384::plane;
        }
    }
#endif
    CK(cudaLaunchKernelEx(&cfg, mainK, x_in, main_w, S.layers[j + 1].b, y_out,
                          (const uint2*)S.w5p, part, steps));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    cudaLaunchAttribute mattr{};
    mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
    mattr.val.launchCompletionEvent.event = S.mid_launched;
    cudaLaunchConfig_t mcfg{};
    mcfg.gridDim = S.dual_mid ? 16u : unsigned(kMidBlocks);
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
    const unsigned side_blocks = (TPOW_SIDE_TOPO == 2 && S.dual_mid) ? 4u : unsigned(kSideBlocks);
    auto sideK = (TPOW_DUAL_MID_SIDE_1X4 && TPOW_SIDE_TOPO == 2 && S.dual_mid)
        ? (head ? hidden<Full, 1, 4, true> : hidden<Full, 1, 4, false>)
        : (head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>);
    sideK<<<side_blocks, 384, kSmem, S.side>>>(
        x_in, S.layers[j + 1].w, S.layers[j + 1].b, y_out, S.w5p, part, steps);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

#if TPOW_LAYER_BATCH_K > 1
int run_grids_layer_batched(int buf, unsigned valid, bool wait_weights) {
    const int n_grids = int((valid + kGridUnits - 1u) / kGridUnits);
    unsigned g_steps[kLayerBatch];
    for (int g = 0; g < n_grids; ++g) {
        const unsigned left = valid - unsigned(g) * kGridUnits;
        unsigned s = (left < kGridUnits && TPOW_EMBED_V4) ? 8u * ((left + 791u) / 792u) : kTilesPerBlock;
        if (s > kTilesPerBlock) s = kTilesPerBlock;
        g_steps[g] = s;
    }
    if (wait_weights) CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    for (int g = 0; g < n_grids; ++g) {
        const unsigned off = unsigned(g) * kGridUnits;
#if TPOW_EMBED_V4
        if (S.embed_op[buf][g].run(S.stream, g * kRows, g_steps[g] * 1584) != 0) return -1;
#else
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
            S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0][g]);
        CK(cudaGetLastError());
#endif
    }
    for (int j = 0; j < 4; ++j) {
        if (wait_weights) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }
        for (int g = 0; g < n_grids; ++g) {
            const unsigned off = unsigned(g) * kGridUnits;
            const int8_t* x_in = S.act[j & 1][g];
            int8_t* y_out = S.act[1 - (j & 1)][g];
            uint32_t* part = S.part[buf] + size_t(off) * 512u;
            const unsigned s = g_steps[g];
            int rc = (s == kTilesPerBlock)
                ? launch_hidden_layer<true>(j, x_in, y_out, part, kTilesPerBlock)
                : launch_hidden_layer<false>(j, x_in, y_out, part, s);
            if (rc != 0) return -1;
#if TPOW_AUX_OVERLAP && TPOW_PER_GRID_DIGEST
            if (j == 3) CK(cudaEventRecord(S.grid_ready[buf][g], S.stream));
#endif
        }
    }
    return 0;
}
#else
// One grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full>
int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    const unsigned off = unsigned(g) * kGridUnits;
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_EMBED_V4
    if (S.embed_op[buf].run(S.stream, g * kRows, steps * 1584) != 0) return -1;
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
        if (launch_hidden_layer<Full>(j, S.act[j & 1], S.act[1 - (j & 1)],
                                      S.part[buf] + size_t(off) * 512u, steps) != 0) return -1;
    }
    return 0;
}

int run_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
    return steps==kTilesPerBlock ? specialized_grid<true>(buf,g,wait_weights,kTilesPerBlock)
                                  : specialized_grid<false>(buf,g,wait_weights,steps);
}
#endif

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
#if TPOW_LAYER_BATCH_K > 1
    for (auto& ge : S.bundle_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
#else
    for (auto& bundle : S.grid_graph) {
        for (auto& ge : bundle) {
            if (ge) cudaGraphExecDestroy(ge);
            ge = nullptr;
        }
    }
#endif
    S.has_grid_graphs = false;
}

#if TPOW_LAYER_BATCH_K > 1
bool capture_bundle(int buf) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grids_layer_batched(buf, unsigned(kBatchUnits), false) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.bundle_graph[buf];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}
#else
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
#endif

void try_capture_grid_graphs() {
    // Both the X0 tensor map and the reduction destination are captured by
    // value. Never launch a graph against the opposite buffer's pointers.
    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_LAYER_BATCH_K > 1
        if (!capture_bundle(buf)) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
#else
        for (int g = 0; g < kBundle; ++g) {
            if (!capture_grid(buf, g)) {
                (void)cudaStreamSynchronize(S.stream);
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
        }
#endif
    }
    S.has_grid_graphs = true;
}
#endif

#if TPOW_ENABLE_HOST_AMX
// Pack AMX host model directly from GPU raw_w/raw_b + L0/L5.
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
    __shared__ uint32_t smem[32][17]; // +1 padding -> 0 bank conflicts on 32x16 transpose
    const unsigned cta = blockIdx.x;  // 0..127: L0, 128..639: L1..L4, 640: L5
    const unsigned tid = threadIdx.x; // 0..255
    unsigned l, p, in_w;
    const int8_t* src_w;
    const uint32_t* src_b;
    uint32_t b_add;
    if (cta < 128u) {
        l = 0u; p = cta; in_w = 64u;
        src_w = args.w0; src_b = args.b0;
        b_add = 0u;
    } else if (cta < 640u) {
        const unsigned h = cta - 128u;
        l = 1u + (h >> 7); p = h & 127u; in_w = 4096u;
        src_w = args.raw_w + size_t(l - 1u) * (4096u * 4096u);
        src_b = args.raw_b + size_t(l - 1u) * 4096u;
        b_add = kOffset * tpow::Q_MUL;
    } else {
        l = 5u; p = 0u; in_w = 4096u;
        src_w = args.w5; src_b = args.b5;
        b_add = 0u;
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

    #pragma unroll 1
    for (unsigned kb = 0; kb < k_blocks; ++kb) {
        const uint2 v = reinterpret_cast<const uint2*>(row_ptr + size_t(kb) * 64u)[q2];
        smem[row_in_p][q2 * 2u + 0u] = v.x;
        smem[row_in_p][q2 * 2u + 1u] = v.y;
        __syncthreads();

        uint32_t* dst_kb = dst_panel + size_t(kb) * 512u;
        dst_kb[tid]        = smem[out_ch][out_q];
        dst_kb[256u + tid] = smem[16u + out_ch][out_q];
        __syncthreads();
    }

    if (q2 == 0u) {
        const unsigned row = p * 32u + row_in_p;
        const unsigned boff = l * unsigned(amx::width) + row;
        args.dst->b[boff] = src_b[row] + b_add;
    }
}

int prepare_host() {
    PackAmxRawArgs args{
        S.layers[0].w, S.raw_w, S.layers[5].w,
        S.layers[0].b, S.raw_b, S.layers[5].b,
        S.device_model
    };
    CK(cudaStreamWaitEvent(S.copy, S.amx_packed, 0));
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
#endif

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
    // Only generate counters for valid units, even at the 2^59 boundary.
    // Full-grid padding reads initialized X0 and reduces into private, ignored partials.
#if TPOW_EMBED_V4
#if TPOW_CUDA_H2D_INPUT
    auto& in = S.h_embed_in[S.embed_slot++ & 3u];
    in = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], &in, sizeof(tpow_embed_v4::EmbedInput), cudaMemcpyHostToDevice, st));
#else
    tpow_embed_v4::init_input<<<1, 1, 0, st>>>(
        reinterpret_cast<tpow_embed_v4::EmbedInput*>(S.x0[buf]),
        tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u);
    CK(cudaGetLastError());
#endif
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

#if TPOW_LAYER_BATCH_K > 1
int run_grids(int buf, unsigned valid, bool wait_weights) {
    static_assert(kRows == kTilesPerBlock * 1584u && kTilesPerBlock % 8 == 0);
#if TPOW_GRID_GRAPHS
    if (S.has_grid_graphs && valid == unsigned(kBatchUnits) && !wait_weights) {
        CK(cudaGraphLaunch(S.bundle_graph[buf], S.stream));
        return 0;
    }
#endif
    return run_grids_layer_batched(buf, valid, wait_weights);
}
#else
int run_one_grid(int buf, unsigned valid, bool wait_weights, int g) {
    const unsigned left = valid - unsigned(g) * kGridUnits;
    if (left < kGridUnits && TPOW_EMBED_V4) {
        const unsigned steps = 8u * ((left + 791u) / 792u);
        if (steps < kTilesPerBlock) {
            return run_grid(buf, g, wait_weights, steps);
        }
    }
#if TPOW_GRID_GRAPHS
    // The first grid alone consumes per-layer model readiness events.
    if (S.has_grid_graphs && !(wait_weights && g == 0)) {
        CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
        return 0;
    }
#endif
    return run_grid(buf, g, wait_weights);
}

int run_grids_from(int buf, unsigned valid, bool wait_weights, int g_start = 0) {
    static_assert(kRows == kTilesPerBlock * 1584u && kTilesPerBlock % 8 == 0);
    for (int g = g_start; unsigned(g) * kGridUnits < valid; ++g) {
        if (run_one_grid(buf, valid, wait_weights, g)) return -1;
    }
    return 0;
}

int run_grids(int buf, unsigned valid, bool wait_weights) {
    return run_grids_from(buf, valid, wait_weights, 0);
}
#endif

int digest_slice(const DigestMidstate& dmid, uint64_t first, unsigned valid,
                 const uint32_t* part, uint8_t* out, cudaStream_t st, cudaEvent_t done_ev) {
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
        dmid, first, valid, part, S.layers[5].b, out);
    CK(cudaGetLastError());
    if (done_ev) CK(cudaEventRecord(done_ev, st));
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, cudaStream_t st) {
    return digest_slice(dmid, first, valid, S.part[slot % kBuffers], S.hdig[slot], st, S.done[slot]);
}

}  // namespace

static constexpr int kPreReadyIdleSeconds = TPOW_PRE_READY_IDLE_S;

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    if constexpr (kPreReadyIdleSeconds > 0)
        std::this_thread::sleep_for(std::chrono::seconds(kPreReadyIdleSeconds));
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
#if TPOW_QUAD_4096 == 1
    CK(cudaMalloc(&S.dist, size_t(8) * 2048 * 2048 * sizeof(uint8_t)));
#elif TPOW_QUAD_4096 == 2
    CK(cudaMalloc(&S.dist, size_t(4) * 4096 * 4096 * sizeof(uint8_t)));
#else
    CK(cudaMalloc(&S.dist, size_t(16) * 1024 * 1024 * sizeof(uint8_t)));
#endif
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT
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
#if TPOW_PER_GRID_DIGEST
        for (int g = 0; g < kBundle; ++g) {
            CK(cudaEventCreateWithFlags(&S.grid_ready[buf][g], cudaEventDisableTiming));
        }
#endif
#endif
    }
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
#if TPOW_LAYER_BATCH_K > 1
    for (int g = 0; g < kLayerBatch; ++g) {
        CK(cudaMalloc(&S.act[0][g], size_t(kRows) * p.d));
        CK(cudaMalloc(&S.act[1][g], size_t(kRows) * p.d));
    }
#else
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
#endif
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
#if TPOW_DUAL_MID_SIDE_1X4 && (TPOW_SIDE_TOPO == 2)
    CK(cudaFuncSetAttribute(hidden<false, 1, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 1, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 1, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 1, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
    S.dual_mid = false;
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
        probe_cfg.gridDim = 128;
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
#if TPOW_AUTO_DUAL_MID && (TPOW_SIDE_TOPO == 2)
            if (num_clusters >= 8) {
                cudaLaunchConfig_t mprobe{};
                mprobe.gridDim = 16;
                mprobe.blockDim = 384;
                mprobe.dynamicSmemBytes = kSmem;
                cudaLaunchAttribute mattr{};
                mattr.id = cudaLaunchAttributeClusterDimension;
                mattr.val.clusterDim = {8, 1, 1};
                mprobe.attrs = &mattr;
                mprobe.numAttrs = 1;
                int n_mid = 0;
                if (cudaOccupancyMaxActiveClusters(&n_mid, hidden<true, 2, 4>, &mprobe) == cudaSuccess && n_mid >= 2) {
                    S.dual_mid = true;
                }
            }
#endif
        }
    }
    (void)cudaGetLastError();
#endif
#if TPOW_USE_PANELS384
    S.use_panels384 = false;
    if (S.use_cluster16) {
        auto check_p384 = [&](auto k) -> bool {
            cudaFuncAttributes info{};
            if (cudaFuncSetAttribute(k, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
                cudaFuncSetAttribute(k, cudaFuncAttributeMaxDynamicSharedMemorySize, panels384::bytes) != cudaSuccess ||
                cudaFuncGetAttributes(&info, k) != cudaSuccess || info.localSizeBytes != 0)
                return false;
            cudaLaunchAttribute attr{};
            attr.id = cudaLaunchAttributeClusterDimension;
            attr.val.clusterDim = {16, 1, 1};
            cudaLaunchConfig_t cfg{};
            cfg.gridDim = kMainBlocks;
            cfg.blockDim = 384;
            cfg.dynamicSmemBytes = panels384::bytes;
            cfg.attrs = &attr;
            cfg.numAttrs = 1;
            int count = 0;
            return cudaOccupancyMaxActiveClusters(&count, k, &cfg) == cudaSuccess &&
                   count >= int(kMainBlocks / 16);
        };
        if (check_p384(panels384::hidden<TPOW_PANELS384_SLOTS, false>) &&
            check_p384(panels384::hidden<TPOW_PANELS384_SLOTS, true>)) {
            S.use_panels384 = true;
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
#if TPOW_LAYER_BATCH_K > 1
            for (int g = 0; g < kLayerBatch; ++g) {
                if (S.embed_op[buf][g].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                           S.layers[0].b, S.act[0][g], sm_count) != 0) return -1;
            }
#else
            if (S.embed_op[buf].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                    S.layers[0].b, S.act[0], sm_count) != 0) return -1;
#endif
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
        S.dual_mid = false;
        S.use_panels384 = false;
        if (prepare_batch(sw, 0, kWarmUnits, 0, S.stream) || run_grids(0, kWarmUnits, false)) return -1;
    }
    if (digest_batch(dmid, 0, kWarmUnits, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
#if TPOW_FAST_WARMUP
    CK(cudaStreamSynchronize(S.stream));
#else
#if TPOW_LAYER_BATCH_K > 1
    if (S.has_grid_graphs && (cudaGraphLaunch(S.bundle_graph[0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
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
#endif
#if TPOW_ENABLE_HOST_AMX
    if (amx::supported()) {
        if (amx::uses_cpu_pack()) {
            // Pure-CPU SHA-NI + AVX-512 pack into 2 MiB hugepages (zero GPU/PCIe overhead).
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
            // Intel AMX fallback: validate GPU repack against GPU probe digests.
            if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaStreamCreateWithPriority(&S.copy, cudaStreamNonBlocking, least_prio) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.amx_packed, cudaEventDisableTiming) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.late_join, cudaEventDisableTiming | cudaEventBlockingSync) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
                    == cudaSuccess) {
                CK(cudaEventRecord(S.amx_packed, S.stream));
                if (prepare_host()) return -1;
                CK(cudaEventSynchronize(S.host_ready));
                S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host) {
                (void)cudaGetLastError();
                if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
                if (S.late_join) (void)cudaEventDestroy(S.late_join);
                if (S.amx_packed) (void)cudaEventDestroy(S.amx_packed);
                if (S.copy) (void)cudaStreamDestroy(S.copy);
                if (S.host_model) (void)cudaFreeHost(S.host_model);
                if (S.device_model) (void)cudaFree(S.device_model);
                S.host_ready = S.late_join = S.amx_packed = nullptr;
                S.copy = nullptr;
                S.host_model = S.device_model = nullptr;
            }
        }
    }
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

#if TPOW_ENABLE_HOST_AMX
    HostTail host;
    const bool assist = S.use_host && n_units >= 4 * kBatchUnits;
    const bool cpu_pack = assist && amx::uses_cpu_pack();
    if (assist) {
        amx::begin(seed, first_unit + n_units, n_units);
        if (cpu_pack) {
            amx::launch_cpu(S.host_model, seed);
            host.running = true;
        }
    }
    unsigned suffix = 0;
#endif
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
    if (make_model(sw, S.stream, !TPOW_SKIP_FIFO_WREADY)) return -1;
#if TPOW_ENABLE_HOST_AMX
    bool host_pending = false;
    if (assist && !cpu_pack) {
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
#endif

    for (uint64_t b = 0; b <= n_batches; ++b) {
#if TPOW_ENABLE_HOST_AMX
        // Strict early-finish: join CPU BEFORE final GPU batch launches so GPU never stalls on CPU.
        if (host.running && b < n_batches) {
            const uint64_t left = n_units - b * kBatchUnits;
            if (left <= kBatchUnits + amx::max_units && left <= kBatchUnits + amx::completed()) {
#if TPOW_LATE_FINAL_GRID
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
#endif // TPOW_LATE_FINAL_GRID
                const unsigned done = host.finish();
                suffix = done > left ? unsigned(left) : done;
                gpu_units = n_units - suffix;
                n_batches = b + (gpu_units > b * kBatchUnits);
            }
        }
#endif
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1), buf = slot % kBuffers;
            const unsigned valid = count(b);
#if TPOW_AUX_OVERLAP
            CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#if TPOW_PER_GRID_DIGEST
            {
                const bool ww = (b == 0 && !TPOW_SKIP_FIFO_WREADY);
                const int n_grids = int((valid + kGridUnits - 1u) / kGridUnits);
#if TPOW_LAYER_BATCH_K > 1
                if (run_grids(buf, valid, ww)) return -1;
#else
                for (int g = 0; g < n_grids; ++g) {
                    if (run_one_grid(buf, valid, ww, g)) return -1;
                    CK(cudaEventRecord(S.grid_ready[buf][g], S.stream));
                }
#endif
                for (int g = 0; g + 1 < n_grids; ++g) {
                    CK(cudaStreamWaitEvent(S.aux, S.grid_ready[buf][g], 0));
                    if (digest_slice(dmid, first + uint64_t(g) * kGridUnits, kGridUnits,
                                     S.part[buf] + size_t(g) * kGridUnits * 512u,
                                     S.hdig[slot] + size_t(g) * kGridUnits * 16u,
                                     S.aux, nullptr)) return -1;
                }
                if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1, S.aux))
                    return -1;
                const int lg = n_grids - 1;
                const unsigned lvalid = valid - unsigned(lg) * kGridUnits;
                CK(cudaStreamWaitEvent(S.aux, S.grid_ready[buf][lg], 0));
                if (digest_slice(dmid, first + uint64_t(lg) * kGridUnits, lvalid,
                                 S.part[buf] + size_t(lg) * kGridUnits * 512u,
                                 S.hdig[slot] + size_t(lg) * kGridUnits * 16u,
                                 S.aux, S.done[slot])) return -1;
            }
#else
            if (run_grids(buf, valid, b == 0 && !TPOW_SKIP_FIFO_WREADY)) return -1;
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            // FIFO on aux: digest(b-1) -> prepare(b+1) -> digest(b).
            // Publish the next input BEFORE waiting on this bundle's head.
            // This also protects slot reuse without an extra host sync.
            if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1, S.aux))
                return -1;
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, slot, S.aux)) return -1;
#endif
#else
            if (prepare_batch(sw, first, valid, buf, S.stream)) return -1;
            if (run_grids(buf, valid, b == 0 && !TPOW_SKIP_FIFO_WREADY)) return -1;
            if (digest_batch(dmid, first, valid, slot, S.stream)) return -1;
#endif
#if TPOW_ENABLE_HOST_AMX
            if (host_pending) {
                if (try_launch_host(b == 0)) return -1;
            }
#endif
        }
        // Drain one iteration late. Host slot b-1 is consumed before digest b+1
        // can be submitted, including the single-bundle and short-tail cases.
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
#if TPOW_ENABLE_HOST_AMX
            if (host.running) amx::observe(n_units, (pb + 1) * kBatchUnits, kBatchUnits, kGridUnits);
#endif
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
#if TPOW_ENABLE_HOST_AMX
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
#endif
    return 0;
}
