#pragma once
// Portolan. No scatter in the four long products: do all K routing on
// the embedding boundary. Weave the 32 K32 rails of W1 into 16 K16
// pairs. Reversing a rail never changes its internal XOR cost.
namespace portolan {
__global__ void transpose(const uint8_t* w,uint8_t* wt) {
    __shared__ uint8_t a[32][36];
    unsigned r=blockIdx.y*32,c=blockIdx.x*32,x=threadIdx.x,y=threadIdx.y;
    for(int i=y;i<32;i+=8) a[i][x]=w[(r+i)*4096+c+x];
    __syncthreads();
    for(int i=y;i<32;i+=8) wt[(c+i)*4096+r+x]=a[x][i];
}
// Distance to the same or reversed string of 128 channels. Two
// orientations suffice because reflection is an isometry.
__global__ void price(const unsigned* wt,const uint16_t* perm,uint2* d) {
    unsigned a=blockIdx.x,b=blockIdx.y,t=threadIdx.x;
    if(a>=b) return;
    unsigned same=0,flip=0;
    for(unsigned i=t;i<128*1024;i+=256) {
        int k=i/1024,v=i%1024;
        unsigned p=wt[perm[128*a+k]*1024+v];
        same+=__popc(p^wt[perm[128*b+k]*1024+v]);
        flip+=__popc(p^wt[perm[128*b+127-k]*1024+v]);
    }
    __shared__ uint2 sums[8];
    same=__reduce_add_sync(~0u,same);flip=__reduce_add_sync(~0u,flip);
    if(!(t&31)) sums[t/32]=make_uint2(same,flip);
    __syncthreads();
    if(!t){
        same=flip=0;
        for(int i=0;i<8;i++){same+=sums[i].x;flip+=sums[i].y;}
        d[a*32+b]=d[b*32+a]=make_uint2(same,flip);
    }
}
// Each warp owns one cyclic choice of first endpoint. Compete for
// complete matchings, not just independent cheapest incident edges.
__global__ void weave(const uint2* cost,const uint16_t* rails,uint16_t* map) {
    unsigned lane=threadIdx.x%32, warp=threadIdx.x/32;
    __shared__ unsigned label[32][33],sum[32];
    unsigned used=0, total=0;
    for(unsigned j=0;j<16;j++) {
        int a=(warp+__ffs(~__funnelshift_r(used,used,warp))-1)&31;
        used|=1u<<a;
        auto e=(used>>lane)&1 ? make_uint2(0,0):cost[32*a+lane];
        unsigned key=(min(e.x,e.y)<<6)+(lane*2)+(e.y<e.x);
        unsigned best=__reduce_min_sync(~0u,(used>>lane)&1 ? ~0u:key);
        used|=1u<<((best>>1)&31);
        total+=best>>6;
        if(!lane){label[warp][j]=2*a;label[warp][16+j]=best&63;}
    }
    if(!lane) sum[warp]=total;
    __syncthreads();
    unsigned low=__reduce_min_sync(~0u,sum[lane]);
    unsigned win=__ffs(__ballot_sync(~0u,low==sum[lane]))-1;
    unsigned src=label[win][lane];
    for(unsigned k=warp;k<128;k+=32)
        map[wire::logical(32*k+lane)]=rails[128*(src/2)+((src&1)?127-k:k)];
}
// Separate canonical embedding for the VNNI fork (Brig c05d626).
__global__ void embed_map(const int8_t* w,const uint32_t* b,const uint16_t* map,
                          int8_t* dst,uint32_t* bias) {
    unsigned t=blockIdx.x*blockDim.x+threadIdx.x;
    unsigned r=t/4,k=t%4,src=map[r];
    reinterpret_cast<uint4*>(dst)[t]=reinterpret_cast<const uint4*>(w)[4*src+k];
    if(!k) bias[r]=b[src];
}
}
