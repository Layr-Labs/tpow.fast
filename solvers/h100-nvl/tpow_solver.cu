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
// - BlockingSync, optional single SHA helper or bounded AMX suffix, and CUDA 12.x/13.x versioned driver entry point (cuTensorMapEncodeTiled v12000)
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <utility>

#include "tpow_solver.h"
#include "amx.h"
#include "tpow_device.cuh"
#include "input_stage.h"
#include "wire_layout.h"
#include "schedule.cuh"
#include "strip.cuh"
#include "wave_layout.h"

#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1
#endif
#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1       // 1: 128x256x64 embed with resident W0 panels (adapted from e0cda4e7)
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1    // 1: per-grid CUDA graphs (embed + L1..L4/head), direct-launch fallback (from e0cda4e7)
#endif
// The hidden template also names the SW64 descriptor from this header.
#include "embed_panel_v4.cuh"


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

// Build one verified schedule for every complete bundle. Three keeps
// the last three products in a cluster. Four keeps all four there.
// Zero restores the bounded plan search for a matched comparison.
#ifndef TPOW_RESIDENT_LAYERS
#define TPOW_RESIDENT_LAYERS 4
#endif
static_assert(TPOW_RESIDENT_LAYERS == 0 || TPOW_RESIDENT_LAYERS == 3 || TPOW_RESIDENT_LAYERS == 4);

// Compare 384x128 panels against the ordinary full-grid path. Setting
// TPOW_PANELS384=0 restores the previous bounded input / fusion search.
#ifndef TPOW_PANELS384
#define TPOW_PANELS384 1
#endif
#if !TPOW_RESIDENT_LAYERS && TPOW_PANELS384 && TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_EMBED_V4 && TPOW_HEAD_WGMMA && !TPOW_FORCE_PORTABLE_CLUSTER && TPOW_X_SWIZZLE == 64 && TPOW_W_SWIZZLE == 32
#define TPOW_PANEL_SEARCH 1
#else
#define TPOW_PANEL_SEARCH 0
#endif

#ifndef TPOW_CLUSTER_RESIDENT
#define TPOW_CLUSTER_RESIDENT 1
#endif
#if TPOW_RESIDENT_LAYERS != 3 && !TPOW_PANEL_SEARCH && TPOW_CLUSTER_RESIDENT && TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_EMBED_V4 && TPOW_HEAD_WGMMA && !TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_CLUSTER_ENABLED 1
#include "cluster/dsm.cuh"
#include "cluster/path.cuh"
#include "cluster/side.cuh"
#else
#define TPOW_CLUSTER_ENABLED 0
#endif

#if TPOW_RESIDENT_LAYERS
static_assert(TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W &&
              TPOW_KREUSE && TPOW_EMBED_V4 && TPOW_HEAD_WGMMA && !TPOW_FORCE_PORTABLE_CLUSTER);
static_assert(TPOW_RESIDENT_LAYERS != 4 || TPOW_CLUSTER_ENABLED);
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
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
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

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = 1376256;
#if TPOW_CLUSTER_ENABLED
static_assert(kOffset == tpow_dsm::offset);
#endif // TPOW_CLUSTER_ENABLED
static_assert(kOffset == 32u * 224u * 192u);

// The first product overwrites every accumulator with the same offset that
// the bias packer subtracts. It consumes no activation or model channels.
template<size_t... I>
__device__ __forceinline__ void init_accumulators(unsigned addr, uint32_t* c, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    // Both SW32 operands repeat their eight rows. Zero stride between row
    // groups, one 16-byte leading unit, 256-byte aligned pattern starts.
    const uint64_t a = (3ull << 62) | (1ull << 16) | (addr >> 4);
    const uint64_t b = a + 256 / 16;
    MMA_64x256x32_S32U8U8_SS_TN_SATURATE::fma(a, b, c[I]..., ScaleOut::Zero);
#endif
}

template<bool Preload = false, bool Circular = false, bool Refill = Preload,
         bool Split = false, bool Bypass = false, bool Local = false, bool Narrow = false, bool Hold = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched, uint32_t* next,
                                         uint64_t cache_policy = 0, uint4* saved = nullptr) {
    int tid = threadIdx.x;
    static_assert(!Split || Preload);
    static_assert(!Hold || Narrow);
    static_assert(!Narrow || Local);
    // Each narrow panel has three consecutive 4 KiB warpgroup regions.
    // The first shared output can defer its overlapping 12 KiB in registers.
    // Both math groups write the last 64 rows, each at its own N128 offset.
    const int warp_row = Split ? 128 + (tid % 128) / 32 * 16 : tid / 32 * 16;
    int r = (Preload ? 0 : row) + warp_row + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < (Split ? 2 : 4); ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int pair = 0; pair < 4; ++pair) {
            uint2 bs[2];
            if constexpr (!Preload) {
                // The independent K64 embedding path consumes canonical L0 biases.
                #pragma unroll
                for (int h = 0; h < 2; ++h)
                    bs[h] = *reinterpret_cast<const uint2*>(bias + g * 64 + pair * 16 + h * 8 + lane * 2);
            } else if (!Split && g == 0 && pair < 2) {
                bs[0] = prefetched[pair * 2];
                bs[1] = prefetched[pair * 2 + 1];
            } else {
                const uint4 q = reinterpret_cast<const uint4*>(bias)[g * 16 + pair * 4 + lane];
                bs[0] = make_uint2(q.x, q.y);
                bs[1] = make_uint2(q.z, q.w);
            }
            #pragma unroll
            for (int h = 0; h < 2; ++h) {
                const int j = pair * 2 + h;
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const int a = g * 32 + j * 4 + i * 2;
                    v[i][j * 2] = c[a] * tpow::Q_MUL + bs[h].x;
                    v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + bs[h].y;
                    if constexpr (Refill) {
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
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
            int channel = col + g * 64;
            // Form the complete offset before adding the 64-bit pointer.
            int8_t* dst = y + (Narrow ? (g / 2) * kXBytes + (g&1) * 8192u + (r & ~63)*64u
                          : Local ? (g / 2) * kXBytes + (r & ~63) * 128u
                          : Preload ? act_offset_tile(unsigned(channel) >> 7, row) + (r & ~63) * 128u
                                    : act_offset(channel / 128, r & ~63))
                + wire::xvec<TPOW_X_SWIZZLE>(r & 63, (g % 2) * 4 + lane) + i * 8 * TPOW_X_SWIZZLE;
            if constexpr (Hold) {
                if (g == 0) {
                    saved[i] = z;
                    continue;
                }
            }
            if constexpr (Local) {
                asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "r"(unsigned(__cvta_generic_to_shared(dst))), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
            } else if constexpr (Circular) {
                asm volatile("st.global.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w),
                                "l"(cache_policy) : "memory");
            } else if constexpr (Bypass) {
                asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w),
                                "l"(cache_policy) : "memory");
            } else {
                asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
            }
        }
    }
}

// Pre-swizzled 64-byte rows and contiguous 8-panel strips. All three
// warpgroups consume one 64-row slab. No remote shared-memory operations.
constexpr unsigned kRawA = 192 * 64;
constexpr unsigned kRawB = 256 * 64;
constexpr unsigned kRawBias = 2 * kRawA + 8 * kRawB;
constexpr unsigned kRawReady = kRawBias + 8 * 1024;
constexpr unsigned kRawSmem = kRawReady + 32;
// Keeping two adjacent panels avoids the compiler's 512-byte
// thread-local array on the single-panel specialization. Only one
// activation slab is needed for this single turn.
constexpr unsigned kPrimeSmem = kRawA + 2 * (kRawB + 1024) + 32;
static_assert(kPrimeSmem + 1024 <= 48 * 1024);
template<bool Prime>
__global__ void __launch_bounds__(384)
raw_embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
          const uint32_t* __restrict__ b, int8_t* __restrict__ y) {
    constexpr unsigned turns = Prime ? 1 : (kRows / 192) / 66;
    constexpr unsigned panels = Prime ? 2 : 8;
    constexpr unsigned w_base = Prime ? kRawA : 2 * kRawA;
    constexpr unsigned bias_base = w_base + panels * kRawB;
    constexpr unsigned ready_base = bias_base + panels * 1024;
    static_assert(Prime || (turns == 16 && kRows == 192 * 66 * turns));
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + ready_base;
    const unsigned tid = threadIdx.x;
    const unsigned wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // The local main grid does its own first row. The remaining
    // clusters start at ordinal 14. A full prime starts at zero.
    const unsigned begin = Prime ? 22u - gridDim.x / 8u : 0u;
    const StartRow root = StartRow::make(begin + blockIdx.x / (16 / panels), kTilesPerBlock);
    const unsigned first = Prime ? root.src : blockIdx.x / 2;
    const unsigned col0 = Prime ? (blockIdx.x % (16 / panels)) * panels * 256 : (blockIdx.x % 2) * 2048;
    uint64_t keep = 0;
    if constexpr (Prime)
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(keep));
    const uint32_t* cache = reinterpret_cast<const uint32_t*>(storage + bias_base);
    auto load_x = [&](unsigned t) {
        const unsigned bar = ready + (t & 1u) * 8;
        const unsigned amount = kRawA + (t == 0 ? panels * (kRawB + 1024) : 0);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(amount) : "memory");
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];"
                     :: "r"(base + (t & 1u) * kRawA), "l"(x + (first + 66 * t) * kRawA),
                        "r"(bar), "n"(kRawA) : "memory");
    };
    if (tid == 0) {
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready));
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + 8));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        load_x(0);
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];"
                     :: "r"(base + w_base), "l"(w + col0 * 64), "r"(ready), "n"(panels * kRawB) : "memory");
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];"
                     :: "r"(base + bias_base), "l"(b + col0), "r"(ready), "n"(panels * 1024) : "memory");
    }
    #pragma unroll 1
    for (unsigned t = 0; t < turns; ++t) {
        // Publish the initial barriers and protect reuse of the old slab.
        __syncthreads();
        if (tid == 0 && t + 1 < turns) load_x(t + 1);
        wait_stage(ready + 8 * (t & 1u), (t / 2u) & 1u);
        const uint64_t da = tpow_embed_v4::detail::desc_sw64(base + (t & 1u) * kRawA + wg * 4096);
        #pragma unroll 1
        for (unsigned p = 0; p < panels; ++p) {
            const uint64_t db = tpow_embed_v4::detail::desc_sw64(base + w_base + p * kRawB);
            uint32_t c[128]{};
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            mma(da, db, c, false, std::make_index_sequence<128>{});
            mma(da + 2, db + 2, c, true, std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
            const auto* bias = cache + p * 256;
            uint2 fb[4];
            #pragma unroll
            for (int j = 0; j < 2; ++j) {
                unsigned src = __cvta_generic_to_shared(bias + j * 16 + (tid & 3) * 4);
                asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(fb[2*j].x), "=r"(fb[2*j].y),
                               "=r"(fb[2*j+1].x), "=r"(fb[2*j+1].y)
                             : "r"(src) : "memory");
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            epilogue<true, Prime, false>(c, Prime ? root.dst : first + t * 66,
                                         col0 + p * 256, bias, y, fb, nullptr, keep);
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
    epilogue<false>(c, row, col, bias + col, y, nullptr, nullptr);
}

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<unsigned S>
__device__ __forceinline__ void wait_release(unsigned empty, unsigned step) {
    wait_empty(empty + 8 * Releases<S>::prior(step), Releases<S>::parity(step));
}

template<int M, int N, int Groups = 3, unsigned S = 2>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned step) {
    const unsigned slot = step % S;
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    // A group can finish slot 1 while another still reads slot 0.
    // Count their first warps independently per slot, then signal peers once.
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, %1;" :: "r"(gate), "n"(Groups * 32) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, %1;" :: "r"(gate), "n"(Groups * 32) : "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        const unsigned p = empty + 8 * Releases<S>::index(step);
        const unsigned peer = TPOW_HOIST_MAPA ? p : map_peer(p, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * kStageBytes + 64;
static_assert(kStages * (kStageBytes + 24) <= kBiasOffset);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;   // Shared W5 slice arrival
constexpr int kReadBarOffset = kHeadBarOffset + 8;
constexpr int kSmem = kHeadBarOffset + 32;
constexpr int kInitOffset = (kSmem + 255) & ~255;
constexpr int kSeedSmem = kInitOffset + 512;
static_assert(kSeedSmem <= 227 * 1024);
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
            const uint4 q = reinterpret_cast<const uint4*>(bias)[kc * 8 + (jj / 2) * 4 + t];
            const uint2 b = (jj & 1) ? make_uint2(q.z, q.w) : make_uint2(q.x, q.y);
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
template<bool Stream, bool Ordered, unsigned Offset = kPanelBytes + 2 * 8192>
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg, unsigned external_b = 0) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const uint4 q = reinterpret_cast<const uint4*>(bias)[kc * 8 + (jj / 2) * 4 + t];
            const uint2 b = (jj & 1) ? make_uint2(q.z, q.w) : make_uint2(q.x, q.y);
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
    // With three stages the final slot rotates. Its W5 address is fixed.
    const unsigned bsm = Offset ? stage + Offset : external_b;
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
    // WG1 can finish its projection before WG0 issues its own. Publish
    // WG0's commit so WG1 cannot queue the next K256 ahead of that work.
    if (Ordered && wg == 0) asm volatile("barrier.arrive 5, 256;" ::: "memory");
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
        if constexpr (Stream) {
            uint64_t retention;
            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(retention));
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                         "cp.async.bulk.commit_group;\n"
                         "cp.async.bulk.wait_group.read 0;"
                         :: "l"(dst), "r"(slab), "l"(retention) : "memory");
        } else {
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                         "cp.async.bulk.commit_group;\n"
                         "cp.async.bulk.wait_group.read 0;"
                         :: "l"(dst), "r"(slab) : "memory");
        }
    }
    __syncwarp();
}

// The two halves of the scratch region use the same 36-slot pitch.
// Consecutive matrices in each pair differ by exactly 32 weight panels.
template<bool Final, bool Early, bool Compact, int M, int N>
__device__ __forceinline__ void issue_pair(PairPlan<M, N> plan, unsigned it, unsigned t,
        unsigned base, unsigned bar, unsigned dst, const int8_t* w, const uint32_t* bias,
        int8_t* pool, uint64_t transient, uint64_t resident) {
    constexpr unsigned mask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
    const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
    const unsigned col = (Compact ? plan.turn_column(it) : plan.column(it)) * 256;
    const bool second = plan.second(it);
    const unsigned layer = unsigned(second && !Compact);
    const bool retain_w = Compact && it && it % plan.span == 0 && t < 2;
    const unsigned panel = (2 * (t ^ ((it & 1) ? 14 : 0)) + plan.first_k) & 31;
    // The projection consumes both X slabs of its last stage.
    const bool fetch_x = it % plan.span == 0 || t >= 2 || ((Final || Early) && (Compact || second) && t == 1);
    const unsigned bytes = (retain_w ? 0 : 2 * kWBytes) + (fetch_x ? 2 * kXBytes : 0) + (t == 2 ? kBiasBytes : 0);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(bytes) : "memory");
    if (t == 2) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];"
                     :: "r"(base + kBiasOffset + (it & 1) * kBiasBytes),
                        "l"(bias + layer * 4096 + col), "r"(bar), "n"(kBiasBytes) : "memory");
    }
    // Split each pair between two ranks. XOR permutes the odd
    // K128 panels within a group of N, keeping publication phases
    // and both retained slots the same as in the direct traversal.
    const unsigned rank = (panel / 2) % N;
    const unsigned peer = rank ^ (N / 2);
    if (fetch_x && (rank == c || peer == c)) {
        const unsigned p = peer == c;
        const unsigned panel_x = panel ^ (p * (N + 1));
        const unsigned row = Early ? (second ? plan.middle_row(panel_x) : plan.embed_row())
                                   : (second ? plan.embed_row() : plan.outer(it));
        const int8_t* src = pool + act_offset_tile(panel_x, row);
        const uint64_t hint = Early || second ? resident : transient;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + p * kPanelBytes), "l"(src), "r"(bar),
                        "h"(uint16_t(mask << r)), "l"(hint), "n"(kXBytes) : "memory");
    }
    if (retain_w) return;
    const int8_t* src = w + (layer * 32 * 4096 + col) * 128;
    if constexpr (M == 1) {
        #pragma unroll
        for (int p = 0; p < 2; ++p) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                         "[%0], [%1], 32768, [%2], %3;"
                         :: "r"(dst + p * kPanelBytes + kXBytes), "l"(src + (panel ^ (p * (N + 1))) * 4096 * 128),
                            "r"(bar), "l"(resident) : "memory");
        }
    } else {
        constexpr unsigned w_bytes = kWBytes * 2 / M;
        const unsigned half = r / (M / 2);
        const unsigned off = r % (M / 2) * w_bytes;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + half * kPanelBytes + kXBytes + off), "l"(src + (panel ^ (half * (N + 1))) * 4096 * 128 + off),
                        "r"(bar), "h"(uint16_t(((1u << M) - 1) << (M * c))), "l"(resident), "n"(w_bytes) : "memory");
    }
}

// Only the owner of the last global store issues a TMA read.
// Use the generic-to-async proxy fence in each writing thread and
// collect the writers before that block can start the dependent TMA.
// The first K stage is prefetched before the end of the prior tile.
template<unsigned N, bool Early, class P>
__device__ __forceinline__ void pair_wait(unsigned it, unsigned t, const P& plan, int8_t* pool) {
    constexpr unsigned span = 16 / N;
    static_assert(span >= 2 && span % 2 == 0);
    constexpr unsigned publish = N == 2 ? 0 : N / 2;
    const unsigned pos = it % (2 * span);
    // When the second pass embeds the next input it publishes
    // both its first group and the remaining groups in the same way.
    if ((pos == 1 && t == 8) || (Early && pos == span + 1 && t == 8) ||
        (pos == span && t == publish) || (pos == 0 && it && t == (Early ? publish : 6))) {
        // The previous pass has consumed these slots. Each CTA
        // invalidates only the cache lines it wrote and read itself.
        // Skip the shared last group, which already holds live data.
        if (it && (pos == 0 || (Early && pos == span))) {
            const unsigned lane = threadIdx.x;
            const unsigned local = lane % 192;
            const unsigned slot = plan.embed_row() + (Early && !pos ? 36 : 0);
            auto* start = pool + act_offset_tile(lane / 192, slot) + local * 128;
            // In the 1x2 side cluster the t=0 publication precedes
            // confirmation of all remote reads of stages 14 and 15.
            // Keep their source group until it is overwritten.
            const unsigned first = Early && publish < 2 ? 1u : 0u;
            #pragma unroll 1
            for (unsigned j = first; j < span - unsigned(Early); ++j) {
                auto* ptr = start + 2 * plan.column(j) * kActStride;
                asm volatile("discard.global.L2 [%0], 128;" :: "l"(ptr) : "memory");
            }
        }
        asm volatile("fence.proxy.async.global;" ::: "memory");
        __syncthreads();
    }
}

// Preserve the 192x256 output and K256 transfers with two consumers.
// WG0 owns rows [0,64), WG1 [64,128). Both own half of rows [128,192).
// A full N256 opcode plus an N128 opcode per K32 keeps 192 sums per lane.
template<int M, int N>
__device__ __forceinline__ void consume_mixed(unsigned base, unsigned ready, unsigned release,
                                              unsigned bid, unsigned steps, unsigned wg,
                                              const uint32_t* cached, int8_t* y) {
    const unsigned tid = threadIdx.x;
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    const uint32_t ax2 = low + 128 * 8;
    const uint32_t bw2 = bw + wg * (128 * TPOW_W_SWIZZLE / 16);
    constexpr uint64_t x_high = wire::descriptor_high<TPOW_X_SWIZZLE>();
    constexpr uint64_t w_high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    uint32_t next[192];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int col = tile.col * 256;
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        uint32_t c[192];
        #pragma unroll
        for (int i = 0; i < 192; ++i) c[i] = next[i];
        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const unsigned s = t % kStages;
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const unsigned xstep = slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j);
                    const unsigned wstep = slab + wire::mma_step<TPOW_W_SWIZZLE>(j);
                    mma(x_high | (ax + xstep), w_high | (bw + wstep), c, true,
                        std::make_index_sequence<128>{});
                    mma_half(x_high | (ax2 + xstep), w_high | (bw2 + wstep), c + 128,
                             std::make_index_sequence<64>{});
                }
                cute::warpgroup_commit_batch();
            }
            // Only the two first warps rendezvous on each slot. Both stages
            // are issued before retiring the even one. Two K128 commits per
            // stage mean wait<2> permits reuse of slot 0, never slot 1.
            if (!(t & 1)) continue;
            cute::warpgroup_wait<2>();
            release_stage<M, N, 2>(release, t - 1);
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
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            release_stage<M, N, 2>(release, t);
        }
        epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next);
        epilogue<true, false, true, true>(c + 128, tile.row, col + wg * 128, tile_bias + wg * 128, y, nullptr, next + 128);
        if constexpr (N == 1) {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
        }
    }
}

__global__ void __launch_bounds__(256) pack_feed(
        const int8_t* w, const uint32_t* b, int8_t* w_out, uint32_t* b_out) {
    unsigned lane = blockIdx.x * 256 + threadIdx.x;
    unsigned src = lane * 16;
    unsigned dst = src ^ ((src >> 3) & 48);
    *reinterpret_cast<uint4*>(w_out + dst) = *reinterpret_cast<const uint4*>(w + src);
    if (lane < 4096) b_out[wire::bias_index(lane)] = b[lane];
}

struct NextGrid {
    const int8_t* input;
    const int8_t* weights;
    const uint32_t* bias;
    int8_t* out;
};

// The two X slabs of the last K256 stage are dead at this point. Only this
// block overwrites them. Their original W neighbours survive the transition.
template<bool Cached>
__device__ __forceinline__ void feed_issue(const NextGrid& f, Tile tile, unsigned base) {
    constexpr unsigned A = 192 * 64, B = 256 * 64;
    static_assert(A <= kXBytes && B <= kXBytes);
    const unsigned bar = base + kHeadBarOffset;
    const unsigned bank = tile.bank ^ 1;
    const unsigned dst = base + kStageBytes;
    const unsigned bytes = A + (Cached ? 0 : B) + (tile.load_bias ? kBiasBytes : 0);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(bytes) : "memory");
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                 "[%0], [%1], %3, [%2];"
                 :: "r"(dst), "l"(f.input + tile.row * A), "r"(bar), "n"(A) : "memory");
    if constexpr (!Cached) {
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];"
                     :: "r"(dst + kPanelBytes), "l"(f.weights + tile.col * B), "r"(bar), "n"(B) : "memory");
    }
    if (tile.load_bias)
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                     "[%0], [%1], %3, [%2];"
                     :: "r"(base + kBiasOffset + bank * kBiasBytes), "l"(f.bias + tile.col * 256),
                        "r"(bar), "n"(kBiasBytes) : "memory");
}

#include "exchange.cuh"
#include "wave.cuh"
#include "stem.cuh"
#if TPOW_PANEL_SEARCH
#include "panels384.cuh"
#endif

enum class Kind { Regular, Projection, Registers, Streaming, Pair, Seed, Dedicated, Forward, Bypass, ForwardL1, Retire, Independent, TailPair, Triple, Compact, Edge };

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, Kind K = Kind::Regular>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length, NextGrid feed) {
    constexpr bool pin = K == Kind::Registers;
    constexpr bool Edge = K == Kind::Edge;
    constexpr bool Compact = K == Kind::Compact;
    constexpr bool Early = Compact || K == Kind::Triple;
    constexpr bool Tail = K == Kind::TailPair;
    constexpr bool HEAD = Tail || K == Kind::Projection || pin || K == Kind::Streaming || K == Kind::Independent;
    constexpr bool Paired = Early || Tail || K == Kind::Pair;
    constexpr bool SeedMma = K == Kind::Seed;
    constexpr bool Dedicated = K == Kind::Dedicated;
    constexpr bool Cached = K == Kind::ForwardL1;
    constexpr bool Feed = Early || K == Kind::Forward || Cached;
    constexpr bool Bypass = K == Kind::Bypass;
    constexpr bool Retire = K == Kind::Retire;
    static_assert(Full || K == Kind::Projection || K == Kind::Regular);
    static_assert(!pin || M == 2);
    static_assert(!Paired || (Full && (!HEAD || Tail) && ((M == 4 && N == 4) || (M == 2 && N == 8) ||
            (M == 2 && N == 4) || (M == 1 && N == 2))));
    const unsigned steps = Paired && !Compact ? 2 * kTilesPerBlock : Full ? kTilesPerBlock : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(Paired || (M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    static_assert(!SeedMma || (Full && !HEAD && !Paired));
    constexpr int consumers = M + N - 1;
    if constexpr (SeedMma) {
        if (tid < 32) {
            const uint32_t v = tid < 16 ? 0xe0e0e0e0u : 0xc0c0c0c0u;
            reinterpret_cast<uint4*>(storage + kInitOffset)[tid] = make_uint4(v, v, v, v);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        }
    }
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + (s + kStages) * 8), "r"(consumers));
        }
        if constexpr (Paired)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(base + kReadBarOffset), "n"(N));
        if constexpr (Feed || (HEAD && TPOW_HEAD_WGMMA))
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(base + kHeadBarOffset), "n"(Cached ? 3 : 1));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only the active row and column lanes of warp zero send releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    // A stationary 2xN block always sends the same W half and X slice.
    // Each 2x8 rank sends one slice per stage and each 2x4 rank sends two.
    // A move down eight row tiles advances by four complete 384-row strips.
    const unsigned bid = blockIdx.x +
        ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
    const auto plan = PairPlan<M, N>::make(bid, kTilesPerBlock);
    constexpr bool fixed = !Edge && !Paired && M == 2 && N > 1 && TPOW_STATIONARY_W &&
                           TPOW_SIDE_TOPO != 0 && TPOW_BLOCK384;
    const int8_t *x_origin = x, *w_origin = w;
    if constexpr (fixed) {
        const auto home = tile_at<M, N>(bid, 0, steps);
        x_origin += act_offset_tile(0, home.row) + (c / 4) * kActStride + (c % 4) * (kXBytes / 4);
        w_origin += (r * 4096 + home.col * 256) * 128;
    }
    uint64_t activation, policy;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    auto issue = [&](unsigned it, unsigned t) {
        if (Dedicated || (tid < 32 && elected && it < steps)) {
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            // Keep every slot's arrival/empty protocol intact even when a
            // resident operand survives. Each tile advances each parity 8 times.
            if (it != 0 || t >= kStages) wait_release<2>(empty, t);
            if constexpr (Paired) {
                issue_pair<Tail, Early, Compact>(plan, it, t, base, bar, dst, w, bias, y, activation, policy);
                return;
            }
            // The edge grids keep the same exclusive rows as the later pair.
            const auto tile = Edge ? plan.compact(it) : tile_at<M, N>(bid, it, steps);
            const auto tx = transfer<HEAD || Feed>(tile, it, t);
            const unsigned col = tile.col * 256;
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            if (tx.x) {
                uint64_t hint = activation;
                if constexpr (TPOW_X_HINT) {
                    if (!tile.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(hint));
                }
                const int8_t* input = fixed ? x_origin + (it * 4 * 32 + tx.panel) * kActStride
                                            : x + act_offset_tile(tx.panel, tile.row);
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                        "r"(bar), "l"(hint) : "memory");
                    }
                } else {
                    // A 1x2 pair shares one row: rank c sends *all* of X panel c
                    // to mask 3. Larger clusters distribute eight 48-row slices.
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    constexpr unsigned perPanel = N == 2 ? 1 : 4;
                    constexpr unsigned bytes = kXBytes / perPanel;
                    #pragma unroll
                    for (unsigned j = 0; j < (2 * perPanel) / N; ++j) {
                        const unsigned slice = c + j * N;
                        unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], %5, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset),
                                        "l"(fixed ? input + j * kActStride : input + half * kActStride + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(hint), "n"(bytes) : "memory");
                    }
                }
            }
            if (tx.w) {
                // In the last tile, t=0,1 can reuse W from t=14,15 of
                // its predecessor. Demote both passes so those panels
                // are covered too. This is only an L2 replacement hint.
                const uint64_t weight_policy = Retire && it + 2 >= steps ? activation : policy;
                #pragma unroll
                for (unsigned j = 0; j < 2 / M; ++j) {
                    const unsigned p = r + j * M;
                    const int8_t* src = fixed ? w_origin + tx.panel * 4096 * 128
                                              : w + ((tx.panel + p) * 4096 + col) * 128;
                    unsigned b = dst + p * kPanelBytes + kXBytes;
                    if constexpr (M == 1) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(weight_policy) : "memory");
                    } else {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3, %4;"
                                     :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c))), "l"(weight_policy) : "memory");
                    }
                }
            }
        }
    };
    if constexpr (Dedicated) {
        // At launch each thread has 168 registers. Redistribute exactly
        // 3 * 168 = 2 * 232 + 40 per three threads. Keep one TMA issuer.
        const unsigned wg = __shfl_sync(0xffffffff, tid / 128, 0);
        if (wg == 2) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
            asm volatile("setmaxnreg.dec.sync.aligned.u32 40;" ::: "memory");
#endif
            if (tid < 288 && elected) {
                #pragma unroll 1
                for (unsigned iter = 0; iter < steps; ++iter) {
                    #pragma unroll 2
                    for (unsigned t = 0; t < 16; ++t) issue(iter, t);
                }
            }
        } else {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
            asm volatile("setmaxnreg.inc.sync.aligned.u32 232;" ::: "memory");
#endif
            consume_mixed<M, N>(base, ready, release, bid, steps, wg, cached, y);
        }
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        return;
    }
    issue(0, 0);

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // A stationary projection reads its private 8 KiB tile once. Each
    // lane of warpgroup two retains four vectors across all 128 tiles.
    uint4 pinned5[4]{};
    if constexpr (pin) {
        if (wg == 2) {
            const auto home = tile_at<M, N>(bid, 0, steps);
            auto* p = reinterpret_cast<const char*>(w5p) + home.col * 8192u
                    + (tid & 127) * 16;
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                uint4& v = pinned5[j];
                asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                             : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                             : "l"(p + j * 2048), "l"(policy) : "memory");
            }
        }
    }
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t x_high = wire::descriptor_high<TPOW_X_SWIZZLE>();
    constexpr uint64_t w_high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        // The next stage-2 TMA may replace a shared bias bank. Collect
        // all epilogue readers before that issue, including the three
        // non-leading warps in each group. Only the issuer warp waits.
        if constexpr (Paired || Feed || Edge) {
            if (iter) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                if (tid < 32) asm volatile("barrier.sync 9, 384;" ::: "memory");
                else asm volatile("barrier.arrive 9, 384;" ::: "memory");
            }
        }
        const bool finish_read = Paired && iter % plan.span == plan.span - 1;
        const bool project = HEAD && (!Tail || plan.second(iter));
        const bool supply = Feed && (!Early || ((Compact || plan.second(iter)) && iter < steps - plan.span));
        const auto tile = (Edge || Compact) ? plan.compact(iter) : Early ? plan.triple(iter) : Paired ? plan.destination(iter)
                                                          : tile_at<M, N>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128]{};
        if constexpr (SeedMma) {
            cute::warpgroup_arrive();
            init_accumulators(base + kInitOffset, c, std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
        } else {
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = HEAD || Early ? kOffset : next[i];
        }
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
        constexpr unsigned kUnroll = (Paired || Cached) ? 2 : TPOW_K_UNROLL;
        #pragma unroll kUnroll
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            if constexpr (Paired) pair_wait<N, Early>(iter, t, plan, y);
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // All TMA reads of this pass have completed for this
            // recipient. Notify every source owner in our cluster row.
            if (finish_read && t == 15 && tid < N) {
                const auto peer = map_peer(base + kReadBarOffset, tid * M + r);
                asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                             :: "r"(peer) : "memory");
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
                    mma(x_high | (ax + slab + wire::mma_step<TPOW_X_SWIZZLE, 64>(j)),
                        w_high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // WG0 issues both stages. The other groups may retire an even
            // stage once the immediately following odd stage has been submitted.
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M,N>(release, t - 1);
            }
#if TPOW_HEAD_WGMMA
            if constexpr (pin) {
                if (t == 15 && wg == 2) {
                    // The reversed last stage retires panel one first. A group
                    // only overwrites its own X slab, after all four warps retire.
                    cute::warpgroup_wait<1>();
                    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    const unsigned dst = base + kStageBytes + kPanelBytes + wg * 8192 + (tid & 127) * 16;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        auto v = pinned5[j];
                        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "r"(dst + j * 2048), "r"(v.x), "r"(v.y), "r"(v.z), "r"(v.w) : "memory");
                    }
                    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                    if ((tid & 127) == 0)
                        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                     :: "r"(base + kHeadBarOffset) : "memory");
                }
            } else if (project && t == 15 && wg == 2) {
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
            if (!project && t == 15) {
                #pragma unroll
                for (int j = 0; j < 2; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 16 + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias[2*j].x), "=r"(first_bias[2*j].y),
                                   "=r"(first_bias[2*j+1].x), "=r"(first_bias[2*j+1].y)
                                 : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if ((!project || TPOW_HEAD_RED || t != 15) && (!supply || t != 15)) release_stage<M, N>(release, t);
            if (Cached && t == 10 && tile.load_bias && tid < 128) {
                auto p = feed.weights + tile.col * 16384 + tid * 128;
                asm volatile("prefetch.global.L1 [%0];" :: "l"(p) : "memory");
            }
#if TPOW_W5_PREFETCH
            if (project && !pin && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        // Cluster-scope acquire orders the multicast completions
        // before any thread overwrites or discards an input line.
        if (finish_read) {
            if (tid == 0) {
                asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 "
                             "p, [%0], %1; @!p bra again; }"
                             :: "r"(base + kReadBarOffset), "r"((iter / plan.span) & 1u) : "memory");
            }
            __syncthreads();
        }
        if constexpr (HEAD) {
            if (Tail && !project) {
                epilogue<true, true, false>(c, tile.row, col, tile_bias, y, first_bias, nullptr, policy);
                continue;
            }
#if TPOW_HEAD_WGMMA
            head_epilogue_wg<K == Kind::Streaming, K != Kind::Independent && !Tail>(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 15);
#if TPOW_HEAD_WGMMA
            // WG0 can only advance after our slot release, so wait after it.
            if (K != Kind::Independent && !Tail && wg == 1) asm volatile("barrier.sync 5, 256;" ::: "memory");
#endif
        } else if constexpr (Feed) {
            if (Early && !supply) {
                epilogue<true, true, false>(c, tile.row, col, tile_bias, y, first_bias, nullptr,
                                            plan.second(iter) ? activation : policy);
                continue;
            }
            // The input TMA can overwrite both retired X slabs. Count
            // all warps before the producer starts the transfer.
            if (tid < 32) {
                asm volatile("barrier.sync 8, 384;" ::: "memory");
                if (elected) {
                    auto incoming = tile;
                    if constexpr (Early) incoming.row += plan.stride;
                    if constexpr (Compact) incoming.col = plan.column(iter);
                    feed_issue<Cached>(feed, incoming, base);
                }
            } else {
                asm volatile("barrier.arrive 8, 384;" ::: "memory");
            }
            if (Cached && wg < 2) {
                // Both groups have retired the X slab that they alone use.
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const unsigned off = wg * 8192 + j * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                               :: "r"(base + kStageBytes + kPanelBytes + off),
                                  "l"(feed.weights + tile.col * 16384 + off) : "memory");
                }
                asm volatile("cp.async.commit_group;" ::: "memory");
            }
            epilogue<true, false, false>(c, tile.row, col, tile_bias, y, first_bias, nullptr);
            if (Cached && wg < 2) {
                asm volatile("cp.async.wait_group 0; fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                if ((tid & 127) == 0) asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                                   :: "r"(base + kHeadBarOffset) : "memory");
            }
            wait_stage(base + kHeadBarOffset, iter & 1);
            const uint64_t da = tpow_embed_v4::detail::desc_sw64(base + kStageBytes + 4096 * wg);
            const uint64_t db = tpow_embed_v4::detail::desc_sw64(base + kStageBytes + kPanelBytes);
            uint32_t z[128]{};
            // The first K32 overwrites the fragment. Bind the operands
            // before wgmma.fence so ptxas can discard the initial copies
            // and keep both multiplies in one asynchronous group.
            #pragma unroll
            for (auto& v : z) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            mma(da, db, z, false, std::make_index_sequence<128>{});
            mma(da + 2, db + 2, z, true, std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
            const auto* b0 = cached + (tile.bank ^ 1u) * 256;
            uint2 fb[4];
            #pragma unroll
            for (int j = 0; j < 2; ++j) {
                unsigned src = __cvta_generic_to_shared(b0 + j * 16 + (tid & 3) * 4);
                asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(fb[2*j].x), "=r"(fb[2*j].y),
                               "=r"(fb[2*j+1].x), "=r"(fb[2*j+1].y)
                             : "r"(src) : "memory");
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : z) cute::warpgroup_fence_operand(v);
            release_stage<M, N>(release, 15);
            if constexpr (Early) {
                const unsigned out_row = Compact ? plan.next_row(iter) : plan.embed_row();
                const unsigned out_col = Compact ? plan.column(iter) * 256 : col;
                epilogue<true, true, false>(z, out_row, out_col, b0, y, fb, nullptr, policy);
            } else {
                epilogue<true>(z, tile.row, col, b0, feed.out, fb, next);
            }
        } else if constexpr (Paired) {
            epilogue<true, true>(c, tile.row, col, tile_bias, y, first_bias, next,
                                 plan.second(iter) ? activation : policy);
        } else {
            epilogue<true, false, !SeedMma, false, Bypass>(c, tile.row, col, tile_bias, y, first_bias, next, activation);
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

// Shared-memory staging maps canonical W rows into 32 preswizzled panels.
// Each output row takes its bias along to the same physical channel.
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

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) dst_b[wire::bias_index(t)] = raw_b[src_row];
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

// The direct bias read and the disposable calibration follow PR 208.
// One kernel accepts all block sizes. The pitch stays 16-byte aligned.
struct DigestShape {
    unsigned threads = 0, units = 0;
};

__global__ void __launch_bounds__(512)
tiled_digest(tpow::DigestMidstate mid, uint64_t first, unsigned units,
             const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
             uint8_t* __restrict__ out, unsigned slot_count) {
    extern __shared__ __align__(16) uint32_t rows[][132];
    const unsigned t = threadIdx.x;
    const unsigned start = blockIdx.x * slot_count;
    const unsigned n = units - start < slot_count ? units - start : slot_count;
    const unsigned f = t & 127;
    const unsigned pair = (f >> 5) * 4 + (f & 3);
    const unsigned row = (f & 31) >> 2;
    const auto bias = reinterpret_cast<const uint2*>(b5)[pair];
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(start) * 128 + f;
    #pragma unroll 4
    for (unsigned u = t / 128; u < n; u += blockDim.x / 128) {
        const auto v = src[u * 128];
        auto* bytes = reinterpret_cast<uint16_t*>(&rows[u][0]);
        bytes[row * 16 + pair] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bias.x,
                                                       v.y * tpow::Q_MUL + bias.y, 0x0073));
        bytes[(row + 8) * 16 + pair] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bias.x,
                                                             v.w * tpow::Q_MUL + bias.y, 0x0073));
    }
    __syncthreads();
    if (t < n) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first + start + t, rows[t], dig);
        reinterpret_cast<uint4*>(out)[start + t] = *reinterpret_cast<uint4*>(dig);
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

// ── solver state ─────────────────────────────────────────────────────────────

// Bind function pointers outside the real workload. Only full grids may
// select a specialized implementation. A zero-initialized trio inherits
// the standard 384-thread kernels and the original portable fallback.
struct Kernels {
    using Function = decltype(&hidden<true, 2, 8>);
    Function main = nullptr, mid = nullptr, side = nullptr;
    unsigned shared = kSmem;
    explicit operator bool() const { return main != nullptr; }
};

struct Plan {
    bool cpu_input = false;
    bool device_input = false;
    bool raw() const { return cpu_input || device_input; }
    bool compact = false;
    Kernels early{};       // L0 and L1, optionally also L2, using overlapping scratch
    Kernels wave{};        // L2 through W5 in the main grid, L2 alone on the two edge grids
    Kernels product{};     // L1 to L3 when neither specialization below applies
    Kernels pair{};        // L1 and L2, in place with a cluster-private ring
    Kernels tail_pair{};   // L3 and L4, finishing directly into the projection
    Kernels projection{};  // L4 and W5
    Kernels forward{};     // L3 also embeds the following grid
#if TPOW_CLUSTER_ENABLED
    unsigned distributed = 0; // Max weight senders per column. Zero selects the ordinary path.
    unsigned assignment = 0;
    bool reflect = false;
    tpow_dsm::Assignment bundle{}; // Prepared rows across all four grids, or zero.
#endif // TPOW_CLUSTER_ENABLED
};

template<bool Full, Kind K>
Kernels standard_kernels(bool large) {
    return {large ? hidden<Full, 2, 8, K> : hidden<Full, 2, 4, K>,
            hidden<Full, 2, 4, K>, hidden<Full, kSideM, kSideN, K>, kSmem};
}

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    DigestShape hash{};
    bool use_host = false;
    bool carry = false;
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
#if TPOW_CLUSTER_ENABLED
    bool dsm_available = false;
    tpow_dsm::Model dsm{};
#endif // TPOW_CLUSTER_ENABLED
    Plan plan{};
    uint8_t* host_raw[3]{};
    int8_t* raw[kBuffers]{};
    NextGrid next{};
    int8_t *future = nullptr, *w0_packed = nullptr;
    uint32_t* b0_packed = nullptr;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;      // 16 x 1024 x 1024 clipped distances
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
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

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4,              S.layers[0].b, st)) return -1;
    if (S.w0_packed && (!record_events || S.plan.forward || S.plan.raw())) {
        pack_feed<<<64, 256, 0, st>>>(S.layers[0].w, S.layers[0].b, S.w0_packed, S.b0_packed);
        CK(cudaGetLastError());
    }
    if (record_events) CK(cudaEventRecord(S.w_ready[0], st));
    int8_t* canonical = S.raw_w;
#if TPOW_CLUSTER_ENABLED
    // Before the first embedding, the activation allocation is idle.
    // Pack the 64 MiB of canonical weights on this stream before reuse.
    constexpr size_t hidden_bytes = 4u * 4096 * 4096;
    static_assert(size_t(kRows) * 4096 >= hidden_bytes);
    const bool calibrate_orders = !record_events && S.use_cluster16 && S.dsm_available;
    if (calibrate_orders) canonical = S.act[0];
#endif // TPOW_CLUSTER_ENABLED
    for (unsigned idx = 0; idx < 4; ++idx) {
        const LayerDev& L = S.layers[idx + 1];
        if (prg_fill(sw, tpow::stream_w(idx + 1), 0, uint64_t(L.out) * L.in, canonical + size_t(idx) * 4096u * 4096u, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4,    S.raw_b + size_t(idx) * 4096u,         st)) return -1;
    }
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;

    bmma_dist1024_u8<<<dim3(16,16,16),128,0,st>>>(canonical,S.dist);
    chain1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        canonical, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
#if TPOW_PANEL_SEARCH
    // At this point raw_w is dead on this stream. Standard edge and
    // partial grids still consume the original 256-column image.
    const unsigned planes = !record_events ? unsigned(S.use_cluster16) * 4
                            : S.plan.projection ? 4 : S.plan.product ? 3 : 0;
    if (planes) {
        panels384::pack<<<4096 * planes, 256, 0, st>>>(S.layers[1].w, S.raw_w);
    }
#elif TPOW_CLUSTER_ENABLED
    if (calibrate_orders || (S.dsm_available && S.plan.distributed)) {
        tpow_dsm::pack<<<dim3(4096, 4), 256, 0, st>>>(S.dsm, canonical, S.perm);
        if (calibrate_orders) {
            // Exercise the same packer that will run on real seeds. Both
            // packed images survive all the disposable model's grid tests.
            auto reflected = S.dsm;
            reflected.reflect = true;
            for (unsigned j = 0; j < 4; ++j)
                reflected.w[j] = S.raw_w + j * 4096u * 4096u;
            tpow_dsm::pack<<<dim3(4096, 4), 256, 0, st>>>(reflected, canonical, S.perm);
        }
    }
#endif // TPOW_CLUSTER_ENABLED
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

#if TPOW_CLUSTER_ENABLED
// Every stream consumes distinct embedding rows. The side pairs have
// exclusive use of the second activation allocation for both workspaces.
int run_dsm(unsigned buf, unsigned off, bool prepared, cudaEvent_t* sample = nullptr) {
    static_assert(TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_HEAD_WGMMA);
    const auto main = tpow_dsm::cluster_gemm<4>;
    const auto mid = tpow_dsm::cluster_gemm<2>;
    const auto work = prepared && S.plan.bundle.main ? S.plan.bundle
                                                     : tpow_dsm::assignments[S.plan.assignment];
    auto model = S.dsm;
    // During calibration S.raw_w holds the other visit order. The
    // selected model owns its final addresses before graph capture.
    if (model.reflect != S.plan.reflect) {
        model.reflect = S.plan.reflect;
        for (unsigned j = 0; j < 4; ++j) model.w[j] = S.raw_w + j * 4096u * 4096u;
    }
    const auto* input = prepared ? S.raw[buf] + size_t(off) * 1024 : S.act[0];
    const size_t stride = prepared ? 64 : 4096;
    model.w0 = prepared ? S.w0_packed : nullptr;
    model.b0 = prepared ? S.b0_packed : nullptr;
    auto* partial = S.part[buf] + size_t(off) * 512u;
    if (sample) CK(cudaEventRecord(sample[0], S.stream));
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    cudaLaunchAttribute done{};
    done.id = cudaLaunchAttributeLaunchCompletionEvent;
    done.val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = tpow_dsm::smem;
    cfg.stream = S.stream;
    cfg.attrs = &done;
    cfg.numAttrs = 1;
    CK(cudaLaunchKernelEx(&cfg, main, model, input, reinterpret_cast<const uint8_t*>(S.w5p), partial,
                          work.main, S.plan.distributed));
    if (sample) CK(cudaEventRecord(sample[1], S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    done.val.launchCompletionEvent.event = S.mid_launched;
    cfg.gridDim = kMidBlocks;
    cfg.dynamicSmemBytes = tpow_dsm::smem;
    cfg.stream = S.side_mid;
    const unsigned middle_row = work.middle_row();
    CK(cudaLaunchKernelEx(&cfg, mid, model, input + size_t(middle_row) * stride,
                          reinterpret_cast<const uint8_t*>(S.w5p), partial + size_t(middle_row) * 32,
                          work.middle, S.plan.distributed));
    if (sample) CK(cudaEventRecord(sample[2], S.side_mid));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    const unsigned edge_row = work.edge_row();
    tpow_dsm::edge::side_gemm<<<kSideBlocks, 384, tpow_dsm::smem, S.side>>>(
        model, input + size_t(edge_row) * stride, S.act[1], reinterpret_cast<const uint8_t*>(S.w5p),
        partial + size_t(edge_row) * 32, work.edge_tiles());
    CK(cudaGetLastError());
    if (sample) CK(cudaEventRecord(sample[3], S.side));
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}
#endif // TPOW_CLUSTER_ENABLED

// A fitted plan addresses one contiguous prepared bundle. An
// unprepared launch still uses the original grid and tail rules.
int prepared_grid_count() {
#if TPOW_CLUSTER_ENABLED
    if (S.plan.bundle.main) return 1;
#endif // TPOW_CLUSTER_ENABLED
    return kBundle;
}

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full>
int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock, bool chain=false, bool prepared=false,
                     bool carry_in=false, bool carry_out=false) {
    const unsigned off = unsigned(g) * (kRows / 16);
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_CLUSTER_ENABLED
    if constexpr (Full) {
        if (S.plan.distributed && prepared) {
            if (wait_weights && g == 0) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
            return run_dsm(buf, off, true);
        }
    }
#endif // TPOW_CLUSTER_ENABLED
    const bool early = Full && prepared && bool(S.plan.early);
    const bool compact = early && S.plan.compact;
#if TPOW_EMBED_V4
    if (early) {
        // Prime only the first 22 of 1,056 row tiles. L2 generates
        // all later L0 tiles on the same blocks that consume them.
        const bool direct = S.plan.early.main == expand_rows || S.plan.early.main == stem_main;
        const unsigned primed = direct ? 8u : 22u;
        raw_embed<true><<<primed * 8, 384, kPrimeSmem, S.stream>>>(
            S.raw[buf] + size_t(g) * kRows * 64, S.w0_packed, S.b0_packed, S.act[compact ? 1 : 0]);
        CK(cudaGetLastError());
    } else if (!chain || (g == 0 && !carry_in)) {
        if (prepared && !chain) {
            raw_embed<false><<<132, 384, kRawSmem, S.stream>>>(S.raw[buf] + size_t(g) * kRows * 64,
                                                        S.w0_packed, S.b0_packed, S.act[0]);
            CK(cudaGetLastError());
        } else if (S.embed_op[buf].run(S.stream, g * kRows, steps * kRowsPerStep,
                                      chain && !prepared ? S.future : nullptr) != 0) return -1;
    }
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
#if TPOW_CLUSTER_ENABLED
    if constexpr (Full) {
        if (S.plan.distributed) {
            if (wait_weights && g == 0) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
            return run_dsm(buf, off, false);
        }
    }
#endif // TPOW_CLUSTER_ENABLED
    // With lookahead, successive grid inputs alternate between two
    // disjoint spans. A fused pair uses only its own span and its ring.
    const bool paired = early ? !compact : (Full && bool(S.plan.pair));
    int8_t* current = (chain && (g & 1)) ? S.next.out : S.act[0];
    const bool supply = Full && chain && (g + 1 < kBundle || carry_out);
    const bool finish_pair = Full && !supply && bool(S.plan.tail_pair);
    for (int j = 0; j < 4; j += ((paired && j == 0) || (finish_pair && j == 2)) ? 2 : 1) {
        // The middle and side streams cover disjoint rows 896..1055.
        // They run a single product followed by the ordinary in-place pair.
        const bool wave = Full && j == 1 && bool(S.plan.wave);
        const bool fuse = (paired && j == 0) || (finish_pair && j == 2);
        const bool head = j == 3 || (finish_pair && j == 2);
        const bool produce = supply && j == 2;
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (fuse) CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 2], 0));
            if (wave) {
                CK(cudaStreamWaitEvent(S.stream, S.w_ready[3], 0));
                CK(cudaStreamWaitEvent(S.stream, S.w_ready[4], 0));
            }
            if (head || wave) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }

        CK(cudaEventRecord(S.input_ready, S.stream));
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
#endif
        const int8_t* input = fuse || (compact && j == 0) ? nullptr : ((j & 1) ? S.act[1] : current);
        // The ring after S.act[0] aliases the first tile rows of S.act[1].
        // Edge launches can get ahead of the main grid's last read. A wave
        // never runs lookahead, so it has exclusive use of S.next.out.
        int8_t* y = wave ? S.next.out : (fuse || (j & 1)) ? current : S.act[1];
        uint32_t* part = S.part[buf] + size_t(off) * 512u;
        NextGrid feed{};
        Kernels choice = head ? standard_kernels<Full, Kind::Projection>(S.use_cluster16)
                              : standard_kernels<Full, Kind::Regular>(S.use_cluster16);
        if constexpr (Full) {
            if (produce) {
                choice = S.plan.forward;
                feed = S.next;
                feed.input = (prepared ? S.raw[buf] : S.future) + size_t(g) * kRows * 64;
                feed.out = (g & 1) ? S.act[0] : S.next.out;
            } else if (early && j == 0) {
                choice = S.plan.early;
                feed = S.next;
                feed.input = S.raw[buf] + size_t(g) * kRows * 64;
            } else if (wave) {
                choice = S.plan.wave;
            } else if (fuse) {
                choice = head ? S.plan.tail_pair : S.plan.pair;
            } else if (head) {
                if (S.plan.projection) choice = S.plan.projection;
            } else if (S.plan.product) {
                choice = S.plan.product;
            }
        }

        cudaLaunchAttribute attr{};
        attr.id = cudaLaunchAttributeLaunchCompletionEvent;
        attr.val.launchCompletionEvent.event = S.launched;
        cudaLaunchConfig_t cfg{};
        cfg.gridDim = kMainBlocks;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = choice.shared;
        cfg.stream = S.stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;
        const int8_t* main_weight = S.layers[j + 1].w;
#if TPOW_PANEL_SEARCH
        if constexpr (Full) {
            if (head ? bool(S.plan.projection) : bool(S.plan.product))
                main_weight = S.raw_w + j * panels384::plane;
        }
#endif
        CK(cudaLaunchKernelEx(&cfg, choice.main, input, main_weight, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, steps, feed));
#if TPOW_SIDE_TOPO == 2
        // Admit 2x4 into GPC 7 before 6x(1x2) claims remaining pairs (prevents GPC-7 fragmentation).
        CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
        cudaLaunchAttribute mattr{};
        mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
        mattr.val.launchCompletionEvent.event = S.mid_launched;
        cudaLaunchConfig_t mcfg{};
        mcfg.gridDim = kMidBlocks;
        mcfg.blockDim = 384;
        mcfg.dynamicSmemBytes = choice.shared;
        mcfg.stream = S.side_mid;
        mcfg.attrs = &mattr;
        mcfg.numAttrs = 1;
        CK(cudaLaunchKernelEx(&mcfg, choice.mid, input, S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, steps, feed));
        // Capture the first admission before the next launch records it again.
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
        if (wave) {
            // Give the eight-block tail its launch opportunity before
            // the side pairs can fragment the remaining cluster capacity.
            mcfg.dynamicSmemBytes = S.plan.tail_pair.shared;
            CK(cudaLaunchKernelEx(&mcfg, S.plan.tail_pair.mid, static_cast<const int8_t*>(nullptr),
                                  S.layers[3].w, S.layers[3].b, y, (const uint2*)S.w5p, part, steps, NextGrid{}));
        }
        CK(cudaEventRecord(S.mid_done, S.side_mid));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        choice.side<<<kSideBlocks, 384, choice.shared, S.side>>>(
            input, S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, steps, feed);
        CK(cudaGetLastError());
        if (wave) {
#if TPOW_SIDE_TOPO == 2
            CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#endif
            S.plan.tail_pair.side<<<kSideBlocks, 384, S.plan.tail_pair.shared, S.side>>>(
                nullptr, S.layers[3].w, S.layers[3].b, y, S.w5p, part, steps, NextGrid{});
            CK(cudaGetLastError());
        }
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
        if (wave) break;
    }
    return 0;
}

int run_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock, bool chain=false, bool prepared=false,
                     bool carry_in=false, bool carry_out=false) {
    return steps==kTilesPerBlock ? specialized_grid<true>(buf,g,wait_weights,kTilesPerBlock,chain,prepared,carry_in,carry_out)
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
    bool ok = run_grid(buf, g, false, kTilesPerBlock, bool(S.plan.forward), S.plan.raw(), S.carry, S.carry) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.grid_graph[buf][g];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    // Graphs bake in the finalized kernel plan, the embedding descriptor and
    // reduction addresses. Each buffer and grid index has its own graph.
    for (int buf = 0; buf < kBuffers; ++buf) {
        for (int g = 0; g < prepared_grid_count(); ++g) {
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

// A GPU can also stage a full SW64 input for the smaller rings.
// The raw counters are never generated for padding or a following
// bundle that extends past the requested range.
__global__ void __launch_bounds__(256)
raw_blocks(tpow::PrgMidstate info, uint64_t counter, int8_t* out, unsigned blocks) {
    const unsigned i = blockIdx.x * 256 + threadIdx.x;
    if (i >= blocks) return;
    uint32_t words[8];
    tpow::prg_block_mid(info, counter + i, words);
    #pragma unroll
    for (auto& word : words) word = tpow::bswap32(word);
    const unsigned pos = (32 * i) ^ ((4 * i) & 48);
    *reinterpret_cast<uint4*>(out + pos) = make_uint4(words[0], words[1], words[2], words[3]);
    *reinterpret_cast<uint4*>(out + (pos ^ 16u)) = make_uint4(words[4], words[5], words[6], words[7]);
}

int prepare_raw(const SeedWords& sw, uint64_t first, unsigned units, int buf, cudaStream_t st) {
    const unsigned blocks = units * 32u;
    raw_blocks<<<(blocks + 255) / 256, 256, 0, st>>>(
        tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32u, S.raw[buf], blocks);
    CK(cudaGetLastError());
    return 0;
}

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st, bool successor=false, bool another_full=false, const uint8_t* staged=nullptr) {
    // Only generate counters for valid units, even at the 2^59 boundary.
    // Extra rows reduce into private partials that the digest kernel skips.
#if TPOW_EMBED_V4
    tpow_embed_v4::init_input<<<1, 1, 0, st>>>(
        reinterpret_cast<tpow_embed_v4::EmbedInput*>(S.x0[buf]),
        tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32u, valid * 32u);
    CK(cudaGetLastError());
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    // A final grid reduces only complete groups of steps. A late AMX
    // suffix can shorten the launch, but can never increase this prefix.
    constexpr unsigned grain = TPOW_EMBED_V4 ? kUnitsPerGroup : kRows / 16;
    const unsigned padded = (valid + grain - 1) / grain * grain;
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    if (successor && S.plan.device_input && valid == kBatchUnits) {
        if (prepare_raw(sw, first, valid, buf, st)) return -1;
    } else if (successor && S.plan.cpu_input && valid == kBatchUnits) {
        // A chained bundle receives its first embedding from the prior
        // one. Its raw inputs therefore start at g=1. The final complete
        // bundle has no successor to supply and stops after g=3.
        constexpr unsigned grid = kRows / 16;
        const unsigned skip = S.plan.forward ? grid : 0;
        const unsigned count = valid - skip + ((S.carry && another_full) ? grid : 0);
        if (!staged) {
            // Only startup validation generates raw inputs synchronously.
            raw_input::fill(tpow::make_prg_midstate(sw, tpow::STREAM_X), (first + skip) * 32u,
                            S.host_raw[buf], count * 32u);
            staged = S.host_raw[buf];
        }
        CK(cudaMemcpyAsync(S.raw[buf], staged, size_t(count) * 1024, cudaMemcpyHostToDevice, st));
    }
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf, unsigned valid, bool wait_weights, bool carry_in=false, bool carry_out=false, bool available=true) {
    // With a fixed plan the auxiliary stream can fill the very first
    // raw buffer during model generation. The first launch still waits for
    // all required model events. Partial bundles stay on the ordinary input.
    const bool prepared = available && (!wait_weights || (TPOW_RESIDENT_LAYERS && S.plan.device_input)) &&
                          S.plan.raw() && valid == kBatchUnits;
    const bool chain = bool(S.plan.forward) && valid == kBatchUnits && (!S.plan.raw() || prepared);
    for (int g = 0; unsigned(g) * (kRows / 16) < valid; ++g) {
        if (prepared && g == prepared_grid_count()) break;
        const unsigned left=valid-unsigned(g)*(kRows/16);
        if (left<kRows/16 && TPOW_EMBED_V4) {
            const unsigned groups = (left + kUnitsPerGroup - 1) / kUnitsPerGroup;
            if (run_grid(buf, g, wait_weights, kStepGroup * groups)) return -1;
            continue;
        }
#if TPOW_GRID_GRAPHS
        // A short final bundle must not replay a graph that prepares a successor.
        // The first grid of the first batch also consumes the model events.
        const bool compatible = (g != 0 || carry_in == S.carry) &&
                                (g + 1 < kBundle || carry_out == S.carry);
        if (compatible && S.has_grid_graphs && chain == bool(S.plan.forward) &&
            prepared == S.plan.raw() && !(wait_weights && g == 0)) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g, wait_weights, kTilesPerBlock, chain, prepared, carry_in, carry_out)) return -1;
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, cudaStream_t st, int source=-1) {
    const auto* part = S.part[source < 0 ? slot % kBuffers : source];
    if (S.hash.units) {
        const auto shape = S.hash;
        tiled_digest<<<(valid + shape.units - 1) / shape.units, shape.threads,
                       shape.units * 132 * sizeof(uint32_t), st>>>(
            dmid, first, valid, part, S.layers[5].b, S.hdig[slot], shape.units);
    } else {
        head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
            dmid, first, valid, part, S.layers[5].b, S.hdig[slot]);
    }
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.done[slot], st));
    return 0;
}

// The previous candidate may have written the correct bytes. Replace
// the entire comparison range so an omitted store cannot pass by reuse.
void invalidate_test_output(unsigned units) {
    for (size_t i = 0; i < size_t(units) * 16; ++i)
        S.hdig[1][i] = uint8_t(~S.hdig[0][i]);
}

// Reserve most of the initialization allowance for mandatory setup,
// stream joins and the two final graph checks. A long optional search
// never justifies selecting an incompletely verified plan.
using InitClock = std::chrono::steady_clock;
InitClock::time_point probe_end;
bool can_probe() {
    return InitClock::now() < probe_end;
}

// Only verified candidates enter the timed rounds. Traverse the list
// in both directions and rotate its starting point in each round.
template<typename Choice, size_t Capacity, typename Measure>
int compare_plans(Choice& current, const Choice (&choices)[Capacity], unsigned count,
                  bool whole_grid, Measure measure) {
    current = choices[0];
    if (count < 2) return 0;
    cudaEvent_t begin, end;
    CK(cudaEventCreate(&begin));
    CK(cudaEventCreateWithFlags(&end, cudaEventBlockingSync));
    float ratios[Capacity][3]{};
    unsigned candidates[Capacity]{};
    for (unsigned j = 0; j < count; ++j) candidates[j] = j;
    for (unsigned r = 0; r < 3 && count > 1; ++r) {
        float total[Capacity]{};
        for (unsigned i = 0; i < 2 * count; ++i) {
            if (whole_grid && !can_probe()) {
                count = 1;
                break;
            }
            unsigned idx = (r + (i < count ? i : 2 * count - 1 - i)) % count;
            unsigned p = candidates[idx];
            current = choices[p];
            if (measure(begin)) return -1;
            CK(cudaEventRecord(end, S.stream));
            CK(cudaEventSynchronize(end));
            float ms = 0;
            CK(cudaEventElapsedTime(&ms, begin, end));
            total[p] += ms;
        }
        if (count < 2) break;
        for (unsigned j = 1; j < count; ++j) {
            const unsigned p = candidates[j];
            const float ratio = total[0] > 0 ? total[p] / total[0] : 0;
            ratios[p][r] = ratio > 0 && std::isfinite(ratio) ? ratio : 1.0f;
        }
        if (whole_grid && !r) {
            // Always retain the incumbent. Spend the two confirmation
            // rounds on at most two challengers within 0.5% of its time.
            unsigned first = 0, second = 0;
            for (unsigned p = 1; p < count; ++p) {
                if (ratios[p][0] > 1.005f) continue;
                if (!first || ratios[p][0] < ratios[first][0]) {
                    second = first;
                    first = p;
                } else if (!second || ratios[p][0] < ratios[second][0]) {
                    second = p;
                }
            }
            if (second && second < first) std::swap(first, second);
            count = 1;
            if (first) candidates[count++] = first;
            if (second) candidates[count++] = second;
        }
    }
    CK(cudaEventDestroy(begin));
    CK(cudaEventDestroy(end));
    current = choices[0];
    if (count < 2) return 0;

    // Pool within-plan variation, keeping differences between the
    // plans out of the noise estimate. Isolated digests keep their
    // original 1% median threshold and the full set of launch shapes.
    float limit = 0.99f;
    if (whole_grid) {
        float sum = 0;
        for (unsigned j = 1; j < count; ++j) {
            const auto* v = ratios[candidates[j]];
            const float mean = (v[0] + v[1] + v[2]) / 3;
            for (int r = 0; r < 3; ++r) sum += (v[r] - mean) * (v[r] - mean);
        }
        const float noise = std::sqrt(sum / (2 * (count - 1)));
        limit = 1.0f - std::max(0.002f, 1.3f * noise);
    }
    for (unsigned j = 1; j < count; ++j) {
        const unsigned p = candidates[j];
        std::sort(ratios[p], ratios[p] + 3);
        if (ratios[p][1] < limit && (!whole_grid || ratios[p][2] < 1.0f)) {
            current = choices[p];
            limit = ratios[p][1];
        }
    }
    return 0;
}

#if TPOW_AUX_OVERLAP
// Each block handles a tunable number of messages. One unchanged
// 128-vector position per producer makes a single bias read sufficient.
// The original 512-thread kernel with a shared bias remains the control.
int choose_digest(const DigestMidstate& dmid) {
    constexpr unsigned full = kBatchUnits;
    // The full reference remains in slot zero across all comparisons.
    // Reject a stale partial buffer if graph validation fell back.
    invalidate_test_output(full);
    if (digest_batch(dmid, 0, full, 1, S.stream, 0)) return -1;
    CK(cudaStreamSynchronize(S.stream));
    if (std::memcmp(S.hdig[0], S.hdig[1], full * 16)) return 0;

    constexpr DigestShape options[] = {
        {128,16}, {128,32}, {128,64}, {256,32}, {256,64}, {512,64},
        {256,96}, {384,96}, {512,128}, {384,192}, {384,384}
    };
    constexpr unsigned capacity = 1 + sizeof(options) / sizeof(options[0]);
    unsigned maximum = 64;
    for (unsigned limit : {384u, 192u, 128u, 96u}) {
        if (cudaFuncSetAttribute(tiled_digest, cudaFuncAttributeMaxDynamicSharedMemorySize,
                                 limit * 132 * sizeof(uint32_t)) == cudaSuccess) {
            maximum = limit;
            break;
        }
        (void)cudaGetLastError();
    }
    DigestShape ranked[capacity]{};
    unsigned n = 1;
    for (auto shape : options) {
        if (shape.units > maximum) continue;
        int blocks = 0;
        if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&blocks, tiled_digest, shape.threads,
                                                         shape.units * 132 * sizeof(uint32_t))
                != cudaSuccess || !blocks) {
            (void)cudaGetLastError();
            continue;
        }
        S.hash = shape;
        invalidate_test_output(full);
        if (digest_batch(dmid, 0, full, 1, S.stream, 0)) return -1;
        CK(cudaStreamSynchronize(S.stream));
        if (!std::memcmp(S.hdig[0], S.hdig[1], full * 16)) ranked[n++] = shape;
    }
    return compare_plans(S.hash, ranked, n, false, [&](cudaEvent_t begin) {
        CK(cudaEventRecord(begin, S.stream));
        for (int repeat = 0; repeat < 2; ++repeat)
            if (digest_batch(dmid, 0, full, 1, S.stream, 0)) return -1;
        return 0;
    });
}
#endif

#if TPOW_GRID_GRAPHS
// Validate the full captured sequence for both device buffers. The first
// pinned digest buffer stays untouched as the independent reference.
int check_grid_graphs(const SeedWords& sw, const DigestMidstate& dmid) {
    if (!S.has_grid_graphs) return 0;
    for (int buf = 0; buf < kBuffers; ++buf) {
        invalidate_test_output(kBatchUnits);
        if (prepare_batch(sw, 0, kBatchUnits, buf, S.stream, true)) return -1;
#if TPOW_EMBED_V4
        if (S.carry) {
            // Complete the ring with the first grid of this dummy
            // model and prime the input that a predecessor would leave.
            constexpr unsigned units = kRows / 16;
            constexpr size_t bytes = size_t(units) * 1024;
            raw_input::fill(tpow::make_prg_midstate(sw, tpow::STREAM_X), 0,
                            S.host_raw[2], units * 32u);
            CK(cudaMemcpyAsync(S.raw[buf] + 3 * bytes, S.host_raw[2], bytes,
                               cudaMemcpyHostToDevice, S.stream));
            if (S.embed_op[buf].run(S.stream, 0, kRows) != 0) return -1;
        }
#endif
        bool ok = true;
        for (int g = 0; g < prepared_grid_count(); ++g) {
            if (cudaGraphLaunch(S.grid_graph[buf][g], S.stream) != cudaSuccess) {
                (void)cudaGetLastError();
                ok = false;
                break;
            }
        }
        if (ok && digest_batch(dmid, 0, kBatchUnits, 1, S.stream, buf)) return -1;
        CK(cudaStreamSynchronize(S.stream));
        if (!ok || std::memcmp(S.hdig[0], S.hdig[1], kBatchUnits * 16)) {
            destroy_grid_graphs();
            break;
        }
    }
    return 0;
}
#endif

#if TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_EMBED_V4
#if TPOW_PANEL_SEARCH
// Change the main grid only. The middle and side kernels and the amount
// of dynamic shared memory are the ordinary launch configuration.
template<unsigned Slots, bool Head>
Kernels configure_panel() {
    auto f = standard_kernels<true, Head ? Kind::Projection : Kind::Regular>(true);
    f.main = panels384::hidden<Slots, Head>;
    cudaFuncAttributes info{};
    bool ok = cudaFuncSetAttribute(f.main, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
              cudaFuncSetAttribute(f.main, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
              cudaFuncGetAttributes(&info, f.main) == cudaSuccess && info.localSizeBytes == 0;
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeClusterDimension;
    attr.val.clusterDim = {16, 1, 1};
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    int count = 0;
    ok = ok && cudaOccupancyMaxActiveClusters(&count, f.main, &cfg) == cudaSuccess &&
         count >= int(kMainBlocks / 16);
    (void)cudaGetLastError();
    return ok ? f : Kernels{};
}
#else
// Attribute errors on optional kernels leave the normal implementation
// available. Refuse a main grid that cannot admit all seven clusters.
template<Kind K, int M = 2, int N = 8, bool Local = false, bool Narrow = false>
Kernels configure() {
    constexpr unsigned bytes = K == Kind::Seed ? kSeedSmem : kSmem;
    constexpr Kind side = K == Kind::Registers ? Kind::Projection : K;
    Kernels f{};
    f.mid = hidden<true, 2, 4, K>;
    f.side = hidden<true, 1, 2, side>;
    f.shared = bytes;
    static_assert(!Narrow || (Local && K == Kind::Compact));
    if constexpr ((K == Kind::Edge || Narrow) &&
                  (TPOW_X_SWIZZLE != 64 || TPOW_W_SWIZZLE != 32)) return {};
    if constexpr (K == Kind::Edge) {
        static_assert(!Local && M == 2 && N == 8);
        if constexpr (!TPOW_HEAD_WGMMA) return {};
        f.main = wave_main<3, true>;
    } else if constexpr (Local) {
        static_assert(M == 2 && N == 8);
        static_assert(K == Kind::Pair || K == Kind::TailPair || K == Kind::Compact);
        if constexpr (K == Kind::TailPair && !TPOW_HEAD_WGMMA) return {};
        if constexpr (K == Kind::Compact) f.main = Narrow ? stem_main : expand_rows;
        else f.main = strip_pair<K == Kind::TailPair>;
    } else {
        f.main = hidden<true, M, N, K>;
    }
    bool ok = cudaFuncSetAttribute(f.main, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess;
    for (auto k : {f.main, f.mid, f.side}) {
        if (cudaFuncSetAttribute(k, cudaFuncAttributeMaxDynamicSharedMemorySize, bytes) != cudaSuccess)
            ok = false;
    }
    if constexpr (K == Kind::Dedicated) {
        // setmaxnreg redistributes the launch allocation. The requested
        // 40 + 2 * 232 registers require an average allocation of 168.
        for (auto k : {f.main, f.mid, f.side}) {
            cudaFuncAttributes info{};
            if (cudaFuncGetAttributes(&info, k) != cudaSuccess || info.numRegs < 168)
                ok = false;
        }
    }
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeClusterDimension;
    attr.val.clusterDim = {16, 1, 1};
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = bytes;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    int count = 0;
    ok = ok && cudaOccupancyMaxActiveClusters(&count, f.main, &cfg) == cudaSuccess &&
               count >= int(kMainBlocks / 16);
    (void)cudaGetLastError();
    return ok ? f : Kernels{};
}

#endif

#if TPOW_RESIDENT_LAYERS
// Never substitute the control for a different full-bundle schedule after
// timing or a failed check. Exercise both input layouts before capture.
int install_resident(const SeedWords& sw, const DigestMidstate& dmid) {
    if (!S.use_cluster16) return -1;
    Plan chosen{};
    chosen.device_input = true;
#if TPOW_RESIDENT_LAYERS == 3
    chosen.compact = true;
    chosen.early = configure<Kind::Compact, 2, 8, true, true>();
    chosen.wave = configure<Kind::Edge>();
    chosen.tail_pair = configure<Kind::TailPair>();
    if (!chosen.early || !chosen.wave || !chosen.tail_pair || !S.next.out) return -1;
#else
    if (!S.dsm_available) return -1;
    chosen.distributed = 2;
    chosen.assignment = 0;
    chosen.bundle = tpow_dsm::equal_bundle;
#endif
    for (auto& slot : S.raw) {
        CK(cudaMalloc(&slot, size_t(kBatchUnits) * 1024));
    }
    S.plan = chosen;
    for (bool prepared : {false, true}) {
        invalidate_test_output(kBatchUnits);
        if (prepare_batch(sw, 0, kBatchUnits, 1, S.stream, prepared) ||
            run_grids(1, kBatchUnits, false, false, false, prepared) ||
            digest_batch(dmid, 0, kBatchUnits, 1, S.stream)) return -1;
        CK(cudaStreamSynchronize(S.stream));
        if (std::memcmp(S.hdig[0], S.hdig[1], kBatchUnits * 16)) return -1;
    }
    return 0;
}
#else
// Filter out candidates that disagree with the original on the disposable
// model. The same bytes must also match for each chosen combination.
// Compare mirrored runs in alternating orders to limit clock drift.
template<size_t Capacity>
int choose(const SeedWords& sw, const DigestMidstate& dmid, Plan (&plans)[Capacity],
           unsigned count, unsigned units) {
    if (count < 2) return 0;
    unsigned accepted = 1;
    for (unsigned i = 1; i < count; ++i) {
        S.plan = plans[i];
        // A prepared plan also runs ordinary grids on the first
        // bundle, short bundles and when an upload is unavailable.
        // Screen both routes before allowing a timing comparison.
        const unsigned routes = S.plan.raw() && units == kBatchUnits ? 2 : 1;
        bool same = true;
        for (unsigned route = 0; route < routes && same; ++route) {
            if (!can_probe()) {
                S.plan = plans[0];
                return 0;
            }
            const bool available = route == 0;
            invalidate_test_output(units);
            if (prepare_batch(sw, 0, units, 1, S.stream, available) ||
                run_grids(1, units, false, false, false, available) ||
                digest_batch(dmid, 0, units, 1, S.stream)) return -1;
            CK(cudaStreamSynchronize(S.stream));
            same = std::memcmp(S.hdig[0], S.hdig[1], units * 16) == 0;
        }
        if (same) plans[accepted++] = S.plan;
    }
    S.plan = plans[0];
    if (accepted == 1) return 0;
    // Keep distinct calibration buffers for g0..3 and g1..3,g0.
    // The full unshifted upload is in slot zero from the CPU speed probe.
    // Prepare the carry boundary once even if the last verifier rejected
    // a candidate. Never time a shifted input as an unshifted one.
    bool has_chain = false;
    for (unsigned p = 1; p < accepted; ++p)
        has_chain |= plans[p].cpu_input && bool(plans[p].forward);
    if (has_chain) {
        constexpr size_t grid_bytes = size_t(kRows) * 64;
        CK(cudaMemcpyAsync(S.raw[1], S.raw[0] + grid_bytes, 3 * grid_bytes,
                           cudaMemcpyDeviceToDevice, S.stream));
        CK(cudaMemcpyAsync(S.raw[1] + 3 * grid_bytes, S.raw[0], grid_bytes,
                           cudaMemcpyDeviceToDevice, S.stream));
    }
    return compare_plans(S.plan, plans, accepted, true, [&](cudaEvent_t begin) {
        const bool bridge = S.plan.cpu_input && bool(S.plan.forward);
        const int slot = S.plan.cpu_input && !bridge ? 0 : 1;
        CK(cudaMemsetAsync(S.part[slot], 0, size_t(units) * 2048, S.stream));
        // Start the chain from the correct grid-zero image. The
        // measured work then produces a fresh image for its successor.
        if (bridge && S.embed_op[1].run(S.stream, 0, kRows) != 0) return -1;
        CK(cudaEventRecord(begin, S.stream));
        // Include the device SHA work when comparing with an
        // embedding that derives its inputs in the same kernel.
        if (S.plan.device_input && prepare_raw(sw, 0, units, slot, S.stream)) return -1;
        if (run_grids(slot, units, false, bridge, bridge)) return -1;
        return 0;
    });
}
#endif // TPOW_RESIDENT_LAYERS
#endif

#if !TPOW_RESIDENT_LAYERS && TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_EMBED_V4
#if TPOW_PANEL_SEARCH
// Each pair of alternatives isolates the cost of projecting two row
// halves. Always screen and compare complete bundles with the control.
template<unsigned Slots>
void append_panel(Plan (&plans)[5], unsigned& n) {
    Plan p{};
    p.product = configure_panel<Slots, false>();
    if (!p.product) return;
    plans[n++] = p;
    p.projection = configure_panel<Slots, true>();
    if (p.projection) plans[n++] = p;
}

int try_panel_shapes(const SeedWords& sw, const DigestMidstate& dmid) {
    if (!can_probe()) return 0;
    Plan plans[5] = {S.plan};
    unsigned n = 1;
    append_panel<2>(plans, n);
    append_panel<3>(plans, n);
    return choose(sw, dmid, plans, n, kBatchUnits);
}
#else
#if TPOW_CLUSTER_ENABLED
// Sample a single equal-work grid from the disposable prepared input.
// This is only a shortlist. A fitted candidate still has to verify a
// full prepared bundle, verify its fallback and win repeated timings.
int fit_prepared(const DigestMidstate& dmid, Plan& candidate, double& cost) {
    cost = 0;
    constexpr unsigned units = kRows / 16;
    static_assert(kBundle == 4 && tpow_dsm::bundle_rows == kBatchUnits * 16);
    struct Probe {
        cudaEvent_t event[4]{};
        ~Probe() {
            for (auto e : event)
                if (e) (void)cudaEventDestroy(e);
        }
    } probe;
    for (auto& ev : probe.event) {
        if (cudaEventCreate(&ev) != cudaSuccess) {
            (void)cudaGetLastError();
            return 0;
        }
    }
    const Plan saved = S.plan;
    S.plan = candidate;
    S.plan.assignment = 0;
    S.plan.bundle = {};
    invalidate_test_output(units);
    CK(cudaMemsetAsync(S.part[1], 0, size_t(units) * 2048, S.stream));
    if (run_dsm(1, 0, true, probe.event) ||
        digest_batch(dmid, 0, units, 1, S.stream)) return -1;
    S.plan = saved;
    CK(cudaStreamSynchronize(S.stream));
    if (std::memcmp(S.hdig[0], S.hdig[1], units * 16)) return 0;
    float elapsed[3]{};
    for (int i = 0; i < 3; ++i) {
        if (cudaEventElapsedTime(&elapsed[i], probe.event[0], probe.event[i + 1]) != cudaSuccess ||
            !(elapsed[i] > 0) || !std::isfinite(elapsed[i])) {
            (void)cudaGetLastError();
            return 0;
        }
    }
    const auto work = tpow_dsm::fit_bundle(elapsed[0], elapsed[1], elapsed[2]);
    if (tpow_dsm::covers_bundle(work)) {
        candidate.bundle = work;
        cost = tpow_dsm::bundle_cost(work, elapsed[0], elapsed[1], elapsed[2]);
    }
    return 0;
}
#endif // TPOW_CLUSTER_ENABLED

// Compare complete paths once. Do not separately optimize products,
// projections, pairs and tails before comparing the fused candidates.
int try_prepared_inputs(const SeedWords& sw, const DigestMidstate& dmid) {
    if (!S.future || !can_probe()) return 0;
    Plan plans[5] = {S.plan};
    unsigned n = 1;
    const Plan incumbent = S.plan;
    const size_t bytes = size_t(kBatchUnits) * 1024;
    bool ok = true;
    for (auto& slot : S.raw) {
        if (cudaMalloc(&slot, bytes) != cudaSuccess) {
            (void)cudaGetLastError();
            ok = false;
            break;
        }
    }
    bool host = ok && raw_input::supported() && !amx::supported();
    if (host) {
        for (auto& slot : S.host_raw) {
            if (cudaMallocHost(&slot, bytes) != cudaSuccess) {
                (void)cudaGetLastError();
                host = false;
                break;
            }
        }
    }
    if (host) {
        // Leave headroom for scheduling jitter and the previous upload.
        const auto begin = std::chrono::steady_clock::now();
        raw_input::fill(tpow::make_prg_midstate(sw, tpow::STREAM_X), 0,
                        S.host_raw[0], kBatchUnits * 32u);
        CK(cudaMemcpyAsync(S.raw[0], S.host_raw[0], bytes, cudaMemcpyHostToDevice, S.stream));
        CK(cudaStreamSynchronize(S.stream));
        const auto dt = std::chrono::steady_clock::now() - begin;
        host = std::chrono::duration<double>(dt).count() < 0.065;
    }
    if (auto f = configure<Kind::Forward>()) {
        Plan ahead{};
        ahead.forward = f;
        ahead.cpu_input = host;
        plans[n++] = ahead;
    }
    if (ok && can_probe()) {
#if TPOW_CLUSTER_ENABLED
        if (S.dsm_available) {
            Plan input{};
            input.distributed = 2;
            input.cpu_input = host;
            input.device_input = !host;
            S.plan = input;
            if (prepare_batch(sw, 0, kBatchUnits, 1, S.stream, true)) return -1;
            CK(cudaStreamSynchronize(S.stream));
            S.plan = incumbent;

            // One equal-work grid per sender/order combination. Compare
            // both orders in the same round before changing sender count.
            // Only the best fit can reach the full-bundle verification.
            Plan best{};
            double lowest = 0;
            for (unsigned senders : {2u, 4u, 1u}) {
                for (bool alternate : {false, true}) {
                    if (!can_probe()) break;
                    Plan probe = input;
                    probe.distributed = senders;
                    probe.reflect = alternate;
                    double cost = 0;
                    if (fit_prepared(dmid, probe, cost)) return -1;
                    if (cost > 0 && std::isfinite(cost) && (!lowest || cost < lowest * 0.995)) {
                        lowest = cost;
                        best = probe;
                    }
                }
            }
            if (lowest && can_probe()) plans[n++] = best;
        }
#endif // TPOW_CLUSTER_ENABLED
        if (auto early = configure<Kind::Compact, 2, 8, true>()) {
            Plan short_path{};
            short_path.early = early;
            short_path.compact = true;
            short_path.cpu_input = host;
            short_path.device_input = !host;
            plans[n++] = short_path;
            const auto wave = configure<Kind::Edge>();
            const auto tail = configure<Kind::TailPair>();
            if (wave && tail && S.next.out) {
                Plan chain = short_path;
                if (auto stem = configure<Kind::Compact, 2, 8, true, true>())
                    chain.early = stem;
                chain.wave = wave;
                chain.tail_pair = tail;
                plans[n++] = chain;
            }
        }
    }
    if (choose(sw, dmid, plans, n, kBatchUnits)) return -1;
    if (S.plan.cpu_input && S.plan.forward) {
        // Use a different first unit for the producer bundle. Its fourth
        // raw slice is the first 12,672 units of the reference, which
        // are already available from the SHA capability probe.
        constexpr size_t grid_bytes = size_t(kRows) * 64;
        if (prepare_batch(sw, kBatchUnits, kBatchUnits, 1, S.stream, true)) return -1;
        CK(cudaMemcpyAsync(S.raw[1] + 3 * grid_bytes, S.raw[0], grid_bytes,
                           cudaMemcpyDeviceToDevice, S.stream));
        if (run_grids(1, kBatchUnits, false, false, true)) return -1;
        // The next host overwrite of slot one must follow the first upload.
        CK(cudaStreamSynchronize(S.stream));
        invalidate_test_output(kBatchUnits);
        if (prepare_batch(sw, 0, kBatchUnits, 1, S.stream, true) ||
            run_grids(1, kBatchUnits, false, true, false) ||
            digest_batch(dmid, 0, kBatchUnits, 1, S.stream)) return -1;
        CK(cudaStreamSynchronize(S.stream));
        S.carry = !std::memcmp(S.hdig[0], S.hdig[1], kBatchUnits * 16);
        // A failed bridge also invalidates its steady-state comparison.
        if (!S.carry) S.plan = incumbent;
    }
    if (!S.plan.cpu_input) {
        for (auto& slot : S.host_raw) {
            if (slot) CK(cudaFreeHost(slot));
            slot = nullptr;
        }
    }
    if (!S.plan.raw()) {
        for (auto& slot : S.raw) {
            if (slot) CK(cudaFree(slot));
            slot = nullptr;
        }
    }
    return 0;
}
#endif // TPOW_PANEL_SEARCH
#endif

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    probe_end = InitClock::now() + std::chrono::seconds(5);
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
        // The two products in each pair and all three in the on-chip
        // chain address consecutive weight and bias ranges.
        if (l >= 2 && l <= 4) {
            L.w = S.layers[l - 1].w + 4096 * 4096;
            L.b = S.layers[l - 1].b + 4096;
        } else {
            const unsigned copies = l == 1 ? 4 : 1;
            CK(cudaMalloc(&L.w, size_t(copies) * L.out * L.in));
            CK(cudaMalloc(&L.b, size_t(copies) * L.out * sizeof(uint32_t)));
        }
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.dist,size_t(16)*1024*1024*sizeof(uint8_t)));
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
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
    // Both the regular and compact embedding may need scratch after
    // their result. The latter writes X1 to the second row image.
    CK(cudaMalloc(&S.act[0], size_t(2 * kRows + 72 * 192) * p.d));
    S.act[1] = S.act[0] + size_t(kRows) * p.d;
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
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, Kind::Projection>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN, Kind::Projection>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, Kind::Projection>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    CK(cudaFuncSetAttribute(hidden<true, 2, 4, Kind::Projection>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8, Kind::Projection>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8, Kind::Projection>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, Kind::Projection>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, Kind::Projection>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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

#if TPOW_CLUSTER_ENABLED
    if (S.use_cluster16) {
        auto ready = [](auto f) {
            cudaFuncAttributes info{};
            // Each block redistributes exactly 504 registers per three
            // threads. A lower allocation cannot service it. Avoid compiler spills as well.
            return cudaFuncSetAttribute(f, cudaFuncAttributeMaxDynamicSharedMemorySize,
                                        tpow_dsm::smem) == cudaSuccess &&
                   cudaFuncGetAttributes(&info, f) == cudaSuccess && info.numRegs >= 168 &&
                   info.localSizeBytes == 0;
        };
        auto admits = [&](auto kernel, unsigned blocks, unsigned size) {
            if (size > 8 && cudaFuncSetAttribute(kernel, cudaFuncAttributeNonPortableClusterSizeAllowed,
                                                 1) != cudaSuccess) return false;
            cudaLaunchConfig_t cfg{};
            cfg.gridDim = blocks;
            cfg.blockDim = 384;
            cfg.dynamicSmemBytes = tpow_dsm::smem;
            cudaLaunchAttribute shape{};
            shape.id = cudaLaunchAttributeClusterDimension;
            shape.val.clusterDim = {size, 1, 1};
            cfg.attrs = &shape;
            cfg.numAttrs = 1;
            int available = 0;
            return ready(kernel) &&
                   cudaOccupancyMaxActiveClusters(&available, kernel, &cfg) == cudaSuccess &&
                   available >= int(blocks / size);
        };
        S.dsm_available = admits(tpow_dsm::cluster_gemm<4>, kMainBlocks, 16) &&
                          admits(tpow_dsm::cluster_gemm<2>, kMidBlocks, 8) &&
                          admits(tpow_dsm::edge::side_gemm, kSideBlocks, 2);
        (void)cudaGetLastError();
        if (S.dsm_available) {
            constexpr size_t plane = size_t(4096) * 4096;
            // Keep the existing model available if the optional pack cannot fit.
            if (cudaMalloc(&S.dsm.w[0], 4 * plane) != cudaSuccess) {
                (void)cudaGetLastError();
                S.dsm_available = false;
            } else {
                for (unsigned j = 0; j < 4; ++j) {
                    S.dsm.w[j] = S.dsm.w[0] + j * plane;
                    S.dsm.b[j] = S.layers[j + 1].b;
                }
            }
        }
    }
#endif // TPOW_CLUSTER_ENABLED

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
#if TPOW_RESIDENT_LAYERS
    // The local three-layer path uses a separate ring for its two edge
    // streams. The four-layer path only needs packed input parameters.
#if TPOW_RESIDENT_LAYERS == 3
    CK(cudaMalloc(&S.next.out, size_t(kRows + 36 * 192) * 4096));
#endif
    CK(cudaMalloc(&S.w0_packed, 4096u * 64));
    CK(cudaMalloc(&S.b0_packed, 4096u * sizeof(uint32_t)));
    S.next.weights = S.w0_packed;
    S.next.bias = S.b0_packed;
#elif !TPOW_PANEL_SEARCH && TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_EMBED_V4
    auto producer = tpow_embed_v4::embed_panel_v4_kernel<2, 0u, true>;
    const bool try_forward = S.use_cluster16 &&
        cudaFuncSetAttribute(producer, cudaFuncAttributeMaxDynamicSharedMemorySize,
                             tpow_embed_v4::embed_panel_v4_smem_bytes<2>()) == cudaSuccess;
    (void)cudaGetLastError();
    if (try_forward) {
        static_assert(kBundle == 4);
        CK(cudaMalloc(&S.next.out, size_t(kRows + 36 * 192) * 4096));
        CK(cudaMalloc(&S.future, size_t(kRows) * 64 * (kBundle - 1)));
        CK(cudaMalloc(&S.w0_packed, 4096u * 64));
        CK(cudaMalloc(&S.b0_packed, 4096u * sizeof(uint32_t)));
        S.next.weights = S.w0_packed;
        S.next.bias = S.b0_packed;
        S.next.input = S.future;
    }
#endif
    if (make_model(sw, S.stream, false)) return -1;
    // Full-bundle reference for independent paths and chained inputs.
    constexpr unsigned warm_units = kBatchUnits;
    static_assert(warm_units >= amx::defaults.big * amx::defaults.batch * amx::threads + amx::drain);
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (prepare_batch(sw, 0, warm_units, buf, S.stream)) return -1;
    }
    if (run_grids(0, warm_units, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, 0, warm_units, 0, S.stream) || run_grids(0, warm_units, false)) return -1;
    }
    if (digest_batch(dmid, 0, warm_units, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_RESIDENT_LAYERS
    if (install_resident(sw, dmid)) return -1;
#elif TPOW_PANEL_SEARCH
    if (S.use_cluster16 && try_panel_shapes(sw, dmid)) return -1;
#elif TPOW_AUX_OVERLAP && TPOW_SIDE_TOPO == 2 && TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE && TPOW_EMBED_V4
    if (S.use_cluster16 && try_prepared_inputs(sw, dmid)) return -1;
#endif
#if TPOW_CLUSTER_ENABLED
    if (S.dsm_available && S.plan.distributed && S.plan.reflect) {
        // Both allocations are exactly four 4096 x 4096 byte planes.
        // Swap their roles once. All subsequent real models generate
        // fresh raw weights and pack only the selected order.
        auto* raw = S.dsm.w[0];
        for (unsigned j = 0; j < 4; ++j) S.dsm.w[j] = S.raw_w + j * 4096u * 4096u;
        S.raw_w = raw;
        S.dsm.reflect = true;
    }
    if (S.dsm_available && !S.plan.distributed) {
        CK(cudaFree(S.dsm.w[0]));
        S.dsm = {};
        S.dsm_available = false;
    }
#endif // TPOW_CLUSTER_ENABLED
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (check_grid_graphs(sw, dmid)) return -1;
#endif
#if TPOW_AUX_OVERLAP
    if (choose_digest(dmid)) return -1;
#endif
    if (!TPOW_RESIDENT_LAYERS && !S.plan.cpu_input && amx::supported()) {
        // The untimed dummy model checks both the packing path and the
        // two-thread arithmetic before either is trusted for a real seed.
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
    const bool first_ready = TPOW_RESIDENT_LAYERS && S.plan.device_input && count(0) == kBatchUnits;
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux, first_ready)) return -1;
#else
    constexpr bool first_ready = false;
#endif
    if (make_model(sw, S.stream, true)) return -1;
    if (assist && prepare_host(sw)) return -1;

    raw_input::Stage input_stage;
    const bool stage = S.plan.cpu_input && !assist && n_units >= 4u * kBatchUnits &&
                       input_stage.start(tpow::make_prg_midstate(sw, tpow::STREAM_X));
    bool available = first_ready, previous = false;
    constexpr unsigned grid = kRows / 16;
    const unsigned skip = S.plan.forward ? grid : 0;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        // A prepared but unlaunched last batch may shrink. Launches that
        // already own GPU output are never shortened retrospectively.
        if (host.running && b<n_batches) {
            const uint64_t left=n_units-b*kBatchUnits;
            if (left<=kBatchUnits+amx::max_units && left<=kBatchUnits+amx::completed()) {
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
            // Receive b+1 at the end of this iteration. Start b+2 now.
            // The first two successors use the GPU as the pipeline fills.
            if (stage && b && b + 2 < n_batches && count(b + 2) == kBatchUnits) {
                const bool more = b + 3 < n_batches && count(b + 3) == kBatchUnits;
                const unsigned n = kBatchUnits - skip + ((S.carry && more) ? grid : 0);
                input_stage.request(b + 2, first + 2u * kBatchUnits + skip, S.host_raw[(b + 2) % 3], n);
            }
            const bool pipeline = S.carry && available && valid == kBatchUnits;
            const bool have_next = b + 1 < n_batches && count(b + 1) == kBatchUnits;
            if (run_grids(buf, valid, b == 0, pipeline && previous, pipeline && have_next, available))
                return -1;
            previous = pipeline && have_next;
            if (assist && !b) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running=true;
            }
#if TPOW_AUX_OVERLAP
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            // FIFO on aux: digest(b-1) -> prepare(b+1) -> digest(b).
            // Publish the next input BEFORE waiting on this bundle's head.
            // This also protects slot reuse without an extra host sync.
            available = have_next && (S.plan.device_input ||
                                      (stage && b >= 2 && input_stage.take(b + 1)));
            if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1,
                    S.aux, available, b + 2 < n_batches && count(b + 2) == kBatchUnits,
                    available && stage ? S.host_raw[(b + 1) % 3] : nullptr)) return -1;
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
            if(host.running) amx::observe(n_units,(pb+1)*kBatchUnits,kBatchUnits,kRows/16);
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
