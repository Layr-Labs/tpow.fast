#pragma once

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = 0;
constexpr unsigned kSideBlocks = 20;
constexpr unsigned kTilesPerBlock = 128;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = 384;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == 202752 && kRows % kActRows == 0);

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

// Fast division-free offset when row == tile_row * 192 (since 384 == 2 * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    return ((((tile_row >> 1) * 32 + panel) * 384) + ((tile_row & 1) * 192)) * 128;
}

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it) {
    // Main assigns both halves of bands 0..2 and the low half of 3.
    // Splitting an octet into two portable clusters changes no coordinates.
    if constexpr (M == 2) {
        unsigned band = block / 32;
        unsigned half = (block / 16) & 1;
        bool evict_x = (band < 3 && half == 1);
        return {8 * it + 2 * band + block % 2, block / 2 % 16, band * 8, 0,
                it == 0, it != 0, false, evict_x};
    } else if constexpr (N == 8) {
        return {8 * it + 6, 8 + block, 24, 0, it == 0, it != 0, false, true};
    } else {
        constexpr unsigned tail = kSideBlocks - 4;
        if (block < tail) {
            bool evict_x = ((block % 8) >= 6);
            return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, 24, 0,
                    it == 0, it != 0, false, evict_x};
        }
        unsigned ph = it / 32, u = it % 32;
        return {1024 + ((ph & 1) ? 31 - u : u), 4 * ph + block - tail, 0, ph & 1,
                u == 0, u != 0, u == 0 && it != 0, ph == 3};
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
    unsigned kt = (it & 1) ? t ^ 14 : t;
    bool reuse = t < 2;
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
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}
#endif

} // namespace tpow_schedule
#undef SCHED_HD
