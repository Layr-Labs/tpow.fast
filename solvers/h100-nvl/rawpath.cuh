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

// A block grows one path from both ends. The two banks compare
// the remaining vertices against opposite endpoints. Both banks
// own the same exclusion mask and must learn every winning vertex.
__global__ void seed_paths(const uint16_t* costs,uint16_t* out) {
    unsigned t=threadIdx.x,owner=t&255,side=t>>8;
    costs+=blockIdx.y*4096u*4096u;
    out+=(blockIdx.y*32+blockIdx.x)*4096;
    __shared__ unsigned best[2][16];
    __shared__ uint16_t ring[4096];
    unsigned used=0,cur=128*blockIdx.x,tip=cur;
    unsigned head=0,tail=0,slot=0;
    #pragma unroll 1
    for(unsigned i=0;i<4096;++i) {
        if(owner==cur/16) used|=1u<<(cur%16);
        if(!t) ring[slot]=cur;
        unsigned ticket=~0u;
        #pragma unroll
        for(unsigned half=0;half<2;++half) {
            auto v=reinterpret_cast<const uint4*>(costs+tip*4096)[2*owner+half];
            unsigned w[]={v.x,v.y,v.z,v.w};
            #pragma unroll
            for(unsigned j=0;j<8;++j) {
                unsigned ix=half*8+j;
                unsigned d=(w[j/2]>>(16*(j&1)))&65535u;
                if(!(used&(1u<<ix))) ticket=min(ticket,(d<<13)+side*4096+owner*16+ix);
            }
        }
        ticket=__reduce_min_sync(~0u,ticket);
        if(!(t&31)) best[i&1][t/32]=ticket;
        __syncthreads();
        ticket=__reduce_min_sync(~0u,best[i&1][t&15]);
        if(i==4095) break;
        cur=ticket&4095;
        unsigned winner=(ticket>>12)&1;
        if(winner==side) tip=cur;
        if(winner) slot=head=(head-1)&4095;
        else slot=++tail;
    }
    for(unsigned i=t;i<4096;i+=512) out[i]=ring[(i+head)&4095];
}

// Best-improvement symmetric 2-opt. The sign of the gain depends only
// on the two cut edges. The low 14 bits of the vote specify the exact
// reversal; reject ties in cost, so the order cannot oscillate.
__global__ void repair_raw(const uint16_t* costs,uint16_t* out,unsigned shift) {
    unsigned t=threadIdx.x;
    // Open paths: never treat the end and start as consecutive.
    unsigned at=blockIdx.x*128+shift+t;
    costs+=blockIdx.y*4096u*4096u;
    out+=blockIdx.y*4096;
    __shared__ unsigned v[128],votes[4];
    v[t]=out[at];
    __syncthreads();
    #pragma unroll 1
    for(unsigned turn=0;turn<16;++turn) {
        unsigned ticket=0;
        if(t>0 && t<126) {
            unsigned a=v[t-1],b=v[t];
            int paid=costs[a*4096+b];
            for(unsigned j=t+1;j<127;++j) {
                unsigned c=v[j],d=v[j+1];
                int gain=paid+costs[c*4096+d]-costs[a*4096+c]-costs[b*4096+d];
                if(gain>0) ticket=max(ticket,(unsigned(gain)<<14)|(t<<7)|j);
            }
        }
        ticket=__reduce_max_sync(~0u,ticket);
        if(!(t&31)) votes[t/32]=ticket;
        __syncthreads();
        ticket=__reduce_max_sync(~0u,votes[t&3]);
        if(!ticket) break;
        unsigned i=(ticket>>7)&127,j=ticket&127;
        unsigned replacement=v[(i<=t && t<=j)?i+j-t:t];
        __syncthreads();
        v[t]=replacement;
        __syncthreads();
    }
    out[at]=v[t];
}

// Give each warp one full path. Even for complementary rows its
// open length fits in 27 bits. Elect the lowest indexed minimizing
// start before spending any time on the more expensive reversals.
__global__ void __launch_bounds__(1024)
select_path(const uint16_t* table,const uint16_t* paths,uint16_t* perm) {
    unsigned t=threadIdx.x, w=t>>5, lane=t&31;
    paths+=blockIdx.x*32*4096;
    table+=blockIdx.x*4096*4096;
    perm+=blockIdx.x*4096;
    __shared__ unsigned cost[32];
    auto* seq=paths+w*4096;
    unsigned length=0;
    #pragma unroll 1
    for (unsigned i=lane;i<4095;i+=32)
        length+=table[seq[i]*4096+seq[i+1]];
    length=__reduce_add_sync(~0u,length);
    if (!lane) cost[w]=(length<<5)|w;
    __syncthreads();
    unsigned best=__reduce_min_sync(~0u,cost[lane])&31;
    for (int i=t;i<4096;i+=1024) perm[i]=paths[best*4096+i];
}

void order_rows(const int8_t* raw,uint16_t* table,uint16_t* perm,cudaStream_t st) {
    uint16_t* paths=table+5*4096*4096;
    bmma_raw4096<<<dim3(64,64,5),128,0,st>>>(raw,table);
    seed_paths<<<dim3(32,4),512,0,st>>>(table,paths);
    select_path<<<4,1024,0,st>>>(table,paths,perm);
    repair_raw<<<dim3(32,4),128,0,st>>>(table,perm,0);
    repair_raw<<<dim3(31,4),128,0,st>>>(table,perm,64);
}
