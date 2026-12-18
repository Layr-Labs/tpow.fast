template<size_t... I>
__device__ __forceinline__ void tall_mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x192x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x192x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ void tall_store(uint32_t* c, unsigned r0, unsigned col,
                                            const uint32_t* bias, int8_t* y,
                                            const uint2* prefetched, uint32_t* next) {
    int tid = threadIdx.x;
    int r = tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 3; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (g == 0 && j < 4) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            int channel = col + g * 64;
            int8_t* dst = y + act_offset(channel/128, r0+(r&~63))
                + wire::xvec<64>(r&63,((channel>>6)&1)*4+lane)+i*512;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}


// Four warpgroups, 64 rows and 192 columns per group.
template<unsigned C>
__device__ __forceinline__ void tall_release(unsigned address,unsigned slot,unsigned bid) {
    const unsigned lane=threadIdx.x%128;
    if(lane>=32) return;
    unsigned gate=6+slot;
    if(threadIdx.x>=128) {
        asm volatile("barrier.arrive %0, 128;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 128;" :: "r"(gate) : "memory");
    if(weft::Distribution<C>::peer(bid,lane))
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                     :: "r"(address+8*slot) : "memory");
}

template<unsigned C>
__global__ void __launch_bounds__(512) __cluster_dims__(C,1,1)
tall(const int8_t* __restrict__ x,const int8_t* __restrict__ w,
     const uint32_t* __restrict__ bias,int8_t* __restrict__ y) {
    namespace v=weft;
    using Q=v::Distribution<C>;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base=__cvta_generic_to_shared(storage);
    const unsigned ready=base+2*kStageBytes, empty=ready+16;
    const unsigned tid=threadIdx.x;
    const unsigned wg=__shfl_sync(0xffffffff,tid/128,0);
    const unsigned bid=blockIdx.x+unsigned(C==8 && gridDim.x<kMainBlocks)*kMainBlocks;
    const unsigned rank=bid%C;
    const unsigned xm=Q::mask(bid);
    const auto* cached=reinterpret_cast<uint32_t*>(storage+kBiasOffset);
    if(tid==0) {
        #pragma unroll
        for(unsigned s=0;s<2;++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready+8*s));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty+8*s),"r"(Q::fan(bid)+1));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release=map_peer(empty,tid%C);
    uint64_t activation,weights;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(weights));
    const unsigned low=(base>>4)+(1u<<16);
    const unsigned ax=low+wg*512,bw=low+v::xbytes/16;
    constexpr uint64_t high=wire::descriptor_high<TPOW_W_SWIZZLE>();

    unsigned code;
    asm volatile("mov.b32 %0, %1;" : "=r"(code) : "r"(v::word(bid,tid&31)));
    auto issue=[&](unsigned seq,auto early) {
        constexpr bool turn=decltype(early)::value;
        if(tid>=32 || seq>=2048) return;
        unsigned pair;
        asm volatile("shfl.sync.idx.b32 %0, %1, %2, 0x1f, 0xffffffff;"
                     : "=r"(pair) : "r"(code),"r"(seq&31));
        if(!elected) return;
        unsigned s=seq&1, dst=base+s*kStageBytes;
        const unsigned bar=ready+8*s;
        if(seq>=2) wait_empty(empty+8*s,1^((seq>>1)&1));
        unsigned bytes=turn?2*v::xbytes:v::credit(seq);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar),"r"(bytes) : "memory");
        if(!turn && seq==0)
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], 768, [%2];"
                         :: "r"(base+kBiasOffset),"l"(bias+v::column(bid)*192),"r"(bar) : "memory");
        const unsigned offset=Q::which(bid);
        unsigned xo=v::input(pair,seq)+offset;
        unsigned j=Q::start(bid);
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst+offset+j*kPanelBytes),"l"(x+xo+j*kActStride),
                        "r"(bar),"h"(uint16_t(xm)),"l"(activation),"r"(Q::length(bid)) : "memory");
        if(!turn && v::fresh(seq)) {
            unsigned wo=v::weight(pair);
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], 24576, [%2], %3, %4;"
                         :: "r"(dst+(bid&1)*kPanelBytes+v::xbytes),"l"(w+wo),"r"(bar),
                            "h"(uint16_t(3u<<(rank&~1u))),"l"(weights) : "memory");
        }
    };
    issue(0,std::false_type{});
    issue(1,std::false_type{});
    uint32_t next[96];
    #pragma unroll
    for(auto& val:next) val=kOffset;
    #pragma unroll 1
    for(unsigned it=0;it<128;++it) {
        uint32_t accum[96];
        #pragma unroll
        for(unsigned i=0;i<96;++i) accum[i]=next[i];
        uint2 bias0[4]{};
        #pragma unroll 2
        for(unsigned t=0;t<16;++t) {
            unsigned s=t&1;
            unsigned dx=ax,dw=bw;
            // Step one is already posted on entry to every tile.
            if(t) issue(16*it+t+1,std::false_type{});
            wait_stage(ready+8*s,(t>>1)&1);
            if(t==15 && wg==1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for(auto& val:accum) cute::warpgroup_fence_operand(val);
            cute::warpgroup_arrive();
            #pragma unroll
            for(unsigned i=0;i<2;++i) {
                const unsigned slab=(s*kStageBytes+i*kPanelBytes)/16;
                #pragma unroll
                for(unsigned j=0;j<4;++j)
                    tall_mma((2ull<<62 | 32ull<<32) | (dx+slab+(j/2)*256+(j%2)*2),
                        high|(dw+slab+wire::mma_step<TPOW_W_SWIZZLE,192>(j)),
                        accum,true,std::make_index_sequence<96>{});
                cute::warpgroup_commit_batch();
            }
            if(wg==3 && t==14) continue;
            if(wg==3 && t==15) {
                asm volatile("barrier.arrive 4, 256;" ::: "memory");
                cute::warpgroup_wait<2>();
                tall_release<C>(release,0,bid);
            }
            if(t==15) {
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

            tall_release<C>(release,s,bid);
        }
        issue(16*it+17,std::true_type{});
        auto tile=v::tile(bid,it);
        tall_store(accum,tile.row,tile.col,cached,y,bias0,next);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
