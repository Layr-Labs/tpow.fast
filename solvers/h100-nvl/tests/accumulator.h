#pragma once
#include "../dual_model.cuh"
#include <algorithm>
#include <cassert>
#include <cstdio>
#include <vector>

namespace switching {
struct Step { uint32_t before, after; };

inline uint64_t count(const std::vector<Step>& steps, uint32_t offset, uint32_t mask = ~0u) {
    uint64_t bits = 0;
    for (auto s : steps)
        bits += __builtin_popcount(((s.before + offset) ^ (s.after + offset)) & mask);
    return bits;
}

// Bit j of (a+x) XOR (b+x) repeats every 2^j. Within that period each
// operand flips once. Accumulate the two changes, then prefix-sum once per bit.
inline std::vector<int> sweep(const std::vector<Step>& steps, unsigned bits) {
    assert(bits && bits <= 21 && steps.size() <= 16u * 4096 * 128);
    std::vector<int> score(1u << (bits - 1));
    for (unsigned j = 0; j < bits; ++j) {
        const unsigned period = 1u << j;
        std::vector<int> delta(period + 1);
        for (auto s : steps) {
            unsigned a = period - (s.before & (period - 1));
            unsigned b = period - (s.after & (period - 1));
            int initial = ((s.before ^ s.after) >> j) & 1;
            delta[0] += initial;
            delta[std::min(a,b)] += 1 - 2 * initial;
            delta[std::max(a,b)] -= 1 - 2 * initial;
        }
        for (unsigned i = 1; i < period; ++i) delta[i] += delta[i-1];
        for (unsigned i = 0; i < score.size(); ++i) score[i] += delta[i & (period-1)];
    }
    return score;
}

inline void check_sweep() {
    std::vector<Step> sample{{0,0}, {0,1}, {~0u,0}, {0x7fffffffu,0x80000000u}};
    for (unsigned i = 0; i < 128; ++i) sample.push_back({i * 193827u, ~i * 17u});
    auto scores = sweep(sample, 12);
    for (unsigned i = 0; i < 4096; ++i)
        assert(unsigned(scores[i % scores.size()]) == count(sample, i, 4095));
}

inline void report(unsigned layer, const std::vector<Step>& steps) {
    constexpr unsigned bits = 21;
    const auto scores = sweep(steps, bits);
    const auto floor = std::min_element(scores.begin(), scores.end());
    const auto current = count(steps, amx::kHiddenOffset);
    for (unsigned offset : {0u, amx::kHiddenOffset, unsigned(floor - scores.begin()), 0xfff00005u}) {
        assert(count(steps, offset, (1u << bits)-1) == unsigned(scores[offset % scores.size()]));
    }
    std::printf("L%u K32 steps=%zu zero=%llu current=%llu low21_floor=%d max_saving=%.5f%%\n",
                layer, steps.size(), (unsigned long long)count(steps,0),
                (unsigned long long)current, *floor, 100.0 * (1.0 - double(*floor) / current));
}
} // namespace switching
