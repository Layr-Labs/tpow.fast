#pragma once
#include "schedule.cuh"

// A single input page contains a prepared prefix of 528 tile
// rows and two rotating bands of 4 tile rows. The last 4 KiB
// of that page hold the ready and return counters.
namespace half_input {
using namespace tpow_schedule;
constexpr unsigned turns = 132;
constexpr unsigned bands = 2;
constexpr unsigned width = 4;
constexpr unsigned half_rows = turns * width * 192u;
constexpr unsigned clocks = 1024;
constexpr unsigned retire = clocks / 2;
constexpr unsigned band_bytes = width * 192u * 4096u;
constexpr unsigned prefix_bytes = half_rows * 4096u;
static_assert(kActRows == 768u && kRows == 2u * half_rows);
static_assert(half_rows % 128u == 0u && turns < retire);
static_assert(bands >= 2 && bands * band_bytes + clocks * 4 <= prefix_bytes);

#ifdef __CUDACC__
#define HALF_HD __host__ __device__ __forceinline__
#else
#define HALF_HD inline
#endif
struct Plan {
    unsigned local, column, xm, wm, offset, length;
    bool produced, rolling;
};
// There are 64 readers of the rolling half, then 32+12
// readers of the prefix and four producers. The middle and
// side grids cover the remaining twenty prefix positions.
template<int Size>
HALF_HD constexpr Plan plan(unsigned physical, unsigned order) {
    if constexpr (Size == 16) {
        const unsigned logical = main_row_id(physical, order);
        const unsigned rank = logical & 15u;
        if (logical < 96u) {
            unsigned r = rank % 4u, c = rank / 4u;
            return {r, (logical / 4u) % 16u, 0x1111u << r, 15u << (4u * c),
                    r * 16384u, 16384u, false, logical < 64u};
        }
        if (rank >= 12u) return {0, 0, 0, 0, 0, 0, true, false};
        // Three readers share a column. The two W planes
        // are contiguous in the packed matrix and in shared.
        const unsigned r = rank % 3u, c = rank / 3u;
        return {r, 8u + c, 0x249u << r, 7u << (3u * c),
                r * 21760u, 21760u + 256u * (r == 2u), false, false};
    } else if constexpr (Size == 8) {
        const unsigned r = physical % 4u, c = physical / 4u;
        return {r, 12u + c, 0x11u << r, 15u << (4u * c),
                r * 16384u, 16384u, false, false};
    } else {
        static_assert(Size == 2);
        const unsigned b = physical / 2u, r = physical & 1u;
        return {b < 4u ? b : 3u, b < 4u ? 14u + r : physical,
                3u, 1u << r, 0u, 65536u, false, false};
    }
}
HALF_HD constexpr unsigned output_tile(Plan p, unsigned turn) {
    return (p.rolling ? turns * width : 0u) + width * turn + p.local;
}
HALF_HD constexpr unsigned input_turn(Plan p, unsigned turn) {
    return p.rolling ? turn % bands : turn;
}
HALF_HD constexpr unsigned source_row(unsigned x0, unsigned pair, unsigned t) {
    return x0 + half_rows + (t / 3u) * 768u + pair * 384u + (t % 3u) * 128u;
}
HALF_HD constexpr unsigned ring_row(unsigned pair, unsigned t) {
    return ((t / 3u) % bands) * 768u + pair * 384u + (t % 3u) * 128u;
}
#undef HALF_HD
} // namespace half_input
