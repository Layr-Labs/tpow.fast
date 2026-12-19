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
constexpr unsigned kActRows = 192;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == 202752 && kRows % kActRows == 0);

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    return (tile_row * 32 + panel) * kActStride;
}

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
            // Band 0..2 half=1 is the final reader of its row pair; half=0 and band 3 keep X warm in L2.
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

// Native clusters use the same rank pattern on seven different sets of
// rows and columns. Each sender waits for all recipients in mask. Each
// recipient signals the transposed set of senders in back, including self.
static_assert(TPOW_SIDE_TOPO == 2 && TPOW_STATIONARY_W);
struct Owner {
    unsigned short mask, back;
    unsigned char count, x, half, pad;
    unsigned size;
};

#ifdef __CUDACC__
#define COVER_DATA __device__ __constant__
#define COVER_FN __device__ __forceinline__
#else
#define COVER_DATA inline constexpr
#define COVER_FN inline constexpr
#endif
COVER_DATA Owner roles[16] = {
    {0x1249, 0x0007, 5, 1, 0, 0, 49152},
    {0x0007, 0x0016, 3, 0, 0, 0, 32768},
    {0x0007, 0x0906, 3, 0, 1, 0, 32768},
    {0x0038, 0x0029, 3, 0, 0, 0, 32768},
    {0x4492, 0x0038, 5, 1, 0, 0, 49152},
    {0x0038, 0x0928, 3, 0, 1, 0, 32768},
    {0x01c0, 0x00c1, 3, 0, 0, 0, 32768},
    {0x01c0, 0x00d0, 3, 0, 1, 0, 32768},
    {0xa924, 0x09c0, 6, 1, 0, 0, 24576},
    {0x0e00, 0x0601, 3, 0, 0, 0, 32768},
    {0x0e00, 0x0610, 3, 0, 1, 0, 32768},
    {0xa924, 0x0f00, 6, 1, 1, 0, 24576},
    {0x3000, 0x3001, 2, 0, 0, 0, 32768},
    {0x3000, 0x3900, 2, 0, 1, 0, 32768},
    {0xc000, 0xc010, 2, 0, 0, 0, 32768},
    {0xc000, 0xc900, 2, 0, 1, 0, 32768},
};

// High nibble is row, low nibble is column.
COVER_DATA unsigned char coords[kMainBlocks] = {
    0x10, 0x20, 0x00, 0x18, 0x28, 0x08, 0x19, 0x29, 0x09, 0x1a, 0x2a, 0x0a, 0x11, 0x01, 0x2c, 0x0c,
    0x32, 0x42, 0x12, 0x3c, 0x4c, 0x1c, 0x3b, 0x4b, 0x1b, 0x3d, 0x4d, 0x1d, 0x35, 0x15, 0x4e, 0x1e,
    0x51, 0x61, 0x21, 0x52, 0x62, 0x22, 0x5e, 0x6e, 0x2e, 0x53, 0x63, 0x23, 0x5f, 0x2f, 0x67, 0x27,
    0x03, 0x13, 0x33, 0x04, 0x14, 0x34, 0x0f, 0x1f, 0x3f, 0x07, 0x17, 0x37, 0x0e, 0x3e, 0x16, 0x36,
    0x60, 0x50, 0x40, 0x64, 0x54, 0x44, 0x65, 0x55, 0x45, 0x66, 0x56, 0x46, 0x6f, 0x4f, 0x57, 0x47,
    0x0b, 0x2b, 0x7b, 0x0d, 0x2d, 0x7d, 0x05, 0x25, 0x75, 0x06, 0x26, 0x76, 0x02, 0x72, 0x24, 0x74,
    0x38, 0x48, 0x78, 0x39, 0x49, 0x79, 0x3a, 0x4a, 0x7a, 0x31, 0x41, 0x71, 0x30, 0x70, 0x43, 0x73,
};

template<int M, int N>
COVER_FN Tile cover_tile(unsigned bid, unsigned it, unsigned steps, bool use_cover) {
    if constexpr (M == 2 && N == 8) {
        const unsigned cell = coords[bid];
        return {it * 8 + (cell >> 4), cell & 15, (bid >> 5) * 8, 0, it == 0, it != 0, false, true};
    }
    auto tile = tile_at<M, N>(bid, it, steps);
    // The portable main grid retains the rectangular middle and side grids.
    if constexpr (M == 2 && N == 4) {
        if (use_cover && bid >= kMainBlocks) --tile.row;
    } else if constexpr (M == 1 && N == 2) {
        if (use_cover && bid < 8) {
            tile.row = it * 8 + (bid < 4 ? 5 + bid / 2 : 7);
            tile.col = bid < 4 ? 12 + bid % 2 : ((0xfec7u >> (4 * (bid - 4))) & 15);
        }
    }
    return tile;
}
#undef COVER_DATA
#undef COVER_FN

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
