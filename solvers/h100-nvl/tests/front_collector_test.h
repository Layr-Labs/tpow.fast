// Compile as a standalone C++17 program. Verify each opening slot against
// the union of the horizontal activation and vertical weight multicasts.
#ifdef NDEBUG
#error "Assertions are needed to check the return protocol"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>

using namespace tpow_schedule;

int main() {
    unsigned mapped = 0;
    for (unsigned rank = 0; rank < 16; ++rank)
        mapped |= 1u << (4 * front_row(rank) + front_col(rank));
    assert(mapped == 0xffffu);

    unsigned messages = 0, relayed = 0;
    for (unsigned slot = 0; slot < 2; ++slot) {
        unsigned votes[16][16] = {};
        for (unsigned reader = 0; reader < 16; ++reader) {
            const unsigned row = front_row(reader);
            const unsigned leader = front_collector(row, slot);
            unsigned arrive = 0, wait = 0, send = 0;
            for (unsigned tid = 0; tid < 384; ++tid) {
                const unsigned lane = tid % 128;
                if (lane >= 32) continue;
                if ((tid ^ leader) >= 32) {
                    ++arrive;
                    continue;
                }
                ++wait;
                if (!front_sends(lane, slot)) continue;
                ++send;
                const unsigned peer = front_peer(reader, row, tid);
                assert(peer < 16);
                ++votes[peer][reader];
            }
            assert(arrive == 64 && wait == 32 && send == 5);
            messages += send;
            if (leader != 0u) ++relayed;
        }
        for (unsigned publisher = 0; publisher < 16; ++publisher) {
            const unsigned row = front_row(publisher);
            const bool weight = row / 2 == slot;
            unsigned total = 0;
            for (unsigned reader = 0; reader < 16; ++reader) {
                const bool need_x = row == front_row(reader) && reader != publisher;
                const bool need_w = weight && front_col(publisher) == front_col(reader);
                assert(votes[publisher][reader] == unsigned(need_x || need_w));
                total += votes[publisher][reader];
            }
            assert(total == (weight ? 7u : 3u));
            // Without a local credit, the issuer itself must perform the join.
            assert(votes[publisher][publisher] || !front_collector(row, slot));
        }
    }
    assert(messages == 160);
    assert(relayed == (TPOW_FRONT_COLLECTOR ? 16u : 0u));
    std::printf("Warp %u, %u signals, %u delegated joins passed\n",
                unsigned(TPOW_FRONT_COLLECTOR), messages, relayed);
}
