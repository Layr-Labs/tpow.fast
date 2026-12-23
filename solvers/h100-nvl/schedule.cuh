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
#ifndef TPOW_BLOCK_TILES
#define TPOW_BLOCK_TILES 2  // 2: BLOCK384 (1,263.785 live Yukon PB @ 354.78 W); 4: BLOCK768 (+0.86 W Yukon EDP -> 1,262.912, reverted)
#endif
#ifndef TPOW_READY_SLEEP
#define TPOW_READY_SLEEP 1
#endif
#ifndef TPOW_STAGGER_T
#define TPOW_STAGGER_T 15
#endif
#ifndef TPOW_USE_SAT
#define TPOW_USE_SAT 0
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
#ifndef TPOW_LAYER_BATCH_K
#define TPOW_LAYER_BATCH_K 39
#endif
#ifndef TPOW_CONTIG_L13
#define TPOW_CONTIG_L13 0
#endif
#ifndef TPOW_FAST_WARMUP
#define TPOW_FAST_WARMUP 1
#endif
#ifndef TPOW_PHASE_0404
#define TPOW_PHASE_0404 0
#endif

#include <stddef.h>

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
static_assert(TPOW_TILES_PER_BLOCK == 128 || TPOW_TILES_PER_BLOCK == 256 || TPOW_TILES_PER_BLOCK == 512);
static_assert(1 <= TPOW_LAYER_BATCH_K && TPOW_LAYER_BATCH_K <= 112);
static_assert(0 <= TPOW_CONTIG_L13 && TPOW_CONTIG_L13 <= 1);
static_assert(TPOW_BLOCK384 == 1 || (TPOW_LAYER_BATCH_K == 1 && TPOW_CONTIG_L13 == 0));
static_assert(TPOW_BLOCK_TILES == 2 || TPOW_BLOCK_TILES == 4 || TPOW_BLOCK_TILES == 8);
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kLayerK = TPOW_LAYER_BATCH_K;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? (192u * TPOW_BLOCK_TILES) : kRows;
constexpr unsigned kActStride = kActRows * 128;
constexpr size_t kGridActBytes = size_t(kRows) * 4096ull;
static_assert(kRows == kTilesPerBlock * 1584u && kRows % kActRows == 0 && kRows % 128 == 0);
static_assert(static_cast<unsigned long long>(kRows) * 4096ull < (1ull << 32));
static_assert(size_t(kLayerK + 1u) * kGridActBytes <= 90ull * 1024ull * 1024ull * 1024ull);

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

// 64-bit byte offset for multi-grid contiguous BLOCK384 buffers (> 4 GiB when K * kRows * 4096 >= 2^32).
// Inner u32 index is in units of 128 B (max < 2^29 even at K=32, T=256), avoiding 64-bit div/mod.
SCHED_HD constexpr size_t act_offset_64(unsigned panel, unsigned row) {
    if constexpr (TPOW_BLOCK384) {
        return size_t(((row / kActRows) * 32u + panel) * kActRows + (row % kActRows)) * 128ull;
    } else {
        return (size_t(panel) * kRows + size_t(row)) * 128ull;
    }
}

// Fast division-free offset when row == tile_row * 192 (since kActRows == {2,4,8} * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        constexpr unsigned kShift = (TPOW_BLOCK_TILES == 8) ? 3u : ((TPOW_BLOCK_TILES == 4) ? 2u : 1u);
        constexpr unsigned kMask  = TPOW_BLOCK_TILES - 1u;
        return ((((tile_row >> kShift) * 32u + panel) * kActRows) + ((tile_row & kMask) * 192u)) * 128u;
    } else {
        return (panel * kRows + tile_row * 192) * 128;
    }
}

SCHED_HD constexpr size_t act_offset_tile_64(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        constexpr unsigned kShift = (TPOW_BLOCK_TILES == 8) ? 3u : ((TPOW_BLOCK_TILES == 4) ? 2u : 1u);
        constexpr unsigned kMask  = TPOW_BLOCK_TILES - 1u;
        return size_t((((tile_row >> kShift) * 32u + panel) * kActRows) + ((tile_row & kMask) * 192u)) * 128ull;
    } else {
        return (size_t(panel) * kRows + size_t(tile_row) * 192ull) * 128ull;
    }
}

template<bool Wide>
SCHED_HD constexpr auto act_offset_tile_sel(unsigned panel, unsigned tile_row) {
    if constexpr (Wide) {
        return act_offset_tile_64(panel, tile_row);
    } else {
        return act_offset_tile(panel, tile_row);
    }
}

// A four-word load covers two adjacent lanes of one output pair (53523dd4).
SCHED_HD constexpr unsigned head_pair_col(unsigned f) {
    return (f >> 5) * 8u + (f & 1u) * 4u;
}
SCHED_HD constexpr unsigned head_pair_word(unsigned f) {
    return ((f >> 1) & 15u) * 8u + head_pair_col(f) / 4u;
}

// The H4 visit starts from the high K bands on even visits and the low
// bands on odd visits. Their first 6 K256 reads retire the overlap.
#ifndef TPOW_Y3_OVERLAP
#define TPOW_Y3_OVERLAP 12u
#endif
constexpr unsigned kY3Overlap = TPOW_Y3_OVERLAP, kY3Prefix = TPOW_Y3_OVERLAP;
static_assert(kY3Overlap >= 2u && kY3Overlap <= 12u && (kY3Overlap & 1u) == 0u);
SCHED_HD constexpr unsigned y3_regular_base(unsigned row, unsigned visit) {
    static_assert(TPOW_BLOCK384 && TPOW_BLOCK_TILES == 2 && TPOW_KREUSE);
    constexpr unsigned pitch = 32u - 2u * kY3Overlap;
    return ((row >> 1u) * (32u + pitch) + (visit & 1u) * pitch) * kActStride;
}

// H2 starts at low K on even visits. Shift those pages forward so
// adjacent visits share only their first kY1Prefix reads.
constexpr unsigned kY1Prefix = 10u;
SCHED_HD constexpr unsigned y1_page(unsigned rq, unsigned visit) {
    static_assert(TPOW_KREUSE && TPOW_BLOCK384 && TPOW_BLOCK_TILES == 2);
    constexpr unsigned delta = 32u - 2u * kY1Prefix;
    return ((rq >> 1u) * (32u + delta) + ((visit & 1u) ^ 1u) * delta) * kActStride;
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

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2 * kPanelBytes;
constexpr unsigned kBiasBytes = 256 * 4;
// PR 1237 identified the benefit of conserving source bytes during PRMT.
// These site-specific masks also cover second-source aliasing and final
// destinations that overwrite a temporary. Bit positions follow store or
// RS operand order, not the order of the scheduled PRMT instructions.
struct ByteSelectors { unsigned left, right, merge; };
struct ByteMasks { unsigned left_b, left_out, right_b, right_out; };
template<int Layer>
SCHED_HD constexpr ByteSelectors pack_selectors(unsigned i) {
    static_assert(Layer >= 1 && Layer <= 4);
    constexpr ByteMasks m =
        Layer == 1 ? ByteMasks{0x00008800u, 0x00100242u, 0x40880040u, 0x00001001u} :
        Layer == 2 ? ByteMasks{0x00000840u, 0x0e000200u, 0x21800000u, 0x0001200cu} :
        Layer == 3 ? ByteMasks{0x80008800u, 0x60000200u, 0x200000c0u, 0x90001002u} :
                     ByteMasks{0x88000000u, 0x00000020u, 0x44000004u, 0x00000018u};
    unsigned bit = 1u << i; // exactly 32 packed words per lane
    unsigned left = (m.left_b & bit) ? 0x7653u : (m.left_out & bit) ? 0x3273u : 0x3270u;
    unsigned right = (m.right_b & bit) ? 0x7354u : (m.right_out & bit) ? 0x7310u : 0x3270u;
    unsigned lo = (m.left_b & bit) ? 0x30u : (m.left_out & bit) ? 0x10u : 0x13u;
    unsigned hi = ((m.right_b | m.right_out) & bit) ? 0x7600u : 0x5700u;
    return {left, right, hi | lo};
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
