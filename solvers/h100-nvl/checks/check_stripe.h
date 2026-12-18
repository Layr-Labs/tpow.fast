// Offline C++17 checker. Compile with -DCHECK_CUTE to also compare all
// three warp fragment layouts against CUTLASS.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../panels.h"
#include "../window.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <vector>
#ifdef CHECK_CUTE
#include <cute/tensor.hpp>
#include <cute/atom/mma_traits_sm80.hpp>
using MMA=cute::MMA_Traits<cute::SM80_16x8x32_S32S8S8S32_TN>;
#endif
namespace {
using namespace tpow_schedule;
using namespace strips;
constexpr unsigned D=4096;
static_assert(grid_units==kRows/16);
unsigned long long writes=0,walks=0,counters=0,signatures=0;
void mapping() {
    unsigned reverse[1024]{},filled[1024]{};
    for(unsigned u=0;u<4;++u) for(unsigned part=0;part<8;part++) {
        unsigned banks=0,banks2=0;
        for(unsigned i=0;i<32;i++){
            unsigned lane=u*32+i;
            unsigned dst=pack(lane,part);
            assert(dst<1024 && sm(dst)<1024);
            assert(!filled[sm(dst)]++);
            reverse[dst]=lane*8+part;
            banks|=1u<<(sm(dst)%32);
            unsigned r=4*(lane+128*(part/4))+part%4;
            banks2|=1u<<(sm(r)%32);
        }
        assert(banks==UINT32_MAX && banks2==UINT32_MAX);
    }
    std::vector<unsigned char> bw(65536),bb(D);
    for(unsigned z=0;z<128;z++)for(unsigned j=0;j<4;++j) {
        for(unsigned r=0;r<8;r++){
            unsigned dest=bias(z*16+j*4+r/2,r%2);
            assert(dest<D && !bb[dest]++);
            assert(wire::packed(dest)==32*z+(r/2)*8+2*j+r%2);
        }
        for(unsigned lane=0;lane<32;lane++){
            unsigned g=lane/4,t=lane%4;
            for(unsigned piece=0;piece<4;piece++){
                unsigned wa=word((z*4+j)*32+lane,piece);
                assert(wa<65536 && !bw[wa]++);
                assert(wa%16==4*piece+t);
                assert(wire::packed(wa/16)==32*z+(g/2)*8+j*2+g%2);
            }
        }
    }
    for(unsigned lane=0;lane<32;++lane){
        unsigned g=lane/4,t=lane%4;
        for(unsigned unit=0;unit<4;unit++)for(unsigned h=0;h<2;h++){
            for(unsigned i=0;i<16;i++){
                unsigned row=g+(i/4%2)*8,k=t*4+(i/8)*16+i%4;
                unsigned loc=unit*256+h*128+4*lane+i/4;
                assert(reverse[loc]*4+i%4==unit*1024+row*64+h*32+k);
#ifdef CHECK_CUTE
                assert(unsigned(MMA::ALayout{}(lane,i))==row+16*k);
                if(i<8)assert(unsigned(MMA::BLayout{}(lane,i))==g+8*(4*t+16*(i/4)+i%4));
                if(i<4)assert(unsigned(MMA::CLayout{}(lane,i))==g+8*(i/2)+16*(2*t+i%2));
#endif
                ++signatures;
            }
        }
    }
    for(unsigned h=0;h<3;h++) for(unsigned u=0;u<grid_units;u++)
        for(unsigned lane=0;lane<32;lane++) for(unsigned off=0;off<8;off++) {
            unsigned q=h*grid_units*32+u*32+lane;
            unsigned p=pack(q,off);
            assert(p/256==q/32 && p<3*grid_units*256);
            constexpr uint64_t limit=uint64_t{1}<<59;
            uint64_t start=limit-4*grid_units;
            uint64_t id=start*32+grid_units*32+q;
            assert(id==(start+uint64_t(1+h)*grid_units+u)*32+lane);
            if(h==2 && u==grid_units-1 && lane==31) assert(id==UINT64_MAX);
            ++counters;
        }
}
template<unsigned N>void route(unsigned begin,unsigned count) {
    using Q=window::Plan<N>;
    for(unsigned b=begin;b<begin+count;b++)for(unsigned run=0;run<Q::runs;run++){
        unsigned table[32]{};
        for(unsigned l=0;l<32;l++)table[l]=Q::word(b,run,l);
        for(unsigned it=0;it<Q::tiles;it++){
            auto actual=N==1?tile_at<1,2>(b,run*32+it):tile_at<2,N>(b,it);
            for(unsigned lane=0;lane<32;lane++) {
                unsigned tag=table[N==1?it:lane];
                unsigned r=N==1?Q::side_row(tag):Q::tile(b,run,it).row;
                assert(r==actual.row && r<1056 && (tag&15)==actual.col);
                assert(r*12+11<grid_units);
                for(unsigned t=(N==4);t<16;t+=2) {
                    unsigned z=(tag&15)*8+t/2;
                    assert(z<128 && z==8*actual.col+t/2);
                    ++walks;
                }
            }
        }
    }
}
void store() {
    std::vector<unsigned char> seen(1536*4096);
    for(unsigned tile=0;tile<8;++tile) for(unsigned warp=0;warp<12;warp++)
    for(unsigned l=0;l<32;l++) for(unsigned z=0;z<128;z++) {
        unsigned r=warp%4*16+l/4;
        unsigned dst=act_offset_tile(z/4,tile)+8192*(warp/4)+wire::xvec<64>(r,(z%4)*2+l%4/2)+(l&1)*8;
        for(unsigned j=0;j<4;j++) for(unsigned i=0;i<4;i++) {
            unsigned y=192*tile+16*warp+l/4+8*(i/2);
            unsigned out=dst+2*j+i%2+512*(i/2);
            assert(out<seen.size()&&!seen[out]++);
            unsigned logical=weight_row(z,j,l%4*2+i%2);
            unsigned phys=(logical/64)*64+((logical%8)/2)*16+((logical/8)%8)*2+logical%2;
            unsigned byte=(phys/128*1536+y/64*64)*128+(phys%128/64)*4096+(y%64)*64+phys%64;
            assert(out==(byte^((byte>>3)&48)));
            ++writes;
        }
    }
    for(auto v:seen)assert(v==1);
}
}
int main() {
    mapping();
    route<8>(0,112);route<4>(0,112);
    route<4>(112,8);route<1>(0,12);
    store();
    printf("PASS %llu fragment locations, %llu X word offsets, %llu stripe positions, %llu stores\n",signatures,counters,walks,writes);
}
