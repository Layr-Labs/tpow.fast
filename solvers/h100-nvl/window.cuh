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
