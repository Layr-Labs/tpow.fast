// Model every sender, receiver and empty barrier on both retained
// steps. A normal step must still account for W in the same slot.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <cassert>
#include <cstdio>
#include <initializer_list>

using namespace tpow_schedule;
template<bool Mid>
static void check() {
    constexpr unsigned count = Mid ? 8u : 16u;
    auto row = [](unsigned b) { return Mid ? (b & 3u) : front_row(b); };
    auto col = [](unsigned b) { return Mid ? (b >> 2u) : front_col(b); };
    unsigned before = 0, after = 0;
    for (unsigned slot = 0; slot < 2; ++slot) {
        for (unsigned turn = 0; turn <= 1; ++turn) {
            unsigned mask[count]{}, total[count]{};
            for (unsigned b = 0; b < count; ++b) {
                for (unsigned tid = 0; tid < 384u; ++tid) {
                    bool send = turn ? row_sender<Mid>(tid) : Mid
                        ? tid == 0u || (tid < 4u && ((tid ^ b) & 2u) == 2u * slot)
                        : front_sends(tid,slot);
                    if (!send) continue;
                    assert(tid < 32u);
                    unsigned to = Mid ? (b ^ (tid ? tid : 4u)) : front_peer(b,row(b),tid);
                    assert(to < count && !(mask[to] & (1u << b)));
                    mask[to] |= 1u << b;
                    total[to] += turn ? row_votes<Mid>(tid,row(b),slot) : 1u;
                    ++(turn ? after : before);
                }
            }
            for (unsigned b = 0; b < count; ++b) {
                const bool active = row(b)/2 == slot;
                assert(total[b] == (Mid ? (active ? 4u : 1u) : (active ? 7u : 3u)));
                for (unsigned p = 0; p < count; ++p) {
                    // Local lifetime is protected by the same issuing
                    // warp's join of all three consumer warpgroups.
                    const bool input = row(p) == row(b) && b != p;
                    const bool weight = !turn && active && col(p) == col(b) && (!Mid || p != b);
                    assert(bool(mask[b] & (1u << p)) == (input || weight));
                }
            }
        }
    }
    assert(before == (Mid ? 40u : 160u) && after == (Mid ? 16u : 96u));

    // A counter returns to the same address every fourth step.
    // Two intervening stages use the other bank. Track both the
    // producer parity and the panel that actually remains in W.
    unsigned phase[4]{}, marker[4]{}, w[2]{}, turns = 0;
    for (unsigned v = 0; v < 39 * 264u; ++v) {
        const Tile tile = {0,0,0,0,v == 0,v != 0,false,true};
        for (unsigned t = 0; t < 16; ++t) {
            unsigned at = v * 16u + t, slot = t & 1u;
            const auto tx = transfer<false>(tile,v,t);
            assert(tx.x && tx.bias == (v == 0u && t == 2u));
            if (at >= 2u) {
                unsigned k = (t + 2u) & 3u;
                assert(marker[k] == at - 1);
                assert(phase[k] == (((t + 14u) >> 2u) & 1u));
                phase[k] ^= 1u;
                marker[k] = 0;
            }
            if (v && t < 2u) {
                assert(!tx.w && tx.panel == w[slot] && tx.bytes == 2*kXBytes);
                ++turns;
            } else {
                assert(tx.w);
                w[slot] = tx.panel;
            }
            assert(marker[t & 3u] == 0);
            marker[t & 3u] = at + 1;
        }
    }
    std::printf("4x%u, return messages per turn %u -> %u, %u retained steps OK\n",
                count/4,before,after,turns);
}

// Each physical weight column receives four cache hints on a
// visit. Each must name a different one of the four panels left
// in shared memory on the previous turn and read again next turn.
static void check_refresh(unsigned modes) {
    unsigned requests = 0, side = 0;
    for (unsigned v = 0; v < 39 * 264u; ++v) {
        const Tile tile = {0,0,0,0,v == 0,v != 0,false,true};
        unsigned seen[16]{};
        for (unsigned t = 14; t < 16; ++t) {
            unsigned panel = transfer<false>(tile,v,t).panel;
            auto post = [&](unsigned col, unsigned owner) {
                const unsigned mode = col < 12 ? 1u : (col < 14 ? 2u : 4u);
                if (!(modes & mode)) return;
                unsigned p = refresh_w2(panel, owner);
                assert(p < 32 && col < 16 && !(seen[col] & (1u << p)));
                seen[col] |= 1u << p;
                const unsigned raw = (p*4096u + col*256u)*128u;
                const unsigned y = (512u + 16u*p + col)*16u;
                assert(raw + 32768u <= (1u << 24));
                assert(y*2048u == raw + WeightPool::matrix && y + 16u <= 16384u);
                ++requests;
            };
            for (unsigned b = 0; b < 48; ++b) {
                unsigned row = front_row(b & 15u);
                if (row/2u != (t & 1u))
                    post(4u*(b/16u) + front_col(b & 15u), row & 1u);
            }
            for (unsigned b = 0; b < 8; ++b) {
                if ((b & 3u)/2u != (t & 1u)) post(12u + b/4u, b & 1u);
                if (t == 14u) {
                    post(14u + (b & 1u), b >> 1u);
                    side += (modes >> 2u) & 1u;
                }
            }
        }
        unsigned set = 0;
        for (unsigned t = 14; t < 16; ++t) {
            const unsigned p = transfer<false>(tile, v+1u, t).panel;
            assert(p == transfer<false>(tile, v, t-14u).panel);
            if (v) assert(p == transfer<false>(tile, v-1u, t).panel);
            set |= 3u << p;
        }
        for (unsigned c = 0; c < 16; ++c) {
            unsigned group = c < 12 ? 1u : (c < 14 ? 2u : 4u);
            assert(seen[c] == ((modes & group) ? set : 0));
        }
    }
    unsigned count = ((modes & 1u) ? 48u : 0u) +
                     ((modes & 2u) ? 8u : 0u) +
                     ((modes & 4u) ? 8u : 0u);
    assert(side == ((modes & 4u) ? 8u*39u*264u : 0u));
    assert(requests == count*39u*264u);
    std::printf("W2 refresh %u total, %u side hints OK\n", requests, side);
}

static void check_pool() {
    using P = WeightPool;
    constexpr size_t mib = size_t(1) << 20u;
    static_assert(P::page == 2*mib && P::matrix == 16*mib);
    for (size_t i = 0; i < P::page; ++i) {
        const size_t start = (size_t(1) << 40) + i;
        const size_t raw = start + P::align_pad(start);
        const size_t packed = raw + P::packed;
        const size_t ring = raw + P::ring;
        assert(raw >= start && raw < start+P::page);
        assert(raw%P::page == 0 && packed%P::page == 0 && ring%P::page == 0);
        assert(raw + 4*P::matrix == packed && packed + 4*P::matrix == ring);
        assert((ring-packed) % (12*P::page) == (56*P::page) % (12*P::page));
        for (size_t pages : {8u, 16u, 17u}) {
            const size_t bytes = 6*mib + (pages+1)*P::page;
            const size_t last = ring + 6*mib + pages*P::page;
            assert(last >= ring+9*mib && last <= ring+bytes);
            assert(ring+bytes <= start + P::ring + bytes + P::page - 1);
        }
    }
    std::printf("Weight and ring offsets, %zu base residues OK\n", P::page);
}

int main() {
    check_pool();
    for (unsigned modes = 0; modes < 8; ++modes) check_refresh(modes);
    check<false>();
    check<true>();
}
