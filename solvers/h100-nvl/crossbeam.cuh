#pragma once
#include <stdint.h>

// Crossbeam: carry the signed row moment alongside each quantized X.
// A change of origin on B, not A: no column-dependent correction in the
// network model can compensate for this change. The incoming moment is
// shared by every output column of the row, even across cluster boundaries.
namespace crossbeam {
constexpr uint32_t flip = 0x80808080u;
static_assert(4096*128*128 + 4096*128*255 + (1<<22) < 0x7fffffff);

__device__ __forceinline__ int fold(uint4 v, int sum) {
    int a = __dp4a(int(v.x), 0x01010101, sum);
    int b = __dp4a(int(v.y), 0x01010101, 0);
    a = __dp4a(int(v.z), 0x01010101, a);
    b = __dp4a(int(v.w), 0x01010101, b);
    return a+b;
}

// Four adjacent lanes cover a complete 64-channel slab. Only one lane
// updates the side plane. The stream join publishes all contributions.
__device__ __forceinline__ void publish(int* out, unsigned row, int sum) {
    sum += __shfl_xor_sync(0xffffffff, sum, 1);
    sum += __shfl_xor_sync(0xffffffff, sum, 2);
    if (!(threadIdx.x & 3)) atomicAdd(out+row,sum);
}
}
