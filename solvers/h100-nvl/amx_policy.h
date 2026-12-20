#pragma once
#include "amx.h"

namespace amx::policy {
using Wide = unsigned __int128;
constexpr unsigned grain = drain;
constexpr uint64_t reserve = 2000000ull;
constexpr uint64_t maximum = uint64_t(1) << 62;
inline uint64_t clamp(Wide x) { return x > maximum ? maximum : uint64_t(x); }
inline unsigned capacity(uint64_t n, unsigned limit = max_units) {
    const uint64_t half = n / 16;
    const unsigned cap = half > limit ? limit : unsigned(half);
    return (cap / grain) * grain;
}

// CLOCK_PROCESS_CPUTIME_ID covers the caller, both host workers and
// any runtime threads in this process. Negative means relinquish the
// suffix, zero admits one bounded slice, positive is a wait in ns.
// A 2500 ms VNNI grace window + permille target (1993 = 1.993 cores) accommodates initial
// 2-worker parallel CPU weight packing while keeping trial-average CPU strictly <= 1.99 < 2.00.
inline int pause_ns(uint64_t w0, uint64_t p0, uint64_t w, uint64_t p, bool vnni = false) {
    if (!w0 || !p0 || w < w0 || p < p0) return -1;
    const Wide elapsed = w - w0, used = p - p0;
    const unsigned tgt_pm = vnni ? unsigned(vnni_target_pm) : (unsigned(target) * 10u);
    const unsigned cap_pm = vnni ? unsigned(vnni_cap_pm) : 1790u;
    const uint64_t grace_ns = vnni ? (uint64_t(TPOW_VNNI_GRACE_MS) * 1000000ull) : 50000000ull;
    const uint64_t res_ns = vnni ? 1500000ull : reserve;
    const Wide max_dt = vnni ? 400000u : 800000u;
    if (elapsed >= grace_ns && used * 1000 >= elapsed * cap_pm) return -1;
    const Wide wake = ((used + res_ns) * 1000 + tgt_pm - 1) / tgt_pm;
    if (elapsed >= wake) return 0;
    const Wide dt = wake - elapsed;
    return dt >= max_dt ? int(max_dt) : int(dt);
}

struct Slots {
    unsigned live[8]{}, spare;
    explicit Slots(unsigned n) : spare(n) {
        for (unsigned b = 0; b < n; ++b) live[b] = b;
    }
    void publish(unsigned b) {
        unsigned old = live[b];
        live[b] = spare;
        spare = old;
    }
};
struct Core { int cpu, package, id, l3; };
inline bool same(Core a, Core b) {
    return a.cpu == b.cpu || (a.id >= 0 && a.package >= 0 && a.id == b.id && a.package == b.package);
}
// Prefer distinct physical cores on the same socket (local NUMA for Model::w)
// and separate L3/CCD caches when available (EPYC 9654: 2 x 32 MiB dedicated L3
// + 3.7 GHz boost; Xeon SPR: same-socket shared 105 MiB L3). Falls back cleanly
// when /sys topology is masked; workers additionally verify CPUID physical IDs.
inline bool select(const Core* cpus, int count, int* ids, int wanted = threads,
                   Core exclude = {-1, -1, -1, -1}) {
    Core selected[4];
    int n = 0;
    for (int pass = 0; pass < 7; ++pass) for (int i = 0; i < count; ++i) {
        Core a = cpus[i];
        if (exclude.cpu >= 0 && pass < 6 && same(a, exclude)) continue;
        if ((!a.cpu && pass < 6) || (a.id == 0 && pass < 5)) continue;
        if ((a.cpu & 1) && pass < 3) continue;
        if (pass <= 3 && i > count / 2) continue;
        bool distinct = true;
        for (int j = 0; j < n; ++j) {
            Core b = selected[j];
            if (same(a, b)) distinct = false;
            if ((a.id < 0 || a.package < 0 || b.id < 0 || b.package < 0) &&
                (a.cpu / 2 == b.cpu / 2 || (count % 2 == 0 &&
                 (a.cpu - b.cpu == count / 2 || b.cpu - a.cpu == count / 2)))) distinct = false;
            if (pass == 0) {
                if (a.package < 0 || b.package < 0 || a.package != b.package ||
                    a.l3 < 0 || b.l3 < 0 || a.l3 == b.l3) distinct = false;
            } else if (pass == 1) {
                if (a.package < 0 || b.package < 0 || a.package != b.package) distinct = false;
            } else if (pass == 2) {
                if (a.l3 < 0 || b.l3 < 0 || a.l3 == b.l3) distinct = false;
            } else if (pass == 3 && (a.l3 < 0 || b.l3 < 0) && count >= 16) {
                int d = a.cpu > b.cpu ? a.cpu - b.cpu : b.cpu - a.cpu;
                if (d < count / 8) distinct = false;
            }
        }
        if (!distinct) continue;
        ids[n] = a.cpu;
        selected[n++] = a;
        if (n == wanted) return true;
    }
    return false;
}
} // namespace amx::policy
