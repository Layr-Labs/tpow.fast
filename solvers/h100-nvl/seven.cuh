#pragma once
#include "schedule.cuh"

// A 7 by 16 rectangle split into seven physical clusters of 16.
// The first three are squares. Each remaining cluster covers
// five columns. Every column has four readers in one cluster
// and three in its other cluster. Each activation slice and
// each weight slice have matching recipient masks in the table.
namespace seven {
using namespace tpow_schedule;
static_assert(kMainBlocks == 112 && kTilesPerBlock == 128 && kActRows == 768);
constexpr unsigned turns = 2 * kTilesPerBlock;
constexpr unsigned side_blocks = 20;
constexpr unsigned regular_rows = kTilesPerBlock * 8;
constexpr unsigned spacing = 32;
constexpr unsigned words = 7u * turns * spacing;
static_assert(kRows == 192u * (8u * kTilesPerBlock + kTilesPerBlock / 4u));
static_assert(kXStep == 88u * 1024u && kActStride == 96u * 1024u);
static_assert(kXBytes == 24u * 1024u && kWBytes == 32u * 1024u);
static_assert(uint64_t(kRows) * 4096u < (1ull << 32));

struct Layout {
    unsigned local, col;          // row in the rectangle, persistent column
    unsigned xsrc, xdst, xlen;    // one contiguous slice of either X plane
    unsigned woff, wlen;          // one slice within the adjacent W planes
    unsigned xm, wm;              // physical CTA masks
};

#ifdef __CUDACC__
#define SEVEN_HD __host__ __device__ __forceinline__
static __device__ __constant__ Layout routes[kMainBlocks] = {
#else
#define SEVEN_HD inline
inline constexpr Layout routes[kMainBlocks] = {
#endif
    // Cluster 0
    {0,  0,      0,     0, 12288,     0, 16384, 0x1111u, 0x000fu},
    {1,  0,      0,     0, 12288, 16384, 16384, 0x2222u, 0x000fu},
    {2,  0,      0,     0, 12288, 32768, 16384, 0x4444u, 0x000fu},
    {3,  0,      0,     0, 12288, 49152, 16384, 0x8888u, 0x000fu},
    {0,  1,  98304, 90112, 12288,     0, 16384, 0x1111u, 0x00f0u},
    {1,  1,  98304, 90112, 12288, 16384, 16384, 0x2222u, 0x00f0u},
    {2,  1,  98304, 90112, 12288, 32768, 16384, 0x4444u, 0x00f0u},
    {3,  1,  98304, 90112, 12288, 49152, 16384, 0x8888u, 0x00f0u},
    {0,  2,  12288, 12288, 12288,     0, 16384, 0x1111u, 0x0f00u},
    {1,  2,  12288, 12288, 12288, 16384, 16384, 0x2222u, 0x0f00u},
    {2,  2,  12288, 12288, 12288, 32768, 16384, 0x4444u, 0x0f00u},
    {3,  2,  12288, 12288, 12288, 49152, 16384, 0x8888u, 0x0f00u},
    {0,  3, 110592, 102400, 12288,     0, 16384, 0x1111u, 0xf000u},
    {1,  3, 110592, 102400, 12288, 16384, 16384, 0x2222u, 0xf000u},
    {2,  3, 110592, 102400, 12288, 32768, 16384, 0x4444u, 0xf000u},
    {3,  3, 110592, 102400, 12288, 49152, 16384, 0x8888u, 0xf000u},
    // Cluster 1
    {0,  4,      0,     0, 12288,     0, 16384, 0x1111u, 0x000fu},
    {1,  4,      0,     0, 12288, 16384, 16384, 0x2222u, 0x000fu},
    {4,  4,      0,     0, 12288, 32768, 16384, 0x4444u, 0x000fu},
    {5,  4,      0,     0, 12288, 49152, 16384, 0x8888u, 0x000fu},
    {0,  5,  98304, 90112, 12288,     0, 16384, 0x1111u, 0x00f0u},
    {1,  5,  98304, 90112, 12288, 16384, 16384, 0x2222u, 0x00f0u},
    {4,  5,  98304, 90112, 12288, 32768, 16384, 0x4444u, 0x00f0u},
    {5,  5,  98304, 90112, 12288, 49152, 16384, 0x8888u, 0x00f0u},
    {0,  6,  12288, 12288, 12288,     0, 16384, 0x1111u, 0x0f00u},
    {1,  6,  12288, 12288, 12288, 16384, 16384, 0x2222u, 0x0f00u},
    {4,  6,  12288, 12288, 12288, 32768, 16384, 0x4444u, 0x0f00u},
    {5,  6,  12288, 12288, 12288, 49152, 16384, 0x8888u, 0x0f00u},
    {0,  7, 110592, 102400, 12288,     0, 16384, 0x1111u, 0xf000u},
    {1,  7, 110592, 102400, 12288, 16384, 16384, 0x2222u, 0xf000u},
    {4,  7, 110592, 102400, 12288, 32768, 16384, 0x4444u, 0xf000u},
    {5,  7, 110592, 102400, 12288, 49152, 16384, 0x8888u, 0xf000u},
    // Cluster 2
    {0,  8,      0,     0, 12288,     0, 16384, 0x1111u, 0x000fu},
    {2,  8,      0,     0, 12288, 16384, 16384, 0x2222u, 0x000fu},
    {4,  8,      0,     0, 12288, 32768, 16384, 0x4444u, 0x000fu},
    {5,  8,      0,     0, 12288, 49152, 16384, 0x8888u, 0x000fu},
    {0,  9,  98304, 90112, 12288,     0, 16384, 0x1111u, 0x00f0u},
    {2,  9,  98304, 90112, 12288, 16384, 16384, 0x2222u, 0x00f0u},
    {4,  9,  98304, 90112, 12288, 32768, 16384, 0x4444u, 0x00f0u},
    {5,  9,  98304, 90112, 12288, 49152, 16384, 0x8888u, 0x00f0u},
    {0, 10,  12288, 12288, 12288,     0, 16384, 0x1111u, 0x0f00u},
    {2, 10,  12288, 12288, 12288, 16384, 16384, 0x2222u, 0x0f00u},
    {4, 10,  12288, 12288, 12288, 32768, 16384, 0x4444u, 0x0f00u},
    {5, 10,  12288, 12288, 12288, 49152, 16384, 0x8888u, 0x0f00u},
    {0, 11, 110592, 102400, 12288,     0, 16384, 0x1111u, 0xf000u},
    {2, 11, 110592, 102400, 12288, 16384, 16384, 0x2222u, 0xf000u},
    {4, 11, 110592, 102400, 12288, 32768, 16384, 0x4444u, 0xf000u},
    {5, 11, 110592, 102400, 12288, 49152, 16384, 0x8888u, 0xf000u},
    // Cluster 3
    {4,  0,      0,     0, 12288,     0, 20480, 0x4449u, 0x0007u},
    {5,  0,      0,     0,  8192, 20480, 24576, 0x8892u, 0x0007u},
    {6,  0,      0,     0, 12288, 45056, 20480, 0x1124u, 0x0007u},
    {4,  1,  12288, 12288,  8192,     0, 24576, 0x4449u, 0x0038u},
    {5,  1,  98304, 90112, 12288, 24576, 20480, 0x8892u, 0x0038u},
    {6,  1,  12288, 12288, 12288, 45056, 20480, 0x1124u, 0x0038u},
    {4,  2,  98304, 90112, 12288,     0, 20480, 0x4449u, 0x01c0u},
    {5,  2, 110592, 102400, 12288, 20480, 20480, 0x8892u, 0x01c0u},
    {6,  2,  98304, 90112,  8192, 40960, 24576, 0x1124u, 0x01c0u},
    {0, 12,      0,     0, 24576,     0,  8192, 0x2200u, 0x1e00u},
    {4, 12, 110592, 102400, 12288,  8192, 20480, 0x4449u, 0x1e00u},
    {5, 12,   8192,  8192, 12288, 28672, 20480, 0x8892u, 0x1e00u},
    {6, 12, 106496, 98304, 16384, 49152, 16384, 0x1124u, 0x1e00u},
    {0, 14,  98304, 90112, 24576,     0,  8192, 0x2200u, 0xe000u},
    {4, 14,  20480, 20480,  4096,  8192, 28672, 0x4449u, 0xe000u},
    {5, 14,  20480, 20480,  4096, 36864, 28672, 0x8892u, 0xe000u},
    // Cluster 4
    {4,  3,      0,     0, 12288,     0, 23552, 0x4801u, 0x0007u},
    {5,  3,      0,     0, 16384, 23552, 19456, 0x9002u, 0x0007u},
    {6,  3,      0,     0, 13312, 43008, 22528, 0x0124u, 0x0007u},
    {1,  8,      0,     0,  8192,     0, 27648, 0x2248u, 0x0038u},
    {3,  8,      0,     0,  9216, 27648, 26624, 0x0490u, 0x0038u},
    {6,  8,  98304, 90112, 24576, 54272, 11264, 0x0124u, 0x0038u},
    {1,  9,  98304, 90112, 15360,     0, 20480, 0x2248u, 0x01c0u},
    {3,  9,   9216,  9216, 15360, 20480, 20480, 0x0490u, 0x01c0u},
    {6,  9,  13312, 13312, 11264, 40960, 24576, 0x0124u, 0x01c0u},
    {1, 13,   8192,  8192, 16384,     0, 19456, 0x2248u, 0x1e00u},
    {3, 13,  98304, 90112, 24576, 19456, 11264, 0x0490u, 0x1e00u},
    {4, 13,  12288, 12288, 12288, 30720, 23552, 0x4801u, 0x1e00u},
    {5, 13,  98304, 90112, 24576, 54272, 11264, 0x9002u, 0x1e00u},
    {1, 15, 113664, 105472,  9216,     0, 26624, 0x2248u, 0xe000u},
    {4, 15,  98304, 90112, 24576, 26624, 11264, 0x4801u, 0xe000u},
    {5, 15,  16384, 16384,  8192, 37888, 27648, 0x9002u, 0xe000u},
    // Cluster 5
    {2,  4,      0,     0, 12288,     0, 20480, 0x2401u, 0x0007u},
    {3,  4,      0,     0,  8192, 20480, 24576, 0x4892u, 0x0007u},
    {6,  4,      0,     0, 12288, 45056, 20480, 0x8124u, 0x0007u},
    {1, 10,      0,     0, 12288,     0, 20480, 0x1248u, 0x0038u},
    {3, 10,  98304, 90112,  9216, 20480, 23552, 0x4892u, 0x0038u},
    {6, 10,  98304, 90112, 11264, 44032, 21504, 0x8124u, 0x0038u},
    {1, 11,  12288, 12288, 12288,     0, 20480, 0x1248u, 0x01c0u},
    {3, 11,   8192,  8192,  8192, 20480, 24576, 0x4892u, 0x01c0u},
    {6, 11,  12288, 12288, 12288, 45056, 20480, 0x8124u, 0x01c0u},
    {1, 12,  98304, 90112, 12288,     0, 20480, 0x1248u, 0x0e00u},
    {2, 12,  12288, 12288, 12288, 20480, 20480, 0x2401u, 0x0e00u},
    {3, 12,  16384, 16384,  8192, 40960, 24576, 0x4892u, 0x0e00u},
    {1, 14, 110592, 102400, 12288,     0, 20480, 0x1248u, 0xf000u},
    {2, 14,  98304, 90112, 24576, 20480,  8192, 0x2401u, 0xf000u},
    {3, 14, 107520, 99328, 15360, 28672, 17408, 0x4892u, 0xf000u},
    {6, 14, 109568, 101376, 13312, 46080, 19456, 0x8124u, 0xf000u},
    // Cluster 6
    {2,  5,      0,     0, 12288,     0, 20480, 0x2449u, 0x0007u},
    {3,  5,      0,     0, 12288, 20480, 20480, 0x4092u, 0x0007u},
    {6,  5,      0,     0,  8192, 40960, 24576, 0x8924u, 0x0007u},
    {2,  6,  12288, 12288,  8192,     0, 24576, 0x2449u, 0x0038u},
    {3,  6,  98304, 90112, 12288, 24576, 20480, 0x4092u, 0x0038u},
    {6,  6,  98304, 90112, 12288, 45056, 20480, 0x8924u, 0x0038u},
    {2,  7,  98304, 90112,  8192,     0, 24576, 0x2449u, 0x01c0u},
    {3,  7, 110592, 102400, 12288, 24576, 20480, 0x4092u, 0x01c0u},
    {6,  7, 110592, 102400, 12288, 45056, 20480, 0x8924u, 0x01c0u},
    {0, 13,      0,     0, 24576,     0,  8192, 0x1200u, 0x0e00u},
    {2, 13,  20480, 20480,  4096,  8192, 28672, 0x2449u, 0x0e00u},
    {6, 13,   8192,  8192,  4096, 36864, 28672, 0x8924u, 0x0e00u},
    {0, 15,  98304, 90112, 24576,     0,  8192, 0x1200u, 0xf000u},
    {2, 15, 106496, 98304, 16384,  8192, 16384, 0x2449u, 0xf000u},
    {3, 15,  12288, 12288, 12288, 24576, 20480, 0x4092u, 0xf000u},
    {6, 15,  12288, 12288, 12288, 45056, 20480, 0x8924u, 0xf000u},
};

struct Task {
    unsigned row, slot, layer, token;
    SEVEN_HD constexpr unsigned src() const { return layer ? slot : row; }
    SEVEN_HD constexpr unsigned dst() const { return layer ? row : slot; }
};

// Each set of four visits writes two strips to the intermediate,
// then takes them through the second product in the same order.
// Padding each set of seven rows to eight preserves strip alignment.
SEVEN_HD constexpr Task task(unsigned local, unsigned turn) {
    unsigned group = (turn >> 2) * 2u + (turn & 1u);
    return {group * 8u + local, (turn & 1u) * 8u + local,
            (turn / 2u) & 1u, (turn * 7u + local) * spacing};
}

SEVEN_HD constexpr unsigned panel(unsigned step) {
    return 2u * ((step ^ (-((step >> 4) & 1u) & 14u)) & 15u);
}
SEVEN_HD constexpr bool copy_w(unsigned step) {
    // Reuse the last two stages only for another visit in the same layer.
    return (step & 30u) != 16u;
}
SEVEN_HD constexpr unsigned bytes(unsigned step) {
    return 2u * kXBytes + (copy_w(step) ? 2u * kWBytes : 0u) +
           (step == 0 ? 2u * kBiasBytes : 0u);
}

SEVEN_HD constexpr Tile side(unsigned block, unsigned t) {
    // Each eighth row remains independent of the cooperative grid.
    if (block < 16u)
        return {8u * t + 7u, block, 0u, 0u, !t, t != 0u, false, true};
    // Four 32-step sweeps across the last 32 rows.
    const unsigned ph = t >> 5, p = t & 31u;
    return {regular_rows + ((ph & 1u) ? 31u - p : p),
            4u * ph + block - 16u, 0u, ph & 1u,
            !p, p != 0u, p == 0u && t != 0u, true};
}
#undef SEVEN_HD
} // namespace seven
