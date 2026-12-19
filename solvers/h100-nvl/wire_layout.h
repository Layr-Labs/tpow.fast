#pragma once
#include <stdint.h>
#ifndef TPOW_W_SWIZZLE
#define TPOW_W_SWIZZLE 32
#endif
#ifdef __CUDACC__
#define WIRE_HD __host__ __device__
#else
#define WIRE_HD
#endif
namespace wire {
constexpr unsigned kDistanceTiles = 16;
struct DistanceTile { unsigned row, col; };

// Pair the short row y of the lower triangle with long row 15-y.
WIRE_HD constexpr DistanceTile distance_tile(unsigned x, unsigned y) {
    return x <= y ? DistanceTile{y, x}
                  : DistanceTile{kDistanceTiles - 1 - y, kDistanceTiles - x};
}

static_assert(TPOW_W_SWIZZLE==128 || TPOW_W_SWIZZLE==64 || TPOW_W_SWIZZLE==32);
// One 32 KiB tile remains a single linear multicast. Planes start on
// 8 KiB boundaries. The K-major swizzle XORs byte bits starting at 4
// with the corresponding bits starting at 7 (PTX Swizzle<B,4,3>).
template<unsigned W>
WIRE_HD constexpr unsigned panel_byte(unsigned r,unsigned k) {
    const unsigned x=(k/W)*256*W + r*W + k%W;
    return x ^ ((x>>3)&(W-16));
}
template<unsigned W>
WIRE_HD constexpr unsigned address(unsigned row,unsigned packed_k) {
    return (packed_k/128*4096+row/256*256)*128 + panel_byte<W>(row%256,packed_k%128);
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
WIRE_HD constexpr unsigned logical(unsigned k) {
    return (k&~63u)+(k&14)*4+((k>>3)&6)+(k&1);
}
}
#undef WIRE_HD
