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
Model* mut_model;
tpow::SeedWords current_sw;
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
bool vnni_mode;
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

namespace vnni {
#if T8_NATIVE
#define VNNI_ISA __attribute__((target("avx512f,avx512bw,avx512vl,avx512vnni")))

VNNI_ISA inline void to_u8(int8_t* p, int bytes) {
    const __m512i flip = _mm512_set1_epi8(char(0x80));
    for (int off = 0; off < bytes; off += 64) {
        __m512i v = _mm512_load_si512(p + off);
        _mm512_store_si512(p + off, _mm512_xor_si512(v, flip));
    }
}

// 16-way vertical AVX-512 round-11-midstate SHA-256 VNNI weight packer (single vzeroupper, 0.00 W GPU):
// Packs 16 output columns simultaneously in ZMM lanes directly into [panel][k4][sub][16] layout,
// folding -128 * row_sum * Q_MUL (+ 0x80000000u for L0..L4 unsigned-activation chaining) into b_dst.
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

    const uint32_t sc_w3  = mw.c19;
    const uint32_t sc_w5  = mw.c21 + tpow::sha_s1(sc_w3);
    const uint32_t sc_w7  = mw.c23 + tpow::sha_s1(sc_w5);
    const uint32_t sc_c25 = mw.c25 + tpow::sha_s1(sc_w7);
    const uint32_t sc_c26 = mw.w[10] + sc_w3;
    const uint32_t sc_c28 = 0x11002000u + sc_w5;
    const uint32_t sc_c30 = 0x40680037u + sc_w7;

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
                if (i == 11)      { wi = w11; }
                else if (i == 12) { wi = _mm512_setzero_si512(); }
                else if (i == 13) { wi = _mm512_set1_epi32(int(0x80000000u)); }
                else if (i == 14) { wi = _mm512_setzero_si512(); }
                else if (i == 15) { wi = _mm512_set1_epi32(416); }
                else if (i == 16) { wi = _mm512_set1_epi32(int(mw.w16)); w[0] = wi; }
                else if (i == 17) { wi = _mm512_set1_epi32(int(mw.w17)); w[1] = wi; }
                else if (i == 18) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(mw.c18)), w11); w[2] = wi; }
                else if (i == 19) { wi = _mm512_set1_epi32(int(sc_w3)); w[3] = wi; }
                else if (i == 20) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(mw.c20)), V512_s1(w[2])); w[4] = wi; }
                else if (i == 21) { wi = _mm512_set1_epi32(int(sc_w5)); w[5] = wi; }
                else if (i == 22) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(mw.c22)), V512_s1(w[4])); w[6] = wi; }
                else if (i == 23) { wi = _mm512_set1_epi32(int(sc_w7)); w[7] = wi; }
                else if (i == 24) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(mw.c24)), V512_s1(w[6])); w[8] = wi; }
                else if (i == 25) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(sc_c25)), w[2]); w[9] = wi; }
                else if (i == 26) { wi = _mm512_add_epi32(_mm512_add_epi32(_mm512_set1_epi32(int(sc_c26)), V512_s0(w11)), V512_s1(w[8])); w[10] = wi; }
                else if (i == 27) { wi = _mm512_add_epi32(_mm512_add_epi32(w11, w[4]), V512_s1(w[9])); w[11] = wi; }
                else if (i == 28) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(sc_c28)), V512_s1(w[10])); w[12] = wi; }
                else if (i == 29) { wi = _mm512_add_epi32(_mm512_add_epi32(_mm512_set1_epi32(int(0x80000000u)), w[6]), V512_s1(w[11])); w[13] = wi; }
                else if (i == 30) { wi = _mm512_add_epi32(_mm512_set1_epi32(int(sc_c30)), V512_s1(w[12])); w[14] = wi; }
                else if (i == 31) { wi = _mm512_add_epi32(_mm512_add_epi32(_mm512_set1_epi32(int(mw.c31)), w[8]), V512_s1(w[13])); w[15] = wi; }
                else if (i == 32) { wi = _mm512_add_epi32(_mm512_add_epi32(_mm512_set1_epi32(int(mw.c32)), w[9]), V512_s1(w[14])); w[0] = wi; }
                else {
                    wi = _mm512_add_epi32(
                        _mm512_add_epi32(w[i & 15], w[(i - 7) & 15]),
                        _mm512_add_epi32(V512_s0(w[(i - 15) & 15]), V512_s1(w[(i - 2) & 15])));
                    w[i & 15] = wi;
                }
                const __m512i ch = _mm512_ternarylogic_epi32(e, f, g_st, 0xca);
                const __m512i mj = _mm512_ternarylogic_epi32(a, b, c, 0xe8);
                const __m512i t1 = _mm512_add_epi32(
                    _mm512_add_epi32(_mm512_add_epi32(h, _mm512_set1_epi32(int(tpow::sha_k(i)))), wi),
                    _mm512_add_epi32(V512_S1(e), ch));
                const __m512i t2 = _mm512_add_epi32(V512_S0(a), mj);
                h = g_st; g_st = f; f = e; e = _mm512_add_epi32(d, t1);
                d = c; c = b; b = a; a = _mm512_add_epi32(t1, t2);
            }

            const __m512i o0 = _mm512_shuffle_epi8(_mm512_add_epi32(a, _mm512_set1_epi32(int(0x6a09e667u))), bswap_mask);
            const __m512i o1 = _mm512_shuffle_epi8(_mm512_add_epi32(b, _mm512_set1_epi32(int(0xbb67ae85u))), bswap_mask);
            const __m512i o2 = _mm512_shuffle_epi8(_mm512_add_epi32(c, _mm512_set1_epi32(int(0x3c6ef372u))), bswap_mask);
            const __m512i o3 = _mm512_shuffle_epi8(_mm512_add_epi32(d, _mm512_set1_epi32(int(0xa54ff53au))), bswap_mask);
            const __m512i o4 = _mm512_shuffle_epi8(_mm512_add_epi32(e, _mm512_set1_epi32(int(0x510e527fu))), bswap_mask);
            const __m512i o5 = _mm512_shuffle_epi8(_mm512_add_epi32(f, _mm512_set1_epi32(int(0x9b05688cu))), bswap_mask);
            const __m512i o6 = _mm512_shuffle_epi8(_mm512_add_epi32(g_st, _mm512_set1_epi32(int(0x1f83d9abu))), bswap_mask);
            const __m512i o7 = _mm512_shuffle_epi8(_mm512_add_epi32(h, _mm512_set1_epi32(int(0x5be0cd19u))), bswap_mask);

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

#undef V512_S0
#undef V512_S1
#undef V512_s0
#undef V512_s1
}

inline void pack_model_half(Model* dst, const tpow::SeedWords& sw, unsigned wid, unsigned nworkers) {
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

// Zero-spill EVEX inline-ASM 6x64 VNNI kernel (24 ZMM accumulators zmm0..zmm23, rsp_vec = 0, prefetcht0 = 0).
template<int depth, bool do_pf>
VNNI_ISA __attribute__((noinline))
void tile_vnni_6x64(const int32_t* __restrict__ ap,
                    const int32_t* __restrict__ wp,
                    const char* __restrict__ pf,
                    const uint32_t* __restrict__ bj,
                    int8_t* __restrict__ yj) {
    if constexpr (do_pf) {
        _mm_prefetch(pf + 0,   _MM_HINT_T1);
        _mm_prefetch(pf + 64,  _MM_HINT_T1);
        _mm_prefetch(pf + 128, _MM_HINT_T1);
        _mm_prefetch(pf + 192, _MM_HINT_T1);
    }
    constexpr size_t s1 = size_t(depth);
    const int32_t* a0 = ap;
    const int32_t* a3 = ap + 3 * (depth / 4);
    const int32_t* w_cur = wp;
    const int32_t* w_end = wp + (depth / 4) * 64;

    asm volatile(
        "vpxord %%zmm0,  %%zmm0,  %%zmm0\n\t"
        "vpxord %%zmm1,  %%zmm1,  %%zmm1\n\t"
        "vpxord %%zmm2,  %%zmm2,  %%zmm2\n\t"
        "vpxord %%zmm3,  %%zmm3,  %%zmm3\n\t"
        "vpxord %%zmm4,  %%zmm4,  %%zmm4\n\t"
        "vpxord %%zmm5,  %%zmm5,  %%zmm5\n\t"
        "vpxord %%zmm6,  %%zmm6,  %%zmm6\n\t"
        "vpxord %%zmm7,  %%zmm7,  %%zmm7\n\t"
        "vpxord %%zmm8,  %%zmm8,  %%zmm8\n\t"
        "vpxord %%zmm9,  %%zmm9,  %%zmm9\n\t"
        "vpxord %%zmm10, %%zmm10, %%zmm10\n\t"
        "vpxord %%zmm11, %%zmm11, %%zmm11\n\t"
        "vpxord %%zmm12, %%zmm12, %%zmm12\n\t"
        "vpxord %%zmm13, %%zmm13, %%zmm13\n\t"
        "vpxord %%zmm14, %%zmm14, %%zmm14\n\t"
        "vpxord %%zmm15, %%zmm15, %%zmm15\n\t"
        "vpxord %%zmm16, %%zmm16, %%zmm16\n\t"
        "vpxord %%zmm17, %%zmm17, %%zmm17\n\t"
        "vpxord %%zmm18, %%zmm18, %%zmm18\n\t"
        "vpxord %%zmm19, %%zmm19, %%zmm19\n\t"
        "vpxord %%zmm20, %%zmm20, %%zmm20\n\t"
        "vpxord %%zmm21, %%zmm21, %%zmm21\n\t"
        "vpxord %%zmm22, %%zmm22, %%zmm22\n\t"
        "vpxord %%zmm23, %%zmm23, %%zmm23\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa32   0(%[w]), %%zmm24\n\t"
        "vmovdqa32  64(%[w]), %%zmm25\n\t"
        "vmovdqa32 128(%[w]), %%zmm26\n\t"
        "vmovdqa32 192(%[w]), %%zmm27\n\t"
        "vpbroadcastd (%[a0]),          %%zmm28\n\t"
        "vpbroadcastd (%[a0],%[s1],1),  %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "vpdpbusd %%zmm26, %%zmm28, %%zmm2\n\t"
        "vpdpbusd %%zmm27, %%zmm28, %%zmm3\n\t"
        "vpbroadcastd (%[a0],%[s1],2),  %%zmm30\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm5\n\t"
        "vpdpbusd %%zmm26, %%zmm29, %%zmm6\n\t"
        "vpdpbusd %%zmm27, %%zmm29, %%zmm7\n\t"
        "vpbroadcastd (%[a3]),          %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm8\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm9\n\t"
        "vpdpbusd %%zmm26, %%zmm30, %%zmm10\n\t"
        "vpdpbusd %%zmm27, %%zmm30, %%zmm11\n\t"
        "vpbroadcastd (%[a3],%[s1],1),  %%zmm28\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm12\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm13\n\t"
        "vpdpbusd %%zmm26, %%zmm31, %%zmm14\n\t"
        "vpdpbusd %%zmm27, %%zmm31, %%zmm15\n\t"
        "vpbroadcastd (%[a3],%[s1],2),  %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm16\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm17\n\t"
        "vpdpbusd %%zmm26, %%zmm28, %%zmm18\n\t"
        "vpdpbusd %%zmm27, %%zmm28, %%zmm19\n\t"
        "add $4, %[a0]\n\t"
        "add $4, %[a3]\n\t"
        "add $256, %[w]\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm20\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm21\n\t"
        "vpdpbusd %%zmm26, %%zmm29, %%zmm22\n\t"
        "vpdpbusd %%zmm27, %%zmm29, %%zmm23\n\t"
        "cmp %[wend], %[w]\n\t"
        "jne 1b\n\t"

        "mov $0x9E3779B1, %%eax\n\t"
        "vpbroadcastd %%eax, %%zmm28\n\t"
        "vmovdqu32   0(%[bj]), %%zmm24\n\t"
        "vmovdqu32  64(%[bj]), %%zmm25\n\t"
        "vmovdqu32 128(%[bj]), %%zmm26\n\t"
        "vmovdqu32 192(%[bj]), %%zmm27\n\t"

        "vpmulld %%zmm28, %%zmm0,  %%zmm0\n\t"
        "vpmulld %%zmm28, %%zmm1,  %%zmm1\n\t"
        "vpmulld %%zmm28, %%zmm2,  %%zmm2\n\t"
        "vpmulld %%zmm28, %%zmm3,  %%zmm3\n\t"
        "vpaddd  %%zmm24, %%zmm0,  %%zmm0\n\t"
        "vpaddd  %%zmm25, %%zmm1,  %%zmm1\n\t"
        "vpaddd  %%zmm26, %%zmm2,  %%zmm2\n\t"
        "vpaddd  %%zmm27, %%zmm3,  %%zmm3\n\t"
        "vpsrld  $24, %%zmm0,  %%zmm0\n\t"
        "vpsrld  $24, %%zmm1,  %%zmm1\n\t"
        "vpsrld  $24, %%zmm2,  %%zmm2\n\t"
        "vpsrld  $24, %%zmm3,  %%zmm3\n\t"
        "vpmovdb %%zmm0,   0(%[yj])\n\t"
        "vpmovdb %%zmm1,  16(%[yj])\n\t"
        "vpmovdb %%zmm2,  32(%[yj])\n\t"
        "vpmovdb %%zmm3,  48(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm4,  %%zmm4\n\t"
        "vpmulld %%zmm28, %%zmm5,  %%zmm5\n\t"
        "vpmulld %%zmm28, %%zmm6,  %%zmm6\n\t"
        "vpmulld %%zmm28, %%zmm7,  %%zmm7\n\t"
        "vpaddd  %%zmm24, %%zmm4,  %%zmm4\n\t"
        "vpaddd  %%zmm25, %%zmm5,  %%zmm5\n\t"
        "vpaddd  %%zmm26, %%zmm6,  %%zmm6\n\t"
        "vpaddd  %%zmm27, %%zmm7,  %%zmm7\n\t"
        "vpsrld  $24, %%zmm4,  %%zmm4\n\t"
        "vpsrld  $24, %%zmm5,  %%zmm5\n\t"
        "vpsrld  $24, %%zmm6,  %%zmm6\n\t"
        "vpsrld  $24, %%zmm7,  %%zmm7\n\t"
        "vpmovdb %%zmm4,  4096(%[yj])\n\t"
        "vpmovdb %%zmm5,  4112(%[yj])\n\t"
        "vpmovdb %%zmm6,  4128(%[yj])\n\t"
        "vpmovdb %%zmm7,  4144(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm8,  %%zmm8\n\t"
        "vpmulld %%zmm28, %%zmm9,  %%zmm9\n\t"
        "vpmulld %%zmm28, %%zmm10, %%zmm10\n\t"
        "vpmulld %%zmm28, %%zmm11, %%zmm11\n\t"
        "vpaddd  %%zmm24, %%zmm8,  %%zmm8\n\t"
        "vpaddd  %%zmm25, %%zmm9,  %%zmm9\n\t"
        "vpaddd  %%zmm26, %%zmm10, %%zmm10\n\t"
        "vpaddd  %%zmm27, %%zmm11, %%zmm11\n\t"
        "vpsrld  $24, %%zmm8,  %%zmm8\n\t"
        "vpsrld  $24, %%zmm9,  %%zmm9\n\t"
        "vpsrld  $24, %%zmm10, %%zmm10\n\t"
        "vpsrld  $24, %%zmm11, %%zmm11\n\t"
        "vpmovdb %%zmm8,  8192(%[yj])\n\t"
        "vpmovdb %%zmm9,  8208(%[yj])\n\t"
        "vpmovdb %%zmm10, 8224(%[yj])\n\t"
        "vpmovdb %%zmm11, 8240(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm12, %%zmm12\n\t"
        "vpmulld %%zmm28, %%zmm13, %%zmm13\n\t"
        "vpmulld %%zmm28, %%zmm14, %%zmm14\n\t"
        "vpmulld %%zmm28, %%zmm15, %%zmm15\n\t"
        "vpaddd  %%zmm24, %%zmm12, %%zmm12\n\t"
        "vpaddd  %%zmm25, %%zmm13, %%zmm13\n\t"
        "vpaddd  %%zmm26, %%zmm14, %%zmm14\n\t"
        "vpaddd  %%zmm27, %%zmm15, %%zmm15\n\t"
        "vpsrld  $24, %%zmm12, %%zmm12\n\t"
        "vpsrld  $24, %%zmm13, %%zmm13\n\t"
        "vpsrld  $24, %%zmm14, %%zmm14\n\t"
        "vpsrld  $24, %%zmm15, %%zmm15\n\t"
        "vpmovdb %%zmm12, 12288(%[yj])\n\t"
        "vpmovdb %%zmm13, 12304(%[yj])\n\t"
        "vpmovdb %%zmm14, 12320(%[yj])\n\t"
        "vpmovdb %%zmm15, 12336(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm16, %%zmm16\n\t"
        "vpmulld %%zmm28, %%zmm17, %%zmm17\n\t"
        "vpmulld %%zmm28, %%zmm18, %%zmm18\n\t"
        "vpmulld %%zmm28, %%zmm19, %%zmm19\n\t"
        "vpaddd  %%zmm24, %%zmm16, %%zmm16\n\t"
        "vpaddd  %%zmm25, %%zmm17, %%zmm17\n\t"
        "vpaddd  %%zmm26, %%zmm18, %%zmm18\n\t"
        "vpaddd  %%zmm27, %%zmm19, %%zmm19\n\t"
        "vpsrld  $24, %%zmm16, %%zmm16\n\t"
        "vpsrld  $24, %%zmm17, %%zmm17\n\t"
        "vpsrld  $24, %%zmm18, %%zmm18\n\t"
        "vpsrld  $24, %%zmm19, %%zmm19\n\t"
        "vpmovdb %%zmm16, 16384(%[yj])\n\t"
        "vpmovdb %%zmm17, 16400(%[yj])\n\t"
        "vpmovdb %%zmm18, 16416(%[yj])\n\t"
        "vpmovdb %%zmm19, 16432(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm20, %%zmm20\n\t"
        "vpmulld %%zmm28, %%zmm21, %%zmm21\n\t"
        "vpmulld %%zmm28, %%zmm22, %%zmm22\n\t"
        "vpmulld %%zmm28, %%zmm23, %%zmm23\n\t"
        "vpaddd  %%zmm24, %%zmm20, %%zmm20\n\t"
        "vpaddd  %%zmm25, %%zmm21, %%zmm21\n\t"
        "vpaddd  %%zmm26, %%zmm22, %%zmm22\n\t"
        "vpaddd  %%zmm27, %%zmm23, %%zmm23\n\t"
        "vpsrld  $24, %%zmm20, %%zmm20\n\t"
        "vpsrld  $24, %%zmm21, %%zmm21\n\t"
        "vpsrld  $24, %%zmm22, %%zmm22\n\t"
        "vpsrld  $24, %%zmm23, %%zmm23\n\t"
        "vpmovdb %%zmm20, 20480(%[yj])\n\t"
        "vpmovdb %%zmm21, 20496(%[yj])\n\t"
        "vpmovdb %%zmm22, 20512(%[yj])\n\t"
        "vpmovdb %%zmm23, 20528(%[yj])\n\t"
        : [a0] "+r"(a0), [a3] "+r"(a3), [w] "+r"(w_cur)
        : [wend] "r"(w_end), [s1] "r"(s1), [bj] "r"(bj), [yj] "r"(yj)
        : "eax", "cc", "memory",
          "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5","zmm6","zmm7",
          "zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14","zmm15",
          "zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23",
          "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30","zmm31"
    );
}

template<int depth>
VNNI_ISA __attribute__((noinline))
void tile_vnni_2x64(const int32_t* __restrict__ ap,
                    const int32_t* __restrict__ wp,
                    const uint32_t* __restrict__ bj,
                    int8_t* __restrict__ yj) {
    constexpr size_t s1 = size_t(depth);
    const int32_t* a0 = ap;
    const int32_t* w_cur = wp;
    const int32_t* w_end = wp + (depth / 4) * 64;

    asm volatile(
        "vpxord %%zmm0, %%zmm0, %%zmm0\n\t"
        "vpxord %%zmm1, %%zmm1, %%zmm1\n\t"
        "vpxord %%zmm2, %%zmm2, %%zmm2\n\t"
        "vpxord %%zmm3, %%zmm3, %%zmm3\n\t"
        "vpxord %%zmm4, %%zmm4, %%zmm4\n\t"
        "vpxord %%zmm5, %%zmm5, %%zmm5\n\t"
        "vpxord %%zmm6, %%zmm6, %%zmm6\n\t"
        "vpxord %%zmm7, %%zmm7, %%zmm7\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa32   0(%[w]), %%zmm24\n\t"
        "vmovdqa32  64(%[w]), %%zmm25\n\t"
        "vmovdqa32 128(%[w]), %%zmm26\n\t"
        "vmovdqa32 192(%[w]), %%zmm27\n\t"
        "vpbroadcastd (%[a0]),         %%zmm28\n\t"
        "vpbroadcastd (%[a0],%[s1],1), %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "vpdpbusd %%zmm26, %%zmm28, %%zmm2\n\t"
        "vpdpbusd %%zmm27, %%zmm28, %%zmm3\n\t"
        "add $4, %[a0]\n\t"
        "add $256, %[w]\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm5\n\t"
        "vpdpbusd %%zmm26, %%zmm29, %%zmm6\n\t"
        "vpdpbusd %%zmm27, %%zmm29, %%zmm7\n\t"
        "cmp %[wend], %[w]\n\t"
        "jne 1b\n\t"

        "mov $0x9E3779B1, %%eax\n\t"
        "vpbroadcastd %%eax, %%zmm28\n\t"
        "vmovdqu32   0(%[bj]), %%zmm24\n\t"
        "vmovdqu32  64(%[bj]), %%zmm25\n\t"
        "vmovdqu32 128(%[bj]), %%zmm26\n\t"
        "vmovdqu32 192(%[bj]), %%zmm27\n\t"

        "vpmulld %%zmm28, %%zmm0, %%zmm0\n\t"
        "vpmulld %%zmm28, %%zmm1, %%zmm1\n\t"
        "vpmulld %%zmm28, %%zmm2, %%zmm2\n\t"
        "vpmulld %%zmm28, %%zmm3, %%zmm3\n\t"
        "vpaddd  %%zmm24, %%zmm0, %%zmm0\n\t"
        "vpaddd  %%zmm25, %%zmm1, %%zmm1\n\t"
        "vpaddd  %%zmm26, %%zmm2, %%zmm2\n\t"
        "vpaddd  %%zmm27, %%zmm3, %%zmm3\n\t"
        "vpsrld  $24, %%zmm0, %%zmm0\n\t"
        "vpsrld  $24, %%zmm1, %%zmm1\n\t"
        "vpsrld  $24, %%zmm2, %%zmm2\n\t"
        "vpsrld  $24, %%zmm3, %%zmm3\n\t"
        "vpmovdb %%zmm0,  0(%[yj])\n\t"
        "vpmovdb %%zmm1, 16(%[yj])\n\t"
        "vpmovdb %%zmm2, 32(%[yj])\n\t"
        "vpmovdb %%zmm3, 48(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm4, %%zmm4\n\t"
        "vpmulld %%zmm28, %%zmm5, %%zmm5\n\t"
        "vpmulld %%zmm28, %%zmm6, %%zmm6\n\t"
        "vpmulld %%zmm28, %%zmm7, %%zmm7\n\t"
        "vpaddd  %%zmm24, %%zmm4, %%zmm4\n\t"
        "vpaddd  %%zmm25, %%zmm5, %%zmm5\n\t"
        "vpaddd  %%zmm26, %%zmm6, %%zmm6\n\t"
        "vpaddd  %%zmm27, %%zmm7, %%zmm7\n\t"
        "vpsrld  $24, %%zmm4, %%zmm4\n\t"
        "vpsrld  $24, %%zmm5, %%zmm5\n\t"
        "vpsrld  $24, %%zmm6, %%zmm6\n\t"
        "vpsrld  $24, %%zmm7, %%zmm7\n\t"
        "vpmovdb %%zmm4, 4096(%[yj])\n\t"
        "vpmovdb %%zmm5, 4112(%[yj])\n\t"
        "vpmovdb %%zmm6, 4128(%[yj])\n\t"
        "vpmovdb %%zmm7, 4144(%[yj])\n\t"
        : [a0] "+r"(a0), [w] "+r"(w_cur)
        : [wend] "r"(w_end), [s1] "r"(s1), [bj] "r"(bj), [yj] "r"(yj)
        : "eax", "cc", "memory",
          "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5","zmm6","zmm7",
          "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29"
    );
}

VNNI_ISA __attribute__((noinline))
void tile_vnni_6x32(const int32_t* __restrict__ ap,
                    const int32_t* __restrict__ wp,
                    const uint32_t* __restrict__ bj,
                    int8_t* __restrict__ yj) {
    constexpr size_t s1 = 4096;
    const int32_t* a0 = ap;
    const int32_t* a3 = ap + 3 * 1024;
    const int32_t* w_cur = wp;
    const int32_t* w_end = wp + 1024 * 32;

    asm volatile(
        "vpxord %%zmm0,  %%zmm0,  %%zmm0\n\t"
        "vpxord %%zmm1,  %%zmm1,  %%zmm1\n\t"
        "vpxord %%zmm2,  %%zmm2,  %%zmm2\n\t"
        "vpxord %%zmm3,  %%zmm3,  %%zmm3\n\t"
        "vpxord %%zmm4,  %%zmm4,  %%zmm4\n\t"
        "vpxord %%zmm5,  %%zmm5,  %%zmm5\n\t"
        "vpxord %%zmm6,  %%zmm6,  %%zmm6\n\t"
        "vpxord %%zmm7,  %%zmm7,  %%zmm7\n\t"
        "vpxord %%zmm8,  %%zmm8,  %%zmm8\n\t"
        "vpxord %%zmm9,  %%zmm9,  %%zmm9\n\t"
        "vpxord %%zmm10, %%zmm10, %%zmm10\n\t"
        "vpxord %%zmm11, %%zmm11, %%zmm11\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa32  0(%[w]), %%zmm24\n\t"
        "vmovdqa32 64(%[w]), %%zmm25\n\t"
        "vpbroadcastd (%[a0]),          %%zmm28\n\t"
        "vpbroadcastd (%[a0],%[s1],1),  %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "vpbroadcastd (%[a0],%[s1],2),  %%zmm30\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm2\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm3\n\t"
        "vpbroadcastd (%[a3]),          %%zmm31\n\t"
        "vpdpbusd %%zmm24, %%zmm30, %%zmm4\n\t"
        "vpdpbusd %%zmm25, %%zmm30, %%zmm5\n\t"
        "vpbroadcastd (%[a3],%[s1],1),  %%zmm28\n\t"
        "vpdpbusd %%zmm24, %%zmm31, %%zmm6\n\t"
        "vpdpbusd %%zmm25, %%zmm31, %%zmm7\n\t"
        "vpbroadcastd (%[a3],%[s1],2),  %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm8\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm9\n\t"
        "add $4, %[a0]\n\t"
        "add $4, %[a3]\n\t"
        "add $128, %[w]\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm10\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm11\n\t"
        "cmp %[wend], %[w]\n\t"
        "jne 1b\n\t"

        "mov $0x9E3779B1, %%eax\n\t"
        "vpbroadcastd %%eax, %%zmm28\n\t"
        "vmovdqu32  0(%[bj]), %%zmm24\n\t"
        "vmovdqu32 64(%[bj]), %%zmm25\n\t"

        "vpmulld %%zmm28, %%zmm0,  %%zmm0\n\t"
        "vpmulld %%zmm28, %%zmm1,  %%zmm1\n\t"
        "vpmulld %%zmm28, %%zmm2,  %%zmm2\n\t"
        "vpmulld %%zmm28, %%zmm3,  %%zmm3\n\t"
        "vpaddd  %%zmm24, %%zmm0,  %%zmm0\n\t"
        "vpaddd  %%zmm25, %%zmm1,  %%zmm1\n\t"
        "vpaddd  %%zmm24, %%zmm2,  %%zmm2\n\t"
        "vpaddd  %%zmm25, %%zmm3,  %%zmm3\n\t"
        "vpsrld  $24, %%zmm0,  %%zmm0\n\t"
        "vpsrld  $24, %%zmm1,  %%zmm1\n\t"
        "vpsrld  $24, %%zmm2,  %%zmm2\n\t"
        "vpsrld  $24, %%zmm3,  %%zmm3\n\t"
        "vpmovdb %%zmm0,  0(%[yj])\n\t"
        "vpmovdb %%zmm1, 16(%[yj])\n\t"
        "vpmovdb %%zmm2, 32(%[yj])\n\t"
        "vpmovdb %%zmm3, 48(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm4,  %%zmm4\n\t"
        "vpmulld %%zmm28, %%zmm5,  %%zmm5\n\t"
        "vpmulld %%zmm28, %%zmm6,  %%zmm6\n\t"
        "vpmulld %%zmm28, %%zmm7,  %%zmm7\n\t"
        "vpaddd  %%zmm24, %%zmm4,  %%zmm4\n\t"
        "vpaddd  %%zmm25, %%zmm5,  %%zmm5\n\t"
        "vpaddd  %%zmm24, %%zmm6,  %%zmm6\n\t"
        "vpaddd  %%zmm25, %%zmm7,  %%zmm7\n\t"
        "vpsrld  $24, %%zmm4,  %%zmm4\n\t"
        "vpsrld  $24, %%zmm5,  %%zmm5\n\t"
        "vpsrld  $24, %%zmm6,  %%zmm6\n\t"
        "vpsrld  $24, %%zmm7,  %%zmm7\n\t"
        "vpmovdb %%zmm4,  64(%[yj])\n\t"
        "vpmovdb %%zmm5,  80(%[yj])\n\t"
        "vpmovdb %%zmm6,  96(%[yj])\n\t"
        "vpmovdb %%zmm7, 112(%[yj])\n\t"

        "vpmulld %%zmm28, %%zmm8,  %%zmm8\n\t"
        "vpmulld %%zmm28, %%zmm9,  %%zmm9\n\t"
        "vpmulld %%zmm28, %%zmm10, %%zmm10\n\t"
        "vpmulld %%zmm28, %%zmm11, %%zmm11\n\t"
        "vpaddd  %%zmm24, %%zmm8,  %%zmm8\n\t"
        "vpaddd  %%zmm25, %%zmm9,  %%zmm9\n\t"
        "vpaddd  %%zmm24, %%zmm10, %%zmm10\n\t"
        "vpaddd  %%zmm25, %%zmm11, %%zmm11\n\t"
        "vpsrld  $24, %%zmm8,  %%zmm8\n\t"
        "vpsrld  $24, %%zmm9,  %%zmm9\n\t"
        "vpsrld  $24, %%zmm10, %%zmm10\n\t"
        "vpsrld  $24, %%zmm11, %%zmm11\n\t"
        "vpmovdb %%zmm8,  128(%[yj])\n\t"
        "vpmovdb %%zmm9,  144(%[yj])\n\t"
        "vpmovdb %%zmm10, 160(%[yj])\n\t"
        "vpmovdb %%zmm11, 176(%[yj])\n\t"
        : [a0] "+r"(a0), [a3] "+r"(a3), [w] "+r"(w_cur)
        : [wend] "r"(w_end), [s1] "r"(s1), [bj] "r"(bj), [yj] "r"(yj)
        : "eax", "cc", "memory",
          "zmm0","zmm1","zmm2","zmm3","zmm4","zmm5",
          "zmm6","zmm7","zmm8","zmm9","zmm10","zmm11",
          "zmm24","zmm25","zmm28","zmm29","zmm30","zmm31"
    );
}

VNNI_ISA __attribute__((noinline))
void tile_vnni_2x32(const int32_t* __restrict__ ap,
                    const int32_t* __restrict__ wp,
                    const uint32_t* __restrict__ bj,
                    int8_t* __restrict__ yj) {
    constexpr size_t s1 = 4096;
    const int32_t* a0 = ap;
    const int32_t* w_cur = wp;
    const int32_t* w_end = wp + 1024 * 32;

    asm volatile(
        "vpxord %%zmm0, %%zmm0, %%zmm0\n\t"
        "vpxord %%zmm1, %%zmm1, %%zmm1\n\t"
        "vpxord %%zmm2, %%zmm2, %%zmm2\n\t"
        "vpxord %%zmm3, %%zmm3, %%zmm3\n\t"
        ".p2align 4\n\t"
        "1:\n\t"
        "vmovdqa32  0(%[w]), %%zmm24\n\t"
        "vmovdqa32 64(%[w]), %%zmm25\n\t"
        "vpbroadcastd (%[a0]),         %%zmm28\n\t"
        "vpbroadcastd (%[a0],%[s1],1), %%zmm29\n\t"
        "vpdpbusd %%zmm24, %%zmm28, %%zmm0\n\t"
        "vpdpbusd %%zmm25, %%zmm28, %%zmm1\n\t"
        "add $4, %[a0]\n\t"
        "add $128, %[w]\n\t"
        "vpdpbusd %%zmm24, %%zmm29, %%zmm2\n\t"
        "vpdpbusd %%zmm25, %%zmm29, %%zmm3\n\t"
        "cmp %[wend], %[w]\n\t"
        "jne 1b\n\t"

        "mov $0x9E3779B1, %%eax\n\t"
        "vpbroadcastd %%eax, %%zmm28\n\t"
        "vmovdqu32  0(%[bj]), %%zmm24\n\t"
        "vmovdqu32 64(%[bj]), %%zmm25\n\t"

        "vpmulld %%zmm28, %%zmm0, %%zmm0\n\t"
        "vpmulld %%zmm28, %%zmm1, %%zmm1\n\t"
        "vpmulld %%zmm28, %%zmm2, %%zmm2\n\t"
        "vpmulld %%zmm28, %%zmm3, %%zmm3\n\t"
        "vpaddd  %%zmm24, %%zmm0, %%zmm0\n\t"
        "vpaddd  %%zmm25, %%zmm1, %%zmm1\n\t"
        "vpaddd  %%zmm24, %%zmm2, %%zmm2\n\t"
        "vpaddd  %%zmm25, %%zmm3, %%zmm3\n\t"
        "vpsrld  $24, %%zmm0, %%zmm0\n\t"
        "vpsrld  $24, %%zmm1, %%zmm1\n\t"
        "vpsrld  $24, %%zmm2, %%zmm2\n\t"
        "vpsrld  $24, %%zmm3, %%zmm3\n\t"
        "vpmovdb %%zmm0,  0(%[yj])\n\t"
        "vpmovdb %%zmm1, 16(%[yj])\n\t"
        "vpmovdb %%zmm2, 32(%[yj])\n\t"
        "vpmovdb %%zmm3, 48(%[yj])\n\t"
        : [a0] "+r"(a0), [w] "+r"(w_cur)
        : [wend] "r"(w_end), [s1] "r"(s1), [bj] "r"(bj), [yj] "r"(yj)
        : "eax", "cc", "memory",
          "zmm0","zmm1","zmm2","zmm3",
          "zmm24","zmm25","zmm28","zmm29"
    );
}

template<int depth, int cols, bool profile>
VNNI_ISA bool layer(Args& arg, int count, const int8_t* __restrict__ a,
                    const int8_t* __restrict__ w, const uint32_t* __restrict__ bias,
                    int8_t* __restrict__ y) {
    (void)profile;
    constexpr int k4_len = depth / 4;
    const int32_t* __restrict__ ap = reinterpret_cast<const int32_t*>(a);
    if constexpr (cols == 32) {
        if (closing.load() || !budget()) return false;
        const int32_t* __restrict__ wp = reinterpret_cast<const int32_t*>(w);
        int i = 0;
        for (; i + 6 <= count; i += 6)
            tile_vnni_6x32(ap + size_t(i) * k4_len, wp, bias, y + size_t(i) * 32);
        for (; i < count; i += 2)
            tile_vnni_2x32(ap + size_t(i) * k4_len, wp, bias, y + size_t(i) * 32);
        return true;
    }

    constexpr int n_panels = cols / 64;
    for (int p0 = 0; p0 < n_panels; ++p0) {
        if ((p0 & 1) == 0 && (closing.load() || !budget())) return false;
        const int jp = (depth == 4096 && arg.reverse) ? (n_panels - 1 - p0) : p0;
        const int next_jp = jp + ((depth == 4096 && arg.reverse) ? -1 : 1);
        const int32_t* __restrict__ wp = reinterpret_cast<const int32_t*>(w) + size_t(jp) * k4_len * 64;
        const char* pf_base = (depth == 4096 && plan.prefetch && unsigned(next_jp) < unsigned(n_panels))
            ? reinterpret_cast<const char*>(reinterpret_cast<const int32_t*>(w) + size_t(next_jp) * k4_len * 64)
            : nullptr;

        int i = 0, ti = 0;
        for (; i + 6 <= count; i += 6, ++ti) {
            if (pf_base)
                tile_vnni_6x64<depth, true>(ap + size_t(i) * k4_len, wp, pf_base + size_t(ti) * 256,
                                            bias + jp * 64, y + size_t(i) * cols + jp * 64);
            else
                tile_vnni_6x64<depth, false>(ap + size_t(i) * k4_len, wp, nullptr,
                                             bias + jp * 64, y + size_t(i) * cols + jp * 64);
        }
        for (; i < count; i += 2)
            tile_vnni_2x64<depth>(ap + size_t(i) * k4_len, wp,
                                  bias + jp * 64, y + size_t(i) * cols + jp * 64);
    }
    return true;
}
#undef VNNI_ISA
#endif
} // namespace vnni

template<int K,int N,bool profile=false>
bool layer(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* bias,int8_t* y) {
#if T8_NATIVE
    if (vnni_mode) return vnni::layer<K,N,profile>(arg,count,a,w,bias,y);
#endif
#if TPOW_AMX_REQ_AVX2
    return narrow::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#else
    return wide::dispatch<K,N,profile>(arg,count,a,w,bias,y);
#endif
}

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
#if T8_NATIVE
        if (vnni_mode) vnni::to_u8(x, 16 * int((n + 1) & ~1u) * 64);
#endif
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

Job claim(const Args&) {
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
bool bind(Args& arg) {
    cpu_set_t mask;
    CPU_ZERO(&mask);
    CPU_SET(arg.cpu,&mask);
    if (pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask)) return false;
    if (!vnni_mode && !permission()) return false;
    int pkg = topology(arg.cpu, "physical_package_id");
    int cid = topology(arg.cpu, "core_id");
    if (pkg >= 0 && cid >= 0) {
        arg.physical = (unsigned(pkg) << 16) | unsigned(cid);
        return true;
    }
    unsigned a,b,c,d;
    if ((__get_cpuid_count(0x1f,0,&a,&b,&c,&d) && b && ((c>>8)&255)==1) ||
        (__get_cpuid_count(0x0b,0,&a,&b,&c,&d) && b && ((c>>8)&255)==1)) {
        arg.physical = d >> (a & 31);
        return true;
    }
    if (vnni_mode) {
        arg.physical = unsigned(arg.cpu);
        return true;
    }
    return false;
}
#endif

#ifdef TPOW_AMX_BENCH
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
#if T8_NATIVE
    if (vnni_mode && mut_model) {
        vnni::pack_model_half(mut_model, current_sw, arg.id, unsigned(plan.workers));
        if (!synchronize(arg)) return nullptr;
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
    current_sw=tpow::seed_words(seed);
    inputs=tpow::make_prg_midstate(current_sw,tpow::STREAM_X);
    digest=tpow::make_digest_midstate(current_sw);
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
unsigned cpu_run(Model* weights,const uint8_t* seed,uint64_t end,unsigned n,uint64_t ns) {
    if (!n || n>max_units || n>end || n%grain) return 0;
    reset(seed,end,n,true);
    if (ns) deadline=wall_start+ns;
    launch(weights);
    return wait_pool();
}
} // namespace

bool is_vnni() {
#if T8_NATIVE
    return vnni_mode;
#else
    return false;
#endif
}

Model* alloc_vnni_model() {
#if T8_NATIVE && !defined(T8_FREESTANDING)
    void* p = nullptr;
    if (posix_memalign(&p, 2u * 1024u * 1024u, sizeof(Model)) != 0 || !p) return nullptr;
#ifdef MADV_HUGEPAGE
    (void)madvise(p, sizeof(Model), MADV_HUGEPAGE);
#endif
    __builtin_memset(p, 0, sizeof(Model));
    return static_cast<Model*>(p);
#else
    return nullptr;
#endif
}

void free_vnni_model(Model* m) {
#if T8_NATIVE && !defined(T8_FREESTANDING)
    free(m);
#else
    (void)m;
#endif
}

bool supported() {
#if T8_NATIVE
    unsigned a,b,c,d;
    if (!__get_cpuid(1,&a,&b,&c,&d) || !(c&bit_OSXSAVE) || !(c&bit_SSSE3)) return false;
    if (!__get_cpuid_count(7,0,&a,&b,&c,&d)) return false;
    sha_ni=(b&(1u<<29))!=0;
    if(!(b&(1u<<5))) return false;
    unsigned lo,hi;
    asm volatile("xgetbv" : "=a"(lo),"=d"(hi) : "c"(0));
#if TPOW_AMX_REQ_AVX2
    constexpr unsigned amx_zmm=0;
#else
    constexpr unsigned amx_zmm=(1u<<16)|(1u<<30)|(1u<<31);
#endif
    const unsigned amx_req=amx_zmm?0x600e6u:0x60006u;
    if ((b&amx_zmm)==amx_zmm && (d&0x03000000u)==0x03000000u && (lo&amx_req)==amx_req && permission()) {
        vnni_mode = false;
    } else {
        constexpr unsigned avx512_b = (1u<<16) | (1u<<30) | (1u<<31); // AVX512F | AVX512BW | AVX512VL
        constexpr unsigned avx512_vnni_c = (1u<<11);                  // AVX512_VNNI
        if ((b & avx512_b) == avx512_b && (c & avx512_vnni_c) == avx512_vnni_c && (lo & 0xe6u) == 0xe6u) {
            vnni_mode = true;
        } else {
            return false;
        }
    }
    cpu_set_t mask;
    if (sched_getaffinity(0,sizeof(mask),&mask)) return false;
    policy::Core cores[CPU_SETSIZE];
    int ids[max_threads], n=0;
    for (int i=0;i<CPU_SETSIZE;++i)
        if (CPU_ISSET(i,&mask)) cores[n++]={i,topology(i,"physical_package_id"),topology(i,"core_id")};
    int found=max_threads;
    while(found>=2 && !policy::select(cores,n,ids,found)) --found;
    if(found<threads) return false;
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
    const unsigned cap_lim = is_vnni() ? unsigned(vnni_max_units) : unsigned(max_units);
    reset(seed,end,policy::capacity(units, cap_lim),false);
}
void launch(Model* weights) {
    model=weights;
    mut_model=is_vnni() ? weights : nullptr;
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
    if (n-confirmed<=uint64_t(2)*batch+done+grid+2*plan.big*plan.batch*threads) approaching.store(true);
}
unsigned join() {
    closing.store(true);
    return wait_pool();
}
const uint8_t* suffix(unsigned n) { return results+(max_units-n)*16; }
bool check(Model* weights,const uint8_t* seed,const uint8_t* reference) {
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
unsigned run(Model* weights,const uint8_t* seed,uint64_t end,unsigned n,Mode m,uint64_t ns) {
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
bool is_vnni() { return false; }
Model* alloc_vnni_model() { return nullptr; }
void free_vnni_model(Model*) {}
bool check(Model*,const uint8_t*,const uint8_t*) { return false; }
void begin(const uint8_t*,uint64_t,uint64_t) {}
void launch(Model*) {}
unsigned completed() { return 0; }
void observe(uint64_t,uint64_t,unsigned,unsigned) {}
unsigned join() { return 0; }
const uint8_t* suffix(unsigned) { return nullptr; }
#ifdef TPOW_AMX_BENCH
int available() {return 0;}
bool configure(Plan) {return false;}
Profile profile() {return {};}
unsigned run(Model*,const uint8_t*,uint64_t,unsigned,Mode,uint64_t) {return 0;}
void prepare_panel(const Model*) {}
const int8_t* panel_output(int,unsigned) {return nullptr;}
#endif
}
#endif
