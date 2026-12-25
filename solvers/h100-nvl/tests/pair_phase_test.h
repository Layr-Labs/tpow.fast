// The gate for X1 covers an adjacent pair. The release in Y1
// protects the first ten K256 transfers before overlapping stores.
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

// The first layer of the closing half consumes the completed
// activation array. Only the second layer needs a prefix release.
static void closing() {
    using namespace tpow_schedule;
    static_assert(kY3Prefix==12);
    unsigned changed[2]{}, kept=0;
    for (unsigned l=0; l<2; ++l) {
        for (unsigned col=0; col<16; ++col) {
            unsigned w[2]{32u,32u}, old[20]{};
            for (unsigned it=0;it<39u*264u;++it) {
                unsigned seen=0, next[20]{};
                for (unsigned t=0;t<16;++t) {
                    Tile tile{0,col,0,0,!it,it!=0,false,true};
                    auto tx=l ? transfer<true>(tile,it,t) : transfer<false>(tile,it,t);
                    const unsigned orig=tx.panel^(l ? 30u : 0u);
                    const bool allow=!l || (4<=t && t<12);
                    unsigned p=allow ? four_phase(orig,col) : orig;
                    assert(p%2u==0 && p<32 && p/8==orig/8);
                    changed[l]+=p!=orig;
                    if (allow) {
                        unsigned groups=0;
                        for (unsigned c=0;c<16;c+=4) {
                            unsigned k=four_phase(orig,c);
                            assert(k/8==p/8);
                            groups|=1u<<((k>>1)&3u);
                        }
                        assert(groups==15u && p==four_phase(orig,col&12u));
                    }
                    if (tx.w) w[t&1u]=p;
                    else {
                        assert(t<2u && it && w[t&1u]==p);
                        ++kept;
                    }
                    if (l) {
                        if (t==0 || t==1 || t>=14) assert(p==orig);
                        unsigned pos=4u*(it&1u)+p/2u;
                        assert(pos<20u && !next[pos]);
                        assert(!old[pos] || old[pos]<=kY3Prefix);
                        next[pos]=t+1u;
                    }
                    assert(!(seen & (3u<<p)));
                    seen|=3u<<p;
                }
                assert(seen==UINT32_MAX);
                for (int i=0;i<20;++i) old[i]=next[i];
            }
        }
    }
    std::printf("Four-way phase, changed %u L3 and %u L4 steps, %u retained pairs OK\n",
                changed[0],changed[1],kept);
}

int main() {
    closing();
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
