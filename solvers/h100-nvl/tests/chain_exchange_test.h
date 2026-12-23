// Standalone host check. Compile as C++17 with -x c++ and assertions enabled.
// Input lines are a unit number in decimal and its 16-byte digest in hex.
// Optionally pass the 64 hex digits of a seed as the first argument.
#ifdef NDEBUG
#error "The host test requires assertions"
#endif
#include "../chain_exchange.cuh"
#include "../tpow_device.cuh"
#include "../wire_layout.h"
#include <algorithm>
#include <array>
#include <cassert>
#include <charconv>
#include <cstdio>
#include <cstring>
#include <numeric>
#include <random>
#include <vector>

using namespace chain_exchange;
using Perm = std::array<uint16_t,4096>;
using Bytes = std::vector<uint8_t>;
constexpr unsigned D = 4096;

static Path solve(const Delta* d, unsigned count) {
    Table tree[32];
    for (unsigned j = 0; j < count; ++j) tree[j] = single(d[j], j);
    for (unsigned w = 1; w < count; w *= 2)
        for (unsigned j = 0; j < count; j += 2*w)
            tree[j] = join(tree[j], tree[j+w]);
    return close_cycle(tree[0]);
}

static void check_paths() {
    std::mt19937 rng(3926);
    for (unsigned trial = 0; trial < 4096; ++trial) {
        Delta d[32]{};
        unsigned n = 1u << (trial % 4);
        for (unsigned j = 0; j < n; ++j)
            d[j] = {int(rng()%13)-6, int(rng()%13)-6};
        Path ans{0,0};
        for (unsigned m = 1; m < (1u << n); ++m) {
            int sum = 0;
            for (unsigned j = 0; j < n; ++j) {
                unsigned v = (m >> j) & 1u;
                if (v) sum += d[j].column;
                if (v != ((m >> ((j+1)%n)) & 1u)) sum += d[j].boundary;
            }
            if (sum > ans.gain) ans = {sum,m};
        }
        const Path pick = solve(d,n);
        assert(pick.gain == ans.gain && pick.mask == ans.mask);
    }
    Delta all[32]{};
    for (int i = 0; i < 32; ++i) all[i] = {65280, -28560};
    assert(solve(all,32).mask == 0xffffffffu);
    all[31] = {-65280, -28560};
    assert(solve(all,32).mask == 0x7fffffffu);
    std::puts("4096 exhaustive cycles and full-width masks passed");
}

// Walk actual physical K offsets rather than using the neighbor formulas.
// Within each four-panel run there are 15 transitions for every byte lane.
template<class Distance>
static int64_t cost(const Perm& p, bool reverse, Distance row, Distance col) {
    int64_t total = 0;
    for (unsigned j = 0; j < D; ++j) {
        const unsigned next = (j/256)*256 + (j+8)%256;
        total += 3*row(p[j],p[next]) + 11*row(p[j],p[next/4*4+(j+1)%4]);
    }
    for (unsigned group = 0; group < 8; ++group)
        for (unsigned lane = 0; lane < 32; ++lane) {
            unsigned prev = 0;
            for (unsigned s = 0; s < 16; ++s) {
                const unsigned panel = group*4 + (reverse ? 3 - s/4 : s/4);
                const unsigned current = p[wire::logical(panel*128 + (s%4)*32 + lane)];
                if (s) total += 16*col(prev, current);
                prev = current;
            }
        }
    return total;
}

struct Lookup {
    const Bytes& d;
    int operator()(unsigned a, unsigned b) const { return d[a*D+b]; }
};

static int64_t sweep(Perm& p, const Bytes& rows, const Bytes& cols,
                     bool reverse, unsigned round, unsigned parity) {
    const auto before = cost(p,reverse,Lookup{rows},Lookup{cols});
    const auto snapshot = p;
    int64_t predicted = 0;
    std::array<unsigned,1024> owners{};
    for (unsigned pair = 0; pair < 8; ++pair) {
        Path choice{0,0};
        unsigned shift = 0;
        for (unsigned s = 0; s < 32; ++s) {
            Delta d[32]{};
            for (unsigned t = 0; t < 32; ++t) {
                auto q = slots(pair,parity,round,t,s);
                for (unsigned i = 0; i < 4; ++i) {
                    const auto v = delta(rows.data(),cols.data(),snapshot.data(),reverse,q,i,16);
                    d[t].column += v.column;
                    d[t].boundary += v.boundary;
                }
            }
            const auto v = solve(d,32);
            if (v.gain > choice.gain) { choice = v; shift = s; }
        }
        predicted += choice.gain;
        for (unsigned j = 0; j < 32; ++j) {
            const auto q = slots(pair,parity,round,j,shift);
            ++owners[q.a]; ++owners[q.b];
            if (choice.mask & (1u << j))
                for (int i = 0; i < 4; ++i) std::swap(p[4*q.a+i],p[4*q.b+i]);
        }
    }
    auto sorted = p;
    std::sort(sorted.begin(),sorted.end());
    for (unsigned i = 0; i < D; ++i) assert(sorted[i] == i);
    for (unsigned i = 0; i < 1024; ++i) assert(owners[i] == ((i&1u)==parity));
    const auto after = cost(p,reverse,Lookup{rows},Lookup{cols});
    assert(before-after == predicted && predicted >= 0);
    return predicted;
}

static void check_sweeps(Perm* order) {
    std::mt19937 rng(12345);
    Bytes rows(D*D), cols(D*D);
    for (unsigned i = 0; i < D; ++i)
        for (unsigned j = 0; j < i; ++j) {
            rows[i*D+j] = rows[j*D+i] = uint8_t(rng());
            cols[i*D+j] = cols[j*D+i] = uint8_t(rng());
        }
    for (unsigned i = 0; i < 32; ++i) {
        Perm p;
        std::iota(p.begin(),p.end(),0);
        std::shuffle(p.begin(),p.end(),rng);
        for (unsigned r = 0; r < 4; ++r)
            for (unsigned k = 0; k < 2; ++k)
                sweep(p,rows,cols,(i&1)!=0,r,k);
        if (i < 3) order[i+1] = p;
    }
    std::puts("256 complete half passes matched a separate physical walk");
}

static Bytes generate(const tpow::SeedWords& sw, uint32_t stream, uint64_t counter, unsigned n) {
    Bytes buf(n);
    auto mid = tpow::make_prg_midstate(sw,stream);
    for (unsigned j = 0; j < n; j += 32) {
        uint32_t v[8];
        tpow::prg_block_mid(mid,counter++,v);
        for (unsigned i = 0; i < 32; ++i) buf[j+i] = uint8_t(v[i/4] >> (24-8*(i%4)));
    }
    return buf;
}

// Rebuild all six canonical matrices with both sides of each permutation.
// A different physical order is harmless if the bias and successor follow.
static void check_digests(const Perm* order, const uint8_t seed[32]) {
    const auto sw = tpow::seed_words(seed);
    std::vector<int8_t> weights[6];
    std::vector<uint32_t> bias[6];
    for (int l = 0; l < 6; ++l) {
        const unsigned in = l ? D : 64, out = l == 5 ? 32 : D;
        const auto w = generate(sw,tpow::stream_w(l),0,out*in);
        const auto b = generate(sw,tpow::stream_b(l),0,out*4);
        weights[l].resize(out*in);
        bias[l].resize(out);
        for (unsigned j = 0; j < out; ++j) {
            const unsigned r = l == 5 ? j : order[l][j];
            for (int i = 3; i >= 0; --i) bias[l][j] = (bias[l][j]<<8) | b[4*r+i];
            for (unsigned k = 0; k < in; ++k) {
                const auto col = l ? order[l-1][k] : k;
                weights[l][j*in+k] = int8_t(w[r*in+col]);
            }
        }
    }
    unsigned long long unit;
    char want[33];
    int checked = 0;
    int fields;
    while ((fields=std::scanf("%llu %32s",&unit,want))==2) {
        assert(unit < (1ull<<59));
        const auto x = generate(sw,tpow::STREAM_X,unit*32u,16*64);
        std::vector<int8_t> a(x.begin(),x.end()), b;
        for (int l = 0; l < 6; ++l) {
            const unsigned in = l ? D : 64, out = l == 5 ? 32 : D;
            b.resize(out*16);
            for (unsigned i = 0; i < 16; ++i)
                for (unsigned j = 0; j < out; ++j) {
                    int32_t acc = 0;
                    for (unsigned k = 0; k < in; ++k)
                        acc += a[i*in+k]*weights[l][j*in+k];
                    b[i*out+j] = tpow::q(acc,bias[l][j]);
                }
            a.swap(b);
        }
        uint8_t digest[16];
        tpow::unit_digest(seed,unit,a.data(),512,digest);
        char got[33];
        for (unsigned j = 0; j < 16; ++j) std::snprintf(got+2*j,3,"%02x",unsigned(digest[j]));
        assert(std::strcmp(got,want)==0);
        ++checked;
    }
    assert(fields == EOF && std::feof(stdin) && checked > 0);
    std::printf("%d permuted unit digests matched\n",checked);
}

#ifdef TPOW_LAYOUT_STUDY
#include "chain_exchange_study.h"
#endif

int main(int argc, char** argv) {
    uint8_t seed[32];
    std::iota(seed,seed+32,0);
    assert(argc == 1 || (argc == 2 && std::strlen(argv[1]) == 64));
    if (argc == 2) {
        for (int i=0; i<32; ++i) {
            const char* start = argv[1]+2*i;
            const auto v = std::from_chars(start,start+2,seed[i],16);
            assert(v.ec == std::errc{} && v.ptr == start+2);
        }
    }
    Perm p[5];
    for (auto& v : p) std::iota(v.begin(),v.end(),0);
    check_paths();
    check_sweeps(p);
#ifdef TPOW_LAYOUT_STUDY
    study::run(p,seed);
#endif
    check_digests(p,seed);
    return 0;
}
