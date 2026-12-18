// Each of four adjacent pairs measures both full passes through the
// same Latin squares. Charge L0, including the bootstrap, to L1.
int choose_form(const SeedWords& sw,const DigestMidstate& dm){
    const unsigned starts=S.use_cluster16&&S.offer_sill?4:2;
    const unsigned middles=S.use_cluster16&&S.offer_weir?4:1;
    sill::Times t{};
    cudaEvent_t ev[4][4]{};
    for(auto& block:ev)for(auto& e:block)CK(cudaEventCreate(&e));
    if(make_model(sw,S.stream,false,true))return -1;
    for(unsigned i=0;i<8;i++){
        unsigned j=i/2;
        if(prepare_batch(sw,0,kBatchUnits,1,S.stream,starts==4))return -1;
        for(unsigned g=0;g<4;g++){
            S.route={sill::first(j,g)%starts,sill::second(j,g)%middles,slip::alt(i)};
            S.marks=ev[g];
            if(run_grid(1,int(g),false))return -1;
            S.marks=nullptr;
        }
        if(digest_batch(dm,0,kBatchUnits,1,S.stream))return -1;
        CK(cudaStreamSynchronize(S.stream));
        if(std::memcmp(S.hdig[0],S.hdig[1],kBatchUnits*16))break;
        for(unsigned g=0;g<4;g++)for(unsigned l=0;l<3;l++)
            CK(cudaEventElapsedTime(&t.ms[i][g][l],ev[g][l],ev[g][l+1]));
    }
    for(auto& block:ev)for(auto e:block)CK(cudaEventDestroy(e));
    S.route=sill::choose(t,starts,middles);
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
#endif
    for(unsigned attempt=0;attempt<2;attempt++){
        if(make_model(sw,S.stream,false) || prepare_batch(sw,0,kBatchUnits,1,S.stream)
           ||run_grids(1,kBatchUnits,false) || digest_batch(dm,0,kBatchUnits,1,S.stream))return -1;
        CK(cudaStreamSynchronize(S.stream));
        if(!std::memcmp(S.hdig[0],S.hdig[1],kBatchUnits*16))return 0;
#if TPOW_GRID_GRAPHS
        destroy_grid_graphs();
#endif
        S.route={};
    }
    return -1;
}
