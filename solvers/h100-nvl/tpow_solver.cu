// TPoW-v1 Hopper sm_90a solver:
// - Three warpgroups, 192x256x256 Cluster<2,8,1> + Cluster<2,1,1> persistent WGMMA (portable Cluster<2,4,1> fallback)
// - Preswizzled SW128 128-byte panels in 384-row blocked activation storage for linear cp.async.bulk multicast
// - Four adjacent 384-row strips with fixed weight columns and a four-CTA serpentine tail
// - Elected producer, per-slot 1-warp stage release gate, overlapped epilogue + accumulator offset preload, resident bias
// - Shared 8 KiB W5 slice + single 8 KiB cp.reduce.async.bulk per warpgroup in fused L4->L5 RS-WGMMA projection
// - Pipelined per-layer Hopper 1-bit Tensor Core BMMA.168256.AND.POPC full-4096 raw-Hamming pair-refined channel permutation (W0..W4)
// - 132-SM resident-W0/b0 L0 embed + uploaded per-grid CUDA graphs + 256-thread 16B-aligned SHA-256 digest + BlockingSync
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

#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1       // 1: 132-SM 192x256x64 embed with 8 resident W0 panels -> 384-row blocked SW128
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1    // 1: per-grid CUDA graphs (embed + L1..L4/head), direct-launch fallback
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#ifndef TPOW_FIXED_COLUMNS
#define TPOW_FIXED_COLUMNS 1  // Set to zero for the separate main/side row ranges.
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

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

// Divide the output tiles across two concurrent grids on H100 NVL (132 SMs).
// - Main grid: 112 blocks = 7 x 16-block Cluster<2,8,1> (or portable fallback: 14 x 8-block Cluster<2,4,1>)
// - Side grid:  20 blocks = 10 x 2-block Cluster<2,1,1>
constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRowTiles = kMainTiles / 16;          // 896 (448 row-pairs of 384 rows)
constexpr int kSideRowTiles = kSideTiles / 16;          // 160 ( 80 row-pairs of 384 rows)
constexpr int kMainRows = kMainRowTiles * 192;          // 172,032
constexpr int kRows = (kMainRowTiles + kSideRowTiles) * 192; // 202,752 (528 blocks of 384 rows)
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * (kRows / 16);
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kMainBlocks % 8 == 0 && kSideBlocks % 2 == 0);
static_assert(kMainRows % 384 == 0 && kRows % 384 == 0);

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

// Fold -kOffset into the bias before multiplying by Q_MUL.
constexpr uint32_t kOffset = 1376256;

// Epilogue storing into 384-row blocked SW128 32-panel layout for 192-row tile index rt:
// panel_row(panel, rt * 192 + dr) = ((rt >> 1) * 32 + panel) * 384 + (rt & 1) * 192 + dr
template<bool Preload = false>
__device__ __forceinline__ void epilogue_tile(uint32_t* c, int rt, int col,
                                              const uint32_t* bias, int8_t* y,
                                              const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int local_r = tid / 32 * 16 + (tid & 31) / 4;
    const int r = rt * 192 + local_r;
    const int lane = tid & 3;
    const int blk384 = rt >> 1;
    const int base_in_384 = (rt & 1) * 192 + local_r;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && g == 0 && j < 4) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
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
        const int channel = col + g * 64;
        const size_t panel_base = size_t(blk384 * 32 + (channel >> 7)) * 384u + size_t(base_in_384);
        int8_t* dst0 = y + panel_base * 128u + (((channel & 127) + lane * 16) ^ ((r & 7) * 16));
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
            uint2 bv = *reinterpret_cast<const uint2*>(bias + col + g * 64 + j * 8 + lane * 2);
            for (int i = 0; i < 2; ++i) {
                int ai = g * 32 + j * 4 + i * 2;
                v[i][j * 2]     = c[ai]     * tpow::Q_MUL + bv.x;
                v[i][j * 2 + 1] = c[ai + 1] * tpow::Q_MUL + bv.y;
            }
        }
        int channel = col + g * 64;
        for (int i = 0; i < 2; ++i) {
            int rr = r + 8 * i;
            size_t pr = size_t((rr / 384) * 32 + (channel >> 7)) * 384u + size_t(rr % 384);
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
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
constexpr int kStages = 2;
constexpr int kXPanelBytes = 192 * 128;                   //  24,576 B
constexpr int kWPanelBytes = 256 * 128;                   //  32,768 B
constexpr int kPanelBytes  = kXPanelBytes + kWPanelBytes; //  57,344 B
constexpr int kXStageBytes = 2 * kXPanelBytes;            //  49,152 B
constexpr int kWStageBytes = 2 * kWPanelBytes;            //  65,536 B
constexpr int kStageBytes  = kPanelBytes * 2;             // 114,688 B
constexpr int kBiasOffset  = kStages * (kStageBytes + 16);// 229,408 B
constexpr int kBiasBytes   = 256 * sizeof(uint32_t);      //   1,024 B
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes; // 231,456 B
constexpr int kSmem        = kHeadBarOffset + 32;         // 231,488 B

// Fused L4 -> L5 RS-WGMMA head with shared 8 KiB W5 slice at wg 2's retired panel-1 A slab
// and one coalesced 8 KiB cp.reduce.async.bulk per warpgroup.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int rt, const uint32_t* bias,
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
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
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
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if (tid % 128 == 0) {
        uint32_t* dst = part + size_t(rt * 12 + warp) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}

#if TPOW_FIXED_COLUMNS
// The first 128 logical CTAs cover four adjacent 384-row strips at once.
// The fourth strip spans both launches. L1..3 stores address different
// columns, and the head contributions use atomic u32 reductions. Both
// launches finish before the next layer starts.
//
// The last four CTAs sweep the remaining 16 strips two columns at a time.
// Their bias banks alternate on horizontal steps and stay put at turns.
static_assert(kMainBlocks == 112 && kSideBlocks == 20 && kTilesPerBlock == 128);
static_assert(kRows == (4 * kTilesPerBlock + 16) * 384);
template<int N>
__host__ __device__ __forceinline__ void stream_tile_coords(
    int block_idx, int it, int& rt, int& col, int& k_phase, int& bias_slot, bool& same_row, bool& same_col) {
    const unsigned logical = unsigned(block_idx) + (N == 1 ? kMainBlocks : 0);
    if constexpr (N == 1) {
        if (logical >= 128) {
            const unsigned pos = (it & 7) ^ ((it & 8) ? 7 : 0);
            rt = (512 + (it >> 3)) * 2 + (logical & 1);
            col = (pos * 2 + ((logical >> 1) & 1)) * 256;
            k_phase = ((logical >> 1) & 1) * 16;
            bias_slot = pos & 1;
            same_row = (it & 7) != 0;
            same_col = it != 0 && !same_row;
            return;
        }
    }
    const unsigned strip = logical >> 5;
    rt = (4 * it + strip) * 2 + (logical & 1);
    col = ((logical >> 1) & 15) * 256;
    k_phase = strip * 8;
    bias_slot = 0;
    same_row = false;
    same_col = it != 0;
}
#else
// Streaming co-scheduled 7-row-pair stationary-W + serpentine tile schedule:
// - Main grid (N=8 or portable N=4, 112 CTAs = 7 virtual 16-CTA groups vid=0..6, 128 iters = 64 macro-steps m=0..63):
//   Every 2-iter macro-step m covers 7 contiguous 384-row strips [7*m .. 7*m + 6] (10.5 MiB contiguous HBM3 window):
//   * Paired groups (vid 0,1 -> k_phase 0), (vid 2,3 -> k_phase 8), (vid 4,5 -> k_phase 16):
//     Stay on fixed col_half = vid & 1 across all 128 tiles (127/127 reuse_w transitions) while simultaneously
//     co-processing all 16 columns of rp = 7*m + (vid>>1) (on even it) and rp = 7*m + 3 + (vid>>1) (on odd it).
//   * Group vid 6 (k_phase 24):
//     Serpentine walk on rp = 7*m + 6: col_half steps 0->1 (reuse_x), turns 1->1 onto next m (reuse_w), steps 1->0 (reuse_x).
// - Side grid (N=1, 20 CTAs = 10 pairs, row-pairs 448..527):
//   * Pairs 0..7 (16 CTAs, 4-way k_phase = (pair & 3) * 8): serpentine width-8 walk over rp 448..511.
//   * Pairs 8..9 ( 4 CTAs, k_phase = (pair - 8) * 16): serpentine width-2 walk over rp 512..527.
template<int N>
__host__ __device__ __forceinline__ void stream_tile_coords(
    int block_idx, int it, int& rt, int& col, int& k_phase, int& bias_slot, bool& same_row, bool& same_col) {
    const int r = block_idx & 1;
    if constexpr (N > 1) {
        const int c8 = (block_idx >> 1) & 7;
        const int vid = block_idx >> 4;
        const int m = it >> 1;
        const int sub = it & 1;
        k_phase = (vid >> 1) * 8;
        if (vid < 6) {
            const int pg = vid >> 1;
            const int col_half = vid & 1;
            const int rp = 7 * m + pg + (sub ? 3 : 0);
            rt = (rp << 1) + r;
            col = (col_half * 8 + c8) * 256;
            bias_slot = 0;
            same_row = false;
            same_col = (it > 0);
        } else {
            const int rp = 7 * m + 6;
            const int col_half = (m & 1) ? (1 - sub) : sub;
            rt = (rp << 1) + r;
            col = (col_half * 8 + c8) * 256;
            bias_slot = col_half;
            same_row = (it > 0) && (sub != 0);
            same_col = (it > 0) && (sub == 0);
        }
    } else {
        const int pair = block_idx >> 1;
        if (pair < 8) {
            const int m = it >> 1;
            const int sub = it & 1;
            const int col_half = (m & 1) ? (1 - sub) : sub;
            rt = kMainRowTiles + (m << 1) + r;
            col = (col_half * 8 + pair) * 256;
            k_phase = (pair & 3) * 8;
            bias_slot = col_half;
            same_row = (it > 0) && (sub != 0);
            same_col = (it > 0) && (sub == 0);
        } else {
            const int p = pair - 8;
            const int m = it >> 3;
            const int rem = it & 7;
            const int h_step = (m & 1) ? (7 - rem) : rem;
            rt = kMainRowTiles + ((64 + m) << 1) + r;
            col = (h_step * 2 + p) * 256;
            k_phase = p * 16;
            bias_slot = h_step & 1;
            same_row = (it > 0) && (rem != 0);
            same_col = (it > 0) && (rem == 0);
        }
    }
}
#endif

template<int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(M == 2 && (N == 1 || N == 4 || N == 8));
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

    const bool tail = N == 1 && blockIdx.x >= 16;
#if TPOW_FIXED_COLUMNS
    // Each fixed column loads its single bias vector before any tile runs.
    const unsigned logical = blockIdx.x + (N == 1 ? kMainBlocks : 0);
    if (!tail && tid < 256)
        cached[tid] = bias[((logical >> 1) & 15) * 256 + tid];
#else
    // Preload resident bias slices once per launch (all 112 main CTAs + 16 of 20 side CTAs).
    {
        if constexpr (N > 1) {
            const int c8 = (blockIdx.x >> 1) & 7;
            const int vid = blockIdx.x >> 4;
            const int c0 = (vid < 6) ? (((vid & 1) * 8 + c8) * 256) : (c8 * 256);
            const int c1 = (vid < 6) ? c0 : ((8 + c8) * 256);
            for (unsigned idx = tid; idx < 256u; idx += 384u) {
                cached[idx]       = bias[c0 + idx];
                cached[256 + idx] = bias[c1 + idx];
            }
        } else {
            const int pair = blockIdx.x >> 1;
            if (pair < 8) {
                const int c0 = pair * 256;
                const int c1 = (8 + pair) * 256;
                for (unsigned idx = tid; idx < 256u; idx += 384u) {
                    cached[idx]       = bias[c0 + idx];
                    cached[256 + idx] = bias[c1 + idx];
                }
            }
        }
    }
#endif
    __syncthreads();
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));

    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < unsigned(kTilesPerBlock)) {
            int rt, col, k_phase, bias_slot;
            bool same_row, same_col;
            stream_tile_coords<N>(blockIdx.x, int(it), rt, col, k_phase, bias_slot, same_row, same_col);

            const int s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            if (it > 0 || t >= kStages) {
                wait_stage(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            }
            const bool reuse_x = same_row && (t == 0 || (!HEAD && t == 1));
            const bool reuse_w = same_col && (t < kStages);
            const bool fetch_bias = tail && !same_col && t == kStages;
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
            const int r = blockIdx.x % M, c = blockIdx.x / M % N;

            if (!reuse_x) {
                uint64_t activation;
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                const int8_t* input = x + size_t(((rt >> 1) * 32 + panel) * 384 + (rt & 1) * 192) * 128u;
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * 384 * 128),
                                        "r"(bar), "l"(activation) : "memory");
                    }
                } else {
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
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                const int8_t* src = w + size_t((panel + r) * 4096 + col) * 128u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst + r * kPanelBytes + kXPanelBytes), "l"(src), "r"(bar),
                                "h"(uint16_t(((1u << M) - 1) << (M * c))), "l"(policy) : "memory");
            }
        }
    };
    issue(0u, 0u);

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);

    for (unsigned iter = 0; iter < unsigned(kTilesPerBlock); ++iter) {
        int bias_slot;
        {
            int rt_tmp, col_tmp, kp_tmp;
            bool sr_tmp, sc_tmp;
            stream_tile_coords<N>(blockIdx.x, int(iter), rt_tmp, col_tmp, kp_tmp, bias_slot, sr_tmp, sc_tmp);
        }

        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const unsigned tile_bias_smem = base + kBiasOffset + unsigned(bias_slot) * 1024u;
        uint2 first_bias[4]{};

        #pragma unroll 4
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + ((t + 1) >> 4), (t + 1) & 15u);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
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
            if (t == 15 && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (!HEAD && t == 15) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    unsigned src = tile_bias_smem + unsigned(j * 8 + (tid & 3) * 2) * 4u;
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // The final head stage remains owned until its partial reduction has read X's slab.
            if (!HEAD || t != 15) release_stage<M, N>(empty + 8 * s);
            if (HEAD && t == 15 && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            if (HEAD && t == 15 && tid == 256) {
                int rt_h, col_h, kp_h, bs_h;
                bool sr_h, sc_h;
                stream_tile_coords<N>(blockIdx.x, int(iter), rt_h, col_h, kp_h, bs_h, sr_h, sc_h);
                const unsigned hb = base + kHeadBarOffset;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], 8192, [%2];"
                             :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
                                "l"(reinterpret_cast<const char*>(w5p) + size_t(col_h / 256) * 8192), "r"(hb)
                             : "memory");
            }
        }
        int rt, col, k_phase;
        bool same_row, same_col;
        stream_tile_coords<N>(blockIdx.x, int(iter), rt, col, k_phase, bias_slot, same_row, same_col);
        const auto* tile_bias = cached + bias_slot * 256;
        if constexpr (HEAD) {
            head_epilogue_wg(c, rt, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, int(iter & 1u), wg);
            release_stage<M, N>(empty + 8);
        } else {
            epilogue_tile<true>(c, rt, col, tile_bias, y, first_bias, next);
            if (tail) {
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

// ── Hopper BMMA 1-bit Tensor Core 4096-channel Hamming distance & permutation ─

__global__ void __launch_bounds__(256)
row_popc_kernel(const uint32_t* __restrict__ raw_w, int words_per_row, uint16_t* __restrict__ ones) {
    const int warp_global = blockIdx.x * 8 + (threadIdx.x >> 5);
    if (warp_global >= 4096) return;
    const int lane = threadIdx.x & 31;
    const uint32_t* row = raw_w + size_t(warp_global) * size_t(words_per_row);
    uint32_t sum = 0;
    for (int k = lane; k < words_per_row; k += 32) {
        sum += uint32_t(__popc(row[k]));
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        sum += __shfl_down_sync(0xffffffffu, sum, off);
    }
    if (lane == 0) ones[warp_global] = uint16_t(sum);
}

// Upper-triangle 4096x4096 bitwise Hamming distance matrix using native single-instruction
// BMMA.168256.AND.POPC: popc(a ^ b) = popc(a) + popc(b) - 2 * popc(a & b).
__global__ void __launch_bounds__(256)
bmma_dist4096_kernel(const uint32_t* __restrict__ raw_w, const uint16_t* __restrict__ ones,
                     int words_per_row, uint16_t* __restrict__ dist) {
    const int bm = blockIdx.x;
    const int bn = blockIdx.y;
    if (bm > bn) return;

    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];

    const int tid = threadIdx.x;
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wm = warp >> 1;
    const int wn = warp & 1;
    const int m_off = wm * 16;
    const int n_off = wn * 32;
    const int g8 = lane >> 2;
    const int t4 = lane & 3;

    uint32_t acc[4][4] = {};
    const int chunk_words = words_per_row < 32 ? words_per_row : 32;
    const int q_per_row = chunk_words >> 2;
    const int total_q = 64 * q_per_row;
    const int n_k256 = chunk_words >> 3;

    for (int k0 = 0; k0 < words_per_row; k0 += chunk_words) {
        for (int idx = tid; idx < total_q; idx += 256) {
            const int r = idx / q_per_row;
            const int q = (idx % q_per_row) * 4;
            *reinterpret_cast<uint4*>(&sA[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bm * 64 + r) * size_t(words_per_row) + k0 + q);
            *reinterpret_cast<uint4*>(&sB[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bn * 64 + r) * size_t(words_per_row) + k0 + q);
        }
        __syncthreads();

        for (int ks = 0; ks < n_k256; ++ks) {
            const uint32_t a0 = sA[m_off + g8    ][ks * 8 + t4];
            const uint32_t a1 = sA[m_off + g8 + 8][ks * 8 + t4];
            const uint32_t a2 = sA[m_off + g8    ][ks * 8 + 4 + t4];
            const uint32_t a3 = sA[m_off + g8 + 8][ks * 8 + 4 + t4];
            #pragma unroll
            for (int nt = 0; nt < 4; ++nt) {
                const uint32_t b0 = sB[n_off + nt * 8 + g8][ks * 8 + t4];
                const uint32_t b1 = sB[n_off + nt * 8 + g8][ks * 8 + 4 + t4];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                asm volatile(
                    "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                    "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {%0, %1, %2, %3};\n"
                    : "+r"(acc[nt][0]), "+r"(acc[nt][1]), "+r"(acc[nt][2]), "+r"(acc[nt][3])
                    : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
                (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
                for (int e = 0; e < 2; ++e) {
                    const int col_local = n_off + nt * 8 + 2 * t4 + e;
                    for (int w = 0; w < 8; ++w) {
                        const uint32_t bw = sB[col_local][ks * 8 + w];
                        acc[nt][e]     += uint32_t(__popc(sA[m_off + g8    ][ks * 8 + w] & bw));
                        acc[nt][2 + e] += uint32_t(__popc(sA[m_off + g8 + 8][ks * 8 + w] & bw));
                    }
                }
#endif
            }
        }
        __syncthreads();
    }

    const int r0 = bm * 64 + m_off + g8;
    const int r1 = r0 + 8;
    const uint32_t oa0 = ones[r0];
    const uint32_t oa1 = ones[r1];
    #pragma unroll
    for (int nt = 0; nt < 4; ++nt) {
        const int c0 = bn * 64 + n_off + nt * 8 + 2 * t4;
        const int c1 = c0 + 1;
        const uint32_t ob0 = ones[c0];
        const uint32_t ob1 = ones[c1];
        const uint16_t d00 = (r0 == c0) ? 0u : uint16_t(oa0 + ob0 - 2u * acc[nt][0]);
        const uint16_t d01 = (r0 == c1) ? 0u : uint16_t(oa0 + ob1 - 2u * acc[nt][1]);
        const uint16_t d10 = (r1 == c0) ? 0u : uint16_t(oa1 + ob0 - 2u * acc[nt][2]);
        const uint16_t d11 = (r1 == c1) ? 0u : uint16_t(oa1 + ob1 - 2u * acc[nt][3]);
        dist[size_t(r0) * 4096 + c0] = d00;
        dist[size_t(r0) * 4096 + c1] = d01;
        dist[size_t(r1) * 4096 + c0] = d10;
        dist[size_t(r1) * 4096 + c1] = d11;
        // A diagonal block already writes both triangles. Mirroring it
        // would give two different threads the same destination.
        if (bm != bn) {
            dist[size_t(c0) * 4096 + r0] = d00;
            dist[size_t(c1) * 4096 + r0] = d01;
            dist[size_t(c0) * 4096 + r1] = d10;
            dist[size_t(c1) * 4096 + r1] = d11;
        }
    }
}

// Double-buffered warp-reduction slots avoid any fast-warp write-ahead hazard.
__global__ void __launch_bounds__(512)
chain4096_kernel(const uint16_t* __restrict__ dist, uint16_t* __restrict__ perm_out) {
    __shared__ uint16_t s_perm[4096];
    __shared__ uint32_t s_wbest[2][16];

    const int tid = threadIdx.x;
    const int warp = tid >> 5;
    const int lane = tid & 31;
    uint32_t used_mask = (tid == 0) ? 1u : 0u;
    uint32_t cur = 0;
    if (tid == 0) s_perm[0] = 0;

    for (int step = 1; step < 4096; ++step) {
        const int buf = step & 1;
        const uint4 v = reinterpret_cast<const uint4*>(dist + size_t(cur) * 4096u)[tid];
        const uint32_t words[4] = {v.x, v.y, v.z, v.w};
        uint32_t best = 0xffffffffu;
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const uint32_t d0 = words[w] & 0xffffu;
            const uint32_t d1 = words[w] >> 16;
            if (!(used_mask & (1u << (2 * w)))) {
                const uint32_t cand = (d0 << 16) | uint32_t(tid * 8 + 2 * w);
                if (cand < best) best = cand;
            }
            if (!(used_mask & (1u << (2 * w + 1)))) {
                const uint32_t cand = (d1 << 16) | uint32_t(tid * 8 + 2 * w + 1);
                if (cand < best) best = cand;
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[buf][warp] = best;
        __syncthreads();

        // All 16 warps reduce the same 16 winners. The two half-warps
        // read identical keys, so a full-warp minimum needs no broadcast
        // through shared memory. The low bits break ties by channel index.
        const uint32_t key = s_wbest[buf][lane & 15];
        cur = __reduce_min_sync(0xffffffffu, key) & 0xffffu;
        if ((cur >> 3) == uint32_t(tid)) {
            used_mask |= 1u << (cur & 7u);
            s_perm[step] = uint16_t(cur);
        }
    }
    __syncthreads();  // Publish the last entry before refining adjacent pairs.

    // Disjoint 4-tuple middle-swap passes shifting similarity into high-weight (2i, 2i+1) even pairs.
    for (int pass = 0; pass < 4; ++pass) {
        for (int parity = 0; parity < 2; ++parity) {
            for (int pair_idx = tid * 2 + parity; pair_idx + 1 < 2048; pair_idx += 1024) {
                const uint16_t a = s_perm[2 * pair_idx];
                const uint16_t b = s_perm[2 * pair_idx + 1];
                const uint16_t c = s_perm[2 * pair_idx + 2];
                const uint16_t d = s_perm[2 * pair_idx + 3];
                const uint32_t before = uint32_t(dist[size_t(a) * 4096u + b]) + uint32_t(dist[size_t(c) * 4096u + d]);
                const uint32_t after  = uint32_t(dist[size_t(a) * 4096u + c]) + uint32_t(dist[size_t(b) * 4096u + d]);
                if (after < before) {
                    s_perm[2 * pair_idx + 1] = c;
                    s_perm[2 * pair_idx + 2] = b;
                }
            }
            __syncthreads();
        }
    }

    for (int i = tid; i < 4096; i += 512) {
        perm_out[i] = s_perm[i];
    }
}

__global__ void __launch_bounds__(256)
repack_l0_kernel(const uint4* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                 const uint16_t* __restrict__ P0, uint4* __restrict__ dst_w0, uint32_t* __restrict__ dst_b0) {
    const int idx = blockIdx.x * 256 + threadIdx.x;
    if (idx >= 4096 * 4) return;
    const int t = idx >> 2;
    const int q = idx & 3;
    const int src = P0[t];
    dst_w0[idx] = raw_w0[src * 4 + q];
    if (q == 0) dst_b0[t] = raw_b0[src];
}

// Coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_kernel(const int8_t* __restrict__ raw_w, const uint32_t* __restrict__ raw_b,
                           const uint16_t* __restrict__ P_out, const uint16_t* __restrict__ P_in,
                           int8_t* __restrict__ dst_w, uint32_t* __restrict__ dst_b) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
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

// Cooperative 256-thread 32-unit head requant + 16B-aligned SHA-256 digest over reduced L5 partials.
constexpr int kDigestUnits = 32;
constexpr int kDigestThreads = 256;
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
    #pragma unroll 4
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        uint4 v = src[i];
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
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 16 MiB scratch for canonical W_l
    uint32_t* raw_b = nullptr;    // 16 KiB scratch for canonical folded b_l
    uint16_t* ones = nullptr;     // 8 KiB row popcount scratch
    uint16_t* dist = nullptr;     // 32 MiB 4096x4096 Hamming distance scratch
    uint16_t* perm[2] = {nullptr, nullptr}; // Ping-pong P_l / P_{l-1}
    uint32_t* part = nullptr;     // [kBatchUnits][512] reduced L5 int32 partials
    uint2* w5p = nullptr;         // pre-swizzled W5 slices (128 KiB)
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
            if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, S.raw_w, st)) return -1;
            if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4,    S.raw_b, st)) return -1;
            const int words_per_row = L.in / 4;
            row_popc_kernel<<<512, 256, 0, st>>>(reinterpret_cast<const uint32_t*>(S.raw_w), words_per_row, S.ones);
            bmma_dist4096_kernel<<<dim3(64, 64), 256, 0, st>>>(
                reinterpret_cast<const uint32_t*>(S.raw_w), S.ones, words_per_row, S.dist);
            chain4096_kernel<<<1, 512, 0, st>>>(S.dist, S.perm[l & 1]);
            if (l == 0) {
                repack_l0_kernel<<<64, 256, 0, st>>>(
                    reinterpret_cast<const uint4*>(S.raw_w), S.raw_b, S.perm[0],
                    reinterpret_cast<uint4*>(L.w), L.b);
            } else {
                repack_hidden_sw128_kernel<<<4096, 256, 0, st>>>(
                    S.raw_w, S.raw_b, S.perm[l & 1], S.perm[(l - 1) & 1], L.w, L.b);
            }
            CK(cudaGetLastError());
        } else {
            if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(L.out) * L.in, L.w, st)) return -1;
            if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(L.out) * 4,    L.b, st)) return -1;
            pack_w5s_perm_kernel<<<512, 256, 0, st>>>(L.w, S.perm[0], reinterpret_cast<uint8_t*>(S.w5p));
            CK(cudaGetLastError());
        }
        if (record_events) {
            CK(cudaEventRecord(S.w_ready[l], st));
        }
    }
    return 0;
}

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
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
        auto sideK = head ? &hidden<2, 1, true> : &hidden<2, 1, false>;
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
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    CK(cudaMemsetAsync(S.part, 0, size_t(valid) * 2048u, S.stream));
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
    CK(cudaMalloc(&S.raw_w, size_t(4096) * 4096));
    CK(cudaMalloc(&S.raw_b, size_t(4096) * sizeof(uint32_t)));
    CK(cudaMalloc(&S.ones,  size_t(4096) * sizeof(uint16_t)));
    CK(cudaMalloc(&S.dist,  size_t(4096) * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.perm[0], size_t(4096) * sizeof(uint16_t)));
    CK(cudaMalloc(&S.perm[1], size_t(4096) * sizeof(uint16_t)));
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.x0, size_t(kBatchUnits) * 1024));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    CK(cudaMemsetAsync(S.x0, 0, size_t(kBatchUnits) * 1024, S.stream));
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048, S.stream));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<2, 1, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 1, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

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
        if (S.embed_op.init(kRows, kBatchUnits * 16, S.x0, S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0)
            return -1;
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }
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
