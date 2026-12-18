// Convert the initial main strip into pages above the bootstrap.
// The remaining 160 tiles use the two ordinary prefix streams.
int sill_start(int buf,unsigned off,bool wait){
    if(!S.use_cluster16||!S.offer_sill||S.route.start<2||S.route.start>3)return -1;
    if(wait)CK(cudaStreamWaitEvent(S.stream,S.w_ready[1],0));
    auto* pages=S.act[0]+sill::seed*4096u;
    sill_seed<<<kMainBlocks*16,384,0,S.stream>>>(S.act[0],pages);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.input_ready,S.stream));
    CK(cudaStreamWaitEvent(S.side_mid,S.input_ready,0));
    CK(cudaStreamWaitEvent(S.side,S.input_ready,0));
    cudaLaunchAttribute attr{};
    attr.id=cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event=S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim=kMainBlocks;cfg.blockDim=384;cfg.dynamicSmemBytes=sill::smem;
    cfg.stream=S.stream;cfg.attrs=&attr;cfg.numAttrs=1;
    bool warp=S.route.start==3;
    auto fn=warp?sill_main<true>:sill_main<false>;
    const auto* packet=S.raw_w+(warp?sill::alternate:0);
    CK(cudaLaunchKernelEx(&cfg,fn,pages,(const int8_t*)S.layers[1].w,(const uint32_t*)S.layers[1].b,
                          S.act[1],(const uint4*)S.compact[buf]+off*64,packet));
    CK(cudaStreamWaitEvent(S.side_mid,S.launched,0));
    auto mid=woven<0,4,false,false,true>;
    auto side=woven<0,2,false,false,true>;
    cfg.gridDim=kMidBlocks;cfg.stream=S.side_mid;cfg.dynamicSmemBytes=kSmem;
    attr.val.launchCompletionEvent.event=S.mid_launched;
    CK(cudaLaunchKernelEx(&cfg,mid,S.act[0],S.layers[1].w,S.layers[1].b,S.act[1],(const uint2*)S.w5p,S.part[0]));
    CK(cudaEventRecord(S.mid_done,S.side_mid));
    CK(cudaStreamWaitEvent(S.side,S.mid_launched,0));
    side<<<kSideBlocks,384,kSmem,S.side>>>(S.act[0],S.layers[1].w,S.layers[1].b,S.act[1],
                                           (const uint2*)S.w5p,S.part[0]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done,S.side));
    CK(cudaStreamWaitEvent(S.stream,S.mid_done,0));
    CK(cudaStreamWaitEvent(S.stream,S.side_done,0));
    return 0;
}
bool sill_available(cudaLaunchConfig_t cfg){
    cfg.dynamicSmemBytes=sill::smem;
    for(auto fn:{sill_main<false>,sill_main<true>}){
        int count=0;
        if(cudaFuncSetAttribute(fn,cudaFuncAttributeNonPortableClusterSizeAllowed,1)!=cudaSuccess ||
           cudaFuncSetAttribute(fn,cudaFuncAttributeMaxDynamicSharedMemorySize,sill::smem)!=cudaSuccess ||
           cudaOccupancyMaxActiveClusters(&count,fn,&cfg)!=cudaSuccess||count<7)return false;
    }
    return true;
}

// Reuse the two fixed side partitions. Only the main clusters recycle
// scratch. The prefix side and middle streams must join between products.
int weir_pair(bool wait){
    if(!S.use_cluster16 || !S.offer_weir || !S.route.middle || S.route.middle>3)return -1;
    if(wait){
        CK(cudaStreamWaitEvent(S.stream,S.w_ready[2],0));
        CK(cudaStreamWaitEvent(S.stream,S.w_ready[3],0));
    }
    CK(cudaEventRecord(S.input_ready,S.stream));
    CK(cudaStreamWaitEvent(S.side_mid,S.input_ready,0));
    CK(cudaStreamWaitEvent(S.side,S.input_ready,0));
    cudaLaunchAttribute attr{};
    attr.id=cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event=S.launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim=kMainBlocks;cfg.blockDim=384;cfg.dynamicSmemBytes=kSmem;
    cfg.stream=S.stream;cfg.attrs=&attr;cfg.numAttrs=1;
    auto mainK=S.route.middle==1?weir_main<2,1>:S.route.middle==2?weir_main<2,2>:weir_main<4,1>;
    const auto* alternate=S.raw_w+(S.route.middle==3?2:1)*(1<<24);
    CK(cudaLaunchKernelEx(&cfg,mainK,S.act[1],S.act[0]+shoal::prefix_bytes,
                          (const int8_t*)S.layers[2].w,alternate,
                          (const uint32_t*)S.layers[2].b,(const uint32_t*)S.layers[3].b));
    CK(cudaStreamWaitEvent(S.side_mid,S.launched,0));
    for(int j=0;j<2;j++){
        auto mid=woven<0,4,false,false,true>;
        auto side=woven<0,2,false,false,true>;
        cfg.gridDim=kMidBlocks;cfg.stream=S.side_mid;
        attr.val.launchCompletionEvent.event=S.mid_launched;
        CK(cudaLaunchKernelEx(&cfg,mid,S.act[1-j],S.layers[j+2].w,S.layers[j+2].b,S.act[j],
                              (const uint2*)S.w5p,S.part[0]));
        CK(cudaStreamWaitEvent(S.side,S.mid_launched,0));
        side<<<kSideBlocks,384,kSmem,S.side>>>(S.act[1-j],S.layers[j+2].w,S.layers[j+2].b,
                                               S.act[j],(const uint2*)S.w5p,S.part[0]);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.mid_done,S.side_mid));
        CK(cudaEventRecord(S.side_done,S.side));
        if(!j){
            CK(cudaStreamWaitEvent(S.side_mid,S.side_done,0));
            CK(cudaStreamWaitEvent(S.side,S.mid_done,0));
        }
    }
    CK(cudaStreamWaitEvent(S.stream,S.mid_done,0));
    CK(cudaStreamWaitEvent(S.stream,S.side_done,0));
    return 0;
}
bool weir_available(cudaLaunchConfig_t cfg){
    int count=0;
    cfg.dynamicSmemBytes=kSmem;
    for(auto fn:{weir_main<2,1>,weir_main<2,2>,weir_main<4,1>}){
        if(cudaFuncSetAttribute(fn,cudaFuncAttributeNonPortableClusterSizeAllowed,1)!=cudaSuccess ||
           cudaFuncSetAttribute(fn,cudaFuncAttributeMaxDynamicSharedMemorySize,kSmem)!=cudaSuccess ||
           cudaOccupancyMaxActiveClusters(&count,fn,&cfg)!=cudaSuccess || count<7)return false;
    }
    return true;
}
