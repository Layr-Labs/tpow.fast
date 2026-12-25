// The two components of a progress load may come from different
// parts of the production timeline. Verify the decision independently.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <initializer_list>
#include <cstdint>
using namespace tpow_schedule;

static unsigned proof = 0;
static void check(unsigned n) {
    unsigned record[2][2]{};
    unsigned pairs = 2 * n;
    for (unsigned pair = 0; pair != 2; ++pair) {
        const auto start = x1_progress_word(pair);
        assert(start % 2 == 0 && start + 1 == x1_progress_word(pair,1));
        assert(start + 1 < 4 * 264 * kLayerK);
        if (pair) assert(start >= 2u);
        for (unsigned h = 0; h < pairs; ++h) {
            // End of second or fourth sweep, after all three tiles.
            unsigned seq = h * 2 + 1;
            assert((seq & 3) == (h & 1 ? 3 : 1));
            unsigned v = h/2;
            assert(x1_half_epoch(seq) == h + 1);
            // Either writer can finish first and be read before or
            // after its peer. Later stores subsume earlier releases.
            for (unsigned i=0; i<5; ++i) {
                unsigned a = i==0 ? 0u : (h+i-1 < pairs ? h+i-1 : pairs);
                for (unsigned j=0; j<5; ++j) {
                    unsigned b = j==0 ? 0u : (h+j-1 < pairs ? h+j-1 : pairs);
                    const bool ready = a >= 1+h && b >= 1+h;
                    assert(x1_available(h,a,b) == ready);
                    ++proof;
                }
            }
            for (unsigned w=0; w<2; ++w) {
                const unsigned col = w ^ ((v ^ pair) & 1u);
                record[pair][col] = x1_half_epoch(seq);
                assert(x1_available(h,record[pair][0],record[pair][1]) == (w==1));
            }
            // The reversed order changes physical panel numbers only.
            unsigned seen = 0, logical[16]{};
            for (unsigned sweep = 0; sweep < 2; ++sweep) {
                unsigned physical = (h&1)*2 + sweep;
                for (unsigned writer = 0; writer != 2; ++writer)
                    for (unsigned sub = 0; sub != 2; ++sub) {
                        unsigned panel_pair = physical * 4 + 2 * writer + sub;
                        assert(!(seen & (1u << panel_pair)));
                        logical[panel_pair] = 4*(physical ^ ((v & 1u) ? 3u : 0u)) + 2*writer + sub;
                        seen |= 1u << panel_pair;
                    }
            }
            const Tile tx{0,0,0,0,v==0,v!=0,false,true};
            for (unsigned t = 0; t < 8; ++t) {
                unsigned panel = transfer<false>(tx,v,(h&1)*8 + t).panel ^ ((v&1) ? 24u : 0u);
                assert(seen & (1u << (panel/2)));
                assert(logical[panel/2] == transfer<false>(tx,v,(h&1)*8 + t).panel/2);
                seen ^= 1u << (panel/2);
            }
            assert(!seen);
        }
    }
}

int main() {
    for (unsigned n : {1u,2u,3u,264u,264u*kLayerK-1,264u*kLayerK})
        check(n);
    std::printf("X1 progress %d, %u independent component pairs OK\n",
                TPOW_X1_PROGRESS, proof);
}
