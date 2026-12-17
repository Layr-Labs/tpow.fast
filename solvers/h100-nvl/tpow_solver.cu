// TPoW-v1 Hopper sm_90a solver (Shot 7 Breakthrough: Full 16-Way X-Multicast Cluster<1,16> + Cluster<1,2>):
// - Main grid (112 SMs = 7 x Cluster<1,16,1>, portable fallback 14 x Cluster<1,8,1>):
//   * 16-way X multicast (mask 0xFFFF, 3 KiB/CTA) cuts main-grid HBM3 X reads by 50% (1.00x HBM3 reads!)
//   * 100% fixed column (col = (blockIdx.x & 15) * 256), 127/128 reuse_w, 0 bias reloads, 0 epilogue barriers
// - Side grid (20 SMs = 10 x Cluster<1,2,1>, row-disjoint rt = 896..1055):
//   * First 16 CTAs (8 x Cluster<1,2>): all 16 cols co-process 1 contiguous 768 KiB row-tile in L2 (1.00x HBM3 X, 127/128 reuse_w)
//   * Last 4 CTAs (2 x Cluster<1,2>): Vertical Serpentine over 16 row-tiles x 8 col-pairs (120/127 reuse_w, 8 bias, 0 barriers, L2 normal X)
// - Contiguous [48 KiB X | 64 KiB W] SMEM + [16][16][64 KiB] W + [1056][16][48 KiB] X -> ONLY 2 cp.async.bulk ops/stage!
// - Zero-spill overlapped L4 HEAD: defers wait_group.read 0 + release_stage(1) + issue(iter,1) behind stage-0 8x IGMMA!
// - 5/5-layer P0..P4 native BMMA.168256.AND.POPC (CALL=0) 2-Level N-Quad RNN + EL=1 + 16x LDS.128 (hidden & embed) + 512t head_digest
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

#ifndef TPOW_HEAD_OVERLAP
#define TPOW_HEAD_OVERLAP 0       // 1: Defer HEAD wait_group.read 0 + release(1) + issue(iter,1) into t=0 behind stage-0 8x IGMMA
#endif
#ifndef TPOW_WG2_PIPE
#define TPOW_WG2_PIPE 1           // 1: WG2 t=14->15 warpgroup_wait<1>() pipelined drain
#endif
#ifndef TPOW_BIAS_V4
#define TPOW_BIAS_V4 1            // 1: 16x LDS.128 interleaved bias in both hidden & embed_panel_v4
#endif
#ifndef TPOW_QUAD_MODE
#define TPOW_QUAD_MODE 0          // 0: pure N-quad bridge (even -312.7 / qIn -308.4); 2: balanced 8x (qAll6 -181.8)
#endif
#ifndef TPOW_BUNDLE
#define TPOW_BUNDLE 4
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif

#include "embed_panel_v4.cuh"
#include "nquad_perm.cuh"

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

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRowTiles = kMainTiles / 16;          // 896
constexpr int kSideRowTiles = kSideTiles / 16;          // 160 (128 fixed + 32 tail)
constexpr int kRowTiles = kMainRowTiles + kSideRowTiles;// 1,056
constexpr int kRows = kRowTiles * 192;                  // 202,752
constexpr int kGridUnits = kRows / 16;                  // 12,672
constexpr int kBundle = TPOW_BUNDLE;
constexpr int kBatchUnits = kBundle * kGridUnits;
static_assert(kMainBlocks == 112 && kSideBlocks == 20 && kTilesPerBlock == 128);
static_assert(kMainRowTiles == 7 * 128 && kSideRowTiles == 128 + 32);

constexpr uint64_t kL2EvictNormal = 0x1000000000000000ULL;
constexpr uint64_t kL2EvictFirst  = 0x12F0000000000000ULL;
constexpr uint64_t kL2EvictLast   = 0x14F0000000000000ULL;

// ── WGMMA & synchronization helpers ──────────────────────────────────────────

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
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
    if constexpr (sizeof...(I) == 128) MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
    else MMA_64x32x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

constexpr uint32_t kOffset = 1376256;

#if TPOW_BIAS_V4
__device__ __forceinline__ uint2 load_bias_pair(const uint32_t* bias, int chunk, int lane) {
    const uint4 q = reinterpret_cast<const uint4*>(bias)[(chunk >> 1) * 4 + lane];
    return (chunk & 1) ? make_uint2(q.z, q.w) : make_uint2(q.x, q.y);
}
#else
__device__ __forceinline__ uint2 load_bias_pair(const uint32_t* bias, int chunk, int lane) {
    return *reinterpret_cast<const uint2*>(bias + chunk * 8 + lane * 2);
}
#endif

// Epilogue writing directly into 192-row blocked contiguous-stage SW128 layout:
// y[rt][stage 0..15][half 0..1][local_r 0..191][128 B SW128]
template<bool Preload = false>
__device__ __forceinline__ void epilogue_tile(uint32_t* c, int rt, int col_tile,
                                              const uint32_t* bias, int8_t* y,
                                              const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int local_r = tid / 32 * 16 + (tid & 31) / 4;
    const int lane = tid & 3;
    int8_t* stage_base = y + size_t(rt) * 786432u + size_t(col_tile) * 49152u + size_t(local_r) * 128u;
    const int swz = (local_r & 7) * 16;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j] : load_bias_pair(bias, g * 8 + j, lane);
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
        int8_t* dst0 = stage_base + size_t(g >> 1) * 24576u + ((((g & 1) * 64 + lane * 16) ^ swz));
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

// Pure 1D Cluster<1, N, 1> stage release (NO rank/modulo branches, just lane < N!)
template<int N>
__device__ __forceinline__ void release_stage_1d(unsigned bar) {
    const unsigned lane = threadIdx.x & 127u;
    if (lane >= 32u) return;
    const unsigned gate = 6u + ((bar >> 3) & 1u);
    if (threadIdx.x >= 128u) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (lane < unsigned(N)) {
        unsigned peer;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kXPanelBytes = 192 * 128;                      //  24,576 B
constexpr int kWPanelBytes = 256 * 128;                      //  32,768 B
constexpr int kXStageBytes = 2 * kXPanelBytes;               //  49,152 B (contiguous [2][192][128])
constexpr int kWStageBytes = 2 * kWPanelBytes;               //  65,536 B (contiguous [2][256][128])
constexpr int kStageBytes  = kXStageBytes + kWStageBytes;    // 114,688 B ([48 KiB X | 64 KiB W])
constexpr int kBiasOffset  = kStages * (kStageBytes + 16);   // 229,408 B
constexpr int kBiasBytes   = 256 * sizeof(uint32_t);         //   1,024 B
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes; // 231,456 B
constexpr int kSmem        = kHeadBarOffset + 32;            // 231,488 B
static_assert(kSmem <= 232448, "Fits Hopper 227 KiB dynamic SMEM");

// Fused L4 -> L5 RS-WGMMA head in [48 KiB X | 64 KiB W] SMEM:
// - Shared 8 KiB W5 sits at WG2's retired panel-1 A slab: stage + 24576 + 2 * 8192 = stage + 40960!
// - Output partial slabs sit at stage + warp * 2048 = [0..24575], 100% disjoint from W5 (40960) AND W (49152..114687)!
template<bool DEFER_WAIT>
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int rt, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg, unsigned elected,
                                                 const uint2* primed) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    [[maybe_unused]] uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const int chunk = kc * 4 + jj;
            uint2 b = (chunk < 4) ? primed[chunk] : load_bias_pair(bias, chunk, t);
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
    const unsigned bsm = stage + 40960u;
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], descriptor(bsm + (kc / 4) * 4096 + (kc % 4) * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#else
    (void)a[0][0];
    (void)descriptor(bsm);
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    const unsigned slab = stage + warp * 2048;
    const unsigned wg_slab = stage + wg * 8192;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127) < 32 && elected) {
        uint32_t* dst = part + size_t(rt * 12 + wg * 4) * 512u;
        if constexpr (DEFER_WAIT) {
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                         "cp.async.bulk.commit_group;"
                         :: "l"(dst), "r"(wg_slab) : "memory");
        } else {
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                         "cp.async.bulk.commit_group;\n"
                         "cp.async.bulk.wait_group.read 0;"
                         :: "l"(dst), "r"(wg_slab) : "memory");
        }
    }
    if constexpr (!DEFER_WAIT) {
        __syncwarp();
    }
}

// 100% Row-Disjoint 1.00x-HBM3 Schedule:
// - Main N=16 (112 CTAs = 7 x Cluster<1,16>): owns rt = 0..895 (rt = 7*it + cl), fixed col_tile = c_cta (0..15)
// - Main N=8  (112 CTAs = 14 x Cluster<1,8>): owns rt = 0..895 (rt = 7*it + (cl>>1)), fixed col_tile = (cl&1)*8 + c_cta
// - Side N=2  ( 20 CTAs = 10 x Cluster<1,2>): owns rt = 896..1055:
//   * First 16 CTAs (cl 0..7): all 16 cols co-process rt = 896 + it (1 contiguous 768 KiB tile hot in L2!), k_phase_stage = 12
//   * Last  4 CTAs (cl 8..9): Vertical Serpentine over 16 tiles (cl8: 1024..1039, cl9: 1040..1055) x 8 col-pairs (120/127 reuse_w, 0 barriers!)
template<int N>
__host__ __device__ __forceinline__ void tile_coords_1d(
    int block_idx, int it, int& rt, int& col_tile, int& k_phase_stage, int& bias_slot,
    bool& same_row, bool& same_col, bool& x_l2_keep) {
    if constexpr (N == 16) {
        const int cl = block_idx >> 4;    // 0..6
        rt = it * 7 + cl;                 // 0..895
        col_tile = block_idx & 15;        // 0..15 fixed forever
        k_phase_stage = (cl & 3) * 4;     // 0, 4, 8, 12
        bias_slot = 0;
        same_row = false;
        same_col = (it != 0);
        x_l2_keep = false;
    } else if constexpr (N == 8) {
        const int cl = block_idx >> 3;    // 0..13
        const int pair = cl >> 1;         // 0..6
        rt = it * 7 + pair;               // 0..895
        col_tile = (cl & 1) * 8 + (block_idx & 7);
        k_phase_stage = (pair & 3) * 4;
        bias_slot = 0;
        same_row = false;
        same_col = (it != 0);
        x_l2_keep = false;
    } else {
        static_assert(N == 2);
        const int cl = block_idx >> 1;    // 0..9
        const int c_in = block_idx & 1;   // 0..1
        if (cl < 8) {
            rt = kMainRowTiles + it;      // 896..1023 (all 8 clusters share 1 contiguous 768 KiB tile in L2!)
            col_tile = cl * 2 + c_in;     // 0..15 fixed forever
            k_phase_stage = 12;           // synchronized across cl 0..7 so 768 KiB tile hits L2 8x!
            bias_slot = 0;
            same_row = false;
            same_col = (it != 0);
            x_l2_keep = (cl < 7);         // keep in L2 for sibling clusters; cl==7 flushes!
        } else {
            // Vertical Serpentine for 4 tail CTAs (cl 8 -> rt 1024..1039, cl 9 -> rt 1040..1055)
            const int col_step = it >> 4; // 0..7
            const int row_in_col = (it & 15) ^ ((col_step & 1) ? 15 : 0);
            rt = kMainRowTiles + 128 + (cl - 8) * 16 + row_in_col;
            col_tile = col_step * 2 + c_in;
            k_phase_stage = (cl - 8) * 8;
            bias_slot = col_step & 1;
            same_col = (it & 15) != 0;
            same_row = (it != 0) && !same_col;
            x_l2_keep = (col_step < 7);   // 32 row-tiles = 24 MiB fits 60 MiB L2, flush on col_step==7
        }
    }
}

template<int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(N, 1, 1)
hidden_1d(const int8_t* __restrict__ x,
          const int8_t* __restrict__ w,
          const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
          const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(N == 16 || N == 8 || N == 2);
    constexpr unsigned kXSlice = unsigned(kXStageBytes) / unsigned(N); // 3072 (N=16), 6144 (N=8), 24576 (N=2)
    constexpr uint16_t kXMask = uint16_t((1u << N) - 1u);              // 0xFFFF, 0x00FF, 0x0003
    static_assert(kXStageBytes % N == 0 && (kXSlice % 16 == 0));

    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);

    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(N));
        }
        if constexpr (HEAD)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }

    const bool tail = (N == 2) && (blockIdx.x >= 16u);
    int fixed_col_tile = 0;
    if constexpr (N == 16) fixed_col_tile = int(blockIdx.x & 15u);
    else if constexpr (N == 8) fixed_col_tile = int(((blockIdx.x >> 3) & 1u) * 8u + (blockIdx.x & 7u));
    else fixed_col_tile = int(blockIdx.x);

    if (!tail && tid < 256u) {
        cached[tid] = bias[fixed_col_tile * 256 + int(tid)];
    }
    __syncthreads();
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));

    const unsigned c_cta = blockIdx.x % unsigned(N);
    const unsigned x_slice_off = c_cta * kXSlice;

    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32u && elected && it < unsigned(kTilesPerBlock)) {
            int rt, col_tile, k_phase_stage, bias_slot;
            bool same_row, same_col, x_l2_keep;
            tile_coords_1d<N>(int(blockIdx.x), int(it), rt, col_tile, k_phase_stage, bias_slot,
                              same_row, same_col, x_l2_keep);

            const int s = int(t & 1u);
            const unsigned dst = base + unsigned(s) * kStageBytes;
            const unsigned bar = ready + 8u * unsigned(s);
            if (it > 0u || t >= unsigned(kStages)) {
                wait_stage(empty + 8u * unsigned(s), 1 ^ int((t >> 1) & 1u));
            }
            const bool reuse_x = (N == 2) && same_row && (t == 0u || (!HEAD && t == 1u));
            const bool reuse_w = same_col && (t < unsigned(kStages));
            const bool fetch_bias = (N == 2) && tail && !same_col && (t == unsigned(kStages));
            const unsigned tx_bytes = (reuse_x ? 0u : unsigned(kXStageBytes)) +
                                      (reuse_w ? 0u : unsigned(kWStageBytes)) +
                                      (fetch_bias ? unsigned(kBiasBytes) : 0u);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx_bytes) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(unsigned(__cvta_generic_to_shared(cached + bias_slot * 256))),
                                "l"(bias + col_tile * 256), "r"(bar), "n"(kBiasBytes) : "memory");
            }

            const int kt = (it & 1u) ? int(t ^ 14u) : int(t);
            const int stage_k = (kt + k_phase_stage) & 15;

            if (!reuse_x) {
                const uint64_t activation = x_l2_keep ? kL2EvictNormal : kL2EvictFirst;
                const int8_t* x_src = x + (size_t(rt) * 16u + size_t(stage_k)) * 49152u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %2, [%3], %4, %5;"
                             :: "r"(dst + x_slice_off), "l"(x_src + x_slice_off), "n"(kXSlice),
                                "r"(bar), "h"(kXMask), "l"(activation) : "memory");
            }
            if (!reuse_w) {
                const int8_t* w_src = w + ((size_t(stage_k) * 16u + size_t(col_tile)) << 16);
                asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1], 65536, [%2], %3;"
                             :: "r"(dst + kXStageBytes), "l"(w_src), "r"(bar), "l"(kL2EvictLast) : "memory");
            }
        }
    };
    issue(0u, 0u);

    uint32_t next[128];
    if constexpr (!HEAD) {
        #pragma unroll
        for (auto& v : next) v = kOffset;
    }

    const int wg = __shfl_sync(0xffffffffu, int(tid / 128u), 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + uint32_t(wg) * (64u * 8u); // WG offset in 16 B units inside 24 KiB panel
    const uint32_t bw = low + (kXStageBytes / 16u);      // W starts at +49,152 B = +3,072 (16 B units)
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);

    for (unsigned iter = 0; iter < unsigned(kTilesPerBlock); ++iter) {
        int rt, col_tile, k_phase_stage, bias_slot;
        bool same_row, same_col, x_l2_keep;
        tile_coords_1d<N>(int(blockIdx.x), int(iter), rt, col_tile, k_phase_stage, bias_slot,
                          same_row, same_col, x_l2_keep);
        const auto* tile_bias = cached + bias_slot * 256;

        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        uint2 first_bias[4]{};

        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const int s = int(t & 1u);
            const bool defer_head_t0 = HEAD && TPOW_HEAD_OVERLAP && (t == 0u) && (iter > 0u);
            if (!defer_head_t0) {
                issue(iter + ((t + 1u) >> 4), (t + 1u) & 15u);
            }
            wait_stage(ready + 8u * unsigned(s), int((t >> 1) & 1u));

            const bool lead = TPOW_WG2_PIPE && (t == 14u) && (wg == 2);
            const bool follow = TPOW_WG2_PIPE && (t == 15u) && (wg == 2);
            if (t == 15u && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            if (!follow) {
                #pragma unroll
                for (int i = 0; i < 128; ++i) cute::warpgroup_fence_operand(c[i]);
            }
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const uint32_t ax_p = ax + uint32_t(s * kStageBytes + i * kXPanelBytes) / 16u;
                const uint32_t bw_p = bw + uint32_t(s * kStageBytes + i * kWPanelBytes) / 16u;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high | (ax_p + uint32_t(j * 2)), high | (bw_p + uint32_t(j * 2)),
                        c, true, std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();

            if (defer_head_t0) {
                // Hidden 100% behind stage-0's 3,072-cycle 8x IGMMA batch!
                if ((tid & 127u) < 32u) {
                    if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                    __syncwarp();
                }
                release_stage_1d<N>(empty + 8u);
                issue(iter, 1u);
            }

            if constexpr (HEAD) {
                if (t == 12u && tid < 64u) {
                    asm volatile("prefetch.global.L2 [%0];"
                                 :: "l"(reinterpret_cast<const char*>(w5p) + size_t(col_tile) * 8192u + size_t(tid) * 128u));
                }
            }
            if (t == 15u && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (t == 15u) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) first_bias[j] = load_bias_pair(tile_bias, j, int(tid & 3u));
            }
            if (lead) continue;
            if (follow) {
                cute::warpgroup_wait<1>();
                release_stage_1d<N>(empty);
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (int i = 0; i < 128; ++i) cute::warpgroup_fence_operand(c[i]);

            if (!HEAD || t != 15u) {
                release_stage_1d<N>(empty + 8u * unsigned(s));
            }
            if constexpr (HEAD) {
                if (t == 15u && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                if (t == 15u && (tid & ~31u) == 256u && elected) {
                    const unsigned hb = base + kHeadBarOffset;
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 8192, [%2], %3;"
                                 :: "r"(base + kStageBytes + 40960u),
                                    "l"(reinterpret_cast<const char*>(w5p) + size_t(col_tile) * 8192u),
                                    "r"(hb), "l"(kL2EvictLast)
                                 : "memory");
                }
            }
        }

        if constexpr (HEAD) {
            head_epilogue_wg<TPOW_HEAD_OVERLAP != 0>(
                c, rt, tile_bias, part, base + kStageBytes,
                base + kHeadBarOffset, int(iter & 1u), wg, elected, first_bias);
            if constexpr (!TPOW_HEAD_OVERLAP) {
                release_stage_1d<N>(empty + 8u);
            }
        } else {
            epilogue_tile<true>(c, rt, col_tile, tile_bias, y, first_bias, next);
            if (tail && ((iter & 15u) == 15u)) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                __syncthreads();
            }
        }
    }
    if constexpr (HEAD) {
        if ((tid & 127u) < 32u && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// 512-thread streaming ld.global.cs head_digest_kernel (15x LDS.128)
constexpr int kDigestUnits = 32;
constexpr int kDigestThreads = 512;
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    __shared__ __align__(16) uint32_t sy[kDigestUnits][132];
    __shared__ uint32_t sb[32];
    const uint32_t tid = threadIdx.x;
    if (tid < 32u) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t u0 = blockIdx.x * uint32_t(kDigestUnits);
    if (u0 >= units) return;
    const uint32_t cnt = units - u0 < uint32_t(kDigestUnits) ? units - u0 : uint32_t(kDigestUnits);
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0) * 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += uint32_t(kDigestThreads)) {
        uint4 v;
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i));
        uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
        uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
        uint32_t bx = sb[colx], by = sb[colx + 1];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[(g * 32u + colx) / 2u]       = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
        y[((g + 8u) * 32u + colx) / 2u] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
    }
    __syncthreads();
    if (tid < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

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
    cudaStream_t aux_l[4] = {};
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t model_ready = nullptr;
    cudaEvent_t perm_done[4] = {};
    bool use_cluster16 = false;
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u, TPOW_BIAS_V4 != 0> embed_op{};
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    tpow_perm::Workspace perm_ws[4];
    uint32_t* raw_b0 = nullptr;
    uint32_t* part = nullptr;
    uint2* w5p = nullptr;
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

// Parallel 4-layer BMMA.168256.AND.POPC 2-Level N-Quad RNN (L1..L4 concurrent on aux_l[0..3], P0 = identity).
// Synchronizes once via S.model_ready before Grid 0 -> zero S.aux SM preemption + Batch-0 cudaGraphLaunch!
int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
    // 1. Launch all four 4096x4096 hidden layers L1..L4 concurrently on S.aux_l[0..3].
    for (int i = 0; i < 4; ++i) {
        const unsigned l = unsigned(i + 1);
        const LayerDev& L = S.layers[l];
        cudaStream_t ls = S.aux_l[i];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, S.perm_ws[i].raw_w, ls)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4,    S.perm_ws[i].raw_b, ls)) return -1;
        CK((tpow_perm::compute_perm_only<TPOW_QUAD_MODE>(S.perm_ws[i], L.in / 4, ls)));
        CK(cudaEventRecord(S.perm_done[i], ls));
    }
    // 2. Overlap L0 (P0 = identity, bias_slot-interleaved b0) + L5 PRG fills on st while L1..L4 search runs.
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4, S.raw_b0, st)) return -1;
    tpow_perm::repack_b0_bias_slot_kernel<TPOW_BIAS_V4 != 0><<<16, 256, 0, st>>>(S.raw_b0, S.layers[0].b);
    CK(cudaGetLastError());
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4, S.layers[5].b, st)) return -1;
    // 3. Join all 4 parallel permutation streams, repack W1..W4 into contiguous 64 KiB stages + fused W5(P4).
    for (int i = 0; i < 4; ++i) {
        CK(cudaStreamWaitEvent(st, S.perm_done[i], 0));
    }
    for (int i = 0; i < 4; ++i) {
        const LayerDev& L = S.layers[i + 1];
        const uint16_t* p_in = (i == 0) ? nullptr : S.perm_ws[i - 1].perm_out;
        tpow_perm::repack_hidden_stage64k_kernel<TPOW_BIAS_V4 != 0><<<4096, 256, 0, st>>>(
            S.perm_ws[i].raw_w, S.perm_ws[i].raw_b, S.perm_ws[i].perm_out, p_in, L.w, L.b);
        CK(cudaGetLastError());
    }
    tpow_perm::pack_w5s_perm_kernel<<<512, 256, 0, st>>>(
        S.layers[5].w, S.perm_ws[3].perm_out, reinterpret_cast<uint8_t*>(S.w5p));
    CK(cudaGetLastError());
    if (record_events) {
        CK(cudaEventRecord(S.model_ready, st));
    }
    return 0;
}

int run_grid(int g) {
    const unsigned off = unsigned(g) * kGridUnits;
    if (S.embed_op.run(S.stream, g * kRows) != 0) return -1;
    for (int j = 0; j < 4; ++j) {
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
        auto mainK = S.use_cluster16 ? (head ? &hidden_1d<16, true> : &hidden_1d<16, false>)
                                     : (head ? &hidden_1d<8,  true> : &hidden_1d<8,  false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              static_cast<const uint2*>(S.w5p), part));
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
        auto sideK = head ? &hidden_1d<2, true> : &hidden_1d<2, false>;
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
        bool ok = run_grid(g) == 0;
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
    CK(cudaMemsetAsync(S.part, 0, size_t(valid) * 2048u, S.stream));
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    if (wait_weights) {
        CK(cudaStreamWaitEvent(S.stream, S.model_ready, 0));
    }
    int g = 0;
    for (unsigned off = 0; off < valid; off += kGridUnits, ++g) {
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[g], S.stream));
            continue;
        }
#endif
        if (run_grid(g) != 0) return -1;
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
    for (int i = 0; i < 4; ++i) {
        CK(cudaStreamCreateWithFlags(&S.aux_l[i], cudaStreamNonBlocking));
        CK(cudaEventCreateWithFlags(&S.perm_done[i], cudaEventDisableTiming));
    }
    CK(cudaEventCreateWithFlags(&S.model_ready, cudaEventDisableTiming));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in  = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    for (int i = 0; i < 4; ++i) {
        CK(tpow_perm::alloc_workspace(S.perm_ws[i]));
    }
    CK(cudaMalloc(&S.raw_b0, 4096u * 4u));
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

    CK(cudaFuncSetAttribute(hidden_1d<2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden_1d<8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden_1d<2, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden_1d<8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden_1d<16>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden_1d<16>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden_1d<16, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden_1d<16, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden_1d<16>, &probe_cfg) == cudaSuccess &&
            num_clusters >= 7) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    {
        int dev = 0, sm_count = 132;
        (void)cudaGetDevice(&dev);
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, dev);
        if (S.embed_op.init(kRows, kBatchUnits * 16, S.x0, S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0)
            return -1;
    }

    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    CK(cudaMemsetAsync(S.x0, 0, size_t(kBatchUnits) * 1024u, S.stream));
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048u, S.stream));
    if (make_model(sw, S.stream, false)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kGridUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (compute_batch(sw, dmid, 0, 0, kGridUnits, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs) {
        if (cudaStreamSynchronize(S.stream) != cudaSuccess) {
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
