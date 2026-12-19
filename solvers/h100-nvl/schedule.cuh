#pragma once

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

static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = 8;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = 128;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kGridUnits = kRows / 16;
constexpr unsigned kRowsPerStep = kRows / kTilesPerBlock;
constexpr unsigned kUnitsPerStep = kRowsPerStep / 16;
constexpr unsigned kStepGroup = 8;
static_assert(kGridUnits == kUnitsPerStep * kTilesPerBlock && kTilesPerBlock % kStepGroup == 0);
static_assert((kStepGroup * kRowsPerStep) % 128 == 0);

// The side pairs finish a strip every eight steps. Clear exactly the
// projection rows that can receive an additive reduction, including padding.
constexpr unsigned padded_units(unsigned valid) {
    constexpr unsigned quantum = kStepGroup * kUnitsPerStep;
    return (valid + quantum - 1) / quantum * quantum;
}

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
    static_assert((M == 2 && (N == 4 || N == 8)) || (M == 1 && N == 2));
    if constexpr (M == 2) {
        // Both main cluster sizes use the same coordinates. The middle
        // cluster continues the main grid at block 112 in the fourth band.
        unsigned band = block / 32;
        bool evict_x = band < 3 && (block / 16) % 2 == 1;
        return {8 * it + 2 * band + block % 2, block / 2 % 16, band * 8, 0,
                it == 0, it != 0, false, evict_x};
    } else {
        constexpr unsigned tail = kSideBlocks - 4;
        if (block < tail) {
            // Complete columns 12..15 of both rows in the fourth band.
            return {8 * it + 6 + block / 4, 12 + block % 4, 24, 0,
                    it == 0, it != 0, false, block % 4 >= 2};
        }
        // The last four CTAs traverse the remaining rows in alternating directions.
        const unsigned n = steps / 4;
        unsigned ph = it / n, u = it % n;
        return {8 * steps + ((ph & 1) ? n - 1 - u : u), 4 * ph + block - tail, 0, ph & 1,
                u == 0, u != 0, u == 0 && it != 0, ph == 3};
    }
}

// The producer stays one K256 stage ahead. Only stage zero crosses a
// tile boundary, including the first prefetch before the outer loop.
template<int M, int N>
SCHED_HD constexpr Tile issue_tile(const Tile& active, unsigned block, unsigned it,
                                   unsigned t, unsigned steps) {
    return t == 0 ? tile_at<M, N>(block, it, steps) : active;
}

// Four K32 products per commit. The projection always requires two groups.
constexpr int kRegularGroups = 2;
static_assert(kRegularGroups == 1 || kRegularGroups == 2);
template<bool Head>
constexpr int kGroupsPerStage = Head ? 2 : kRegularGroups;

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2 * kPanelBytes;
constexpr unsigned kBiasBytes = 256 * 4;

// Either all columns issue one X slice, or alternate the two halves
// of the sender set between the two independent pipeline slots.
template<int M, int N, int Senders = N>
struct Multicast {
    static_assert((Senders == N || 2 * Senders == N) && M*N <= 16);
    static_assert(Senders % 2 == 0 && (2*kXBytes) % Senders == 0);
    static constexpr unsigned bytes = 2*kXBytes / Senders;

    SCHED_HD static constexpr bool sends_x(unsigned rank, unsigned slot) {
        return Senders == N || rank / (M * Senders) == slot;
    }
    SCHED_HD static constexpr unsigned panel(unsigned rank) {
        return (rank / M % Senders) / (Senders / 2);
    }
    SCHED_HD static constexpr unsigned offset(unsigned rank) {
        return rank / M % (Senders / 2) * bytes;
    }
    SCHED_HD static constexpr unsigned x_mask(unsigned rank) {
        constexpr unsigned row = ((1u << (M * N)) - 1) / ((1u << M) - 1);
        return row << (rank % M);
    }
    SCHED_HD static constexpr bool release_to(unsigned reader, unsigned sender, unsigned slot) {
        return sender < M * N && (reader / M == sender / M ||
               (sends_x(sender, slot) && reader % M == sender % M));
    }
    SCHED_HD static constexpr unsigned readers(unsigned sender, unsigned slot) {
        return M + (sends_x(sender, slot) ? N - 1 : 0);
    }
};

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
                 "again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1, 10000000;\n"
#else
                 "again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1;\n"
#endif
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}
#endif

} // namespace tpow_schedule
#undef SCHED_HD
