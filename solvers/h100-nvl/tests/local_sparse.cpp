// Full-domain 3-to-4 recoding test on actual hidden weight bytes.
#include "hidden_weights.h"
#include <array>
#include <cassert>
#include <cstdio>

namespace {
constexpr unsigned n = amx::width;
constexpr unsigned p = 7;
// Six choices of two lanes span at most six planes through the origin.
// Each plane after the first shares at least one line with the first.
constexpr unsigned cap = p*p + 5*(p*p-p);

unsigned distinct(const uint8_t* a, const uint8_t* b, const uint8_t* c, unsigned rows) {
    auto residue = [](uint8_t v) { return unsigned(int8_t(v)+128*p) % p; };
    std::array<bool,p*p*p> seen{};
    unsigned count = 0;
    for (unsigned i=0; i<rows; ++i) {
        unsigned key = (residue(a[i])*p + residue(b[i]))*p + residue(c[i]);
        if (!seen[key]) { seen[key] = true; ++count; }
    }
    return count;
}

void check_planes() {
    // Six distinct planes z = s*y in F7 attain the cap.
    std::array<uint8_t,6*p*p> a{}, b{}, c{};
    for (unsigned i=0; i<a.size(); ++i) {
        a[i] = uint8_t(i%p);
        b[i] = uint8_t(i/p%p);
        c[i] = uint8_t(int(i/(p*p)*b[i])-int(5*p));
    }
    assert(distinct(a.data(),b.data(),c.data(),a.size()) == cap);
}
} // namespace

int main() {
    check_planes();
    for (unsigned trial=0; trial<3; ++trial) {
        uint8_t seed[32];
        for (unsigned i=0; i<32; ++i) seed[i] = uint8_t(i+17*trial);
        for (unsigned l=1; l<=4; ++l) {
            auto cols = transpose(weights(tpow::seed_words(seed),l));
            unsigned least = p*p*p;
            for (unsigned k=0; k<n; ++k)
                least = std::min(least, distinct(&cols[k*n], &cols[(k+1)%n*n], &cols[(k+2)%n*n], n));
            std::printf("sample=%u L%u min_triple_residues=%u cap=%u\n",trial,l,least,cap);
            if (least <= cap) return 1; // A triple needs further analysis.
        }
    }
}
