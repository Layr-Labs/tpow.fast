#pragma once
// The first half of retired stage one hosts three disjoint WG mailboxes.
// Cluster ranks interleave two rows. A stripe never crosses a WG boundary.
namespace rankfold {
#ifdef __CUDACC__
#define RF_HD __host__ __device__
#else
#define RF_HD
#endif
RF_HD constexpr unsigned partner(unsigned rank, unsigned lane) {
    return rank ^ (2*(lane+1));
}
RF_HD constexpr unsigned offset(unsigned wg, unsigned owner) {
    return wg*8192 + (owner>>1)*1024;
}
constexpr bool valid() {
    for(unsigned rank=0;rank<16;rank++) {
        unsigned peers=1u<<rank;
        for(unsigned lane=0;lane<7;lane++) {
            unsigned p=partner(rank,lane);
            if(p>=16 || (p&1)!=(rank&1) || partner(p,lane)!=rank) return false;
            peers|=1u<<p;
        }
        if(peers!=(0x5555u<<(rank&1))) return false;
    }
    return offset(2,15)+1024==24576;
}
static_assert(valid());
#undef RF_HD
}
