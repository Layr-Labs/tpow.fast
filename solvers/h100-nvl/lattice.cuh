#pragma once
// Gunwale: choose octet poses jointly in the two matrices which consume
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
struct Board {
    const uint16_t *n, *k, *path;
    __device__ unsigned get(int q,unsigned s,unsigned i) const {
        return path[8*q+((s+((s&8)?8-i:i))&7)]&1023u;
    }
    // Internal N1 links (including hot pairs), and within-line K16/K32.
    __device__ unsigned local(int q,unsigned s) const {
        unsigned sum=0;
        #pragma unroll
        for(int i=0;i<8;i++) {
            auto a=get(q,s,i)*1024;
            if(i>=1) sum+=(6+(i&1))*n[a+get(q,s,i-1)];
            if(i>=2) sum+=6*k[a+get(q,s,i-2)];
            if(i>=4) sum+=6*k[a+get(q,s,i-4)];
        }
        return sum;
    }
    // Price each crossing edge once at its destination. Horizontal
    // covers the seam plus all eight lag links, vertical the six wraps.
    template<bool Vertical>
    __device__ unsigned crossing(int q,unsigned a,unsigned b) const {
        unsigned sum=0;
        if constexpr(Vertical) {
            #pragma unroll
            for(int i=0;i<4;i++) {
                auto j=get(q,b,i)*1024;
                sum+=k[j+get(q-8,a,i+4)];
                if(i<2) sum+=k[j+get(q-8,a,i+6)];
            }
        } else {
            sum=n[get(q-1,a,7)*1024+get(q,b,0)];
            #pragma unroll
            for(int i=0;i<8;i++) sum+=n[get(q-1,a,i)*1024+get(q,b,i)];
        }
        return 6*sum;
    }
};

// One CTA per strip. Only strips of a single color run in one launch.
// End columns of each 64B line stay fixed, including the horizontal seam
// to the next line. Block-end lines stay fixed to preserve outside K links.
__global__ void rows(const uint16_t* n,const uint16_t* k,uint16_t* p,unsigned color) {
    const unsigned block=blockIdx.y, t=threadIdx.x, a=t%16, b=t/16;
    const int base=8*(2*blockIdx.x+color+1);
    p+=1024*block;
    Board f{n+block*1024*1024,k+block*1024*1024,p};
    __shared__ unsigned cost[2][16],parent[8][16],chosen[8];
    if(t<16) cost[0][t]=t?0x40000000u:0;
    __syncthreads();
    #pragma unroll 1
    for(int j=1;j<=7;j++) {
        int q=base+j;
        unsigned z=cost[(j-1)&1][a]+f.crossing<false>(q,a,b);
        // Each half warp owns one destination and its sixteen predecessors.
        unsigned mask=(t&16)?0xffff0000u:0xffffu;
        unsigned best=__reduce_min_sync(mask,z);
        unsigned sel=__ballot_sync(mask,z==best);
        if(a==0) {
            parent[j][b]=(__ffs(sel)-1)&15;
            cost[j&1][b]=best+f.local(q,b)+f.crossing<true>(q,0,b)
                                           +f.crossing<true>(q+8,b,0);
        }
        __syncthreads();
    }
    if(!t) {
        chosen[7]=0;
        for(int j=7;j>0;--j) chosen[j-1]=parent[j][chosen[j]];
    }
    __syncthreads();
    unsigned row=base+t/8;
    unsigned val=t<64 ? f.get(row,chosen[t/8],t%8):0;
    __syncthreads();
    if(t>=8 && t<56) p[base*8+t]=uint16_t((block%4)*1024+val);
}
inline void route(const uint16_t* n,const uint16_t* k,uint16_t* p,cudaStream_t st) {
    for(unsigned color=0;color<2;color++) rows<<<dim3(7,12),256,0,st>>>(n,k,p,color);
}
} // namespace lattice
