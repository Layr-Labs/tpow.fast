#pragma once

#if TPOW_EMBED_V4
// During initialization, compare all 35 (4, 3) physical cluster partitions
// using the exact 3-stream admission order of unfused four_tile:
//   S.stream   : 112 CTAs = 7 x (4x4) clusters (scan_main_unfused)
//   S.side_mid :   8 CTAs = 1 x (2x4) cluster  (scan_mid_unfused)
//   S.side     :  12 CTAs = 6 x (1x2) clusters (scan_side_unfused)
// Groups 0..3 read 16 MiB array `a`; groups 4..6 + mid + side read 16 MiB array `b`.
// On the true physical uGPU split, each 30 MiB uGPU L2 caches only its own 16 MiB array.
template<int Kind>
__device__ __forceinline__ void scan_weights_unfused(const int8_t* a, const int8_t* b,
                                                     unsigned order, uint32_t* out) {
    const unsigned group = (Kind == 0) ? ((order >> (4 * (blockIdx.x >> 4))) & 7u) : 7u;
    const unsigned slice = (Kind == 0) ? (blockIdx.x & 15u)
                         : ((Kind == 1) ? (blockIdx.x & 7u) : (4u + (blockIdx.x % 12u)));
    auto* p = reinterpret_cast<const uint4*>((group >= 4u ? b : a) + (size_t(slice) << 20));
    uint4 sum{};
    for (unsigned j = 0; j < 8; ++j) {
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
    const unsigned gbid = blockIdx.x + (Kind == 1 ? 112u : (Kind == 2 ? 120u : 0u));
    out[gbid * 384u + threadIdx.x] = sum.x ^ sum.y ^ sum.z ^ sum.w;
}

__global__ __launch_bounds__(384, 1) __cluster_dims__(16, 1, 1)
void scan_main_unfused(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights_unfused<0>(a, b, order, out);
}

__global__ __launch_bounds__(384, 1) __cluster_dims__(8, 1, 1)
void scan_mid_unfused(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights_unfused<1>(a, b, order, out);
}

__global__ __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
void scan_side_unfused(const int8_t* a, const int8_t* b, unsigned order, uint32_t* out) {
    scan_weights_unfused<2>(a, b, order, out);
}

int choose_strips_unfused() {
    if (!S.use_cluster16 || !kFourRows) return 0;
    // Choose three of the seven clusters for groups 4, 5 and 6.
    // Assign the other four to groups 0 through 3 in increasing order.
    constexpr unsigned orders[] = {
        0x6543210u, 0x3210654u, 0x3216054u, 0x3216504u, 0x3216540u, 0x3261054u, 0x3261504u,
        0x3261540u, 0x3265104u, 0x3265140u, 0x3265410u, 0x3621054u, 0x3621504u, 0x3621540u,
        0x3625104u, 0x3625140u, 0x3625410u, 0x3652104u, 0x3652140u, 0x3652410u, 0x3654210u,
        0x6321054u, 0x6321504u, 0x6321540u, 0x6325104u, 0x6325140u, 0x6325410u, 0x6352104u,
        0x6352140u, 0x6352410u, 0x6354210u, 0x6532104u, 0x6532140u, 0x6532410u, 0x6534210u
    };
    constexpr int n = sizeof(orders) / sizeof(orders[0]);
    static_assert(n == 35);
    CK(cudaFuncSetAttribute(scan_main_unfused, cudaFuncAttributeNonPortableClusterSizeAllowed, 1));
    CK(cudaFuncSetAttribute(scan_main_unfused, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(scan_mid_unfused, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(scan_side_unfused, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    cudaLaunchAttribute attr_main{};
    attr_main.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr_main.val.launchCompletionEvent.event = S.launched;
    cudaLaunchConfig_t cfg_main{};
    cfg_main.gridDim = kMainBlocks;
    cfg_main.blockDim = 384;
    cfg_main.dynamicSmemBytes = kSmem;
    cfg_main.stream = S.stream;
    cfg_main.attrs = &attr_main;
    cfg_main.numAttrs = 1;

    cudaLaunchAttribute attr_mid{};
    attr_mid.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr_mid.val.launchCompletionEvent.event = S.mid_launched;
    cudaLaunchConfig_t cfg_mid{};
    cfg_mid.gridDim = kMidBlocks;
    cfg_mid.blockDim = 384;
    cfg_mid.dynamicSmemBytes = kSmem;
    cfg_mid.stream = S.side_mid;
    cfg_mid.attrs = &attr_mid;
    cfg_mid.numAttrs = 1;

    auto* scratch = reinterpret_cast<uint32_t*>(S.act_pool);
    constexpr int reps = 5;
    float times[n][reps]{};
    cudaEvent_t start[n], stop[n];
    for (int i = 0; i < n; ++i) {
        CK(cudaEventCreate(&start[i]));
        CK(cudaEventCreate(&stop[i]));
    }
    // Discard the first pass, rotate the starting point on each pass,
    // and compare the five-sample medians.
    for (int r = 0; r <= reps; ++r) {
        for (int j = 0; j < n; ++j) {
            const int i = (j * 17 + r * 9) % n;
            CK(cudaEventRecord(start[i], S.stream));
            CK(cudaLaunchKernelEx(&cfg_main, scan_main_unfused, S.layers[1].w, S.layers[2].w, orders[i], scratch));
            CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
            CK(cudaLaunchKernelEx(&cfg_mid, scan_mid_unfused, S.layers[1].w, S.layers[2].w, orders[i], scratch));
            CK(cudaEventRecord(S.mid_done, S.side_mid));
            CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
            scan_side_unfused<<<kSideBlocks, 384, kSmem, S.side>>>(S.layers[1].w, S.layers[2].w, orders[i], scratch);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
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
