#pragma once
#include "schedule.cuh"
#include <stdint.h>

// A cyclic six-cluster cover of the first 6 x 16 cells of each wave.
// A physical cluster is still 16 blocks. Each rank participates in two
// intersecting multicasts, one in each direction, but not a rectangle.
namespace tripier {
using namespace tpow_schedule;
struct Port {
    uint16_t xm,wm;                // destination ranks, including self
    uint8_t row, column;           // in group, before rotation
    uint8_t xbegin,xlen;           // KiB in concatenated panel coordinates
    uint8_t wbegin,wlen;
};
constexpr Port make(unsigned rank) {
    if(rank>=16) {                  // seventh cluster: ordinary pair x octet
        const unsigned r=rank&1,c=(rank-16)/2;
        return {uint16_t(0x5555u<<r),uint16_t(3u<<(2*c)),uint8_t(r),uint8_t(c),
                uint8_t(c*6),6,uint8_t(r*32),32};
    }
    constexpr uint8_t cuts[]={0,12,24,40,44, 0,24,4,28,20,44, 0,12,24,28,44};
    constexpr uint8_t lens[]={12,12,16,4,4, 4,4,16,16,4,4, 12,12,4,16,4};
    const unsigned r=rank<5?0:rank<11?1:2;
    const unsigned c=rank-(r==0?0:r==1?5:11);
    // 0..3 are triples. Pair 4 spans ranks 4,9; pair 5 spans 10,15.
    const unsigned col=c+(rank==15);
    const unsigned xm=r==0?31:r==1?63<<5:31<<11;
    const unsigned wm=col<4?(0x821u<<col):col==4?0x210u:0x8400u;
    // A pair sends one full W half per rank. In a triple one rank
    // sends a full half while the other two divide the second half.
    const unsigned full=col==2?2:col==3?0:1;
    const unsigned wlen=col>=4 || r==full?32:16;
    const unsigned begin=col>=4?(rank==4||rank==10?0:32):
                         r==full?0:32+16*(r-(r>full));
    return {uint16_t(xm),uint16_t(wm),uint8_t(r),uint8_t(col),
            cuts[rank],lens[rank],uint8_t(begin),uint8_t(wlen)};
}
struct Table {
    Port entries[32]{};
    constexpr Table(){ for(unsigned i=0;i<32;++i) entries[i]=make(i); }
};
#ifdef __CUDACC__
static __device__ __constant__ Table ports{};
#define PIER_HD __host__ __device__ __forceinline__
#else
static constexpr Table ports{};
#define PIER_HD inline
#endif
#ifdef __CUDACC__
__device__ __forceinline__
#else
inline
#endif
Port port(unsigned block) { return ports.entries[(block&15)+(block>=96?16:0)]; }
PIER_HD Tile start(unsigned g, Port p) {
    if(g==6) return {6u+p.row,p.column,24,0,true,false,false,false};
    const unsigned row=(g+p.row)%6;
    // Opposite triples are disjoint; every second edge of the six-cycle
    // is a matching. Thus each of the last four columns is also complete.
    const unsigned col=p.column<4?4*(g%3)+p.column:12+2*(p.column-4)+(g&1);
    return {row,col,2*(16*g/6),0,true,false,false,true};
}
PIER_HD Tile step(Tile first,unsigned it) {
    first.row+=8*it;
    first.load_bias=it==0;
    first.reuse_w=it!=0;
    return first;
}
struct Send { unsigned src,dst,bytes,mask; };
PIER_HD Send xsend(Port p) {
    const unsigned half=p.xbegin/24, within=(p.xbegin%24)*1024;
    return {half*kActStride+within,half*kPanelBytes+within,p.xlen*1024u,p.xm};
}
PIER_HD Send wsend(Port p) {
    const unsigned half=p.wbegin/32, within=(p.wbegin%32)*1024;
    return {half*4096*128+within,half*kPanelBytes+kXBytes+within,p.wlen*1024u,p.wm};
}
#undef PIER_HD
}
