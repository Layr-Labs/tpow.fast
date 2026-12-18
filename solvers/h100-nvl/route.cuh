#pragma once
#include "schedule.cuh"

// Inspired by the packed X/W transfer words in eylonyogev's Yukon #199.
// Separate fixed sender offsets from K-panel and row offsets. This
// also works for the four side CTAs that change direction and column.
namespace route {
using namespace tpow_schedule;
#ifdef __CUDACC__
#define ROUTE_HD __host__ __device__ __forceinline__
#else
#define ROUTE_HD inline
#endif
static_assert(kWBytes == 32768);
// 4x4 sends 16 KiB weight halves. This needs one extra low bit
// in the packed index, still within the alignment of the X offset.
template<int M> constexpr unsigned unit = M == 4 ? 16384u : 32768u;
template<int M> constexpr unsigned mask = 4096u*4096u/unit<M> - 1;
template<int M> ROUTE_HD constexpr unsigned local_w(unsigned rank) {
    if constexpr (M == 4) return (rank/2)*kPanelBytes + kXBytes + (rank%2)*unit<M>;
    return rank*kPanelBytes + kXBytes;
}
constexpr unsigned w_plane = 4096u * 128u;

template<int M, int N>
constexpr bool active = TPOW_BLOCK384 && TPOW_KREUSE && TPOW_STATIONARY_W &&
    TPOW_SIDE_TOPO == 2 && ((M == 4 && N == 4) || (M == 2 && (N == 8 || N == 4)) || (M == 1 && N == 2));

template<int N> ROUTE_HD constexpr unsigned slice() {
    return 2 * kXBytes / N;
}
template<int N> ROUTE_HD constexpr unsigned local_x(unsigned sender) {
    constexpr unsigned pieces = kXBytes / slice<N>();
    return (sender / pieces) * kPanelBytes + (sender % pieces) * slice<N>();
}
// The sender skew and row rank are fixed for the lifetime of a CTA.
// Each sender supplies a single slice. The 2x4 path uses 12 KiB halves.
template<int M, int N>
ROUTE_HD constexpr unsigned seed(unsigned block, const Tile& tile) {
    constexpr unsigned pieces = kXBytes / slice<N>();
    const unsigned sender = (block / M) % N;
    const unsigned skew = (sender / pieces) * kActStride + (sender % pieces) * slice<N>();
    const unsigned start = act_offset_tile(0, tile.row) | (tile.col * (32768u/unit<M>));
    const unsigned rank = block % M;
    // The lower half selects a 16 KiB slice within the same W plane.
    // The third and fourth ranks start in the following 512 KiB plane.
    if constexpr (M == 4) return start + skew + (rank/2)*32u + rank%2;
    return start + skew + rank*16u;
}

// M=2 and M=4 advance by eight 192-row tiles (four whole strips). The side grid
// can reverse direction and change column, so its elected lane refreshes
// the anchor at the initial issue and on each subsequent stage-zero issue.
template<int M, int N>
ROUTE_HD constexpr unsigned advance(unsigned initial, unsigned prev, unsigned block,
                                    const Tile& tile, unsigned it, unsigned stage) {
    if constexpr (M >= 2) return initial + it * (8u * 192 * 4096);
    return stage == 0 ? seed<M,N>(block, tile) : prev;
}

// Even the smallest X slice starts on a 2048-byte boundary. W needs only
// nine or ten bits depending on the weight transfer granularity.
template<int M>
ROUTE_HD constexpr unsigned encode(unsigned anchor, unsigned panel) {
    return anchor + panel * (kActStride + 16u*(32768u/unit<M>));
}

// Compact peer set from Gaijin-01, Yukon #198. All mapa ranks must be valid.
template<int M, int N>
ROUTE_HD constexpr unsigned peer(unsigned rank, unsigned lane) {
    if constexpr (M == 4) return lane < N ? (lane*M + rank%M) : (rank ^ ((lane-N+1)&3u));
    return lane < N ? (lane*M + rank%M) : (rank ^ (M-1));
}

template<int M> ROUTE_HD constexpr unsigned x(unsigned pair) { return pair & ~mask<M>; }
template<int M> ROUTE_HD constexpr unsigned w(unsigned pair) { return (pair & mask<M>) * unit<M>; }
#undef ROUTE_HD
} // namespace route
