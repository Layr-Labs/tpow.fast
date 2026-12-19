#pragma once
#include <stdint.h>
// Tillerhead: the raw chain in each 1024-block is a feasible path in a
// 64-state trellis. At every cut, discard transitions which spend more
// raw N1 than identity (the three internal links and one incoming link).
// Freeze both endpoint quads to preserve inter-block links. This is an
// exact DP on the remaining edges, with the 7:6 hot-pair and stride-eight
// objective inspired by 0xChqrles 8b4068ac. No full-layer D4 pass.
namespace tour {
__device__ __forceinline__ unsigned pos(unsigned pose,unsigned k) {
    return (pose+((pose&4u)?4u-k:k))&3u;
}
struct Link { unsigned local, lag; };
// Schooner: trade N8 against hot links globally, before the constrained
// D4 pass. Rank 32 independent starts per 1024-block. The first start
// (Ebb) always qualifies. The guard is on *internal* N1 only: the joins
// between blocks are not priced. Link scratch is dead before prices().
__global__ void rank_walks(const uint16_t* raw,const uint16_t* walks,Link* scores) {
    unsigned g=blockIdx.x, t=threadIdx.x;
    auto row=walks+blockIdx.y*16384+g*1024;
    auto d=raw+g*1024*1024;
    unsigned n=0,h=0,l=0;
    for(unsigned k=t;k<1024;k+=256) {
        auto x=d+1024*(row[k]&1023);
        unsigned w=k?x[row[k-1]&1023]:0;
        n+=w;
        if(k&1) h+=w;
        if(k>=8) l+=x[row[k-8]&1023];
    }
    unsigned sum=__reduce_add_sync(~0u,n);
    unsigned full=__reduce_add_sync(~0u,6*(n+l)+h);
    __shared__ Link partial[8];
    if(!(t&31)) partial[t/32]={sum,full};
    __syncthreads();
    if(!t) {
        Link v{};
        for(int i=0;i<8;++i) { v.local+=partial[i].local; v.lag+=partial[i].lag; }
        scores[32*g+blockIdx.y]=v;
    }
}
__global__ void elect(const Link* scores,uint16_t* walks) {
    unsigned g=blockIdx.x, t=threadIdx.x;
    scores+=32*g;
    unsigned i=t%32;
    unsigned cost=scores[i].local<=scores[0].local ? scores[i].lag:~0u;
    unsigned win=__reduce_min_sync(~0u,cost);
    unsigned ballot=__ballot_sync(~0u,win==cost);
    unsigned offset=16384*(__ffs(ballot)-1);
    if(offset) for(unsigned k=t;k<1024;k+=256) walks[g*1024+k]=walks[g*1024+k+offset];
}

__global__ void prices(const uint16_t* raw,const uint16_t* path,Link* dst) {
    unsigned group=blockIdx.y,q=blockIdx.x*4+threadIdx.x/64;
    unsigned t=threadIdx.x%64, a=t/8,b=t%8;
    auto row=path+1024*group+4*q;
    auto d=raw+1024*1024*group;
    auto edge=[&](int x,int y) { return unsigned(d[1024*(row[x]&1023)+(row[y]&1023)]); };
    unsigned old=0,now=0,hot=0,lag=0;
    #pragma unroll
    for(int k=0;k<4;++k) {
        int r=pos(b,k);
        if(q || k) {
            int l=k?int(pos(b,k-1)):int(pos(a,3))-4;
            unsigned w=edge(l,r);
            old+=edge(k-1,k); now+=w;
            if(k&1) hot+=w;
        }
        if(q>=2) lag+=edge(int(pos(a,k))-8,r);
    }
    bool legal=now<=old && ((q!=0 && q!=255) || b==0);
    dst[(group*256+q)*64+t]={legal?6*now+hot:0xffffffffu,6*lag};
}

__global__ void orient(const Link* cost,uint16_t* path) {
    unsigned t=threadIdx.x,u=t/8,v=t%8;
    cost+=blockIdx.x*256*64;
    path+=blockIdx.x*1024;
    __shared__ unsigned dp[2][64],bridge[64],pick[2];
    __shared__ unsigned char back[256][64], pose[256];
    // 256 * 50 * 32768 fits comfortably under the unreachable sentinel.
    constexpr unsigned inf=1u<<30;
    dp[1][t]=0;
    #pragma unroll 1
    for(unsigned q=0;q<256;++q) {
        auto link=cost[q*64+t];
        bridge[t]=link.lag;
        __syncthreads();
        unsigned best=inf, choice=0;
        #pragma unroll
        for(unsigned p=0;p<8;++p) {
            unsigned z=dp[1-(q&1)][8*p+u]+bridge[8*p+v];
            if(z<best) { choice=p; best=z; }
        }
        back[q][t]=choice;
        dp[q&1][t]=(link.local==0xffffffffu || best==inf)?inf:best+link.local;
        __syncthreads();
    }
    auto z=dp[1][t];
    auto best=__reduce_min_sync(~0u,z);
    auto mask=__ballot_sync(~0u,z==best);
    if(!(t&31)) pick[t/32]=t+__ffs(mask)-1;
    __syncthreads();
    if(!t) {
        unsigned j=dp[1][pick[0]]<=dp[1][pick[1]]?pick[0]:pick[1];
        for(int q=255;q>=0;--q) {
            pose[q]=j%8;
            j=8*back[q][j]+j/8;
        }
    }
    __syncthreads();
    for(unsigned q=t;q<256;q+=64) {
        auto p=reinterpret_cast<ushort4*>(path)+q;
        ushort4 w=*p;
        auto at=[&](unsigned k) {
            unsigned i=pos(pose[q],k);
            return i<2 ? (i?w.y:w.x):(i==2?w.z:w.w);
        };
        *p=make_ushort4(at(0),at(1),at(2),at(3));
    }
}
}
