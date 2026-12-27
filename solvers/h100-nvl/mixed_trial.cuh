// Standalone mixed-edge diagnostic. Compile explicitly, see memory/mixed_trial.md.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <utility>
#include "wire_layout.h"
#ifdef __CUDACC__
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>
#define MIX_HD __host__ __device__
#else
#define MIX_HD
#endif

namespace mixed_trial {
constexpr unsigned rows = 768, cols = 1024, k = 4096;
constexpr unsigned stride = 8 * (2u << 20), output_bytes = 6 * stride;
constexpr unsigned offset = 0x002a8000u, mul = 0x9e3779b1u;
[[maybe_unused]] constexpr unsigned smem = (192+256)*128;
using Bytes = std::vector<uint8_t>;
struct Tile { unsigned r, c; };

MIX_HD constexpr Tile tile(bool mixed, unsigned b) {
    if (mixed && b < 12) return {(b/4)*256, (b%4)*192};
    if (mixed) return {(b-12)*192, 768};
    return {((b/2)%4)*192, (b%2 + 2*(b/8))*256};
}
// Physical W rows i and i+8 produce adjacent output bytes on a rotated tile.
MIX_HD constexpr unsigned paired(unsigned i) {
    return (i & ~15u) + 2*(i & 7) + ((i >> 3) & 1);
}
// CUDA 13 home_line for strip 0 and a zero page parity bit.
// r64, c64 address 4 KiB sectors. This edge starts at output channel 3072.
MIX_HD inline unsigned sector(unsigned r64, unsigned c64) {
    const unsigned p = 24 + c64 / 2, q = r64 / 3;
    const unsigned line = ((p&1)<<7) | ((p&2)<<5) | ((p>>2)<<8) | (q<<11);
#ifdef __CUDA_ARCH__
    const unsigned bit = __popc(line & 0x1540u) & 1;
#else
    const unsigned bit = __builtin_popcount(line & 0x1540u) & 1;
#endif
    return ((line | (bit<<5)) * 128) + (2*(r64%3) + c64%2) * stride;
}
MIX_HD constexpr unsigned scratch(unsigned group, unsigned row, unsigned warp) {
    return group*16384 + (row/64)*4096 + wire::xvec<64>(row%64, warp);
}
unsigned panel_index(unsigned n, unsigned i, unsigned j) {
    unsigned off = (j/128*n+i)*128 + j%128;
    return off ^ ((off>>3)&112);
}

struct Test {
    Bytes x, w, normal, rotated;
    std::vector<uint32_t> bias, adjusted;
    explicit Test(uint32_t seed) : x(rows*k), w(cols*k), normal(cols*k), rotated(cols*k),
                                   bias(cols), adjusted(cols) {
        auto next = [&] {
            seed ^= seed<<13; seed ^= seed>>17; seed ^= seed<<5;
            return seed;
        };
        for (auto &v:x) v = uint8_t(next());
        for (auto &v:w) v = uint8_t(next());
        for (auto &v:bias) v = next();
        for (unsigned ch=0; ch<cols; ++ch) {
            const unsigned alt = ch<768 ? wire::logical(paired(ch)) : ch;
            for (unsigned j=0; j<k; ++j) {
                normal[panel_index(cols,ch,j)] = w[ch*k+j];
                rotated[panel_index(cols,ch,j)] = w[alt*k+j];
            }
            adjusted[ch] = (bias[ch]-offset)*mul;
        }
    }
    Bytes pack_x() const {
        Bytes a(x.size());
        for (unsigned i=0; i<rows; ++i)
            for (unsigned j=0; j<k; ++j) a[panel_index(rows,i,j)] = x[i*k+j];
        return a;
    }
    Bytes reference() const {
        Bytes ans(output_bytes, 0xcd);
        unsigned count=0;
        // Independent direct dot products and the regular solver's channel permutation.
        for (unsigned r=0; r<rows; ++r) for (unsigned ch=0; ch<cols; ++ch) {
            int sum = 0;
            for (unsigned j=0; j<k; ++j) sum += int8_t(x[r*k+j])*int8_t(w[ch*k+j]);
            const unsigned c = wire::packed(ch);
            const unsigned dst = sector(r/64,c/64)+wire::xvec<64>(r%64,(c%64)/16)+c%16;
            ans[dst] = uint8_t(((uint32_t(sum)+bias[ch])*mul)>>24);
            ++count;
        }
        std::printf("CPU reference %u full-K outputs\n", count);
        return ans;
    }
};

void compare(const Bytes &ref, const Bytes &out, const char *name) {
    for (unsigned i=0; i<output_bytes; ++i) if (ref[i]!=out[i]) {
        std::fprintf(stderr,"%s mismatch at byte %u, expected %u got %u\n",name,i,ref[i],out[i]);
        std::exit(1);
    }
    std::printf("%s OK\n",name);
}

// Emulate every accumulator, paired byte, matrix-store lane and final vector.
void check_host(const Test &t, const Bytes &ref, const Bytes &x, bool mixed) {
    Bytes out(output_bytes,0xcd), visited(output_bytes);
    for (unsigned b=0; b<16; ++b) {
        bool rot = mixed && b<12;
        Tile a=tile(mixed,b);
        Bytes slab(49152);
        for (unsigned tid=0; tid<384; ++tid) {
            unsigned group=tid/128, warp=tid/32%4, lane=tid%32;
            for (unsigned u=0; u<128; ++u) {
                unsigned m=group*64+warp*16+lane/4+8*((u/2)%2);
                unsigned n=8*(u/4)+2*(lane%4)+(u%2);
                unsigned r=a.r+(rot?n:m), w=a.c+(rot?m:n);
                unsigned ch=rot?wire::logical(paired(w)):w;
                uint32_t sum=offset;
                for (unsigned j=0; j<k; ++j)
                    sum+=int8_t(x[panel_index(rows,r,j)])*
                         int8_t((mixed?t.rotated:t.normal)[panel_index(cols,w,j)]);
                uint8_t y=uint8_t((sum*mul+t.adjusted[ch])>>24);
                if (rot) {
                    // Transposed 8x8 matrix of 16-bit values from a 32-lane warp.
                    unsigned addr_lane=8*((u/4)%4)+2*(lane%4)+u%2;
                    slab[scratch(group,32*(u/16)+addr_lane,warp)+2*(lane/4)+(u/2)%2]=y;
                } else {
                    unsigned pos=sector(r/64,w/64)+wire::xvec<64>(r%64,lane%4)+(u/4%8)*2+u%2;
                    if (visited[pos]++) std::abort();
                    out[pos]=y;
                }
            }
        }
        if (rot) for (unsigned i=0;i<slab.size();++i) {
            unsigned pos=sector(a.r/64+(i/4096)%4,a.c/64+i/16384)+i%4096;
            if (visited[pos]++) std::abort();
            out[pos]=slab[i];
        }
    }
    compare(ref,out,mixed?"host mixed":"host control");
}

#ifdef __CUDACC__
template<size_t... I>
__device__ __forceinline__ void issue(uint64_t a,uint64_t b,uint32_t (&c)[8][16],std::index_sequence<I...>) {
    using namespace cute::SM90::GMMA;
    MMA_64x256x32_S32S8S8_SS_TN::fma(a,b,c[I/16][I%16]...,ScaleOut::One);
}
__device__ __forceinline__ uint32_t pack(uint32_t a,uint32_t b,uint32_t c,uint32_t d) {
    return __byte_perm(__byte_perm(a,b,0x7373),__byte_perm(c,d,0x7373),0x5410);
}

// Use ordinary cooperative copies to isolate fragment and epilogue effects.
// After the final wait all three groups can reuse the input panel as scratch.
template<bool Rot>
__global__ void __launch_bounds__(384)
edge(const uint8_t *x,const uint8_t *w,const uint32_t *bias,uint8_t *y,
     unsigned block_base,bool mixed) {
    extern __shared__ __align__(1024) uint8_t buf[];
    unsigned tid=threadIdx.x, group=tid/128, warp=tid/32%4, lane=tid%32;
    Tile a=tile(mixed,block_base+blockIdx.x);
    const unsigned base=unsigned(__cvta_generic_to_shared(buf));
    const uint64_t desc=wire::descriptor_high<128>() | (1u<<16) | (base>>4);
    const uint64_t da=desc+group*512, db=desc+192*8;
    // Eight subarrays allow nvcc 13 to keep all 128 accumulators in registers.
    uint32_t c[8][16];
    #pragma unroll
    for (auto &zz:c) for (auto &z:zz) z=offset;
    #pragma unroll 1
    for (unsigned j=0;j<32;++j) {
        const uint8_t *xp=x+128*(j*rows+a.r), *wp=w+128*(j*cols+a.c);
        const uint8_t *ap=Rot?wp:xp, *bp=Rot?xp:wp;
        auto dst=reinterpret_cast<uint4*>(buf);
        #pragma unroll
        for (unsigned i=0;i<192*8;i+=384) dst[tid+i]=reinterpret_cast<const uint4*>(ap)[tid+i];
        #pragma unroll
        for (unsigned i=0;i<256*8;i+=384)
            if (tid+i<256*8) dst[192*8+tid+i]=reinterpret_cast<const uint4*>(bp)[tid+i];
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        __syncthreads();
        #pragma unroll
        for (auto &zz:c) for (auto &z:zz) cute::warpgroup_fence_operand(z);
        cute::warpgroup_arrive();
        #pragma unroll
        for (int h=0;h<4;++h) issue(da+2*h,db+2*h,c,std::make_index_sequence<128>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto &zz:c) for (auto &z:zz) cute::warpgroup_fence_operand(z);
        __syncthreads();
    }
    if constexpr (Rot) {
        unsigned ch=a.c+64*group+16*warp+2*(lane/4);
        uint32_t b0=bias[wire::logical(ch)], b1=bias[wire::logical(ch+1)];
        #pragma unroll
        for (int g=0;g<8;++g) {
            uint32_t p[4];
            #pragma unroll
            for (int j=0;j<4;++j) {
                unsigned i=4*j;
                p[j]=pack(c[g][i]*mul+b0,c[g][i+2]*mul+b1,c[g][i+1]*mul+b0,c[g][i+3]*mul+b1);
            }
            unsigned addr=base+scratch(group,32*g+lane,warp);
            asm volatile("stmatrix.sync.aligned.x4.trans.m8n8.shared.b16 [%0], {%1,%2,%3,%4};"
                         :: "r"(addr),"r"(p[0]),"r"(p[1]),"r"(p[2]),"r"(p[3]) : "memory");
        }
        __syncthreads();
        #pragma unroll
        for (unsigned i=0;i<4;++i) {
            unsigned dst=sector(a.r/64+i,a.c/64+group);
            #pragma unroll
            for (unsigned j=0;j<2;++j) {
                unsigned off=(tid%128+128*j)*16;
                *reinterpret_cast<uint4*>(y+dst+off)=
                    *reinterpret_cast<uint4*>(buf+group*16384+i*4096+off);
            }
        }
    } else {
        unsigned r=a.r+64*group+16*warp+lane/4;
        #pragma unroll
        for (int g=0;g<4;++g) {
            uint32_t p[2][16];
            #pragma unroll
            for (int j=0;j<8;++j) {
                unsigned n=a.c+64*g+8*j+2*(lane%4);
                uint2 b=*reinterpret_cast<const uint2*>(bias+n);
                #pragma unroll
                for (int i=0;i<2;++i) {
                    unsigned f=g*32+4*j+2*i;
                    p[i][2*j]=c[f/16][f%16]*mul+b.x;
                    p[i][2*j+1]=c[f/16][f%16+1]*mul+b.y;
                }
            }
            #pragma unroll
            for (int i=0;i<2;++i) {
                uint32_t *v=p[i];
                uint4 z=make_uint4(pack(v[0],v[1],v[2],v[3]),pack(v[4],v[5],v[6],v[7]),
                                   pack(v[8],v[9],v[10],v[11]),pack(v[12],v[13],v[14],v[15]));
                unsigned dst=sector(r/64,a.c/64+g)+wire::xvec<64>(r%64+8*i,lane%4);
                *reinterpret_cast<uint4*>(y+dst)=z;
            }
        }
    }
}
#endif

#ifdef __CUDACC__
void cuda_ok(cudaError_t e) {
    if (e!=cudaSuccess) {
        std::fprintf(stderr,"CUDA error %s\n",cudaGetErrorString(e));
        std::exit(2);
    }
}
template<class T> T *upload(const std::vector<T> &v) {
    T *d=nullptr;
    cuda_ok(cudaMalloc(&d,v.size()*sizeof(T)));
    cuda_ok(cudaMemcpy(d,v.data(),v.size()*sizeof(T),cudaMemcpyHostToDevice));
    return d;
}
void check_device(const Test &t,const Bytes &ref,const Bytes &x) {
    auto dx=upload(x), dw=upload(t.normal), dr=upload(t.rotated);
    auto db=upload(t.adjusted);
    Bytes out(output_bytes);
    uint8_t *dy=nullptr;
    cuda_ok(cudaMalloc(&dy,output_bytes));
    cuda_ok(cudaFuncSetAttribute(edge<true>,cudaFuncAttributeMaxDynamicSharedMemorySize,smem));
    cuda_ok(cudaFuncSetAttribute(edge<false>,cudaFuncAttributeMaxDynamicSharedMemorySize,smem));
    auto launch=[&](bool mixed){
        if (mixed) edge<true><<<12,384,smem>>>(dx,dr,db,dy,0,true);
        else edge<false><<<12,384,smem>>>(dx,dw,db,dy,0,false);
        cuda_ok(cudaGetLastError());
        edge<false><<<4,384,smem>>>(dx,mixed?dr:dw,db,dy,12,mixed);
        cuda_ok(cudaGetLastError());
    };
    for (bool mixed:{false,true}) {
        cuda_ok(cudaMemset(dy,0xcd,output_bytes));
        launch(mixed);
        cuda_ok(cudaMemcpy(out.data(),dy,output_bytes,cudaMemcpyDeviceToHost));
        compare(ref,out,mixed?"device mixed":"device control");
    }
    cudaEvent_t begin,end;
    cuda_ok(cudaEventCreate(&begin));
    cuda_ok(cudaEventCreate(&end));
    for (int trial=0;trial<8;++trial) {
        bool mixed=(trial%4==1 || trial%4==2);
        cuda_ok(cudaEventRecord(begin));
        for (int it=0;it<100;++it) launch(mixed);
        cuda_ok(cudaEventRecord(end));
        cuda_ok(cudaEventSynchronize(end));
        float ms=0;
        cuda_ok(cudaEventElapsedTime(&ms,begin,end));
        std::printf("edge-only %s %.3f us/iteration\n",mixed?"mixed":"control",ms*10);
    }
    cuda_ok(cudaEventDestroy(begin)); cuda_ok(cudaEventDestroy(end));
    cuda_ok(cudaFree(dx)); cuda_ok(cudaFree(dw)); cuda_ok(cudaFree(dr));
    cuda_ok(cudaFree(db)); cuda_ok(cudaFree(dy));
}
#endif
} // namespace mixed_trial

int main(int argc,char **argv) {
    using namespace mixed_trial;
    uint32_t seed=argc>1?uint32_t(std::strtoul(argv[1],nullptr,0)):123456789u;
    if (!seed) return 2;
    Test t(seed);
    auto ref=t.reference(), x=t.pack_x();
    check_host(t,ref,x,false);
    check_host(t,ref,x,true);
#ifdef __CUDACC__
    check_device(t,ref,x);
#endif
    return 0;
}
