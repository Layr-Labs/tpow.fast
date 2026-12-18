#pragma once

// 2: 4-strip intra-TPC stationary-W topology:
//    Main: 112 CTAs in 7 x Cluster<2,8,1> (portable fallback: 14 x Cluster<2,4,1>)
//    Mid:    8 CTAs in 1 x Cluster<2,4,1>
//    Side:  12 CTAs in 6 x Cluster<1,2,1> (4 strip pairs + 2 L2-resident sub-banded tail pairs)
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
#define TPOW_TILES_PER_BLOCK 256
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

// 256 tiles/CTA (kBundle = 2, kRows = 405,504 = 25,344 units/grid) halves persistent grid
// launches, stream-join drains, and HBM3 full-weight reloads while keeping per-grid S.part
// at 49.50 MiB (< 60 MiB L2) and sub-banding the 4 supplemental CTAs into 4 x 16-row-tile
// (12.00 MiB X) L2-resident serpentine windows inside 60 MiB L2.
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kTailSubRows   = 16;
constexpr unsigned kRows          = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows       = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride     = kActRows * 128;

static_assert(kRows == 405504 && kRows % kActRows == 0 && kRows % 128 == 0 && kRows % 16 == 0);

// SW64/SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32u + panel) * kActRows + (row % kActRows)) * 128u;
}

// Fast division-free offset when row == tile_row * 192 (since 384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        return ((((tile_row >> 1) * 32u + panel) * 384u) + ((tile_row & 1u) * 192u)) * 128u;
    } else {
        return (panel * kRows + tile_row * 192u) * 128u;
    }
}

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<bool Full, int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        if constexpr (M == 2) {
            // Unified mapping for Main Cluster<2,8,1> (block 0..111), portable Main
            // Cluster<2,4,1> (block 0..111), and Mid Cluster<2,4,1> (block 112..119).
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
                            it == 0u, it != 0u, false, true};
                }
                return {8u * it + 6u + ((block + kMidBlocks) >> 3), 8u + (block & 7u), 24u, 0u,
                        it == 0u, it != 0u, false, true};
            }
            if constexpr (Full) {
                // 4 L2-resident sub-bands of 16 row-tiles (12.00 MiB X each, 64 steps/sub-band)
                // with alternating column-phase direction across sub-bands so W and bias stay
                // resident across sub-band transitions; evict_normal on ph_raw < 3 and evict_first
                // on ph_raw == 3 keeps the active 12 MiB window in L2 without displacing 16 MiB W.
                const unsigned sub = it >> 6;
                const unsigned ph_raw = (it >> 4) & 3u;
                const unsigned u = it & 15u;
                const unsigned ph = (sub & 1u) ? (3u - ph_raw) : ph_raw;
                const bool turn = (u == 0u && ph_raw != 0u);
                const bool load = (it == 0u) || turn;
                return {8u * kTilesPerBlock + (sub << 4) + ((ph_raw & 1u) ? (15u - u) : u),
                        4u * ph + (block - tail), 0u, ph & 1u,
                        load, !load, turn, ph_raw == 3u};
            } else {
                if ((steps & 63u) == 0u) {
                    const unsigned sub = it >> 6;
                    const unsigned ph_raw = (it >> 4) & 3u;
                    const unsigned u = it & 15u;
                    const unsigned ph = (sub & 1u) ? (3u - ph_raw) : ph_raw;
                    const bool turn = (u == 0u && ph_raw != 0u);
                    const bool load = (it == 0u) || turn;
                    return {8u * steps + (sub << 4) + ((ph_raw & 1u) ? (15u - u) : u),
                            4u * ph + (block - tail), 0u, ph & 1u,
                            load, !load, turn, ph_raw == 3u};
                }
                const unsigned n = steps / 4u;
                const unsigned ph = it / n, u = it % n;
                return {8u * steps + ((ph & 1u) ? n - 1u - u : u), 4u * ph + (block - tail), 0u, ph & 1u,
                        u == 0u, u != 0u, u == 0u && it != 0u, ph == 3u};
            }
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
