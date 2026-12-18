#pragma once
#include "schedule.cuh"

// A regular CTA owns one fixed 256-column tile. Its weight addresses repeat
// after two iterations, and its X addresses advance by four complete strips
// on each iteration. One warp holds both traversals, one K stage per lane.
namespace panel_cycle {
#ifdef __CUDACC__
#define CYCLE_HD __host__ __device__ __forceinline__
#else
#define CYCLE_HD inline
#endif
using namespace tpow_schedule;
constexpr unsigned advance = 8u * 192 * 4096;
constexpr unsigned slice = kXBytes / 4;
constexpr unsigned weight_plane = 4096u * 128;

// The low eleven bits of X are free. W addresses are aligned to a
// complete 32 KiB plane, so a 16 MiB matrix needs only nine bits.
static_assert(slice % 2048 == 0 && kActStride % 2048 == 0 && kWBytes == 32768);
CYCLE_HD constexpr unsigned x_byte(unsigned pair, unsigned it) {
    return (pair & ~511u) + it * advance;
}
CYCLE_HD constexpr unsigned w_byte(unsigned pair) {
    return (pair & 511u) << 15;
}

template<int N>
CYCLE_HD constexpr unsigned entry(unsigned bid, unsigned lane) {
    static_assert(N == 4 || N == 8);
    const auto tile = tile_at<2,N>(bid, 0);
    const auto tx = transfer<false>(tile, lane >> 4, lane & 15);
    const unsigned sender = (bid >> 1) & (N - 1);
    unsigned x = act_offset_tile(tx.panel, tile.row) + (sender >> 2) * kActStride + (sender & 3) * slice;
    unsigned w = (tx.panel + (bid & 1)) * weight_plane + tile.col * kWBytes;
    return x | (w >> 15);
}

template<int N>
CYCLE_HD constexpr unsigned x_dest(unsigned bid) {
    const unsigned sender = (bid >> 1) & (N - 1);
    return (sender >> 2) * kPanelBytes + (sender & 3) * slice;
}
template<int N>
CYCLE_HD constexpr unsigned x_mask(unsigned bid) {
    return (((1u << (2 * N)) - 1) / 3) << (bid & 1);
}
template<int N>
CYCLE_HD constexpr unsigned w_mask(unsigned bid) {
    return 3u << (bid & (2 * N - 2));
}
CYCLE_HD constexpr unsigned w_dest(unsigned bid) {
    return (bid & 1) * kPanelBytes + kXBytes;
}
CYCLE_HD constexpr unsigned index(unsigned it, unsigned t) {
    return ((it & 1) << 4) | t;
}
CYCLE_HD constexpr bool load_weight(unsigned it, unsigned t) {
    return it == 0 || t >= 2;
}
CYCLE_HD constexpr bool load_bias(unsigned it, unsigned t) {
    return it == 0 && t == 2;
}
CYCLE_HD constexpr unsigned credit(unsigned it, unsigned t) {
    return 2*kXBytes + (load_weight(it,t) ? 2*kWBytes : 0) + (load_bias(it,t) ? kBiasBytes : 0);
}
#undef CYCLE_HD
} // namespace panel_cycle
