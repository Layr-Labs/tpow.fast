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

static_assert(TPOW_SIDE_TOPO == 2 && TPOW_STATIONARY_W && TPOW_BLOCK384);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
constexpr unsigned kMainBlocks = TPOW_SIDE_TOPO == 5 ? 128 : 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : (TPOW_SIDE_TOPO == 4 ? 16 : 0);
constexpr unsigned kSideBlocks = 132 - kMainBlocks - kMidBlocks;
constexpr unsigned kTilesPerBlock = 224;
// Per step the 132 blocks cover 132 * 192 rows across 16 output stripes.
// Eight steps make an integral number of 384-row strips, with even tail phases.
constexpr unsigned kStepRows = (kMainBlocks + kMidBlocks + kSideBlocks) * 192 / 16;
constexpr unsigned kQuantum = 8;
constexpr unsigned kQuantumUnits = kQuantum * kStepRows / 16;
constexpr unsigned kRows = kTilesPerBlock * kStepRows;
static_assert(kRows * 4096ull <= (1ull << 32), "panel offsets are unsigned 32-bit byte addresses");
static_assert(kStepRows == 1584 && kQuantumUnits == 792);

SCHED_HD constexpr unsigned steps_for(unsigned units) {
    return units >= kRows / 16 ? kTilesPerBlock : (units + kQuantumUnits - 1) / kQuantumUnits * kQuantum;
}
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kTilesPerBlock % kQuantum == 0 && kRows % kActRows == 0);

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

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps) {
    if constexpr (M == 2) {
        // The middle launch uses logical ranks 112..119. A portable
        // main launch has the same logical ranks as the 16-CTA main.
        unsigned band = block / 32;
        unsigned half = (block / 16) & 1;
        return {8 * it + 2 * band + block % 2, block / 2 % 16, band * 8, 0,
                it == 0, it != 0, false, half == 1};
    } else {
        static_assert(M == 1 && N == 2);
        constexpr unsigned tail = kSideBlocks - 4;
        if (block < tail) {
            return {8 * it + 6 + block / 4, 12 + block % 4, 24, 0,
                    it == 0, it != 0, false, (block % 4) >= 2};
        }
        // The last four CTAs traverse the remaining steps/4 tile rows
        // four times. Reverse at each turn so the input remains resident.
        const unsigned span = steps / 4;
        const unsigned ph = (it >= span) + (it >= 2 * span) + (it >= 3 * span);
        const unsigned u = it - ph * span;
        return {8 * steps + ((ph & 1) ? span - 1 - u : u), 4 * ph + block - tail, 0, ph & 1,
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
