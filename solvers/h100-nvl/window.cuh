#pragma once
#include "schedule.cuh"
#ifdef __CUDACC__
#define SW_HD __host__ __device__ __forceinline__
#else
#define SW_HD inline
#endif

namespace window {
using namespace tpow_schedule;
static_assert(TPOW_BLOCK384 && TPOW_STATIONARY_W && TPOW_KREUSE &&
              TPOW_SIDE_TOPO==2 && kTilesPerBlock==128);
constexpr unsigned advance=8*192*4096;
template<unsigned N,bool Border=false>
struct Plan {
    static_assert(N==1 || N==4 || N==8);
    // N is the width of the two-row grid, except N=1 denotes a
    // single side pair. No run contains a change of weight column.
    static constexpr unsigned runs=N==1?4:1;
    static constexpr unsigned tiles=kTilesPerBlock/runs;
    static constexpr unsigned steps=tiles*16;
    static constexpr unsigned fans=N==1?2:N;
    static constexpr unsigned slices=N==1?1:4;
    static constexpr unsigned halves=2*slices/fans;
    SW_HD static constexpr Tile tile(unsigned block,unsigned run,unsigned it) {
        if constexpr (N==1 && Border)
            if(block<8) return {8*(run*tiles+it)+block,15,24,0,it==0,it!=0,false,true};
        if constexpr (N==1) return tile_at<1,2>(block,run*tiles+it);
        return tile_at<2,N>(block,it);
    }
    SW_HD static constexpr unsigned row_mask(unsigned block) {
        if constexpr (N==1 && Border)
            if(block<8) return 1u<<(block&1);
        return N==1 ? 3u : ((((1u<<(2*N))-1)/3)<<(block&1));
    }
    SW_HD static constexpr unsigned num(unsigned block) {
        return N==1?(block&1):((block/2)%N);
    }
    SW_HD static constexpr unsigned half(unsigned block) {
        return num(block)/slices;
    }
    SW_HD static constexpr unsigned lane(unsigned block) {
        return num(block)%slices;
    }
    SW_HD static constexpr unsigned plane(unsigned block) {
        return N==1?0:block&1;
    }
    // One register per warp lane holds the code for a pair of K
    // slabs. The side pair uses its high bits for a 32-row lookup.
    SW_HD static constexpr unsigned word(unsigned block,unsigned run,unsigned index) {
        const auto first=tile(block,run,0);
        unsigned panel=(first.phase+2*((index&15)^((index&16)?14:0)))&31;
        unsigned row=N==1?tile(block,run,index).row:first.row;
        unsigned x=act_offset_tile(N==1?0:panel,row);
        return x|((panel+plane(block))*16+first.col);
    }
    SW_HD static constexpr unsigned side_row(unsigned code) {
        // The eight rows in one span are 24 KiB apart.
        return ((code>>21)/3)*8 + ((code>>13)/3)%8;
    }
    SW_HD static constexpr unsigned weight(unsigned pair) {
        return (pair&511u)<<15;
    }
    SW_HD static constexpr unsigned input(unsigned pair,unsigned row,unsigned seq) {
        if constexpr(N==1)return (row&~511u)+((pair>>4)&31)*kActStride;
        return (pair&~511u)+(seq>>4)*advance;
    }
};
SW_HD constexpr bool fresh(unsigned seq) { return seq<16 || (seq&15)>=2; }
SW_HD constexpr unsigned credit(unsigned seq) {
    return 2*kXBytes+unsigned(fresh(seq))*65536+unsigned(!seq)*1024;
}
SW_HD constexpr unsigned projection() {
    return kStageBytes+kPanelBytes+16384;
}
// Invert a SW128 panel and reindex the virtual K coordinate of the RS
// instruction into output channels of the hidden accumulator.
SW_HD constexpr unsigned channel(unsigned idx) {
    unsigned tile=idx>>13, q=(idx>>12)&1, phys=idx&4095;
    unsigned n=phys>>7, o=((((phys>>4)&7)^(n&7))<<4)|(phys&15);
    unsigned kc=4*q+(o>>5), vk=o&31, m=vk&15, b=m&3;
    unsigned lc=(vk&16)+8*(b>>1)+2*(m>>2)+(b&1);
    return tile*256+kc*32+lc;
}
}
#undef SW_HD
