#pragma once
#include <cuda_runtime.h>
#include <stdint.h>

namespace tpow_layout {

// 4-bit hex nibbles 0..6 mapping physical 2x8 cluster c (0..6) -> logical group (0..6).
// Groups 0..3 (Bands 0..1) co-locate on uGPU 0 (72 SMs, 30 MiB L2);
// Groups 4..6 (Band 2 + Band 3 cols 0..7) co-locate with 2x4 mid (Band 3 cols 8..11) on uGPU 1 (60 SMs, 30 MiB L2).
constexpr uint32_t kDefaultStripOrder = 0x6543210u;

template <int Cluster, int Kind>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(Cluster, 1, 1)
ugpu_probe_kernel(const uint4* __restrict__ a, const uint4* __restrict__ b,
                  uint32_t* __restrict__ out, uint32_t order, int smem_mark) {
    extern __shared__ uint32_t smem[];
    if (threadIdx.x == 0 && smem_mark < 0) smem[0] = order;
    // Kind == 2 (1x2 side, 12 CTAs) occupies the 6 spare 2-SM TPCs so CWD places 7x16 + 1x8
    // identically to hidden without scanning `b` into uGPU 0's 30 MiB L2.
    if constexpr (Kind == 2) {
        if (smem_mark < 0 && threadIdx.x == 0) out[blockIdx.x] = order;
        return;
    }
    const unsigned group = (Kind == 0) ? ((order >> ((blockIdx.x >> 2) & 0x1cu)) & 7u) : 6u;
    const uint4* base = (group < 4u) ? a : b;
    const size_t off = (Kind == 0)
        ? ((size_t(group & 3u) << 18) + (size_t(blockIdx.x & 15u) << 14)) // 4 groups x 16 CTAs x 256 KiB = 16 MiB
        : (size_t(blockIdx.x & 7u) << 16);                                 // mid: 8 CTAs x 1 MiB = 8 MiB in `b`
    const uint4* p = base + off;
    uint32_t acc = 0u;
    #pragma unroll 4
    for (int i = int(threadIdx.x); i < 16384; i += 384 * 2) {
        const uint4 v = p[i];
        acc ^= v.x ^ v.z;
    }
    if (acc == 0xffffffffu) out[blockIdx.x] = acc;
}

inline uint32_t choose_strips(void* scratch_32m, uint32_t* scratch_out, size_t smem_bytes,
                              cudaStream_t s_main, cudaStream_t s_mid, cudaStream_t s_side) {
    if (!scratch_32m || !scratch_out) return kDefaultStripOrder;
    if (cudaFuncSetAttribute(ugpu_probe_kernel<16, 0>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_probe_kernel<16, 0>, cudaFuncAttributeMaxDynamicSharedMemorySize, int(smem_bytes)) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_probe_kernel<8,  1>, cudaFuncAttributeMaxDynamicSharedMemorySize, int(smem_bytes)) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_probe_kernel<2,  2>, cudaFuncAttributeMaxDynamicSharedMemorySize, int(smem_bytes)) != cudaSuccess) {
        (void)cudaGetLastError();
        return kDefaultStripOrder;
    }

    uint32_t orders[35];
    int n_orders = 0;
    for (unsigned mask = 0u; mask < (1u << 7); ++mask) {
        if (__builtin_popcount(mask) != 4) continue;
        unsigned lo = 0u, hi = 4u;
        uint32_t code = 0u;
        for (unsigned c = 0u; c < 7u; ++c) {
            const uint32_t g = ((mask >> c) & 1u) ? lo++ : hi++;
            code |= (g << (4u * c));
        }
        orders[n_orders++] = code;
    }

    cudaEvent_t go = nullptr, done_mid = nullptr, done_side = nullptr, t0 = nullptr, t1 = nullptr;
    if (cudaEventCreateWithFlags(&go, cudaEventDisableTiming) != cudaSuccess ||
        cudaEventCreateWithFlags(&done_mid, cudaEventDisableTiming) != cudaSuccess ||
        cudaEventCreateWithFlags(&done_side, cudaEventDisableTiming) != cudaSuccess ||
        cudaEventCreate(&t0) != cudaSuccess ||
        cudaEventCreate(&t1) != cudaSuccess) {
        if (go) cudaEventDestroy(go);
        if (done_mid) cudaEventDestroy(done_mid);
        if (done_side) cudaEventDestroy(done_side);
        if (t0) cudaEventDestroy(t0);
        if (t1) cudaEventDestroy(t1);
        (void)cudaGetLastError();
        return kDefaultStripOrder;
    }

    const auto* a = static_cast<const uint4*>(scratch_32m);
    const auto* b = a + (16ull << 16); // +16 MiB

    auto run_order = [&](uint32_t order, int reps, float* ms_out) -> bool {
        if (cudaEventRecord(t0, s_main) != cudaSuccess) return false;
        for (int r = 0; r < reps; ++r) {
            if (cudaEventRecord(go, s_main) != cudaSuccess ||
                cudaStreamWaitEvent(s_mid, go, 0) != cudaSuccess ||
                cudaStreamWaitEvent(s_side, go, 0) != cudaSuccess) return false;
            ugpu_probe_kernel<16, 0><<<112, 384, smem_bytes, s_main>>>(a, b, scratch_out, order, 0);
            ugpu_probe_kernel<8,  1><<<8,   384, smem_bytes, s_mid >>>(a, b, scratch_out + 112, order, 0);
            ugpu_probe_kernel<2,  2><<<12,  384, smem_bytes, s_side>>>(a, b, scratch_out + 120, order, 0);
            if (cudaEventRecord(done_mid, s_mid) != cudaSuccess ||
                cudaEventRecord(done_side, s_side) != cudaSuccess ||
                cudaStreamWaitEvent(s_main, done_mid, 0) != cudaSuccess ||
                cudaStreamWaitEvent(s_main, done_side, 0) != cudaSuccess) return false;
        }
        if (cudaEventRecord(t1, s_main) != cudaSuccess ||
            cudaEventSynchronize(t1) != cudaSuccess) return false;
        if (ms_out) cudaEventElapsedTime(ms_out, t0, t1);
        return cudaGetLastError() == cudaSuccess;
    };

    uint32_t best = kDefaultStripOrder;
    float best_ms = 1e30f;
    if (run_order(orders[0], 4, nullptr)) {
        for (int i = 0; i < n_orders; ++i) {
            float ms = 0.0f;
            if (!run_order(orders[i], 16, &ms)) { best = kDefaultStripOrder; break; }
            if (ms < best_ms) { best_ms = ms; best = orders[i]; }
        }
    } else {
        (void)cudaGetLastError();
    }

    cudaEventDestroy(go);
    cudaEventDestroy(done_mid);
    cudaEventDestroy(done_side);
    cudaEventDestroy(t0);
    cudaEventDestroy(t1);
    return best;
}

} // namespace tpow_layout
