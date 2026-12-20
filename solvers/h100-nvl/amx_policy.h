#pragma once
#include "amx.h"

#ifndef TPOW_CPU_EXCL_SELF
#define TPOW_CPU_EXCL_SELF 1
#endif
#if TPOW_CPU_EXCL_SELF && defined(__linux__) && !defined(T8_FREESTANDING)
#include <sched.h>
#include <stdio.h>
#endif

namespace amx::policy {
using Wide = unsigned __int128;
constexpr unsigned grain = drain;
constexpr uint64_t reserve = 2000000ull;
constexpr uint64_t maximum = uint64_t(1) << 62;
inline uint64_t clamp(Wide x) { return x > maximum ? maximum : uint64_t(x); }
inline unsigned capacity(uint64_t n) {
    return unsigned((n/16 > max_units ? max_units : n/16) / grain) * grain;
}

// CLOCK_PROCESS_CPUTIME_ID covers the caller, both AMX workers and
// any runtime threads in this process. Negative means relinquish the
// suffix, zero admits one bounded slice, positive is a wait in ns.
// No prediction about later GPU work enters this calculation.
#ifndef TPOW_VNNI_TARGET_PM
#define TPOW_VNNI_TARGET_PM 1993
#endif
#ifndef TPOW_VNNI_CAP_PM
#define TPOW_VNNI_CAP_PM 2025
#endif

inline int pause_ns(uint64_t w0, uint64_t p0, uint64_t w, uint64_t p, bool vnni = false) {
    if (!w0 || !p0 || w<w0 || p<p0) return -1;
    const Wide elapsed=w-w0, used=p-p0;
    if (!vnni) {
        if (elapsed>=50000000ull && used*100>=elapsed*179u) return -1;
        const Wide wake=((used+reserve)*100+unsigned(target)-1)/unsigned(target);
        if (elapsed>=wake) return 0;
        const Wide dt=wake-elapsed;
        return dt>=800000u ? 800000 : int(dt);
    }
    const unsigned tgt_pm = (elapsed < 8000000000ull) ? unsigned(TPOW_VNNI_TARGET_PM) : 1992u;
    const uint64_t grace_ns = uint64_t(TPOW_VNNI_GRACE_MS) * 1000000ull;
    constexpr uint64_t res_ns = 1200000ull;
    constexpr Wide max_dt = 250000u;
    if (elapsed >= grace_ns && used * 1000u >= elapsed * unsigned(TPOW_VNNI_CAP_PM)) return -1;
    const Wide wake = ((used + res_ns) * 1000u + tgt_pm - 1u) / tgt_pm;
    if (elapsed >= wake) return 0;
    const Wide dt = wake - elapsed;
    return dt >= max_dt ? int(max_dt) : int(dt);
}

struct Slots {
    unsigned live[8]{}, spare;
    explicit Slots(unsigned n):spare(n) {
        for (unsigned b=0;b<n;++b) live[b]=b;
    }
    void publish(unsigned b) {
        unsigned old=live[b];
        live[b]=spare;
        spare=old;
    }
};
struct Core { int cpu, package, id, l3; };
inline bool same(Core a, Core b) {
    return a.cpu==b.cpu || (a.id>=0 && a.package>=0 && a.id==b.id && a.package==b.package);
}
#if TPOW_CPU_EXCL_SELF && defined(__linux__) && !defined(T8_FREESTANDING)
inline int read_siblings(int cpu, int* out, int cap) {
    if (cpu < 0 || cap <= 0) return 0;
    char path[128];
    snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/topology/thread_siblings_list", cpu);
    FILE* f = fopen(path, "r");
    if (!f) return 0;
    char buf[256];
    int n = 0;
    if (fgets(buf, sizeof(buf), f)) {
        const char* p = buf;
        while (*p && n < cap) {
            while (*p == ' ' || *p == ',' || *p == '\t') ++p;
            if (*p < '0' || *p > '9') break;
            int lo = 0;
            while (*p >= '0' && *p <= '9') lo = lo * 10 + (*p++ - '0');
            int hi = lo;
            if (*p == '-') {
                ++p;
                hi = 0;
                while (*p >= '0' && *p <= '9') hi = hi * 10 + (*p++ - '0');
            }
            for (int c = lo; c <= hi && n < cap; ++c) out[n++] = c;
            while (*p && *p != ',' && *p != '\n') ++p;
        }
    }
    fclose(f);
    return n;
}
#endif
// Prefer distinct physical cores on the same socket (local NUMA for Model::w)
// and separate L3/CCD caches when available (EPYC 9654: 2x32 MiB dedicated L3
// + 3.7 GHz boost; Xeon SPR: same-socket shared 105 MiB L3). Falls back cleanly
// when /sys topology is masked; workers additionally verify CPUID physical IDs.
inline bool select(const Core* cpus, int count, int* ids, int wanted=threads) {
#if TPOW_CPU_EXCL_SELF && defined(__linux__) && !defined(T8_FREESTANDING)
    const int self_cpu = sched_getcpu();
    int self_sibs[8];
    const int n_self_sibs = read_siblings(self_cpu, self_sibs, 8);
    Core self_core{self_cpu, -1, -1, -1};
    if (self_cpu >= 0) {
        for (int i = 0; i < count; ++i) {
            if (cpus[i].cpu == self_cpu) { self_core = cpus[i]; break; }
        }
    }
    auto is_self = [&](Core a) -> bool {
        if (self_cpu < 0) return false;
        if (a.cpu == self_cpu) return true;
        for (int k = 0; k < n_self_sibs; ++k)
            if (a.cpu == self_sibs[k]) return true;
        if (same(a, self_core)) return true;
        if (n_self_sibs == 0 &&
            (a.id < 0 || a.package < 0 || self_core.id < 0 || self_core.package < 0) &&
            (a.cpu / 2 == self_cpu / 2 || (count % 2 == 0 &&
             (a.cpu - self_cpu == count / 2 || self_cpu - a.cpu == count / 2))))
            return true;
        return false;
    };
#endif
    Core selected[4];
    int n=0;
    for (int pass=0;pass<7;++pass) for (int i=0;i<count;++i) {
        Core a=cpus[i];
#if TPOW_CPU_EXCL_SELF && defined(__linux__) && !defined(T8_FREESTANDING)
        if (pass < 6 && is_self(a)) continue;
#endif
        if ((!a.cpu && pass<6) || (a.id==0 && pass<5)) continue;
        if ((a.cpu&1) && pass<3) continue;
        if (pass<=3 && i>count/2) continue;
        bool distinct=true;
        for (int j=0;j<n;++j) {
            Core b=selected[j];
            if (same(a,b)) distinct=false;
            if ((a.id<0 || a.package<0 || b.id<0 || b.package<0) &&
                (a.cpu/2==b.cpu/2 || (count%2==0 &&
                 (a.cpu-b.cpu==count/2 || b.cpu-a.cpu==count/2)))) distinct=false;
            if (pass==0) {
                // Ideal for multi-CCD EPYC: same package (local NUMA) + separate L3/CCD!
                if (a.package<0 || b.package<0 || a.package!=b.package ||
                    a.l3<0 || b.l3<0 || a.l3==b.l3) distinct=false;
            } else if (pass==1) {
                // Ideal for monolithic-L3 Xeon: same package (local NUMA + shared L3)
                if (a.package<0 || b.package<0 || a.package!=b.package) distinct=false;
            } else if (pass==2) {
                // Separate L3 across sockets if single-CCD cpuset on socket 0
                if (a.l3<0 || b.l3<0 || a.l3==b.l3) distinct=false;
            } else if (pass==3 && (a.l3<0 || b.l3<0) && count>=16) {
                // Masked /sys fallback: spread by >= count/8 to land on separate CCDs
                int d = a.cpu > b.cpu ? a.cpu - b.cpu : b.cpu - a.cpu;
                if (d < count / 8) distinct=false;
            }
        }
        if (!distinct) continue;
        ids[n]=a.cpu;
        selected[n++]=a;
        if (n==wanted) return true;
    }
    return false;
}
} // namespace amx::policy
