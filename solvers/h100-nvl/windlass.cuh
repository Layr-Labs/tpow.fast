#pragma once
#include <stdint.h>

// Windlass: split the sorted table into a 64 KiB hot plane per 1024
// vertices and a rectangular spill plane. A CTA holds the entire hot
// plane for eight independent walkers. Based on the ordering key and
// distributed mark set from Warpweft (1ac58477).
namespace windlass {
constexpr unsigned resident_bytes=1024*32*sizeof(uint16_t);
#ifdef __CUDACC__
#define WL_FN __host__ __device__
#else
#define WL_FN
#endif
WL_FN constexpr unsigned owner(unsigned c) { return c&31; }
WL_FN constexpr unsigned bit(unsigned c) { return 1u<<(c>>5); }
WL_FN constexpr unsigned key(unsigned d,unsigned c) { return (d<<10)|c; }
WL_FN constexpr unsigned addr(unsigned row,unsigned k) {
    return k<32 ? row*32+k : 32768+row*992+k-32;
}
#undef WL_FN
#ifdef __CUDACC__
__global__ void __launch_bounds__(128)
pages(const uint8_t* __restrict__ d, uint16_t* __restrict__ adj) {
    using Sort=cub::BlockRadixSort<unsigned,128,8>;
    __shared__ typename Sort::TempStorage scratch;
    unsigned t=threadIdx.x, i=blockIdx.x;
    auto bytes=reinterpret_cast<const uint64_t*>(d+i*1024)[t];
    unsigned keys[8];
    #pragma unroll
    for (unsigned j=0;j<8;++j) keys[j]=key((bytes>>(8*j))&255,8*t+j);
    // Stable on the eight price bits, so channel breaks ties.
    Sort(scratch).SortBlockedToStriped(keys,10,18);
    adj+=(i/1024)*1024*1024;
    #pragma unroll
    for (unsigned j=0;j<8;++j) adj[addr(i%1024,j*128+t)]=keys[j]&1023;
}

__global__ void __launch_bounds__(256)
walk(const uint16_t* __restrict__ adj, uint16_t* __restrict__ perm) {
    extern __shared__ __align__(16) uint16_t hot[];
    unsigned t=threadIdx.x, lane=t%32, start=blockIdx.y*8+t/32;
    unsigned group=blockIdx.x;
    adj+=group*1024*1024;
    perm+=start*16384+group*1024;
    // 16 fully coalesced segments per thread. Shared memory becomes
    // read-only until all eight walks finish; no CTA barrier in the loop.
    for (unsigned i=t;i<resident_bytes/16;i+=256)
        reinterpret_cast<uint4*>(hot)[i]=reinterpret_cast<const uint4*>(adj)[i];
    __syncthreads();
    unsigned cur=start*32, used=0;
    #pragma unroll 1
    for (unsigned j=0;j<1024;++j) {
        if (!lane) perm[j]=uint16_t((group%4)*1024+cur);
        if (j==1023) break;
        if (lane==owner(cur)) used|=bit(cur);
        // The self edge may tie the first neighbor; mark BEFORE lookup.
        unsigned c=hot[addr(cur,lane)];
        unsigned marks=__shfl_sync(~0u,used,owner(c));
        unsigned ok=__ballot_sync(~0u,!(marks&bit(c)));
        #pragma unroll 1
        for (unsigned k=32;!ok && k<1024;k+=32) {
            c=adj[addr(cur,k+lane)];
            marks=__shfl_sync(~0u,used,owner(c));
            ok=__ballot_sync(~0u,!(marks&bit(c)));
        }
        // Each row lists all vertices. Until the last emission at
        // least one lane must have found a successor.
        cur=__shfl_sync(~0u,c,__ffs(ok)-1);
    }
}
#endif
} // namespace windlass
