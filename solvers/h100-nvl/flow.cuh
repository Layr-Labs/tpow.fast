#pragma once
#include "schedule.cuh"

// Per product, a group of 64 blocks covers four complete rows
// of sixteen tiles each visit. Two more blocks cover a row in
// eight visits. The two products exchange exactly this many rows.
#ifdef __CUDACC__
#define FLOW_HD __host__ __device__ __forceinline__
#else
#define FLOW_HD inline
#endif
namespace flow {
using namespace tpow_schedule;
constexpr unsigned pages = 8, span = 256, visits = span * pages;
constexpr size_t bytes = size_t(kRows) * 4096u;
constexpr unsigned signals = 4 * visits + visits / 8;
constexpr unsigned ring_rows = 12;
constexpr unsigned writer_skip = 16, reader_skip = 32;
constexpr size_t ring_bytes = size_t(reader_skip + ring_rows) * 192u * 4096u;
static_assert(kRows == 1056 * 192 && kActRows == 768);
static_assert(kMainBlocks == 112 && kMidBlocks == 8 && kSideBlocks == 12);
static_assert(kTilesPerBlock == 128 && 2 * kTilesPerBlock == span);
static_assert((ring_rows & 3) == 0 && (writer_skip | reader_skip) % 4 == 0);
static_assert(writer_skip >= ring_rows && reader_skip >= writer_skip + ring_rows);
// Within each pair, the stationary grid and the sweeping
// two-block clusters have separate contiguous intervals.
constexpr unsigned fixed_steps = visits + 1u;
constexpr unsigned sweep_steps = visits - 32u;
constexpr unsigned sweep_rows = sweep_steps / 8u;
constexpr unsigned window = 4096u;
static_assert(4u * fixed_steps + sweep_rows == signals);
static_assert(sweep_steps % 8u == 0 && window % 4u == 0);
static_assert(size_t(window) * 192u * 4096u < (1ull << 32u));
// The high part counts just the columns requested first.
constexpr unsigned prefix = 8u;
constexpr unsigned stride = 1u << 5u;
static_assert(TPOW_KREUSE && prefix > 2u && prefix < 16u && stride > 16u);
static_assert((prefix & 1u) == 0u);
struct Job {
    unsigned code;
    FLOW_HD constexpr bool first() const { return (code & 1u) != 0; }
    FLOW_HD constexpr bool small() const { return (code & 2u) != 0; }
    FLOW_HD constexpr unsigned line() const { return (code >> 2u) & 3u; }
    FLOW_HD constexpr unsigned fixed_col() const { return code >> 4u; }
    FLOW_HD constexpr unsigned col(unsigned i) const {
        return fixed_col() + (small() ? 2u * (i & 7u) : 0u);
    }
    FLOW_HD constexpr unsigned bank(unsigned i) const { return small() ? i & 1u : 0u; }
    FLOW_HD constexpr unsigned length() const {
        return small() ? sweep_steps : fixed_steps;
    }
    FLOW_HD constexpr unsigned physical(unsigned i) const {
        return small() ? 4u * fixed_steps + (i >> 3u) : 4u * i + line();
    }
    FLOW_HD constexpr size_t high(unsigned i) const {
        constexpr size_t pitch = size_t(window) * 192u * 4096u;
        return size_t(physical(i) / window) * pitch;
    }
    FLOW_HD constexpr unsigned page_row(unsigned i) const {
        return physical(i) % window;
    }
    FLOW_HD constexpr unsigned buffer_row(unsigned i) const {
        return small() ? 8u + ((i >> 3u) & 1u) : 4u * (i & 1u) + line();
    }
    FLOW_HD constexpr unsigned index(unsigned i) const {
        return physical(i);
    }
    FLOW_HD constexpr bool starts(unsigned i) const { return !small() || !(i & 7u); }
    FLOW_HD constexpr bool ends(unsigned i) const { return !small() || ((i & 7u) == 7u); }
    FLOW_HD constexpr unsigned distance() const { return small() ? 16u : 2u; }
    FLOW_HD constexpr unsigned publications() const { return small() ? 2u : 16u; }
    FLOW_HD constexpr unsigned increment(unsigned i) const {
        // The odd visit reverses pairs of K panels.
        const unsigned step = fixed_col() ^ ((i & 1u) ? 14u : 0u);
        return 1u + ((!small() && step < prefix) ? stride : 0u);
    }
    FLOW_HD constexpr unsigned first_wait() const {
        return small() ? publications() : prefix * stride;
    }
    FLOW_HD constexpr unsigned full_wait() const {
        return small() ? publications() : prefix * stride + publications();
    }
    FLOW_HD constexpr unsigned returns() const { return small() ? 2u : 16u; }
    FLOW_HD constexpr Tile tile(unsigned i, unsigned row) const {
        return {row, col(i), 0u, bank(i), i == 0 || small(), i != 0 && !small(), !starts(i), true};
    }
};
FLOW_HD constexpr Job station(unsigned b) {
    // b is the logical rank in [0,132). The seven square
    // clusters can be permuted as whole units.
    if (b < 120u)
        return Job{unsigned(b < 64u) + 4u*(b & 3u) + 16u*((b >> 2u) & 15u)};
    if (b < 128u)
        return Job{4u*((b >> 1u) & 3u) + 16u*(14u + (b & 1u))};
    return Job{unsigned(b >= 130u) + 2u + 16u*(b & 1u)};
}
FLOW_HD constexpr unsigned global_row(Job job, unsigned i) {
    return job.physical(i);
}
}
// Four rows per weight column in either large paired grid.
// Each slot has exactly the same two sources. Even when the
// weights are retained they refresh a cache line from each
// half. Completion orders the return at the remote reader.
namespace flow {
FLOW_HD constexpr bool publishes(unsigned rank) {
    const unsigned r = rank & 3u;
    return (r & 2u) == 0u;
}
FLOW_HD constexpr unsigned half_w(unsigned rank) {
    const unsigned r = rank & 3u;
    return r & 1u;
}
FLOW_HD constexpr unsigned returns(unsigned rank, unsigned n) {
    return n - 1u + (publishes(rank) ? 3u : 0u);
}
FLOW_HD constexpr bool notify(unsigned rank, unsigned target) {
    const unsigned d = rank ^ target;
    return d != 0u && ((d & 3u) == 0u || (d < 4u && publishes(target)));
}
FLOW_HD constexpr unsigned payload(bool fresh) {
    return fresh ? 32768u : 128u;
}
}
#undef FLOW_HD
