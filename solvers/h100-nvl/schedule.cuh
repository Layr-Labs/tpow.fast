#pragma once
#include <cstddef>

// Four rows share a fixed-column weight block.
// Main: seven 4x4 clusters, or fourteen 4x2 clusters.
// Mid: one 4x2 cluster immediately after the seven groups.
//    Side:  12 CTAs in 6 x Cluster<1,2,1> (4 strip pairs + 2 4-phase serpentine tail pairs)
#ifndef TPOW_SIDE_TOPO
#define TPOW_SIDE_TOPO 2
#endif
#ifndef TPOW_STATIONARY_W
#define TPOW_STATIONARY_W 1
#endif
#ifndef TPOW_KREUSE
#define TPOW_KREUSE 1
#endif
#ifndef TPOW_BANDED_X
#define TPOW_BANDED_X 1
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

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
static_assert(TPOW_TILES_PER_BLOCK >= 64 && (TPOW_TILES_PER_BLOCK % 64) == 0);

constexpr int kMainM = 4;
constexpr int kMainN = 4;
constexpr int kMidM = 4;
constexpr int kMidN = 2;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;

constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks  = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kStrip = 4u;
constexpr unsigned kActRows = TPOW_BANDED_X ? kStrip * 192u : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kRows == (132u * kTilesPerBlock / 16u * 192u) && kRows % kActRows == 0 && kRows % 128 == 0 && kRows % 16 == 0);

// SW64/SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
// Returns size_t so multi-page embed spans (up to 8 * 202,752 rows = 6.64 GiB) never overflow 32 bits.
SCHED_HD constexpr size_t act_offset(unsigned panel, unsigned row) {
    return ((size_t(row / kActRows) * 32ull + size_t(panel)) * size_t(kActRows) + size_t(row % kActRows)) * 128ull;
}

// Fast division-free offset when row == tile_row * 192 in the banded format.
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BANDED_X) {
        return (((tile_row / kStrip) * 32u + panel) * kActRows + (tile_row % kStrip) * 192u) * 128u;
    } else {
        return (panel * kRows + tile_row * 192u) * 128u;
    }
}

// A step produces eight complete rows of tiles. The last two
// pairs of blocks complete one additional row per four steps.
constexpr bool kFineLast = TPOW_SIDE_TOPO == 2 && TPOW_STATIONARY_W;
SCHED_HD constexpr unsigned units_for_steps(unsigned steps) {
    return 96u * steps + 12u * (steps / 4u);
}
SCHED_HD constexpr unsigned steps_for_units(unsigned units) {
    if constexpr (!kFineLast) return 8u * ((units + 791u) / 792u);
    const unsigned groups = units / 396u;
    const unsigned extra = (units % 396u + 95u) / 96u;
    return 4u * groups + (extra > 4u ? 4u : extra);
}
template<int M, int N>
SCHED_HD constexpr unsigned block_steps(unsigned bid, unsigned steps) {
    if constexpr (kFineLast && M == 1 && N == 2) {
        if (bid >= kSideBlocks - 4u) return steps & ~3u;
    }
    return steps;
}
SCHED_HD constexpr unsigned embed_rows_for(unsigned steps) {
    return (units_for_steps(steps) * 16u + 127u) & ~127u;
}
static_assert(units_for_steps(kTilesPerBlock) == kRows / 16u);

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

// For the complete 128-visit grid the first eight blocks
// keep columns 14 and 15. The last four sweep the 32 extra
// rows in the same direction for each group of columns.
SCHED_HD constexpr Tile side_tile(unsigned block, unsigned it) {
    constexpr unsigned tail = kSideBlocks - 4u;
    constexpr unsigned run = kTilesPerBlock / 4u;
    const unsigned visit = it & (run - 1u);
    const unsigned group = it / run;
    const bool strip = block < tail;
    const unsigned row = strip ? 8u * it + 4u + (block >> 1u) :
        8u * kTilesPerBlock + visit;
    const unsigned col = strip ? 14u + (block & 1u) : 4u * group + (block - tail);
    const unsigned bank = strip ? 0u : (group & 1u);
    const bool new_column = strip ? it == 0u : visit == 0u;
    return {row, col, 0u, bank, new_column, !new_column, false, true};
}

template<bool Full, int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        if constexpr (M == 4) {
            const unsigned band = block >> 6;
            return {8u * it + 4u * band + (block & 3u), (block >> 2) & 15u,
                    0u, 0u, it == 0u, it != 0u, false, (block >> 4) == 3u};
        } else {
            static_assert(M == 1 && N == 2);
            if constexpr (Full && kStrip == 4u && kTilesPerBlock == 128u && kSideBlocks == 12u)
                return side_tile(block, it);
            constexpr unsigned tail = kSideBlocks - 4u;
            if (block < tail)
                return {8u * it + 4u + (block >> 1), 14u + (block & 1u), 0u, 0u,
                        it == 0u, it != 0u, false, true};
            const unsigned s = Full ? kTilesPerBlock : steps;
            const unsigned n = s / 4u;
            const unsigned ph = it / n, u = it % n;
            return {8u * s + ((ph & 1u) ? n - 1u - u : u), 4u * ph + (block - tail), 0u, ph & 1u,
                    u == 0u, u != 0u, u == 0u && it != 0u, ph == 3u};
        }
    } else {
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
// Side pairs copy both W halves at once. The leading 24 KiB
// and trailing 8 KiB are still available after X retires.
constexpr unsigned kXStep = kXBytes + 2u * kWBytes;
constexpr unsigned kWStep = kWBytes;
static_assert(kXStep + kXBytes == kStageBytes);
constexpr unsigned kBiasBytes = 256 * 4;
struct Transfer {
    unsigned panel, bytes;
    bool x, w, bias;
};

template<bool Head>
SCHED_HD constexpr Transfer transfer(Tile tile, unsigned it, unsigned t) {
    unsigned kt = TPOW_KREUSE && (it & 1) ? t ^ 14 : t;
    bool reuse = TPOW_KREUSE && t < 2;
    bool x = !(reuse && tile.reuse_x && (!Head || t == 0));
    bool w = !(reuse && tile.reuse_w);
    bool bias = t == 2 && tile.load_bias;
    return {(2 * kt + tile.phase) & 31,
            (x ? 2 * kXBytes : 0) + (w ? 2 * kWBytes : 0) + (bias ? kBiasBytes : 0),
            x, w, bias};
}

// Main and middle clusters keep their column and bias for the
// whole grid. Count requests, including the first one, from zero.
struct Request {
    unsigned x, w, bytes;
    bool weights;
};
SCHED_HD constexpr Request linear_request(unsigned block, unsigned g) {
    constexpr unsigned pitch = kActStride;
    (void)block;
    // Every other tile starts with the preceding tile's last
    // pair of stages. All 16 stages remain a permutation.
    const unsigned rot = -((g >> 4) & 1u) & 14u;
    const unsigned panel = ((g ^ rot) * 2u) & 31u;
    // The first tile needs both weight slots initialized. After
    // that, they are retained for the first two requests per tile.
    const bool copy = g < 2u || (g & 15u) >= 2u;
    return {(((g >> 4) * (256u / kStrip) + panel) * pitch),
            panel * (4096u * 128u),
            kXBytes * 2u + (copy ? kWBytes * 2u : 0u) + (g == 0 ? kBiasBytes : 0u),
            copy};
}

// Assign one pair of ranks to each of two slots in a column.
// Both pairs send X every time. The active pair sends W unless
// retained from the preceding tile. Every rank also acknowledges
// its mate so the next slot orders releases during retention.
SCHED_HD constexpr unsigned sender_slot(unsigned rank) {
    return ((rank >> 1u) & 1u);
}
SCHED_HD constexpr unsigned sender_half(unsigned rank) {
    return (rank & 1u);
}
SCHED_HD constexpr unsigned credit_count(unsigned rank, unsigned slot) {
    return sender_slot(rank) == slot ? 6u : 4u;
}
SCHED_HD constexpr bool credit_edge(unsigned rank, unsigned peer, unsigned slot) {
    const unsigned diff = peer ^ rank;
    const bool paired = sender_slot(peer) == sender_slot(rank);
    return peer != rank && ((diff & 3u) == 0u ||
                            (diff < 4u && (sender_slot(peer) == slot || paired)));
}

// Only whole clusters are reassigned. The innermost rank
// remains the physical rank for address mapping and multicast.
SCHED_HD constexpr unsigned main_row_id(unsigned b, unsigned order) {
    return (((order >> (3u * (b >> 4))) & 7u) << 4) | (b & 15u);
}
constexpr unsigned kDefaultOrder = 0xf5888u;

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
