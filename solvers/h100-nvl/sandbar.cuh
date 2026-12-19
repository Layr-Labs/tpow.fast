#pragma once
#include <stdint.h>

// One pair of blocks consumes a whole 384-row stripe. Each rank
// contributes one K32 half of each row to both copies of the input.
#ifdef __CUDACC__
#define SAND_HD __host__ __device__
#else
#define SAND_HD
#endif
namespace sandbar {
constexpr unsigned rows=384, plane=rows*16, input_bytes=4*plane;
constexpr unsigned stripe=rows*4096;
static_assert(tpow_schedule::kRows%rows==0 && 1584*8%rows==0);
static_assert(tpow_schedule::kActRows==rows && TPOW_X_SWIZZLE==64);
// 4 planes of 384 contiguous uint4s. Read one word per lane,
// four lanes per row. Subgroup order is identical to GMMA RS A.
SAND_HD constexpr unsigned put(unsigned half,unsigned burst,unsigned tid) {
    return 2*half*plane+(burst*128+tid)*16;
}
SAND_HD constexpr unsigned get(unsigned wg,unsigned bank,unsigned r,unsigned lane,unsigned k,unsigned i) {
    return (2*k+i/2)*plane+((wg*3+bank)*64+r+(i%2)*8)*16+lane*4;
}
SAND_HD constexpr unsigned out(unsigned col,unsigned n,unsigned wg,unsigned bank,unsigned r,unsigned lane) {
    const unsigned panel=(n/4*2+col)*2+(n/2)%2;
    return panel*tpow_schedule::kActStride+(wg*3+bank)*8192+wire::xvec<64>(r,lane)+(n%2)*4096;
}
}
#undef SAND_HD
