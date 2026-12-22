// See host_order.h. This is the beam search of par32_qb8_pot_persistent_kernel, one group at a time:
// 32 chains of 32 groups of 4 rows, each group chosen as the cheapest extension of its chain.
// All costs are exact integers. The dearest possible member costs 2 * 37 * 255 + 32 * 255 = 27,030, so
// 16 bits always suffice, and the saturating additions only keep a placed row at kTaken.
#include "host_order.h"

#if defined(__linux__) && defined(__x86_64__) && defined(__GNUC__)
#include <immintrin.h>
#include <pthread.h>
#include <string.h>
#include <time.h>

#include <atomic>

#define HORDER_ISA __attribute__((target("avx512f,avx512bw")))

namespace horder {
namespace {

constexpr int kChains = 32, kSteps = 32, kGroup = 4, kMaxBeam = 16;
constexpr uint16_t kTaken = 0xffff;
static_assert(kChains * kSteps * kGroup == kRows, "chains must cover every row once");

// par32_perm_idx: two chains share a 256-row panel and their groups alternate.
inline int slot(int chain, int step, int p) { return 4 * ((chain >> 1) * 64 + step * 2 + (chain & 1)) + p; }

// Costs are 16-bit and stored per block of 64 rows as 32 even rows followed by 32 odd rows, which is
// the order vpmaddubsw produces them in.
inline int word(int row) { return (row & ~63) | ((row & 1) << 5) | ((row >> 1) & 31); }
inline int row_of(int block, int bit) { return block + 2 * (bit & 31) + (bit >> 5); }

}  // namespace

struct alignas(64) Scratch {
    uint16_t near_[kRows];              // how many close partners a row has, 0..255
    uint16_t open[kRows];               // penalty for using the row now, kTaken once it is placed
    uint16_t link[kGroup][kRows];       // open + links to the previous group (and to the first at the end)
    uint32_t free_[kRows / 32];         // bit set while the row in that word is unplaced
};

const Weights kHidden = {31, 22, 29, 30, 7, 115, 500, 2, 64};   // TPOW_QB8_*, soft_pot_scan_kernel
const Weights kInput = {32, 23, 30, 30, 7, 105, 250, 1, 32};    // d4_quad_chain_w0_sub, 512-bit rows

namespace {

// Smallest of 32 unsigned words.
HORDER_ISA inline unsigned lowest(__m512i x) {
    const __m256i a = _mm256_min_epu16(_mm512_castsi512_si256(x), _mm512_extracti64x4_epi64(x, 1));
    const __m128i b = _mm_min_epu16(_mm256_castsi256_si128(a), _mm256_extracti128_si256(a, 1));
    return unsigned(_mm_cvtsi128_si32(_mm_minpos_epu16(b))) & 0xffffu;
}

// Up to 16 candidates sorted by key: cost (16 bits), parent (4 bits), row (12 bits). A row appears once.
struct Best {
    __m512i keys;
    int beam;

    HORDER_ISA inline unsigned worst() const {
        return unsigned(_mm_cvtsi128_si32(_mm512_castsi512_si128(
                   _mm512_maskz_compress_epi32(__mmask16(1u << (beam - 1)), keys)))) >> 16;
    }
    HORDER_ISA inline void add(uint32_t key) {
        const __m512i k = _mm512_set1_epi32(int(key)), rows = _mm512_set1_epi32(kRows - 1);
        const __mmask16 same = _mm512_cmpeq_epi32_mask(_mm512_and_si512(keys, rows), _mm512_and_si512(k, rows));
        if (same) {                     // the row is already listed through another parent: keep the cheaper
            if (_mm512_mask_cmplt_epu32_mask(same, keys, k)) return;
            keys = _mm512_mask_compress_epi32(_mm512_set1_epi32(-1), __mmask16(~same), keys);
        }
        const unsigned below = _mm512_cmplt_epu32_mask(keys, k);         // a run of low bits: sorted
        keys = _mm512_mask_expand_epi32(k, __mmask16(~(below + 1u)), keys);
    }
};

// Cost of 64 rows as the next member: link[v] + w * dist[last][v], even rows and odd rows.
struct Weight { __m512i even, odd; };
struct Costs { __m512i even, odd; };
HORDER_ISA inline Weight weight(int w) { return {_mm512_set1_epi16(short(w)), _mm512_set1_epi16(short(w << 8))}; }
HORDER_ISA inline Costs costs(const uint16_t* link, const uint8_t* last, const Weight& w, int block) {
    const __m512i d = _mm512_loadu_si512(last + block);
    return {_mm512_adds_epu16(_mm512_load_si512(link + block), _mm512_maddubs_epi16(d, w.even)),
            _mm512_adds_epu16(_mm512_load_si512(link + block + 32), _mm512_maddubs_epi16(d, w.odd))};
}

// Per lane, the lowest cost over all blocks: the minima of 32 disjoint groups of 128 rows.
HORDER_ISA inline __m512i lane_minima(const uint16_t* link, const uint8_t* last, const uint8_t* after, const Weight& w) {
    __m512i low = _mm512_set1_epi16(-1);
    for (int i = 0; i < kRows; i += 64) {
        __builtin_prefetch(after + i);
        const Costs c = costs(link, last, w, i);
        low = _mm512_min_epu16(low, _mm512_min_epu16(c.even, c.odd));
    }
    return low;
}

// A cost that at least `beam` rows do not exceed: the beam-th smallest of those 32 minima.
HORDER_ISA inline unsigned bound(__m512i low, int beam) {
    unsigned v = lowest(low);
    for (int k = 1; k < beam && v != kTaken; ++k) {
        low = _mm512_mask_mov_epi16(low, _mm512_cmpeq_epi16_mask(low, _mm512_set1_epi16(short(v))), _mm512_set1_epi16(-1));
        v = lowest(low);
    }
    return v;
}

// Offer every row whose cost, plus the parent's extra, is below the limit. `after` is the row read next.
HORDER_ISA inline void scan(const uint16_t* link, const uint8_t* last, const uint8_t* after, const Weight& w,
                            unsigned extra, unsigned parent, unsigned limit, Best& best) {
    if (extra >= limit) return;
    __m512i t = _mm512_set1_epi16(short(limit - extra));
    for (int i = 0; i < kRows; i += 64) {
        __builtin_prefetch(after + i);
        const Costs c = costs(link, last, w, i);
        const __mmask32 even = _mm512_cmplt_epu16_mask(c.even, t), odd = _mm512_cmplt_epu16_mask(c.odd, t);
        if (__builtin_expect(_kortestz_mask32_u8(even, odd), 1)) continue;
        alignas(64) uint16_t cost[64];
        _mm512_store_si512(cost, c.even);
        _mm512_store_si512(cost + 32, c.odd);
        for (uint64_t m = uint64_t(even) | (uint64_t(odd) << 32); m; m &= m - 1) {
            const int bit = __builtin_ctzll(m);
            const unsigned total = extra + cost[bit];
            if (total < limit) {
                best.add((total << 16) | (parent << 12) | unsigned(row_of(i, bit)));
                const unsigned worst = best.worst();
                if (worst < limit) limit = worst;
            }
        }
        if (extra >= limit) return;
        t = _mm512_set1_epi16(short(limit - extra));
    }
}

struct Partial { unsigned cost; uint16_t row[kGroup]; };

// Hide the parent's own rows while its extensions are scanned.
struct Hide {
    uint16_t *link, kept[kGroup];
    const Partial& q;
    int n;
    Hide(uint16_t* l, const Partial& p, int count) : link(l), q(p), n(count) {
        for (int u = 0; u < n; ++u) { uint16_t& x = link[word(q.row[u])]; kept[u] = x; x = kTaken; }
    }
    ~Hide() { for (int u = n; u-- > 0;) link[word(q.row[u])] = kept[u]; }
};

// Cheapest group of four that extends one chain. link[p] already holds everything outside the group.
HORDER_ISA inline bool cheapest_group(const uint8_t* dist, const Weights& w, uint16_t* const link[kGroup], bool fixed_first,
                                      int beam, uint16_t group[kGroup]) {
    alignas(64) static const uint8_t zero[kRows] = {};
    const Weight inner[kGroup] = {weight(0), weight(w.w01), weight(w.w12), weight(w.w23)};
    Partial now[kMaxBeam], next[kMaxBeam];
    now[0] = {0u, {group[0], 0, 0, 0}};
    int n = 1;
    // Distances from the last member of partial group b. Past the end, the last one again.
    auto last = [&](int b, int p) { return p ? dist + size_t(now[b < n ? b : n - 1].row[p - 1]) * kRows : zero; };
    for (int p = fixed_first ? 1 : 0; p < kGroup - 1; ++p) {
        Best best{_mm512_set1_epi32(-1), beam};
        unsigned limit = kTaken;
        for (int b = 0; b < n; ++b) {
            Hide hide(link[p], now[b], p);
            if (b == 0) {               // the cheapest parent alone already bounds the list
                limit = bound(lane_minima(link[p], last(b, p), last(b, p), inner[p]), beam);
                if (limit < kTaken) ++limit;
            }
            scan(link[p], last(b, p), last(b + 1, p), inner[p], now[b].cost, unsigned(b), limit, best);
            const unsigned worst = best.worst();
            if (worst < limit) limit = worst;
        }
        alignas(64) uint32_t keys[16];
        _mm512_store_si512(keys, best.keys);
        int m = 0;
        for (; m < beam && keys[m] != 0xffffffffu; ++m) {
            next[m] = now[(keys[m] >> 12) & 15u];
            next[m].cost = (keys[m] >> 16) - (keys[0] >> 16);
            next[m].row[p] = uint16_t(keys[m] & (kRows - 1));
        }
        if (!m) return false;
        memcpy(now, next, sizeof(Partial) * size_t(m));
        n = m;
    }
    // The last member needs no list: take the minimum over each parent's row, then look the winner up.
    unsigned least = 0xffffffffu, least_word = 0;
    int from = -1;
    for (int b = 0; b < n; ++b) {
        Hide hide(link[3], now[b], 3);
        const unsigned v = lowest(lane_minima(link[3], last(b, 3), last(b + 1, 3), inner[3]));
        if (v != kTaken && now[b].cost + v < least) { least = now[b].cost + v; least_word = v; from = b; }
    }
    if (from < 0) return false;
    Hide hide(link[3], now[from], 3);
    const __m512i v = _mm512_set1_epi16(short(least_word));
    for (int i = 0; i < kRows; i += 64) {
        const Costs c = costs(link[3], last(from, 3), inner[3], i);
        const uint64_t m = uint64_t(_mm512_cmpeq_epi16_mask(c.even, v)) | (uint64_t(_mm512_cmpeq_epi16_mask(c.odd, v)) << 32);
        if (!m) continue;
        now[from].row[3] = uint16_t(row_of(i, __builtin_ctzll(m)));
        memcpy(group, now[from].row, sizeof now[from].row);
        return true;
    }
    return false;
}

// link[p][v] = open[v] + rotate * dist[prev[p-1]][v] + same * dist[prev[p]][v]. The last group also links
// forward to the first one, because every chain closes into a ring.
template <bool Closing>
HORDER_ISA void outer_links(const uint8_t* dist, const Weights& w, const uint16_t* prev, const uint16_t* first, Scratch& s) {
    const __m512i pair = _mm512_set1_epi16(short(w.rotate | (w.same << 8)));
    const __mmask64 high = 0xaaaaaaaaaaaaaaaaull;
    const uint8_t *from[kGroup], *to[kGroup];
    for (int p = 0; p < kGroup; ++p) {
        from[p] = dist + size_t(prev[p]) * kRows;
        to[p] = dist + size_t(first[p]) * kRows;
    }
    for (int i = 0; i < kRows; i += 64) {
        const __m512i open_e = _mm512_load_si512(s.open + i), open_o = _mm512_load_si512(s.open + i + 32);
        __m512i r[kGroup], f[kGroup];
        for (int p = 0; p < kGroup; ++p) {
            r[p] = _mm512_loadu_si512(from[p] + i);
            if (Closing) f[p] = _mm512_loadu_si512(to[p] + i);
        }
        for (int p = 0; p < kGroup; ++p) {
            const __m512i a = r[(p + 3) & 3], b = r[p];
            __m512i e = _mm512_maddubs_epi16(_mm512_mask_blend_epi8(high, a, _mm512_slli_epi16(b, 8)), pair);
            __m512i o = _mm512_maddubs_epi16(_mm512_mask_blend_epi8(high, _mm512_srli_epi16(a, 8), b), pair);
            if (Closing) {
                const __m512i c = f[(p + 1) & 3], d = f[p];
                e = _mm512_add_epi16(e, _mm512_maddubs_epi16(_mm512_mask_blend_epi8(high, c, _mm512_slli_epi16(d, 8)), pair));
                o = _mm512_add_epi16(o, _mm512_maddubs_epi16(_mm512_mask_blend_epi8(high, _mm512_srli_epi16(c, 8), d), pair));
            }
            _mm512_store_si512(s.link[p] + i, _mm512_adds_epu16(open_e, e));
            _mm512_store_si512(s.link[p] + i + 32, _mm512_adds_epu16(open_o, o));
        }
    }
}

// The one job of this process. The main thread arms it, the two suffix workers empty it.
struct Job {
    pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_cond_t changed;
    const uint8_t* tables = nullptr;
    uint64_t narrow_ns = 0, settled_ns = 0;
    unsigned ready = 0, claimed = 0, settled = 0, good = 0;     // one bit per table
    bool stop = true;
    uint16_t order[kTables][kRows];
    Job() {
        pthread_condattr_t monotonic;
        pthread_condattr_init(&monotonic);
        pthread_condattr_setclock(&monotonic, CLOCK_MONOTONIC);
        pthread_cond_init(&changed, &monotonic);
        pthread_condattr_destroy(&monotonic);
    }
} job;
std::atomic<bool> stopped{false};       // job.stop for the inside of a search
Scratch scratch[2];

struct Hold {
    Hold() { pthread_mutex_lock(&job.lock); }
    ~Hold() { pthread_mutex_unlock(&job.lock); }
};

}  // namespace

HORDER_ISA bool search(const uint8_t* dist, const Weights& w, int beam, uint16_t* order, Scratch& s, uint64_t narrow_ns) {
    if (beam > kMaxBeam) beam = kMaxBeam;
    const __m512i cut = _mm512_set1_epi8(char(w.near_cut)), taken = _mm512_set1_epi16(-1);
    for (int r = 0; r < kRows; ++r) {
        const uint8_t* d = dist + size_t(r) * kRows;
        __m512i sum = _mm512_setzero_si512();
        for (int i = 0; i < kRows; i += 64)
            sum = _mm512_add_epi64(sum, _mm512_sad_epu8(_mm512_subs_epu8(cut, _mm512_loadu_si512(d + i)), _mm512_setzero_si512()));
        const int self = w.near_cut > d[r] ? w.near_cut - d[r] : 0;
        int x = int(_mm512_reduce_add_epi64(sum)) - self - w.near_free;
        x = x > 0 ? x >> w.near_shift : 0;
        s.near_[word(r)] = uint16_t(x > 255 ? 255 : x);
    }
    memset(s.free_, 0xff, sizeof s.free_);
    auto place = [&](int chain, int step, int p, uint16_t row) {
        const int k = word(row);
        order[slot(chain, step, p)] = row;
        s.free_[k >> 5] &= ~(1u << (k & 31));
        s.open[k] = kTaken;
    };
    for (int c = 0; c < kChains; ++c) place(c, 0, 0, uint16_t(c));
    for (int step = 0; step < kSteps; ++step) {
        if (stopped.load(std::memory_order_relaxed)) return false;
        if (beam > 2 && now_ns() > narrow_ns) beam = 2;
        const bool closing = step == kSteps - 1;
        const __m512i fade = _mm512_set1_epi16(short(closing ? 0 : ((kSteps - 1 - step) * w.near_gain) >> 5));
        for (int k = 0; k < kRows / 32; ++k) {
            const __m512i pen = _mm512_srli_epi16(_mm512_mullo_epi16(_mm512_load_si512(s.near_ + 32 * k), fade), 4);
            _mm512_store_si512(s.open + 32 * k, _mm512_mask_mov_epi16(taken, s.free_[k], pen));
        }
        for (int k = 0; k < kChains; ++k) {
            const int c = (step & 1) ? kChains - 1 - k : k;      // no chain always chooses last
            uint16_t group[kGroup] = {order[slot(c, 0, 0)]};
            uint16_t* link[kGroup] = {s.open, s.open, s.open, s.open};
            if (step) {
                const uint16_t *prev = order + slot(c, step - 1, 0), *first = order + slot(c, 0, 0);
                if (closing) outer_links<true>(dist, w, prev, first, s);
                else outer_links<false>(dist, w, prev, first, s);
                for (int p = 0; p < kGroup; ++p) link[p] = s.link[p];
            }
            if (!cheapest_group(dist, w, link, step == 0, beam, group)) return false;
            for (int p = step ? 0 : 1; p < kGroup; ++p) place(c, step, p, group[p]);
        }
    }
    return true;
}

bool is_permutation(const uint16_t* order) {
    uint64_t seen[kRows / 64] = {};
    for (int i = 0; i < kRows; ++i) {
        if (order[i] >= kRows) return false;
        seen[order[i] >> 6] |= uint64_t(1) << (order[i] & 63);
    }
    for (uint64_t s : seen) if (~s) return false;
    return true;
}

uint64_t now_ns() {
    timespec t{};
    clock_gettime(CLOCK_MONOTONIC, &t);
    return uint64_t(t.tv_sec) * 1000000000ull + uint64_t(t.tv_nsec);
}

bool supported() { return __builtin_cpu_supports("avx512f") && __builtin_cpu_supports("avx512bw"); }

void arm(const uint8_t* tables, uint64_t narrow_ns) {
    Hold hold;
    job.tables = tables;
    job.narrow_ns = narrow_ns;
    job.settled_ns = 0;
    job.ready = job.claimed = job.settled = job.good = 0;
    job.stop = false;
    stopped.store(false);
}

void table_ready(int table) {
    Hold hold;
    job.ready |= 1u << table;
    pthread_cond_broadcast(&job.changed);
}

void cancel() {
    Hold hold;
    job.stop = true;
    stopped.store(true);
    pthread_cond_broadcast(&job.changed);
}

void work(int worker) {
    Hold hold;
    while (!job.stop && job.claimed != kAll) {
        const int t = __builtin_ctz(~job.claimed);      // W1..W4 first: they carry nearly all of the switching
        if (!(job.ready >> t & 1u)) {
            pthread_cond_wait(&job.changed, &job.lock);
            continue;
        }
        job.claimed |= 1u << t;
        const uint8_t* dist = job.tables + size_t(t) * kRows * kRows;
        const uint64_t narrow_ns = job.narrow_ns;
        pthread_mutex_unlock(&job.lock);
        const bool good = search(dist, t < 4 ? kHidden : kInput, TPOW_HOST_ORDER_BEAM, job.order[t], scratch[worker & 1], narrow_ns);
        pthread_mutex_lock(&job.lock);
        job.settled |= 1u << t;
        if (good) job.good |= 1u << t;
        if (job.settled == kAll) job.settled_ns = now_ns();
        pthread_cond_broadcast(&job.changed);
    }
}

unsigned wait(uint64_t until_ns) {
    const timespec until = {time_t(until_ns / 1000000000ull), long(until_ns % 1000000000ull)};
    Hold hold;
    while (!job.stop && job.settled != kAll)
        if (pthread_cond_timedwait(&job.changed, &job.lock, &until)) break;
    return job.good;
}

uint64_t settled_ns() {
    Hold hold;
    return job.settled_ns;
}

const uint16_t* order(int table) { return job.order[table]; }

}  // namespace horder
#else
namespace horder {                      // supported() keeps every other entry point unreachable
const Weights kHidden = {}, kInput = {};
bool supported() { return false; }
uint64_t now_ns() { return 0; }
void arm(const uint8_t*, uint64_t) {}
void table_ready(int) {}
unsigned wait(uint64_t) { return 0; }
uint64_t settled_ns() { return 0; }
const uint16_t* order(int) { return nullptr; }
void cancel() {}
void work(int) {}
bool is_permutation(const uint16_t*) { return false; }
bool search(const uint8_t*, const Weights&, int, uint16_t*, Scratch&, uint64_t) { return false; }
}  // namespace horder
#endif
