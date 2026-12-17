// TPoW-v1 h100-nvl solver — Shot 6 Super-Stack (`7c5be059` 1,238.174 x `18db5df6` 1,236.729):
// - Cross-launch 4-strip fixed-column stationary-W schedule (TPOW_FIXED_COLUMNS=1): 128/132 CTAs stay on
//   one fixed column across all 128 tiles (127/128 reuse_w via t^14 ping-pong, startup bias preload, zero
//   main-grid tail skew); 4 tail side CTAs sweep strips 512..527 with x_reused_next L2::evict_normal.
// - Lockstep per-layer captured per-grid CUDA graphs (DUAL_STREAM=0) + cudaGraphUpload + S.part zero before X0.
// - 5/5-layer (L0..L4) Global-4096 Pure-Raw-Hamming pair-weighted (6.4/2.7) channel permutation via native
//   Hopper BMMA.168256.AND.POPC (CALL=0) + RNN(12) + OrientChain + 6-pass 24-perm 4-tuple polish +
//   coalesced uint4 SW128/bias_slot repack + fused pack_w5s_perm_kernel(..., P4) + per-layer w_ready[l].
// - In-kernel Hopper wins: 16x LDS.128 bias_slot preload/unpack (both !HEAD & HEAD), WG2 t=14->15
//   warpgroup_wait<1>() pipelining, ELECT=1 across all 7 compute kernels, TPOW_LITERAL_HINTS=1, W5
//   L2::evict_last, embed_panel_v4 ELECT=1/uint4-bias/g=0-overlap, and 512t ld.cs + 15x LDS.128 head_digest.

#ifndef NDEBUG
#define NDEBUG
#endif

#include "tpow_solver.h"
#include "tpow_device.cuh"
#include "booth_perm_v2.cuh"

#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1
#endif
#ifndef TPOW_FIXED_COLUMNS
#define TPOW_FIXED_COLUMNS 1
#endif
#ifndef TPOW_PERM
#define TPOW_PERM 1
#endif
#ifndef TPOW_LITERAL_HINTS
#define TPOW_LITERAL_HINTS 1
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif

#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>
#include <cstdint>
#include <cstdio>
#include <utility>

namespace {

#define CK(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { \
    fprintf(stderr, "CUDA %s:%d: %s\n", __FILE__, __LINE__, cudaGetErrorString(e_)); \
    return -1; } } while (0)

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRows = kMainTiles / 16 * 192;
constexpr int kRows = kMainRows + kSideTiles / 16 * 192;   // 202,752 rows = 528 x 384-row strips
constexpr int kBundle = 4;                                 // 50,688 units (51.9 MiB S.x0 < 60 MiB L2)
constexpr int kBatchUnits = kBundle * (kRows / 16);
static_assert(kMainBlocks == 112 && kSideBlocks == 20 && kTilesPerBlock == 128);
static_assert(kRows == (4 * kTilesPerBlock + 16) * 384);

constexpr uint64_t kEvictNormal = 0x1000000000000000ULL;
constexpr uint64_t kEvictFirst  = 0x12F0000000000000ULL;
constexpr uint64_t kEvictLast   = 0x14F0000000000000ULL;

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}
#endif

template<size_t... I>
__device__ __forceinline__ void mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
    if constexpr (sizeof...(I) == 128) MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
    else MMA_64x32x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Interleaved bias bijection for L1..L4: pairs adjacent m64n8 fragments into one aligned uint4 per lane.
__device__ __forceinline__ uint2 unpack_bias(const uint32_t* bias, int chunk, int lane) {
    const uint4 q = reinterpret_cast<const uint4*>(bias)[(chunk >> 1) * 4 + lane];
    return (chunk & 1) ? make_uint2(q.z, q.w) : make_uint2(q.x, q.y);
}

constexpr uint32_t kOffset = 1376256;
template<bool Preload = false>
__device__ __forceinline__ void epilogue_tile(uint32_t* c, int rt, int col,
                                              const uint32_t* bias, int8_t* y,
                                              const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int r_in_tile = (tid >> 5) * 16 + ((tid & 31) >> 2);
    const int lane = tid & 3;
    const int sw0 = (lane * 16) ^ ((r_in_tile & 7) * 16);
    const int sw1 = sw0 ^ 64;
    // 384-row blocked SW128 activation strips: [kRows/384][32][384][128 B].
    int8_t* const p0 = y + (size_t(rt >> 1) * 12288u + size_t(col >> 7) * 384u +
                            size_t((rt & 1) * 192 + r_in_tile)) * 128u;
    int8_t* const p1 = p0 + size_t(384) * 128u;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b;
            if constexpr (Preload) {
                b = (g == 0 && j < 4) ? prefetched[j] : unpack_bias(bias, g * 8 + j, lane);
            } else {
                b = *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            }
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
        int8_t* const dst0 = (g < 2 ? p0 : p1) + ((g & 1) ? sw1 : sw0);
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst0 + i * 1024), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
// Fallback K=64 embed writing 384-row blocked SW128 layout.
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
    int r = row + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        for (int j = 0; j < 8; ++j) {
            uint2 bv = unpack_bias(bias + col, g * 8 + j, lane);
            for (int i = 0; i < 2; ++i) {
                int idx = g * 32 + j * 4 + i * 2;
                v[i][j * 2]     = c[idx]     * tpow::Q_MUL + bv.x;
                v[i][j * 2 + 1] = c[idx + 1] * tpow::Q_MUL + bv.y;
            }
        }
        int channel = col + g * 64;
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            int rr = r + 8 * i;
            size_t pr = size_t((rr / 384) * 32 + (channel >> 7)) * 384u + size_t(rr % 384);
            int8_t* dst = y + pr * 128u + (((channel & 127) + lane * 16) ^ ((rr & 7) * 16));
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}
#endif

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned bar) {
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    const unsigned gate = 6 + ((bar >> 3) & 1);
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
        unsigned peer;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages        = 2;
constexpr int kXPanelBytes   = 192 * 128;                    //  24,576 B
constexpr int kWPanelBytes   = 256 * 128;                    //  32,768 B
constexpr int kPanelBytes    = kXPanelBytes + kWPanelBytes;  //  57,344 B
constexpr int kXStageBytes   = 2 * kXPanelBytes;             //  49,152 B
constexpr int kWStageBytes   = 2 * kWPanelBytes;             //  65,536 B
constexpr int kStageBytes    = kPanelBytes * 2;              // 114,688 B
constexpr int kBiasOffset    = kStages * (kStageBytes + 16); // 229,408 B
constexpr int kBiasBytes     = 256 * sizeof(uint32_t);       //   1,024 B
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes; // 231,456 B
constexpr int kSmem          = kHeadBarOffset + 32;          // 231,488 B

// Fused L4 -> L5 RS-WGMMA head with shared 8 KiB W5 slice, 16x LDS.128 bias_slot preload/unpack,
// and single elected 8 KiB cp.reduce.async.bulk per warpgroup (ELECT=1 across whole kernel).
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int rt, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg,
                                                 const uint2* primed, unsigned elected) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid >> 5;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = (kc == 0) ? primed[jj] : unpack_bias(bias, kc * 4 + jj, t);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.x;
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
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], descriptor(bsm + (kc / 4) * 4096 + (kc % 4) * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#else
    if (a[0][0] == 0xffffffffu && stage == 0xffffffffu) h[0] = a[0][0];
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
    if ((tid & 127) < 32 && elected) {
        uint32_t* dst = part + size_t(rt * 12 + warp) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
}

// Cross-launch Four-Strip Fixed-Column Stationary-W + Cluster<1,2> Side X-Multicast + Vertical Serpentine Tail:
// - Main (M=2, N=8 or portable N=4, 112 CTAs): 112 fixed-column CTAs covering Strips 0..2 (all 16 cols) + Strip 3 (cols 0..7).
// - Side (M=1, N=2, 20 CTAs = 10 x Cluster<1,2> X-multicast clusters, 50% side X HBM cut!):
//   * First 16 CTAs (clusters 0..7): Strip 3 cols 8..15, fixed column forever (127/128 reuse_w, 0 bias reloads, 0 barriers).
//     Clusters 0..3 own row_half=0 (cols 8..15 in pairs), clusters 4..7 own row_half=1 -> both CTAs in each cluster share identical rt!
//   * Last 4 CTAs (clusters 8..9): Vertical serpentine over strips 512..527 (16 row-tiles x 8 col-pairs per cluster,
//     120/127 reuse_w, 8 bias loads total, 0 epilogue barriers, L2::evict_normal for col_step < 7, 50% X-multicast cut!).
template<int M, int N>
__host__ __device__ __forceinline__ void stream_tile_coords(
    int block_idx, int it, int& rt, int& col, int& k_phase, int& bias_slot, bool& same_row, bool& same_col) {
    if constexpr (M == 1 && N == 2) {
        const unsigned c = unsigned(block_idx) & 1u;
        if (block_idx >= 16) {
            const unsigned tc = unsigned(block_idx - 16) >> 1;      // 0 or 1
            const unsigned col_step = unsigned(it) >> 4;           // 0..7 (8 col pairs)
            const unsigned row_in_col = (unsigned(it) & 15u) ^ ((col_step & 1u) ? 15u : 0u);
            rt = int(1024u + tc * 16u + row_in_col);
            col = int(col_step * 2u + c) * 256;
            k_phase = int(tc * 16u);
            bias_slot = int(col_step & 1u);
            same_col = (unsigned(it) & 15u) != 0u;                 // 120/127 reuse_w!
            same_row = (it != 0) && !same_col;                     // 7/127 turns!
            return;
        }
        const unsigned cl = unsigned(block_idx) >> 1;              // 0..7
        const unsigned row_half = cl >> 2;                         // 0 or 1
        const unsigned col_pair = cl & 3u;                         // 0..3 -> cols 8..15
        rt = int(4u * unsigned(it) + 3u) * 2 + int(row_half);
        col = int(8u + col_pair * 2u + c) * 256;
        k_phase = 24;
        bias_slot = 0;
        same_row = false;
        same_col = (it != 0);
        return;
    }
    const unsigned logical = unsigned(block_idx);
    const unsigned strip = logical >> 5;
    rt = int(4u * unsigned(it) + strip) * 2 + int(logical & 1u);
    col = int((logical >> 1) & 15u) * 256;
    k_phase = int(strip) * 8;
    bias_slot = 0;
    same_row = false;
    same_col = (it != 0);
}

// Supports main Cluster<2,8> / portable <2,4> (112 blocks) and side Cluster<1,2> X-multicast (20 blocks).
template<int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    constexpr bool kIsSide = (M == 1 && N == 2);
    constexpr int kXPart = 48;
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
        if constexpr (HEAD)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }

    const bool tail = kIsSide && (blockIdx.x >= 16);
    // Preload resident bias_slot-interleaved vector once before the loop on all 128 fixed-column CTAs.
    if (!tail && tid < 256) {
        int col_fixed;
        if constexpr (kIsSide) {
            const unsigned cl = unsigned(blockIdx.x) >> 1;
            col_fixed = int(8u + (cl & 3u) * 2u + (unsigned(blockIdx.x) & 1u)) * 256;
        } else {
            col_fixed = int((unsigned(blockIdx.x) >> 1) & 15u) * 256;
        }
        cached[tid] = bias[col_fixed + tid];
    }
    __syncthreads();
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));

    // Loop-invariant coordinates for the 112 main CTAs (avoid redundant recomputation per tile/K-step).
    const int main_strip   = int(unsigned(blockIdx.x) >> 5);
    const int main_col     = int((unsigned(blockIdx.x) >> 1) & 15u) * 256;
    const int main_k_phase = main_strip * 8;
    const int main_r       = int(unsigned(blockIdx.x) & 1u);

    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < unsigned(kTilesPerBlock)) {
            int rt, col, k_phase, bias_slot;
            bool same_row, same_col;
            if constexpr (!kIsSide) {
                rt = int(4u * it + unsigned(main_strip)) * 2 + main_r;
                col = main_col;
                k_phase = main_k_phase;
                bias_slot = 0;
                same_row = false;
                same_col = (it != 0u);
            } else {
                stream_tile_coords<M, N>(blockIdx.x, int(it), rt, col, k_phase, bias_slot, same_row, same_col);
            }

            const int s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            if (it > 0 || t >= kStages) {
                wait_stage(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            }
            const bool reuse_x = same_row && (t == 0 || (!HEAD && t == 1));
            const bool reuse_w = same_col && (t < kStages);
            const bool fetch_bias = tail && !same_col && (t == kStages);
            const unsigned tx_bytes = (reuse_x ? 0u : unsigned(kXStageBytes)) +
                                      (reuse_w ? 0u : unsigned(kWStageBytes)) +
                                      (fetch_bias ? unsigned(kBiasBytes) : 0u);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx_bytes) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(unsigned(__cvta_generic_to_shared(cached + bias_slot * 256))),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }

            const int kt = (it & 1u) ? int(t ^ 14u) : int(t);
            const int panel = (2 * kt + k_phase) & 31;

            if (!reuse_x) {
                // Keep 4-CTA vertical tail X (24 MiB) in 60 MiB L2 for col_step < 7 (7x reuse); evict_first on final pass.
                const bool x_reused_next = tail && ((it >> 4) < 7u);
#if TPOW_LITERAL_HINTS
                const uint64_t activation = x_reused_next ? kEvictNormal : kEvictFirst;
#else
                uint64_t activation;
                if (x_reused_next)
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                else
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
#endif
                const int8_t* input = x + size_t(((rt >> 1) * 32 + panel) * 384 + (rt & 1) * 192) * 128u;
                if constexpr (kIsSide) {
                    // Cluster<1,2> X-multicast: rank c sends panel c (24 KiB) to BOTH ranks (50% side X HBM cut!).
                    const int c = blockIdx.x & 1;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3, %4;"
                                 :: "r"(dst + c * kPanelBytes),
                                    "l"(input + size_t(c) * 384u * 128u),
                                    "r"(bar), "h"(uint16_t(0x3u)), "l"(activation) : "memory");
                } else {
                    const int r = blockIdx.x % M, c = blockIdx.x / M % N;
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    #pragma unroll
                    for (int slice = c; slice < 8; slice += N) {
                        int half = slice / 4, offset = (slice % 4) * kXPart;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 6144, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset * 128),
                                        "l"(input + (half * 384 + offset) * 128), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(activation) : "memory");
                    }
                }
            }

            if (!reuse_w) {
#if TPOW_LITERAL_HINTS
                const uint64_t policy = kEvictLast;
#else
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
#endif
                if constexpr (kIsSide) {
                    // Cluster<1,2>: each CTA has its own stationary W column (16 MiB L2-resident).
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        const int8_t* src = w + size_t((panel + p) * 4096 + col) * 128u;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes + 192 * 128), "l"(src),
                                        "r"(bar), "l"(policy) : "memory");
                    }
                } else {
                    const int r = blockIdx.x % M, c = blockIdx.x / M % N;
                    const int8_t* src = w + size_t((panel + r) * 4096 + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst + r * kPanelBytes + 192 * 128), "l"(src), "r"(bar),
                                    "h"(uint16_t(((1u << M) - 1) << (M * c))), "l"(policy) : "memory");
                }
            }
        }
    };

    issue(0u, 0u);

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, int(tid >> 7), 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);

    for (unsigned iter = 0; iter < unsigned(kTilesPerBlock); ++iter) {
        int rt, col, bias_slot;
        if constexpr (!kIsSide) {
            rt = int(4u * iter + unsigned(main_strip)) * 2 + main_r;
            col = main_col;
            bias_slot = 0;
        } else {
            int k_phase_tmp; bool sr_tmp, sc_tmp;
            stream_tile_coords<M, N>(blockIdx.x, int(iter), rt, col, k_phase_tmp, bias_slot, sr_tmp, sc_tmp);
            (void)k_phase_tmp; (void)sr_tmp; (void)sc_tmp;
        }

        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const auto* tile_bias = cached + bias_slot * 256;
        uint2 first_bias[4]{};

        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const int s = t % kStages;
            const bool defer_head_t0 = HEAD && (t == 0u) && (iter > 0u);
            if (!defer_head_t0) issue(iter + ((t + 1) >> 4), (t + 1) & 15u);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // WG2 pipelines K14 and K15 with 2 batches in flight, draining K14 via wait<1>() before release.
            const bool lead = (t == 14) && (wg == 2);
            const bool follow = (t == 15) && (wg == 2);
            if (t == 15 && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high | (ax + slab + j * 2), high | (bw + slab + j * 2), c, true,
                        std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            if (defer_head_t0) {
                if ((tid & 127u) < 32u) {
                    if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                    __syncwarp();
                }
                release_stage<M, N>(empty + 8);
                issue(iter, 1u);
            }
            if (t == 15 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (t == 15) {
                // Vectorized 16x LDS.128 preload of first 4 bias pairs (both !HEAD and HEAD).
                #pragma unroll
                for (int j = 0; j < 2; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 16 + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias[2 * j].x), "=r"(first_bias[2 * j].y),
                                   "=r"(first_bias[2 * j + 1].x), "=r"(first_bias[2 * j + 1].y)
                                 : "r"(src) : "memory");
                }
            }
            if (lead) continue;
            if (follow) {
                cute::warpgroup_wait<1>();
                release_stage<M, N>(empty);
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || t != 15) release_stage<M, N>(empty + 8 * s);
            if (HEAD && t == 15 && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            if (HEAD && t == 15 && wg == 2 && (tid & 127) < 32 && elected) {
                const unsigned hb = base + kHeadBarOffset;
                const uint64_t w5_hint = kEvictLast;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], 8192, [%2], %3;"
                             :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
                                "l"(reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192),
                                "r"(hb), "l"(w5_hint)
                             : "memory");
            }
        }
        if constexpr (HEAD) {
            head_epilogue_wg(c, rt, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, int(iter & 1u), wg, first_bias, elected);
        } else {
            epilogue_tile<true>(c, rt, col, tile_bias, y, first_bias, next);
            // Vertical serpentine tail switches bias_slot every 16 tiles (16 full tiles before slot reuse -> 0 barriers!).
            // Single proxy fence on tile 15 of each column guarantees generic-read -> async-TMA-write ordering 16 tiles later.
            if (tail && ((iter & 15u) == 15u)) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            }
        }
    }
    if constexpr (HEAD) {
        if ((tid & 127) < 32 && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// Swizzled W5 slices for RS-WGMMA head with zero-cost fused L4 channel un-permutation P4.
__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    int k_src = P4 ? int(P4[k_phys]) : k_phys;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + size_t(k_src)];
}

// 512-thread cooperative head requant + 16B-aligned (15x LDS.128) SHA-256 digest over reduced L5 partials.
constexpr int kDigestUnits = 32;
constexpr int kDigestThreads = 512;
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    __shared__ __align__(16) uint32_t sy[kDigestUnits][132];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    if (u0 >= units) return;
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
        y[(g * 32 + colx) / 2]       = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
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
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t w_ready[6] = {};
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op{};
#endif
    tpow_booth::BoothWorkspace booth{};
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    uint32_t* part = nullptr;   // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;       // packed W5 SW128 slices (128 KiB)
    int8_t* x0 = nullptr;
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
    for (unsigned l = 0; l < 6; ++l) {
        const LayerDev& L = S.layers[l];
        if (l < 5) {
#if TPOW_PERM
            if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, S.booth.raw_w, st)) return -1;
            if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4,    S.booth.raw_b, st)) return -1;
            CK(tpow_booth::permute_and_repack_layer(S.booth, int(l), L.in / 4, L.w, L.b, st));
#else
            if (l == 0) {
                if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(L.out) * L.in, S.booth.raw_w, st)) return -1;
                if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(L.out) * 4,    S.booth.raw_b, st)) return -1;
                tpow_booth::repack_l0_kernel<<<64, 256, 0, st>>>(
                    reinterpret_cast<const uint4*>(S.booth.raw_w), S.booth.raw_b, nullptr,
                    reinterpret_cast<uint4*>(L.w), L.b);
                CK(cudaGetLastError());
            } else {
                if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, S.booth.raw_w, st)) return -1;
                if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4,    S.booth.raw_b, st)) return -1;
                tpow_booth::repack_hidden_sw128_kernel<<<4096, 256, 0, st>>>(
                    S.booth.raw_w, S.booth.raw_b, nullptr, nullptr, L.w, L.b);
                CK(cudaGetLastError());
            }
#endif
        } else {
            if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(L.out) * L.in, L.w, st)) return -1;
            if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(L.out) * 4,    L.b, st)) return -1;
            const uint16_t* p4 =
#if TPOW_PERM
                S.booth.perm[0];  // l = 4 -> 4 & 1 == 0
#else
                nullptr;
#endif
            pack_w5s_perm_kernel<<<512, 256, 0, st>>>(L.w, p4, reinterpret_cast<uint8_t*>(S.w5p));
            CK(cudaGetLastError());
        }
        if (record_events) {
            CK(cudaEventRecord(S.w_ready[l], st));
        }
    }
    return 0;
}

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
// Lockstep per-layer side_done inside captured per-grid CUDA graphs (required for cross-launch Strip 3).
int run_grid(int g, bool wait_weights) {
    const unsigned off = unsigned(g) * (kRows / 16);
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
#if TPOW_EMBED_V4
    if (S.embed_op.run(S.stream, g * kRows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0 + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
    for (int j = 0; j < 4; ++j) {
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }
        CK(cudaEventRecord(S.input_ready, S.stream));
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));

        const bool head = j == 3;
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = S.part + size_t(off) * 512u;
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
        auto mainK = S.use_cluster16 ? (head ? &hidden<2, 8, true> : &hidden<2, 8, false>)
                                     : (head ? &hidden<2, 4, true> : &hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part));
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
        auto sideK = head ? &hidden<1, 2, true> : &hidden<1, 2, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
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

void try_capture_grid_graphs() {
    destroy_grid_graphs();
    for (int g = 0; g < kBundle; ++g) {
        cudaGraph_t graph = nullptr;
        if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        bool ok = run_grid(g, false) == 0;
        cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
        if (!ok || end != cudaSuccess || !graph ||
            cudaGraphInstantiate(&S.grid_graph[g], graph, nullptr, nullptr, 0) != cudaSuccess) {
            if (graph) cudaGraphDestroy(graph);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        cudaGraphDestroy(graph);
        (void)cudaGraphUpload(S.grid_graph[g], S.stream);
    }
    S.has_grid_graphs = true;
}
#endif

int compute_batch(const SeedWords& sw, const DigestMidstate& dmid,
                  uint64_t first_unit, int slot, unsigned valid, bool wait_weights) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    // Zero S.part BEFORE prg_fill(S.x0) so Grid 0 13 MiB S.x0 stays hot in 60 MiB L2.
    CK(cudaMemsetAsync(S.part, 0, size_t(valid) * 2048u, S.stream));
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    int g = 0;
    for (unsigned off = 0; off < valid; off += kRows / 16, ++g) {
#if TPOW_GRID_GRAPHS
        if (!wait_weights && S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[g], S.stream));
            continue;
        }
#endif
        if (run_grid(g, wait_weights) != 0) return -1;
    }
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, 0, S.stream>>>(
        dmid, first_unit, valid, S.part, S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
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
    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.side, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.aux, cudaStreamNonBlocking));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(tpow_booth::alloc_workspace(S.booth));
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.x0, size_t(kBatchUnits) * 1024));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<1, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    {
        cudaError_t e1 = cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem);
        cudaError_t e2 = cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem);
        cudaError_t e3 = cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1);
        cudaError_t e4 = cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1);
        if (e1 == cudaSuccess && e2 == cudaSuccess && e3 == cudaSuccess && e4 == cudaSuccess) {
            cudaLaunchConfig_t cfg{};
            cfg.gridDim = kMainBlocks;
            cfg.blockDim = 384;
            cfg.dynamicSmemBytes = kSmem;
            int active = 0;
            if (cudaOccupancyMaxActiveClusters(&active, hidden<2, 8>, &cfg) == cudaSuccess && active >= 7) {
                S.use_cluster16 = true;
            }
        }
        (void)cudaGetLastError();
    }
#endif

#if TPOW_EMBED_V4
    {
        int dev = 0, sm_count = 132;
        (void)cudaGetDevice(&dev);
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, dev);
        if (S.embed_op.init(kRows, kBundle * kRows, S.x0, S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0)
            return -1;
    }
#endif

    // Warm up every kernel and pre-capture per-grid CUDA graphs.
    // A failed 16-block cluster launch falls back cleanly to portable Cluster<2,4>.
    uint8_t warm[32]{};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0 ||
        cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs) {
        if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0 ||
            cudaStreamSynchronize(S.stream) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
        }
    }
#endif
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit >= limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    if (make_model(sw, S.aux, true)) return -1;

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            uint64_t remaining = n_units - b * kBatchUnits;
            unsigned valid = remaining < kBatchUnits ? unsigned(remaining) : kBatchUnits;
            if (compute_batch(sw, dmid, first_unit + b * kBatchUnits, int(b & 1), valid, b == 0)) return -1;
            CK(cudaEventRecord(S.done[b & 1], S.stream));
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t k = n_units - pb * kBatchUnits;
            if (k > kBatchUnits) k = kBatchUnits;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}
