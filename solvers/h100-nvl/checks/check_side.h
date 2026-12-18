// Check that the row and column derived from a shuffled side word
// agree with the uncompressed geometry. Track the number of waited
// phases, independently of the relative speed of the three groups.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../window.cuh"
#include <cassert>
#include <cstdio>
namespace {
namespace v=window;
using Q=v::Plan<1>;
using namespace tpow_schedule;
unsigned long long checks=0,fast=0,completions=0;
void side(unsigned b) {
    unsigned gen[2]{},waited[3][2]{};
    for(unsigned run=0;run<4;++run) {
        unsigned tab[32]{};
        for(unsigned lane=0;lane<32;++lane) tab[lane]=Q::word(b,run,lane);
        for(unsigned seq=0;seq<512;++seq) {
            unsigned row=seq/16,slot=seq%2,t=seq%16;
            unsigned expectedRow=b<8?8*(32*run+row)+6+b/4:1024+((run&1)?31-row:row);
            unsigned expectedCol=b<8?12+b%4:4*run+b-8;
            unsigned seed=tab[seq%32],rec=tab[row];
            assert(Q::side_row(rec)==expectedRow);
            assert((rec&15)==expectedCol && (seed&15)==expectedCol);
            unsigned init=Q::input(seed,rec,seq);
            unsigned k=((b<8?24u:0u)+2*(t^((row%2)*14)))%32;
            assert(init==act_offset(k,expectedRow*192));
            assert(Q::weight(seed)==(k*16+expectedCol)*32768);
            assert((gen[slot]&1)==((t>>1)&1));
            for(unsigned w=0;w<3;++w) {
                assert(waited[w][slot]++==gen[slot]); ++completions;
            }
            ++gen[slot];++checks;
        }
    }
    assert(gen[0]==1024 && gen[1]==1024);
}
template<unsigned N> void schedule(){
    using T=v::Plan<N>;
    unsigned next=0;
    for(unsigned run=0;run<T::runs;++run) {
        auto issue=[&](unsigned seq) {
            if(seq>=T::steps)return;
            assert(run*T::steps+seq==next++);
        };
        issue(0);issue(1);
        for(unsigned it=0;it<T::tiles;++it) {
            assert(next==run*T::steps+16*it+2);
            for(unsigned t=0;t<16;++t) {
                if(t)issue(16*it+t+1);
                unsigned k=run*T::steps+16*it+t;
                assert(next==k+1+unsigned(16*it+t+1<T::steps));
            }
            issue(16*it+17);
            if(it+1<T::tiles)++fast;
        }
    }
    assert(next==2048);
}
}
int main(){
    for(unsigned b=0;b<12;++b)side(b);
    schedule<8>();schedule<4>();schedule<1>();assert(fast==378);
    std::printf("PASS %llu side words, %llu boundary posts, %llu regular waits\n",
                checks,fast,completions);
}
