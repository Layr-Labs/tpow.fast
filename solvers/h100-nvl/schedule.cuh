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

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
constexpr unsigned kMainBlocks = 112u;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8u : 0u;
constexpr unsigned kSideBlocks = 20u - kMidBlocks;

// 4x Asymmetric zero-padding mega-grid (G=83 for 2^22 units, 0.020% pad):
// - 112 Main CTAs x 511 tiles + 20 Mid/Side CTAs x 508 tiles = 67,392 tiles = 2,106 strips
// - 808,704 rows = 50,544 units/grid (kBundle = 1), 3.312 GB/act (< UINT32_MAX)
// - Asymmetric ratio 511/508 = 1.0059 eliminates ~110 us/layer <1,2> side lag
// - Tail epochs 124 / 124 / 130 / 130 are ALL even for clean t^14 K-panel reuse
constexpr unsigned kMainTiles = 511u;
constexpr unsigned kSideTiles = 508u;
constexpr unsigned kStrips    = 2106u;
constexpr unsigned kTileRows  = kStrips * 2u;   // 4212
constexpr unsigned kRows      = kStrips * 384u; // 808704
constexpr unsigned kGridUnits = kRows / 16u;    // 50544
constexpr unsigned kMainRows  = 8u * kMainTiles;                  // 4088
constexpr unsigned kExtraRows = kTileRows - kMainRows;            // 124 (even)
constexpr unsigned kBand3Drop = 2u * (kMainTiles - kSideTiles);   // 6   (even)
constexpr unsigned kActRows   = TPOW_BLOCK384 ? 384u : kRows;
constexpr unsigned kActStride = kActRows * 128u;
static_assert(kMainBlocks * kMainTiles + (kMidBlocks + kSideBlocks) * kSideTiles == kStrips * 32u);
static_assert(kRows == 808704u && kRows % kActRows == 0u);
static_assert(uint64_t(kRows) * 4096ull < (1ull << 32), "32-bit unsigned act_offset bound");

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32u + panel) * kActRows + row % kActRows) * 128u;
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

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it) {
    if constexpr (M == 2) {
        // Main (block 0..111) and Mid 2x4 (bid 112..119, band=3 cols 8..11).
        unsigned band = block >> 5;
        unsigned half = (block >> 4) & 1u;
        bool evict_x = (band < 3u && half == 1u);
        return {8u * it + 2u * band + (block & 1u), (block >> 1) & 15u, band * 8u, 0u,
                it == 0u, it != 0u, false, evict_x};
    } else {
        // Side 1x2 pairs: first 8 CTAs cover band 3 cols 12..15; last 4 CTAs cover serpentine tail.
        constexpr unsigned tail = kSideBlocks - 4u;
        if (block < tail) {
            if constexpr (TPOW_SIDE_TOPO == 2)
                return {8u * it + 6u + (block >> 2), 12u + (block & 3u), 24u, 0u,
                        it == 0u, it != 0u, false, (block & 3u) >= 2u};
            bool evict_x = ((block & 7u) >= 6u);
            return {8u * it + 6u + (block + kMidBlocks) / 8u, 8u + (block & 7u), 24u, 0u,
                    it == 0u, it != 0u, false, evict_x};
        }
        // Tail epochs (all even lengths):
        //   epoch 0 (124): cols 0..3,  rows 4088..4211 (UP)
        //   epoch 1 (124): cols 4..7,  rows 4211..4088 (DOWN, reuse_x at it=124)
        //   epoch 2 (130): cols 8..11, rows 4088..4211 (UP, reuse_x at it=248) + 6 leftover band-3 rows
        //   epoch 3 (130): cols 12..15, 6 leftover band-3 rows (reverse, reuse_x at it=378) + rows 4211..4088 (DOWN)
        constexpr unsigned e0 = kExtraRows;              // 124
        constexpr unsigned e2 = kExtraRows + kBand3Drop; // 130
        unsigned epoch, rem, rt;
        if (it < 2u * e0) {
            epoch = (it >= e0) ? 1u : 0u;
            rem = epoch ? (it - e0) : it;
            rt = kMainRows + (epoch ? (e0 - 1u - rem) : rem);
        } else if (it < 2u * e0 + e2) {
            epoch = 2u;
            rem = it - 2u * e0;
            if (rem < e0) {
                rt = kMainRows + rem;
            } else {
                unsigned d = rem - e0; // 0..5 -> band-3 steps 508, 509, 510 (rows 6,7)
                unsigned step_off = kSideTiles + (d >> 1);
                rt = 8u * step_off + 6u + (d & 1u);
            }
        } else {
            epoch = 3u;
            rem = it - (2u * e0 + e2);
            if (rem < kBand3Drop) {
                unsigned d = (kBand3Drop - 1u) - rem; // 5..0 (exact reverse of epoch 2 end!)
                unsigned step_off = kSideTiles + (d >> 1);
                rt = 8u * step_off + 6u + (d & 1u);
            } else {
                rt = kMainRows + (e0 - 1u - (rem - kBand3Drop));
            }
        }
        return {rt, 4u * epoch + (block - tail), 0u, epoch & 1u,
                rem == 0u, rem != 0u, rem == 0u && it != 0u, epoch == 3u};
    }
}

constexpr unsigned kXBytes = 192u * 128u;
constexpr unsigned kWBytes = 256u * 128u;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2u * kPanelBytes;
constexpr unsigned kBiasBytes = 256u * 4u;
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
    bool bias = t == 2u && tile.load_bias;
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
