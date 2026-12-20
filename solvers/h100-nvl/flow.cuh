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
constexpr unsigned ring_rows = 24;
constexpr unsigned writer_skip = 32, reader_skip = 64;
constexpr unsigned serial_rows = 124;
constexpr size_t ring_bytes = size_t(reader_skip + ring_rows + serial_rows) * 192u * 4096u;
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
    FLOW_HD constexpr unsigned publications() const { return small() ? 2u : 16u; }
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
namespace flow {
// The last pair gives one 1x2 cluster a projection-only
// assignment. After every group of 33 produced visits,
// one has gone to that cluster and 32 to the square grids.
constexpr unsigned extra_visits = 63;
constexpr unsigned main_depth = 4;
constexpr unsigned main_visits = (pages * 1056u - serial_rows) / 4u;
constexpr unsigned projected = main_visits - extra_visits;
constexpr unsigned serial_base = reader_skip + ring_rows;
static_assert(main_depth == 2 || main_depth == 3 || main_depth == 4);
static_assert(main_visits * 4 + serial_rows == pages * 1056u);
static_assert(extra_visits * 33u <= main_visits && 4u * main_visits <= signals);
static_assert(serial_base + serial_rows < 4096u);
static_assert(4u * main_depth + 8u <= ring_rows);

FLOW_HD constexpr unsigned main_step(unsigned j) {
    // Omit production visits 0, 33, ... 33*(extra_visits-1).
    unsigned missed = 1u + (j >> 5);
    return j + (missed < extra_visits ? missed : extra_visits);
}
FLOW_HD constexpr bool extra_step(unsigned i) {
    return i < extra_visits * 33u && (i % 33u) == 0u;
}
FLOW_HD constexpr unsigned compact_step(unsigned i) {
    return i - (i < extra_visits * 33u ? 1u + i / 33u : extra_visits);
}
FLOW_HD constexpr unsigned extra_slot(unsigned e) {
    return 4u * main_depth + 4u * (e & 1u);
}
FLOW_HD constexpr unsigned main_slot(unsigned j) {
    return 4u * (j % main_depth);
}
template<bool Writer, bool Tail, bool Serial>
struct FinalJob : Job {
    static_assert(!Tail || !Writer);
    static_assert(!Tail || !Serial);
    static constexpr unsigned length = Serial ? serial_rows * 8u :
        (Writer ? main_visits : (Tail ? extra_visits * 32u : projected));
    FLOW_HD constexpr unsigned physical(unsigned i) const {
        if constexpr (Serial) return 4u * main_visits + (i >> 3u);
        if constexpr (Tail) return (i >> 5u) * 132u + ((i >> 3u) & 3u);
        return (Writer ? i : main_step(i)) * 4u + line();
    }
    // A band is four physical rows, exactly 3 MiB. Keep
    // activation indexing within a 3 GiB window on input.
    FLOW_HD constexpr unsigned page_row(unsigned i) const {
        return physical(i) & 4095u;
    }
    FLOW_HD constexpr size_t high(unsigned i) const {
        return size_t(physical(i) >> 12u) * (size_t(3) << 30);
    }
    FLOW_HD constexpr unsigned index(unsigned i) const { return physical(i); }
    FLOW_HD constexpr unsigned buffer_row(unsigned i) const {
        if constexpr (Serial) return serial_base + (i >> 3u);
        if constexpr (Tail) return extra_slot(i >> 5u) + ((i >> 3u) & 3u);
        if constexpr (Writer) {
            if (extra_step(i)) return extra_slot(i / 33u) + line();
            return main_slot(compact_step(i)) + line();
        }
        return main_slot(i) + line();
    }
    FLOW_HD constexpr unsigned publications() const { return 16u; }
    FLOW_HD constexpr bool starts(unsigned i) const { return !Tail || !(i & 7u); }
    FLOW_HD constexpr bool ends(unsigned i) const { return !Tail || (i & 7u) == 7u; }
    FLOW_HD constexpr unsigned previous(unsigned i) const {
        if (extra_step(i)) return i < 66u ? signals : (i - 66u) * 4u + line();
        const unsigned j = compact_step(i);
        return j < main_depth ? signals : main_step(j - main_depth) * 4u + line();
    }
    FLOW_HD constexpr unsigned readers(unsigned i) const { return extra_step(i) ? 2u : 16u; }
};
template<bool W, bool T, bool S>
FLOW_HD constexpr unsigned global_row(FinalJob<W,T,S> j, unsigned i) {
    return j.physical(i);
}
}
#undef FLOW_HD
