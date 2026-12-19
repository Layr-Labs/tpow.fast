#pragma once
// Ripplecut: score reversals against the elected and oriented path, then
// solve a weighted interval packing problem on the winning cuts. No terms
// from other layers. Endpoints stay fixed for both N1 and N8 joins.
namespace ripple {
#ifdef __CUDACC__
#define RIPPLE_HD __host__ __device__ __forceinline__
#else
#define RIPPLE_HD inline
#endif
// Reverse [a,b), with a,b of the same parity. Reflection sends an
// internal adjacent edge ending at i to one ending at a+b-i; even the
// 7:6 weights are preserved. Exactly min(8,b-a) lag edges cross each
// cut with one incident vertex inside. Edges spanning both are fixed.
RIPPLE_HD unsigned bid(const uint16_t* d,const uint16_t* path,int a,int b) {
    auto edge=[&](int i,int j){return int(d[1024*(path[i]&1023)+(path[j]&1023)]);};
    int h=edge(a-1,a)+edge(b-1,b)-edge(a-1,b-1)-edge(a,b);
    if(h<0) return 0;
    int lag=0;
    for(int q=0;q<8 && q<b-a;++q) {
        int l=a-8+q, r=b+7-q, x=a+q, y=b-1-q;
        lag+=edge(l,x)+edge(r,y)-edge(l,y)-edge(r,x);
    }
    if(lag<0) return 0;
    unsigned gain=(6+(a&1))*h+6*lag;
    // At most (2*7+16*6)*32768, fits in 22 bits. Prefer the
    // shorter interval on ties, leaving room for earlier winners.
    return gain ? (gain<<10)|unsigned(a) : 0;
}
#undef RIPPLE_HD
#ifdef __CUDACC__
// One CTA per right cut. Pairwise dominance before reduction avoids
// scoring most of the long seams in nearest-neighbor chains.
__global__ void cuts(const uint16_t* raw,const uint16_t* path,unsigned* offers) {
    unsigned g=blockIdx.y,b=blockIdx.x+10,t=threadIdx.x;
    __shared__ uint16_t labels[1024];
    __shared__ unsigned partial[8];
    for(unsigned i=t;i<1024;i+=256) labels[i]=path[g*1024+i];
    __syncthreads();
    unsigned best=0;
    for(unsigned a=8+(b&1)+2*t;a<b;a+=512)
        best=max(best,bid(raw+g*1024*1024,labels,a,b));
    best=__reduce_max_sync(~0u,best);
    if(!(t&31)) partial[t/32]=best;
    __syncthreads();
    if(t<32) {
        best=__reduce_max_sync(~0u,partial[t&7]);
        if(!t) offers[g*1024+b]=best;
    }
}
// The per-cut winner is a sparsifier. DP is exact on that subset.
// Leave eight stationary labels between any two accepted intervals:
// no changed edge can then have endpoints in two different moves.
__global__ void pack(const unsigned* offers,uint16_t* path) {
    unsigned g=blockIdx.x,t=threadIdx.x;
    __shared__ unsigned offer[1024],dp[1024];
    __shared__ uint16_t pred[1024],old[1024];
    path+=g*1024;
    for(unsigned b=t;b<1024;b+=256) {
        old[b]=path[b];
        offer[b]=(b>=10 && b<=1016)?offers[g*1024+b]:0;
    }
    __syncthreads();
    if(!t) {
        unsigned best=0,head=0;
        for(unsigned b=0;b<=1016;++b) {
            unsigned e=offer[b];
            if(e) {
                unsigned v=dp[(e&1023)-8]+(e>>10);
                if(v>best) { best=v; head=b; }
            }
            dp[b]=best;
            pred[b]=head;
        }
    }
    __syncthreads();
    for(unsigned b=pred[1016];b;) {
        unsigned a=offer[b]&1023;
        for(unsigned j=a+t;j<b;j+=256) path[j]=old[a+b-1-j];
        b=pred[a-8];
    }
}
#endif
}
