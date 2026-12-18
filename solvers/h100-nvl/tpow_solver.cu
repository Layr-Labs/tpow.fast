// TPoW-v1 Hopper sm_90a solver:
// - Four stationary-W strips across 7 x Cluster<2,8,1> + 1 x Cluster<2,4,1> mid + 6 x Cluster<1,2,1> side
//   (TPOW_SIDE_TOPO=3, portable Cluster<2,4,1> main fallback), t^14 2-stage K-reuse, 384-row blocked SW128,
//   single barrier-4 wg2->wg1 stagger at t==15, Warp-0 release_stage, K_UNROLL=2, LDS.64 bias loads,
//   kOffset=1376256, compile-time issue unrolling, and FULL=false 96-unit partial final grid.
// - Fused Cluster<2,1,1> SMEM STREAM_X PRG + W0 embed (BM=128) with hoisted 384-row output address.
// - Batched 16-group L2-resident BMMA.168256.XOR.POPC 4x1024 ordering + 4 SMEM 4-tuple swap passes
//   and coalesced uint4 SMEM-staged SW128 repack on L1..L4, overlapped with 4-slot Copy-Engine prepare.
// - Early L1-cached HEAD W5 cp.async.ca overlap (TPOW_W5_PREFETCH=1) & 132-stride streaming head_digest_kernel.
// - Dynamic <=1.80-core AMX/VNNI CPU tail co-worker fed via async D2H packed CpuModel.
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
#include "cpu_worker.h"

#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1
#endif
#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1       // 1: 128x256x64 Cluster<2,1,1> fused SMEM PRG+W0 embed
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1    // 1: pre-uploaded per-buffer per-grid CUDA graphs
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#ifndef TPOW_HEAD_RED
#define TPOW_HEAD_RED 0       // 1: per-element red.global.add (no smem staging, no deferred release)
#endif
#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1    // 1: prefetch W5 into L1 at t==12 when load_bias for early L1->SMEM copy
#endif
#ifndef TPOW_HEAD_WGMMA
#define TPOW_HEAD_WGMMA (!TPOW_HEAD_RED) // 1: head via async wgmma m64n32k32 RS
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
constexpr int kGridUnits = kRows / 16;
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * kGridUnits;
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

[[maybe_unused]] __device__ __forceinline__ uint64_t descriptor(unsigned start) {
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

// Fold -kOffset into the bias before multiplying by Q_MUL.
// 1376256 (0x00150000u) keeps intermediate dot products positive with minimal carry-chain bit switching.
constexpr uint32_t kOffset = 1376256;
template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    const int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j]
                : *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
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
            int channel = col + g * 64;
            int8_t* dst = y + (Preload
                ? act_offset_tile(unsigned(channel) >> 7, unsigned(row)) + unsigned(r) * 128u
                : act_offset(unsigned(channel) >> 7, unsigned(r))) + unsigned(i) * 1024u
                          + ((channel % 128 + lane * 16) ^ ((r & 7) * 16));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
// K=64 fallback embed.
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
    // A group can finish slot 1 while another still reads slot 0.
    // Count their first warps independently per slot, then Warp 0 signals cluster peers once.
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

// Fused L4 -> L5 head. Fallback mma.m16n8k32 variant when TPOW_HEAD_WGMMA == 0.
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
                const int a_idx = kc * 16 + jj * 4 + i * 2;
                v[i][jj * 2] = c[a_idx] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[a_idx + 1] * tpow::Q_MUL + b.y;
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

// wgmma variant: the WG's own consumed panel-1 A rows (8 KiB) hold the tile's pre-swizzled W5
// slice (two 32x128 B SW128 K-major panels, same virtual-K order as w5p); 8 async RS wgmmas.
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
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int a_idx = kc * 16 + jj * 4 + i * 2;
                v[i][jj * 2] = c[a_idx] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[a_idx + 1] * tpow::Q_MUL + b.y;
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
    tpow_schedule::wait_stage(hbar, parity);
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
    (void)a; (void)bsm;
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
template<int M, int N, bool HEAD = false, bool MID = false, bool FULL = true>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
       unsigned active_iters = kTilesPerBlock) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
    const unsigned iters = FULL ? kTilesPerBlock : active_iters;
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
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map an out-of-cluster rank.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < iters) {
            const auto tile = tile_at<M, N, MID>(blockIdx.x, it);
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
                    // A 1x2 pair shares one row: rank c sends all of X panel c to mask 3.
                    // Larger clusters distribute eight 48-row slices across N columns.
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    constexpr unsigned perPanel = N == 2 ? 1 : 4;
                    constexpr unsigned bytes = kXBytes / perPanel;
                    static_assert((2 * perPanel) % N == 0);
                    #pragma unroll
                    for (unsigned round = 0; round < 2 * perPanel / N; ++round) {
                        unsigned slice = c + round * N;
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
                static_assert(2 % M == 0);
                #pragma unroll
                for (unsigned round = 0; round < 2 / M; ++round) {
                    unsigned p = r + round * M;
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
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);
    #pragma unroll 1
    for (unsigned iter = 0; iter < iters; ++iter) {
        const auto tile = tile_at<M, N, MID>(blockIdx.x, iter);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
#if TPOW_K_UNROLL == 1
        #pragma unroll 1
#elif TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            tpow_schedule::wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Single stagger barrier wg2 -> wg1 at final K step; wg0 naturally trails via Warp-0 TMA issue.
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
            if (!HEAD && t == 15) {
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
            // HEAD keeps stage 1 owned through head_epilogue_wg.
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
            epilogue<true>(c, int(tile.row), col, tile_bias, y, first_bias, next);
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
// Pack natural row-major W5[32][4096] into m16n8k32 B fragments with L4 permutation P4.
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

// ── Parallel 4-Layer L2-Resident Hopper BMMA 1-bit Tensor Core 4x1024 Channel Permutation ──
// Batches all 16 (4 layers x 4 groups of 1024 rows) XOR-POPC BMMA evaluations over W_1..W_4,
// runs 16 concurrent greedy chains + 2 SMEM 4-tuple middle-swap passes, and repacks W_1..W_4
// into SW128 via coalesced uint4 SMEM staging (with SMEM-cached P_in on W_2..W_4).

__global__ void __launch_bounds__(128)
bmma_dist1024_u8(const int8_t* __restrict__ raw_w_all, uint8_t* __restrict__ dist_u8) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // 0..15 (4 layers x 4 groups of 1024)
    const int g0 = grp * 1024;
    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
    uint32_t acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_all);
    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 128;
            const int r = idx >> 3, c = idx & 7;
            uint4 va, vb;
            asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(va.x), "=r"(va.y), "=r"(va.z), "=r"(va.w)
                         : "l"(wp + size_t(g0 + row0 + r) * 256u + size_t(p * 8 + c)));
            asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(vb.x), "=r"(vb.y), "=r"(vb.z), "=r"(vb.w)
                         : "l"(wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c)));
            reinterpret_cast<uint4*>(sA[r])[c] = va;
            reinterpret_cast<uint4*>(sB[r])[c] = vb;
        }
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br][kw];
                b1[nj] = sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw], a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    uint32_t* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)a0; (void)a1; (void)a2; (void)a3;
                    for (int e = 0; e < 2; ++e) {
                        const int col_local = wx * 32 + nj * 8 + 2 * t + e;
                        for (int w = 0; w < 8; ++w) {
                            const uint32_t bw = sB[col_local][k * 8 + w];
                            d[e]     += uint32_t(__popc(sA[ar][k * 8 + w] ^ bw));
                            d[2 + e] += uint32_t(__popc(sA[ar + 8][k * 8 + w] ^ bw));
                        }
                    }
#endif
                }
            }
        }
        __syncthreads();
    }
    auto q8 = [](int r, int c, uint32_t v) -> uint8_t {
        if (r == c) return 0u;
        int q = (int(v) - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * 1024u * 1024u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int r0 = row0 + wy * 32 + mi * 16 + g;
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            const uint8_t v0 = q8(r0,     c0,     acc[mi][nj][0]);
            const uint8_t v1 = q8(r0,     c0 + 1, acc[mi][nj][1]);
            const uint8_t v2 = q8(r0 + 8, c0,     acc[mi][nj][2]);
            const uint8_t v3 = q8(r0 + 8, c0 + 1, acc[mi][nj][3]);
            if (r0 >= c0)     { dst[size_t(r0) * 1024 + c0]         = v0; dst[size_t(c0) * 1024 + r0]         = v0; }
            if (r0 >= c0 + 1) { dst[size_t(r0) * 1024 + c0 + 1]     = v1; dst[size_t(c0 + 1) * 1024 + r0]     = v1; }
            if (r0 + 8 >= c0) { dst[size_t(r0 + 8) * 1024 + c0]     = v2; dst[size_t(c0) * 1024 + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * 1024 + c0 + 1] = v3; dst[size_t(c0 + 1) * 1024 + r0 + 8] = v3; }
        }
    }
}

__global__ void __launch_bounds__(64)
chain1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint16_t s_perm[1024];
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = (tid == 0) ? 1u : 0u;
    int cur = 0;
    if (tid == 0) s_perm[0] = 0;
    for (int t = 1; t < 1024; ++t) {
        const uint4 v = reinterpret_cast<const uint4*>(dgrp + size_t(cur) * 1024u)[tid];
        const uint32_t words[4] = {v.x, v.y, v.z, v.w};
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                const uint32_t ww = words[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        const uint32_t cand = (d << 10) | uint32_t(tid * 16 + bit);
                        if (cand < best) best = cand;
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_best[t & 1][warp] = best;
        __syncthreads();
        cur = int(min(s_best[t & 1][0], s_best[t & 1][1]) & 1023u);
        if ((cur >> 4) == tid) {
            used |= uint16_t(1u << (cur & 15));
            s_perm[t] = uint16_t(cur);
        }
    }
    __syncthreads();

    // Four SMEM middle-swap passes tighten adjacent (2k, 2k+1) WGMMA pairs.
    for (int pass = 0; pass < 4; ++pass) {
        for (int parity = 0; parity < 2; ++parity) {
            for (int pair_idx = tid * 2 + parity; pair_idx + 1 < 512; pair_idx += 128) {
                const uint16_t a = s_perm[2 * pair_idx];
                const uint16_t b = s_perm[2 * pair_idx + 1];
                const uint16_t c = s_perm[2 * pair_idx + 2];
                const uint16_t d = s_perm[2 * pair_idx + 3];
                const uint32_t before = uint32_t(dgrp[size_t(a) * 1024u + b]) + uint32_t(dgrp[size_t(c) * 1024u + d]);
                const uint32_t after  = uint32_t(dgrp[size_t(a) * 1024u + c]) + uint32_t(dgrp[size_t(b) * 1024u + d]);
                if (after < before) {
                    s_perm[2 * pair_idx + 1] = c;
                    s_perm[2 * pair_idx + 2] = b;
                }
            }
            __syncthreads();
        }
    }

    for (int t = tid; t < 1024; t += 64) {
        perm[g0 + t] = uint16_t((g0 & 4095) + s_perm[t]);
    }
}

// Batched 4-layer coalesced SMEM-staged repack of canonical W_1..W_4 into preswizzled SW128
// 32-panel 64-col-permuted W_l with SMEM-cached P_in on W_2..W_4.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    __shared__ __align__(16) uint16_t s_pin[4096];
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
    if (P_in != nullptr) {
        reinterpret_cast<uint4*>(s_pin)[tid]       = reinterpret_cast<const uint4*>(P_in)[tid];
        reinterpret_cast<uint4*>(s_pin)[tid + 256] = reinterpret_cast<const uint4*>(P_in)[tid + 256];
    }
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
            const uint32_t b0  = s_row[s_pin[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
            const uint32_t b1v = s_row[s_pin[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
            const uint32_t b2v = s_row[s_pin[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
            const uint32_t b3v = s_row[s_pin[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
            out_words[w] = b0 | (b1v << 8) | (b2v << 16) | (b3v << 24);
        }
    }
    const int swizzled_pb0 = (vec ^ (t & 7)) * 16;
    *reinterpret_cast<uint4*>(dst_w + (size_t(panel) * 4096u + size_t(t)) * 128u + swizzled_pb0) =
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

// Head requant (bias5 * Q_MUL pre-folded) + SHA-256 digest over reduced L5 partials.
// Streaming ld.global.cs loads avoid evicting hidden layer weights from L2; 132-word stride aligns uint4 SMEM reads.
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
        const unsigned loc = i;
        uint4 v;
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + loc));
        uint32_t u = i >> 7, f = loc & 127u, ln = f & 31u;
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

// Pack canonical L0..L5 weights into unified AMX/VNNI-4 B-tile layout (~33 us on HBM3).
__global__ void __launch_bounds__(128)
pack_cpu_weights_kernel(const int8_t* __restrict__ w0,
                        const int8_t* __restrict__ raw_w,
                        const int8_t* __restrict__ w5,
                        tpow_cpu::CpuModel* __restrict__ out) {
    __shared__ __align__(16) uint32_t s[4][32][17];
    const unsigned warp  = threadIdx.x >> 5;
    const unsigned lane  = threadIdx.x & 31u;
    const unsigned gtile = blockIdx.x * 4u + warp;

    const int8_t* src = nullptr;
    int8_t* dst = nullptr;
    unsigned K_in = 4096u, nb = 0u, kb = 0u;
    if (gtile < 128u) {
        src = w0;
        dst = out->w0;
        K_in = 64u;
        nb = gtile;
    } else if (gtile < 32896u) {
        const unsigned t = gtile - 128u;
        const unsigned l = t >> 13;
        const unsigned rem = t & 8191u;
        src = raw_w + size_t(l) * 4096u * 4096u;
        dst = out->wh[l];
        nb = rem >> 6;
        kb = rem & 63u;
    } else if (gtile < 32960u) {
        src = w5;
        dst = out->w5;
        kb = gtile - 32896u;
    } else {
        return;
    }

    const uint4* src_v4 = reinterpret_cast<const uint4*>(src + (size_t(nb) * 32u) * size_t(K_in) + size_t(kb) * 64u);
    const unsigned v4_stride = K_in >> 4;
    #pragma unroll
    for (unsigned p = 0; p < 4u; ++p) {
        const unsigned r = p * 8u + (lane >> 2);
        const unsigned c = lane & 3u;
        const uint4 v = src_v4[size_t(r) * size_t(v4_stride) + c];
        s[warp][r][c * 4u + 0u] = v.x;
        s[warp][r][c * 4u + 1u] = v.y;
        s[warp][r][c * 4u + 2u] = v.z;
        s[warp][r][c * 4u + 3u] = v.w;
    }
    __syncwarp();

    uint32_t* dst_u32 = reinterpret_cast<uint32_t*>(
        dst + (size_t(nb) * size_t(K_in >> 6) + size_t(kb)) * 2048u);
    const unsigned half_w = lane >> 4;
    const unsigned n16 = lane & 15u;
    #pragma unroll
    for (unsigned half = 0u; half < 2u; ++half) {
        #pragma unroll
        for (unsigned kp = 0u; kp < 8u; ++kp) {
            const unsigned k16 = kp * 2u + half_w;
            dst_u32[(half * 16u + k16) * 16u + n16] = s[warp][half * 16u + n16][k16];
        }
    }
}

// Compute exact row sums and pre-multiplied AMX + unsigned-A VNNI biases across L0..L5.
__global__ void __launch_bounds__(256)
pack_cpu_biases_kernel(const int8_t* __restrict__ w0, const uint32_t* __restrict__ b0,
                       const int8_t* __restrict__ raw_w, const uint32_t* __restrict__ raw_b,
                       const int8_t* __restrict__ w5, const uint32_t* __restrict__ b5,
                       tpow_cpu::CpuModel* __restrict__ out) {
    const unsigned warp = (blockIdx.x * blockDim.x + threadIdx.x) >> 5;
    const unsigned lane = threadIdx.x & 31u;
    if (warp >= 20512u) return;

    const int8_t* w_row = nullptr;
    uint32_t bq_val = 0u;
    uint32_t* dst_bq = nullptr;
    uint32_t* dst_bvq = nullptr;
    unsigned K_words = 1024u;

    if (warp < 4096u) {
        w_row   = w0 + size_t(warp) * 64u;
        bq_val  = b0[warp];
        dst_bq  = &out->b0_q[warp];
        dst_bvq = &out->b0_vq[warp];
        K_words = 16u;
    } else if (warp < 20480u) {
        const unsigned t = warp - 4096u;
        const unsigned l = t >> 12;
        const unsigned r = t & 4095u;
        w_row   = raw_w + (size_t(l) * 4096u + size_t(r)) * 4096u;
        bq_val  = raw_b[t] + kOffset * tpow::Q_MUL;
        dst_bq  = &out->bh_q[l][r];
        dst_bvq = &out->bh_vq[l][r];
    } else {
        const unsigned r = warp - 20480u;
        w_row   = w5 + size_t(r) * 4096u;
        bq_val  = b5[r];
        dst_bq  = &out->b5_q[r];
        dst_bvq = &out->b5_vq[r];
    }

    int32_t sum = 0;
    const uint32_t* wp = reinterpret_cast<const uint32_t*>(w_row);
    auto acc4 = [&](int word) {
#if defined(__CUDA_ARCH__)
        sum = __dp4a(word, 0x01010101, sum);
#else
        for (int b = 0; b < 4; ++b) sum += int8_t((uint32_t(word) >> (8 * b)) & 0xffu);
#endif
    };
    if (K_words == 16u) {
        if (lane < 16u) acc4(int(wp[lane]));
    } else {
        const uint4* wp4 = reinterpret_cast<const uint4*>(wp);
        #pragma unroll 4
        for (unsigned i = lane; i < 256u; i += 32u) {
            const uint4 v = wp4[i];
            acc4(int(v.x));
            acc4(int(v.y));
            acc4(int(v.z));
            acc4(int(v.w));
        }
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        sum += __shfl_down_sync(0xffffffffu, sum, off);
    }
    if (lane == 0u) {
        *dst_bq  = bq_val;
        *dst_bvq = bq_val - uint32_t(128 * sum) * tpow::Q_MUL;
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

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO >= 2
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
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
    tpow_embed_v4::EmbedInput* h_embed_in = nullptr;
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist_u8 = nullptr;   // 16 x 1024 x 1024 clipped distances
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};
    uint2* w5p = nullptr;
    int8_t* x0[kBuffers] = {};
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
    bool cpu_enabled = false;
    cudaStream_t d2h = nullptr;
    cudaEvent_t cpu_w_ready = nullptr, cpu_h_ready = nullptr;
    tpow_cpu::CpuModel* d_cpu_model = nullptr;
    tpow_cpu::CpuModel* h_cpu_model = nullptr;
} S;

bool wait_cpu_model_cb(void* ev) {
    return cudaEventSynchronize(static_cast<cudaEvent_t>(ev)) == cudaSuccess;
}

int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int make_model(const SeedWords& sw, cudaStream_t st, bool do_cpu_pack) {
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4,              S.layers[0].b, st)) return -1;
    for (unsigned l = 1; l <= 4; ++l) {
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(4096) * 4096, S.raw_w + size_t(l - 1) * 4096 * 4096, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(4096) * 4,    S.raw_b + size_t(l - 1) * 4096,        st)) return -1;
    }
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;

#if TPOW_AUX_OVERLAP
    if (do_cpu_pack && S.cpu_enabled) {
        pack_cpu_weights_kernel<<<32960u / 4u, 128, 0, st>>>(
            S.layers[0].w, S.raw_w, S.layers[5].w, S.d_cpu_model);
        pack_cpu_biases_kernel<<<(20512u + 7u) / 8u, 256, 0, st>>>(
            S.layers[0].w, S.layers[0].b, S.raw_w, S.raw_b, S.layers[5].w, S.layers[5].b, S.d_cpu_model);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.cpu_w_ready, st));
        CK(cudaStreamWaitEvent(S.d2h, S.cpu_w_ready, 0));
        CK(cudaMemcpyAsync(S.h_cpu_model, S.d_cpu_model, sizeof(tpow_cpu::CpuModel), cudaMemcpyDeviceToHost, S.d2h));
        CK(cudaEventRecord(S.cpu_h_ready, S.d2h));
    }
#else
    (void)do_cpu_pack;
#endif

    bmma_dist1024_u8<<<dim3(16, 16, 16), 128, 0, st>>>(S.raw_w, S.dist_u8);
    chain1024_u8<<<16, 64, 0, st>>>(S.dist_u8, S.perm);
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

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[buf][g * kGridUnits ...].
int run_grid(int buf, int g) {
    const unsigned off = unsigned(g) * (kRows / 16);
#if TPOW_EMBED_V4
    if (S.embed_op[buf].run(S.stream, g * kRows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    for (int j = 0; j < 4; ++j) {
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
        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true> : hidden<2, 8, false>)
                                     : (head ? hidden<2, 4, true> : hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, kTilesPerBlock));
#if TPOW_SIDE_TOPO >= 2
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
        auto midK = (TPOW_SIDE_TOPO == 3)
            ? (head ? hidden<2, 4, true, true> : hidden<2, 4, false, true>)
            : (head ? hidden<1, 8, true, true> : hidden<1, 8, false, true>);
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, kTilesPerBlock));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        auto sideK = head ? hidden<kSideM, kSideN, true> : hidden<kSideM, kSideN, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, kTilesPerBlock);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO >= 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}

#if TPOW_EMBED_V4 && (TPOW_SIDE_TOPO != 0)
// Partial final grid at 96-unit strip granularity (1 <= grid_valid <= 12288),
// skipping the 4 tail side blocks that only populate units 12,288..12,671.
int run_grid_partial(int buf, int g, unsigned grid_valid) {
    const unsigned off = unsigned(g) * (kRows / 16);
    const unsigned active_iters = (grid_valid + 95u) / 96u;
    if (S.embed_op[buf].run(S.stream, g * kRows, int(active_iters * 1536u)) != 0) return -1;
    for (int j = 0; j < 4; ++j) {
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
        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true, false, false> : hidden<2, 8, false, false, false>)
                                     : (head ? hidden<2, 4, true, false, false> : hidden<2, 4, false, false, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, active_iters));
#if TPOW_SIDE_TOPO >= 2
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
        auto midK = (TPOW_SIDE_TOPO == 3)
            ? (head ? hidden<2, 4, true, true, false> : hidden<2, 4, false, true, false>)
            : (head ? hidden<1, 8, true, true, false> : hidden<1, 8, false, true, false>);
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part, active_iters));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
        auto sideK = head ? hidden<kSideM, kSideN, true, false, false> : hidden<kSideM, kSideN, false, false, false>;
        sideK<<<kSideBlocks - 4, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, active_iters);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO >= 2
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}
#endif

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
    bool ok = run_grid(buf, g) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.grid_graph[buf][g];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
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

int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, int hslot, cudaStream_t st) {
#if TPOW_EMBED_V4
    S.h_embed_in[hslot & 3] = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ULL, valid * 32u};
    CK(cudaMemcpyAsync(S.x0[buf], &S.h_embed_in[hslot & 3], sizeof(tpow_embed_v4::EmbedInput),
                       cudaMemcpyHostToDevice, st));
#else
    (void)hslot;
    if (prg_fill(sw, tpow::STREAM_X, first * 32ULL, uint64_t(valid) * 1024u, S.x0[buf], st)) return -1;
#endif
    constexpr unsigned grid = kRows / 16;
    const unsigned rem_last = valid % grid ? valid % grid : (valid ? grid : 0u);
    const unsigned pad_last = (TPOW_EMBED_V4 && TPOW_SIDE_TOPO != 0 && rem_last > 0u && rem_last <= 12288u)
        ? ((rem_last + 95u) / 96u) * 96u : grid;
    const unsigned padded = valid ? ((valid - rem_last) + pad_last) : 0u;
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf, unsigned valid) {
    constexpr unsigned grid = kRows / 16;
    for (int g = 0; unsigned(g) * grid < valid; ++g) {
        const unsigned rem = valid - unsigned(g) * grid;
#if TPOW_EMBED_V4 && (TPOW_SIDE_TOPO != 0)
        if (rem <= 12288u) {
            if (run_grid_partial(buf, g, rem)) return -1;
            continue;
        }
#else
        (void)rem;
#endif
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g)) return -1;
    }
    return 0;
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
    }
    CK(cudaMalloc(&S.raw_w,   size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b,   size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.dist_u8, size_t(16) * 1024 * 1024 * sizeof(uint8_t)));
    CK(cudaMalloc(&S.perm,    size_t(4) * 4096 * sizeof(uint16_t)));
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
#if TPOW_EMBED_V4
    CK(cudaMallocHost(&S.h_embed_in, 4 * sizeof(tpow_embed_v4::EmbedInput)));
#endif
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO >= 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO == 3
    CK(cudaFuncSetAttribute(hidden<2, 4, false, true>,        cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true, true>,         cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true, true, false>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#else
    CK(cudaFuncSetAttribute(hidden<1, 8, false, true>,        cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 8, true, true>,         cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 8, false, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 8, true, true, false>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif
#endif
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN>,                      cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4>,                                cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, true>,                cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true>,                          cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#if TPOW_EMBED_V4 && (TPOW_SIDE_TOPO != 0)
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, false, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false, false, false>,           cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, true, false, false>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true, false, false>,            cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
#if TPOW_EMBED_V4 && (TPOW_SIDE_TOPO != 0)
        cudaFuncSetAttribute(hidden<2, 8, false, false, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, false, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true, false, false>,  cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8, true, false, false>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
#endif
        true) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8>, &probe_cfg) == cudaSuccess &&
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
            if (S.embed_op[buf].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w,
                                     S.layers[0].b, S.act[0], sm_count) != 0) return -1;
        }
    }
#endif
#if TPOW_AUX_OVERLAP
    CK(cudaStreamCreateWithPriority(&S.d2h, cudaStreamNonBlocking, least_prio));
    CK(cudaEventCreateWithFlags(&S.cpu_w_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.cpu_h_ready, cudaEventDisableTiming | cudaEventBlockingSync));
    CK(cudaMalloc(&S.d_cpu_model, sizeof(tpow_cpu::CpuModel)));
    CK(cudaMallocHost(&S.h_cpu_model, sizeof(tpow_cpu::CpuModel)));
    S.cpu_enabled = tpow_cpu::cpu_worker_init(S.h_cpu_model);
    if (!S.cpu_enabled) {
        cudaFree(S.d_cpu_model);         S.d_cpu_model = nullptr;
        cudaFreeHost(S.h_cpu_model);     S.h_cpu_model = nullptr;
        cudaEventDestroy(S.cpu_w_ready); S.cpu_w_ready = nullptr;
        cudaEventDestroy(S.cpu_h_ready); S.cpu_h_ready = nullptr;
        cudaStreamDestroy(S.d2h);        S.d2h = nullptr;
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (prepare_batch(sw, 0, kBatchUnits, buf, buf, S.stream)) return -1;
    }
    if (run_grids(0, kBatchUnits) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(sw, 0, kBatchUnits, 0, 0, S.stream) || run_grids(0, kBatchUnits)) return -1;
    }
    if (digest_batch(dmid, 0, kBatchUnits, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0][0], S.stream) != cudaSuccess ||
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

#if TPOW_AUX_OVERLAP
    const bool use_cpu = S.cpu_enabled && (n_units >= uint64_t(4) * kBatchUnits);
    if (use_cpu) {
        const unsigned len0 = kBatchUnits;
        tpow_cpu::cpu_worker_reset_run(sw, dmid, first_unit, n_units, len0);
        if (prepare_batch(sw, first_unit, len0, 0, 0, S.aux)) return -1;
        if (make_model(sw, S.stream, true)) return -1;
        tpow_cpu::cpu_worker_notify_dma_queued(wait_cpu_model_cb, S.cpu_h_ready);

        uint64_t batch_off[4] = {0ULL, 0ULL, 0ULL, 0ULL};
        unsigned batch_len[4] = {len0, 0u, 0u, 0u};
        for (uint64_t b = 0;; ++b) {
            const int slot = int(b & 1ULL), buf = slot % kBuffers;
            const int cur_idx = int(b & 3ULL), next_idx = int((b + 1ULL) & 3ULL);
            const unsigned cur_len = batch_len[cur_idx];
            if (cur_len > 0u) {
                const uint64_t cur_first = first_unit + batch_off[cur_idx];
                CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
                if (run_grids(buf, cur_len)) return -1;
                CK(cudaEventRecord(S.partials_ready[buf], S.stream));

                uint64_t next_off = 0ULL;
                const unsigned next_len = tpow_cpu::cpu_worker_claim_gpu_batch(kBatchUnits, &next_off);
                batch_off[next_idx] = next_off;
                batch_len[next_idx] = next_len;
                if (next_len > 0u) {
                    if (prepare_batch(sw, first_unit + next_off, next_len, buf ^ 1, next_idx, S.aux))
                        return -1;
                }
                CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
                if (digest_batch(dmid, cur_first, cur_len, slot, S.aux)) return -1;
            }
            if (b > 0ULL) {
                const int pslot = int((b - 1ULL) & 1ULL);
                const int prev_idx = int((b - 1ULL) & 3ULL);
                CK(cudaEventSynchronize(S.done[pslot]));
                if (emit(emit_ctx, S.hdig[pslot], batch_len[prev_idx]) != 0) return -1;
            }
            if (cur_len == 0u) break;
        }
        const uint8_t* tail_dig = nullptr;
        const uint64_t tail_cnt = tpow_cpu::cpu_worker_finish_and_get_tail(&tail_dig);
        if (tail_cnt > 0ULL) {
            if (emit(emit_ctx, tail_dig, tail_cnt) != 0) return -1;
        }
        return 0;
    }
#endif

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = n_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };

#if TPOW_AUX_OVERLAP
    // Copy-engine prepare on S.aux overlaps cleanly with S.stream make_model().
    if (prepare_batch(sw, first_unit, count(0), 0, 0, S.aux)) return -1;
#endif
    if (make_model(sw, S.stream, false)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1), buf = slot % kBuffers;
            const unsigned valid = count(b);
#if TPOW_AUX_OVERLAP
            CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
#else
            if (prepare_batch(sw, first, valid, buf, int(b & 3), S.stream)) return -1;
#endif
            if (run_grids(buf, valid)) return -1;
#if TPOW_AUX_OVERLAP
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1, int((b + 1) & 3), S.aux))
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
