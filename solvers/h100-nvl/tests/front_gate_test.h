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

// Count every possible partial contribution at the three thresholds.
// The first two snapshots permit the next two input votes to arrive
// together, separately or out of order. Votes from the visit after
// next require all blocks to have passed the current start already.
static void early_gate(unsigned n) {
    using E = EarlyEpoch;
    if constexpr (kY1Head != 4u) return;
    unsigned histories = 0;
    for (unsigned v = 0; v < n; ++v) {
        const unsigned base = E::period * v;
        const unsigned inputs = 2u * (v + 1u < n);
        const unsigned future = 2u * (v + 2u < n);
        const unsigned readers = v ? 16u : 0u;
        assert(E::start(v,n) == base + inputs);
        assert(E::read(v,n) == base + inputs + 12u);
        for (unsigned r = 0; r <= readers; ++r)
            for (unsigned x = 0; x <= inputs; ++x) {
                unsigned seen = base - readers + r + x;
                assert((seen >= E::start(v,n)) == (r == readers && x == inputs));
                assert(seen < E::read(v,n));
                ++histories;
            }
        // Every non-final writer publishes all three warp groups
        // together. The final writers can publish just one at a time.
        for (unsigned done = 0; done <= 12; done += inputs ? 3 : 1)
            for (unsigned x = 0; x <= future; ++x) {
                const unsigned seen = E::start(v,n) + done + x;
                assert((seen >= E::read(v,n)) == (done == 12));
                ++histories;
            }
        // No release by a reader before it has seen all 36 late votes.
        for (unsigned done = 0; done <= 36; ++done) {
            assert((36u*v+done >= 36u*(v+1u)) == (done == 36));
            ++histories;
        }
    }
    for (unsigned pair = 0; pair < 2; ++pair) {
        unsigned words[4*E::stride] = {};
        unsigned late[2] = {};
        unsigned private_count = 0;
        for (unsigned v = 0; v < n; ++v) {
            for (unsigned chunk = 0; chunk < 4; ++chunk) {
                if (E::joint(v,chunk)) assert(v && chunk == 1);
                if (chunk % 2 == 0) continue;
                if (!E::joint(v,chunk)) {
                    const unsigned seq = v*4+chunk;
                    unsigned w = x1_half_word(seq,pair);
                    assert(w == 4*v + 2*(chunk/2) + pair);
                    ++private_count;
                    continue;
                }
                for (unsigned col = 0; col < 2; ++col)
                    for (unsigned part = 0; part < 2; ++part) {
                        unsigned i = E::at(pair,part);
                        assert(i == 32u*(2*pair+part));
                        ++words[i];
                    }
            }
        }
        assert(private_count == n+1u);
        assert(words[E::at(pair,0)] == 2*(n-1));
        assert(words[E::at(pair,1)] == 2*(n-1));
        // Replay the same inputs in legal order. On alternate visits
        // send the following input votes before all four publications.
        unsigned epoch[2] = {2u * (n>1), 2u * (n>1)};
        for (unsigned v = 0; v < n; ++v) {
            for (unsigned part = 0; part < 2; ++part) {
                const unsigned row = 2*pair+part;
                assert(epoch[part] == E::start(v,n));
                const unsigned bonus = 2u * (v+2<n);
                if ((v^part) & 1u) epoch[part] += bonus;
                unsigned i = 0;
                for (unsigned col = 0; col < 16; ++col) {
                    const unsigned slot = y1_writer_slot(row,col,v);
                    if (slot == row) {
                        assert(epoch[part] < E::read(v,n));
                        epoch[part] += 3;
                        ++i;
                    } else {
                        assert(slot == row+4);
                        late[part] += 3;
                    }
                }
                assert(i == 4 && epoch[part] >= E::read(v,n));
                assert(late[part] == 36*(v+1));
                for (unsigned r = 0; r < 16; ++r) {
                    if (v+1<n) assert(epoch[part] < E::start(v+1,n));
                    ++epoch[part];
                }
                if (!((v^part)&1u)) epoch[part] += bonus;
                if (v+1<n) assert(epoch[part] == E::start(v+1,n));
                else assert(epoch[part] == n*30-2);
            }
        }
    }
    std::printf("Early epochs OK, %u visits, %u partial counts\n", n, histories);
}

int main() {
    const unsigned cases = partial_counts();
    for (unsigned n : {1u,2u,3u,4u,264u,264u*kLayerK-1,264u*kLayerK})
    {
        turns(n);
        early_gate(n);
    }
    std::printf("Gate OK, %u partial counts and seven lengths in both orders\n",cases);
}
