#pragma once
#include "wire_layout.h"

#ifdef __CUDACC__
#define EDGE_HD __host__ __device__ __forceinline__
#else
#define EDGE_HD inline
#endif

namespace mixed_edge {
// Coordinates in 64-row/column blocks relative to the 768 x 1024 edge.
// One 2x4 cluster, two horizontal pairs and two vertical pairs.
struct Tile {
    unsigned r, c, first, count, xmask, wmask, first_w, panels;
    EDGE_HD constexpr unsigned lo() const { return (r + first) / 3; }
    EDGE_HD constexpr unsigned hi() const { return (r + first + count - 1) / 3; }
};
EDGE_HD constexpr Tile tile(unsigned b) {
    if (b < 8) return {b & 4u, 3*(b%4), b%4, 1, 15u << (b & 4u), 17u << (b%4), b/4, 1};
    if (b < 12) return {8, 3*(b%4), 2*(b%2), 2, 3, 1u << (b%2), 0, 2};
    return {3*(b-12), 12, 0, 3, 1u << (b%2), 3, b%2, 1};
}
// Each X issuer acknowledges each 192-row band it touches once. The first
// member of each lower pair spans bands 2 and 3. Main has 12 readers per band.
EDGE_HD constexpr unsigned epoch(unsigned q) { return 48 + 12 + (q < 2 ? 4 : 5); }
EDGE_HD constexpr unsigned channel(unsigned physical) {
    return wire::logical((physical & ~15u) + 2*(physical & 7u) + (physical >> 3 & 1u));
}
// Destination is [panel][12 groups of 64 channels][4 SW32 planes].
// Invert the destination swizzle, then apply the source's 256-row one.
EDGE_HD constexpr unsigned source(unsigned off) {
    unsigned u = off ^ ((off >> 3) & 16u);
    unsigned row = 3072 + (u/8192 % 12)*64 + (u/32 % 64);
    unsigned k = u/(768*128)*128 + (u/2048 % 4)*32 + u%32;
    return wire::address<32>(channel(row), k);
}
EDGE_HD constexpr unsigned weight(unsigned panel, unsigned c) {
    return (panel*12+c)*8192;
}
EDGE_HD constexpr unsigned x_sector(unsigned r, unsigned panel, unsigned half) {
    return 16*(r%3 == 1) + 64*panel + 4*half;
}
EDGE_HD constexpr unsigned x_dst(unsigned i, unsigned panel, unsigned half) {
    return panel*32768 + half*16384 + i*4096;
}
// WGMMA descriptor offsets in 16-byte units. A uses a separate K-major
// panel per warpgroup. B has one 256-row plane across the block.
template<bool Rot>
EDGE_HD constexpr unsigned x_step(unsigned group, unsigned p, unsigned j) {
    return p*(Rot ? 2048 : 1536) + (Rot ? 0 : group*512)
           + wire::mma_step<64,Rot ? 256 : 64>(j);
}
template<bool Rot>
EDGE_HD constexpr unsigned w_step(unsigned group, unsigned p, unsigned j) {
    return (Rot ? 4096 : 3072) + p*(Rot ? 1536 : 2048) + (Rot ? group*512 : 0)
           + wire::mma_step<32,Rot ? 64 : 256>(j);
}
EDGE_HD constexpr unsigned scratch(unsigned group, unsigned row, unsigned warp) {
    return group*16384 + (row/64)*4096 + wire::xvec<64>(row%64, warp);
}
EDGE_HD constexpr unsigned handle(unsigned r, unsigned c) {
    return (r%3)*2 + c%2;
}
} // namespace mixed_edge
#undef EDGE_HD
