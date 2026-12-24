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
    for (unsigned count = 10; count <= 12; ++count) {
        for (unsigned col = 0; col < 16; ++col) {
            for (unsigned lane = 0; lane < 4; ++lane) {
                unsigned cache[12][2] = {};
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
    assert(reads == 24576u);
    constexpr unsigned gap = y1_page(0,0) - y1_page(0,1);
    for (unsigned r = 0; r < 4; ++r)
        for (unsigned v = 0; v < 264*kLayerK; ++v)
            assert(y1_page(r,v) == y1_page(r,1) + ((~v & 1u)*gap));
    std::printf("Persistent pairs, %u components, %u row offsets OK\n",
                reads, 4*264*kLayerK);
}

int main() {
    check_persistent();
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
