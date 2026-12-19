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
Model* mutable_model;
tpow::SeedWords cpu_seed;
bool do_cpu_pack;
bool vnni_mode;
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

inline void prg_block_host(const tpow::PrgMidstate& mid, uint64_t ctr, uint8_t* out) {
    if (sha_ni) {
        amx_sha::prg(mid, ctr, out);
        return;
    }
    uint32_t words[8];
    tpow::prg_block_mid(mid, ctr, words);
    for (auto& v : words) v = tpow::bswap32(v);
    __builtin_memcpy(out, words, 32);
}

bool pack_vnni_worker(Model* dst, const tpow::SeedWords& sw, unsigned worker_id, unsigned n_workers) {
    for (int l = 0; l < 6; ++l) {
        const unsigned in = in_width(l), out = out_width(l);
        const unsigned stripes = in / 32u, k64_blocks = in / 64u, n_panels = out / 32u;
        const auto mw = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        const auto mb = tpow::make_prg_midstate(sw, tpow::stream_b(l));
        uint32_t* dst_w = reinterpret_cast<uint32_t*>(dst->w + start(l));
        uint32_t* dst_b = dst->b + size_t(l) * width;
        for (unsigned p = worker_id; p < n_panels; p += n_workers) {
            if (closing.load() || stop.load()) return false;
            alignas(16) uint32_t braw[32];
            for (unsigned g = 0; g < 4; ++g) {
                prg_block_host(mb, uint64_t(p) * 4ull + g, reinterpret_cast<uint8_t*>(braw + g * 8));
            }
            for (unsigned lane = 0; lane < 32; ++lane) {
                const unsigned row = p * 32u + lane;
                const unsigned half = lane >> 4, l16 = lane & 15u;
                int32_t rsum = 0;
                for (unsigned k64 = 0; k64 < k64_blocks; ++k64) {
                    alignas(16) int8_t raw64[64];
                    const uint64_t c0 = uint64_t(row) * stripes + uint64_t(k64) * 2ull;
                    prg_block_host(mw, c0, reinterpret_cast<uint8_t*>(raw64));
                    prg_block_host(mw, c0 + 1ull, reinterpret_cast<uint8_t*>(raw64 + 32));
                    for (int i = 0; i < 64; ++i) rsum += int32_t(raw64[i]);
                    const uint32_t* w16 = reinterpret_cast<const uint32_t*>(raw64);
                    const size_t base_u32 = size_t(p) * (8u * in) + size_t(k64) * 512u + size_t(half) * 256u + l16;
                    for (unsigned q = 0; q < 16; ++q) dst_w[base_u32 + q * 16u] = w16[q];
                }
                const uint32_t b_adj = braw[lane] - uint32_t(128 * rsum);
                uint32_t b_mul = b_adj * tpow::Q_MUL;
                if (l < 5) b_mul += 0x80000000u;
                dst_b[row] = b_mul;
            }
        }
    }
    return true;
}

VNNI_ISA void xor80_inplace(uint8_t* ptr, size_t n_bytes) {
    const __m512i mask = _mm512_set1_epi8(char(0x80));
    for (size_t i = 0; i < n_bytes; i += 64) {
        __m512i v = _mm512_loadu_si512(ptr + i);
        _mm512_storeu_si512(ptr + i, _mm512_xor_si512(v, mask));
    }
}

template<int depth, int cols>
VNNI_ISA bool vnni_layer(int count, const uint8_t* a, const int8_t* w,
                         const uint32_t* bias, uint8_t* y) {
    const __m512i vqmul = _mm512_set1_epi32(int(tpow::Q_MUL));
    for (int j = 0; j < cols; j += 32) {
        if (closing.load() || stop.load()) return false;
        if ((j & 255) == 0 && !budget()) return false;
        const __m512i b0 = _mm512_loadu_si512(bias + j);
        const __m512i b1 = _mm512_loadu_si512(bias + j + 16);
        const uint8_t* wp_panel = reinterpret_cast<const uint8_t*>(w) + size_t(j) * depth;
        for (int i = 0; i < count; i += 8) {
            __m512i c0[8], c1[8];
            #pragma GCC unroll 8
            for (int r = 0; r < 8; ++r) {
                c0[r] = _mm512_setzero_si512();
                c1[r] = _mm512_setzero_si512();
            }
            const uint32_t* ar[8];
            #pragma GCC unroll 8
            for (int r = 0; r < 8; ++r) ar[r] = reinterpret_cast<const uint32_t*>(a + size_t(i + r) * depth);
            for (int k64 = 0; k64 < depth / 64; ++k64) {
                const uint8_t* w0 = wp_panel + size_t(k64) * 2048u;
                const uint8_t* w1 = w0 + 1024u;
                const int kbase = k64 * 16;
                #pragma GCC unroll 2
                for (int q = 0; q < 16; ++q) {
                    const __m512i bv0 = _mm512_load_si512(w0 + q * 64);
                    const __m512i bv1 = _mm512_load_si512(w1 + q * 64);
                    #pragma GCC unroll 8
                    for (int r = 0; r < 8; ++r) {
                        const __m512i av = _mm512_set1_epi32(int(ar[r][kbase + q]));
                        c0[r] = _mm512_dpbusd_epi32(c0[r], av, bv0);
                        c1[r] = _mm512_dpbusd_epi32(c1[r], av, bv1);
                    }
                }
            }
            #pragma GCC unroll 8
            for (int r = 0; r < 8; ++r) {
                const __m512i m0 = _mm512_add_epi32(_mm512_mullo_epi32(c0[r], vqmul), b0);
                const __m512i m1 = _mm512_add_epi32(_mm512_mullo_epi32(c1[r], vqmul), b1);
                const __m128i q0 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(m0, 24));
                const __m128i q1 = _mm512_cvtepi32_epi8(_mm512_srli_epi32(m1, 24));
                uint8_t* dst_r = y + size_t(i + r) * cols + j;
                _mm_storeu_si128(reinterpret_cast<__m128i*>(dst_r), q0);
                _mm_storeu_si128(reinterpret_cast<__m128i*>(dst_r + 16), q1);
            }
        }
    }
    return true;
}

bool calculate_vnni(Args& arg, uint64_t first, unsigned units, uint8_t* output) {
    auto& s = arg.batch;
    constexpr unsigned kChunk = 4u; // 64 rows -> 256 KiB active buffer (fits in Zen 4 1 MiB L2)
    uint8_t* b0 = reinterpret_cast<uint8_t*>(s.buf[0]);
    uint8_t* b1 = reinterpret_cast<uint8_t*>(s.buf[1]);
    for (unsigned off = 0; off < units; off += kChunk) {
        if (closing.load() || stop.load()) return false;
        const unsigned n = (units - off < kChunk) ? (units - off) : kChunk;
        const int count = int(n * 16u);
        for (unsigned i = 0; i < n * 32u; ++i) {
            prg_block_host(inputs, (first + off) * 32ull + i, b0 + size_t(i) * 32u);
        }
        xor80_inplace(b0, size_t(n) * 1024u);
        if (!vnni_layer<64, width>(count, b0, model->w, model->b, b1)) return false;
        uint8_t* cur = b1;
        uint8_t* nxt = b0;
        for (int l = 1; l <= 4; ++l) {
            if (!vnni_layer<width, width>(count, cur, model->w + start(l), model->b + size_t(l) * width, nxt))
                return false;
            uint8_t* tmp = cur; cur = nxt; nxt = tmp;
        }
        if (!vnni_layer<width, 32>(count, cur, model->w + start(5), model->b + 5u * width,
                                   reinterpret_cast<uint8_t*>(s.head))) return false;
        for (unsigned i = 0; i < n; ++i) {
            if (sha_ni) amx_sha::digest(digest, first + off + i, s.head + i * 128u, output + (off + i) * 16u);
            else tpow::unit_digest_512_mid(digest, first + off + i, s.head + i * 128u, output + (off + i) * 16u);
        }
    }
    return true;
}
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
        unsigned n = vnni_mode ? (approaching.load() ? 2u : 4u)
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
    if (do_cpu_pack) {
        if (!pack_vnni_worker(mutable_model, cpu_seed, arg.id, unsigned(plan.workers))) return nullptr;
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

bool uses_cpu_pack() { return vnni_mode; }

void begin(const uint8_t* seed,uint64_t end,uint64_t units) {
    reset(seed,end,policy::capacity(units),false);
}
void launch(const Model* weights) {
    do_cpu_pack = false;
    model=weights;
    for (active=0;active<plan.workers;++active)
        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
}
void launch_cpu(Model* weights, const uint8_t* seed) {
    do_cpu_pack = true;
    mutable_model = weights;
    model = weights;
    cpu_seed = tpow::seed_words(seed);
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
bool check_cpu(Model* weights,const uint8_t* seed,const uint8_t* reference) {
    const unsigned count = 16u;
    reset(seed, count, count, true);
    launch_cpu(weights, seed);
    return wait_pool() == count && __builtin_memcmp(suffix(count), reference, count * 16u) == 0;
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
bool uses_cpu_pack() { return false; }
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
