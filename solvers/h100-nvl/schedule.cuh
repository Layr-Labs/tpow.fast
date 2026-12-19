#pragma once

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
constexpr unsigned kTilesPerBlock = 128;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == 202752 && kRows % kActRows == 0);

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

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2 * kPanelBytes;
constexpr unsigned kBiasBytes = 256 * 4;

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

// The first six clusters fill six complete rows. Each cluster covers
// 3 x 4 tiles plus a 2 x 2 extension. Ranks 12..15 own the short row.
constexpr unsigned kThreeRowBlocks = 6 * 16;
struct Slice {
    unsigned mask, half, offset, bytes;
};
struct MainRoute {
    Slice x, w;
    SCHED_HD constexpr unsigned peers() const { return x.mask | w.mask; }
};

SCHED_HD constexpr MainRoute main_route(unsigned block) {
    const unsigned rank = block % 16, r = rank % 2, c = rank / 2;
    constexpr unsigned kib = 1024;
    if (block >= kThreeRowBlocks)
        return {{0x5555u << r, c / 4, c % 4 * (kXBytes / 4), kXBytes / 4},
                {3u << (2 * c), r, 0, kWBytes}};

    // Each long X row sends 1 + 22 + 1 KiB per panel. The paired
    // columns each send a full W panel. The other four columns split
    // the second W panel 11 + 21 KiB, balancing every sender at 33 KiB.
    const bool short_row = rank >= 12;
    const unsigned col = short_row ? rank - 12 : c;
    const unsigned wmask = (3u << (2 * col)) | (col < 4 ? 1u << (12 + col) : 0u);
    if (short_row)
        return {{0xf000, col / 2, r * (kXBytes / 2), kXBytes / 2},
                {wmask, 1, 11 * kib, 21 * kib}};
    const unsigned xmask = 0x555u << r;
    if (c >= 4)
        return {{xmask, c - 4, 23 * kib, kib}, {wmask, r, 0, kWBytes}};
    const unsigned split = (c & 1) ^ r;
    return {{xmask, c / 2, split * kib, (split ? 22u : 1u) * kib},
            {wmask, split, 0, split ? 11 * kib : kWBytes}};
}

SCHED_HD constexpr Tile main_tile(unsigned block, unsigned it) {
    const unsigned group = block / 16, rank = block % 16;
    const unsigned pair = group / 2, side = group & 1;
    // In a quartet the two complementary triples cover all six rows.
    // The extensions at columns 12..13 and 14..15 each cover three
    // disjoint row pairs. Cluster 6 remains a rectangular 2 x 8.
    const unsigned band = (pair + side) % 3;
    const unsigned row = rank >= 12 ? 2 * ((pair + 2) % 3) + side : 2 * band + rank % 2;
    const unsigned col = rank >= 8 && rank < 12 ? 12 + 2 * side + (rank / 2 - 4)
                                                 : 4 * pair + (rank / 2 < 4 ? rank / 2 : rank - 12);
    const bool last = block >= kThreeRowBlocks;
    return {8 * it + (last ? 6 + rank % 2 : row), last ? rank / 2 : col,
            8 * (last ? 3 : band), 0, it == 0, it != 0, false, !last && side != 0};
}

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        if constexpr (M == 2 && N == 8) return main_tile(block, it);
        // Rectangular layout for the portable and mid clusters.
        if constexpr (M == 2) {
            unsigned band = block / 32;
            unsigned half = (block / 16) & 1;
            // Band 0..2 half=1 is the final reader of its 384-row strip; half=0 and band 3 keep X warm in L2.
            bool evict_x = (band < 3 && half == 1);
            return {8 * it + 2 * band + block % 2, block / 2 % 16, band * 8, 0,
                    it == 0, it != 0, false, evict_x};
        } else if constexpr (N == 8) {
            // Mid 1x8 is the second & final reader of band 3's even row.
            return {8 * it + 6, 8 + block, 24, 0, it == 0, it != 0, false, true};
        } else {
            // With no mid grid the first eight side CTAs take its even row.
            constexpr unsigned tail = kSideBlocks - 4;
            if (block < tail) {
                // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
                if constexpr (TPOW_SIDE_TOPO == 2)
                    return {8 * it + 6 + block / 4, 12 + block % 4, 24, 0,
                            it == 0, it != 0, false, block % 4 >= 2};
                bool evict_x = ((block % 8) >= 6);
                return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, 24, 0,
                        it == 0, it != 0, false, evict_x};
            }
            // The same four column groups cover steps/4 supplemental
            // row tiles for any positive multiple of eight steps.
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
