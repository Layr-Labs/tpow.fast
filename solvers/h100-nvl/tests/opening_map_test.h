// Compile as a C++17 translation unit. Check all home classes
// including unknown identifiers, count overflow and cancellation.
#ifdef NDEBUG
#error "compile without NDEBUG"
#endif
#include "../schedule.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>
#include <numeric>
#include <random>

using namespace tpow_schedule;
using M=OpeningMap;
static_assert(TPOW_ENTRY_MAP==3);
constexpr unsigned blocks=132,miss=1u<<31;

template<bool Side>
static bool check(unsigned word,const unsigned* homes) {
    constexpr unsigned n=Side?6u:7u, split=Side?5u:4u, target=Side?2u:1u;
    unsigned first=0,unknown=0;
    for (unsigned i=0;i<n;++i) {
        first+=homes[i]==target;
        unknown+=homes[i]==0;
    }
    const bool valid=first==split && !unknown;
    unsigned roles=0,a=0,b=split;
    for (unsigned i=0;i<n;++i) {
        const unsigned prior=(i+n-2)%n;
        const unsigned expected=valid?(homes[i]==target?a++:b++):prior;
        unsigned r=M::role<Side>(word,i,prior);
        assert(expected==r && r<n && !(roles&(1u<<r)));
        roles|=1u<<r;
    }
    assert(roles==(1u<<n)-1u);
    return valid;
}

int main() {
    unsigned both=0,main_only=0,side_only=0,neither=0;
    std::array<unsigned,blocks> order;
    std::iota(order.begin(),order.end(),0);
    std::mt19937 rng(438);
    for (unsigned input=0;input<1594323u;++input) {
        unsigned homes[13],x=input;
        unsigned v=0;
        for (unsigned j=0;j<13;j++) {
            homes[j]=x%3;
            x/=3;
            v+=j<7?M::mark<false>(j,homes[j]):M::mark<true>(j-7,homes[j]);
        }
        assert(!x && !(v&0xf80000ffu));
        const unsigned prefix=input%blocks;
        assert(M::status(v+prefix)==prefix && M::status(v+blocks)==blocks);
        assert(M::status((v+prefix)|miss)>blocks);
        assert(M::status((v+blocks)|miss)!=blocks);
        bool a=check<false>(v+blocks,homes),b=check<true>(v+blocks,homes+7);
        if (a && b) both++;
        else if (a) main_only++;
        else if (b) side_only++;
        else neither++;
        if (input%29u==0u || (a&&b)) {
            std::shuffle(order.begin(),order.end(),rng);
            unsigned arrived=0,cancelled=0;
            for (unsigned j=0;j<blocks;j++) {
                const unsigned k=order[j];
                unsigned add=1;
                if (k<112 && k%16==0) add+=M::mark<false>(k/16,homes[k/16]);
                if (k>=120 && k%2==0) add+=M::mark<true>((k-120)/2,homes[7+(k-120)/2]);
                if (j==prefix) cancelled|=miss;
                arrived+=add;
                cancelled+=add;
                assert(M::status(arrived)==j+1);
                assert(M::status(cancelled)==(j+1u+(j>=prefix?miss:0)));
            }
            assert(arrived==v+blocks && cancelled==(arrived|miss));
        }
    }
    assert(both==35u*6u && main_only==35u*(729u-6u) && side_only==6u*(2187u-35u));
    std::printf("Opening placements, both %u main %u side %u fallback %u\n",
                both,main_only,side_only,neither);
}
