#include "amx_policy.h"
#include "tpow_device.cuh"
#include <atomic>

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
#include <time.h>
#include <unistd.h>
#if T8_NATIVE
#include <sched.h>
#include <sys/mman.h>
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

// 10-round midstate + 2-way interleaved pure-SSE SHA-NI PRG (zero AVX/ZMM state touched).
struct alignas(16) PrgShaMid {
    uint32_t w0[4], w1[4], w0_msg1[4];
    uint32_t abef_r10[4], cdgh_r10[4];
    uint32_t m8, m9, m10, pad;
};

AMX_HASH __attribute__((noinline))
PrgShaMid make_prg_sha_mid(const tpow::PrgMidstate& prefix) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    PrgShaMid r{};
    __m128i w0 = load(prefix.w);
    __m128i w1 = load(prefix.w + 4);
    __m128i w0m1 = _mm_sha256msg1_epu32(w0, w1);
    r.m8 = prefix.w[8]; r.m9 = prefix.w[9]; r.m10 = prefix.w[10];
    State s = initial();
    __m128i abef = s.abef, cdgh = s.cdgh;
    __m128i wk0 = _mm_add_epi32(w0, _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 0)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk0);
    abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk0, 8));
    __m128i wk1 = _mm_add_epi32(w1, _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk1);
    abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk1, 8));
    __m128i wk2 = _mm_add_epi32(_mm_setr_epi32(r.m8, r.m9, r.m10, 0),
                                _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 8)));
    cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk2);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w0), w0);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w1), w1);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.w0_msg1), w0m1);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.abef_r10), abef);
    _mm_store_si128(reinterpret_cast<__m128i*>(r.cdgh_r10), cdgh);
    return r;
}

template<bool Xor80>
AMX_HASH inline void prg2_inline(const PrgShaMid& mid, uint64_t ctr0, uint64_t ctr1, uint8_t* out0, uint8_t* out1) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    const __m128i mw0 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w0));
    const __m128i mw1 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w1));
    const __m128i mw0m1 = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.w0_msg1));
    __m128i wa[4] = {
        mw0, mw1,
        _mm_setr_epi32(mid.m8, mid.m9, mid.m10, tpow::bswap32(uint32_t(ctr0))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr0 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i wb[4] = {
        mw0, mw1,
        _mm_setr_epi32(mid.m8, mid.m9, mid.m10, tpow::bswap32(uint32_t(ctr1))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr1 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i abef_a = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.abef_r10));
    __m128i cdgh_a = _mm_load_si128(reinterpret_cast<const __m128i*>(mid.cdgh_r10));
    __m128i abef_b = abef_a, cdgh_b = cdgh_a;
    {
        const __m128i k2 = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 8));
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(_mm_add_epi32(wa[2], k2), 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(_mm_add_epi32(wb[2], k2), 8));
    }
    {
        const __m128i k3 = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 12));
        __m128i wka = _mm_add_epi32(wa[3], k3), wkb = _mm_add_epi32(wb[3], k3);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    {
        wa[0] = _mm_sha256msg2_epu32(_mm_add_epi32(mw0m1, _mm_alignr_epi8(wa[3], wa[2], 4)), wa[3]);
        wb[0] = _mm_sha256msg2_epu32(_mm_add_epi32(mw0m1, _mm_alignr_epi8(wb[3], wb[2], 4)), wb[3]);
        const __m128i k4 = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 16));
        __m128i wka = _mm_add_epi32(wa[0], k4), wkb = _mm_add_epi32(wb[0], k4);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    #pragma GCC unroll 11
    for (int t = 5; t < 16; ++t) {
        const int i = t & 3, ip1 = (i + 1) & 3, ip2 = (i + 2) & 3, ip3 = (i + 3) & 3;
        wa[i] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wa[i], wa[ip1]), _mm_alignr_epi8(wa[ip3], wa[ip2], 4)), wa[ip3]);
        wb[i] = _mm_sha256msg2_epu32(_mm_add_epi32(_mm_sha256msg1_epu32(wb[i], wb[ip1]), _mm_alignr_epi8(wb[ip3], wb[ip2], 4)), wb[ip3]);
        const __m128i kt = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
        __m128i wka = _mm_add_epi32(wa[i], kt), wkb = _mm_add_epi32(wb[i], kt);
        cdgh_a = _mm_sha256rnds2_epu32(cdgh_a, abef_a, wka);
        cdgh_b = _mm_sha256rnds2_epu32(cdgh_b, abef_b, wkb);
        abef_a = _mm_sha256rnds2_epu32(abef_a, cdgh_a, _mm_srli_si128(wka, 8));
        abef_b = _mm_sha256rnds2_epu32(abef_b, cdgh_b, _mm_srli_si128(wkb, 8));
    }
    const State iv = initial();
    abef_a = _mm_add_epi32(iv.abef, abef_a); cdgh_a = _mm_add_epi32(iv.cdgh, cdgh_a);
    abef_b = _mm_add_epi32(iv.abef, abef_b); cdgh_b = _mm_add_epi32(iv.cdgh, cdgh_b);
    const __m128i shuf = _mm_setr_epi8(15,14,13,12, 11,10,9,8, 7,6,5,4, 3,2,1,0);
    __m128i a0 = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh_a, abef_a), shuf);
    __m128i a1 = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh_a, abef_a), shuf);
    __m128i b0 = _mm_shuffle_epi8(_mm_unpackhi_epi64(cdgh_b, abef_b), shuf);
    __m128i b1 = _mm_shuffle_epi8(_mm_unpacklo_epi64(cdgh_b, abef_b), shuf);
    if constexpr (Xor80) {
        const __m128i x80 = _mm_set1_epi8(char(0x80));
        a0 = _mm_xor_si128(a0, x80); a1 = _mm_xor_si128(a1, x80);
        b0 = _mm_xor_si128(b0, x80); b1 = _mm_xor_si128(b1, x80);
    }
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out0), a0);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out0 + 16), a1);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out1), b0);
    _mm_storeu_si128(reinterpret_cast<__m128i*>(out1 + 16), b1);
}

AMX_HASH __attribute__((noinline))
void gen_x0_xor80(const PrgShaMid& xsha, uint64_t first_unit, unsigned n_units, uint8_t* out) {
    for (unsigned i = 0; i < n_units * 32u; i += 2) {
        const uint64_t ctr = first_unit * 32ull + i;
        prg2_inline<true>(xsha, ctr, ctr + 1ull, out + size_t(i) * 32u, out + size_t(i + 1u) * 32u);
    }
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
bool vnni_mode;
tpow::PrgMidstate inputs;
#if T8_NATIVE
amx_sha::PrgShaMid inputs_sha;
#endif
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
        int delay=policy::pause_ns(wall_start,cpu_start,wall,now(CLOCK_PROCESS_CPUTIME_ID),vnni_mode);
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
bool sha_ni;
struct alignas(64) TileConfig {
    uint8_t palette=1, start=0, reserved[14]={};
    uint16_t cols[16]={64,64,64,64,64,64,64,64};
    uint8_t height[16]={16,16,16,16,16,16,16,16};
};
static_assert(sizeof(TileConfig)==64);
alignas(64) constexpr TileConfig config{};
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
#if TPOW_AMX_REQ_AVX2
    return narrow::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#else
    return wide::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#endif
}
#if T8_NATIVE && TPOW_VNNI_SUFFIX
#define VNNI_ISA __attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))

static constexpr uint32_t kVnniQMul = tpow::Q_MUL;

inline void prg_block_scalar(const tpow::PrgMidstate& mid, uint64_t ctr, uint8_t* out) {
    uint32_t words[8];
    tpow::prg_block_mid(mid, ctr, words);
    for (auto& v : words) v = tpow::bswap32(v);
    __builtin_memcpy(out, words, 32);
}

VNNI_ISA __attribute__((noinline))
void xor80_inplace(uint8_t* ptr, size_t n_bytes) {
    const __m512i mask = _mm512_set1_epi8(char(0x80));
    for (size_t i = 0; i < n_bytes; i += 64) {
        __m512i v = _mm512_loadu_si512(ptr + i);
        _mm512_storeu_si512(ptr + i, _mm512_xor_si512(v, mask));
    }
    _mm256_zeroupper();
}

// Zero-spill (rsp_vec = 0) 6x64 B-streamed AVX-512 VNNI microkernel:
//   zmm0..zmm23  = 6 rows x 4 ZMMs (64 cols) int32 accumulators
//   zmm24..zmm29 = 6 broadcast A rows from contiguous [p_i][k64][r][0..63] (0 4K aliasing!)
//   zmm30..zmm31 = 2 ping-pong W ZMMs from contiguous 256B/k4 linear W stream
//   fused register-to-memory q(c,b) epilogue via vpmulld + vpaddd + vpsrld + vpmovdb
#define VNNI_STEP_6x64_BSTR(QOFF, WOFF, PF_STR) \
    "vpbroadcastd " #QOFF "+0(%[ap]), %%zmm24\n\t" \
    "vpbroadcastd " #QOFF "+64(%[ap]), %%zmm25\n\t" \
    "vpbroadcastd " #QOFF "+128(%[ap]), %%zmm26\n\t" \
    "vpbroadcastd " #QOFF "+192(%[ap]), %%zmm27\n\t" \
    "vpbroadcastd " #QOFF "+256(%[ap]), %%zmm28\n\t" \
    "vpbroadcastd " #QOFF "+320(%[ap]), %%zmm29\n\t" \
    "vmovdqa64 " #WOFF "+0(%[wp]), %%zmm30\n\t" \
    "vmovdqa64 " #WOFF "+64(%[wp]), %%zmm31\n\t" \
    PF_STR \
    "vpdpbusd %%zmm30, %%zmm24, %%zmm0\n\t" \
    "vpdpbusd %%zmm30, %%zmm25, %%zmm4\n\t" \
    "vpdpbusd %%zmm30, %%zmm26, %%zmm8\n\t" \
    "vpdpbusd %%zmm30, %%zmm27, %%zmm12\n\t" \
    "vpdpbusd %%zmm30, %%zmm28, %%zmm16\n\t" \
    "vpdpbusd %%zmm30, %%zmm29, %%zmm20\n\t" \
    "vmovdqa64 " #WOFF "+128(%[wp]), %%zmm30\n\t" \
    "vpdpbusd %%zmm31, %%zmm24, %%zmm1\n\t" \
    "vpdpbusd %%zmm31, %%zmm25, %%zmm5\n\t" \
    "vpdpbusd %%zmm31, %%zmm26, %%zmm9\n\t" \
    "vpdpbusd %%zmm31, %%zmm27, %%zmm13\n\t" \
    "vpdpbusd %%zmm31, %%zmm28, %%zmm17\n\t" \
    "vpdpbusd %%zmm31, %%zmm29, %%zmm21\n\t" \
    "vmovdqa64 " #WOFF "+192(%[wp]), %%zmm31\n\t" \
    "vpdpbusd %%zmm30, %%zmm24, %%zmm2\n\t" \
    "vpdpbusd %%zmm30, %%zmm25, %%zmm6\n\t" \
    "vpdpbusd %%zmm30, %%zmm26, %%zmm10\n\t" \
    "vpdpbusd %%zmm30, %%zmm27, %%zmm14\n\t" \
    "vpdpbusd %%zmm30, %%zmm28, %%zmm18\n\t" \
    "vpdpbusd %%zmm30, %%zmm29, %%zmm22\n\t" \
    "vpdpbusd %%zmm31, %%zmm24, %%zmm3\n\t" \
    "vpdpbusd %%zmm31, %%zmm25, %%zmm7\n\t" \
    "vpdpbusd %%zmm31, %%zmm26, %%zmm11\n\t" \
    "vpdpbusd %%zmm31, %%zmm27, %%zmm15\n\t" \
    "vpdpbusd %%zmm31, %%zmm28, %%zmm19\n\t" \
    "vpdpbusd %%zmm31, %%zmm29, %%zmm23\n\t"

#define VNNI_PF_W_T0(OFF) \
    "prefetcht0 " #OFF "+0(%[wp])\n\t" \
    "prefetcht0 " #OFF "+64(%[wp])\n\t" \
    "prefetcht0 " #OFF "+128(%[wp])\n\t" \
    "prefetcht0 " #OFF "+192(%[wp])\n\t"

alignas(64) constexpr uint32_t kVnniPackPerm[16] = {
    0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15
};

#define VNNI_EPILOGUE_ROW_64(R, C0, C1, C2, C3) \
    "vpmulld   %%zmm24, %%" #C0 ", %%" #C0 "\n\t" \
    "vpmulld   %%zmm24, %%" #C1 ", %%" #C1 "\n\t" \
    "vpmulld   %%zmm24, %%" #C2 ", %%" #C2 "\n\t" \
    "vpmulld   %%zmm24, %%" #C3 ", %%" #C3 "\n\t" \
    "vpaddd    %%zmm25, %%" #C0 ", %%" #C0 "\n\t" \
    "vpaddd    %%zmm26, %%" #C1 ", %%" #C1 "\n\t" \
    "vpaddd    %%zmm27, %%" #C2 ", %%" #C2 "\n\t" \
    "vpaddd    %%zmm28, %%" #C3 ", %%" #C3 "\n\t" \
    "vpsrld    $24, %%" #C0 ", %%" #C0 "\n\t" \
    "vpsrld    $24, %%" #C1 ", %%" #C1 "\n\t" \
    "vpsrld    $24, %%" #C2 ", %%" #C2 "\n\t" \
    "vpsrld    $24, %%" #C3 ", %%" #C3 "\n\t" \
    "vpackusdw %%" #C1 ", %%" #C0 ", %%" #C0 "\n\t" \
    "vpackusdw %%" #C3 ", %%" #C2 ", %%" #C2 "\n\t" \
    "vpackuswb %%" #C2 ", %%" #C0 ", %%" #C0 "\n\t" \
    "vpermd    %%" #C0 ", %%zmm29, %%" #C0 "\n\t" \
    "vmovdqa64 %%" #C0 ", " #R "*64(%[y])\n\t"

#define VNNI_ZERO_0_23 \
    "vpxord %%zmm0, %%zmm0, %%zmm0\n\t"   "vpxord %%zmm1, %%zmm1, %%zmm1\n\t" \
    "vpxord %%zmm2, %%zmm2, %%zmm2\n\t"   "vpxord %%zmm3, %%zmm3, %%zmm3\n\t" \
    "vpxord %%zmm4, %%zmm4, %%zmm4\n\t"   "vpxord %%zmm5, %%zmm5, %%zmm5\n\t" \
    "vpxord %%zmm6, %%zmm6, %%zmm6\n\t"   "vpxord %%zmm7, %%zmm7, %%zmm7\n\t" \
    "vpxord %%zmm8, %%zmm8, %%zmm8\n\t"   "vpxord %%zmm9, %%zmm9, %%zmm9\n\t" \
    "vpxord %%zmm10, %%zmm10, %%zmm10\n\t" "vpxord %%zmm11, %%zmm11, %%zmm11\n\t" \
    "vpxord %%zmm12, %%zmm12, %%zmm12\n\t" "vpxord %%zmm13, %%zmm13, %%zmm13\n\t" \
    "vpxord %%zmm14, %%zmm14, %%zmm14\n\t" "vpxord %%zmm15, %%zmm15, %%zmm15\n\t" \
    "vpxord %%zmm16, %%zmm16, %%zmm16\n\t" "vpxord %%zmm17, %%zmm17, %%zmm17\n\t" \
    "vpxord %%zmm18, %%zmm18, %%zmm18\n\t" "vpxord %%zmm19, %%zmm19, %%zmm19\n\t" \
    "vpxord %%zmm20, %%zmm20, %%zmm20\n\t" "vpxord %%zmm21, %%zmm21, %%zmm21\n\t" \
    "vpxord %%zmm22, %%zmm22, %%zmm22\n\t" "vpxord %%zmm23, %%zmm23, %%zmm23\n\t"

#define VNNI_CLOBBER_ALL_ZMM \
    "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5","zmm6","zmm7", \
    "zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14","zmm15", \
    "zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
    "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30","zmm31", \
    "cc","memory"

template<int depth, bool Prefetch>
VNNI_ISA __attribute__((noinline))
void tile_vnni_6x64(const uint8_t* ap, const uint8_t* wp, const uint32_t* bias,
                    uint8_t* y, const uint8_t* pf_nxt) {
    uint64_t kcnt = depth / 64;
    uint64_t qcnt;
    const uint32_t* qm = &kVnniQMul;
    const uint32_t* perm = kVnniPackPerm;
    if constexpr (!Prefetch) {
        asm volatile(
            VNNI_ZERO_0_23
            ".p2align 5\n\t"
            "1:\n\t"
            "movq $4, %[qcnt]\n\t"
            ".p2align 4\n\t"
            "2:\n\t"
            VNNI_STEP_6x64_BSTR(0, 0, "")
            VNNI_STEP_6x64_BSTR(4, 256, "")
            VNNI_STEP_6x64_BSTR(8, 512, "")
            VNNI_STEP_6x64_BSTR(12, 768, "")
            "addq $16, %[ap]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[qcnt]\n\t"
            "jnz 2b\n\t"
            "addq $320, %[ap]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            "vpbroadcastd (%[qm]), %%zmm24\n\t"
            "vmovdqu32   0(%[bias]), %%zmm25\n\t"
            "vmovdqu32  64(%[bias]), %%zmm26\n\t"
            "vmovdqu32 128(%[bias]), %%zmm27\n\t"
            "vmovdqu32 192(%[bias]), %%zmm28\n\t"
            "vmovdqa64 (%[perm]), %%zmm29\n\t"
            VNNI_EPILOGUE_ROW_64(0, zmm0,  zmm1,  zmm2,  zmm3)
            VNNI_EPILOGUE_ROW_64(1, zmm4,  zmm5,  zmm6,  zmm7)
            VNNI_EPILOGUE_ROW_64(2, zmm8,  zmm9,  zmm10, zmm11)
            VNNI_EPILOGUE_ROW_64(3, zmm12, zmm13, zmm14, zmm15)
            VNNI_EPILOGUE_ROW_64(4, zmm16, zmm17, zmm18, zmm19)
            VNNI_EPILOGUE_ROW_64(5, zmm20, zmm21, zmm22, zmm23)
            : [ap]"+r"(ap), [wp]"+r"(wp), [kcnt]"+r"(kcnt), [qcnt]"=&r"(qcnt)
            : [bias]"r"(bias), [y]"r"(y), [qm]"r"(qm), [perm]"r"(perm)
            : VNNI_CLOBBER_ALL_ZMM
        );
    } else {
        asm volatile(
            VNNI_ZERO_0_23
            ".p2align 5\n\t"
            "1:\n\t"
            "prefetcht1   0(%[pfn])\n\t"
            "prefetcht1  64(%[pfn])\n\t"
            "prefetcht1 128(%[pfn])\n\t"
            "prefetcht1 192(%[pfn])\n\t"
            "addq $256, %[pfn]\n\t"
            "movq $4, %[qcnt]\n\t"
            ".p2align 4\n\t"
            "2:\n\t"
            VNNI_STEP_6x64_BSTR(0, 0, "")
            VNNI_STEP_6x64_BSTR(4, 256, "")
            VNNI_STEP_6x64_BSTR(8, 512, "")
            VNNI_STEP_6x64_BSTR(12, 768, "")
            "addq $16, %[ap]\n\t"
            "addq $1024, %[wp]\n\t"
            "decq %[qcnt]\n\t"
            "jnz 2b\n\t"
            "addq $320, %[ap]\n\t"
            "decq %[kcnt]\n\t"
            "jnz 1b\n\t"
            "vpbroadcastd (%[qm]), %%zmm24\n\t"
            "vmovdqu32   0(%[bias]), %%zmm25\n\t"
            "vmovdqu32  64(%[bias]), %%zmm26\n\t"
            "vmovdqu32 128(%[bias]), %%zmm27\n\t"
            "vmovdqu32 192(%[bias]), %%zmm28\n\t"
            "vmovdqa64 (%[perm]), %%zmm29\n\t"
            VNNI_EPILOGUE_ROW_64(0, zmm0,  zmm1,  zmm2,  zmm3)
            VNNI_EPILOGUE_ROW_64(1, zmm4,  zmm5,  zmm6,  zmm7)
            VNNI_EPILOGUE_ROW_64(2, zmm8,  zmm9,  zmm10, zmm11)
            VNNI_EPILOGUE_ROW_64(3, zmm12, zmm13, zmm14, zmm15)
            VNNI_EPILOGUE_ROW_64(4, zmm16, zmm17, zmm18, zmm19)
            VNNI_EPILOGUE_ROW_64(5, zmm20, zmm21, zmm22, zmm23)
            : [ap]"+r"(ap), [wp]"+r"(wp), [kcnt]"+r"(kcnt), [qcnt]"=&r"(qcnt), [pfn]"+r"(pf_nxt)
            : [bias]"r"(bias), [y]"r"(y), [qm]"r"(qm), [perm]"r"(perm)
            : VNNI_CLOBBER_ALL_ZMM
        );
    }
}

#undef VNNI_STEP_6x64_BSTR
#undef VNNI_PF_W_T0
#undef VNNI_EPILOGUE_ROW_64
#undef VNNI_ZERO_0_23
#undef VNNI_CLOBBER_ALL_ZMM

template<int depth>
bool vnni_layer_6x64(int count_rows, const uint8_t* a, const int8_t* w,
                     const uint32_t* bias, uint8_t* y, bool reverse) {
    const int n_pi = (count_rows + 5) / 6;
    constexpr int n_panels = width / 64;
    for (int jp = 0; jp < n_panels; ++jp) {
        if (closing.load() || stop.load()) return false;
        if ((jp & 3) == 0 && !budget()) return false;
        const int p = reverse ? (n_panels - 1 - jp) : jp;
        const int j = p * 64;
        const uint8_t* wp_panel = reinterpret_cast<const uint8_t*>(w) + size_t(j) * depth;
        const uint8_t* wp_next = wp_panel;
        if constexpr (depth == width) {
            if (jp + 1 < n_panels) {
                const int pn = reverse ? (n_panels - 2 - jp) : (jp + 1);
                wp_next = reinterpret_cast<const uint8_t*>(w) + size_t(pn * 64) * depth;
            }
        }
        const int pf_taps = (n_pi >= 16) ? 16 : n_pi;
        const int pf_start = n_pi - pf_taps;
        for (int pi = 0; pi < n_pi; ++pi) {
            const uint8_t* ap = a + size_t(pi) * (6u * depth);
            uint8_t* y_tile = y + (size_t(pi) * n_panels + size_t(p)) * 384u;
            if constexpr (depth == width) {
                if (jp + 1 < n_panels && pi >= pf_start) {
                    const uint8_t* pfn = wp_next + size_t(pi - pf_start) * 16384u;
                    tile_vnni_6x64<depth, true>(ap, wp_panel, bias + j, y_tile, pfn);
                    continue;
                }
            }
            tile_vnni_6x64<depth, false>(ap, wp_panel, bias + j, y_tile, nullptr);
        }
    }
    return true;
}

VNNI_ISA __attribute__((noinline)) void vnni_zeroupper() { _mm256_zeroupper(); }

VNNI_ISA __attribute__((noinline))
bool vnni_head_6x32(int count_rows, const uint8_t* a, const int8_t* w,
                    const uint32_t* bias, uint8_t* y) {
    const __m512i vqmul = _mm512_set1_epi32(int(tpow::Q_MUL));
    const __m512i b0 = _mm512_loadu_si512(bias);
    const __m512i b1 = _mm512_loadu_si512(bias + 16);
    const int n_pi = (count_rows + 5) / 6;
    typedef int32_t i32_a __attribute__((__may_alias__));
    for (int pi = 0; pi < n_pi; ++pi) {
        if (closing.load() || stop.load()) { _mm256_zeroupper(); return false; }
        __m512i c0[6], c1[6];
        #pragma GCC unroll 6
        for (int r = 0; r < 6; ++r) { c0[r] = _mm512_setzero_si512(); c1[r] = _mm512_setzero_si512(); }
        const uint8_t* ap = a + size_t(pi) * (6u * width);
        const uint8_t* wp = reinterpret_cast<const uint8_t*>(w);
        for (int k64 = 0; k64 < width / 64; ++k64, ap += 384, wp += 2048) {
            const i32_a* a32 = reinterpret_cast<const i32_a*>(ap);
            #pragma GCC unroll 4
            for (int q = 0; q < 16; ++q) {
                const __m512i bv0 = _mm512_load_si512(wp + q * 128 + 0);
                const __m512i bv1 = _mm512_load_si512(wp + q * 128 + 64);
                #pragma GCC unroll 6
                for (int r = 0; r < 6; ++r) {
                    const __m512i av = _mm512_set1_epi32(a32[r * 16 + q]);
                    c0[r] = _mm512_dpbusd_epi32(c0[r], av, bv0);
                    c1[r] = _mm512_dpbusd_epi32(c1[r], av, bv1);
                }
            }
        }
        const int row0 = pi * 6;
        for (int r = 0; r < 6; ++r) {
            if (row0 + r >= count_rows) break;
            const __m512i m0 = _mm512_add_epi32(_mm512_mullo_epi32(c0[r], vqmul), b0);
            const __m512i m1 = _mm512_add_epi32(_mm512_mullo_epi32(c1[r], vqmul), b1);
            uint8_t* dst_r = y + size_t(row0 + r) * 32u;
            _mm_storeu_si128(reinterpret_cast<__m128i*>(dst_r),      _mm512_cvtepi32_epi8(_mm512_srli_epi32(m0, 24)));
            _mm_storeu_si128(reinterpret_cast<__m128i*>(dst_r + 16), _mm512_cvtepi32_epi8(_mm512_srli_epi32(m1, 24)));
        }
    }
    _mm256_zeroupper();
    return true;
}

constexpr unsigned kVnniChunk = 12u; // 192 rows (32*6, 0 pad) -> 768 KiB A + 256 KiB W = 1 MiB Zen 4 L2
constexpr unsigned kVnniBatch = 4u;  // 48 units/claim (768 rows) -> 3.75 MiB <= 5.0 MiB Scratch::buf (2x CCD L3 reuse)
static_assert(size_t(kVnniBatch + 1u) * size_t(kVnniChunk * 16u) * width <= sizeof(Scratch::buf));
static_assert(kVnniChunk <= max_job);

bool calculate_vnni(Args& arg, uint64_t first, unsigned units, uint8_t* output) {
    auto& s = arg.batch;
    constexpr size_t kSlotBytes = size_t(kVnniChunk * 16u) * width;
    uint8_t* base_arena = reinterpret_cast<uint8_t*>(s.buf[0]);
    for (unsigned u0 = 0; u0 < units; u0 += kVnniChunk * kVnniBatch) {
        if (closing.load() || stop.load()) return false;
        const unsigned rem = (units - u0 < kVnniChunk * kVnniBatch) ? (units - u0) : (kVnniChunk * kVnniBatch);
        const unsigned chunks = (rem + kVnniChunk - 1u) / kVnniChunk;
        unsigned csz[4];
        policy::Slots slots(chunks);
        for (unsigned b = 0; b < chunks; ++b) {
            const unsigned off = b * kVnniChunk;
            const unsigned n = (rem - off < kVnniChunk) ? (rem - off) : kVnniChunk;
            csz[b] = n;
            uint8_t* xbuf = base_arena + size_t(slots.spare) * kSlotBytes;
            if (sha_ni) {
                amx_sha::gen_x0_xor80(inputs_sha, first + u0 + off, n, xbuf);
            } else {
                for (unsigned i = 0; i < n * 32u; ++i)
                    prg_block_scalar(inputs, (first + u0 + off) * 32ull + i, xbuf + size_t(i) * 32u);
                xor80_inplace(xbuf, size_t(n) * 1024u);
            }
            if (!vnni_layer_6x64<64>(int(n * 16u), xbuf, model->w, model->b,
                                     base_arena + size_t(slots.live[b]) * kSlotBytes, false))
                return false;
            if (b + 1u < chunks && sha_ni) vnni_zeroupper();
        }
        for (int l = 1; l <= 4; ++l) {
            for (unsigned b = 0; b < chunks; ++b) {
                if (!vnni_layer_6x64<width>(int(csz[b] * 16u),
                                            base_arena + size_t(slots.live[b]) * kSlotBytes,
                                            model->w + start(l), model->b + size_t(l) * width,
                                            base_arena + size_t(slots.spare) * kSlotBytes,
                                            (b & 1u) != 0u))
                    return false;
                slots.publish(b);
            }
        }
        for (unsigned b = 0; b < chunks; ++b) {
            const unsigned off = b * kVnniChunk;
            if (!vnni_head_6x32(int(csz[b] * 16u), base_arena + size_t(slots.live[b]) * kSlotBytes,
                                model->w + start(5), model->b + 5u * width,
                                reinterpret_cast<uint8_t*>(s.head)))
                return false;
            for (unsigned i = 0; i < csz[b]; ++i) {
                if (sha_ni) amx_sha::digest(digest, first + u0 + off + i, s.head + i * 128u, output + (u0 + off + i) * 16u);
                else tpow::unit_digest_512_mid(digest, first + u0 + off + i, s.head + i * 128u, output + (u0 + off + i) * 16u);
            }
        }
    }
    return true;
}
#if T8_NATIVE && TPOW_VNNI_SUFFIX
// Pure-CPU 16-way AVX-512 vertical SHA-256 + inline VNNI weight/bias packer.
// Produces [out/64][in/4][64] (L0..L4) and [in/4][32] (L5) bit-identically to vnni_wide_*.
VNNI_ISA __attribute__((noinline))
void pack_layer_fast512(const tpow::PrgMidstate& mw,
                        const tpow::PrgMidstate& mb,
                        unsigned stripes,
                        unsigned panel_stride_cols,
                        bool xor_out_u8,
                        unsigned group_begin,
                        unsigned group_end,
                        int32_t* __restrict__ w_dst,
                        uint32_t* __restrict__ b_dst) {
    const unsigned k4_len = stripes * 8u;
    const unsigned groups_per_panel = panel_stride_cols / 16u;
    const __m512i bswap_mask = _mm512_set_epi8(
        12,13,14,15, 8,9,10,11, 4,5,6,7, 0,1,2,3,
        12,13,14,15, 8,9,10,11, 4,5,6,7, 0,1,2,3,
        12,13,14,15, 8,9,10,11, 4,5,6,7, 0,1,2,3,
        12,13,14,15, 8,9,10,11, 4,5,6,7, 0,1,2,3);
    const __m512i ones = _mm512_set1_epi32(0x01010101);
    const __m512i lane_idx = _mm512_setr_epi32(0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15);
    const __m512i v_stripes = _mm512_set1_epi32(int(stripes));

#define V512_S0(X) _mm512_ternarylogic_epi32(_mm512_ror_epi32((X), 2),  _mm512_ror_epi32((X), 13), _mm512_ror_epi32((X), 22), 0x96)
#define V512_S1(X) _mm512_ternarylogic_epi32(_mm512_ror_epi32((X), 6),  _mm512_ror_epi32((X), 11), _mm512_ror_epi32((X), 25), 0x96)
#define V512_s0(X) _mm512_ternarylogic_epi32(_mm512_ror_epi32((X), 7),  _mm512_ror_epi32((X), 18), _mm512_srli_epi32((X), 3),  0x96)
#define V512_s1(X) _mm512_ternarylogic_epi32(_mm512_ror_epi32((X), 17), _mm512_ror_epi32((X), 19), _mm512_srli_epi32((X), 10), 0x96)

    for (unsigned grp = group_begin; grp < group_end; ++grp) {
        const unsigned r0 = grp * 16u;
        const unsigned jp = grp / groups_per_panel;
        const unsigned g  = grp % groups_per_panel;
        int32_t* __restrict__ panel_base = w_dst + size_t(jp) * k4_len * panel_stride_cols + g * 16u;

        __m512i row_sum = _mm512_setzero_si512();
        const __m512i ctr_base = _mm512_mullo_epi32(_mm512_add_epi32(_mm512_set1_epi32(int(r0)), lane_idx), v_stripes);

        for (unsigned s = 0; s < stripes; ++s) {
            const __m512i ctr_le = _mm512_add_epi32(ctr_base, _mm512_set1_epi32(int(s)));
            const __m512i w11 = _mm512_shuffle_epi8(ctr_le, bswap_mask);

            __m512i w[16];
            #pragma GCC unroll 11
            for (int k = 0; k < 11; ++k) w[k] = _mm512_set1_epi32(int(mw.w[k]));
            w[11] = w11;
            w[12] = _mm512_setzero_si512();
            w[13] = _mm512_set1_epi32(int(0x80000000u));
            w[14] = _mm512_setzero_si512();
            w[15] = _mm512_set1_epi32(416);

            __m512i a = _mm512_set1_epi32(int(mw.act[0]));
            __m512i b = _mm512_set1_epi32(int(mw.act[1]));
            __m512i c = _mm512_set1_epi32(int(mw.act[2]));
            __m512i d = _mm512_set1_epi32(int(mw.act[3]));
            __m512i e = _mm512_set1_epi32(int(mw.act[4]));
            __m512i f = _mm512_set1_epi32(int(mw.act[5]));
            __m512i g_st = _mm512_set1_epi32(int(mw.act[6]));
            __m512i h = _mm512_set1_epi32(int(mw.act[7]));

            #pragma GCC unroll 64
            for (int i = 11; i < 64; ++i) {
                __m512i wi;
                if (i < 16)       { wi = w[i]; }
                else if (i == 16) { wi = _mm512_set1_epi32(int(mw.w16)); w[0] = wi; }
                else if (i == 17) { wi = _mm512_set1_epi32(int(mw.w17)); w[1] = wi; }
                else {
                    wi = _mm512_add_epi32(
                        _mm512_add_epi32(w[i & 15], w[(i - 7) & 15]),
                        _mm512_add_epi32(V512_s0(w[(i - 15) & 15]), V512_s1(w[(i - 2) & 15])));
                    w[i & 15] = wi;
                }
                const __m512i hkw = _mm512_add_epi32(_mm512_add_epi32(h, _mm512_set1_epi32(int(tpow::sha_k(i)))), wi);
                const __m512i ch = _mm512_ternarylogic_epi32(e, f, g_st, 0xca);
                const __m512i t1 = _mm512_add_epi32(_mm512_add_epi32(hkw, ch), V512_S1(e));
                const __m512i t2 = _mm512_add_epi32(V512_S0(a), _mm512_ternarylogic_epi32(a, b, c, 0xe8));
                h = g_st; g_st = f; f = e; e = _mm512_add_epi32(d, t1);
                d = c; c = b; b = a; a = _mm512_add_epi32(t1, t2);
            }

            const __m512i o0 = _mm512_shuffle_epi8(_mm512_add_epi32(a,    _mm512_set1_epi32(int(0x6a09e667u))), bswap_mask);
            const __m512i o1 = _mm512_shuffle_epi8(_mm512_add_epi32(b,    _mm512_set1_epi32(int(0xbb67ae85u))), bswap_mask);
            const __m512i o2 = _mm512_shuffle_epi8(_mm512_add_epi32(c,    _mm512_set1_epi32(int(0x3c6ef372u))), bswap_mask);
            const __m512i o3 = _mm512_shuffle_epi8(_mm512_add_epi32(d,    _mm512_set1_epi32(int(0xa54ff53au))), bswap_mask);
            const __m512i o4 = _mm512_shuffle_epi8(_mm512_add_epi32(e,    _mm512_set1_epi32(int(0x510e527fu))), bswap_mask);
            const __m512i o5 = _mm512_shuffle_epi8(_mm512_add_epi32(f,    _mm512_set1_epi32(int(0x9b05688cu))), bswap_mask);
            const __m512i o6 = _mm512_shuffle_epi8(_mm512_add_epi32(g_st, _mm512_set1_epi32(int(0x1f83d9abu))), bswap_mask);
            const __m512i o7 = _mm512_shuffle_epi8(_mm512_add_epi32(h,    _mm512_set1_epi32(int(0x5be0cd19u))), bswap_mask);

            int32_t* __restrict__ dst = panel_base + size_t(s * 8u) * panel_stride_cols;
            _mm512_store_si512(dst + 0 * panel_stride_cols, o0); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o0);
            _mm512_store_si512(dst + 1 * panel_stride_cols, o1); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o1);
            _mm512_store_si512(dst + 2 * panel_stride_cols, o2); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o2);
            _mm512_store_si512(dst + 3 * panel_stride_cols, o3); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o3);
            _mm512_store_si512(dst + 4 * panel_stride_cols, o4); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o4);
            _mm512_store_si512(dst + 5 * panel_stride_cols, o5); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o5);
            _mm512_store_si512(dst + 6 * panel_stride_cols, o6); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o6);
            _mm512_store_si512(dst + 7 * panel_stride_cols, o7); row_sum = _mm512_dpbusd_epi32(row_sum, ones, o7);
        }

        alignas(64) int32_t sums[16];
        _mm512_store_si512(sums, row_sum);
        uint32_t bwords0[8], bwords1[8];
        tpow::prg_block_mid(mb, grp * 2u + 0u, bwords0);
        tpow::prg_block_mid(mb, grp * 2u + 1u, bwords1);
        const uint32_t u8_flip = xor_out_u8 ? 0x80000000u : 0u;
        for (int m = 0; m < 8; ++m) {
            b_dst[r0 + m]     = (tpow::bswap32(bwords0[m]) - 128u * uint32_t(sums[m]))     * tpow::Q_MUL + u8_flip;
            b_dst[r0 + 8 + m] = (tpow::bswap32(bwords1[m]) - 128u * uint32_t(sums[8 + m])) * tpow::Q_MUL + u8_flip;
        }
    }
    _mm256_zeroupper();

#undef V512_S0
#undef V512_S1
#undef V512_s0
#undef V512_s1
}

void pack_model_half(Model* dst, const tpow::SeedWords& sw, unsigned wid, unsigned nworkers) {
    for (int l = 0; l < 6; ++l) {
        const unsigned in = unsigned(in_width(l)), out = unsigned(out_width(l));
        const unsigned total_groups = out / 16u;
        const unsigned g0 = (total_groups * wid) / nworkers;
        const unsigned g1 = (total_groups * (wid + 1u)) / nworkers;
        if (g0 < g1) {
            pack_layer_fast512(
                tpow::make_prg_midstate(sw, tpow::stream_w(l)),
                tpow::make_prg_midstate(sw, tpow::stream_b(l)),
                in / 32u,
                l == 5 ? 32u : 64u,
                l < 5,
                g0, g1,
                reinterpret_cast<int32_t*>(dst->w + start(l)),
                dst->b + l * width);
        }
    }
}
#endif
#undef VNNI_ISA
#endif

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
        for (unsigned i=0;i<n*32;++i) {
            uint64_t ctr=(first+offset)*32+i;
#if T8_NATIVE
            if (sha_ni) {
                amx_sha::prg(inputs,ctr,reinterpret_cast<uint8_t*>(x)+32*i);
                continue;
            }
#endif
            uint32_t words[8];
            tpow::prg_block_mid(inputs,ctr,words);
            for (auto& v:words) v=tpow::bswap32(v);
            __builtin_memcpy(x+32*i,words,32);
        }
        if (n&1) __builtin_memset(x+n*1024,0,1024);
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
        unsigned n = vnni_mode ? (approaching.load() ? 6u : (kVnniChunk * kVnniBatch))
                               : (plan.big*(approaching.load() ? 1 : plan.batch));
        if (n>capacity-before) n=capacity-before;
        if (!n) break;
        if (next.claim(before,before+n)) return {before+n,n};
    }
    return {};
}

void consume(Args& arg) {
    while (!stop.load() && !closing.load()) {
        auto job=claim(arg);
        if (!job.count) break;
        auto* dst=results+(max_units-job.delta)*16;
#if T8_NATIVE && TPOW_VNNI_SUFFIX
        if (vnni_mode) {
            if (!calculate_vnni(arg, end_unit - job.delta, job.count, dst)) break;
            ready[(job.delta - job.count) / grain].store(job.count);
            continue;
        }
#endif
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
int l3_domain(int cpu) {
    char path[160];
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/cache/index3/shared_cpu_list",cpu);
    FILE* f=fopen(path,"r");
    if (f) {
        int value=-1;
        if (fscanf(f,"%d",&value)!=1) value=-1;
        fclose(f);
        if (value>=0) return value;
    }
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/cache/index3/id",cpu);
    f=fopen(path,"r");
    if (!f) return -1;
    int value=-1;
    if (fscanf(f,"%d",&value)!=1) value=-1;
    fclose(f);
    return value;
}
bool bind(Args& arg) {
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(arg.cpu,&mask);
    if (vnni_mode) {
        (void)pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask);
        unsigned a,b,c,d;
        if (((__get_cpuid_count(0x1f,0,&a,&b,&c,&d) && b) ||
             (__get_cpuid_count(0x0b,0,&a,&b,&c,&d) && b)) &&
            (((c>>8)&255)==1)) {
            arg.physical=d>>(a&31);
        } else {
            arg.physical=arg.id;
        }
        return true;
    }
    if (pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask) || !permission()) return false;
    unsigned a,b,c,d;
    if ((!__get_cpuid_count(0x1f,0,&a,&b,&c,&d) || !b) &&
        (!__get_cpuid_count(0x0b,0,&a,&b,&c,&d) || !b)) return false;
    if (((c>>8)&255)!=1) return false;
    arg.physical=d>>(a&31);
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

Model* mut_model = nullptr;
tpow::SeedWords pack_sw{};
std::atomic<unsigned> pack_ready_cnt{0};
bool do_cpu_pack = false;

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
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    if (do_cpu_pack && mut_model) {
        pack_model_half(mut_model, pack_sw, unsigned(arg.id), unsigned(plan.workers));
        pack_ready_cnt.fetch_add(1u, std::memory_order_release);
        while (pack_ready_cnt.load(std::memory_order_acquire) < unsigned(plan.workers)) {
            if (stop.load() || closing.load()) return nullptr;
            _mm_pause();
        }
    }
#endif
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
    inputs=tpow::make_prg_midstate(sw,tpow::STREAM_X);
#if T8_NATIVE
    if (sha_ni) inputs_sha=amx_sha::make_prg_sha_mid(inputs);
#endif
    digest=tpow::make_digest_midstate(sw);
    next.store(0); stop.store(false); closing.store(false); approaching.store(false);
    do_cpu_pack = false; mut_model = nullptr; pack_ready_cnt.store(0u);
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
    vnni_mode = false;
    unsigned a,b,c,d;
    if (!__get_cpuid(1,&a,&b,&c,&d) || !(c&bit_OSXSAVE) || !(c&bit_SSSE3)) return false;
    if (!__get_cpuid_count(7,0,&a,&b,&c,&d)) return false;
    sha_ni=(b&(1u<<29))!=0;
    if(!(b&(1u<<5))) return false;
    unsigned lo,hi;
    asm volatile("xgetbv" : "=a"(lo),"=d"(hi) : "c"(0));
    bool ok = false;
#if !TPOW_FORCE_VNNI
    {
#if TPOW_AMX_REQ_AVX2
        constexpr unsigned zmm=0;
#else
        constexpr unsigned zmm=(1u<<16)|(1u<<30)|(1u<<31);
#endif
        const unsigned required=zmm?0x600e6u:0x60006u;
        if ((b&zmm)==zmm && (d&0x03000000u)==0x03000000u && permission() && (lo&required)==required) {
            vnni_mode = false;
            ok = true;
        }
    }
#endif
#if TPOW_VNNI_SUFFIX
    if (!ok) {
        constexpr unsigned avx512_b = (1u<<16)|(1u<<30)|(1u<<31); // AVX512F | AVX512BW | AVX512VL
        constexpr unsigned avx512_c = (1u<<11);                   // AVX512_VNNI
        if ((b & avx512_b) == avx512_b && (c & avx512_c) == avx512_c && (lo & 0xe6u) == 0xe6u) {
            vnni_mode = true;
            ok = true;
        }
    }
#endif
    if (!ok) return false;
    cpu_set_t mask;
    if (sched_getaffinity(0,sizeof(mask),&mask)) return false;
    policy::Core cores[CPU_SETSIZE];
    int ids[max_threads], n=0;
    for (int i=0;i<CPU_SETSIZE;++i)
        if (CPU_ISSET(i,&mask)) cores[n++]={i,topology(i,"physical_package_id"),topology(i,"core_id"),l3_domain(i)};
    const int caller_cpu = sched_getcpu();
    const policy::Core exclude = (caller_cpu >= 0)
        ? policy::Core{caller_cpu, topology(caller_cpu, "physical_package_id"),
                       topology(caller_cpu, "core_id"), l3_domain(caller_cpu)}
        : policy::Core{-1, -1, -1, -1};
    int found=max_threads;
    while(found>=2 && !policy::select(cores,n,ids,found,exclude)) --found;
    if(found<threads) return false;
    for (int i=0;i<found;++i) args[i].cpu=ids[i];
#ifdef MADV_HUGEPAGE
    {
        const uintptr_t p0 = reinterpret_cast<uintptr_t>(&args[0]) & ~uintptr_t(4095u);
        const uintptr_t p1 = (reinterpret_cast<uintptr_t>(&args[0]) + sizeof(args) + 4095u) & ~uintptr_t(4095u);
        (void)madvise(reinterpret_cast<void*>(p0), p1 - p0, MADV_HUGEPAGE);
    }
#endif
#ifdef TPOW_AMX_BENCH
    allowed=found;
#endif
#elif defined(TPOW_AMX_BENCH)
    allowed=max_threads;
#endif
    return true;
}

bool wide_image() { return vnni_mode; }

void begin(const uint8_t* seed,uint64_t end,uint64_t units) {
    reset(seed,end,policy::capacity(units),false);
}
void launch(const Model* weights) {
    model=weights;
    do_cpu_pack = false;
    mut_model = nullptr;
    for (active=0;active<plan.workers;++active)
        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
}
void launch_cpu(Model* weights, const uint8_t* seed) {
    model = weights;
    mut_model = weights;
    pack_sw = tpow::seed_words(seed);
    pack_ready_cnt.store(0u);
    do_cpu_pack = true;
    for (active = 0; active < plan.workers; ++active)
        if (pthread_create(&pool[active], nullptr, worker, &args[active])) { cancel(); break; }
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
    // Switch to fine-grain claims as the penultimate full K=8 bundle starts
    // (139,264 units left on 4,194,304) so host.finish() joins in <0.6 ms.
    const uint64_t lead = uint64_t(batch) + 3ull * grid + done;
    if (n - confirmed <= lead) approaching.store(true);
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
bool check_cpu(Model* weights, const uint8_t* seed, const uint8_t* reference) {
#if T8_NATIVE && TPOW_VNNI_SUFFIX
    pack_model_half(weights, tpow::seed_words(seed), 0u, 1u);
    return check(weights, seed, reference);
#else
    (void)weights; (void)seed; (void)reference;
    return false;
#endif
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
bool wide_image() { return false; }
bool check(const Model*,const uint8_t*,const uint8_t*) { return false; }
bool check_cpu(Model*,const uint8_t*,const uint8_t*) { return false; }
void begin(const uint8_t*,uint64_t,uint64_t) {}
void launch(const Model*) {}
void launch_cpu(Model*,const uint8_t*) {}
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
