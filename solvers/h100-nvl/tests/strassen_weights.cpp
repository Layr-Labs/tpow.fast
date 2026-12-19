// Can byte encoders adapt to the actual 2048 output pairs?
#include "hidden_weights.h"
#include <array>
#include <bitset>
#include <cassert>
#include <cstdio>
#include <numeric>

namespace {
constexpr unsigned n = amx::width, h = n / 2, group = 128;
using Point = std::array<int, 4>;
using Points = std::vector<Point>;

int64_t determinant(const std::array<Point, 4>& rows) {
    std::array<unsigned, 4> p{0, 1, 2, 3};
    int64_t result = 0;
    do {
        int64_t term = 1;
        for (unsigned i = 0; i < 4; ++i) {
            term *= rows[i][p[i]];
            for (unsigned j = 0; j < i; ++j)
                if (p[j] > p[i]) term = -term;
        }
        result += term;
    } while (std::next_permutation(p.begin(), p.end()));
    return result;
}

bool integral_slopes(const Points& points) {
    int64_t gcd = 0;
    for (unsigned base = 1; base + 3 < points.size(); base += 4) {
        std::array<Point, 4> rows{};
        for (unsigned r = 0; r < 4; ++r)
            for (unsigned c = 0; c < 4; ++c)
                rows[r][c] = points[base+r][c] - points[0][c];
        gcd = std::gcd(gcd, determinant(rows));
        if (gcd == 1) return true;
    }
    return false;
}

bool wide_enough(const Points& points) {
    for (unsigned c = 0; c < 4; ++c) {
        auto [lo, hi] = std::minmax_element(points.begin(), points.end(),
            [c](const Point& x, const Point& y) { return x[c] < y[c]; });
        if ((*hi)[c] - (*lo)[c] < 128) return false;
    }
    for (unsigned mask = 0; mask < 16; ++mask)
        for (unsigned a = 0; a < 4; ++a) for (unsigned b = a+1; b < 4; ++b) {
            auto witness = [=](Point x) {
                for (unsigned c = 0; c < 4; ++c) {
                    if (mask & (1u << c)) x[c] = -x[c];
                    if (x[c] < 0) return false;
                }
                return x[a] + x[b] >= 128;
            };
            if (std::none_of(points.begin(), points.end(), witness)) return false;
        }
    return true;
}

// Linear independence mod 2 implies independence over the rationals.
using Column = std::bitset<h>;
struct Basis {
    std::vector<Column> pivots = std::vector<Column>(h);
    bool insert(Column v) {
        for (unsigned i = 0; i < h; ++i) if (v[i]) {
            if (!pivots[i][i]) {
                pivots[i] = v;
                return true;
            }
            v ^= pivots[i];
        }
        return false;
    }
};

bool insert_lane(Basis& basis, const Points& points) {
    std::array<Column, 9> columns{};
    for (unsigned p = 0; p < h; ++p) {
        auto [a,b,c,d] = points[p];
        for (unsigned i = 0; i < 4; ++i) columns[i][p] = points[p][i] & 1;
        unsigned i = 4;
        for (int t : {a+d, c+d, a+b, c-a, b-d})
            columns[i++][p] = t < -128 || t > 127;
    }
    for (auto& v : columns) if (!basis.insert(v)) return false;
    return true;
}

void controls() {
    Points unit{{}, {1,0,0,0}, {0,1,0,0}, {0,0,1,0}, {0,0,0,1}};
    assert(integral_slopes(unit) && !wide_enough(unit));
    unit[1][0] = 2;
    assert(!integral_slopes(unit));
    unit[1][0] = 0;
    assert(!integral_slopes(unit));
    Points corners;
    for (unsigned m = 0; m < 16; ++m)
        corners.push_back({m&1 ? 64 : -64, m&2 ? 64 : -64, m&4 ? 64 : -64, m&8 ? 64 : -64});
    assert(wide_enough(corners));
    corners.pop_back();
    assert(!wide_enough(corners));
    Basis basis;
    assert(basis.insert(3) && basis.insert(5) && !basis.insert(6));
    assert(!insert_lane(basis, Points(h)));
}
} // namespace

int main() {
    controls();
    unsigned lanes = 0;
    for (unsigned sample = 0; sample < 3; ++sample) {
        uint8_t seed[32];
        for (unsigned i = 0; i < 32; ++i) seed[i] = uint8_t(i + 17 * sample);
        for (unsigned layer = 1; layer <= 4; ++layer) {
            const Bytes data = weights(tpow::seed_words(seed), layer);
            Points points(h);
            for (unsigned start = 0; start < h; start += group) {
                Basis basis;
                basis.insert(~Column{});
                for (unsigned k = start; k < start + group; ++k) {
                    for (unsigned p = 0; p < h; ++p) {
                        unsigned i = p*n + k;
                        points[p] = {int8_t(data[i]), int8_t(data[i+h]),
                                     int8_t(data[i+h*n]), int8_t(data[i+h*n+h])};
                    }
                    bool lattice = integral_slopes(points), span = wide_enough(points);
                    bool independent = insert_lane(basis, points);
                    if (!lattice || !span || !independent) {
                        std::fprintf(stderr, "sample=%u layer=%u k=%u lattice=%d span=%d rank=%d\n",
                                     sample, layer, k, lattice, span, independent);
                        return 1;
                    }
                    ++lanes;
                }
            }
        }
    }
    std::printf("ok %u lanes, %u groups of %u, rank %u each\n",
                lanes, lanes/group, group, 1+9*group);
}
