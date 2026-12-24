// Standalone model of the regular Y3 counter and its alternating panels.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

static unsigned section(unsigned r, unsigned visit, unsigned p) {
    const unsigned off = y3_regular_base(r, visit) + act_offset_tile(p, r & 1);
    assert(off % kXBytes == 0 && off < 4 * 32 * kActStride);
    return off/kXBytes;
}

int main() {
    constexpr unsigned max_steps = kLayerK * 264;
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    // Counts are in individual warpgroup units so this also covers
    // the separate final publications and any order of coalesced votes.
    unsigned states = 0;
    for (unsigned a = 0; a <= kY3Head*3; ++a) {
        for (unsigned b = 0; b <= kY3Rest; ++b) {
            unsigned word = a * kY3Weight + b;
            assert((word >= kY3First) == (kY3Head ? a == kY3Head*3 : b == 48));
            assert((word >= kY3Full) == (a == kY3Head*3 && b == kY3Rest));
            assert(word < kY3Epoch);
            ++states;
        }
    }
    for (unsigned r = 0; r <= 16; ++r)
        assert((kY3Full + r*kY3Credit >= kY3Epoch) == (r == 16));

    unsigned counter[4] = {};
    for (unsigned v = 0; v < max_steps; ++v) {
        bool seen[256] = {};
        for (unsigned r = 0; r < 4; ++r) {
            unsigned base = kY3Epoch * v;
            assert(counter[r] == base);
            unsigned bands = 0;
            bool shared[256] = {};
            for (unsigned p = 0; p < 32; ++p) shared[section(r,v+1,p)] = true;
            for (unsigned t = 0; t < 16; ++t) {
                unsigned p = transfer<true>(fixed,v,t).panel ^ 30u;
                const unsigned c = p/2;
                assert(!(bands & (1u << c)));
                bands |= 1u << c;
                unsigned add = y3_increment(c,v);
                assert(add == (t < kY3Head ? kY3Weight : 1));
                if (v+1 == max_steps) {
                    for (int wg = 0; wg < 3; ++wg) counter[r] += add;
                } else counter[r] += 3*add;
                if (kY3Head && t+1 == kY3Head) assert(counter[r] == base + kY3First);
                for (unsigned i = 0; i < 2; ++i) {
                    const unsigned x = section(r,v,p+i);
                    assert(shared[x] == (t < kY3Prefix));
                    assert(!seen[x]);
                    seen[x] = true;
                }
            }
            assert(bands == 65535 && counter[r] == base + kY3Full);
            for (unsigned i = 0; i < 16; ++i) counter[r] += kY3Credit;
            assert(counter[r] == base + kY3Epoch);
        }
    }
    std::printf("Y3 first %u, %u writer states, %u visits, final word %u OK\n",
                kY3Head, states, max_steps, counter[0]);
}
