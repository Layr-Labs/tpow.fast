// c++ -std=c++17 -O2 memory/crownbeam-check.cc -o /tmp/crownbeam-check
#include "../crownbeam.h"
#include <array>
#include <cassert>
#include <cstdio>
#include <vector>
int main(){
    using namespace crown;
    using namespace tpow_schedule;
    std::array<int, xbytes> x{};
    std::vector<int> y(stripe_bytes);
    for(unsigned col=0;col<2;++col){
        for(unsigned j=0;j<3;++j)for(unsigned t=0;t<128;++t){
            unsigned block=q(j,col,t);
            for(unsigned b=0;b<32;++b){
                unsigned off=xaddr(block)^b;
                unsigned linear=block*32+b;
                assert(off==(linear^((linear>>3)&48)) && ++x.at(off)==1);
            }
        }
        for(unsigned k=0;k<64;++k)for(unsigned group=0;group<3;++group) {
            unsigned slice=2*group+(k&1),n=k/2;
            unsigned col0=(n/4*2+col)*256+(n%4)*64;
            for(unsigned t=0;t<128;++t)for(unsigned i=0;i<2;++i){
                unsigned r=t/32*16+t%32/4, lane=t%4;
                unsigned o=output(col,n,slice,r,lane)+512*i;
                for(unsigned j=0;j<16;++j){
                    unsigned cached=n*64+j/4*16+lane*4+j%4;
                    unsigned bias=(cached/256*2+col)*256+((cached&240)|((cached&12)>>1)|((cached&2)<<2)|(cached&1));
                    unsigned chan=col0+(j/2)*8+2*lane+j%2;
                    unsigned pk=wire::packed(chan);
                    assert(chan==bias && wire::logical(pk)==chan);
                    unsigned row=slice*64+r+8*i;
                    unsigned ref=act_offset(pk/128,row&~63)+wire::xvec<64>(row%64,pk%128/16)+pk%16;
                    assert(ref==o+j && ++y.at(o+j)==1);
                }
            }
        }
    }
    for(int v:x) assert(v==1);
    for(int v:y) assert(v==1);
    for(unsigned pages=1;pages<=8;pages++)for(unsigned steps=8;steps<=128;steps+=8){
        unsigned total=(pages-1)*kRows+1584*steps;
        assert(total%rows==0);
        std::vector<int> counts(total/rows);
        for(unsigned pair=0;pair<66;++pair){
            int epochs=0;
            for(unsigned m=pair;m<total/rows;m+=66){
                ++epochs;
                assert(++counts.at(m)==1);
                size_t row=m*rows;
                assert(size_t(m)*stripe_bytes==row/kRows*4096*kRows+act_offset(0,row%kRows));
                assert(size_t(m+1)*stripe_bytes<=size_t(total)*4096);
            }
            int releases=0;
            if(pair<total/rows) for(unsigned e=0;;++e){
                ++releases;
                if(pair+66*e>=total/rows) break;
            }
            assert(releases==epochs+(epochs!=0));
        }
        for(int v:counts) assert(v==1);
    }
    puts("Crownbeam: 24576 input bytes, 1572864 output bytes, bias order and 128 frame lengths passed");
}
