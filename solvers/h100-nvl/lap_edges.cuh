#pragma once
// Edges of the K order that the assignment passes of parc4_perm.cuh score. No CUDA types: host checks can
// include this file directly and verify it against the visits of schedule.cuh.
#ifndef TPOW_K_STEP_ORDER
#define TPOW_K_STEP_ORDER 1 // 1: the assignment also scores the K+32 seams between groups of 512 channels; 0: skip them
#endif
static_assert(0 <= TPOW_K_STEP_ORDER && TPOW_K_STEP_ORDER <= 1);
#ifdef __CUDACC__
#define LAP_HD __host__ __device__
#else
#define LAP_HD
#endif

namespace tpow_parc4 {
struct LapNear { unsigned left, right, same, other; bool valid; };
// The edges of joint_cost. The K+32 wire joins q^1 and q+/-15, or q+/-49 between the reversed panels of W4.
LAP_HD constexpr LapNear lap_near(unsigned q, bool reverse) {
    const bool internal = (((q >> 4) ^ q) & 1u) != 0u;
    const unsigned delta = (!internal && reverse) ? 0u - 49u : 15u;
    return {(q & ~63u) | ((q + 62u) & 63u), (q & ~63u) | ((q + 2u) & 63u), q ^ 1u,
            ((q & 1u) ? q + delta : q - delta) & 1023u,
            internal || ((q >> 5) & 3u) != (((q & 1u) ^ unsigned(reverse)) ? 3u : 0u)};
}
// Where lap_near is not valid, q lies in the first or the last 32 bytes of a group of 512 channels (two K steps).
// transfer<> visits the groups in ascending order on one visit and in descending order on the next, always from the
// first to the last bytes of a group. So every such quad has two neighbors, each on half of the visits: the facing end
// of the group above (up) and of the group below. At a turn a group follows itself.
LAP_HD constexpr unsigned lap_seam(unsigned q, bool reverse, bool up) {
    const unsigned g = q >> 7;
    const unsigned h = up ? (g < 7u ? g + 1u : 7u) : (g > 0u ? g - 1u : 0u);
    return (h << 7) | ((((q & 1u) != 0u) != reverse) ? 0u : 96u) | (q & 14u) | ((q & 1u) ? 0u : 17u);
}
LAP_HD constexpr unsigned lap_quad_color(unsigned q) { return (q ^ (q >> 1)) & 1u; }
} // namespace tpow_parc4
#undef LAP_HD
