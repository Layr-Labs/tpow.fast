// Unified Hopper sm_90a TPoW-v1 solver:
// - Base: akki-rock05 b0c27db4 (t=15 HEAD panel-1 warpgroup_wait<1> + L1 cp.async.ca W5 overlap,
//   TPOW_K_UNROLL=4 <=158R, div-free epilogue, sy[][132] vectorized digest, dual-buf S.aux overlap)
// - Schedule: compile-time 4x asymmetric zero-padding mega-grid G=83 (Tm=511 / Ts=508, 2,106 strips,
//   kRows=808,704, 50,544 units/grid, kBundle=1, 0.020% pad, even tail epochs 124/124/130/130)
//   eliminating <1,2> side lag (adapted from f9ab0af1) and -75% of persistent grid drains
// - Embed: 3-WG BM=192 div-free EL=1 inline-PRG embed_panel_v4 (1.5x epilogue/STG rate, size_t safe)
// - Bias & Digest: 0da1bdaa 16x LDS.128 bias preload (!HEAD & HEAD) + ld.global.cs.v4 sy[][132] digest
// - Ordering: high-prio S.stream (<1.2 ms) CALL=0 128x128 cp.async.cg BMMA.168256.AND.POPC +
//   SMEM uint4 transpose -> 64 MiB uint8_t global-4096 N8-Ladder (even+odd+str4 + 4 parallel swap passes)
//   + Batch-0 cudaGraphLaunch + dropped S.input_ready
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
#include "tpow_device.cuh"
#include "schedule.cuh"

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
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
// Single 4x mega-grid (50,544 units) per host emit/SHA batch (kBundle = 1, G = 83 for 2^22 units).
constexpr int kBundle = 1;
constexpr int kBatchUnits = kBundle * int(kGridUnits);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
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

// Pack the high bytes of four 32-bit products into one int8x4 word.
__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = 1376256;

// Epilogue with 0da1bdaa 16x LDS.128 bias packing and div-free act_offset_tile.
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, unsigned row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    int tid = threadIdx.x;
    unsigned r = (Preload ? 0u : row) + unsigned(tid / 32 * 16 + (tid & 31) / 4);
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            uint2 b0, b1;
            if constexpr (Preload) {
                if (g == 0 && m < 2) {
                    b0 = prefetched[2 * m];
                    b1 = prefetched[2 * m + 1];
                } else {
                    const uint4 q = reinterpret_cast<const uint4*>(bias)[(g * 4 + m) * 4 + lane];
                    b0 = make_uint2(q.x, q.y);
                    b1 = make_uint2(q.z, q.w);
                }
            } else {
                b0 = *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * m) * 8 + lane * 2);
                b1 = *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * m + 1) * 8 + lane * 2);
            }
            const uint2 bs[2] = {b0, b1};
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int j = 2 * m + sub;
                const uint2 b = bs[sub];
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    int a = g * 32 + j * 4 + i * 2;
                    v[i][j * 2]     = c[a]     * tpow::Q_MUL + b.x;
                    v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                    if constexpr (Preload) {
                        asm volatile("mov.b32 %0, %1;" : "=r"(next[a])     : "n"(kOffset));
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
            unsigned channel = unsigned(col + g * 64);
            int8_t* dst = y + (Preload
                ? (size_t(act_offset_tile(channel >> 7, row)) + size_t(r) * 128u)
                : size_t(act_offset(channel >> 7, r))) + size_t(i) * 1024u
                          + ((channel % 128u + unsigned(lane) * 16u) ^ ((r & 7u) * 16u));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
__global__ void __launch_bounds__(128) embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                             const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    __shared__ __align__(1024) unsigned char storage[(64 + 256) * 64];
    unsigned base = __cvta_generic_to_shared(storage);
    int tid = threadIdx.x;
    unsigned row = unsigned(blockIdx.x / 16 * 64);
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

static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;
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
    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) x = 0;
    const uint2* wp = w5p + size_t(col / 32) * 128u;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int m = 0; m < 2; ++m) {
            const uint4 q = reinterpret_cast<const uint4*>(bias)[(kc * 2 + m) * 4 + t];
            const uint2 bs[2] = {make_uint2(q.x, q.y), make_uint2(q.z, q.w)};
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int jj = 2 * m + sub;
                const uint2 b = bs[sub];
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
                }
            }
        }
        uint32_t a0 = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        uint32_t a1 = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        uint32_t a2 = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        uint32_t a3 = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
        #pragma unroll
        for (int n = 0; n < 4; ++n)
            mma16832(h + 4 * n, a0, a1, a2, a3, wp[kc * 128 + n * 32 + lane]);
    }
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

// wgmma variant with 0da1bdaa 16x LDS.128 bias loads and overlapped L1 cp.async.ca W5 slice.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    (void)col;
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    [[maybe_unused]] uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int m = 0; m < 2; ++m) {
            const uint4 q = reinterpret_cast<const uint4*>(bias)[(kc * 2 + m) * 4 + t];
            const uint2 bs[2] = {make_uint2(q.x, q.y), make_uint2(q.z, q.w)};
            #pragma unroll
            for (int sub = 0; sub < 2; ++sub) {
                const int jj = 2 * m + sub;
                const uint2 b = bs[sub];
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const int a_idx = kc * 16 + jj * 4 + i * 2;
                    v[i][jj * 2]     = c[a_idx]     * tpow::Q_MUL + b.x;
                    v[i][jj * 2 + 1] = c[a_idx + 1] * tpow::Q_MUL + b.y;
                }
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
#else
    (void)bsm;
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

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
// 6 specializations total (<2,8>, <2,4>, <1,2> x {!HEAD, HEAD}); Mid <2,4> uses gridDim.x < kMainBlocks.
template<int M, int N, bool HEAD = false, bool MID = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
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
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    const unsigned bid = blockIdx.x + (MID ? kMainBlocks : 0u);
    constexpr unsigned n_tiles = (M == 2 && !MID) ? kMainTiles : kSideTiles;

    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < n_tiles) {
            const auto tile = tile_at<M, N>(bid, it);
            const auto tx = transfer<HEAD>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            if (it || t >= kStages) wait_empty(empty + 8 * s, ((it * 16 + t) / kStages + 1) & 1);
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
                const int8_t* input = x + size_t(act_offset_tile(tx.panel, tile.row));
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + size_t(p) * kActStride),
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
                                        "l"(input + size_t(half) * kActStride + offset), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                    }
                }
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                #pragma unroll
                for (unsigned p = r; p < 2; p += M) {
                    const int8_t* src = w + size_t((tx.panel + p) * 4096u + col) * 128u;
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
    };
    issue(0, 0);

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);
    #pragma unroll 1
    for (unsigned iter = 0; iter < n_tiles; ++iter) {
        const auto tile = tile_at<M, N>(bid, iter);
        const int row = int(tile.row * 192u), col = int(tile.col * 256u);
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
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
                    mma(high | (ax + slab + j * 2), high | (bw + slab + j * 2), c, true,
                        std::make_index_sequence<128>{});
                }
                if constexpr (HEAD && TPOW_HEAD_WGMMA) cute::warpgroup_commit_batch();
            }
            if constexpr (!HEAD || !TPOW_HEAD_WGMMA) cute::warpgroup_commit_batch();
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                // b0c27db4: overlap L1-prefetched 8 KiB W5 copy into retired panel-1 A slab with panel-0 WGMMA.
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192u;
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
            if (!HEAD && t == 15) {
                // 0da1bdaa: 2x LDS.128 bias preload overlapped with final K-stage WGMMA.
                const unsigned lane4 = tid & 3u;
                #pragma unroll
                for (int m = 0; m < 2; ++m) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + (m * 4 + lane4) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias[2 * m].x), "=r"(first_bias[2 * m].y),
                                   "=r"(first_bias[2 * m + 1].x), "=r"(first_bias[2 * m + 1].y)
                                 : "r"(src) : "memory");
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
            head_epilogue_wg(c, row, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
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
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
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

// ── Parallel 4-Layer CALL=0 BMMA.AND.POPC Global-4096 N8-Ladder Ordering (<1.2 ms) ──

__device__ __forceinline__ void bmma168256_and(uint32_t acc[4],
                                               uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                                               uint32_t b0, uint32_t b1) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800) && (__CUDA_ARCH__ < 1000)
    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};\n"
                 : "+r"(acc[0]), "+r"(acc[1]), "+r"(acc[2]), "+r"(acc[3])
                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    (void)acc; (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
#endif
}

__global__ void __launch_bounds__(256)
row_popc4_kernel(const uint32_t* __restrict__ raw_w_all, uint16_t* __restrict__ ones_all) {
    const int layer = blockIdx.y;
    const int warp_global = blockIdx.x * 8 + (threadIdx.x >> 5);
    if (warp_global >= 4096) return;
    const int lane = threadIdx.x & 31;
    const uint32_t* row = raw_w_all + (size_t(layer) * 4096u + size_t(warp_global)) * 1024u;
    uint32_t sum = 0;
    #pragma unroll 4
    for (int k = lane; k < 1024; k += 32) sum += uint32_t(__popc(row[k]));
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) sum += __shfl_down_sync(0xffffffffu, sum, off);
    if (lane == 0) ones_all[size_t(layer) * 4096u + size_t(warp_global)] = uint16_t(sum);
}

// Grid: (528, 4), Block: 256. 128x128 upper-triangle cp.async.cg CALL=0 BMMA.AND.POPC ->
// SMEM uint4-transposed 64 MiB uint8_t global-4096 distance matrices (q8 = clamp((d - 15872) >> 1, 0, 255)).
__global__ void __launch_bounds__(256)
bmma_dist4096_u8_kernel(const int8_t* __restrict__ w_raw_all,
                        const uint16_t* __restrict__ popc_all,
                        uint8_t* __restrict__ dist_u8_all) {
    __shared__ __align__(16) union {
        struct {
            uint32_t sA[2][128][20];
            uint32_t sB[2][128][20];
        } ab;
        uint8_t tile[128][144];
    } sm;
    __shared__ uint16_t popA[128], popB[128];

    const uint32_t layer = blockIdx.y;
    const int8_t* w_raw   = w_raw_all   + size_t(layer) * 4096u * 4096u;
    const uint16_t* popc  = popc_all    + size_t(layer) * 4096u;
    uint8_t* dist         = dist_u8_all + size_t(layer) * 4096u * 4096u;

    uint32_t bx = 0u, rem = blockIdx.x;
    while (rem >= 32u - bx) { rem -= 32u - bx; ++bx; }
    const uint32_t by = bx + rem;
    const uint32_t tid = threadIdx.x;
    const uint32_t warp = tid >> 5, lane = tid & 31u;
    const uint32_t warp_r = warp >> 2, warp_c = warp & 3u;
    const uint32_t gid = lane >> 2, t = lane & 3u;

    auto issue_chunk = [&](uint32_t chunk, uint32_t st) {
        const uint32_t lr = tid >> 2;
        const uint32_t lc = (tid & 3u) * 16u;
        const uint32_t woff = (tid & 3u) * 4u;
        #pragma unroll
        for (uint32_t h = 0; h < 2u; ++h) {
            uint32_t row = lr + h * 64u;
            const void* srcA = w_raw + size_t(bx * 128u + row) * 4096u + chunk * 64u + lc;
            const void* srcB = w_raw + size_t(by * 128u + row) * 4096u + chunk * 64u + lc;
            uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ab.sA[st][row][woff]));
            uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ab.sB[st][row][woff]));
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
        }
        asm volatile("cp.async.commit_group;" ::: "memory");
    };

    uint32_t acc[4][4][4]{};
    issue_chunk(0u, 0u);
    for (uint32_t chunk = 0u; chunk < 64u; ++chunk) {
        const uint32_t st = chunk & 1u;
        if (chunk + 1u < 64u) {
            issue_chunk(chunk + 1u, st ^ 1u);
            asm volatile("cp.async.wait_group 1;" ::: "memory");
        } else {
            asm volatile("cp.async.wait_group 0;" ::: "memory");
        }
        __syncthreads();

        #pragma unroll
        for (uint32_t k_step = 0u; k_step < 2u; ++k_step) {
            const uint32_t ko = k_step * 8u;
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800) && (__CUDA_ARCH__ < 1000)
            uint32_t a[4][4], b[4][2];
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m) {
                uint32_t r0 = warp_r * 64u + m * 16u + gid;
                a[m][0] = sm.ab.sA[st][r0][ko + t];
                a[m][1] = sm.ab.sA[st][r0 + 8u][ko + t];
                a[m][2] = sm.ab.sA[st][r0][ko + 4u + t];
                a[m][3] = sm.ab.sA[st][r0 + 8u][ko + 4u + t];
            }
            #pragma unroll
            for (uint32_t n = 0u; n < 4u; ++n) {
                uint32_t c0 = warp_c * 32u + n * 8u + gid;
                b[n][0] = sm.ab.sB[st][c0][ko + t];
                b[n][1] = sm.ab.sB[st][c0][ko + 4u + t];
            }
            #pragma unroll
            for (uint32_t m = 0u; m < 4u; ++m)
                #pragma unroll
                for (uint32_t n = 0u; n < 4u; ++n)
                    bmma168256_and(acc[m][n], a[m][0], a[m][1], a[m][2], a[m][3], b[n][0], b[n][1]);
#else
            // Portable fallback for non-Hopper/Blackwell sm_121a testing (exact same Hamming math).
            for (uint32_t m = 0u; m < 4u; ++m) {
                const uint32_t r0 = warp_r * 64u + m * 16u + gid;
                for (uint32_t n = 0u; n < 4u; ++n) {
                    const uint32_t c0 = warp_c * 32u + n * 8u + t * 2u;
                    for (uint32_t e = 0u; e < 2u; ++e) {
                        for (uint32_t w = 0u; w < 8u; ++w) {
                            const uint32_t bw = sm.ab.sB[st][c0 + e][ko + w];
                            acc[m][n][e]     += uint32_t(__popc(sm.ab.sA[st][r0][ko + w] & bw));
                            acc[m][n][2 + e] += uint32_t(__popc(sm.ab.sA[st][r0 + 8u][ko + w] & bw));
                        }
                    }
                }
            }
#endif
        }
        __syncthreads();
    }

    if (tid < 128u) {
        popA[tid] = popc[bx * 128u + tid];
        popB[tid] = popc[by * 128u + tid];
    }
    __syncthreads();

    auto q8 = [](int d) -> uint8_t {
        int q = (d - 15872) >> 1;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };

    #pragma unroll
    for (uint32_t m = 0u; m < 4u; ++m) {
        const uint32_t r0 = warp_r * 64u + m * 16u + gid;
        const uint32_t r1 = r0 + 8u;
        const int pA0 = int(popA[r0]), pA1 = int(popA[r1]);
        #pragma unroll
        for (uint32_t n = 0u; n < 4u; ++n) {
            const uint32_t c0 = warp_c * 32u + n * 8u + t * 2u;
            const int pB0 = int(popB[c0]), pB1 = int(popB[c0 + 1u]);
            sm.tile[r0][c0]      = q8(pA0 + pB0 - 2 * int(acc[m][n][0]));
            sm.tile[r0][c0 + 1u] = q8(pA0 + pB1 - 2 * int(acc[m][n][1]));
            sm.tile[r1][c0]      = q8(pA1 + pB0 - 2 * int(acc[m][n][2]));
            sm.tile[r1][c0 + 1u] = q8(pA1 + pB1 - 2 * int(acc[m][n][3]));
        }
    }
    __syncthreads();

    // Coalesced uint4 upper + conflict-free transposed lower stores (16 bytes/store, 64 MiB total).
    const uint32_t col16 = (tid & 7u) * 16u;
    const uint32_t row0  = tid >> 3;
    #pragma unroll
    for (uint32_t s = 0u; s < 4u; ++s) {
        const uint32_t rr = row0 + s * 32u;
        uint4 v = *reinterpret_cast<const uint4*>(&sm.tile[rr][col16]);
        *reinterpret_cast<uint4*>(&dist[size_t(bx * 128u + rr) * 4096u + by * 128u + col16]) = v;
    }
    if (bx != by) {
        #pragma unroll
        for (uint32_t s = 0u; s < 4u; ++s) {
            const uint32_t rr = row0 + s * 32u;
            uint32_t w[4];
            #pragma unroll
            for (uint32_t q = 0u; q < 4u; ++q) {
                uint32_t b0 = sm.tile[col16 + q * 4u + 0u][rr];
                uint32_t b1 = sm.tile[col16 + q * 4u + 1u][rr];
                uint32_t b2 = sm.tile[col16 + q * 4u + 2u][rr];
                uint32_t b3 = sm.tile[col16 + q * 4u + 3u][rr];
                w[q] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
            }
            *reinterpret_cast<uint4*>(&dist[size_t(by * 128u + rr) * 4096u + bx * 128u + col16]) =
                make_uint4(w[0], w[1], w[2], w[3]);
        }
    }
}

// Grid: 4, Block: 256. Parallel 4-layer Global-4096 N8-Ladder (even + odd + str4 coupling)
// reading 4 KiB uint8_t rows (1 LDG.128/thread) + 4 parallel inter-block swap passes.
__global__ void __launch_bounds__(256)
ladder4096_u8_kernel(const uint8_t* __restrict__ dist_all, uint16_t* __restrict__ perm_all) {
    __shared__ uint16_t s_perm[4096];
    __shared__ uint32_t s_wbest[2][8];

    const uint8_t* dist = dist_all + size_t(blockIdx.x) * 4096u * 4096u;
    uint16_t* perm_out  = perm_all + size_t(blockIdx.x) * 4096u;

    const uint32_t tid = threadIdx.x;
    const uint32_t warp = tid >> 5, lane = tid & 31u;
    uint16_t used_mask = (tid == 0u) ? 1u : 0u;
    uint32_t blk[8];
    blk[0] = 0u;
    uint32_t prev_blk_end = 0u;
    if (tid == 0u) s_perm[0] = 0u;

    uint32_t step = 0u;
    for (uint32_t g = 0u; g < 4096u; g += 8u) {
        #pragma unroll 1
        for (uint32_t r = 0u; r < 8u; ++r) {
            if (g == 0u && r == 0u) continue;
            ++step;
            uint32_t best = 0xffffffffu;
            if (r < 4u) {
                const uint32_t u1 = (r == 0u) ? prev_blk_end : blk[r - 1u];
                const uint4 v1 = reinterpret_cast<const uint4*>(dist + size_t(u1) * 4096u)[tid];
                if (used_mask != 0xffffu) {
                    const uint32_t w1[4] = {v1.x, v1.y, v1.z, v1.w};
                    #pragma unroll
                    for (uint32_t w = 0u; w < 4u; ++w) {
                        uint32_t ww = w1[w];
                        #pragma unroll
                        for (uint32_t b = 0u; b < 4u; ++b) {
                            uint32_t bit = w * 4u + b;
                            if (!(used_mask & (1u << bit))) {
                                uint32_t d = (ww >> (b * 8u)) & 255u;
                                uint32_t cand = (d << 12) | (tid * 16u + bit);
                                if (cand < best) best = cand;
                            }
                        }
                    }
                }
            } else {
                // Ladder second half (r=4..7): couple BOTH sequential (r-1, w=5) AND stride-4 (r-4, w=4)!
                const uint32_t u1 = blk[r - 1u];
                const uint32_t u2 = blk[r - 4u];
                const uint4 v1 = reinterpret_cast<const uint4*>(dist + size_t(u1) * 4096u)[tid];
                const uint4 v2 = reinterpret_cast<const uint4*>(dist + size_t(u2) * 4096u)[tid];
                if (used_mask != 0xffffu) {
                    const uint32_t w1[4] = {v1.x, v1.y, v1.z, v1.w};
                    const uint32_t w2[4] = {v2.x, v2.y, v2.z, v2.w};
                    #pragma unroll
                    for (uint32_t w = 0u; w < 4u; ++w) {
                        uint32_t ww1 = w1[w], ww2 = w2[w];
                        #pragma unroll
                        for (uint32_t b = 0u; b < 4u; ++b) {
                            uint32_t bit = w * 4u + b;
                            if (!(used_mask & (1u << bit))) {
                                uint32_t d1 = (ww1 >> (b * 8u)) & 255u;
                                uint32_t d2 = (ww2 >> (b * 8u)) & 255u;
                                uint32_t d  = 5u * d1 + 4u * d2;
                                uint32_t cand = (d << 12) | (tid * 16u + bit);
                                if (cand < best) best = cand;
                            }
                        }
                    }
                }
            }
            best = __reduce_min_sync(0xffffffffu, best);
            const uint32_t buf = step & 1u;
            if (lane == 0u) s_wbest[buf][warp] = best;
            __syncthreads();

            const uint32_t key = (lane < 8u) ? s_wbest[buf][lane] : 0xffffffffu;
            const uint32_t win = __reduce_min_sync(0xffffffffu, key) & 4095u;
            blk[r] = win;
            if ((win >> 4) == tid) used_mask |= uint16_t(1u << (win & 15u));
            if (tid == 0u) s_perm[g + r] = uint16_t(win);
        }
        prev_blk_end = blk[7];
    }
    __syncthreads();

    // 4 parallel disjoint inter-block N8-Ladder swap passes (strides 1, 2, 4, 8 blocks of 8).
    auto node_cost = [&](uint32_t g, uint32_t r, uint32_t val) -> uint32_t {
        const uint8_t* row = dist + size_t(val) * 4096u;
        uint32_t c = 5u * uint32_t(row[s_perm[g + (r ^ 1u)]]);      // even pair
        if (r > 0u && (r & 1u) == 0u) c += 5u * uint32_t(row[s_perm[g + r - 1u]]); // odd left
        if (r < 7u && (r & 1u) == 1u) c += 5u * uint32_t(row[s_perm[g + r + 1u]]); // odd right
        c += 4u * uint32_t(row[s_perm[g + (r ^ 4u)]]);              // stride-4 partner
        return c;
    };

    for (uint32_t pass = 0u; pass < 4u; ++pass) {
        const uint32_t half_s = 1u << pass;       // 1, 2, 4, 8 blocks
        const uint32_t grp_id = tid >> pass;      // pair group
        const uint32_t in_grp = tid & (half_s - 1u);
        const uint32_t b0 = (grp_id * 2u * half_s + in_grp) * 8u;
        const uint32_t b1 = b0 + half_s * 8u;
        for (uint32_t r = 0u; r < 8u; ++r) {
            const uint32_t v0 = s_perm[b0 + r];
            const uint32_t v1 = s_perm[b1 + r];
            const uint32_t before = node_cost(b0, r, v0) + node_cost(b1, r, v1);
            const uint32_t after  = node_cost(b0, r, v1) + node_cost(b1, r, v0);
            if (after < before) {
                s_perm[b0 + r] = uint16_t(v1);
                s_perm[b1 + r] = uint16_t(v0);
            }
        }
        __syncthreads();
    }

    for (uint32_t i = tid; i < 4096u; i += 256u) perm_out[i] = s_perm[i];
}

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128
// 32-panel 64-col-permuted W_l, plus 0da1bdaa uint4-interleaved LDS.128 bias packing into b1..b4.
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
    if (tid == 0) {
        const int b_idx = (t & ~15) | ((t & 6) << 1) | ((t & 8) >> 2) | (t & 1);
        dst_b[b_idx] = raw_b[src_row];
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
            const uint32_t b0  = s_row[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)];
            const uint32_t b1v = s_row[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)];
            const uint32_t b2v = s_row[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)];
            const uint32_t b3v = s_row[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)];
            out_words[w] = b0 | (b1v << 8) | (b2v << 16) | (b3v << 24);
        }
    } else {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0  = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
            const uint32_t b1v = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
            const uint32_t b2v = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
            const uint32_t b3v = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
            out_words[w] = b0 | (b1v << 8) | (b2v << 16) | (b3v << 24);
        }
    }
    const int swizzled_pb0 = (vec ^ (t & 7)) * 16;
    *reinterpret_cast<uint4*>(dst_w + (size_t(panel) * 4096u + size_t(t)) * 128u + swizzled_pb0) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

// Swizzled W5 slices for RS-WGMMA head, un-permuting L4 output channels via P4 so L5 remains canonical.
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

// Head requant + SHA-256 digest with ld.global.cs.v4 streaming reads and sy[][132] 15x LDS.128.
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
        uint4 v;
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i));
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

// ── Persistent solver state ──────────────────────────────────────────────────

struct LayerDev {
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
    int in = 0, out = 0;
};

struct State {
    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
#endif
    cudaStream_t aux = nullptr;
    cudaEvent_t side_done = nullptr, launched = nullptr;
#if TPOW_AUX_OVERLAP
    cudaEvent_t prepared[2] = {}, partials_ready[2] = {};
#endif
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers];
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint16_t* ones = nullptr;     // 4 x 8 KiB row popcount scratch
    uint8_t* dist_u8 = nullptr;   // 4 x 16 MiB = 64 MiB global-4096 uint8_t Hamming distances
    uint16_t* perm = nullptr;     // 4 x 8 KiB channel permutations P1..P4
    uint32_t* part[kBuffers] = {};
    uint2* w5p = nullptr;
    int8_t* x0[kBuffers] = {};
    int8_t* act[2] = {};
    uint8_t* hdig[2] = {};
    cudaEvent_t done[2] = {};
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

int make_model(const SeedWords& sw, cudaStream_t st) {
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4,              S.layers[0].b, st)) return -1;
    for (unsigned idx = 0; idx < 4; ++idx) {
        const LayerDev& L = S.layers[idx + 1];
        if (prg_fill(sw, tpow::stream_w(idx + 1), 0, uint64_t(L.out) * L.in, S.raw_w + size_t(idx) * 4096u * 4096u, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4,    S.raw_b + size_t(idx) * 4096u,         st)) return -1;
    }
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;

    row_popc4_kernel<<<dim3(512, 4), 256, 0, st>>>(reinterpret_cast<const uint32_t*>(S.raw_w), S.ones);
    bmma_dist4096_u8_kernel<<<dim3(528, 4), 256, 0, st>>>(S.raw_w, S.ones, S.dist_u8);
    ladder4096_u8_kernel<<<4, 256, 0, st>>>(S.dist_u8, S.perm);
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

// One 808,704-row (50,544-unit) mega-grid: embed, L1..L3, fused L4+L5 head partials.
// Dropped redundant S.input_ready: S.launched already serializes mid/side behind main's admission after embed/prev-layer!
int run_grid(int buf) {
#if TPOW_EMBED_V4
    if (S.embed_op[buf].run(S.stream, 0) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[buf], S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    for (int j = 0; j < 4; ++j) {
        const bool head = j == 3;
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = S.part[buf];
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
        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true> : hidden<2, 8, false>)
                                     : (head ? hidden<2, 4, true> : hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part));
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
        auto midK = head ? hidden<2, 4, true, true> : hidden<2, 4, false, true>;
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        auto sideK = head ? hidden<kSideM, kSideN, true> : hidden<kSideM, kSideN, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& ge : S.grid_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    S.has_grid_graphs = false;
}

bool capture_grid(int buf) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grid(buf) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.grid_graph[buf];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (!capture_grid(buf)) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
    }
    S.has_grid_graphs = true;
}
#endif

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
#if TPOW_EMBED_V4
    tpow_embed_v4::init_input<<<1, 1, 0, st>>>(
        reinterpret_cast<tpow_embed_v4::EmbedInput*>(S.x0[buf]),
        tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32u, valid * 32u);
    CK(cudaGetLastError());
#else
    if (prg_fill(sw, tpow::STREAM_X, first * 32u, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(kGridUnits) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf) {
#if TPOW_GRID_GRAPHS
    if (S.has_grid_graphs) {
        CK(cudaGraphLaunch(S.grid_graph[buf], S.stream));
        return 0;
    }
#endif
    return run_grid(buf);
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
    (void)cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    (void)cudaGetLastError();
    CK(cudaSetDevice(0));

    int least_prio = 0, greatest_prio = 0;
    (void)cudaDeviceGetStreamPriorityRange(&least_prio, &greatest_prio);
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side,   cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.aux,    cudaStreamNonBlocking, least_prio));
#if TPOW_AUX_OVERLAP
    for (int i = 0; i < 2; ++i) {
        CK(cudaEventCreateWithFlags(&S.prepared[i], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.partials_ready[i], cudaEventDisableTiming));
    }
#endif

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.raw_w,   size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b,   size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.ones,    size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.dist_u8, size_t(4) * 4096 * 4096 * sizeof(uint8_t)));
    CK(cudaMalloc(&S.perm,    size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.w5p,     size_t(128) * 4 * 32 * sizeof(uint2)));
    for (int b = 0; b < kBuffers; ++b) {
        CK(cudaMalloc(&S.part[b], size_t(kBatchUnits) * 2048u));
#if TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[b], sizeof(tpow_embed_v4::EmbedInput)));
#else
        CK(cudaMalloc(&S.x0[b], size_t(kBatchUnits) * 1024u));
#endif
    }
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16u));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
#endif
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, true,  false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#if TPOW_SIDE_TOPO == 2
    CK(cudaFuncSetAttribute(hidden<2, 4, false, true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true,  true>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8, false>, &probe_cfg) == cudaSuccess &&
            num_clusters >= 7) {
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
            if (S.embed_op[buf].init(int(kRows), kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                     S.layers[0].b, S.act[0], sm_count) != 0) return -1;
        }
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (prepare_batch(sw, 0, kBatchUnits, buf, S.stream)) return -1;
    }
    if (run_grids(0) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, 0, kBatchUnits, 0, S.stream) || run_grids(0)) return -1;
    }
    if (digest_batch(dmid, 0, kBatchUnits, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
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

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = n_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
#if TPOW_AUX_OVERLAP
    // Prime batch 0 on S.aux overlapped with high-prio S.stream make_model (<1.2 ms), enabling Batch-0 cudaGraphLaunch!
    if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
#endif
    if (make_model(sw, S.stream)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1), buf = slot % kBuffers;
            const unsigned valid = count(b);
#if TPOW_AUX_OVERLAP
            CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
            if (prepare_batch(sw, first, valid, buf, S.stream)) return -1;
#endif
            if (run_grids(buf)) return -1;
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
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}

extern "C" void tpow_shutdown(void) {
#if TPOW_GRID_GRAPHS
    destroy_grid_graphs();
#endif
    for (int i = 0; i < 2; ++i) {
        if (S.done[i]) cudaEventDestroy(S.done[i]);
        if (S.hdig[i]) cudaFreeHost(S.hdig[i]);
        if (S.act[i]) cudaFree(S.act[i]);
    }
    for (int b = 0; b < kBuffers; ++b) {
        if (S.part[b]) cudaFree(S.part[b]);
        if (S.x0[b]) cudaFree(S.x0[b]);
    }
    if (S.w5p) cudaFree(S.w5p);
    if (S.raw_w) cudaFree(S.raw_w);
    if (S.raw_b) cudaFree(S.raw_b);
    if (S.ones) cudaFree(S.ones);
    if (S.dist_u8) cudaFree(S.dist_u8);
    if (S.perm) cudaFree(S.perm);
    for (auto& L : S.layers) {
        if (L.w) cudaFree(L.w);
        if (L.b) cudaFree(L.b);
    }
    if (S.launched) cudaEventDestroy(S.launched);
#if TPOW_SIDE_TOPO == 2
    if (S.mid_launched) cudaEventDestroy(S.mid_launched);
    if (S.mid_done) cudaEventDestroy(S.mid_done);
    if (S.side_mid) cudaStreamDestroy(S.side_mid);
#endif
    if (S.side_done) cudaEventDestroy(S.side_done);
#if TPOW_AUX_OVERLAP
    for (int i = 0; i < 2; ++i) {
        if (S.prepared[i]) cudaEventDestroy(S.prepared[i]);
        if (S.partials_ready[i]) cudaEventDestroy(S.partials_ready[i]);
    }
#endif
    if (S.aux) cudaStreamDestroy(S.aux);
    if (S.side) cudaStreamDestroy(S.side);
    if (S.stream) cudaStreamDestroy(S.stream);
    S = State{};
}
