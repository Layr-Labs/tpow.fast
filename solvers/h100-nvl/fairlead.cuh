#pragma once
// A column-local reduction compiler. Each consecutive pair of K128 panels
// has eight K32 planes. Change the B image at construction, never the X
// wire or the output order. Pack the *other* operand's descriptor deltas
// after the dense matrix. Warpgroup descriptors stay 16B aligned.
namespace fairlead {
constexpr unsigned planes=8, slots=16, columns=16;
constexpr unsigned words=slots*planes/2;
constexpr unsigned matrix=4096*4096;
constexpr unsigned extra=columns*words*4;
static_assert(words==64 && TPOW_W_SWIZZLE==32 && kWBytes==32768);

// Low bits of the X descriptor, in units of 16 bytes from the start
// of the stage (the X base already selects the warpgroup).
__host__ __device__ constexpr unsigned xstep(unsigned p) {
    return (p>>2)*(kPanelBytes/16)+((p>>1)&1)*256+(p&1)*2;
}
__host__ __device__ constexpr unsigned bword(unsigned p,unsigned n,unsigned k) {
    return (p/4)*(4096*128/4)+wire::panel_byte<32>(n,(p%4)*32+4*k)/4;
}
// One bit per radix-four selector, plus a second rail for the high bit.
__host__ __device__ constexpr unsigned rails(unsigned x) {
    return ((x^(x<<1))&0x55555555u)|(x&0xaaaaaaaau);
}
__host__ __device__ constexpr unsigned weight(unsigned k) {
    // k enumerates all rows followed by eight wrap rows, eight words/row.
    return k<2048?1u:(k<2112?32u:256u);
}
__host__ __device__ constexpr unsigned tail(unsigned k) {
    return k<2048?k/8:(k<2112?k/8-8:255);
}
__host__ __device__ constexpr unsigned head(unsigned k) {
    return k<2048?k/8:(k<2112?k/8-256:0);
}

// Retain one directed optimum for every nonempty subset and possible
// endpoint. Low bits are the predecessor. Edge cost <= 393216, so the
// encoded seven-edge key is strictly below UINT32_MAX.
__host__ __device__ inline unsigned extend(unsigned mask,unsigned j,
        const unsigned (*edges)[8],const unsigned (*dp)[8]) {
    const unsigned rest=mask^(1u<<j);
    if (!rest) return 0;
    unsigned best=~0u;
    for (unsigned i=0;i<8;++i) if(rest&(1u<<i)) {
        unsigned v=((dp[rest][i]&~7u)+(edges[i][j]<<3))|i;
        if(v<best) best=v;
    }
    return best;
}
__host__ __device__ constexpr unsigned physical(unsigned q,bool reverse) {
    return q^(reverse?4u:0u);
}
#ifdef __CUDACC__
__global__ void __launch_bounds__(256) compile(int8_t* w1,int8_t* w2,int8_t* w3,int8_t* w4) {
    const unsigned col=blockIdx.x,pair=blockIdx.y,l=3-blockIdx.z;
    const bool reverse=l==3 && TPOW_HEAD_WGMMA;
    int8_t* mat=l==0?w1:l==1?w2:l==2?w3:w4;
    auto* table=reinterpret_cast<unsigned*>(mat+matrix)+col*words+pair*4;
    auto* src=reinterpret_cast<unsigned*>(mat+(pair*2*4096+col*256)*128);
    unsigned tid=threadIdx.x, lane=tid%32,from=tid/32;
    __shared__ unsigned edges[8][8],dp[256][8],perm[8];
    unsigned cost[8]={};
    // Compare like wires in the next plane, plus the actual directed
    // end-to-start transitions across 256 columns at N+8 and N+1.
    #pragma unroll 1
    for (unsigned i=lane;i<2120;i+=32) {
        const auto a=src[bword(from,tail(i),i%8)];
        #pragma unroll
        for(unsigned j=0;j<8;++j) {
            const auto b=src[bword(j,head(i),i%8)];
            cost[j]+=weight(i)*(__popc(a^b)+__popc(rails(a^b)));
        }
    }
    #pragma unroll
    for(unsigned j=0;j<8;++j) {
        unsigned v=__reduce_add_sync(0xffffffffu,cost[j]);
        if(!lane) edges[from][j]=v;
    }
    __syncthreads();
    for (unsigned n=1;n<=8;++n) {
        if(unsigned(__popc(tid))==n) {
            for(unsigned ends=tid;ends;ends&=ends-1) {
                unsigned j=__ffs(ends)-1;
                dp[tid][j]=extend(tid,j,edges,dp);
            }
        }
        __syncthreads();
    }
    if(!tid) {
        unsigned last=0,mask=255;
        for(unsigned i=1;i<8;++i) if(dp[255][i]<dp[255][last]) last=i;
        for(int q=7;q>=0;--q) {
            perm[q]=last;
            unsigned prev=dp[mask][last]&7;
            mask^=1u<<last;last=prev;
        }
    }
    __syncthreads();
    if(tid<4) table[tid]=xstep(perm[2*tid])|(xstep(perm[2*tid+1])<<16);
    // One owner for each intra-plane word offset across all eight planes.
    // Each lane reads its whole cycle before writing any of its members.
    unsigned order[8];
    #pragma unroll
    for(unsigned q=0;q<8;++q) order[q]=perm[q];
    #pragma unroll 1
    for(unsigned i=tid;i<2048;i+=256) {
        unsigned data[8];
        #pragma unroll
        for(unsigned q=0;q<8;++q) data[q]=src[bword(order[q],0,0)+i];
        #pragma unroll
        for(unsigned q=0;q<8;++q) src[bword(physical(q,reverse),0,0)+i]=data[q];
    }
}
#endif
} // namespace fairlead
