// Build: g++ -std=c++17 -O2 memory/tripier-check.cc -o /tmp/tripier-check
#include "../tripier.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>
#include <vector>
using namespace tpow_schedule;
namespace {
Tile tile(unsigned b,unsigned i,unsigned steps,bool native) {
    if (b < 112 && native) return tripier::step(tripier::start(b/16,tripier::port(b)),i);
    if (b < 120) return tile_at<2,4>(b,i,steps);
    return tile_at<1,2>(b-120,i,steps);
}
void packets() {
    for(unsigned b=0;b<112;b++) {
        const auto p=tripier::port(b);
        auto here=tile(b,0,128,true);
        std::array<unsigned,112> written{};
        unsigned origin=0;
        for(unsigned j=b&~15u;j<(b&~15u)+16;j++) {
            auto q=tripier::port(j);
            auto other=tile(j,0,128,true);
            assert(other.phase==here.phase);
            for(bool x:{true,false}) {
                auto req=x ? tripier::xsend(q) : tripier::wsend(q);
                if(j==b) origin+=req.bytes;
                bool receive=(req.mask>>(b%16))&1;
                assert(receive==bool(((x?p.xm:p.wm)>>(j%16))&1));
                assert(receive==(x?other.row==here.row:other.col==here.col));
                if(!receive) continue;
                assert((req.dst|req.src|req.bytes)%1024==0 && req.bytes>0);
                for(unsigned k=0;k<req.bytes;k+=1024){
                    unsigned dst=req.dst+k,half=dst/kPanelBytes,pos=dst%kPanelBytes;
                    assert(half<2 && (pos<kXBytes)==x);
                    assert(req.src+k==(x?half*kActStride+pos:half*4096*128+pos-kXBytes));
                    assert(++written.at(dst/1024)==1);
                }
            }
        }
        assert(std::count(written.begin(),written.end(),1u)==112);
        assert(origin<=(b<96?36:38)*1024);
    }
}
void cover(bool native,unsigned steps,bool head) {
    const unsigned rows=132*steps/16;
    std::vector<int> counts(rows*16);
    for(unsigned b=0;b<132;b++) {
        unsigned w[2]={~0u,~0u},x[2]={~0u,~0u},bias[2]={~0u,~0u};
        for(unsigned it=0;it<steps;it++) {
            auto a=tile(b,it,steps,native);
            assert(a.row<rows && a.col<16 && ++counts.at(a.row*16+a.col)==1);
            unsigned panels=0;
            if(a.load_bias)bias[a.bank]=a.col;
            assert(bias[a.bank]==a.col);
            for(unsigned t=0;t<16;t++) {
                auto tx=head?transfer<true>(a,it,t):transfer<false>(a,it,t);
                unsigned slot=t%2,wi=a.col*32+tx.panel,xi=a.row*32+tx.panel;
                if(tx.w)w[slot]=wi;
                if(tx.x)x[slot]=xi;
                assert(w[slot]==wi && x[slot]==xi);
                assert(tx.panel<=30 && tx.panel%2==0);
                panels|=3u<<tx.panel;
                if(native && b<112) {
                    assert(tx.x && tx.w==(!it||t>=2));
                    assert(act_offset_tile(tx.panel+1,a.row)+kXBytes<=kRows*4096u);
                }
            }
            if(head)x[1]=~0u;
            assert(panels==~0u);
        }
    }
    assert(std::count(counts.begin(),counts.end(),1)==int(rows*16));
}
}
int main(){
    packets();
    for(unsigned n=8;n<=128;n+=8)for(bool native:{true,false})for(bool head:{true,false})cover(native,n,head);
    puts("Tripier: all 112 multicast routes and 64 grid/epilogue cases passed");
}
