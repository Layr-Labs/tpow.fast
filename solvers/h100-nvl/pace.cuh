// Grid zero is re-initialized on every pass. During initialization only,
// spare grid one holds a copy of the reference. Grid two holds a flag.
// The scored batch setup overwrites all scratch used by its valid grids.
constexpr unsigned trial_units=kRows/16;
constexpr unsigned trial_words=trial_units*512;
static_assert(kBundle>=3 && trial_words%1024==0);

__global__ void compare_trial(const uint4* part,unsigned* flag,unsigned mask) {
    unsigned i=blockIdx.x*blockDim.x+threadIdx.x;
    uint4 a=part[i], b=part[i+trial_words/4];
    bool different=(a.x!=b.x || a.y!=b.y || a.z!=b.z || a.w!=b.w);
    if(__any_sync(0xffffffff,different) && threadIdx.x%32==0) atomicOr(flag,mask);
}

int check_trial(unsigned mask) {
    compare_trial<<<trial_words/1024,256,0,S.stream>>>(
        reinterpret_cast<const uint4*>(S.part[0]),S.part[0]+2*trial_words,mask);
    CK(cudaGetLastError());
    return 0;
}

int read_flags(unsigned& result) {
    CK(cudaStreamSynchronize(S.stream));
    CK(cudaMemcpy(&result,S.part[0]+2*trial_words,sizeof(result),cudaMemcpyDeviceToHost));
    return 0;
}

int measure_plans(const SeedWords& sw) {
    // A reference result is available from the untimed control run.
    CK(cudaMemcpyAsync(S.part[0]+trial_words,S.part[0],size_t(trial_words)*4,
                       cudaMemcpyDeviceToDevice,S.stream));
    CK(cudaMemsetAsync(S.part[0]+2*trial_words,0,sizeof(unsigned),S.stream));
    cudaEvent_t mark[braid::rounds][5]{};
    for(auto& row:mark) for(auto& e:row) CK(cudaEventCreate(&e));
    for(unsigned r=0;r<braid::rounds;r++) {
        S.route=braid::plan(r);
        if(prepare_batch(sw,0,trial_units,0,S.stream)) return -1;
        if(specialized_grid<true>(0,0,false,kTilesPerBlock,r!=0,S.route.bridge,r,mark[r])) return -1;
        if(check_trial(1u<<r)) return -1;
    }
    unsigned flags=0;
    if(read_flags(flags)) return -1;
    braid::Times t{};
    for(unsigned r=0;r<braid::rounds;r++)
        for(unsigned j=0;j<4;j++)
            CK(cudaEventElapsedTime(&t.ms[r][j],mark[r][j],mark[r][j+1]));
    for(auto& row:mark) for(auto& e:row) CK(cudaEventDestroy(e));
    S.route=braid::choose(t,flags);
    return 0;
}

// The reference used all four distinct grid offsets. S.hdig[0] remains
// untouched by the sweep and by this selected bundle in slot 1.
int validate_selection(const SeedWords& sw,const DigestMidstate& dm) {
    auto check=[&](bool& ok)->int {
        if(prepare_batch(sw,0,kBatchUnits,1,S.stream) ||
           run_grids(1,kBatchUnits,false) ||
           digest_batch(dm,0,kBatchUnits,1,S.stream)) return -1;
        CK(cudaStreamSynchronize(S.stream));
        ok=!std::memcmp(S.hdig[0],S.hdig[1],kBatchUnits*16);
        return 0;
    };
    bool match=false;
    if(check(match)) return -1;
    if(match) return 0;
#if TPOW_GRID_GRAPHS
    destroy_grid_graphs();
#endif
    S.route=braid::baseline;
    if(check(match)) return -1;
    return match?0:-1;
}
