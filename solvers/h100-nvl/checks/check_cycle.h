// Standalone host check. Build with c++ -std=c++17 -O2 -x c++ checks/check_cycle.h
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../panel_cycle.cuh"
#include <cassert>
#include <cstdio>
#include <vector>

namespace {
using namespace tpow_schedule;
namespace pc = panel_cycle;
unsigned long long checks = 0, copies = 0, retained = 0;

template<unsigned N, bool Head>
void check_regular(unsigned first, unsigned count, unsigned steps, std::vector<unsigned>& cells) {
    for (unsigned group=first; group<first+count; group+=2*N) {
        unsigned table[2*N][32];
        unsigned resident[2*N][2]{};
        for (unsigned rank=0; rank<2*N; ++rank)
            for (unsigned lane=0; lane<32; ++lane)
                table[rank][lane] = pc::entry<N>(group+rank,lane);
        for (unsigned it=0; it<steps; ++it) {
            for (unsigned rank=0; rank<2*N; ++rank) {
                const auto tile = tile_at<2,N>(group+rank,it,steps);
                assert(++cells.at(tile.row*16+tile.col)==1);
            }
            for (unsigned t=0; t<16; ++t) {
                unsigned got[2*N]{}, segments[2*N]{};
                for (unsigned rank=0; rank<2*N; ++rank) {
                    const unsigned bid=group+rank, c=rank/2, r=rank%2;
                    const auto tile = tile_at<2,N>(bid,it,steps);
                    const auto ref = transfer<Head>(tile,it,t);
                    const auto i = pc::index(it,t);
                    assert(i<32);
                    const unsigned entry=table[rank][i];
                    const unsigned x=pc::x_byte(entry,it), w=pc::w_byte(entry);
                    assert(ref.x && ref.w==pc::load_weight(it,t) && ref.bias==pc::load_bias(it,t));
                    assert(ref.bytes==pc::credit(it,t) && tile.bank==0 && tile.col==(bid/2)%16);
                    assert(w==((ref.panel+r)*4096+tile.col*256)*128);
                    assert(w+32768<=4096*4096);
                    if (ref.w) resident[rank][t%2]=w;
                    else { assert(resident[rank][t%2]==w); ++retained; }
                    if (ref.bias) got[rank]+=1024;
                    for (unsigned j=0; j<8/N; ++j) {
                        const unsigned id=c+j*N, half=id/4, off=(id%4)*6144;
                        assert(x+j*kActStride==act_offset(ref.panel+half,tile.row*192)+off);
                        assert(x+j*kActStride+6144<=steps*1584*4096);
                        assert(pc::x_dest<N>(bid)+j*kPanelBytes==half*kPanelBytes+off);
                        for (unsigned peer=0; peer<2*N; ++peer) {
                            const bool send=(pc::x_mask<N>(bid)>>peer)&1;
                            assert(send==(peer%2==r));
                            if (send) {
                                assert(!(segments[peer]&(1u<<id)));
                                segments[peer]|=1u<<id;
                                got[peer]+=6144;
                            }
                        }
                        ++copies;
                    }
                    if (ref.w) {
                        assert(pc::w_dest(bid)==r*kPanelBytes+24576);
                        for (unsigned peer=0; peer<2*N; ++peer) {
                            const bool send=(pc::w_mask<N>(bid)>>peer)&1;
                            assert(send==(peer/2==c));
                            if (send) {
                                assert(!(segments[peer]&(256u<<r)));
                                segments[peer]|=256u<<r;
                                got[peer]+=32768;
                            }
                        }
                        ++copies;
                    }
                    ++checks;
                }
                for (unsigned peer=0; peer<2*N; ++peer) {
                    assert(got[peer]==pc::credit(it,t));
                    assert(segments[peer]==(pc::load_weight(it,t)?1023u:255u));
                }
            }
        }
    }
}
template<unsigned N,bool Head>
void check_grid(unsigned steps) {
    std::vector<unsigned> cells(steps*132);
    check_regular<N,Head>(0,112,steps,cells);
    check_regular<4,Head>(112,8,steps,cells);
    for (unsigned b=0; b<12; ++b)
        for (unsigned i=0; i<steps; ++i) {
            auto tile=tile_at<1,2>(b,i,steps);
            assert(++cells.at(tile.row*16+tile.col)==1);
        }
    for (auto v:cells) assert(v==1);
}
}
int main() {
    for (unsigned s=8; s<=128; s+=8) {
        check_grid<4,false>(s); check_grid<8,false>(s);
        check_grid<4,true>(s); check_grid<8,true>(s);
    }
    std::printf("PASS %llu stage checks, %llu multicast requests, %llu retained weight checks\n",
                checks,copies,retained);
}
