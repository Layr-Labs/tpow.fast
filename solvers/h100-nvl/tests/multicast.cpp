// Check the K256 producer/reader graph without relying on GPU timing.
#include "route_models.h"
#include <cassert>
#include <cstdio>
#include <initializer_list>

using namespace tpow_schedule;
using Count = unsigned long long;
struct Traffic {
    Count x_before = 0, x_after = 0, other = 0;
    Count arrivals_before = 0, arrivals_after = 0;
    Count bytes_before = 0, bytes_after = 0;
    unsigned peak_before = 0, peak_after = 0;
};

template<int M, int N, int S, bool Head>
void check_cluster(unsigned base, unsigned steps, Traffic& totals) {
    using Routes = Multicast<M, N, S>;
    constexpr unsigned size = M*N;
    static_assert(S*Routes::bytes == 2*kXBytes);
    assert(base % size == 0);
    unsigned load[size]{};
    for (unsigned slot = 0; slot < 2; ++slot) for (unsigned p = 0; p < size; ++p) {
        if (Routes::sends_x(p,slot)) load[p] += Routes::bytes;
        unsigned releases = 0;
        for (unsigned q = 0; q < size; ++q) {
            // Derive consumers independently from the TMA destination sets.
            const bool x = Routes::sends_x(p,slot) && (Routes::x_mask(p) & (1u << q));
            const bool w = q/M == p/M;
            assert(Routes::release_to(q,p,slot) == (x || w));
            releases += Routes::release_to(q,p,slot);
        }
        assert(releases == Routes::readers(p,slot));
        for (unsigned q = size; q < 32; ++q) assert(!Routes::release_to(p,q,slot^1));
    }
    for (auto bytes : load) assert(bytes == 4*kXBytes/N);
    for (unsigned it = 0; it < steps; ++it) {
        // The archived rectangular main layout has the portable path’s coordinates.
        Tile tiles[size];
        for (unsigned p = 0; p < size; ++p) tiles[p] = tile_at<M, (M==2 && N==8 ? 4 : N)>(base+p,it,steps);
        for (unsigned t = 0; t < 16; ++t) {
            const unsigned slot = t%2;
            unsigned received[size]{}, x_panels[size]{}, w_panels[size]{};
            for (unsigned p = 0; p < size; ++p) {
                const auto tx = transfer<Head>(tiles[p],it,t);
                const unsigned c = p/M;
                assert(tx.panel < 32 && !(tx.panel & 1));
                const bool send = tx.x && Routes::sends_x(p,slot);
                if (send) {
                    const unsigned half = Routes::panel(p), off = Routes::offset(p);
                    assert(half < 2 && !(Routes::x_mask(p) >> size));
                    assert(off % Routes::bytes == 0 && off + Routes::bytes <= kXBytes);
                    unsigned slice = (half*kXBytes + off) / Routes::bytes;
                    assert(slice == c%S);
                    for (unsigned q = 0; q < size; ++q) if (Routes::x_mask(p) & (1u << q)) {
                        const auto dst = transfer<Head>(tiles[q],it,t);
                        assert(dst.x && !(x_panels[q] & (1u << slice)));
                        const unsigned source = act_offset_tile(tx.panel, tiles[p].row) + half*kActStride + off;
                        const unsigned row = tiles[q].row * 192;
                        assert(source == act_offset(dst.panel+half, row) + off);
                        assert(source+Routes::bytes <= act_offset(dst.panel+half, row+191) + 128);
                        x_panels[q] |= 1u << slice;
                        received[q] += Routes::bytes;
                    }
                }
                if (tx.w) {
                    for (unsigned half = p%M; half < 2; half += M)
                        for (unsigned q = c*M; q < (c+1)*M; ++q) {
                            const auto dst = transfer<Head>(tiles[q],it,t);
                            assert(dst.w && dst.panel == tx.panel && tiles[q].col == tiles[p].col);
                            assert(!(w_panels[q] & (1u << half)));
                            w_panels[q] |= 1u << half;
                            received[q] += kWBytes;
                        }
                }
                if (tx.bias) received[p] += kBiasBytes;
                // An arrival at p from q for this slot needs p to have waited
                // for its prior empty phase. Usually the arriving copy proves
                // that order. On a retained operand use the reciprocal edge.
                for (unsigned q = 0; q < size; ++q) if (Routes::release_to(q,p,slot)) {
                    const bool writes = (send && (Routes::x_mask(p) & (1u << q))) ||
                                        (tx.w && p/M == q/M);
                    if (p != q && !writes) {
                        assert(TPOW_KREUSE && it && t < 2 && Routes::release_to(p,q,slot^1));
                        // Before q releases t, q preissues t+1, waiting on p's
                        // release at t-1. That release follows p issuing t.
                        assert(t+1 < 16);
                    }
                }
                const unsigned w = tx.w ? 2/M : 0;
                const unsigned common = w*kWBytes + (tx.bias ? kBiasBytes : 0);
                const unsigned before = common + (tx.x && c < 2 ? kXBytes : 0);
                const unsigned after = common + (send ? Routes::bytes : 0);
                totals.x_before += tx.x && c < 2;
                totals.x_after += send;
                totals.other += w + tx.bias;
                totals.arrivals_before += M + (c < 2 ? N - 1 : 0);
                totals.arrivals_after += Routes::readers(p,slot);
                totals.bytes_before += before;
                totals.bytes_after += after;
                if (before > totals.peak_before) totals.peak_before = before;
                if (after > totals.peak_after) totals.peak_after = after;
            }
            for (unsigned q = 0; q < size; ++q) {
                const auto tx = transfer<Head>(tiles[q],it,t);
                assert(received[q] == tx.bytes);
                assert(x_panels[q] == (tx.x ? (1u<<S)-1 : 0u));
                assert(w_panels[q] == (tx.w ? 3u : 0u));
            }
        }
    }
}

template<int M, int N, int S=N>
void grid(unsigned start, unsigned count, unsigned steps, Traffic& traffic) {
    for (unsigned p = start; p < start+count; p += M*N) {
        for (unsigned l = 0; l < 3; ++l) check_cluster<M,N,S,false>(p,steps,traffic);
        check_cluster<M,N,S,true>(p,steps,traffic);
    }
    assert(traffic.bytes_before == traffic.bytes_after);
}

int main() {
    for (unsigned mode : {8u,4u,0u}) {
        for (unsigned steps = kStepGroup; steps <= kTilesPerBlock; steps += kStepGroup) {
            Traffic t;
            if (!mode) grid<2,4>(0,kMainBlocks,steps,t);
            else if (mode == 4) grid<2,8,4>(0,kMainBlocks,steps,t);
            else grid<2,8>(0,kMainBlocks,steps,t);
            if (steps == kTilesPerBlock)
                std::printf("main senders=%u (0=portable) peak bytes incl bias %u -> %u\n",
                            mode, t.peak_before, t.peak_after);
            grid<2,4>(kMainBlocks,kMidBlocks,steps,t);
            grid<1,2>(0,kSideBlocks,steps,t);
            if (steps != kTilesPerBlock) continue;
            constexpr unsigned units = 1u << 22;
            constexpr unsigned grids = (units+kGridUnits-1)/kGridUnits;
            static_assert(padded_units(units%kGridUnits) == kGridUnits);
            std::printf("senders=%u (0=portable) grids=%u activation copies %llu -> %llu total copies %llu -> %llu "
                        "arrivals %llu -> %llu source bytes %llu\n",
                        mode, grids, grids*t.x_before, grids*t.x_after,
                        grids*(t.x_before+t.other), grids*(t.x_after+t.other),
                        grids*t.arrivals_before, grids*t.arrivals_after, grids*t.bytes_after);
        }
    }
}
