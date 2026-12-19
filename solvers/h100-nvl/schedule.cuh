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

// Fast division-free 32-bit offset within a single 792 MiB activation page (384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        return ((((tile_row >> 1) * 32u + panel) * 384u) + ((tile_row & 1u) * 192u)) * 128u;
    } else {
        return (panel * kRows + tile_row * 192u) * 128u;
    }
}

// The stationary part covers eight 192-row tiles (96 units) per
// iteration. Four more CTAs together finish one extra tile per four
// iterations. Their last incomplete group must not publish partial rows.
constexpr bool trim_tail = TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0;
SCHED_HD constexpr unsigned grid_units(unsigned steps) {
    return 96u * steps + 12u * (steps / 4u);
}
SCHED_HD constexpr unsigned grid_steps(unsigned units) {
    if constexpr (!trim_tail) return 8u * ((units + 791u) / 792u);
    unsigned s = (units + 98u) / 99u;
    return s + (grid_units(s) < units);
}
static_assert(grid_units(kTilesPerBlock) == kRows / 16u);
static_assert(!trim_tail || (grid_steps(1) == 1 && grid_steps(397) == 5));

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x;
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        // Uniform quarter-phase K rotation: bands 0..3 -> panels {0, 8, 16, 24}, mid/side -> 24.
        if constexpr (M == 2) {
            const unsigned band = block >> 5;
            return {8u * it + 2u * band + (block & 1u), (block >> 1) & 15u, band * 8u, 0u,
                    it == 0u, it != 0u, false};
        } else if constexpr (N == 8) {
            return {8u * it + 6u, 8u + block, 24u, 0u, it == 0u, it != 0u, false};
        } else {
            constexpr unsigned tail = kSideBlocks - 4u;
            if (block < tail) {
                if constexpr (TPOW_SIDE_TOPO == 2) {
                    return {8u * it + 6u + (block >> 2), 12u + (block & 3u), 24u, 0u,
                            it == 0u, it != 0u, false};
                }
                return {8u * it + 6u + ((block + kMidBlocks) >> 3), 8u + (block & 7u), 24u, 0u,
                        it == 0u, it != 0u, false};
            }
            const unsigned n = steps / 4u;
            const unsigned ph = it / n, u = it % n;
            return {8u * steps + ((ph & 1u) ? n - 1u - u : u), 4u * ph + (block - tail), 0u, ph & 1u,
                    u == 0u, u != 0u, u == 0u && it != 0u};
        }
    } else {
        constexpr bool main = M == 2 && N != 1;
        constexpr bool mid = (M == 1 && N == 8);
        constexpr unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
        constexpr unsigned first = main ? 0u : (kMainBlocks + (mid ? 0u : kMidBlocks)) * kTilesPerBlock / 16u;
        const unsigned tile = block + it * blocks, strip = tile / (16u * M), col = tile / M % 16u;
        return {first + strip * M + tile % M, col, (strip * 8u) & 31u,
                main ? col / 8u : (N == 1 ? 0u : it & 1u), !main || it < 2u, false, false};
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
    unsigned kt = TPOW_KREUSE && (it & 1u) ? (t ^ 14u) : t;
    bool reuse = TPOW_KREUSE && t < 2u;
    bool x = !(reuse && tile.reuse_x && (!Head || t == 0u));
    bool w = !(reuse && tile.reuse_w);
    bool bias = (t == 2u) && tile.load_bias;
    return {(2u * kt + tile.phase) & 31u,
            (x ? 2u * kXBytes : 0u) + (w ? 2u * kWBytes : 0u) + (bias ? kBiasBytes : 0u),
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
