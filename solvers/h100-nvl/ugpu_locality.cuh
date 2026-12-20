#pragma once

#include <cstdint>
#ifdef __CUDACC__
#include <cuda_runtime.h>
#endif

namespace tpow_ugpu {

constexpr int kUgpuChaseSmem = 160 * 1024; // > 114 KiB -> strictly 1 CTA/SM on sm_90a, <= 227 KiB opt-in max

struct alignas(256) UgpuProbeState {
    uint32_t bar0;
    uint32_t bar1;
    uint32_t bar2;
    uint32_t timed_out;
    uint32_t sm_to_grp[2][256];
    uint32_t rep_sm[8];
    uint64_t lat[8][8];
    uint32_t sink[8];
    uint32_t flush_sink[132];
};

// Pure host solver (unit-testable offline without a GPU):
// Given two recorded waves of sm_to_grp[2][256] and 8x8 latency matrix lat[warmer][prober]
// (accumulated cycles over kSteps chases), validates deterministic 112(16)+8(8)+12(2) SM assignment,
// >= 20.0 cyc/load bimodal uGPU gap around Mid (group 7) AND across all 8 groups' 4+4 bipartition,
// and 0x7f bijection, writing lcid_out[0..7]. Returns true if valid split-uGPU map was discovered.
inline bool solve_ugpu_lcid_from_probe(const UgpuProbeState& st, uint32_t lcid_out[8],
                                       uint32_t kSteps = 2048u) {
    for (uint32_t i = 0; i < 8u; ++i) lcid_out[i] = i;
    if (st.timed_out != 0u) return false;

    uint32_t grp_cnt0[9] = {};
    uint32_t grp_cnt1[9] = {};
    uint32_t stable_cnt[8] = {};
    for (uint32_t sm = 0; sm < 256u; ++sm) {
        const uint32_t g0 = st.sm_to_grp[0][sm];
        const uint32_t g1 = st.sm_to_grp[1][sm];
        if (g0 == 0xffffffffu && g1 == 0xffffffffu) continue;
        if (g0 > 8u || g1 > 8u) return false;
        // Never allow any SM to drift between distinct Main/Mid clusters (0..7) across waves;
        // allow intra-GPC 9th-TPC rotation between a Main/Mid cluster (0..7) and Side (8).
        if (g0 < 8u && g1 < 8u && g0 != g1) return false;
        grp_cnt0[g0] += 1u;
        grp_cnt1[g1] += 1u;
        if (g0 < 8u && g0 == g1) stable_cnt[g0] += 1u;
    }
    for (int g = 0; g < 7; ++g) {
        if (grp_cnt0[g] != 16u || grp_cnt1[g] != 16u || stable_cnt[g] < 12u) return false;
    }
    if (grp_cnt0[7] != 8u || grp_cnt1[7] != 8u || stable_cnt[7] < 6u) return false;
    if (grp_cnt0[8] != 12u || grp_cnt1[8] != 12u) return false;

    for (int a = 0; a < 8; ++a) {
        for (int b = 0; b < 8; ++b) {
            if (st.lat[a][b] == 0ull) return false;
        }
    }

    double d_mid[7];
    int idx[7];
    for (int c = 0; c < 7; ++c) {
        d_mid[c] = double(st.lat[7][c] + st.lat[c][7]) / (2.0 * double(kSteps));
        idx[c] = c;
    }
    // Sort idx[0..6] descending by latency to Mid (top 4 = remote uGPU, bottom 3 = Mid's local uGPU).
    for (int i = 0; i < 7; ++i) {
        for (int j = i + 1; j < 7; ++j) {
            if (d_mid[idx[j]] > d_mid[idx[i]]) {
                int tmp = idx[i]; idx[i] = idx[j]; idx[j] = tmp;
            }
        }
    }

    const double gap = d_mid[idx[3]] - d_mid[idx[4]];
    const double spread_rem = d_mid[idx[0]] - d_mid[idx[3]];
    const double spread_loc = d_mid[idx[4]] - d_mid[idx[6]];
    if (!(gap >= 20.0 && spread_rem < gap && spread_loc < gap)) return false;

    // Cross-validate full 8x8 matrix against the 4+4 uGPU bipartition (side[g] = 0 remote, 1 Mid-local):
    // every group g in 0..7 must have mean cross-uGPU latency >= mean own-uGPU latency + 20.0 cyc/load.
    int side[8] = {};
    side[7] = 1;
    for (int i = 0; i < 4; ++i) side[idx[i]] = 0;
    for (int i = 4; i < 7; ++i) side[idx[i]] = 1;
    for (int g = 0; g < 8; ++g) {
        double own_sum = 0.0, opp_sum = 0.0;
        int own_n = 0, opp_n = 0;
        for (int h = 0; h < 8; ++h) {
            const double sym = double(st.lat[g][h] + st.lat[h][g]) / (2.0 * double(kSteps));
            if (side[g] == side[h]) { own_sum += sym; ++own_n; }
            else                    { opp_sum += sym; ++opp_n; }
        }
        if (own_n != 4 || opp_n != 4) return false;
        if ((opp_sum / 4.0) - (own_sum / 4.0) < 20.0) return false;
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

__device__ __forceinline__ bool wait_grid_bar(uint32_t* bar, uint32_t* timed_out, uint32_t target = 132u) {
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
        if ((clock64() - t0) > 150000000ull) {
            atomicExch(timed_out, 1u);
            return false;
        }
        asm volatile("nanosleep.u32 512;");
    }
}

__global__ void __launch_bounds__(256)
ugpu_init_probe_kernel(uint32_t* __restrict__ ring, uint32_t* __restrict__ flush_buf,
                       UgpuProbeState* __restrict__ st) {
    const uint32_t idx = blockIdx.x * 256u + threadIdx.x;
    const uint32_t stride = gridDim.x * 256u;
    // Initialize 64 MiB flush buffer (524,288 cache lines of 128 B = 16M uint32_t) so read-eviction hits committed pages.
    uint4* f4 = reinterpret_cast<uint4*>(flush_buf);
    for (uint32_t i = idx; i < 4u * 1024u * 1024u; i += stride) {
        f4[i] = make_uint4(i, i ^ 0x9e3779b9u, i + 1u, i + 2u);
    }
    if (idx < 65536u) {
        // Full-period Hull-Dobell LCG on M = 65536 (a = 25173 ≡ 5 mod 8, c = 13849 odd):
        // single 65,536-element cycle across 8 MiB of 128 B cache lines (32 uint32_t per line),
        // with idx = p * 8192 spaced >= 8,192 steps apart along the cycle.
        const uint32_t nxt = (25173u * idx + 13849u) & 65535u;
        ring[idx * 32u] = nxt * 32u;
    }
    if (idx < 256u) {
        st->sm_to_grp[0][idx] = 0xffffffffu;
        st->sm_to_grp[1][idx] = 0xffffffffu;
    }
    if (idx < 132u) {
        st->flush_sink[idx] = 0u;
    }
    if (idx < 64u) {
        st->lat[idx >> 3][idx & 7u] = 0ull;
    }
    if (idx < 8u) {
        st->rep_sm[idx] = 0xffffffffu;
        st->sink[idx] = 0u;
    }
    if (idx == 0u) {
        st->bar0 = 0u;
        st->bar1 = 0u;
        st->bar2 = 0u;
        st->timed_out = 0u;
    }
}

__global__ void __launch_bounds__(256)
ugpu_reset_bars_kernel(UgpuProbeState* __restrict__ st) {
    if (threadIdx.x == 0u && blockIdx.x == 0u) {
        st->bar0 = 0u;
        st->bar1 = 0u;
        st->bar2 = 0u;
    }
}

__global__ void __launch_bounds__(256)
ugpu_pick_reps_kernel(UgpuProbeState* __restrict__ st) {
    if (threadIdx.x < 8u && blockIdx.x == 0u) {
        const uint32_t g = threadIdx.x;
        uint32_t best = 0xffffffffu;
        for (uint32_t sm = 0; sm < 256u; ++sm) {
            if (st->sm_to_grp[0][sm] == g && st->sm_to_grp[1][sm] == g) { best = sm; break; }
        }
        st->rep_sm[g] = best;
        if (best == 0xffffffffu) st->timed_out = 1u;
    }
}

__global__ void __launch_bounds__(256, 1)
ugpu_flush_l2_kernel(const uint32_t* __restrict__ flush_buf, UgpuProbeState* __restrict__ st) {
    // Every CTA (all 132 SMs across both uGPUs) read-allocates 64 MiB (524,288 x 128 B lines = >2.1x each 30 MiB uGPU L2)
    // via ld.global.cg.u32, guaranteeing complete eviction of the 8 MiB ring from BOTH uGPU L2 slices.
    extern __shared__ __align__(1024) unsigned char ugpu_flush_pad[];
    uint32_t acc = 0u;
    for (uint32_t line = threadIdx.x; line < 524288u; line += 256u) {
        uint32_t v;
        asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(v) : "l"(flush_buf + line * 32u));
        acc ^= v;
    }
    reinterpret_cast<uint32_t*>(ugpu_flush_pad)[threadIdx.x] = acc;
    if (threadIdx.x == 0u && blockIdx.x < 132u) {
        st->flush_sink[blockIdx.x] = acc;
    }
}

template <int ClusterSize>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(ClusterSize, 1, 1)
ugpu_record_smid_kernel(UgpuProbeState* __restrict__ st, uint32_t wave_idx, uint32_t kind) {
    extern __shared__ __align__(1024) unsigned char ugpu_pad[];
    if (threadIdx.x == 0u) {
        ugpu_pad[0] = 0;
        const uint32_t sm = read_smid();
        const uint32_t grp = (kind == 0u) ? (blockIdx.x >> 4) : ((kind == 1u) ? 7u : 8u);
        if (sm < 256u) {
            st->sm_to_grp[wave_idx][sm] = grp;
        } else {
            atomicExch(&st->timed_out, 1u);
        }
        (void)wait_grid_bar(&st->bar0, &st->timed_out, 132u);
    }
}

__global__ void __launch_bounds__(384, 1)
ugpu_chase_132_kernel(const uint32_t* __restrict__ ring, UgpuProbeState* __restrict__ st, uint32_t warmer_grp) {
    // Zero static shared memory (SHARED: 0): control words live in dynamic ugpu_pad[64..66].
    extern __shared__ __align__(1024) unsigned char ugpu_pad[];
    uint32_t* const s_ctrl = reinterpret_cast<uint32_t*>(ugpu_pad);

    const uint32_t tid = threadIdx.x;
    if (tid == 0u) {
        const uint32_t sm = read_smid();
        s_ctrl[64] = sm;
        s_ctrl[65] = (sm < 256u) ? st->sm_to_grp[0][sm] : 0xffffffffu;
        s_ctrl[66] = wait_grid_bar(&st->bar0, &st->timed_out, 132u) ? 1u : 0u;
    }
    __syncthreads();
    if (!s_ctrl[66]) return;

    // Warm all 65,536 128 B cache lines (8 MiB) exclusively from warmer_grp's SMs into its local 30 MiB uGPU L2.
    if (s_ctrl[65] == warmer_grp) {
        uint32_t acc = 0u;
        for (int pass = 0; pass < 2; ++pass) {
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
    if (!s_ctrl[66]) return;

    if (tid == 0u) {
        const uint32_t sm = s_ctrl[64];
        int probe_id = -1;
        #pragma unroll
        for (int p = 0; p < 8; ++p) {
            if (st->rep_sm[p] == sm) probe_id = p;
        }
        if (probe_id >= 0) {
            uint32_t cur = uint32_t(probe_id) * 8192u * 32u;
            cur &= (65535u * 32u);
            // 64-step untimed uTLB/sTLB warmup across the 8 MiB ring (64 + 2048 = 2112 <= 8192 disjoint steps).
            #pragma unroll 1
            for (int w = 0; w < 64; ++w) {
                asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(ring + cur));
            }
            if (cur == 0xffffffffu) return;
            uint64_t t0 = 0ull, t1 = 0ull;
            asm volatile("mov.u64 %0, %%clock64;" : "=l"(t0) :: "memory");
            #pragma unroll 1
            for (int step = 0; step < 2048; ++step) {
                asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(ring + cur));
            }
            // Branch on `cur` (provably < 2^21 != 0xffffffffu) forces hardware retirement of the
            // 2048th dependent ld.global.cg.u32 before reading %clock64, with zero warp-mask hazard.
            if (cur == 0xffffffffu) return;
            asm volatile("mov.u64 %0, %%clock64;" : "=l"(t1) :: "memory");
            st->lat[warmer_grp][probe_id] = t1 - t0;
            st->sink[probe_id] = cur;
        }
        (void)wait_grid_bar(&st->bar2, &st->timed_out, 132u);
    }
}

#endif // __CUDACC__

} // namespace tpow_ugpu
