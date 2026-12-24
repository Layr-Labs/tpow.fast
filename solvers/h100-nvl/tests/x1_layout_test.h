// Standalone host check of X1 sectors used by the four writers and the
// four horizontal TMA issuers in each routed square. Compile as C++17.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>

using namespace tpow_schedule;

int main() {
    unsigned reads = 0, same_offset = 0, pairs = 0;
    constexpr unsigned configurations = 1u << (8 * kX1Banks);
    for (unsigned near = 0; near < configurations; ++near) {
        unsigned table[64*kX1Banks] = {}, writer[4096*kX1Banks] = {};
        bool occupied[64*kX1Banks] = {};
        for (unsigned i = 0; i < 64*kX1Banks; ++i) {
            const unsigned j = x1_slot(i), page = j >> 3;
            assert(j < 64*kX1Banks && page == i / 8 && (i & 1u) == (j & 1u));
            assert(!occupied[j] && x1_slot(j) == i);
            occupied[j] = true;
            const unsigned side = (near >> page) & 1u;
            table[i] = x1_start(j, side);
            // Three 64-row groups. Each stores four 4 KiB sectors.
            for (unsigned wg = 0; wg < 3; ++wg) {
                for (unsigned g = 0; g < 4; ++g) {
                    const unsigned addr = table[i] + 6u * wg + 256u * (g >> 1u) + 3u * (g & 1u);
                    assert(addr / 512 == page && !writer[addr]);
                    assert(unsigned(__builtin_parity(addr & 0xabu)) == side);
                    const unsigned panel = g >> 1u;
                    const unsigned fragment = 2u * wg + (g & 1u);
                    writer[addr] = 1u + 12u * i + 6u * panel + fragment;
                }
            }
        }
        for (unsigned v = 0; v < 2; ++v) {
            bool used[4096*kX1Banks] = {};
            const Tile consumer = {0, 0, 0, 0, !v, v != 0, false, true};
            for (unsigned t = 0; t < 16; ++t) {
                const auto tx = transfer<false>(consumer, v, t);
                const unsigned c = (tx.panel ^ (v ? (24u | kX1OddPanel) : 0u)) >> 1u;
                assert(tx.x && c == x1_bank(v) + (t ^ (v ? 2u : 0u)));
                for (unsigned sender = 0; sender < 4; ++sender) {
                    unsigned offsets[4] = {};
                    for (unsigned row = 0; row < 4; ++row) {
                        const unsigned i = 16u * row + c;
                        const unsigned origin = table[i] + 256u * (sender >> 1u) + 9u * (sender & 1u);
                        offsets[row] = origin % 256u;
                        for (unsigned r = 0; r < row; ++r) {
                            same_offset += offsets[row] == offsets[r];
                            ++pairs;
                        }
                        for (unsigned f = 0; f < 3; ++f) {
                            const unsigned addr = origin + f * 3u;
                            assert(addr < 4096*kX1Banks && !used[addr]);
                            assert(writer[addr] == 1u + 12u * i + 3u * sender + f);
                            used[addr] = true;
                            ++reads;
                        }
                    }
                }
            }
            for (unsigned a = 0; a < 4096*kX1Banks; ++a)
                assert(used[a] == (a / 4096 == v % kX1Banks && writer[a] != 0));
        }
    }
    assert(reads == configurations * 1536u);
    assert(TPOW_X1_STAGGER ? same_offset == 0 : 2u * same_offset == pairs);
    std::printf("X1 stagger %d, %u sector reads, %u/%u repeated offsets\n",
                TPOW_X1_STAGGER, reads, same_offset, pairs);
}
