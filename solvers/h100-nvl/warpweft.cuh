#pragma once
#include <stdint.h>

// An adjacency page is ordered by the original quantized distance, then
// canonical local channel. The identities alone suffice on the dependent
// path. Thirty-two owner registers represent the whole visited set.
namespace weft {
#ifdef __CUDACC__
#define WEFT_FN __device__ __host__
#else
#define WEFT_FN
#endif
WEFT_FN constexpr unsigned owner(unsigned c) { return c & 31; }
WEFT_FN constexpr unsigned bit(unsigned c) { return 1u << (c >> 5); }
WEFT_FN constexpr unsigned key(unsigned distance, unsigned c) {
    return (distance << 10) | c;
}
#undef WEFT_FN

#ifdef __CUDACC__
// Sort the 1024 distinct keys by just the eight distance bits: the
// initial blocked key order already breaks ties by ascending channel.
__global__ void __launch_bounds__(128)
pages(const uint8_t* __restrict__ cost, uint16_t* __restrict__ adj) {
    using Sort = cub::BlockRadixSort<unsigned,128,8>;
    __shared__ typename Sort::TempStorage scratch;
    unsigned row=blockIdx.x*1024, t=threadIdx.x;
    uint64_t bytes=reinterpret_cast<const uint64_t*>(cost+row)[t];
    unsigned keys[8];
    #pragma unroll
    for (unsigned i=0;i<8;++i) keys[i]=key((bytes>>(8*i))&255,8*t+i);
    Sort(scratch).SortBlockedToStriped(keys,10,18);
    #pragma unroll
    for (unsigned i=0;i<8;++i) adj[row+i*128+t]=keys[i]&1023;
}

// Warp y follows its own walk. A ballot picks the first unvisited
// channel in a sorted line; exhausted lines advance in lockstep. The
// current channel is marked before reading its own adjacency page.
__global__ void __launch_bounds__(128)
walk(const uint16_t* __restrict__ adj, uint16_t* __restrict__ perm) {
    unsigned lane=threadIdx.x&31, start=blockIdx.y*4+(threadIdx.x>>5);
    unsigned first=1024*blockIdx.x, used=0, cur=start*32;
    perm+=start*16384+first;
    adj+=first*1024;
    #pragma unroll 1
    for (unsigned i=0;i<1024;++i) {
        if (!lane) perm[i]=uint16_t((first&4095)+cur);
        if (i==1023) break;
        if (lane==owner(cur)) used|=bit(cur);
        #pragma unroll 1
        for (unsigned pos=0;pos<1024;pos+=32) {
            unsigned c=adj[cur*1024+pos+lane];
            unsigned owners=__shfl_sync(0xffffffffu,used,owner(c));
            unsigned available=__ballot_sync(0xffffffffu,!(owners&bit(c)));
            if (available) {
                cur=__shfl_sync(0xffffffffu,c,__ffs(available)-1);
                break;
            }
        }
    }
}
#endif
}
