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
#if defined(TPOW_CHECK_ARC) && TPOW_CHECK_ARC
constexpr int orientation_weights[4] = {48,20,48,12};
#else
constexpr int orientation_weights[4] = {35, 31, 34, 24};
#endif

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
static std::vector<Quad> groups(Lookup r, [[maybe_unused]] const Lookup* k=nullptr) {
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
#if defined(TPOW_CHECK_ARC) && TPOW_CHECK_ARC
                            int score=wire::pair_price(x,y,z,t,price[a]+price[b]+price[c]+price[d]);
#ifdef TPOW_CHECK_DIAGONAL
                            if (k) score+=wire::diagonal_price((*k)(a,c),(*k)(b,d),TPOW_CHECK_DIAGONAL);
#endif
#else
                            int score = 3 * (17 * (x + y + z + t) - 4 * std::max({x, y, z, t})) -
                                        16 * (price[a] + price[b] + price[c] + price[d]);
#endif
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
                    int d = i == 0 ? 0 : i < 3 ? r(q[i - 1], j) : orientation_weights[2] * r(q[2], j) + orientation_weights[3] * r(q[0], j);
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

static Perm layout(Lookup r, Lookup k, bool rev, bool close = false, int kw=16) {
    // Normalize the eight rotation/reflection costs and choose 32 starts.
    const auto qs = groups(r,&k);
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
#if defined(TPOW_CHECK_ARC) && TPOW_CHECK_ARC
            it.shift=wire::pair_shift(sum-8*mn);
#else
            it.shift = 2048 - ((sum - 8 * mn) >> 4);
#endif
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
    constexpr int arc_sum=orientation_weights[0]+orientation_weights[1]+
                          orientation_weights[2]+orientation_weights[3];
    const double mean=double(row+col+intra)/(N*14+(N/4)*arc_sum+3840*16);
    std::printf("round %d pred %lld row %lld col %lld intra %lld weighted-mean %.5f\n", round,
                (long long)pred, (long long)row, (long long)col, (long long)intra, mean);
    fflush(stdout);
}

#ifdef TPOW_CHECK_P0
// Standalone model of the P0 search. The initial CPU grouping models
// the open paths, without depending on CUDA's order of proposals.
static void initial_paths(Perm& perm, const Distances& d) {
    auto quads = groups(Lookup{d.rounded});
    assert(quads.size() == M);
    auto edge = [&](unsigned a, unsigned b) { return d.rounded[N*a+b]; };
    for (auto& q : quads) {
        Quad v = q;
        std::sort(v.begin(),v.end());
        int best = 100000;
        do {
            const int c = edge(v[0],v[1]) + edge(v[1],v[2]) + edge(v[2],v[3]);
            if (c < best) { q = v; best = c; }
        } while (std::next_permutation(v.begin(),v.end()));
    }
    for (unsigned p = 0; p < 32; ++p) {
        auto join = [&](unsigned l, unsigned u) {
            if (!p) return std::pair<int,bool>{l == u ? 0 : 1,false};
            const auto v = perm[wire::path_index(p-1,3,l)];
            const auto& q = quads[32*p+u];
            int a = edge(v,q[0]), b = edge(v,q[3]);
            return std::pair<int,bool>{std::min(a,b),b<a};
        };
        bool used[32]{}, taken[32]{};
        unsigned next[32]{};
        for (int i = 0; i < 32; ++i) {
            int best = 100000;
            unsigned src = 0, dest = 0;
            for (unsigned l = 0; l < 32; ++l) if (!used[l])
                for (unsigned u = 0; u < 32; ++u) if (!taken[u]) {
                    const int c = join(l,u).first;
                    if (c < best) { best = c; src = l; dest = u; }
                }
            used[src] = taken[dest] = true;
            next[src] = dest;
        }
        for (int r = 0; r < 2; ++r) for (unsigned l = 0; l < 32; ++l) {
            int gain = 0;
            unsigned other = l;
            for (unsigned i = 0; i < 32; ++i) {
                int g = join(l,next[l]).first + join(i,next[i]).first
                    - join(l,next[i]).first - join(i,next[l]).first;
                if (g > 0 && g >= gain) { gain = g; other = i; }
            }
            std::swap(next[l],next[other]);
        }
        for (unsigned l = 0; l < 32; ++l) {
            auto q = quads[32*p+next[l]];
            if (join(l,next[l]).second) std::reverse(q.begin(),q.end());
            for (unsigned t = 0; t < 4; ++t) {
                const unsigned k = wire::path_index(p,t,l);
                assert(k == 128*p + ((l%16)/2)*8 + (l/16)*2 + (l%2) + (t%2)*4 + (t/2)*64);
                perm[k] = q[t];
            }
        }
    }
}

// Independently visit two complete orders including both turns.
template<class T>
static std::pair<int,int> path_score(const Perm& perm, const T& table) {
    auto id = [&](unsigned t, unsigned l) {
        t %= 256u;
        unsigned p = (t / 4u % 32u) ^ (t >= 128u ? 28u : 0u);
        return perm[wire::logical(p*128u + 32u*(t%4) + l)];
    };
    int serial = 0, across = 0;
    for (unsigned t = 0; t < 256; ++t)
        for (unsigned l = 0; l < 32; ++l) {
            const unsigned v = N*id(t,l);
            serial += table[v+id(t+1,l)];
            if (l < 16) across += table[v+id(t,l+16)];
        }
    return {serial,across};
}

static wire::PathChoice path_pass(Perm& perm, const Bytes& d, unsigned a, unsigned b) {
    auto at = [&](unsigned p, unsigned t, unsigned l) {
        return perm[wire::path_index(p,t,l)];
    };
    auto diff = [&](unsigned x, unsigned y, unsigned r, unsigned s) {
        return int(d[N*x+s]) + d[N*y+r] - d[N*x+r] - d[N*y+s];
    };
    int u[32]{}, f[32]{}, r[32]{};
    for (unsigned p = 0; p < 32; ++p) {
        for (unsigned j = 0; j < 4; ++j)
            u[p] += diff(at(p,j,a),at(p,j,b),at(p,j,a^16u),at(p,j,b^16u));
        auto link = [&](unsigned q) {
            return diff(at(p,3,a),at(p,3,b),at(q,0,a),at(q,0,b));
        };
        f[p] = wire::kSerialPrice * link(p == 31 ? 28 : p+1);
        if (p%4 == 3) r[p] = wire::kSerialPrice * link(p < 7 ? 0 : p-7);
    }
    using C = wire::PathChoice;
    std::array<C,4> old{};
    for (unsigned g = 0; g < 8; ++g) {
        std::array<C,4> next{};
        unsigned i = 4*g;
        for (unsigned state = 0; state < 4; ++state) {
            C local = wire::path_group(g,state,2*u[i],2*u[i+1],2*u[i+2],2*u[i+3],
                2*f[i],2*f[i+1],2*f[i+2],g == 0 ? r[3] : g == 7 ? f[31] : 0);
            C best = g ? C{1000000,0} : local;
            if (g) for (unsigned prev = 0; prev < 4; ++prev) {
                auto z = wire::path_join(old[prev],local,prev,state,f[i-1],r[i+3]);
                if (z.precedes(best)) best = z;
            }
            next[state] = best;
        }
        old = next;
    }
    C best{0,0};
    for (C z : old) if (z.precedes(best)) best = z;
    for (unsigned p = 0; p < 32; ++p) if (best.mask & (1u << p))
        for (unsigned j = 0; j < 4; ++j)
            std::swap(perm[wire::path_index(p,j,a)],perm[wire::path_index(p,j,b)]);
    return best;
}

static void check_p0(Perm& perm, const Bytes& w1) {
    Distances d(transpose(w1));
    initial_paths(perm,d);
    auto report = [&](unsigned round) {
        auto sorted = perm;
        std::sort(sorted.begin(),sorted.end());
        for (int i = 0; i < N; ++i) assert(sorted[i] == i);
        const auto cost = path_score(perm,d.full);
        std::printf("P0 %u serial %d across %d mean %.6f\n",round,
            cost.first,cost.second,double(cost.first+cost.second)/12288.0);
    };
    report(0);
    for (unsigned pass = 0; pass < 4; ++pass) {
        unsigned used = 0;
        for (unsigned id = 0; id < 8; ++id) {
            const unsigned a = wire::pair_lane(id,pass), b = a ^ (1u << pass);
            assert(a < 32 && b < 32 && a/16 == b/16);
            const unsigned pair = (1u<<a) | (1u<<b);
            assert(!(used & pair));
            used |= pair;
            const auto before = path_score(perm,d.rounded);
            const auto change = path_pass(perm,d.rounded,a,b);
            const auto after = path_score(perm,d.rounded);
            assert(change.price <= 0);
            assert(wire::kSerialPrice*(after.first - before.first) + after.second - before.second == change.price);
        }
        assert(used == (pass&1 ? 0x0000ffffu : 0xffff0000u));
        report(pass+1);
    }
}
#endif

#if defined(TPOW_CHECK_TRIPLES) || defined(TPOW_CHECK_DUAL)
[[maybe_unused]] static constexpr double factor = N * 45 + 3840 * triples::kw + (N/2)*(16+4+2);

template<class T>
static int64_t total8(const Perm& p, bool reverse, const T& r, const T& k,
                      unsigned weight=triples::kw) {
    struct Read {
        const T* t;
        int operator()(unsigned a, unsigned b) const { return t ? (*t)[N*a+b] : 0; }
    };
    Read zero{nullptr}, row{&r}, col{&k};
    int64_t result = cost(p,reverse,row,zero) + cost(p,reverse,zero,col)/16*weight;
    for (unsigned j = 0; j < N; ++j) {
        result += orientation_weights[j&3] * row(p[j],p[(j&~3u)+((j+1)&3u)]);
        const auto i = wire::logical(j);
        for (unsigned bit : {16u,8u,4u}) {
            if (!(j&bit)) result += (bit==16 ? 16 : bit/2) * col(p[i],p[wire::logical(j^bit)]);
        }
    }
    return result;
}

static unsigned color8(unsigned q) {
    return ((q^(q>>1))&1u) + 2u*(((q>>2)^(q>>3))&1u);
}

static void verify_group_colors() {
    using namespace triples;
    bool seen[M]={};
    for (unsigned c=0; c<4; ++c) for (unsigned a=0; a<256; ++a) {
        const unsigned q=triples::slot(a,c);
        assert(q<M && !seen[q] && color8(q)==c);
        seen[q]=true;
        for (unsigned v : {q^1u,q^4u,q^8u,(q&~63u)|((q+2)&63u),(q&~63u)|((q+62)&63u)})
            assert(color8(v)!=c);
        for (bool rev : {false,true}) {
            const unsigned v=serial_neighbor(q,rev);
            if (v!=M) assert(v<M && color8(v)!=c && serial_neighbor(v,rev)==q);
        }
    }
    for (bool x : seen) assert(x);
    std::array<unsigned,4> permutation{0,1,2,3};
    unsigned id=0;
    do {
        auto z=orientation(id++);
        assert(z.a==permutation[0] && z.b==permutation[1] &&
               z.c==permutation[2] && z.d==permutation[3]);
    } while (std::next_permutation(permutation.begin(),permutation.end()));
    assert(id==24);
    std::puts("24 orientations and 1024 independent slots OK");
}

static unsigned best_position(const Perm& p, const Bytes& rows, const Bytes& cols,
                              unsigned where, unsigned src, bool rev,
                              unsigned weight=triples::kw, unsigned* marginal=nullptr) {
    using namespace triples;
    unsigned outer[4][4], z[4];
    const unsigned left=4*((where&~63u)|((where+62)&63u));
    const unsigned right=4*((where&~63u)|((where+2)&63u));
    for (unsigned j=0; j<4; ++j) {
        z[j]=p[4*src+j];
        const unsigned u=z[j]*N;
        for (unsigned i=0; i<4; ++i) {
            unsigned d=3*(rows[u+p[left+i]]+rows[u+p[right+i]]) +
                       11*(rows[u+p[left+(i+3)%4]]+rows[u+p[right+(i+1)%4]]);
            const unsigned v=serial_neighbor(where,rev);
            if (!marginal) d+=weight*cols[u+p[4*(where^1u)+i]];
            if (v!=M) d+=weight*cols[u+p[4*v+i]];
            d+=4*cols[u+p[4*(where^8u)+i]]+2*cols[u+p[4*(where^4u)+i]];
            outer[i][j]=d;
        }
    }
    unsigned best=~0u;
    for (unsigned lane=0; lane<24; ++lane) {
        Order s=orientation(lane);
        unsigned x[4]={s.a,s.b,s.c,s.d};
        unsigned value=0;
        for (unsigned i=0; i<4; ++i) {
            value+=outer[i][x[i]]+orientation_weights[i]*rows[z[x[i]]*N+z[x[(i+1)%4]]];
            if (i<2) value+=16*cols[z[x[i]]*N+z[x[i+2]]];
        }
        assert(value<=(weight==kw ? bound : coupled::limit));
        if (marginal) marginal[lane]=value;
        best=std::min(best,value*32+lane);
    }
    return best;
}

#endif

#ifdef TPOW_CHECK_DUAL
static unsigned duplex_color(unsigned id) {
    return (id&1u)|((id^(id>>1)^(id>>2))&2u);
}
static void verify_pair_colors() {
    bool seen[M/2]={};
    for (unsigned c=0;c<4;++c) for (unsigned a=0;a<128;++a) {
        const unsigned u=coupled::pair_id(a,c);
        assert(u<M/2 && !seen[u] && duplex_color(u)==c);
        seen[u]=true;
        for (auto v : {2*u,2*u+1}) {
            for (auto q : {v^4u,v^8u,(v&~63u)|((v+2)&63u),(v&~63u)|((v+62)&63u)})
                assert(duplex_color(q/2)!=c);
            for (bool rev : {false,true}) {
                auto k=triples::serial_neighbor(v,rev);
                if (k<M) assert(duplex_color(k/2)!=c);
            }
        }
    }
}

static void paired(Perm& p, const Distances& r, const Distances& k, bool rev, bool last) {
    using namespace triples;
    verify_group_colors();
    verify_pair_colors();
    constexpr unsigned w=coupled::serial;
    const auto full0=total8(p,rev,r.full,k.full,w);
    const double units=N*45+(last ? 0u : (3840*w+(N/2)*(16+4+2)));
    auto single=p, chosen=p;
    std::array<unsigned,4> order[24];
    for (unsigned i=0;i<24;++i) {
        const auto s=orientation(i);
        order[i]={s.a,s.b,s.c,s.d};
    }
    auto assign=[&](Perm& dest,const Perm& from,unsigned q,unsigned id) {
        for (unsigned i=0;i<4;++i) dest[q*4+i]=from[q*4+order[id][i]];
    };
    // The CUDA loop uses the same twelve constant left permutations
    // in both warps. Warp one reads complemented row numbers.
    for (unsigned a=0;a<12;++a) for (unsigned d=0;d<4;++d)
        assert(order[23-a][d]==(order[a][d]^3u));
    for (unsigned round=0;round<3;++round) {
        unsigned changed=0,stuck=0;
        for (unsigned color=0;color<4;++color) {
            const auto stable=p, old_single=single;
            for (unsigned i=0;i<256;++i) {
                unsigned q=triples::slot(i,color);
                auto best=best_position(old_single,r.rounded,k.rounded,q,q,rev,w);
                assign(single,old_single,q,best&31u);
            }
            int64_t predicted=0;
            for (unsigned i=0;i<128;++i) {
                const unsigned q=2*coupled::pair_id(i,color);
                unsigned local[2][24];
                for (unsigned h=0;h<2;++h)
                    best_position(stable,r.rounded,k.rounded,q+h,q+h,rev,w,local[h]);
                unsigned cross[4][4];
                for (unsigned a=0;a<4;++a) for (unsigned b=0;b<4;++b)
                    cross[a][b]=w*k.rounded[N*stable[q*4+a]+stable[q*4+4+b]];
                unsigned pick=~0u,before=0,alone=~0u;
                for (unsigned a=0;a<24;++a) for (unsigned b=0;b<24;++b) {
                    unsigned score=local[0][a]+local[1][b];
                    for (int d=0;d<4;++d) score+=cross[order[a][d]][order[b][d]];
                    assert(score<=coupled::limit);
                    if (!a && !b) before=score;
                    if (!a || !b) alone=std::min(alone,score);
                    pick=std::min(pick,(score<<10)|(a<<5)|b);
                }
                predicted+=before-(pick>>10);
                changed+=(pick>>10)<before;
                stuck+=alone==before && (pick>>10)<before;
                assign(p,stable,q,(pick>>5)&31u);
                assign(p,stable,q+1,pick&31u);
            }
            const auto old=total8(stable,rev,r.rounded,k.rounded,w);
            assert(old-total8(p,rev,r.rounded,k.rounded,w)==predicted);
            auto copy=p;
            std::sort(copy.begin(),copy.end());
            for (int j=0;j<N;++j) assert(copy[j]==j);
        }
        if (round==1) chosen=p;
        std::printf("joint %u last %d changed %u stuck %u raw %.6f gain %.6f single %.6f\n",
                    round+1,int(last),changed,stuck,full0/units,
                    (full0-total8(p,rev,r.full,k.full,w))/units,
                    (full0-total8(single,rev,r.full,k.full,w))/units);
    }
    p=chosen;
}
#endif

#ifdef TPOW_CHECK_TRIPLES
static void cycles(Perm& p, const Distances& r, const Distances& k, bool rev) {
    using namespace triples;
    verify_group_colors();
    const auto full0=total8(p,rev,r.full,k.full);
    Perm candidate{};
    for (unsigned round=0; round<3; ++round) {
        unsigned n2=0,n3=0;
        for (unsigned color=0; color<4; ++color) {
            const auto stable=p;
            std::vector<unsigned> price(256*256);
            const auto before=total8(p,rev,r.rounded,k.rounded);
            auto group = [&](unsigned a){ return triples::slot(a,color); };
            for (unsigned a=0; a<256; ++a) for (unsigned b=0; b<256; ++b)
                price[256*a+b]=best_position(stable,r.rounded,k.rounded,group(a),group(b),rev);
            auto edge = [&](unsigned a, unsigned b) {
                return int(price[256*a+b]>>5)-int(price[257*a]>>5);
            };
            Cycle pick[256];
            for (auto& v : pick) v={0,~0u};
            auto offer = [&](unsigned a,unsigned b,unsigned c) {
                const int d=edge(a,b)+edge(b,c)+edge(c,a);
                if (d>=0) return;
                Cycle v{d,cycle_code(a,b,c)};
                assert(successor(a,v.id)==b && successor(b,v.id)==c);
                if (a!=c) assert(successor(c,v.id)==a && cycle_code(c,a,b)==v.id &&
                                  cycle_code(b,c,a)==v.id);
                else assert(cycle_code(b,a,b)==v.id);
                if (improves(v,pick[a])) pick[a]=v;
                if (improves(v,pick[b])) pick[b]=v;
                if (improves(v,pick[c])) pick[c]=v;
            };
            for (unsigned a=0; a<256; ++a) for (unsigned b=a+1; b<256; ++b) {
                offer(a,b,a);
                for (unsigned c=b+1; c<256; ++c) {
                    offer(a,b,c);
                    offer(a,c,b);
                }
            }
            int64_t predicted=0;
            for (unsigned i=0; i<256; ++i) {
                const unsigned key=pick[i].id;
                unsigned from=i;
                if (key!=~0u) {
                    unsigned j=successor(i,key), next=successor(j,key);
                    if (pick[j].id==key && pick[next].id==key) {
                        from=j;
                        if (next==i) ++n2; else ++n3;
                    }
                }
                const auto o=orientation(price[256*i+from]&31u);
                unsigned at=4*group(i);
                for (auto j : {o.a,o.b,o.c,o.d}) p[at++]=stable[4*group(from)+j];
                unsigned stay=0;
                for (unsigned j=0; j<4; ++j) {
                    const unsigned q=group(i), a=4*q+j;
                    const unsigned v=stable[a], u=N*v;
                    const unsigned l=4*((q&~63u)|((q+62)&63u));
                    const unsigned h=4*((q&~63u)|((q+2)&63u));
                    stay+=orientation_weights[j]*r.rounded[u+stable[4*q+((j+1)&3u)]];
                    stay+=3*(r.rounded[u+stable[l+j]]+r.rounded[u+stable[h+j]])+
                          11*(r.rounded[u+stable[l+((j+3)&3u)]]+r.rounded[u+stable[h+((j+1)&3u)]]);
                    stay+=kw*k.rounded[u+stable[a^4u]]+4*k.rounded[u+stable[a^32u]]+
                          2*k.rounded[u+stable[a^16u]];
                    if (j<2) stay+=16*k.rounded[u+stable[a^2u]];
                    unsigned other=serial_neighbor(q,rev);
                    if (other<M) stay+=kw*k.rounded[u+stable[4*other+j]];
                }
                predicted+=int(stay)-int(price[256*i+from]>>5);
            }
            assert(n2%2==0 && n3%3==0);
            assert(predicted>=0 && before-total8(p,rev,r.rounded,k.rounded)==predicted);
            auto sorted=p;
            std::sort(sorted.begin(),sorted.end());
            for (unsigned i=0; i<N; ++i) assert(sorted[i]==i);
        }
        const auto full=total8(p,rev,r.full,k.full);
        std::printf("cycles %u pairs %u triples %u raw %.6f gain %.6f\n",round,n2/2,n3/3,
                    full0/factor,(full0-full)/factor);
        if (!round) {
            candidate=p;
            // Further passes are cost measurements only.
        }
    }
    p=candidate;
}
#endif

#ifdef TPOW_CHECK_PRICE
static void check_price() {
    // At both late additions the sum can exceed the old packed limit.
    // Test both carry directions and the 19-bit auction field.
    constexpr unsigned half = 4*255*(14+24);
    unsigned tall=0;
    for (unsigned shift=0; shift<=2048; ++shift) {
        for (unsigned variant=0; variant<2; ++variant)
            for (unsigned mask=0; mask<64; ++mask) {
                unsigned a=0, b=0, want[2]{};
                for (unsigned j=0; j<2; ++j) {
                    const unsigned bits=mask>>(3*j);
                    unsigned x=(bits&1u ? 3570u : 0u)+shift;
                    unsigned y=0;
                    if (variant) {
                        x+=bits&2u ? half : 0u;
                        y=bits&4u ? half : 0u;
                    } else {
                        y=(bits&2u ? half : 0u)+(bits&4u ? 4*255*24 : 0u);
                    }
                    assert(x<65536 && y<65536);
                    a |= x << (16*j);
                    b |= y << (16*j);
                    want[j]=x+y-(variant?shift:0u);
                    assert(want[j]<(1u<<19));
                    tall += want[j]>=65536;
                }
                if (variant) a-=65537u*shift;
                assert(wire::add_price<0>(a,b)==want[0]);
                assert(wire::add_price<1>(a,b)==want[1]);
            }
    }
    assert(tall);
    std::printf("D4 prices checked, %u above pair limit\n",tall);
}
#endif

#ifdef TPOW_CHECK_ARC
static void assert_pairs() {
    // All sixteen corners of the four-byte box and a reproducible
    // sample of interior points. Score each orientation independently.
    std::mt19937 rand(741);
#ifdef TPOW_CHECK_DIAGONAL
    // Derive the link from the byte address in the matrix input.
    for (unsigned u=0;u<4096;++u) {
        const unsigned phys=wire::packed(u);
        assert(wire::logical(phys^16u)==(u^2u));
        for (unsigned a=0;a<8;++a) {
            unsigned lane=u%32, partner=wire::diagonal_lane(lane,a);
            assert(partner/8==lane/8 && partner%8==a);
        }
    }
    for (int a=0;a<256;++a) for (int b=0;b<256;++b)
        assert(4*wire::diagonal_price(a,b,TPOW_CHECK_DIAGONAL)==
               3*TPOW_CHECK_DIAGONAL*(a+b));
#endif
    int peak_gap=0,peak_shift=0;
    for (unsigned sample=0;sample<65552;++sample) {
        int d[4];
        for (int j=0;j<4;++j)
            d[j]=sample<16 ? int((sample>>j)&1u)*255 : int(rand()&255u);
        int score[8],low=999999,high=0,sum=0;
        for (int r=0;r<8;++r) {
            const auto o=orient({0,1,2,3},r);
            int x=0;
            for (int i=0;i<4;++i) {
                unsigned a=o[i],b=o[(i+1)%4];
                unsigned edge=(a+1)%4==b?a:b;
                int w[]={48,20,48,12};
                x+=d[edge]*w[i];
            }
            score[r]=x;
            sum+=x;
            low=std::min(low,x);
            high=std::max(high,x);
        }
        for (int prices : {0,3060,4092}) {
            int v=wire::pair_price(d[0],d[1],d[2],d[3],prices);
            assert(16*v==12*low-128*prices && v+65536>=0);
        }
        int shift=wire::pair_shift(sum-8*low);
        assert(shift==4096-(32*(d[0]+d[1]+d[2]+d[3])-low)/2);
        peak_gap=std::max(peak_gap,high-low);
        peak_shift=std::max(peak_shift,4096-shift);
        for (auto v:score) {
            int val=v-low+shift;
            assert(shift>=0 && val>=shift && val<=20416);
            assert(val+4*(16+14)*255<=65535 && val+8*14*255<=65535);
        }
    }
    assert(peak_gap==16320 && peak_shift==4080);
    std::puts("65552 cycles checked, largest gap 16320, largest discount 4080");
}

static void arc_report(int l, const Perm& p, const Distances& r, const Distances& k) {
    auto state=p;
    std::sort(state.begin(),state.end());
    int64_t hot=0,other=0,all=0;
    for (int i=0;i<N;++i) {
        assert(state[i]==i);
        const auto d=r.full[N*p[i]+p[(i&~3)+((i+1)&3)]];
        if (i%2) other+=d;
        else hot+=d;
        all+=int64_t(d)*((i%2)==0?48:(i%4)==1?20:12);
    }
    struct Full {
        const uint16_t* d;
        int operator()(int i,int j) const {return d?d[i*N+j]:0;}
    };
    Full z{nullptr},row{r.full.data()},col{k.full.data()};
    auto cross=cost(p,l==3,row,z),serial=cost(p,l==3,z,col);
    const double mean=double(all+cross+serial)/(N*(32+14)+(l==4?0:3840*16));
#ifdef TPOW_CHECK_DIAGONAL
    if (l!=4) {
        int64_t diag=0;
        for (int i=0;i<N;++i) if (!(i&2))
            diag+=k.full[N*p[i]+p[i^2]];
        const double weighted=double(all+cross+serial+8*diag)/(N*(32+14)+3840*16+8*2048);
        std::printf("k16 %d diag %.7f all %.7f\n",l,diag/2048.0,weighted);
    }
#endif
    std::printf("rowpair %d hot %.7f other %.7f cross %.7f serial %.7f mean %.7f\n",l,
                hot/2048.0,other/2048.0,double(cross)/(N*14),double(serial)/(3840*16),mean);
}
#endif

#if defined(TPOW_CHECK_SEAM) || defined(TPOW_CHECK_MARKET)
// Reconstruct both visits from the physical panel counter. Track
// every within-group step separately from the boundary transitions.
template<class T>
static std::pair<int,int> trace_turns(const Perm& p, bool reverse, const T& table) {
    auto channel = [&](unsigned t, unsigned lane) {
        const unsigned panel = ((t/4)&31u) ^ ((t&128u)?28u:0u) ^ (reverse?3u:0u);
        return p[wire::logical(128u*panel+32u*(t%4u)+lane)];
    };
    int inner=0, outer=0;
    for (unsigned t=0; t<256; ++t)
        for (unsigned lane=0; lane<32; ++lane) {
            unsigned off=4096u*channel(t,lane)+channel(t+1,lane);
            if ((t&15u)==15u) outer+=table[off];
            else inner+=table[off];
        }
    return {inner,outer};
}

#endif
#ifdef TPOW_CHECK_SEAM
static uint64_t search_turns(const unsigned m[64]) {
    uint64_t pick=~uint64_t(0);
    unsigned count=0;
    for (unsigned split=0; split<128; ++split) {
        if (__builtin_popcount(split)!=3) continue;
        ++count;
        const unsigned mask=1u+2u*split;
        unsigned ids[8]={}, halves[8]={};
        for (unsigned t=0; t<8; ++t) {
            unsigned set=(mask & (1u<<t)) ? mask : (mask^255u);
            unsigned i=__builtin_popcount(set & ((1u<<t)-1u));
            assert(i<4);
            ids[(set==mask?0:4)+i]=t;
        }
        for (unsigned i=0; i<8; ++i) {
            halves[i]=~0u;
            for (unsigned j=0; j<8; ++j) {
                unsigned v=turns::half_key(m,ids+4*(i/4),6*(i%4)+j%6,i>=4);
                halves[i]=std::min(v,halves[i]);
            }
        }
        for (unsigned k=0; k<16; ++k)
            pick=std::min(pick,turns::combine(m,halves[k%4],halves[4+k/4]));
    }
    assert(count==35);
    // Enumerate all paths, including both orientations. The tie break
    // uses the direction with group zero on the left of the middle.
    std::array<unsigned,8> seq{0,1,2,3,4,5,6,7};
    unsigned cheapest=~0u, n=0;
    uint64_t expected=~uint64_t(0);
    do {
        unsigned sum=0, code=0;
        for (int i=0; i<16; ++i) {
            unsigned u=seq[std::min(i,15-i)], v=seq[i==15?0:std::min(i+1,14-i)];
            sum+=m[8*u+v];
            if (i<8) code=8*code+u;
        }
        ++n;
        cheapest=std::min(cheapest,sum);
        if (std::find(seq.begin(),seq.begin()+4,0u)!=seq.begin()+4)
            expected=std::min(expected,(uint64_t(sum)<<24)+code);
    } while (std::next_permutation(seq.begin(),seq.end()));
    assert(n==40320 && expected==pick && (pick>>24)==cheapest);
    return pick;
}

static void turn_paths(Perm& p, const Distances& r, const Distances& k, bool rev) {
    unsigned m[64]={};
    for (unsigned t : {0u,turns::link_max}) {
        std::fill(m,m+64,t);
        const auto key=search_turns(m);
        for (unsigned g=0;g<8;++g) assert(turns::source(key,g)==g);
    }
    std::fill(m,m+64,0u);
    for (unsigned i=0; i<64; ++i)
        for (unsigned j=0; j<32; ++j) {
            const unsigned a=p[turns::end_index(i/8,j,rev,true)];
            const unsigned b=p[turns::end_index(i%8,j,rev,false)];
            m[i]+=k.rounded[a*4096u+b];
        }
    const auto key=search_turns(m);
    const auto old=p;
    unsigned seen=0;
    for (unsigned g=0;g<8;++g) {
        unsigned h=turns::source(key,g);
        seen|=1u<<h;
        std::copy_n(old.begin()+512*h,512,p.begin()+512*g);
    }
    assert(seen==255);
    auto before=trace_turns(old,rev,k.rounded), after=trace_turns(p,rev,k.rounded);
    assert(before.first==after.first && before.second>=after.second);
    assert((key>>24)==unsigned(after.second));
    assert(cost(old,rev,Lookup{r.rounded},Lookup{k.rounded})==
           cost(p,rev,Lookup{r.rounded},Lookup{k.rounded}));
    const auto b=trace_turns(old,rev,k.full), a=trace_turns(p,rev,k.full);
    assert(a.first==b.first);
    std::printf("seams rev %d rounded %d %d full %d %d within %d mean_delta %.8f\n",
                int(rev),before.second,after.second,b.second,a.second,b.first,
                (a.second-b.second)/8192.0);
}
#endif

#ifdef TPOW_CHECK_MARKET
// Test sparse matching against an independent walk of the physical
// row and K edges. Compare costs again with unrounded Hamming tables.
static void short_lists(Perm& p, const Distances& rows, const Distances& cols, int layer) {
    using namespace market;
    const bool rev=layer==3;
    Lookup r{rows.rounded}, c{cols.rounded};
    auto objective=[&](const Perm& v) {
        auto z=cost(v,rev,r,c)+8ll*trace_turns(v,rev,cols.rounded).second;
        for (unsigned j=0;j<D;j++)
            z+=orientation_weights[j&3]*r(v[j],v[(j&~3u)|((j+1)&3u)]);
        return z;
    };
    using List=std::array<unsigned,buckets+1>;
    std::vector<List> lists(size);
    auto report=[&](unsigned step){
        measure(p,rows,cols,rev,step);
        auto ends=trace_turns(p,rev,cols.full);
        std::printf("bidir layer %d %u %d %d\n",layer,step,ends.first,ends.second);
    };
    report(10);
    for (unsigned pass=0;pass<2;pass++) {
        unsigned moved=0,broken_count=0,unfilled=0;
        for (unsigned color=0;color<2;color++) {
            const Perm old=p;
            const auto prior=objective(p);
            auto group=[&](unsigned q,unsigned j) {return old[4*q+(j&3)];};
            int64_t floor_sum=0;
            for (unsigned id=0;id<size;id++) {
                const unsigned q=pos(id,color);
                unsigned edge[4];
                for (unsigned j=0;j<4;j++) edge[j]=r(group(q,j),group(q,j+1));
                unsigned floor=~0u;
                for (unsigned a=0;a<8;a++) floor=std::min(floor,local_price(edge,a));
                floor_sum+=floor;
            }
            int64_t here=0;
            for (unsigned dst=0;dst<size;dst++) {
                auto& L=lists[dst];
                L.fill(~0u);
                const unsigned q=pos(dst,color), other=triples::serial_neighbor(q,rev);
                unsigned left=(q&~63u)|((q+62u)&63u),right=(q&~63u)|((q+2u)&63u);
                for (unsigned j : {left,right,q^1u,other})
                    if (j<1024) assert(((j^(j>>1))&1u)!=color);
                using Four=std::array<unsigned,4>;
                std::array<Four,D> link;
                for (unsigned a=0;a<D;a++)
                    for (unsigned j=0;j<4;j++) {
                        unsigned v=11*(r(a,group(left,j+3))+r(a,group(right,j+1)))+
                                    3*(r(a,group(left,j))+r(a,group(right,j)));
                        if (layer<4) {
                            v+=16*c(a,group(q^1u,j));
                            if (other<1024) v+=16*c(a,group(other,j));
                            else for (bool up : {false,true}) {
                                const unsigned t=adjacent(q,rev,up);
                                assert(((t^(t>>1))&1u)!=color);
                                v+=8*c(a,group(t,j));
                            }
                        }
                        link[a][j]=v;
                    }
                for (unsigned id=0;id<size;id++) {
                    const unsigned g=pos(id,color);
                    unsigned edge[4];
                    for (unsigned j=0;j<4;j++) edge[j]=r(group(g,j),group(g,j+1));
                    unsigned best=~0u,low=~0u;
                    for (unsigned a=0;a<8;a++) {
                        unsigned v=local_price(edge,a);
                        low=std::min(low,v);
                        for (unsigned j=0;j<4;j++) v+=link[group(g,turn(a,j))][j];
                        best=std::min(best,pack(v,id,a));
                        if (id==dst && !a) here+=v;
                    }
                    best-=low*4096u;
                    assert(from(best)==id && (best>>12)<=ext_bound);
                    if (id==dst) L[buckets]=best;
                    unsigned b=bucket(id);
                    assert(b<buckets);
                    L[b]=std::min(L[b],best);
                }
                for (unsigned x:L) assert(x!=~0u);
            }
            unsigned price[size]={},taken[size],owner[size],choice[size]={};
            for (unsigned lvl=0;lvl<levels;lvl++) {
                std::fill_n(taken,size,0);
                std::fill_n(owner,size,size);
                for (unsigned it=0;it<rounds;it++) {
                    unsigned bids[size]={};
                    for (unsigned t=0;t<size;t++) if (!taken[t]) {
                        Rank best;
                        for (unsigned j=0;j<=buckets;j++) {
                            unsigned key=lists[t][j],a=from(key);
                            best.add(a==t && j<buckets?~0u:(key>>12)+price[a],key);
                        }
                        choice[t]=best.pick;
                        unsigned a=from(best.pick);
                        bids[a]=std::max(bids[a],best.bid(t,256u>>(2*lvl)));
                    }
                    for (unsigned j=0;j<size;j++) if (bids[j]) {
                        if (owner[j]<size) taken[owner[j]]=0;
                        owner[j]=bids[j]&511u;
                        assert(taken[owner[j]]==0 && from(choice[owner[j]])==j);
                        taken[owner[j]]=1;
                        price[j]+=bids[j]>>9;
                    }
                    if (std::count(owner,owner+size,size)<=(lvl+1<levels?8:0)) break;
                }
            }
            std::array<unsigned,size> tag;
            for (unsigned j=0;j<size;j++) {
                unfilled+=!taken[j];
                tag[j]=market::begin(j,choice[j],taken[j]!=0);
            }
            for (int step=0;step<9;step++) {
                auto prev=tag;
                for (unsigned j=0;j<size;j++) tag[j]=jump(prev[j],prev[prev[j]>>16]);
            }
            int delta[size]={};
            for (unsigned j=0;j<size;j++) {
                unsigned v=j,low=j,count=0;
                do {
                    assert(++count<=size);
                    if (!taken[v]) break;
                    v=from(choice[v]);
                    low=std::min(low,v);
                } while (v!=j);
                assert(bool(tag[j]&broken)==!taken[v] && (tag[j]&511u)==low);
                if (tag[j]&broken) ++broken_count;
                else delta[low]+=int(choice[j]>>12)-int(lists[j][buckets]>>12);
            }
            int64_t after=floor_sum;
            for (unsigned j=0;j<size;j++) {
                unsigned key=!(tag[j]&broken) && delta[tag[j]&511u]<0?
                             choice[j]:lists[j][buckets];
                moved+=from(key)!=j;
                after+=key>>12;
                for (unsigned i=0;i<4;i++)
                    p[4*pos(j,color)+i]=group(pos(from(key),color),turn(key&7,i));
            }
            auto check=p;
            std::sort(check.begin(),check.end());
            for (unsigned i=0;i<D;i++) assert(check[i]==i);
            assert(objective(p)-prior==after-here && after<=here);
        }
        report(11+pass);
        std::printf("assignment layer %d pass %u moved %u open %u discarded %u\n",
                    layer,pass,moved,unfilled,broken_count);
    }
}
#endif

// Use the full wrap without exchanges in the closing test. Otherwise
// check two exchanges as in the original model. Also measure longer runs.
static void run(Perm* order, const uint8_t seed[32]) {
    const auto sw = tpow::seed_words(seed);
    auto cur = generate(sw, tpow::stream_w(1), 0, D * D);
#ifdef TPOW_CHECK_P0
    check_p0(order[0],cur);
    return;
#endif
    for (int l = 1; l <= 3; ++l) {
        auto next = generate(sw, tpow::stream_w(l + 1), 0, D * D);
        Distances rows(cur), cols(transpose(next));
        std::printf("P%d\n", l);
#ifdef TPOW_CHECK_PRICE
        check_price();
        for (int kw : {12,16,20,24}) {
            auto nextp=layout(Lookup{rows.rounded},Lookup{cols.rounded},l==3,true,kw);
            for (unsigned round=0;round<2;++round)
                for (unsigned parity=0;parity<2;++parity)
                    sweep(nextp,rows.rounded,cols.rounded,l==3,round,parity,kw);
            measure(nextp,rows,cols,l==3,kw);
            if (kw==24) order[l]=nextp;
        }
        cur=std::move(next);
        continue;
#endif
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
#ifdef TPOW_CHECK_TRIPLES
        cycles(order[l],rows,cols,l==3);
#endif
#ifdef TPOW_CHECK_DUAL
        paired(order[l],rows,cols,l==3,false);
        if (l==3) {
            Distances head(next);
            std::fill(cols.full.begin(),cols.full.end(),0);
            std::fill(cols.rounded.begin(),cols.rounded.end(),0);
            order[4]=layout(Lookup{head.rounded},Lookup{cols.rounded},false);
            paired(order[4],head,cols,false,true);
        }
#endif
#ifdef TPOW_CHECK_MARKET
        short_lists(order[l],rows,cols,l);
        if (l==3) {
            Distances r4(next);
            std::fill(cols.full.begin(),cols.full.end(),0);
            std::fill(cols.rounded.begin(),cols.rounded.end(),0);
            order[4]=layout(Lookup{r4.rounded},Lookup{cols.rounded},false);
            short_lists(order[4],r4,cols,4);
        }
#endif
#ifdef TPOW_CHECK_SEAM
        turn_paths(order[l],rows,cols,l==3);
#endif
#ifdef TPOW_CHECK_ARC
        if (l==1) assert_pairs();
        arc_report(l,order[l],rows,cols);
        if (l==3) {
            Distances r4(next);
            std::fill(cols.full.begin(),cols.full.end(),0);
            std::fill(cols.rounded.begin(),cols.rounded.end(),0);
            order[4]=layout(Lookup{r4.rounded},Lookup{cols.rounded},false);
            arc_report(4,order[4],r4,cols);
        }
#endif
        cur = std::move(next);
    }
}
} // namespace study
