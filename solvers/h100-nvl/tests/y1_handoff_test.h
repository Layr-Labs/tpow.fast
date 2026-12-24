// Standalone host check. Compile as C++17 with assertions enabled.
#ifdef NDEBUG
#error "This test needs assertions"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

// Model 192 x 128 byte sections. A visit can overwrite the preceding
// visit's shared sections once the last overlapping TMA completes on all readers.
static unsigned section(unsigned r, unsigned v, unsigned panel) {
    constexpr unsigned bytes = 192u * 128u;
    const unsigned off = y1_page(r, v) + act_offset_tile(panel, r & 1u);
    assert(off % bytes == 0u && off < 4u * 32u * kActStride);
    return off / bytes;
}

int main() {
    constexpr unsigned visits = 264u * kLayerK;
    constexpr unsigned first = kY1Head ? kY1Head : 16u;
    static_assert(kY1Head <= kY1Prefix && visits <= UINT32_MAX / 64u);
    // A release from a different warp must follow a transfer whose
    // issuer has already acquired both producer words. Before the
    // first load, the issuer acquired either a prefix or the full row.
    for (unsigned w = 0; w < 12; ++w) {
        bool full = kY1Head == 0;
        unsigned post = 0;
        for (unsigned t = 0; t < kY1Prefix; ++t) {
            if (t == kY1Head) full = true;
            if (full) ++post;
        }
        if (w == unsigned(kY1ReturnWarp)) assert(post != 0);
    }
    assert(kY1Head != kY1Prefix || kY1ReturnWarp == -1);
    unsigned words[8] = {}, returns[4] = {};
    for (unsigned v = 0; v < visits; ++v) {
        bool live[256] = {};
        for (unsigned row = 0; row < 4; ++row) {
            for (unsigned col = 0; col < 16; ++col) {
                for (unsigned p = 2 * col; p < 2 * col + 2; ++p) {
                    const unsigned i = section(row, v, p);
                    assert(!live[i]);
                    live[i] = true;
                }
                const unsigned slot = y1_writer_slot(row, col, v);
                assert(slot < 8);
                // Last visit drains one warp group at a time.
                if (v + 1 == visits) {
                    for (int w = 0; w < 3; ++w) ++words[slot];
                } else {
                    words[slot] += 3;
                }
            }
        }
        for (unsigned row = 0; row < 4; ++row) {
            assert(words[row] == kY1First * (v + 1));
            assert(words[row + 4] == kY1Rest * (v + 1));
            unsigned seen = 0;
            const Tile consumer = {row & 1u, 0, 0, 0, !v, v != 0, false, true};
            for (unsigned t = 0; t < 16; ++t) {
                const auto tx = transfer<false>(consumer, v, t);
                assert(tx.x && tx.panel % 2 == 0);
                const unsigned col = tx.panel / 2;
                assert(!(seen & (1u << col)));
                seen |= 1u << col;
                assert(y1_writer_slot(row, col, v) == row + 4u * (t >= first));
                if (!v) continue;
                const auto prev = transfer<false>(consumer, v - 1, t);
                for (unsigned p = prev.panel; p < prev.panel + 2; ++p)
                    assert(live[section(row, v - 1, p)] == (t < kY1Prefix));
            }
            assert(seen == 0xffffu);
            for (unsigned i = 0; i < 16; ++i) {
                assert(returns[row] < 16u * (v + 1));
                ++returns[row];
            }
            assert(returns[row] == 16u * (v + 1));
        }
    }
    std::printf("Y1 head %u overlap %u warp %d, %u visits, %u row transfers passed\n",
                kY1Head, kY1Prefix, kY1ReturnWarp, visits, visits * 4 * 16);
}
