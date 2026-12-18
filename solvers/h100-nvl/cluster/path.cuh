#pragma once
#include "schedule.cuh"

namespace tpow_dsm {
// Seven main clusters take 512 rows per strip. The middle cluster
// takes 256. Six pairs take 256 per pair, in 128-row blocks.
struct Assignment {
    unsigned main, middle, per_pair;
    constexpr unsigned middle_row() const { return main * 512; }
    constexpr unsigned edge_row() const { return middle_row() + middle * 256; }
    constexpr unsigned edge_tiles() const { return per_pair * tpow_schedule::kSideBlocks; }
    constexpr bool valid() const {
        using namespace tpow_schedule;
        return main >= kMainBlocks / 16 && middle && per_pair && middle_row() % kActRows == 0 &&
               edge_row() % kActRows == 0 && edge_row() + edge_tiles() * 128 == kRows &&
               2 * edge_tiles() * 128 <= kRows;
    }
};

// Equal work or one to two more full main strips per cluster. The
// alternatives shorten the side pairs, the middle cluster, or both.
// Every boundary stays on a complete 384-row embedding strip.
constexpr Assignment assignments[] = {{336, 48, 12}, {342, 48, 10}, {342, 42, 11}, {348, 42, 9}};
constexpr unsigned nassignments = sizeof(assignments) / sizeof(assignments[0]);
constexpr bool all_valid() {
    for (auto a : assignments)
        if (!a.valid()) return false;
    return true;
}
static_assert(tpow_schedule::kMainBlocks == 112 && tpow_schedule::kMidBlocks == 8 &&
              tpow_schedule::kSideBlocks == 12 && all_valid());

// A prepared bundle has contiguous SW64 input rows and partials.
// Each main strip needs 512 rows, the mid strip 256. Six 2-CTA pairs
// take 1,536 rows per iteration. No 384-row embedding is addressed.
constexpr Assignment equal_bundle{1344, 192, 48};
constexpr unsigned bundle_rows = tpow_schedule::kRows * 4;
constexpr bool covers_bundle(Assignment a) {
    return a.main >= 7 && a.middle && a.per_pair && a.edge_row() + a.edge_tiles() * 128 == bundle_rows &&
           2 * a.edge_tiles() * 128 <= tpow_schedule::kRows;
}
static_assert(covers_bundle(equal_bundle));

// Scale all three streams to the same unit. Their calibration grids
// have 48 strips on the busiest main cluster, 48 middle strips and
// 12 iterations on each side pair. A complete bundle has four grids.
inline double bundle_cost(Assignment v, double main, double middle, double pair) {
    const double a = ((v.main + 6) / 7) * main;
    const double b = v.middle * middle;
    const double c = (4 * v.per_pair) * pair;
    return a > b ? (a > c ? a : c) : (b > c ? b : c);
}
inline Assignment fit_bundle(double main, double middle, double pair) {
    auto chosen = equal_bundle;
    const auto cost = [&](Assignment v) { return bundle_cost(v, main, middle, pair); };
    if (!(main > 0 && middle > 0 && pair > 0)) return chosen;
    double best = cost(chosen);
    // For a fixed number of pair jobs and a maximum number of
    // main strips on any cluster, take as many main strips as fit.
    // Reducing the middle count can only reduce the maximum time.
    for (unsigned e = 1; e <= tpow_schedule::kRows / (2 * 12 * 128); ++e) {
        const unsigned total = bundle_rows / 256 - 6 * e;
        const unsigned last = (total - 2) / 2;
        for (unsigned r = 1; r <= (last + 6) / 7; ++r) {
            const unsigned m = 7 * r < last ? 7 * r : last;
            Assignment a{m, total - 2 * m, e};
            const double t = cost(a);
            if (t < best) {
                best = t;
                chosen = a;
            }
        }
    }
    return chosen;
}
} // namespace tpow_dsm
