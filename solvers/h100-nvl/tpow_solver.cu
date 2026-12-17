// TPoW-v1 Hopper sm_90a solver:
// - Custom pure-PTX 3-WG 192x256x256 Cluster<2,8,1> + Cluster<2,1,1> persistent WGMMA (portable Cluster<2,4,1> fallback)
// - Stationary-W ping-pong K-traversal (t vs t^14) with column-group hold (kGroupTiles=64 main / 8 side -> -12.3% W TMA
//   L2 reads & SMEM writes, 64x fewer bias loads) + balanced 8-sender 48x128 X-first TMA multicast
// - Hoisted cluster peer empty-mbarrier pointers (mapa) + hoisted WGMMA base descriptors + elect.sync producer
// - L2-resident side-grid activation reuse (evict_normal for col < 14*256, evict_first on tail) inside 60 MiB L2
// - Resident-weight 84 KiB Cluster<8,1,1> TMA-multicast L0 embed + 1x shared 8 KiB W5 + 1x 8 KiB UBLKRED/WG L4->L5 head
// - Non-sleeping mbarrier try_wait (zero NANOSLEEP.SYNCS), 512-thread streaming ld.cs head digest, uploaded CUDA Graphs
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
#define TPOW_EMBED_V4 1
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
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

// Split rows across two concurrent grids on H100 NVL (132 SMs):
// - Main grid: 112 blocks = 7 x 16-block Cluster<2,8,1> (or portable fallback: 14 x 8-block Cluster<2,4,1>)
// - Side grid:  20 blocks = 10 x 2-block Cluster<2,1,1>
constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRows = kMainTiles / 16 * 192;
constexpr int kRows = kMainRows + kSideTiles / 16 * 192;
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * (kRows / 16);
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kMainBlocks % 8 == 0 && kSideBlocks % 2 == 0);

constexpr uint64_t kEvictNormal = 0x1000000000000000ULL;
constexpr uint64_t kEvictFirst  = 0x12F0000000000000ULL;
constexpr uint64_t kEvictLast   = 0x14F0000000000000ULL;

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

int make_map(CUtensorMap* map, int8_t* src, unsigned rows, unsigned tile_rows, unsigned width = 4096) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    CK(cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status));
    if (!fn || status != cudaDriverEntryPointSuccess) return -1;
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t dims[] = {width, rows};
    cuuint64_t stride[] = {width};
    cuuint32_t box[] = {128, tile_rows}, step[] = {1, 1};
    if (encode(map, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, src, dims, stride, box, step,
               CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_128B,
               CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) != CUDA_SUCCESS) {
        return -1;
    }
    return 0;
}

__device__ __forceinline__ uint32_t elect_one_sync() {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
    uint32_t pred = 0;
    asm volatile("{\n.reg .pred p;\nelect.sync _|p, 0xffffffff;\nselp.b32 %0, 1, 0, p;\n}\n" : "=r"(pred));
    return pred;
#else
    return (threadIdx.x & 31) == 0;
#endif
}

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ void load_tile_hint(unsigned dst, const CUtensorMap* map, int k, int row,
                                               unsigned bar, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "l"(policy) : "memory");
}

__device__ __forceinline__ void multicast_hint(unsigned dst, const CUtensorMap* map, int k, int row,
                                               unsigned bar, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "h"(mask), "l"(policy) : "memory");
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
    if constexpr (sizeof...(I) == 128) MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
    else MMA_64x32x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

__device__ __forceinline__ void epilogue(const uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y) {
    const int tid = threadIdx.x;
    const int r = row + (tid >> 5) * 16 + ((tid & 31) >> 2);
    const int lane = tid & 3;
    const size_t base_panel = size_t(col >> 7);
    const size_t row_off0 = (base_panel * size_t(kRows) + size_t(r)) * 128u + size_t(lane * 16);
    int8_t* dst0 = y + row_off0;
    int8_t* dst1 = dst0 + size_t(kRows) * 128u;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2]     = c[a]     * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
            }
        }
        int8_t* panel_ptr = (g < 2 ? dst0 : dst1) + ((g & 1) ? 64 : 0);
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            const uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0],  p[1],  p[2],  p[3]),
                                 pack_top(p[4],  p[5],  p[6],  p[7]),
                                 pack_top(p[8],  p[9],  p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            int8_t* dst = panel_ptr + i * 1024;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
// K=64 fallback embed (used only if TPOW_EMBED_V4 == 0).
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

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
constexpr uint32_t kOffset = 1376256;
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kXBytes = 192 * 128;
constexpr int kPanelBytes = kXBytes + 256 * 128;
constexpr int kStageBytes = kPanelBytes * 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kBiasBytes = 256 * sizeof(uint32_t);
constexpr int kHeadBarOffset = kBiasOffset + kBiasBytes;   // 1 shared mbarrier for 8 KiB W5 slice
constexpr int kSmem = kHeadBarOffset + 32;
static_assert(kSmem <= 232448, "Fits Hopper 227 KiB dynamic SMEM");

// Fused L4 -> L5 async RS-WGMMA head epilogue:
// - All 3 WGs share a single 8 KiB pre-swizzled W5 slice loaded once into stage-1 panel-1 A rows (0..8192 < kXBytes),
//   leaving both stage-1 W panels completely intact for Stationary-W ping-pong reuse on the next tile!
// - Each WG stages its 4 contiguous units (8,192 B) in stage-1 panel-0 A rows (0..24576 == kXBytes) and emits
//   1x 8,192 B cp.reduce.async.bulk.add.u32 (4x fewer UBLKRED ops per WG).
__device__ __forceinline__ void head_epilogue_wg(const uint32_t* c, int row, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid >> 5;
    [[maybe_unused]] uint32_t a[8][4];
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
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    const uint64_t w5_desc_base = descriptor(stage + kPanelBytes);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            w5_desc_base + uint64_t((kc >> 2) * 256 + (kc & 3) * 2),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]);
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
    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127) < 32 && elect_one_sync()) {
        uint32_t* dst = part + size_t((row + wg * 64) >> 4) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(stage + wg * 8192) : "memory");
    }
}

// Supports N=8 (16-CTA cluster, 112 main blocks), N=4 (portable 8-CTA cluster fallback, 112 main blocks),
// and N=1 (2-CTA cluster, 20 side blocks).
template<int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const __grid_constant__ CUtensorMap x,
       const __grid_constant__ CUtensorMap w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint8_t* __restrict__ w5s, uint32_t* __restrict__ part) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(M == 2 && (N == 1 || N == 4 || N == 8));
    constexpr int kBlocks = (N == 1) ? kSideBlocks : kMainBlocks;
    // Deep stationary-W column-group hold:
    // - Main (N=8/4, 112 blocks): kGroupTiles=64 -> 126/128 tiles reuse W stages 0&1 (-12.30% W TMA) + 64x fewer bias loads
    // - Side (N=1,   20 blocks): kGroupTiles=8  -> 12 MiB per band fits comfortably inside 60 MiB L2 alongside 16 MiB W!
    constexpr int kGroupTiles = (N == 1) ? 8 : 64;
    static_assert(kTilesPerBlock % kGroupTiles == 0 && kBlocks * (kTilesPerBlock / kGroupTiles) % (16 * M) == 0);
    static_assert(kStages == 2 && 12 * 2048 == kXBytes && 8192 <= kXBytes);
    constexpr int kFirstRow = (N == 1) ? kMainRows : 0;
    constexpr int kXPart = (N == 8) ? 48 : 96;
    constexpr int consumers = M + N - 1;

    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const int tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);

    if (tid < 32 && elect_one_sync()) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(3 * consumers));
        }
        if constexpr (HEAD) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    // Hoist loop-invariant DSM peer empty-mbarrier pointer (1 register: peer_empty0 + 8*s).
    const int lane128 = tid & 127;
    const int rank = blockIdx.x % (M * N);
    const bool do_release = (lane128 < M * N) && (lane128 % M == rank % M || lane128 / M == rank / M);
    unsigned peer_empty0 = 0;
    if (do_release) {
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_empty0) : "r"(empty), "r"(lane128));
    }
    auto release_stage_s = [&](int s) __attribute__((always_inline)) {
        if (do_release) {
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer_empty0 + 8 * s) : "memory");
        }
    };

    struct Tile { int row, col, phase; };
    auto tile_at = [&](int it) __attribute__((always_inline)) {
        const int group = int(blockIdx.x) + (it / kGroupTiles) * kBlocks;
        const int band = group / (16 * M);
        const int pair = band * kGroupTiles + (it % kGroupTiles);
        return Tile{kFirstRow + (pair * M + (group % M)) * 192, ((group / M) & 15) * 256, (band * 8) & 31};
    };

    auto issue = [&](int it, int t_step) __attribute__((always_inline)) {
        if (tid < 32 && elect_one_sync() && it < kTilesPerBlock) {
            const Tile tile = tile_at(it);
            const int row = tile.row, col = tile.col;
            const int r = blockIdx.x % M;
            const int c_blk = (blockIdx.x / M) % N;
            const int s = t_step & 1;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            if (it != 0 || t_step >= kStages) {
                wait_stage(empty + 8 * s, 1 ^ ((t_step >> 1) & 1));
            }
            const bool first = (it % kGroupTiles) == 0;
            const bool reuse_w = !first && (t_step < kStages);
            const bool fetch_bias = first && (t_step == kStages);
            const int bytes = (reuse_w ? 2 * kXBytes : kStageBytes) + (fetch_bias ? kBiasBytes : 0);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(bytes) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset), "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            // Ping-pong K-traversal: steps 14,15 of previous tile remain resident in stages 0,1 as steps 0,1 of next tile.
            const int k = (it & 1) ? (t_step ^ 14) : t_step;
            const int panel = (2 * k + tile.phase) & 31;
            if constexpr (N == 1) {
                // Keep 12 MiB side band hot in L2 across all 16 column reuses; evict_first on final 2 columns.
                const uint64_t pol_x = (col < 14 * 256) ? kEvictNormal : kEvictFirst;
                load_tile_hint(dst, &x, 0, panel * kRows + row, bar, pol_x);
                load_tile_hint(dst + kPanelBytes, &x, 0, (panel + 1) * kRows + row, bar, pol_x);
            } else {
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                const int half_x = c_blk / (N / 2);
                const int x_off  = (c_blk % (N / 2)) * kXPart;
                multicast_hint(dst + half_x * kPanelBytes + x_off * 128, &x, 0,
                               (panel + half_x) * kRows + row + x_off, bar, uint16_t(rowMask << r), kEvictFirst);
            }
            if (!reuse_w) {
                multicast_hint(dst + r * kPanelBytes + kXBytes, &w, 0,
                               (panel + r) * 4096 + col, bar, uint16_t(((1u << M) - 1) << (M * c_blk)), kEvictLast);
            }
        }
    };
    issue(0, 0);

    for (int iter = 0; iter < kTilesPerBlock; ++iter) {
        const Tile tile = tile_at(iter);
        const int row = tile.row, col = tile.col;
        uint32_t c[128];
        #pragma unroll
        for (auto& v : c) v = kOffset;
        const int wg = __shfl_sync(0xffffffffu, tid >> 7, 0);
        #pragma unroll 4
        for (int t = 0; t < 16; ++t) {
            const int s = t & 1;
            issue(iter + ((t + 1) >> 4), (t + 1) & 15);
            wait_stage(ready + 8 * s, (t >> 1) & 1);
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            const uint64_t da0 = descriptor(base + s * kStageBytes + wg * 64 * 128);
            const uint64_t db0 = descriptor(base + s * kStageBytes + kXBytes);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const uint64_t da = da0 + uint64_t((i * kPanelBytes) >> 4);
                const uint64_t db = db0 + uint64_t((i * kPanelBytes) >> 4);
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(da + uint64_t(j * 2), db + uint64_t(j * 2), c, true, std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || t != 15) release_stage_s(s);
            if constexpr (HEAD) {
                if (t == 15 && wg == 0) {
                    asm volatile("bar.sync 1, 128;" ::: "memory");
                    if (tid < 32 && elect_one_sync()) {
                        const unsigned hb = base + kHeadBarOffset;
                        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], 8192, [%2];"
                                     :: "r"(base + kStageBytes + kPanelBytes),
                                        "l"(w5s + size_t(col >> 8) * 8192u), "r"(hb)
                                     : "memory");
                    }
                }
            }
        }
        if constexpr (HEAD) {
            head_epilogue_wg(c, row, cached, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
            release_stage_s(1);
        } else {
            epilogue(c, row, col, cached, y);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
        }
    }
    if constexpr (HEAD) {
        if ((tid & 127) < 32) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// Swizzled W5 slices for the RS-wgmma head: w5s[tile16][panel q][n][128 B SW128].
__global__ void __launch_bounds__(256) pack_w5s_kernel(const int8_t* __restrict__ w5, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096 + tile * 256 + kc * 32 + lc];
}

// 512-thread cooperative transpose + 1-warp SHA-256 digest (from 5ba33ebf) with streaming ld.global.cs.
constexpr int kDigestUnits = 32;
constexpr int kDigestThreads = 512;
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    __shared__ uint32_t sy[kDigestUnits][129];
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
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i) : "memory");
        uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
        uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
        uint32_t bx = sb[colx], by = sb[colx + 1];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[(g * 32 + colx) >> 1]       = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
        y[((g + 8) * 32 + colx) >> 1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
    }
    __syncthreads();
    if (uint32_t(tid) < cnt) {
        uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

// PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    uint64_t counter = blk;
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        counter = (blk / 4 % 4096) * 128 + (blk / (4 * 4096)) * 4 + blk % 4;
    }
    tpow::prg_block_mid(mid, first_block + counter, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        uint32_t packed[8];
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            packed[4 * i]     = __byte_perm(w[i],     w[2 + i], 0x5410);
            packed[4 * i + 1] = __byte_perm(w[4 + i], w[6 + i], 0x5410);
            packed[4 * i + 2] = __byte_perm(w[i],     w[2 + i], 0x7632);
            packed[4 * i + 3] = __byte_perm(w[4 + i], w[6 + i], 0x7632);
        }
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            uint2 z = make_uint2(packed[2 * i], packed[2 * i + 1]);
            reinterpret_cast<uint2*>(out + (off & ~uint64_t(63)))[2 * i + (blk & 1)] = z;
        }
        return;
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
    CUtensorMap main_x[2], side_x[2], wmap[4];
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t w_ready[6] = {};
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<8, 0u> embed_op{};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    uint32_t* part = nullptr;   // [kBatchUnits][512] reduced L5 int32 partials
    uint8_t* w5s = nullptr;     // pre-swizzled W5 slices (128 KiB)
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
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b, st)) return -1;
        if (l == 5) {
            pack_w5s_kernel<<<512, 256, 0, st>>>(L.w, S.w5s);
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
        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true> : hidden<2, 8, false>)
                                     : (head ? hidden<2, 4, true> : hidden<2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.main_x[j & 1], S.wmap[j], S.layers[j + 1].b, y,
                              S.w5s, part));
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
        auto sideK = head ? hidden<2, 1, true> : hidden<2, 1, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.side_x[j & 1], S.wmap[j], S.layers[j + 1].b, y, S.w5s, part);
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
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048));
    CK(cudaMalloc(&S.w5s, size_t(16) * 8192u));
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

    CK(cudaFuncSetAttribute(hidden<2, 1, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 1, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4, true>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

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

    for (int i = 0; i < 2; ++i) {
        if (make_map(&S.main_x[i], S.act[i], kRows * 32, S.use_cluster16 ? 48 : 96, 128)) return -1;
        if (make_map(&S.side_x[i], S.act[i], kRows * 32, 192, 128)) return -1;
    }
    for (int i = 0; i < 4; ++i) {
        if (make_map(&S.wmap[i], S.layers[i + 1].w, 4096 * 32, 256, 128)) return -1;
    }

    // Warm up kernels and initialize padding rows with a disposable seed.
    // If Cluster<2,8,1> fails at launch time, re-encode main_x to 96 rows and fall back to Cluster<2,4,1>.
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
    CK(cudaMemsetAsync(S.x0, 0, size_t(kBatchUnits) * 1024u, S.stream));
    if (make_model(sw, S.stream, false)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kRows / 16, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        for (int i = 0; i < 2; ++i) {
            if (make_map(&S.main_x[i], S.act[i], kRows * 32, 96, 128)) return -1;
        }
        if (compute_batch(sw, dmid, 0, 0, kRows / 16, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs) {
        for (auto ge : S.grid_graph) {
            if (cudaGraphUpload(ge, S.stream) != cudaSuccess) {
                (void)cudaGetLastError();
                destroy_grid_graphs();
                break;
            }
        }
        if (S.has_grid_graphs && cudaStreamSynchronize(S.stream) != cudaSuccess) {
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
