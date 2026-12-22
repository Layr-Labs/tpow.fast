#pragma once
#ifndef TPOW_HOME_INPUT
#define TPOW_HOME_INPUT 1  // 1: online input in 16 slabs of 1 MiB near its readers, intermediate rings dense (a3ae8fe3); 0: base
#endif
#if TPOW_HOME_INPUT

// The online input uses one 1 MiB slab per K256 pair across four rows.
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
#undef RING_HD
} // namespace home_ring
#endif // TPOW_HOME_INPUT
