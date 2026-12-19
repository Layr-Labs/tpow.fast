#pragma once
// Telltale: choose octet poses jointly in the two matrices which consume
// a hidden channel. An octet is a column of the physical 64-byte wire:
// logical indices 8*c + 2*i + p become physical indices 2*c + 16*i + p.
// Hence the N1/N8 edges are horizontal, K16/K32 edges are vertical.
// Distances use canonical bytes: a common independent row permutation of
// the second matrix cannot change the distance between two of its columns.
namespace lattice {
__global__ void transpose(const int8_t* in, int8_t* out) {
    __shared__ int8_t tile[32][36];
    unsigned x=threadIdx.x, y=threadIdx.y;
    unsigned base=blockIdx.z*4096*4096, r=blockIdx.y*32, c=blockIdx.x*32;
    for(unsigned j=y;j<32;j+=8) tile[j][x]=in[base+(r+j)*4096+c+x];
    __syncthreads();
    for(unsigned j=y;j<32;j+=8) out[base+(c+j)*4096+r+x]=tile[x][j];
}
// Solve the exact assignment of eight labels with horizontal N1 + N8
// and vertical K16 + K32 neighbors fixed. Checkerboard colors never
// share an edge. Only interior octets are updated, so the N1 seam at
// the end of a 64-byte line never moves. Protect the original N score.
__device__ __forceinline__ unsigned permute(unsigned rank) {
    unsigned free=0x76543210u, order=0;
    #pragma unroll
    for(int i=0;i<7;++i) {
        unsigned shift=4*(rank%(8-i)), mask=(1u<<shift)-1;
        order|=((free>>shift)&15)<<(4*i);
        free=(free&mask)|((free>>4)&~mask);
        rank/=8-i;
    }
    return order|(free<<28);
}
struct Cost {
    unsigned n[64], k[64], hn[64], vk[64];
    __device__ __forceinline__ uint2 eval(unsigned code) const {
        unsigned a=0,b=0;
        #pragma unroll
        for(int i=0;i<8;i++) {
            unsigned x=(code>>(4*i))&7;
            a+=hn[8*i+x]; b+=vk[8*i+x];
            if(i>=1) a+=(6+(i&1))*n[x*8+((code>>(4*i-4))&7)];
            if(i>=2) b+=k[x*8+((code>>(4*i-8))&7)];
            if(i>=4) b+=k[x*8+((code>>(4*i-16))&7)];
        }
        return make_uint2(a,b);
    }
};
__global__ void assign(const uint16_t* n,const uint16_t* k,uint16_t* p,int color) {
    const int t=threadIdx.x, block=blockIdx.y, row=1+blockIdx.x/3;
    const int col=1+2*(blockIdx.x%3)+((row+color)&1);
    p+=1024*block+64*row+8*col;
    n+=block*1024*1024; k+=block*1024*1024;
    __shared__ Cost cost;
    __shared__ uint16_t labels[8];
    __shared__ unsigned long long result[8];
    if(t<64) {
        int i=t/8,x=t%8;
        if(i==0) labels[x]=p[x];
        const uint16_t* a=n+1024*(p[x]&1023);
        const uint16_t* b=k+1024*(p[x]&1023);
        cost.n[8*x+i]=a[p[i]&1023]; cost.k[8*x+i]=b[p[i]&1023];
        unsigned adj=a[p[i-8]&1023]+a[p[i+8]&1023];
        if(i==0) adj+=a[p[-1]&1023];
        if(i==7) adj+=a[p[8]&1023];
        cost.hn[t]=6*adj;
        unsigned wrap=b[p[i<4?i-64+4:i+64-4]&1023];
        if(i<2) wrap+=b[p[i-64+6]&1023];
        if(i>=6) wrap+=b[p[i+64-6]&1023];
        cost.vk[t]=wrap;
    }
    __syncthreads();
    unsigned bound=cost.eval(0x76543210u).x;
    unsigned long long best=~0ull;
    #pragma unroll 1
    for(int rank=t;rank<40320;rank+=256) {
        uint2 z=cost.eval(permute(rank));
        if(z.x<=bound) {
            unsigned long long key=(static_cast<unsigned long long>(z.x+6*z.y)<<16)|rank;
            if(key<best) best=key;
        }
    }
    for(int i=16;i;i/=2) {
        auto other=__shfl_down_sync(~0u,best,i);
        if(other<best) best=other;
    }
    if(!(t%32)) result[t/32]=best;
    __syncthreads();
    if(t<8) {
        best=result[0];
        for(int i=1;i<8;i++) if(result[i]<best) best=result[i];
        p[t]=labels[(permute(unsigned(best)&65535u)>>(4*t))&7];
    }
}
inline void route(const uint16_t* n,const uint16_t* k,uint16_t* p,cudaStream_t st) {
    for(int color=0;color<2;color++) assign<<<dim3(42,12),256,0,st>>>(n,k,p,color);
}
} // namespace lattice
