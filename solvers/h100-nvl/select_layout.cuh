#pragma once

#if TPOW_EMBED_V4
// During initialization, compare all 35 (4, 3) uGPU cluster assignments
// using the exact non-cooperative 3-stream 112 (2x8) + 8 (2x4) + 12 (1x2)
// admission topology of launch_hidden_unfused. Two inner passes (32 MiB/set)
// x 3 timed medians (~6.5 ms total) avoids pre-heating the GPU before Trial 0.
template<int Kind>
__device__ __forceinline__ void scan_weights(const int8_t* a, const int8_t* b,
                                             unsigned order, uint32_t* out) {
    const unsigned group = (Kind == 0) ? ((order >> (4u * (blockIdx.x >> 4))) & 7u) : 7u;
    auto* p = reinterpret_cast<const uint4*>((group >= 4u ? b : a) + ((blockIdx.x & 15u) << 20));
    uint4 sum{};
    for (unsigned j = 0; j < 2u; ++j) {
        #pragma unroll 4
        for (unsigned k = threadIdx.x; k < 65536u; k += 384u) {
            uint4 v;
            asm volatile("ld.global.cg.v4.u32 {%0,%1,%2,%3},[%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p + k) : "memory");
            sum.x += v.x;
            sum.y ^= v.y;
            sum.z += v.z;
            sum.w ^= v.w;
        }
    }
    constexpr unsigned base_blk = (Kind == 0) ? 0u : ((Kind == 1) ? 112u : 120u);
    out[(blockIdx.x + base_blk) * 384u + threadIdx.x] = sum.x ^ sum.y ^ sum.z ^ sum.w;
}

__global__ __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
void scan_main(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights<0>(a, b, order, out);
}

#if TPOW_SIDE_TOPO == 2
__global__ __launch_bounds__(384, 1) __cluster_dims__(8, 1, 1)
void scan_mid(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights<1>(a, b, order, out);
}
#endif

__global__ __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
void scan_side(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights<2>(a, b, order, out);
}

int choose_strips() {
    if (!S.use_cluster16) return 0;
    constexpr unsigned orders[] = {
        0x6543210u, 0x3210654u, 0x3216054u, 0x3216504u, 0x3216540u, 0x3261054u, 0x3261504u,
        0x3261540u, 0x3265104u, 0x3265140u, 0x3265410u, 0x3621054u, 0x3621504u, 0x3621540u,
        0x3625104u, 0x3625140u, 0x3625410u, 0x3652104u, 0x3652140u, 0x3652410u, 0x3654210u,
        0x6321054u, 0x6321504u, 0x6321540u, 0x6325104u, 0x6325140u, 0x6325410u, 0x6352104u,
        0x6352140u, 0x6352410u, 0x6354210u, 0x6532104u, 0x6532140u, 0x6532410u, 0x6534210u
    };
    constexpr int n = sizeof(orders) / sizeof(orders[0]);
    static_assert(n == 35);
    CK(cudaFuncSetAttribute(scan_main, cudaFuncAttributeNonPortableClusterSizeAllowed, 1));
    CK(cudaFuncSetAttribute(scan_main, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#if TPOW_SIDE_TOPO == 2
    CK(cudaFuncSetAttribute(scan_mid, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
#endif
    CK(cudaFuncSetAttribute(scan_side, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    cudaLaunchAttribute a0{};
    a0.id = cudaLaunchAttributeLaunchCompletionEvent;
    a0.val.launchCompletionEvent.event = S.unf_l0;
    cudaLaunchConfig_t cfg0{};
    cfg0.gridDim = kMainBlocks;
    cfg0.blockDim = 384;
    cfg0.dynamicSmemBytes = kSmem;
    cfg0.stream = S.stream;
    cfg0.attrs = &a0;
    cfg0.numAttrs = 1;

#if TPOW_SIDE_TOPO == 2
    cudaLaunchAttribute a1{};
    a1.id = cudaLaunchAttributeLaunchCompletionEvent;
    a1.val.launchCompletionEvent.event = S.unf_l1;
    cudaLaunchConfig_t cfg1{};
    cfg1.gridDim = kMidBlocks;
    cfg1.blockDim = 384;
    cfg1.dynamicSmemBytes = kSmem;
    cfg1.stream = S.side_mid;
    cfg1.attrs = &a1;
    cfg1.numAttrs = 1;
#endif

    auto* scratch = reinterpret_cast<uint32_t*>(S.act[0]);
    constexpr int reps = 3;
    float times[n][reps]{};
    cudaEvent_t start[n], stop[n];
    for (int i = 0; i < n; ++i) {
        CK(cudaEventCreate(&start[i]));
        CK(cudaEventCreate(&stop[i]));
    }
    for (int r = 0; r <= reps; ++r) {
        for (int j = 0; j < n; ++j) {
            const int i = (j * 17 + r * 9) % n;
            CK(cudaEventRecord(start[i], S.stream));
            CK(cudaEventRecord(S.unf_in, S.stream));
#if TPOW_SIDE_TOPO == 2
            CK(cudaStreamWaitEvent(S.side_mid, S.unf_in, 0));
#endif
            CK(cudaStreamWaitEvent(S.side, S.unf_in, 0));
            CK(cudaLaunchKernelEx(&cfg0, scan_main, S.layers[2].w, S.layers[3].w, orders[i], scratch));
#if TPOW_SIDE_TOPO == 2
            CK(cudaStreamWaitEvent(S.side_mid, S.unf_l0, 0));
            CK(cudaLaunchKernelEx(&cfg1, scan_mid, S.layers[2].w, S.layers[3].w, orders[i], scratch));
            CK(cudaEventRecord(S.unf_mid, S.side_mid));
            CK(cudaStreamWaitEvent(S.side, S.unf_l1, 0));
#else
            CK(cudaStreamWaitEvent(S.side, S.unf_l0, 0));
#endif
            scan_side<<<kSideBlocks, 384, kSmem, S.side>>>(S.layers[2].w, S.layers[3].w, orders[i], scratch);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.unf_side, S.side));
#if TPOW_SIDE_TOPO == 2
            CK(cudaStreamWaitEvent(S.stream, S.unf_mid, 0));
#endif
            CK(cudaStreamWaitEvent(S.stream, S.unf_side, 0));
            CK(cudaEventRecord(stop[i], S.stream));
        }
        CK(cudaStreamSynchronize(S.stream));
        if (r > 0) {
            for (int i = 0; i < n; ++i)
                CK(cudaEventElapsedTime(&times[i][r - 1], start[i], stop[i]));
        }
    }
    float best = 1e9f;
    for (int i = 0; i < n; ++i) {
        CK(cudaEventDestroy(start[i]));
        CK(cudaEventDestroy(stop[i]));
        for (int j = 0; j < reps; ++j)
            for (int k = j + 1; k < reps; ++k)
                if (times[i][j] > times[i][k]) std::swap(times[i][j], times[i][k]);
        const float ms = times[i][reps / 2];
        if (ms < best) {
            S.strip_order = orders[i];
            best = ms;
        }
    }
    return 0;
}
#endif
