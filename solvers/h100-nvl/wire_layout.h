#pragma once
#include <stdint.h>
#ifndef TPOW_X_SWIZZLE
#define TPOW_X_SWIZZLE 64
#endif
#ifndef TPOW_W_SWIZZLE
#define TPOW_W_SWIZZLE 32
#endif
#ifdef __CUDACC__
#define WIRE_HD __host__ __device__
#else
#define WIRE_HD
#endif
namespace wire {
#ifndef __CUDACC__  // Earlier host replay tests only.
// The proposal and placement scores both emphasize the adjacent
// pairs 0-1 and 2-3 (akki-rock05 1d741d4e). Divide the four weights
// by four. Either x,z or y,t become the adjacent pairs. The
// shorter remaining edge gets coefficient five, the longer three.
WIRE_HD constexpr int pair_price(int x, int y, int z, int t, int prices) {
    const int u=x+z, v=y+t;
    const int a=9*u+2*(y<t?y:t);
    const int b=9*v+2*(x<z?x:z);
    return 3*(3*(u+v)+(a<b?a:b))-8*prices;
}
WIRE_HD constexpr unsigned pair_shift(unsigned gaps) {
    return 4096u-(gaps>>4);
}

// Bit 4 of a physical K lane toggles index bit 1 within
// the group of four. Both diagonals survive all D4 rotations
// and reflections. Four groups of eight lanes price a-c once
// for each candidate a while each lane prices its own b-d.
WIRE_HD constexpr unsigned diagonal_lane(unsigned lane, unsigned ai) {
    return (lane&24u)|ai;
}
WIRE_HD constexpr int diagonal_price(int ac,int bd,int weight) {
    return 3*(weight/4)*(ac+bd);
}
// A field of either packed term fits in 16 bits. The completed
// score needs 17 bits when both column endpoints have weight 24.
template<unsigned Lane>
WIRE_HD constexpr unsigned add_price(unsigned a, unsigned b) {
    static_assert(Lane < 2);
    return ((a >> (16u*Lane)) & 65535u) + ((b >> (16u*Lane)) & 65535u);
}

// At steps 28..31, flipping parity and advancing along the K walk
// names a chain at step 0..3. The destination is fixed for all
// four steps. Odd chains end the forward walk if bit one is set.
WIRE_HD constexpr int closing_target(int chain, int group) {
    if (group >= 3) return -1;
    if ((chain & 1) == 0) return chain + 1;
    if (group == 2) return chain - 1;
    return (chain & 2) ? -1 : chain + 1;
}
#endif
static_assert(TPOW_X_SWIZZLE==128 || TPOW_X_SWIZZLE==64 || TPOW_X_SWIZZLE==32);
static_assert(TPOW_W_SWIZZLE==128 || TPOW_W_SWIZZLE==64 || TPOW_W_SWIZZLE==32);
// One 32 KiB tile remains a single linear multicast. Planes start on
// 8 KiB boundaries. The K-major swizzle XORs byte bits starting at 4
// with the corresponding bits starting at 7 (PTX Swizzle<B,4,3>).
template<unsigned W>
WIRE_HD constexpr unsigned panel_byte(unsigned r,unsigned k) {
    const unsigned x=(k/W)*256*W + r*W + k%W;
    return x ^ ((x>>3)&(W-16));
}
#ifndef TPOW_W_GROUP4
#define TPOW_W_GROUP4 0
#endif
// 4-strip weight grouping: [cluster_grp:2][panel:5][strip_in_grp:2] places every 4x4 cluster's
// 4 MiB weight working set into exactly two contiguous 2 MiB hugepages (128 KiB panel stride).
WIRE_HD constexpr unsigned strip_origin(unsigned fc) {
    if constexpr (TPOW_W_GROUP4 != 0)
        return (fc * 0x108000u) & 0xc18000u;
    return fc * 256u * 128u;
}
WIRE_HD constexpr unsigned panel_origin(unsigned panel, unsigned col) {
    if constexpr (TPOW_W_GROUP4 != 0)
        return (((col >> 8) * 0x108000u) & 0xc18000u) + (panel << 17);
    return (panel * 4096u + (col & ~255u)) * 128u;
}
constexpr unsigned kWPanelStride = (TPOW_W_GROUP4 != 0) ? (1u << 17) : (4096u * 128u);
template<unsigned W>
WIRE_HD constexpr unsigned address(unsigned row,unsigned packed_k) {
    return panel_origin(packed_k >> 7, row) + panel_byte<W>(row & 255u, packed_k & 127u);
}
template<unsigned W>
WIRE_HD constexpr unsigned prg_vector(unsigned off,unsigned i) {
    if constexpr(W==128) return ((off&~63u)+16*i)^((off>>3)&112);
    return (off&~32767u)+panel_byte<W>((off>>7)&255,(off&64)+16*i);
}
template<unsigned W>
WIRE_HD constexpr uint64_t descriptor_high() {
    return ((W==128?1ull:W==64?2ull:3ull)<<62)|(uint64_t(W/2)<<32);
}
// W planes span a CTA, X planes span one warpgroup. Both descriptors
// encode the starting address in units of 16 bytes.
template<unsigned W,unsigned Rows=256>
WIRE_HD constexpr unsigned mma_step(unsigned j) {
    return (j*32/W)*Rows*(W/16)+(j*32%W)/16;
}
// Each 64x128 group occupies 8192 bytes. The store at row + 8
// uses the same XOR and advances exactly 8*X bytes within its plane.
template<unsigned X>
WIRE_HD constexpr unsigned xvec(unsigned r,unsigned v) {
    const unsigned x=r/64*8192+(v*16/X)*64*X+(r%64)*X+(v*16%X);
    return x ^ ((x>>3)&(X-16));
}
WIRE_HD constexpr unsigned packed(unsigned k) {
    return (k&~63u)+(k&6)*8+((k>>2)&14)+(k&1);
}
WIRE_HD constexpr unsigned logical(unsigned k) {
    return (k&~63u)+(k&14)*4+((k>>3)&6)+(k&1);
}
#ifndef __CUDACC__  // Earlier host replay tests only.

// A state bit swaps two parallel P0 paths for the four K32 steps of a
// 128-byte panel. The paired lanes across bit 4 stay fixed during a pass.
// All prices below are differences relative to leaving the paths alone.
// The maximum absolute sum of local differences is less than
// 32*(8+2*12)*2*255 = 522240, below the sentinel of one million.
constexpr int kSerialPrice = 12;
struct PathChoice {
    int price;
    uint32_t mask;
    WIRE_HD constexpr bool precedes(PathChoice b) const {
        return price < b.price || (price == b.price && mask < b.mask);
    }
};
WIRE_HD constexpr unsigned pair_lane(unsigned id, unsigned pass) {
    const unsigned bit = 1u << (pass & 3u);
    const unsigned lo = id & (bit-1u);
    return lo + 2u*(id-lo) + 16u*(1u-(pass&1u));
}
WIRE_HD constexpr unsigned path_index(unsigned panel, unsigned step, unsigned lane) {
    return logical(128u*panel + 32u*step + lane);
}
// Solve the interior two bits for fixed endpoints of one group of
// four panels. The two visit orders agree inside the group.
WIRE_HD constexpr PathChoice path_group(unsigned g, unsigned state,
                                       int u0, int u1, int u2, int u3,
                                       int e0, int e1, int e2, int turn) {
    const unsigned a = state & 1u, b = state >> 1u;
    PathChoice best{1000000, 0u};
    for (unsigned i = 0; i < 4u; ++i) {
        const unsigned x = i & 1u, y = i >> 1u;
        int cost = (a ? u0 : 0) + (x ? u1 : 0) + (y ? u2 : 0) + (b ? u3 : 0)
                 + (x != a ? e0 : 0) + (x != y ? e1 : 0) + (y != b ? e2 : 0)
                 + (a != b ? turn : 0);
        PathChoice z{cost, (a | (i << 1u) | (b << 3u)) << (4u*g)};
        if (z.precedes(best)) best = z;
    }
    return best;
}
WIRE_HD constexpr PathChoice path_join(PathChoice left, PathChoice group, unsigned prev,
                                      unsigned cur, int forward, int reverse) {
    const int cost = left.price + group.price
        + ((prev >> 1u) != (cur & 1u) ? forward : 0)
        + ((cur >> 1u) != (prev & 1u) ? reverse : 0);
    return {cost, left.mask | group.mask};
}
#endif
}
#undef WIRE_HD
