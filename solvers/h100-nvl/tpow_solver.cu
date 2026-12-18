// TPoW-v1 Hopper sm_90a solver:
// - Three warpgroups, 192x256x256 Cluster<2,8,1> + two-block side clusters with persistent WGMMA (portable Cluster<2,4,1> fallback)
// - Preswizzled SW128 128-byte panels in 384-row blocked grouped-half activation storage for coalesced STG.E.128.CS & linear multicast
// - Four adjacent 384-row strips with fixed weight columns across launches, Cluster<1,2,1> side X-multicast, and 4x32 vertical serpentine tail
// - Two-stage (#pragma unroll 2) K-loop with hoisted peer release mbarrier addresses, uniform producer descriptors, and packed 20-bit TileCoords
// - Elected producer, per-slot 1-warp stage release gate, overlapped epilogue + accumulator offset preload, resident bias
// - Shared 8 KiB W5 slice + L2 prefetch + single 8 KiB cp.reduce.async.bulk per warpgroup in fused L4->L5 RS-WGMMA projection
// - Parallel 4-layer Hopper 1-bit Tensor Core BMMA.168256.AND.POPC full-4096 raw-Hamming pair-refined channel permutation (W1..W4)
// - 132-SM resident-W0/b0 L0 embed + Copy-Engine overlapped part memset + extended PrgMidstate + uploaded per-grid CUDA graphs
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdio>
#include <cstring>
#include <initializer_list>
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
#ifndef TPOW_TUNE_SPLIT
#define TPOW_TUNE_SPLIT 0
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

// Reference division of the output tiles on H100 NVL (132 SMs).
// - Main grid: 112 blocks = 7 x 16-block Cluster<2,8,1> (or portable fallback: 14 x 8-block Cluster<2,4,1>)
// - Side grid:  20 blocks = 10 two-block clusters sharing X across columns or W across row halves
// With fixed columns, untimed initialization can regroup 8 or 16 side CTAs.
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

// Consumer-only timed hardware mbarrier sleep (NANOSLEEP.SYNCS) to eliminate spin-wait RF/issue power;
// producer warp-0 empty[] waits retain hot 3-operand wait_stage above for zero TMA wakeup latency.
__device__ __forceinline__ void wait_stage_consumer(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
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
        // Group first 128-channel halves (panels 0..15) and second halves (panels 16..31) across the 16 column tiles.
        const int phys_panel = ((g & 2) << 3) | (col >> 8);
        const size_t panel_base = size_t(blk384 * 32 + phys_panel) * 384u + size_t(base_in_384);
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
        int phys_panel = ((g & 2) << 3) | (col >> 8);
        for (int i = 0; i < 2; ++i) {
            int rr = r + 8 * i;
            size_t pr = size_t((rr / 384) * 32 + phys_panel) * 384u + size_t(rr % 384);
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

__device__ __forceinline__ void release_stage_fast(unsigned s, unsigned tid, unsigned peer_empty0) {
    if ((tid & 127u) >= 32u) return;
    const unsigned gate = 6u + s;
    if (tid >= 128u) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (peer_empty0) {
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer_empty0 + s * 8u) : "memory");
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
    wait_stage_consumer(hbar, parity);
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
// Logical CTAs 0..127 cover four contiguous strips of 384 rows each.
// Their launch boundaries preserve complete groups of four columns.
static_assert(kMainBlocks == 112 && kSideBlocks == 20 && kTilesPerBlock == 128);
static_assert(kRows == (4 * kTilesPerBlock + 16) * 384);
#endif

// Both side layouts have two blocks per cluster. A 1 x 2 cluster
// multicasts activations to adjacent columns. A 2 x 1 cluster
// multicasts weights across the two halves of one 384-row strip.
template<int M, int N>
__host__ __device__ __forceinline__ void stream_tile_coords(
    int block_idx, int it, int& rt, int& col, int& k_phase, int& bias_slot, bool& same_row, bool& same_col) {
    if constexpr (M * N == 2) {
        const unsigned cb = unsigned(block_idx);
        if (cb < 16u) {
            // Each eight-block group owns four columns on both row halves.
            const unsigned r_half = M == 1 ? ((cb >> 2) & 1u) : (cb & 1u);
            const unsigned c = M == 1 ? (((cb & 8u) >> 1) | (cb & 3u)) : (cb >> 1);
#if TPOW_FIXED_COLUMNS
            rt = int((4u * unsigned(it) + 3u) * 2u + r_half);
            col = int((8u + c) * 256u);
            k_phase = 24;
            bias_slot = 0;
            same_row = false;
            same_col = (it != 0);
#else
            const unsigned m = unsigned(it) >> 1;
            const unsigned sub = unsigned(it) & 1u;
            const unsigned col_half = (m & 1u) ^ sub;
            rt = kMainRowTiles + int((m << 1) + r_half);
            col = int((col_half * 8u + c) * 256u);
            k_phase = int(((cb >> 1) & 3u) * 8u);
            bias_slot = int(col_half);
            same_row = sub != 0;
            same_col = it != 0 && !same_row;
#endif
            return;
        }

        // Four tail CTAs sweep the last 32 row tiles. Reverse at each
        // new column group, preserving the X slot at the turn.
        constexpr unsigned span = 32 / M;
        const unsigned epoch = unsigned(it) / span;
        const unsigned pos = unsigned(it) % span;
        const unsigned step = (epoch & 1u) ? (span - 1u - pos) : pos;
        rt = int(1024u + step * M + cb % M);
        col = int((epoch * (4u / M) + (cb - 16u) / M) * 256u);
        k_phase = 0;
        bias_slot = int(epoch & 1u);
        same_row = (it > 0) && (pos == 0u);
        same_col = (pos != 0u);
    } else {
#if TPOW_FIXED_COLUMNS
        const unsigned logical = unsigned(block_idx);
        const unsigned strip = logical >> 5;
        rt = int((4u * unsigned(it) + strip) * 2u + (logical & 1u));
        col = int(((logical >> 1) & 15u) * 256u);
        k_phase = int(strip * 8u);
        bias_slot = 0;
        same_row = false;
        same_col = it != 0;
#else
        const int r = block_idx & 1;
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
#endif
    }
}

// Pack (rt, col, k_phase, bias_slot, same_row, same_col) into 20 bits of one uint32_t register.
template<int M, int N>
__host__ __device__ __forceinline__ uint32_t pack_tile_coords(int coord_block, int it) {
    int rt, col, k_phase, bias_slot;
    bool same_row, same_col;
    stream_tile_coords<M, N>(coord_block, it, rt, col, k_phase, bias_slot, same_row, same_col);
    return uint32_t(rt) |
           (uint32_t(col) << 3) |
           (uint32_t(k_phase) << 12) |
           (uint32_t(bias_slot) << 17) |
           (uint32_t(same_row) << 18) |
           (uint32_t(same_col) << 19);
}

// Map a physical launch back to the same tile owner. Multicast ranks and
// barrier peers still use the local block index within each cluster.
template<int M, int N>
__host__ __device__ __forceinline__ int coordinate_block(int local, [[maybe_unused]] int count) {
#if TPOW_FIXED_COLUMNS
    if constexpr (M * N == 2) return local + (kSideBlocks - count);
    if constexpr (M == 2 && N == 4) return local + (count == 8 ? kMainBlocks : 0);
#endif
    return local;
}

template<int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && N == 2));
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

    const int coord_block = coordinate_block<M, N>(blockIdx.x, gridDim.x);
    constexpr int tail_span = 32 / M;
    const bool tail = (M * N == 2) && (coord_block >= 16);
    {
        int rt0, col0, kp0, bs0;
        bool sr0, sc0;
        stream_tile_coords<M, N>(coord_block, 0, rt0, col0, kp0, bs0, sr0, sc0);
        if (tid < 256u) cached[tid] = bias[col0 + tid];
#if TPOW_FIXED_COLUMNS
        const int second_it = tail ? tail_span : 0;
#else
        const int second_it = tail ? tail_span : 1;
#endif
        if (second_it > 0) {
            int rt1, col1, kp1, bs1;
            bool sr1, sc1;
            stream_tile_coords<M, N>(coord_block, second_it, rt1, col1, kp1, bs1, sr1, sc1);
            if (tid < 256u) cached[256u + tid] = bias[col1 + tid];
        }
    }
    __syncthreads();
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const bool is_issuer = (tid < 32u) && (elected != 0u);

    const unsigned rank = __shfl_sync(0xffffffffu, unsigned(blockIdx.x % (M * N)), 0);
    const int r_cta = int(rank % unsigned(M));
    const int c_cta = int((rank / unsigned(M)) % unsigned(N));
    unsigned peer_empty0 = 0u;
    if (tid < unsigned(M * N) && (int(tid % unsigned(M)) == r_cta || int(tid / unsigned(M)) == c_cta)) {
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_empty0) : "r"(empty), "r"(tid));
    }

    uint64_t act_policy = 0, w_policy = 0;
    if (is_issuer) {
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(act_policy));
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w_policy));
    }
    const unsigned cached_smem0 = base + kBiasOffset;

    auto issue_stage = [&](unsigned it, unsigned t, uint32_t tc) {
        if (is_issuer && it < unsigned(kTilesPerBlock)) {
            const int rt        = int(tc & 2047u);
            const int col       = int((tc >> 3) & 0xF00u);
            const int k_phase   = int((tc >> 12) & 24u);
            const int bias_slot = int((tc >> 17) & 1u);
            const bool same_row = (tc & (1u << 18)) != 0u;
            const bool same_col = (tc & (1u << 19)) != 0u;

            const unsigned s = t & 1u;
            const unsigned dst = base + s * unsigned(kStageBytes);
            const unsigned bar = ready + 8u * s;
            if (it > 0u || t >= unsigned(kStages)) {
                wait_stage(empty + 8u * s, int(1u ^ ((t >> 1) & 1u)));
            }
            const bool reuse_x = same_row && (t == 0u || (!HEAD && t == 1u));
            const bool reuse_w = same_col && (t < unsigned(kStages));
            const bool fetch_bias = tail && !same_col && (it >= 2u * tail_span) && (t == unsigned(kStages));
            const unsigned tx_bytes = (reuse_x ? 0u : unsigned(kXStageBytes)) +
                                      (reuse_w ? 0u : unsigned(kWStageBytes)) +
                                      (fetch_bias ? unsigned(kBiasBytes) : 0u);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx_bytes) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(cached_smem0 + unsigned(bias_slot) * 1024u),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }

            const int kt = (it & 1u) ? int(t ^ 14u) : int(t);
            const int panel = (2 * kt + k_phase) & 31;

            if (!reuse_x) {
                const uint32_t x_off = uint32_t(((rt >> 1) * 32 + panel) * 384 + (rt & 1) * 192) * 128u;
                const int8_t* input = x + x_off;
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + unsigned(p * kPanelBytes)), "l"(input + p * 384 * 128),
                                        "r"(bar), "l"(act_policy) : "memory");
                    }
                } else if constexpr (M == 1) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3, %4;"
                                 :: "r"(dst + unsigned(c_cta * kPanelBytes)), "l"(input + c_cta * 384 * 128), "r"(bar),
                                    "h"(uint16_t(0x3u)), "l"(act_policy) : "memory");
                } else {
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    const uint16_t xm = uint16_t(rowMask << r_cta);
                    #pragma unroll
                    for (int slice = c_cta; slice < 8; slice += N) {
                        int half = slice / 4, offset = (slice % 4) * kXPart;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 6144, [%2], %3, %4;"
                                     :: "r"(dst + unsigned(half * kPanelBytes + offset * 128)),
                                        "l"(input + (half * 384 + offset) * 128), "r"(bar),
                                        "h"(xm), "l"(act_policy) : "memory");
                    }
                }
            }
            if (!reuse_w) {
                if constexpr (M == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        const uint32_t w_off = uint32_t((panel + p) * 4096 + col) * 128u;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + unsigned(p * kPanelBytes + kXPanelBytes)), "l"(w + w_off), "r"(bar),
                                        "l"(w_policy) : "memory");
                    }
                } else {
                    const uint32_t w_off = uint32_t((panel + r_cta) * 4096 + col) * 128u;
                    const uint16_t wm = uint16_t(((1u << M) - 1) << (M * c_cta));
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst + unsigned(r_cta * kPanelBytes + kXPanelBytes)), "l"(w + w_off), "r"(bar),
                                    "h"(wm), "l"(w_policy) : "memory");
                }
            }
        }
    };

    uint32_t cur_tc = pack_tile_coords<M, N>(coord_block, 0);
    issue_stage(0u, 0u, cur_tc);

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);

    for (unsigned iter = 0; iter < unsigned(kTilesPerBlock); ++iter) {
        const uint32_t next_tc = (iter + 1u < unsigned(kTilesPerBlock))
            ? pack_tile_coords<M, N>(coord_block, int(iter + 1u))
            : 0u;
        const int rt        = int(cur_tc & 2047u);
        const int col       = int((cur_tc >> 3) & 0xF00u);
        const int bias_slot = int((cur_tc >> 17) & 1u);

        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const unsigned tile_bias_smem = cached_smem0 + unsigned(bias_slot) * 1024u;
        uint2 first_bias[4]{};

        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const unsigned s = t & 1u;
            issue_stage(iter + ((t + 1u) >> 4), (t + 1u) & 15u, (t == 15u) ? next_tc : cur_tc);
            wait_stage_consumer(ready + 8u * s, int((t >> 1) & 1u));
            if (t == 15u && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = (s * unsigned(kStageBytes) + unsigned(i * kPanelBytes)) / 16u;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high | (ax + slab + j * 2), high | (bw + slab + j * 2), c, true,
                        std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            if (t == 15u && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (!HEAD && t == 15u) {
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
            if (!HEAD || t != 15u) release_stage_fast(s, tid, peer_empty0);
            if (HEAD && t == 12u && tid < 64u) {
                const char* pf = reinterpret_cast<const char*>(w5p) + uint32_t((col >> 8) * 8192) + tid * 128u;
                asm volatile("prefetch.global.L2 [%0];" :: "l"(pf));
            }
            if (HEAD && t == 15u && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            if (HEAD && t == 15u && tid == 256u) {
                const unsigned hb = base + kHeadBarOffset;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], 8192, [%2];"
                             :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
                                "l"(reinterpret_cast<const char*>(w5p) + uint32_t((col >> 8) * 8192)), "r"(hb)
                             : "memory");
            }
        }
        const auto* tile_bias = cached + bias_slot * 256;
        if constexpr (HEAD) {
            head_epilogue_wg(c, rt, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, int(iter & 1u), wg);
            release_stage_fast(1u, tid, peer_empty0);
        } else {
            epilogue_tile<true>(c, rt, col, tile_bias, y, first_bias, next);
        }
        cur_tc = next_tc;
    }
    if constexpr (HEAD) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// ── Parallel 4-Layer Hopper BMMA 1-bit Tensor Core 4096-channel permutation ──

__global__ void __launch_bounds__(256)
row_popc4_kernel(const uint32_t* __restrict__ raw_w_all, uint16_t* __restrict__ ones_all) {
    const int layer = blockIdx.y;
    const int warp_global = blockIdx.x * 8 + (threadIdx.x >> 5);
    if (warp_global >= 4096) return;
    const int lane = threadIdx.x & 31;
    const uint32_t* row = raw_w_all + (size_t(layer) * 4096u + size_t(warp_global)) * 1024u;
    uint32_t sum = 0;
    #pragma unroll 4
    for (int k = lane; k < 1024; k += 32) {
        sum += uint32_t(__popc(row[k]));
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        sum += __shfl_down_sync(0xffffffffu, sum, off);
    }
    if (lane == 0) ones_all[size_t(layer) * 4096u + size_t(warp_global)] = uint16_t(sum);
}

// Batched 4-layer upper-triangle 4096x4096 bitwise Hamming distance matrix using native
// single-instruction BMMA.168256.AND.POPC: popc(a ^ b) = popc(a) + popc(b) - 2 * popc(a & b).
__global__ void __launch_bounds__(256)
bmma_dist4096_4_kernel(const uint32_t* __restrict__ raw_w_all, const uint16_t* __restrict__ ones_all,
                       uint16_t* __restrict__ dist_all) {
    const int bm = blockIdx.x;
    const int bn = blockIdx.y;
    if (bm > bn) return;
    const int layer = blockIdx.z;
    const uint32_t* raw_w = raw_w_all + size_t(layer) * 4096u * 1024u;
    const uint16_t* ones  = ones_all  + size_t(layer) * 4096u;
    uint16_t* dist        = dist_all  + size_t(layer) * 4096u * 4096u;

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
    for (int k0 = 0; k0 < 1024; k0 += 32) {
        #pragma unroll
        for (int s = 0; s < 2; ++s) {
            const int idx = tid + s * 256;
            const int r = idx >> 3;
            const int q = (idx & 7) << 2;
            *reinterpret_cast<uint4*>(&sA[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bm * 64 + r) * 1024u + k0 + q);
            *reinterpret_cast<uint4*>(&sB[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bn * 64 + r) * 1024u + k0 + q);
        }
        __syncthreads();

        #pragma unroll
        for (int ks = 0; ks < 4; ++ks) {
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
        if (bm != bn) {
            dist[size_t(c0) * 4096 + r0] = d00;
            dist[size_t(c1) * 4096 + r0] = d01;
            dist[size_t(c0) * 4096 + r1] = d10;
            dist[size_t(c1) * 4096 + r1] = d11;
        }
    }
}

// All 4 hidden layers walk their 4,096-row chains concurrently across 4 SMs (1 barrier/step).
__global__ void __launch_bounds__(512)
chain4096_4_kernel(const uint16_t* __restrict__ dist_all, uint16_t* __restrict__ perm_all) {
    __shared__ uint16_t s_perm[4096];
    __shared__ uint32_t s_wbest[2][16];

    const uint16_t* dist = dist_all + size_t(blockIdx.x) * 4096u * 4096u;
    uint16_t* perm_out   = perm_all + size_t(blockIdx.x) * 4096u;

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

        const uint32_t key = s_wbest[buf][lane & 15];
        cur = __reduce_min_sync(0xffffffffu, key) & 0xffffu;
        if ((cur >> 3) == uint32_t(tid)) {
            used_mask |= 1u << (cur & 7u);
            s_perm[step] = uint16_t(cur);
        }
    }
    __syncthreads();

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

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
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
    if (tid == 0) dst_b[t] = raw_b[src_row];
    __syncthreads();

    const int panel = tid >> 3;        // 0..31 physical panel in SW128 weight storage
    const int vec = tid & 7;           // 0..7 (16 bytes each)
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    // L0 embed writes standard panel order (2 * col_tile + half); L1..L3 epilogue_tile writes grouped halves (half * 16 + col_tile).
    const int in_panel = (P_in == nullptr) ? panel : (((panel & 15) << 1) | (panel >> 4));
    const int base_k = (in_panel << 7) | (half64 << 6) | (lane4 << 1);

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

// The same logical CTAs can be grouped into different physical clusters.
// Each launch starts on a cluster boundary, including the final four CTAs.
struct GridSplit {
    int main = kMainBlocks;
    int middle = 0;
    bool share_w = false;
    constexpr int side() const { return kMainBlocks + kSideBlocks - main - middle; }
};

struct State {
    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t part_free = nullptr, part_zeroed = nullptr;
    cudaEvent_t model_ready = nullptr;
    GridSplit split;
    cudaStream_t middle = nullptr;
    cudaEvent_t middle_launched = nullptr, middle_done = nullptr;
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op{};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint16_t* ones = nullptr;     // 4 x 8 KiB row popcount scratch
    uint16_t* dist = nullptr;     // 4 x 32 MiB 4096x4096 Hamming distance scratch
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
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
    bmma_dist4096_4_kernel<<<dim3(64, 64, 4), 256, 0, st>>>(
        reinterpret_cast<const uint32_t*>(S.raw_w), S.ones, S.dist);
    chain4096_4_kernel<<<4, 512, 0, st>>>(S.dist, S.perm);
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
    CK(cudaGetLastError());
    if (record_events) {
        CK(cudaEventRecord(S.model_ready, st));
    }
    return 0;
}

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
int run_grid(int g) {
    const unsigned off = unsigned(g) * (kRows / 16);
#if TPOW_EMBED_V4
    if (S.embed_op.run(S.stream, g * kRows) != 0) return -1;
#else
    embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
        S.x0 + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
    CK(cudaGetLastError());
#endif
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
        cfg.gridDim = S.split.main;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = kSmem;
        cfg.stream = S.stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;
        auto mainK = S.use_cluster16 ? (head ? &hidden<2, 8, true> : &hidden<2, 8, false>)
                                     : (head ? &hidden<2, 4, true> : &hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint2*)S.w5p, part));
        // The middle launch, if selected, owns columns 8..11 in the
        // fourth strip. Launch events only influence placement. The
        // input and completion events provide the data dependencies.
        if (S.split.middle) {
            CK(cudaStreamWaitEvent(S.middle, S.input_ready, 0));
            CK(cudaStreamWaitEvent(S.middle, S.launched, 0));
            cfg.gridDim = S.split.middle;
            cfg.stream = S.middle;
            attr.val.launchCompletionEvent.event = S.middle_launched;
            auto middleK = head ? &hidden<2, 4, true> : &hidden<2, 4, false>;
            CK(cudaLaunchKernelEx(&cfg, middleK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                                  (const uint2*)S.w5p, part));
            CK(cudaEventRecord(S.middle_done, S.middle));
        }
        CK(cudaStreamWaitEvent(S.side, S.split.middle ? S.middle_launched : S.launched, 0));
        auto sideK = S.split.share_w ? (head ? &hidden<2, 1, true> : &hidden<2, 1, false>)
                                     : (head ? &hidden<1, 2, true> : &hidden<1, 2, false>);
        sideK<<<S.split.side(), 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
        if (S.split.middle) CK(cudaStreamWaitEvent(S.stream, S.middle_done, 0));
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
    CK(cudaEventRecord(S.part_free, S.stream));
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    CK(cudaStreamWaitEvent(S.side, S.part_free, 0));
    CK(cudaMemsetAsync(S.part, 0, size_t(valid) * 2048u, S.side));
    CK(cudaEventRecord(S.part_zeroed, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.part_zeroed, 0));
    if (wait_weights) {
        CK(cudaStreamWaitEvent(S.stream, S.model_ready, 0));
    }
    int g = 0;
    for (unsigned off = 0; off < valid; off += kRows / 16, ++g) {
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

#if TPOW_FIXED_COLUMNS && TPOW_TUNE_SPLIT
// Both the ordinary and head kernels have to fit. Occupancy is only a
// ceiling, so compare complete batches before enabling a wider launch.
template<int N> bool fits_clusters(int minimum) {
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = 128;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    for (auto kernel : {&hidden<2, N, false>, &hidden<2, N, true>}) {
        int count = 0;
        if (cudaOccupancyMaxActiveClusters(&count, kernel, &cfg) != cudaSuccess) {
            (void)cudaGetLastError();
            return false;
        }
        if (count < minimum) return false;
    }
    return true;
}

// Compare with the warm-up in hdig[0] before graph capture or any user seed.
int compare_split(const SeedWords& sw, const DigestMidstate& dmid, GridSplit candidate) {
    const GridSplit control = S.split;
    cudaEvent_t start, stop;
    CK(cudaEventCreate(&start));
    CK(cudaEventCreateWithFlags(&stop, cudaEventBlockingSync));
    bool matches = true;
    auto measure = [&](bool trial, float& ms) -> int {
        S.split = trial ? candidate : control;
        CK(cudaEventRecord(start, S.stream));
        if (compute_batch(sw, dmid, 0, 1, kBatchUnits, false)) return -1;
        CK(cudaEventRecord(stop, S.stream));
        CK(cudaEventSynchronize(stop));
        CK(cudaEventElapsedTime(&ms, start, stop));
        if (std::memcmp(S.hdig[0], S.hdig[1], kBatchUnits * 16) != 0) {
            if (!trial) return -1;
            matches = false;
        }
        return 0;
    };

    // Warm the new grouping and reject a second wave early. Alternate
    // order to reduce clock drift. Require a consistent gain across pairs.
    float warm, sums[2] = {};
    if (measure(true, warm)) return -1;
    int wins = 0, pairs = 0;
    for (int pair = 0; matches && pair < 6; ++pair) {
        float times[2];
        for (int pos = 0; pos < 2; ++pos) {
            const int which = pos ^ (pair & 1);
            if (measure(which != 0, times[which])) return -1;
            sums[which] += times[which];
        }
        ++pairs;
        wins += times[1] < times[0];
        if (times[1] > 1.25f * times[0]) {
            wins = 0;
            break;
        }
    }
    CK(cudaEventDestroy(start));
    CK(cudaEventDestroy(stop));
    S.split = (matches && wins >= 5 && sums[1] < 0.998f * sums[0]) ? candidate : control;
    std::fprintf(stderr,
                 "tpow split %d+%d+%d side=%c, matched=%d, pairs=%d, total ms control=%.3f trial=%.3f, "
                 "selected %d+%d+%d side=%c\n",
                 candidate.main, candidate.middle, candidate.side(), candidate.share_w ? 'W' : 'X',
                 int(matches), pairs, sums[0], sums[1], S.split.main, S.split.middle, S.split.side(),
                 S.split.share_w ? 'W' : 'X');
    return 0;
}

int choose_grid_split(const SeedWords& sw, const DigestMidstate& dmid) {
    if (!S.use_cluster16) return 0;
    GridSplit candidate;
    if (fits_clusters<8>(8)) {
        candidate.main = 128;
    } else if (fits_clusters<4>(15)) {
        candidate.middle = 8;
        CK(cudaStreamCreateWithFlags(&S.middle, cudaStreamNonBlocking));
        CK(cudaEventCreateWithFlags(&S.middle_launched, cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.middle_done, cudaEventDisableTiming));
    }
    if (candidate.side() != S.split.side()) {
        if (compare_split(sw, dmid, candidate)) return -1;
    }
    return 0;
}
#endif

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

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaEventCreateWithFlags(&S.model_ready, cudaEventDisableTiming));
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
    CK(cudaMalloc(&S.ones,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.dist,  size_t(4) * 4096 * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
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
    CK(cudaEventCreateWithFlags(&S.part_free, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.part_zeroed, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<2, 1, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 1, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<1, 2, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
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
#if TPOW_FIXED_COLUMNS && TPOW_TUNE_SPLIT
    if (choose_grid_split(sw, dmid)) return -1;
#endif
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
