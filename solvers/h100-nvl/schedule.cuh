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
#ifndef TPOW_RING4
#define TPOW_RING4 1
#endif
#ifndef TPOW_RING4_WAIT1
#define TPOW_RING4_WAIT1 1
#endif
#ifndef TPOW_RING4_UNROLL
#define TPOW_RING4_UNROLL 4
#endif
#ifndef TPOW_STAGGER_T
#if TPOW_RING4
#define TPOW_STAGGER_T 31
#else
#define TPOW_STAGGER_T 15
#endif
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
#ifndef TPOW_X_HINT_SYM
#define TPOW_X_HINT_SYM 0
#endif
#ifndef TPOW_K_UNROLL
#define TPOW_K_UNROLL 4
#endif
#ifndef TPOW_TILES_PER_BLOCK
#define TPOW_TILES_PER_BLOCK 128
#endif
#ifndef TPOW_TAIL_SUBBAND
#define TPOW_TAIL_SUBBAND 0
#endif
#ifndef TPOW_MEGA4
#define TPOW_MEGA4 0
#endif

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
constexpr unsigned kRingStages = TPOW_RING4 ? 4u : 2u;
constexpr unsigned kKSteps = TPOW_RING4 ? 32u : 16u;
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < int(kKSteps));
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? 384 : kRows;
constexpr unsigned kActStride = kActRows * 128;
static_assert(kTilesPerBlock % 8 == 0 && kRows % kActRows == 0);
static_assert(uint64_t(kRows) * 4096ull < (1ull << 31), "act_offset must fit signed 32-bit");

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
    bool load_bias, reuse_w, reuse_x;
    unsigned char x_evict_mode;     // 0: never evict_first, 1: evict_first on t >= 8, 2: always evict_first
};

template<int M, int N, bool Mega4 = false>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        if constexpr (Mega4) {
            static_assert(TPOW_SIDE_TOPO == 2, "Mega4 requires TPOW_SIDE_TOPO == 2");
            // 2-Mega-Band stationary-W topology (132 CTAs):
            //   Mega-Band 0 (rows 8*it+0..3, phase=0):  4x Cluster<4,4,1> (bid 0..63, cols 0..15)
            //   Mega-Band 1 (rows 8*it+4..7, phase=16): 3x Cluster<4,4,1> (bid 64..111, cols 0..11),
            //                                           1x Cluster<4,2,1> (bid 112..119, cols 12..13),
            //                                           4x Cluster<1,2,1> (side 0..7, cols 14..15)
            //   Supplemental tail (rows 8*steps..8*steps+steps/4-1): 2x Cluster<1,2,1> (side 8..11)
            if constexpr (M == 4) {
                unsigned mega = block >> 6;
                unsigned col = (block >> 2) & 15u;
                unsigned char evict_mode = (mega == 0u && col >= 12u) ? 2u : 0u;
                return {8u * it + (mega << 2) + (block & 3u), col, mega << 4, 0u,
                        it == 0, it != 0, false, evict_mode};
            } else {
                constexpr unsigned tail = kSideBlocks - 4;
                if (block < tail) {
                    return {8u * it + 4u + (block >> 1), 14u + (block & 1u), 16u, 0u,
                            it == 0, it != 0, false, static_cast<unsigned char>((block & 1u) ? 2u : 0u)};
                }
                const unsigned n = steps / 4;
#if TPOW_TAIL_SUBBAND > 0
                const unsigned chunk = (n > unsigned(TPOW_TAIL_SUBBAND) && (n % unsigned(TPOW_TAIL_SUBBAND) == 0))
                                       ? unsigned(TPOW_TAIL_SUBBAND) : n;
                const unsigned sub = it / (4u * chunk);
                const unsigned rem = it % (4u * chunk);
                const unsigned ph_raw = rem / chunk;
                const unsigned u = rem % chunk;
                const unsigned ph = (sub & 1u) ? (3u - ph_raw) : ph_raw;
                const unsigned row_in_chunk = (ph_raw & 1u) ? (chunk - 1u - u) : u;
                const bool same_col_prev = (u != 0) || (sub > 0 && ph_raw == 0);
                const bool same_row_prev = (u == 0) && (ph_raw != 0);
                return {8u * steps + sub * chunk + row_in_chunk, 4u * ph + block - tail, 0u, ph & 1u,
                        !same_col_prev, same_col_prev, same_row_prev, static_cast<unsigned char>(ph_raw == 3u ? 2u : 0u)};
#else
                unsigned ph = it / n, u = it % n;
                return {8u * steps + ((ph & 1u) ? n - 1u - u : u), 4u * ph + block - tail, 0u, ph & 1u,
                        u == 0, u != 0, u == 0 && it != 0, static_cast<unsigned char>(ph == 3u ? 2u : 0u)};
#endif
            }
        } else if constexpr (M == 2) {
            // Main assigns both halves of bands 0..2 and the low half of 3.
            // Splitting an octet into two portable clusters changes no coordinates.
            unsigned band = block / 32;
            unsigned half = (block / 16) & 1;
#if TPOW_X_HINT_SYM >= 1
            // Symmetric 180-deg half-staggered K-panel phase + dynamic t>=8 eviction:
            //   Bands 0..2 (<2,8>): half=0 (phase=8b) and half=1 (phase=(8b+16)&31) warm disjoint
            //   16-panel halves on t<8 (evict_normal) and consume+evict partner's half on t>=8 (evict_first).
            //   Band 3 (Main <2,8> phase=24, Mid <2,4> phase=8): keep warm (mode=0) for Side <1,2>.
            if constexpr (N == 8) {
                unsigned phase = (band * 8u + half * 16u) & 31u;
                unsigned char evict_mode = (band < 3u) ? 1u : 0u;
                return {8 * it + 2 * band + block % 2, block / 2 % 16, phase, 0,
                        it == 0, it != 0, false, evict_mode};
            } else if constexpr (N == 4) {
                unsigned q = (block / 8u) & 3u;
                unsigned phase = (band == 3u) ? ((band * 8u + half * 16u) & 31u)
                                              : ((band * 8u + (q & 2u) * 8u) & 31u);
                unsigned char evict_mode = (band == 3u) ? 0u : ((q & 1u) ? 1u : 0u);
                return {8 * it + 2 * band + block % 2, block / 2 % 16, phase, 0,
                        it == 0, it != 0, false, evict_mode};
            } else {
                unsigned char evict_mode = (band < 3u && half == 1u) ? 2u : 0u;
                return {8 * it + 2 * band + block % 2, block / 2 % 16, band * 8, 0,
                        it == 0, it != 0, false, evict_mode};
            }
#else
            // Band 0..2 half=1 is the final reader of its 384-row strip; half=0 and band 3 keep X warm in L2.
            unsigned char evict_mode = (band < 3 && half == 1) ? 2u : 0u;
            return {8 * it + 2 * band + block % 2, block / 2 % 16, band * 8, 0,
                    it == 0, it != 0, false, evict_mode};
#endif
        } else if constexpr (N == 8) {
            // Mid 1x8 is the second & final reader of band 3's even row.
            return {8 * it + 6, 8 + block, 24, 0, it == 0, it != 0, false, 2u};
        } else {
            // With no mid grid the first eight side CTAs take its even row.
            constexpr unsigned tail = kSideBlocks - 4;
            if (block < tail) {
                // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
                if constexpr (TPOW_SIDE_TOPO == 2) {
#if TPOW_X_HINT_SYM >= 1
                    // Two <1,2> pairs per Band 3 row (cols 12..13 phase=24, cols 14..15 phase=8):
                    // both keep warm on t<8 for partner pair and evict on t>=8 (4th & final Band 3 reader).
                    unsigned phase = ((block % 4u) >= 2u) ? 8u : 24u;
                    return {8 * it + 6 + block / 4, 12 + block % 4, phase, 0,
                            it == 0, it != 0, false, 1u};
#else
                    return {8 * it + 6 + block / 4, 12 + block % 4, 24, 0,
                            it == 0, it != 0, false, static_cast<unsigned char>((block % 4 >= 2) ? 2u : 0u)};
#endif
                }
                unsigned char evict_mode = ((block % 8) >= 6) ? 2u : 0u;
                return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, 24, 0,
                        it == 0, it != 0, false, evict_mode};
            }
            // The same four column groups cover steps/4 supplemental
            // row tiles for any positive multiple of eight steps.
            const unsigned n = steps / 4;
#if TPOW_TAIL_SUBBAND > 0
            const unsigned chunk = (n > unsigned(TPOW_TAIL_SUBBAND) && (n % unsigned(TPOW_TAIL_SUBBAND) == 0))
                                   ? unsigned(TPOW_TAIL_SUBBAND) : n;
            const unsigned sub = it / (4u * chunk);
            const unsigned rem = it % (4u * chunk);
            const unsigned ph_raw = rem / chunk;
            const unsigned u = rem % chunk;
            const unsigned ph = (sub & 1u) ? (3u - ph_raw) : ph_raw;
            const unsigned row_in_chunk = (ph_raw & 1u) ? (chunk - 1u - u) : u;
            const bool same_col_prev = (u != 0) || (sub > 0 && ph_raw == 0);
            const bool same_row_prev = (u == 0) && (ph_raw != 0);
            return {8u * steps + sub * chunk + row_in_chunk, 4u * ph + block - tail, 0u, ph & 1u,
                    !same_col_prev, same_col_prev, same_row_prev, static_cast<unsigned char>(ph_raw == 3u ? 2u : 0u)};
#else
            unsigned ph = it / n, u = it % n;
            return {8*steps + ((ph & 1) ? n-1-u : u), 4 * ph + block - tail, 0, ph & 1,
                    u == 0, u != 0, u == 0 && it != 0, static_cast<unsigned char>(ph == 3 ? 2u : 0u)};
#endif
        }
    } else {
        // Linear comparison schedule. Each grid owns a disjoint row range.
        constexpr bool main = M == 2 && N != 1;
        constexpr bool mid = (M == 1 && N == 8);
        constexpr unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
        constexpr unsigned first = main ? 0 : (kMainBlocks + (mid ? 0 : kMidBlocks)) * kTilesPerBlock / 16;
        unsigned tile = block + it * blocks, strip = tile / (16 * M), col = tile / M % 16;
        return {first + strip * M + tile % M, col, (strip * 8) & 31,
                main ? col / 8 : (N == 1 ? 0 : it & 1), !main || it < 2, false, false, 2u};
    }
}

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = TPOW_RING4 ? kPanelBytes : (2u * kPanelBytes);
constexpr unsigned kBiasBytes = 256 * 4;
struct Transfer {
    unsigned panel, bytes;
    bool x, w, bias, x_evict_first;
};

template<bool Head>
SCHED_HD constexpr Transfer transfer(Tile tile, unsigned it, unsigned t) {
    if constexpr (TPOW_RING4) {
        // 4 x K128 ring: XOR 28 (11100b) preserves slot (t mod 4) and swaps
        // 28,29,30,31 with 0,1,2,3 at each tile turn (same 512 K-ch = 128 KiB W reuse).
        // On HEAD, s=2 (t=30) WG2 X holds W5 and s=3 (t=31) X holds part, so X reuse
        // applies only to t=0,1 (s=0,1); W in all 4 slots is untouched.
        unsigned kt = (TPOW_KREUSE && (it & 1u)) ? (t ^ 28u) : t;
        bool reuse = TPOW_KREUSE && (t < 4u);
        bool x = !(reuse && tile.reuse_x && (!Head || t < 2u));
        bool w = !(reuse && tile.reuse_w);
        bool bias = (t == 4u) && tile.load_bias;
        bool evict_x = (tile.x_evict_mode == 2u) || (tile.x_evict_mode == 1u && t >= 16u);
        return {(kt + tile.phase) & 31u,
                (x ? kXBytes : 0u) + (w ? kWBytes : 0u) + (bias ? kBiasBytes : 0u),
                x, w, bias, evict_x};
    } else {
        // XOR preserves slot parity and swaps 14,15 with 0,1 at each turn.
        unsigned kt = TPOW_KREUSE && (it & 1) ? t ^ 14 : t;
        bool reuse = TPOW_KREUSE && t < 2;
        bool x = !(reuse && tile.reuse_x && (!Head || t == 0));
        bool w = !(reuse && tile.reuse_w);
        bool bias = t == 2 && tile.load_bias;
        bool evict_x = (tile.x_evict_mode == 2u) || (tile.x_evict_mode == 1u && t >= 8u);
        return {(2 * kt + tile.phase) & 31,
                (x ? 2 * kXBytes : 0) + (w ? 2 * kWBytes : 0) + (bias ? kBiasBytes : 0),
                x, w, bias, evict_x};
    }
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
