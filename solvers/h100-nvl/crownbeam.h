#pragma once
#include "schedule.cuh"
#include "wire_layout.h"
#include <stdint.h>

// Each DSM pair synthesizes one complete physical activation stripe.
// A persistent math group spans two successive 64-row slices. Each PRG
// group contributes three 128-block bursts, interleaved by cluster rank.
namespace crown {
constexpr unsigned rows=tpow_schedule::kActRows;
constexpr unsigned stripe_bytes=rows*4096;
constexpr unsigned xbytes=rows*64;
static_assert(rows==384 && tpow_schedule::kRows%rows==0);
#ifdef __CUDACC__
#define CROWN_HD __host__ __device__ __forceinline__
#else
#define CROWN_HD inline
#endif
CROWN_HD constexpr unsigned q(unsigned burst,unsigned col,unsigned tid){
    return 256*burst+128*col+tid;
}
CROWN_HD constexpr unsigned xaddr(unsigned block){
    unsigned a=block*32;
    return a^((a>>3)&48u);
}
CROWN_HD constexpr unsigned panel(unsigned col,unsigned n){
    return 4*(n/4)+2*col+(n/2)%2;
}
CROWN_HD constexpr unsigned output(unsigned col,unsigned n,unsigned slice,unsigned row,unsigned lane){
    return panel(col,n)*tpow_schedule::kActStride+slice*8192+
           wire::xvec<64>(row,4*(n&1)+lane);
}
#undef CROWN_HD
}
