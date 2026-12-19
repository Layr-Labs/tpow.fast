#pragma once

// Hidden layers 2 and 3 (L2 -> L3) cooperative rolling activation pair
// adapted from @0x471's ch98 4+248+4 schedule (HEAD = false on both
// producer and consumer). Tile rows contain 192 activations. The
// ordinary first pass fills 33 rows (0..32). Three cooperative consumer
// clusters (3x5+1 = 48 CTAs) run 2 prefills + 246 rolling ring rows
// (20-slot ring = 2.8125 MiB live per uGPU), while 16 independent side
// CTAs read the 4th producer row directly and 4 small CTAs cover 31
// separate rows. Monotonic by-value epoch (ep1 = 1, 2, ...) eliminates
// per-grid cudaMemsetAsync; idempotent STG.E.128.CS writes to disjoint
// S.act[2] eliminate clear_suffix.
namespace middle_pair {
using namespace tpow_schedule;
enum class Pass { None, End, Main, Side, Retry, Small };
constexpr unsigned side_lead = 2, probes = 256;
constexpr unsigned first_steps = 4, last_steps = 4, last_start = 6 + side_lead;
constexpr unsigned producer_steps = 248, consumer_steps = 248, rolling_steps = 246;
constexpr unsigned tail = 4, capacity = 16 + tail;
constexpr unsigned fourth = 768, retry_count = 1023, returns = 1024;
static_assert(grid_units(first_steps) == 33 * 12 && grid_units(last_steps) == 33 * 12);
static_assert(33 + 4 * producer_steps + 31 == kRows / 192);
static_assert(31 + 4 * consumer_steps + 33 == kRows / 192);
static_assert(318 + 3 * rolling_steps == kRows / 192 && rolling_steps + 2 == consumer_steps);
static_assert(3 * rolling_steps <= fourth && fourth + producer_steps < retry_count);
static_assert(tail >= 1 && tail < 16 && side_lead >= 2 && side_lead % 2 == 0);

#ifdef __CUDACC__
#define MIDDLE_HD __host__ __device__ __forceinline__
#else
#define MIDDLE_HD inline
#endif

struct Plan {
    unsigned group, r, c;
    MIDDLE_HD constexpr bool consumer() const { return group >= 4; }
    MIDDLE_HD constexpr unsigned steps() const { return consumer() ? consumer_steps : producer_steps; }
    MIDDLE_HD constexpr bool shared_row(unsigned i) const { return r < 3 && wave(i) < rolling_steps; }
    MIDDLE_HD constexpr unsigned wave(unsigned i) const { return consumer() ? i - 2 : i; }
    MIDDLE_HD constexpr unsigned key(unsigned i) const { return 3 * wave(i) + r; }

    // The fourth row never waits for a consumer credit. The final
    // side_lead rows go to the ordinary last pass, as do the last two
    // rows in each of the other three ranks.
    MIDDLE_HD constexpr bool publish(unsigned i) const {
        return r == 3 ? i < producer_steps - side_lead : i < rolling_steps;
    }
    MIDDLE_HD constexpr unsigned publication(unsigned i) const {
        return r == 3 ? fourth + i : key(i);
    }
    MIDDLE_HD constexpr unsigned regular(unsigned i) const {
        if (r != 3) return 33 + 3 * (i - rolling_steps) + r;
        const unsigned linear = side_lead + i;
        return 39 + linear - (linear >= producer_steps ? producer_steps : 0u);
    }

    // Slots 0..15 start at the anchor. act_offset_tile advances a pair
    // of 192-row tiles every 32 panels, so 16..19 land at anchor + 2.
    MIDDLE_HD constexpr unsigned anchor() const { return 318 + 4 * (r >> 1) + (r & 1); }
    MIDDLE_HD constexpr unsigned slot(unsigned i, unsigned visit) const {
        return (16 * wave(i) + visit) % capacity;
    }
    MIDDLE_HD constexpr unsigned x_panel(unsigned i, unsigned t, unsigned panel) const {
        return shared_row(i) ? 2 * slot(i, t) : panel;
    }

    // The logical weight column and its bias stay together. The
    // producer stores in consumer visit order, inverting transfer()
    // with phase 16 and XOR 14. The two prefills preserve parity.
    template<bool Source>
    MIDDLE_HD constexpr Tile locate(unsigned i) const {
        if (!consumer()) {
            const unsigned col = 4 * group + c;
            const unsigned visit = ((col - 8u) & 15u) ^ ((i & 1) ? 14u : 0u);
            const unsigned row = shared_row(i) ? (Source ? 318 + key(i) : anchor()) : regular(i);
            const unsigned dst = !Source && shared_row(i) ? slot(i, visit) : col;
            return {row, dst, 0, 0, i == 0, i != 0, false, false};
        }
        const unsigned row = i < 2 ? side_lead + 3 * i + r
                                   : (Source ? anchor() : 318 + key(i));
        const unsigned col = c == 5 ? 15 : 5 * (group - 4) + c;
        return {row, col, 16, 0, i == 0, i != 0, false, false};
    }
    MIDDLE_HD constexpr unsigned x_mask() const {
        return (0x1249u << r) | (r == group - 4 ? 0x8000u : 0u);
    }
    MIDDLE_HD constexpr unsigned w_mask() const { return c == 5 ? 0x8000u : 7u << (3 * c); }
    MIDDLE_HD constexpr unsigned peers() const { return x_mask() | w_mask(); }
};

// Four 4x4 producers. Each of three consumer clusters owns five
// complete columns and one rank of column 15, one per row.
MIDDLE_HD constexpr Plan plan(unsigned block, unsigned layout) {
    const unsigned g = (layout >> (3 * (block / 16))) & 7, t = block & 15u;
    if (g < 4) return {g, t % 4, t / 4};
    return {g, t == 15 ? g - 4 : t % 3, t / 3};
}
MIDDLE_HD constexpr Tile side(unsigned block, unsigned i) {
    return {i < side_lead ? i : 39 + i, block, 24, 0, i == 0, i != 0, false, false};
}

// Four more blocks run both products on 31 separate rows. All four
// advance the column group together and use the same source row.
MIDDLE_HD constexpr Tile small(unsigned block, unsigned i) {
    const unsigned group = i / 31, pos = i % 31;
    const unsigned row = (group & 1) ? 30 - pos : pos;
    return {287 + row, 4 * group + block, 0, group & 1,
            pos == 0, pos != 0, i != 0 && pos == 0, false};
}

MIDDLE_HD constexpr Tile retry(unsigned block, unsigned i, unsigned count) {
    auto tile = side(block, i + consumer_steps - count);
    // This pass starts with empty stages even when its first row was
    // in the middle of a sequence of visits in the earlier launch.
    tile.load_bias = i == 0;
    tile.reuse_w = i != 0;
    return tile;
}

struct Part { unsigned panel, offset, bytes; };
MIDDLE_HD constexpr Part x_part(Plan p) {
    if (p.c == 5) return {0, 0, 0};
    if (p.c < 3) return {0, p.c * 8192, 8192};
    return {1, (p.c - 3) * 12288, 12288};
}
MIDDLE_HD constexpr Part w_part(Plan p) {
    if (p.c == 5) return {0, 0, 0};
    return p.r == 2 ? Part{1, 0, 32768} : Part{0, p.r * 16384, 16384};
}
#undef MIDDLE_HD

#ifdef __CUDACC__
// No progress assumption across streams. An observed completion is
// the release of the 16 columns of the three producer warpgroups
// (48 * ep1 for epoch ep1).
__device__ __forceinline__ bool available(unsigned* word, unsigned required) {
    #pragma unroll 1
    for (unsigned j = 0; j < probes; ++j) {
        unsigned value;
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(value) : "l"(word) : "memory");
        if (value >= required) {
            asm volatile("fence.proxy.async.global;" ::: "memory");
            return true;
        }
    }
    return false;
}

// This mask is symmetric. Every recipient returns its slot to the
// union of X and W senders, counting the local rank once.
// Compile-time/aligned bar.arrive / bar.sync eliminates WARPSYNC.COLLECTIVE.ALL.
__device__ __forceinline__ void release(unsigned empty, unsigned stage, unsigned mask) {
    const unsigned tid = threadIdx.x, lane = tid & 127;
    if (lane >= 32) return;
    if (tid >= 128) {
        if (stage == 0u) asm volatile("bar.arrive 6, 96;" ::: "memory");
        else             asm volatile("bar.arrive 7, 96;" ::: "memory");
        return;
    }
    if (stage == 0u) asm volatile("bar.sync 6, 96;" ::: "memory");
    else             asm volatile("bar.sync 7, 96;" ::: "memory");
    if ((mask >> lane) & 1u) {
        const unsigned peer = TPOW_HOIST_MAPA ? empty : map_peer(empty, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                     :: "r"(peer + 8 * stage) : "memory");
    }
}

__device__ __forceinline__ void fetch(Plan p, Part a, Part b, uint16_t x_mask, uint16_t w_mask,
                                      unsigned it, unsigned t, Tile tile, Transfer tx,
                                      unsigned dst, unsigned bar, const int8_t* x, const int8_t* w) {
    if (a.bytes) {
        uint64_t activation;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
        const unsigned panel = p.x_panel(it, t, tx.panel);
        const int8_t* src = x + act_offset_tile(panel, tile.row) + a.panel * kActStride + a.offset;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + a.panel * kPanelBytes + a.offset), "l"(src), "r"(bar),
                        "h"(x_mask), "l"(activation), "r"(a.bytes) : "memory");
    }
    if (!tx.w) return;
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    if (b.bytes) {
        const int8_t* src = w + ((tx.panel + b.panel) * 4096 + tile.col * 256) * 128 + b.offset;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + b.panel * kPanelBytes + kXBytes + b.offset), "l"(src), "r"(bar),
                        "h"(w_mask), "l"(policy), "r"(b.bytes) : "memory");
    } else {
        // Rank 15 is the only destination of its weight column.
        #pragma unroll
        for (unsigned j = 0; j < 2; ++j) {
            const int8_t* src = w + ((tx.panel + j) * 4096 + 15 * 256) * 128;
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                         "[%0], [%1], 32768, [%2], %3;"
                         :: "r"(dst + j * kPanelBytes + kXBytes), "l"(src), "r"(bar), "l"(policy) : "memory");
        }
    }
}
#endif
} // namespace middle_pair
