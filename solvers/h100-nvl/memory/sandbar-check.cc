// c++ -O2 -std=c++17 memory/sandbar-check.cc -o /tmp/sandbar-check
#include "../schedule.cuh"
#include "../wire_layout.h"
#include "../sandbar.cuh"
#include <cassert>
#include <cstdio>
#include <vector>
int main(){
    using namespace sandbar;
    std::vector<unsigned> tag(input_bytes,~0u),seen(stripe);
    for(unsigned rank=0;rank<2;rank++) for(unsigned t=0;t<384;t++) {
        unsigned block=t*2+rank;
        for(unsigned b=0;b<32;b++) {
            unsigned dst=put(rank,t/128,t%128)+b/16*plane+b%16;
            assert(tag.at(dst)==~0u);
            tag[dst]=block*32+b;
        }
    }
    for(unsigned wg=0;wg<2;wg++) for(unsigned m=0;m<3;m++) for(unsigned tid=0;tid<128;tid++) {
        unsigned r=tid/32*16+tid%32/4, lane=tid%4, base=(wg*3+m)*64;
        for(unsigned k=0;k<2;k++) for(unsigned i=0;i<4;i++) for(unsigned u=0;u<4;u++) {
            // CuTe ALayout_64x32 has strides ((256,1,16),(64,8,1024)).
            unsigned a=lane*256+tid%32/4+tid/32*16+64*u+8*(i%2)+1024*(i/2);
            assert(tag.at(get(wg,m,r,lane,k,i)+u)==(base+a%64)*64+32*k+a/64);
        }
        for(unsigned col=0;col<2;col++) for(unsigned n=0;n<32;n++)
          for(unsigned i=0;i<2;i++) for(unsigned u=0;u<16;u++) {
            unsigned y=out(col,n,wg,m,r,lane)+512*i+u;
            unsigned logical=(2*(n/4)+col)*256+n%4*64+(u/2)*8+lane*2+u%2;
            unsigned idx=wire::packed(logical);
            unsigned row=base+r+8*i;
            unsigned x=tpow_schedule::act_offset_tile(idx/128,row/192)+(row%192/64)*8192;
            assert(y==x+wire::xvec<64>(row%64,idx%128/16)+idx%16);
            assert(++seen.at(y)==1);
            unsigned j=n*64+u/4*16+lane*4+u%4;
            assert((j/256*2+col)*256+((j&240)|((j&12)>>1)|((j&2)<<2)|(j&1))==logical);
          }
    }
    for(unsigned n:seen) assert(n==1);
    for(unsigned i=1;i<=128;i++) {
        unsigned mr=1584*8*i;
        assert(mr%rows==0 && size_t(mr)*4096==size_t(mr/rows)*stripe);
        for(unsigned pair=0;pair<66;pair++) {
            unsigned turns=0;
            for(unsigned t=pair;t<mr/rows;t+=66,turns++) assert((t-pair)/66==turns);
            if(pair<mr/rows) assert(turns==(mr/rows-pair+65)/66);
        }
    }
    printf("PASS %u RS input bytes, %u output and bias coordinates, 128 frame spans\n",input_bytes,stripe);
}
