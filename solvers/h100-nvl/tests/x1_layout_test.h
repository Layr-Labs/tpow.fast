// Standalone host check of X1 sectors used by the four writers and the
// four horizontal TMA issuers in each routed square. Compile as C++17.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>

using namespace tpow_schedule;

static void check_plan() {
    unsigned reads = 0, senders = 0;
    for (unsigned phase = 0; phase < 65536; ++phase) {
        for (unsigned index = 0; index < 32; ++index) {
            unsigned v = index / 16, step = index % 16;
            const auto tx = transfer<false>({0,0,0,0,!v,v != 0,false,true},v,step);
            const unsigned band = (tx.panel ^ (v ? 24u : 0u)) / 2u;
            assert(band == opening_pair(index));
            for (unsigned r = 0; r < 4; ++r) {
                unsigned i = x1_slot(x1_bank(v) + 16*r + band);
                unsigned start = x1_start(i, (phase >> (i/8)) & 1u);
                for (unsigned col = 0; col < 16; ++col) {
                    const auto p = opening_step(index,r,col,start,phase);
                    assert(p.sector == start + 256*((col/2)%2) + 9*(col%2));
                    const unsigned code = p.sector | (p.y << 16u) | (p.v << 24u);
                    assert((code & 65535u) == p.sector && p.sector < 4096u*kX1Banks);
                    assert(((code >> 16u) & 255u) == p.y && (code >> 24u) == p.v);
                    const unsigned z = col & 2u;
                    ++reads;
                    if (!tx.w || r / 2 != step % 2) continue;
                    ++senders;
                    const unsigned panel = tx.panel + r % 2;
                    unsigned side = ((phase >> (panel/2u)) ^ unsigned(__builtin_parity(col))) & 1u;
                    const unsigned w = (col / 4u % 2u) * 2u;
                    const unsigned page = (p.y/32u) + 4u*z + 16u*w + 64u*p.v;
                    // All eight 4 KiB sectors of the W1 panel.
                    for (unsigned s = 0; s < 8; ++s) {
                        unsigned actual = page + 4*(s&1) + 8*(s&2) + 16*(s&4);
                        unsigned want = side | ((col & 1u) << 1) | ((col & 2u) << 2) |
                            ((col & 4u) << 3) | ((col & 8u) << 4) | (panel << 8) |
                            ((s&1u)<<2) | ((s&2u)<<3) | ((s&4u)<<4);
                        assert(actual == want && actual < 8192u);
                    }
                }
            }
        }
    }
    assert(reads == 134217728u && senders == 62914560u);
    std::printf("Joint X1 and W1 table, %u input reads and %u weight panels OK\n",
                reads, senders);
}

// Match every contiguous 2D tile to the byte address in the prepacked
// matrix. A retained tile must also agree with the previous visit's tail.
static void check_linear_weights() {
    unsigned used = 0, carried = 0, lines = 0;
    for (unsigned visit = 0; visit < 3; ++visit) {
        bool seen[1024] = {};
        for (unsigned layer = 0; layer < 2; ++layer) {
            for (unsigned step = 0; step < 16; ++step) {
                unsigned index = 16 * (visit % 2) + step;
                Tile tile = {0,0,0,0,!visit,visit != 0,false,true};
                const auto tx = transfer<false>(tile,visit,step);
                for (unsigned row = 0; row < 4; ++row) {
                    const unsigned panel = tx.panel + (row & 1);
                    for (unsigned col = 0; col < 16; ++col) {
                        const unsigned want = layer * (16u << 20u)
                            + (panel * 4096u + col * 256u) * 128u;
                        const unsigned y = layer ? 16u * (512u + 16u*panel + col)
                            : opening_weight_row(index,row,col);
                        assert(y % 16u == 0 && y + 16u <= 16384);
                        if (!layer) {
                            const unsigned sector = opening_step(index,row,col,2048,0).sector;
                            const unsigned packed = sector | (y << 16);
                            assert((packed & 65535) == sector && packed >> 16 == y);
                        }
                        if (row / 2 != step % 2) continue;
                        assert(!seen[y/16]);
                        seen[y/16] = true;
                        if (!tx.w) {
                            assert(visit && step < 2);
                            const auto prev = transfer<false>(tile,visit-1,14+step);
                            assert(prev.w && prev.panel == tx.panel);
                            ++carried;
                        } else ++used;
                        for (unsigned i = 0; i < 16; ++i) {
                            assert((y+i)*256u*8u == want + 2048u*i);
                            ++lines;
                        }
                    }
                }
            }
        }
        for (bool hit : seen) assert(hit);
    }
    assert(used == 2816 && carried == 256 && lines == 49152);
    std::printf("2D opening weights, %u transfers, %u retained, %u rows OK\n",
                used, carried, lines);
}

int main() {
    check_plan();
    check_linear_weights();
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
