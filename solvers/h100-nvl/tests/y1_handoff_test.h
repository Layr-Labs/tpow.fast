// Standalone host check. Compile as C++17 with assertions enabled.
#ifdef NDEBUG
#error "This test needs assertions"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <initializer_list>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

// Model 192 x 128 byte sections. A visit can overwrite the preceding
// visit's shared sections once the last overlapping TMA completes on all readers.
static unsigned section(unsigned r, unsigned v, unsigned panel) {
    constexpr unsigned bytes = 192u * 128u;
    const unsigned band = kY1Ordered ? ordered_pair(panel / 2u, v) : panel / 2u;
    const unsigned off = y1_page(r, kY1Ordered ? 1u : v) + act_offset_tile(2u*band + (panel&1u), r&1u);
    assert(off % bytes == 0u && off < 4u * 32u * kActStride);
    return off / bytes;
}

static unsigned storage_key(unsigned row, unsigned v, unsigned col) {
    if constexpr (!kY1Ordered) return y1_key(row,v,col);
    const unsigned key = ordered_pair(col,v);
    assert(key < kY1Pitch);
    return row*kY1Pitch + key;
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
                assert(slot == ((kY1SplitBack || kY1Ordered) ? y1_writer_slot(row,col,v) : row));
                for (unsigned t = 0; t < 16; ++t) {
                    const unsigned prev = transfer<false>(consumer,v-1,t).panel;
                    bool overlap = storage_key(row,v,col) == storage_key(row,v-1,prev/2);
                    for (unsigned p = 0; p < 2; ++p)
                        assert(overlap == (section(row,v,2*col+p)==section(row,v-1,prev+p)));
                    if (overlap) mask[slot/4] |= 1u << t;
                }
            }
            const unsigned all = (1u << kY1Prefix) - 1;
            const unsigned early = kY1SplitBack ? (1u << kY1RestReads) - 1 : 0;
            if constexpr (kY1Ordered) {
                unsigned group = (1u << kY1Head) - 1;
                assert(mask[0] == group && mask[1] == (all ^ group));
            } else assert(mask[1] == early && mask[0] == (all ^ early));
        }
    }
}

// Permit different producers and readers to progress in any order.
// This conservatively drops the ordering imposed by clusters and
// the two other layers. Treat a whole band as readable only once
// three independent warpgroup releases have reached its word.
static void staggered(unsigned row, unsigned turns, unsigned state) {
    if constexpr (!kY1SplitBack && !kY1OneWord && !kY1Ordered) return;
    const Tile consumer = {0,0,0,0,false,true,false,true};
    unsigned producer[16] = {}, reader[16] = {};
    unsigned ready[8] = {}, returns[8] = {};
    unsigned balance = 0, slow = 0, fast = 0;
    bool complete[16] = {};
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
                const unsigned add = y1_increment(meta,v);
                if constexpr (kY1OneWord) {
                    if (v && balance < y1_wait_goal(false,16,v-1)) continue;
                    // Force a partial first acquire on even visits and
                    // a full acquire on odd visits. Vary the writer order.
                    unsigned paid = balance - v*kY1Period;
                    if (!(v & 1) && add == 1 && reader[0] <= 16*v) continue;
                    if ((v & 1) && add != 1 && paid % kY1Lead < kY1Rest) continue;
                    assert(paid < kY1AllGoal);
                } else if (returns[slot] < 16*v) continue;
                unsigned key = storage_key(row,v,actor);
                // Identify the exact generation on every overwritten
                // band. A whole reader must have passed its last use.
                if (producer[actor] % 3 == 0) {
                    for (unsigned r : reader) {
                        if (r/16 < v) {
                            assert(r/16+1 == v);
                            for (unsigned t = r%16; t < 16; ++t) {
                                unsigned c = transfer<false>(consumer,v-1,t).panel/2;
                                assert(key != storage_key(row,v-1,c));
                            }
                        }
                    }
                    mark[key] = v + 1;
                }
                ++producer[actor];
                ++ready[slot];
                if (kY1OneWord) balance += add;
                --remaining;
            } else {
                unsigned &pos = reader[actor-16];
                unsigned v = pos/16, t = pos%16;
                if (v == turns) continue;
                const unsigned col = transfer<false>(consumer,v,t).panel/2;
                if constexpr (kY1OneWord) {
                    const unsigned all = y1_wait_goal(true,kY1Rest,v);
                    if (t == 0) {
                        if (balance < y1_wait_goal(true,kY1First,v)) continue;
                        complete[actor-16] = balance >= all;
                        if (complete[actor-16]) ++fast;
                        else ++slow;
                    }
                    if (t + 2 == kY1Head && !complete[actor-16] && balance < all) continue;
                    if (t >= kY1Head || t+1 == kY1Prefix) assert(balance >= all);
                } else {
                    if (ready[row] < kY1First * (v+1)) continue;
                    if (t >= kY1Head && ready[row+4] < kY1Rest * (v+1)) continue;
                }
                assert(producer[col] >= (v+1)*3);
                assert(mark[storage_key(row,v,col)] == v+1);
                ++pos;
                --remaining;
                if constexpr (kY1Ordered) {
                    if (t+1 == kY1Head) ++returns[row];
                    if (t+1 == kY1Prefix) ++returns[row+4];
                } else if (t+1 == kY1RestReads) ++returns[row+4];
                if (!kY1Ordered && t+1 == kY1Prefix) {
                    ++returns[row];
                    if (kY1OneWord) balance += kY1Credit;
                }
            }
        }
        assert(remaining < before);
    }
    if constexpr (kY1SplitBack || kY1Ordered) assert(returns[row+4] == 16*turns);
    assert(returns[row] == 16*turns);
    if constexpr (kY1OneWord) {
        assert(balance == kY1Period * turns);
        assert(slow && fast + slow == 16u * turns);
        if (turns > 1) assert(fast);
    }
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
    if constexpr (kY1OneWord) {
        // Include incomplete final block votes and the last possible visit.
        for (unsigned v : {0u, 1u, visits-1}) {
            const unsigned base = kY1Period * v;
            for (unsigned a = 0; a <= kY1First; ++a) {
                for (unsigned b = 0; b <= kY1Rest; ++b) {
                    unsigned seen = base + kY1Lead * a + b;
                    assert((seen >= y1_wait_goal(true,kY1First,v)) == (a == kY1First));
                    assert((seen >= y1_wait_goal(true,kY1Rest,v)) ==
                           (a == kY1First && b == kY1Rest));
                    assert(seen < y1_wait_goal(false,16,v));
                }
            }
            for (unsigned i = 0; i <= 16; ++i)
                assert((base + kY1AllGoal + i*kY1Credit >= y1_wait_goal(false,16,v)) == (i == 16));
        }
    }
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
                if constexpr (kY1Ordered) {
                    const unsigned band = ordered_band(t,v);
                    const unsigned off = y1_page(row, 1u) + act_offset_tile(2u*band, row&1u);
                    assert(off % 128u == 0u);
                    for (unsigned p = 0; p < 2; ++p) {
                        unsigned base = off + p*kActStride;
                        assert(base == section(row,v,tx.panel+p)*192u*128u);
                        for (unsigned half = 0; half < 2; ++half) {
                            unsigned line = base / 128u + half*96u;
                            const unsigned pair = (row / 2u)*kY1Pitch + t
                                + ((t >= kY1Prefix && v%2u) ? 16u-kY1Prefix : 0u);
                            assert(line == (2u*pair+p)*384u + (row%2u)*192u + half*96u);
                            assert(line+96u <= 4u*kY1Pitch*384u);
                        }
                    }
                }
                assert(!(seen & (1u << col)));
                seen |= 1u << col;
                assert(y1_writer_slot(row, col, v) == row + 4u * (t >= first));
                const unsigned meta = (col<<4) | (row<<2) | 1u;
                assert(y1_increment(meta,v) == (kY1OneWord && t < first ? kY1Lead : 1u));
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
    std::printf("Y1 head %u overlap %u warp %d ordered %u, %u visits, %u row transfers passed\n",
                kY1Head, kY1Prefix, kY1ReturnWarp, unsigned(kY1Ordered), visits, visits * 4 * 16);
}
