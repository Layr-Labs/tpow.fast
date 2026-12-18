#pragma once

// L2-aware cluster scheduling and cache-hint helpers for H100 NVL.
// - TPOW_SIDE_TOPO == 3 promotes Band-3 cols 12..15 from four 1x2 pairs to a
//   second 2x4 mid cluster (kMidBlocks = 16, kSideBlocks = 4), halving Band-3
//   cols 12..15 X and W TMA requests while filling GPC 7 with two 2x4 clusters.
// - TPOW_X_HINT_SYM == 1 uses 180-degree K-panel phase staggering between
//   reader halves with L2::evict_normal on t < 8 and L2::evict_first on t >= 8
//   (keeping W at evict_last and peak live X working set ~13-19 MiB < 60 MiB L2).
// - TPOW_TAIL_SUBBAND == 16 visits the 4-CTA supplemental tail in 16-tile
//   (12 MiB) serpentine sub-bands so all 4 column phases stay L2-resident.

#ifndef TPOW_SIDE_TOPO
#define TPOW_SIDE_TOPO 2
#endif
#ifndef TPOW_X_HINT
#define TPOW_X_HINT 0
#endif
#ifndef TPOW_X_HINT_SYM
#define TPOW_X_HINT_SYM 1
#endif
#ifndef TPOW_TAIL_SUBBAND
#define TPOW_TAIL_SUBBAND 16
#endif

#ifdef __CUDACC__
#define L2SCHED_HD __host__ __device__ __forceinline__
#else
#define L2SCHED_HD inline
#endif

namespace tpow_cluster {

template<int M, int N>
L2SCHED_HD constexpr unsigned main_phase(unsigned band, unsigned half, unsigned block) {
    if constexpr (TPOW_X_HINT_SYM) {
        if constexpr (N == 8) {
            return (band * 8u + half * 16u) & 31u;
        } else if constexpr (N == 4) {
            const unsigned q = (block / 8u) & 3u;
            return band == 3u ? ((q < 2u) ? 24u : 8u) : ((band * 8u + (q & 2u) * 8u) & 31u);
        } else {
            return band * 8u;
        }
    } else {
        return band * 8u;
    }
}

template<int M, int N>
L2SCHED_HD constexpr unsigned char main_evict_mode(unsigned band, unsigned half, unsigned block) {
    if constexpr (TPOW_X_HINT_SYM) {
        if constexpr (N == 8) {
            return 1u; // t < 8 evict_normal, t >= 8 evict_first
        } else if constexpr (N == 4) {
            const unsigned q = (block / 8u) & 3u;
            return (q & 1u) ? 1u : 0u;
        } else {
            return (band < 3u && half == 1u) ? 2u : 0u;
        }
    } else {
        return (band < 3u && half == 1u) ? 2u : 0u;
    }
}

L2SCHED_HD constexpr bool eval_x_evict(unsigned char mode, unsigned t) {
    return (mode == 2u) || ((mode == 1u) & (t >= 8u));
}

} // namespace tpow_cluster
#undef L2SCHED_HD
