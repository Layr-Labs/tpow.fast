// Validate the six new clusters and the rectangular seventh using the
// actual scheduling functions. The host cannot measure device timing.
#include "../schedule.cuh"
#include <array>
#include <cassert>
#include <cstdio>

using namespace tpow_schedule;
using Count = unsigned long long;
constexpr unsigned ranks = 16;
struct Totals {
    Count x = 0, w = 0, arrivals = 0, peak = 0;
};
enum Fault { clean, missing_peer, overlap, wrong_half, wrong_phase };
struct Failure { const char* cause; };
static void check(bool valid, const char* cause) {
    if (!valid) throw Failure{cause};
}

static void cluster(unsigned base, Fault fault, Totals& stats) {
    std::array<MainRoute, ranks> routes{};
    std::array<Tile, ranks> cells{};
    for (unsigned p = 0; p < ranks; ++p) {
        routes[p] = main_route(base+p);
        cells[p] = tile_at<2,8>(base+p,0);
    }
    if (fault == missing_peer) routes[0].x.mask ^= 4u;
    if (fault == overlap) routes[2].x.offset = 0;
    if (fault == wrong_half) routes[12].w.half ^= 1;
    if (fault == wrong_phase) cells[1].phase ^= 8;

    // Count exact destinations in aligned 16-byte units. The source
    // and destination add the same byte offset to their panel bases.
    std::array<std::array<unsigned char, kStageBytes/16>, ranks> writes{};
    const unsigned limit = (base < kThreeRowBlocks ? 33 : 38)*1024;
    for (unsigned p = 0; p < ranks; ++p) {
        const auto route = routes[p];
        check(route.x.bytes + route.w.bytes == limit, "unbalanced producer");
        unsigned readers = 0;
        for (unsigned q = 0; q < ranks; ++q) {
            const bool x = cells[p].row == cells[q].row;
            const bool w = cells[p].col == cells[q].col;
            check(x == bool(route.x.mask & (1u<<q)), "wrong X peer");
            check(w == bool(route.w.mask & (1u<<q)), "wrong W peer");
            check((x && w) == (p == q), "duplicate output");
            check(bool(routes[q].peers() & (1u<<p)) == (x || w), "nonreciprocal release");
            readers += x || w;
            if (!(x || w)) continue;
            check(cells[p].phase == cells[q].phase, "K phase mismatch");
            for (bool weight : {false,true}) {
                if (weight ? !w : !x) continue;
                auto s = weight ? route.w : route.x;
                const unsigned size = weight ? kWBytes : kXBytes;
                check(s.half < 2 && s.bytes && (s.bytes | s.offset)%16 == 0 &&
                      s.bytes <= size && s.offset <= size-s.bytes, "invalid slice");
                const unsigned dst = s.half*kPanelBytes + (weight?kXBytes:0) + s.offset;
                for (unsigned off=0; off<s.bytes; off+=16)
                    check(++writes[q][(dst+off)/16] == 1, "overlapping slices");
                for (unsigned panel = 0; panel < 32; panel+=2) {
                    const unsigned got = weight ?
                        (panel*4096 + cells[p].col*256)*128 + s.half*4096*128 :
                        act_offset_tile(panel,cells[p].row) + s.half*kActStride;
                    const unsigned want = weight ?
                        ((panel+s.half)*16 + cells[q].col)*kWBytes :
                        act_offset(panel+s.half,cells[q].row*192);
                    check(got == want, "wrong panel source");
                }
            }
        }
        check(readers == unsigned(__builtin_popcount(route.peers())), "empty count");
        for (unsigned it = 0; it < kTilesPerBlock; ++it) {
            const auto tile = tile_at<2,8>(base+p,it);
            check(tile.row == cells[p].row + 8*it && tile.col == cells[p].col &&
                  tile.phase == cells[p].phase, "route changed between tiles");
            for (unsigned t = 0; t < 16; ++t) {
                auto tx = transfer<false>(tile,it,t);
                auto head = transfer<true>(tile,it,t);
                check(tx.x && head.x && head.w == tx.w && head.panel == tx.panel &&
                      head.bytes == tx.bytes, "projection scratch reused");
                if (!tx.w) {
                    check(it && t < 2, "unexpected W reuse");
                    auto prior = transfer<false>(tile_at<2,8>(base+p,it-1),it-1,t+14);
                    check(prior.panel == tx.panel, "wrong resident weight");
                }
                check(tx.bytes == 2*kXBytes + (tx.w ? 2*kWBytes : 0) +
                      (tx.bias ? kBiasBytes : 0), "unexpected receipt");
                const Count weight = tx.w ? route.w.bytes : 0;
                const Count sent = route.x.bytes + weight + (tx.bias ? kBiasBytes : 0);
                if (sent > stats.peak) stats.peak = sent;
                stats.x += route.x.bytes;
                stats.w += weight;
                stats.arrivals += readers;
            }
        }
    }
    for (auto& row : writes) for (auto n : row) check(n == 1, "missing slice");
}

int main() {
    Totals changed, last;
    for (unsigned b=0; b<kMainBlocks; b+=ranks)
        cluster(b,clean,b<kThreeRowBlocks?changed:last);
    assert(changed.peak == 34*1024 && last.peak == 39*1024);
    constexpr Count scale = 331 * 4;
    for (auto t : {changed,last})
        std::printf("X=%llu W=%llu releases=%llu peak=%llu bytes incl bias\n",
                    t.x*scale,t.w*scale,t.arrivals*scale,t.peak);
    assert(changed.x * 2 == last.x * 6 * 3 && changed.w * 4 == last.w * 6 * 3);
    std::printf("six clusters net bytes saved=%llu arrivals saved=%llu\n",
                ((last.x+last.w)*6-changed.x-changed.w)*scale,
                (last.arrivals*6-changed.arrivals)*scale);
    for (auto fault : {missing_peer,overlap,wrong_half,wrong_phase}) {
        Totals ignored;
        try { cluster(0,fault,ignored); }
        catch (Failure e) { std::printf("caught %s\n", e.cause); continue; }
        return 1;
    }
}
