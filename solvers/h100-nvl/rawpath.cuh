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

// Walk the whole matrix with register-resident exclusion masks. The
// elected 12-bit coordinate breaks ties; the score above it never clips.
__global__ void nearest_raw(const uint16_t* costs,uint16_t* out) {
    unsigned t=threadIdx.x,layer=blockIdx.x;
    costs+=layer*4096u*4096u;
    out+=layer*4096;
    __shared__ unsigned best[2][8];
    unsigned used=0,cur=0;
    #pragma unroll 1
    for(unsigned i=0;i<4096;++i) {
        if(t==cur/16) {
            used|=1u<<(cur%16);
            out[i]=cur;
        }
        unsigned ticket=~0u;
        #pragma unroll
        for(unsigned half=0;half<2;++half) {
            auto v=reinterpret_cast<const uint4*>(costs+cur*4096)[2*t+half];
            unsigned w[]={v.x,v.y,v.z,v.w};
            #pragma unroll
            for(unsigned j=0;j<8;++j) {
                unsigned ix=half*8+j;
                unsigned d=(w[j/2]>>(16*(j&1)))&65535u;
                if(!(used&(1u<<ix))) ticket=min(ticket,d*4096+t*16+ix);
            }
        }
        ticket=__reduce_min_sync(~0u,ticket);
        if(!(t&31)) best[i&1][t/32]=ticket;
        __syncthreads();
        cur=__reduce_min_sync(~0u,best[i&1][t&7])&4095;
    }
}

// Best-improvement symmetric 2-opt. The sign of the gain depends only
// on the two cut edges. The low 14 bits of the vote specify the exact
// reversal; reject ties in cost, so the order cannot oscillate.
__global__ void repair_raw(const uint16_t* costs,uint16_t* out,unsigned shift) {
    unsigned t=threadIdx.x;
    unsigned at=(blockIdx.x*128+shift+t)&4095;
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

// Independent high-throughput transpose for unweighted K-channel
// distances. A logical +2 within a quartet becomes +16 in packed K.
__global__ void transpose_next(const int8_t* w,int8_t* keys) {
    __shared__ int8_t tile[32][33];
    unsigned x=threadIdx.x,y=threadIdx.y,l=blockIdx.z;
    unsigned r=blockIdx.y*32,c=blockIdx.x*32;
    w+=(l+1)*4096*4096;
    keys+=l*4096*4096;
    #pragma unroll
    for(unsigned j=y;j<32;j+=8) tile[j][x]=w[(r+j)*4096+c+x];
    __syncthreads();
    #pragma unroll
    for(unsigned j=y;j<32;j+=8) keys[(c+j)*4096+r+x]=tile[x][j];
}

// One-dimensional Or-opt relocation of a node, followed by pair
// exchanges that charge every affected N1, N8 and packed-K16 edge.
// The halo is read only in this launch. Stagger the other launch by 64
// so that the two halos are strictly interior on the opposite pass.
__global__ void orbits(const uint16_t* table,uint16_t* order,unsigned shift) {
    const unsigned layer=blockIdx.y,t=threadIdx.x;
    const unsigned at=(128*blockIdx.x+t+shift)&4095;
    const auto* n=table+layer*4096*4096;
    const auto* k=layer<3?n+4*4096*4096:nullptr;
    order+=layer*4096;
    __shared__ unsigned v[128],votes[4];
    v[t]=order[at];
    __syncthreads();
    auto cost=[&](unsigned a,unsigned b){ return int(n[4096*v[a]+v[b]]); };
    // N1 removal cost is independent of the reinsertion point.
    for(unsigned step=0;step<8;++step) {
        unsigned vote=0;
        if(t>=8 && t<120) {
            int removal=cost(t-1,t)+cost(t,t+1)-cost(t-1,t+1);
            for(unsigned j=8;j<=120;++j) if(j!=t && j!=t+1) {
                int gain=removal+cost(j-1,j)-cost(j-1,t)-cost(t,j);
                if(gain>0) vote=max(vote,(unsigned(gain)<<14)|(t<<7)|j);
            }
        }
        vote=__reduce_max_sync(~0u,vote);
        if(!(t&31)) votes[t/32]=vote;
        __syncthreads();
        vote=__reduce_max_sync(~0u,votes[t&3]);
        if(!vote) break;
        unsigned i=(vote>>7)&127, j=vote&127;
        unsigned src=t;
        if(i<j && i<=t && t<j) src=(t+1==j)?i:t+1;
        if(i>j && j<=t && t<=i) src=(t==j)?i:t-1;
        unsigned value=v[src];
        __syncthreads();
        v[t]=value;
        __syncthreads();
    }
    __syncthreads();
    // Every exchange has just two affected vertices. A direct edge
    // between them is invariant; omit it in both local deltas.
    auto saving=[&](unsigned a,unsigned b) {
        int sum=0;
        #pragma unroll
        for(int dir=-1;dir<=1;dir+=2) {
            unsigned near=a+dir,echo=a+8*dir;
            if(near!=b) sum+=2*(cost(a,near)-cost(b,near));
            if(echo!=b) sum+=cost(a,echo)-cost(b,echo);
        }
        unsigned mate=a^2u;
        if(k && mate!=b) sum+=int(k[v[a]*4096+v[mate]])-k[v[b]*4096+v[mate]];
        return sum;
    };
    for(unsigned step=0;step<8;++step) {
        unsigned vote=0;
        if(t>=8 && t<119) {
            for(unsigned j=t+1;j<120;++j) {
                int gain=saving(t,j)+saving(j,t);
                // The cap affects tie order only, not whether to move.
                if(gain>0) vote=max(vote,(min(unsigned(gain),262143u)<<14)|(t<<7)|j);
            }
        }
        vote=__reduce_max_sync(~0u,vote);
        if(!(t&31)) votes[t/32]=vote;
        __syncthreads();
        vote=__reduce_max_sync(~0u,votes[t&3]);
        if(!vote) break;
        unsigned a=(vote>>7)&127,b=vote&127;
        unsigned value=v[t==a?b:t==b?a:t];
        __syncthreads();
        v[t]=value;
        __syncthreads();
    }
    order[at]=v[t];
}
