#pragma once

#include "amx.h"

namespace amx::policy {

using Wide = unsigned __int128;

constexpr uint64_t reserve = 4000000ull;  // 4 ms CPU-time safety buffer
constexpr uint64_t maximum = uint64_t(1) << 62;

inline uint64_t clamp(Wide x) { return x > maximum ? maximum : uint64_t(x); }

inline unsigned capacity(uint64_t n) {
    const uint64_t cap = (n / 16u > uint64_t(max_units)) ? uint64_t(max_units) : (n / 16u);
    return unsigned(cap / grain) * grain;
}

// CLOCK_PROCESS_CPUTIME_ID covers the main thread, both VNNI workers, and any
// CUDA runtime threads in this process.
//   < 0 : hard ceiling reached -> permanently stop CPU suffix
//   = 0 : within budget -> execute next bounded slice
//   > 0 : sleep duration in nanoseconds to hold average cores at target/100
inline int pause_ns(uint64_t w0, uint64_t p0, uint64_t w, uint64_t p) {
    if (!w0 || !p0 || w < w0 || p < p0) return -1;
    const Wide elapsed = w - w0;
    const Wide used = p - p0;
    // Fail-closed hard ceiling after 50 ms so average cores never approach 2.00.
    if (elapsed >= 50000000ull && used * 100u >= elapsed * unsigned(ceiling)) return -1;
    const Wide wake = ((used + reserve) * 100u + unsigned(target) - 1u) / unsigned(target);
    if (elapsed >= wake) return 0;
    const Wide dt = wake - elapsed;
    return dt >= 800000u ? 800000 : int(dt);
}

struct Core {
    int cpu;
    int package;
    int id;
    int l3;
};

inline bool same_physical(Core a, Core b) {
    return a.cpu == b.cpu ||
           (a.id >= 0 && a.package >= 0 && a.id == b.id && a.package == b.package);
}

// Select `wanted` distinct physical cores, preferring cores sharing the same L3 cache
// (same CCD on AMD EPYC 9654 so 16 MiB W_l stays shared in 32 MiB L3), avoiding CPU 0
// and explicitly excluding the calling GPU-launch thread's CPU / physical core so
// VNNI workers never preempt CUDA graph launches or event completions.
// Falls back gracefully even when /sys topology is masked or only 2 CPUs are exposed.
inline bool select(const Core* cpus, int count, int* ids, int wanted = threads,
                   Core exclude = {-1, -1, -1, -1}) {
    if (count < wanted || wanted <= 0 || wanted > 4) return false;

    // Passes 0-1: require known L3 ID, match same L3 + same package, exclude caller core & CPU 0.
    // Passes 2-3: relax L3 requirement, enforce same package + distinct physical + exclude caller.
    // Pass 4:     distinct physical cores (including CPU 0 / caller if needed).
    // Pass 5:     ultimate fallback — any distinct logical CPUs in affinity mask.
    for (int pass = 0; pass < 6; ++pass) {
        Core selected[4];
        int n = 0;
        for (int i = 0; i < count; ++i) {
            const Core a = cpus[i];
            if (pass < 2 && a.l3 < 0) continue;
            if (!a.cpu && pass < 4) continue;
            if (pass < 4 && exclude.cpu >= 0 && same_physical(a, exclude)) continue;
            if ((a.cpu & 1) && (pass == 0 || pass == 2)) continue;
            if ((pass == 0 || pass == 2) && i > count / 2) continue;

            bool ok = true;
            for (int j = 0; j < n; ++j) {
                const Core b = selected[j];
                if (a.cpu == b.cpu) {
                    ok = false;
                    break;
                }
                if (pass < 5) {
                    if (same_physical(a, b)) {
                        ok = false;
                        break;
                    }
                    if ((a.id < 0 || a.package < 0 || b.id < 0 || b.package < 0) &&
                        (a.cpu / 2 == b.cpu / 2 ||
                         (count % 2 == 0 &&
                          (a.cpu - b.cpu == count / 2 || b.cpu - a.cpu == count / 2)))) {
                        ok = false;
                        break;
                    }
                }
                if (pass < 2 && a.l3 != b.l3) {
                    ok = false;
                    break;
                }
                if (pass < 3 && a.package >= 0 && b.package >= 0 && a.package != b.package) {
                    ok = false;
                    break;
                }
            }
            if (!ok) continue;
            ids[n] = a.cpu;
            selected[n++] = a;
            if (n == wanted) return true;
        }
    }
    return false;
}

}  // namespace amx::policy
