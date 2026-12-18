#pragma once

#include "cluster/l2_schedule.cuh"

// 0: original 2x1 side (linear schedule); 1: ten 1x2 pairs;
// 2: one 2x4 mid cluster and six 1x2 pairs;
// 3: two 2x4 mid clusters (Band 3 cols 8..15) and two 1x2 tail pairs.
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
#ifndef TPOW_FAST_WARMUP
#define TPOW_FAST_WARMUP 1
#endif

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 3);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
static_assert(TPOW_TILES_PER_BLOCK == 128 || TPOW_TILES_PER_BLOCK == 256 || TPOW_TILES_PER_BLOCK == 512);
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 3 ? 16 : TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == kTilesPerBlock * 1584u && kRows % kActRows == 0 && kRows % 128 == 0);
static_assert(static_cast<unsigned long long>(kRows) * 4096ull < (1ull << 32));

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

// Fast division-free offset when row == tile_row * 192 (since 384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        return ((((tile_row >> 1) * 32 + panel) * 384) + ((tile_row & 1) * 192)) * 128;
    } else {
        return (panel * kRows + tile_row * 192) * 128;
    }
}

// Exact 1-step partial-grid sizing (96 units/step + 12 units per 4 steps).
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
static_assert(!trim_tail || (grid_steps(1) == 1 && grid_steps(396) == 4 && grid_steps(397) == 5));

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x;
    unsigned char x_evict_mode;     // 0: evict_normal, 1: evict_first on t>=8, 2: always evict_first
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        // Main assigns bands 0..2 and low half of 3; Mid (TOPO 2/3) assigns cols 8..11 / 8..15 of band 3.
        if constexpr (M == 2) {
            unsigned band = block / 32;
            unsigned half = (block / 16) & 1;
            const unsigned phase = tpow_cluster::main_phase<M, N>(band, half, block);
            const unsigned char evict_mode = tpow_cluster::main_evict_mode<M, N>(band, half, block);
            return {8 * it + 2 * band + block % 2, block / 2 % 16, phase, 0,
                    it == 0, it != 0, false, evict_mode};
        } else if constexpr (N == 8) {
            // Mid 1x8 is the second & final reader of band 3's even row.
            return {8 * it + 6, 8 + block, 24, 0, it == 0, it != 0, false, 2u};
        } else {
            // With no mid grid the first eight side CTAs take its even row.
            constexpr unsigned tail = kSideBlocks - 4;
            if constexpr (tail > 0) {
                if (block < tail) {
                    // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
                    if constexpr (TPOW_SIDE_TOPO == 2) {
                        if constexpr (TPOW_X_HINT_SYM) {
                            return {8 * it + 6 + block / 4, 12 + block % 4, 8u, 0,
                                    it == 0, it != 0, false, static_cast<unsigned char>((block % 4 >= 2) ? 1u : 0u)};
                        } else {
                            return {8 * it + 6 + block / 4, 12 + block % 4, 24u, 0,
                                    it == 0, it != 0, false, static_cast<unsigned char>((block % 4 >= 2) ? 2u : 0u)};
                        }
                    }
                    unsigned char evict_mode = ((block % 8) >= 6) ? 2u : 0u;
                    return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, 24u, 0,
                            it == 0, it != 0, false, evict_mode};
                }
            }
            // The same four column groups cover steps/4 supplemental
            // row tiles. Only complete 4-step groups run on these four CTAs.
            const unsigned n = steps / 4u;
            if (n == 0u) return {0u, 0u, 0u, 0u, false, false, false, 0u};
#if TPOW_TAIL_SUBBAND > 0
            const unsigned chunk = (n > unsigned(TPOW_TAIL_SUBBAND) && (n % unsigned(TPOW_TAIL_SUBBAND) == 0))
                                   ? unsigned(TPOW_TAIL_SUBBAND) : n;
            const unsigned sub = it / (4u * chunk);
            const unsigned rem = it % (4u * chunk);
            const unsigned ph_raw = rem / chunk;
            const unsigned u = rem % chunk;
            const unsigned ph = (sub & 1u) ? (3u - ph_raw) : ph_raw;
            const unsigned row_in_chunk = (ph_raw & 1u) ? (chunk - 1u - u) : u;
            const bool same_col_prev = (u != 0u) || (sub > 0u && ph_raw == 0u);
            const bool same_row_prev = (u == 0u) && (ph_raw != 0u);
            return {8u * steps + sub * chunk + row_in_chunk, 4u * ph + block - tail, 0u, ph & 1u,
                    !same_col_prev, same_col_prev, same_row_prev, static_cast<unsigned char>(ph_raw == 3u ? 2u : 0u)};
#else
            unsigned ph = it / n, u = it % n;
            return {8*steps + ((ph & 1) ? n-1-u : u), 4 * ph + block - tail, 0, ph & 1,
                    u == 0, u != 0, u == 0 && it != 0, static_cast<unsigned char>(ph == 3 ? 2u : 0u)};
#endif
        }
    } else {
        // Linear comparison schedule. Each grid owns a disjoint row range.
        // A 2x4 middle launch receives a block id displaced by kMainBlocks.
        const bool mid = (M == 2 && N == 4 && block >= kMainBlocks) || (M == 1 && N == 8);
        const bool main = M == 2 && N != 1 && !mid;
        const unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
        const unsigned first = main ? 0 : (kMainBlocks + (mid ? 0 : kMidBlocks)) * steps / 16;
        const unsigned local = mid && M == 2 ? block - kMainBlocks : block;
        unsigned tile = local + it * blocks, strip = tile / (16 * M), col = tile / M % 16;
        return {first + strip * M + tile % M, col, (strip * 8) & 31,
                main ? col / 8 : (N == 1 ? 0 : it & 1), !main || it < 2, false, false, 2u};
    }
}

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2 * kPanelBytes;
constexpr unsigned kBiasBytes = 256 * 4;
struct Transfer {
    unsigned panel, bytes;
    bool x, w, bias, x_evict_first;
};

template<bool Head>
SCHED_HD constexpr Transfer transfer(Tile tile, unsigned it, unsigned t) {
    // XOR preserves slot parity and swaps 14,15 with 0,1 at each turn.
    unsigned kt = TPOW_KREUSE && (it & 1) ? t ^ 14 : t;
    bool reuse = TPOW_KREUSE && t < 2;
    bool x = !(reuse && tile.reuse_x && (!Head || t == 0));
    bool w = !(reuse && tile.reuse_w);
    bool bias = t == 2 && tile.load_bias;
    bool evict_x = tpow_cluster::eval_x_evict(tile.x_evict_mode, t);
    return {(2 * kt + tile.phase) & 31,
            (x ? 2 * kXBytes : 0) + (w ? 2 * kWBytes : 0) + (bias ? kBiasBytes : 0),
            x, w, bias, evict_x};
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
