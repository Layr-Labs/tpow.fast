// g++ -std=c++17 -O3 memory/lodestar-check.cc -o check
#include "../schedule.cuh"
#include "../lodestar.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace tpow_schedule;

int main() {
    std::vector<bool> w(4096*4096/16);
    for(unsigned r=0;r<4096;r++) for(unsigned k=0;k<4096;k+=16) {
        unsigned off=wire::address<32>(r,k), within=(k%128/32)*8192+(r%256)*32+k%32;
        assert(off==((k/256*16+r/256)*2+k%256/128)*32768+(within^((within>>3)&16)));
        assert(!(off%16) && !w.at(off/16));w[off/16]=true;
    }
    for(unsigned s=0;s<2;s++) {
        unsigned credits=0,calls=0;
        for(unsigned i=0;i<16;i++) {
            lodestar::Origin p{i,s};
            unsigned releases=0;
            for(unsigned j=0;j<16;j++) {
                assert(p.reads(j)==((j>>1)==(i>>1) || (p.horizontal() && j%2==i%2)));
                releases+=p.reads(j);
            }
            assert(releases==p.readers());credits+=releases;
            calls+=1+p.horizontal();
            assert(p.wbytes()+p.horizontal()*lodestar::xbytes==38*1024);
            assert(!((p.wbytes()|p.woff())&127));
        }
        assert(credits==88 && calls==24);
        for(unsigned reader=0;reader<16;reader++) for(bool reuse : {false,true}) {
            unsigned cnt=0;
            std::vector<bool> slot(kStageBytes/16);
            auto publish=[&](unsigned off,unsigned bytes) {
                assert(!(bytes%16||off%16));cnt+=bytes;
                for(unsigned j=off;j<off+bytes;j+=16) {
                    assert(!slot.at(j/16)); slot[j/16]=true;
                }
            };
            for(unsigned src=0;src<16;src++) {
                lodestar::Origin p{src,s};
                if(p.horizontal() && (reader%2==src%2)) {
                    assert(p.xpanel()<2 && p.xoff()+lodestar::xbytes<=kXBytes);
                    assert(p.xdst()==p.xpanel()*(kXBytes+2*kWBytes)+p.xoff());
                    publish(p.xdst(),lodestar::xbytes);
                }
                if(!reuse && (src>>1)==(reader>>1)) publish(kXBytes+p.woff(),p.wbytes());
            }
            assert(cnt==(reuse?2*kXBytes:kStageBytes));
            for(unsigned off=0;off<kStageBytes;off+=16) assert(slot[off/16]==(!reuse||off<kXBytes||off>=lodestar::second));
        }
        std::printf("slot %u: %u credits, %u bulk calls, all 16 readers covered\n",s,credits,calls);
    }
    // Stage 1: h uses X0; W5 copies use X1. No write can overlap W.
    static_assert(12*2048==kXBytes && 3*8192==kXBytes);
    static_assert(2*kXBytes+2*kWBytes==kStageBytes);
    static_assert(lodestar::second+kXBytes==kStageBytes);
    for(unsigned b=0;b<112;++b) {
        int resident[2]={-1,-1};
        for(unsigned it=0;it<128;++it) {
            auto tile=tile_at<2,8>(b,it); unsigned lanes=0;
            for(unsigned t=0;t<16;++t) {
                auto panel=transfer<false>(tile,it,t).panel;
                assert(panel%2==0 && panel<32);
                assert(wire::wbase(tile.col,panel)+kWBytes==wire::wbase(tile.col,panel+1));
                if(it && t<2) assert(unsigned(resident[t])==panel);
                resident[t&1]=panel;
                lanes|=3u<<panel;
            }
            assert(lanes==~0u);
        }
    }
    puts("PASS paired W image, exact stage coverage on refill and reuse, and reverse release incidence");
}
