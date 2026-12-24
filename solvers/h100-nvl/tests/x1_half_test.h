// Host-only model of the four physical sweeps and the two half-strip
// read/overwrite generations. Run as a C++17 program with assertions.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

int main() {
    constexpr unsigned turns = 264 * kLayerK;
    constexpr Tile fixed = {0, 0, 0, 0, false, true, false, true};
    // Two pairs of 384 rows. Each 128-row tile spans two 64-row groups.
    // Every ordinary 192-row reader therefore needs three groups.
    unsigned returned[2][2] = {};
    unsigned waits = 0, votes = 0;
    for (unsigned v = 0; v < turns; ++v) {
        for (unsigned half = 0; half < 2; ++half) {
            for (unsigned pair = 0; pair < 2; ++pair) {
                unsigned words = 0;
                const auto unlocked = 2 * (2 * v + half) + pair;
                if (v) {
                    const unsigned seq = 4 * v + 2 * half;
                    assert(2 * ((seq - 4) / 2) + pair == unlocked - 4);
                    assert(returned[pair][half] == 32);
                    returned[pair][half] = 0;
                }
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
                            const unsigned physical = (x.panel ^ (v & 1 ? 24u : 0u)) / 2;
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
