#pragma once
// Clew: one 56 KiB packet at a time in the main product. Each rank
// publishes both operands for ONE half: opposite rows supply opposite
// weight halves, and colors alternate along each activation row.
namespace clew {
#ifdef __CUDACC__
#define CLEW_FN __host__ __device__
#else
#define CLEW_FN
#endif
CLEW_FN constexpr unsigned half(unsigned rank) { return (rank^(rank>>1))&1; }
CLEW_FN constexpr unsigned slice(unsigned rank) { return rank>>2; }
CLEW_FN constexpr unsigned xmask(unsigned rank) { return 0x5555u<<(rank&1); }
CLEW_FN constexpr unsigned wmask(unsigned rank) { return 3u<<(rank&14); }
CLEW_FN constexpr bool release(unsigned from,unsigned to,unsigned slot) {
    return half(to)==(slot&1) && (((xmask(to)|wmask(to))>>from)&1);
}
#undef CLEW_FN
}
