#pragma once

// Hidden layers 3 and 4 including the projection (ch98: 33 + 4*248 + 31 = 1,056 tile-rows).
// Monotonic epoch-gated cooperative L3->L4+Head pair with 112-CTA co-residency handshake.
namespace projected {
using namespace tpow_schedule;
enum class Pass { None, End, Main, Side, Retry, Small };
constexpr unsigned side_lead = 2, probes = 256;
constexpr unsigned first_steps = 4, last_steps = 4, last_start = 6 + side_lead;
constexpr unsigned producer_steps = 248, consumer_steps = 248, rolling_steps = 246;
constexpr unsigned tail = 4, capacity = 16 + tail;
constexpr unsigned fourth = 768, retry_count = 1023, returns = 1024;
// Separate 128-byte cache lines for co-residency handshake & monotonic epoch counter.
constexpr unsigned kStarted = 2048, kEpoch = 2080, kTotalGates = 2112;
constexpr size_t kTmpBytes = 326ull * 192ull * 4096ull; // 244.5 MiB subset of S.act[1]

static_assert(grid_units(first_steps) == 33 * 12 && grid_units(last_steps) == 33 * 12);
static_assert(33 + 4 * producer_steps + 31 == kRows / 192);
static_assert(31 + 4 * consumer_steps + 33 == kRows / 192);
static_assert(318 + 3 * rolling_steps == kRows / 192 && rolling_steps + 2 == consumer_steps);
static_assert(3 * rolling_steps <= fourth && fourth + producer_steps < retry_count);
static_assert(returns + 3 * rolling_steps <= kStarted);
static_assert(tail >= 1 && tail < 16 && side_lead >= 2 && side_lead % 2 == 0);

#ifdef __CUDACC__
#define PROJ_HD __host__ __device__ __forceinline__
#else
#define PROJ_HD inline
#endif

struct Plan {
    unsigned group, r, c;
    PROJ_HD constexpr bool consumer() const { return group >= 4; }
    PROJ_HD constexpr unsigned steps() const { return consumer() ? consumer_steps : producer_steps; }
    PROJ_HD constexpr bool shared_row(unsigned i) const { return r < 3 && wave(i) < rolling_steps; }
    PROJ_HD constexpr unsigned wave(unsigned i) const { return consumer() ? i - 2 : i; }
    PROJ_HD constexpr unsigned key(unsigned i) const { return 3 * wave(i) + r; }

    PROJ_HD constexpr bool publish(unsigned i) const {
        return r == 3 ? i < producer_steps - side_lead : i < rolling_steps;
    }
    PROJ_HD constexpr unsigned publication(unsigned i) const {
        return r == 3 ? fourth + i : key(i);
    }
    PROJ_HD constexpr unsigned regular(unsigned i) const {
        if (r != 3) return 33 + 3 * (i - rolling_steps) + r;
        const unsigned linear = side_lead + i;
        return 39 + linear - (linear >= producer_steps ? producer_steps : 0u);
    }

    PROJ_HD constexpr unsigned anchor() const { return 318 + 4 * (r >> 1) + (r & 1); }
    PROJ_HD constexpr unsigned slot(unsigned i, unsigned visit) const {
        return (16 * wave(i) + visit) % capacity;
    }
    PROJ_HD constexpr unsigned x_panel(unsigned i, unsigned t, unsigned panel) const {
        return shared_row(i) ? 2 * slot(i, t) : panel;
    }

    template<bool Source>
    PROJ_HD constexpr Tile locate(unsigned i) const {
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
    PROJ_HD constexpr unsigned x_mask() const {
        return (0x1249u << r) | (r == group - 4 ? 0x8000u : 0u);
    }
    PROJ_HD constexpr unsigned w_mask() const { return c == 5 ? 0x8000u : 7u << (3 * c); }
    PROJ_HD constexpr unsigned peers() const { return x_mask() | w_mask(); }
};

PROJ_HD constexpr Plan plan(unsigned block, unsigned layout) {
    const unsigned g = (layout >> (3 * (block / 16))) & 7, t = block & 15u;
    if (g < 4) return {g, t % 4, t / 4};
    return {g, t == 15 ? g - 4 : t % 3, t / 3};
}
PROJ_HD constexpr Tile side(unsigned block, unsigned i) {
    return {i < side_lead ? i : 39 + i, block, 24, 0, i == 0, i != 0, false, false};
}
PROJ_HD constexpr Tile small(unsigned block, unsigned i) {
    const unsigned group = i / 31, pos = i % 31;
    const unsigned row = (group & 1) ? 30 - pos : pos;
    return {287 + row, 4 * group + block, 0, group & 1,
            pos == 0, pos != 0, i != 0 && pos == 0, false};
}
PROJ_HD constexpr Tile retry(unsigned block, unsigned i, unsigned count) {
    auto tile = side(block, i + consumer_steps - count);
    tile.load_bias = i == 0;
    tile.reuse_w = i != 0;
    return tile;
}

struct Part { unsigned panel, offset, bytes; };
PROJ_HD constexpr Part x_part(Plan p) {
    if (p.c == 5) return {0, 0, 0};
    if (p.c < 3) return {0, p.c * 8192, 8192};
    return {1, (p.c - 3) * 12288, 12288};
}
PROJ_HD constexpr Part w_part(Plan p) {
    if (p.c == 5) return {0, 0, 0};
    return p.r == 2 ? Part{1, 0, 32768} : Part{0, p.r * 16384, 16384};
}
#undef PROJ_HD

#ifdef __CUDACC__
__device__ __forceinline__ unsigned load_epoch(const uint32_t* gates) {
    unsigned ep;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(ep) : "l"(gates + kEpoch) : "memory");
    return ep;
}

// Co-residency-aware availability check:
// 1. Immediate hit if word >= 48 * ep1.
// 2. If all 112 CTAs of together are co-resident on SMs (gates[kStarted] >= 112 * ep1),
//    together has zero dependency on extra and is guaranteed to publish word -> wait monotonically.
// 3. If together is not yet co-resident after `probes` polls, return false -> 0% deadlock risk.
__device__ __forceinline__ bool available(uint32_t* word, unsigned req_pub,
                                          const uint32_t* started, unsigned req_started) {
    #pragma unroll 1
    for (unsigned j = 0; j < probes; ++j) {
        unsigned value;
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(value) : "l"(word) : "memory");
        if (value >= req_pub) {
            asm volatile("fence.proxy.async.global;" ::: "memory");
            return true;
        }
        unsigned s;
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(s) : "l"(started) : "memory");
        if (s >= req_started) {
            first_layer::wait(word, req_pub);
            return true;
        }
    }
    return false;
}

__device__ __forceinline__ void release(unsigned empty, unsigned stage, unsigned mask) {
    const unsigned tid = threadIdx.x, lane = tid & 127;
    if (lane >= 32) return;
    if (tid >= 128) {
        asm volatile("bar.arrive %0, 96;" :: "r"(6 + stage) : "memory");
        return;
    }
    asm volatile("bar.sync %0, 96;" :: "r"(6 + stage) : "memory");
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
