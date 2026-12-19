#include "route_models.h"
#include "../wire_layout.h"
#include <cassert>
#include <cstdio>
#include <vector>

using namespace tpow_schedule;

static void check_distance() {
    constexpr unsigned size = 1024;
    std::vector<unsigned char> writes(size * size);
    for (unsigned y = 0; y < 8; ++y) {
        for (unsigned x = 0; x < 17; ++x) {
            auto tile = wire::distance_tile(x, y);
            assert(tile.col <= tile.row && tile.row < 16);
            for (unsigned tid = 0; tid < 128; ++tid) {
                for (unsigned i = 0; i < 32; ++i) {
                    unsigned r = tile.row * 64 + tid / 64 * 32 + i / 16 * 16 +
                                 tid % 32 / 4 + (i / 2 % 2) * 8;
                    unsigned c = tile.col * 64 + tid / 32 % 2 * 32 + i / 4 % 4 * 8 +
                                 tid % 4 * 2 + i % 2;
                    ++writes[r * size + c];
                    if (tile.row != tile.col) ++writes[c * size + r];
                }
            }
        }
    }
    for (auto count : writes) assert(count == 1);
}

// WG2 can still have every permitted group outstanding after a wait.
// Track slab ownership in submission order, including the final W5 copy.
template<bool Head>
static void check_retirement() {
    constexpr unsigned groups = kGroupsPerStage<Head>;
    static_assert(Head ? groups == 2 : (groups == 1 || groups == 2));
    unsigned committed = 0, retired = 0, end[2] = {};
    for (unsigned t = 0; t < 16; ++t) {
        const unsigned slot = t % 2;
        assert(end[slot] <= retired);
        committed += groups;
        end[slot] = committed;
        if (!slot) continue;
        retired = committed - groups;
        assert(end[0] == retired && end[1] > retired);
        if (Head && t == 15) {
            // The reversed first half of slot 1 must finish before reuse.
            retired = committed - 1;
            assert(retired == end[0] + 1 && end[1] > retired);
        }
        retired = committed;
    }
    assert(retired == 16*groups);
}

template<int M, int N>
static void check_grid(unsigned base, unsigned count, unsigned steps, std::vector<unsigned>& writes) {
    for (unsigned block = base; block < base + count; ++block) {
        unsigned last_row = ~0u, last_col = ~0u, panels[2] = {};
        unsigned prefetched = 1; // Stage zero is primed before the first tile.
        for (unsigned it = 0; it < steps; ++it) {
            const auto tile = tile_at<M, N>(block, it, steps);
            assert(tile.col < 16 && tile.row < writes.size() / 16);
            ++writes[tile.row * 16 + tile.col];
            assert(tile.load_bias == (tile.col != last_col));
            for (unsigned t = 0; t < 16; ++t) {
                // The producer issues one stage ahead, crossing the tile boundary
                // only at t=15. Compare its two indices with a linear reference.
                const unsigned next_it = it + (t + 1) / 16;
                const unsigned next_t = (t + 1) % 16;
                if (next_it < steps) {
                    const auto issued = tile_at<M,N>(block, next_it, steps);
                    const auto expected = tile_at<M,N>(block, prefetched / 16, steps);
                    assert(next_t == prefetched % 16);
                    assert(issued.row == expected.row && issued.col == expected.col && issued.bank == expected.bank);
                    assert(issued.x_evict_first == expected.x_evict_first);
                    for (bool head : {false,true}) {
                        const auto got = head ? transfer<true>(issued,next_it,next_t)
                                              : transfer<false>(issued,next_it,next_t);
                        const auto ref = head ? transfer<true>(expected,prefetched/16,prefetched%16)
                                              : transfer<false>(expected,prefetched/16,prefetched%16);
                        assert(got.panel == ref.panel && got.bytes == ref.bytes);
                        assert(got.x == ref.x && got.w == ref.w && got.bias == ref.bias);
                    }
                    ++prefetched;
                } else {
                    assert(it + 1 == steps && t == 15 && prefetched == 16*steps);
                }
                const auto tx = transfer<false>(tile, it, t);
                const auto head = transfer<true>(tile, it, t);
                if (!tx.x || !tx.w) assert(it && panels[t % 2] == tx.panel);
                if (!tx.x) assert(tile.row == last_row);
                if (!tx.w) assert(tile.col == last_col);
                if (!head.x) assert(!tx.x && t == 0);
                assert(head.w == tx.w && head.panel == tx.panel);
                assert(act_offset_tile(tx.panel, tile.row) == act_offset(tx.panel, tile.row * 192));
                panels[t % 2] = tx.panel;
            }
            last_row = tile.row;
            last_col = tile.col;
        }
        assert(prefetched == 16*steps);
    }
}

int main() {
    check_distance();
    check_retirement<false>();
    check_retirement<true>();
    static_assert(wire::descriptor_high<64>() == ((2ull << 62) | (32ull << 32)));
    static_assert(wire::descriptor_high<128>() == ((1ull << 62) | (64ull << 32)));
    for (unsigned j = 0; j < 4; ++j)
        assert((wire::activation_step<64, 64>(j) == (j / 2) * 256 + (j % 2) * 2));
    bool seen[4096] = {};
    for (unsigned k = 0; k < 4096; ++k) {
        const unsigned tid = k / 16, i = k % 16;
        const unsigned prior = (tid / 4) * 64 + tid % 4 * 2 + i / 2 * 8 + i % 2;
        assert(wire::logical(k) == prior && !seen[prior]);
        seen[prior] = true;
    }
    for (unsigned valid = 1; valid <= 4 * kGridUnits; ++valid) {
        unsigned prior = valid / 12672 * 12672 + (valid % 12672 + 791) / 792 * 792;
        assert(padded_units(valid) == prior && prior >= valid && prior <= 4 * kGridUnits);
    }
    for (unsigned steps = 8; steps <= 128; steps += 8) {
        for (bool portable : {false, true}) {
            std::vector<unsigned> writes(steps * kUnitsPerStep * 16 / 192 * 16);
            if (portable) check_grid<2, 4>(0, kMainBlocks, steps, writes);
            else check_grid<2, 8>(0, kMainBlocks, steps, writes);
            check_grid<2, 4>(kMainBlocks, kMidBlocks, steps, writes);
            check_grid<1, 2>(0, kSideBlocks, steps, writes);
            for (auto n : writes) assert(n == 1);
        }
    }
    std::puts("ok distance writes, hidden permutation, 50688 lengths, both cluster sizes, prefetch and retirement");
}
