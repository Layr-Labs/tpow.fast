#pragma once
#include "schedule.cuh"
#include "wire_layout.h"
#ifdef __CUDACC__
#define GRID_HD __host__ __device__ __forceinline__
#else
#define GRID_HD inline
#endif
namespace weft {
using namespace tpow_schedule;
constexpr unsigned xbytes=256*128, wbytes=192*128;
constexpr unsigned plane=20*wbytes, spacing=1536u*4096;
static_assert(xbytes+wbytes==kPanelBytes && kActRows==1536 && kRows==132*1536);
struct Position {unsigned row,col;};
GRID_HD constexpr unsigned blockrow(unsigned block) {
    return (block<96 ? block/32 : (block-96)/8)*2+(block&1);
}
GRID_HD constexpr unsigned column(unsigned block) {
    return block<96?(block/2)%16:16+(block/2)%4;
}
GRID_HD constexpr Position tile(unsigned block,unsigned it) {
    return {it*1536+blockrow(block)*256,column(block)*192};
}
GRID_HD constexpr unsigned rotate(unsigned block) {
    return (blockrow(block)>>1)*10;
}
GRID_HD constexpr unsigned word(unsigned block,unsigned lane) {
    unsigned pair=(rotate(block)+2*((lane&15)^((lane&16)?14:0)))&31;
    unsigned xs=pair*kActStride+blockrow(block)*xbytes;
    unsigned ws=(pair+(block&1))*20+column(block);
    return xs|ws;
}
GRID_HD constexpr unsigned input(unsigned code,unsigned seq) {
    return (code&~1023u)+(seq/16)*spacing;
}
GRID_HD constexpr unsigned weight(unsigned code) {
    return (code&1023u)*wbytes;
}
GRID_HD constexpr bool fresh(unsigned seq) {
    return seq<16 || seq%16>=2;
}
GRID_HD constexpr unsigned credit(unsigned seq) {
    return 2*xbytes + (fresh(seq)?2*wbytes:0) + (seq==0?768:0);
}
GRID_HD constexpr unsigned waddress(unsigned row,unsigned packedK) {
    constexpr unsigned width=TPOW_W_SWIZZLE;
    unsigned k=packedK%128;
    unsigned x=(k/width)*192*width+row%192*width+k%width;
    return (packedK/128)*plane+(row/192)*wbytes+(x^((x>>3)&(width-16)));
}
template<unsigned C>
struct Distribution {
    static_assert(C==8 || C==16);
    GRID_HD static constexpr unsigned fan(unsigned b) {
        return C==8 || b>=96?4:8;
    }
    GRID_HD static constexpr unsigned mask(unsigned b) {
        unsigned rank=b%C, first=rank/(2*fan(b))*(2*fan(b));
        return ((fan(b)==4?0x55u:0x5555u)<<(first+(b&1)));
    }
    GRID_HD static constexpr unsigned start(unsigned b) {
        return (b&fan(b))?1:0;
    }
    GRID_HD static constexpr unsigned length(unsigned b) {
        return fan(b)==8?8192:16384;
    }
    GRID_HD static constexpr unsigned which(unsigned b) {
        return ((b/2)*length(b))&32767u;
    }
    GRID_HD static constexpr bool peer(unsigned b,unsigned lane) {
        return lane<C && (((mask(b)>>lane)&1)!=0 || (b%C)/2==lane/2);
    }
};
}
#undef GRID_HD
