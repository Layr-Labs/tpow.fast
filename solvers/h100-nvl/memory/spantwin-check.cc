#include "../spantwin.cuh"
#include "../ballast.cuh"
#include <cassert>
#include <cstdio>
using namespace tpow_schedule;
int main() {
    static_assert(2*(ballast::slice_origin + 256*ballast::product_max) < 0x80000000u);
    static_assert(2*8*ballast::slice_origin == ballast::projection_origin);
    // Byte numbers selected in forward and inverse PRMT, excluding
    // the unused high byte of each 24-bit partial.
    constexpr unsigned pack[]={0x4210,0x5421,0x6542};
    unsigned packed[12];
    for(unsigned j=0;j<12;++j) {
        unsigned at=4*(j/4)+((pack[j/4]>>(4*(j%4)))&7);
        assert(at%4!=3);
        packed[j]=at;
    }
    constexpr unsigned inverse[]={0x210,0x543,0x432,0x321};
    for(unsigned i=0;i<4;++i) for(unsigned j=0;j<3;++j) {
        unsigned idx=4*(i>1?i-1:0)+((inverse[i]>>(4*j))&7);
        assert(idx<12 && packed[idx]==4*i+j);
    }
    for(unsigned rank=0;rank<16;++rank) {
        unsigned mask=0;
        for(unsigned lane=0;lane<9;++lane) {
            auto dst=spantwin::peer(rank,lane);
            assert(dst<16 && !(mask&(1u<<dst)));
            mask|=1u<<dst;
        }
        assert(mask==((0x5555u<<(rank&1))|(3u<<(rank&14))));
    }
    unsigned char seen[1056][16]{}, reduced[1056]{};
    unsigned n=0,nred=0,xnew=0,wnew=0;
    for(unsigned b=0;b<132;++b) {
        unsigned weights[2]={},inputs[2]={},bias[2]={};
        unsigned sum=0, row=0;
        for(unsigned i=0;i<128;++i) {
            const auto a=spantwin::tile(b,i);
            assert(a.row<1056 && a.col<16 && a.bank<2 && !seen[a.row][a.col]++);
            ++n;
            if(a.load_bias) bias[a.bank]=a.col+1;
            assert(bias[a.bank]==a.col+1);
            if(b<112 && (i&1)) {assert(row==a.row && sum==(1u<<(a.col^8)));}
            else {assert(sum==0);row=a.row;}
            sum|=1u<<a.col;
            if(b>=112 || (i&1)) {sum=0; ++reduced[row]; ++nred;}
            unsigned mask=0;
            for(unsigned t=0;t<16;++t) {
                auto tx=transfer<true>(a,i,t);unsigned slot=t%2;
                assert(tx.panel<=30 && !(tx.panel&1) && !(mask&(3u<<tx.panel)));
                mask|=3u<<tx.panel;
                const auto xkey=act_offset_tile(tx.panel,a.row)+1;
                const auto wkey=tx.panel*16+a.col+1;
                if(tx.x) {inputs[slot]=xkey; if (b<112)++xnew;}
                if(tx.w) {weights[slot]=wkey; if (b<112)++wnew;}
                assert(weights[slot]==wkey && inputs[slot]==xkey);
                // Panel-one A is destroyed by W5; panel-zero A can
                // be used for partials, but not on a first half.
                if(t==15) inputs[slot]=0;
                if(b<112) assert(tx.panel==transfer<true>(spantwin::tile(b,0),i&1,t).panel);
                unsigned width=b<112?16:b<120?8:2, m=b<120?2:1;
                for(unsigned q=b/width*width;q<b/width*width+width;++q) {
                    auto r=spantwin::tile(q,i);auto rt=transfer<true>(r,i,t);
                    if(q%m==b%m) assert(rt.x==tx.x && r.row==a.row && rt.panel==tx.panel);
                    if(q/m==b/m) assert(rt.w==tx.w && r.col==a.col && rt.panel==tx.panel);
                }
            }
            assert(mask==~0u);
        }
        assert(sum==0);
    }
    for(unsigned row=0;row<1056;++row) {
        assert(reduced[row]==(row<896?8:16));
        for(auto x:seen[row]) assert(x==1);
    }
    assert(n==16896 && nred==9728 && xnew==112*(2048-64) && wnew==112*(2048-126));
    std::printf("PASS: %u L4 tiles, %u L5 sends per group, %u X and %u W requests, reuse and multicast coverage\n",n,nred,xnew,wnew);
}
