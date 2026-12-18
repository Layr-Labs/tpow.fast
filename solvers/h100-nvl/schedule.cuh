#pragma once

// 2: 4-strip intra-TPC stationary-W topology:
//    Main: 112 CTAs in 7 x Cluster<2,8,1> (portable fallback: 14 x Cluster<2,4,1>)
//    Mid:    8 CTAs in 1 x Cluster<2,4,1>
//    Side:  12 CTAs in 6 x Cluster<1,2,1> (4 strip pairs + 2 sub-banded asymmetric tail pairs)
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
#define TPOW_K_UNROLL 2
#endif

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(TPOW_SIDE_TOPO == 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);

constexpr int kMainM = 2;
constexpr int kMainN = 8;
constexpr int kMidM  = 2;
constexpr int kMidN  = 4;
constexpr int kSideM = 1;
constexpr int kSideN = 2;

constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks  = 8;
constexpr unsigned kSideBlocks = 12;

// Full macro-grid: 128 strip CTAs execute 256 steps (2,048 row-tiles = 24,576 units),
// while the 4 supplemental Cluster<1,2,1> tail CTAs execute 240 steps across 4 L2-resident
// 15-row-tile (11.25 MiB) serpentine sub-bands (60 row-tiles = 720 units), eliminating
// both 48 MiB L2 tail thrashing and 128-SM S.side_done straggler stalls.
constexpr unsigned kTilesPerBlock = 256;
constexpr unsigned kTailSubBands  = 4;
constexpr unsigned kTailSubRows   = 15;
constexpr unsigned kFullTailRows  = kTailSubBands * kTailSubRows;   // 60 row-tiles
constexpr unsigned kFullTailSteps = 4 * kFullTailRows;              // 240 steps

constexpr unsigned kRows      = (8 * kTilesPerBlock + kFullTailRows) * 192;          // 404,736 rows (25,296 units)
constexpr unsigned kAllocRows = (8 * kTilesPerBlock + kTilesPerBlock / 4) * 192;     // 405,504 rows (max short-grid cap)
constexpr unsigned kActRows   = TPOW_BLOCK384 ? 384 : kAllocRows;
constexpr unsigned kActStride = kActRows * 128;

static_assert(kRows == 404736 && kRows % 384 == 0 && kRows % 128 == 0 && kRows % 16 == 0);
static_assert(kAllocRows == 405504 && kAllocRows % 384 == 0 && kAllocRows >= kRows);

// SW64/SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

// Fast division-free offset when row == tile_row * 192 (since 384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        return ((((tile_row >> 1) * 32 + panel) * 384) + ((tile_row & 1) * 192)) * 128;
    } else {
        return (panel * kAllocRows + tile_row * 192) * 128;
    }
}

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<bool Full, int M, int N>
SCHED_HD constexpr unsigned steps_for_block(unsigned block, unsigned length) {
    if constexpr (!Full) return length;
    if constexpr (M == 1 && N == 2) {
        return block < (kSideBlocks - 4u) ? kTilesPerBlock : kFullTailSteps;
    }
    return kTilesPerBlock;
}

template<bool Full, int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
    if constexpr (M == 2) {
        // Unified mapping for Main Cluster<2,8,1> (block 0..111), portable Main
        // Cluster<2,4,1> (block 0..111), and Mid Cluster<2,4,1> (block 112..119):
        // Bands 0..2 (block 0..95):   rows 8*it + 2*band + (0..1), cols 0..15, phase 8*band.
        // Band 3     (block 96..119): rows 8*it + 6..7, cols 0..11, phase 24.
        const unsigned band = block >> 5;
        const unsigned half = (block >> 4) & 1u;
        const bool evict_x = (band < 3u && half == 1u);
        return {8u * it + 2u * band + (block & 1u), (block >> 1) & 15u, band * 8u, 0u,
                it == 0u, it != 0u, false, evict_x};
    } else {
        static_assert(M == 1 && N == 2);
        constexpr unsigned tail = kSideBlocks - 4u; // 8
        if (block < tail) {
            // 4 Cluster<1,2,1> pairs complete Band 3 columns 12..15 across rows 8*it + 6..7.
            return {8u * it + 6u + (block >> 2), 12u + (block & 3u), 24u, 0u,
                    it == 0u, it != 0u, false, (block & 3u) >= 2u};
        }
        if constexpr (Full) {
            // 4 L2-resident sub-bands of 15 row-tiles (11.25 MiB X each) with
            // alternating column-phase direction across sub-bands so W and bias
            // stay resident across sub-band transitions (13 W loads instead of 16).
            constexpr unsigned kSubTiles = 4u * kTailSubRows; // 60
            const unsigned sub = it / kSubTiles, rem = it % kSubTiles;
            const unsigned ph_raw = rem / kTailSubRows, u = rem % kTailSubRows;
            const unsigned ph = (sub & 1u) ? (3u - ph_raw) : ph_raw;
            const bool turn = (u == 0u && ph_raw != 0u);
            const bool load = (it == 0u) || turn;
            return {8u * kTilesPerBlock + sub * kTailSubRows + ((ph_raw & 1u) ? (kTailSubRows - 1u - u) : u),
                    4u * ph + (block - tail), 0u, ph & 1u,
                    load, !load, turn, ph_raw == 3u};
        } else {
            // Symmetric serpentine tail for arbitrary positive multiples of 8 steps.
            const unsigned n = steps / 4u;
            const unsigned ph = it / n, u = it % n;
            return {8u * steps + ((ph & 1u) ? n - 1u - u : u), 4u * ph + (block - tail), 0u, ph & 1u,
                    u == 0u, u != 0u, u == 0u && it != 0u, ph == 3u};
        }
    }
}

// Host/compatibility wrapper for short-grid schedule checks.
template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
    return tile_at<false, M, N>(block, it, steps);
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
    // XOR preserves slot parity and swaps 14,15 with 0,1 at each turn.
    unsigned kt = TPOW_KREUSE && (it & 1) ? t ^ 14 : t;
    bool reuse = TPOW_KREUSE && t < 2;
    bool x = !(reuse && tile.reuse_x && (!Head || t == 0));
    bool w = !(reuse && tile.reuse_w);
    bool bias = t == 2 && tile.load_bias;
    return {(2 * kt + tile.phase) & 31,
            (x ? 2 * kXBytes : 0) + (w ? 2 * kWBytes : 0) + (bias ? kBiasBytes : 0),
            x, w, bias};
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
