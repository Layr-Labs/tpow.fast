#include "../bracepair.h"
#include "../schedule.cuh"
#include "../ballast.cuh"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace tpow_schedule;
int main() {
    static_assert(2*(ballast::slice_origin+256*ballast::product_max)<0x80000000u);
    unsigned dsm=0,l2=0;
    for(unsigned b=0;b<112;b+=16) for(unsigned it=0;it<128;it++) {
        unsigned owners[2][3]={};
        for(unsigned i=0;i<16;i++) {
            unsigned peer=bracepair::buddy(i);
            assert(peer<16 && peer!=i && bracepair::buddy(peer)==i);
            auto a=tile_at<2,8>(b+i,it), c=tile_at<2,8>(b+peer,it);
            assert(a.row==c.row && (a.col^c.col)==1);
            assert(transfer<true>(a,it,15).x);
            // All slot-1 A writers also wait for the destination CTA.
            for(unsigned g=0;g<3;g++) {
                bool src=bracepair::sender(i,g);
                assert(src!=bracepair::sender(peer,g));
                assert(8192*g==bracepair::slab(g) && bracepair::slab(g)+8192<=kXBytes);
                if(src) {dsm++; continue;}
                l2++;
                unsigned bits=3u<<(a.col&6);
                auto& seen=owners[i&1][g];assert(!(seen&bits));seen|=bits;
                for(unsigned w=0;w<4;w++) assert((a.row*12+4*g+w)*2048==a.row*24576+bracepair::slab(g)+w*2048);
            }
        }
        for(auto& r:owners) for(auto x:r) assert(x==255);
    }
    assert(dsm==l2 && dsm==21504);
    printf("PASS full main: %u peer + %u global transactions, all 8 summands per group\n",dsm,l2);
}
