// Compile as a standalone host C++17 program. Model the two turns of
// the regular L4 kernel, including the first visit and the last drain.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <algorithm>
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

// Model all seven-cluster assignments, both assignments of layers
// to halves, and every physical rank in each cluster. The projection
// uses the matrix column of the block, independent of the visit.
static void check_projection_pointer() {
    unsigned route[] = {0,1,2,3,4,5,6};
    constexpr unsigned size = 8192;
    constexpr uint64_t base = 0x1ffffe000ull; // the second panel carries
    unsigned arrangements = 0, checks = 0;
    do {
        ++arrangements;
        for (unsigned swap = 0; swap < 2; ++swap) {
            unsigned count[16] = {};
            for (unsigned rank = 0; rank < kMainBlocks; ++rank) {
                unsigned logical = route[rank >> 4];
                unsigned ua = logical < 4;
                unsigned fc = 4*(ua ? logical : logical-4) + front_col(rank);
                unsigned meta = unsigned(swap ? !ua : ua) | front_row(rank)*4 | (fc << 4);
                if (meta & 1u) continue;
                unsigned col = (meta >> 4) & 15u;
                unsigned a = rank>>1 & 1u, b = rank>>2 & 1u, c = rank>>3 & 1u;
                unsigned ref = 4*(logical % 4) + (a^b) + 2*(a^c);
                assert(col == ref && col < 16);
                assert(col == 4*(logical & 3u) + front_col(rank));
                uint64_t addr = base + uint64_t(col)*size;
                assert(addr == base + ref*size && !(addr & 127));
                assert(addr >= base && addr + size <= base + 16*size);
                unsigned char mem[32] = {};
                for (unsigned i = 0; i < 8; ++i) {
                    mem[l4_ready_offset(0) + i] = (addr >> (8*i)) & 255u;
                }
                // Vary all three live mbarriers, including the step
                // one ready word, without touching the saved address.
                for (unsigned i = 0; i < l4_ready_offset(1)+8u; ++i)
                    mem[i] = static_cast<unsigned char>(i + rank + arrangements);
                uint64_t saved = 0;
                for (unsigned i = 0; i < 8; ++i)
                    saved |= uint64_t(mem[24+i]) << (8*i);
                assert(saved == addr);
                ++count[col];
                ++checks;
            }
            for (unsigned i = 0; i < 16; ++i)
                assert(count[i] == ((swap || i < 12) ? 4u : 0u));
        }
    } while (std::next_permutation(route,route+7));
    assert(arrangements == 5040 && checks == arrangements*kMainBlocks);
    std::printf("W5 address OK for %u blocks over %u mappings\n", checks, arrangements);
}

// Step 15 commits at 4, cut and 8. The only group required by
// wait_group 2 is the first one. Verify each physical panel is safe
// both for the W5 overlay and the early column replacement.
static void check_interleave() {
    unsigned checks = 0;
    for (unsigned phase = 13; phase <= 18; ++phase) {
        const unsigned cut = l4_projection_cut(phase);
        if (!cut) {
            assert(phase!=15 && phase!=17);
            continue;
        }
        assert(cut>4u && cut<8u);
        if (phase==17) assert(cut==5u);
        for (unsigned wg=0; wg<3; ++wg) {
            bool low = phase==15 && wg==1;
            unsigned total = 0, first = 0;
            unsigned commits = 0;
            for (unsigned i=0; i<8; ++i) {
                unsigned panel = (i/4) ^ unsigned(!low);
                unsigned bit = 1u << (4*panel + (i&3u));
                assert(!(total & bit));
                total |= bit;
                if (i==3) first=total;
                if ((i==3 && phase==15) || i+1==cut || i==7) ++commits;
                if (i+1==cut) assert(__builtin_popcount(total)==int(cut));
                if (i>=4) assert(!(first & bit));
                ++checks;
            }
            assert(total==255u && commits==(phase==15 ? 3u : 2u));
            if (phase==15 && wg==1) assert(first==15u);
            if (phase==15 && wg==2) assert(first==240u);
        }
    }
    assert(checks==48u);
    std::printf("Projection interleave at %u and %u, %u products checked\n",
                l4_projection_cut(15), l4_projection_cut(17), checks);
}

// Check the retained prefix and both temporary ranges on all groups.
// A temporary load at step 14 belongs before the WG2 release skip.
static void check_projection_reads() {
    unsigned reads=0, lost=0;
    for (unsigned keep=2;keep<=4;++keep)
    for (unsigned a=0;a<=8-keep;++a) for (unsigned b=0;b<=8-keep-a;++b)
    for (unsigned wg=0;wg<3;++wg) for (unsigned lane=0;lane<32;++lane)
    for (unsigned swap=0;swap<2;++swap) {
        unsigned prefix[8][2]={};
        for (unsigned v=0;v<4;++v) {
            unsigned filled=0;
            auto load=[&](unsigned j) {
                assert(j<8 && !(filled&(1u<<j)));
                for (unsigned i=0;i<2;++i)
                    prefix[j][i]=8*j+2*(lane&3u)+(i^swap)+1;
                filled|=1u<<j;
            };
            for (unsigned step=0;step<16;++step) {
                if (step==14) for (unsigned j=keep;j<keep+a;++j) load(j);
                if (step==15) for (unsigned j=keep+a;j<keep+a+b;++j) load(j);
                if (wg==2 && !(step&1u)) {
                    if (step==14) lost+=a;
                    continue;
                }
                if (!v && step==15) for (unsigned j=0;j<keep;++j) load(j);
            }
            assert(filled==((1u<<(keep+a+b))-(v ? (1u<<keep) : 1u)));
            for (unsigned j=0;j<32;++j) for (unsigned i=0;i<2;++i) {
                const unsigned k=8*j+2*(lane&3u);
                const unsigned want=k+(i^swap);
                if (j<keep+a+b) {
                    assert(prefix[j][i]==want+1 && head_bias_index(want)==want);
                } else {
                    unsigned addr=j<kHeadPairsBase ? k : paired_bias_offset(j,lane%4);
                    assert(addr+(i^swap)==head_bias_index(want));
                }
                ++reads;
            }
        }
    }
    assert(reads==3145728u && lost==28416u);
    std::printf("L4 bias loads OK, %u words, %u missed pairs with late placement\n",reads,lost);
}

// The new arrival reuses the destination encoded in the precomputed
// stage release address. Only the issuer waits on the last eight bytes.
static void check_projection_share() {
    constexpr uint16_t route[16]={
        0xc003u,0xc003u,0x300cu,0x300cu,0x0c30u,0x0c30u,0x03c0u,0x03c0u,
        0x03c0u,0x03c0u,0x0c30u,0x0c30u,0x300cu,0x300cu,0xc003u,0xc003u};
    constexpr unsigned empty=2*kStageBytes+16u;
    constexpr unsigned h=2*(kStageBytes+16u)+32u+2*kBiasBytes;
    constexpr unsigned dest=kStageBytes+kPanelBytes+2*8192u;
    static_assert(dest+8192u==kStageBytes+kPanelBytes+kXBytes);
    static_assert(h+32u==231520 && h+24u>=h+l4_ready_offset(1u)+8u);
    static_assert((h+24u-empty)%8==0 && dest%128==0);
    using Share=ProjectionShare;
    unsigned receipts=0,votes=0,copies=0;
    for (unsigned rows:{2u,4u}) {
        unsigned rank[4][4]={};
        for (unsigned i=0;i<16;++i) {
            unsigned a=i>>1&1u, b=i>>2&1u, c=i>>3&1u;
            assert(front_col(i)==(a^b)+2*(a^c));
            rank[front_col(i)][front_row(i)]=i;
        }
        // Walk all readiness orders repeatedly, including both phases
        // of a reused barrier. No arrival outside the group may count.
        unsigned epochs[16]={},consumed[16]={};
        unsigned arr[4]={0,1,2,3};
        unsigned transitions=0;
        for (unsigned it=0;it<264u*kLayerK;++it) {
            unsigned per_row[4]={};
            for (unsigned col=0;col<4;++col) {
                unsigned ready=0,delivered=0,count[16]={};
                for (auto r:arr) {
                    const unsigned q=rank[col][r];
                    const unsigned target=Share::sender(rows,r,col);
                    const unsigned lane=Share::lane(r,target);
                    const unsigned leader=front_peer(q,r,256+lane);
                    const unsigned mask=Share::mask(rows,q,route[q]);
                    assert(leader==rank[col][target] && lane<7);
                    assert((mask>>q&1u) && (mask>>leader&1u));
                    assert(unsigned(__builtin_popcount(mask))==rows);
                    for (int j=0;j<16;++j) if (mask>>j&1u) {
                        assert(front_col(j)==col);
                        assert(rows==4 || front_row(j)/2u==r/2u);
                    }
                    assert(consumed[q]==it && !(ready>>q&1u));
                    ready|=1u<<q;  // receive for 8192 B posted
                    if (q!=leader) {
                        assert(count[leader]<rows-1u);
                        ++count[leader];
                        ++votes;
                    }
                    if ((ready>>leader&1u) && count[leader]==rows-1u) {
                        assert((mask&ready)==mask && !(mask&delivered));
                        assert(epochs[leader]++==it);
                        ++per_row[target];
                        delivered|=mask;
                        ++copies;
                    } else assert((mask&ready)!=mask);
                }
                for (auto q:rank[col]) {
                    assert(delivered>>q&1u);
                    ++consumed[q];
                    ++receipts;
                }
            }
            for (auto k:per_row) assert(k==4u/rows);
            if (!std::next_permutation(arr,arr+4)) ++transitions;
        }
        assert(transitions==264u*kLayerK/24u);
    }
    assert(receipts==264u*kLayerK*32u);
    assert(votes==264u*kLayerK*20u && copies==264u*kLayerK*12u);
    std::printf("Projection sharing OK for %u receipts, %u peer votes, %u copies\n",
                receipts,votes,copies);
}

int main() {
    check_projection_share();
    check_projection_reads();
    check_interleave();
    check_projection_pointer();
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
