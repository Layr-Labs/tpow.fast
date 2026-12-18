#pragma once
#include "schedule.cuh"
#include "wire_layout.h"
#ifdef __CUDACC__
#define SHOAL_HD __host__ __device__ __forceinline__
#else
#define SHOAL_HD inline
#endif

namespace shoal {
using namespace tpow_schedule;
using U=unsigned;
constexpr U prefix_tiles=160;
constexpr U prefix_rows=192*prefix_tiles;
constexpr U prefix_bytes=prefix_rows*4096;
constexpr U shape=192*64;
constexpr U visits=64, mainrows=visits*7*2*192;
static_assert(prefix_rows+mainrows==kRows && mainrows*2%256==0);
static_assert(kTilesPerBlock==128 && kMainBlocks==112 && kMidBlocks==8 && kSideBlocks==12);
constexpr U slots=6;
static_assert(slots==5 || slots==6);
constexpr U saved=13-2*slots; // one or three K64s fit in memory
constexpr U kib=1024;
constexpr U extra=220*kib;
constexpr U ready=extra+6144,empty=ready+16,boot=empty+16,input=boot+8;
constexpr U smem=input+16;
constexpr U x0at=208*kib,xst=96*kib;
static_assert(smem<=227*1024);
SHOAL_HD constexpr U row(U bid,U visit) {
    return prefix_tiles+14*visit+2*(bid/16)+bid%2;
}
SHOAL_HD constexpr U col(U bid,U turn) {
    return ((bid>>1)&7)+8*turn;
}
SHOAL_HD constexpr U index_k(U turn,U k) {return turn?31u-k:k;}
SHOAL_HD constexpr U next_rank(U rank,U turn) {return (rank+(turn?14:2))&15;}
SHOAL_HD constexpr U panel(U bid,U turn,U k) {
    U i=index_k(turn,k);
    return ((bid-(i/4)*2)&14)+(i&1)+((i&2)*8);
}
SHOAL_HD constexpr U a(U layer,U turn,U k) {
    U u=index_k(turn,k);
    return layer==1 ? saved*shape+(u%slots)*kXBytes : (u%6)*kXBytes;
}
SHOAL_HD constexpr bool send(U k) {return k<28;}
SHOAL_HD constexpr U w(U layer,U k) {return (layer==1?156:144)*kib+(k&1)*kWBytes;}
SHOAL_HD constexpr U sw64(U p) {return p^((p>>3)&48u);}
SHOAL_HD constexpr U offset(U t,U g,U i) {
    U r=(t/32)*16+((t%32)/4)+8*i;
    return g*shape+sw64(64*r+16*(t%4));
}
SHOAL_HD constexpr U index(U g,U i) {return (g*kRows+prefix_rows)*2+i;}
SHOAL_HD constexpr Tile residual(U width,U bid,U it) {
    if(width==4)
        return {2*(it%64)+(bid&1),((bid>>1)&3)+(it/64)*4,24,it/64,it%64==0,it%64!=0,false,false};
    if(bid<8)
        return {it,8+bid,24,0,it==0,it!=0,false,true};
    U run=it/32,u=it%32;
    return {128+((run&1)?31-u:u),4*run+bid-8,0,run&1,u==0,u!=0,u==0&&it!=0,true};
}
}
#undef SHOAL_HD
