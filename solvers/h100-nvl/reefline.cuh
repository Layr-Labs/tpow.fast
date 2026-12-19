#pragma once
// A strip is 128 octets, one 1024-channel BMMA block. After the raw
// walk, reverse any subset of octets as indivisible strings. A flip
// preserves all internal N1, hot pairs and internal K16/K32 links.
// The remaining edges join cells at lag 1 (N1/N8, including line wraps)
// and lag 8 (K16/K32/K64 crossing to the next 64B activation line).
// A cut exposing the last eight bits is sufficient even across a wrap.
namespace reefline {
struct Edge { unsigned h, v; };
__global__ void solve(const uint16_t* rows,const uint16_t* cols,
                      uint16_t* trials,tour::Link* cost) {
    const unsigned t=threadIdx.x, g=blockIdx.x, start=blockIdx.y;
    const bool next=g<12;
    auto* p=trials+start*16384+g*1024;
    rows+=g*1024*1024;
    if(next) cols+=g*1024*1024;
    __shared__ uint16_t original[1024];
    __shared__ Edge link[128][4];
    __shared__ unsigned dp[2][256], back[128][8], minima[8], bits[128];
    #pragma unroll
    for(unsigned i=t;i<1024;i+=256) original[i]=p[i];
    dp[1][t]=0;
    __syncthreads();
    // link index = 2*incoming_pose + outgoing_pose. Include unchanged
    // edges once: they matter when comparing different initial walks.
    unsigned raw=0;
    for(int q=t/4;q<128;q+=64) {
        const int a=(t>>1)&1, b=t&1;
        auto id=[&](int cell,int flip,int j) {
            return unsigned(original[cell*8+(j^(flip*7))])&1023;
        };
        unsigned h=0,v=0;
        #pragma unroll
        for(int j=0;j<8;++j) {
            unsigned x=id(q,b,j);
            auto r=rows+1024*x;
            if(q) h+=6*r[id(q-1,a,j)];
            if(q || j) {
                unsigned w=r[j?id(q,b,j-1):id(q-1,a,7)];
                h+=(6+(j&1))*w;
                if(!(t&3)) raw+=w;
            }
            if(next) {
                auto c=cols+1024*x;
                // Physical K = 64*(q/8) + 2*(q%8) + 16*(j/2) + j%2.
                if(q>=8) v+=c[id(q-8,a,j)];
                if(j>=2) v+=c[id(q,b,j-2)];
                else if(q>=8) v+=c[id(q-8,a,j+6)];
                if(j>=4) v+=c[id(q,b,j-4)];
                else if(q>=8) v+=c[id(q-8,a,j+4)];
            }
        }
        link[q][t&3]={h,6*v};
    }
    unsigned subtotal=__reduce_add_sync(~0u,raw);
    if(!(t&31)) minima[t/32]=subtotal;
    __syncthreads();
    unsigned input=0;
    if(!t) for(int w=0;w<8;w++) input+=minima[w];
    // Updating one octet shifts the boundary by one. Two predecessor
    // masks are possible, differing only in the pose eight cells back.
    // Max path cost < 31*1024*32768; no sentinel arithmetic needed.
    unsigned z=0;
    #pragma unroll 1
    for(int q=0;q<128;q++) {
        auto prev=dp[1-(q&1)];
        unsigned l=prev[t>>1]+link[q][t&1].v;
        unsigned r=prev[(t>>1)|128]+link[q][2+(t&1)].v;
        z=min(l,r)+link[q][t&3].h;
        dp[q&1][t]=z;
        unsigned votes=__ballot_sync(~0u,r<l);
        if(!(t&31)) back[q][t/32]=votes;
        __syncthreads();
    }
    unsigned wbest=__reduce_min_sync(~0u,z);
    if(!(t&31)) minima[t/32]=wbest;
    __syncthreads();
    unsigned final=__reduce_min_sync(~0u,minima[t%8]);
    unsigned pick=__reduce_min_sync(~0u,z==final?t:256u);
    // Publish the winning mask from each warp in dead dp space.
    if(!(t&31)) dp[0][t/32]=pick;
    __syncthreads();
    if(!t) {
        unsigned mask=256;
        for(int i=0;i<8;i++) mask=min(mask,dp[0][i]);
        for(int q=127;q>=0;--q) {
            bits[q]=mask&1;
            unsigned far=(back[q][mask/32]>>(mask&31))&1;
            mask=(mask>>1)|(far<<7);
        }
        cost[g*32+start]={input,final};
    }
    __syncthreads();
    for(unsigned i=t;i<1024;i+=256) p[i]=original[i^(7*bits[i/8])];
}
inline void optimize(const uint16_t* rows,const uint16_t* cols,uint16_t* p,
                     tour::Link* costs,cudaStream_t st) {
    solve<<<dim3(16,32),256,0,st>>>(rows,cols,p,costs);
    // Apply Schooner's eligibility test on the original walks; only
    // the election price is taken after the coupled reverse pass.
    tour::elect<<<16,256,0,st>>>(costs,p);
}
} // namespace reefline
