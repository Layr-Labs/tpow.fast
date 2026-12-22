#pragma once
#include <stdint.h>
#ifdef __CUDACC__
#define WP_HD __host__ __device__
#else
#define WP_HD
#endif

namespace weight_panel {
// Zero-based layer in [0,4), strip in [0,16), panel in [0,32).
// Full 128B-inner-box 3D TMA over contiguous 64 MiB SW32 W1..W4 (live-verified PR #1112):
// SWIZZLE_NONE preserves pre-swizzled SW32 bytes; L2_128B promotes full 128B TMA lines.
constexpr unsigned layer_bytes = 16u << 20;
constexpr unsigned rank = 3;
constexpr unsigned dims[] = {128, 4096, 128};
constexpr unsigned box[]  = {128, 256, 1};
struct Coord { unsigned y, z; };
WP_HD constexpr Coord origin(unsigned layer, unsigned strip, unsigned panel) {
    return {strip << 8, (layer << 5) + panel};
}
} // namespace weight_panel
#undef WP_HD
