#pragma once

// Hidden layers 3 and 4 including the projection (K=2: 2,112 tile-rows).
// 60:59 phase-resetting gearbox: ordinary<false> fills 8 prefill rows [0..7];
// together runs P=516 producer steps (504 ring + 10 gearbox + 2 suffix) and
// C=506 consumer steps (2 prefill + 504 ring) over a 3-wave 52-panel L2 ring;
// extra runs 506 steps on [0..1] + [16..519]; short_run runs 40 L3 rows [560..599]
// then 80 L4+Head rows ([560..599] + 5x8 gearbox [520..559]); ordinary<true>
// consumes the 8 suffix rows [8..15].
namespace projected {
using namespace tpow_schedule;
enum class Pass { None, End, Main, Side, Retry, Small };
constexpr unsigned side_lead = 2, probes = 256;
constexpr unsigned first_steps = 1, last_steps = 1, last_start = 6 + side_lead;
constexpr unsigned producer_steps = 516, consumer_steps = 506, rolling_steps = 504;
constexpr unsigned ring_waves = 3, tail = 4, capacity = ring_waves * 16 + tail;
constexpr unsigned fourth = 1536, gear_credits = 2048, retry_count = 2110, returns = 2112;
static_assert(grid_units(first_steps) == 8 * 12 && grid_units(last_steps) == 8 * 12);
static_assert(8 + 8 + 504 + 40 + 40 + 3 * rolling_steps == kRows / 192);
static_assert(rolling_steps + 2 == consumer_steps && producer_steps == rolling_steps + 10 + 2);
static_assert(3 * rolling_steps <= fourth && fourth + rolling_steps <= gear_credits);
static_assert(gear_credits + 40 < retry_count && retry_count + 2 == returns);
static_assert(tail >= 1 && tail < 16 && side_lead >= 2 && side_lead % 2 == 0);

#ifdef __CUDACC__
#define MIDDLE_HD __host__ __device__ __forceinline__
#else
#define MIDDLE_HD inline
#endif

// 10 non-ring gearbox producer steps: i in {10, 56, 102, 148, 194, 240, 286, 332, 378, 424}.
MIDDLE_HD constexpr bool is_gear(unsigned i) {
    return i >= 10u && i <= 424u && ((i - 10u) % 46u) == 0u;
}
MIDDLE_HD constexpr unsigned gear_idx(unsigned i) {
    return (i - 10u) / 46u;
}
MIDDLE_HD constexpr unsigned gears_before(unsigned i) {
    return i <= 10u ? 0u : (i > 424u ? 10u : ((i - 11u) / 46u) + 1u);
}

struct Plan {
    unsigned group, r, c;
    MIDDLE_HD constexpr bool consumer() const { return group >= 4; }
    MIDDLE_HD constexpr unsigned steps() const { return consumer() ? consumer_steps : producer_steps; }
    MIDDLE_HD constexpr unsigned wave(unsigned i) const {
        return consumer() ? i - 2u : i - gears_before(i);
    }
    MIDDLE_HD constexpr bool shared_row(unsigned i) const {
        return (consumer() || !is_gear(i)) && r < 3u && wave(i) < rolling_steps;
    }
    MIDDLE_HD constexpr unsigned key(unsigned i) const { return 3u * wave(i) + r; }

    // Steps 0..513 publish (ring r<3 -> key; ring r==3 -> fourth+wave;
    // gearbox r=0..3 -> gear_credits+4*g+r). Final suffix steps 514, 515
    // feed ordinary<true> after the stream join.
    MIDDLE_HD constexpr bool publish(unsigned i) const { return i < 514u; }
    MIDDLE_HD constexpr unsigned publication(unsigned i) const {
        if (is_gear(i)) return gear_credits + 4u * gear_idx(i) + r;
        return r == 3u ? fourth + wave(i) : key(i);
    }
    MIDDLE_HD constexpr unsigned regular(unsigned i) const {
        if (is_gear(i)) return 520u + 4u * gear_idx(i) + r;
        if (i >= 514u) return 8u + 4u * (i - 514u) + r;
        return 16u + wave(i);
    }

    // 3-wave 52-panel ring spans 4 384-row strips = 8 tile-rows per even/odd pair
    // (physical tmp[600..615], disjoint across r=0,1,2).
    MIDDLE_HD constexpr unsigned anchor() const { return 600u + 8u * (r >> 1) + (r & 1u); }
    MIDDLE_HD constexpr unsigned slot(unsigned i, unsigned visit) const {
        return (16u * wave(i) + visit) % capacity;
    }
    MIDDLE_HD constexpr unsigned x_panel(unsigned i, unsigned t, unsigned panel) const {
        return shared_row(i) ? 2u * slot(i, t) : panel;
    }

    // The logical weight column and its bias stay together. The producer
    // stores in consumer visit order using wave(i) & 1 so odd gearbox steps
    // never invert K-panel parity relative to consumer i_C = wave + 2.
    template<bool Source>
    MIDDLE_HD constexpr Tile locate(unsigned i) const {
        if (!consumer()) {
            const unsigned w = wave(i);
            const unsigned col = 4u * group + c;
            const unsigned visit = ((col - 8u) & 15u) ^ ((w & 1u) ? 14u : 0u);
            const unsigned row = shared_row(i) ? (Source ? 600u + key(i) : anchor()) : regular(i);
            const unsigned dst = !Source && shared_row(i) ? slot(i, visit) : col;
            return {row, dst, 0, 0, i == 0, i != 0, false, false};
        }
        const unsigned row = i < 2u ? side_lead + 3u * i + r
                                    : (Source ? anchor() : 600u + key(i));
        const unsigned col = c == 5u ? 15u : 5u * (group - 4u) + c;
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
    return {i < side_lead ? i : 16u + (i - side_lead), block, 24, 0, i == 0, i != 0, false, false};
}

// Four side blocks run 40 L3 rows [560..599] (160 steps), then 80 L4+Head
// rows (320 steps: 40 rows [560..599] + 5 mini-batches of 8 gearbox rows [520..559]).
template<bool Project>
MIDDLE_HD constexpr Tile small(unsigned block, unsigned i) {
    if (!Project || i < 160u) {
        const unsigned group = i / 40u, pos = i % 40u;
        const unsigned row = (group & 1u) ? 39u - pos : pos;
        return {560u + row, 4u * group + block, 0, group & 1u,
                pos == 0u, pos != 0u, i != 0u && pos == 0u, false};
    }
    const unsigned rel = i - 160u, b = rel >> 5, rem = rel & 31u;
    const unsigned group = rem >> 3, pos = rem & 7u;
    const unsigned row = (group & 1u) ? 7u - pos : pos;
    return {520u + 8u * b + row, 4u * group + block, 0, group & 1u,
            pos == 0u, pos != 0u, group != 0u && pos == 0u, false};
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
// the release of the 16 columns of the three producer warpgroups.
__device__ __forceinline__ bool available(unsigned* word) {
    #pragma unroll 1
    for (unsigned j = 0; j < probes; ++j) {
        unsigned value;
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(value) : "l"(word) : "memory");
        if (value >= 48) {
            asm volatile("fence.proxy.async.global;" ::: "memory");
            return true;
        }
    }
    return false;
}

// This mask is symmetric. Every recipient returns its slot to the
// union of X and W senders, counting the local rank once.
__device__ __forceinline__ void release(unsigned empty, unsigned stage, unsigned mask) {
    const unsigned tid = threadIdx.x, lane = tid & 127;
    if (lane >= 32) return;
    if (tid >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(6 + stage) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(6 + stage) : "memory");
    if ((mask >> lane) & 1u) {
        const unsigned peer = TPOW_HOIST_MAPA ? empty : map_peer(empty, lane);
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                     :: "r"(peer + 8 * stage) : "memory");
    }
}

__device__ __forceinline__ void fetch(Plan p, unsigned it, unsigned t, Tile tile, Transfer tx,
                                      unsigned dst, unsigned bar, const int8_t* x, const int8_t* w) {
    const auto a = x_part(p);
    if (a.bytes) {
        uint64_t activation;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
        const unsigned panel = p.x_panel(it, t, tx.panel);
        const int8_t* src = x + act_offset_tile(panel, tile.row) + a.panel * kActStride + a.offset;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + a.panel * kPanelBytes + a.offset), "l"(src), "r"(bar),
                        "h"(uint16_t(p.x_mask())), "l"(activation), "r"(a.bytes) : "memory");
    }
    if (!tx.w) return;
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    const auto b = w_part(p);
    if (b.bytes) {
        const int8_t* src = w + ((tx.panel + b.panel) * 4096 + tile.col * 256) * 128 + b.offset;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + b.panel * kPanelBytes + kXBytes + b.offset), "l"(src), "r"(bar),
                        "h"(uint16_t(p.w_mask())), "l"(policy), "r"(b.bytes) : "memory");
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
} // namespace projected
