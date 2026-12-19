#pragma once
#include "schedule.cuh"

// A full pair of adjacent iterations owns a 384 by 4096 rectangle.
// The 8-column banks alternate in reflected order; a tile either turns
// along N (live X) or starts a fresh pair (live W), never both.
namespace spantwin {
#ifdef __CUDACC__
#define TWIN_FN __host__ __device__ __forceinline__
#else
#define TWIN_FN inline
#endif
using namespace tpow_schedule;
// Eight publishers of X on the same row and the other W publisher.
TWIN_FN constexpr unsigned peer(unsigned rank, unsigned lane) {
    return lane<8 ? (2*lane+(rank&1)) : (rank^1);
}
TWIN_FN constexpr Tile main_tile(unsigned b, unsigned i) {
    static_assert(kMainBlocks==7*16 && kTilesPerBlock==128 && kMidBlocks==8 && kSideBlocks==12);
    const unsigned strip=b/16;
    const unsigned face=(i^(i>>1))&1;
    return {14*(i>>1)+2*strip+(b&1),8*face+((b>>1)&7),8*(strip&3),face,
            i<2, i!=0 && !(i&1), bool(i&1),bool(i&1)};
}
TWIN_FN constexpr Tile tile(unsigned b, unsigned i) {
    if (b<kMainBlocks) return main_tile(b,i);
    if (b<128) {
        // Middle and four fixed pairs sweep 64 double rows twice, with
        // only one column change. Keep the two bias tables disjoint.
        const unsigned r=b<120 ? (b&1) : (b-120)/4;
        const unsigned n=b<120 ? (b-112)/2 : 4+(b&3);
        return {896+2*(i&63)+r,8*(i>>6)+n,24,i>>6,!(i&63),bool(i&63),false,bool(i>>6)};
    }
    return tile_at<1,2>(b-120,i);
}
#undef TWIN_FN
}
