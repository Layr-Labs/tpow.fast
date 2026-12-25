// Host replay for the Y3 ring stored in spare sectors of the X3 map.
#ifdef NDEBUG
#error Run the model with assertions
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdio>
#include <array>
using namespace tpow_schedule;
using B = ClosingBands;
constexpr unsigned stride = 16u * (2u<<20) / 128u;
constexpr unsigned count = kLayerK*264u;
static_assert(kY3Overlap==12u && ClosingRing::slots==1);
constexpr Tile regular = {0,0,0,0,false,true,false,true};

static void sectors(unsigned first) {
    // Enumerate all row groups, panel indices and both strip parities
    // of Y2 at page zero. The same set is occupied on all six planes.
    int owner[512]{};
    for (unsigned s=0; s<2; ++s) for (unsigned r=0; r<4; ++r)
        for (unsigned p=0; p<32; ++p) {
            unsigned off = ((p&1u)<<7u) + ((p&2u)<<5u) + ((p>>2u)<<8u) +
                           (r<<11u) + (s<<13u);
            const unsigned h = first ^ __builtin_parity(off & (0xaa000u>>7u));
            const unsigned sector = off/32u+h;
            assert(sector<512 && !owner[sector]);
            owner[sector] = -1;
        }
    for (unsigned i=0; i<B::count; ++i) {
        const unsigned line = B::line(i,first);
        for (unsigned p=0; p<2; ++p) {
            const unsigned sector = line/32u+4u*p;
            assert(sector<512 && !owner[sector] && owner[sector^1] == -1);
            assert(unsigned(__builtin_parity(sector & 0xabu))==(first^1u));
            owner[sector] = 1;
        }
    }
    unsigned spare=0;
    for (auto v:owner) spare+=v==0;
    assert(spare==96);
}

static unsigned vector_replay(unsigned first) {
    // Use the writer's actual SW64 address and the reader's three
    // 4 KiB planes. All shared tags must match the former linear copy.
    unsigned checks = 0;
    for (unsigned i=0; i<B::count; ++i) {
        const size_t origin = B::line(i,first)*128u;
        constexpr size_t step = stride*128u;
        unsigned data[6][2][256]{};
        for (unsigned tid=0; tid<384; ++tid) {
            unsigned r=(tid/32)*16+(tid%32)/4, lane=tid%4;
            size_t dst0 = origin+step/2 + (tid>>7)*2*step + wire::xvec<64>(r%64,lane);
            for (unsigned g=0; g<4; ++g) for (unsigned j=0; j<2; ++j) {
                size_t a=dst0-step/2+(g&1u)*step+(g>=2 ? 16384u : 0u)+j*512u;
                const unsigned expected=wire::xvec<64>(r,(g%2)*4+lane)+j*512;
                assert(a/step==expected/4096u && a%step==origin+(g/2u)*16384u+expected%4096u);
                auto& w=data[a/step][g/2][(a%4096)/16];
                assert(!w);
                w = 1u+expected/16u+(g/2)*(kXBytes/16u);
            }
        }
        for (unsigned a=0;a<4;++a) {
            size_t base=B::slice(B::line(i,first),a,stride)*128u;
            for (unsigned j=0;j<3;++j) for (unsigned vec=0;vec<256;++vec) {
                size_t addr=base+step*j+16*vec;
                assert(addr/step<6 && (addr%step)/4096==origin/4096+4*(a/2));
                assert(data[addr/step][a/2][vec]==1u+(a*3+j)*256+vec);
                ++checks;
            }
        }
    }
    return checks;
}

static void walk() {
    // Release exactly after t11, then let all the writers of the
    // next strip run before the last four reads in the present one.
    std::array<unsigned,B::count> live{};
    unsigned writes=0, reads=0, negative=0;
    auto put = [&](unsigned v) {
        for (unsigned r=0;r<4;++r) for (unsigned b=0;b<16;++b) {
            unsigned i=B::index(r,v,b);
            assert(i<B::count && !live.at(i));
            live[i]=1+64*v+16*r+b;
            ++writes;
        }
    };
    put(0);
    for (unsigned v=0; v<count; ++v) {
        for (unsigned t=0; t<16; ++t) {
            unsigned b=(transfer<true>(regular,v,t).panel^30u)/2;
            for (unsigned r=0; r<4; ++r) {
                auto& w=live.at(B::index(r,v,b));
                assert(w==1+64*v+16*r+b);
                w=0;
                ++reads;
            }
            if (t==10 && v+1<count) {
                for (unsigned r=0; r<4; ++r) for (unsigned j=0;j<16;++j)
                    negative += live.at(B::index(r,v+1,j))!=0;
            }
            if (t==11 && v+1<count) put(v+1);
        }
    }
    for (auto w:live) assert(!w);
    assert(writes==reads && reads==count*64u);
    assert(negative==4u*(count-1u));
    std::printf("Y3 overlap OK, %u band handoffs, %u early-release hazards\n",reads,negative);
}

static unsigned compact_replay() {
    // All ten home bits. Neither the supplemental pair at the
    // front nor the projection page after Y1 can share these bytes.
    constexpr unsigned pitch = B::gap/128u;
    unsigned requests=0;
    for (unsigned order=0; order<1024; ++order) {
        bool seen[11][512]{};
        for (unsigned i=0; i<B::count; ++i) {
            unsigned phase=(order>>(i/8))&1u;
            unsigned line=B::compact(i,phase);
            for (unsigned a=0;a<4;++a) {
                unsigned start=B::slice(line,a,pitch);
                for (unsigned j=0;j<3;++j) {
                    const unsigned at=start+pitch*j;
                    const unsigned block=at/32u;
                    const unsigned page=block/512u;
                    assert(page==1u+i/8u && page>=1 && page<=10);
                    assert(at%32u==0 && !seen[page][block&511u]);
                    seen[page][block&511u]=true;
                    assert(unsigned(__builtin_parity(block&0xabu))==phase);
                    // Independent scattered writer with two 4 KiB
                    // sectors per warpgroup, spaced by 160 KiB.
                    const unsigned k=(a%2)*3+j;
                    const unsigned center=line*128u+B::gap/2+(k/2)*2*B::gap;
                    const unsigned put=center-B::gap/2+(k%2)*B::gap+(a/2)*16384u;
                    assert(put==at*128u && put+4096u<=11u*(2u<<20));
                    ++requests;
                }
            }
        }
        // The aligned origin can be up to one page past the end
        // of the main prefix. The supplemental buffer occupies
        // exactly 1.5 MiB starting right after that prefix.
        assert(B::compact(0,order)*128u >= (384u*4096u));
    }
    return requests;
}

int main() {
    std::printf("Compact Y3 OK, 1024 masks and %u sectors\n", compact_replay());
    sectors(0);
    sectors(1);
    auto n=vector_replay(0)+vector_replay(1);
    std::printf("X3 and Y3 disjoint on both page parities, %u vector offsets OK\n",n);
    walk();
}
