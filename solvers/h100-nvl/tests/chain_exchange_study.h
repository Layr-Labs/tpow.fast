// Optional CPU experiment for chain_exchange_test.h. Build the latter with
// -DTPOW_LAYOUT_STUDY. This is a deterministic model of the D4 starting
// layout. CUDA atomic issue order and lane pruning can change that layout.
// The row and column bytes, physical walks and subsequent DP are the same.
#pragma once

#if defined(__aarch64__)
#include <arm_neon.h>
#endif
#include <tuple>

namespace study {
using Quad = std::array<uint16_t, 4>;
constexpr int M = 1024;
constexpr int N = 4096;
constexpr int orientation_weights[4] = {35, 31, 34, 24};

static int distance(const uint8_t* a, const uint8_t* b) {
#if defined(__aarch64__)
    auto acc = vdupq_n_u16(0);
    for (int i = 0; i < N; i += 16)
        acc = vpadalq_u8(acc, vcntq_u8(veorq_u8(vld1q_u8(a + i), vld1q_u8(b + i))));
    return vaddvq_u16(acc);
#else
    int total = 0;
    for (int i = 0; i < N; i += 8) {
        uint64_t x, y;
        std::memcpy(&x, a + i, 8);
        std::memcpy(&y, b + i, 8);
        total += __builtin_popcountll(x ^ y);
    }
    return total;
#endif
}

struct Distances {
    std::vector<uint16_t> full;
    Bytes rounded;
    explicit Distances(const Bytes& a) : full(N * N), rounded(N * N) {
        for (int i = 1; i < N; ++i)
            for (int j = 0; j < i; ++j) {
                const int v = distance(a.data() + N * i, a.data() + N * j);
                full[i * N + j] = full[j * N + i] = v;
                rounded[i * N + j] = rounded[j * N + i] = std::clamp((v - 15744) >> 2, 0, 255);
            }
    }
};

// A serial approximation of the parallel quad builder. Use increasing
// proposer ID for the ordering that atomicAdd would choose on the GPU.
static std::vector<Quad> groups(Lookup r) {
    std::vector<Quad> quads;
    std::vector<bool> used(N);
    std::vector<std::vector<int>> top(N), nb(N);
    std::vector<int> price(N);
    // Refresh nearest neighbors at rounds 4 and 7. Between refreshes
    // filter out used vertices and retain the first eight survivors.
    for (int rd = 0; rd < 11; ++rd) {
        for (int i = 0; i < N; ++i)
            if (!used[i]) {
                if (rd == 0 || rd == 4 || rd == 7) {
                    auto& v = top[i];
                    v.clear();
                    for (int j = 0; j < N; ++j)
                        if (!used[j] && i != j) v.push_back(r(i, j) * N + j);
                    const int size = std::min(32, int(v.size()));
                    std::partial_sort(v.begin(), v.begin() + size, v.end());
                    v.resize(size);
                }
                auto& w = nb[i];
                w.clear();
                for (int key : top[i])
                    if (!used[key % N]) {
                        w.push_back(key % N);
                        if (w.size() == 8) break;
                    }
                price[i] = 0;
                for (int k = 0; k < 3; ++k)
                    price[i] += w.empty() ? 160 : r(i, w[std::min(k, int(w.size()) - 1)]);
            }
        constexpr int INF = 1000000000;
        std::vector<int> claims(N, INF), offer(N, INF);
        std::vector<Quad> proposed(N);
        // Each candidate is a length-three walk a-b-c-d. Deduct the sum
        // of the four vertices' opportunity costs from its cycle score.
        for (int b = 0; b < N; ++b)
            if (!used[b]) {
                int best = INF;
                auto& v = nb[b];
                for (int lane = 0; lane < 32; ++lane)
                    for (int h : {0, 4}) {
                        int ci = h + lane / 8, di = lane % 8;
                        if (ci >= int(v.size())) continue;
                        int c = v[ci];
                        if (di >= int(nb[c].size())) continue;
                        int d = nb[c][di];
                        if (d == b) continue;
                        for (int ai = 0; ai < int(v.size()) && ai + ci + di <= 10; ++ai) {
                            int a = v[ai];
                            if (a == c || d == a) continue;
                            int x = r(a, b), y = r(b, c), z = r(c, d), t = r(d, a);
                            int score = 3 * (17 * (x + y + z + t) - 4 * std::max({x, y, z, t})) -
                                        16 * (price[a] + price[b] + price[c] + price[d]);
                            if (score < best) {
                                best = score;
                                proposed[b] = {uint16_t(a), uint16_t(b), uint16_t(c), uint16_t(d)};
                            }
                        }
                    }
                if (best == INF) continue;
                offer[b] = best * N + b;
                for (auto v : proposed[b])
                    claims[v] = std::min(claims[v], offer[b]);
            }
        for (int b = 0; b < N; ++b)
            if (offer[b] != INF) {
                const auto& q = proposed[b];
                if (std::all_of(q.begin(), q.end(), [&](int i) { return claims[i] == offer[b]; })) {
                    quads.push_back(q);
                    for (auto i : q)
                        used[i] = true;
                }
            }
    }
    // Complete unmatched groups greedily, including the closing edge.
    while (quads.size() < M) {
        Quad q{};
        for (int i = 0; i < 4; ++i) {
            int best = 1000000000;
            for (int j = 0; j < N; ++j)
                if (!used[j]) {
                    int d = i == 0 ? 0 : i < 3 ? r(q[i - 1], j) : 34 * r(q[2], j) + 24 * r(q[0], j);
                    if (d < best) {
                        best = d;
                        q[i] = j;
                    }
                }
            assert(!used[q[i]]);
            used[q[i]] = true;
        }
        quads.push_back(q);
    }
    return quads;
}

static int slot(int chain, int step) {
    return (chain / 2) * 64 + 2 * ((step + 32 - 4 * (chain & 1)) & 31) + (chain & 1);
}

static int parent(int chain, int step, bool rev) {
    if (step < 4) return -1;
    if (chain & 1) return chain - 1;
    const auto q = slot(chain, step);
    if (!(q & 16) && ((q >> 5) & 3) == (rev ? 3 : 0)) return -1;
    return 2 * ((q + (!(q & 16) && rev ? 49 : -15)) / 64) + 1;
}
static Quad orient(const Quad& q, int o) {
    Quad out{};
    for (int i = 0; i < 4; ++i)
        out[i] = q[(o + ((o & 4) ? -i : i)) & 3];
    return out;
}

#ifdef TPOW_CHECK_CLOSE
// Independently trace actual K lines and cross-check every step-4
// parent and every closing target, including the reversed panel order.
static void check_close(bool rev) {
    std::array<int,4096> next;
    next.fill(-1);
    for (unsigned g = 0; g < 8; ++g)
        for (unsigned lane = 0; lane < 32; ++lane)
            for (unsigned t = 0; t < 15; ++t) {
                auto pos = [&](unsigned s) {
                    const unsigned panel = 4*g + (rev ? 3 - s/4 : s/4);
                    return wire::logical(128*panel + 32*(s%4) + lane);
                };
                assert(next[pos(t)] < 0);
                next[pos(t)] = int(pos(t+1));
            }
    unsigned before = 0, after = 0;
    for (int c = 0; c < 32; ++c) {
        const int to = wire::closing_target(c,rev ? 2 : 0);
        assert(wire::closing_target(c,3) < 0 && to < 32);
        if (!rev) assert(wire::closing_target(c,1) == to);
        for (int s = 0; s < 32; ++s) {
            const int from = parent(c,s,rev);
            auto take = [&](int a, int b) {
                for (int i = 0; i < 4; ++i) {
                    assert(next[4*a+i] == 4*b+i);
                    next[4*a+i] = -1;
                }
                ++after;
            };
            if (from >= 0) {
                if (s < 31) ++before;
                take(slot(from,s-4),slot(c,s));
            }
            if (s >= 28 && to >= 0)
                take(slot(c,s),slot(to,s-28));
        }
    }
    for (auto v : next) assert(v == -1);
    assert(before == (rev ? 800u : 832u) && after == 960u);
    std::printf("K links %u -> %u OK\n",before,after);
    for (unsigned shift = 0; shift <= 2048; ++shift) {
        constexpr unsigned half = 4u*255u*(14u+16u);
        for (unsigned mask = 0; mask < 64; ++mask) {
            unsigned both = 0, expected[2]{};
            for (unsigned j = 0; j < 2; ++j) {
                unsigned v = mask >> (3*j);
                unsigned price = (v & 1u) ? 3570u : 0u;
                unsigned back = (v & 2u) ? half : 0u;
                unsigned wrap = (v & 4u) ? half : 0u;
                expected[j] = price+back+wrap;
                assert(expected[j] < 65536u && price+back+shift < 65536u);
                both += (price+back+shift) << (16*j);
            }
            both -= shift * 65537u;
            if (mask & 4u) both += half;
            if (mask & 32u) both += half << 16;
            assert((both & 65535u) == expected[0] && (both >> 16) == expected[1]);
        }
    }
}
#endif

static Perm layout(Lookup r, Lookup k, bool rev, bool close = false) {
    constexpr int kw = 16;
    // Normalize the eight rotation/reflection costs and choose 32 starts.
    const auto qs = groups(r);
    struct Choice {
        Quad q;
        int dif, shift;
    };
    std::vector<std::array<Choice, 8>> costs(M);
    bool used[M]{};
    Quad hist[32][32]{};
    for (int id = 0; id < M; ++id) {
        int mn = 1000000000, sum = 0;
        for (int o = 0; o < 8; ++o) {
            auto q = orient(qs[id], o);
            int x = 0;
            for (int i = 0; i < 4; ++i)
                x += orientation_weights[i] * r(q[i], q[(i + 1) & 3]);
            costs[id][o] = {q, x, 0};
            sum += x;
            if (x < mn) {
                mn = x;
                if (id < 32) {
                    hist[id][0] = q;
                    used[id] = true;
                }
            }
        }
        for (auto& it : costs[id]) {
            it.dif -= mn;
            it.shift = 2048 - ((sum - 8 * mn) >> 4);
        }
    }
    auto between = [&](const Quad& first, const Quad& next) {
        int v = 0;
        for (int i = 0; i < 4; ++i)
            v += 3 * r(first[i], next[i]) + 11 * r(first[i], next[(i + 1) & 3]);
        return v;
    };
    for (int step = 1; step < 32; ++step) {
        using Bid = std::tuple<int, int, int, int>;
        std::array<std::vector<Bid>, 32> bids;
        for (int c = 0; c < 32; ++c) {
            int from = step == 31 && !close ? -1 : parent(c, step, rev);
            int to = close && step >= 28 ? wire::closing_target(c, rev ? 2 : 0) : -1;
            for (int id = 0; id < M; ++id)
                if (!used[id]) {
                    int best = 1000000000, ori = 0;
                    for (int o = 0; o < 8; ++o) {
                        const auto& it = costs[id][o];
                        int x = it.dif + between(hist[c][step - 1], it.q);
                        if (step < 31)
                            x += it.shift;
                        else
                            x += between(it.q, hist[c][0]);
                        if (from >= 0)
                            for (int j = 0; j < 4; ++j)
                                x += kw * k(hist[from][step - 4][j], it.q[j]);
                        if (to >= 0)
                            for (int j = 0; j < 4; ++j)
                                x += kw * k(hist[to][step - 28][j], it.q[j]);
                        if (x < best) {
                            best = x;
                            ori = o;
                        }
                    }
                    bids[c].emplace_back(best, c, id, ori);
                }
            std::partial_sort(bids[c].begin(), bids[c].begin() + (step == 31 ? 32 : 8), bids[c].end());
        }
        bool done[32]{};
        auto accept = [&](const Bid& bid) {
            auto [score, c, id, ori] = bid;
            if (!done[c] && !used[id]) {
                hist[c][step] = costs[id][ori].q;
                used[id] = done[c] = true;
            }
        };
        // The last step closes each cycle. Earlier steps bid by rank,
        // preferring lower cost and then the lower chain number.
        if (step == 31) {
            std::vector<Bid> all;
            for (const auto& v : bids)
                all.insert(all.end(), v.begin(), v.end());
            std::sort(all.begin(), all.end());
            for (const auto& b : all)
                accept(b);
        } else {
            for (int i = 0; i < 8; ++i) {
                std::array<Bid, 32> batch;
                for (int c = 0; c < 32; ++c)
                    batch[c] = bids[c][i];
                std::sort(batch.begin(), batch.end());
                for (auto b : batch)
                    accept(b);
            }
            for (int c = 0; c < 32; ++c)
                if (!done[c]) {
                    int id = 0;
                    while (used[id])
                        ++id;
                    accept({0, c, id, 0});
                }
        }
    }
    Perm p;
    for (int c = 0; c < 32; ++c)
        for (int s = 0; s < 32; ++s)
            std::copy_n(hist[c][s].begin(), 4, &p[4 * slot(c, s)]);
    return p;
}

static Bytes transpose(const Bytes& b) {
    Bytes out(N * N);
    for (int i = 0; i < N; ++i)
        for (int j = 0; j < N; ++j)
            out[j * N + i] = b[i * N + j];
    return out;
}

static void measure(const Perm& p, const Distances& r, const Distances& k, bool reverse, int round) {
    struct Full {
        const uint16_t* d;
        int operator()(int i, int j) const { return d ? d[i * N + j] : 0; }
    };
    Full z{nullptr}, rows{r.full.data()}, cols{k.full.data()};
    auto row = cost(p, reverse, rows, z), col = cost(p, reverse, z, cols);
    auto pred = cost(p, reverse, Lookup{r.rounded}, Lookup{k.rounded});
    int64_t intra = 0;
    for (int i = 0; i < N; ++i)
        intra += orientation_weights[i & 3] * rows(p[i], p[(i & ~3) + ((i + 1) & 3)]);
    // Per layer, 4096 cross links at 14 and 4096 within-group links
    // averaging 31. There are also 8*32*15 counted K links at 16.
    const double mean = double(row + col + intra) / (N * (14 + 31) + 3840 * 16);
    std::printf("round %d pred %lld row %lld col %lld intra %lld weighted-mean %.5f\n", round,
                (long long)pred, (long long)row, (long long)col, (long long)intra, mean);
    fflush(stdout);
}

// Use the full wrap without exchanges in the closing test. Otherwise
// check two exchanges as in the original model. Also measure longer runs.
static void run(Perm* order, const uint8_t seed[32]) {
    const auto sw = tpow::seed_words(seed);
    auto cur = generate(sw, tpow::stream_w(1), 0, D * D);
    for (int l = 1; l <= 3; ++l) {
        auto next = generate(sw, tpow::stream_w(l + 1), 0, D * D);
        Distances rows(cur), cols(transpose(next));
        std::printf("P%d\n", l);
        auto state = layout(Lookup{rows.rounded}, Lookup{cols.rounded}, l == 3);
#ifdef TPOW_CHECK_CLOSE
        check_close(l == 3);
        for (int r = 0; r < 2; ++r)
            for (int k = 0; k < 2; ++k)
                sweep(state, rows.rounded, cols.rounded, l == 3, r, k);
        measure(state, rows, cols, l == 3, -1);
        state = layout(Lookup{rows.rounded}, Lookup{cols.rounded}, l == 3, true);
#endif
        for (int r = 0; r <= 8; ++r) {
#ifdef TPOW_CHECK_CLOSE
            if (r == 0) order[l] = state;
#else
            if (r == 2) order[l] = state;
#endif
            measure(state, rows, cols, l == 3, r);
            if (r < 8)
                for (int k = 0; k < 2; ++k)
                    sweep(state, rows.rounded, cols.rounded, l == 3, r, k);
        }
        cur = std::move(next);
    }
}
} // namespace study
