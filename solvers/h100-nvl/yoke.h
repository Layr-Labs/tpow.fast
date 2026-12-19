#pragma once
#include <stdint.h>

// Decode the existing GPU bias format only in CTAs owning a fixed
// column. Feed both halves of each m16n8 output group from one vector.
namespace yoke {
#ifdef __CUDACC__
#define YOKE_HD __host__ __device__
#else
#define YOKE_HD
#endif
YOKE_HD constexpr unsigned start(unsigned pair, unsigned lane) {
    return 16 * pair + 4 * (lane & 3);
}
// A model bias arrives as (b - origin) * multiplier in uint32.
// Invert the fixed-point scale once, not in the repeated tile loop.
YOKE_HD constexpr uint32_t seed(uint32_t packed, uint32_t origin) {
    constexpr uint32_t undo = 0xe8b2f51u;
    static_assert(undo * 0x9e3779b1u == 1u);
    return packed * undo + origin;
}
#undef YOKE_HD
}
