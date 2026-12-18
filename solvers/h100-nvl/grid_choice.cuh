// Modified from #208 on 2026-12-18 for paired slot-release trials.
#pragma once
// The two grids use identical model and output layouts. Compare every reduced
// L5 word, before requantization, against the baseline's first dummy grid.
__global__ void compare_partials(const uint4* base, const uint4* test, unsigned vectors, unsigned* error) {
    unsigned i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < vectors) {
        uint4 a=base[i], b=test[i];
        if ((a.x^b.x)|(a.y^b.y)|(a.z^b.z)|(a.w^b.w)) atomicOr(error,1u);
    }
}

template<bool Head>
bool admits_split() {
    auto kernel = hidden<true,2,8,Head,true>;
    if (cudaFuncSetAttribute(hidden<true,2,4,Head,true>,cudaFuncAttributeMaxDynamicSharedMemorySize,kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(hidden<true,kSideM,kSideN,Head,true>,cudaFuncAttributeMaxDynamicSharedMemorySize,kSmem) != cudaSuccess)
        return false;
    if (cudaFuncSetAttribute(kernel, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
        return false;
    cudaLaunchAttribute dim{};
    dim.id = cudaLaunchAttributeClusterDimension;
    dim.val.clusterDim = {16,1,1};
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.attrs = &dim;
    cfg.numAttrs = 1;
    int resident=0;
    return cudaOccupancyMaxActiveClusters(&resident,kernel,&cfg)==cudaSuccess &&
           resident >= int(kMainBlocks/16);
}

// Dummy data only. The first bundle remains intact for the reference digest
// and AMX check. The second buffer is cleared again by every real preparation.
int select_grid() {
    static_assert(kBundle>=2 && kBuffers==2 && TPOW_SIDE_TOPO==2);
    S.use_split = false;
    if (!S.use_cluster16) return 0;
    if (!admits_split<false>() || !admits_split<true>()) {
        (void)cudaGetLastError();
        return 0;
    }
    constexpr unsigned words = (kRows/16)*512;
    constexpr unsigned vectors = words/4;
    unsigned* error = S.part[1]+words;
    digest_plan::Timers time;
    CK(cudaEventCreate(&time.a));
    CK(cudaEventCreate(&time.b));
    float ms[2][4] = {};
    // Warm both and then bracket in forward and reverse order twice.
    for (int pass=-1;pass<4;++pass) {
        for (int j=0;j<2;++j) {
            const int policy=j ^ (pass>0 && (pass&1));
            S.use_split = policy!=0;
            CK(cudaMemsetAsync(S.part[1],0,size_t(words+1)*4,S.stream));
            CK(cudaEventRecord(time.a,S.stream));
            if (run_grid(1,0,false)) return -1;
            CK(cudaEventRecord(time.b,S.stream));
            compare_partials<<<(vectors+255)/256,256,0,S.stream>>>(
                reinterpret_cast<const uint4*>(S.part[0]),reinterpret_cast<const uint4*>(S.part[1]),vectors,error);
            CK(cudaGetLastError());
            unsigned mismatch=0;
            CK(cudaMemcpyAsync(&mismatch,error,sizeof(mismatch),cudaMemcpyDeviceToHost,S.stream));
            CK(cudaStreamSynchronize(S.stream));
            S.use_split=false;
            if (mismatch) return policy==0 ? -1 : 0;
            if (pass>=0) CK(cudaEventElapsedTime(&ms[policy][pass],time.a,time.b));
        }
    }
    // Require two independent wins over the measured control. The portable
    // path and every short grid retain their original two-row topology.
    S.use_split=grid_policy::prefer_split(ms);
#ifdef TPOW_DEV_PAIR_DIAGNOSTICS
    // Optional local build only. A row is the full joined grid on dummy data.
    for (int k=0;k<4;++k)
        std::fprintf(stderr,"return_ab,%d,%.7f,%.7f,%d\n",k,ms[0][k],ms[1][k],int(S.use_split));
#endif
    return 0;
}
