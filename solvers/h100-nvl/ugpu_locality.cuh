#pragma once

#include <cstdint>
#ifdef __CUDACC__
#include <cuda_runtime.h>
#endif

namespace tpow_ugpu {

constexpr int kUgpuChaseSmem = 160 * 1024; // > 114 KiB -> strictly 1 CTA/SM on sm_90a, <= 227 KiB opt-in max
constexpr uint32_t kUgpuChaseSteps = 1024u;
constexpr uint32_t kUgpuFlushVecs  = 12u * 1024u * 1024u; // 192 MiB (~99 MiB/uGPU = 3.3x each 30 MiB uGPU L2)

struct alignas(256) UgpuProbeState {
    uint32_t bar0;
    uint32_t bar1;
    uint32_t bar2;
    uint32_t timed_out;
    uint32_t pass_timed_out[4]; // [0]: smid/tlb, [1..3]: chase passes 0..2
    uint32_t sm_to_grp[256];
    uint32_t rep_sm[8];
    uint64_t lat_mid[3][8];
    uint32_t sink[8];
    uint32_t flush_sink[128];
    uint32_t tlb_sink[132];
};

// Enumerates all C(7, 4) = 35 canonical Main<4,4> physical->logical cluster bijections:
// the 4 chosen remote physical clusters map in ascending pcid order to lcid 0..3 (band4 = 0),
// the 3 remaining local physical clusters map in ascending pcid order to lcid 4..6 (band4 = 1), and lcid[7] = 7.
inline void enumerate_35_ugpu_lcids(uint32_t out_lcids[35][8]) {
    int k = 0;
    for (uint32_t mask = 0u; mask < 128u; ++mask) {
        uint32_t bits = 0u;
        for (uint32_t b = 0u; b < 7u; ++b) bits += (mask >> b) & 1u;
        if (bits != 4u) continue;
        uint32_t r_id = 0u, l_id = 4u;
        for (uint32_t pcid = 0u; pcid < 7u; ++pcid) {
            out_lcids[k][pcid] = ((mask >> pcid) & 1u) ? (r_id++) : (l_id++);
        }
        out_lcids[k][7] = 7u;
        ++k;
    }
}

// Given any valid Main<4,4> bijection lcid[0..7], constructs a guaranteed 2+2 cross-band control bijection
// by swapping logical IDs {2 <-> 4, 3 <-> 5}: if lcid places 4+0 / 0+4 across the two uGPUs, out_swap22
// provably places 2+2 across the two uGPUs (even when lcid itself equals identity {0..7}).
inline void make_swap22_control_lcid(const uint32_t lcid[8], uint32_t out_swap22[8]) {
    for (int pcid = 0; pcid < 7; ++pcid) {
        const uint32_t l = lcid[pcid];
        out_swap22[pcid] = (l == 2u) ? 4u : ((l == 3u) ? 5u : ((l == 4u) ? 2u : ((l == 5u) ? 3u : l)));
    }
    out_swap22[7] = 7u;
}

inline uint64_t med3_u64(uint64_t a, uint64_t b, uint64_t c) {
    if (a > b) { uint64_t t = a; a = b; b = t; }
    if (b > c) { b = c; }
    return (a > b) ? a : b;
}

inline bool verify_ugpu_smid_groups(const UgpuProbeState& st, uint32_t expected_mid_blocks) {
    if (st.timed_out != 0u || st.pass_timed_out[0] != 0u || expected_mid_blocks > 20u) return false;
    uint32_t grp_cnt[9] = {};
    for (uint32_t sm = 0; sm < 256u; ++sm) {
        const uint32_t g = st.sm_to_grp[sm];
        if (g == 0xffffffffu) continue;
        if (g > 8u) return false;
        grp_cnt[g] += 1u;
    }
    for (int g = 0; g < 7; ++g) {
        if (grp_cnt[g] != 16u) return false;
    }
    return grp_cnt[7] == expected_mid_blocks && grp_cnt[8] == (20u - expected_mid_blocks);
}

// Pure host solver (unit-testable offline without a GPU):
// Given a single co-resident 112(16)+16(8)+4(2) [or 112(16)+8(8)+12(2) fallback] %smid wave
// (all 9 TPCs of any physical GH100 GPC share the exact same 30 MiB uGPU L2 slice) and 3 passes of
// Mid-warmed pointer-chase latencies lat_mid[3][8] (with uniform 132-SM sTLB pre-warm across all
// 2,048 4 KiB pages of the 8 MiB ring), validates deterministic SM assignment, computes outlier-immune
// 3-pass median latency per cluster, checks >= 20.0 cyc/load bimodal 4+3 uGPU separation (~80.5 cyc/load
// on GH100) and 0x7f bijection, and writes lcid_out[0..7]. Returns true iff a valid split-uGPU map was discovered.
inline bool solve_ugpu_lcid_from_probe(const UgpuProbeState& st, uint32_t lcid_out[8],
                                       uint32_t kSteps = kUgpuChaseSteps,
                                       uint32_t expected_mid_blocks = 16u) {
    for (uint32_t i = 0; i < 8u; ++i) lcid_out[i] = i;
    if (st.pass_timed_out[0] != 0u || kSteps == 0u || expected_mid_blocks > 20u) return false;

    uint32_t grp_cnt[9] = {};
    for (uint32_t sm = 0; sm < 256u; ++sm) {
        const uint32_t g = st.sm_to_grp[sm];
        if (g == 0xffffffffu) continue;
        if (g > 8u) return false;
        grp_cnt[g] += 1u;
    }
    for (int g = 0; g < 7; ++g) {
        if (grp_cnt[g] != 16u) return false;
    }
    if (grp_cnt[7] != expected_mid_blocks || grp_cnt[8] != (20u - expected_mid_blocks)) return false;

    int valid_passes[3] = {};
    int n_valid = 0;
    for (int pass = 0; pass < 3; ++pass) {
        if (st.pass_timed_out[pass + 1] != 0u) continue;
        bool ok = true;
        for (int g = 0; g < 8; ++g) {
            if (st.lat_mid[pass][g] == 0ull) { ok = false; break; }
        }
        if (ok) valid_passes[n_valid++] = pass;
    }
    if (n_valid == 0) return false;

    double d_mid[8];
    for (int g = 0; g < 8; ++g) {
        uint64_t m = 0ull;
        if (n_valid == 3) {
            m = med3_u64(st.lat_mid[0][g], st.lat_mid[1][g], st.lat_mid[2][g]);
        } else if (n_valid == 2) {
            // Pointer-chase latency has a strict physical lower bound and strictly positive (+delta > 0) stall tails;
            // taking min across 2 valid passes rejects any single upward outlier just as med3 does across 3 passes.
            const uint64_t a = st.lat_mid[valid_passes[0]][g], b = st.lat_mid[valid_passes[1]][g];
            m = (a < b) ? a : b;
        } else {
            m = st.lat_mid[valid_passes[0]][g];
        }
        d_mid[g] = double(m) / double(kSteps);
    }

    int idx[7] = {0, 1, 2, 3, 4, 5, 6};
    // Sort idx[0..6] descending by latency to Mid-warmed L2 (top 4 = remote uGPU, bottom 3 = Mid's local uGPU).
    for (int i = 0; i < 7; ++i) {
        for (int j = i + 1; j < 7; ++j) {
            if (d_mid[idx[j]] > d_mid[idx[i]]) {
                int tmp = idx[i]; idx[i] = idx[j]; idx[j] = tmp;
            }
        }
    }

    const double gap = d_mid[idx[3]] - d_mid[idx[4]];
    const double spread_loc = d_mid[idx[4]] - d_mid[idx[6]];
    // Require >= 20.0 cyc/load bimodal separation at the 4-remote vs 3-local boundary,
    // tight intra-local spread among Mid's 3 sibling clusters, and Mid itself strictly below the remote cliff.
    // Never reject when Mid (which warmed L2) is even slightly faster than idx[5], and never reject upward remote tails.
    if (!(gap >= 20.0 && spread_loc < gap && (d_mid[idx[3]] - d_mid[7]) >= 20.0)) {
        return false;
    }

    // Sort remote 4 physical cluster IDs ascending and local 3 physical cluster IDs ascending
    // so intra-uGPU relative cluster order stays canonical.
    for (int i = 0; i < 4; ++i)
        for (int j = i + 1; j < 4; ++j)
            if (idx[j] < idx[i]) { int t = idx[i]; idx[i] = idx[j]; idx[j] = t; }
    for (int i = 4; i < 7; ++i)
        for (int j = i + 1; j < 7; ++j)
            if (idx[j] < idx[i]) { int t = idx[i]; idx[i] = idx[j]; idx[j] = t; }

    uint32_t cand[8] = {0u, 1u, 2u, 3u, 4u, 5u, 6u, 7u};
    uint32_t mask = 0u;
    for (uint32_t lcid = 0; lcid < 7u; ++lcid) {
        const uint32_t pcid = uint32_t(idx[lcid]);
        if (pcid >= 7u) return false;
        cand[pcid] = lcid;
        mask |= (1u << lcid);
    }
    if (mask != 0x7fu) return false;

    for (int i = 0; i < 8; ++i) lcid_out[i] = cand[i];
    return true;
}

#ifdef __CUDACC__

__device__ __forceinline__ uint32_t read_smid() {
    uint32_t s = 0u;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(s));
    return s;
}

__device__ __forceinline__ bool wait_grid_bar(uint32_t* bar, uint32_t* timed_out, uint32_t target = 132u,
                                              uint64_t max_cycles = 50000000ull) {
    __threadfence();
    atomicAdd(bar, 1u);
    const uint64_t t0 = clock64();
    while (true) {
        uint32_t cur = 0u;
        asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(bar) : "memory");
        if (cur >= target) return true;
        uint32_t to = 0u;
        asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(to) : "l"(timed_out) : "memory");
        if (to != 0u) return false;
        if ((clock64() - t0) > max_cycles) {
            atomicExch(timed_out, 1u);
            return false;
        }
        asm volatile("nanosleep.u32 128;");
    }
}

__global__ void __launch_bounds__(256)
ugpu_init_probe_kernel(uint32_t* __restrict__ ring, uint4* __restrict__ flush_buf4,
                       UgpuProbeState* __restrict__ st) {
    const uint32_t idx = blockIdx.x * 256u + threadIdx.x;
    const uint32_t stride = gridDim.x * 256u;
    for (uint32_t i = idx; i < kUgpuFlushVecs; i += stride) {
        flush_buf4[i] = make_uint4(i, i ^ 0x9e3779b9u, i + 1u, i + 2u);
    }
    if (idx < 65536u) {
        // Full-period Hull-Dobell LCG on M = 65536 (a = 25173 ≡ 5 mod 8, c = 13849 odd):
        // single 65,536-element cycle across 8 MiB of 128 B cache lines (32 uint32_t per line).
        // Stream-store (cs) so initial ring lines are marked evict-first before the coalesced L2 flush.
        const uint32_t nxt = ((25173u * idx + 13849u) & 65535u) * 32u;
        asm volatile("st.global.cs.u32 [%0], %1;" :: "l"(ring + idx * 32u), "r"(nxt) : "memory");
    }
    if (idx < 256u) {
        st->sm_to_grp[idx] = 0xffffffffu;
    }
    if (idx < 132u) {
        st->tlb_sink[idx] = 0u;
    }
    if (idx < 128u) {
        st->flush_sink[idx] = 0u;
    }
    if (idx < 24u) {
        st->lat_mid[idx >> 3][idx & 7u] = 0ull;
    }
    if (idx < 8u) {
        st->rep_sm[idx] = 0xffffffffu;
        st->sink[idx] = 0u;
    }
    if (idx < 4u) {
        st->pass_timed_out[idx] = 0u;
    }
    if (idx == 0u) {
        st->bar0 = 0u;
        st->bar1 = 0u;
        st->bar2 = 0u;
        st->timed_out = 0u;
    }
}

__global__ void __launch_bounds__(32)
ugpu_pick_reps_kernel(UgpuProbeState* __restrict__ st) {
    if (blockIdx.x == 0u) {
        if (threadIdx.x < 8u) {
            const uint32_t g = threadIdx.x;
            uint32_t best = 0xffffffffu;
            for (uint32_t sm = 0; sm < 256u; ++sm) {
                if (st->sm_to_grp[sm] == g) { best = sm; break; }
            }
            st->rep_sm[g] = best;
            if (best == 0xffffffffu) {
                st->timed_out = 1u;
                st->pass_timed_out[0] = 1u;
            }
        }
        if (threadIdx.x == 0u) {
            if (st->timed_out != 0u) st->pass_timed_out[0] = 1u;
            st->bar0 = 0u;
            st->bar1 = 0u;
            st->bar2 = 0u;
            st->timed_out = 0u;
        }
    }
}

// Co-resident 132-CTA sTLB pre-warm kernel (1 CTA/physical SM via kUgpuChaseSmem = 160 KiB):
// Touches all 2,048 4 KiB pages of the 8 MiB pointer-chase ring on every SM once before L2 eviction,
// eliminating sTLB page-walk asymmetry between Mid and sibling probers while ugpu_flush_l2_kernel evicts L2 data.
__global__ void __launch_bounds__(256, 1)
ugpu_warm_tlb_132_kernel(const uint32_t* __restrict__ ring, UgpuProbeState* __restrict__ st) {
    extern __shared__ __align__(1024) unsigned char ugpu_pad[];
    uint32_t* const s_ok = reinterpret_cast<uint32_t*>(ugpu_pad);
    if (threadIdx.x == 0u) {
        s_ok[0] = wait_grid_bar(&st->bar0, &st->timed_out, 132u) ? 1u : 0u;
    }
    __syncthreads();
    if (!s_ok[0]) {
        if (threadIdx.x == 0u) atomicExch(&st->pass_timed_out[0], 1u);
        return;
    }
    uint32_t acc = 0u;
    for (uint32_t page = threadIdx.x; page < 2048u; page += 256u) {
        uint32_t v;
        asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(v) : "l"(ring + page * 1024u));
        acc ^= v;
    }
    if (threadIdx.x == 0u && blockIdx.x < 132u) {
        st->tlb_sink[blockIdx.x] = acc;
    }
}

// 100% warp-coalesced 192 MiB L2 eviction stream (~0.055 ms/launch across 3,168 CTAs = 24 waves of 132 SMs):
// allocates ~99 MiB per uGPU (> 3.3x each 30 MiB uGPU L2 slice) with zero uncoalesced HBM3 Pre-Heater waste.
__global__ void __launch_bounds__(256)
ugpu_flush_l2_kernel(const uint4* __restrict__ flush_buf4, UgpuProbeState* __restrict__ st) {
    const uint32_t idx = blockIdx.x * 256u + threadIdx.x;
    const uint32_t stride = gridDim.x * 256u;
    uint32_t acc = 0u;
    for (uint32_t i = idx; i < kUgpuFlushVecs; i += stride) {
        uint4 v;
        asm volatile("ld.global.cg.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(flush_buf4 + i));
        acc ^= (v.x ^ v.y ^ v.z ^ v.w);
    }
    if (threadIdx.x == 0u && (blockIdx.x & 31u) == 0u) {
        st->flush_sink[(blockIdx.x >> 5) & 127u] = acc;
    }
}

template <int ClusterSize>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(ClusterSize, 1, 1)
ugpu_record_smid_kernel(UgpuProbeState* __restrict__ st, uint32_t kind) {
    extern __shared__ __align__(1024) unsigned char ugpu_pad[];
    if (threadIdx.x == 0u) {
        ugpu_pad[0] = 0;
        const uint32_t sm = read_smid();
        const uint32_t grp = (kind == 0u) ? (blockIdx.x >> 4) : ((kind == 1u) ? 7u : 8u);
        if (sm < 256u) {
            st->sm_to_grp[sm] = grp;
        } else {
            atomicExch(&st->timed_out, 1u);
        }
        (void)wait_grid_bar(&st->bar0, &st->timed_out, 132u, 15000000ull);
    }
}

__global__ void __launch_bounds__(384, 1)
ugpu_chase_mid_132_kernel(const uint32_t* __restrict__ ring, UgpuProbeState* __restrict__ st, uint32_t pass) {
    // Zero static shared memory (SHARED: 0): control words live in dynamic ugpu_pad[64..66].
    extern __shared__ __align__(1024) unsigned char ugpu_pad[];
    uint32_t* const s_ctrl = reinterpret_cast<uint32_t*>(ugpu_pad);

    const uint32_t tid = threadIdx.x;
    if (tid == 0u) {
        const uint32_t sm = read_smid();
        s_ctrl[64] = sm;
        s_ctrl[65] = (sm < 256u && st->sm_to_grp[sm] == 7u) ? 7u : 0u;
        s_ctrl[66] = wait_grid_bar(&st->bar0, &st->timed_out, 132u) ? 1u : 0u;
    }
    __syncthreads();
    if (!s_ctrl[66]) {
        if (tid == 0u && pass < 3u) atomicExch(&st->pass_timed_out[pass + 1u], 1u);
        return;
    }

    // Warm all 65,536 128 B cache lines (8 MiB) exclusively from Mid's stable SMs into Mid's 30 MiB uGPU L2.
    if (s_ctrl[65] == 7u) {
        uint32_t acc = 0u;
        for (int wpass = 0; wpass < 2; ++wpass) {
            for (uint32_t line = tid; line < 65536u; line += 384u) {
                uint32_t v;
                asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(v) : "l"(ring + line * 32u));
                acc ^= v;
            }
        }
        s_ctrl[tid & 63u] = acc;
    }
    __syncthreads();

    if (tid == 0u) {
        s_ctrl[66] = wait_grid_bar(&st->bar1, &st->timed_out, 132u) ? 1u : 0u;
    }
    __syncthreads();
    if (!s_ctrl[66]) {
        if (tid == 0u && pass < 3u) atomicExch(&st->pass_timed_out[pass + 1u], 1u);
        return;
    }

    if (tid == 0u) {
        const uint32_t sm = s_ctrl[64];
        int probe_id = -1;
        #pragma unroll
        for (int p = 0; p < 8; ++p) {
            if (st->rep_sm[p] == sm) probe_id = p;
        }
        if (probe_id >= 0) {
            // Disjoint start along the 65,536-step LCG cycle across all 8 probers AND all 3 passes:
            // [p*8192 + pass*2048, p*8192 + pass*2048 + 1088), max offset 2*2048 + 1088 = 5184 < 8192!
            // Advance `pass * 2048` steps along the cycle by pre-stepping or choosing disjoint seed:
            // Wait: `idx = p * 8192 + pass * 2048` are distinct elements of [0, 65536), NOT necessarily
            // spaced by 8192 along the LCG orbit unless we compute `L^(p*8192 + pass*2048)(0)`!
            // Compute exact closed-form `L^m(0)` on Z_65536 in O(log m) = 16 iterations so all 24 walks
            // are PROVABLY >= 2,048 steps apart along the single 65,536-cycle orbit!
            uint32_t m = uint32_t(probe_id) * 8192u + pass * 2048u;
            uint32_t a_pow = 25173u, b_acc = 13849u;
            uint32_t idx0 = 0u;
            #pragma unroll
            for (int bit = 0; bit < 16; ++bit) {
                if (m & (1u << bit)) {
                    idx0 = (a_pow * idx0 + b_acc) & 65535u;
                }
                b_acc = (a_pow * b_acc + b_acc) & 65535u;
                a_pow = (a_pow * a_pow) & 65535u;
            }
            uint32_t cur = idx0 * 32u;

            // 64-step untimed uTLB/sTLB warmup across the 8 MiB ring (64 + 1024 = 1088 < 2048 disjoint steps).
            #pragma unroll 1
            for (int w = 0; w < 64; ++w) {
                asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(ring + cur));
            }
            if (cur == 0xffffffffu) return;
            uint64_t t0 = 0ull, t1 = 0ull;
            asm volatile("mov.u64 %0, %%clock64;" : "=l"(t0) :: "memory");
            #pragma unroll 1
            for (uint32_t step = 0; step < kUgpuChaseSteps; ++step) {
                asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(ring + cur));
            }
            // Data-dependent branch on `cur` (provably < 2^21 != 0xffffffffu) forces retirement of the
            // 1024th dependent ld.global.cg.u32 before reading %clock64, with zero warp-mask hazard.
            if (cur == 0xffffffffu) return;
            asm volatile("mov.u64 %0, %%clock64;" : "=l"(t1) :: "memory");
            st->lat_mid[pass][probe_id] = t1 - t0;
            st->sink[probe_id] ^= cur;
        }
        if (!wait_grid_bar(&st->bar2, &st->timed_out, 132u) && pass < 3u) {
            atomicExch(&st->pass_timed_out[pass + 1u], 1u);
        }
    }
}

#endif // __CUDACC__

} // namespace tpow_ugpu
