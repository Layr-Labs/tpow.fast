#pragma once
#include <stdint.h>

// Full-width linear walk with additional quartet, stride-eight and lag-two
// costs. See 12a29707 and c283b9f8 for the 4096-row search, and 26e7714f /
// 8b4068ac for the two interleaved quartet arrays. The preceding row
// remains a neighbor across the physical boundary between two quartets.
namespace linear_cover {
#ifdef __CUDACC__
#define WALK_HD __host__ __device__ __forceinline__
#else
#define WALK_HD inline
#endif
constexpr unsigned kChannels=4096,kThreads=512,kLocal=kChannels/kThreads;
constexpr unsigned kBad=0xffffffffu,kMask=kChannels-1;
static_assert(kLocal==8 && kThreads/32<=32);
struct Prices {unsigned adjacent,two,side,up,wrap;};
WALK_HD Prices prices(unsigned t){
    unsigned r=t&255;
    // Include the first link across quartets and both internal pair types.
    unsigned k=r&3;
    unsigned edge=k==3 ? 12u : k==2 ? 8u : k==1 ? 10u : 5u;
    return {r==0?0u:edge, r>=2?1u:0u, k==3?8u:0u, r>=8?3u:0u,r>=248?3u:0u};
}
// Each of the two unsigned 16-bit lanes accumulates at most 27*255.
// Their sum cannot carry across the lane boundary.
static_assert(27u*255<65536 && 27u*255*kChannels+kMask<kBad);
WALK_HD unsigned split(unsigned v){return v&0x00ff00ffu;}
WALK_HD unsigned packed(Prices p,unsigned a,unsigned b,unsigned c,unsigned d,unsigned e){
    return split(a)*p.adjacent+split(b)*p.two+split(c)*p.side+
           split(d)*p.up+split(e)*p.wrap;
}
WALK_HD unsigned key(unsigned price,unsigned label){
    return (price<<12)|label;
}
#undef WALK_HD

#ifdef __CUDACC__
__device__ __forceinline__ uint2 read8(const uint8_t* d,unsigned u,unsigned tid,unsigned price){
    return price?reinterpret_cast<const uint2*>(d+u*kChannels)[tid]:uint2{};
}
__global__ void __launch_bounds__(kThreads)
arrange(const uint8_t* __restrict__ matrix,uint16_t* __restrict__ output){
    __shared__ unsigned votes[2][kThreads/32];
    const unsigned tid=threadIdx.x,lane=tid&31;
    const auto* d=matrix+blockIdx.x*kChannels*kChannels;
    auto* out=output+blockIdx.x*kChannels;
    unsigned live=(1u<<kLocal)-1;
    unsigned one=0,two=0,three=0,recent=0,first=0;
    #pragma unroll 1
    for(unsigned t=0;t<kChannels;++t){
        auto p=prices(t);
        const auto up=__shfl_sync(0xffffffffu,recent,t&7);
        const auto wrap=__shfl_sync(0xffffffffu,first,t&7);
        const auto a=read8(d,one,tid,p.adjacent);
        const auto b=read8(d,two,tid,p.two);
        const auto c=read8(d,three,tid,p.side);
        const auto v=read8(d,up,tid,p.up);
        const auto w=read8(d,wrap,tid,p.wrap);
        unsigned best=kBad;
        #pragma unroll
        for(unsigned j=0;j<4;++j){
            unsigned shift=(j&1)*8;
            unsigned u=packed(p,(j<2?a.x:a.y)>>shift,(j<2?b.x:b.y)>>shift,
                              (j<2?c.x:c.y)>>shift,(j<2?v.x:v.y)>>shift,
                              (j<2?w.x:w.y)>>shift);
            unsigned k=(j/2)*4+(j&1);
            if(live&(1u<<k)) best=min(best,key(u&65535u,tid*kLocal+k));
            if(live&(4u<<k)) best=min(best,key(u>>16,tid*kLocal+k+2));
        }
        unsigned ballot=__reduce_min_sync(0xffffffffu,best);
        auto* slot=votes[t&1];
        if(lane==0) slot[tid>>5]=ballot;
        // The next step writes the other table. This barrier publishes
        // all 16 votes and retires the previous step's readers.
        __syncthreads();
        unsigned pick=lane<kThreads/32 ? slot[lane] : kBad;
        unsigned label=__reduce_min_sync(0xffffffffu,pick)&kMask;
        if(tid==label/kLocal){
            live&=~(1u<<(label%kLocal));
            out[t]=uint16_t(label);
        }
        // Each warp keeps the last eight and first eight labels in lanes
        // zero through seven, with equal indices eight positions apart.
        if(lane==(t&7)){
            recent=label;
            if((t&255)<8) first=label;
        }
        three=two;two=one;one=label;
    }
}
#endif
} // namespace linear_cover
