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

static void check_clear() {
    // All possible assignments are permutations of the three producer
    // clusters. Check each local rank using the actual route functions.
    constexpr unsigned max_steps = kLayerK*264u;
    unsigned clears = 0;
    for (unsigned v = 0; v < max_steps; ++v) {
        bool seen[48*128] = {};
        for (unsigned lc = 4; lc < 7; ++lc) {
            for (unsigned rank = 0; rank < 16; ++rank) {
                unsigned row = front_row(rank), col = (lc-4)*4 + front_col(rank);
                unsigned meta = 1u | (row<<2) | (col<<4);
                for (unsigned tid = 128; tid < 256; ++tid) {
                    const unsigned offset = clear_vector(v,meta,tid);
                    const unsigned unit = offset/128;
                    assert(unit/12 == 4*v + row);
                    assert(unit%12 == col && offset%128 == tid-128);
                    const unsigned in = offset - 48*128*v;
                    assert(in < 48*128 && !seen[in]);
                    seen[in] = true;
                    ++clears;
                }
            }
        }
        for (bool b : seen) assert(b);
    }
    // The CUDA 13 producer balance moves four packets to the regular path.
    // Check the prefix and all suffix dimensions, including partial grids.
    for (unsigned n = 1; n <= max_steps; ++n) {
        const unsigned packets = n*(8*kLayerK-4)/max_steps;
        const unsigned first = (n-packets)*48*128;
        const unsigned lines = packets*768;
        assert(first + 8*lines == n*48*128);
        assert(first%8 == 0 && n*48*128 <= max_steps*48*128);
        const unsigned grid = (lines+2047)/2048;
        assert(grid*2048 >= lines && grid*2048 < lines+2048);
    }
    bool line[2048][8] = {};
    for (unsigned tid = 0; tid < 128; ++tid) {
        for (unsigned k = tid/32; k < 512; k += 4) {
            const unsigned i = k*4u + (tid%32)/8;
            assert(!line[i][tid%8]);
            line[i][tid%8] = true;
        }
    }
    for (auto& block : line) for (bool b : block) assert(b);
    std::printf("L3 clear, %u vectors and %u bundle lengths OK\n", clears, max_steps);
}

int main() {
    check_clear();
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
