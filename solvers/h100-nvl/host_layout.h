#pragma once
#include <stdint.h>

// Only the VNNI worker uses these choices. All sizes count 16-row units.
// A 64-column by 4096-deep weight panel is 256 KiB. Chunks of 3, 6
// and 12 units supply 192, 384 and 768 KiB of activations. A short
// stripe lets several chunks reuse weights before moving to the next
// column interval. Over a return traversal some panels may remain hot.
namespace host_layout {
enum Prefetch : unsigned { All, First, Off };
struct Tile {
    unsigned chunk, stripe;
    Prefetch prefetch;
    constexpr unsigned hi(unsigned lo) const {
        return lo + stripe < 64 ? lo + stripe : 64;
    }
    constexpr bool ahead(unsigned b) const {
        return prefetch == All || (prefetch == First && b == 0);
    }
};
constexpr unsigned claim(unsigned level) { return level == 0 ? 24u : level == 1 ? 12u : 3u; }
constexpr unsigned level_for(unsigned units) { return units > 12 ? 0u : units > 3 ? 1u : 2u; }
constexpr Tile bulk[] = {
    {12,0,All}, {6,0,All}, {9,0,All}, {12,0,Off},
    {6,1,Off}, {12,1,Off}, {3,1,Off},
    {3,2,First}, {6,2,First}, {12,2,First}, {6,2,All},
    {3,3,First}, {6,3,First}, {12,3,First}, {6,3,Off},
    {6,4,First}, {6,4,All}, {12,4,All}, {6,6,First}, {12,8,First}
};
constexpr Tile middle[] = {
    {12,0,All}, {12,0,Off}, {6,0,All}, {3,1,Off}, {6,1,Off},
    {3,2,First}, {6,2,First}, {6,2,All}, {6,3,First}, {6,4,All}, {6,4,First}
};
constexpr Tile final[] = {{3,0,All},{3,0,Off}};

template<unsigned N>
constexpr bool fits(const Tile (&plans)[N], unsigned cap, unsigned max_job, unsigned bytes) {
    for (auto p : plans) {
        if (!p.chunk || p.chunk % 3 || p.chunk > max_job || p.stripe > 64) return false;
        const unsigned chunks = (cap + p.chunk - 1) / p.chunk;
        const unsigned slots = p.stripe ? 2 * chunks : chunks + 1;
        if (chunks > 8 || slots * p.chunk * 65536u > bytes) return false;
    }
    return true;
}

// Screen layouts with equal numbers of claims, then compare the top
// three on two further, disjoint windows of the dummy model. The second
// comparison reverses the running order. Only use a fully measured round.
// The evaluator returns zero for a truncated run or an invalid result.
template<unsigned N, class Measure>
Tile choose(const Tile (&plans)[N], unsigned n, Measure measure) {
    constexpr unsigned finalists = N < 3 ? N : 3;
    unsigned rank[finalists]{};
    uint64_t cost[finalists]{};
    for (unsigned i = 0; i < N; ++i) {
        uint64_t t = measure(plans[i], 0u, n);
        if (!t) return plans[rank[0]];
        for (unsigned j = 0; j < finalists; ++j) {
            if (!cost[j] || t < cost[j]) {
                for (unsigned k = finalists - 1; k > j; --k) {
                    cost[k] = cost[k-1]; rank[k] = rank[k-1];
                }
                cost[j] = t; rank[j] = i;
                break;
            }
        }
    }
    uint64_t total[finalists]{};
    for (unsigned pass = 0; pass < 2; ++pass) {
        for (unsigned j = 0; j < finalists; ++j) {
            const unsigned k = pass ? finalists - 1 - j : j;
            const uint64_t dt = measure(plans[rank[k]], n + pass * 2 * n, 2 * n);
            if (!dt) return plans[rank[0]];
            total[k] += dt;
        }
    }
    unsigned best = 0;
    for (unsigned j = 1; j < finalists; ++j) if (total[j] < total[best]) best = j;
    return plans[rank[best]];
}
} // namespace host_layout
