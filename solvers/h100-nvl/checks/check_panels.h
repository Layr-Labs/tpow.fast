// Validate the 192-channel weight layout, full column coverage on the short
// edge, store addresses and the four independent 64-by-192 accumulators.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../geometry.cuh"
#include "../window.cuh"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>
#ifdef CHECK_CUTE
#include <cute/tensor.hpp>
#include <cute/atom/mma_traits_sm90_gmma.hpp>
using MMA=cute::MMA_Traits<cute::SM90_64x192x32_S32S8S8_SS_TN_SATURATE>;
#endif
namespace {
using namespace tpow_schedule;
namespace v=weft;
using Edge=window::Plan<1,true>;
constexpr unsigned D=4096;
unsigned long long addresses=0, stores=0, panels=0, side=0, short_cells=0;
unsigned serial(unsigned k){return k/64*64+(k/8%8)*2+(k/2%4)*16+(k&1);}
void check_pack(){
    std::vector<unsigned char> seen(v::plane*32);
    for(unsigned n=0;n<3840;++n)for(unsigned k=0;k<D;k+=16) {
        unsigned dest=v::waddress(n,k);
        assert(!(dest%16) && dest+16<=seen.size());
        for(unsigned j=0;j<16;++j){
            auto a=k+j;
            assert(!seen[dest+j]++);
            unsigned channel=(k&~63u)+2*(k/16%4)+(j/2)*8+j%2;
            assert(wire::logical(a)==channel && serial(channel)==a);
            unsigned raw=(a/128*20+n/192)*24576;
            unsigned sm=wire::mma_step<32,192>(a/32%4)*16+(n%192)*32+a%32;
            unsigned decoded=raw+(sm^((sm>>3)&16));
            assert(decoded==dest+j);++addresses;
        }
    }
    for(unsigned char x:seen)assert(x==1);
}
void check_store(){
    // Two neighboring 192-channel tiles alternate between the bottom
    // and top halves of their first 128-channel output panel.
    std::vector<unsigned char> seen(1536*D);
    for(unsigned rr=0;rr<6;++rr)for(unsigned cc=0;cc<20;++cc)
    for(unsigned tid=0;tid<512;++tid)for(unsigned a=0;a<96;++a){
        unsigned r=tid/32*16+(tid%32)/4,lane=tid%4;
        unsigned row=r+(a/2%2)*8;
        unsigned n=(a/4)*8+lane*2+a%2;
#ifdef CHECK_CUTE
        assert(unsigned(MMA::CLayout{}(tid%128,a))==row%64+n*64);
#endif
        unsigned chan=cc*192+a/32*64;
        unsigned byte=a%32/4*2+(a&1);
        unsigned out=act_offset(chan/128,rr*256+(r&~63u))+
                     wire::xvec<64>(r%64,((chan>>6)&1)*4+lane)+a/2%2*512+byte;
        unsigned logical=cc*192+n, k=serial(logical);
        unsigned plain=(k/128*24+4*rr+row/64)*8192+(k/64%2)*4096+(row%64)*64+k%64;
        assert(out==(plain^((plain>>3)&48)));
        assert(out<seen.size() && !seen[out]++);++stores;
    }
    for(unsigned i=0;i<seen.size();++i)assert(seen[i]==unsigned(i<1536*3840));
}
void check_short(){
    for(unsigned length=8;length<=128;length+=8){
        std::vector<unsigned char> used(132*length);
        for(unsigned block=0;block<132;++block)for(unsigned t=0;t<length;++t){
            auto a=block<120?tile_at<2,4>(block,t,length):tile_at<1,2>(block-120,t,length);
            assert(a.col<16 && a.row*16<used.size());
            assert(!used[a.row*16+a.col]++);
            for(unsigned p=0;p<32;++p){
                unsigned want=act_offset(p,a.row*192);
                assert(act_offset_tile(p,a.row)==want);
                assert(want+24576-1==act_offset(p,a.row*192+191)+127);
                assert(want+24576<=kRows*D);++panels;
            }
            ++short_cells;
        }
        for(auto x:used)assert(x==1);
    }
}
void check_edge(){
    bool seen[1056][16]{};
    for(unsigned b=0;b<12;++b)for(unsigned u=0;u<4;++u)for(unsigned it=0;it<32;++it){
        auto t=Edge::tile(b,u,it);
        auto other=Edge::tile(b^1,u,it);
        assert((t.row==other.row)==(b>=8));
        assert((t.col==other.col)==(b<8));
        assert(Edge::row_mask(b)==(b<8?1u<<(b&1):3u));
        unsigned row=b<8 ? 256*u+8*it+b : 1024+(u%2?31-it:it);
        unsigned col=b<8 ? 15 : u*4+b-8;
        assert(t.row==row && t.col==col && !seen[row][col]);
        seen[row][col]=true;
        unsigned record=Edge::word(b,u,it);
        assert((record&15)==col && Edge::side_row(record)==row);
        for(unsigned k=0;k<16;++k) {
            unsigned seq=it*16+k;
            unsigned pair=Edge::word(b,u,seq%32);
            unsigned slab=(2*(k^(it%2*14))+(b<8?24:0))%32;
            assert(Edge::input(pair,record,seq)==act_offset(slab,row*192));
            assert(Edge::weight(pair)==slab*524288+col*32768);
            if(!window::fresh(seq)){
                unsigned earlier=Edge::word(b,u,(seq-2)%32);
                assert(Edge::weight(earlier)==Edge::weight(pair));
            }
            ++side;
        }
    }
    for(unsigned r=0;r<1056;++r)for(unsigned c=0;c<16;++c)assert(seen[r][c]==(c==15 || r>=1024));
}
}
int main(){
    check_pack();check_store();check_short();check_edge();
    std::printf("PASS %llu packed bytes, %llu fragment positions, %llu short grid cells, %llu panels, %llu border stages\n",
                addresses,stores,short_cells,panels,side);
}
