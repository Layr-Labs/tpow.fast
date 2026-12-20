#pragma once
#include <cstddef>

// Each full main cluster sweeps four groups of output columns
// on its own four rows. The last 20 blocks cover a separate band.
// Short grids retain the original two-row topology:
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

constexpr int kSweepM = 4;
constexpr int kSweepN = 4;
constexpr int kSmallM = 4;
constexpr int kSmallN = 2;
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
    if constexpr (Full) {
        static_assert(kTilesPerBlock == 128 && TPOW_SIDE_TOPO == 2 && TPOW_KREUSE);
        static_assert((M == 4 && (N == 2 || N == 4)) || (M == 1 && N == 2));
        // Turn back at either end of the four adjacent columns.
        // On a bend we keep the weights and the previous bias.
        const unsigned p = (it & 3u) ^ ((0u - ((it >> 2u) & 1u)) & 3u);
        const bool across = (it & 3u) != 0u;
        const bool retain = it && !across;
        if constexpr (M == 4) {
            if (block < kMainBlocks) {
                const unsigned group = block >> 4;
                const unsigned q = p;
                const unsigned row = (it & ~3u) * 7u + (group << 2u) + (block & 3u);
                const unsigned col = q * 4u + ((block >> 2u) & 3u);
                return {row, col, 0u, q & 1u,
                        !retain, retain, across, (it & 3u) == 3u};
            }
            const unsigned row = 896u + (it & ~3u) + (block & 3u);
            const unsigned col = 2u * p + ((block >> 2u) & 1u);
            return {row, col, 0u, p & 1u, !retain, retain, across, (it & 3u) == 3u};
        } else if (block < 8u) {
            const unsigned row = 896u + (it & ~3u) + (block >> 1u);
            const unsigned col = 8u + 2u * p + (block & 1u);
            return {row, col, 0u, p & 1u, !retain, retain, across, (it & 3u) == 3u};
        }
        // The last four blocks still cover 32 rows, with four columns per pass.
    }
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

// For the regular 4 by 4 sweep, one request covers two K panels.
// At a change of row, retain W; at a change of column, retain X
// unless it supplied storage to the fused final projection.
struct Sweep {
    unsigned x, w, bytes, q;
    bool input, weights, bias, final_column;
};
template<bool Head>
SCHED_HD constexpr Sweep sweep_request(unsigned g) {
    constexpr unsigned pitch = kActStride;
    const unsigned quadrant = (g >> 4) & 3u;
    const unsigned q = ((g >> 4) ^ (0u - ((g >> 6) & 1u))) & 3u;
    const unsigned rot = (0u - ((g >> 4) & 1u)) & 14u;
    const unsigned panel = ((g & 15u) ^ rot) * 2u;
    const bool input = (g & 15u) >= (Head ? 1u : 2u) || !quadrant;
    const bool weights = g < 2u || (g & 63u) >= 2u;
    const bool bias = g == 2u || (quadrant && (g & 15u) == 2u);
    return {((g >> 6) * 448u + panel) * pitch,
            (panel << 19) + (q << 17),
            (input ? 2 * kXBytes : 0u) + (weights ? 2 * kWBytes : 0u) + (bias ? kBiasBytes : 0u),
            q, input, weights, bias, quadrant == 3u};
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
