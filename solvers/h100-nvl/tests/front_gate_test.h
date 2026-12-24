// Standalone test of the two-row input and output gate. Compile as
// C++17 with assertions enabled, using a single bank and X1 halves.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <initializer_list>
#include <vector>

using namespace tpow_schedule;

static_assert(kX1Banks == 1 && TPOW_X1_HALF && !kX1Full);
static_assert(kY1Head && kY1Head <= kY1Prefix && kY1Prefix < 14);

// Every publisher writes exactly once. Any interleaving is equivalent
// to one of these partial counts because integer addition commutes.
static unsigned partial_counts() {
    unsigned cases = 0;
    for (unsigned prev = 0; prev < 2; ++prev)
    for (unsigned next = 0; next < 2; ++next)
    for (unsigned row = 0; row < 4; ++row)
    for (unsigned x = 0; x <= 2 * next; ++x)
    for (unsigned low = 0; low <= 16 * prev; ++low)
    for (unsigned high = 0; high <= 16 * prev; ++high) {
        const unsigned n = 1 + prev + next;
        const unsigned mask = front_gate_mask(prev, n, row);
        unsigned value = x;
        value += low * front_gate_add(row & ~1u);
        value += high * front_gate_add(row | 1u);
        assert(value < 4096u && (value & 3u) == x);
        assert(((value >> 2) & 31u) == low && ((value >> 7) & 31u) == high);
        const bool returned = !prev || ((row & 1) ? high : low) == 16;
        const bool input = !next || x == 2;
        const unsigned prior = mask & ~2u;
        assert(((value & prior) == prior) == returned);
        assert(((value & mask) == mask) == (input && returned));
        ++cases;
    }
    return cases;
}

static void turns(unsigned n) {
    // At turn v the X1 producers have already published half zero.
    // They wait for half zero of v to be read before publishing v+1.
    // Y1(v-1) is published at t=0 of v and L2 returns it before L2
    // needs Y1(v). Test both orders for the two sets of releases.
    for (unsigned order = 0; order < 2; ++order) {
        std::vector<uint32_t> words(4 * (n + 2), 0);
        auto send_x = [&](unsigned v, unsigned half) {
            for (unsigned pair = 0; pair < 2; ++pair) {
                unsigned i = x1_half_word(4*v + 2*half + 1, pair);
                assert(i == 4*v + 2*half + pair);
                for (unsigned p = 0; p < 2; ++p) {
                    assert((words.at(i) & 3) == p);
                    ++words[i];
                }
            }
        };
        auto send_y = [&](unsigned v) {
            for (unsigned row = 0; row < 4; ++row) {
                unsigned i = front_gate_word(v + 1, row);
                assert(i == 4*(v+2) + row/2);
                for (unsigned reader = 0; reader < 16; ++reader) {
                    unsigned num = (words.at(i) / front_gate_add(row)) & 31u;
                    assert(num == reader);
                    words[i] += front_gate_add(row);
                }
            }
        };
        send_x(0, 0);
        for (unsigned v = 0; v < n; ++v) {
            for (unsigned pair = 0; pair < 2; ++pair)
                assert((words[4*v+pair] & 3u) == 2);
            send_x(v, 1);
            if (order && v) send_y(v-1);
            if (v+1 < n) send_x(v+1, 0);
            if (!order && v) send_y(v-1);
            for (unsigned row = 0; row < 4; ++row) {
                unsigned mask = front_gate_mask(v,n,row);
                unsigned state = words.at(front_gate_word(v,row));
                assert((state & mask) == mask);
                assert(words[4*v+2+row/2] == 2);
            }
        }
        send_y(n-1); // The last return has no waiting reader.
        for (unsigned w = 0; w < words.size(); ++w) {
            const unsigned v = w/4;
            const unsigned x = v < n ? 2 : 0;
            const unsigned y = v >= 2 && w%4 < 2 ? 16*(4+128) : 0;
            assert(words[w] == x + y);
        }
    }
}

int main() {
    const unsigned cases = partial_counts();
    for (unsigned n : {1u,2u,3u,4u,264u,264u*kLayerK-1,264u*kLayerK})
        turns(n);
    std::printf("Gate OK, %u partial counts and seven lengths in both orders\n",cases);
}
