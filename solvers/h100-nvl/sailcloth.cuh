#pragma once
// Fold W1's K axis into a second row image. It drives the unrestrained
// embedding permutation. Place both members on the same K32 instruction,
// exactly sixteen bytes apart, rather than changing an activation store.
__global__ void fold_k(const int8_t* w,int8_t* keys) {
    __shared__ int8_t tile[32][33];
    unsigned x=threadIdx.x,y=threadIdx.y;
    unsigned r=blockIdx.y*32,c=blockIdx.x*32;
    #pragma unroll
    for(unsigned j=y;j<32;j+=8) tile[j][x]=w[(r+j)*4096+c+x];
    __syncthreads();
    #pragma unroll
    for(unsigned j=y;j<32;j+=8) keys[(c+j)*4096+r+x]=tile[x][j];
}

// Keep Brig's P0 K16 pairs, separate from the four N1 tours.
__global__ void pair_input(const uint16_t* costs,uint16_t* perm) {
    const unsigned t=threadIdx.x;
    __shared__ unsigned votes[2][8];
    unsigned used=0,tip=0;
    #pragma unroll 1
    for(unsigned i=0;i<4096;++i) {
        unsigned best=~0u;
        if(!(i&1)) {
            if(used!=65535) best=t*16+__ffs(int(~used))-1;
        } else {
            #pragma unroll
            for (unsigned j=0;j<16;++j) {
                unsigned id=t*16+j;
                if(!(used&(1u<<j))) best=min(best,unsigned(costs[tip*4096+id])*4096+id);
            }
        }
        best=__reduce_min_sync(~0u,best);
        if(!(t&31)) votes[i&1][t/32]=best;
        __syncthreads();
        tip=__reduce_min_sync(~0u,votes[i&1][t&7])&4095;
        if(t==tip/16) used|=1u<<(tip%16);
        if(!t) perm[(i&~3u)|((i&1)<<1)|((i&2)>>1)]=tip;
    }
}

// W0 and b0 remain canonical for independent CPU arithmetic.
__global__ void sew_embed(const int8_t* w,const uint32_t* b,const uint16_t* order,
                          int8_t* dst,uint32_t* bias) {
    unsigned t=blockIdx.x*blockDim.x+threadIdx.x;
    unsigned r=t/4,k=t%4,src=order[r];
    reinterpret_cast<uint4*>(dst)[t]=reinterpret_cast<const uint4*>(w)[4*src+k];
    if(!k) bias[r]=b[src];
}
