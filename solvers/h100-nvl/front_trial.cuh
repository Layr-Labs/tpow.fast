// Standalone Hopper diagnostic. Build with -x cu or -x c++ for host-only tests.
// The ranked solver does not include this file.
#include "tpow_device.cuh"
#include <algorithm>
#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <utility>
#include <vector>

#ifdef __CUDACC__
#include <cuda.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>
#include <cute/arch/mma_sm90_gmma_ext.hpp>
#define BOTH __host__ __device__
#else
#define BOTH
#endif

namespace front_trial {
constexpr int rows = 128, depth = 4096, cols = 4096;
constexpr unsigned offset = 0x002a8000u;
constexpr int shared = 231520;
constexpr int first = (4*8192 + 8*16384 + 256 + 8192 + 32*132*4 + 1023) & ~1023;
constexpr int plane = (128+192)*64;
constexpr int bars = first + 2*plane;
static_assert(bars + 16 <= shared);
static_assert(offset + 128*128*depth < (1u<<31));

BOTH constexpr int width(int period, int step) {
    return period == 13 ? (step == 12 ? 128 : 160) : (step%3 == 1 ? 128 : 192);
}
BOTH constexpr int row(int tid, int reg) {
    return 16*(tid/32) + ((tid%32)/4) + 8*((reg/2)&1);
}
BOTH constexpr int channel(int tid, int reg) {
    return (reg/4)*8 + (tid%4)*2 + (reg&1);
}

// Enumerate fragment ownership plus the SW64 addressing of every 16-byte vector.
void host_layout(int period) {
    std::vector<unsigned char> seen(rows*cols);
    for (int rank = 0; rank < 2; ++rank) {
        int col = rank*2048;
        for (int i = 0; i < period; ++i) {
            int n = width(period,i);
            for (int t = 0; t < 256; ++t)
                for (int j = 0; j < n/2; ++j) {
                    int r = row(t,j), c = channel(t,j);
                    assert(r < rows && c < n && col+c < cols);
                    ++seen[r*cols+col+c];
                }
            for (int slot = 0; slot < 2; ++slot) {
                int base = first + plane*slot;
                assert(base % 1024 == 0);
                std::vector<bool> used(plane/16);
                for (int v = 0; v < (rows+n)*4; ++v) {
                    int p = v ^ ((v >> 3) & 3);
                    assert(base+16*p+16 <= base+plane && !used[p]);
                    used[p] = true;
                }
            }
            col += n;
        }
        assert(col == (rank+1)*2048);
    }
    assert(std::all_of(seen.begin(), seen.end(), [](int n){return n==1;}));
    std::printf("N schedule %d, %zu fragments exactly once\n", period, seen.size());
}

// For one embedding pair the two writers and two reading CTAs may advance
// independently. Reuse waits for both readers on the old generation.
// A reader needs both writers for all three rows before releasing any.
// This deliberately models the latest possible return of each trio.
void ring_test(int slots) {
    std::mt19937 random(213);
    for (int rep=0; rep<64; ++rep) {
        int written[2]{}, retired[2]{};
        constexpr int end = 3*10296;
        while (std::min(retired[0],retired[1]) < end) {
            const int free = std::min(retired[0],retired[1])+slots;
            const int ready = std::min(written[0],written[1]);
            int actions[4], count=0;
            for (int i=0; i<2; ++i) {
                if (written[i]<end && written[i]<free) actions[count++]=i;
                if (retired[i]+3<=ready) actions[count++]=i+2;
            }
            assert(count);
            int a=actions[random()%count];
            if (a<2) ++written[a];
            else retired[a-2]+=3;
        }
    }
    std::printf("X0 ring %d, 64 skewed full-bundle schedules passed\n",slots);
}

using Bytes = std::vector<int8_t>;
using Bias = std::vector<uint32_t>;
Bytes reference(const Bytes& x,const Bytes& w,const Bias& b) {
    Bytes result(rows*cols);
    for (int i=0; i<rows; ++i)
        for (int j=0; j<cols; ++j) {
            int dot=0;
            for (int k=0; k<depth; ++k) dot += int(x[i*depth+k])*int(w[j*depth+k]);
            uint32_t adjusted = (b[j]-offset)*tpow::Q_MUL;
            result[i*cols+j]=tpow::q(dot,b[j]);
            assert(uint8_t(result[i*cols+j]) == (((offset+dot)*tpow::Q_MUL+adjusted)>>24));
        }
    return result;
}

#ifdef __CUDACC__
void check(cudaError_t status) {
    if (status != cudaSuccess) {
        std::fprintf(stderr,"%s\n",cudaGetErrorString(status));
        std::exit(1);
    }
}
CUtensorMap tensor(void *src, unsigned height, unsigned box) {
    CUtensorMap map{};
    cuuint64_t dims[]{depth,height}, pitch[]{depth};
    cuuint32_t sizes[]{64,box}, stride[]{1,1};
    if (cuTensorMapEncodeTiled(&map,CU_TENSOR_MAP_DATA_TYPE_UINT8,2,src,dims,pitch,
            sizes,stride,CU_TENSOR_MAP_INTERLEAVE_NONE,CU_TENSOR_MAP_SWIZZLE_64B,
            CU_TENSOR_MAP_L2_PROMOTION_L2_128B,CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) != CUDA_SUCCESS) {
        std::fprintf(stderr,"tensor map encode failed\n");
        std::exit(1);
    }
    return map;
}

template<int N, size_t... I>
__device__ __forceinline__ void mma(uint64_t a,uint64_t b,uint32_t *c,std::index_sequence<I...>) {
    using namespace cute::SM90::GMMA;
    if constexpr (N==128) MMA_64x128x32_S32S8S8_SS_TN::fma(a,b,c[I]...,ScaleOut::One);
    if constexpr (N==160) MMA_64x160x32_S32S8S8_SS_TN::fma(a,b,c[I]...,ScaleOut::One);
    if constexpr (N==192) MMA_64x192x32_S32S8S8_SS_TN::fma(a,b,c[I]...,ScaleOut::One);
}
__device__ __forceinline__ void load(unsigned dst,const CUtensorMap* map,int k,int y,unsigned bar) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cta.global.tile.mbarrier::complete_tx::bytes "
                 "[%0], [%1, {%2,%3}], [%4];" :: "r"(dst),"l"(map),"r"(k),"r"(y),"r"(bar) : "memory");
}
__device__ __forceinline__ void join() {
    asm volatile("bar.sync 6, 256;" ::: "memory");
}

template<int N>
__device__ __forceinline__ void tile(unsigned base,const CUtensorMap *x,const CUtensorMap *w,
                                    const uint32_t* bias,int start,int8_t *out) {
    const unsigned tid=threadIdx.x;
    uint32_t c[N/2];
    #pragma unroll
    for (auto &v:c) v=offset;
    const auto issue=[&](int step) {
        unsigned dst=base+first+(step&1)*plane, bar=base+bars+(step&1)*8;
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar),"r"((rows+N)*64) : "memory");
        load(dst,x,64*step,0,bar);
        load(dst+rows*64,w,64*step,start,bar);
    };
    if (!tid) issue(0);
    #pragma unroll 1
    for (int j=0;j<64;++j) {
        if (!tid && j<63) issue(j+1);
        unsigned bar=base+bars+(j&1)*8;
        asm volatile("{ .reg .pred p; again: mbarrier.try_wait.parity.shared::cta.b64 p,[%0],%1;"
                     " @!p bra again; }" :: "r"(bar),"r"((j>>1)&1) : "memory");
        unsigned stage=base+first+(j&1)*plane;
        constexpr uint64_t desc=(2ull<<62)|(32ull<<32)|(1ull<<16);
        uint64_t a=desc|((stage+(tid/128)*4096)>>4);
        uint64_t b=desc|((stage+rows*64)>>4);
        #pragma unroll
        for(auto &v:c) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        mma<N>(a,b,c,std::make_index_sequence<N/2>{});
        mma<N>(a+2,b+2,c,std::make_index_sequence<N/2>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for(auto &v:c) cute::warpgroup_fence_operand(v);
        join(); // Both readers are done before issuing j+2 into the same stage.
    }
    #pragma unroll
    for (int j=0;j<N/2;j+=2) {
        int col=start+channel(tid,j);
        uint32_t lo=c[j]*tpow::Q_MUL+bias[col], hi=c[j+1]*tpow::Q_MUL+bias[col+1];
        auto dst=out+row(tid,j)*cols+col;
        *reinterpret_cast<uint16_t*>(dst)=uint16_t((lo>>24)|((hi>>16)&0xff00));
    }
}

template<int Period>
__global__ __launch_bounds__(384) void helper(
    const __grid_constant__ CUtensorMap x, const __grid_constant__ CUtensorMap w128,
    const __grid_constant__ CUtensorMap wide, const uint32_t *bias,int8_t *out,
    unsigned long long *cycles,int rounds) {
    extern __shared__ __align__(1024) uint8_t scratch[];
    unsigned base=unsigned(__cvta_generic_to_shared(scratch));
    if (threadIdx.x>=256) return; // WG2 is reserved for input and digest in the solver.
    if (!threadIdx.x) {
        for (int i=0;i<2;++i)
            asm volatile("mbarrier.init.shared::cta.b64 [%0],1;"::"r"(base+bars+i*8):"memory");
        asm volatile("fence.proxy.async.shared::cta;":::"memory");
    }
    join();
    for (int round=0;round<rounds;++round) {
        int col=blockIdx.x*2048;
        #pragma unroll 1
        for (int step=0;step<Period;++step) {
            unsigned long long begin=clock64();
            int n=width(Period,step);
            if (n==128) tile<128>(base,&x,&w128,bias,col,out);
            else if constexpr (Period==13) tile<160>(base,&x,&wide,bias,col,out);
            else tile<192>(base,&x,&wide,bias,col,out);
            join();
            if (!threadIdx.x) cycles[(round*2+blockIdx.x)*Period+step]=clock64()-begin;
            col+=n;
        }
    }
}
template<typename T>
T *upload(const std::vector<T>& v) {
    T *p;
    check(cudaMalloc(&p,v.size()*sizeof(T)));
    check(cudaMemcpy(p,v.data(),v.size()*sizeof(T),cudaMemcpyHostToDevice));
    return p;
}

template<int Period>
void run(const Bytes& x,const Bytes& w,Bias b,const Bytes& expected) {
    constexpr int rounds=33;
    for (auto &v:b) v=(v-offset)*tpow::Q_MUL;
    Bytes result(expected.size(),0);
    std::vector<unsigned long long> cycles(rounds*2*Period);
    auto dx=upload(x), dw=upload(w), dy=upload(result);
    auto db=upload(b);
    auto dc=upload(cycles);
    check(cudaFuncSetAttribute(helper<Period>,cudaFuncAttributeMaxDynamicSharedMemorySize,shared));
    helper<Period><<<2,384,shared>>>(tensor(dx,rows,rows),tensor(dw,cols,128),
        tensor(dw,cols,width(Period,0)),db,dy,dc,rounds);
    check(cudaGetLastError());
    check(cudaMemcpy(result.data(),dy,result.size(),cudaMemcpyDeviceToHost));
    check(cudaMemcpy(cycles.data(),dc,cycles.size()*sizeof(cycles[0]),cudaMemcpyDeviceToHost));
    for (size_t i=0;i<result.size();++i) {
        if (result[i]!=expected[i]) {
            std::fprintf(stderr,"schedule %d mismatch %zu, got %d expected %d\n",
                         Period,i,int(result[i]),int(expected[i]));
            std::exit(1);
        }
    }
    for (int n : {128,width(Period,0)}) {
        std::vector<unsigned long long> samples;
        for (size_t i=2*Period;i<cycles.size();++i)
            if (width(Period,i%Period)==n) samples.push_back(cycles[i]);
        std::sort(samples.begin(),samples.end());
        std::printf("GPU checked %d visits N%d, cycles p50 %llu p95 %llu\n",Period,n,
                    samples[samples.size()/2],samples[95*samples.size()/100]);
    }
    check(cudaFree(dx)); check(cudaFree(dw)); check(cudaFree(dy));
    check(cudaFree(db)); check(cudaFree(dc));
}
#endif
} // namespace front_trial

int main() {
    using namespace front_trial;
    for(int n : {12,13}) host_layout(n);
    for(int slots : {4,8}) ring_test(slots);
    Bytes x(rows*depth), w(cols*depth);
    Bias b(cols);
    std::mt19937 g(378);
    for(auto &i:x) i=int(g()%256)-128;
    for(auto &i:w) i=int(g()%256)-128;
    for(auto &i:b) i=g();
    std::fill_n(x.begin(),depth,-128);
    std::fill_n(w.begin(),depth,-128);
    std::fill_n(w.begin()+depth,depth,127);
    auto expected=reference(x,w,b);
    std::printf("host checked %zu K4096 dots and bias corrections\n",expected.size());
#ifdef __CUDACC__
    run<13>(x,w,b,expected);
    run<12>(x,w,b,expected);
#endif
}
