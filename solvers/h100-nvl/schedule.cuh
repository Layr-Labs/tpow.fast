#pragma once

// 2: one mobile 2x4 mid cluster and six vertical 2x1 pairs.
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

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    static_assert(M == 2 && (N == 8 || N == 4 || N == 1));
    // Cantilever. A page has steps regular row octets and steps/8
    // supplemental row pairs. All W packets now have two consumers.
    // Main and mid use absolute block numbers, pairs use side-local ids.
    const unsigned r = block & 1u;
    const unsigned half = steps / 2;
    if constexpr (N == 1) {
        // Four vertical pairs cover the entire right edge. The two
        // inner pairs cover its extension twice, pivoting only once.
        const unsigned pair = block / 2;
        if (pair < 4)
            return {8*it + 6 + r, 12 + pair, 24, 0, !it, !!it, false, true};
        const bool pivot = it >= half;
        const unsigned visit = pivot ? steps - 1 - it : it;
        return {8*visit + 6 + r, 8 + 2*unsigned(pivot) + pair - 4, 24,
                unsigned(pivot), !it || it == half, it && it != half,
                it == half, true};
    }
    if constexpr (N == 4) {
        if (block >= kMainBlocks) {
            // Spend half the octet on four reflected full-panel passes.
            // Exit with the same W and bias needed for the regular shelf.
            const unsigned c = (block - kMainBlocks) >> 1;
            if (it >= half)
                return {8*it + 6 + r, 8 + c, 24, 1, false, true, false, true};
            const unsigned span = steps / 8;
            const unsigned pass = it / span, u = it % span;
            const unsigned k = (pass & 1) ? span - 1 - u : u;
            const unsigned group = pass ^ (pass >> 1); // 0,1,3,2
            return {8*steps + 2*k + r, 4*group + c, 24, pass & 1,
                    !u, !!u, !u && it, pass == 3};
        }
    }
    const unsigned band = block / 32;
    return {8*it + 2*band + r, block/2 % 16, band*8, 0, !it, !!it,
            false, band < 3 && (block & 16)};
}

// All 128 mobile commands fit beside the two bias banks. Lane i
// constructs turn i exactly once, before the DMA loop starts.
SCHED_HD constexpr unsigned command(Tile a) {
    return a.row | (a.col << 11) | (a.bank << 15) | (a.phase << 16) |
           (a.load_bias << 21) | (a.reuse_w << 22) | (a.reuse_x << 23) |
           (a.x_evict_first << 24);
}
SCHED_HD constexpr Tile decode(unsigned a) {
    return {a & 2047u, (a >> 11) & 15u, (a >> 16) & 31u, (a >> 15) & 1u,
            bool(a & (1u<<21)), bool(a & (1u<<22)), bool(a & (1u<<23)),
            bool(a & (1u<<24))};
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
