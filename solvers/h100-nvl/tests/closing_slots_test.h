// Model the handoff of four rows of Y3 from all 48 writers per row
// to the 16 readers of that row. Build as a standalone host test.
#ifdef NDEBUG
#error Run the model with assertions
#endif
#ifndef TPOW_DUAL_CLOSE
#define TPOW_DUAL_CLOSE 1
#endif
#include "../schedule.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>
#include <random>

using namespace tpow_schedule;
using Bank = ClosingRing;
static_assert(Bank::slots == 2 && Bank::lag == 6);
static constexpr unsigned visits = 264 * kLayerK;
static constexpr unsigned panels = 2 * 4 * 32;

static unsigned address(unsigned r, unsigned j, unsigned p) {
    unsigned x = y3_regular_base(r, j) + act_offset_tile(p, r & 1);
    assert(x < 6u*1024*1024 && x % kXBytes == 0);
    return x / kXBytes;
}

static void occupancy() {
    // At most two resident strips. Try a read immediately, or delay
    // it until the writer needs the first slot back. Assign tags
    // independently to each of the 3 groups and both K panels.
    std::array<std::array<unsigned,3>, panels> tags{};
    constexpr Tile tile = {0, 0, 0u, 0u, false, true, false, true};
    std::mt19937 gen(14273);
    unsigned counter[4][2] = {}, stores=0, reads=0, negative=0;
    for (unsigned j=0, next=0; next<visits;) {
        const bool write = (j==next) || (j<visits && j==next+1 && (gen()&1));
        const unsigned v=write ? j : next, w=Bank::word(v), k=Bank::epoch(v);
        assert(w < 2 && 2*k+w==v);
        for (unsigned r=0;r<4;++r) {
            unsigned &word=counter[r][w];
            if (write) {
                assert(word==64*k);
                std::array<unsigned,48> writers{};
                for (unsigned i=0;i<48;i++) writers[i]=i;
                std::shuffle(writers.begin(),writers.end(),gen);
                for (unsigned i:writers) {
                    const unsigned col=i/3, group=i%3;
                    for (unsigned p=2*col;p<2*col+2;p++) {
                        auto &tag=tags.at(address(r,v,p))[group];
                        assert(tag==0);
                        tag=1+32*(4*v+r)+p;
                        stores++;
                    }
                    assert(word<64*k+48);
                    ++word;
                }
            } else {
                assert(word==64*k+48);
                std::array<unsigned,32> live{};
                for (unsigned t=0;t<16;t++) {
                    const auto panel=transfer<true>(tile,v,t).panel ^ 30u;
                    for (unsigned p=panel;p<panel+2;p++) {
                        assert(++live.at(p)==1);
                        for (auto &tag:tags.at(address(r,v,p))) {
                            assert(tag==1+32*(4*v+r)+p);
                            tag=0;
                            ++reads;
                        }
                    }
                    if (t==11) {
                        // Returning the old 12-step prefix would permit
                        // overwrite of each of the last eight panels.
                        for (unsigned p=0;p<32;p++) {
                            if (!live[p] && tags.at(address(r,v+2,p))[0]) ++negative;
                        }
                    }
                }
                for (unsigned u=0;u<16;u++) assert(++word==64*k+49+u);
                assert(word==64*(k+1));
            }
        }
        if (write) ++j; else ++next;
    }
    for (auto x:tags) for (auto v:x) assert(!v);
    assert(reads==visits*4*32*3 && reads==stores && negative==visits*4*8);
    std::printf("Closing slots OK, %u writer tags, %u reads, %u premature returns caught\n",
                stores,reads,negative);
}

int main() { occupancy(); }
