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

AMX_HASH inline void prg2(const tpow::PrgMidstate& prefix, uint64_t ctr0, uint64_t ctr1,
                          uint8_t* out0, uint8_t* out1) {
    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
    const __m128i p0 = load(prefix.w), p1 = load(prefix.w + 4);
    __m128i w0[4] = {
        p0, p1,
        _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr0))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr0 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    __m128i w1[4] = {
        p0, p1,
        _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr1))),
        _mm_setr_epi32(tpow::bswap32(uint32_t(ctr1 >> 32)), 0x80000000u, 0, 52 * 8)
    };
    State s0 = initial(), s1 = initial();
    __m128i abef0 = s0.abef, cdgh0 = s0.cdgh;
    __m128i abef1 = s1.abef, cdgh1 = s1.cdgh;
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
    s0.abef = _mm_add_epi32(s0.abef, abef0); s0.cdgh = _mm_add_epi32(s0.cdgh, cdgh0);
    s1.abef = _mm_add_epi32(s1.abef, abef1); s1.cdgh = _mm_add_epi32(s1.cdgh, cdgh1);
    write16(out0, _mm_unpackhi_epi64(s0.cdgh, s0.abef));
    write16(out0 + 16, _mm_unpacklo_epi64(s0.cdgh, s0.abef));
    write16(out1, _mm_unpackhi_epi64(s1.cdgh, s1.abef));
    write16(out1 + 16, _mm_unpacklo_epi64(s1.cdgh, s1.abef));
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

bool use_vnni = false;
alignas(64) uint32_t bias_vnni[biases];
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

// AVX-512 VNNI (VPDPBUSD) fallback engine for non-AMX x86_64 hosts (e.g. AMD EPYC Zen 4/5, Intel Ice Lake).
// Uses the exact existing 32x64 packed weight layout from amx::Model (16 channels x 4 signed K-bytes = 1 ZMM),
// shifting activations to u8 = s8 ^ 0x80 via zero-cost +0x80000000 bias fold (L0..L4) and folding -128*S_w
// into bias_vnni[] once per trial in parallel across the worker threads (~0.14 ms on 2 Zen 4 cores).
namespace vnni {
#if T8_NATIVE
#define VNNI_ISA __attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))

VNNI_ISA static void xor_x0(int8_t* x, unsigned bytes) {
    const __m512i mask = _mm512_set1_epi8(char(0x80));
    for (unsigned off = 0; off < bytes; off += 64) {
        __m512i v = _mm512_loadu_si512(x + off);
        _mm512_storeu_si512(x + off, _mm512_xor_si512(v, mask));
    }
}

VNNI_ISA static void prepare_bias(const Args& arg) {
    const __m512i ones = _mm512_set1_epi32(0x01010101);
    const __m512i neg128q = _mm512_set1_epi32(int(uint32_t(0u - 128u) * tpow::Q_MUL));
    for (int l = 0; l < 6; ++l) {
        const int in = in_width(l), out = out_width(l);
        const int n_panels = out / 32;
        const int k_blocks = in / 64;
        const __m512i flip = _mm512_set1_epi32(l < 5 ? int(0x80000000u) : 0);
        const int8_t* w_layer = model->w + start(l);
        const uint32_t* b_src = model->b + l * width;
        uint32_t* b_dst = bias_vnni + l * width;
        for (int p = int(arg.id); p < n_panels; p += plan.workers) {
            const int8_t* wp = w_layer + size_t(p) * 32u * size_t(in);
            __m512i s0 = _mm512_setzero_si512();
            __m512i s1 = _mm512_setzero_si512();
            for (int k = 0; k < k_blocks; ++k, wp += 2048) {
                #pragma GCC unroll 4
                for (int q = 0; q < 16; ++q) {
                    s0 = _mm512_dpbusd_epi32(s0, ones, _mm512_load_si512(wp + q * 64));
                    s1 = _mm512_dpbusd_epi32(s1, ones, _mm512_load_si512(wp + 1024 + q * 64));
                }
            }
            __m512i b0 = _mm512_loadu_si512(b_src + p * 32);
            __m512i b1 = _mm512_loadu_si512(b_src + p * 32 + 16);
            b0 = _mm512_add_epi32(_mm512_add_epi32(b0, _mm512_mullo_epi32(s0, neg128q)), flip);
            b1 = _mm512_add_epi32(_mm512_add_epi32(b1, _mm512_mullo_epi32(s1, neg128q)), flip);
            _mm512_storeu_si512(b_dst + p * 32, b0);
            _mm512_storeu_si512(b_dst + p * 32 + 16, b1);
        }
    }
}

#define VNNI_DPBUSD(ACC, U8_A, S8_W) \
    asm("vpdpbusd %2, %1, %0" : "+v"(ACC) : "v"(U8_A), "v"(S8_W))

#define VNNI_STORE_64(DST, R, C0, C1, C2, C3, B0, B1, B2, B3, QM) do { \
    __m128i p0_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((C0), (QM)), (B0)), 24)); \
    __m128i p1_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((C1), (QM)), (B1)), 24)); \
    __m128i p2_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((C2), (QM)), (B2)), 24)); \
    __m128i p3_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((C3), (QM)), (B3)), 24)); \
    _mm256_storeu_si256(reinterpret_cast<__m256i*>((DST) + (R) * 64),      _mm256_set_m128i(p1_, p0_)); \
    _mm256_storeu_si256(reinterpret_cast<__m256i*>((DST) + (R) * 64 + 32), _mm256_set_m128i(p3_, p2_)); \
} while (0)

template<int depth>
VNNI_ISA __attribute__((noinline)) static void
kernel_6x64(const int8_t* __restrict__ left, const int8_t* __restrict__ r0p,
            const int8_t* __restrict__ r1p, const uint32_t* __restrict__ bp,
            int8_t* __restrict__ dst_row, const int8_t* __restrict__ future_w, int pf_off) {
    __m512i c0_0 = _mm512_setzero_si512(), c1_0 = _mm512_setzero_si512(), c2_0 = _mm512_setzero_si512(), c3_0 = _mm512_setzero_si512();
    __m512i c0_1 = _mm512_setzero_si512(), c1_1 = _mm512_setzero_si512(), c2_1 = _mm512_setzero_si512(), c3_1 = _mm512_setzero_si512();
    __m512i c0_2 = _mm512_setzero_si512(), c1_2 = _mm512_setzero_si512(), c2_2 = _mm512_setzero_si512(), c3_2 = _mm512_setzero_si512();
    __m512i c0_3 = _mm512_setzero_si512(), c1_3 = _mm512_setzero_si512(), c2_3 = _mm512_setzero_si512(), c3_3 = _mm512_setzero_si512();
    __m512i c0_4 = _mm512_setzero_si512(), c1_4 = _mm512_setzero_si512(), c2_4 = _mm512_setzero_si512(), c3_4 = _mm512_setzero_si512();
    __m512i c0_5 = _mm512_setzero_si512(), c1_5 = _mm512_setzero_si512(), c2_5 = _mm512_setzero_si512(), c3_5 = _mm512_setzero_si512();
    const bool do_pf = (future_w != nullptr);
    for (int k = 0; k < depth / 64; ++k, left += 2048, r0p += 2048, r1p += 2048) {
        if (do_pf) {
            const char* pf0 = reinterpret_cast<const char*>(future_w + size_t(k) * 2048u + pf_off);
            const char* pf1 = reinterpret_cast<const char*>(future_w + size_t(32) * depth + size_t(k) * 2048u + pf_off);
            _mm_prefetch(pf0 + 0,   _MM_HINT_T1); _mm_prefetch(pf0 + 64,  _MM_HINT_T1);
            _mm_prefetch(pf0 + 128, _MM_HINT_T1); _mm_prefetch(pf0 + 192, _MM_HINT_T1);
            _mm_prefetch(pf1 + 0,   _MM_HINT_T1); _mm_prefetch(pf1 + 64,  _MM_HINT_T1);
            _mm_prefetch(pf1 + 128, _MM_HINT_T1); _mm_prefetch(pf1 + 192, _MM_HINT_T1);
        }
        if (k + 1 < depth / 64) {
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048),       _MM_HINT_T0);
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048 + 192), _MM_HINT_T0);
        }
        #pragma GCC unroll 4
        for (int q = 0; q < 16; ++q) {
            const __m512i w0 = _mm512_load_si512(r0p + q * 64);
            const __m512i w1 = _mm512_load_si512(r0p + 1024 + q * 64);
            const __m512i w2 = _mm512_load_si512(r1p + q * 64);
            const __m512i w3 = _mm512_load_si512(r1p + 1024 + q * 64);
            __m512i av;
#define VNNI_STEP64(R, A0, A1, A2, A3) \
            av = _mm512_set1_epi32(*reinterpret_cast<const int32_t*>(left + (R) * 64 + q * 4)); \
            VNNI_DPBUSD(A0, av, w0); VNNI_DPBUSD(A1, av, w1); \
            VNNI_DPBUSD(A2, av, w2); VNNI_DPBUSD(A3, av, w3)
            VNNI_STEP64(0, c0_0, c1_0, c2_0, c3_0);
            VNNI_STEP64(1, c0_1, c1_1, c2_1, c3_1);
            VNNI_STEP64(2, c0_2, c1_2, c2_2, c3_2);
            VNNI_STEP64(3, c0_3, c1_3, c2_3, c3_3);
            VNNI_STEP64(4, c0_4, c1_4, c2_4, c3_4);
            VNNI_STEP64(5, c0_5, c1_5, c2_5, c3_5);
#undef VNNI_STEP64
        }
    }
    const __m512i b0 = _mm512_load_si512(bp);
    const __m512i b1 = _mm512_load_si512(bp + 16);
    const __m512i b2 = _mm512_load_si512(bp + 32);
    const __m512i b3 = _mm512_load_si512(bp + 48);
    const __m512i qm = _mm512_set1_epi32(int(tpow::Q_MUL));
    VNNI_STORE_64(dst_row, 0, c0_0, c1_0, c2_0, c3_0, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 1, c0_1, c1_1, c2_1, c3_1, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 2, c0_2, c1_2, c2_2, c3_2, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 3, c0_3, c1_3, c2_3, c3_3, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 4, c0_4, c1_4, c2_4, c3_4, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 5, c0_5, c1_5, c2_5, c3_5, b0, b1, b2, b3, qm);
}

template<int depth>
VNNI_ISA __attribute__((noinline)) static void
kernel_4x64(const int8_t* __restrict__ left, const int8_t* __restrict__ r0p,
            const int8_t* __restrict__ r1p, const uint32_t* __restrict__ bp,
            int8_t* __restrict__ dst_row) {
    __m512i c0_0 = _mm512_setzero_si512(), c1_0 = _mm512_setzero_si512(), c2_0 = _mm512_setzero_si512(), c3_0 = _mm512_setzero_si512();
    __m512i c0_1 = _mm512_setzero_si512(), c1_1 = _mm512_setzero_si512(), c2_1 = _mm512_setzero_si512(), c3_1 = _mm512_setzero_si512();
    __m512i c0_2 = _mm512_setzero_si512(), c1_2 = _mm512_setzero_si512(), c2_2 = _mm512_setzero_si512(), c3_2 = _mm512_setzero_si512();
    __m512i c0_3 = _mm512_setzero_si512(), c1_3 = _mm512_setzero_si512(), c2_3 = _mm512_setzero_si512(), c3_3 = _mm512_setzero_si512();
    for (int k = 0; k < depth / 64; ++k, left += 2048, r0p += 2048, r1p += 2048) {
        if (k + 1 < depth / 64) {
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048),       _MM_HINT_T0);
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048 + 128), _MM_HINT_T0);
        }
        #pragma GCC unroll 4
        for (int q = 0; q < 16; ++q) {
            const __m512i w0 = _mm512_load_si512(r0p + q * 64);
            const __m512i w1 = _mm512_load_si512(r0p + 1024 + q * 64);
            const __m512i w2 = _mm512_load_si512(r1p + q * 64);
            const __m512i w3 = _mm512_load_si512(r1p + 1024 + q * 64);
            __m512i av;
#define VNNI_STEP64(R, A0, A1, A2, A3) \
            av = _mm512_set1_epi32(*reinterpret_cast<const int32_t*>(left + (R) * 64 + q * 4)); \
            VNNI_DPBUSD(A0, av, w0); VNNI_DPBUSD(A1, av, w1); \
            VNNI_DPBUSD(A2, av, w2); VNNI_DPBUSD(A3, av, w3)
            VNNI_STEP64(0, c0_0, c1_0, c2_0, c3_0);
            VNNI_STEP64(1, c0_1, c1_1, c2_1, c3_1);
            VNNI_STEP64(2, c0_2, c1_2, c2_2, c3_2);
            VNNI_STEP64(3, c0_3, c1_3, c2_3, c3_3);
#undef VNNI_STEP64
        }
    }
    const __m512i b0 = _mm512_load_si512(bp);
    const __m512i b1 = _mm512_load_si512(bp + 16);
    const __m512i b2 = _mm512_load_si512(bp + 32);
    const __m512i b3 = _mm512_load_si512(bp + 48);
    const __m512i qm = _mm512_set1_epi32(int(tpow::Q_MUL));
    VNNI_STORE_64(dst_row, 0, c0_0, c1_0, c2_0, c3_0, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 1, c0_1, c1_1, c2_1, c3_1, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 2, c0_2, c1_2, c2_2, c3_2, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 3, c0_3, c1_3, c2_3, c3_3, b0, b1, b2, b3, qm);
}

template<int depth>
VNNI_ISA __attribute__((noinline)) static void
kernel_2x64(const int8_t* __restrict__ left, const int8_t* __restrict__ r0p,
            const int8_t* __restrict__ r1p, const uint32_t* __restrict__ bp,
            int8_t* __restrict__ dst_row) {
    __m512i c0_0 = _mm512_setzero_si512(), c1_0 = _mm512_setzero_si512(), c2_0 = _mm512_setzero_si512(), c3_0 = _mm512_setzero_si512();
    __m512i c0_1 = _mm512_setzero_si512(), c1_1 = _mm512_setzero_si512(), c2_1 = _mm512_setzero_si512(), c3_1 = _mm512_setzero_si512();
    for (int k = 0; k < depth / 64; ++k, left += 2048, r0p += 2048, r1p += 2048) {
        #pragma GCC unroll 4
        for (int q = 0; q < 16; ++q) {
            const __m512i w0 = _mm512_load_si512(r0p + q * 64);
            const __m512i w1 = _mm512_load_si512(r0p + 1024 + q * 64);
            const __m512i w2 = _mm512_load_si512(r1p + q * 64);
            const __m512i w3 = _mm512_load_si512(r1p + 1024 + q * 64);
            __m512i av;
#define VNNI_STEP64(R, A0, A1, A2, A3) \
            av = _mm512_set1_epi32(*reinterpret_cast<const int32_t*>(left + (R) * 64 + q * 4)); \
            VNNI_DPBUSD(A0, av, w0); VNNI_DPBUSD(A1, av, w1); \
            VNNI_DPBUSD(A2, av, w2); VNNI_DPBUSD(A3, av, w3)
            VNNI_STEP64(0, c0_0, c1_0, c2_0, c3_0);
            VNNI_STEP64(1, c0_1, c1_1, c2_1, c3_1);
#undef VNNI_STEP64
        }
    }
    const __m512i b0 = _mm512_load_si512(bp);
    const __m512i b1 = _mm512_load_si512(bp + 16);
    const __m512i b2 = _mm512_load_si512(bp + 32);
    const __m512i b3 = _mm512_load_si512(bp + 48);
    const __m512i qm = _mm512_set1_epi32(int(tpow::Q_MUL));
    VNNI_STORE_64(dst_row, 0, c0_0, c1_0, c2_0, c3_0, b0, b1, b2, b3, qm);
    VNNI_STORE_64(dst_row, 1, c0_1, c1_1, c2_1, c3_1, b0, b1, b2, b3, qm);
}
#undef VNNI_STORE_64

template<int depth, int cols>
VNNI_ISA static void panel_64(const int8_t* __restrict__ a, const int8_t* __restrict__ w,
                              const uint32_t* __restrict__ bp, int8_t* __restrict__ y,
                              int count, int j0, const int8_t* __restrict__ future_w) {
    static_assert(cols == 4096);
    const int8_t* r0p = w + size_t(j0) * depth;
    const int8_t* r1p = w + size_t(j0 + 32) * depth;
    for (int i = 0; i < count; i += 32) {
        const int8_t* left_strip = a + size_t(i) * depth;
        int8_t* dst_strip = y + size_t(i) * cols + size_t(j0 / 64) * 2048u;
        const int strip_rows = (count - i < 32) ? (count - i) : 32;
        int r0 = 0;
        for (; r0 + 6 <= strip_rows && (strip_rows - r0) != 8; r0 += 6) {
            const int pf_idx = (i / 32) * 4 + (r0 / 6);
            kernel_6x64<depth>(left_strip + r0 * 64, r0p, r1p, bp, dst_strip + r0 * 64,
                               (i <= 32) ? future_w : nullptr, (pf_idx & 7) * 256);
        }
        for (; r0 + 4 <= strip_rows; r0 += 4) {
            kernel_4x64<depth>(left_strip + r0 * 64, r0p, r1p, bp, dst_strip + r0 * 64);
        }
        for (; r0 + 2 <= strip_rows; r0 += 2) {
            kernel_2x64<depth>(left_strip + r0 * 64, r0p, r1p, bp, dst_strip + r0 * 64);
        }
    }
}

template<int depth, int cols>
VNNI_ISA __attribute__((noinline)) static void
panel_32_rows12(const int8_t* __restrict__ left_strip, const int8_t* __restrict__ right_base,
                const uint32_t* __restrict__ bp, int8_t* __restrict__ dst_strip,
                int r0) {
    constexpr int stride = (cols == 32) ? 32 : 64;
    __m512i c0_0 = _mm512_setzero_si512(), c1_0 = _mm512_setzero_si512();
    __m512i c0_1 = _mm512_setzero_si512(), c1_1 = _mm512_setzero_si512();
    __m512i c0_2 = _mm512_setzero_si512(), c1_2 = _mm512_setzero_si512();
    __m512i c0_3 = _mm512_setzero_si512(), c1_3 = _mm512_setzero_si512();
    __m512i c0_4 = _mm512_setzero_si512(), c1_4 = _mm512_setzero_si512();
    __m512i c0_5 = _mm512_setzero_si512(), c1_5 = _mm512_setzero_si512();
    __m512i c0_6 = _mm512_setzero_si512(), c1_6 = _mm512_setzero_si512();
    __m512i c0_7 = _mm512_setzero_si512(), c1_7 = _mm512_setzero_si512();
    __m512i c0_8 = _mm512_setzero_si512(), c1_8 = _mm512_setzero_si512();
    __m512i c0_9 = _mm512_setzero_si512(), c1_9 = _mm512_setzero_si512();
    __m512i c0_a = _mm512_setzero_si512(), c1_a = _mm512_setzero_si512();
    __m512i c0_b = _mm512_setzero_si512(), c1_b = _mm512_setzero_si512();
    const int8_t* left = left_strip + r0 * 64;
    const int8_t* right = right_base;
    for (int k = 0; k < depth / 64; ++k, left += 2048, right += 2048) {
        if (k + 1 < depth / 64) {
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048),       _MM_HINT_T0);
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048 + 384), _MM_HINT_T0);
        }
        #pragma GCC unroll 1
        for (int q = 0; q < 16; ++q) {
            const __m512i w0 = _mm512_load_si512(right + q * 64);
            const __m512i w1 = _mm512_load_si512(right + 1024 + q * 64);
            __m512i av;
#define VNNI_STEP(R, A0, A1) \
            av = _mm512_set1_epi32(*reinterpret_cast<const int32_t*>(left + (R) * 64 + q * 4)); \
            VNNI_DPBUSD(A0, av, w0); \
            VNNI_DPBUSD(A1, av, w1)
            VNNI_STEP( 0, c0_0, c1_0); VNNI_STEP( 1, c0_1, c1_1);
            VNNI_STEP( 2, c0_2, c1_2); VNNI_STEP( 3, c0_3, c1_3);
            VNNI_STEP( 4, c0_4, c1_4); VNNI_STEP( 5, c0_5, c1_5);
            VNNI_STEP( 6, c0_6, c1_6); VNNI_STEP( 7, c0_7, c1_7);
            VNNI_STEP( 8, c0_8, c1_8); VNNI_STEP( 9, c0_9, c1_9);
            VNNI_STEP(10, c0_a, c1_a); VNNI_STEP(11, c0_b, c1_b);
#undef VNNI_STEP
        }
    }
    const __m512i b0 = _mm512_loadu_si512(bp);
    const __m512i b1 = _mm512_loadu_si512(bp + 16);
    const __m512i qm = _mm512_set1_epi32(int(tpow::Q_MUL));
#define VNNI_STORE_ROW(R, A0, A1) do { \
        __m128i lo_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((A0), qm), b0), 24)); \
        __m128i hi_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((A1), qm), b1), 24)); \
        _mm256_storeu_si256(reinterpret_cast<__m256i*>(dst_strip + (r0 + (R)) * stride), _mm256_set_m128i(hi_, lo_)); \
    } while (0)
    VNNI_STORE_ROW( 0, c0_0, c1_0); VNNI_STORE_ROW( 1, c0_1, c1_1);
    VNNI_STORE_ROW( 2, c0_2, c1_2); VNNI_STORE_ROW( 3, c0_3, c1_3);
    VNNI_STORE_ROW( 4, c0_4, c1_4); VNNI_STORE_ROW( 5, c0_5, c1_5);
    VNNI_STORE_ROW( 6, c0_6, c1_6); VNNI_STORE_ROW( 7, c0_7, c1_7);
    VNNI_STORE_ROW( 8, c0_8, c1_8); VNNI_STORE_ROW( 9, c0_9, c1_9);
    VNNI_STORE_ROW(10, c0_a, c1_a); VNNI_STORE_ROW(11, c0_b, c1_b);
#undef VNNI_STORE_ROW
}

template<int depth, int cols>
VNNI_ISA __attribute__((noinline)) static void
panel_32_rows8(const int8_t* __restrict__ left_strip, const int8_t* __restrict__ right_base,
               const uint32_t* __restrict__ bp, int8_t* __restrict__ dst_strip,
               int r0) {
    constexpr int stride = (cols == 32) ? 32 : 64;
    __m512i c0_0 = _mm512_setzero_si512(), c1_0 = _mm512_setzero_si512();
    __m512i c0_1 = _mm512_setzero_si512(), c1_1 = _mm512_setzero_si512();
    __m512i c0_2 = _mm512_setzero_si512(), c1_2 = _mm512_setzero_si512();
    __m512i c0_3 = _mm512_setzero_si512(), c1_3 = _mm512_setzero_si512();
    __m512i c0_4 = _mm512_setzero_si512(), c1_4 = _mm512_setzero_si512();
    __m512i c0_5 = _mm512_setzero_si512(), c1_5 = _mm512_setzero_si512();
    __m512i c0_6 = _mm512_setzero_si512(), c1_6 = _mm512_setzero_si512();
    __m512i c0_7 = _mm512_setzero_si512(), c1_7 = _mm512_setzero_si512();
    const int8_t* left = left_strip + r0 * 64;
    const int8_t* right = right_base;
    for (int k = 0; k < depth / 64; ++k, left += 2048, right += 2048) {
        if (k + 1 < depth / 64) {
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048),       _MM_HINT_T0);
            _mm_prefetch(reinterpret_cast<const char*>(left + 2048 + 256), _MM_HINT_T0);
        }
        #pragma GCC unroll 1
        for (int q = 0; q < 16; ++q) {
            const __m512i w0 = _mm512_load_si512(right + q * 64);
            const __m512i w1 = _mm512_load_si512(right + 1024 + q * 64);
            __m512i av;
#define VNNI_STEP(R, A0, A1) \
            av = _mm512_set1_epi32(*reinterpret_cast<const int32_t*>(left + (R) * 64 + q * 4)); \
            VNNI_DPBUSD(A0, av, w0); \
            VNNI_DPBUSD(A1, av, w1)
            VNNI_STEP(0, c0_0, c1_0); VNNI_STEP(1, c0_1, c1_1);
            VNNI_STEP(2, c0_2, c1_2); VNNI_STEP(3, c0_3, c1_3);
            VNNI_STEP(4, c0_4, c1_4); VNNI_STEP(5, c0_5, c1_5);
            VNNI_STEP(6, c0_6, c1_6); VNNI_STEP(7, c0_7, c1_7);
#undef VNNI_STEP
        }
    }
    const __m512i b0 = _mm512_loadu_si512(bp);
    const __m512i b1 = _mm512_loadu_si512(bp + 16);
    const __m512i qm = _mm512_set1_epi32(int(tpow::Q_MUL));
#define VNNI_STORE_ROW(R, A0, A1) do { \
        __m128i lo_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((A0), qm), b0), 24)); \
        __m128i hi_ = _mm512_cvtepi32_epi8(_mm512_srli_epi32(_mm512_add_epi32(_mm512_mullo_epi32((A1), qm), b1), 24)); \
        _mm256_storeu_si256(reinterpret_cast<__m256i*>(dst_strip + (r0 + (R)) * stride), _mm256_set_m128i(hi_, lo_)); \
    } while (0)
    VNNI_STORE_ROW(0, c0_0, c1_0); VNNI_STORE_ROW(1, c0_1, c1_1);
    VNNI_STORE_ROW(2, c0_2, c1_2); VNNI_STORE_ROW(3, c0_3, c1_3);
    VNNI_STORE_ROW(4, c0_4, c1_4); VNNI_STORE_ROW(5, c0_5, c1_5);
    VNNI_STORE_ROW(6, c0_6, c1_6); VNNI_STORE_ROW(7, c0_7, c1_7);
#undef VNNI_STORE_ROW
}
#undef VNNI_DPBUSD

template<int depth, int cols>
VNNI_ISA static void panel_32(const int8_t* __restrict__ a, const int8_t* __restrict__ right_base,
                              const uint32_t* __restrict__ bp, int8_t* __restrict__ y,
                              int count, int j) {
    for (int i = 0; i < count; i += 32) {
        const int8_t* left_strip = a + size_t(i) * depth;
        int8_t* dst_strip = y + size_t(i) * cols + size_t(j / 64) * 2048u + (j % 64);
        panel_32_rows12<depth, cols>(left_strip, right_base, bp, dst_strip,  0);
        panel_32_rows12<depth, cols>(left_strip, right_base, bp, dst_strip, 12);
        panel_32_rows8 <depth, cols>(left_strip, right_base, bp, dst_strip, 24);
    }
}

template<int depth, int cols, bool profile = false>
static bool layer(Args& arg, int count, const int8_t* a, const int8_t* w, const uint32_t* bias, int8_t* y) {
    constexpr int stage = depth == 64 ? 1 : cols == 32 ? 4 : 2;
    if constexpr (cols == 32) {
        if (closing.load() || !budget()) return false;
        auto t = tick<profile>();
        panel_32<depth, 32>(a, w, bias, y, count, 0);
        if constexpr (profile) arg.stats.part[stage] += tick<true>() - t;
        return true;
    } else {
        for (int jr = 0; jr < cols; jr += 64) {
            if (closing.load() || !budget()) return false;
            auto t = tick<profile>();
            int j0 = jr;
            if constexpr (depth == 4096 && cols == 4096) {
                if (arg.reverse) j0 = cols - 64 - jr;
            }
            const int next_j0 = j0 + (arg.reverse ? -64 : 64);
            const int8_t* future_w = (depth == 4096 && cols == 4096 && unsigned(next_j0) < unsigned(cols))
                ? (w + size_t(next_j0) * depth) : nullptr;
            panel_64<depth, cols>(a, w, bias + j0, y, count, j0, future_w);
            if constexpr (profile) arg.stats.part[stage] += tick<true>() - t;
        }
        return true;
    }
}
#undef VNNI_ISA
#else
static void xor_x0(int8_t* x, unsigned bytes) {
    for (unsigned off = 0; off < bytes; ++off)
        x[off] = int8_t(uint8_t(x[off]) ^ 0x80u);
}
static void prepare_bias(const Args& arg) {
    const uint32_t neg128q = uint32_t(0u - 128u) * tpow::Q_MUL;
    for (int l = 0; l < 6; ++l) {
        const int in = in_width(l), out = out_width(l);
        const int n_panels = out / 32, k_blocks = in / 64;
        const uint32_t flip = (l < 5) ? 0x80000000u : 0u;
        const int8_t* w_layer = model->w + start(l);
        const uint32_t* b_src = model->b + l * width;
        uint32_t* b_dst = bias_vnni + l * width;
        for (int p = int(arg.id); p < n_panels; p += plan.workers) {
            const int8_t* wp = w_layer + size_t(p) * 32u * size_t(in);
            int32_t s[32] = {};
            for (int k = 0; k < k_blocks; ++k, wp += 2048) {
                for (int q = 0; q < 16; ++q) {
                    for (int ch = 0; ch < 16; ++ch) {
                        for (int b = 0; b < 4; ++b) {
                            s[ch]      += int32_t(wp[q * 64 + ch * 4 + b]);
                            s[ch + 16] += int32_t(wp[1024 + q * 64 + ch * 4 + b]);
                        }
                    }
                }
            }
            for (int ch = 0; ch < 32; ++ch)
                b_dst[p * 32 + ch] = b_src[p * 32 + ch] + uint32_t(s[ch]) * neg128q + flip;
        }
    }
}
template<int depth, int cols, bool profile = false>
static bool layer(Args& arg, int count, const int8_t* a, const int8_t* w, const uint32_t* bias, int8_t* y) {
    constexpr int stride = (cols == 32) ? 32 : 64;
    constexpr int stage = depth == 64 ? 1 : cols == 32 ? 4 : 2;
    for (int j0 = 0; j0 < cols; j0 += 64) {
        if (closing.load() || !budget()) return false;
        auto t = tick<profile>();
        const int jend = (j0 + 64 < cols) ? (j0 + 64) : cols;
        for (int jr = j0; jr < jend; jr += 32) {
            int j = jr;
            if constexpr (depth == 4096 && cols == 4096) {
                if (arg.reverse) j = cols - 32 - j;
            }
            const int8_t* right_base = w + size_t(j) * depth;
            const uint32_t* bp = bias + j;
            for (int i = 0; i < count; i += 32) {
                const int8_t* left_strip = a + size_t(i) * depth;
                int8_t* dst_strip = y + size_t(i) * cols + size_t(j / 64) * 2048u + (j % 64);
                const int strip_rows = (count - i < 32) ? (count - i) : 32;
                for (int r = 0; r < strip_rows; ++r) {
                    int32_t acc[32] = {};
                    const int8_t* left = left_strip + r * 64;
                    const int8_t* right = right_base;
                    for (int k = 0; k < depth / 64; ++k, left += 2048, right += 2048) {
                        for (int q = 0; q < 16; ++q) {
                            const uint8_t a0 = uint8_t(left[q * 4 + 0]);
                            const uint8_t a1 = uint8_t(left[q * 4 + 1]);
                            const uint8_t a2 = uint8_t(left[q * 4 + 2]);
                            const uint8_t a3 = uint8_t(left[q * 4 + 3]);
                            for (int ch = 0; ch < 16; ++ch) {
                                const int8_t* w0 = right + q * 64 + ch * 4;
                                const int8_t* w1 = right + 1024 + q * 64 + ch * 4;
                                acc[ch]      += int32_t(a0)*w0[0] + int32_t(a1)*w0[1] + int32_t(a2)*w0[2] + int32_t(a3)*w0[3];
                                acc[ch + 16] += int32_t(a0)*w1[0] + int32_t(a1)*w1[1] + int32_t(a2)*w1[2] + int32_t(a3)*w1[3];
                            }
                        }
                    }
                    for (int ch = 0; ch < 32; ++ch)
                        dst_strip[r * stride + ch] = int8_t(uint8_t((uint32_t(acc[ch]) * tpow::Q_MUL + bp[ch]) >> 24));
                }
            }
        }
        if constexpr (profile) arg.stats.part[stage] += tick<true>() - t;
    }
    return true;
}
#endif
} // namespace vnni

template<int K,int N,bool profile=false>
bool layer(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* bias,int8_t* y) {
    if (use_vnni) return vnni::layer<K,N,profile>(arg,count,a,w,bias,y);
#if TPOW_AMX_REQ_AVX2
    return narrow::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#else
    return wide::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#endif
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
        unsigned i = 0;
#if T8_NATIVE
        if (sha_ni) {
            const uint64_t base_ctr = (first + offset) * 32;
            for (; i + 1 < n * 32; i += 2) {
                amx_sha::prg2(inputs, base_ctr + i, base_ctr + i + 1,
                              reinterpret_cast<uint8_t*>(x) + 32 * i,
                              reinterpret_cast<uint8_t*>(x) + 32 * (i + 1));
            }
            if (i < n * 32) amx_sha::prg(inputs, base_ctr + i, reinterpret_cast<uint8_t*>(x) + 32 * i);
        } else
#endif
        for (; i<n*32; ++i) {
            uint64_t ctr=(first+offset)*32+i;
            uint32_t words[8];
            tpow::prg_block_mid(inputs,ctr,words);
            for (auto& v:words) v=tpow::bswap32(v);
            __builtin_memcpy(x+32*i,words,32);
        }
        if (n&1) __builtin_memset(x+n*1024,0,1024);
        if (use_vnni) vnni::xor_x0(x, ((n + 1u) & ~1u) * 1024u);
        if constexpr(profile) arg.stats.part[0]+=tick<true>()-t;
        const uint32_t* b_base = use_vnni ? (model->has_b_vnni ? model->b_vnni : bias_vnni) : model->b;
        if (!layer<64,width,profile>(arg,16*int((n+1)&~1u),x,model->w,b_base,s.buf[b])) return false;
    }
    const uint32_t* b_base = use_vnni ? (model->has_b_vnni ? model->b_vnni : bias_vnni) : model->b;
    for (int l=1;l<=4;++l) for (unsigned b=0;b<chunks;++b) {
        arg.reverse=plan.serp && (b&1);
        int count=int((size[b]+1)&~1u)*16;
        if (!layer<width,width,profile>(arg,count,s.buf[slots.live[b]],model->w+start(l),
                                        b_base+l*width,s.buf[slots.spare])) return false;
        slots.publish(b);
    }
    arg.reverse=false;
    for (unsigned b=0;b<chunks;++b) {
        int count=int((size[b]+1)&~1u)*16;
        if (!layer<width,32,profile>(arg,count,s.buf[slots.live[b]],model->w+start(5),
                                  b_base+5*width,reinterpret_cast<int8_t*>(s.head))) return false;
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
int sysfs_int(const char* path) {
    FILE* f=fopen(path,"r");
    if (!f) return -1;
    int value=-1;
    if (fscanf(f,"%d",&value)!=1) value=-1;
    fclose(f);
    return value;
}
int topology(int cpu,const char* key) {
    char path[128];
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/topology/%s",cpu,key);
    return sysfs_int(path);
}
int l3_id(int cpu) {
    char path[128];
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/cache/index3/level",cpu);
    if (sysfs_int(path)!=3) return -1;
    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/cache/index3/id",cpu);
    const int id=sysfs_int(path);
    return id>=0 ? id : -1;
}
bool bind(Args& arg) {
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(arg.cpu,&mask);
    if (pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask)) return false;
    if (!use_vnni && !permission()) return false;
    unsigned a,b,c,d;
    if ((__get_cpuid_count(0x1f,0,&a,&b,&c,&d) && b && ((c>>8)&255)==1) ||
        (__get_cpuid_count(0x0b,0,&a,&b,&c,&d) && b && ((c>>8)&255)==1)) {
        arg.physical=d>>(a&31);
        return true;
    }
    if (!use_vnni) return false;
    arg.physical=unsigned(arg.cpu);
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
    if (use_vnni && !model->has_b_vnni) {
        vnni::prepare_bias(arg);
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
    use_vnni = false;
    unsigned a,b,c,d;
    if (!__get_cpuid(1,&a,&b,&c,&d) || !(c&bit_OSXSAVE) || !(c&bit_SSSE3)) return false;
    if (!__get_cpuid_count(7,0,&a,&b,&c,&d)) return false;
    sha_ni=(b&(1u<<29))!=0;
    if(!(b&(1u<<5))) return false;
    unsigned lo,hi;
    asm volatile("xgetbv" : "=a"(lo),"=d"(hi) : "c"(0));
#if TPOW_AMX_REQ_AVX2
    constexpr unsigned zmm=0;
#else
    constexpr unsigned zmm=(1u<<16)|(1u<<30)|(1u<<31);
#endif
    const unsigned required=zmm?0x600e6u:0x60006u;
    const bool has_amx = ((b&zmm)==zmm) && ((d&0x03000000u)==0x03000000u) && ((lo&required)==required) && permission();
    if (!has_amx) {
        constexpr unsigned avx512_b = (1u<<16)|(1u<<30)|(1u<<31); // AVX512F | AVX512BW | AVX512VL
        constexpr unsigned avx512_vnni_c = (1u<<11);              // AVX512_VNNI
        const bool has_vnni = ((b & avx512_b) == avx512_b) && ((c & avx512_vnni_c) == avx512_vnni_c) && ((lo & 0xe6u) == 0xe6u);
        if (!has_vnni) return false;
        use_vnni = true;
    }
    cpu_set_t mask;
    if (sched_getaffinity(0,sizeof(mask),&mask)) return false;
    policy::Core cores[CPU_SETSIZE];
    int ids[max_threads], n=0;
    for (int i=0;i<CPU_SETSIZE;++i)
        if (CPU_ISSET(i,&mask)) cores[n++]={i,topology(i,"physical_package_id"),topology(i,"core_id"),l3_id(i)};
    int found=max_threads;
    while(found>=2 && !policy::select(cores,n,ids,found)) --found;
    if(found<threads) return false;
    for (int i=0;i<found;++i) args[i].cpu=ids[i];
#ifdef TPOW_AMX_BENCH
    allowed=found;
#endif
#else
#if defined(TPOW_FORCE_VNNI_EMU)
    use_vnni = true;
#endif
#if defined(TPOW_AMX_BENCH)
    allowed=max_threads;
#endif
#endif
    return true;
}

void begin(const uint8_t* seed,uint64_t end,uint64_t units) {
    reset(seed,end,policy::capacity(units),false);
}
void launch(const Model* weights) {
    model=weights;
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
    if (use_vnni) stop.store(true);
    return wait_pool();
}
const uint8_t* suffix(unsigned n) { return results+(max_units-n)*16; }
bool check(const Model* weights,const uint8_t* seed,const uint8_t* reference) {
    const unsigned count=plan.big*plan.batch*plan.workers+grain;
    return cpu_run(weights,seed,count,count,0)==count &&
           __builtin_memcmp(suffix(count),reference,count*16)==0;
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
void begin(const uint8_t*,uint64_t,uint64_t) {}
void launch(const Model*) {}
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
