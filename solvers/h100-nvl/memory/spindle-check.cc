// g++ -std=c++17 -O3 memory/spindle-check.cc -o check
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace tpow_schedule;

int main() {
    std::vector<bool> w(4096*4096/16);
    for(unsigned r=0;r<4096;r++) for(unsigned k=0;k<4096;k+=16) {
        unsigned off=wire::address<32>(r,k), within=(k%128/32)*8192+(r%256)*32+k%32;
        assert(off==wire::weight_pair(r/256,k/128)+(k%256/128)*32768+(within^((within>>3)&16)));
        assert(!(off%16) && !w.at(off/16));w[off/16]=true;
    }
    for(unsigned s=0;s<2;s++) {
        unsigned credits=0,calls=0;
        for(unsigned i=0;i<16;i++) {
            Spindle p{i,s};
            unsigned releases=0;
            for(unsigned j=0;j<16;j++) {
                assert(p.needs(j)==((j>>1)==(i>>1) || (p.row_owner() && j%2==i%2)));
                releases+=p.needs(j);
            }
            assert(releases==p.readers());credits+=releases;
            calls+=1+p.row_owner();
            assert(p.bytes()+p.row_owner()*kXBytes<=44*1024);
            assert(!((p.bytes()|p.start())&127));
        }
        assert(credits==60 && calls==20);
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
                Spindle p{src,s};
                if(p.row_owner() && (reader%2==src%2)) publish(p.half()*kXBytes,kXBytes);
                if(!reuse && (src>>1)==(reader>>1)) publish(2*kXBytes+p.start(),p.bytes());
            }
            assert(cnt==(reuse?2*kXBytes:kStageBytes));
            for(unsigned off=0;off<kStageBytes;off+=16) assert(slot[off/16]==(!reuse||off<2*kXBytes));
        }
        std::printf("slot %u: %u credits, %u bulk calls, all 16 readers covered\n",s,credits,calls);
    }
    // Stage 1: h uses X0; W5 copies use X1. No write can overlap W.
    static_assert(12*2048==kXBytes && 3*8192==kXBytes);
    static_assert(2*kXBytes+2*kWBytes==kStageBytes);
    puts("PASS paired W image, exact stage coverage on refill and reuse, and reverse release incidence");
}
