// Issue both first stages before conversion, retaining both weight
// pairs and the common release protocol. The first warp of group zero
// always owns both transfers.
template<int N>
__device__ __forceinline__ void return_slot(unsigned empty,unsigned slot) {
    const unsigned lane=threadIdx.x%128;
    if(lane>=32) return;
    unsigned gate=6+slot;
    if(threadIdx.x>=128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    const unsigned rank=blockIdx.x%(2*N);
    if(lane<2*N && ((lane&1)==(rank&1) || lane/2==rank/2))
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                     :: "r"(empty+8*slot) : "memory");
}

template<int N,bool Head,bool Border=false,bool Next=false>
__global__ void __launch_bounds__(384) __cluster_dims__(2*N,1,1)
staggered(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
          const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
          const uint2* __restrict__ w5p,uint32_t* __restrict__ part,Shuttle bridge) {
    namespace v=window;
    static_assert(!Border || (N==1 && !Head));
    using Q=v::Plan<N,Border>;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base=__cvta_generic_to_shared(storage);
    const unsigned ready=base+2*kStageBytes, empty=ready+16;
    const unsigned hb=base+kHeadBarOffset;
    static_assert(kHeadBarOffset+8<=kSmem);
    const unsigned tid=threadIdx.x;
    const unsigned wg=__shfl_sync(0xffffffff,tid/128,0);
    const unsigned bid=blockIdx.x+unsigned(N==4 && gridDim.x<kMainBlocks)*kMainBlocks;
    const unsigned rank=bid%(2*N);
    const unsigned xm=Q::row_mask(bid);
    const auto* cached=reinterpret_cast<uint32_t*>(storage+kBiasOffset);
    if(tid==0) {
        #pragma unroll
        for(unsigned s=0;s<2;++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready+8*s));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty+8*s),"r"(N+1));
        }
        if constexpr (Head)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(hb));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release=map_peer(empty,tid%(2*N));
    uint64_t activation,weights;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(weights));
    const unsigned low=(base>>4)+(1u<<16);
    const unsigned ax=low+wg*512,bw=low+kXBytes/16;
    constexpr uint64_t high=wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for(unsigned run=0;run<Q::runs;++run) {
        unsigned code;
        asm volatile("mov.b32 %0, %1;" : "=r"(code) : "r"(Q::word(bid,run,tid&31)));
        auto issue=[&](unsigned seq,auto early) {
            constexpr bool turn=decltype(early)::value;
            if(tid>=32 || seq>=Q::steps) return;
            unsigned pair,row=0;
            asm volatile("shfl.sync.idx.b32 %0, %1, %2, 0x1f, 0xffffffff;"
                         : "=r"(pair) : "r"(code),"r"(seq&31));
            if constexpr (N==1)
                asm volatile("shfl.sync.idx.b32 %0, %1, %2, 0x1f, 0xffffffff;"
                             : "=r"(row) : "r"(code),"r"(seq>>4));
            if(!elected) return;
            unsigned s=seq&1, dst=base+s*kStageBytes;
            const unsigned bar=ready+8*s;
            if(seq>=2 || run) wait_empty(empty+8*s,1^((seq>>1)&1));
            unsigned bytes=turn?2*kXBytes:v::credit(seq);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar),"r"(bytes) : "memory");
            if(!turn && seq==0)
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 1024, [%2];"
                             :: "r"(base+kBiasOffset),"l"(bias+((pair&15)<<8)),"r"(bar) : "memory");
            constexpr unsigned len=kXBytes/Q::slices;
            unsigned offset=Q::lane(bid)*len;
            unsigned xo=Q::input(pair,row,seq)+offset;
            #pragma unroll
            for(unsigned a=0;a<(Border ? 2u : Q::halves);++a) {
                const bool vertical=Border && bid<8;
                if(a && !vertical && Q::halves<2) continue;
                unsigned j=a+(vertical?0:Q::half(bid));
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst+offset+j*kPanelBytes),"l"(x+xo+j*kActStride),
                                "r"(bar),"h"(uint16_t(xm)),"l"(activation),"r"(len) : "memory");
            }
            if(!turn && v::fresh(seq)) {
                const unsigned wo=Q::weight(pair);
                if constexpr(N==1) {
                    if(Border && bid<8) {
                        unsigned j=bid&1;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3, %4;"
                                     :: "r"(dst+j*kPanelBytes+kXBytes),"l"(w+wo+j*4096*128),
                                        "r"(bar),"h"(uint16_t(3)),"l"(weights) : "memory");
                    } else {
                    #pragma unroll
                    for(unsigned j=0;j<2;++j)
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst+j*kPanelBytes+kXBytes),"l"(w+wo+j*4096*128),
                                        "r"(bar),"l"(weights) : "memory");
                    }
                } else {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst+Q::plane(bid)*kPanelBytes+kXBytes),"l"(w+wo),"r"(bar),
                                    "h"(uint16_t(3u<<(rank&~1u))),"l"(weights) : "memory");
                }
            }
        };
        issue(0,std::false_type{});
        issue(1,std::false_type{});
        uint32_t next[128];
        #pragma unroll
        for(auto& val:next) val=kOffset;
        #pragma unroll 1
        for(unsigned it=0;it<Q::tiles;++it) {
            uint32_t accum[128];
            #pragma unroll
            for(unsigned i=0;i<128;++i) accum[i]=Head?kOffset:next[i];
            uint2 bias0[4]{};
            #pragma unroll 2
            for(unsigned t=0;t<16;++t) {
                unsigned s=t&1;
                unsigned dx=ax,dw=bw;
                if constexpr (N==1) {
                    asm volatile("mov.b32 %0, %1;" : "=r"(dx) : "r"(ax));
                    asm volatile("mov.b32 %0, %1;" : "=r"(dw) : "r"(bw));
                }
                // Step one is already posted on entry to every tile.
                if(t) issue(16*it+t+1,std::false_type{});
                wait_stage(ready+8*s,(t>>1)&1);
                if(t==15 && wg==1) asm volatile("barrier.sync 4, 256;" ::: "memory");
                #pragma unroll
                for(auto& val:accum) cute::warpgroup_fence_operand(val);
                cute::warpgroup_arrive();
                #pragma unroll
                for(unsigned i=0;i<2;++i) {
                    const unsigned slab=(s*kStageBytes+(i^unsigned(Head))*kPanelBytes)/16;
                    #pragma unroll
                    for(unsigned j=0;j<4;++j)
                        mma((2ull<<62 | 32ull<<32) | (dx+slab+(j/2)*256+(j%2)*2),
                            high|(dw+slab+wire::mma_step<TPOW_W_SWIZZLE>(j)),
                            accum,true,std::make_index_sequence<128>{});
                    cute::warpgroup_commit_batch();
                }
                if constexpr (Next) {
                    static_assert(Head);
                    // Choose one slot per pair. In the 2x4 specialization the
                    // odd slot keeps the full register fragment on chip.
                    if((t&1)==unsigned(N==4)) {
                        unsigned word=code;
                        if constexpr (N==1)
                            asm volatile("shfl.sync.idx.b32 %0, %1, %2, 0x1f, 0xffffffff;"
                                         : "=r"(word) : "r"(code),"r"(it));
                        unsigned r=N==1?Q::side_row(word):Q::tile(bid,run,it).row;
                        __syncwarp();
                        stripe(bridge,r,(word&15)*8+t/2,y);
                    }
                }
                if(wg==2 && t==14) continue;
                if(wg==2 && t==15) {
                    asm volatile("barrier.arrive 4, 256;" ::: "memory");
                    cute::warpgroup_wait<2>();
                    return_slot<N>(release,0);
                }
                if(Head && t==15 && wg==2) {
                    cute::warpgroup_wait<1>();
                    asm volatile("barrier.sync 3, 128;" ::: "memory");
                    if(tid==256) {
                        unsigned dst=base+v::projection();
                        const char* src=reinterpret_cast<const char*>(w5p)+(code&15)*8192;
                        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;"
                                     :: "r"(hb) : "memory");
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                     "[%0], [%1], 8192, [%2];"
                                     :: "r"(dst),"l"(src),"r"(hb) : "memory");
                    }
                }
                if(!Head && t==15) {
                    #pragma unroll
                    for(int j=0;j<4;++j) {
                        unsigned src=base+kBiasOffset+j*32+(tid&3)*8;
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                     : "=r"(bias0[j].x),"=r"(bias0[j].y) : "r"(src) : "memory");
                    }
                }
                cute::warpgroup_wait<0>();
                #pragma unroll
                for(auto& val:accum) cute::warpgroup_fence_operand(val);
                if(!Head || t!=15) return_slot<N>(release,s);
            }
            unsigned row,col;
            if constexpr(N==1) {
                unsigned slot;
                asm volatile("shfl.sync.idx.b32 %0, %1, %2, 0x1f, 0xffffffff;"
                             : "=r"(slot) : "r"(code),"r"(it));
                row=Q::side_row(slot);
                col=(slot&15)*256;
            } else {
                auto tile=Q::tile(bid,run,it);
                row=tile.row; col=tile.col*256;
            }
            if constexpr (Head) {
                head_epilogue_wg(accum,row*192,col,cached,part,
                                 base+kStageBytes,hb,it&1,wg);
                return_slot<N>(release,1);
            }
            // The final odd slot has been returned locally. Reacquire
            // from all peers before overwriting the activation slices.
            issue(16*it+17,std::true_type{});
            if constexpr (!Head) epilogue<true>(accum,row,col,cached,y,bias0,next);
        }
        if(Head && (tid&127)==0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}
