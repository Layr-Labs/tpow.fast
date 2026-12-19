// Compile with g++ -O2 -std=c++17 memory/longsplice-check.cc from the solver root.
#include "../longsplice.h"
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <vector>
#include <cstdio>
using namespace tpow_schedule;
namespace ls=longsplice;

// Compare the packed addresses of all bytes with the two GMMA descriptors.
void packed_image() {
    std::vector<unsigned char> seen(ls::pitch);
    for(unsigned n=0;n<ls::width;n++) for(unsigned k=0;k<4096;k++) {
        unsigned addr=ls::address(n,k);
        assert(addr<seen.size() && !seen[addr]++);
        unsigned z=n%384, head=z<256?0:256;
        unsigned plane=(k%128)/32;
        unsigned col0=(n/384)*384;
        unsigned x=ls::origin(col0,k/128)+16*(plane*768+head*2);
        assert(addr==x+wire::panel_byte<32>(z-head,k%32));
        assert(ls::address(n,k&~15u)+(k&15)==addr);
    }
}

template<unsigned N> void page(unsigned steps) {
    std::vector<unsigned char> seen(1584*steps*4096/(64*128));
    auto cover=[&](unsigned r,unsigned c,unsigned m,unsigned n) {
        assert(!(r%64) && !(c%128) && r+m<=1584*steps && c+n<=4096);
        for(unsigned i=0;i<m;i+=64) for(unsigned j=0;j<n;j+=128)
            assert(!seen.at((r+i)/64*32+(c+j)/128)++);
    };
    uint64_t x=0,w=0;
    for(unsigned b=0;b<ls::blocks;b++) {
        unsigned image[3]={32,32,32}, signals=0;
        auto first=ls::tile(b,0);
        for(unsigned rank=0;rank<4*N;rank++) {
            unsigned other=b/(4*N)*(4*N)+rank;
            auto peer=ls::tile(other,0);
            assert(peer.rotation==first.rotation);
            const bool X=((N==4?0x1111u:0x11u)<<(b%4))>>rank&1;
            const bool W=(15u<<(4*(b/4%N)))>>rank&1;
            assert(X==(peer.row==first.row) && W==(peer.col==first.col));
            signals+=2*(X||W);
        }
        assert(signals==2*(N+3));
        for(unsigned i=0;i<steps;i++) {
            unsigned panels=0;
            auto t=ls::tile(b,i);
            cover(t.row,t.col,128,384);
            for(unsigned j=0;j<32;j++) {
                unsigned q=32*i+j,slot=q%3, k=ls::panel(t.rotation,q);
                if(ls::refill(q)) {image[slot]=k;w+=12288;}
                assert(image[slot]==k && k<32);
                panels|=1u<<k;
                x+=16384/N;
                assert(act_offset(k,t.row)+16383==act_offset(k,t.row+127)+127);
            }
            assert(panels==~0u);
        }
    }
    for(unsigned i=0;i<steps;i++) for(unsigned b=0;b<36;b++) {
        auto t=b<24?tile_at<2,4>(ls::mid_block(b),i,steps):tile_at<1,2>(b-24,i,steps);
        cover(t.row*192,t.col*256,192,256);
        for(unsigned k=0;k<16;k++) {
            auto tr=transfer<false>(t,i,k);
            if(tr.x) x+=2*kXBytes/(b<24?4:2);
            if(tr.w) w+=2*kWBytes/(b<24?2:1);
        }
    }
    for(auto a:seen) assert(a==1);
    if(steps==128) std::printf("Wide N=%u full non-head page X=%llu W=%llu KiB\n",N,
        (unsigned long long)x/1024,(unsigned long long)w/1024);
}
int main() {
    packed_image();
    for(unsigned steps=8;steps<=128;steps+=8) {page<4>(steps);page<2>(steps);}
    std::puts("PASS: all W bytes; tile coverage, multicast, contiguous X, panel reuse for all 16 lengths and both cluster sizes");
}
