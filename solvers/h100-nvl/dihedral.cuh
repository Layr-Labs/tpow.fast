#pragma once
// A quad may be shifted cyclically or reflected. Its local, incoming
// seam and incoming N8 contributions depend only on three orientations.
// 7:6 hot pairs and stride-8 inspired by 0xChqrles 8b4068ac.
__device__ __forceinline__ int port4(int pose,int slot) {
    return (pose+((pose&4)?-slot:slot))&3;
}

// One thread per (previous, current) pair. Store both matrices in the
// same vector; the row in the second one names the two-back orientation.
__global__ void price4(const uint16_t* table,const uint16_t* path,uint2* prices) {
    int state=threadIdx.x&63,u=state/8,v=state%8;
    int q=blockIdx.x*4+threadIdx.x/64;
    table+=blockIdx.y*4096*4096;
    path+=blockIdx.y*4096+4*q;
    auto edge=[&](int a,int b) { return unsigned(table[path[a]*4096+path[b]]); };
    unsigned n1=0,n8=0;
    #pragma unroll
    for(int i=0;i<4;++i) {
        int to=port4(v,i);
        if(i) n1+=(i==2 ? 6 : 7)*edge(port4(v,i-1),to);
        else if(q) n1+=6*edge(port4(u,3)-4,to);
        if(q>1) n8+=6*edge(port4(u,i)-8,to);
    }
    prices[(blockIdx.y*1024+q)*64+state]=make_uint2(n1,n8);
}

// V_q(u,v) = c_q(u,v) + min_p [ V_{q-1}(p,u) + h_q(p,v) ].
// No warp-local pruning or truncation. The largest path is bounded by
// 1024*(26+24)*32768 < 2^31. Save predecessor codes in global scratch.
__global__ void choose4(const uint2* prices,uint8_t* prev,uint16_t* path) {
    unsigned t=threadIdx.x,u=t/8,v=t%8;
    prices+=blockIdx.x*65536;
    prev+=blockIdx.x*65536;
    path+=blockIdx.x*4096;
    __shared__ unsigned dp[2][64], bridges[64], last[2];
    __shared__ uint16_t order[1024];
    dp[1][t]=0;
    #pragma unroll 1
    for(int q=0;q<1024;++q) {
        auto link=prices[64*q+t];
        bridges[t]=link.y;
        __syncthreads();
        unsigned best=~0u,index=0;
        #pragma unroll
        for(unsigned k=0;k<8;++k) {
            unsigned val=dp[1-(q&1)][k*8+u]+bridges[k*8+v];
            if(val<best) {best=val;index=k;}
        }
        dp[q&1][t]=best+link.x;
        prev[q*64+t]=index;
        __syncthreads();
    }
    unsigned value=dp[1][t];
    auto win=__reduce_min_sync(~0u,value);
    auto mask=__ballot_sync(~0u,value==win);
    if(!(t&31)) last[t/32]=t+__ffs(mask)-1;
    __syncthreads();
    if(!t) {
        unsigned state=dp[1][last[0]]<=dp[1][last[1]] ? last[0] : last[1];
        for(int q=1023;q>=0;--q) {
            order[q]=state&7;
            state=8*prev[64*q+state]+state/8;
        }
    }
    __syncthreads();
    for(int q=t;q<1024;q+=64) {
        auto* quad=reinterpret_cast<ushort4*>(path+4*q);
        ushort4 original=*quad;
        auto at=[&](int i) {
            int j=port4(order[q],i);
            return j<2 ? (j?original.y:original.x) : (j==2?original.z:original.w);
        };
        *quad=make_ushort4(at(0),at(1),at(2),at(3));
    }
}
