#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>

using namespace tpow_schedule;
using Map = SideWeightMap;
using Side = StageLayout<1, 2>;

template<int M, int N>
static void check_layout() {
    using L = StageLayout<M, N>;
    static_assert(L::gather == (M == 1 && N == 2));
    static_assert(L::x(0) == 0 && kXBytes == 3 * 8192);
    static_assert(L::w5 == L::x(1) + 2 * 8192 && L::w5 + 8192 == L::x(1) + kXBytes);
    std::vector<unsigned char> writes(2 * kStageBytes);
    for (unsigned s : {0u, 1u}) {
        for (unsigned p : {0u, 1u}) {
            if (!L::gather) {
                assert(L::x(p) == p * kPanelBytes);
                assert(L::w(p) == p * kPanelBytes + kXBytes);
            }
            auto mark = [&](unsigned start, unsigned bytes) {
                assert(start % 1024 == 0 && start + bytes <= kStageBytes);
                for (unsigned i = 0; i < bytes; ++i)
                    assert(++writes[s*kStageBytes + start + i] == 1);
            };
            mark(L::x(p), kXBytes);
            mark(L::w(p), kWBytes);
        }
    }
    for (auto count : writes) assert(count == 1);
}

// Invert the contiguous 3D box destination of every pre-swizzled byte.
// The original bulk transfers give an independent source and panel offset.
static void check_weights() {
    static_assert(Map::width * Map::box_rows == kWBytes && Map::box_panels == 2);
    static_assert(Map::rows == 4096 && Map::panels * Map::width == 4096);
    static_assert(Side::w(0) == 2*kXBytes && Side::w(1) == Side::w(0) + kWBytes);
    std::vector<unsigned char> seen(4096 * 4096);
    for (unsigned r = 0; r < 4096; ++r) {
        const unsigned col = (r / 256) * 256;
        for (unsigned k = 0; k < 4096; ++k) {
            const unsigned panel = k / 128;
            const unsigned pair = panel & ~1u;
            const unsigned addr = wire::address<32>(r, k);
            assert(addr < seen.size() && ++seen[addr] == 1);
            const unsigned old_start = (panel * 4096 + col) * 128;
            const unsigned local = addr - old_start;
            assert(local < kWBytes);
            const unsigned dst = Side::w(panel & 1) + local;
            const unsigned linear = dst - Side::w(0);
            const unsigned x = linear % Map::width;
            const unsigned y = (linear / Map::width) % Map::box_rows;
            const unsigned z = linear / (Map::width * Map::box_rows);
            assert(z < Map::box_panels && pair + z < Map::panels);
            assert(x + Map::width * (col + y + Map::rows * (pair + z)) == addr);
        }
    }
}

static uint64_t count_loads(unsigned steps) {
    uint64_t loads = 0;
    for (unsigned b = 0; b < kSideBlocks; ++b) {
        unsigned panel[2] = {~0u, ~0u}, col[2] = {~0u, ~0u};
        for (unsigned it = 0; it < steps; ++it) {
            const auto tile = tile_at<1, 2>(b, it, steps);
            for (unsigned t = 0; t < 16; ++t) {
                const auto tx = transfer<false>(tile, it, t);
                const auto head = transfer<true>(tile, it, t);
                assert(tx.panel == head.panel && tx.w == head.w);
                assert(tx.panel % 2 == 0 && tx.panel + 1 < Map::panels && tile.col < 16);
                for (auto request : {tx, head}) {
                    assert(request.bytes == (request.w ? 2*kWBytes : 0)
                             + (request.x ? 2*kXBytes : 0) + (request.bias ? kBiasBytes : 0));
                }
                const unsigned slot = t % 2;
                if (tx.w) {
                    panel[slot] = tx.panel;
                    col[slot] = tile.col;
                    ++loads;
                }
                assert(panel[slot] == tx.panel && col[slot] == tile.col);
            }
        }
    }
    return loads;
}

int main() {
    check_layout<1,2>();
    check_layout<2,1>();
    check_layout<2,4>();
    check_layout<2,8>();
    check_weights();
    static_assert(kSideBlocks == 12 && kTilesPerBlock == 128);
    for (unsigned n = 8; n <= kTilesPerBlock; n += 8)
        assert(count_loads(n) == 8*(14*n+2) + 4*(14*n+8));
    constexpr unsigned units = 1u << 22, grid_units = kRows / 16;
    constexpr unsigned grids = (units + grid_units - 1) / grid_units;
    static_assert(units % grid_units > grid_units - 8 * (grid_units/kTilesPerBlock));
    const auto issues = count_loads(kTilesPerBlock) * grids * 4;
    std::printf("ok 16 MiB, all slots and lengths, %u GPU grids, side W copies %llu -> %llu, %llu bytes\n",
                grids, 2ull*issues, 1ull*issues, 2ull*kWBytes*issues);
}
