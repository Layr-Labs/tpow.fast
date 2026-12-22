#pragma once
#include <stdint.h>
#ifdef __CUDACC__
#define WP_HD __host__ __device__
#else
#define WP_HD
#endif

namespace weight_panel {
// Zero-based layer in [0,4), strip in [0,16), panel in [0,32).
// The source is already SW32. TMA must leave the byte order alone.
constexpr unsigned layer_bytes = 16u << 20;
// Adapted from 0x471 #1093. Each strip spans eight 4 KiB chunks.
// Address bit 19 is complementary across each layer pair. The fixed
// parity pattern balances both choices in every group of four strips.
// The back pair swaps the L1/L2 roles, placing W4 like W1.
constexpr unsigned rank = 5;
constexpr unsigned dims[] = {128, 128, 4, 4, 256};
constexpr unsigned box[]  = {128, 32, 2, 2, 2};
struct Coord { unsigned y, z, w, v; };
WP_HD constexpr Coord origin(unsigned layer, unsigned strip, unsigned panel) {
    const unsigned bank = ((0x6996u >> strip) ^ layer ^ (layer >> 1)) & 1u;
    return {(strip & 3u) << 5, (strip >> 1) & 2u, (strip >> 2) & 2u,
            ((layer >> 1) << 7) + (panel << 2) + (bank << 1)};
}
WP_HD constexpr unsigned offset(unsigned layer, unsigned strip, unsigned panel, unsigned byte) {
    const Coord t = origin(layer, strip, panel);
    return (byte & 4095u) + (t.y << 7) +
           ((t.z + ((byte >> 12) & 1u)) << 14) +
           ((t.w + ((byte >> 13) & 1u)) << 16) +
           ((t.v + (byte >> 14)) << 18);
}
} // namespace weight_panel
#undef WP_HD
