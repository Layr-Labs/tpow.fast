// Model every sender, receiver and empty barrier on both retained
// steps. A normal step must still account for W in the same slot.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>

using namespace tpow_schedule;
template<bool Mid>
static void check() {
    constexpr unsigned count = Mid ? 8u : 16u;
    auto row = [](unsigned b) { return Mid ? (b & 3u) : front_row(b); };
    auto col = [](unsigned b) { return Mid ? (b >> 2u) : front_col(b); };
    unsigned before = 0, after = 0;
    for (unsigned slot = 0; slot < 2; ++slot) {
        for (unsigned turn = 0; turn <= 1; ++turn) {
            unsigned mask[count]{}, total[count]{};
            for (unsigned b = 0; b < count; ++b) {
                for (unsigned tid = 0; tid < 384u; ++tid) {
                    bool send = turn ? row_sender<Mid>(tid) : Mid
                        ? tid == 0u || (tid < 4u && ((tid ^ b) & 2u) == 2u * slot)
                        : front_sends(tid,slot);
                    if (!send) continue;
                    assert(tid < 32u);
                    unsigned to = Mid ? (b ^ (tid ? tid : 4u)) : front_peer(b,row(b),tid);
                    assert(to < count && !(mask[to] & (1u << b)));
                    mask[to] |= 1u << b;
                    total[to] += turn ? row_votes<Mid>(tid,row(b),slot) : 1u;
                    ++(turn ? after : before);
                }
            }
            for (unsigned b = 0; b < count; ++b) {
                const bool active = row(b)/2 == slot;
                assert(total[b] == (Mid ? (active ? 4u : 1u) : (active ? 7u : 3u)));
                for (unsigned p = 0; p < count; ++p) {
                    // Local lifetime is protected by the same issuing
                    // warp's join of all three consumer warpgroups.
                    const bool input = row(p) == row(b) && b != p;
                    const bool weight = !turn && active && col(p) == col(b) && (!Mid || p != b);
                    assert(bool(mask[b] & (1u << p)) == (input || weight));
                }
            }
        }
    }
    assert(before == (Mid ? 40u : 160u) && after == (Mid ? 16u : 96u));

    // A counter returns to the same address every fourth step.
    // Two intervening stages use the other bank. Track both the
    // producer parity and the panel that actually remains in W.
    unsigned phase[4]{}, marker[4]{}, w[2]{}, turns = 0;
    for (unsigned v = 0; v < 39 * 264u; ++v) {
        const Tile tile = {0,0,0,0,v == 0,v != 0,false,true};
        for (unsigned t = 0; t < 16; ++t) {
            unsigned at = v * 16u + t, slot = t & 1u;
            const auto tx = transfer<false>(tile,v,t);
            assert(tx.x && tx.bias == (v == 0u && t == 2u));
            if (at >= 2u) {
                unsigned k = (t + 2u) & 3u;
                assert(marker[k] == at - 1);
                assert(phase[k] == (((t + 14u) >> 2u) & 1u));
                phase[k] ^= 1u;
                marker[k] = 0;
            }
            if (v && t < 2u) {
                assert(!tx.w && tx.panel == w[slot] && tx.bytes == 2*kXBytes);
                ++turns;
            } else {
                assert(tx.w);
                w[slot] = tx.panel;
            }
            assert(marker[t & 3u] == 0);
            marker[t & 3u] = at + 1;
        }
    }
    std::printf("4x%u, return messages per turn %u -> %u, %u retained steps OK\n",
                count/4,before,after,turns);
}

int main() {
    check<false>();
    check<true>();
}
