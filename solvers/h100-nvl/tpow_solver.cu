// TPoW-v1 Hopper sm_90a Shot 8B (<2,8> Insurance Backup atop 0x471 754938a1 / 7cfaae335a4c, 1,241.154 TOPS):
// - Preserves 7cfaae335a4c's proven 384-row blocked SW128 4-strip fixed-column Cluster<2,8,1> + Cluster<1,2>/<2,1> side
//   + 4x32 vertical serpentine tail + untimed choose_grid_split tuner (128+0+4 / 112+8+12 / 112+0+20 + side X/W)
//   + S.model_ready pre-Grid-0 barrier (zero S.aux preemption, Batch 0 cudaGraphLaunch) + W5 L2 prefetch at t=12.
// - Stacks ONLY proven additive wins:
//   1. #pragma unroll 2 on 16-stage K-loop (ee16ba06 +31.2 bp, ~1,112 insts, zero hoisted peers)
//   2. 16x LDS.128 interleaved shared bias loads across hidden & embed_panel_v4<2,0> (0x LDS.64, EL=1)
//   3. TPOW_WG2_PIPE=0 (prevents WG0/WG1 bar.sync 3,96 freeze at t=14)
//   4. 512-thread ld.global.cs.v4 + 15x LDS.128 hw-SHA head_digest_kernel
//   5. Batched 4-layer (L1..L4, P0=id) BMMA.168256.AND.POPC 2-Level N-Quad RNN + 1024-thread orient_chain4_fast
//   6. Explicit clusterDim probe_attr in fits_clusters<N>, cudaGetDevice(&dev) sm_count, tail bias fence+syncthreads.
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
#define TPOW_EMBED_V4 1
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1
#endif
#ifndef TPOW_BIAS_V4
#define TPOW_BIAS_V4 1
#endif
#ifndef TPOW_WG2_PIPE
#define TPOW_WG2_PIPE 0
#endif
#ifndef TPOW_PERM
#define TPOW_PERM 1
#endif
#ifndef TPOW_QUAD_MODE
#define TPOW_QUAD_MODE 0
#endif
#ifndef TPOW_FIXED_COLUMNS
#define TPOW_FIXED_COLUMNS 1
#endif
#ifndef TPOW_TUNE_SPLIT
#define TPOW_TUNE_SPLIT TPOW_FIXED_COLUMNS
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif
#ifndef TPOW_READY_SLEEP
#define TPOW_READY_SLEEP 1    // 1: consumer-only 4-op mbarrier.try_wait.parity (NANOSLEEP.SYNCS, 29e99a41 +21.1 bp)
#endif
#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1    // 1: priority-separated double-buffered S.aux async prep+digest (29e99a41 +17.9 bp)
#endif

#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif
#include "nquad_perm4.cuh"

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
constexpr int kMainRowTiles = kMainTiles / 16;          // 896 (448 row-pairs of 384 rows)
constexpr int kSideRowTiles = kSideTiles / 16;          // 160 ( 80 row-pairs of 384 rows)
constexpr int kMainRows = kMainRowTiles * 192;          // 172,032
constexpr int kRows = (kMainRowTiles + kSideRowTiles) * 192; // 202,752 (528 blocks of 384 rows)
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * (kRows / 16);
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kMainBlocks % 8 == 0 && kSideBlocks % 2 == 0);
static_assert(kMainRows % 384 == 0 && kRows % 384 == 0);

constexpr uint64_t kL2EvictFirst  = 0x12F0000000000000ULL; // cute::TMA::CacheHintSm90::EVICT_FIRST
constexpr uint64_t kL2EvictLast   = 0x14F0000000000000ULL; // cute::TMA::CacheHintSm90::EVICT_LAST

// ── WGMMA & synchronization helpers ──────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
#if TPOW_READY_SLEEP
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
#else
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
#endif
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
static_assert(kSmem <= 232448, "Fits Hopper 227 KiB dynamic SMEM");

// Fused L4 -> L5 RS-WGMMA head with shared 8 KiB W5 slice at wg 2's retired panel-1 A slab
// and one coalesced 8 KiB cp.reduce.async.bulk per warpgroup (16x LDS.128 bias + EL=1).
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
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(wg_slab) : "memory");
    }
    __syncwarp();
}

#if TPOW_FIXED_COLUMNS
static_assert(kMainBlocks == 112 && kSideBlocks == 20 && kTilesPerBlock == 128);
static_assert(kRows == (4 * kTilesPerBlock + 16) * 384);
#endif

template<int M, int N>
__host__ __device__ __forceinline__ void stream_tile_coords(
    int block_idx, int it, int& rt, int& col, int& k_phase, int& bias_slot, bool& same_row, bool& same_col) {
    if constexpr (M * N == 2) {
        const unsigned cb = unsigned(block_idx);
        if (cb < 16u) {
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

    const unsigned main_strip   = unsigned(coord_block) >> 5;
    const unsigned main_col     = ((unsigned(coord_block) >> 1) & 15u) * 256u;
    const unsigned main_k_phase = main_strip * 8u;
    const unsigned main_r       = unsigned(coord_block) & 1u;
    const unsigned main_r_cta   = unsigned(blockIdx.x) % unsigned(M);
    const unsigned main_c_cta   = (unsigned(blockIdx.x) / unsigned(M)) % unsigned(N);

    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32u && elected && it < unsigned(kTilesPerBlock)) {
            int rt, col, k_phase, bias_slot;
            bool same_row, same_col;
#if TPOW_FIXED_COLUMNS
            if constexpr (M == 2 && N >= 4) {
                rt = int((4u * it + main_strip) * 2u + main_r);
                col = int(main_col);
                k_phase = int(main_k_phase);
                bias_slot = 0;
                same_row = false;
                same_col = (it != 0u);
            } else
#endif
            {
                stream_tile_coords<M, N>(coord_block, int(it), rt, col, k_phase, bias_slot, same_row, same_col);
            }

            const int s = int(t & 1u);
            const unsigned dst = base + unsigned(s) * kStageBytes;
            const unsigned bar = ready + 8u * unsigned(s);
            if (it > 0u || t >= unsigned(kStages)) {
                wait_empty(empty + 8u * unsigned(s), 1 ^ int((t >> 1) & 1u));
            }
            const bool reuse_x = same_row && (t == 0u || (!HEAD && t == 1u));
            const bool reuse_w = same_col && (t < unsigned(kStages));
            const bool fetch_bias = tail && !same_col && (it >= 2u * unsigned(tail_span)) && (t == unsigned(kStages));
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
            const int r = int(main_r_cta), c = int(main_c_cta);

            if (!reuse_x) {
                const int8_t* input = x + size_t(((rt >> 1) * 32 + panel) * 384 + (rt & 1) * 192) * 128u;
                if constexpr (N == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 24576, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes), "l"(input + p * 384 * 128),
                                        "r"(bar), "l"(kL2EvictFirst) : "memory");
                    }
                } else if constexpr (M == 1) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3, %4;"
                                 :: "r"(dst + c * kPanelBytes), "l"(input + c * 384 * 128), "r"(bar),
                                    "h"(uint16_t(0x3u)), "l"(kL2EvictFirst) : "memory");
                } else {
                    constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                    #pragma unroll
                    for (int slice = c; slice < 8; slice += N) {
                        int half = slice / 4, offset = (slice % 4) * kXPart;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 6144, [%2], %3, %4;"
                                     :: "r"(dst + half * kPanelBytes + offset * 128),
                                        "l"(input + (half * 384 + offset) * 128), "r"(bar),
                                        "h"(uint16_t(rowMask << r)), "l"(kL2EvictFirst) : "memory");
                    }
                }
            }
            if (!reuse_w) {
                if constexpr (M == 1) {
                    #pragma unroll
                    for (int p = 0; p < 2; ++p) {
                        const int8_t* src = w + size_t((panel + p) * 4096 + col) * 128u;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes + kXPanelBytes), "l"(src), "r"(bar),
                                        "l"(kL2EvictLast) : "memory");
                    }
                } else {
                    const int8_t* src = w + size_t((panel + r) * 4096 + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst + r * kPanelBytes + kXPanelBytes), "l"(src), "r"(bar),
                                    "h"(uint16_t(((1u << M) - 1) << (M * c))), "l"(kL2EvictLast) : "memory");
                }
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
    const uint32_t ax = low + uint32_t(wg) * (64u * 8u);
    const uint32_t bw = low + 192u * 8u;
    constexpr uint64_t high = (1ull << 62) | (64ull << 32);

    for (unsigned iter = 0; iter < unsigned(kTilesPerBlock); ++iter) {
        int rt, col, k_phase, bias_slot;
        bool same_row, same_col;
#if TPOW_FIXED_COLUMNS
        if constexpr (M == 2 && N >= 4) {
            rt = int((4u * iter + main_strip) * 2u + main_r);
            col = int(main_col);
            k_phase = int(main_k_phase);
            bias_slot = 0;
            same_row = false;
            same_col = (iter != 0u);
        } else
#endif
        {
            stream_tile_coords<M, N>(coord_block, int(iter), rt, col, k_phase, bias_slot, same_row, same_col);
        }
        const auto* tile_bias = cached + bias_slot * 256;

        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        uint2 first_bias[4]{};

        #pragma unroll 2
        for (unsigned t = 0; t < 16; ++t) {
            const int s = int(t & 1u);
            issue(iter + ((t + 1u) >> 4), (t + 1u) & 15u);
            wait_stage(ready + 8u * unsigned(s), int((t >> 1) & 1u));

            const bool lead = TPOW_WG2_PIPE && (t == 14u) && (wg == 2);
            const bool follow = TPOW_WG2_PIPE && (t == 15u) && (wg == 2);
            if (t == 15u && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            if (!follow) {
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
            }
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = unsigned(s * kStageBytes + i * kPanelBytes) / 16u;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(high | (ax + slab + uint32_t(j * 2)), high | (bw + slab + uint32_t(j * 2)), c, true,
                        std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            if (t == 15u && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (t == 15u) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) first_bias[j] = load_bias_pair(tile_bias, j, int(tid & 3u));
            }
            if (lead) continue;
            if (follow) {
                cute::warpgroup_wait<1>();
                release_stage<M, N>(empty);
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || t != 15u) release_stage<M, N>(empty + 8u * unsigned(s));
            if constexpr (HEAD) {
                if (t == 12u && tid < 64u) {
                    const char* pf = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192u + tid * 128u;
                    asm volatile("prefetch.global.L2 [%0];" :: "l"(pf));
                }
                if (t == 15u && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                if (t == 15u && (tid & ~31u) == 256u && elected) {
                    const unsigned hb = base + kHeadBarOffset;
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 8192, [%2], %3;"
                                 :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
                                    "l"(reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192u),
                                    "r"(hb), "l"(kL2EvictLast)
                                 : "memory");
                }
            }
        }
        if constexpr (HEAD) {
            head_epilogue_wg(c, rt, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, int(iter & 1u), wg, elected, first_bias);
            release_stage<M, N>(empty + 8u);
        } else {
            epilogue_tile<true>(c, rt, col, tile_bias, y, first_bias, next);
        }
        if (tail && ((iter + 1u) % unsigned(tail_span) == 0u)) {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            __syncthreads();
        }
    }
    if constexpr (HEAD) {
        if ((tid & 127u) < 32u && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// 512-thread streaming ld.global.cs + 15x LDS.128 hw-SHA head_digest_kernel
constexpr int kDigestUnits = 128;
constexpr int kDigestThreads = 512;
constexpr int kDigestSmem = kDigestUnits * 132 * int(sizeof(uint32_t)); // 67,584 B (< 99 KiB GB10 & 227 KiB H100)
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy_raw[];
    auto (*sy)[132] = reinterpret_cast<uint32_t (*)[132]>(sy_raw);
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

struct GridSplit {
    int main = kMainBlocks;
    int middle = 0;
    bool share_w = false;
    constexpr int side() const { return kMainBlocks + kSideBlocks - main - middle; }
};

struct State {
    tpow_params_t p{};
    int greatest_prio = 0, least_prio = 0;
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t side_done = nullptr, launched = nullptr;
    cudaEvent_t model_ready = nullptr;
#if TPOW_AUX_OVERLAP
    cudaEvent_t prepared[2] = {}, partials_ready[2] = {};
#endif
    GridSplit split;
    cudaStream_t middle = nullptr;
    cudaEvent_t middle_launched = nullptr, middle_done = nullptr;
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u, TPOW_BIAS_V4 != 0> embed_op[kBuffers]{};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    tpow_perm4::Workspace perm_ws{};
    uint32_t* part[kBuffers] = {};
    uint2* w5p = nullptr;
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
    for (unsigned idx = 0; idx < 4; ++idx) {
        const LayerDev& L = S.layers[idx + 1];
        if (prg_fill(sw, tpow::stream_w(idx + 1), 0, uint64_t(L.out) * L.in, S.perm_ws.raw_w + size_t(idx) * 4096u * 4096u, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4,    S.perm_ws.raw_b + size_t(idx) * 4096u,         st)) return -1;
    }
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;

    CK((tpow_perm4::compute_and_repack_all4<TPOW_BIAS_V4 != 0, TPOW_QUAD_MODE, TPOW_PERM != 0>(
        S.perm_ws,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b,
        S.layers[5].w, reinterpret_cast<uint8_t*>(S.w5p), st)));
    if (record_events) {
        CK(cudaEventRecord(S.model_ready, st));
    }
    return 0;
}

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
        cfg.gridDim = S.split.main;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = kSmem;
        cfg.stream = S.stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;
        auto mainK = S.use_cluster16 ? (head ? &hidden<2, 8, true> : &hidden<2, 8, false>)
                                     : (head ? &hidden<2, 4, true> : &hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              static_cast<const uint2*>(S.w5p), part));
        if (S.split.middle) {
            CK(cudaStreamWaitEvent(S.middle, S.launched, 0));
            cfg.gridDim = S.split.middle;
            cfg.stream = S.middle;
            attr.val.launchCompletionEvent.event = S.middle_launched;
            auto middleK = head ? &hidden<2, 4, true> : &hidden<2, 4, false>;
            CK(cudaLaunchKernelEx(&cfg, middleK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                                  static_cast<const uint2*>(S.w5p), part));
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
    for (int buf = 0; buf < kBuffers; ++buf) {
        for (auto& ge : S.grid_graph[buf]) {
            if (ge) cudaGraphExecDestroy(ge);
            ge = nullptr;
        }
    }
    S.has_grid_graphs = false;
}

void try_capture_grid_graphs() {
    destroy_grid_graphs();
    for (int buf = 0; buf < kBuffers; ++buf) {
        for (int g = 0; g < kBundle; ++g) {
            cudaGraph_t graph = nullptr;
            if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) {
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
            bool ok = run_grid(buf, g) == 0;
            cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
            if (!ok || end != cudaSuccess || !graph ||
                cudaGraphInstantiate(&S.grid_graph[buf][g], graph, nullptr, nullptr, 0) != cudaSuccess) {
                if (graph) cudaGraphDestroy(graph);
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
            cudaGraphDestroy(graph);
            (void)cudaGraphUpload(S.grid_graph[buf][g], S.stream);
        }
    }
    S.has_grid_graphs = true;
}
#endif

int prepare_batch(const SeedWords& sw, uint64_t first_unit, unsigned valid, int buf, cudaStream_t st) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    constexpr unsigned grid = kRows / 16;
    const unsigned padded = ((valid + grid - 1u) / grid) * grid;
    // Zero S.part BEFORE prg_fill(S.x0) so S.x0 stays hot in 60 MiB L2.
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0[buf], st))
        return -1;
#if TPOW_AUX_OVERLAP
    CK(cudaEventRecord(S.prepared[buf], st));
#endif
    return 0;
}

int run_grids(int buf, unsigned valid) {
    int g = 0;
    for (unsigned off = 0; off < valid; off += kRows / 16, ++g) {
#if TPOW_GRID_GRAPHS
        if (S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g) != 0) return -1;
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first_unit, unsigned valid, int slot, int buf, cudaStream_t st) {
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
        dmid, first_unit, valid, S.part[buf], S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.done[slot], st));
    return 0;
}

int compute_batch(const SeedWords& sw, const DigestMidstate& dmid,
                  uint64_t first_unit, int slot, unsigned valid, bool wait_weights) {
    if (prepare_batch(sw, first_unit, valid, 0, S.stream)) return -1;
    if (wait_weights) {
        CK(cudaStreamWaitEvent(S.stream, S.model_ready, 0));
    }
    if (run_grids(0, valid)) return -1;
    if (digest_batch(dmid, first_unit, valid, slot, 0, S.stream)) return -1;
    return 0;
}

#if TPOW_FIXED_COLUMNS && TPOW_TUNE_SPLIT
template<int N> bool fits_clusters(int minimum) {
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = 128;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cudaLaunchAttribute probe_attr{};
    probe_attr.id = cudaLaunchAttributeClusterDimension;
    probe_attr.val.clusterDim = {unsigned(2 * N), 1, 1};
    cfg.attrs = &probe_attr;
    cfg.numAttrs = 1;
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

    float warm, sums[2] = {};
    if (measure(true, warm)) return -1;
    int wins = 0, pairs = 0;
    for (int pair = 0; matches && pair < 4; ++pair) {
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
    S.split = (matches && wins >= 3 && sums[1] < 0.99f * sums[0]) ? candidate : control;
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
        CK(cudaStreamCreateWithPriority(&S.middle, cudaStreamNonBlocking, S.greatest_prio));
        CK(cudaEventCreateWithFlags(&S.middle_launched, cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.middle_done, cudaEventDisableTiming));
    }
    if (candidate.side() != S.split.side()) {
        if (compare_split(sw, dmid, candidate)) return -1;
    }
    candidate = S.split;
    candidate.share_w = true;
    return compare_split(sw, dmid, candidate);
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
    CK(cudaDeviceGetStreamPriorityRange(&S.least_prio, &S.greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, S.greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side, cudaStreamNonBlocking, S.greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, S.least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaEventCreateWithFlags(&S.model_ready, cudaEventDisableTiming));
    CK(tpow_perm4::alloc_workspace(S.perm_ws));
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMalloc(&S.part[buf], size_t(kBatchUnits) * 2048));
        CK(cudaMalloc(&S.x0[buf], size_t(kBatchUnits) * 1024));
#if TPOW_AUX_OVERLAP
        CK(cudaEventCreateWithFlags(&S.prepared[buf], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.partials_ready[buf], cudaEventDisableTiming));
#endif
    }
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    CK(cudaMemsetAsync(S.x0, 0, size_t(kBatchUnits) * 1024, S.stream));
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048, S.stream));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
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
        int dev = 0, sm_count = 132;
        (void)cudaGetDevice(&dev);
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, dev);
        for (int buf = 0; buf < kBuffers; ++buf) {
            if (S.embed_op[buf].init(kRows, kBatchUnits * 16, S.x0[buf], S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0)
                return -1;
        }
    }
#endif
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMemsetAsync(S.x0[buf], 0, size_t(kBatchUnits) * 1024u, S.stream));
        CK(cudaMemsetAsync(S.part[buf], 0, size_t(kBatchUnits) * 2048u, S.stream));
    }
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
    if (first_unit >= limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = n_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };

    // Launch batched 4-layer model preparation on S.aux (least_prio) and record S.model_ready.
    if (make_model(sw, S.aux, true)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int slot = int(b & 1), buf = slot % kBuffers;
            const unsigned valid = count(b);
#if TPOW_AUX_OVERLAP
            if (b == 0) {
                // Overlap Batch 0 memset+prg_fill on S.stream with make_model on S.aux, then wait ONCE on S.model_ready
                // so Batch 0 runs all 4 grids via cudaGraphLaunch with ZERO S.aux SM preemption!
                if (prepare_batch(sw, first, valid, 0, S.stream)) return -1;
                CK(cudaStreamWaitEvent(S.stream, S.model_ready, 0));
            } else {
                CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
            }
            if (run_grids(buf, valid)) return -1;
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            // FIFO on S.aux (least_prio):
            // - b==0: after make_model -> prepare(1, buf=1) -> wait(partials_ready[0]) -> digest(0, buf=0)
            // - b>=1: after digest(b-1, buf^1) -> prepare(b+1, buf^1) -> wait(partials_ready[buf]) -> digest(b, buf)
            if (b + 1 < n_batches && prepare_batch(sw, first + kBatchUnits, count(b + 1), buf ^ 1, S.aux))
                return -1;
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, slot, buf, S.aux)) return -1;
#else
            if (compute_batch(sw, dmid, first, slot, valid, b == 0)) return -1;
#endif
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            if (emit(emit_ctx, S.hdig[pb & 1], count(pb)) != 0) return -1;
        }
    }
    return 0;
}
