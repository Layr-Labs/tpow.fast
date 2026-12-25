#pragma once

#include <cuda_runtime.h>

// Older ptxas accepts global-to-shared bulk copies with the cluster
// destination. Use the same local shared addresses as the SM90 CuTe
// loads. There is no multicast mask on these instructions.
#if __CUDACC_VER_MAJOR__ >= 13
#define TPOW_LOCAL_SHARED "shared::cta"
#else
#define TPOW_LOCAL_SHARED "shared::cluster"
#endif

// CUDA 12.4 has the runtime-version lookup only. The VMM and tensor map
// entry points used here have the same signatures in those headers.
inline cudaError_t tpow_driver_entry(const char* name, void** fn,
                                     cudaDriverEntryPointQueryResult* status) {
#if CUDART_VERSION >= 12080
    return cudaGetDriverEntryPointByVersion(name, fn, 12000, cudaEnableDefault, status);
#else
    return cudaGetDriverEntryPoint(name, fn, cudaEnableDefault, status);
#endif
}
