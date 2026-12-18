#pragma once
#include "wire_layout.h"
#ifdef __CUDACC__
#define SLIP_HD __host__ __device__ __forceinline__
#else
#define SLIP_HD inline
#endif
namespace slip {
using U=unsigned;
constexpr U size=1088,sw=224*1024+256,smem=sw+1280+size;
static_assert(size==512+512+64 && sw%256==0 && smem<=227*1024);
SLIP_HD constexpr U source(U i) {
    // Lane l stores eight consecutive bytes across two stages.
    // Physical 8*l+4*stage+2*pair+element becomes the next X stripe.
    return wire::logical((i&~31u)+((i&6)*4)+(i&24)/4+(i&1));
}
SLIP_HD constexpr U address(U vec) {
    U p=((vec/4%16)*2+(vec&1))*16;
    return vec/64*size+((vec&2)?(512+p):(p^((p>>3)&16)));
}
SLIP_HD constexpr U bid(U i){return i/16*size+1024+(i&15)*4;}
SLIP_HD constexpr U pack(U block,U piece) {
    U half=block&1,row=(block/2)%16;
    return block/32*256+half*128+(row%8)*16+(piece%4)*4+2*(piece/4)+row/8;
}
SLIP_HD constexpr U sm(U index) {
    U d=(index>>5)&7;
    return index^d^((d&1)<<3);
}
}
#undef SLIP_HD
namespace slip {
constexpr U units=12672, chunk=4*units;
constexpr U grids(U n) {return (n+units-1)/units;}
// In eight runs both arms have equal index sums. Within the four
// consecutive pairs each arm appears first twice, canceling a linear
// trend in the mean time difference.
constexpr bool alt(U i){return bool((0x69u>>(i&7))&1u);}
}
