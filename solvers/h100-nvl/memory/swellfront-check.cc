// g++ -std=c++17 -O3 memory/swellfront-check.cc -o check
#include "../wire_layout.h"
#include "../schedule.cuh"
#include <vector>
#include <cassert>
#include <cstdio>
using namespace tpow_schedule;

template<int M,int N>
void covers(std::vector<bool>& seen,unsigned first,unsigned n,unsigned steps) {
    for(unsigned b=first;b<first+n;b++) {
        Tile a=tile_at<M,N>(b,0,steps);
        unsigned resident[2]{}, xresident[2]{};
        for(unsigned i=0;i<steps;i++) {
            unsigned mask=0;
            auto tile=tile_at<M,N>(b,i,steps);
            unsigned idx=tile.row*16+tile.col;
            assert(!seen.at(idx)); seen[idx]=true;
            for(unsigned t=0;t<16;t++) {
                auto p=transfer<false>(tile,i,t).panel;
                unsigned x=act_offset_tile(p,tile.row),w=swellfront::w(p,tile.col);
                auto tx=transfer<false>(tile,i,t);
                auto head=transfer<true>(tile,i,t);
                assert(!(p&1) && p<32 && p==head.panel);
                mask|=3u<<p;
                if(!tx.w || !head.w) assert(i && w==resident[t%2]);
                if(!tx.x || !head.x) assert(i && x==xresident[t%2]);
                if(!head.x) assert(t==0);
                resident[t%2]=w; xresident[t%2]=x;
                assert(x+kActStride==act_offset_tile(p+1,tile.row));
                assert(w+kWBytes==swellfront::w(p+1,tile.col));
                if constexpr(M*N==16) {
                    auto j=transfer<true>(a,i%2,t).panel;
                    assert(x==i*swellfront::wave+(16*t+2*a.row)*kActStride);
                    assert(w==swellfront::w(j,a.col));
                }
                if(tile.row<steps*8) {
                    auto q=(i&1)?(t^14):t;
                    assert(x/(8*2*kXBytes)==16*i+t);
                    assert(w/(16*2*kWBytes)==q);
                }
            }
            assert(mask==~0u);
        }
    }
}
int main() {
    // Test the actual SW64 producer sites, including all 64-row embed
    // origins, then all 16-byte writes of the hidden matrix repacker.
    std::vector<bool> x(kRows*4096/16),w(4096*4096/16);
    for(unsigned r=0;r<kRows;r+=64) for(unsigned p=0;p<32;p++) {
        unsigned tile=r/192;
        auto base=act_offset(p,r);
        assert(base==act_offset_tile(p,tile)+(r%192)*128);
        for(unsigned g=0;g<64;g++) for(unsigned j=0;j<8;j++) {
            auto off=base+wire::xvec<64>(g,j);
            assert(!(off%16) && off<base+8192 && !x.at(off/16));x[off/16]=true;
        }
    }
    for(unsigned r=0;r<4096;r++) for(unsigned k=0;k<4096;k+=16) {
        auto off=wire::address<32>(r,k);
        auto b=swellfront::w(k>>7,r>>8);
        auto within=(k%128/32)*8192+(r%256)*32+k%32;
        assert(off==b+(within^((within>>3)&16)));
        assert(!(off%16) && !w.at(off/16)); w[off/16]=true;
    }
    for(unsigned s=8;s<=128;s+=8) for(int native=0;native<2;native++) {
        std::vector<bool> seen(s*132);
        if(native) covers<2,8>(seen,0,112,s); else covers<2,4>(seen,0,112,s);
        covers<2,4>(seen,112,8,s); covers<1,2>(seen,0,12,s);
        for(bool v:seen) assert(v);
    }
    std::printf("PASS %zu X vectors, %zu W vectors; both grids, all lengths, reflected pair walk and stripe bounds\n",x.size(),w.size());
}
