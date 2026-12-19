#pragma once

#if TPOW_EMBED_V4
// During initialization, compare layouts by reading the two weight
// arrays of the disposable model. A full cluster reads 16 MiB, one
// MiB per block. The independent pairs read the second array. Keep
// the block geometry and shared memory reservation of the products.
// Each block writes just its own reduction to temporary storage.
template<bool Side>
__device__ __forceinline__ void scan_weights(const int8_t* a, const int8_t* b,
                                               unsigned order, uint32_t* out) {
    unsigned group = Side ? 7 : ((order >> (4 * (blockIdx.x >> 4))) & 7);
    auto* p = reinterpret_cast<const uint4*>((group >= 4 ? b : a) + ((blockIdx.x & 15u) << 20));
    uint4 sum{};
    for (unsigned j = 0; j < 6; ++j) {
        #pragma unroll 4
        for (unsigned k = threadIdx.x; k < 65536; k += 384) {
            uint4 v;
            asm volatile("ld.global.cg.v4.u32 {%0,%1,%2,%3},[%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p + k) : "memory");
            sum.x += v.x;
            sum.y ^= v.y;
            sum.z += v.z;
            sum.w ^= v.w;
        }
    }
    out[(blockIdx.x + (Side ? 112 : 0)) * 384 + threadIdx.x] = sum.x ^ sum.y ^ sum.z ^ sum.w;
}

__global__ __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
void scan_main(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights<false>(a, b, order, out);
}

__global__ __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
void scan_side(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights<true>(a, b, order, out);
}

int choose_strips() {
    if (!S.use_feed || !kFourRows) return 0;
    // Choose three of the seven clusters for groups 4, 5 and 6.
    // Assign the other four to groups 0 through 3 in increasing
    // order. Read the digits of each permutation from right to left.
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
    CK(cudaFuncSetAttribute(scan_side, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    cudaLaunchAttribute a[2]{};
    a[0].id = cudaLaunchAttributeCooperative;
    a[0].val.cooperative = 1;
    a[1].id = cudaLaunchAttributeLaunchCompletionEvent;
    a[1].val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = 112;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = a;
    cfg.numAttrs = 2;
    auto* scratch = reinterpret_cast<uint32_t*>(S.act[0]);
    constexpr int reps = 5;
    float times[n][reps]{};
    cudaEvent_t start[n], stop[n];
    for (int i = 0; i < n; ++i) {
        CK(cudaEventCreate(&start[i]));
        CK(cudaEventCreate(&stop[i]));
    }
    // Discard the first pass, rotate the starting point on each
    // pass and compare the five-sample medians.
    for (int r = 0; r <= reps; ++r) {
        for (int j = 0; j < n; ++j) {
            int i = (j * 17 + r * 9) % n;
            CK(cudaEventRecord(start[i], S.stream));
            CK(cudaLaunchKernelEx(&cfg, scan_main, S.layers[2].w, S.layers[3].w, orders[i], scratch));
            CK(cudaStreamWaitEvent(S.side, S.launched, 0));
            scan_side<<<20, 384, kSmem, S.side>>>(S.layers[2].w, S.layers[3].w, orders[i], scratch);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
            CK(cudaEventRecord(stop[i], S.stream));
        }
        CK(cudaStreamSynchronize(S.stream));
        if (r > 0) for (int i = 0; i < n; ++i)
            CK(cudaEventElapsedTime(&times[i][r - 1], start[i], stop[i]));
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
