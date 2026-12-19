#pragma once
// Expanded dadon / 0x471 BMMA to cover every pair in each layer.
__global__ void __launch_bounds__(128)
bmma_raw4096(const int8_t* __restrict__ packed, uint16_t* __restrict__ costs) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // one unpartitioned matrix per layer
    const int g0 = grp * 4096;
    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
    int acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            int idx = tid + i * 128;
            int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(g0+row0+r)*256u+p*8+c];
            reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(g0+col0+r)*256u+p*8+c];
        }
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br][kw];
                b1[nj] = sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                int ar = wy * 32 + mi * 16 + g;
                uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw], a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                }
            }
        }
        __syncthreads();
    }
    // All 32768 bits contribute, so the maximum distance fits in a
    // halfword without requiring a lossy mapping or a signed conversion.
    uint16_t* dst=costs+size_t(grp)*4096*4096;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r0 = row0 + wy * 32 + mi * 16 + g;
            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            uint16_t v0 = uint16_t(acc[mi][nj][0]), v1 = uint16_t(acc[mi][nj][1]);
            uint16_t v2 = uint16_t(acc[mi][nj][2]), v3 = uint16_t(acc[mi][nj][3]);
            if (r0 >= c0) { dst[size_t(r0)*4096+c0] = v0; dst[size_t(c0)*4096+r0] = v0; }
            if (r0 >= c0+1) { dst[size_t(r0)*4096+c0+1] = v1; dst[size_t(c0+1)*4096+r0] = v1; }
            if (r0+8 >= c0) { dst[size_t(r0+8)*4096+c0] = v2; dst[size_t(c0)*4096+r0+8] = v2; }
            if (r0+8 >= c0+1) { dst[size_t(r0+8)*4096+c0+1] = v3; dst[size_t(c0+1)*4096+r0+8] = v3; }
        }
    }
}

// Solve one open N1,N8 wire across every row of a layer. Construct
// proposals under two adjacent-link prices, then compare in the
// original 7:6 + 6 metric with three hard constraints.
namespace delta {
struct Cost { unsigned near_sum, hot, lag; };
__global__ void grow(const uint16_t* table,uint16_t* paths) {
    const unsigned lane=threadIdx.x,g=blockIdx.x,k=blockIdx.y;
    const uint16_t* d=table+g*4096*4096;
    auto path=paths+(k*4+g)*4096;
    __shared__ unsigned votes[2][16];
    unsigned seen=0,cur=k*128;
    // Oldest of the eight previous labels leads. The FIFO is private:
    // the only required synchronization is the winning vertex vote.
    unsigned fifo[7]={};
    for(unsigned i=1;i<=4096;++i) {
        if(cur/8==lane) {
            path[i-1]=uint16_t(cur);
            seen|=1u<<(cur&7);
        }
        if(i==4096) break;
        uint4 a=reinterpret_cast<const uint4*>(d+cur*4096)[lane];
        uint4 b=reinterpret_cast<const uint4*>(d+fifo[0]*4096)[lane];
        unsigned x[]={a.x,a.y,a.z,a.w},y[]={b.x,b.y,b.z,b.w};
        unsigned best=~0u;
        #pragma unroll
        for(unsigned j=0;j<8;++j) {
            unsigned adj=(x[j/2]>>((j%2)*16))&65535;
            unsigned lag=i<8 ? 0 : (y[j/2]>>((j%2)*16))&65535;
            unsigned price=(2+(k&1))*(6+(i&1))*adj+6*lag;
            if(!(seen&(1u<<j))) best=min(best,(price<<12)|(lane*8+j));
        }
        best=__reduce_min_sync(~0u,best);
        if(!(lane&31)) votes[i&1][lane/32]=best;
        __syncthreads();
        #pragma unroll
        for(unsigned j=0;j<6;++j) fifo[j]=fifo[j+1];
        fifo[6]=cur;
        cur=__reduce_min_sync(~0u,votes[i&1][lane&15])&4095;
    }
}
__global__ void recount(const uint16_t* table,const uint16_t* paths,
                        const uint16_t* fallback,Cost* costs) {
    unsigned t=threadIdx.x,g=blockIdx.x,k=blockIdx.y;
    auto row=(k==32 ? fallback:paths+k*16384)+g*4096;
    unsigned h=0,n=0,l=0;
    for(unsigned i=t;i<4096;i+=256) {
        auto d=table+g*4096*4096+4096*row[i];
        unsigned w=i ? d[row[i-1]]:0;
        n+=w;
        if(i&1) h+=w;
        if(i>=8) l+=d[row[i-8]];
    }
    __shared__ Cost partial[8];
    n=__reduce_add_sync(~0u,n); h=__reduce_add_sync(~0u,h); l=__reduce_add_sync(~0u,l);
    if(!(t&31)) partial[t/32]={n,h,l};
    __syncthreads();
    if(!t) {
        Cost a{};
        for(auto b:partial) { a.near_sum+=b.near_sum; a.hot+=b.hot; a.lag+=b.lag; }
        costs[33*g+k]=a;
    }
}
__global__ void select(const Cost* costs,const uint16_t* paths,uint16_t* order) {
    unsigned g=blockIdx.x,t=threadIdx.x,k=t%32;
    Cost p=costs[g*33+k],base=costs[g*33+32];
    bool ok=p.near_sum<=base.near_sum && p.hot<=base.hot && p.lag<=base.lag;
    unsigned z=ok ? 6*(p.near_sum+p.lag)+p.hot : ~0u;
    unsigned lo=__reduce_min_sync(~0u,z);
    if(lo==~0u) return;
    unsigned id=__ffs(__ballot_sync(~0u,z==lo))-1;
    for(unsigned i=t;i<4096;i+=256) order[g*4096+i]=paths[id*16384+g*4096+i];
}
}
