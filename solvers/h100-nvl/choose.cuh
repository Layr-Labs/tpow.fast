#pragma once
// Transient state belongs to setup. Timed runs retain one integer plan ID.
// A validation mismatch excludes a plan. CUDA execution errors abort setup.
namespace digest_plan {
constexpr int count = 4;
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
    bool ok[count] = {true,true,true,true};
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
