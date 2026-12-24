// Compile as a standalone host C++17 program. Model the two turns of
// the regular L4 kernel, including the first visit and the last drain.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

static void check_votes() {
    unsigned used[16] = {};
    for (unsigned step = 0; step < 2; ++step) {
        const auto lanes = l4_return_lanes(step);
        const unsigned target = step ? 1u : 3u;
        assert(l4_early_col(step) == target);
        unsigned votes[16] = {};
        for (unsigned rank = 0; rank < 16; ++rank) {
            unsigned lane = (lanes >> (4 * rank)) & 15;
            unsigned r = front_row(rank);
            const unsigned dst = front_peer(rank, r, lane);
            assert(lane < 7 && front_row(dst) == r && front_col(dst) == target);
            ++votes[dst];
        }
        for (unsigned dst = 0; dst < 16; ++dst) {
            if (front_col(dst) == target) {
                assert(votes[dst] == 4 && !used[dst]++);
            } else assert(!votes[dst]);
        }
    }
    assert(l4_ready_offset(0) == 24 && l4_ready_offset(1) == 16);
}

// Each WGMMA consumes 32 channels of the two operands. Check both
// descriptor recurrences and the cuts that can precede a projection.
static void check_products(unsigned step, unsigned wg, unsigned visit) {
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    const auto tx = transfer<true>(fixed, visit, step);
    const bool lower = step == 1 || (step == 15 && wg == 1);
    const unsigned start = lower ? 0u : kPanelBytes / 16u;
    int a = int(start), b = int(start);
    unsigned mask = 0;
    for (unsigned i = 0; i < 8; ++i) {
        if (i == 4) {
            a += lower ? 3326 : -3842;
            b += lower ? 2048 : -5120;
        } else if (i) {
            a += i % 4 == 2 ? 254 : 2;
            b += 512;
        }
        const unsigned p = (i / 4) ^ unsigned(!lower);
        const unsigned j = i % 4;
        const unsigned slab = p * kPanelBytes / 16u;
        assert(unsigned(a) == slab + (j / 2) * 256u + (j % 2) * 2u);
        assert(unsigned(b) == slab + 512u * j);
        mask |= 1u << (4 * p + j);
        if (i == 3 && step < 2)
            assert(p == (l4_early_col(step) >> 1));
        if (i == 3 && step == 15 && wg == 1) assert(p == 0);
    }
    assert(mask == 255);
    if (visit && step < 2) {
        const auto old = transfer<true>(fixed, visit - 1, step + 14);
        assert(tx.x && !tx.w && !tx.bias && tx.panel == old.panel);
    }
}

// Check the dependency graph of one 4x4 cluster. Start with Y3
// available and the last two stages resident. Model each wait as a
// directed edge, including the slowest of all four multicast peers.
// Acyclicity tests the protocol, not the compiled GPU timing.
static void check_order() {
    enum Event {
        G2_COMMIT15, G0_COMMIT14, G1_DONE14, G2_DONE14,
        VOTE0, ISSUE0, G0_DONE14, NORMAL0, READY0, REST0,
        G2_DONE15, G1_LOW15, HEAD2, G1_DONE15,
        VOTE1, G0_COMMIT15, ISSUE1, HEAD1, HEAD0, NORMAL1, READY1, REST1,
        G2_FIRST0, G2_FIFTH0, G2_END0, G2_FIRST1, G2_END1, COUNT
    };
    constexpr unsigned size = 16 * COUNT;
    bool edge[size][size] = {};
    unsigned need[size] = {};
    auto before = [&](unsigned a, unsigned b) {
        if (!edge[a][b]) {
            edge[a][b] = true;
            ++need[b];
        }
    };
    for (unsigned r = 0; r < 16; ++r) {
        const unsigned n = r * COUNT;
        auto local = [&](Event a, Event b) { before(n + a, n + b); };
        local(G2_COMMIT15, G0_COMMIT14); // gate 9
        local(G2_COMMIT15, G2_DONE14);
        local(G0_COMMIT14, G1_LOW15);   // gate 4
        local(G1_DONE14, G1_LOW15);
        local(G1_DONE14, VOTE0);        // gate 12
        local(G2_DONE14, VOTE0);
        local(VOTE0, G2_DONE15);
        local(G0_COMMIT14, ISSUE0);
        local(ISSUE0, G0_DONE14);
        local(G0_DONE14, NORMAL0);
        local(NORMAL0, G0_COMMIT15);
        local(G2_DONE15, HEAD2);
        local(G2_DONE15, VOTE1);        // gate 13
        local(G1_LOW15, VOTE1);
        local(HEAD2, G1_DONE15);        // gate 14
        local(VOTE1, G1_DONE15);
        local(G1_DONE15, HEAD1);
        local(G0_COMMIT15, ISSUE1);
        local(ISSUE1, HEAD0);
        local(HEAD0, NORMAL1);
        local(HEAD1, NORMAL1);
        local(HEAD2, NORMAL1);
        local(HEAD2, G2_FIRST0);
        local(READY0, G2_FIRST0);
        local(G2_FIRST0, G2_FIFTH0);
        local(REST0, G2_FIFTH0);
        local(G2_FIFTH0, G2_END0);
        local(HEAD1, G2_END0);          // gate 15
        local(G2_END0, G2_FIRST1);
        local(READY1, G2_FIRST1);
        local(G2_FIRST1, G2_END1);
        local(REST1, G2_END1);
        for (unsigned peer = 0; peer < 16; ++peer) {
            if (front_row(peer) != front_row(r)) continue;
            const unsigned p = peer * COUNT;
            for (unsigned t = 0; t < 2; ++t) {
                if (front_col(r) == l4_early_col(t)) {
                    before(p + (t ? VOTE1 : VOTE0), n + (t ? ISSUE1 : ISSUE0));
                    before(n + (t ? ISSUE1 : ISSUE0), p + (t ? READY1 : READY0));
                } else {
                    before(n + (t ? NORMAL1 : NORMAL0), p + (t ? REST1 : REST0));
                }
            }
            before(p + VOTE0, n + NORMAL0);
            before(p + G0_DONE14, n + NORMAL0);
            before(p + HEAD0, n + NORMAL1);
            before(p + HEAD1, n + NORMAL1);
            before(p + HEAD2, n + NORMAL1);
        }
    }
    unsigned queue[size], end = 0;
    for (unsigned i = 0; i < size; ++i) if (!need[i]) queue[end++] = i;
    for (unsigned i = 0; i < end; ++i) {
        for (unsigned j = 0; j < size; ++j)
            if (edge[queue[i]][j] && --need[j] == 0) queue[end++] = j;
    }
    assert(end == size);
    std::printf("L4 dependency graph OK, %u events\n", end);
}

int main() {
    check_order();
    check_votes();
    for (unsigned w = 0; w < 3; ++w)
        for (unsigned t = 0; t < 16; ++t)
            for (unsigned v = 0; v < 3; ++v) check_products(t, w, v);

    constexpr unsigned packet = kXBytes / 2;
    constexpr unsigned visits = 264 * kLayerK;
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    unsigned fast[2] = {};
    for (unsigned v = 1; v < visits; ++v) {
        for (unsigned step = 0; step < 2; ++step) {
            const unsigned early = l4_early_col(step);
            assert((fast[step] & 1u) == ((v - 1u) & 1u));
            ++fast[step];
            // Old step 14 or 15 still has live reads in rows 0..63.
            // W5 uses rows 128..191 of panel one in stage one.
            const unsigned addr = step * kStageBytes + (early / 2) * kPanelBytes + packet;
            assert(addr % kPanelBytes == 96 * 128);
            assert(addr + packet <= kStageBytes + kPanelBytes);
            for (unsigned row = 0; row < 4; ++row) {
                const auto tx = transfer<true>(fixed, v, step);
                const unsigned base = y3_regular_base(row, v)
                                    + act_offset_tile(tx.panel ^ 30u, row & 1u);
                unsigned ordinary = 0, ahead = 0, groups[3] = {};
                for (unsigned col = 0; col < 4; ++col) {
                    const unsigned offset = (col / 2) * kActStride + (col % 2) * packet;
                    const unsigned dst = step*kStageBytes + (col / 2)*kPanelBytes + (col % 2)*packet;
                    if (col == early) {
                        assert(dst == addr);
                        assert(offset == (step ? 0u : kActStride) + packet);
                        ahead += packet;
                    } else ordinary += packet;
                    assert(base + offset + packet <= 4 * 32 * kActStride);
                    for (unsigned r = 96 * (col % 2); r < 96 * (1 + col % 2); ++r) {
                        ++groups[r / 64];
                        if (col == early) assert(r / 64 != 0);
                        if (col / 2 == unsigned(step == 0) && r >= 128) assert(col == early);
                    }
                }
                for (unsigned n : groups) assert(n == 128);
                assert(ahead == packet && ordinary == 3 * packet && ahead + ordinary == tx.bytes);
            }
        }
    }
    for (unsigned count : fast) assert(count + 1 == visits);
    std::printf("L4 lanes, panels and bytes OK, %u row transfers across %u turns\n",
                8 * (visits - 1), visits - 1);
}
