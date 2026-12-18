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

constexpr unsigned kMainBlocks = 112u;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8u : 0u;
constexpr unsigned kSideBlocks = 20u - kMidBlocks;

// Symmetric uTLB-safe persistent grid (T = 128, 528 strips, 202,752 rows, 12,672 units/grid):
// - 2 * S.act = 1,782 MiB (892 x 2 MiB pages) + 1x S.part (27.8 MiB) + W0..W4 (64.5 MiB)
//   = 1,874 MiB (~955 pages << 1,024-entry 2.0 GiB Hopper L2 uTLB reach!)
// - Exact Main/Mid/Side balance (T_main == T_mid == T_side == n_tiles)
// - Runtime n_tiles (multiple of 8, <= 144) runs 294 x T=144 + 1 x T=32 = 0.0031% pad (128 units)
//   and 10.9% fewer persistent grid drains than T=128 (331 -> 295 grids).
constexpr unsigned kTilesPerBlock = 128u;
constexpr unsigned kStrips = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 32u; // 528
constexpr unsigned kRows = kStrips * 384u;     // 202,752
constexpr unsigned kGridUnits = kRows / 16u;   // 12,672
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384u : kRows;
constexpr unsigned kActStride = kActRows * 128u;
static_assert(kTilesPerBlock % 8u == 0u);
static_assert(kRows == 202752u && kRows % kActRows == 0u);
static_assert(uint64_t(kRows) * 4096ull < (1ull << 31), "32-bit unsigned act_offset bound");

SCHED_HD constexpr unsigned rows_for_tiles(unsigned n_tiles) {
    return (132u * n_tiles / 16u) * 192u;
}
SCHED_HD constexpr unsigned units_for_tiles(unsigned n_tiles) {
    return rows_for_tiles(n_tiles) / 16u;
}

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32u + panel) * kActRows + row % kActRows) * 128u;
}

// Fast division-free 32-bit offset when row == tile_row * 192 (since 384 == 2 * 192).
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
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned n_tiles = kTilesPerBlock) {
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
        // Division-free serpentine tail across 4 even-length epochs (e0 = n_tiles / 4, even since n_tiles % 8 == 0).
        unsigned e0 = n_tiles >> 2;
        unsigned epoch = 0u, rem = it;
        if (rem >= 2u * e0) { epoch = 2u; rem -= 2u * e0; }
        if (rem >= e0)      { ++epoch;    rem -= e0; }
        unsigned rt = 8u * n_tiles + ((epoch & 1u) ? (e0 - 1u - rem) : rem);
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

// SW64 activation + SW32 weight wire layouts (adapted from 4d8ce0ac, 0 non-base TPOW_* macros):
// - SW64 X packs each 64x128 WG output into two contiguous 64x64 (4 KiB) planes so warp st.global.cs.v4
//   writes 4 contiguous 128 B cache lines (512 B, -50% global write cache-line transactions on L0..L3).
// - SW32 W packs each 256x32 (8 KiB) k=32 WGMMA slice contiguously inside each 32 KiB linear multicast tile.
namespace tpow_wire {
#ifdef __CUDACC__
#define WIRE_HD __host__ __device__ __forceinline__
#else
#define WIRE_HD inline
#endif
template<unsigned W>
WIRE_HD constexpr unsigned panel_byte(unsigned r, unsigned k) {
    const unsigned x = (k / W) * 256u * W + r * W + (k % W);
    return x ^ ((x >> 3) & (W - 16u));
}
template<unsigned W>
WIRE_HD constexpr unsigned w_address(unsigned row, unsigned packed_k) {
    return (packed_k / 128u * 4096u + row / 256u * 256u) * 128u + panel_byte<W>(row % 256u, packed_k % 128u);
}
template<unsigned W>
WIRE_HD constexpr uint64_t descriptor_high() {
    return ((W == 128u ? 1ull : W == 64u ? 2ull : 3ull) << 62) | (uint64_t(W / 2u) << 32);
}
template<unsigned W, unsigned Rows = 256u>
WIRE_HD constexpr unsigned mma_step(unsigned j) {
    return (j * 32u / W) * Rows * (W / 16u) + (j * 32u % W) / 16u;
}
template<unsigned X>
WIRE_HD constexpr unsigned xvec(unsigned r, unsigned v) {
    const unsigned x = (r / 64u) * 8192u + (v * 16u / X) * 64u * X + (r % 64u) * X + (v * 16u % X);
    return x ^ ((x >> 3) & (X - 16u));
}
#undef WIRE_HD
} // namespace tpow_wire
