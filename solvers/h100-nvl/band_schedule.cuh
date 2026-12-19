#pragma once
#include "schedule.cuh"

// A single cooperative grid makes products 1 and 2. Blocks 0..55
// write and blocks 56..111 read. Cluster 3 is two independent 2x4
// arrays. All other physical clusters use the original 2x8 geometry.
namespace bands {
using namespace tpow_schedule;
#ifdef __CUDACC__
#define BHD __host__ __device__ __forceinline__
#else
#define BHD inline
#endif
static_assert(kMainBlocks == 112 && kTilesPerBlock == 128 && kActRows == 384);
constexpr unsigned iterations = 256, active_rows = 896;
constexpr unsigned direct_rows = 512, side_blocks = 20;
constexpr unsigned footprint = 14, counter_stride = 32;
constexpr unsigned words = 2 * active_rows * counter_stride;

struct Band {
    unsigned row, column;
    bool need_bias, same_w, same_x;
    // The two regular rows at step t use three rotating pairs.
    // The uneven work starts one new pair in three steps out of four.
    BHD constexpr unsigned slot() const {
        return row < direct_rows ? row % 6u : 6u + (row & 7u);
    }
    BHD constexpr unsigned period() const { return row < direct_rows ? 6u : 8u; }
    BHD constexpr Tile input(bool consumer) const {
        return {consumer ? slot() : row, column, row < direct_rows ? 0u : 16u,
                0u, need_bias, same_w, same_x, !consumer};
    }
    BHD constexpr unsigned publish() const { return counter_stride * row; }
    BHD constexpr unsigned retire() const { return counter_stride * (active_rows + row); }
    BHD constexpr bool wrapped() const {
        return row >= (row < direct_rows ? 6u : direct_rows + 8u);
    }
    BHD constexpr unsigned prior() const { return retire() - period() * counter_stride; }
};

BHD constexpr bool reads(unsigned b) { return b >= 56u; }
BHD constexpr bool half(unsigned b) { return (b >> 4) == 3u; }
BHD constexpr unsigned group(unsigned b) { return (b >> 4) & 3u; }
BHD constexpr Band band(unsigned b, unsigned t) {
    const unsigned g = group(b), r = b & 1u, c = (b >> 1) & 7u;
    if (g < 2)
        return {2u * t + r, 8u * g + c, t == 0, t != 0, false};
    const unsigned step = t & 3u, base = direct_rows + 6u * (t >> 2) + r;
    // Full groups cover AB left, CD left, CD right, EF right.
    // The two half groups cover AB quarters 2,3 then EF quarters 0,1.
    if (g == 2) {
        const unsigned offset = (step == 0 ? 0u : (step == 3 ? 4u : 2u));
        return {base + offset, (step & 2u) * 4u + c,
                !(step & 1u), bool(step & 1u), step == 2};
    }
    return {base + (step & 2u) * 2u, (step ^ 2u) * 4u + (c & 3u),
            true, false, bool(step & 1u)};
}
BHD constexpr unsigned x_mask(unsigned b) {
    return (half(b) ? 0x55u << (b & 8u) : 0x5555u) << (b & 1u);
}
BHD constexpr unsigned w_mask(unsigned b) { return 3u << (b & 14u); }
BHD constexpr unsigned x_part(unsigned b) {
    return half(b) ? ((b >> 1) & 3u) : ((b >> 1) & 7u);
}
BHD constexpr unsigned parts(unsigned b) { return half(b) ? 2u : 4u; }
BHD constexpr unsigned x_bytes(unsigned b) { return kXBytes / parts(b); }
BHD constexpr unsigned x_half(unsigned b) { return x_part(b) / parts(b); }
BHD constexpr unsigned x_offset(unsigned b) { return x_part(b) % parts(b) * x_bytes(b); }

BHD constexpr Tile side(unsigned block, unsigned t) {
    if (block < 16u)
        return {active_rows + t, block, 24u, 0u, !t, t != 0u, false, true};
    // Four 32-step sweeps across one set of 32 rows.
    const unsigned ph = t >> 5, p = t & 31u;
    return {active_rows + 128u + ((ph & 1u) ? 31u - p : p),
            4u * ph + block - 16u, 8u, ph & 1u,
            !p, p != 0u, p == 0u && t != 0u, true};
}
#undef BHD
} // namespace bands
