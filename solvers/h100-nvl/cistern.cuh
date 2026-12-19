#pragma once
#include "schedule.cuh"

// L2 -> L3: each cluster owns an entire 4096-channel strip, not
// just the left or right half of a strip. Only the active strip lives
// in the reservoir. All row indices below are in units of 192 rows.
namespace cistern {
#ifdef __CUDACC__
#define TWIN_HD __device__ __host__ __forceinline__
#else
#define TWIN_HD inline
#endif
using namespace tpow_schedule;
static_assert(kMainBlocks==112 && kMidBlocks==8 && kSideBlocks==12);
constexpr unsigned live_rows = 7*2 + 2 + 6;
struct Turn {
    unsigned row, slot, col, face;
    bool consume, first;
    TWIN_HD constexpr Tile tile() const {
        // Two bias banks alternate. Adjacent faces read the same X row,
        // so the final two K256 slots can be retained (but never the W).
        return {input(), col, (slot/2*8)&31, face&1, true, false, !first, !consume};
    }
    TWIN_HD constexpr unsigned input() const { return consume ? slot : row; }
    TWIN_HD constexpr unsigned output() const { return consume ? row : slot; }
};

template<unsigned M, unsigned N>
TWIN_HD constexpr Turn turn(unsigned id, unsigned it, unsigned steps) {
    static_assert((M==2 && (N==8 || N==4)) || (M==1 && N==2));
    constexpr unsigned width=16/N;
    unsigned group=id/(M*N), r=id%M, c=id/M%N;
    // id is the absolute rank within the main + mid grids. The portable
    // grid halves each main octet's width and doubles its cluster count.
    unsigned origin = M==1 ? steps*15/2 + group*(steps/8) : group*(steps*N/8);
    unsigned slot = M==1 ? 30+group : group*M+r;
    unsigned face = it % width;
    return {origin + it/(2*width)*M + r, slot, face*N+c, face,
            bool(it & width), face==0};
}
// On the split main grid, 15 clusters of 8 and 6 of 2 need 36 slots.
constexpr unsigned portable_rows = 15*2 + 6;
#undef TWIN_HD
} // namespace cistern
