#pragma once
#include <stdint.h>

// Ballastbank. Encode partial L5 products in a bounded positive domain
// through the reduction traffic. Do not allow the upper
// bits of h or the partials being added in L2 to be sign extensions.
// The final bias is charged for all 16 independently seeded slices.
namespace ballast {
constexpr uint32_t product_max=128*128;
constexpr uint32_t slices=4096/256;
// Put the low end of each K=256 partial at least half a worst-case
// product above zero, even for the most negative possible slice.
constexpr uint32_t slice_origin=3*(256*product_max)/2;
// L1..L4 keep the Wharf encoding: a power-of-two aligned seed
// produced *more* K32 transitions in full-vector host evaluation.
constexpr uint32_t hidden_origin=1376256;
constexpr uint32_t projection_origin=slices*slice_origin;
static_assert(slice_origin>256*product_max);
static_assert(projection_origin+4096*product_max<0x80000000u);
static_assert(hidden_origin+4096*product_max<0x80000000u);
#ifdef __CUDACC__
__host__ __device__
#endif
constexpr uint32_t debt(unsigned layer) {
    return layer==0 ? 0 : layer==5 ? projection_origin : hidden_origin;
}
}
