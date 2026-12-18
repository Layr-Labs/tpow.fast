#pragma once
#include <stdint.h>

namespace path_refine {
constexpr unsigned width = 1024;
constexpr unsigned rounds = 256;

// Reverse [slot, end). Internal costs cancel by symmetry. Include the
// length-one reversal as a zero-cost candidate and reject tied moves.
#ifdef __CUDACC__
__host__ __device__ __forceinline__
#else
inline
#endif
uint32_t key(const uint8_t* d, const uint16_t* path, unsigned end, unsigned slot) {
    unsigned a = path[slot - 1], b = path[slot];
    unsigned c = path[end - 1], e = path[end];
    int delta = int(d[c * width + a]) + int(d[e * width + b])
              - int(d[a * width + b]) - int(d[c * width + e]);
    return (uint32_t(delta + 510) << 10) | slot;
}

#ifdef __CUDACC__
// Each CTA owns one 1024-channel group. Keep the path in shared memory.
__global__ void refine(const uint8_t* dist, uint16_t* perm) {
    __shared__ uint16_t paths[2][width];
    __shared__ uint32_t winners[8];
    const unsigned tid = threadIdx.x;
    const unsigned base = blockIdx.x * width;
    const uint8_t* d = dist + base * width;
    uint16_t* p = perm + base;
    for (unsigned i = tid; i < width; i += 256) paths[0][i] = p[i] & 1023u;
    __syncthreads();
    #pragma unroll 1
    for (unsigned n = 0; n < rounds; ++n) {
        const auto* src = paths[n & 1];
        auto* dst = paths[(n + 1) & 1];
        unsigned end = width - 1 - n;
        uint32_t best = 0xffffffffu;
        for (unsigned slot = tid + 1; slot < end; slot += 256)
            best = min(best, key(d, src, end, slot));
        best = __reduce_min_sync(0xffffffffu, best);
        if ((tid & 31) == 0) winners[tid >> 5] = best;
        __syncthreads();
        uint32_t local = (tid & 31) < 8 ? winners[tid & 7] : 0xffffffffu;
        unsigned choice = __reduce_min_sync(0xffffffffu, local);
        unsigned pos = choice < (510u << 10) ? choice & 1023u : end;
        for (unsigned i = tid; i < width; i += 256)
            dst[i] = src[i >= pos && i < end ? pos + end - 1 - i : i];
        __syncthreads();
    }
    for (unsigned i = tid; i < width; i += 256)
        p[i] = uint16_t((base & 4095u) + paths[rounds & 1][i]);
}
#endif
} // namespace path_refine
