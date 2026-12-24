// Standalone host check. Compile as C++17 with assertions enabled.
#ifdef NDEBUG
#error "This test needs assertions"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

// Model 192 x 128 byte sections. A visit can overwrite the preceding
// visit's shared sections once the last overlapping TMA completes on all readers.
static unsigned section(unsigned r, unsigned v, unsigned panel) {
    constexpr unsigned bytes = 192u * 128u;
    const unsigned off = y1_page(r, v) + act_offset_tile(panel, r & 1u);
    assert(off % bytes == 0u && off < 4u * 32u * kActStride);
    return off / bytes;
}

// At a handoff, find exactly which old transfers the new producers
// can overwrite. Cross-check the section and the near-page key.
static void check_return_intersection() {
    for (unsigned v = 1; v <= 2; ++v) {
        const Tile consumer = {0,0,0,0,false,true,false,true};
        for (unsigned row = 0; row < 4; ++row) {
            unsigned mask[2] = {};
            for (unsigned col = 0; col < 16; ++col) {
                unsigned meta = (col<<4) | (row<<2) | 1u;
                unsigned slot = y1_space_slot(meta,v);
                assert(slot == y1_space_slot(meta|2u,v));
                assert(slot == (kY1SplitBack ? y1_writer_slot(row,col,v) : row));
                for (unsigned t = 0; t < 16; ++t) {
                    const unsigned prev = transfer<false>(consumer,v-1,t).panel;
                    bool overlap = y1_key(row,v,col) == y1_key(row,v-1,prev/2);
                    for (unsigned p = 0; p < 2; ++p)
                        assert(overlap == (section(row,v,2*col+p)==section(row,v-1,prev+p)));
                    if (overlap) mask[slot/4] |= 1u << t;
                }
            }
            const unsigned all = (1u << kY1Prefix) - 1;
            const unsigned early = kY1SplitBack ? (1u << kY1RestReads) - 1 : 0;
            assert(mask[1] == early && mask[0] == (all ^ early));
        }
    }
}

// Permit different producers and readers to progress in any order.
// This conservatively drops the ordering imposed by clusters and
// the two other layers. Treat a whole band as readable only once
// three independent warpgroup releases have reached its word.
static void staggered(unsigned row, unsigned turns, unsigned state) {
    if constexpr (!kY1SplitBack) return;
    const Tile consumer = {0,0,0,0,false,true,false,true};
    unsigned producer[16] = {}, reader[16] = {};
    unsigned ready[8] = {}, returns[8] = {};
    unsigned mark[kY1Entries] = {};
    unsigned remaining = turns * (16 * 3 + 16 * 16);
    while (remaining) {
        unsigned before = remaining;
        state = 1664525u * state + 1013904223u;
        for (unsigned i = 0; i < 32; ++i) {
            unsigned actor = (i * ((state >> 16) | 1u) + state) & 31u;
            if (actor < 16) {
                unsigned v = producer[actor] / 3;
                if (v == turns) continue;
                unsigned meta = (actor<<4) | (row<<2) | 1u;
                unsigned slot = y1_space_slot(meta,v);
                if (returns[slot] < 16*v) continue;
                unsigned key = y1_key(row,v,actor);
                // Identify the exact generation on every overwritten
                // band. A whole reader must have passed its last use.
                if (producer[actor] % 3 == 0) {
                    for (unsigned r : reader) {
                        if (r/16 < v) {
                            assert(r/16+1 == v);
                            for (unsigned t = r%16; t < 16; ++t) {
                                unsigned c = transfer<false>(consumer,v-1,t).panel/2;
                                assert(key != y1_key(row,v-1,c));
                            }
                        }
                    }
                    mark[key] = v + 1;
                }
                ++producer[actor];
                ++ready[slot];
                --remaining;
            } else {
                unsigned &pos = reader[actor-16];
                unsigned v = pos/16, t = pos%16;
                if (v == turns) continue;
                const unsigned col = transfer<false>(consumer,v,t).panel/2;
                if (ready[row] < kY1First * (v+1)) continue;
                if (t >= kY1Head && ready[row+4] < kY1Rest * (v+1)) continue;
                assert(producer[col] >= (v+1)*3);
                assert(mark[y1_key(row,v,col)] == v+1);
                ++pos;
                --remaining;
                if (t+1 == kY1RestReads) ++returns[row+4];
                if (t+1 == kY1Prefix) ++returns[row];
            }
        }
        assert(remaining < before);
    }
    assert(returns[row+4] == 16*turns && returns[row] == 16*turns);
}

int main() {
    check_return_intersection();
    for (unsigned row = 0; row < 4; ++row) {
        staggered(row,1,row);
        staggered(row,3,UINT32_MAX - row);
        staggered(row,264u*kLayerK,1669u*(row+1));
    }
    constexpr unsigned visits = 264u * kLayerK;
    constexpr unsigned first = kY1Head ? kY1Head : 16u;
    static_assert(kY1Head <= kY1Prefix && visits <= UINT32_MAX / 64u);
    // A release from a different warp must follow a transfer whose
    // issuer has already acquired both producer words. Before the
    // first load, the issuer acquired either a prefix or the full row.
    for (unsigned w = 0; w < 12; ++w) {
        bool full = kY1Head == 0;
        unsigned post = 0;
        for (unsigned t = 0; t < kY1Prefix; ++t) {
            if (t == kY1Head) full = true;
            if (full) ++post;
        }
        if (w == unsigned(kY1ReturnWarp)) assert(post != 0);
    }
    assert(kY1Head != kY1Prefix || kY1ReturnWarp == -1);
    unsigned words[8] = {}, returns[4] = {};
    for (unsigned v = 0; v < visits; ++v) {
        bool live[256] = {};
        for (unsigned row = 0; row < 4; ++row) {
            for (unsigned col = 0; col < 16; ++col) {
                for (unsigned p = 2 * col; p < 2 * col + 2; ++p) {
                    const unsigned i = section(row, v, p);
                    assert(!live[i]);
                    live[i] = true;
                }
                const unsigned slot = y1_writer_slot(row, col, v);
                assert(slot < 8);
                // Last visit drains one warp group at a time.
                if (v + 1 == visits) {
                    for (int w = 0; w < 3; ++w) ++words[slot];
                } else {
                    words[slot] += 3;
                }
            }
        }
        for (unsigned row = 0; row < 4; ++row) {
            assert(words[row] == kY1First * (v + 1));
            assert(words[row + 4] == kY1Rest * (v + 1));
            unsigned seen = 0;
            const Tile consumer = {row & 1u, 0, 0, 0, !v, v != 0, false, true};
            for (unsigned t = 0; t < 16; ++t) {
                const auto tx = transfer<false>(consumer, v, t);
                assert(tx.x && tx.panel % 2 == 0);
                const unsigned col = tx.panel / 2;
                assert(!(seen & (1u << col)));
                seen |= 1u << col;
                assert(y1_writer_slot(row, col, v) == row + 4u * (t >= first));
                if (!v) continue;
                const auto prev = transfer<false>(consumer, v - 1, t);
                for (unsigned p = prev.panel; p < prev.panel + 2; ++p)
                    assert(live[section(row, v - 1, p)] == (t < kY1Prefix));
            }
            assert(seen == 0xffffu);
            for (unsigned i = 0; i < 16; ++i) {
                assert(returns[row] < 16u * (v + 1));
                ++returns[row];
            }
            assert(returns[row] == 16u * (v + 1));
        }
    }
    std::printf("Y1 head %u overlap %u warp %d, %u visits, %u row transfers passed\n",
                kY1Head, kY1Prefix, kY1ReturnWarp, visits, visits * 4 * 16);
}
