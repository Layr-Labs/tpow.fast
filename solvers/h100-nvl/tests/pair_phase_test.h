// The gate for X1 covers an adjacent pair. The release in Y1
// protects the first ten K256 transfers before overlapping stores.
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

int main() {
    using namespace tpow_schedule;
    unsigned hits=0, kept=0;
    for (unsigned col=0; col<16; ++col) {
        unsigned w[2]{32u,32u}, old[22]{};
        for (unsigned it=0; it<39u*264u; ++it) {
            unsigned odd=it&1u, x1[16], pub[16];
            for (unsigned chunk=0; chunk<4; ++chunk) {
                for (unsigned writer=0; writer<2; ++writer) {
                    for (unsigned j=0; j<2; ++j) {
                        unsigned q=4*chunk+2*writer+j;
                        x1[q]=4*(odd ? 3-chunk : chunk)+2*writer+j;
                        pub[q]=2*chunk+(writer^odd);
                    }
                }
            }
            unsigned seen=0, next[22]{};
            for (unsigned t=0; t<16; ++t) {
                Tile tile{0,col,0,0,!it,it!=0,false,true};
                auto tx=transfer<false>(tile,it,t);
                unsigned origin=pair_phase(odd ? 28u : 0u, col);
                unsigned p=origin^(t*2);
                assert(p==pair_phase(tx.panel,col));
                assert(!(p&1u) && p<32 && p/4==tx.panel/4);
                assert(p==pair_phase(tx.panel,col&~3u));
                assert((p^2u)==pair_phase(tx.panel,col^4u));
                unsigned pair=p/2u, xp=pair^(odd ? 12u : 0u);
                assert(x1[xp]==pair && pub[xp]==t/2u);
                assert((xp<8u)==(t<8u));
                if (tx.w) w[t&1u]=p;
                else {
                    assert(it && t<2u && w[t&1u]==p);
                    ++kept;
                }
                unsigned at=6*(1-odd)+pair;
                assert(at<22u && !next[at]);
                if (old[at]) assert(old[at]<=10u);
                next[at]=t+1u;
                assert(!(seen & (3u<<p)));
                seen|=3u<<p;
                ++hits;
            }
            assert(seen==UINT32_MAX);
            for (int i=0; i<22; ++i) old[i]=next[i];
        }
    }
    std::printf("K256 phase, %u transfers and %u retained pairs OK\n",hits,kept);
}
