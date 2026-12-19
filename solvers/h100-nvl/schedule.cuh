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
#ifndef TPOW_TILES_PER_BLOCK
#define TPOW_TILES_PER_BLOCK 128
#endif
#ifndef TPOW_FAST_WARMUP
#define TPOW_FAST_WARMUP 1
#endif
#ifndef TPOW_PHASE_0404
#define TPOW_PHASE_0404 0
#endif
#ifndef TPOW_DIOPHANTINE
#define TPOW_DIOPHANTINE 0
#endif

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
constexpr bool kUseDioph = (TPOW_DIOPHANTINE != 0) && (TPOW_STATIONARY_W != 0) && (TPOW_SIDE_TOPO == 2);
static_assert(kUseDioph || TPOW_TILES_PER_BLOCK == 128 || TPOW_TILES_PER_BLOCK == 256 || TPOW_TILES_PER_BLOCK == 512);
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kMainSteps = kUseDioph ? 139u : unsigned(TPOW_TILES_PER_BLOCK);
constexpr unsigned kMidDelta  = kUseDioph ? 1u : 0u;
constexpr unsigned kSideDelta = kUseDioph ? 3u : 0u;
constexpr unsigned kSuppRows  = kUseDioph ? 32u : (kMainSteps / 4u);
constexpr unsigned kMidSteps  = kMainSteps - kMidDelta;
constexpr unsigned kSideSteps = kMainSteps - kSideDelta;
static_assert(!kUseDioph || (4u * kSuppRows + 2u * kMidDelta + 3u * kSideDelta == kMainSteps && (kSuppRows % 2u) == 0u));
constexpr unsigned kTilesPerBlock = kMainSteps;
constexpr unsigned kRowTiles = kUseDioph ? (8u * kMainSteps + kSuppRows)
                                         : ((kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16u);
constexpr unsigned kRows = kRowTiles * 192u;
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert((kUseDioph || kRows == kTilesPerBlock * 1584u) && kRows % kActRows == 0 && kRows % 128 == 0);
static_assert(static_cast<unsigned long long>(kRows) * 4096ull < (1ull << 32));

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

// 64-bit byte offset for fused multi-grid contiguous BLOCK384 buffers (> 4 GiB across K grids).
SCHED_HD constexpr size_t act_offset_64(unsigned panel, unsigned row) {
    if constexpr (TPOW_BLOCK384) {
        return size_t(((row / 384u) * 32u + panel) * 384u + (row % 384u)) * 128ull;
    } else {
        return ((size_t(row / kRows) * 32ull + panel) * kRows + (row % kRows)) * 128ull;
    }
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
    if (kUseDioph && steps == kTilesPerBlock) return kRows / 16u;
    return 96u * steps + 12u * (steps / 4u);
}
SCHED_HD constexpr unsigned grid_steps(unsigned units) {
    if (units >= kRows / 16u) return kTilesPerBlock;
    if constexpr (!trim_tail) {
        unsigned s = 8u * ((units + 791u) / 792u);
        return s < kTilesPerBlock ? s : kTilesPerBlock;
    }
    unsigned s = (units + 98u) / 99u;
    s += (96u * s + 12u * (s / 4u) < units);
    return s < kTilesPerBlock ? s : kTilesPerBlock;
}
static_assert(grid_units(kTilesPerBlock) == kRows / 16);
static_assert(!trim_tail || (grid_steps(1) == 1 && grid_steps(397) == 5));

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<int M, int N, bool Full = true>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        // Main assigns both halves of bands 0..2 and the low half of 3.
        // Splitting an octet into two portable clusters changes no coordinates.
        if constexpr (M == 2) {
            unsigned band = block / 32;
            unsigned half = (block / 16) & 1;
            // Band 0..2 half=1 is the final reader of its 384-row strip; half=0 and band 3 keep X warm in L2.
            bool evict_x = (band < 3 && half == 1);
            unsigned ph = TPOW_PHASE_0404 ? ((band & 1u) * 4u) : (band * 8u);
            return {8 * it + 2 * band + block % 2, block / 2 % 16, ph, 0,
                    it == 0, it != 0, false, evict_x};
        } else if constexpr (N == 8) {
            // Mid 1x8 is the second & final reader of band 3's even row.
            return {8 * it + 6, 8 + block, TPOW_PHASE_0404 ? 4u : 24u, 0, it == 0, it != 0, false, true};
        } else {
            // With no mid grid the first eight side CTAs take its even row.
            constexpr unsigned tail = kSideBlocks - 4;
            if (block < tail) {
                // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
                if constexpr (TPOW_SIDE_TOPO == 2)
                    return {8 * it + 6 + block / 4, 12 + block % 4, TPOW_PHASE_0404 ? 4u : 24u, 0,
                            it == 0, it != 0, false, block % 4 >= 2};
                bool evict_x = ((block % 8) >= 6);
                return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, TPOW_PHASE_0404 ? 4u : 24u, 0,
                        it == 0, it != 0, false, evict_x};
            }
            // The same four column groups cover supplemental rows (plus band-3 shortfall in Diophantine mode).
            if (Full && kUseDioph && steps == kTilesPerBlock) {
                constexpr unsigned c1 = kSuppRows;
                constexpr unsigned c2 = 2u * kSuppRows;
                constexpr unsigned c3 = 3u * kSuppRows + 2u * kMidDelta;
                unsigned ph, u, row;
                if (it < c1) {
                    ph = 0u; u = it;
                    row = 8u * kMainSteps + u;
                } else if (it < c2) {
                    ph = 1u; u = it - c1;
                    row = 8u * kMainSteps + (kSuppRows - 1u - u);
                } else if (it < c3) {
                    ph = 2u; u = it - c2;
                    if (u < kSuppRows) {
                        row = 8u * kMainSteps + u;
                    } else {
                        unsigned g = u - kSuppRows;
                        row = 8u * (kMidSteps + (g >> 1)) + 6u + (g & 1u);
                    }
                } else {
                    ph = 3u; u = it - c3;
                    if (u < 2u * kSideDelta) {
                        unsigned g = (2u * kSideDelta - 1u) - u;
                        row = 8u * (kSideSteps + (g >> 1)) + 6u + (g & 1u);
                    } else {
                        row = 8u * kMainSteps + (kSuppRows - 1u - (u - 2u * kSideDelta));
                    }
                }
                return {row, 4u * ph + (block - tail), 0u, ph & 1u,
                        u == 0u, u != 0u, u == 0u && it != 0u, ph == 3u};
            }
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
