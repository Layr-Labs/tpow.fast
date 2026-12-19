#ifndef TPOW_ENABLE_NON_AMX_HOST
#define TPOW_ENABLE_NON_AMX_HOST 1
#endif

#include "amx_policy.h"
#include "tpow_device.cuh"

#if defined(__linux__) && defined(__x86_64__) && !defined(T8_EMULATE) && \
    ((defined(__GNUC__) && __GNUC__ >= 11) || (defined(__clang__) && __clang_major__ >= 15))
#define T8_NATIVE 1
#include <cpuid.h>
#include <immintrin.h>
#else
#define T8_NATIVE 0
#endif

#if defined(T8_EMULATE) && defined(__ARM_FEATURE_DOTPROD)
#include <arm_neon.h>
#endif
#if T8_NATIVE || defined(T8_EMULATE)
#ifndef T8_FREESTANDING
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#if T8_NATIVE
#include <sched.h>
#include <sys/syscall.h>
#if defined(TPOW_AMX_BENCH) && defined(TPOW_PERF)
#include <linux/perf_event.h>
#endif
#endif
#endif

#if T8_NATIVE
// SHA extensions compute the same SHA-256 words as the scalar helpers.
// Include only in the x86 host translation unit, after tpow_device.cuh.
namespace amx_sha {

#define AMX_HASH __attribute__((target("sha,ssse3")))

struct State {
    __m128i abef, cdgh;
};

AMX_HASH inline State initial() {
    return {_mm_setr_epi32(0x9b05688cu, 0x510e527fu, 0xbb67ae85u, 0x6a09e667u),
            _mm_setr_epi32(0x5be0cd19u, 0x1f83d9abu, 0xa54ff53au, 0x3c6ef372u)};
}

AMX_HASH inline __m128i byteswap(__m128i a) {
    return _mm_shuffle_epi8(a, _mm_setr_epi8(3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12));
}

// Each input register holds four consecutive big-endian SHA words.
AMX_HASH inline void block(State& s, __m128i a, __m128i b, __m128i c, __m128i d) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    __m128i w[4] = {a, b, c, d};
    __m128i abef = s.abef, cdgh = s.cdgh;
    #pragma GCC unroll 16
    for (int t = 0; t < 16; ++t) {
        const int i = t & 3;
        if (t >= 4) {
            __m128i x = _mm_sha256msg1_epu32(w[i], w[(i+1)&3]);
            x = _mm_add_epi32(x, _mm_alignr_epi8(w[(i+3)&3], w[(i+2)&3], 4));
            w[i] = _mm_sha256msg2_epu32(x, w[(i+3)&3]);
        }
        const auto k = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
        const auto wk = _mm_add_epi32(w[i], k);
        cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk);
        abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk, 8));
    }
    s.abef = _mm_add_epi32(s.abef, abef);
    s.cdgh = _mm_add_epi32(s.cdgh, cdgh);
}

AMX_HASH inline __m128i load(const uint32_t* p) {
    return _mm_loadu_si128(reinterpret_cast<const __m128i*>(p));
}

AMX_HASH inline void write16(uint8_t* out, __m128i words) {
    // Registers contain D,C,B,A (or H,G,F,E), least-significant lane first.
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out),
                     _mm_shuffle_epi8(words, _mm_setr_epi8(15,14,13,12,11,10,9,8,7,6,5,4,3,2,1,0)));
}

AMX_HASH inline void prg(const tpow::PrgMidstate& prefix, uint64_t ctr, uint8_t* out) {
    State s = initial();
    block(s, load(prefix.w), load(prefix.w + 4),
          _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr))),
          _mm_setr_epi32(tpow::bswap32(uint32_t(ctr >> 32)), 0x80000000u, 0, 52 * 8));
    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
    write16(out + 16, _mm_unpacklo_epi64(s.cdgh, s.abef));
}

// Two-block interleaved SHA-NI PRG: hides sha256rnds2 latency on Zen 4 and
// optionally folds the 0x80 sign-flip XOR or signed->unsigned byte sum in-register.
template<bool xor_out, bool want_sum>
AMX_HASH inline uint32_t prg2(const tpow::PrgMidstate& prefix, uint64_t ctr0, uint64_t ctr1,
                              uint8_t* out0, uint8_t* out1) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    const __m128i iv_abef = _mm_setr_epi32(0x9b05688cu, 0x510e527fu, 0xbb67ae85u, 0x6a09e667u);
    const __m128i iv_cdgh = _mm_setr_epi32(0x5be0cd19u, 0x1f83d9abu, 0xa54ff53au, 0x3c6ef372u);
    const __m128i a = load(prefix.w);
    const __m128i b = load(prefix.w + 4);
    __m128i w0[4] = {
        a, b,
        _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr0))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr0 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i w1[4] = {
        a, b,
        _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr1))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr1 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i abef0 = iv_abef, cdgh0 = iv_cdgh;
    __m128i abef1 = iv_abef, cdgh1 = iv_cdgh;
    #pragma GCC unroll 16
    for (int t = 0; t < 16; ++t) {
        const int i = t & 3;
        if (t >= 4) {
            __m128i x0 = _mm_sha256msg1_epu32(w0[i], w0[(i+1)&3]);
            __m128i x1 = _mm_sha256msg1_epu32(w1[i], w1[(i+1)&3]);
            x0 = _mm_add_epi32(x0, _mm_alignr_epi8(w0[(i+3)&3], w0[(i+2)&3], 4));
            x1 = _mm_add_epi32(x1, _mm_alignr_epi8(w1[(i+3)&3], w1[(i+2)&3], 4));
            w0[i] = _mm_sha256msg2_epu32(x0, w0[(i+3)&3]);
            w1[i] = _mm_sha256msg2_epu32(x1, w1[(i+3)&3]);
        }
        const auto k = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
        const auto wk0 = _mm_add_epi32(w0[i], k);
        const auto wk1 = _mm_add_epi32(w1[i], k);
        cdgh0 = _mm_sha256rnds2_epu32(cdgh0, abef0, wk0);
        cdgh1 = _mm_sha256rnds2_epu32(cdgh1, abef1, wk1);
        abef0 = _mm_sha256rnds2_epu32(abef0, cdgh0, _mm_srli_si128(wk0, 8));
        abef1 = _mm_sha256rnds2_epu32(abef1, cdgh1, _mm_srli_si128(wk1, 8));
    }
    abef0 = _mm_add_epi32(abef0, iv_abef);
    cdgh0 = _mm_add_epi32(cdgh0, iv_cdgh);
    abef1 = _mm_add_epi32(abef1, iv_abef);
    cdgh1 = _mm_add_epi32(cdgh1, iv_cdgh);
    const __m128i shuf = _mm_setr_epi8(15,14,13,12,11,10,9,8,7,6,5,4,3,2,1,0);
    __m128i o0a = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh0, abef0), shuf);
    __m128i o0b = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh0, abef0), shuf);
    __m128i o1a = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh1, abef1), shuf);
    __m128i o1b = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh1, abef1), shuf);
    const __m128i sign = _mm_set1_epi8(char(0x80));
    if constexpr (xor_out) {
        o0a = _mm_xor_si128(o0a, sign);
        o0b = _mm_xor_si128(o0b, sign);
        o1a = _mm_xor_si128(o1a, sign);
        o1b = _mm_xor_si128(o1b, sign);
    }
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out0), o0a);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out0 + 16), o0b);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out1), o1a);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out1 + 16), o1b);
    if constexpr (want_sum) {
        const __m128i zero = _mm_setzero_si128();
        __m128i s = _mm_sad_epu8(xor_out ? o0a : _mm_xor_si128(o0a, sign), zero);
        s = _mm_add_epi64(s, _mm_sad_epu8(xor_out ? o0b : _mm_xor_si128(o0b, sign), zero));
        s = _mm_add_epi64(s, _mm_sad_epu8(xor_out ? o1a : _mm_xor_si128(o1a, sign), zero));
        s = _mm_add_epi64(s, _mm_sad_epu8(xor_out ? o1b : _mm_xor_si128(o1b, sign), zero));
        s = _mm_add_epi64(s, _mm_srli_si128(s, 8));
        return uint32_t(_mm_cvtsi128_si32(s));
    }
    return 0;
}

AMX_HASH inline void digest(const tpow::DigestMidstate& prefix, uint64_t unit,
                            const uint32_t* y, uint8_t* out) {
    State s = initial();
    block(s, load(prefix.w), load(prefix.w + 4),
          _mm_setr_epi32(prefix.w[8], prefix.w[9], tpow::bswap32(uint32_t(unit)),
                         tpow::bswap32(uint32_t(unit >> 32))),
          byteswap(load(y)));
    y += 4;
    for (int i = 0; i < 7; ++i, y += 16)
        block(s, byteswap(load(y)), byteswap(load(y + 4)), byteswap(load(y + 8)), byteswap(load(y + 12)));
    block(s, byteswap(load(y)), byteswap(load(y + 4)), byteswap(load(y + 8)),
          _mm_setr_epi32(0x80000000u, 0, 0, 560 * 8));
    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
}

#undef AMX_HASH
} // namespace amx_sha

#endif
namespace amx {
namespace {
constexpr unsigned grain=policy::grain;
#ifdef TPOW_AMX_BENCH
Plan plan=defaults;
constexpr unsigned max_job=24, max_batch=8;
constexpr int max_threads=threads;
Mode mode=Mode::exact;
int allowed=0;
#else
constexpr Plan plan=defaults;
constexpr unsigned max_job=(defaults.big+1)&~1u, max_batch=defaults.batch;
constexpr int max_threads=threads;
struct Profile { uint64_t part[5]; };
#endif
template<bool active> inline uint64_t tick() {
    if constexpr(!active) return 0;
#if T8_NATIVE
    unsigned a,d;
    asm volatile("lfence; rdtsc; lfence" : "=a"(a),"=d"(d) :: "memory");
    return uint64_t(d)<<32|a;
#else
    timespec t{}; clock_gettime(CLOCK_MONOTONIC,&t);
    return uint64_t(t.tv_sec)*1000000000ull+t.tv_nsec;
#endif
}
constexpr int rows=16*max_job;

// All shared state accessed by multiple workers uses acquire/release.
// Use the compiler primitives so the worker also builds freestanding.
template<class T> struct Atomic {
    T x{};
    T load() const { return __atomic_load_n(&x,__ATOMIC_ACQUIRE); }
    void store(T v) { __atomic_store_n(&x,v,__ATOMIC_RELEASE); }
    bool claim(T& expected,T value) {
        return __atomic_compare_exchange_n(&x,&expected,value,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE);
    }
};
struct alignas(64) Scratch {
    int8_t buf[max_batch+1][rows*width];
    uint32_t head[max_job * 128];
    int32_t sums[2][32*32];
};
struct alignas(64) Args {
    bool reverse;
    int cpu;
    unsigned id, physical;
    Atomic<unsigned> phase;
    uint64_t cost;
    Profile stats;
    Scratch batch;
};
struct Job { unsigned delta,count; };
Args args[max_threads];
pthread_t pool[max_threads];
int active;
const Model* model;
Model* cpu_model;
bool gen_cpu_model;
tpow::SeedWords model_sw;
tpow::PrgMidstate inputs;
tpow::DigestMidstate digest;
uint64_t end_unit, wall_start, cpu_start, deadline;
unsigned capacity;
bool unlimited;
alignas(64) Atomic<bool> stop, closing, approaching;
alignas(64) Atomic<unsigned> next;
Atomic<unsigned> ready[max_units / grain];
alignas(64) uint8_t results[max_units*16];


uint64_t now(clockid_t id) {
    timespec ts{};
    if (clock_gettime(id,&ts)) return 0;
    return uint64_t(ts.tv_sec)*1000000000ull+uint64_t(ts.tv_nsec);
}
bool cancel() { stop.store(true); return false; }

bool budget() {
    while (!stop.load()) {
        const uint64_t wall=now(CLOCK_MONOTONIC);
        if (deadline && wall>=deadline) return cancel();
        if (unlimited) return true;
        int delay=policy::pause_ns(wall_start,cpu_start,wall,now(CLOCK_PROCESS_CPUTIME_ID));
        if (delay<0) return cancel();
        if (!delay) return true;
        if (closing.load()) return false;
        const timespec ts={0,delay};
        if (nanosleep(&ts,nullptr)!=0) return cancel();
    }
    return false;
}

bool synchronize(Args& arg) {
    // One writer per monotone phase counter. Reaching generation g+1
    // requires observing every worker at g. Acquire of any later value
    // still sees that worker's writes before g. No wrap in max_units.
    const unsigned phase=arg.phase.load()+1;
    arg.phase.store(phase);
    for(int i=0;i<plan.workers;++i) {
        auto& peer=args[i];
        unsigned spins=0;
        while (peer.phase.load()<phase) {
            if (stop.load()) return false;
#if T8_NATIVE
            _mm_pause();
#endif
            if (++spins==65536) {
                spins=0;
                if (!budget()) return false;
            }
        }
    }
    return !stop.load();
}

#if T8_NATIVE
enum class Backend { none, amx, avx512_vnni, avx2 };
Backend backend = Backend::none;
bool sha_ni;
struct alignas(64) TileConfig {
    uint8_t palette=1, start=0, reserved[14]={};
    uint16_t cols[16]={64,64,64,64,64,64,64,64};
    uint8_t height[16]={16,16,16,16,16,16,16,16};
};
static_assert(sizeof(TileConfig)==64);
alignas(64) constexpr TileConfig config{};

// Runtime-dispatched non-AMX x86_64 backends:
// - vnni_layer (external canonical amx::Model layout, runtime wcorr)
// - vnni_layer_fast (CPU-generated 4-panel contiguous layout, folded bias,
//   pre-XORed u8 activations -> zero wsum loop, zero vpsubd, zero inner xor)
#define T8_VNNI_ISA __attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))
#define T8_AVX2_ISA __attribute__((target("avx2")))

// Exact signed int8 dot product via unsigned-bias identity:
//   u8(a ^ 0x80) = int(a) + 128
//   sum_k (a_k + 128) * w_k - 128 * sum_k w_k = sum_k a_k * w_k
// Max |acc| <= 4096 * 255 * 128 = 1.337e8 << INT32_MAX (zero overflow).
// When folded bias b' = (b - 128 * sum_k w_k) * Q_MUL mod 2^32 is precomputed
// during CPU SHA-NI weight generation, (acc * Q_MUL + b') >> 24 is bit-exact.
template<int depth,int cols,bool profile>
__attribute__((noinline)) T8_VNNI_ISA bool vnni_layer_fast(Args& arg,int count,const int8_t* a,
                                                           const int8_t* w,const uint32_t* bias,
                                                           int8_t* y) {
    constexpr int stage=depth==64?1:cols==32?4:2;
    constexpr int blocks=depth/64;
    const __m512i qmul=_mm512_set1_epi32(int(tpow::Q_MUL));
    if constexpr(cols>=64) {
        const __m512i sign80=_mm512_set1_epi32(int(0x80808080u));
        for (int j0=0;j0<cols;j0+=256) {
            if (!budget()) return false;
            const int end=j0+256<cols?j0+256:cols;
            for (int i0=0;i0<count;i0+=256) {
                const int last=i0+256<count?i0+256:count;
                for (int j_off=j0;j_off<end;j_off+=64) {
                    int j=j_off;
                    if constexpr(depth==4096 && cols==4096)
                        if (arg.reverse) j=cols-64-j_off;
                    const uint64_t t0=tick<profile>();
                    const int8_t* wj=w+size_t(j)*depth;
                    const uint32_t* bj=bias+j;
                    for (int i=i0;i<last;i+=32) {
                        int8_t* dst=y+size_t(i)*cols+(j/64)*2048;
                        const int8_t* ai=a+size_t(i)*depth;
                        // 6+6+4 row tiling per 16-row half (24 ZMM acc + 4 wv + 1 av = 29 <= 32 ZMMs):
                        // cuts L1D/L2 weight sweeps by 25% (6 passes vs 8 per 32 rows) with 0 ZMM spills.
#define T8_VNNI_STEP(NR, RB) do {                                                                          \
                            constexpr int _rb=(RB);                                                        \
                            __m512i acc[(NR)][4];                                                          \
                            for (int r=0;r<(NR);++r) {                                                     \
                                acc[r][0]=_mm512_setzero_si512();                                          \
                                acc[r][1]=_mm512_setzero_si512();                                          \
                                acc[r][2]=_mm512_setzero_si512();                                          \
                                acc[r][3]=_mm512_setzero_si512();                                          \
                            }                                                                              \
                            for (int k=0;k<blocks;++k) {                                                   \
                                const int8_t* ak=ai+k*2048+_rb*64;                                         \
                                const int8_t* wk=wj+k*4096;                                                \
                                for (int q=0;q<16;++q) {                                                   \
                                    const __m512i wv0=_mm512_load_si512(wk+q*256);                         \
                                    const __m512i wv1=_mm512_load_si512(wk+q*256+64);                      \
                                    const __m512i wv2=_mm512_load_si512(wk+q*256+128);                     \
                                    const __m512i wv3=_mm512_load_si512(wk+q*256+192);                     \
                                    for (int r=0;r<(NR);++r) {                                             \
                                        uint32_t au;                                                       \
                                        __builtin_memcpy(&au,ak+r*64+q*4,4);                               \
                                        const __m512i av=_mm512_set1_epi32(int(au));                       \
                                        acc[r][0]=_mm512_dpbusd_epi32(acc[r][0],av,wv0);                   \
                                        acc[r][1]=_mm512_dpbusd_epi32(acc[r][1],av,wv1);                   \
                                        acc[r][2]=_mm512_dpbusd_epi32(acc[r][2],av,wv2);                   \
                                        acc[r][3]=_mm512_dpbusd_epi32(acc[r][3],av,wv3);                   \
                                    }                                                                      \
                                }                                                                          \
                            }                                                                              \
                            const __m512i b0=_mm512_loadu_si512(bj);                                       \
                            const __m512i b1=_mm512_loadu_si512(bj+16);                                    \
                            const __m512i b2=_mm512_loadu_si512(bj+32);                                    \
                            const __m512i b3=_mm512_loadu_si512(bj+48);                                    \
                            for (int r=0;r<(NR);++r) {                                                     \
                                const __m128i q0=_mm512_maskz_cvtepi32_epi8(                               \
                                    0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc[r][0],qmul),b0),24)); \
                                const __m128i q1=_mm512_maskz_cvtepi32_epi8(                               \
                                    0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc[r][1],qmul),b1),24)); \
                                const __m128i q2=_mm512_maskz_cvtepi32_epi8(                               \
                                    0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc[r][2],qmul),b2),24)); \
                                const __m128i q3=_mm512_maskz_cvtepi32_epi8(                               \
                                    0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc[r][3],qmul),b3),24)); \
                                __m512i out=_mm512_castsi128_si512(q0);                                    \
                                out=_mm512_inserti32x4(out,q1,1);                                          \
                                out=_mm512_inserti32x4(out,q2,2);                                          \
                                out=_mm512_inserti32x4(out,q3,3);                                          \
                                _mm512_store_si512(dst+(_rb+r)*64,_mm512_xor_si512(out,sign80));           \
                            }                                                                              \
                        } while (0)
                        T8_VNNI_STEP(6, 0);
                        T8_VNNI_STEP(6, 6);
                        T8_VNNI_STEP(4, 12);
                        T8_VNNI_STEP(6, 16);
                        T8_VNNI_STEP(6, 22);
                        T8_VNNI_STEP(4, 28);
#undef T8_VNNI_STEP
                    }
                    if constexpr(profile) arg.stats.part[stage]+=tick<true>()-t0;
                }
            }
        }
    } else {
        if (!budget()) return false;
        const uint64_t t0=tick<profile>();
        const __m512i b0=_mm512_loadu_si512(bias);
        const __m512i b1=_mm512_loadu_si512(bias+16);
        for (int i=0;i<count;i+=32) {
            int8_t* dst=y+size_t(i)*32;
            const int8_t* ai=a+size_t(i)*depth;
            for (int rb=0;rb<32;rb+=8) {
                __m512i acc[8][2];
                #pragma GCC unroll 8
                for (int r=0;r<8;++r) {
                    acc[r][0]=_mm512_setzero_si512();
                    acc[r][1]=_mm512_setzero_si512();
                }
                for (int k=0;k<blocks;++k) {
                    const int8_t* ak=ai+k*2048+rb*64;
                    const int8_t* wk=w+k*2048;
                    #pragma GCC unroll 2
                    for (int q=0;q<16;++q) {
                        const __m512i wv0=_mm512_load_si512(wk+q*128);
                        const __m512i wv1=_mm512_load_si512(wk+q*128+64);
                        #pragma GCC unroll 8
                        for (int r=0;r<8;++r) {
                            uint32_t au;
                            __builtin_memcpy(&au,ak+r*64+q*4,4);
                            const __m512i av=_mm512_set1_epi32(int(au));
                            acc[r][0]=_mm512_dpbusd_epi32(acc[r][0],av,wv0);
                            acc[r][1]=_mm512_dpbusd_epi32(acc[r][1],av,wv1);
                        }
                    }
                }
                #pragma GCC unroll 8
                for (int r=0;r<8;++r) {
                    const __m128i q0=_mm512_maskz_cvtepi32_epi8(
                        0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc[r][0],qmul),b0),24));
                    const __m128i q1=_mm512_maskz_cvtepi32_epi8(
                        0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(acc[r][1],qmul),b1),24));
                    _mm256_storeu_si256(reinterpret_cast<__m256i*>(dst+(rb+r)*32),
                                        _mm256_set_m128i(q1,q0));
                }
            }
        }
        if constexpr(profile) arg.stats.part[stage]+=tick<true>()-t0;
    }
    return true;
}

template<int depth,int cols,bool profile>
__attribute__((noinline)) T8_VNNI_ISA bool vnni_layer(Args& arg,int count,const int8_t* a,
                                                      const int8_t* w,const uint32_t* bias,
                                                      int8_t* y) {
    constexpr int stage=depth==64?1:cols==32?4:2;
    constexpr int stride=cols==32?32:64;
    constexpr int blocks=depth/64;
    const __m512i ones=_mm512_set1_epi32(0x01010101);
    const __m512i qmul=_mm512_set1_epi32(int(tpow::Q_MUL));
    for (int j0=0;j0<cols;j0+=256) {
        if (!budget()) return false;
        const int end=j0+256<cols?j0+256:cols;
        for (int j_off=j0;j_off<end;j_off+=32) {
            int j=j_off;
            if constexpr(depth==4096 && cols==4096)
                if (arg.reverse) j=cols-32-j_off;
            const uint64_t t0=tick<profile>();
            const int8_t* wj=w+size_t(j)*depth;
            __m512i wsum0=_mm512_setzero_si512();
            __m512i wsum1=_mm512_setzero_si512();
            for (int k=0;k<blocks;++k) {
                const int8_t* wk=wj+k*2048;
                #pragma GCC unroll 4
                for (int q=0;q<16;++q) {
                    wsum0=_mm512_dpbusd_epi32(wsum0,ones,_mm512_loadu_si512(wk+q*64));
                    wsum1=_mm512_dpbusd_epi32(wsum1,ones,_mm512_loadu_si512(wk+1024+q*64));
                }
            }
            const __m512i wcorr0=_mm512_slli_epi32(wsum0,7);
            const __m512i wcorr1=_mm512_slli_epi32(wsum1,7);
            const __m512i b0=_mm512_loadu_si512(bias+j);
            const __m512i b1=_mm512_loadu_si512(bias+j+16);
            for (int i=0;i<count;i+=32) {
                int8_t* dst=y+size_t(i)*cols+(j/64)*2048+j%64;
                const int8_t* ai=a+size_t(i)*depth;
                for (int rb=0;rb<32;rb+=8) {
                    __m512i acc[8][2];
                    #pragma GCC unroll 8
                    for (int r=0;r<8;++r) {
                        acc[r][0]=_mm512_setzero_si512();
                        acc[r][1]=_mm512_setzero_si512();
                    }
                    for (int k=0;k<blocks;++k) {
                        const int8_t* ak=ai+k*2048+rb*64;
                        const int8_t* wk=wj+k*2048;
                        #pragma GCC unroll 2
                        for (int q=0;q<16;++q) {
                            const __m512i wv0=_mm512_loadu_si512(wk+q*64);
                            const __m512i wv1=_mm512_loadu_si512(wk+1024+q*64);
                            #pragma GCC unroll 8
                            for (int r=0;r<8;++r) {
                                uint32_t au;
                                __builtin_memcpy(&au,ak+r*64+q*4,4);
                                const __m512i av=_mm512_set1_epi32(int(au^0x80808080u));
                                acc[r][0]=_mm512_dpbusd_epi32(acc[r][0],av,wv0);
                                acc[r][1]=_mm512_dpbusd_epi32(acc[r][1],av,wv1);
                            }
                        }
                    }
                    #pragma GCC unroll 8
                    for (int r=0;r<8;++r) {
                        const __m512i s0=_mm512_sub_epi32(acc[r][0],wcorr0);
                        const __m512i s1=_mm512_sub_epi32(acc[r][1],wcorr1);
                        const __m128i q0=_mm512_maskz_cvtepi32_epi8(
                            0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(s0,qmul),b0),24));
                        const __m128i q1=_mm512_maskz_cvtepi32_epi8(
                            0xffff,_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32(s1,qmul),b1),24));
                        _mm256_storeu_si256(reinterpret_cast<__m256i*>(dst+(rb+r)*stride),
                                            _mm256_set_m128i(q1,q0));
                    }
                }
            }
            if constexpr(profile) arg.stats.part[stage]+=tick<true>()-t0;
        }
    }
    return true;
}

// Overflow-free portable AVX2 dot product via sign-extended 16x16->32 vpmaddwd.
// For all int8 pairs including (-128, -128): (-128)*(-128)*2 = +32768 fits exact int32.
T8_AVX2_ISA inline void avx2_quant8(const __m256i& acc_lo,const __m256i& acc_hi,
                                    const __m256i& qmul,const __m256i& bvec,int8_t* out8) {
    const __m256i h=_mm256_hadd_epi32(acc_lo,acc_hi);
    const __m256i s=_mm256_permute4x64_epi64(h,0xD8);
    const __m256i q=_mm256_srli_epi32(_mm256_add_epi32(_mm256_mullo_epi32(s,qmul),bvec),24);
    const __m256i p16=_mm256_packus_epi32(q,q);
    const __m256i perm=_mm256_permute4x64_epi64(p16,0xD8);
    const __m128i p8=_mm_packus_epi16(_mm256_castsi256_si128(perm),
                                      _mm256_castsi256_si128(perm));
    _mm_storel_epi64(reinterpret_cast<__m128i*>(out8),p8);
}

template<int depth,int cols,bool profile>
__attribute__((noinline)) T8_AVX2_ISA bool avx2_layer(Args& arg,int count,const int8_t* a,
                                                      const int8_t* w,const uint32_t* bias,
                                                      int8_t* y) {
    constexpr int stage=depth==64?1:cols==32?4:2;
    constexpr int stride=cols==32?32:64;
    constexpr int blocks=depth/64;
    const __m256i qmul=_mm256_set1_epi32(int(tpow::Q_MUL));
    for (int j0=0;j0<cols;j0+=256) {
        if (!budget()) return false;
        const int end=j0+256<cols?j0+256:cols;
        for (int i0=0;i0<count;i0+=256) {
            const int last=i0+256<count?i0+256:count;
            for (int j_off=j0;j_off<end;j_off+=32) {
                int j=j_off;
                if constexpr(depth==4096 && cols==4096)
                    if (arg.reverse) j=cols-32-j_off;
                const uint64_t t0=tick<profile>();
                const int8_t* wj=w+size_t(j)*depth;
                for (int i=i0;i<last;i+=32) {
                    int8_t* dst=y+size_t(i)*cols+(j/64)*2048+j%64;
                    for (int jq=0;jq<32;jq+=8) {
                        const int j_half=jq>>4;
                        const int j_sub=(jq&15)*4;
                        const int8_t* wq=wj+j_half*1024+j_sub;
                        const __m256i bvec=_mm256_loadu_si256(reinterpret_cast<const __m256i*>(bias+j+jq));
                        const int8_t* ai=a+size_t(i)*depth;
                        for (int rb=0;rb<32;rb+=4) {
                            __m256i acc[4][2];
                            #pragma GCC unroll 4
                            for (int r=0;r<4;++r) {
                                acc[r][0]=_mm256_setzero_si256();
                                acc[r][1]=_mm256_setzero_si256();
                            }
                            for (int k=0;k<blocks;++k) {
                                const int8_t* ak=ai+k*2048+rb*64;
                                const int8_t* wk=wq+k*2048;
                                #pragma GCC unroll 2
                                for (int q=0;q<16;++q) {
                                    const __m256i w0=_mm256_cvtepi8_epi16(
                                        _mm_loadu_si128(reinterpret_cast<const __m128i*>(wk+q*64)));
                                    const __m256i w1=_mm256_cvtepi8_epi16(
                                        _mm_loadu_si128(reinterpret_cast<const __m128i*>(wk+q*64+16)));
                                    #pragma GCC unroll 4
                                    for (int r=0;r<4;++r) {
                                        int32_t au;
                                        __builtin_memcpy(&au,ak+r*64+q*4,4);
                                        const __m256i av=_mm256_cvtepi8_epi16(_mm_set1_epi32(au));
                                        acc[r][0]=_mm256_add_epi32(acc[r][0],_mm256_madd_epi16(av,w0));
                                        acc[r][1]=_mm256_add_epi32(acc[r][1],_mm256_madd_epi16(av,w1));
                                    }
                                }
                            }
                            #pragma GCC unroll 4
                            for (int r=0;r<4;++r)
                                avx2_quant8(acc[r][0],acc[r][1],qmul,bvec,dst+(rb+r)*stride+jq);
                        }
                    }
                }
                if constexpr(profile) arg.stats.part[stage]+=tick<true>()-t0;
            }
        }
    }
    return true;
}
#undef T8_VNNI_ISA
#undef T8_AVX2_ISA
#else
inline void emulated_dot(const int8_t* a,const int8_t* b,int blocks,int32_t* sums) {
    constexpr bool reset=true;
#if defined(__ARM_FEATURE_DOTPROD)
    // Each 4-byte VNNI group is a lane. Emulate the four AMX
    // accumulator tiles with independent 4-row by 16-column NEON dots.
    for (int r=0;r<32;r+=4) for (int j=0;j<32;j+=16) {
        int32x4_t d[4][4];
        #pragma GCC unroll 4
        for(int i=0;i<4;++i) {
            #pragma GCC unroll 4
            for(int l=0;l<4;++l)
                d[i][l]=reset ? vdupq_n_s32(0) : vld1q_s32(sums+(r+i)*32+j+4*l);
        }
        for(int k=0;k<blocks;++k) for(int q=0;q<4;++q) {
            auto* x=a+k*2048+r*64+16*q;
            auto* w=b+k*2048+(j/16)*1024+256*q;
            int8x16_t z[4]={vld1q_s8(x),vld1q_s8(x+64),vld1q_s8(x+128),vld1q_s8(x+192)};
            #pragma GCC unroll 4
            for(int t=0;t<4;++t) {
                #pragma GCC unroll 4
                for(int l=0;l<4;++l) {
                    auto y=vld1q_s8(w+64*t+16*l);
                    #pragma GCC unroll 4
                    for(int i=0;i<4;++i) {
                        // Lane intrinsics require immediate arguments.
                        switch(t) {
#define DOT_LANE(L) case L: d[i][l]=vdotq_laneq_s32(d[i][l],y,z[i],L); break
                            DOT_LANE(0); DOT_LANE(1); DOT_LANE(2); DOT_LANE(3);
#undef DOT_LANE
                        }
                    }
                }
            }
        }
        for(int i=0;i<4;++i) for(int l=0;l<4;++l)
            vst1q_s32(sums+(r+i)*32+j+4*l,d[i][l]);
    }
#else
    if (reset) __builtin_memset(sums,0,4096);
    for (int k=0;k<blocks;++k,a+=2048,b+=2048)
        for (int r=0;r<32;++r) for (int j=0;j<32;++j) {
            const int8_t* x=a+r*64;
            const int8_t* w=b+j/16*1024+j%16*4;
            int z=0;
            for (int q=0;q<16;++q) for (int p=0;p<4;++p) z+=x[q*4+p]*w[q*64+p];
            sums[r*32+j]+=z;
        }
#endif
}
#endif
struct Pending {const int32_t* sums;const uint32_t* bias;int8_t* dst;};
#if TPOW_AMX_REQ_AVX2
#define T11_ENGINE narrow
#define T11_AVX2 1
#if T8_NATIVE
#define T11_ISA __attribute__((target("amx-int8,amx-tile,avx2")))
#else
#define T11_ISA
#endif
#include "engine.cuh"
#endif
#if !TPOW_AMX_REQ_AVX2
#define T11_ENGINE wide
#define T11_AVX2 0
#if T8_NATIVE
#define T11_ISA __attribute__((target("amx-int8,amx-tile,avx512f,avx512bw,avx512vl")))
#else
#define T11_ISA
#endif
#include "engine.cuh"
#endif
template<int K,int N,bool profile=false>
bool layer(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* bias,int8_t* y) {
#if T8_NATIVE
    if (backend==Backend::avx512_vnni) {
        if (gen_cpu_model) return vnni_layer_fast<K,N,profile>(arg,count,a,w,bias,y);
        return vnni_layer<K,N,profile>(arg,count,a,w,bias,y);
    }
    if (backend==Backend::avx2) return avx2_layer<K,N,profile>(arg,count,a,w,bias,y);
    if (backend!=Backend::amx) return false;
#endif
#if TPOW_AMX_REQ_AVX2
    return narrow::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#else
    return wide::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#endif
}

template<bool xor_out,bool want_sum>
inline uint32_t prg2_bytes(const tpow::PrgMidstate& mid,uint64_t ctr0,uint64_t ctr1,
                           uint8_t* out0,uint8_t* out1) {
#if T8_NATIVE
    if (sha_ni) return amx_sha::prg2<xor_out,want_sum>(mid,ctr0,ctr1,out0,out1);
#endif
    uint32_t w0[8],w1[8];
    tpow::prg_block_mid(mid,ctr0,w0);
    tpow::prg_block_mid(mid,ctr1,w1);
    for (int i=0;i<8;++i) {
        uint32_t a=tpow::bswap32(w0[i]), b=tpow::bswap32(w1[i]);
        if constexpr(xor_out) { a^=0x80808080u; b^=0x80808080u; }
        __builtin_memcpy(out0+4*i,&a,4);
        __builtin_memcpy(out1+4*i,&b,4);
    }
    if constexpr(want_sum) {
        uint32_t s=0;
        for (int i=0;i<32;++i) {
            s+=uint8_t(xor_out ? out0[i] : (out0[i]^0x80u));
            s+=uint8_t(xor_out ? out1[i] : (out1[i]^0x80u));
        }
        return s;
    }
    return 0;
}

inline void prg1_bytes(const tpow::PrgMidstate& mid,uint64_t ctr,uint8_t* out) {
#if T8_NATIVE
    if (sha_ni) { amx_sha::prg(mid,ctr,out); return; }
#endif
    uint32_t w[8];
    tpow::prg_block_mid(mid,ctr,w);
    for (int i=0;i<8;++i) {
        const uint32_t a=tpow::bswap32(w[i]);
        __builtin_memcpy(out+4*i,&a,4);
    }
}

#if T8_NATIVE
// Parallel CPU-side weight & folded-bias generation into 4-panel-contiguous VNNI layout
// (or 2-panel for L5). Zero GPU pack_amx kernel, zero HBM R/W, zero PCIe D2H transfer.
template<int depth,int cols>
bool pack_vnni_layer(Args& arg,const tpow::SeedWords& sw,int l,int8_t* w_dst,uint32_t* b_dst) {
    constexpr int blocks=depth/64;
    constexpr int stripes=depth/32;
    constexpr int row_grp=cols>=64?64:32;
    constexpr int q_stride_u32=row_grp;
    constexpr int panels=cols/row_grp;
    const int p_begin=panels==1 ? int(arg.id) : int(arg.id)*(panels/plan.workers);
    const int p_end=panels==1 ? (arg.id==0?1:0) : int(arg.id+1)*(panels/plan.workers);
    if (p_begin>=p_end) return true;
    const tpow::PrgMidstate mw=tpow::make_prg_midstate(sw,tpow::stream_w(uint32_t(l)));
    const tpow::PrgMidstate mb=tpow::make_prg_midstate(sw,tpow::stream_b(uint32_t(l)));
    for (int jp=p_begin;jp<p_end;++jp) {
        uint32_t u8_sum[row_grp]{};
        uint32_t* wp=reinterpret_cast<uint32_t*>(w_dst)+size_t(jp)*blocks*16*q_stride_u32;
        for (int k_blk=0;k_blk<blocks;++k_blk) {
            if (((k_blk&15)==0) && (blocks>=16 || (jp&15)==0) && !budget()) return false;
            uint32_t* wb=wp+size_t(k_blk)*16*q_stride_u32;
            for (int r=0;r<row_grp;++r) {
                const uint64_t row=uint64_t(jp)*row_grp+uint64_t(r);
                const uint64_t ctr0=row*stripes+uint64_t(k_blk)*2u;
                alignas(16) uint32_t buf[16];
                uint8_t* bptr=reinterpret_cast<uint8_t*>(buf);
                u8_sum[r]+=prg2_bytes<false,true>(mw,ctr0,ctr0+1u,bptr,bptr+32);
                #pragma GCC unroll 16
                for (int q=0;q<16;++q) wb[q*q_stride_u32+r]=buf[q];
            }
        }
        for (int bi=0;bi<row_grp/8;++bi) {
            alignas(16) uint32_t bb[8];
            prg1_bytes(mb,uint64_t(jp)*(row_grp/8)+uint64_t(bi),reinterpret_cast<uint8_t*>(bb));
            for (int i=0;i<8;++i) {
                const int r=bi*8+i;
                const int32_t wcorr=(int32_t(u8_sum[r])-128*depth)*128;
                b_dst[jp*row_grp+r]=(bb[i]-uint32_t(wcorr))*tpow::Q_MUL;
            }
        }
    }
    return true;
}
#endif

// Parallel CPU-side canonical amx::Model generation for AMX, AVX2, and T8_EMULATE backends.
template<int depth,int cols>
bool pack_canonical_layer(Args& arg,const tpow::SeedWords& sw,int l,int8_t* w_dst,uint32_t* b_dst) {
    constexpr int blocks=depth/64;
    constexpr int stripes=depth/32;
    constexpr int tiles=cols/32;
    const int t_begin=tiles==1 ? int(arg.id) : int(arg.id)*(tiles/plan.workers);
    const int t_end=tiles==1 ? (arg.id==0?1:0) : int(arg.id+1)*(tiles/plan.workers);
    if (t_begin>=t_end) return true;
    const tpow::PrgMidstate mw=tpow::make_prg_midstate(sw,tpow::stream_w(uint32_t(l)));
    const tpow::PrgMidstate mb=tpow::make_prg_midstate(sw,tpow::stream_b(uint32_t(l)));
    uint32_t* packed=reinterpret_cast<uint32_t*>(w_dst);
    for (int jt=t_begin;jt<t_end;++jt) {
        for (int k_blk=0;k_blk<blocks;++k_blk) {
            if (((k_blk&31)==0) && (blocks>=32 || (jt&31)==0) && !budget()) return false;
            const size_t tile_base=size_t(jt*blocks+k_blk)*512u;
            for (int lane=0;lane<32;++lane) {
                const uint64_t row=uint64_t(jt)*32u+uint64_t(lane);
                const uint64_t ctr0=row*stripes+uint64_t(k_blk)*2u;
                alignas(16) uint32_t buf[16];
                uint8_t* bptr=reinterpret_cast<uint8_t*>(buf);
                prg2_bytes<false,false>(mw,ctr0,ctr0+1u,bptr,bptr+32);
                const size_t base0=tile_base+size_t(lane/16)*256u+size_t(lane%16);
                const size_t base1=base0+128u;
                #pragma GCC unroll 8
                for (int i=0;i<8;++i) {
                    packed[base0+i*16]=buf[i];
                    packed[base1+i*16]=buf[8+i];
                }
            }
        }
        for (int bi=0;bi<4;++bi) {
            alignas(16) uint32_t bb[8];
            prg1_bytes(mb,uint64_t(jt)*4u+uint64_t(bi),reinterpret_cast<uint8_t*>(bb));
            for (int i=0;i<8;++i) b_dst[jt*32+bi*8+i]=bb[i]*tpow::Q_MUL;
        }
    }
    return true;
}

bool generate_model(Args& arg) {
    if (!cpu_model) return false;
    Model* dst=cpu_model;
#if T8_NATIVE
    if (backend==Backend::avx512_vnni) {
        return pack_vnni_layer<64,width>(arg,model_sw,0,dst->w+start(0),dst->b+0*width) &&
               pack_vnni_layer<width,width>(arg,model_sw,1,dst->w+start(1),dst->b+1*width) &&
               pack_vnni_layer<width,width>(arg,model_sw,2,dst->w+start(2),dst->b+2*width) &&
               pack_vnni_layer<width,width>(arg,model_sw,3,dst->w+start(3),dst->b+3*width) &&
               pack_vnni_layer<width,width>(arg,model_sw,4,dst->w+start(4),dst->b+4*width) &&
               pack_vnni_layer<width,32>(arg,model_sw,5,dst->w+start(5),dst->b+5*width);
    }
#endif
    return pack_canonical_layer<64,width>(arg,model_sw,0,dst->w+start(0),dst->b+0*width) &&
           pack_canonical_layer<width,width>(arg,model_sw,1,dst->w+start(1),dst->b+1*width) &&
           pack_canonical_layer<width,width>(arg,model_sw,2,dst->w+start(2),dst->b+2*width) &&
           pack_canonical_layer<width,width>(arg,model_sw,3,dst->w+start(3),dst->b+3*width) &&
           pack_canonical_layer<width,width>(arg,model_sw,4,dst->w+start(4),dst->b+4*width) &&
           pack_canonical_layer<width,32>(arg,model_sw,5,dst->w+start(5),dst->b+5*width);
}

bool ensure_cpu_model() {
    if (cpu_model) return true;
    void* p=nullptr;
    if (posix_memalign(&p,64,sizeof(Model))!=0 || !p) return false;
    cpu_model=static_cast<Model*>(p);
    return true;
}
void free_cpu_model() {
    if (cpu_model) { free(cpu_model); cpu_model=nullptr; }
}
// One worker owns one suffix interval and its B+1 independent slots.
// Input PRG bytes occupy the free slot only during L0. Odd-sized claims
// receive a zero-padded 16-row half tile, with no extra counter or digest.
template<bool profile>
bool calculate(Args& arg,uint64_t first,unsigned units,uint8_t* output) {
    auto& s=arg.batch;
    unsigned chunks=(units+plan.big-1)/plan.big;
    policy::Slots slots(chunks);
    unsigned size[8];
    arg.reverse=false;
    for (unsigned b=0;b<chunks;++b) {
        unsigned offset=b*plan.big, n=units-offset;
        if (n>plan.big) n=plan.big;
        size[b]=n;
        auto t=tick<profile>();
        auto* x=s.buf[slots.spare];
        const bool xor_x=
#if T8_NATIVE
            (backend==Backend::avx512_vnni && gen_cpu_model);
#else
            false;
#endif
        if (xor_x) {
            for (unsigned i=0;i<n*32;i+=2) {
                uint64_t ctr=(first+offset)*32+i;
                prg2_bytes<true,false>(inputs,ctr,ctr+1u,
                                       reinterpret_cast<uint8_t*>(x)+32*i,
                                       reinterpret_cast<uint8_t*>(x)+32*(i+1));
            }
        } else {
            for (unsigned i=0;i<n*32;i+=2) {
                uint64_t ctr=(first+offset)*32+i;
                prg2_bytes<false,false>(inputs,ctr,ctr+1u,
                                        reinterpret_cast<uint8_t*>(x)+32*i,
                                        reinterpret_cast<uint8_t*>(x)+32*(i+1));
            }
        }
        if (n&1) __builtin_memset(x+n*1024,xor_x?0x80:0,1024);
        if constexpr(profile) arg.stats.part[0]+=tick<true>()-t;
        if (!layer<64,width,profile>(arg,16*int((n+1)&~1u),x,model->w,model->b,s.buf[b])) return false;
    }
    for (int l=1;l<=4;++l) for (unsigned b=0;b<chunks;++b) {
        arg.reverse=plan.serp && (b&1);
        int count=int((size[b]+1)&~1u)*16;
        if (!layer<width,width,profile>(arg,count,s.buf[slots.live[b]],model->w+start(l),
                                        model->b+l*width,s.buf[slots.spare])) return false;
        slots.publish(b);
    }
    arg.reverse=false;
    for (unsigned b=0;b<chunks;++b) {
        int count=int((size[b]+1)&~1u)*16;
        if (!layer<width,32,profile>(arg,count,s.buf[slots.live[b]],model->w+start(5),
                                  model->b+5*width,reinterpret_cast<int8_t*>(s.head))) return false;
        auto t=tick<profile>();
        for (unsigned i=0;i<size[b];++i) {
            unsigned off=b*plan.big+i;
#if T8_NATIVE
            if (sha_ni) amx_sha::digest(digest,first+off,s.head+i*128,output+off*16);
            else
#endif
                tpow::unit_digest_512_mid(digest,first+off,s.head+i*128,output+off*16);
        }
        if constexpr(profile) arg.stats.part[4]+=tick<true>()-t;
    }
    return true;
}

Job claim(const Args& arg) {
    unsigned before=next.load();
    while (before<capacity && !closing.load() && budget()) {
        unsigned n=plan.big*(approaching.load() ? 1 : plan.batch);
        if (n>capacity-before) n=capacity-before;
        if (!n) break;
        if (next.claim(before,before+n)) return {before+n,n};
    }
    return {};
}

void consume(Args& arg) {
    while (!stop.load()) {
        auto job=claim(arg);
        if (!job.count) break;
        auto* dst=results+(max_units-job.delta)*16;
#ifdef TPOW_AMX_BENCH
        if(mode==Mode::profile) {
            if(!calculate<true>(arg,end_unit-job.delta,job.count,dst)) break;
        } else
#endif
        if(!calculate<false>(arg,end_unit-job.delta,job.count,dst)) break;
        ready[(job.delta-job.count)/grain].store(job.count);
    }
}

#if T8_NATIVE
bool permission() { return syscall(SYS_arch_prctl,0x1023ul,18ul)==0; }
int topology(int cpu,const char* key) {
    char path[128];
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/topology/%s",cpu,key);
    FILE* f=fopen(path,"r");
    if (!f) return -1;
    int value=-1;
    if (fscanf(f,"%d",&value)!=1) value=-1;
    fclose(f);
    return value;
}
bool bind_amx(Args& arg) {
    if (!permission()) return false;
    unsigned a,b,c,d;
    if ((!__get_cpuid_count(0x1f,0,&a,&b,&c,&d) || !b) &&
        (!__get_cpuid_count(0x0b,0,&a,&b,&c,&d) || !b)) return false;
    if (((c>>8)&255)!=1) return false;
    arg.physical=d>>(a&31);
    return true;
}
bool bind(Args& arg) {
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(arg.cpu,&mask);
    if (pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask)) return false;
    if (backend==Backend::amx) return bind_amx(arg);
    arg.physical=arg.id;
    return true;
}
#endif

#ifdef TPOW_AMX_BENCH
// This is a standalone, per-thread counter. The solver never calls perf.
int open_cycles() {
#if T8_NATIVE && defined(TPOW_PERF)
    perf_event_attr attr{};
    attr.type=PERF_TYPE_HARDWARE;
    attr.size=sizeof(attr);
    attr.config=PERF_COUNT_HW_CPU_CYCLES;
    attr.exclude_kernel=1;attr.exclude_hv=1;
    attr.pinned=1;
    return int(syscall(SYS_perf_event_open,&attr,0,-1,-1,0));
#else
    return -1;
#endif
}
#endif

void* worker(void* p) {
    auto& arg=*static_cast<Args*>(p);
#if T8_NATIVE
    if (!bind(arg)) { cancel(); return nullptr; }
#else
    arg.physical=arg.id;
#endif
    if (!synchronize(arg)) return nullptr;
    for (int i=0;i<plan.workers;++i)
        if (&args[i]!=&arg && args[i].physical==arg.physical) { cancel(); return nullptr; }
    if (gen_cpu_model) {
        if (!generate_model(arg)) { cancel(); return nullptr; }
        if (!synchronize(arg)) return nullptr;
    }
#ifdef TPOW_AMX_BENCH
    if(mode==Mode::panel) {
        policy::Slots slots(plan.batch);
        for (unsigned b=0;b<plan.batch;++b) {
            arg.reverse=plan.serp && (b&1);
            if (!layer<width,width>(arg,16*int((plan.big+1)&~1u),arg.batch.buf[b],
                model->w+start(1),model->b+width,arg.batch.buf[slots.spare])) {
                cancel();
                break;
            }
            slots.publish(b);
        }
        return nullptr;
    }
    if(mode==Mode::profile || mode==Mode::counters) {
        int fd=mode==Mode::counters?open_cycles():-1;
        auto cpu=now(CLOCK_THREAD_CPUTIME_ID),start=tick<true>();
        consume(arg);
        arg.stats.total=tick<true>()-start;
        arg.stats.thread_ns=now(CLOCK_THREAD_CPUTIME_ID)-cpu;
        if(fd>=0) {
            if(read(fd,&arg.stats.cycles,8)!=8) arg.stats.cycles=0;
            close(fd);
        }
        return nullptr;
    }
#endif
    consume(arg);
    return nullptr;
}

void reset(const uint8_t* seed,uint64_t end,unsigned cap,bool cpuOnly) {
    cpu_start=now(CLOCK_PROCESS_CPUTIME_ID);
    wall_start=now(CLOCK_MONOTONIC);
    capacity=cpu_start && wall_start ? cap : 0;
    end_unit=end;
    unlimited=cpuOnly;
    deadline=0;
    auto sw=tpow::seed_words(seed);
    model_sw=sw;
    inputs=tpow::make_prg_midstate(sw,tpow::STREAM_X);
    digest=tpow::make_digest_midstate(sw);
    next.store(0); stop.store(false); closing.store(false); approaching.store(false);
    for (unsigned i=0;i<capacity/grain;++i) ready[i].store(0);
    for (int i=0;i<plan.workers;++i) {
        args[i].id=i;
        args[i].phase.store(0);
#ifdef TPOW_AMX_BENCH
        args[i].stats={};
#endif
    }
}
unsigned wait_pool() {
    for (int i=0;i<active;++i) pthread_join(pool[i],nullptr);
    active=0;
    return completed();
}
unsigned cpu_run(const Model* weights,const uint8_t* seed,uint64_t end,unsigned n,uint64_t ns) {
    if (!n || n>max_units || n>end || n%grain) return 0;
    reset(seed,end,n,true);
    if (ns) deadline=wall_start+ns;
    launch(weights);
    return wait_pool();
}
} // namespace

bool supported() {
#if T8_NATIVE
    backend=Backend::none;
    sha_ni=false;
    unsigned a=0,b=0,c=0,d=0;
    if (!__get_cpuid(1,&a,&b,&c,&d) || !(c&bit_OSXSAVE) || !(c&bit_SSSE3) || !(c&bit_AVX))
        return false;
    unsigned lo=0,hi=0;
    asm volatile("xgetbv" : "=a"(lo),"=d"(hi) : "c"(0));
    const bool os_avx=(lo&0x6u)==0x6u;
    const bool os_avx512=(lo&0xe6u)==0xe6u;
    const bool os_amx=(lo&0x60006u)==0x60006u;

    unsigned a7=0,b7=0,c7=0,d7=0;
    if (!__get_cpuid_count(7,0,&a7,&b7,&c7,&d7)) return false;
    sha_ni=(b7&(1u<<29))!=0;
    const bool has_avx2=os_avx && ((b7&(1u<<5))!=0);
    if (!has_avx2) return false;

    constexpr unsigned avx512_b=(1u<<16)|(1u<<30)|(1u<<31);
    const bool has_avx512=os_avx512 && ((b7&avx512_b)==avx512_b);
    const bool has_vnni=has_avx512 && ((c7&(1u<<11))!=0);

#if TPOW_AMX_REQ_AVX2
    const bool has_amx=os_amx && ((d7&0x03000000u)==0x03000000u) && permission();
#else
    const bool has_amx=has_avx512 && os_amx && ((d7&0x03000000u)==0x03000000u) && permission();
#endif
    if (has_amx) backend=Backend::amx;
#if TPOW_ENABLE_NON_AMX_HOST
    else if (has_vnni) backend=Backend::avx512_vnni;
    else backend=Backend::avx2;
#else
    else return false;
#endif

    cpu_set_t mask;
    if (sched_getaffinity(0,sizeof(mask),&mask)) { backend=Backend::none; return false; }
    policy::Core cores[CPU_SETSIZE];
    int ids[max_threads], n=0;
    for (int i=0;i<CPU_SETSIZE;++i)
        if (CPU_ISSET(i,&mask)) cores[n++]={i,topology(i,"physical_package_id"),topology(i,"core_id")};
    int found=max_threads;
    while(found>=2 && !policy::select(cores,n,ids,found)) --found;
    if (found<threads) {
        if (backend!=Backend::amx && n>=threads) {
            for (int i=0;i<threads;++i) ids[i]=cores[i].cpu;
            found=threads;
        } else {
            backend=Backend::none;
            return false;
        }
    }
    for (int i=0;i<found;++i) args[i].cpu=ids[i];
#ifdef TPOW_AMX_BENCH
    allowed=found;
#endif
#elif defined(TPOW_AMX_BENCH)
    allowed=max_threads;
#endif
    return true;
}

void begin(const uint8_t* seed,uint64_t end,uint64_t units) {
    reset(seed,end,policy::capacity(units),false);
}
void launch(const Model* weights) {
    gen_cpu_model=false;
    model=weights;
    for (active=0;active<plan.workers;++active)
        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
}
void launch_cpu() {
    if (!cpu_model) { cancel(); return; }
    gen_cpu_model=true;
    model=cpu_model;
    for (active=0;active<plan.workers;++active)
        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
}
unsigned completed() {
    unsigned n=0;
    while (n<capacity) {
        unsigned size=ready[n/grain].load();
        if (!size) break;
        n+=size;
    }
    return n;
}
void observe(uint64_t n,uint64_t confirmed,unsigned batch,unsigned grid) {
    if (stop.load()) return;
    uint64_t nowWall=now(CLOCK_MONOTONIC);
    if (nowWall<wall_start || confirmed>n) { cancel(); return; }
    unsigned done=completed();
    // Two full GPU batches remain queued or about to be queued at
    // the penultimate observation. Use small claims for the drain.
    if (n-confirmed<=uint64_t(2)*batch+done+grid+2*plan.big*plan.batch*threads) approaching.store(true);
}
unsigned join() {
    closing.store(true);
    return wait_pool();
}
const uint8_t* suffix(unsigned n) { return results+(max_units-n)*16; }
bool check(const Model* weights,const uint8_t* seed,const uint8_t* reference) {
    const unsigned count=plan.big*plan.batch*plan.workers+grain;
    return cpu_run(weights,seed,count,count,0)==count &&
           __builtin_memcmp(suffix(count),reference,count*16)==0;
}
bool check_cpu(const uint8_t* seed,const uint8_t* reference) {
    if (!ensure_cpu_model()) return false;
    const unsigned count=plan.big*plan.batch*plan.workers+grain;
    if (count>max_units) { free_cpu_model(); return false; }
    reset(seed,count,count,true);
    launch_cpu();
    if (wait_pool()==count && __builtin_memcmp(suffix(count),reference,count*16)==0)
        return true;
    free_cpu_model();
    return false;
}
#ifdef TPOW_AMX_BENCH
int available() { return allowed; }
bool configure(Plan p) {
    if (active || !p.valid() || p.workers>allowed) return false;
    plan=p;
    return true;
}
Profile profile() {
    Profile q{};
    bool valid=true;
    for(int i=0;i<plan.workers;++i) {
        auto& r=args[i].stats;
        q.total+=r.total; q.cycles+=r.cycles; q.thread_ns+=r.thread_ns;
        valid=valid && r.cycles!=0;
        for(int j=0;j<5;++j) q.part[j]+=r.part[j];
    }
    if(!valid) q.cycles=0;
    return q;
}
unsigned run(const Model* weights,const uint8_t* seed,uint64_t end,unsigned n,Mode m,uint64_t ns) {
    mode=m;
    if(m==Mode::exact || m==Mode::profile || m==Mode::counters) return cpu_run(weights,seed,end,n,0);
    reset(seed,end,max_units,m==Mode::panel);
    if(m==Mode::timed) {
        deadline=wall_start+ns;
    }
    launch(weights);
    const unsigned done=wait_pool();
    return m==Mode::panel ? (stop.load()?0:plan.big*plan.batch*plan.workers) : done;
}
void prepare_panel(const Model* weights) {
    for(int i=0;i<plan.workers;++i) for(unsigned b=0;b<plan.batch;++b)
        __builtin_memcpy(args[i].batch.buf[b],weights->w+start(2)+i*rows*width,rows*width);
}
const int8_t* panel_output(int i,unsigned b) { return args[i].batch.buf[b ? b-1 : plan.batch]; }
#endif
} // namespace amx
#else
namespace amx {
bool supported() { return false; }
bool check(const Model*,const uint8_t*,const uint8_t*) { return false; }
bool check_cpu(const uint8_t*,const uint8_t*) { return false; }
void begin(const uint8_t*,uint64_t,uint64_t) {}
void launch(const Model*) {}
void launch_cpu() {}
unsigned completed() { return 0; }
void observe(uint64_t,uint64_t,unsigned,unsigned) {}
unsigned join() { return 0; }
const uint8_t* suffix(unsigned) { return nullptr; }
#ifdef TPOW_AMX_BENCH
int available() {return 0;}
bool configure(Plan) {return false;}
Profile profile() {return {};}
unsigned run(const Model*,const uint8_t*,uint64_t,unsigned,Mode,uint64_t) {return 0;}
void prepare_panel(const Model*) {}
const int8_t* panel_output(int,unsigned) {return nullptr;}
#endif
}
#endif
