// Independent screen for exact channel permutations. This measures a
// Hamming-distance model, not Hopper energy or elapsed time.
#include "hidden_weights.h"
#include "../wire_layout.h"
#include "channel_check.h"
#include "sparse_screen.h"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>
#include <cstring>
#include <numeric>
#include <vector>

namespace {
constexpr unsigned n = amx::width;
using Order = std::array<unsigned, n>;
using Matrix = std::vector<uint16_t>;

Matrix distances(const Bytes& data) {
    Matrix d(n * n);
    for (unsigned i = 0; i < n; ++i) {
        for (unsigned j = 0; j < i; ++j) {
            unsigned bits = 0;
            for (unsigned k = 0; k < n; k += 8) {
                uint64_t a, b;
                std::memcpy(&a, &data[i*n + k], 8);
                std::memcpy(&b, &data[j*n + k], 8);
                bits += __builtin_popcountll(a ^ b);
            }
            d[i*n + j] = d[j*n + i] = uint16_t(bits);
        }
    }
    return d;
}

// Each consecutive path of length B has B-1 distinct sources. Give each
// source its absolute nearest neighbor and waive the most expensive tails.
// Reusing a destination is allowed in the relaxation, never in the solver.
uint64_t lower_bound_cost(const Matrix& d, unsigned span) {
    Order nearest;
    for (unsigned i = 0; i < n; ++i) {
        nearest[i] = n * 8;
        for (unsigned j = 0; j < n; ++j)
            if (i != j) nearest[i] = std::min(nearest[i], unsigned(d[i*n + j]));
    }
    std::sort(nearest.begin(), nearest.end());
    return std::accumulate(nearest.begin(), nearest.end() - n / span, uint64_t(0));
}

Order baseline(const Matrix& rows) {
    Order p{};
    std::array<bool, n> used{};
    for (unsigned base = 0; base < n; base += 1024) {
        p[base] = base;
        used[base] = true;
        for (unsigned i = base + 1; i < base + 1024; ++i) {
            int best = 256;
            for (unsigned j = base; j < base + 1024; ++j) {
                if (used[j]) continue;
                int q = std::clamp((int(rows[p[i-1]*n + j]) - 15744) >> 2, 0, 255);
                if (q < best) { best = q; p[i] = j; }
            }
            assert(best < 256);
            used[p[i]] = true;
        }
    }
    return p;
}

// Assign rows in order. Charge any already assigned neighbors on the K
// axis in the *following* hidden layer, in its actual packed byte order.
Order joint(const Matrix& rows, const Matrix& cols, const Order& packed) {
    Order p{};
    std::array<bool, n> used{};
    for (unsigned i = 0; i < n; ++i) {
        const auto* prev = i % 256 ? &rows[p[i-1] * n] : nullptr;
        const unsigned k = packed[i];
        const unsigned left = k % 32 ? wire::logical(k-1) : n;
        const unsigned right = k % 32 != 31 ? wire::logical(k+1) : n;
        const auto* a = !cols.empty() && left < i ? &cols[p[left] * n] : nullptr;
        const auto* b = !cols.empty() && right < i ? &cols[p[right] * n] : nullptr;
        unsigned best = ~0u;
        for (unsigned j = 0; j < n; ++j) {
            if (used[j]) continue;
            unsigned cost = (prev ? prev[j] : 0) + (a ? a[j] : 0) + (b ? b[j] : 0);
            if (cost < best) { best = cost; p[i] = j; }
        }
        assert(!used[p[i]]);
        used[p[i]] = true;
    }
    return p;
}

struct Score {
    uint64_t row = 0, col = 0;
    void add(const Order& p, const Matrix& rows, const Matrix& cols) {
        for (unsigned i = 1; i < n; ++i) {
            if (i % 256) row += rows[p[i-1]*n + p[i]];
            if (!cols.empty() && i % 32)
                col += cols[p[wire::logical(i-1)]*n + p[wire::logical(i)]];
        }
    }
    uint64_t total() const { return row + col; }
};
} // namespace

int main() {
    switching::check_sweep();
    check_rank_certificate();
    Order identity, packed{};
    std::iota(identity.begin(), identity.end(), 0u);
    for (unsigned i = 0; i < n; ++i) packed[wire::logical(i)] = i;
    for (unsigned i = 0; i < n; ++i) assert(wire::logical(packed[i]) == i);
    for (unsigned sample = 0; sample < 3; ++sample) {
        uint8_t seed[32];
        for (unsigned i = 0; i < 32; ++i) seed[i] = uint8_t(17 * sample + i);
        const auto sw = tpow::seed_words(seed);
        Score raw, current, candidate, floor;
        std::array<Order,4> order, original;
        auto w = weights(sw, 1);
        for (unsigned l = 1; l <= 4; ++l) {
            const auto zeros = std::count(w.begin(), w.end(), 0);
            const bool full = certify(w, n);
            std::printf("seed=%u L%u full_rank=%s zeros=%zu/%u\n",
                        sample, l, full ? "yes" : "unknown", size_t(zeros), n*n);
            auto rows = distances(w);
            if (l < 4) w = weights(sw, l+1);
            auto cols = l < 4 ? distances(transpose(w)) : Matrix{};
            original[l-1] = baseline(rows);
            order[l-1] = joint(rows, cols, packed);
            for (auto perm : {order[l-1], original[l-1]}) {
                std::sort(perm.begin(), perm.end());
                assert(perm == identity);
            }
            raw.add(identity, rows, cols);
            current.add(original[l-1], rows, cols);
            candidate.add(order[l-1], rows, cols);
            floor.row += lower_bound_cost(rows, 256);
            if (!cols.empty()) floor.col += lower_bound_cost(cols, 32);
        }
        assert(floor.row <= candidate.row && floor.col <= candidate.col);
        assert(floor.row <= current.row && floor.col <= current.col);
        auto report = [&](const char* name, Score s) {
            std::printf("seed=%u %-10s row=%llu K=%llu total=%llu reduction_vs_current=%.5f%%\n",
                        sample, name, (unsigned long long)s.row, (unsigned long long)s.col,
                        (unsigned long long)s.total(), 100.0 * (1.0 - double(s.total()) / current.total()));
        };
        report("natural", raw);
        report("current", current);
        report("joint", candidate);
        report("relaxed", floor);
        std::fflush(stdout);
        if (!sample) {
            check_order(seed, original, true);
            check_order(seed, order, false);
            std::puts("ok unit 0 canonical digest under both orders");
        }
    }
}
