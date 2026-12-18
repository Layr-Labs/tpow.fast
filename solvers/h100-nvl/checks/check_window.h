// Full-grid offline check for the paired stage lookahead.
// Enumerate the addressed 2 KiB sectors, the source tile and the
// weight that must still occupy the selected slot at each turn.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../window.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
namespace {
using namespace tpow_schedule;
namespace v=window;
constexpr unsigned rows=kRows/192;
unsigned written[rows][3][16]{};
unsigned long long outputs=0,total=0,stages=0,deliveries=0,retained=0;
template<unsigned N>
void cluster(unsigned first) {
    using Q=v::Plan<N>;
    constexpr unsigned C=N*2;
    static_assert(Q::runs*Q::tiles==128 && Q::steps==Q::tiles*16);
    unsigned saved[C][2][2]{},ordinary[2]{};
    for(unsigned run=0;run<Q::runs;++run) {
        unsigned used[C]{};
        for(unsigned p=0;p<Q::steps;++p) {
            unsigned t=p%16,it=p/16,global=run*Q::tiles+it;
            bool reuse=it>0 && t<2;
            assert(v::fresh(p)!=reuse);
            assert(((t/2)&1)==(ordinary[p%2]++&1));
            unsigned receive[C]{},mask[C][2]{},wm[C]{},group[C]{};
            for(unsigned b=0;b<C;++b) {
                unsigned block=first+b;
                auto tile=N==1?tile_at<1,2>(block,global):tile_at<2,N>(block,global);
                auto direct=Q::tile(block,run,it);
                assert(tile.row==direct.row && tile.col==direct.col);
                assert(tile.col==Q::tile(block,run,0).col);
                unsigned k=(tile.phase+2*(t^((global&1)?14:0)))&31;
                unsigned pair=Q::word(block,run,p%32);
                unsigned row=Q::word(block,run,it%32);
                assert((pair&15)==tile.col);
                if constexpr(N==1) assert(Q::side_row(row)==tile.row && (row&15)==tile.col);
                unsigned x=Q::input(pair,row,p);
                assert(x==act_offset(k,tile.row*192));
                assert(Q::plane(block)==(N==1?0:b%2));
                assert(Q::weight(pair)==(k+Q::plane(block))*524288+tile.col*32768);
                assert(Q::row_mask(block)==(N==1?3u:(((1u<<C)-1)/3<<(b%2))));
                if(!t) used[b]=0;
                assert(!(used[b]&(3u<<k))); used[b]|=3u<<k;
                if(t==15) {
                    assert(used[b]==UINT32_MAX);
                    for(unsigned g=0;g<3;++g) {
                        assert(++written[tile.row][g][tile.col]==1);
                        ++outputs;
                    }
                }
                if(!p) receive[b]+=1024;
                {
                    unsigned bytes=kXBytes/Q::slices;
                    unsigned off=Q::lane(block)*bytes;
                    assert(bytes%2048==0 && off%2048==0 && off+bytes<=24576);
                    for(unsigned a=0;a<Q::halves;++a) {
                        unsigned j=Q::half(block)+a;
                        assert(j<2);
                        unsigned src=x+j*kActStride+off;
                        assert(src==act_offset(k+j,192*tile.row)+off);
                        assert(src+bytes<=kRows*4096 && !(src&15));
                        unsigned bits=((1u<<(bytes/2048))-1)<<(off/2048);
                        for(unsigned d=0;d<C;++d) if((Q::row_mask(block)>>d)&1) {
                            assert(!(mask[d][j]&bits));mask[d][j]|=bits;
                            assert(Q::tile(first+d,run,it).row==tile.row);
                            group[d]|=1u<<b;
                            receive[d]+=bytes;
                            ++deliveries;
                        }
                    }
                }
                for(unsigned a=0;a<(N==1?2u:1u);++a) {
                    unsigned h=a+Q::plane(block),w=Q::weight(pair)+a*524288;
                    assert(h<2 && w+32768<=4096*4096 && !(w&32767));
                    for(unsigned d=0;d<C;++d) if(N==1?d==b:d/2==b/2) {
                        assert(tile.col==Q::tile(first+d,run,it).col);
                        assert(!(wm[d]&(1u<<h)));wm[d]|=1u<<h;
                        auto& prior=saved[d][t%2][h];
                        if(reuse) {assert(prior==w);++retained;}
                        else {prior=w; receive[d]+=32768;}
                    }
                }
            }
            for(unsigned d=0;d<C;++d) {
                assert(mask[d][0]==4095 && mask[d][1]==4095 && wm[d]==3);
                assert(group[d]==Q::row_mask(first+d));
                assert(receive[d]==v::credit(p));
                ++stages;
                total+=receive[d];
            }
        }
    }
    assert(ordinary[0]==1024 && ordinary[1]==1024);
}
void grid(bool large) {
    std::memset(written,0,sizeof(written));
    if(large) for(unsigned b=0;b<112;b+=16)cluster<8>(b);
    else for(unsigned b=0;b<112;b+=8)cluster<4>(b);
    cluster<4>(112);
    for(unsigned b=0;b<12;b+=2) cluster<1>(b);
    for(auto& row:written)for(auto& group:row)for(auto n:group)assert(n==1);
}
}
int main() {
    grid(true);grid(false);
    assert(outputs==2*132*3*128 && retained==2*(120u*127+12*124)*4);
    std::printf("PASS %llu stages, %llu X deliveries, %llu W slabs kept, %llu outputs, %llu bytes\n",
                stages,deliveries,retained,outputs,total);
}
