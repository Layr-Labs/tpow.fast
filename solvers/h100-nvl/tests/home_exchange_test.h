#ifdef TPOW_SPLIT_TEST
// Inject both versions of the host grouping loop per memory/README.md.
// No CUDA needed. Check addresses through the unchanged virtual layout.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "schedule.cuh"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <iterator>
#include <random>
constexpr size_t kHomeRun = 16, kHomePairs = 5152;
constexpr size_t kOwnGroups = kHomePairs / kHomeRun;
constexpr size_t pages = 6 * kHomePairs;
// INSERT_REFINE
template<unsigned Width>
static unsigned score(const uint8_t* order) {
    constexpr size_t kHandlePages = Width, kHandlesPerPlane = kHomeRun / Width;
    constexpr size_t kActOwn = pages / kHandlePages;
    constexpr unsigned c_home_bits[kHomePairs/32]{};
    // INSERT_CHOICE
    bool seen[kActOwn]{};
    for (size_t j = 0; j < kActOwn; ++j) {
        assert(place[j] < kActOwn && !seen[place[j]]);
        assert(order || place[j] == j);
        seen[place[j]] = true;
    }
    unsigned votes[kHomePairs]{};
    for (size_t q = 0; q < pages; ++q) {
        size_t pair = q / (6*kHomeRun)*kHomeRun + q % kHomeRun;
        size_t h = place[q/Width];
        if (order) votes[pair] += order[h*Width+q%Width];
    }
    unsigned remote = 0;
    for (unsigned j = 0; j < kHomePairs; ++j) {
        assert(((bits[j>>5] >> (j&31)) & 1u) == unsigned(order && votes[j] < 3));
        remote += std::min(votes[j],6-votes[j]);
    }
    return remote;
}
int main() {
    assert(!score<8>(nullptr) && !score<16>(nullptr));
    uint8_t order[pages];
    std::mt19937 gen(80853);
    for (unsigned mode = 0; mode < 6; ++mode) {
        unsigned a = 0, b = 0, wins = 0, ties = 0;
        for (unsigned t = 0; t < 16; ++t) {
            for (size_t h = 0; h < pages / 16; ++h) {
                unsigned pattern = mode == 0 ? 0u : (gen()&1) ? 0x6996u : 0x9669u;
                if (mode == 2) pattern ^= 1u << (gen()&15);
                if (mode == 3) pattern ^= (1u << (gen()&15)) | (1u << (gen()&15));
                if (mode == 4) pattern = gen();
                if (mode == 5) pattern = (pattern & 255) | ((gen()&1) ? 0x6900u : 0x9600u);
                for (unsigned q = 0; q < 16; ++q) order[h*16+q] = (pattern >> q) & 1u;
            }
            unsigned x = score<16>(order), y = score<8>(order);
            a += x; b += y; wins += y < x; ties += y == x;
        }
        std::printf("Patterns %u, minority totals %u -> %u of %zu, better %u same %u\n",
                    mode,a,b,16*pages,wins,ties);
    }
}
// END_SPLIT_TEST
#else
// Compile as instructed in memory/README.md. Use the actual host mapping
// loop twice, with and without the post-pass. No CUDA allocation required.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "schedule.cuh"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <random>
using namespace tpow_schedule;

constexpr unsigned kHomeRun = 16, kHomePairs = 5152;
constexpr unsigned kOwnGroups = kHomePairs / kHomeRun;
constexpr unsigned kActOwn = kOwnGroups * 6;
struct Map {
    unsigned c_home_bits[kHomePairs/32];
    unsigned handles[kActOwn];
    unsigned remote = 0;
    unsigned swaps_gain = 0;
};
template<bool Exchange>
static Map arrange(const uint8_t* order) {
    Map out{};
    unsigned (&c_home_bits)[kHomePairs/32] = out.c_home_bits;
    // INSERT_ORDER
    bool found[kActOwn]{};
    for (unsigned j = 0; j < kActOwn; ++j) {
        const unsigned p = place[j];
        assert(p < kActOwn && !found[p]);
        found[p] = true;
        out.handles[j] = p;
        if (!order) assert(j == p);
    }
    for (unsigned i = 0; i < kHomePairs; ++i) {
        unsigned ones = 0;
        if (order) for (unsigned x = 0; x < 6; ++x) {
            unsigned h = place[(i/kHomeRun)*6+x];
            ones += order[kHomeRun*h+i%kHomeRun];
        }
        unsigned bit = (bits[i/32] >> (i%32)) & 1;
        assert(bit == unsigned(order && ones < 3));
        out.remote += std::min(ones,6-ones);
        c_home_bits[i/32] = bits[i/32];
    }
    return out;
}

static void check_gain() {
    // All choices of observed bits for two complete groups, including ties.
    for (unsigned word = 0; word < 4096; ++word) {
        unsigned a = word & 1, b = (word >> 6) & 1;
        int x = __builtin_popcount((word>>1) & 31);
        int y = __builtin_popcount(word>>7);
        auto cost = [](int s){ return std::min(s,6-s); };
        int change = cost(x+a)+cost(y+b)-cost(x+b)-cost(y+a);
        assert(change == 2*HomeExchange::gain(a,b,x>=3,y>=3));
    }
}

int main() {
    check_gain();
    auto none = arrange<true>(nullptr);
    assert(none.remote == 0);
    uint8_t order[kActOwn*kHomeRun]{};
    std::mt19937 gen(15561);
    for (unsigned mode = 0; mode < 5; ++mode) {
        unsigned before = 0, after = 0;
        for (unsigned trial = 0; trial < 5; ++trial) {
            for (unsigned h = 0; h < kActOwn; ++h) {
                unsigned pattern = mode == 0 ? 0u : (gen()&1) ? 0x6996u : 0x9669u;
                if (mode == 2) pattern ^= 1u << (gen()%16);
                if (mode == 3) pattern ^= ((1u << (gen()%16)) | (1u << (gen()%16)));
                if (mode == 4) pattern = gen();
                for (unsigned i = 0; i < 16; ++i) order[h*16+i] = (pattern >> i)&1;
            }
            const auto prior = arrange<false>(order);
            const auto post = arrange<true>(order);
            assert(post.remote <= prior.remote);
            assert(prior.remote-post.remote == post.swaps_gain);
            if (prior.remote == post.remote)
                assert(std::equal(prior.handles,prior.handles+kActOwn,post.handles));
            before += prior.remote;
            after += post.remote;
        }
        if (mode >= 2) assert(after < before);
        std::printf("Synthetic page pattern %u, minority pages %u -> %u of %u\n",
                    mode,before,after,5*kActOwn*kHomeRun);
    }
}
#endif
