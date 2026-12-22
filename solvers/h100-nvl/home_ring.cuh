#pragma once

// A slab holds all four rows of one K256 pair. The two visits overlap
// exactly as in y1_page and y3_regular_base, in units of panel pairs.
namespace home_ring {
constexpr unsigned block = 4096u, pitch = 40u * block, panel = 4u * block;
constexpr unsigned slab = 1u << 20, window = 16u * (2u * slab);
constexpr unsigned count = 22u;
#ifdef __CUDACC__
__device__ __constant__ unsigned phase;
#define RING_HD __host__ __device__ __forceinline__
#else
#define RING_HD inline
#endif
RING_HD constexpr unsigned front(unsigned visit, unsigned pair) {
    return pair + 6u * ((visit & 1u) ^ 1u);
}
RING_HD constexpr unsigned back(unsigned visit, unsigned pair) {
    return pair + 4u * (visit & 1u);
}

// In 4 KiB units, H(i + 40*k) == H(i) for i < 16 and k < 6
// (including carries at i >= 8). Bit 20 is free. Bit 12 selects home,
// bits 13 and 15 select row and bit 14 selects the second panel.
RING_HD constexpr unsigned lane(unsigned phases, unsigned home, unsigned s, unsigned row) {
    const unsigned row_lane = ((row & 1u) * 3u) ^ ((row >> 1u) * 9u);
    return row_lane ^ (((phases >> (s >> 1u)) ^ home) & 1u);
}
RING_HD constexpr unsigned origin(unsigned phases, unsigned home, unsigned s, unsigned row) {
    return slab * s + block * lane(phases, home, s, row);
}
RING_HD constexpr unsigned plane(unsigned group, unsigned g) {
    return (2u * group + (g & 1u)) * pitch + (g >> 1u) * panel;
}
// Back's two double-buffered rows use pages 10..15, disjoint from
// regular slabs 0..19. Front may reuse this space in its own launch.
constexpr unsigned sup_base = 20u * slab;
RING_HD constexpr unsigned sup_lane(unsigned phases, unsigned pair, unsigned row) {
    const unsigned part = pair % 3u;
    const unsigned group = part ? 4u * (part + 1u) : 0u; // 0, 8, 12
    const unsigned p = ((phases >> (10u + pair / 3u)) ^ unsigned(part != 0u) ^ row ^ (row >> 1u)) & 1u;
    return group | ((row & 1u) << 1u) | p;
}
RING_HD constexpr unsigned sup_origin(unsigned phases, unsigned pair, unsigned row) {
    return sup_base + (pair / 3u) * (2u * slab) + (row & 2u) * 64u * block
         + sup_lane(phases, pair, row) * block;
}
RING_HD constexpr unsigned sup_plane(unsigned wg, unsigned g) {
    const unsigned k = 2u * wg + (g & 1u);
    return ((k / 3u) * 64u + (k % 3u) * 20u + (g >> 1u) * 256u) * block;
}
#undef RING_HD
} // namespace home_ring
