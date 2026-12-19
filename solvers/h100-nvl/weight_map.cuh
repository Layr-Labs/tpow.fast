#pragma once
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cstdio>

namespace tpow {
// Both the embedding and side grids load dense byte boxes with unit steps.
template<unsigned Rank>
inline int make_weight_map(CUtensorMap* out, const void* ptr,
                           const cuuint64_t (&shape)[Rank], const cuuint32_t (&box)[Rank],
                           CUtensorMapSwizzle swizzle) {
    static_assert(Rank == 2 || Rank == 3);
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    cudaError_t err = cudaGetDriverEntryPointByVersion(
        "cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status);
    if (err != cudaSuccess || !fn || status != cudaDriverEntryPointSuccess) {
        std::fprintf(stderr, "make_weight_map: cuTensorMapEncodeTiled v12000 unavailable (%s)\n",
                     cudaGetErrorString(err));
        return -1;
    }
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t strides[Rank-1] = {shape[0]};
    if constexpr (Rank == 3) strides[1] = shape[0] * shape[1];
    const cuuint32_t steps[3] = {1, 1, 1};
    const CUresult r = encode(
        out, CU_TENSOR_MAP_DATA_TYPE_UINT8, Rank, const_cast<void*>(ptr),
        shape, strides, box, steps, CU_TENSOR_MAP_INTERLEAVE_NONE, swizzle,
        CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "make_weight_map: cuTensorMapEncodeTiled failed (%d)\n", int(r));
        return -1;
    }
    return 0;
}
} // namespace tpow
