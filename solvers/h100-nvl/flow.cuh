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
    FLOW_HD constexpr unsigned page_row(unsigned i) const {
        return small() ? 1024u + ((i >> 3u) & 31u) : 4u * (i & 255u) + line();
    }
    FLOW_HD constexpr unsigned buffer_row(unsigned i) const {
        return small() ? 8u + ((i >> 3u) & 1u) : 4u * (i & 1u) + line();
    }
    FLOW_HD constexpr unsigned index(unsigned i) const {
        return small() ? 4u * visits + (i >> 3u) : 4u * i + line();
    }
    FLOW_HD constexpr bool starts(unsigned i) const { return !small() || !(i & 7u); }
    FLOW_HD constexpr bool ends(unsigned i) const { return !small() || ((i & 7u) == 7u); }
    FLOW_HD constexpr unsigned distance() const { return small() ? 16u : 2u; }
    FLOW_HD constexpr unsigned publications() const { return small() ? 6u : 48u; }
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
FLOW_HD constexpr size_t page_offset(unsigned i) { return size_t(i >> 8u) * bytes; }
FLOW_HD constexpr unsigned global_row(Job job, unsigned i) {
    return (i >> 8u) * 1056u + job.page_row(i);
}
}

namespace feed {
using namespace tpow_schedule;
constexpr unsigned bands_per_page = kRows / 768;
constexpr unsigned total = bands_per_page * flow::pages;
constexpr unsigned every = 8;
constexpr unsigned prefix = every ? total / (every ? every : 1u) : 0u;
constexpr unsigned generated = total - prefix;
constexpr unsigned depth = 2;
constexpr unsigned signal_words = 2 * generated;
constexpr size_t band_bytes = size_t(768) * 4096;
constexpr size_t ring_start = size_t(prefix) * band_bytes;
static_assert(bands_per_page == 264 && total == 2112 && 4 * total == flow::signals);
static_assert(!every || (every & (every - 1u)) == 0u);
static_assert(prefix == 0 || total == prefix * every);
static_assert(prefix + 2 * depth <= total);
static_assert(flow::reader_skip % 4 == 0 && flow::ring_rows >= 4);
FLOW_HD constexpr bool prepared(unsigned i) {
    return every && ((i & (every - 1u)) == every - 1u);
}
FLOW_HD constexpr unsigned earlier(unsigned i) {
    return every ? i / (every ? every : 1u) : 0u;
}
FLOW_HD constexpr unsigned seq(unsigned i) { return i - earlier(i); }
FLOW_HD constexpr unsigned band(unsigned i) {
    return prepared(i) ? earlier(i) : (prefix + seq(i));
}
FLOW_HD constexpr unsigned where(unsigned i) {
    return prepared(i) ? earlier(i) : (prefix + (seq(i) % depth));
}
FLOW_HD constexpr size_t output(unsigned i) { return size_t(band(i)) * band_bytes; }
FLOW_HD constexpr size_t position(unsigned i) { return size_t(where(i)) * band_bytes; }
static_assert((prefix + depth) * band_bytes < (1ull << 32));
}
#undef FLOW_HD
