#pragma once
#include "amx.h"

#ifndef TPOW_VNNI_DEBIT_RECOVER
#define TPOW_VNNI_DEBIT_RECOVER 1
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
inline int pause_ns(uint64_t w0, uint64_t p0, uint64_t w, uint64_t p, bool vnni = false) {
    if (!w0 || !p0 || w<w0 || p<p0) return -1;
    const Wide elapsed=w-w0, used=p-p0;
    const unsigned tgt_pct = vnni ? unsigned(vnni_target) : unsigned(target);
    const unsigned cap_pct = vnni ? unsigned(vnni_cap) : 179u;
    const uint64_t grace_ns = vnni ? 1000000000ull : 50000000ull;
    const uint64_t res_ns = vnni ? 1500000ull : reserve;
    const Wide max_dt = vnni ? 400000u : 800000u;
    if (elapsed>=grace_ns && used*100>=elapsed*cap_pct)
        return (vnni && TPOW_VNNI_DEBIT_RECOVER) ? 800000 : -1;
    const Wide wake=((used+res_ns)*100+tgt_pct-1)/tgt_pct;
    if (elapsed>=wake) return 0;
    const Wide dt=wake-elapsed;
    return dt>=max_dt ? int(max_dt) : int(dt);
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
// Prefer distinct physical cores on the same socket (local NUMA for Model::w)
// and separate L3/CCD caches when available (EPYC 9654: 2x32 MiB dedicated L3
// + 3.7 GHz boost; Xeon SPR: same-socket shared 105 MiB L3). Falls back cleanly
// when /sys topology is masked; workers additionally verify CPUID physical IDs.
inline bool select(const Core* cpus, int count, int* ids, int wanted=threads) {
    Core selected[4];
    int n=0;
    for (int pass=0;pass<7;++pass) for (int i=0;i<count;++i) {
        Core a=cpus[i];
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
