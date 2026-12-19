#pragma once
// Expanded dadon / 0x471 BMMA to cover every pair in each layer.
template<bool Seam=false>
__global__ void __launch_bounds__(128)
bmma_raw4096(const int8_t* __restrict__ packed, uint16_t* __restrict__ costs) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // one unpartitioned matrix per layer
    constexpr int pitch=Seam ? 2048 : 4096;
    const int g0 = grp * pitch;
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
            if constexpr (Seam) {
                #pragma unroll
                for (int j=0;j<4;++j) {
                    b0[j]=__byte_perm(b0[j],0,0x1032);
                    b1[j]=__byte_perm(b1[j],0,0x1032);
                }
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
    uint16_t* dst=costs+size_t(grp)*pitch*pitch;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r0 = row0 + wy * 32 + mi * 16 + g;
            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            uint16_t v0 = uint16_t(acc[mi][nj][0]), v1 = uint16_t(acc[mi][nj][1]);
            uint16_t v2 = uint16_t(acc[mi][nj][2]), v3 = uint16_t(acc[mi][nj][3]);
            if (r0 >= c0) { dst[size_t(r0)*pitch+c0] = v0; dst[size_t(c0)*pitch+r0] = v0; }
            if (r0 >= c0+1) { dst[size_t(r0)*pitch+c0+1] = v1; dst[size_t(c0+1)*pitch+r0] = v1; }
            if (r0+8 >= c0) { dst[size_t(r0+8)*pitch+c0] = v2; dst[size_t(c0)*pitch+r0+8] = v2; }
            if (r0+8 >= c0+1) { dst[size_t(r0+8)*pitch+c0+1] = v3; dst[size_t(c0+1)*pitch+r0+8] = v3; }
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

// SW32 exchanges its low and high 16-byte halves at each fourth
// N row. wire::logical maps this to k xor 2. Build the two endpoints
// of each four-row path in the preceding layer's coordinate system.
// Reversing a quartet or permuting whole quartets commutes with xor 2,
// so the measured crossing distances survive all four reorderings.
static_assert(TPOW_W_SWIZZLE==32);
constexpr bool seam_map() {
    for(unsigned k=0;k<128;++k)
        if ((wire::logical(k)^2)!=wire::logical(k^16)) return false;
    return true;
}
static_assert(seam_map());
__global__ void pack_ends(const int8_t* weights,const uint16_t* perm,int8_t* dst) {
    const unsigned l=blockIdx.y,e=blockIdx.x,t=threadIdx.x;
    const unsigned row=perm[l*4096+4*(e/2)+3*(e&1)];
    const auto* in=perm+((l+4)%5)*4096;
    const auto* src=weights+(l*4096+row)*4096;
    __shared__ __align__(16) uint8_t buf[4096];
    reinterpret_cast<uint4*>(buf)[t]=reinterpret_cast<const uint4*>(src)[t];
    __syncthreads();
    #pragma unroll
    for(unsigned i=0;i<4;++i) {
        const unsigned k=4*(t+256*i);
        unsigned v=0;
        #pragma unroll
        for(unsigned b=0;b<4;++b) v|=unsigned(buf[in[k+b]])<<(8*b);
        reinterpret_cast<unsigned*>(dst)[(l*2048+e)*1024+k/4]=v;
    }
}

// Selvedge: keep both outside endpoints intact. Cut two seams,
// reverse all intervening rows (hence each quartet), reconnect.
// Every internal link is symmetric, including the crossed term.
// A shifted second partition can therefore repair the old boundaries.
__global__ void mend(const uint16_t* direct,const uint16_t* cross,uint16_t* perm,
                     unsigned offset,uint16_t* marks) {
    const unsigned base=256*blockIdx.x+offset, l=blockIdx.y,t=threadIdx.x;
    const unsigned warp=t/32,lane=t%32;
    perm+=l*4096+base;
    direct+=l*4096*4096;
    cross+=l*2048*2048;
    __shared__ uint16_t ids[256];
    // Cross costs refer to endpoints *before* the first permutation.
    // Route the second window through original oriented endpoint ids.
    marks+=l*1024+base/4;
    __shared__ unsigned order[64],votes[16],ends[64];
    // Edge sums can reach 65536, so retain all 17 bits.
    extern __shared__ unsigned links[][128];
    if(t<256) ids[t]=perm[t];
    if(t<64) {
        order[t]=2*t;
        ends[t]=offset ? marks[t] : base/2+2*t;
    }
    __syncthreads();
    for(unsigned i=t;i<128*128;i+=512) {
        unsigned u=i/128,v=i%128;
        unsigned a=ids[(u/2)*4+3*(u&1)],b=ids[(v/2)*4+3*(v&1)];
        links[u][v]=unsigned(direct[a*4096+b])+cross[(ends[u/2]^(u&1))*2048+(ends[v/2]^(v&1))];
    }
    __syncthreads();
    for(unsigned round=0;round<32;++round) {
        const unsigned i=t%64;
        unsigned key=0;
        if(i && i<63) {
            const unsigned a=order[i-1]^1,b=order[i];
            for(unsigned j=i+t/64;j<63;j+=8) {
                const unsigned c=order[j]^1,d=order[j+1];
                const int gain=int(links[a][b]+links[c][d])-int(links[a][c]+links[b][d]);
                if(gain>0) key=max(key,(unsigned(gain)<<12)|(i<<6)|j);
            }
        }
        key=__reduce_max_sync(~0u,key);
        if(!lane) votes[warp]=key;
        __syncthreads();
        key=__reduce_max_sync(~0u,votes[lane%16]);
        if(!key) break;
        const unsigned a=(key>>6)&63,b=key&63;
        const bool change=t>=a && t<=b;
        const unsigned v=change ? order[a+b-t]^1 : 0;
        __syncthreads();
        if(change) order[t]=v;
        __syncthreads();
    }
    if(!offset && t<64) marks[t]=base/2+order[t];
    if(t<256) {
        const unsigned v=order[t/4];
        perm[t]=ids[4*(v/2)+((t%4)^((v&1)*3))];
    }
}
