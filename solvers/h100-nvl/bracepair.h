#pragma once
// Projection at stationary main ranks. Swap the adjacent column bit, not
// the row bit. In each pair only one WG per 64-row band writes to L2.
#ifdef __CUDACC__
#define BRACE_HD __host__ __device__ __forceinline__
#else
#define BRACE_HD inline
#endif
namespace bracepair {
BRACE_HD constexpr unsigned buddy(unsigned rank) { return rank^2u; }
BRACE_HD constexpr bool sender(unsigned rank,unsigned wg) {
    return ((rank>>1)^wg^(rank>>2))&1;
}
BRACE_HD constexpr unsigned slab(unsigned wg) { return 8192*wg; }
}
#undef BRACE_HD
