#pragma once
#include "wire_layout.h"
#ifdef __CUDACC__
#define SP_HD __host__ __device__ __forceinline__
#else
#define SP_HD inline
#endif

namespace strips {
constexpr unsigned grid_units=12672;
constexpr unsigned w_count=16384;
constexpr unsigned b_count=2048;
SP_HD constexpr unsigned weight_row(unsigned z,unsigned j,unsigned r){
    return wire::logical(z*32 + (r/2)*8 + j*2 + r%2);
}
SP_HD constexpr unsigned word(unsigned wslot,unsigned piece) {
    unsigned lane=wslot&31, r=lane/4, s=wslot/32;
    unsigned base=16*weight_row(s/4,s%4,r);
    return base+4*piece+lane%4;
}
SP_HD constexpr unsigned bias(unsigned bslot,unsigned i) {
    unsigned s=bslot/4;
    return weight_row(s/4,s%4,(bslot%4)*2+i);
}
// X0 midstate counter order is (unit,row 0..15,K half 0..1).
// In the register layout one warp owns all 16 rows of a unit. Lanes
// 4r to 4r+3 take words from rows r and r+8 in a fixed K half.
SP_HD constexpr unsigned pack(unsigned block,unsigned piece) {
    const unsigned half=block&1, row=(block/2)%16;
    return block/32*256+half*128+(row%8)*16+(piece%4)*4+2*(piece/4)+row/8;
}
// In each warp both the writer's fixed-word stores and the reader's
// fixed-component loads map lanes bijectively onto all 32 word banks.
SP_HD constexpr unsigned sm(unsigned index) {
    unsigned d=(index>>5)&7;
    return index^d^((d&1)<<3);
}
}
#undef SP_HD
