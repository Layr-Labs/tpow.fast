// Compare the two cached displacements with all eight store vectors.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <initializer_list>
using namespace tpow_schedule;

// All persistent pairs are filled at the first visit from the same
// 256-element bias tile. Test every switch from those registers to
// direct shared reads with both permitted component orders.
static void check_persistent() {
    unsigned reads = 0;
    for (unsigned count = 10; count <= 13; ++count) {
        for (unsigned col = 0; col < 16; ++col) {
            for (unsigned lane = 0; lane < 4; ++lane) {
                unsigned cache[13][2] = {};
                for (unsigned p = 0; p < count; ++p)
                    for (unsigned i = 0; i < 2; ++i)
                        cache[p][i] = col*256 + 8*p + 2*lane + i;
                for (unsigned swap = 0; swap < 2; ++swap) {
                    for (unsigned g = 0; g < 4; ++g) {
                        for (unsigned j = 0; j < 8; ++j) {
                            unsigned p = 8*g + j;
                            for (unsigned i = 0; i < 2; ++i) {
                                unsigned b = i ^ swap;
                                unsigned value = p < count ? cache[p][b]
                                    : col*256 + g*64 + j*8 + lane*2 + b;
                                assert((value ^ swap) == col*256 + 8*p + 2*lane + i);
                                ++reads;
                            }
                        }
                    }
                }
            }
        }
    }
    assert(reads == 32768u);
    constexpr unsigned gap = y1_page(0,0) - y1_page(0,1);
    for (unsigned r = 0; r < 4; ++r)
        for (unsigned v = 0; v < 264*kLayerK; ++v)
            assert(y1_page(r,v) == y1_page(r,1) + ((~v & 1u)*gap));
    std::printf("Persistent pairs, %u components, %u row offsets OK\n",
                reads, 4*264*kLayerK);
}

// Mirror the setup of the two warps of base addresses, including
// a 64-bit carry when a row crosses the low-word boundary.
static void check_table() {
    if (!kDstLanes) return;
    constexpr unsigned width=1u<<kDstLanes;
    uint64_t table[2*width];
    static_assert(sizeof(table)<=1024);
    unsigned count=0;
    for (unsigned row=0;row<4;++row) for (unsigned c=0;c<16;++c) {
        constexpr uint64_t base=0x5ffffe000ull;
        for (unsigned t=0;t<2*width;++t) {
            unsigned i=t%width;
            unsigned r=(i/32)*16u+(i%32)/4;
            table[t]=base+y1_page(row,t/width)+act_offset_tile(c*2,row&1)+wire::xvec<64>(r,i%4);
        }
        for (unsigned t=0;t<384;++t) {
            unsigned r=(t/32)*16u+((t%32)/4);
            for (unsigned v : {0u,1u,2u,3u,10294u,10295u}) {
                unsigned pos=dst_slot(t,v);
                assert(pos<2*width);
                uint64_t dst=table[pos]+dst_hi(t);
                for (unsigned g=0;g<4;++g) for (unsigned i=0;i<2;++i) {
                    const uint64_t got=dst+(g/2)*kActStride+(g%2)*4096u+512u*i;
                    const uint64_t expect=base+y1_page(row,v)+act_offset(2*c+g/2,192*(row&1))
                                        +wire::xvec<64>(r,t%4+4*(g%2))+512u*i;
                    assert(got==expect && !(got&15));
                    ++count;
                }
            }
        }
    }
    assert(count==1179648u);
    std::printf("L1 bases with %u lanes, %u vectors OK\n",width,count);
}

// At step 14 in L2, distinguish pairs saved only on visit zero
// from pairs borrowed for the rest of the current visit. A fixed
// column's bias is invariant until the next kernel launch.
static void check_l2_lifetimes() {
    unsigned reads=0;
    for (unsigned launch=0;launch<2;++launch)
        for (unsigned c=0;c<16;++c)
            for (unsigned lane=0;lane<4;++lane) {
                unsigned saved[12][2]={};
                const unsigned base=(1+launch)*4096u+c*256u;
                const bool split=c<12 || c>=14;
                const unsigned retained=split?8u:0u, early=split?12u:10u;
                unsigned n=0;
                for (unsigned iter=0;iter<264*kLayerK;++iter) {
                    for (unsigned j=retained;j<early;++j)
                        saved[j][0]=saved[j][1]=~0u;
                    for (unsigned j=iter?retained:0u;j<early;++j) {
                        saved[j][0]=base+8u*j+2u*lane;
                        saved[j][1]=saved[j][0]+1u;
                        ++n;
                    }
                    for (unsigned pair=0;pair<32;++pair) {
                        for (unsigned b=0;b<2;++b) {
                            const unsigned k=b^(iter&1u);
                            unsigned word=pair<early?saved[pair][k]:
                                base+8u*pair+lane*2u+k;
                            assert((word^(iter&1u))==base+8u*pair+lane*2u+b);
                            ++reads;
                        }
                    }
                }
                assert(n==retained+264*kLayerK*(early-retained));
            }
    assert(reads==2*16*4*264*kLayerK*64);
    std::printf("L2 visit and register lifetimes, %u components OK\n",reads);
}

int main() {
    check_persistent();
    check_table();
    check_l2_lifetimes();
    unsigned checks = 0;
    for (unsigned mode : {0u,1u,2u}) {
        const bool near = mode != 0;
        const uint64_t origin = near ? 0x103fffe00000ull : 0x30fffff800ull;
        const unsigned capacity = near ? kNearPages*2097152u : 6u*1048576u;
        for (unsigned row=0; row<4; ++row) for (unsigned c=0; c<16; ++c) {
            for (unsigned tid = 0; tid < 384u; ++tid) {
                unsigned wg=tid/128;
                unsigned r = ((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2);
                unsigned vec = wire::xvec<64>(r,tid & 3u);
                unsigned offsets[2];
                for (unsigned phase = 0; phase < 2; ++phase) {
                    const unsigned place = y1_place(y1_key(row,phase,c));
                    unsigned group = near ? y1_origin(place,mode-1)*4096u
                        : y1_page(row,phase) + act_offset_tile(2*c,row & 1u);
                    offsets[phase] = group + wg*(near ? 24576u : 8192u) + vec;
                }
                unsigned current = offsets[0], mask = offsets[0] ^ offsets[1];
                for (unsigned v : {0u,1u,2u,3u,10294u,10295u}) {
                    assert(current == offsets[v & 1u]);
                    if (!near) {
                        const unsigned delta = (32u-2u*kY1Prefix)*kActStride;
                        assert(current == offsets[1] + ((v&1u) ? 0u : delta));
                    }
                    for (unsigned g=0; g<4; ++g) for (unsigned i=0; i<2; ++i) {
                        auto got = origin + current + (g/2)*(near ? 1048576u : kActStride)
                                   + (g&1)*(near ? 12288u : 4096u) + i*512u;
                        unsigned p = 2*c + g/2;
                        unsigned x = wire::xvec<64>(r+8*i,tid&3u);
                        unsigned which = 2*wg + (g&1u);
                        uint64_t expected;
                        if (near) {
                            unsigned q = y1_origin(y1_place(y1_key(row,v,p/2)),mode-1);
                            expected = origin + uint64_t(q+256*(p&1)+3*which)*4096 + x;
                        } else {
                            expected = origin + y1_page(row,v) + act_offset(p,192*(row&1))
                                     + 4096u*which + x;
                        }
                        assert(got == expected && got+16u <= origin + capacity && !(got & 15u));
                        ++checks;
                    }
                    current ^= mask;
                }
            }
        }
    }
    std::printf("Y1 overlap %u, %u vector addresses OK\n",kY1Prefix,checks);
}
