#pragma once
#include <stddef.h>

// 0: original 2x1 side (linear schedule); 1: ten 1x2 pairs;
// 2: one 2x4 mid cluster and six 1x2 pairs.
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

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
#ifndef TPOW_TILES_PER_BLOCK
#define TPOW_TILES_PER_BLOCK 128
#endif
static_assert(TPOW_TILES_PER_BLOCK % 8 == 0 && TPOW_TILES_PER_BLOCK <= 256);
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == 202752 && kRows % kActRows == 0 && size_t(kRows) * 4096ull < (1ull << 32));

// Each 192-row transfer contains three complete 64-row groups. The
// active SW64 layout stays within a group, including on short grids.
// Widened to size_t (64-bit) so a single fused K=8 (6.1875 GiB) embed_panel_v4
// launch writes contiguously across S.act_pool[0..7] without 32-bit overflow.
SCHED_HD constexpr size_t act_offset(unsigned panel, unsigned row) {
    return ((size_t(row / kActRows) * 32ull + panel) * kActRows + (row % kActRows)) * 128ull;
}

// Fast division-free offset when row == tile_row * 192 (since 384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        return ((((tile_row >> 1) * 32 + panel) * 384) + ((tile_row & 1) * 192)) * 128;
    } else {
        return (panel * kRows + tile_row * 192) * 128;
    }
}

// The stationary part covers eight 192-row tiles (96 units) per
// iteration. Four more CTAs together finish one extra tile per four
// iterations. Their last incomplete group must not publish partial rows.
constexpr bool trim_tail = TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0;
SCHED_HD constexpr unsigned grid_units(unsigned steps) {
    return 96 * steps + 12 * (steps / 4);
}
SCHED_HD constexpr unsigned grid_steps(unsigned units) {
    if constexpr (!trim_tail) return 8 * ((units + 791) / 792);
    // 99 is an upper bound on average units/iteration. One more step
    // always covers the deficit (at most nine units).
    unsigned s = (units + 98) / 99;
    return s + (grid_units(s) < units);
}
static_assert(grid_units(kTilesPerBlock) == kRows / 16);
static_assert(!trim_tail || (grid_steps(1) == 1 && grid_steps(397) == 5));

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        // Main assigns both halves of bands 0..2 and the low half of 3.
        // Splitting an octet into two portable clusters changes no coordinates.
        if constexpr (M == 2) {
            unsigned band = block / 32;
            unsigned half = (block / 16) & 1;
            // Rotate by six K steps per band, preserving both stages at each
            // turn. Band three wraps from panel 36 to panel 4.
            // Band 0..2 half=1 is the final reader of its 384-row strip; half=0 and band 3 keep X warm in L2.
            bool evict_x = (band < 3 && half == 1);
            return {8 * it + 2 * band + block % 2, block / 2 % 16, (band * 12) & 31, 0,
                    it == 0, it != 0, false, evict_x};
        } else if constexpr (N == 8) {
            // Mid 1x8 is the second & final reader of band 3's even row.
            return {8 * it + 6, 8 + block, 4, 0, it == 0, it != 0, false, true};
        } else {
            // With no mid grid the first eight side CTAs take its even row.
            constexpr unsigned tail = kSideBlocks - 4;
            if (block < tail) {
                // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
                if constexpr (TPOW_SIDE_TOPO == 2)
                    return {8 * it + 6 + block / 4, 12 + block % 4, 4, 0,
                            it == 0, it != 0, false, block % 4 >= 2};
                bool evict_x = ((block % 8) >= 6);
                return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, 4, 0,
                        it == 0, it != 0, false, evict_x};
            }
            // The same four column groups cover steps/4 supplemental
            // row tiles. Only the complete groups run on these four CTAs.
            const unsigned n=steps/4;
            unsigned ph = it / n, u = it % n;
            return {8*steps + ((ph & 1) ? n-1-u : u), 4 * ph + block - tail, 0, ph & 1,
                    u == 0, u != 0, u == 0 && it != 0, ph == 3};
        }
    } else {
        // Linear comparison schedule. Each grid owns a disjoint row range.
        constexpr bool main = M == 2 && N != 1;
        constexpr bool mid = (M == 1 && N == 8);
        constexpr unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
        constexpr unsigned first = main ? 0 : (kMainBlocks + (mid ? 0 : kMidBlocks)) * kTilesPerBlock / 16;
        unsigned tile = block + it * blocks, strip = tile / (16 * M), col = tile / M % 16;
        return {first + strip * M + tile % M, col, (strip * 8) & 31,
                main ? col / 8 : (N == 1 ? 0 : it & 1), !main || it < 2, false, false, true};
    }
}


// Seven physical clusters, each holding sixteen local ranks.
// A layout packs one logical cluster in each consecutive three bits.
// The two optional fields above the order hold K increments in pairs
// of panels. Every allowed order covers the same hidden product.
SCHED_HD constexpr unsigned four_layout(unsigned order, unsigned increment = 8, unsigned skew = 0) {
    unsigned code = (increment << 21) | (skew << 25);
    for (unsigned j = 0; j < 7; ++j) code |= ((order >> (4*j)) & 7u) << (3*j);
    return code;
}

SCHED_HD constexpr unsigned four_tail_arg(unsigned order, unsigned steps) {
    unsigned code = (steps << 21);
    for (unsigned j = 0; j < 7; ++j) code |= ((order >> (4 * j)) & 7u) << (3 * j);
    return code;
}

// The four groups of the first strip each deliver four out of
// sixteen columns. Only three of the four groups in the next strip
// fit in the large launch. The last octet takes rows 4 and 5.
// Four pairs on the side take rows 6 and 7. A further two pairs
// retain the serpentine traversal of the extra rows from tile_at.
template<int M, int N>
SCHED_HD constexpr Tile four_tile(unsigned block, unsigned it, unsigned layout,
                                  unsigned steps = kTilesPerBlock) {
    if constexpr (M == 1) {
        static_assert(N == 2);
        Tile tile = tile_at<M, N>(block, it, steps);
        if (block < 8) tile.phase = 16u;
        return tile;
    } else {
        static_assert((M == 4 || M == 2) && N == 4);
        const unsigned increment = (layout >> 20) & 30u;
        const unsigned skew = (layout >> 24) & 30u;
        const unsigned group = M == 4 ? (layout >> (3 * (block / 16))) & 7u : block / 16;
        const unsigned row = M == 4 ? block % 4 : 2 * ((block / 8) % 2) + block % 2;
        const unsigned phase = (increment * (group / 4) + skew * (group % 4)) & 31u;
        return {8 * it + 4 * (group / 4) + row, 4 * (group % 4) + (block / M) % 4,
                phase, 0, it == 0, it != 0, false, group % 4 == 3};
    }
}

// Calibrated 2x8 cluster assignment using the same (4, 3) strip_order as first_product and middle_pair:
// groups 0..3 -> bands 0..1 (all 16 cols) on uGPU 0; groups 4..6 + mid (2x4) + side (1x2) -> bands 2..3 + supp on uGPU 1.
template<int M, int N>
SCHED_HD constexpr Tile mapped_tile(unsigned block, unsigned it, unsigned layout,
                                    unsigned steps = kTilesPerBlock) {
    if constexpr (M == 2 && N == 8) {
        const unsigned group = (layout >> (3u * (block >> 4))) & 7u; // 0..6
        const unsigned band = group >> 1;                            // 0..3
        const unsigned half = group & 1u;                            // 0 (cols 0..7) or 1 (cols 8..15)
        const bool evict_x = (band < 3u && half == 1u);
        return {8u * it + 2u * band + (block & 1u),
                8u * half + ((block >> 1) & 7u),
                (band * 12u) & 31u, 0u,
                it == 0u, it != 0u, false, evict_x};
    } else {
        return tile_at<M, N>(block, it, steps);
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
