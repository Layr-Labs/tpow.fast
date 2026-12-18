// W2 needs only a permutation of already swizzled 256 by 32 planes.
// A copy of the original stays available for the twenty prefix CTAs.
template<unsigned M>
__global__ void weir_pack(const int8_t* src,int8_t* dst){
    using P=weir::Plan<M,1>;
    unsigned plane=blockIdx.x/16,n=blockIdx.x%16,k=plane*32;
    auto* a=reinterpret_cast<const uint4*>(src)+weir::weight_plane(P::original(k),n)*512;
    auto* b=reinterpret_cast<uint4*>(dst)+weir::weight_plane(k,n)*512;
    b[threadIdx.x]=a[threadIdx.x];
    b[threadIdx.x+256]=a[threadIdx.x+256];
}

template<unsigned M,unsigned R>
__global__ void __launch_bounds__(384) __cluster_dims__(16,1,1)
weir_main(int8_t* __restrict__ io, int8_t* __restrict__ scratch,
          const int8_t* __restrict__ a,const int8_t* __restrict__ b,
          const uint32_t* __restrict__ ba,const uint32_t* __restrict__ bb) {
    using m=weir::Plan<M,R>;
    using U=unsigned;
    static_assert(TPOW_HOIST_MAPA && TPOW_USE_SAT && TPOW_BLOCK384);
    constexpr U N=16/M;
    extern __shared__ __align__(1024) unsigned char storage[];
    constexpr U steps=m::visits;
    const U base=__cvta_generic_to_shared(storage);
    const U ready=base+2*kStageBytes,empty=ready+16;
    static_assert(kStages==2 && kStageBytes==114688 && kSmem>=kBiasOffset+2048);
    const U tid=threadIdx.x,bid=blockIdx.x;
    const U r=bid%M,n=(bid/M)%N;
    if(tid==0){
        #pragma unroll
        for(U j=0;j<2;++j){
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;"::"r"(ready+8*j));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"::"r"(empty+8*j),"r"(M+N-1));
        }
        asm volatile("fence.proxy.async.shared::cta;":::"memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;":::"memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;":::"memory");
    U elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }":"=r"(elected));
    const U release=map_peer(empty,tid%16);
    // Every sender distributes one contiguous plane. The column
    // multicast divides the two K128 slabs among two or four ranks.
    auto issue=[&](U i,U t){
        if(tid<32 && elected && i<steps){
            bool back=m::back(i);
            U col=m::column(i,bid);
            U s=t&1, k=m::kpart(i,bid,t);
            U bar=ready+8*s,dst=base+kStageBytes*s;
            bool sendx=!m::keepX(i,t), sendw=!m::keepW(i,t);
            if(i||t>=2) wait_empty(empty+8*s,1^((t/2)&1));
            bool load=i%R==0 && t==8;
            U bytes=(sendx?49152:0)+(sendw?65536:0)+(load?1024:0);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"::"r"(bar),"r"(bytes):"memory");
            if(load){
                const auto* p=(back?bb:ba)+col*256;
                U d=base+kBiasOffset+1024*(i/R&1);
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], 1024, [%2];"::"r"(d),"l"(p),"r"(bar):"memory");
            }
            uint64_t hold;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;":"=l"(hold));
            if(sendx) {
                U xoff=n/(N/2)*kPanelBytes+(n%(N/2))*m::slice;
                uint64_t hint;
                if(back)hint=hold;else if(col<16-N) asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;":"=l"(hint));
                else asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;":"=l"(hint));
                const int8_t* source=back?scratch+m::page(i,bid)+k*m::slice:
                    io+act_offset_tile(2*k+n/(N/2),m::full(i,bid))+(n%(N/2))*m::slice;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             ::"r"(dst+xoff),"l"(source),"r"(bar),"h"(uint16_t((M==2?0x5555u:0x1111u)<<r)),"l"(hint),"n"(m::slice):"memory");
            }
            if(sendw) {
                const int8_t* source=(back?b:a)+((2*k+r/(M/2))*16+col)*32768+(r%(M/2))*(65536/M);
                U wdst=dst+r/(M/2)*kPanelBytes+kXBytes+(r%(M/2))*(65536/M);
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             ::"r"(wdst),"l"(source),"r"(bar),"h"(uint16_t(((1u<<M)-1)<<(M*n))),"l"(hold),"n"(65536/M):"memory");
            }
        }
    };
    issue(0,0);
    // Both layers use signed bytes and a compensating stored bias.
    U next[128];
    #pragma unroll
    for(auto& v:next)v=mill::offset(0);
    const U wg=__shfl_sync(0xffffffff,tid/128,0);
    const U start=base/16+m::low;
    const U bw=start+1536;
    constexpr uint64_t wh=wire::descriptor_high<32>();
    #pragma unroll 1
    for(U i=0;i<steps;++i){
        bool back=m::back(i);
        U row=m::full(i,bid),col=m::column(i,bid);
        const auto* bias=reinterpret_cast<const uint32_t*>(storage+kBiasOffset)+256*(i/R&1);
        U acc[128];
        #pragma unroll
        for(int j=0;j<128;++j)acc[j]=next[j];
        uint64_t a0=back?wire::descriptor_high<256/N>()|(start+wg*(1024/N)):wire::descriptor_high<64>()|(start+wg*512);
        uint2 first[4]{};
        #pragma unroll 2
        for(U t=0;t<16;t++){
            U s=t&1;
            issue(i+(t+1)/16,(t+1)%16);
            wait_stage(ready+8*s,(t/2)&1);
            if(t==15 && wg==1)asm volatile("barrier.sync 4, 256;":::"memory");
            #pragma unroll
            for(auto& v:acc)cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for(U h=0;h<2;h++){
                U slab=(s*2+h)*(kPanelBytes/16);
                #pragma unroll
                for(U j=0;j<4;j++){
                    U delta=back?((j/(8/N))*(m::slice/16)+(j%(8/N))*2):(j/2)*256+(j%2)*2;
                    shifted_mma<0>(a0+slab+delta,wh|(bw+slab+j*512),acc,true,std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if(t==15 && wg==2)asm volatile("barrier.arrive 4, 256;":::"memory");
            // The producer needs this even credit to post the step
            // after the odd one. Return it BEFORE any block barrier.
            if(wg==2){
                if(!(t&1))continue;
                cute::warpgroup_wait<2>();
                release_stage<M,N>(release,0);
            }
            // All earlier TMA reads have completed. Publish the last
            // A output group and retire each bias bank before t=8.
            if(i%m::per==0 && i!=0) {
                if(t==1){
                    asm volatile("fence.proxy.async.shared::cta;":::"memory");
                    if(back)asm volatile("fence.proxy.async.global;":::"memory");
                    asm volatile("barrier.cluster.arrive;":::"memory");
                }
                if(t==5)asm volatile("barrier.cluster.wait;":::"memory");
            }
            // A writer is the sole TMA source for its own planes.
            // The first B transfer already runs inside the final A tile.
            if(i%R==0 && i%m::per!=0 && t==3){
                bool rearm=(i/R%M)>=2;
                if(rearm)asm volatile("fence.proxy.async.shared::cta;":::"memory");
                if(!back)asm volatile("fence.proxy.async.global;":::"memory");
                if(!back || rearm)asm volatile("barrier.sync 5, 384;":::"memory");
            }
            if(t==15){
                #pragma unroll
                for(int j=0;j<4;++j){
                    U p=__cvta_generic_to_shared(bias+j*8+(tid&3)*2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 :"=r"(first[j].x),"=r"(first[j].y):"r"(p):"memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for(auto& v:acc)cute::warpgroup_fence_operand(v);
            release_stage<M,N>(release,s);
        }
        uint64_t keep;
        if(back)asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;":"=l"(keep));
        else asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;":"=l"(keep));
        U target=m::page(i,bid)+m::a_plane(tid);
        int8_t* dest=back?io+act_offset_tile(2*col,row)+m::b_plane(tid):scratch+target;
        #pragma unroll
        for(U g=0;g<4;g++){
            U v[2][16];
            #pragma unroll
            for(U j=0;j<8;j++){
                uint2 z=(g==0 && j<4)?first[j]:reinterpret_cast<const uint2*>(bias)[g*32+j*4+(tid&3)];
                #pragma unroll
                for(U y=0;y<2;y++){
                    U o=g*32+j*4+y*2;
                    v[y][j*2]=acc[o]*tpow::Q_MUL+z.x;
                    v[y][j*2+1]=acc[o+1]*tpow::Q_MUL+z.y;
                    asm volatile("mov.b32 %0, %1;":"=r"(next[o]):"r"(mill::offset(0)));
                    asm volatile("mov.b32 %0, %1;":"=r"(next[o+1]):"r"(mill::offset(0)));
                }
            }
            #pragma unroll
            for(U y=0;y<2;y++){
                U* p=v[y];
                uint4 z=make_uint4(pack_top(p[0],p[1],p[2],p[3]),pack_top(p[4],p[5],p[6],p[7]),
                                   pack_top(p[8],p[9],p[10],p[11]),pack_top(p[12],p[13],p[14],p[15]));
                auto* d=dest+(back?m::b_piece(g,y):m::a_piece(i,g,y));
                asm volatile("st.global.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             ::"l"(d),"r"(z.x),"r"(z.y),"r"(z.z),"r"(z.w),"l"(keep):"memory");
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;":::"memory");
}
