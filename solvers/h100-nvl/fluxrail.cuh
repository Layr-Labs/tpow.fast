#pragma once
// Fluxrail: solve on the producer's 16-byte store packets, not on output
// neurons. Each 64B line retains its four packets, in any of 24 orders.
// The two smaller strides couple to the preceding line's trailing packets.
#include "schedule.cuh"
#ifdef __CUDACC__
#define FLUX_HD __host__ __device__
#else
#define FLUX_HD
#endif
namespace flux {
constexpr unsigned width=256, rows=4096;
struct Packet { unsigned a,b,c,d; };
FLUX_HD constexpr unsigned channel(unsigned p,unsigned byte) {
    return p/4*64 + p%4*2 + byte/2*8 + byte%2;
}
FLUX_HD constexpr unsigned router(unsigned p) {
    return (p/8)*tpow_schedule::kActStride+((p/4)&1)*4096+(p%4)*16;
}
// The 24 directed Hamiltonian paths inside a line. Index zero is identity.
FLUX_HD inline Packet orbit(unsigned line,unsigned pose) {
    unsigned a=pose/6, b=pose/2%3;
    b+=b>=a;
    unsigned k=6-a-b;
    unsigned lo=(a && b)?0:1+unsigned(a==1 || b==1);
    unsigned c=pose%2?k-lo:lo,base=4*line;
    return {base+a,base+b,base+c,base+k-c};
}
FLUX_HD constexpr unsigned rails(unsigned x) {
    // Radix-4 sign and adjacent change rails. The implicit bit below
    // bit zero is zero for EACH byte, not bit 7 of the previous weight.
    return x^((x<<1)&0x54545454u);
}
FLUX_HD inline unsigned cost(const unsigned* g,Packet x,Packet y,bool join) {
    auto d=[&](unsigned a,unsigned b) {return g[a*width+b];};
    unsigned v=d(y.a,y.b)+d(y.b,y.c)+d(y.c,y.d)+d(y.a,y.c)+d(y.b,y.d);
    if(join) v+=d(x.d,y.a)+d(x.c,y.a)+d(x.d,y.b)+d(x.a,y.a)+d(x.b,y.b)+d(x.c,y.c)+d(x.d,y.d);
    return v;
}
#ifdef __CUDACC__
// Transpose two entire weight rows in one CTA. Read each byte globally
// once, apply the incoming N permutation in shared memory, then emit
// consecutive 32B signatures. A warp of gram reads eight at once.
__global__ void signatures(const uint8_t* raw,const uint16_t* perm,uint2* sig) {
    __shared__ __align__(16) uint8_t stage[2*rows];
    unsigned l=blockIdx.y,p=threadIdx.x,row=blockIdx.x*2;
    auto w=raw+((l+1)*rows+row)*rows;
    auto idx=perm+l*rows;
    #pragma unroll
    for(unsigned i=0;i<2;++i) {
        unsigned off=p+i*width;
        reinterpret_cast<uint4*>(stage)[off]=reinterpret_cast<const uint4*>(w)[off];
    }
    __syncthreads();
    #pragma unroll
    for(unsigned j=0;j<4;++j) {
        unsigned u=0,v=0;
        #pragma unroll
        for(unsigned k=0;k<4;++k) {
            unsigned offset=idx[channel(p,4*j+k)];
            u|=unsigned(stage[offset])<<(8*k);
            v|=unsigned(stage[rows+offset])<<(8*k);
        }
        sig[((l*2048+row/2)*width+p)*4+j]=make_uint2(u,v);
    }
}
// Independent of the ordering of N on the receiving matrix. A common N
// permutation simply permutes the summands. Form the full 256 x 256 graph.
__global__ void gram(const uint2* sig,unsigned* graph) {
    unsigned l=blockIdx.z, lane=threadIdx.x%32, t=lane&3, g=lane/4;
    unsigned a=blockIdx.y*32, b=blockIdx.x*32+threadIdx.x/32*8;
    unsigned d[2][2][4]={};
    #pragma unroll 4
    for(unsigned q=0;q<2048;++q) {
        auto read=[&](unsigned r){return sig[((l*2048+q)*width+r+g)*4+t];};
        auto y=read(b);
        #pragma unroll
        for(unsigned i=0;i<2;i++) {
            auto u=read(a+16*i),v=read(a+16*i+8);
            #pragma unroll
            for(unsigned j=0;j<2;j++) {
                auto r=[&](unsigned x){return j?rails(x):x;};
                auto z=d[i][j];
#if defined(__CUDA_ARCH__) && __CUDA_ARCH__>=800
                asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                    "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                    : "+r"(z[0]),"+r"(z[1]),"+r"(z[2]),"+r"(z[3])
                    : "r"(r(u.x)),"r"(r(v.x)),"r"(r(u.y)),"r"(r(v.y)),"r"(r(y.x)),"r"(r(y.y)));
#endif
            }
        }
    }
    #pragma unroll
    for(unsigned i=0;i<2;i++) for(unsigned j=0;j<4;j++) {
        unsigned x=a+16*i+8*(j/2)+g,y=b+t*2+j%2;
        graph[(l*width+x)*width+y]=d[i][0][j]+d[i][1][j];
    }
}
// One warp per start, each lane owns two lines. The 65th tour is the
// physical identity and competes on exactly the same score as the others.
// Each edge <= 2^20, at most 12 edges per step, 64 steps per path.
__global__ void solve(const unsigned* graph,Packet* paths,unsigned* price) {
    unsigned l=blockIdx.y,s=blockIdx.x,t=threadIdx.x;
    auto out=paths+(l*65+s)*64;
    auto g=graph+l*width*width;
    unsigned long long seen=0;
    Packet last{};
    unsigned total=0;
    for(unsigned k=0;k<64;++k) {
        unsigned best=~0u,id=0;
        #pragma unroll 1
        for(unsigned i=0;i<48;++i) {
            unsigned m=t+32*(i/24),pose=i%24;
            if((seen>>m)&1) continue;
            if(s==64 ? (k!=m || pose!=0) : (k==0 && m!=s)) continue;
            unsigned z=cost(g,last,orbit(m,pose),k!=0);
            if(z<best){best=z; id=m*24+pose;}
        }
        unsigned val=__reduce_min_sync(~0u,best);
        unsigned code=__reduce_min_sync(~0u,best==val?id:~0u);
        last=orbit(code/24,code%24);
        seen|=1ull<<(code/24);
        if(!t) out[k]=last;
        total+=val;
    }
    if(!t) price[l*65+s]=total;
}
__global__ void install(const Packet* paths,const unsigned* price,const uint16_t* perm,
                        uint16_t* gather,uint32_t* b1,uint32_t* b2,uint32_t* b3) {
    unsigned t=threadIdx.x,l=blockIdx.x;
    unsigned s=64;
    for(unsigned k=0;k<64;++k) if(price[l*65+k]<price[l*65+s]) s=k;
    Packet line=paths[(l*65+s)*64+t/4];
    unsigned p=t%4==0?line.a:t%4==1?line.b:t%4==2?line.c:line.d;
    auto b=l==0?b1:l==1?b2:b3;
    b[p/16*kBiasWords+256+p%16]=router(t);
    #pragma unroll
    for(unsigned k=0;k<16;++k) gather[l*rows+channel(t,k)]=perm[l*rows+channel(p,k)];
}
#endif
}
#undef FLUX_HD
