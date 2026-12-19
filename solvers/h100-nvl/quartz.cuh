#pragma once
constexpr unsigned plane=4096u*4096;
// Each radix-4 Booth selector distinguishes magnitude one (01/10)
// from the other cases by XOR of the two lower bits. Pair these four
// signals with the four sign wires. K neighbors pay for the high digit
// and both upper sign wires as well as ordinary magnitude transitions.
__global__ void graph_views(const int8_t* src,int8_t* views) {
    __shared__ uint8_t page[32][36];
    unsigned x=threadIdx.x, y=threadIdx.y;
    unsigned r=blockIdx.y*32,c=blockIdx.x*32,base=blockIdx.z*plane;
    #pragma unroll
    for (unsigned j=y;j<32;j+=8) {
        unsigned at=base+(r+j)*4096+c+x;
        uint8_t w=src[at];
        unsigned ones=(w^(w<<1))&85;
        views[at]=ones|(w&170);
        page[j][x]=(w&248)|((w>>5)&5)|((ones>>5)&2);
    }
    __syncthreads();
    #pragma unroll
    for (unsigned j=y;j<32;j+=8) views[4*plane+base+(c+j)*4096+r+x]=page[x][j];
}

__global__ void __launch_bounds__(128)
edge_bmma(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    // Only diagonal 256x256 subgraphs are read by the initial matching.
    // Make compact 256-channel distance stripes. Crossing boundaries
    // is handled directly from the packed vectors, not from this table.
    if (blockIdx.x > (blockIdx.y&3)) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // 4 output and 4 input views
    const int g0 = grp * 4096;
    const int row0 = blockIdx.y * 64, col0 = (blockIdx.x+ (blockIdx.y&~3u))*64;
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
    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * 4096u * 4096u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r0 = row0 + wy * 32 + mi * 16 + g;
            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
            if (r0 >= c0) { dst[size_t(r0)*4096+c0] = v0; dst[size_t(c0)*4096+r0] = v0; }
            if (r0 >= c0+1) { dst[size_t(r0)*4096+c0+1] = v1; dst[size_t(c0+1)*4096+r0] = v1; }
            if (r0+8 >= c0) { dst[size_t(r0+8)*4096+c0] = v2; dst[size_t(c0)*4096+r0+8] = v2; }
            if (r0+8 >= c0+1) { dst[size_t(r0+8)*4096+c0+1] = v3; dst[size_t(c0+1)*4096+r0+8] = v3; }
        }
    }
}

// Connect a 256-channel tour by repeatedly pairing short paths. Each
// path has two exposed ends. Choose forward or reversed partners by
// minimizing N1 joins and N8 echoes while preserving K16 pairs.
__global__ void segments(const uint8_t* cost,uint16_t* chain) {
    unsigned t=threadIdx.x,l=blockIdx.y,base=blockIdx.x*256;
    auto* n=cost+(l?l-1:4)*plane;
    auto* k=cost+(4+l%4)*plane;
    __shared__ unsigned v[2][256],used[256],best[8],join[128],ends[128];
    v[0][t]=base+t;
    for(unsigned level=0;level<8;++level) {
        unsigned len=1<<level,paths=256>>level;
        auto* a=v[level&1]; auto* b=v[(level&1)^1];
        used[t]=0;
        __syncthreads();
        unsigned first=0;
        #pragma unroll 1
        for(unsigned i=0;i<paths/2;++i) {
            unsigned idx=first*len;
            unsigned ticket=~0u;
            if(t<paths && !used[t] && t!=first) {
                unsigned x=t*len;
                unsigned tail=a[idx+len-1];
                unsigned d=n[tail*4096+a[x]],e=n[tail*4096+a[x+len-1]];
                if(len==2 && l && l<4) {
                    d=2*d+k[4096*a[idx]+a[x]]+k[4096*tail+a[x+1]];
                    e=2*e+k[4096*a[idx]+a[x+1]]+k[4096*tail+a[x]];
                }
                if(len>=8 && l) {
                    d*=8;e*=8;
                    #pragma unroll
                    for(int z=0;z<8;++z) {
                        unsigned off=4096*a[idx+len-8+z];
                        d+=n[off+a[x+z]];e+=n[off+a[x+len-1-z]];
                    }
                }
                ticket=min(d,e)*512+t*2+(e<d);
            }
            unsigned win=__reduce_min_sync(~0u,ticket);
            if(!(t&31)) best[t/32]=win;
            __syncthreads();
            win=__reduce_min_sync(~0u,best[t%8])&511;
            __syncthreads();
            if(!t) { used[first]=1;used[win/2]=1;join[i]=win;ends[i]=first; }
            __syncthreads();
            while(first<paths && used[first]) ++first;
        }
        unsigned pair=t/(2*len),y=t%len,other=join[pair];
        b[t]=a[t&len?(other/2)*len+((other&1)?len-1-y:y):ends[pair]*len+y];
        __syncthreads();
    }
    chain[l*4096+base+t]=v[0][t];
}

// Each stripe retains its local echoes, with a warp per orientation
// testing the exposed seam using all 32768 features. No cross-stripe
// permutation during subsequent weaving, so omit the two boundary
// octets where neighbors would lie in another distance stripe.
__global__ void fuse_paths(const int8_t* v,uint16_t* chain,unsigned len) {
    unsigned t=threadIdx.x,l=blockIdx.y;
    auto* n=reinterpret_cast<const uint4*>(v+(l?l-1:4)*plane);
    auto* a=chain+4096*l+blockIdx.x*2*len;
    __shared__ unsigned key[4];
    if(t<128) {
        unsigned s=t/32,i=(s&1)?0:len-1,r=(s&2)?2*len-1:len;
        unsigned score=0;
        for(unsigned q=t&31;q<256;q+=32) {
            uint4 x=n[256*a[i]+q],y=n[256*a[r]+q];
            score+=__popc(x.x^y.x)+__popc(x.y^y.y)+__popc(x.z^y.z)+__popc(x.w^y.w);
        }
        score=__reduce_add_sync(~0u,score);
        if(!(t&31)) key[s]=score*4+s;
    }
    __syncthreads();
    unsigned flip=min(min(key[0],key[1]),min(key[2],key[3]))&3;
    for(unsigned i=t;i<len;i+=256) {
        unsigned side=i/(len/2);
        if(flip&(1<<side)) {
            unsigned x=side*len+i%(len/2),y=side*len+len-1-i%(len/2);
            auto v=a[x];a[x]=a[y];a[y]=v;
        }
    }
}

// Minimize all 24x24 paired quartet states in one octet. Bipartite
// updates keep both neighbor octets fixed, including the N8 echoes.
// A global kernel boundary separates the two colors.
__global__ void weave8(const uint8_t* cost,uint16_t* path,unsigned color) {
    unsigned t=threadIdx.x,l=blockIdx.y+1;
    int b=(blockIdx.x*2+color)*8;
    if((b&255)==0 || (b&255)==248) return;
    path+=l*4096+b;
    auto* n=cost+(l-1)*plane;
    auto* k=cost+(4+l%4)*plane;
    __shared__ unsigned state[48],vote[4],bridges[16],u[24];
    if(t<24 && (t>=8 || b) && (t<16 || b<4088)) u[t]=path[int(t)-8];
    __syncthreads();
    if(t<16) bridges[t]=6*n[u[8+t/4]*4096+u[12+t%4]];
    auto index=[](unsigned slot,unsigned perm) {
        unsigned a=perm/6, b=(a+1+perm%6/2)&3;
        unsigned c=(a+1)&3;
        if(c==b) c=(c+1)&3;
        unsigned d=a^b^c;
        return slot==0?a:slot==1?b:((slot&1)^(perm&1))?d:c;
    };
    if(t<48) {
        unsigned h=4*(t/24),r[4],score=0;
        #pragma unroll
        for(unsigned j=0;j<4;++j) {
            unsigned a=u[8+h+index(j,t%24)];r[j]=a*4096;
            if(b) score+=n[r[j]+u[h+j]];
            if(b<4088) score+=n[r[j]+u[16+h+j]];
        }
        score+=10*(n[r[0]+(r[1]>>12)]+n[r[2]+(r[3]>>12)]);
        score+=6*n[r[1]+(r[2]>>12)];
        if(l<4) score+=3*(k[r[0]+(r[2]>>12)]+k[r[1]+(r[3]>>12)]);
        if(!h&&b) score+=n[r[0]+u[7]];
        if(h&&b<4088) score+=n[r[3]+u[16]];
        state[t]=score;
    }
    __syncthreads();
    unsigned best=~0u;
    for(unsigned i=t;i<576;i+=128) {
        unsigned left=i/24,right=i%24;
        unsigned s=state[left]+state[24+right]+bridges[4*index(3,left)+index(0,right)];
        best=min(best,(s<<10)|i);
    }
    best=__reduce_min_sync(~0u,best);
    if(!(t&31)) vote[t/32]=best;
    __syncthreads();
    if(t<32) {
        unsigned j=__reduce_min_sync(~0u,vote[t%4])&1023;
        if(t<8) path[t]=u[8+(t&4)+index(t%4,t<4?j/24:j%24)];
    }
}

__global__ void align_k16(const uint16_t* walk,uint16_t* p) {
    unsigned t=blockIdx.x*blockDim.x+threadIdx.x;
    unsigned j=wire::packed(t);
    p[t]=walk[(j&~31u)+2*(j&15)+((j>>4)&1)];
}

__global__ void reorder_embed(const int8_t* raw,const uint32_t* bias,const uint16_t* p,
                              int8_t* out,uint32_t* adjusted) {
    unsigned j=blockIdx.x*blockDim.x+threadIdx.x;
    unsigned src=p[j/4];
    reinterpret_cast<uint4*>(out)[j]=reinterpret_cast<const uint4*>(raw)[src*4+(j&3)];
    if(!(j&3)) adjusted[j/4]=bias[src];
}
