// Check the K256 producer/reader graph without relying on GPU timing.
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <initializer_list>

using namespace tpow_schedule;
using Count = unsigned long long;
struct Traffic {
    Count x_before = 0, x_after = 0, other = 0;
    Count arrivals_before = 0, arrivals_after = 0;
    Count bytes_before = 0, bytes_after = 0;
    Count needs_lookahead = 0;
    unsigned peak_before = 0, peak_after = 0;
};

template<int M, int N, bool Head>
void check_cluster(unsigned base, unsigned steps, Traffic& totals) {
    using Routes = Multicast<M, N>;
    constexpr unsigned size = M*N;
    static_assert(kXSenders == 2);
    assert(base % size == 0);
    unsigned readers[size]{}, producers[size]{};
    for (unsigned p = 0; p < size; ++p) {
        unsigned releases = 0;
        for (unsigned q = 0; q < size; ++q) {
            // Derive consumers independently from the TMA destination sets.
            const bool x = Routes::sends_x(p) && (Routes::x_mask(p) & (1u << q));
            const bool w = q/M == p/M;
            assert(Routes::release_to(q,p) == (x || w));
            if (Routes::release_to(q,p)) {
                ++releases;
                readers[p] |= 1u << q;
                producers[q] |= 1u << p;
            }
        }
        assert(releases == Routes::readers(p));
        for (unsigned q = size; q < 32; ++q) assert(!Routes::release_to(p,q));
    }
    for (unsigned it = 0; it < steps; ++it) {
        Tile tiles[size];
        for (unsigned p = 0; p < size; ++p) tiles[p] = tile_at<M,N>(base+p,it,steps);
        for (unsigned t = 0; t < 16; ++t) {
            unsigned ready_from[size]{};
            unsigned received[size]{}, x_panels[size]{}, w_panels[size]{};
            for (unsigned p = 0; p < size; ++p) {
                const auto tx = transfer<Head>(tiles[p],it,t);
                const unsigned c = p/M;
                assert(tx.panel < 32 && !(tx.panel & 1));
                const bool send = tx.x && Routes::sends_x(p);
                if (send) {
                    assert(c < 2 && !(Routes::x_mask(p) >> size));
                    for (unsigned q = 0; q < size; ++q) if (Routes::x_mask(p) & (1u << q)) {
                        const auto dst = transfer<Head>(tiles[q],it,t);
                        assert(dst.x && !(x_panels[q] & (1u << c)));
                        const unsigned source = act_offset_tile(tx.panel, tiles[p].row) + c*kActStride;
                        const unsigned row = tiles[q].row * 192;
                        assert(source == act_offset(dst.panel+c, row));
                        assert(source+kXBytes == act_offset(dst.panel+c, row+191) + 128);
                        ready_from[q] |= 1u << p;
                        x_panels[q] |= 1u << c;
                        received[q] += kXBytes;
                    }
                }
                if (tx.w) {
                    for (unsigned half = p%M; half < 2; half += M)
                        for (unsigned q = c*M; q < (c+1)*M; ++q) {
                            const auto dst = transfer<Head>(tiles[q],it,t);
                            assert(dst.w && dst.panel == tx.panel && tiles[q].col == tiles[p].col);
                            assert(!(w_panels[q] & (1u << half)));
                            ready_from[q] |= 1u << p;
                            w_panels[q] |= 1u << half;
                            received[q] += kWBytes;
                        }
                }
                if (tx.bias) received[p] += kBiasBytes;
                const unsigned w = tx.w ? 2/M : 0;
                const unsigned common = w*kWBytes + (tx.bias ? kBiasBytes : 0);
                const unsigned before = common + (tx.x ? 2*kXBytes/N : 0);
                const unsigned after = common + (send ? kXBytes : 0);
                totals.x_before += tx.x ? (N == 2 ? 1 : 8/N) : 0;
                totals.x_after += send;
                totals.other += w + tx.bias;
                totals.arrivals_before += M + N - 1;
                totals.arrivals_after += Routes::readers(p);
                totals.bytes_before += before;
                totals.bytes_after += after;
                if (before > totals.peak_before) totals.peak_before = before;
                if (after > totals.peak_after) totals.peak_after = after;
            }
            for (unsigned q = 0; q < size; ++q) {
                const auto tx = transfer<Head>(tiles[q],it,t);
                // The producers that q signals must have issued this stage
                // (including the preceding wait_empty) before q releases it.
                // Start with local issue and mandatory incoming transfers.
                unsigned issued = ready_from[q] | (1u << q);
                if (producers[q] & ~issued) ++totals.needs_lookahead;
                // WG0 also issues the next stage before release. Its wait on
                // the other slot observes each reader's prior release, which
                // in turn follows that reader issuing the current stage.
                if ((it || t) && (it+1 < steps || t < 15)) issued |= readers[q];
                assert((producers[q] & ~issued) == 0);
                assert(received[q] == tx.bytes);
                assert(x_panels[q] == (tx.x ? 3u : 0u));
                assert(w_panels[q] == (tx.w ? 3u : 0u));
            }
        }
    }
}

template<int M, int N>
void grid(unsigned start, unsigned count, unsigned steps, Traffic& traffic) {
    for (unsigned p = start; p < start+count; p += M*N) {
        for (unsigned l = 0; l < 3; ++l) check_cluster<M,N,false>(p,steps,traffic);
        check_cluster<M,N,true>(p,steps,traffic);
    }
    assert(traffic.bytes_before == traffic.bytes_after);
}

int main() {
    for (bool portable : {false,true}) {
        for (unsigned steps = kStepGroup; steps <= kTilesPerBlock; steps += kStepGroup) {
            Traffic t;
            if (portable) grid<2,4>(0,kMainBlocks,steps,t);
            else grid<2,8>(0,kMainBlocks,steps,t);
            if (steps == kTilesPerBlock)
                std::printf("main N=%u peak bytes incl bias %u -> %u\n",
                            portable ? 4 : 8, t.peak_before, t.peak_after);
            grid<2,4>(kMainBlocks,kMidBlocks,steps,t);
            grid<1,2>(0,kSideBlocks,steps,t);
            assert((t.needs_lookahead != 0) == bool(TPOW_KREUSE));
            if (steps != kTilesPerBlock) continue;
            constexpr unsigned units = 1u << 22;
            constexpr unsigned grids = (units+kGridUnits-1)/kGridUnits;
            static_assert(padded_units(units%kGridUnits) == kGridUnits);
            std::printf("N=%u grids=%u activation copies %llu -> %llu total copies %llu -> %llu "
                        "arrivals %llu -> %llu source bytes %llu\n",
                        portable ? 4 : 8, grids, grids*t.x_before, grids*t.x_after,
                        grids*(t.x_before+t.other), grids*(t.x_after+t.other),
                        grids*t.arrivals_before, grids*t.arrivals_after, grids*t.bytes_after);
        }
    }
}
