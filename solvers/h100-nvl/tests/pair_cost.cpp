// Host-only lower bound for Strassen products (W21+W22)X11 and
// (W11+W12)X22, with a common signed K pairing and one window per pair.
#include "hidden_weights.h"
#include <array>
#include <cassert>
#include <cstdio>
#include <numeric>

namespace {
constexpr unsigned n = amx::width;
using Histogram = std::array<uint16_t, 511>;

// Sums and differences of signed bytes each have 511 possible values.
// Shifting the whole histogram does not change the best byte window.
unsigned misses(const Histogram& h, unsigned samples) {
    unsigned inside = std::accumulate(h.begin(), h.begin()+256, 0u);
    unsigned best = inside;
    for (unsigned j = 256; j < h.size(); ++j) {
        inside += h[j];
        inside -= h[j-256];
        best = std::max(best, inside);
    }
    return samples - best;
}

unsigned pair_cost(const uint8_t* a, const uint8_t* b, unsigned samples) {
    Histogram sum{}, diff{};
    for (unsigned i = 0; i < samples; ++i) {
        const int x = int8_t(a[i]), y = int8_t(b[i]);
        ++sum[x+y+256];
        ++diff[x-y+255];
    }
    return std::min(misses(sum, samples), misses(diff, samples));
}

void check_windows() {
    std::array<uint8_t, 1024> a{}, b{};
    for (unsigned i=0; i<a.size(); ++i) {
        a[i] = uint8_t(137*i);
        b[i] = uint8_t(31*i + (i>>2));
    }
    for (unsigned length : {1u, 32u, 255u, 1024u}) {
        unsigned best = length;
        for (int sign : {-1,1})
            for (int low=-256; low<=0; ++low) {
                unsigned outside = 0;
                for (unsigned i=0; i<length; ++i) {
                    int v = int8_t(a[i]) + sign*int8_t(b[i]);
                    outside += v < low || v >= low+256;
                }
                best = std::min(best, outside);
            }
        assert(pair_cost(a.data(),b.data(),length)==best);
    }
}
} // namespace

int main() {
    check_windows();
    uint8_t seed[32];
    std::iota(seed, seed+32, 0);
    for (unsigned l=1; l<=4; ++l) {
        const auto cols = transpose(weights(tpow::seed_words(seed), l));
        std::array<unsigned,n> cheapest;
        cheapest.fill(n);
        for (unsigned i=0; i<n; ++i)
            for (unsigned j=0; j<i; ++j) {
                unsigned cost = pair_cost(&cols[i*n], &cols[j*n], n);
                cheapest[i] = std::min(cheapest[i], cost);
                cheapest[j] = std::min(cheapest[j], cost);
            }
        // Each edge of a matching is counted at both endpoints. Letting
        // endpoints pick inconsistent partners only lowers the cost.
        const auto sum = std::accumulate(cheapest.begin(),cheapest.end(),0u);
        std::printf("L%u min=%u sum=%u overflow_floor=%.5f%% extra_half_products=%.6f\n",
                    l, *std::min_element(cheapest.begin(),cheapest.end()), sum,
                    100.0*sum/(n*n), 2.0*sum/(n*n));
        std::fflush(stdout);
    }
}
