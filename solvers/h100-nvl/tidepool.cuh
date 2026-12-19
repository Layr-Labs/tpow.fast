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

// A row tournament produces 32 geographically disjoint potential mates.
// Each warp finds the cheapest one in its own 128-label stripe.
namespace tide {
__global__ void mates(const uint16_t* table,unsigned* pairs) {
    unsigned g=blockIdx.y,x=blockIdx.x,t=threadIdx.x;
    auto row=table+4096*(g*4096+x);
    for(unsigned i=t;i<1024;i+=256) {
        unsigned y=i&~31u, z=~0u;
        #pragma unroll
        for(unsigned j=0;j<4;++j) {
            unsigned a=(y/32)*128+(t&31)+j*32;
            if(a!=x) z=min(z,(unsigned(row[a])<<12)|a);
        }
        z=__reduce_min_sync(~0u,z);
        if(!(t&31)) pairs[32*(g*4096+x)+y/32]=z;
    }
}
}
namespace tide {
// One warp nominates an even vertex from its 256 still-active labels.
// It then bids for an entire hot link, including both lag edges. The
// proposals have private endpoints but can share mates: only one wins.
__global__ void braid(const uint16_t* table,const unsigned* pairs,
                      uint16_t* paths,unsigned* costs) {
    unsigned g=blockIdx.x,k=blockIdx.y,t=threadIdx.x,l=t%32,w=t/32;
    auto d=table+g*4096*4096;
    auto out=paths+(k*4+g)*4096;
    pairs+=g*4096*32;
    __shared__ unsigned taken[128],history[4096],offer[16],seam[16];
    if(t<128) taken[t]=0;
    __syncthreads();
    unsigned mask=0,prev=0,loss=0;
    #pragma unroll 1
    for(unsigned i=0;i<4096;i+=2) {
        unsigned fx=i>=8?history[i-8]:0,fy=i>=8?history[i-7]:0;
        uint4 a=reinterpret_cast<const uint4*>(d+4096*prev)[t];
        uint4 b=reinterpret_cast<const uint4*>(d+4096*fx)[t];
        unsigned u[]={a.x,a.y,a.z,a.w},v[]={b.x,b.y,b.z,b.w};
        unsigned best=~0u;
        #pragma unroll
        for(unsigned j=0;j<8;++j) {
            unsigned r=(u[j/2]>>(16*(j&1)))&65535;
            unsigned s=(v[j/2]>>(16*(j&1)))&65535;
            unsigned value=i ? 18*r+(i>=8?6*s:0) : 0;
            unsigned id=t*8+j;
            if(!(mask&(1u<<j)) && (i || id==128*k)) best=min(best,(value<<12)|id);
        }
        best=__reduce_min_sync(~0u,best);
        unsigned x=best&4095;
        unsigned edge=pairs[32*x+l],y=edge&4095;
        unsigned price=21*(edge>>12)+(i>=8 ? 6*d[fy*4096+y]:0);
        unsigned hot=(taken[y/32]>>(y%32))&1 ? ~0u : (price<<12)|y;
        hot=__reduce_min_sync(~0u,hot);
        if(!l) {
            // The sum fits in 21 bits. Break ties first by warp,
            // then by the already-deterministic local nominations.
            offer[w]=(best==~0u || hot==~0u) ? ~0u : (((best>>12)+(hot>>12))<<4)|w;
            seam[w]=(x<<12)|(hot&4095);
        }
        __syncthreads();
        unsigned win=__reduce_min_sync(~0u,offer[l&15]);
        if(win==~0u) {
            // All matching lists exhausted. Drain the residual set
            // once, in increasing label order. No duplicate or padding.
            if(!t) for(unsigned j=0;j<4096;++j)
                if(!(taken[j/32]&(1u<<(j%32)))) history[i++]=j;
            break;
        }
        unsigned link=seam[win&15];
        x=link>>12; prev=link&4095;
        if(t==x/8) mask|=1u<<(x%8);
        if(t==prev/8) mask|=1u<<(prev%8);
        if(!t) {
            history[i]=x; history[i+1]=prev;
            taken[x/32]|=1u<<(x%32);
            taken[prev/32]|=1u<<(prev%32);
        }
        __syncthreads();
    }
    __syncthreads();
    for(unsigned i=t;i<4096;i+=512) {
        unsigned x=history[i]; out[i]=uint16_t(x);
        if(i) loss+=(6+(i&1))*d[x*4096+history[i-1]];
        if(i>=8) loss+=6*d[x*4096+history[i-8]];
    }
    loss=__reduce_add_sync(~0u,loss);
    if(!l) offer[w]=loss;
    __syncthreads();
    if(!t) {
        unsigned sum=0;
        for(unsigned j=0;j<16;++j) sum+=offer[j];
        costs[32*g+k]=sum;
    }
}
__global__ void choose(const unsigned* costs,uint16_t* paths) {
    unsigned g=blockIdx.x,t=threadIdx.x;
    unsigned val=costs[32*g+t%32];
    unsigned low=__reduce_min_sync(~0u,val);
    unsigned k=__ffs(__ballot_sync(~0u,val==low))-1;
    if(k) for(unsigned i=t;i<4096;i+=256)
        paths[g*4096+i]=paths[k*16384+g*4096+i];
}
}
