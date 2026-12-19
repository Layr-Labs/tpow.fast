#pragma once
#include <stdint.h>
#ifdef __CUDACC__
#define SPLICE_HD __host__ __device__ __forceinline__
#else
#define SPLICE_HD inline
#endif

// The first 8*192 rows of every turn have two equal-area decompositions.
// Left: twelve 128-row strips, eight 384-channel tiles. Right: the last
// four ordinary columns. The old supplemental snake still spans all N.
namespace longsplice {
constexpr unsigned width=3072, blocks=96, narrow=24;
constexpr unsigned pitch=width*4096, stride=65536, xbytes=16384, wbytes=49152;
constexpr unsigned slots=3, bars=slots*stride, bias=bars+64, shared=bias+384*4;
static_assert(stride==xbytes+wbytes && 128*384==192*256);
struct Tile {unsigned row,col,rotation;};
SPLICE_HD constexpr Tile tile(unsigned b,unsigned i) {
    return {1536*i+128*(4*(b/32)+b%4),384*((b/4)%8),10*(b/32)};
}
SPLICE_HD constexpr unsigned mid_block(unsigned b) {return (b/8)*32+24+b%8;}
// A linear three-stage ring. K is circular, independently of SMEM:
// each new turn backs up three panels so slots retain their W identity.
SPLICE_HD constexpr unsigned panel(unsigned rotation,unsigned tick) {
    return (rotation+tick-3*(tick/32))&31;
}
SPLICE_HD constexpr bool refill(unsigned tick) {return tick<32 || (tick&31)>=3;}
SPLICE_HD constexpr unsigned origin(unsigned col,unsigned p) {return (p*width+col)*128;}
// A 384-wide tile consists of four K-major SW32 slabs. N256 and N128
// read at offsets 0 and 8192 in each 12288-byte slab, respectively.
SPLICE_HD constexpr unsigned offset(unsigned n,unsigned k) {
    unsigned z=(k/32)*12288+n*32+k%32;
    return z^((z>>3)&16);
}
SPLICE_HD constexpr unsigned address(unsigned n,unsigned k) {
    return origin(n/384*384,k/128)+offset(n%384,k%128);
}
}
#undef SPLICE_HD
