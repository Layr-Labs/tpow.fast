#pragma once
#include <cstddef>

// 2: 4-strip intra-TPC stationary-W topology:
//    Main: 112 CTAs in 7 x Cluster<2,8,1> (portable fallback: 14 x Cluster<2,4,1>)
//    Mid:    8 CTAs in 1 x Cluster<2,4,1>
//    Side:  12 CTAs in 6 x Cluster<1,2,1> (4 strip pairs + 2 4-phase serpentine tail pairs)
#ifndef TPOW_SIDE_TOPO
#define TPOW_SIDE_TOPO 2
#endif
#ifndef TPOW_STATIONARY_W
#define TPOW_STATIONARY_W 1
#endif
#ifndef TPOW_KREUSE
#define TPOW_KREUSE 1
#endif
#ifndef TPOW_BLOCK384
#define TPOW_BLOCK384 1
#endif
#ifndef TPOW_READY_SLEEP
#define TPOW_READY_SLEEP 1
#endif
#ifndef TPOW_STAGGER_T
#define TPOW_STAGGER_T 15
#endif
#ifndef TPOW_USE_SAT
#define TPOW_USE_SAT 1
#endif
#ifndef TPOW_HOIST_MAPA
#define TPOW_HOIST_MAPA 1
#endif
#ifndef TPOW_EMBED_CLEAN
#define TPOW_EMBED_CLEAN 1
#endif
#ifndef TPOW_X_HINT
#define TPOW_X_HINT 0
#endif
#ifndef TPOW_K_UNROLL
#define TPOW_K_UNROLL 4
#endif
#ifndef TPOW_TILES_PER_BLOCK
#define TPOW_TILES_PER_BLOCK 128
#endif

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
static_assert(TPOW_TILES_PER_BLOCK >= 64 && (TPOW_TILES_PER_BLOCK % 64) == 0);

constexpr int kMainM = 2;
constexpr int kMainN = 8;
constexpr int kMidM  = 2;
constexpr int kMidN  = 4;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;

constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks  = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == (132u * kTilesPerBlock / 16u * 192u) && kRows % kActRows == 0 && kRows % 128 == 0 && kRows % 16 == 0);

// SW64/SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
// Returns size_t so multi-page embed spans (up to 8 * 202,752 rows = 6.64 GiB) never overflow 32 bits.
SCHED_HD constexpr size_t act_offset(unsigned panel, unsigned row) {
    return ((size_t(row / kActRows) * 32ull + size_t(panel)) * size_t(kActRows) + size_t(row % kActRows)) * 128ull;
}

// Fast division-free offset when row == tile_row * 192 (since 384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        return ((((tile_row >> 1) * 32u + panel) * 384u) + ((tile_row & 1u) * 192u)) * 128u;
    } else {
        return (panel * kRows + tile_row * 192u) * 128u;
    }
}

// A step produces eight complete rows of tiles. The last two
// pairs of blocks complete one additional row per four steps.
constexpr bool kFineLast = TPOW_SIDE_TOPO == 2 && TPOW_STATIONARY_W;
SCHED_HD constexpr unsigned units_for_steps(unsigned steps) {
    return 96u * steps + 12u * (steps / 4u);
}
SCHED_HD constexpr unsigned steps_for_units(unsigned units) {
    if constexpr (!kFineLast) return 8u * ((units + 791u) / 792u);
    const unsigned groups = units / 396u;
    const unsigned extra = (units % 396u + 95u) / 96u;
    return 4u * groups + (extra > 4u ? 4u : extra);
}
template<int M, int N>
SCHED_HD constexpr unsigned block_steps(unsigned bid, unsigned steps) {
    if constexpr (kFineLast && M == 1 && N == 2) {
        if (bid >= kSideBlocks - 4u) return steps & ~3u;
    }
    return steps;
}
SCHED_HD constexpr unsigned embed_rows_for(unsigned steps) {
    return (units_for_steps(steps) * 16u + 127u) & ~127u;
}
static_assert(units_for_steps(kTilesPerBlock) == kRows / 16u);

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<bool Full, int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        if constexpr (M == 2) {
            const unsigned band = block >> 5;
            const unsigned half = (block >> 4) & 1u;
            const bool evict_x = (band < 3u && half == 1u);
            return {8u * it + 2u * band + (block & 1u), (block >> 1) & 15u, band * 8u, 0u,
                    it == 0u, it != 0u, false, evict_x};
        } else {
            constexpr unsigned tail = kSideBlocks - 4u;
            if (block < tail) {
                if constexpr (TPOW_SIDE_TOPO == 2) {
                    return {8u * it + 6u + (block >> 2), 12u + (block & 3u), 24u, 0u,
                            it == 0u, it != 0u, false, (block & 3u) >= 2u};
                }
                return {8u * it + 6u + ((block + kMidBlocks) >> 3), 8u + (block & 7u), 24u, 0u,
                        it == 0u, it != 0u, false, (block & 7u) >= 6u};
            }
            const unsigned s = Full ? kTilesPerBlock : steps;
            const unsigned n = s / 4u;
            const unsigned ph = it / n, u = it % n;
            return {8u * s + ((ph & 1u) ? n - 1u - u : u), 4u * ph + (block - tail), 0u, ph & 1u,
                    u == 0u, u != 0u, u == 0u && it != 0u, ph == 3u};
        }
    } else {
        constexpr bool main = M == 2 && N != 1;
        constexpr bool mid = (M == 1 && N == 8);
        constexpr unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
        constexpr unsigned first = main ? 0 : (kMainBlocks + (mid ? 0 : kMidBlocks)) * kTilesPerBlock / 16;
        unsigned tile = block + it * blocks, strip = tile / (16 * M), col = tile / M % 16;
        return {first + strip * M + tile % M, col, (strip * 8) & 31,
                main ? col / 8 : (N == 1 ? 0 : it & 1), !main || it < 2, false, false, true};
    }
}

constexpr unsigned kDirectTiles = kMainBlocks / 16u * kTilesPerBlock;
constexpr unsigned kDirectRows = kDirectTiles * 192u;
constexpr unsigned kDirectThreads = kDirectRows * 2u;
constexpr unsigned kOtherBlocks = kMidBlocks + kSideBlocks;
static_assert(kMainBlocks == 112 && kOtherBlocks == 20 && kActRows == 384u);
static_assert(kDirectRows % kActRows == 0 && kDirectThreads % 256u == 0);
static_assert(kRows == kDirectRows + (kTilesPerBlock + kTilesPerBlock/4u)*192u);

template<bool Other, bool Full, int M, int N>
SCHED_HD constexpr Tile choose_tile(unsigned bid, unsigned it, unsigned steps) {
    if constexpr (Other) {
        static_assert(Full && M == 1 && N == 2);
        // The first sixteen blocks own a column each. The four others
        // use the ordinary four-phase tail with local IDs 8 through 11.
        if (bid < 16u) return {kDirectTiles + it, bid, 24u, 0u,
                               it == 0u, it != 0u, false, bid >= 14u};
        return tile_at<Full,M,N>(bid - 8u, it, steps);
    }
    return tile_at<Full,M,N>(bid, it, steps);
}

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2 * kPanelBytes;
constexpr unsigned kBiasBytes = 256 * 4;
struct Transfer {
    unsigned panel, bytes;
    bool x, w, bias;
};

template<bool Head>
SCHED_HD constexpr Transfer transfer(Tile tile, unsigned it, unsigned t) {
    unsigned kt = TPOW_KREUSE && (it & 1) ? t ^ 14 : t;
    bool reuse = TPOW_KREUSE && t < 2;
    bool x = !(reuse && tile.reuse_x && (!Head || t == 0));
    bool w = !(reuse && tile.reuse_w);
    bool bias = t == 2 && tile.load_bias;
    return {(2 * kt + tile.phase) & 31,
            (x ? 2 * kXBytes : 0) + (w ? 2 * kWBytes : 0) + (bias ? kBiasBytes : 0),
            x, w, bias};
}

// Main and middle clusters keep their column and bias for the
// whole grid. Count requests, including the first one, from zero.
struct Request {
    unsigned x, w, bytes;
    bool weights;
};
SCHED_HD constexpr Request linear_request(unsigned block, unsigned g) {
    constexpr unsigned pitch = kActStride;
    const unsigned band = block >> 5;
    // Every other tile starts with the preceding tile's last
    // pair of stages. All 16 stages remain a permutation.
    const unsigned rot = -((g >> 4) & 1u) & 14u;
    const unsigned panel = ((g ^ rot) * 2u + 8u * band) & 31u;
    // The first tile needs both weight slots initialized. After
    // that, they are retained for the first two requests per tile.
    const bool copy = g < 2u || (g & 15u) >= 2u;
    return {(((g >> 4) * 128u + panel) * pitch),
            panel * (4096u * 128u),
            kXBytes * 2u + (copy ? kWBytes * 2u : 0u) + (g == 0 ? kBiasBytes : 0u),
            copy};
}

#ifdef __CUDACC__
// Only consumer waits may sleep. Producer empty[] waits use the short form.
__device__ __forceinline__ void wait_stage(unsigned bar, unsigned parity) {
    asm volatile("{ .reg .pred p;\n"
#if TPOW_READY_SLEEP
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
#else
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
#endif
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}
#endif

} // namespace tpow_schedule
#undef SCHED_HD
