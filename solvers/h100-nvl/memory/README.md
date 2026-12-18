commit 7f54e64d6c0c2ce65c27b24eaa1ffed4c58ee05e
Author: yukon-autoresearch[bot] <300570855+yukon-autoresearch[bot]@users.noreply.github.com>
Date:   Fri Dec 18 00:45:50 2026 +0000

    Validate submission 4d8ce0ac-1d87-4061-9f0f-fb1df61350b3
    
    Co-authored-by: noahljungberg <151675781+noahljungberg@users.noreply.github.com>

diff --git a/solvers/h100-nvl/amx.cpp b/solvers/h100-nvl/amx.cpp
new file mode 100644
index 0000000..9ef0f87
--- /dev/null
+++ b/solvers/h100-nvl/amx.cpp
@@ -0,0 +1,644 @@
+#include "amx_policy.h"
+#include "tpow_device.cuh"
+
+#if defined(__linux__) && defined(__x86_64__) && !defined(T8_EMULATE) && \
+    ((defined(__GNUC__) && __GNUC__ >= 11) || (defined(__clang__) && __clang_major__ >= 15))
+#define T8_NATIVE 1
+#include <cpuid.h>
+#include <immintrin.h>
+#else
+#define T8_NATIVE 0
+#endif
+
+#if defined(T8_EMULATE) && defined(__ARM_FEATURE_DOTPROD)
+#include <arm_neon.h>
+#endif
+#if T8_NATIVE || defined(T8_EMULATE)
+#ifndef T8_FREESTANDING
+#include <pthread.h>
+#include <stdio.h>
+#include <time.h>
+#include <unistd.h>
+#if T8_NATIVE
+#include <sched.h>
+#include <sys/syscall.h>
+#if defined(TPOW_AMX_BENCH) && defined(TPOW_PERF)
+#include <linux/perf_event.h>
+#endif
+#endif
+#endif
+
+#if T8_NATIVE
+// SHA extensions compute the same SHA-256 words as the scalar helpers.
+// Include only in the x86 host translation unit, after tpow_device.cuh.
+namespace amx_sha {
+
+#define AMX_HASH __attribute__((target("sha,ssse3")))
+
+struct State {
+    __m128i abef, cdgh;
+};
+
+AMX_HASH inline State initial() {
+    return {_mm_setr_epi32(0x9b05688cu, 0x510e527fu, 0xbb67ae85u, 0x6a09e667u),
+            _mm_setr_epi32(0x5be0cd19u, 0x1f83d9abu, 0xa54ff53au, 0x3c6ef372u)};
+}
+
+AMX_HASH inline __m128i byteswap(__m128i a) {
+    return _mm_shuffle_epi8(a, _mm_setr_epi8(3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12));
+}
+
+// Each input register holds four consecutive big-endian SHA words.
+AMX_HASH inline void block(State& s, __m128i a, __m128i b, __m128i c, __m128i d) {
+    alignas(16) static constexpr uint32_t constants[64] = TPOW_SHA256_K;
+    __m128i w[4] = {a, b, c, d};
+    __m128i abef = s.abef, cdgh = s.cdgh;
+    #pragma GCC unroll 16
+    for (int t = 0; t < 16; ++t) {
+        const int i = t & 3;
+        if (t >= 4) {
+            __m128i x = _mm_sha256msg1_epu32(w[i], w[(i+1)&3]);
+            x = _mm_add_epi32(x, _mm_alignr_epi8(w[(i+3)&3], w[(i+2)&3], 4));
+            w[i] = _mm_sha256msg2_epu32(x, w[(i+3)&3]);
+        }
+        const auto k = _mm_load_si128(reinterpret_cast<const __m128i*>(constants + 4 * t));
+        const auto wk = _mm_add_epi32(w[i], k);
+        cdgh = _mm_sha256rnds2_epu32(cdgh, abef, wk);
+        abef = _mm_sha256rnds2_epu32(abef, cdgh, _mm_srli_si128(wk, 8));
+    }
+    s.abef = _mm_add_epi32(s.abef, abef);
+    s.cdgh = _mm_add_epi32(s.cdgh, cdgh);
+}
+
+AMX_HASH inline __m128i load(const uint32_t* p) {
+    return _mm_loadu_si128(reinterpret_cast<const __m128i*>(p));
+}
+
+AMX_HASH inline void write16(uint8_t* out, __m128i words) {
+    // Registers contain D,C,B,A (or H,G,F,E), least-significant lane first.
+    _mm_storeu_si128(reinterpret_cast<__m128i*>(out),
+                     _mm_shuffle_epi8(words, _mm_setr_epi8(15,14,13,12,11,10,9,8,7,6,5,4,3,2,1,0)));
+}
+
+AMX_HASH inline void prg(const tpow::PrgMidstate& prefix, uint64_t ctr, uint8_t* out) {
+    State s = initial();
+    block(s, load(prefix.w), load(prefix.w + 4),
+          _mm_setr_epi32(prefix.w[8], prefix.w[9], prefix.w[10], tpow::bswap32(uint32_t(ctr))),
+          _mm_setr_epi32(tpow::bswap32(uint32_t(ctr >> 32)), 0x80000000u, 0, 52 * 8));
+    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
+    write16(out + 16, _mm_unpacklo_epi64(s.cdgh, s.abef));
+}
+
+AMX_HASH inline void digest(const tpow::DigestMidstate& prefix, uint64_t unit,
+                            const uint32_t* y, uint8_t* out) {
+    State s = initial();
+    block(s, load(prefix.w), load(prefix.w + 4),
+          _mm_setr_epi32(prefix.w[8], prefix.w[9], tpow::bswap32(uint32_t(unit)),
+                         tpow::bswap32(uint32_t(unit >> 32))),
+          byteswap(load(y)));
+    y += 4;
+    for (int i = 0; i < 7; ++i, y += 16)
+        block(s, byteswap(load(y)), byteswap(load(y + 4)), byteswap(load(y + 8)), byteswap(load(y + 12)));
+    block(s, byteswap(load(y)), byteswap(load(y + 4)), byteswap(load(y + 8)),
+          _mm_setr_epi32(0x80000000u, 0, 0, 560 * 8));
+    write16(out, _mm_unpackhi_epi64(s.cdgh, s.abef));
+}
+
+#undef AMX_HASH
+} // namespace amx_sha
+
+#endif
+namespace amx {
+namespace {
+constexpr unsigned grain=policy::grain;
+#ifdef TPOW_AMX_BENCH
+Plan plan=defaults;
+constexpr unsigned max_job=24, max_batch=8;
+constexpr int max_threads=threads;
+Mode mode=Mode::exact;
+int allowed=0;
+#else
+constexpr Plan plan=defaults;
+constexpr unsigned max_job=(defaults.big+1)&~1u, max_batch=defaults.batch;
+constexpr int max_threads=threads;
+struct Profile { uint64_t part[5]; };
+#endif
+template<bool active> inline uint64_t tick() {
+    if constexpr(!active) return 0;
+#if T8_NATIVE
+    unsigned a,d;
+    asm volatile("lfence; rdtsc; lfence" : "=a"(a),"=d"(d) :: "memory");
+    return uint64_t(d)<<32|a;
+#else
+    timespec t{}; clock_gettime(CLOCK_MONOTONIC,&t);
+    return uint64_t(t.tv_sec)*1000000000ull+t.tv_nsec;
+#endif
+}
+constexpr int rows=16*max_job;
+
+// All shared state accessed by multiple workers uses acquire/release.
+// Use the compiler primitives so the worker also builds freestanding.
+template<class T> struct Atomic {
+    T x{};
+    T load() const { return __atomic_load_n(&x,__ATOMIC_ACQUIRE); }
+    void store(T v) { __atomic_store_n(&x,v,__ATOMIC_RELEASE); }
+    bool claim(T& expected,T value) {
+        return __atomic_compare_exchange_n(&x,&expected,value,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE);
+    }
+};
+struct alignas(64) Scratch {
+    int8_t buf[max_batch+1][rows*width];
+    uint32_t head[max_job * 128];
+    int32_t sums[2][32*32];
+};
+struct alignas(64) Args {
+    bool reverse;
+    int cpu;
+    unsigned id, physical;
+    Atomic<unsigned> phase;
+    uint64_t cost;
+    Profile stats;
+    Scratch batch;
+};
+struct Job { unsigned delta,count; };
+Args args[max_threads];
+pthread_t pool[max_threads];
+int active;
+const Model* model;
+tpow::PrgMidstate inputs;
+tpow::DigestMidstate digest;
+uint64_t end_unit, wall_start, cpu_start, deadline;
+unsigned capacity;
+bool unlimited;
+alignas(64) Atomic<bool> stop, closing, approaching;
+alignas(64) Atomic<unsigned> next;
+Atomic<unsigned> ready[max_units / grain];
+alignas(64) uint8_t results[max_units*16];
+
+
+uint64_t now(clockid_t id) {
+    timespec ts{};
+    if (clock_gettime(id,&ts)) return 0;
+    return uint64_t(ts.tv_sec)*1000000000ull+uint64_t(ts.tv_nsec);
+}
+bool cancel() { stop.store(true); return false; }
+
+bool budget() {
+    while (!stop.load()) {
+        const uint64_t wall=now(CLOCK_MONOTONIC);
+        if (deadline && wall>=deadline) return cancel();
+        if (unlimited) return true;
+        int delay=policy::pause_ns(wall_start,cpu_start,wall,now(CLOCK_PROCESS_CPUTIME_ID));
+        if (delay<0) return cancel();
+        if (!delay) return true;
+        if (closing.load()) return false;
+        const timespec ts={0,delay};
+        if (nanosleep(&ts,nullptr)!=0) return cancel();
+    }
+    return false;
+}
+
+bool synchronize(Args& arg) {
+    // One writer per monotone phase counter. Reaching generation g+1
+    // requires observing every worker at g. Acquire of any later value
+    // still sees that worker's writes before g. No wrap in max_units.
+    const unsigned phase=arg.phase.load()+1;
+    arg.phase.store(phase);
+    for(int i=0;i<plan.workers;++i) {
+        auto& peer=args[i];
+        unsigned spins=0;
+        while (peer.phase.load()<phase) {
+            if (stop.load()) return false;
+#if T8_NATIVE
+            _mm_pause();
+#endif
+            if (++spins==65536) {
+                spins=0;
+                if (!budget()) return false;
+            }
+        }
+    }
+    return !stop.load();
+}
+
+#if T8_NATIVE
+bool sha_ni;
+struct alignas(64) TileConfig {
+    uint8_t palette=1, start=0, reserved[14]={};
+    uint16_t cols[16]={64,64,64,64,64,64,64,64};
+    uint8_t height[16]={16,16,16,16,16,16,16,16};
+};
+static_assert(sizeof(TileConfig)==64);
+alignas(64) constexpr TileConfig config{};
+#else
+inline void emulated_dot(const int8_t* a,const int8_t* b,int blocks,int32_t* sums) {
+    constexpr bool reset=true;
+#if defined(__ARM_FEATURE_DOTPROD)
+    // Each 4-byte VNNI group is a lane. Emulate the four AMX
+    // accumulator tiles with independent 4-row by 16-column NEON dots.
+    for (int r=0;r<32;r+=4) for (int j=0;j<32;j+=16) {
+        int32x4_t d[4][4];
+        #pragma GCC unroll 4
+        for(int i=0;i<4;++i) {
+            #pragma GCC unroll 4
+            for(int l=0;l<4;++l)
+                d[i][l]=reset ? vdupq_n_s32(0) : vld1q_s32(sums+(r+i)*32+j+4*l);
+        }
+        for(int k=0;k<blocks;++k) for(int q=0;q<4;++q) {
+            auto* x=a+k*2048+r*64+16*q;
+            auto* w=b+k*2048+(j/16)*1024+256*q;
+            int8x16_t z[4]={vld1q_s8(x),vld1q_s8(x+64),vld1q_s8(x+128),vld1q_s8(x+192)};
+            #pragma GCC unroll 4
+            for(int t=0;t<4;++t) {
+                #pragma GCC unroll 4
+                for(int l=0;l<4;++l) {
+                    auto y=vld1q_s8(w+64*t+16*l);
+                    #pragma GCC unroll 4
+                    for(int i=0;i<4;++i) {
+                        // Lane intrinsics require immediate arguments.
+                        switch(t) {
+#define DOT_LANE(L) case L: d[i][l]=vdotq_laneq_s32(d[i][l],y,z[i],L); break
+                            DOT_LANE(0); DOT_LANE(1); DOT_LANE(2); DOT_LANE(3);
+#undef DOT_LANE
+                        }
+                    }
+                }
+            }
+        }
+        for(int i=0;i<4;++i) for(int l=0;l<4;++l)
+            vst1q_s32(sums+(r+i)*32+j+4*l,d[i][l]);
+    }
+#else
+    if (reset) __builtin_memset(sums,0,4096);
+    for (int k=0;k<blocks;++k,a+=2048,b+=2048)
+        for (int r=0;r<32;++r) for (int j=0;j<32;++j) {
+            const int8_t* x=a+r*64;
+            const int8_t* w=b+j/16*1024+j%16*4;
+            int z=0;
+            for (int q=0;q<16;++q) for (int p=0;p<4;++p) z+=x[q*4+p]*w[q*64+p];
+            sums[r*32+j]+=z;
+        }
+#endif
+}
+#endif
+struct Pending {const int32_t* sums;const uint32_t* bias;int8_t* dst;};
+#if TPOW_AMX_REQ_AVX2
+#define T11_ENGINE narrow
+#define T11_AVX2 1
+#if T8_NATIVE
+#define T11_ISA __attribute__((target("amx-int8,amx-tile,avx2")))
+#else
+#define T11_ISA
+#endif
+#include "engine.cuh"
+#endif
+#if !TPOW_AMX_REQ_AVX2
+#define T11_ENGINE wide
+#define T11_AVX2 0
+#if T8_NATIVE
+#define T11_ISA __attribute__((target("amx-int8,amx-tile,avx512f,avx512bw,avx512vl")))
+#else
+#define T11_ISA
+#endif
+#include "engine.cuh"
+#endif
+template<int K,int N,bool profile=false>
+bool layer(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* bias,int8_t* y) {
+#if TPOW_AMX_REQ_AVX2
+    return narrow::dispatch<K,N,profile>(arg,count,a,w,bias,y);
+#else
+    return wide::dispatch<K,N,profile>(arg,count,a,w,bias,y);
+#endif
+}
+// One worker owns one suffix interval and its B+1 independent slots.
+// Input PRG bytes occupy the free slot only during L0. Odd-sized claims
+// receive a zero-padded 16-row half tile, with no extra counter or digest.
+template<bool profile>
+bool calculate(Args& arg,uint64_t first,unsigned units,uint8_t* output) {
+    auto& s=arg.batch;
+    unsigned chunks=(units+plan.big-1)/plan.big;
+    policy::Slots slots(chunks);
+    unsigned size[8];
+    arg.reverse=false;
+    for (unsigned b=0;b<chunks;++b) {
+        unsigned offset=b*plan.big, n=units-offset;
+        if (n>plan.big) n=plan.big;
+        size[b]=n;
+        auto t=tick<profile>();
+        auto* x=s.buf[slots.spare];
+        for (unsigned i=0;i<n*32;++i) {
+            uint64_t ctr=(first+offset)*32+i;
+#if T8_NATIVE
+            if (sha_ni) {
+                amx_sha::prg(inputs,ctr,reinterpret_cast<uint8_t*>(x)+32*i);
+                continue;
+            }
+#endif
+            uint32_t words[8];
+            tpow::prg_block_mid(inputs,ctr,words);
+            for (auto& v:words) v=tpow::bswap32(v);
+            __builtin_memcpy(x+32*i,words,32);
+        }
+        if (n&1) __builtin_memset(x+n*1024,0,1024);
+        if constexpr(profile) arg.stats.part[0]+=tick<true>()-t;
+        if (!layer<64,width,profile>(arg,16*int((n+1)&~1u),x,model->w,model->b,s.buf[b])) return false;
+    }
+    for (int l=1;l<=4;++l) for (unsigned b=0;b<chunks;++b) {
+        arg.reverse=plan.serp && (b&1);
+        int count=int((size[b]+1)&~1u)*16;
+        if (!layer<width,width,profile>(arg,count,s.buf[slots.live[b]],model->w+start(l),
+                                        model->b+l*width,s.buf[slots.spare])) return false;
+        slots.publish(b);
+    }
+    arg.reverse=false;
+    for (unsigned b=0;b<chunks;++b) {
+        int count=int((size[b]+1)&~1u)*16;
+        if (!layer<width,32,profile>(arg,count,s.buf[slots.live[b]],model->w+start(5),
+                                  model->b+5*width,reinterpret_cast<int8_t*>(s.head))) return false;
+        auto t=tick<profile>();
+        for (unsigned i=0;i<size[b];++i) {
+            unsigned off=b*plan.big+i;
+#if T8_NATIVE
+            if (sha_ni) amx_sha::digest(digest,first+off,s.head+i*128,output+off*16);
+            else
+#endif
+                tpow::unit_digest_512_mid(digest,first+off,s.head+i*128,output+off*16);
+        }
+        if constexpr(profile) arg.stats.part[4]+=tick<true>()-t;
+    }
+    return true;
+}
+
+Job claim(const Args& arg) {
+    unsigned before=next.load();
+    while (before<capacity && !closing.load() && budget()) {
+        unsigned n=plan.big*(approaching.load() ? 1 : plan.batch);
+        if (n>capacity-before) n=capacity-before;
+        if (!n) break;
+        if (next.claim(before,before+n)) return {before+n,n};
+    }
+    return {};
+}
+
+void consume(Args& arg) {
+    while (!stop.load()) {
+        auto job=claim(arg);
+        if (!job.count) break;
+        auto* dst=results+(max_units-job.delta)*16;
+#ifdef TPOW_AMX_BENCH
+        if(mode==Mode::profile) {
+            if(!calculate<true>(arg,end_unit-job.delta,job.count,dst)) break;
+        } else
+#endif
+        if(!calculate<false>(arg,end_unit-job.delta,job.count,dst)) break;
+        ready[(job.delta-job.count)/grain].store(job.count);
+    }
+}
+
+#if T8_NATIVE
+bool permission() { return syscall(SYS_arch_prctl,0x1023ul,18ul)==0; }
+int topology(int cpu,const char* key) {
+    char path[128];
+    snprintf(path,sizeof(path),"/sys/devices/system/cpu/cpu%d/topology/%s",cpu,key);
+    FILE* f=fopen(path,"r");
+    if (!f) return -1;
+    int value=-1;
+    if (fscanf(f,"%d",&value)!=1) value=-1;
+    fclose(f);
+    return value;
+}
+bool bind(Args& arg) {
+    cpu_set_t mask;
+    CPU_ZERO(&mask);
+    CPU_SET(arg.cpu,&mask);
+    if (pthread_setaffinity_np(pthread_self(),sizeof(mask),&mask) || !permission()) return false;
+    unsigned a,b,c,d;
+    if ((!__get_cpuid_count(0x1f,0,&a,&b,&c,&d) || !b) &&
+        (!__get_cpuid_count(0x0b,0,&a,&b,&c,&d) || !b)) return false;
+    if (((c>>8)&255)!=1) return false;
+    arg.physical=d>>(a&31);
+    return true;
+}
+#endif
+
+#ifdef TPOW_AMX_BENCH
+// This is a standalone, per-thread counter. The solver never calls perf.
+int open_cycles() {
+#if T8_NATIVE && defined(TPOW_PERF)
+    perf_event_attr attr{};
+    attr.type=PERF_TYPE_HARDWARE;
+    attr.size=sizeof(attr);
+    attr.config=PERF_COUNT_HW_CPU_CYCLES;
+    attr.exclude_kernel=1;attr.exclude_hv=1;
+    attr.pinned=1;
+    return int(syscall(SYS_perf_event_open,&attr,0,-1,-1,0));
+#else
+    return -1;
+#endif
+}
+#endif
+
+void* worker(void* p) {
+    auto& arg=*static_cast<Args*>(p);
+#if T8_NATIVE
+    if (!bind(arg)) { cancel(); return nullptr; }
+#else
+    arg.physical=arg.id;
+#endif
+    if (!synchronize(arg)) return nullptr;
+    for (int i=0;i<plan.workers;++i)
+        if (&args[i]!=&arg && args[i].physical==arg.physical) { cancel(); return nullptr; }
+#ifdef TPOW_AMX_BENCH
+    if(mode==Mode::panel) {
+        policy::Slots slots(plan.batch);
+        for (unsigned b=0;b<plan.batch;++b) {
+            arg.reverse=plan.serp && (b&1);
+            if (!layer<width,width>(arg,16*int((plan.big+1)&~1u),arg.batch.buf[b],
+                model->w+start(1),model->b+width,arg.batch.buf[slots.spare])) {
+                cancel();
+                break;
+            }
+            slots.publish(b);
+        }
+        return nullptr;
+    }
+    if(mode==Mode::profile || mode==Mode::counters) {
+        int fd=mode==Mode::counters?open_cycles():-1;
+        auto cpu=now(CLOCK_THREAD_CPUTIME_ID),start=tick<true>();
+        consume(arg);
+        arg.stats.total=tick<true>()-start;
+        arg.stats.thread_ns=now(CLOCK_THREAD_CPUTIME_ID)-cpu;
+        if(fd>=0) {
+            if(read(fd,&arg.stats.cycles,8)!=8) arg.stats.cycles=0;
+            close(fd);
+        }
+        return nullptr;
+    }
+#endif
+    consume(arg);
+    return nullptr;
+}
+
+void reset(const uint8_t* seed,uint64_t end,unsigned cap,bool cpuOnly) {
+    cpu_start=now(CLOCK_PROCESS_CPUTIME_ID);
+    wall_start=now(CLOCK_MONOTONIC);
+    capacity=cpu_start && wall_start ? cap : 0;
+    end_unit=end;
+    unlimited=cpuOnly;
+    deadline=0;
+    auto sw=tpow::seed_words(seed);
+    inputs=tpow::make_prg_midstate(sw,tpow::STREAM_X);
+    digest=tpow::make_digest_midstate(sw);
+    next.store(0); stop.store(false); closing.store(false); approaching.store(false);
+    for (unsigned i=0;i<capacity/grain;++i) ready[i].store(0);
+    for (int i=0;i<plan.workers;++i) {
+        args[i].id=i;
+        args[i].phase.store(0);
+#ifdef TPOW_AMX_BENCH
+        args[i].stats={};
+#endif
+    }
+}
+unsigned wait_pool() {
+    for (int i=0;i<active;++i) pthread_join(pool[i],nullptr);
+    active=0;
+    return completed();
+}
+unsigned cpu_run(const Model* weights,const uint8_t* seed,uint64_t end,unsigned n,uint64_t ns) {
+    if (!n || n>max_units || n>end || n%grain) return 0;
+    reset(seed,end,n,true);
+    if (ns) deadline=wall_start+ns;
+    launch(weights);
+    return wait_pool();
+}
+} // namespace
+
+bool supported() {
+#if T8_NATIVE
+    unsigned a,b,c,d;
+    if (!__get_cpuid(1,&a,&b,&c,&d) || !(c&bit_OSXSAVE) || !(c&bit_SSSE3)) return false;
+    if (!__get_cpuid_count(7,0,&a,&b,&c,&d)) return false;
+    sha_ni=(b&(1u<<29))!=0;
+    if(!(b&(1u<<5))) return false;
+#if TPOW_AMX_REQ_AVX2
+    constexpr unsigned zmm=0;
+#else
+    constexpr unsigned zmm=(1u<<16)|(1u<<30)|(1u<<31);
+#endif
+    if ((b&zmm)!=zmm || (d&0x03000000u)!=0x03000000u || !permission()) return false;
+    unsigned lo,hi;
+    asm volatile("xgetbv" : "=a"(lo),"=d"(hi) : "c"(0));
+    const unsigned required=zmm?0x600e6u:0x60006u;
+    if ((lo&required)!=required) return false;
+    cpu_set_t mask;
+    if (sched_getaffinity(0,sizeof(mask),&mask)) return false;
+    policy::Core cores[CPU_SETSIZE];
+    int ids[max_threads], n=0;
+    for (int i=0;i<CPU_SETSIZE;++i)
+        if (CPU_ISSET(i,&mask)) cores[n++]={i,topology(i,"physical_package_id"),topology(i,"core_id")};
+    int found=max_threads;
+    while(found>=2 && !policy::select(cores,n,ids,found)) --found;
+    if(found<threads) return false;
+    for (int i=0;i<found;++i) args[i].cpu=ids[i];
+#ifdef TPOW_AMX_BENCH
+    allowed=found;
+#endif
+#elif defined(TPOW_AMX_BENCH)
+    allowed=max_threads;
+#endif
+    return true;
+}
+
+void begin(const uint8_t* seed,uint64_t end,uint64_t units) {
+    reset(seed,end,policy::capacity(units),false);
+}
+void launch(const Model* weights) {
+    model=weights;
+    for (active=0;active<plan.workers;++active)
+        if (pthread_create(&pool[active],nullptr,worker,&args[active])) { cancel(); break; }
+}
+unsigned completed() {
+    unsigned n=0;
+    while (n<capacity) {
+        unsigned size=ready[n/grain].load();
+        if (!size) break;
+        n+=size;
+    }
+    return n;
+}
+void observe(uint64_t n,uint64_t confirmed,unsigned batch,unsigned grid) {
+    if (stop.load()) return;
+    uint64_t nowWall=now(CLOCK_MONOTONIC);
+    if (nowWall<wall_start || confirmed>n) { cancel(); return; }
+    unsigned done=completed();
+    // Two full GPU batches remain queued or about to be queued at
+    // the penultimate observation. Use small claims for the drain.
+    if (n-confirmed<=uint64_t(2)*batch+done+grid+2*plan.big*plan.batch*threads) approaching.store(true);
+}
+unsigned join() {
+    closing.store(true);
+    return wait_pool();
+}
+const uint8_t* suffix(unsigned n) { return results+(max_units-n)*16; }
+bool check(const Model* weights,const uint8_t* seed,const uint8_t* reference) {
+    const unsigned count=plan.big*plan.batch*plan.workers+grain;
+    return cpu_run(weights,seed,count,count,0)==count &&
+           __builtin_memcmp(suffix(count),reference,count*16)==0;
+}
+#ifdef TPOW_AMX_BENCH
+int available() { return allowed; }
+bool configure(Plan p) {
+    if (active || !p.valid() || p.workers>allowed) return false;
+    plan=p;
+    return true;
+}
+Profile profile() {
+    Profile q{};
+    bool valid=true;
+    for(int i=0;i<plan.workers;++i) {
+        auto& r=args[i].stats;
+        q.total+=r.total; q.cycles+=r.cycles; q.thread_ns+=r.thread_ns;
+        valid=valid && r.cycles!=0;
+        for(int j=0;j<5;++j) q.part[j]+=r.part[j];
+    }
+    if(!valid) q.cycles=0;
+    return q;
+}
+unsigned run(const Model* weights,const uint8_t* seed,uint64_t end,unsigned n,Mode m,uint64_t ns) {
+    mode=m;
+    if(m==Mode::exact || m==Mode::profile || m==Mode::counters) return cpu_run(weights,seed,end,n,0);
+    reset(seed,end,max_units,m==Mode::panel);
+    if(m==Mode::timed) {
+        deadline=wall_start+ns;
+    }
+    launch(weights);
+    const unsigned done=wait_pool();
+    return m==Mode::panel ? (stop.load()?0:plan.big*plan.batch*plan.workers) : done;
+}
+void prepare_panel(const Model* weights) {
+    for(int i=0;i<plan.workers;++i) for(unsigned b=0;b<plan.batch;++b)
+        __builtin_memcpy(args[i].batch.buf[b],weights->w+start(2)+i*rows*width,rows*width);
+}
+const int8_t* panel_output(int i,unsigned b) { return args[i].batch.buf[b ? b-1 : plan.batch]; }
+#endif
+} // namespace amx
+#else
+namespace amx {
+bool supported() { return false; }
+bool check(const Model*,const uint8_t*,const uint8_t*) { return false; }
+void begin(const uint8_t*,uint64_t,uint64_t) {}
+void launch(const Model*) {}
+unsigned completed() { return 0; }
+void observe(uint64_t,uint64_t,unsigned,unsigned) {}
+unsigned join() { return 0; }
+const uint8_t* suffix(unsigned) { return nullptr; }
+#ifdef TPOW_AMX_BENCH
+int available() {return 0;}
+bool configure(Plan) {return false;}
+Profile profile() {return {};}
+unsigned run(const Model*,const uint8_t*,uint64_t,unsigned,Mode,uint64_t) {return 0;}
+void prepare_panel(const Model*) {}
+const int8_t* panel_output(int,unsigned) {return nullptr;}
+#endif
+}
+#endif
diff --git a/solvers/h100-nvl/amx.h b/solvers/h100-nvl/amx.h
new file mode 100644
index 0000000..cc80aa1
--- /dev/null
+++ b/solvers/h100-nvl/amx.h
@@ -0,0 +1,96 @@
+#define TPOW_AMX_BATCH 2
+#define TPOW_AMX_CHUNK 16
+#define TPOW_AMX_STREAM_A 1
+#define TPOW_AMX_STREAM_B 1
+#define TPOW_AMX_SERP_J 1
+#pragma once
+
+#include <stdint.h>
+
+// The optional wirepair adapter uses pre-scaled canonical biases.
+#define TPOW_AMX11 1
+#ifndef TPOW_AMX_OVERLAP_REQ
+#define TPOW_AMX_OVERLAP_REQ 1
+#endif
+#ifndef TPOW_AMX_REQ_AVX2
+#define TPOW_AMX_REQ_AVX2 1
+#endif
+#ifndef TPOW_AMX_STREAM_A
+#define TPOW_AMX_STREAM_A 1
+#endif
+#ifndef TPOW_AMX_STREAM_B
+#define TPOW_AMX_STREAM_B 1
+#endif
+#ifndef TPOW_AMX_CHUNK
+#define TPOW_AMX_CHUNK 16
+#endif
+#ifndef TPOW_AMX_THREADS
+#define TPOW_AMX_THREADS 2
+#endif
+#ifndef TPOW_AMX_W_PREFETCH
+#define TPOW_AMX_W_PREFETCH 1
+#endif
+#ifndef TPOW_AMX_INNER
+#define TPOW_AMX_INNER 0
+#endif
+#ifndef TPOW_AMX_BATCH
+#define TPOW_AMX_BATCH 4
+#endif
+#ifndef TPOW_AMX_SERP_J
+#define TPOW_AMX_SERP_J 0
+#endif
+namespace amx {
+constexpr unsigned drain=1;
+constexpr int threads=TPOW_AMX_THREADS, target=177;
+struct Plan {
+    unsigned big=TPOW_AMX_CHUNK;
+    int workers=threads;
+    bool overlap=TPOW_AMX_OVERLAP_REQ, avx2=TPOW_AMX_REQ_AVX2;
+    bool stream_a=TPOW_AMX_STREAM_A,stream_b=TPOW_AMX_STREAM_B;
+    bool prefetch=TPOW_AMX_W_PREFETCH,inner_j=TPOW_AMX_INNER;
+    unsigned batch=TPOW_AMX_BATCH;
+    bool serp=TPOW_AMX_SERP_J;
+    constexpr bool valid() const {
+        return big>=12 && big<=24 && batch>=1 && batch<=8 && avx2==bool(TPOW_AMX_REQ_AVX2) && workers==2;
+    }
+};
+constexpr Plan defaults{};
+static_assert(defaults.valid());
+constexpr int width = 4096;
+constexpr int max_units = 65536;
+constexpr int weights = width * (64 + 4 * width + 32);
+constexpr int biases = 5 * width + 32;
+
+// TDPBSSD needs four consecutive K bytes per output channel. Each
+// 32x64 panel contains two 16x16 tiles of 32-bit words.
+struct alignas(64) Model {
+    int8_t w[weights];
+    uint32_t b[biases]; // natural b * Q_MUL modulo 2^32
+};
+
+constexpr int in_width(int l) { return l == 0 ? 64 : width; }
+constexpr int out_width(int l) { return l == 5 ? 32 : width; }
+constexpr int start(int l) { return l == 0 ? 0 : 64 * width + (l - 1) * width * width; }
+
+bool supported();
+bool check(const Model* model, const uint8_t* seed, const uint8_t* reference);
+void begin(const uint8_t* seed, uint64_t end, uint64_t units);
+void launch(const Model* model);
+unsigned completed();
+void observe(uint64_t n, uint64_t gpu_progress, unsigned batch, unsigned grid);
+unsigned join();
+const uint8_t* suffix(unsigned count);
+
+#ifdef TPOW_AMX_BENCH
+enum class Mode { exact, panel, profile, counters, timed };
+struct Profile {
+    uint64_t part[5]{}, total=0, cycles=0, thread_ns=0;
+};
+bool configure(Plan);
+unsigned run(const Model*,const uint8_t*,uint64_t end,unsigned n,Mode,uint64_t ns=0);
+Profile profile();
+int available();
+void prepare_panel(const Model*);
+const int8_t* panel_output(int,unsigned);
+#endif
+} // namespace amx
diff --git a/solvers/h100-nvl/amx_policy.h b/solvers/h100-nvl/amx_policy.h
new file mode 100644
index 0000000..1ae569f
--- /dev/null
+++ b/solvers/h100-nvl/amx_policy.h
@@ -0,0 +1,67 @@
+#pragma once
+#include "amx.h"
+
+namespace amx::policy {
+using Wide = unsigned __int128;
+constexpr unsigned grain = drain;
+constexpr uint64_t reserve = 2000000ull;
+constexpr uint64_t maximum = uint64_t(1) << 62;
+inline uint64_t clamp(Wide x) { return x > maximum ? maximum : uint64_t(x); }
+inline unsigned capacity(uint64_t n) {
+    return unsigned((n/16 > max_units ? max_units : n/16) / grain) * grain;
+}
+
+// CLOCK_PROCESS_CPUTIME_ID covers the caller, both AMX workers and
+// any runtime threads in this process. Negative means relinquish the
+// suffix, zero admits one bounded slice, positive is a wait in ns.
+// No prediction about later GPU work enters this calculation.
+inline int pause_ns(uint64_t w0, uint64_t p0, uint64_t w, uint64_t p) {
+    if (!w0 || !p0 || w<w0 || p<p0) return -1;
+    const Wide elapsed=w-w0, used=p-p0;
+    if (elapsed>=50000000 && used*100>=elapsed*179) return -1;
+    const Wide wake=((used+reserve)*100+target-1)/target;
+    if (elapsed>=wake) return 0;
+    const Wide dt=wake-elapsed;
+    return dt>=800000 ? 800000 : int(dt);
+}
+
+struct Slots {
+    unsigned live[8]{}, spare;
+    explicit Slots(unsigned n):spare(n) {
+        for (unsigned b=0;b<n;++b) live[b]=b;
+    }
+    void publish(unsigned b) {
+        unsigned old=live[b];
+        live[b]=spare;
+        spare=old;
+    }
+};
+struct Core { int cpu, package, id; };
+inline bool same(Core a, Core b) {
+    return a.cpu==b.cpu || (a.id>=0 && a.package>=0 && a.id==b.id && a.package==b.package);
+}
+// Prefer nonzero, even CPUs in the lower half if topology is masked.
+// Workers additionally compare CPUID physical IDs after binding.
+inline bool select(const Core* cpus, int count, int* ids,int wanted=threads) {
+    Core selected[4];
+    int n=0;
+    for (int pass=0;pass<5;++pass) for (int i=0;i<count;++i) {
+        Core a=cpus[i];
+        if ((!a.cpu && pass<4) || ((a.cpu&1) && pass<2)) continue;
+        if ((pass==0 || pass==2) && i>count/2) continue;
+        bool distinct=true;
+        for (int j=0;j<n;++j) {
+            Core b=selected[j];
+            if (same(a,b)) distinct=false;
+            if ((a.id<0 || a.package<0 || b.id<0 || b.package<0) &&
+                (a.cpu/2==b.cpu/2 || (count%2==0 &&
+                 (a.cpu-b.cpu==count/2 || b.cpu-a.cpu==count/2)))) distinct=false;
+        }
+        if (!distinct) continue;
+        ids[n]=a.cpu;
+        selected[n++]=a;
+        if (n==wanted) return true;
+    }
+    return false;
+}
+} // namespace amx::policy
diff --git a/solvers/h100-nvl/embed_panel_v4.cuh b/solvers/h100-nvl/embed_panel_v4.cuh
index dc26d99..2cfd4a1 100644
--- a/solvers/h100-nvl/embed_panel_v4.cuh
+++ b/solvers/h100-nvl/embed_panel_v4.cuh
@@ -198,7 +198,7 @@ embed_panel_v4_kernel(
             const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF) + (nt / CN) * 256;
 
             // Keep the public parent's adjacent 128-channel panels within each strip.
-            int8_t* p0_r0 = y_panel + tpow_schedule::act_offset(nt * 2, r0);
+            int8_t* p0_r0 = y_panel + tpow_schedule::act_offset(nt * 2, r0&~63);
             int8_t* p1_r0 = p0_r0 + tpow_schedule::kActStride;
 
             #pragma unroll
@@ -210,7 +210,7 @@ embed_panel_v4_kernel(
                     bp[2*j] = make_uint2(z.x, z.y);
                     bp[2*j+1] = make_uint2(z.z, z.w);
                 }
-                int8_t* base_r0 = (g < 2 ? p0_r0 : p1_r0) + ((((g & 1) * 4 + t) ^ (r0 & 7)) * 16);
+                int8_t* base_r0 = (g < 2 ? p0_r0 : p1_r0) + wire::xvec<64>(r0&63,(g%2)*4+t);
                 #pragma unroll
                 for (int i = 0; i < 2; ++i) {
                     uint32_t p[16];
@@ -226,7 +226,7 @@ embed_panel_v4_kernel(
                     uint32_t o3 = pack_top(p[12], p[13], p[14], p[15]);
                     {
                         asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
-                                     :: "l"(base_r0 + i * 1024), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
+                                     :: "l"(base_r0 + i * 512), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                     }
                 }
             }
diff --git a/solvers/h100-nvl/engine.cuh b/solvers/h100-nvl/engine.cuh
new file mode 100644
index 0000000..0ed7c3a
--- /dev/null
+++ b/solvers/h100-nvl/engine.cuh
@@ -0,0 +1,163 @@
+// The AVX2 build omits AVX-512 entirely, including in the benchmark.
+namespace T11_ENGINE {
+#if T8_NATIVE
+T11_ISA inline void row(const int32_t* src,const uint32_t* bias,int8_t* out) {
+#if T11_AVX2
+    __m256i v[4];
+    #pragma GCC unroll 4
+    for(int i=0;i<4;++i) {
+        auto x=_mm256_load_si256(reinterpret_cast<const __m256i*>(src+8*i));
+        auto b=_mm256_loadu_si256(reinterpret_cast<const __m256i*>(bias+8*i));
+        auto m=_mm256_mullo_epi32(x,_mm256_set1_epi32(int(tpow::Q_MUL)));
+        v[i]=_mm256_srli_epi32(_mm256_add_epi32(m,b),24);
+    }
+    auto lo=_mm256_packus_epi32(v[0],v[1]),hi=_mm256_packus_epi32(v[2],v[3]);
+    // VPACKUS is lane local. Interleave low and high 128-bit halves.
+    auto z=_mm256_permutevar8x32_epi32(_mm256_packus_epi16(lo,hi),
+                                         _mm256_setr_epi32(0,4,1,5,2,6,3,7));
+    _mm256_storeu_si256(reinterpret_cast<__m256i*>(out),z);
+#else
+    __m128i v[2];
+    #pragma GCC unroll 2
+    for(int i=0;i<2;++i) {
+        auto x=_mm512_load_si512(src+16*i),b=_mm512_loadu_si512(bias+16*i);
+        auto m=_mm512_mullo_epi32(x,_mm512_set1_epi32(int(tpow::Q_MUL)));
+        v[i]=_mm512_maskz_cvtepi32_epi8(0xffff,_mm512_maskz_srli_epi32(0xffff,_mm512_add_epi32(m,b),24));
+    }
+    _mm256_storeu_si256(reinterpret_cast<__m256i*>(out),_mm256_set_m128i(v[1],v[0]));
+#endif
+}
+#else
+inline void row(const int32_t* src,const uint32_t* bias,int8_t* out) {
+    uint8_t b[32];
+    for(int j=0;j<32;++j) b[j]=uint8_t((uint32_t(src[j])*tpow::Q_MUL+bias[j])>>24);
+#if T11_AVX2
+    uint8_t lanes[32];
+    for(int w=0;w<8;++w)
+        __builtin_memcpy(lanes+w*4,b+(w%4)*8+(w/4)*4,4);
+    for(int w=0;w<8;++w)
+        __builtin_memcpy(out+w*4,lanes+(w%2)*16+(w/2)*4,4);
+#else
+    __builtin_memcpy(out,b,32);
+#endif
+}
+#endif
+
+template<int depth,int cols,bool pipe,bool streamA,bool streamB,bool profile>
+T11_ISA inline void tile(Args& arg,const int8_t* a,const int8_t* w,
+                          const uint32_t* bias,int8_t* y,int i,int j,
+                          int strip,int count,int slot,Pending& prev) {
+    constexpr int stride=cols==32?32:64;
+    int32_t* sums=arg.batch.sums[pipe ? slot : 0];
+    const int8_t* left=a+i*depth;
+    const int8_t* right=w+j*depth;
+    int8_t* dst=y+i*cols+(j/64)*2048+j%64;
+    uint64_t begin=tick<profile>(),inside=0;
+#if T8_NATIVE
+    _tile_zero(0); _tile_zero(1); _tile_zero(2); _tile_zero(3);
+    // Split one next-panel prefetch over up to eight row tiles.
+    int taps=count>=256?8:4;
+    int step=2048/taps;
+    const int8_t* future=nullptr;
+    const int next=j+(arg.reverse?-32:32);
+    if (depth==4096 && cols==4096 && plan.prefetch && unsigned(next)<unsigned(cols) && i<taps*32)
+        future=w+next*depth+(i/32)*(32*depth/taps);
+    #pragma GCC unroll 2
+    for (int k=0;k<depth/64;++k,left+=2048,right+=2048) {
+        if constexpr(streamA) { _tile_stream_loadd(4,left,64); _tile_stream_loadd(5,left+1024,64); }
+        else { _tile_loadd(4,left,64); _tile_loadd(5,left+1024,64); }
+        if constexpr(streamB) { _tile_stream_loadd(6,right,64); }
+        else { _tile_loadd(6,right,64); }
+        _tile_dpbssd(0,4,6);
+        if constexpr(streamB) { _tile_stream_loadd(7,right+1024,64); }
+        else { _tile_loadd(7,right+1024,64); }
+        _tile_dpbssd(2,5,6); _tile_dpbssd(1,4,7);
+        if (future) for(int off=0;off<step;off+=64)
+            _mm_prefetch(reinterpret_cast<const char*>(future+k*step+off),_MM_HINT_T1);
+        if constexpr(pipe) if(prev.dst && !(k&1)) {
+            auto r=tick<profile>();
+            row(prev.sums+(k/2)*32,prev.bias,prev.dst+(k/2)*64);
+            if constexpr(profile) inside+=tick<true>()-r;
+        }
+        _tile_dpbssd(3,5,7);
+    }
+    auto split=tick<profile>();
+    _tile_stored(0,sums,128); _tile_stored(1,sums+16,128);
+    _tile_stored(2,sums+512,128); _tile_stored(3,sums+528,128);
+#else
+    (void)count;
+    emulated_dot(left,right,depth/64,sums);
+    if constexpr(pipe) if(prev.dst) for(int k=0;k<64;k+=2) {
+        auto r=tick<profile>();
+        row(prev.sums+k/2*32,prev.bias,prev.dst+k/2*64);
+        if constexpr(profile) inside+=tick<true>()-r;
+    }
+    auto split=tick<profile>();
+#endif
+    if constexpr(pipe) prev={sums,bias+j,dst};
+    else {
+        #pragma GCC unroll 4
+        for(int r=0;r<32;++r) row(sums+r*32,bias+j,dst+r*stride);
+    }
+    if constexpr(profile) {
+        auto end=tick<true>();
+        arg.stats.part[strip]+=split-begin-inside;
+        arg.stats.part[strip==2?3:strip]+=inside+end-split;
+    }
+}
+
+template<int depth,int cols,bool pipe,bool sa,bool sb,bool profile>
+T11_ISA bool layer(Args& arg,int count,const int8_t* a,const int8_t* w,
+                   const uint32_t* bias,int8_t* y) {
+    constexpr int stage=depth==64?1:cols==32?4:2;
+    static_assert(!pipe || (depth==4096 && cols==4096));
+    for(int j0=0;j0<cols;j0+=256) {
+        if(!budget()) return false;
+#if T8_NATIVE
+        _tile_loadconfig(&config);
+#endif
+        Pending prev{};
+        int slot=0;
+        const int end=j0+256<cols?j0+256:cols;
+        for(int i0=0;i0<count;i0+=256) {
+            int last=i0+256<count?i0+256:count;
+            for(int u=plan.inner_j?i0:j0;u<(plan.inner_j?last:end);u+=32)
+                for(int v=plan.inner_j?j0:i0;v<(plan.inner_j?end:last);v+=32) {
+                    int i=plan.inner_j?u:v, j=plan.inner_j?v:u;
+                    if constexpr(depth==4096 && cols==4096)
+                        if (arg.reverse) j=cols-32-j;
+                    tile<depth,cols,pipe,sa,sb,profile>(arg,a,w,bias,y,i,j,stage,count,slot,prev);
+                    slot^=1;
+                }
+        }
+        if constexpr(pipe) {
+            auto t=tick<profile>();
+            for(int r=0;r<32;++r) row(prev.sums+r*32,prev.bias,prev.dst+r*64);
+            if constexpr(profile) arg.stats.part[3]+=tick<true>()-t;
+        }
+#if T8_NATIVE
+        _tile_release();
+#endif
+    }
+    return true;
+}
+
+template<int depth,int cols,bool profile,bool sa,bool sb>
+inline bool invoke(Args& arg,int n,const int8_t* a,const int8_t* w,const uint32_t* b,int8_t* y) {
+    if constexpr(depth==4096 && cols==4096)
+        if (plan.overlap) return layer<depth,cols,true,sa,sb,profile>(arg,n,a,w,b,y);
+    return layer<depth,cols,false,sa,sb,profile>(arg,n,a,w,b,y);
+}
+template<int depth,int cols,bool profile>
+inline bool dispatch(Args& arg,int n,const int8_t* a,const int8_t* w,const uint32_t* b,int8_t* y) {
+    if(plan.stream_a) {
+        if(plan.stream_b) return invoke<depth,cols,profile,true,true>(arg,n,a,w,b,y);
+        return invoke<depth,cols,profile,true,false>(arg,n,a,w,b,y);
+    }
+    if(plan.stream_b) return invoke<depth,cols,profile,false,true>(arg,n,a,w,b,y);
+    return invoke<depth,cols,profile,false,false>(arg,n,a,w,b,y);
+}
+}
+#undef T11_ENGINE
+#undef T11_ISA
+#undef T11_AVX2
diff --git a/solvers/h100-nvl/memory/README.md b/solvers/h100-nvl/memory/README.md
index 668fec3..9763d75 100644
--- a/solvers/h100-nvl/memory/README.md
+++ b/solvers/h100-nvl/memory/README.md
@@ -147,3 +147,75 @@ The final hidden layer also computes partial contributions to the projection. Th
 ## Reproduction and scope
 
 The source tree includes the CUDA worker implementation, its local headers and the track memory entry. Build the solver with the repository's benchmark build for h100-nvl and the pinned CUTLASS headers. For a direct comparison, feed separate processes the same parameter record and then the same seed, first unit and count. Compare all 16 bytes per unit, repeat in reverse order with a fresh seed, and record both temperature and clocks. The official run uses two warmups followed by five timed trials and checks at the actual ranked scale. Only the organizer's measurement decides promotion.
+
+## 2026-12-18 · Hopper activation planes and an ordered AMX suffix
+
+### Summary
+
+I split a single stream of proof-of-work units between the Hopper GPU and two optional Intel AMX workers. The GPU advances from the start of the range. The workers compute a bounded suffix from the other end. When the two streams approach each other, the submitter waits for the workers, counts only their completed contiguous output and sizes the last GPU launch to fill the remaining range. The digest callback sees one ordered stream, regardless of how fast either device ran.
+
+The GPU work combines prepacked activation and weight layouts, precomputed channel ordering and separate specializations for the full grid and the last short grid. The experiment targets sustained throughput under a 400 W GPU cap. I used the official median across five timed trials to compare full runs. I kept short runs, startup measurements and CPU-only microbenchmarks separate.
+
+### Reproduction
+
+The test machine used one H100 NVL at the stock 400 W limit with the 55 C start gate and an Intel Xeon Gold 6526Y host. The driver was 595.91.07. I built the CUDA C++17 sources with CUDA 13.4.92, CUTLASS 3.9.2 and the repository's sm_90a build. The Rust toolchain was 1.97.0. The worker runs under the stock bubblewrap and seccomp restrictions. No elevated permissions, clock changes or power-limit changes are needed.
+
+From the benchmark checkout containing the candidate files, I used these commands.
+
+```sh
+tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
+tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
+yukon setup --track h100-nvl
+yukon run --track h100-nvl
+```
+
+The full profile has 4,194,304 units per trial, two warmups and five measured trials. Each complete run below passed all 512 conformance checks and 7,182 audit comparisons with zero mismatches. I also built the same worker directly using `tools/build-solver.sh solvers/h100-nvl sm_90a "$entry"`. For direct measurements I invoked the stock `tpow-bench` binary with the h100-nvl leaderboard configuration, the selected solver, a fresh output directory and GPU index zero. Both forms used the unmodified official workload.
+
+### Local measurements
+
+| Local profile | TOPS | % peak | Spread % | Seconds | SM MHz | W | Estimated J | Max cores |
+|---|---:|---:|---:|---:|---:|---:|---:|---:|
+| Direct 1 | 1257.808 | 75.30 | 0.085 | 7.202990 | 1330.2 | 372.22 | 2681.5 | 1.7434 |
+| Direct 2 | 1257.004 | 75.25 | 0.213 | 7.207594 | 1329.2 | 371.78 | 2682.3 | 1.7438 |
+| Yukon CLI 3 | 1260.820 | 75.48 | 0.179 | 7.185778 | 1328.5 | 373.15 | 2682.9 | 1.7418 |
+
+SM MHz and board watts are medians of the five per-trial means. Estimated board joules are the median of each trial's mean power times its elapsed seconds. Those numbers exclude energy used by the host. CPU usage is the maximum average for any individual trial, including the warmups. The software power-cap flag appeared during these runs. Starting temperature, board cooling, processor availability and the relative speed of the two paths all affect the result.
+
+I started from akki-rock05's b0c27db4 GPU implementation. It computes XOR-popcount distances for the four hidden layers in parallel. Channel matching is independent in blocks of 1,024 output channels. It also reverses the order of the two 128-byte operands in the projection path so the first shared-memory half to finish can receive the next weights. The final warpgroup starts its projection copy while the other half is still in flight. I kept the embedding and double-buffered host dispatch from that family, changed the physical byte maps on both sides of the hidden products, introduced separate short and full dispatch paths and combined them with the independent canonical CPU suffix.
+
+Each stage uses two commit groups. Warpgroup two submits both stages of each even and odd pair before returning the even slot to its peers. Keeping at most two outstanding commits forces the even stage to be complete. The producer and the middle consumer keep their ordinary sequence. On the last odd stage of the projection path, the third warpgroup makes a second wait with one group remaining before it overwrites the already-consumed activation half. The projection, reduction and final release keep their dependency order.
+
+### GPU data flow
+
+The GPU uses 384-row strips. A complete grid processes 202,752 rows, or 12,672 units, and four grids form a 50,688-unit host bundle. The main grid uses 112 CTAs in 2 by 8 clusters when supported. A middle 2 by 4 cluster uses eight more CTAs. Six 1 by 2 clusters fill the twelve remaining slots. The middle grid enters before the smaller pairs to reduce fragmentation. The portable main path uses clusters of eight CTAs. Main, middle and side results are joined before the next layer consumes them.
+
+A hidden output tile has 192 rows and 256 columns. Three consumer warpgroups implement signed INT8 products accumulated in 32-bit registers. At a given reduction step, a cluster can share the input between CTAs covering different output columns, and weights between CTAs covering different rows. A full dot product contains 4,096 terms. Its absolute value is bounded by 4,096 times 128 squared, which also leaves room for the fixed accumulator offset. Bias compensation and multiplication by the fixed quantization constant take place in unsigned arithmetic modulo 2^32. The specified high byte then gives the activation. The projection and the final hashing step retain the specified output order.
+
+The new layout header records the byte maps for both operands. On the activation side, each 64-row warpgroup has a contiguous 8 KiB region containing two 64-byte planes. The hidden epilogue and the embedding epilogue write the layout directly. On the weight side, the 256 rows share four 32-byte planes with a common descriptor stride. The PRG or the subsequent reorder step writes the final byte locations. TMA transfers still move complete contiguous panels. The changed storage order requires matching changes to the leading addresses and step sizes of the WGMMA descriptors. A correct physical address formula in isolation does not establish correctness of the complete kernel.
+
+The GPU may select a permutation from the current seed's weights using binary matrix multiply and XOR population counts. Its cost heuristic only chooses the order in which to visit output channels. Each output's bias follows its row. The next weight matrix consumes the corresponding input permutation and the projection restores the natural channel order. The CPU keeps a separate canonical matrix representation and can therefore check its own full output against the GPU during initialization.
+
+### Short grids and CPU admission
+
+In the full grid the first 128 CTAs cover eight complete row tiles at every step. The four remaining CTAs change output-column group four times per traversal and cover a supplementary set of row tiles. For a short grid with s steps divisible by eight, the total is 8s + s/4 row tiles. Multiplying by 192 gives 1,584s rows, or 99s units. The smallest supported grid for u remaining units thus uses 8 times the ceiling of u divided by 792 steps. Only requested units reach the callback. Fixed-size launches have their own compile-time bounds so that the common loop does not pay for a variable-length traversal.
+
+The optional C++ worker checks CPUID, requests Linux tile-state permission, checks XCR0, selects separate cores when available and validates the computation on an untimed dummy model. Failure to qualify leaves the GPU in charge. The AMX implementation packs groups of four consecutive signed K bytes as a VNNI word. It multiplies 32 by 32 blocks using four accumulator tiles and quantizes on the CPU. Each worker batches two chunks of sixteen units by layer, alternates traversal direction and reduces the claim size near the drain. Two threads share the single worker process. CPU scheduling is based on elapsed monotonic time and process-wide CPU time, including the submitting thread. The policy targets 1.77 average cores with a time reserve and stops work if the budget guard fires. The benchmark's measured process utilization is the relevant external check.
+
+The CPU writes each claimed interval into its final relative position. At the split, already launched GPU bundles retain their range. The final suffix is bounded by the amount still unlaunched. The emitter drains GPU slots in order and then emits the contiguous completed CPU suffix. When no CPU results are available, the GPU covers the entire request. The algorithm has no rule tied to a specific seed or starting unit. Input counters and absolute unit identifiers remain 64-bit across bundle and digest boundaries.
+
+### Checks, negative results and provenance
+
+Alongside the benchmark I used independent byte comparisons covering repeated seeds, changes of seed, counter carries, single units, exact grid boundaries, adjacent partial sizes and the high end of the supported interval. I checked arithmetic models of the residual grid, the contiguous suffix and descriptor bounds using Lean and bit-vector solvers. These checks cover the stated arithmetic under the model assumptions. CUDA memory visibility, scheduling, binary generation, process resource usage and measured performance require their own hardware checks.
+
+The CPU-only comparison measured 5.805 equivalent TOPS with two chunks of sixteen, compared with 5.299 for one chunk on this host. The high throughput from a repeating tile microbenchmark did not carry through to complete MLP and digest evaluation. A non-swizzled 16-byte layout passed isolated products but failed reference comparisons in the full solver. It is excluded. Trying a fourth warpgroup on a transposed 256 by 208 tile also hit a register allocation limit in the single-instruction version.
+
+The public benchmark checkout for the local CLI run was based on `65efaf42`. The source used the additional published workers below, independently of which revisions reached promotion. The AMX suffix, its admission logic and the combination with a shortened final grid were developed locally.
+
+- [akki-rock05 b0c27db4](https://github.com/Layr-Labs/tpow.fast/commit/4730f27c098bcf7a3233d8a4eaaf82e6938a4832) provided the GPU starting point, including four-layer batched XOR matching, the reversed projection-stage panel order and early asynchronous loading of the projection weights.
+- [dadon dadd2447](https://github.com/Layr-Labs/tpow.fast/commit/e3dbcfa7c2ba93a7ed28c8a9203efb41f0c736ae) provided the 1,024-channel XOR-popcount metric and the middle-cluster placement used to develop my Hopper variants.
+- [0x471 754938a1](https://github.com/Layr-Labs/tpow.fast/commit/7cfaae335a4cd8333bc1207b1c2b364c54ebaf70) provided the idea and indexing of simultaneous layer permutations with a shared-memory repack of hidden weights.
+- [akki-rock05 ee16ba06](https://github.com/Layr-Labs/tpow.fast/commit/915c77ae575636eed83ac48ab3396d31d4137a0a) provided the ability to let a consumer issue a later reduction before draining its previous commit, with peer addresses computed once.
+- [akki-rock05 17ca358e](https://github.com/Layr-Labs/tpow.fast/commit/e682d02620c73bd6c1be338d18814076e196d7fb) provided the middle-grid and paired-side organization I used to develop independent short and full grid specializations.
+- [newjordan 29e99a41](https://github.com/Layr-Labs/tpow.fast/commit/eba83aab7212cfe7c1f7d2bb1049f1d2f00752ed) provided the two-slot input and output preparation protocol with separate graph instances and an auxiliary digest stream.
+- [akki-rock05 40c1092c](https://github.com/Layr-Labs/tpow.fast/commit/71f376ec4d6ec8161ab1e47443a816b27c5eaff5) provided the input preparation and inline pseudorandom expansion used while developing the four-strip short-grid path.
+- [AbdelStark 8710f4e7](https://github.com/Layr-Labs/tpow.fast/commit/65efaf42e97710b3fa7c0ee02f36e7f6ee83bf4d) provided the persistent Hopper kernel organization with a single elected producer, local warp release and fused projection.
diff --git a/solvers/h100-nvl/schedule.cuh b/solvers/h100-nvl/schedule.cuh
index 4dd1af5..f6206cd 100644
--- a/solvers/h100-nvl/schedule.cuh
+++ b/solvers/h100-nvl/schedule.cuh
@@ -1,10 +1,9 @@
 #pragma once
 
 // 0: original 2x1 side (linear schedule); 1: ten 1x2 pairs;
-// 2: one 1x8 mid cluster and six 1x2 pairs.
-// 3: one 2x4 mid cluster (X shared along its rows, W along its columns) and six 1x2 pairs.
+// 2: one 2x4 mid cluster and six 1x2 pairs.
 #ifndef TPOW_SIDE_TOPO
-#define TPOW_SIDE_TOPO 3
+#define TPOW_SIDE_TOPO 2
 #endif
 #ifndef TPOW_STATIONARY_W
 #define TPOW_STATIONARY_W 1
@@ -34,7 +33,7 @@
 #define TPOW_X_HINT 0
 #endif
 #ifndef TPOW_K_UNROLL
-#define TPOW_K_UNROLL 2
+#define TPOW_K_UNROLL 4
 #endif
 
 #ifdef __CUDACC__
@@ -45,10 +44,10 @@
 
 namespace tpow_schedule {
 
-static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 3);
+static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
 static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
 constexpr unsigned kMainBlocks = 112;
-constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO >= 2 ? 8 : 0;
+constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : 0;
 constexpr unsigned kSideBlocks = 20 - kMidBlocks;
 constexpr unsigned kTilesPerBlock = 128;
 constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
@@ -76,15 +75,9 @@ struct Tile {
     bool load_bias, reuse_w, reuse_x, x_evict_first;
 };
 
-// MID marks the mid grid; it distinguishes the 2x4 mid cluster from a portable 2x4 main cluster.
-template<int M, int N, bool MID = (M == 1 && N == 8)>
-SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it) {
+template<int M, int N>
+SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
     if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
-        if constexpr (MID && M == 2) {
-            // Mid 2x4 takes columns 8..11 of both band-3 rows in the step band 3 reads them
-            // (same K rotation). The pairs launch later and are the final readers.
-            return {8 * it + 6 + block % 2, 8 + block / 2 % 4, 24, 0, it == 0, it != 0, false, false};
-        } else
         // Main assigns both halves of bands 0..2 and the low half of 3.
         // Splitting an octet into two portable clusters changes no coordinates.
         if constexpr (M == 2) {
@@ -100,25 +93,26 @@ SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it) {
         } else {
             // With no mid grid the first eight side CTAs take its even row.
             constexpr unsigned tail = kSideBlocks - 4;
-            if constexpr (TPOW_SIDE_TOPO == 3) {
-                // Beside a 2x4 mid: two pairs per band-3 row on columns 12..15.
-                if (block < tail)
+            if (block < tail) {
+                // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
+                if constexpr (TPOW_SIDE_TOPO == 2)
                     return {8 * it + 6 + block / 4, 12 + block % 4, 24, 0,
-                            it == 0, it != 0, false, (block % 4) >= 2};
-            } else if (block < tail) {
-                // Four 1x2 pairs read the same band-3 row; only the last pair (col 14..15) evicts first.
+                            it == 0, it != 0, false, block % 4 >= 2};
                 bool evict_x = ((block % 8) >= 6);
                 return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, 24, 0,
                         it == 0, it != 0, false, evict_x};
             }
-            unsigned ph = it / 32, u = it % 32;
-            return {1024 + ((ph & 1) ? 31 - u : u), 4 * ph + block - tail, 0, ph & 1,
+            // The same four column groups cover steps/4 supplemental
+            // row tiles for any positive multiple of eight steps.
+            const unsigned n=steps/4;
+            unsigned ph = it / n, u = it % n;
+            return {8*steps + ((ph & 1) ? n-1-u : u), 4 * ph + block - tail, 0, ph & 1,
                     u == 0, u != 0, u == 0 && it != 0, ph == 3};
         }
     } else {
         // Linear comparison schedule. Each grid owns a disjoint row range.
-        constexpr bool main = M == 2 && N != 1 && !MID;
-        constexpr bool mid = MID;
+        constexpr bool main = M == 2 && N != 1;
+        constexpr bool mid = (M == 1 && N == 8);
         constexpr unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
         constexpr unsigned first = main ? 0 : (kMainBlocks + (mid ? 0 : kMidBlocks)) * kTilesPerBlock / 16;
         unsigned tile = block + it * blocks, strip = tile / (16 * M), col = tile / M % 16;
diff --git a/solvers/h100-nvl/tpow_device.cuh b/solvers/h100-nvl/tpow_device.cuh
index 9be151e..33571a9 100644
--- a/solvers/h100-nvl/tpow_device.cuh
+++ b/solvers/h100-nvl/tpow_device.cuh
@@ -255,18 +255,33 @@ TPOW_HD DigestMidstate make_digest_midstate(const SeedWords& sw) {
     return mid;
 }
 
+// Vectorized message loads from 4d577876-d770-4578-81dd-95222ae6c7e1.
 TPOW_HD void unit_digest_512_mid(const DigestMidstate& mid, uint64_t unit, const uint32_t* y32, uint8_t out[16]) {
     uint32_t st[8];
+#if defined(__CUDA_ARCH__)
+    const bool aligned16 = (reinterpret_cast<uintptr_t>(y32) & 15u) == 0u;
+#endif
     {
         uint32_t w[16];
 TPOW_UNROLL
         for (int i = 0; i < 10; ++i) w[i] = mid.w[i];
         w[10] = bswap32(static_cast<uint32_t>(unit));
         w[11] = bswap32(static_cast<uint32_t>(unit >> 32));
-        w[12] = bswap32(y32[0]);
-        w[13] = bswap32(y32[1]);
-        w[14] = bswap32(y32[2]);
-        w[15] = bswap32(y32[3]);
+#if defined(__CUDA_ARCH__)
+        if (aligned16) {
+            uint4 v0 = reinterpret_cast<const uint4*>(y32)[0];
+            w[12] = bswap32(v0.x);
+            w[13] = bswap32(v0.y);
+            w[14] = bswap32(v0.z);
+            w[15] = bswap32(v0.w);
+        } else
+#endif
+        {
+            w[12] = bswap32(y32[0]);
+            w[13] = bswap32(y32[1]);
+            w[14] = bswap32(y32[2]);
+            w[15] = bswap32(y32[3]);
+        }
 
         uint32_t a = mid.act[0], b = mid.act[1], c = mid.act[2], d = mid.act[3];
         uint32_t e = mid.act[4], f = mid.act[5], g = mid.act[6], h = mid.act[7];
@@ -299,14 +314,44 @@ TPOW_UNROLL
     uint32_t m[16];
     for (int blk = 0; blk < 7; ++blk) {
         const uint32_t* p = y32 + 4 + blk * 16;
+#if defined(__CUDA_ARCH__)
+        if (aligned16) {
+            const uint4* pv = reinterpret_cast<const uint4*>(p);
+TPOW_UNROLL
+            for (int q = 0; q < 4; ++q) {
+                uint4 v = pv[q];
+                m[4 * q + 0] = bswap32(v.x);
+                m[4 * q + 1] = bswap32(v.y);
+                m[4 * q + 2] = bswap32(v.z);
+                m[4 * q + 3] = bswap32(v.w);
+            }
+        } else
+#endif
+        {
 TPOW_UNROLL
-        for (int i = 0; i < 16; ++i) m[i] = bswap32(p[i]);
+            for (int i = 0; i < 16; ++i) m[i] = bswap32(p[i]);
+        }
         sha256_compress(st, m);
     }
 
     const uint32_t* tail = y32 + 116;
+#if defined(__CUDA_ARCH__)
+    if (aligned16) {
+        const uint4* tv = reinterpret_cast<const uint4*>(tail);
+TPOW_UNROLL
+        for (int q = 0; q < 3; ++q) {
+            uint4 v = tv[q];
+            m[4 * q + 0] = bswap32(v.x);
+            m[4 * q + 1] = bswap32(v.y);
+            m[4 * q + 2] = bswap32(v.z);
+            m[4 * q + 3] = bswap32(v.w);
+        }
+    } else
+#endif
+    {
 TPOW_UNROLL
-    for (int i = 0; i < 12; ++i) m[i] = bswap32(tail[i]);
+        for (int i = 0; i < 12; ++i) m[i] = bswap32(tail[i]);
+    }
     m[12] = 0x80000000u;
     m[13] = 0u;
     m[14] = 0u;
diff --git a/solvers/h100-nvl/tpow_solver.cu b/solvers/h100-nvl/tpow_solver.cu
index ec43843..eec9efd 100644
--- a/solvers/h100-nvl/tpow_solver.cu
+++ b/solvers/h100-nvl/tpow_solver.cu
@@ -1,3 +1,8 @@
+// Adapted from akki-rock05 b0c27db4 (4730f27c098) and dadon dadd2447.
+// Parent jd29i with dadon dadd2447 N ordering in parallel.
+// Based on our 40c1092c-fcce-46cb-8f6f-16e1210fe09f.
+// Starting point newjordan 29e99a41. Retire one 128-wide operand group before
+// launching the shared W5 load. The other group stays in flight.
 // Adapted from newjordan 29e99a41-ccbc-4bf0-b7ba-69a4b1938702 with 0x471 754938a1 channel permutations.
 // Based on newjordan 29e99a41-ccbc-4bf0-b7ba-69a4b1938702 (eba83aab).
 // Keep the dual-buffer preparation and digest protocol. A dedicated embedding
@@ -20,7 +25,9 @@
 #include <utility>
 
 #include "tpow_solver.h"
+#include "amx.h"
 #include "tpow_device.cuh"
+#include "wire_layout.h"
 #include "schedule.cuh"
 
 #ifndef TPOW_AUX_OVERLAP
@@ -70,9 +77,6 @@ using tpow::SeedWords;
 using namespace tpow_schedule;
 constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
 constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;
-// Mid grid shape: 1x8 (topology 2) or 2x4 (topology 3). Either is one portable 8-CTA cluster.
-constexpr int kMidM = TPOW_SIDE_TOPO == 3 ? 2 : 1;
-constexpr int kMidN = TPOW_SIDE_TOPO == 3 ? 4 : 8;
 // Bundle 4 grids (50,688 units) per host emit/SHA batch.
 constexpr int kBundle = 4;
 constexpr int kBatchUnits = kBundle * (kRows / 16);
@@ -118,7 +122,7 @@ template<bool Preload = false>
 __device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                          const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
     int tid = threadIdx.x;
-    int r = row + tid / 32 * 16 + (tid & 31) / 4;
+    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
     int lane = tid & 3;
     #pragma unroll
     for (int g = 0; g < 4; ++g) {
@@ -146,8 +150,8 @@ __device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                  pack_top(p[8], p[9], p[10], p[11]),
                                  pack_top(p[12], p[13], p[14], p[15]));
             int channel = col + g * 64;
-            int8_t* dst = y + act_offset(channel / 128, r) + i * 1024
-                          + ((channel % 128 + lane * 16) ^ ((r & 7) * 16));
+            int8_t* dst = y + (Preload ? act_offset_tile(unsigned(channel)>>7,row)+(r&~63)*128u : act_offset(channel/128,r&~63))
+                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
             asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                          :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
         }
@@ -368,15 +372,15 @@ __device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col,
 }
 
 // Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
-template<int M, int N, bool HEAD = false, bool MID = (M == 1 && N == 8)>
+template<bool Full, int M, int N, bool HEAD = false>
 __global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
 hidden(const int8_t* __restrict__ x,
        const int8_t* __restrict__ w,
        const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
-       const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
+       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
+    const unsigned steps=Full ? kTilesPerBlock : length;
     extern __shared__ __align__(1024) unsigned char storage[];
     static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)));
-    static_assert(!MID || (M == 1 && N == 8) || (M == 2 && N == 4));
     const unsigned base = __cvta_generic_to_shared(storage);
     const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
     const unsigned tid = threadIdx.x;
@@ -402,8 +406,9 @@ hidden(const int8_t* __restrict__ x,
     // an out-of-cluster rank, even on the other lanes.
     const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
     auto issue = [&](unsigned it, unsigned t) {
-        if (tid < 32 && elected && it < kTilesPerBlock) {
-            const auto tile = tile_at<M, N, MID>(blockIdx.x, it);
+        if (tid < 32 && elected && it < steps) {
+            const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
+            const auto tile = tile_at<M, N>(bid, it, steps);
             const auto tx = transfer<HEAD>(tile, it, t);
             const unsigned col = tile.col * 256;
             const unsigned s = t % kStages;
@@ -488,10 +493,11 @@ hidden(const int8_t* __restrict__ x,
     const uint32_t low = (base >> 4) + (1u << 16);
     const uint32_t ax = low + wg * (64 * 8);
     const uint32_t bw = low + 192 * 8;
-    constexpr uint64_t high = (1ull << 62) | (64ull << 32);
+    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
     #pragma unroll 1
-    for (unsigned iter = 0; iter < kTilesPerBlock; ++iter) {
-        const auto tile = tile_at<M, N, MID>(blockIdx.x, iter);
+    for (unsigned iter = 0; iter < steps; ++iter) {
+        const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
+        const auto tile = tile_at<M, N>(bid, iter, steps);
         const int row = tile.row * 192, col = tile.col * 256;
         uint32_t c[128];
         #pragma unroll
@@ -514,15 +520,45 @@ hidden(const int8_t* __restrict__ x,
             cute::warpgroup_arrive();
             #pragma unroll
             for (int i = 0; i < 2; ++i) {
-                unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16;
+                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
+                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                 #pragma unroll
                 for (int j = 0; j < 4; ++j) {
-                    mma(high | (ax + slab + j * 2), high | (bw + slab + j * 2), c, true,
+                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                         std::make_index_sequence<128>{});
                 }
+                cute::warpgroup_commit_batch();
             }
-            cute::warpgroup_commit_batch();
             if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
+            // WG0 issues both stages. The other groups may retire an even
+            // stage once the immediately following odd stage has been submitted.
+            if ((wg==2) && true) {
+                if (!(t & 1)) continue;
+                cute::warpgroup_wait<2>();
+                release_stage<M,N>(release,0);
+            }
+#if TPOW_HEAD_WGMMA
+            if (HEAD && t == 15 && wg == 2) {
+                cute::warpgroup_wait<1>();
+                asm volatile("barrier.sync 3, 128;" ::: "memory");
+                // Use the L1-prefetched projection and distribute exactly 8 KiB
+                // over the 128 lanes that retired this A slab.
+                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
+                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
+                #pragma unroll
+                for (int n = 0; n < 4; ++n) {
+                    const unsigned off = n * 2048 + (tid & 127) * 16;
+                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
+                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
+                }
+                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
+                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
+                asm volatile("barrier.sync 3, 128;" ::: "memory");
+                if (tid == 256)
+                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
+                                 :: "r"(base + kHeadBarOffset) : "memory");
+            }
+#endif
             if (!HEAD && t == 15) {
                 #pragma unroll
                 for (int j = 0; j < 4; ++j) {
@@ -536,20 +572,8 @@ hidden(const int8_t* __restrict__ x,
             for (auto& v : c) cute::warpgroup_fence_operand(v);
             // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
             if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage<M, N>(release, s);
-#if TPOW_HEAD_WGMMA
-            // WG 2 lends its retired A slab to all three groups until stage release.
-            if (HEAD && t == 15 && wg == 2) asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
-            if (HEAD && t == 15 && tid == 256) {
-                const unsigned hb = base + kHeadBarOffset;
-                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(hb) : "memory");
-                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], 8192, [%2];"
-                             :: "r"(base + kStageBytes + kPanelBytes + 2 * 8192),
-                                "l"(reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192), "r"(hb)
-                             : "memory");
-            }
-#endif
 #if TPOW_W5_PREFETCH
-            if (HEAD && t == 12) {
+            if (HEAD && t == 12 && tile.load_bias) {
                 const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                 if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
             }
@@ -566,7 +590,7 @@ hidden(const int8_t* __restrict__ x,
             // Only the first warp releases the stage. Its leader waited for the bulk read.
             if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1);
         } else {
-            epilogue<true>(c, row, col, tile_bias, y, first_bias, next);
+            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next);
             if constexpr (N == 1) {
                 asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                 asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
@@ -594,194 +618,116 @@ __global__ void __launch_bounds__(128) pack_w5_kernel(const int8_t* __restrict__
 
 // The following permutation, repacking kernels and model preprocessing come from
 // 0x471 754938a1-adc3-40a6-beee-67c9b91812ac, with per-layer event publication.
-// ── Parallel 4-Layer Hopper BMMA 1-bit Tensor Core 4096-channel permutation ──
-
-__global__ void __launch_bounds__(256)
-row_popc4_kernel(const uint32_t* __restrict__ raw_w_all, uint16_t* __restrict__ ones_all) {
-    const int layer = blockIdx.y;
-    const int warp_global = blockIdx.x * 8 + (threadIdx.x >> 5);
-    if (warp_global >= 4096) return;
-    const int lane = threadIdx.x & 31;
-    const uint32_t* row = raw_w_all + (size_t(layer) * 4096u + size_t(warp_global)) * 1024u;
-    uint32_t sum = 0;
-    #pragma unroll 4
-    for (int k = lane; k < 1024; k += 32) {
-        sum += uint32_t(__popc(row[k]));
-    }
-    #pragma unroll
-    for (int off = 16; off > 0; off >>= 1) {
-        sum += __shfl_down_sync(0xffffffffu, sum, off);
-    }
-    if (lane == 0) ones_all[size_t(layer) * 4096u + size_t(warp_global)] = uint16_t(sum);
-}
-
-// Batched 4-layer upper-triangle 4096x4096 bitwise Hamming distance matrix using native
-// single-instruction BMMA.168256.AND.POPC: popc(a ^ b) = popc(a) + popc(b) - 2 * popc(a & b).
-__global__ void __launch_bounds__(256)
-bmma_dist4096_4_kernel(const uint32_t* __restrict__ raw_w_all, const uint16_t* __restrict__ ones_all,
-                       uint16_t* __restrict__ dist_all) {
-    const int bm = blockIdx.x;
-    const int bn = blockIdx.y;
-    if (bm > bn) return;
-    const int layer = blockIdx.z;
-    const uint32_t* raw_w = raw_w_all + size_t(layer) * 4096u * 1024u;
-    const uint16_t* ones  = ones_all  + size_t(layer) * 4096u;
-    uint16_t* dist        = dist_all  + size_t(layer) * 4096u * 4096u;
-
+// Ordering from dadon dadd2447-6a39-4f0b-a4e6-25a09dc3a398.
+// Batch all 16 independent groups. Read canonical PRG rows directly.
+// Applying a common K permutation to both operands leaves Hamming invariant.
+__global__ void __launch_bounds__(128)
+bmma_dist1024_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
+    if (blockIdx.x > blockIdx.y) return;
     __shared__ __align__(16) uint32_t sA[64][36];
     __shared__ __align__(16) uint32_t sB[64][36];
-
-    const int tid = threadIdx.x;
-    const int warp = tid >> 5;
-    const int lane = tid & 31;
-    const int wm = warp >> 1;
-    const int wn = warp & 1;
-    const int m_off = wm * 16;
-    const int n_off = wn * 32;
-    const int g8 = lane >> 2;
-    const int t4 = lane & 3;
-
-    uint32_t acc[4][4] = {};
-    for (int k0 = 0; k0 < 1024; k0 += 32) {
+    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
+    const int wy = warp >> 1, wx = warp & 1;
+    const int grp = blockIdx.z; // 4 layers x 4 independent groups
+    const int g0 = grp * 1024;
+    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
+    int acc[2][4][4] = {};
+    const int g = lane >> 2, t = lane & 3;
+    const uint4* wp = reinterpret_cast<const uint4*>(packed);
+    for (int p = 0; p < 32; ++p) {
         #pragma unroll
-        for (int s = 0; s < 2; ++s) {
-            const int idx = tid + s * 256;
-            const int r = idx >> 3;
-            const int q = (idx & 7) << 2;
-            *reinterpret_cast<uint4*>(&sA[r][q]) =
-                *reinterpret_cast<const uint4*>(raw_w + size_t(bm * 64 + r) * 1024u + k0 + q);
-            *reinterpret_cast<uint4*>(&sB[r][q]) =
-                *reinterpret_cast<const uint4*>(raw_w + size_t(bn * 64 + r) * 1024u + k0 + q);
+        for (int i = 0; i < 4; ++i) {
+            int idx = tid + i * 128;
+            int r = idx >> 3, c = idx & 7;
+            reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(g0+row0+r)*256u+p*8+c];
+            reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(g0+col0+r)*256u+p*8+c];
         }
         __syncthreads();
-
         #pragma unroll
-        for (int ks = 0; ks < 4; ++ks) {
-            const uint32_t a0 = sA[m_off + g8    ][ks * 8 + t4];
-            const uint32_t a1 = sA[m_off + g8 + 8][ks * 8 + t4];
-            const uint32_t a2 = sA[m_off + g8    ][ks * 8 + 4 + t4];
-            const uint32_t a3 = sA[m_off + g8 + 8][ks * 8 + 4 + t4];
+        for (int k = 0; k < 4; ++k) {
+            int kw = k * 8 + t;
+            uint32_t b0[4], b1[4];
             #pragma unroll
-            for (int nt = 0; nt < 4; ++nt) {
-                const uint32_t b0 = sB[n_off + nt * 8 + g8][ks * 8 + t4];
-                const uint32_t b1 = sB[n_off + nt * 8 + g8][ks * 8 + 4 + t4];
+            for (int nj = 0; nj < 4; ++nj) {
+                int br = wx * 32 + nj * 8 + g;
+                b0[nj] = sB[br][kw];
+                b1[nj] = sB[br][kw + 4];
+            }
+            #pragma unroll
+            for (int mi = 0; mi < 2; ++mi) {
+                int ar = wy * 32 + mi * 16 + g;
+                uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw], a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
+                #pragma unroll
+                for (int nj = 0; nj < 4; ++nj) {
+                    int* d = acc[mi][nj];
 #if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
-                asm volatile(
-                    "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
-                    "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {%0, %1, %2, %3};\n"
-                    : "+r"(acc[nt][0]), "+r"(acc[nt][1]), "+r"(acc[nt][2]), "+r"(acc[nt][3])
-                    : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
+                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
+                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
+                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
+                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
 #else
-                (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
-                for (int e = 0; e < 2; ++e) {
-                    const int col_local = n_off + nt * 8 + 2 * t4 + e;
-                    for (int w = 0; w < 8; ++w) {
-                        const uint32_t bw = sB[col_local][ks * 8 + w];
-                        acc[nt][e]     += uint32_t(__popc(sA[m_off + g8    ][ks * 8 + w] & bw));
-                        acc[nt][2 + e] += uint32_t(__popc(sA[m_off + g8 + 8][ks * 8 + w] & bw));
-                    }
-                }
+                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
 #endif
+                }
             }
         }
         __syncthreads();
     }
-
-    const int r0 = bm * 64 + m_off + g8;
-    const int r1 = r0 + 8;
-    const uint32_t oa0 = ones[r0];
-    const uint32_t oa1 = ones[r1];
+    auto q8 = [](int v) -> uint8_t {
+        int q = (v - 15744) >> 2;
+        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
+    };
+    uint8_t* dst = dist_u8 + size_t(grp) * 1024u * 1024u;
     #pragma unroll
-    for (int nt = 0; nt < 4; ++nt) {
-        const int c0 = bn * 64 + n_off + nt * 8 + 2 * t4;
-        const int c1 = c0 + 1;
-        const uint32_t ob0 = ones[c0];
-        const uint32_t ob1 = ones[c1];
-        const uint16_t d00 = (r0 == c0) ? 0u : uint16_t(oa0 + ob0 - 2u * acc[nt][0]);
-        const uint16_t d01 = (r0 == c1) ? 0u : uint16_t(oa0 + ob1 - 2u * acc[nt][1]);
-        const uint16_t d10 = (r1 == c0) ? 0u : uint16_t(oa1 + ob0 - 2u * acc[nt][2]);
-        const uint16_t d11 = (r1 == c1) ? 0u : uint16_t(oa1 + ob1 - 2u * acc[nt][3]);
-        dist[size_t(r0) * 4096 + c0] = d00;
-        dist[size_t(r0) * 4096 + c1] = d01;
-        dist[size_t(r1) * 4096 + c0] = d10;
-        dist[size_t(r1) * 4096 + c1] = d11;
-        if (bm != bn) {
-            dist[size_t(c0) * 4096 + r0] = d00;
-            dist[size_t(c1) * 4096 + r0] = d01;
-            dist[size_t(c0) * 4096 + r1] = d10;
-            dist[size_t(c1) * 4096 + r1] = d11;
+    for (int mi = 0; mi < 2; ++mi) {
+        #pragma unroll
+        for (int nj = 0; nj < 4; ++nj) {
+            int r0 = row0 + wy * 32 + mi * 16 + g;
+            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
+            uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
+            uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
+            if (r0 >= c0) { dst[size_t(r0)*1024+c0] = v0; dst[size_t(c0)*1024+r0] = v0; }
+            if (r0 >= c0+1) { dst[size_t(r0)*1024+c0+1] = v1; dst[size_t(c0+1)*1024+r0] = v1; }
+            if (r0+8 >= c0) { dst[size_t(r0+8)*1024+c0] = v2; dst[size_t(c0)*1024+r0+8] = v2; }
+            if (r0+8 >= c0+1) { dst[size_t(r0+8)*1024+c0+1] = v3; dst[size_t(c0+1)*1024+r0+8] = v3; }
         }
     }
 }
 
-// All 4 hidden layers walk their 4,096-row chains concurrently across 4 SMs (1 barrier/step).
-__global__ void __launch_bounds__(512)
-chain4096_4_kernel(const uint16_t* __restrict__ dist_all, uint16_t* __restrict__ perm_all) {
-    __shared__ uint16_t s_perm[4096];
-    __shared__ uint32_t s_wbest[2][16];
-
-    const uint16_t* dist = dist_all + size_t(blockIdx.x) * 4096u * 4096u;
-    uint16_t* perm_out   = perm_all + size_t(blockIdx.x) * 4096u;
-
-    const int tid = threadIdx.x;
-    const int warp = tid >> 5;
-    const int lane = tid & 31;
-    uint32_t used_mask = (tid == 0) ? 1u : 0u;
-    uint32_t cur = 0;
-    if (tid == 0) s_perm[0] = 0;
-
-    for (int step = 1; step < 4096; ++step) {
-        const int buf = step & 1;
-        const uint4 v = reinterpret_cast<const uint4*>(dist + size_t(cur) * 4096u)[tid];
-        const uint32_t words[4] = {v.x, v.y, v.z, v.w};
+__global__ void __launch_bounds__(64)
+chain1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
+    __shared__ uint32_t s_best[2][2];
+    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
+    const int grp = blockIdx.x, g0 = grp * 1024;
+    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
+    uint16_t used = 0;
+    int cur = 0;
+    for (int t = 0; t < 1024; ++t) {
+        if ((cur >> 4) == tid) {
+            perm[g0 + t] = uint16_t((g0 & 4095) + cur);
+            used |= uint16_t(1u << (cur & 15));
+        }
+        uint4 v = reinterpret_cast<const uint4*>(dgrp + size_t(cur) * 1024u)[tid];
+        uint32_t words[4] = {v.x, v.y, v.z, v.w};
         uint32_t best = 0xffffffffu;
-        #pragma unroll
-        for (int w = 0; w < 4; ++w) {
-            const uint32_t d0 = words[w] & 0xffffu;
-            const uint32_t d1 = words[w] >> 16;
-            if (!(used_mask & (1u << (2 * w)))) {
-                const uint32_t cand = (d0 << 16) | uint32_t(tid * 8 + 2 * w);
-                if (cand < best) best = cand;
-            }
-            if (!(used_mask & (1u << (2 * w + 1)))) {
-                const uint32_t cand = (d1 << 16) | uint32_t(tid * 8 + 2 * w + 1);
-                if (cand < best) best = cand;
+        if (used != 0xffffu) {
+            #pragma unroll
+            for (int w = 0; w < 4; ++w) {
+                uint32_t ww = words[w];
+                #pragma unroll
+                for (int b = 0; b < 4; ++b) {
+                    int bit = w * 4 + b;
+                    if (!(used & (1u << bit))) {
+                        uint32_t d = (ww >> (b * 8)) & 255u;
+                        best = min(best, (d << 10) | uint32_t(tid * 16 + bit));
+                    }
+                }
             }
         }
         best = __reduce_min_sync(0xffffffffu, best);
-        if (lane == 0) s_wbest[buf][warp] = best;
+        if (lane == 0) s_best[t & 1][warp] = best;
         __syncthreads();
-
-        const uint32_t key = s_wbest[buf][lane & 15];
-        cur = __reduce_min_sync(0xffffffffu, key) & 0xffffu;
-        if ((cur >> 3) == uint32_t(tid)) {
-            used_mask |= 1u << (cur & 7u);
-            s_perm[step] = uint16_t(cur);
-        }
-    }
-    __syncthreads();
-
-    // Disjoint 4-tuple middle-swap passes shifting similarity into high-weight (2i, 2i+1) even pairs.
-    for (int pass = 0; pass < 4; ++pass) {
-        for (int parity = 0; parity < 2; ++parity) {
-            for (int pair_idx = tid * 2 + parity; pair_idx + 1 < 2048; pair_idx += 1024) {
-                const uint16_t a = s_perm[2 * pair_idx];
-                const uint16_t b = s_perm[2 * pair_idx + 1];
-                const uint16_t c = s_perm[2 * pair_idx + 2];
-                const uint16_t d = s_perm[2 * pair_idx + 3];
-                const uint32_t before = uint32_t(dist[size_t(a) * 4096u + b]) + uint32_t(dist[size_t(c) * 4096u + d]);
-                const uint32_t after  = uint32_t(dist[size_t(a) * 4096u + c]) + uint32_t(dist[size_t(b) * 4096u + d]);
-                if (after < before) {
-                    s_perm[2 * pair_idx + 1] = c;
-                    s_perm[2 * pair_idx + 2] = b;
-                }
-            }
-            __syncthreads();
-        }
-    }
-
-    for (int i = tid; i < 4096; i += 512) {
-        perm_out[i] = s_perm[i];
+        cur = int(min(s_best[t & 1][0], s_best[t & 1][1]) & 1023u);
     }
 }
 
@@ -838,8 +784,7 @@ repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_
             out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
         }
     }
-    const int swizzled_pb0 = (vec ^ (t & 7)) * 16;
-    *reinterpret_cast<uint4*>(dst_w + (size_t(panel) * 4096u + size_t(t)) * 128u + swizzled_pb0) =
+    *reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t,panel*128+vec*16)) =
         make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
 }
 
@@ -860,12 +805,13 @@ pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__
 // first kDigestUnits threads continue into the serial SHA compression chain.
 constexpr int kDigestThreads = TPOW_AUX_OVERLAP ? 512 : 64;
 constexpr int kDigestUnits = TPOW_AUX_OVERLAP ? 128 : 64;
-constexpr int kDigestSmem = kDigestUnits * 129 * sizeof(uint32_t);
+// Digest vectorization adapted from 4d577876-d770-4578-81dd-95222ae6c7e1.
+constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
 __global__ void __launch_bounds__(kDigestThreads)
 head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                    const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                    uint8_t* __restrict__ out) {
-    extern __shared__ uint32_t sy[][129];
+    extern __shared__ __align__(16) uint32_t sy[][132];
     __shared__ uint32_t sb[32];
     const int tid = threadIdx.x;
     if (tid < 32) sb[tid] = b5[tid];
@@ -885,7 +831,7 @@ head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
     }
     __syncthreads();
     if (uint32_t(tid) < cnt) {
-        uint8_t dig[16];
+        alignas(16) uint8_t dig[16];
         tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
         reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
     }
@@ -922,15 +868,19 @@ struct LayerDev {
 };
 
 struct State {
+    bool use_host = false;
+    amx::Model *device_model = nullptr, *host_model = nullptr;
+    cudaEvent_t host_ready = nullptr;
+
     tpow_params_t p{};
     cudaStream_t stream = nullptr;
     cudaStream_t side = nullptr;
-#if TPOW_SIDE_TOPO >= 2
+#if TPOW_SIDE_TOPO == 2
     cudaStream_t side_mid = nullptr;
     cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
 #endif
     cudaStream_t aux = nullptr;
-    cudaEvent_t side_done = nullptr, launched = nullptr;
+    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
     cudaEvent_t w_ready[6] = {};
 #if TPOW_AUX_OVERLAP
     cudaEvent_t prepared[2] = {}, partials_ready[2] = {};
@@ -944,8 +894,7 @@ struct State {
     LayerDev layers[6];
     int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
     uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
-    uint16_t* ones = nullptr;     // 4 x 8 KiB row popcount scratch
-    uint16_t* dist = nullptr;     // 4 x 32 MiB 4096x4096 Hamming distance scratch
+    uint8_t* dist = nullptr;      // 16 x 1024 x 1024 clipped distances
     uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
     uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
     uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
@@ -977,10 +926,8 @@ int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
     if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
     if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;
 
-    row_popc4_kernel<<<dim3(512, 4), 256, 0, st>>>(reinterpret_cast<const uint32_t*>(S.raw_w), S.ones);
-    bmma_dist4096_4_kernel<<<dim3(64, 64, 4), 256, 0, st>>>(
-        reinterpret_cast<const uint32_t*>(S.raw_w), S.ones, S.dist);
-    chain4096_4_kernel<<<4, 512, 0, st>>>(S.dist, S.perm);
+    bmma_dist1024_u8<<<dim3(16,16,16),128,0,st>>>(S.raw_w,S.dist);
+    chain1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
     repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
         S.raw_w, S.raw_b, S.perm,
         S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
@@ -1000,13 +947,14 @@ int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
 }
 
 // One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
-int run_grid(int buf, int g, bool wait_weights) {
+template<bool Full>
+int specialized_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
     const unsigned off = unsigned(g) * (kRows / 16);
     if (wait_weights && g == 0) {
         CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
     }
 #if TPOW_EMBED_V4
-    if (S.embed_op[buf].run(S.stream, g * kRows) != 0) return -1;
+    if (S.embed_op[buf].run(S.stream, g * kRows, steps * 1584) != 0) return -1;
 #else
     embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
         S.x0[buf] + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
@@ -1018,6 +966,11 @@ int run_grid(int buf, int g, bool wait_weights) {
             if (j == 3) CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
         }
 
+        CK(cudaEventRecord(S.input_ready, S.stream));
+        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
+#if TPOW_SIDE_TOPO == 2
+        CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
+#endif
         const bool head = j == 3;
         int8_t* y = S.act[1 - (j & 1)];
         uint32_t* part = S.part[buf] + size_t(off) * 512u;
@@ -1031,14 +984,14 @@ int run_grid(int buf, int g, bool wait_weights) {
         cfg.stream = S.stream;
         cfg.attrs = &attr;
         cfg.numAttrs = 1;
-        auto mainK = S.use_cluster16 ? (head ? hidden<2, 8, true> : hidden<2, 8, false>)
-                                     : (head ? hidden<2, 4, true> : hidden<2, 4, false>);
+        auto mainK = S.use_cluster16 ? (head ? hidden<Full, 2, 8, true> : hidden<Full, 2, 8, false>)
+                                     : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
         CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
-                              (const uint2*)S.w5p, part));
+                              (const uint2*)S.w5p, part, steps));
         // Both branches fork from launch admission, not main completion or
         // each other. The next layer consumes all three grids' outputs.
-#if TPOW_SIDE_TOPO >= 2
-        // Admit 1x8 into GPC 7 before 6x(1x2) claims remaining pairs (prevents GPC-7 fragmentation).
+#if TPOW_SIDE_TOPO == 2
+        // Admit 2x4 into GPC 7 before 6x(1x2) claims remaining pairs (prevents GPC-7 fragmentation).
         CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
         cudaLaunchAttribute mattr{};
         mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
@@ -1050,20 +1003,20 @@ int run_grid(int buf, int g, bool wait_weights) {
         mcfg.stream = S.side_mid;
         mcfg.attrs = &mattr;
         mcfg.numAttrs = 1;
-        auto midK = head ? hidden<kMidM, kMidN, true, true> : hidden<kMidM, kMidN, false, true>;
+        auto midK = head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>;
         CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
-                              (const uint2*)S.w5p, part));
+                              (const uint2*)S.w5p, part, steps));
         CK(cudaEventRecord(S.mid_done, S.side_mid));
         CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
 #else
         CK(cudaStreamWaitEvent(S.side, S.launched, 0));
 #endif
-        auto sideK = head ? hidden<kSideM, kSideN, true> : hidden<kSideM, kSideN, false>;
+        auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
         sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
-            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part);
+            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, steps);
         CK(cudaGetLastError());
         CK(cudaEventRecord(S.side_done, S.side));
-#if TPOW_SIDE_TOPO >= 2
+#if TPOW_SIDE_TOPO == 2
         CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
 #endif
         CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
@@ -1071,6 +1024,11 @@ int run_grid(int buf, int g, bool wait_weights) {
     return 0;
 }
 
+int run_grid(int buf, int g, bool wait_weights, unsigned steps=kTilesPerBlock) {
+    return steps==kTilesPerBlock ? specialized_grid<true>(buf,g,wait_weights,kTilesPerBlock)
+                                  : specialized_grid<false>(buf,g,wait_weights,steps);
+}
+
 #if TPOW_GRID_GRAPHS
 void destroy_grid_graphs() {
     for (auto& bundle : S.grid_graph) {
@@ -1111,6 +1069,63 @@ void try_capture_grid_graphs() {
 }
 #endif
 
+// Generate AMX panels on the auxiliary stream. A half warp writes 16
+// neighboring output channels of one 4-byte K group. This second PRG
+// pass keeps the main GPU kernels and the non-AMX path unchanged.
+__global__ void __launch_bounds__(256)
+pack_amx(PrgMidstate mw, PrgMidstate mb, unsigned stripes, unsigned blocks, unsigned out,
+         uint32_t* packed, uint32_t* bias) {
+    const unsigned index = blockIdx.x * blockDim.x + threadIdx.x;
+    uint32_t words[8];
+    if (index < blocks) {
+        const unsigned lane = index % 32;
+        const unsigned tile = index / 32;
+        const unsigned row = tile / stripes * 32 + lane;
+        const unsigned counter = row * stripes + tile % stripes;
+        tpow::prg_block_mid(mw, counter, words);
+        const unsigned base = (tile / 2) * 512 + (lane / 16) * 256 +
+                              (tile % 2) * 128 + lane % 16;
+        #pragma unroll
+        for (int i = 0; i < 8; ++i) packed[base + i * 16] = tpow::bswap32(words[i]);
+    } else if (index - blocks < out / 8) {
+        const unsigned counter = index - blocks;
+        tpow::prg_block_mid(mb, counter, words);
+        #pragma unroll
+        for (int i = 0; i < 8; ++i) {
+            uint32_t b=tpow::bswap32(words[i]);
+            b*=tpow::Q_MUL;
+            bias[counter*8+i]=b;
+        }
+    }
+}
+
+int prepare_host(const SeedWords& sw) {
+    for (int l = 0; l < 6; ++l) {
+        const unsigned in = amx::in_width(l), out = amx::out_width(l);
+        const unsigned blocks = in * out / 32;
+        pack_amx<<<(blocks + out / 8 + 255) / 256, 256, 0, S.aux>>>(
+            tpow::make_prg_midstate(sw, tpow::stream_w(l)),
+            tpow::make_prg_midstate(sw, tpow::stream_b(l)),
+            in / 32, blocks, out,
+            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)),
+            S.device_model->b + l * amx::width);
+        CK(cudaGetLastError());
+    }
+    CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
+                       cudaMemcpyDeviceToHost, S.aux));
+    CK(cudaEventRecord(S.host_ready, S.aux));
+    return 0;
+}
+
+struct HostTail {
+    bool running = false;
+    ~HostTail() { if (running) amx::join(); }
+    unsigned finish() {
+        running = false;
+        return amx::join();
+    }
+};
+
 int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
     // Only generate counters for valid units, even at the 2^59 boundary.
     // Full-grid padding reads initialized X0 and reduces into private, ignored partials.
@@ -1133,6 +1148,12 @@ int prepare_batch(const SeedWords& sw, uint64_t first, unsigned valid, int buf,
 
 int run_grids(int buf, unsigned valid, bool wait_weights) {
     for (int g = 0; unsigned(g) * (kRows / 16) < valid; ++g) {
+        const unsigned left=valid-unsigned(g)*(kRows/16);
+        if (left<kRows/16 && TPOW_EMBED_V4) {
+            static_assert(kTilesPerBlock==128 && kRows==202752);
+            if (run_grid(buf,g,wait_weights,8*((left+791)/792))) return -1;
+            continue;
+        }
 #if TPOW_GRID_GRAPHS
         // The first grid alone consumes per-layer model readiness events.
         if (S.has_grid_graphs && !(wait_weights && g == 0)) {
@@ -1178,8 +1199,7 @@ extern "C" int tpow_init(const tpow_params_t* params) {
     }
     CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
     CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
-    CK(cudaMalloc(&S.ones,  size_t(4) * 4096 * sizeof(uint16_t)));
-    CK(cudaMalloc(&S.dist,  size_t(4) * 4096 * 4096 * sizeof(uint16_t)));
+    CK(cudaMalloc(&S.dist,size_t(16)*1024*1024*sizeof(uint8_t)));
     CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
     CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
     for (int buf = 0; buf < kBuffers; ++buf) {
@@ -1201,28 +1221,36 @@ extern "C" int tpow_init(const tpow_params_t* params) {
         CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
         CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
     }
+    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
     CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
-#if TPOW_SIDE_TOPO >= 2
+#if TPOW_SIDE_TOPO == 2
     CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
     CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
     CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
-    CK(cudaFuncSetAttribute(hidden<kMidM, kMidN, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
-    CK(cudaFuncSetAttribute(hidden<kMidM, kMidN, true, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
 #endif
     CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));
 
-    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
-    CK(cudaFuncSetAttribute(hidden<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
-    CK(cudaFuncSetAttribute(hidden<kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
-    CK(cudaFuncSetAttribute(hidden<2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<false, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<true, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
+
+    CK(cudaFuncSetAttribute(hidden<true, 2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
 
     // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
     S.use_cluster16 = false;
 #if !TPOW_FORCE_PORTABLE_CLUSTER
-    if (cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
-        cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
-        cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
-        cudaFuncSetAttribute(hidden<2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
+    if (cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<true, 2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<true, 2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<false, 2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
+        cudaFuncSetAttribute(hidden<false, 2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
         cudaLaunchConfig_t probe_cfg{};
         probe_cfg.gridDim = kMainBlocks;
         probe_cfg.blockDim = 384;
@@ -1233,8 +1261,8 @@ extern "C" int tpow_init(const tpow_params_t* params) {
         probe_cfg.attrs = &probe_attr;
         probe_cfg.numAttrs = 1;
         int num_clusters = 0;
-        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8>, &probe_cfg) == cudaSuccess &&
-            num_clusters >= 7) {
+        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, 2, 8>, &probe_cfg) == cudaSuccess &&
+            num_clusters >= (kMainBlocks / 16)) {
             S.use_cluster16 = true;
         }
     }
@@ -1276,6 +1304,24 @@ extern "C" int tpow_init(const tpow_params_t* params) {
         destroy_grid_graphs();
     }
 #endif
+    if (amx::supported()) {
+        // The untimed dummy model checks both the packing path and the
+        // two-thread arithmetic before either is trusted for a real seed.
+        if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
+            cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
+            cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
+                == cudaSuccess) {
+            if (prepare_host(sw)) return -1;
+            CK(cudaEventSynchronize(S.host_ready));
+            S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
+        }
+        if (!S.use_host) {
+            (void)cudaGetLastError();
+            if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
+            if (S.host_model) (void)cudaFreeHost(S.host_model);
+            if (S.device_model) (void)cudaFree(S.device_model);
+        }
+    }
     return 0;
 }
 
@@ -1287,18 +1333,35 @@ extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_
     SeedWords sw = tpow::seed_words(seed);
     DigestMidstate dmid = tpow::make_digest_midstate(sw);
 
-    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
+    HostTail host;
+    const bool assist=S.use_host && n_units>=4*kBatchUnits;
+    if (assist) amx::begin(seed,first_unit+n_units,n_units);
+    unsigned suffix=0;
+    uint64_t gpu_units=n_units;
+    uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
     auto count = [&](uint64_t b) {
-        uint64_t left = n_units - b * kBatchUnits;
+        uint64_t left = gpu_units - b * kBatchUnits;
         return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
     };
 #if TPOW_AUX_OVERLAP
-    // Prime before model generation so the first embed waits for W0, not W5.
+    // Prepare input on aux while the model is built on the high-priority stream.
     if (prepare_batch(sw, first_unit, count(0), 0, S.aux)) return -1;
 #endif
-    if (make_model(sw, S.aux, true)) return -1;
+    if (make_model(sw, S.stream, true)) return -1;
+    if (assist && prepare_host(sw)) return -1;
 
     for (uint64_t b = 0; b <= n_batches; ++b) {
+        // A prepared but unlaunched last batch may shrink. Launches that
+        // already own GPU output are never shortened retrospectively.
+        if (host.running && b<n_batches) {
+            const uint64_t left=n_units-b*kBatchUnits;
+            if (left<=kBatchUnits+amx::max_units && left<=kBatchUnits+amx::completed()) {
+                const unsigned done=host.finish();
+                suffix=done>left ? unsigned(left) : done;
+                gpu_units=n_units-suffix;
+                n_batches=b+(gpu_units>b*kBatchUnits);
+            }
+        }
         if (b < n_batches) {
             const uint64_t first = first_unit + b * kBatchUnits;
             const int slot = int(b & 1), buf = slot % kBuffers;
@@ -1309,6 +1372,11 @@ extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_
             if (prepare_batch(sw, first, valid, buf, S.stream)) return -1;
 #endif
             if (run_grids(buf, valid, b == 0)) return -1;
+            if (assist && !b) {
+                CK(cudaEventSynchronize(S.host_ready));
+                amx::launch(S.host_model);
+                host.running=true;
+            }
 #if TPOW_AUX_OVERLAP
             CK(cudaEventRecord(S.partials_ready[buf], S.stream));
             // FIFO on aux: digest(b-1) -> prepare(b+1) -> digest(b).
@@ -1327,9 +1395,11 @@ extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_
         if (b > 0) {
             const uint64_t pb = b - 1;
             CK(cudaEventSynchronize(S.done[pb & 1]));
+            if(host.running) amx::observe(n_units,(pb+1)*kBatchUnits,kBatchUnits,kRows/16);
             const unsigned k = count(pb);
             if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
         }
     }
+    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
     return 0;
 }
diff --git a/solvers/h100-nvl/wire_layout.h b/solvers/h100-nvl/wire_layout.h
new file mode 100644
index 0000000..52d0308
--- /dev/null
+++ b/solvers/h100-nvl/wire_layout.h
@@ -0,0 +1,58 @@
+#pragma once
+#include <stdint.h>
+#ifndef TPOW_X_SWIZZLE
+#define TPOW_X_SWIZZLE 64
+#endif
+#ifndef TPOW_W_SWIZZLE
+#define TPOW_W_SWIZZLE 32
+#endif
+#ifdef __CUDACC__
+#define WIRE_HD __host__ __device__
+#else
+#define WIRE_HD
+#endif
+namespace wire {
+static_assert(TPOW_X_SWIZZLE==128 || TPOW_X_SWIZZLE==64 || TPOW_X_SWIZZLE==32);
+static_assert(TPOW_W_SWIZZLE==128 || TPOW_W_SWIZZLE==64 || TPOW_W_SWIZZLE==32);
+// One 32 KiB tile remains a single linear multicast. Planes start on
+// 8 KiB boundaries. The K-major swizzle XORs byte bits starting at 4
+// with the corresponding bits starting at 7 (PTX Swizzle<B,4,3>).
+template<unsigned W>
+WIRE_HD constexpr unsigned panel_byte(unsigned r,unsigned k) {
+    const unsigned x=(k/W)*256*W + r*W + k%W;
+    return x ^ ((x>>3)&(W-16));
+}
+template<unsigned W>
+WIRE_HD constexpr unsigned address(unsigned row,unsigned packed_k) {
+    return (packed_k/128*4096+row/256*256)*128 + panel_byte<W>(row%256,packed_k%128);
+}
+template<unsigned W>
+WIRE_HD constexpr unsigned prg_vector(unsigned off,unsigned i) {
+    if constexpr(W==128) return ((off&~63u)+16*i)^((off>>3)&112);
+    return (off&~32767u)+panel_byte<W>((off>>7)&255,(off&64)+16*i);
+}
+template<unsigned W>
+WIRE_HD constexpr uint64_t descriptor_high() {
+    return ((W==128?1ull:W==64?2ull:3ull)<<62)|(uint64_t(W/2)<<32);
+}
+// W planes span a CTA, X planes span one warpgroup. Both descriptors
+// encode the starting address in units of 16 bytes.
+template<unsigned W,unsigned Rows=256>
+WIRE_HD constexpr unsigned mma_step(unsigned j) {
+    return (j*32/W)*Rows*(W/16)+(j*32%W)/16;
+}
+// Each 64x128 group occupies 8192 bytes. The store at row + 8
+// uses the same XOR and advances exactly 8*X bytes within its plane.
+template<unsigned X>
+WIRE_HD constexpr unsigned xvec(unsigned r,unsigned v) {
+    const unsigned x=r/64*8192+(v*16/X)*64*X+(r%64)*X+(v*16%X);
+    return x ^ ((x>>3)&(X-16));
+}
+WIRE_HD constexpr unsigned packed(unsigned k) {
+    return (k&~63u)+(k&6)*8+((k>>2)&14)+(k&1);
+}
+WIRE_HD constexpr unsigned logical(unsigned k) {
+    return (k&~63u)+(k&14)*4+((k>>3)&6)+(k&1);
+}
+}
+#undef WIRE_HD
