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

// A two-ended raw Hamming path. Every growing component keeps both
// ports live, including the original starting point. Read the two rows
// concurrently and vote once per block. Distinct ids break all ties.
// Plane 4 is the K order, not another N path: visit disjoint pairs.
__global__ void sail_walk(const uint16_t* edges,uint16_t* order) {
    unsigned layer=blockIdx.x,t=threadIdx.x;
    edges+=layer*4096*4096;
    order+=layer*4096;
    __shared__ unsigned vote[2][16];
    __shared__ uint16_t path[4096];
    unsigned used=0,a=0,b=0,origin=0;
    if(!t) path[0]=0;
    for(unsigned i=1;i<4096;++i) {
        unsigned endpoint=t/256, tile=t&255;
        unsigned last=endpoint?b:a;
        if(tile==a/16) used|=1u<<(a%16);
        if(tile==b/16) used|=1u<<(b%16);
        unsigned best=~0u;
        #pragma unroll
        for(unsigned p=0;p<2;++p) {
            auto v=reinterpret_cast<const uint4*>(edges+last*4096)[tile*2+p];
            unsigned w[]={v.x,v.y,v.z,v.w};
            #pragma unroll
            for(unsigned j=0;j<8;++j) {
                unsigned u=8*p+j,d=(w[j/2]>>((j&1)*16))&65535;
                if(!(used&(1u<<u))) best=min(best,d*8192+(tile*16+u)*2+endpoint);
            }
        }
        // Every second vertex starts a fresh K16 domino. Choose it by
        // index; the next step selects its best still-free mate.
        if(layer==4) {
            if(!(i&1)) best=used==65535?~0u:(tile*16+__ffs(int(~used))-1)*2+1;
            else if(!endpoint) best=~0u;
        }
        best=__reduce_min_sync(~0u,best);
        if(!(t&31)) vote[i&1][t/32]=best;
        __syncthreads();
        best=__reduce_min_sync(~0u,vote[i&1][t&15]);
        unsigned id=(best/2)&4095;
        if(best&1) b=id;
        else { a=id; origin=(origin-1)&4095; }
        if(!t) path[(origin+((best&1)?i:0))&4095]=id;
    }
    __syncthreads();
    #pragma unroll
    for(unsigned i=t;i<4096;i+=512) {
        unsigned dst=layer==4?(i&~3u)|((i&1)<<1)|((i&2)>>1):i;
        order[dst]=path[(origin+i)&4095];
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
