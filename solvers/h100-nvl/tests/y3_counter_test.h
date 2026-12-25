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
    // Use the time budget for the regular and supplemental visits.
    // Check the prefix and all suffix dimensions, including partial grids.
    for (unsigned n = 1; n <= max_steps; ++n) {
        const unsigned packets = balanced_packets(n);
        const unsigned regular = n-packets;
        assert(65u*packets<=2u*regular);
        assert(65u*(packets+1u)>2u*(regular-1u));
        assert((packets!=0)==(n>=34u));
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

// Count every supplemental row and both column owners in L3 and L4.
// The two directions of the column walk must visit each bit once.
static void closing_suffix() {
    constexpr unsigned steps=264u*kLayerK;
    unsigned adjusted=0,different=0;
    unsigned long long strips=0,steps_done=0;
    for (unsigned v=1;v<=steps;v++) {
        const unsigned p=balanced_packets(v),r=v-p;
        adjusted+=p!=v*308u/steps;
        different+=p!=v*307u/steps;
        assert(32u*p<=256u*kLayerK);
        assert(4u*p<=32u*kLayerK);
        assert(r*4u+p*4u==v*4u);
        unsigned cols=0;
        for (unsigned it=0;it<32u*p;it++) {
            const unsigned idx=it>>3,strip=r+(idx>>2),q3=idx&3u;
            assert(strip==r+(it>>5) && strip<v);
            const unsigned part_row=4u*r+idx;
            assert(part_row==4u*strip+q3 && part_row<4u*v);
            for (unsigned lane=0;lane<2;lane++) {
                const unsigned c=supplemental_col(it,lane);
                assert(c<16u && !(cols&(1u<<c)));
                cols|=1u<<c;
                if (it && !(it&7u)) assert(c==supplemental_col(it-1u,lane));
            }
            if ((it&7u)==7u) {
                assert(cols==65535u);
                cols=0;
            }
        }
        assert(!cols);
        strips+=p;
        steps_done+=32u*p;
        for (unsigned slack=0;slack<48;slack++) {
            unsigned valid=48u*v-slack;
            assert(v==(valid+47u)/48u);
            if (p) assert(48u*r<valid && valid<=48u*v);
        }
    }
    if (kLayerK==39u) {
        assert(adjusted==3323u && different==1847u);
        assert(balanced_packets(steps)==307u);
    }
    std::printf("Closing budget, %u changed lengths, %u vs proportional, %llu packets, %llu steps OK\n",
                adjusted,different,strips,steps_done);
}

int main() {
    closing_suffix();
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
