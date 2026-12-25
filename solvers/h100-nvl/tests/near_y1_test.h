// Verify joint X1 and Y1 page placement, TMA sector order and reuse.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <array>
#include <initializer_list>
using namespace tpow_schedule;

static unsigned covered = 0;
// Each page has an independent home measurement. Check both choices
// for every page, since no operation can run off the end of one page.
static void check(unsigned side) {
    constexpr unsigned size = kNearPages * 512;
    std::array<unsigned,size> owner{};
    std::array<unsigned,kY1Entries> origin{};
    std::array<unsigned,kNearPages> used{};
    auto put = [&](unsigned page, unsigned q, unsigned id) {
        assert(q / 512 == page && page < kNearPages);
        ++used[page];
        for (unsigned wg = 0; wg < 3; ++wg) {
            for (unsigned g = 0; g < 4; ++g) {
                unsigned b = q + wg*6 + (g/2)*256 + (g&1)*3;
                assert(b / 512 == page);
                assert(unsigned(__builtin_parity(b & 0xabu)) == side);
                assert(!owner[b]);
                owner[b] = 12*id + 6*(g/2) + 2*wg + (g&1) + 1;
                ++covered;
            }
        }
        // The same last sector is touched by one wide TMA box
        // or two boxes covering three blocks each. Both widths
        // must fit even on the last page of the allocation.
        assert((q+256+9+8)/512 == page);
        assert((q+256+17)/512 == page);
        for (unsigned panel : {0u,256u}) {
            unsigned start = q+panel;
            unsigned bytes = 0;
            for (unsigned i=0; i<18u; i+=3u) {
                unsigned split = start + (i/9)*9 + i%9;
                assert(start+i == split);
                assert(owner.at(start+i) == 12*id + 6*(panel/256) + i/3 + 1);
                bytes += 4096;
            }
            assert(bytes == kXBytes);
        }
    };
    for (unsigned i = 0; i < 64*kX1Banks; ++i) {
        const unsigned j = x1_slot(i);
        put(j/8, x1_start(j,side), i);
    }
    for (unsigned key = 0; key < kY1Entries; ++key) {
        const unsigned place = y1_place(key), page = y1_frame(place);
        assert(place < kY1Entries);
        origin[key] = y1_origin(place,side);
        put(page,origin[key],64*kX1Banks+key);
    }
    for (unsigned i = 0; i < kNearPages; ++i) {
        assert(used[i] && used[i] <= 9u);
        if (i+1 < kNearPages) assert(used[i] == 9u);
    }

    // For both half-panel and full-panel senders, compare the logical
    // order of the TMA sectors to the physical sector assigned by stores.
    std::array<unsigned,kY1Entries> latest{};
    for (unsigned v = 0; v < 5; ++v) {
        for (unsigned r = 0; r < 4; ++r) {
            const Tile consumer = {0,0,0,0,v==0,v!=0,false,true};
            if (v) {
                std::array<bool,kY1Entries> new_write{};
                for (unsigned c = 0; c < 16; ++c)
                    new_write.at(y1_key(r,v,c)) = true;
                for (unsigned t = 0; t < 16; ++t) {
                    const auto prev = transfer<false>(consumer, v-1, t);
                    unsigned before = y1_key(r,v-1,prev.panel/2);
                    assert(new_write.at(before) == (t < kY1Prefix));
                }
            }
            for (unsigned c = 0; c < 16; ++c) {
                const unsigned k = y1_key(r,v,c);
                assert(k < kY1Entries && k/kY1Pitch == r);
                assert(latest[k] != 1+v);
                latest[k] = 1+v;
            }
            for (unsigned t = 0; t < 16; ++t) {
                const auto tx = transfer<false>(consumer,v,t);
                assert(tx.x && !(tx.panel&1u));
                const unsigned k = y1_key(r,v,tx.panel/2);
                assert(latest[k] == 1+v);
                for (unsigned n : {2u,4u}) {
                    for (unsigned c = 0; c < n; ++c) {
                        unsigned q = origin[k] + (n == 2 ? c : c/2)*256
                                   + (n == 4 ? (c&1)*9 : 0);
                        for (unsigned f = 0; f < 12/n; ++f)
                            assert(owner.at(q+3*f) == 1 + 12*(64*kX1Banks+k) + c*(12/n) + f);
                    }
                }
            }
        }
    }
}

int main() {
    check(0);
    check(1);
    std::printf("Y1 overlap %u, %u X1 banks, %u pages, %u placements OK\n",
                kY1Prefix,kX1Banks,kNearPages,covered);
}
