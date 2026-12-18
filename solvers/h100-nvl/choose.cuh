#pragma once
// Modified from Yukon #208 (c360b8f1) for full-block producer variants,
// 2026-12-18. All existing plan IDs and the byte-for-byte guard are retained.
// Transient state belongs to setup. Timed runs retain one integer plan ID.
// A validation mismatch excludes a plan. CUDA execution errors abort setup.
namespace digest_plan {
constexpr int count = 7;
// Complete blocks only. The caller routes all odd lengths to the original
// stripe kernel. This remains true for arbitrary shortened GPU batches.
// Based on stripe.cuh from #208. The compression function is unchanged.
// The unchanged digest consumes exactly 128 packed words for each unit.
// For T divisible by 128, the fragment column is constant across the loop.
// Load its two biases once per producer and avoid a shared bias array.
template<int T, int Units, int MinBlocks>
__global__ void __launch_bounds__(T,MinBlocks)
complete_digest(tpow::DigestMidstate mid, uint64_t first_unit, uint32_t units,
              const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
              uint8_t* __restrict__ out) {
    static_assert(T % 128 == 0 && Units <= T && (Units*128)/T==16 && (Units*128)%T==0);
    extern __shared__ __align__(16) uint32_t sy[][132];
    unsigned tid = threadIdx.x, f = tid % 128, lane = f & 31;
    const unsigned col = (f >> 5) * 8 + (lane & 3) * 2;
    const uint2 b = reinterpret_cast<const uint2*>(b5)[col/2];
    const unsigned u0 = blockIdx.x * Units;
    constexpr unsigned n=Units;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0)*128;
    const unsigned j = (lane >> 2)*16 + col/2;
    #pragma unroll 16
    for (unsigned k = 0; k < 16; ++k) {
        const unsigned u=tid/128 + k*(T/128);
        const uint4 v = src[u*128+f];
        auto* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[j] = uint16_t(__byte_perm(v.x*tpow::Q_MUL + b.x, v.y*tpow::Q_MUL + b.y, 0x0073));
        y[j+128] = uint16_t(__byte_perm(v.z*tpow::Q_MUL + b.x, v.w*tpow::Q_MUL + b.y, 0x0073));
    }
    __syncthreads();
    if (tid < n) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0+tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

template<int T, int U>
inline void send(tpow::DigestMidstate mid, uint64_t first, unsigned n, const uint32_t* p,
                 const uint32_t* bias, uint8_t* out, cudaStream_t st) {
    stripe_digest<T,U,8><<<(n+U-1)/U,T,U*132*sizeof(uint32_t),st>>>(mid,first,n,p,bias,out);
}
inline void launch(int plan, tpow::DigestMidstate mid, uint64_t first, unsigned n,
                   const uint32_t* p, const uint32_t* bias, uint8_t* out, cudaStream_t st) {
    switch (plan) {
        case 1: send<512,128>(mid,first,n,p,bias,out,st); break;
        case 2: send<256,64>(mid,first,n,p,bias,out,st); break;
        case 3: send<512,64>(mid,first,n,p,bias,out,st); break;
        case 4:
            stripe_digest<512,64,16><<<(n+63)/64,512,64*132*sizeof(uint32_t),st>>>(
                mid,first,n,p,bias,out);
            break;
        case 5:
            if (n%64 == 0)
                complete_digest<512,64,2><<<n/64,512,64*132*sizeof(uint32_t),st>>>(
                    mid,first,n,p,bias,out);
            else send<512,64>(mid,first,n,p,bias,out,st);
            break;
        case 6:
            if (n%32 == 0)
                complete_digest<256,32,1><<<n/32,256,32*132*sizeof(uint32_t),st>>>(
                    mid,first,n,p,bias,out);
            else send<512,64>(mid,first,n,p,bias,out,st);
            break;
        default: head_digest_kernel<<<(n+kDigestUnits-1)/kDigestUnits,kDigestThreads,kDigestSmem,st>>>(
                     mid,first,n,p,bias,out); break;
    }
}
struct Timers {
    cudaEvent_t a = nullptr, b = nullptr;
    ~Timers() { if (a) cudaEventDestroy(a); if (b) cudaEventDestroy(b); }
};
inline float median3(float a, float b, float c) {
    if (a > b) { float t=a; a=b; b=t; }
    return b<c ? b : (a<c ? c : a);
}
inline int choose(tpow::DigestMidstate mid, unsigned n, const uint32_t* p, const uint32_t* bias,
                  const uint8_t* reference, uint8_t* scratch, cudaStream_t st) {
    Timers t;
    if (cudaEventCreate(&t.a)!=cudaSuccess || cudaEventCreate(&t.b)!=cudaSuccess) return -1;
    bool ok[count] = {true,true,true,true,true,true,true};
    if (cudaFuncSetAttribute(stripe_digest<512,128,8>,cudaFuncAttributeMaxDynamicSharedMemorySize,
                             128*132*sizeof(uint32_t))!=cudaSuccess) {
        (void)cudaGetLastError();
        ok[1]=false;
    }
    for (int k=1; k<count; ++k) if (ok[k]) {
        for (size_t i=0;i<size_t(n)*16;i++) scratch[i]=uint8_t(~reference[i]);
        launch(k,mid,0,n,p,bias,scratch,st);
        if (cudaGetLastError()!=cudaSuccess || cudaStreamSynchronize(st)!=cudaSuccess) return -1;
        for (size_t i=0;i<size_t(n)*16;i++)
            if (scratch[i]!=reference[i]) { ok[k]=false; break; }
    }
    float sum[count][3] = {};
    for (int round=0; round<6; ++round) {
        for (int j=0;j<count;++j) {
            const int k=((round%2 ? count-1-j : j)+round/2)%count;
            if (!ok[k]) continue;
            if (cudaEventRecord(t.a,st)!=cudaSuccess) return -1;
            launch(k,mid,0,n,p,bias,scratch,st);
            if (cudaGetLastError()!=cudaSuccess || cudaEventRecord(t.b,st)!=cudaSuccess ||
                cudaEventSynchronize(t.b)!=cudaSuccess) return -1;
            float ms=0;
            if (cudaEventElapsedTime(&ms,t.a,t.b)!=cudaSuccess) return -1;
            sum[k][round/2]+=ms;
        }
    }
    // A one-percent margin applies to the isolated kernel, not the solver.
    int best=0;
    float cutoff=0.99f*median3(sum[0][0],sum[0][1],sum[0][2]);
    for (int k=1;k<count;k++) if (ok[k]) {
        float s=median3(sum[k][0],sum[k][1],sum[k][2]);
        if (s>0 && s<cutoff) { cutoff=s; best=k; }
    }
    return best;
}
} // namespace digest_plan
