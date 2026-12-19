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

// Longshore: delay the *data*, not the row address. A thread keeps
// seven aligned vectors on chip; each Hamming row is fetched just once
// per walk. The selected lane accrues the two unscaled edge costs.
namespace shore {
__global__ void walk(const uint16_t* table,uint16_t* paths,unsigned* scores) {
    unsigned t=threadIdx.x, g=blockIdx.x,k=blockIdx.y;
    auto d=reinterpret_cast<const uint4*>(table+g*4096*4096);
    auto path=paths+(k*4+g)*4096;
    __shared__ unsigned vote[2][16];
    uint4 fifo[7]={};
    unsigned mask=0,cur=128*k,sum=0;
    if(!t) path[0]=uint16_t(cur);
    #pragma unroll 1
    for(unsigned i=1;i<4096;++i) {
        uint4 a=d[cur*512+t],b=fifo[0];
        if(cur/8==t) mask|=1u<<(cur%8);
        unsigned x[]={a.x,a.y,a.z,a.w},y[]={b.x,b.y,b.z,b.w};
        unsigned best=~0u, actual=0;
        #pragma unroll
        for(unsigned j=0;j<8;++j) {
            unsigned near_cost=(6+(i&1))*((x[j/2]>>(16*(j&1)))&65535);
            unsigned lag_cost=6*((y[j/2]>>(16*(j&1)))&65535);
            unsigned price=(2+(k&1))*near_cost+lag_cost;
            // 27 * 32768 fits in the upper twenty bits.
            unsigned bid=(price<<12)|(t*8+j);
            if(!(mask&(1u<<j)) && bid<best) {
                best=bid;
                actual=near_cost+lag_cost;
            }
        }
        unsigned nominee=__reduce_min_sync(~0u,best);
        if(!(t&31)) vote[i&1][t/32]=nominee;
        #pragma unroll
        for(unsigned j=0;j<6;++j) fifo[j]=fifo[j+1];
        fifo[6]=a;
        __syncthreads();
        cur=__reduce_min_sync(~0u,vote[i&1][t&15])&4095;
        if(t==cur/8) {
            path[i]=uint16_t(cur);
            sum+=actual;
        }
    }
    // Reuse the inactive vote bank after everybody read the final vote.
    sum=__reduce_add_sync(~0u,sum);
    if(!(t&31)) vote[0][t/32]=sum;
    __syncthreads();
    if(t<32) {
        unsigned total=__reduce_add_sync(~0u,t<16?vote[0][t]:0);
        if(!t) scores[32*g+k]=total;
    }
}
__global__ void elect(const unsigned* scores,uint16_t* paths) {
    unsigned t=threadIdx.x,g=blockIdx.x;
    unsigned a=scores[32*g+t%32];
    unsigned low=__reduce_min_sync(~0u,a);
    unsigned k=__ffs(__ballot_sync(~0u,low==a))-1;
    if(k) for(unsigned i=t;i<4096;i+=256)
        paths[g*4096+i]=paths[k*16384+g*4096+i];
}
}
