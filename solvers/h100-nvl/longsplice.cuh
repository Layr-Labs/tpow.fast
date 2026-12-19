#pragma once
// Two math groups each accumulate 64x384. Use the existing 64-row X
// wire and assemble a second, wider image of the first 3072 W rows.
namespace longsplice {
template<size_t... I>
__device__ __forceinline__ void tail(uint64_t a,uint64_t b,uint32_t* c,std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    MMA_64x128x32_S32S8S8_SS_TN_SATURATE::fma(a,b,c[I]...,ScaleOut::One);
#endif
}

template<int N>
__global__ void __launch_bounds__(256) __cluster_dims__(4*N,1,1)
wide(const int8_t* __restrict__ x,const int8_t* __restrict__ w,
     const uint32_t* __restrict__ b,int8_t* __restrict__ y,unsigned steps) {
    static_assert(N==2 || N==4);
    static_assert(TPOW_X_SWIZZLE==64 && TPOW_W_SWIZZLE==32 && TPOW_USE_SAT);
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base=__cvta_generic_to_shared(storage),ready=base+bars,empty=ready+24;
    const unsigned t=threadIdx.x, wg=t/128;
    const unsigned rank=blockIdx.x%(4*N), r=rank%4,c=rank/4;
    const auto first=tile(blockIdx.x,0);
    auto* cached=reinterpret_cast<uint32_t*>(storage+bias);
    if(!t) {
        #pragma unroll
        for(int i=0;i<3;++i) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready+8*i));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty+8*i),"n"(2*(N+3)));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    for(unsigned j=t;j<384;j+=256) cached[j]=b[first.col+j];
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    __syncthreads();
    const unsigned peer=t%(4*N), credit=map_peer(empty,peer);
    const bool sender=(t%128)<4*N && (peer%4==r || peer/4==c);
    const unsigned limit=32*steps;
    auto issue=[&](unsigned q) {
        if(t==0 && q<limit) {
            unsigned slot=q%3,tx=ready+8*slot,dst=base+slot*stride;
            const auto p=panel(first.rotation,q);
            const unsigned row=first.row+(q/32)*1536;
            const bool load=refill(q);
            if(q>=3) wait_empty(empty+8*slot,1^((q/3)&1));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(tx),"r"(load?stride:xbytes):"memory");
            constexpr unsigned size=xbytes/N;
            uint64_t policy;
            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(dst+c*size),"l"(x+act_offset(p,row)+c*size),"r"(tx),
                            "h"(uint16_t((N==4?0x1111:0x11)<<r)),"l"(policy),"n"(size):"memory");
            if(load) {
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 12288, [%2], %3, %4;"
                             :: "r"(dst+xbytes+r*12288),"l"(w+origin(first.col,p)+r*12288),"r"(tx),
                                "h"(uint16_t(15u<<(4*c))),"l"(policy):"memory");
            }
        }
    };
    issue(0);
    const unsigned low=(base>>4)+(1u<<16);
    #pragma unroll 1
    for(unsigned i=0;i<steps;++i) {
        uint32_t sum[192];
        #pragma unroll
        for(auto& v:sum) v=kOffset;
        #pragma unroll 1
        for(unsigned j=0;j<32;++j) {
            const unsigned q=i*32+j,s=q%3;
            issue(q+1);
            wait_stage(ready+s*8,(q/3)&1);
            const unsigned a=low+s*4096+wg*512, z=low+s*4096+xbytes/16;
            #pragma unroll
            for(auto& v:sum) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for(unsigned k=0;k<4;++k) {
                const uint64_t ax=wire::descriptor_high<64>()|(a+(k/2)*256+(k%2)*2);
                const uint64_t bw=wire::descriptor_high<32>()|(z+k*768);
                mma(ax,bw,sum,true,std::make_index_sequence<128>{});
                tail(ax,bw+512,sum+128,std::make_index_sequence<64>{});
            }
            cute::warpgroup_commit_batch();
            // Two consumers can hold different read heads. Retire the
            // previous tick only; drain this tick as well before q().
            if(j) {
                cute::warpgroup_wait<1>();
                if(sender) asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(credit+8*((q-1)%3)):"memory");
            }
        }
        cute::warpgroup_wait<0>();
        if(sender) asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(credit+8*((32*i+31)%3)):"memory");
        #pragma unroll
        for(auto& v:sum) cute::warpgroup_fence_operand(v);
        epilogue<false,6>(sum,first.row+i*1536,first.col,cached,y);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}
}
