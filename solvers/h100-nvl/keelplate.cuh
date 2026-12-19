#pragma once
// Keelplate: the two K256 slots are four independent streams, not a
// serial command list. Warp 12/13 publish X and 14/15 publish W. Each
// slot's two local votes and all inbound bytes complete one ready phase.
// A skipped W publication still votes, so neither producer can lap its peer.
template<int N, bool Weight>
__device__ __forceinline__ void keel_feed(unsigned base, unsigned ready, unsigned empty,
                                         const int8_t* src, unsigned bid, unsigned slot) {
    const unsigned r=bid%2, c=(bid/2)%N;
    const auto first=tile_at<2,N>(bid,0);
    const unsigned dst=base+slot*kStageBytes;
    const unsigned bar=ready+8*slot;
    uint64_t policy;
    if constexpr (Weight)
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    else
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    #pragma unroll 1
    for(unsigned it=0;it<kTilesPerBlock;++it) {
        #pragma unroll 1
        for(unsigned pair=0;pair<8;++pair) {
            if(it || pair) wait_empty(empty+8*slot,1^(pair&1));
            unsigned panel=(first.phase + 4*(pair ^ ((it&1)?7:0)) + 2*slot)&31;
            if constexpr (Weight) {
                if(it && !pair) {
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(bar):"memory");
                    continue;
                }
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 65536;" :: "r"(bar):"memory");
                const auto* w=src+(panel+r)*524288+first.col*kWBytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;" :: "r"(dst+r*kPanelBytes+kXBytes),
                             "l"(w),"r"(bar),"h"(uint16_t(3u<<(2*c))),"l"(policy):"memory");
            } else {
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 49152;" :: "r"(bar):"memory");
                constexpr unsigned mask=((1u<<(2*N))-1)/3;
                const auto* x=src+act_offset_tile(panel,first.row+8*it);
                #pragma unroll
                for(unsigned part=c;part<8;part+=N) {
                    const unsigned off=(part&3)*6144;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 6144, [%2], %3, %4;" :: "r"(dst+(part>>2)*kPanelBytes+off),
                                 "l"(x+(part>>2)*kActStride+off),"r"(bar),"h"(uint16_t(mask<<r)),"l"(policy):"memory");
                }
            }
        }
    }
}

// As in Ibis, split the live accumulator into two N128 fragments for
// ptxas allocation under a 128-register starting budget.
template<size_t... I>
__device__ __forceinline__ void keel_half(uint64_t a,uint64_t b,uint32_t* c,std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    MMA_64x128x32_S32S8S8_SS_TN_SATURATE::fma(a,b,c[I]...,ScaleOut::One);
#endif
}

template<int N>
__device__ __forceinline__ void keel_math(unsigned base,unsigned ready,unsigned empty,
                                         const uint32_t* bias,int8_t* y,unsigned bid) {
    static_assert(TPOW_W_SWIZZLE==32 && TPOW_X_SWIZZLE==64 && TPOW_HOIST_MAPA);
    const unsigned tid=threadIdx.x, wg=__shfl_sync(~0u,tid>>7,0);
    const unsigned peer=map_peer(empty,tid%(2*N));
    const unsigned low=(base>>4)+(1u<<16);
    const auto tile=tile_at<2,N>(bid,0);
    #pragma unroll 1
    for(unsigned it=0;it<kTilesPerBlock;++it) {
        uint32_t acc[128];
        #pragma unroll
        for(auto& v:acc) v=kOffset;
        #pragma unroll 2
        for(unsigned t=0;t<16;++t) {
            const unsigned s=t%2;
            wait_stage(ready+8*s,(t/2)&1);
            #pragma unroll
            for(auto& v:acc) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for(unsigned p=0;p<2;++p) {
                const unsigned slab=low+(2*s+p)*(kPanelBytes/16);
                #pragma unroll
                for(unsigned j=0;j<4;++j) {
                    uint64_t a=wire::descriptor_high<64>()|(slab+wg*512+wire::mma_step<64,64>(j));
                    uint64_t b=wire::descriptor_high<32>()|(slab+kXBytes/16+wire::mma_step<32>(j));
                    keel_half(a,b,acc,std::make_index_sequence<64>{});
                    keel_half(a,b+256,acc+64,std::make_index_sequence<64>{});
                }
                cute::warpgroup_commit_batch();
            }
            if(t) {
                cute::warpgroup_wait<2>();
                release_stage<2,N>(peer,s^1);
            }
        }
        cute::warpgroup_wait<0>();
        #pragma unroll
        for(auto& v:acc) cute::warpgroup_fence_operand(v);
        release_stage<2,N>(peer,1);
        epilogue(acc,(tile.row+8*it)*192,tile.col*256,bias,y);
    }
}
