// Reconstruct every multicast at every destination across a complete
// page. Compare against the independent lane-serial Ballastbank route.
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
using namespace tpow_schedule;
int main() {
    unsigned published=0, received=0, arms=0;
    for(unsigned first=0;first<kMainBlocks;first+=16) {
        unsigned retained[16][2][2]{};
        for(unsigned it=0;it<kTilesPerBlock;it++) for(unsigned t=0;t<16;t++) {
            unsigned debt[16]{},coverage[16]{};
            for(unsigned src=0;src<16;src++) for(unsigned l=0;l<32;l++) {
                if(l/2!=owner(it,t) || (it && t<2 && l%2)) continue;
                const auto p=packet(first+src,l);
                ++published;
                arms+=!(l&1);
                for(unsigned r=0;r<16;r++) if(p.mask&(1<<r)) {
                    auto tile=tile_at<2,8>(first+r,it);
                    auto a=transfer<true>(tile,it,t);
                    auto address=p.src+it*p.stride;
                    unsigned bit;
                    if(l&1) {
                        unsigned k=src%2;
                        assert(a.w && p.bytes==kWBytes && address==((a.panel+k)*4096+tile.col*256)*128);
                        assert(p.dst==(t%2)*kStageBytes+k*kPanelBytes+kXBytes);
                        retained[r][t%2][k]=address;
                        bit=8+k;
                    } else {
                        unsigned k=src/8,off=src/2%4*(kXBytes/4);
                        assert(a.x && p.bytes==kXBytes/4 && address==act_offset(a.panel+k,tile.row*192)+off);
                        assert(p.dst==(t%2)*kStageBytes+k*kPanelBytes+off);
                        bit=src/2;
                    }
                    assert(!(coverage[r]&(1<<bit)));
                    coverage[r]|=1<<bit;
                    debt[r]+=p.bytes;
                    ++received;
                }
            }
            for(unsigned r=0;r<16;r++) {
                auto tile=tile_at<2,8>(first+r,it);
                auto a=transfer<false>(tile,it,t);
                assert(coverage[r]==(a.w?1023u:255u));
                assert(debt[r]==a.bytes-(a.bias?kBiasBytes:0));
                for(unsigned k=0;k<2;k++) assert(retained[r][t%2][k]==((a.panel+k)*4096+tile.col*256)*128);
            }
        }
    }
    assert(arms==112*128*16);
    printf("PASS %u arms, %u publications, %u receives\n",arms,published,received);
}
