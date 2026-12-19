#pragma once
// Swellfront: joint layer wavefront. All ranks visit the same K256 pair
// at a given step. In X the odd waves are stored in time order too.
#ifdef __CUDACC__
#define SWELL_HD __host__ __device__
#else
#define SWELL_HD
#endif
namespace swellfront {
constexpr unsigned slab=192*128, wave=8*32*slab;
SWELL_HD constexpr unsigned panel(unsigned turn,unsigned step) {
    return 2*(step^((turn&1)*14));
}
SWELL_HD constexpr unsigned x(unsigned p,unsigned tile) {
    unsigned turn=tile/8;
    return turn*wave+(((p^panel(turn,0))/2)*16+2*(tile%8)+p%2)*slab;
}
// Pin each output column's 64 KiB packet inside a single 1 MiB K stripe.
SWELL_HD constexpr unsigned w(unsigned p,unsigned col) {
    return ((p/2*16+col)*2+p%2)*32768;
}
}
#undef SWELL_HD
