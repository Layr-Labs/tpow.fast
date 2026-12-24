// Host-only model of the four physical sweeps and the two half-strip
// read/overwrite generations. Run as a C++17 program with assertions.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <initializer_list>

using namespace tpow_schedule;

// For a single publication, consumer t=14 returns the visit after
// t=15 has completed. Reusing the same bank waits for these 32 votes.
#if TPOW_X1_FULL
static void whole_visits(unsigned turns) {
    constexpr Tile fixed = {0, 0, 0, 0, false, true, false, true};
    unsigned votes = 0, waits = 0, last[2][2] = {}, ack[2][2] = {};
    for (unsigned v = 0; v < turns; ++v) {
        const unsigned bank = x1_bank(v) / 64;
        for (unsigned pair = 0; pair < 2; ++pair) {
            unsigned words = 0, source[6][16] = {};
            const unsigned reader = 2 * v + pair;
            assert(reader < 2 * turns);
            if (v >= 2) {
                unsigned previous = 2 * ((4 * v - 8) / 4) + pair;
                assert(previous == reader - 4 && last[bank][pair] == previous);
                assert(ack[bank][pair] == 32);
                ack[bank][pair] = 0;
            }
            assert(ack[bank][pair] == 0);
            last[bank][pair] = reader;
            for (unsigned col = 0; col < 2; ++col) {
                for (unsigned sweep = 0; sweep < 4; ++sweep) {
                    for (unsigned lane = 0; lane < 3; ++lane) {
                        for (unsigned wg = 0; wg < 2; ++wg) {
                            for (unsigned p = 0; p < 2; ++p) {
                                unsigned band = 4*sweep + 2*col + p;
                                unsigned& cell = source[2*lane + wg][band];
                                assert(!cell);
                                cell = 1u + (band ^ (v & 1 ? 12u : 0u));
                            }
                        }
                        if (sweep == 3 && lane == 2) {
                            assert(x1_full_word(4*v + sweep, pair) == reader);
                            ++words;
                            ++votes;
                        }
                    }
                }
                assert(words == col + 1);
            }
            for (unsigned i = 0; i < 32; ++i) {
                assert(words == 2);
                for (unsigned t = 0; t < 16; ++t) {
                    const auto x = transfer<false>(fixed,v,t);
                    const unsigned key = (x.panel ^ (v & 1 ? (24u | kX1OddPanel) : 0u)) / 2;
                    assert(key / 64 == bank);
                    for (unsigned p = 0; p < 3; ++p)
                        assert(source[3*(i/16)+p][key % 64] == 1 + x.panel/2);
                }
                ++waits;
                ++ack[bank][pair];
            }
            if (v + 1 < turns) assert(reader + 2 < 2*turns);
        }
    }
    assert(votes == 4 * turns && waits == 64 * turns);
    std::printf("X1 whole OK, %u writer releases, %u reader acquisitions and returns\n", votes, waits);
}
#endif

// At the old vote location, t+1 was issued and the return warp
// did its own extra wait for t+1. At the new location the regular
// wait has just completed. Check which progress masks permit a vote.
static void direct_return(unsigned visits) {
    constexpr Tile fixed = {0, 0, 0, 0, false, true, false, true};
    for (unsigned mask = 0; mask < (1u << 16); ++mask) {
        bool through = true;
        for (unsigned t = 0; t < 16; ++t) {
            const bool arrived = mask & (1u << t);
            if ((t & 7u) == 7u) {
                unsigned full = (1u << (t+1)) - 1u;
                assert((through && arrived) == ((mask & full) == full));
                assert((t & 1u) == 1u && ((t/2u) & 1u) == 1u);
            }
            through &= arrived;
        }
    }
    unsigned votes = 0;
    for (unsigned v = 0; v < visits; ++v) {
        for (unsigned pair = 0; pair < 2; ++pair) {
            unsigned count[2] = {};
            for (unsigned who = 0; who < 32; ++who) {
                unsigned row = 2*pair + (who>>4);
                unsigned meta = ((who&15u)<<4) | (row<<2) | 1u;
                unsigned seen = 0;
                for (unsigned t = 0; t < 16; ++t) {
                    const auto tx = transfer<false>(fixed,v,t);
                    const unsigned key = (tx.panel ^ ((v&1u) ? 24u : 0u)) >> 1;
                    assert(key < 16u && !(seen & (1u<<key)));
                    seen |= 1u<<key;
                    if ((t & 7u) != 7u) continue;
                    unsigned half = t >> 3;
                    assert((seen >> (8u*half) & 255u) == 255u);
                    unsigned slot = x1_return_word(v,t,(meta >> 3) & 1u);
                    unsigned old = 2u*(2u*v + (t-1u)/8u) + pair;
                    assert(slot == old && slot < 4u*visits);
                    ++count[half];
                    ++votes;
                }
            }
            assert(count[0] == 32 && count[1] == 32);
        }
    }
    assert(votes == 128u*visits);
    if (visits == 264*kLayerK)
        std::printf("X1 return on normal wait OK, %u votes and 65536 readiness masks\n",votes);
}

int main() {
    constexpr unsigned turns = 264 * kLayerK;
    if (kX1Banks == 1 && TPOW_X1_HALF)
        for (unsigned n : {1u,2u,3u,264u,turns-1,turns}) direct_return(n);
#if TPOW_X1_FULL
    if (kX1Full) {
        for (unsigned n : {1u, 2u, 3u, 264u, turns - 1, turns}) whole_visits(n);
        return 0;
    }
#endif
    constexpr Tile fixed = {0, 0, 0, 0, false, true, false, true};
    // Two pairs of 384 rows. Each 128-row tile spans two 64-row groups.
    // Every ordinary 192-row reader therefore needs three groups.
    unsigned credits[kX1Banks][2][2] = {};
    unsigned generation[kX1Banks][2][2] = {};
    unsigned waits = 0, votes = 0;
    for (unsigned v = 0; v < turns; ++v) {
        for (unsigned half = 0; half < 2; ++half) {
            for (unsigned pair = 0; pair < 2; ++pair) {
                unsigned words = 0;
                const auto unlocked = 2 * (2 * v + half) + pair;
                const unsigned bank = x1_bank(v) / 64;
                assert(bank == v % kX1Banks);
                auto& returned = credits[bank];
                if (v >= kX1Banks) {
                    const unsigned seq = 4 * v + 2 * half;
                    const unsigned prior = 2 * ((seq - 4*kX1Banks) / 2) + pair;
                    assert(prior == unlocked - 4*kX1Banks);
                    assert(prior == generation[bank][pair][half]);
                    assert(returned[pair][half] == 32);
                    returned[pair][half] = 0;
                }
                assert(returned[pair][half] == 0);
                generation[bank][pair][half] = unlocked;
                unsigned writers[6][8] = {};
                for (unsigned col = 0; col < 2; ++col) {
                    for (unsigned sweep = 2 * half; sweep < 2 * half + 2; ++sweep) {
                        const unsigned seq = 4 * v + sweep;
                        for (unsigned lane = 0; lane < 3; ++lane) {
                            for (unsigned wg = 0; wg < 2; ++wg) {
                                for (unsigned p = 0; p < 2; ++p) {
                                    const unsigned band = 4 * sweep + 2 * col + p;
                                    assert(band / 8 == half);
                                    const unsigned source = 4 * (sweep ^ (v & 1 ? 3 : 0)) + 2 * col + p;
                                    unsigned& slot = writers[2 * lane + wg][band % 8];
                                    assert(slot == 0);
                                    slot = 1u + source;
                                }
                            }
                            if (lane == 2 && (seq & 1)) {
                                assert(x1_half_word(seq, pair) == unlocked);
                                assert(unlocked < 4 * turns);
                                ++words;
                                ++votes;
                            }
                        }
                    }
                    assert(words == col + 1);
                }
                for (unsigned local = 0; local < 2; ++local) {
                    for (unsigned col = 0; col < 16; ++col) {
                        assert(words == 2);
                        ++waits;
                        for (unsigned t = 8 * half; t < 8 * half + 8; ++t) {
                            const auto x = transfer<false>(fixed, v, t);
                            const unsigned key = (x.panel ^ (v & 1 ? (24u | kX1OddPanel) : 0u)) / 2;
                            assert(key / 64 == bank);
                            const unsigned physical = key % 64;
                            assert(x.x && physical / 8 == half);
                            for (unsigned part = 0; part < 3; ++part)
                                assert(writers[local * 3 + part][physical % 8] == 1 + x.panel / 2);
                            if ((t & 7) == 6) {
                                // t+1 is already posted and its completion is
                                // awaited by the credit warp before this vote.
                                const unsigned q = 2 * v + t / 8;
                                assert(2 * q + pair == unlocked);
                                if (q + 1 < 2 * turns) assert(unlocked + 2 < 4 * turns);
                                ++returned[pair][half];
                            }
                        }
                    }
                }
                assert(returned[pair][half] == 32);
            }
        }
    }
    assert(waits == 128 * turns && votes == 8 * turns);
    std::printf("X1 halves OK, %u writer releases, %u reader acquisitions and returns\n", votes, waits);
}
