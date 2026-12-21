#pragma once
// GPU-native zero-sort Dual-Potential Parallel 4-Cycle Packing (Dual-ParC4),
// 32-Chain Parallel D4 Quad Chaining (Par32-D4), and 128x128 native BMMA.AND.POPC
// distance matrix for exact bit-preserving channel permutation of W1..W4.
// All kernels compile to STACK:0 LOCAL:0 on sm_90a and capture cleanly into cudaGraphExec_t.

#include <cuda_runtime.h>
#include <cstdint>

namespace tpow_parc4 {

constexpr int kBmma128AndSmem = (2 * 2 * 128 * 36 * sizeof(uint32_t)) + 2 * 128 * sizeof(uint16_t);

struct alignas(16) Workspace {
    uint8_t  used_flags[16384];
    uint8_t  comp_cnt[16384];
    uint16_t pot[16384];
    uint32_t quad_cnt[16];
    uint32_t topk[16384 * 32];       // 2 MiB
    uint32_t comp_nb[16384 * 16];    // 1 MiB
    uint64_t claim[16384];           // 128 KiB
    uint64_t prop_key[16384];        // 128 KiB
    uint64_t prop_abcd[16384];       // 128 KiB
    // Par32-D4 state (~112 KiB)
    alignas(16) uint16_t q_verts[4096 * 4];
    alignas(16) uint16_t q_pi[4096 * 8];
    uint8_t  q_used[4096];
    uint16_t ch_prev[128 * 4];
    uint16_t ch_first[128 * 4];
    uint32_t cands[128 * 8];
    uint16_t rem_q[128];
    // JG32_CBM state (44 KiB total; keeps sizeof(Workspace) <= 4 MiB)
    alignas(16) uint16_t ch_hist[4 * 32 * 128];   // 32 KiB: [grp][c][t]
    alignas(16) uint16_t prop_v[4 * 32 * 8 * 4];  // 8 KiB:  [grp][c][b][dt]
    alignas(16) int32_t  prop_cost[4 * 32 * 8];   // 4 KiB:  [grp][c][b]
};
static_assert(sizeof(Workspace) <= 4u * 1024u * 1024u);

// High-arithmetic-intensity 128x128 2-stage cp.async.cg native BMMA.168256.AND.POPC distance matrix
// for GSIZE=4096 (halves global raw_w reads vs 64x64: ~0.61 ms vs ~0.90 ms across all 4 layers).
__global__ void __launch_bounds__(256)
bmma_dist_128x128_and_4096(const int8_t* __restrict__ packed,
                           uint8_t* __restrict__ dist_u8,
                           const uint16_t* __restrict__ row_popc) {
    extern __shared__ __align__(16) uint32_t smem_b128[];
    auto sA = reinterpret_cast<uint32_t (*)[128][36]>(smem_b128);
    auto sB = reinterpret_cast<uint32_t (*)[128][36]>(smem_b128 + 2 * 128 * 36);
    uint16_t* sPopA = reinterpret_cast<uint16_t*>(smem_b128 + 4 * 128 * 36);
    uint16_t* sPopB = sPopA + 128;

    const int bid = int(blockIdx.x);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    float rsq;
    asm("rsqrt.approx.f32 %0, %1;" : "=f"(rsq) : "f"(float(8 * bid + 1)));
    int by = int((float(8 * bid + 1) * rsq - 1.0f) * 0.5f);
#else
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
#endif
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.y);
    const int g0 = grp * 4096;
    const int row0 = by * 128, col0 = bx * 128;
    const bool is_diag = (by == bx);

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r = idx >> 3, c = idx & 7;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
            const uint4* srcA = wp + size_t(g0 + row0 + r) * 256u + size_t(p * 8 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            if (!is_diag) {
                const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
                const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
                asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
            }
#else
            reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
            if (!is_diag) {
                const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
                reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
            }
#endif
        }
    };

    int acc[2][8][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

    for (int p = 0; p < 32; ++p) {
        const int st = p & 1;
        if (p + 1 < 32) {
            load_stage(p + 1, st ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.commit_group;" ::: "memory");
#endif
        }
        const uint32_t (*sB_st)[36] = is_diag ? sA[st] : sB[st];
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[8], b1[8];
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
                const int br = wx * 64 + nj * 8 + g;
                b0[nj] = sB_st[br][kw];
                b1[nj] = sB_st[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[st][ar][kw], a1 = sA[st][ar + 8][kw];
                const uint32_t a2 = sA[st][ar][kw + 4], a3 = sA[st][ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 8; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                }
            }
        }
        if (p + 1 < 32) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

    if (tid < 128) {
        sPopA[tid] = row_popc[g0 + row0 + tid];
        sPopB[tid] = row_popc[g0 + col0 + tid];
    }
    __syncthreads();

    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * 4096u * 4096u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int lr0 = wy * 32 + mi * 16 + g;
            const int lc0 = wx * 64 + nj * 8 + t * 2;
            const int r0 = row0 + lr0, c0 = col0 + lc0;
            const int pa0 = int(sPopA[lr0]), pa8 = int(sPopA[lr0 + 8]);
            const int pb0 = int(sPopB[lc0]), pb1 = int(sPopB[lc0 + 1]);
            const uint8_t v0 = q8(pa0 + pb0 - 2 * acc[mi][nj][0]);
            const uint8_t v1 = q8(pa0 + pb1 - 2 * acc[mi][nj][1]);
            const uint8_t v2 = q8(pa8 + pb0 - 2 * acc[mi][nj][2]);
            const uint8_t v3 = q8(pa8 + pb1 - 2 * acc[mi][nj][3]);
            if (r0 >= c0)         { dst[size_t(r0) * 4096 + c0]         = v0; dst[size_t(c0) * 4096 + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * 4096 + c0 + 1]     = v1; dst[size_t(c0 + 1) * 4096 + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * 4096 + c0]     = v2; dst[size_t(c0) * 4096 + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * 4096 + c0 + 1] = v3; dst[size_t(c0 + 1) * 4096 + r0 + 8] = v3; }
        }
    }
}

// 1-warp-per-row coalesced Top-32 extractor using SIMD __vcmpltu4 fast-path + hardware REDUX.SYNC.MIN.
template<int GSIZE, bool CHECK_USED>
__global__ void __launch_bounds__(256)
topk32_extract_kernel(const uint8_t* __restrict__ dist_u8, Workspace* __restrict__ ws) {
    static_assert(GSIZE == 2048 || GSIZE == 4096);
    const int grp = int(blockIdx.y);
    const int row = int(blockIdx.x) * 8 + (int(threadIdx.x) >> 5);
    const int lane = int(threadIdx.x) & 31;
    if (row >= GSIZE) return;
    if constexpr (!CHECK_USED) {
        if (lane == 0) {
            ws->used_flags[size_t(grp) * GSIZE + row] = 0u;
            if (row == 0) ws->quad_cnt[grp] = 0u;
        }
    } else {
        if (ws->used_flags[size_t(grp) * GSIZE + row]) return;
    }

    const uint8_t* drow = dist_u8 + (size_t(grp) * GSIZE + row) * GSIZE;
    const uint8_t* ugrp = CHECK_USED ? (ws->used_flags + size_t(grp) * GSIZE) : nullptr;
    constexpr int kChunks = GSIZE / 128;

    uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
    uint32_t r3_splat = 0xffffffffu;

    auto ins = [&](uint32_t key) {
        if (key < r3) {
            if (key < r1) {
                if (key < r0) { r3 = r2; r2 = r1; r1 = r0; r0 = key; }
                else          { r3 = r2; r2 = r1; r1 = key; }
            } else {
                if (key < r2) { r3 = r2; r2 = key; }
                else          { r3 = key; }
            }
            const uint32_t dmax = r3 >> 12;
            r3_splat = (dmax < 255u) ? (dmax * 0x01010101u) : 0xffffffffu;
        }
    };

    const uint32_t* drow32 = reinterpret_cast<const uint32_t*>(drow);
    const uint32_t* ugrp32 = CHECK_USED ? reinterpret_cast<const uint32_t*>(ugrp) : nullptr;
    for (int ch = 0; ch < kChunks; ++ch) {
        const int col0 = ch * 128 + lane * 4;
        const uint32_t w = __ldg(drow32 + ch * 32 + lane);
        const uint32_t lt = __vcmpltu4(w, r3_splat);
        if (lt) {
            const uint32_t u4 = CHECK_USED ? __ldg(ugrp32 + ch * 32 + lane) : 0u;
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                if ((lt >> (b * 8)) & 0xffu) {
                    const int col = col0 + b;
                    if (col != row && (!CHECK_USED || (((u4 >> (b * 8)) & 0xffu) == 0u))) {
                        ins((((w >> (b * 8)) & 0xffu) << 12) | uint32_t(col));
                    }
                }
            }
        }
    }

    uint32_t* dst = ws->topk + (size_t(grp) * GSIZE + row) * 32u;
    #pragma unroll
    for (int k = 0; k < 32; ++k) {
        const uint32_t mn = __reduce_min_sync(0xffffffffu, r0);
        if (lane == 0) dst[k] = mn;
        if (r0 == mn) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
    }
}

// Compact alive top-16 neighbors and compute exact 2-factor LP dual potential pot[u] = sum(top R_POT alive).
template<int GSIZE, int R_POT>
__global__ void __launch_bounds__(256)
parc4_compact_pot_kernel(Workspace* __restrict__ ws) {
    const int grp = int(blockIdx.y);
    const int u = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (u >= GSIZE) return;
    const size_t gu = size_t(grp) * GSIZE + u;
    ws->claim[gu] = ~0ull;
    if (ws->used_flags[gu]) {
        ws->comp_cnt[gu] = 0u;
        ws->pot[gu] = 0u;
        return;
    }
    const uint8_t* ugrp = ws->used_flags + size_t(grp) * GSIZE;
    const uint32_t* src = ws->topk + gu * 32u;
    uint32_t* dst = ws->comp_nb + gu * 16u;
    int cnt = 0, pcnt = 0, sum_d = 0, last_d = 160;
    for (int i = 0; i < 32 && cnt < 16; ++i) {
        const uint32_t e = src[i];
        if (e == 0xffffffffu) break;
        const int v = int(e & 4095u);
        if (!ugrp[v]) {
            dst[cnt++] = e;
            if (pcnt < R_POT) {
                const int d = int(e >> 12);
                last_d = d; sum_d += d; ++pcnt;
            }
        }
    }
    while (pcnt < R_POT) { sum_d += last_d; ++pcnt; }
    ws->comp_cnt[gu] = uint8_t(cnt);
    ws->pot[gu] = uint16_t(sum_d);
}

// 1-warp-per-vertex Parallel Dual-Potential C4 Propose Kernel (STACK:0, 100% 132-SM parallel).
template<int GSIZE, int K_MAX, int R_POT, bool SYM_CUT>
__global__ void __launch_bounds__(256, 4)
parc4_propose_kernel(const uint8_t* __restrict__ dist_u8, Workspace* __restrict__ ws) {
    const int grp = int(blockIdx.y);
    const int b = int(blockIdx.x) * 8 + (int(threadIdx.x) >> 5);
    const int lane = int(threadIdx.x) & 31;
    if (b >= GSIZE) return;
    const size_t gb = size_t(grp) * GSIZE + b;
    if (ws->used_flags[gb]) { if (lane == 0) ws->prop_key[gb] = ~0ull; return; }
    const int nb_cnt = min(int(ws->comp_cnt[gb]), K_MAX);
    if (nb_cnt < 2) { if (lane == 0) ws->prop_key[gb] = ~0ull; return; }

    const uint8_t* dgrp = dist_u8 + size_t(grp) * GSIZE * GSIZE;
    const uint16_t* pgrp = ws->pot + size_t(grp) * GSIZE;
    const uint32_t* cnb_grp = ws->comp_nb + size_t(grp) * GSIZE * 16u;
    const uint8_t* ccnt_grp = ws->comp_cnt + size_t(grp) * GSIZE;

    const int sub = lane >> 4;
    const int l16 = lane & 15;
    const uint32_t b_e = (l16 < nb_cnt) ? __ldg(cnb_grp + size_t(b) * 16u + l16) : 0xffffffffu;
    const int b_v = int(b_e & 4095u);
    const int b_d = int(b_e >> 12);
    const int b_p = (l16 < nb_cnt) ? int(__ldg(pgrp + b_v)) : 0;
    const int pb = int(__ldg(pgrp + b));

    int best_score = 0x3fffffff;
    int best_a = -1, best_c = -1, best_d = -1;
    const int ci_end = SYM_CUT ? (nb_cnt - 1) : nb_cnt;

    for (int ci = 0; ci < ci_end; ++ci) {
        const int c   = __shfl_sync(0xffffffffu, b_v, ci);
        const int dbc = __shfl_sync(0xffffffffu, b_d, ci);
        const int pc  = __shfl_sync(0xffffffffu, b_p, ci);
        const int nc_cnt = min(int(__ldg(ccnt_grp + c)), K_MAX);
        const uint32_t c_e = (l16 < nc_cnt) ? __ldg(cnb_grp + size_t(c) * 16u + l16) : 0xffffffffu;
        const int d_v = int(c_e & 4095u);
        const int d_cd = int(c_e >> 12);
        const int d_p = (l16 < nc_cnt) ? int(__ldg(pgrp + d_v)) : 0;
        const bool d_ok = (l16 < nc_cnt) && (d_v != b);
        const int d_term = R_POT * d_cd - d_p;

        const int ai_start = SYM_CUT ? (ci + 1) : 0;
        for (int ai0 = ai_start; ai0 < nb_cnt; ai0 += 2) {
            const int ai = ai0 + sub;
            const int ai_safe = (ai < nb_cnt) ? ai : 0;
            const int a   = __shfl_sync(0xffffffffu, b_v, ai_safe);
            const int dab = __shfl_sync(0xffffffffu, b_d, ai_safe);
            const int pa  = __shfl_sync(0xffffffffu, b_p, ai_safe);
            if (ai < nb_cnt && (SYM_CUT || ai != ci) && d_ok && d_v != a) {
                const int dda = int(__ldg(dgrp + size_t(a) * GSIZE + d_v));
                const int score = R_POT * (dab + dbc + dda) - (pa + pb + pc) + d_term;
                if (score < best_score) {
                    best_score = score;
                    best_a = a; best_c = c; best_d = d_v;
                }
            }
        }
    }

    const int wmin = __reduce_min_sync(0xffffffffu, best_score);
    const unsigned mask = __ballot_sync(0xffffffffu, best_score == wmin);
    if (wmin < 0x3fffffff && mask) {
        const int wlane = __ffs(int(mask)) - 1;
        if (lane == wlane) {
            const uint32_t ukey = uint32_t(wmin + 65536);
            const uint64_t key = (uint64_t(ukey) << 16) | uint64_t(b);
            ws->prop_key[gb] = key;
            ws->prop_abcd[gb] = uint64_t(best_a) | (uint64_t(b) << 16) | (uint64_t(best_c) << 32) | (uint64_t(best_d) << 48);
            uint64_t* clm = ws->claim + size_t(grp) * GSIZE;
            atomicMin(reinterpret_cast<unsigned long long*>(clm + best_a), (unsigned long long)key);
            atomicMin(reinterpret_cast<unsigned long long*>(clm + b),      (unsigned long long)key);
            atomicMin(reinterpret_cast<unsigned long long*>(clm + best_c), (unsigned long long)key);
            atomicMin(reinterpret_cast<unsigned long long*>(clm + best_d), (unsigned long long)key);
        }
    } else if (lane == 0) {
        ws->prop_key[gb] = ~0ull;
    }
}

template<int GSIZE>
__global__ void __launch_bounds__(256)
parc4_accept_kernel(Workspace* __restrict__ ws, uint16_t* __restrict__ perm) {
    const int grp = int(blockIdx.y);
    const int b = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (b >= GSIZE) return;
    const size_t gb = size_t(grp) * GSIZE + b;
    const uint64_t key = ws->prop_key[gb];
    if (key == ~0ull) return;
    const uint64_t pk = ws->prop_abcd[gb];
    const uint16_t a  = uint16_t(pk & 0xffffu);
    const uint16_t bb = uint16_t((pk >> 16) & 0xffffu);
    const uint16_t c  = uint16_t((pk >> 32) & 0xffffu);
    const uint16_t d  = uint16_t((pk >> 48) & 0xffffu);
    const uint64_t* clm = ws->claim + size_t(grp) * GSIZE;
    if (clm[a] == key && clm[bb] == key && clm[c] == key && clm[d] == key) {
        uint8_t* ugrp = ws->used_flags + size_t(grp) * GSIZE;
        ugrp[a] = 1u; ugrp[bb] = 1u; ugrp[c] = 1u; ugrp[d] = 1u;
        const uint32_t q = atomicAdd(&ws->quad_cnt[grp], 1u);
        const int g0 = grp * GSIZE;
        const uint16_t base_row = uint16_t(g0 & 4095);
        perm[g0 + 4u * q + 0u] = uint16_t(base_row + a);
        perm[g0 + 4u * q + 1u] = uint16_t(base_row + bb);
        perm[g0 + 4u * q + 2u] = uint16_t(base_row + c);
        perm[g0 + 4u * q + 3u] = uint16_t(base_row + d);
    }
}

template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 4)
parc4_tail_kernel(const uint8_t* __restrict__ dist_u8,
                  const Workspace* __restrict__ ws,
                  uint16_t* __restrict__ perm) {
    constexpr int kThreads = GSIZE / 4;
    constexpr int kWarps = kThreads / 32;
    constexpr int kShift = (GSIZE == 2048) ? 11 : 12;
    constexpr uint32_t kMask = uint32_t(GSIZE - 1);
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * GSIZE * GSIZE;
    const uint8_t* ugrp = ws->used_flags + size_t(grp) * GSIZE;
    const uint32_t col_base = uint32_t(tid * 4);
    uint8_t used = 0u;
    #pragma unroll
    for (int b = 0; b < 4; ++b) if (ugrp[col_base + b]) used |= uint8_t(1u << b);

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    const int q_start = int(ws->quad_cnt[grp]);
    for (int q = q_start; q < GSIZE / 4; ++q) {
        const uint32_t cand = (used != 0x0fu) ? (col_base + uint32_t(__ffs(int(~uint32_t(used))) - 1)) : 0xffffffffu;
        const int a = int(block_min(cand, 0) & kMask);
        if ((a >> 2) == tid) { perm[g0 + 4 * q + 0] = uint16_t(base_row + a); used |= uint8_t(1u << (a & 3)); }
        const uint32_t va = reinterpret_cast<const uint32_t*>(dgrp + size_t(a) * GSIZE)[tid];
        uint32_t best = 0xffffffffu;
        if (used != 0x0fu) {
            #pragma unroll
            for (int b = 0; b < 4; ++b) if (!(used & (1u << b)))
                best = min(best, (((va >> (b * 8)) & 255u) << kShift) | (col_base + uint32_t(b)));
        }
        const int b_idx = int(block_min(best, 1) & kMask);
        if ((b_idx >> 2) == tid) { perm[g0 + 4 * q + 1] = uint16_t(base_row + b_idx); used |= uint8_t(1u << (b_idx & 3)); }
        const uint32_t vb = reinterpret_cast<const uint32_t*>(dgrp + size_t(b_idx) * GSIZE)[tid];
        best = 0xffffffffu;
        if (used != 0x0fu) {
            #pragma unroll
            for (int b = 0; b < 4; ++b) if (!(used & (1u << b)))
                best = min(best, (((vb >> (b * 8)) & 255u) << kShift) | (col_base + uint32_t(b)));
        }
        const int c_idx = int(block_min(best, 0) & kMask);
        if ((c_idx >> 2) == tid) { perm[g0 + 4 * q + 2] = uint16_t(base_row + c_idx); used |= uint8_t(1u << (c_idx & 3)); }
        const uint32_t vc = reinterpret_cast<const uint32_t*>(dgrp + size_t(c_idx) * GSIZE)[tid];
        best = 0xffffffffu;
        if (used != 0x0fu) {
            #pragma unroll
            for (int b = 0; b < 4; ++b) if (!(used & (1u << b))) {
                const uint32_t d = 10u * ((vc >> (b * 8)) & 255u) + 7u * ((va >> (b * 8)) & 255u);
                best = min(best, (d << kShift) | (col_base + uint32_t(b)));
            }
        }
        const int d_idx = int(block_min(best, 1) & kMask);
        if ((d_idx >> 2) == tid) { perm[g0 + 4 * q + 3] = uint16_t(base_row + d_idx); used |= uint8_t(1u << (d_idx & 3)); }
    }
}

// 32-Chain Parallel D4 Chainer init (STACK:0: zero local arrays; perm[] read-only -> zero cross-CTA race!)
template<int GSIZE>
__global__ void __launch_bounds__(256, 4)
d4_par32_init_kernel(const uint8_t* __restrict__ dist_u8,
                     const uint16_t* __restrict__ perm,
                     Workspace* __restrict__ ws) {
    constexpr int kQuads = GSIZE / 4;
    constexpr int kChains = kQuads / 32;
    const int grp = int(blockIdx.y);
    const int q = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (q >= kQuads) return;
    const int g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * GSIZE * GSIZE;

    const uint16_t a0 = uint16_t(perm[g0 + 4 * q + 0] - base_row);
    const uint16_t a1 = uint16_t(perm[g0 + 4 * q + 1] - base_row);
    const uint16_t a2 = uint16_t(perm[g0 + 4 * q + 2] - base_row);
    const uint16_t a3 = uint16_t(perm[g0 + 4 * q + 3] - base_row);

    const int gq = grp * kQuads + q;
    ws->q_verts[gq * 4 + 0] = a0; ws->q_verts[gq * 4 + 1] = a1;
    ws->q_verts[gq * 4 + 2] = a2; ws->q_verts[gq * 4 + 3] = a3;

    const uint32_t e0 = dgrp[size_t(a0) * GSIZE + a1];
    const uint32_t e1 = dgrp[size_t(a1) * GSIZE + a2];
    const uint32_t e2 = dgrp[size_t(a2) * GSIZE + a3];
    const uint32_t e3 = dgrp[size_t(a3) * GSIZE + a0];
    const uint32_t r0 = 32u * e0 + 23u * e1 + 30u * e2;
    const uint32_t r1 = 32u * e1 + 23u * e2 + 30u * e3;
    const uint32_t r2 = 32u * e2 + 23u * e3 + 30u * e0;
    const uint32_t r3 = 32u * e3 + 23u * e0 + 30u * e1;
    const uint32_t r4 = 32u * e3 + 23u * e2 + 30u * e1;
    const uint32_t r5 = 32u * e0 + 23u * e3 + 30u * e2;
    const uint32_t r6 = 32u * e1 + 23u * e0 + 30u * e3;
    const uint32_t r7 = 32u * e2 + 23u * e1 + 30u * e0;
    const uint32_t mv = min(min(min((r0 << 3) | 0u, (r1 << 3) | 1u), min((r2 << 3) | 2u, (r3 << 3) | 3u)),
                            min(min((r4 << 3) | 4u, (r5 << 3) | 5u), min((r6 << 3) | 6u, (r7 << 3) | 7u)));
    const uint32_t mn = mv >> 3, init_ori = mv & 7u;
    uint16_t* pi = ws->q_pi + gq * 8;
    pi[0] = uint16_t(r0 - mn); pi[1] = uint16_t(r1 - mn); pi[2] = uint16_t(r2 - mn); pi[3] = uint16_t(r3 - mn);
    pi[4] = uint16_t(r4 - mn); pi[5] = uint16_t(r5 - mn); pi[6] = uint16_t(r6 - mn); pi[7] = uint16_t(r7 - mn);

    if (q < kChains) {
        ws->q_used[gq] = 1u;
        const int d4_step = (init_ori & 4) ? -1 : 1, d4_start = int(init_ori & 3u);
        auto pick4 = [&](int idx) -> uint16_t {
            return (idx == 0) ? a0 : ((idx == 1) ? a1 : ((idx == 2) ? a2 : a3));
        };
        const uint16_t q0 = pick4(d4_start);
        const uint16_t q1 = pick4((d4_start + d4_step) & 3);
        const uint16_t q2 = pick4((d4_start + 2 * d4_step) & 3);
        const uint16_t q3 = pick4((d4_start + 3 * d4_step) & 3);
        const int gch = grp * kChains + q;
        ws->ch_prev[gch * 4 + 0] = q0;  ws->ch_prev[gch * 4 + 1] = q1;
        ws->ch_prev[gch * 4 + 2] = q2;  ws->ch_prev[gch * 4 + 3] = q3;
        ws->ch_first[gch * 4 + 0] = q0; ws->ch_first[gch * 4 + 1] = q1;
        ws->ch_first[gch * 4 + 2] = q2; ws->ch_first[gch * 4 + 3] = q3;
    } else {
        ws->q_used[gq] = 0u;
    }
}

template<int GSIZE>
__global__ void __launch_bounds__(256)
d4_par32_eval_kernel(const uint8_t* __restrict__ dist_u8, Workspace* __restrict__ ws) {
    constexpr int kQuads = GSIZE / 4;
    constexpr int kChains = kQuads / 32;
    constexpr int kQBits = (GSIZE == 2048) ? 9 : 10;
    constexpr int kPerThread = kQuads / 256;

    __shared__ __align__(16) uint32_t s_tail[GSIZE];
    __shared__ uint32_t s_wbest[8];

    const int ch = int(blockIdx.x);
    const int grp = int(blockIdx.y);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int gch = grp * kChains + ch;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * GSIZE * GSIZE;

    const uint16_t pr0 = ws->ch_prev[gch * 4 + 0];
    const uint16_t pr1 = ws->ch_prev[gch * 4 + 1];
    const uint16_t pr2 = ws->ch_prev[gch * 4 + 2];
    const uint16_t pr3 = ws->ch_prev[gch * 4 + 3];
    auto store_pack4 = [&](int dst_q4, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
        const uint32_t t01_lo = __byte_perm(w0, w1, 0x5140u);
        const uint32_t t23_lo = __byte_perm(w2, w3, 0x5140u);
        const uint32_t t01_hi = __byte_perm(w0, w1, 0x7362u);
        const uint32_t t23_hi = __byte_perm(w2, w3, 0x7362u);
        reinterpret_cast<uint4*>(s_tail)[dst_q4] = make_uint4(
            __byte_perm(t01_lo, t23_lo, 0x5410u),
            __byte_perm(t01_lo, t23_lo, 0x7632u),
            __byte_perm(t01_hi, t23_hi, 0x5410u),
            __byte_perm(t01_hi, t23_hi, 0x7632u));
    };
    if constexpr (GSIZE == 4096) {
        const uint4 v0 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr0) * 4096u) + tid);
        const uint4 v1 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr1) * 4096u) + tid);
        const uint4 v2 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr2) * 4096u) + tid);
        const uint4 v3 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr3) * 4096u) + tid);
        store_pack4(tid * 4 + 0, v0.x, v1.x, v2.x, v3.x);
        store_pack4(tid * 4 + 1, v0.y, v1.y, v2.y, v3.y);
        store_pack4(tid * 4 + 2, v0.z, v1.z, v2.z, v3.z);
        store_pack4(tid * 4 + 3, v0.w, v1.w, v2.w, v3.w);
    } else {
        const uint2 v0 = __ldg(reinterpret_cast<const uint2*>(dgrp + size_t(pr0) * 2048u) + tid);
        const uint2 v1 = __ldg(reinterpret_cast<const uint2*>(dgrp + size_t(pr1) * 2048u) + tid);
        const uint2 v2 = __ldg(reinterpret_cast<const uint2*>(dgrp + size_t(pr2) * 2048u) + tid);
        const uint2 v3 = __ldg(reinterpret_cast<const uint2*>(dgrp + size_t(pr3) * 2048u) + tid);
        store_pack4(tid * 2 + 0, v0.x, v1.x, v2.x, v3.x);
        store_pack4(tid * 2 + 1, v0.y, v1.y, v2.y, v3.y);
    }
    __syncthreads();

    const uint8_t* qused = ws->q_used + grp * kQuads;
    const uint2* qv2 = reinterpret_cast<const uint2*>(ws->q_verts + grp * kQuads * 4);
    const uint4* pi4 = reinterpret_cast<const uint4*>(ws->q_pi + grp * kQuads * 8);

    uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu;
    #pragma unroll
    for (int m = 0; m < kPerThread; ++m) {
        const int q = tid + m * 256;
        if (!qused[q]) {
            const uint2 av = __ldg(qv2 + q);
            const uint16_t a0 = uint16_t(av.x & 0xffffu), a1 = uint16_t(av.x >> 16);
            const uint16_t a2 = uint16_t(av.y & 0xffffu), a3 = uint16_t(av.y >> 16);
            auto sc_of = [&](uint16_t ak, uint32_t& o0, uint32_t& o1, uint32_t& o2, uint32_t& o3) {
                const uint32_t pk = s_tail[ak];
                const uint32_t dr0 = pk & 255u, dr1 = (pk >> 8) & 255u;
                const uint32_t dr2 = (pk >> 16) & 255u, dr3 = pk >> 24;
                o0 = 30u * dr3 + 7u * dr0; o1 = 30u * dr0 + 7u * dr1;
                o2 = 30u * dr1 + 7u * dr2; o3 = 30u * dr2 + 7u * dr3;
            };
            uint32_t s00, s10, s20, s30, s01, s11, s21, s31, s02, s12, s22, s32, s03, s13, s23, s33;
            sc_of(a0, s00, s10, s20, s30); sc_of(a1, s01, s11, s21, s31);
            sc_of(a2, s02, s12, s22, s32); sc_of(a3, s03, s13, s23, s33);
            const uint4 pv = __ldg(pi4 + q);
            const uint32_t c0 = s00 + s11 + s22 + s33 + (pv.x & 0xffffu);
            const uint32_t c1 = s01 + s12 + s23 + s30 + (pv.x >> 16);
            const uint32_t c2 = s02 + s13 + s20 + s31 + (pv.y & 0xffffu);
            const uint32_t c3 = s03 + s10 + s21 + s32 + (pv.y >> 16);
            const uint32_t c4 = s00 + s13 + s22 + s31 + (pv.z & 0xffffu);
            const uint32_t c5 = s01 + s10 + s23 + s32 + (pv.z >> 16);
            const uint32_t c6 = s02 + s11 + s20 + s33 + (pv.w & 0xffffu);
            const uint32_t c7 = s03 + s12 + s21 + s30 + (pv.w >> 16);
            const uint32_t bv = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                    min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u)));
            const uint32_t packed = ((bv >> 3) << (kQBits + 3)) | (uint32_t(q) << 3) | (bv & 7u);
            if (packed < r1) {
                if (packed < r0) { r1 = r0; r0 = packed; }
                else             { r1 = packed; }
            }
        }
    }

    uint32_t* out = ws->cands + gch * 8;
    #pragma unroll
    for (int k = 0; k < 8; ++k) {
        const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
        if (lane == 0) s_wbest[warp] = wm;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_wbest[lane] : 0xffffffffu;
        const uint32_t bm = __reduce_min_sync(0xffffffffu, wv);
        if (tid == 0) out[k] = bm;
        if (r0 == bm) { r0 = r1; r1 = 0xffffffffu; }
        __syncthreads();
    }
}

// 1-warp-per-group Arbiter (STACK:0 via bank-conflict-free SMEM s_c[8][32]!)
template<int GSIZE>
__global__ void __launch_bounds__(32, 4)
d4_par32_arbiter_kernel(uint16_t* __restrict__ perm, Workspace* __restrict__ ws, int s) {
    constexpr int kQuads = GSIZE / 4;
    constexpr int kChains = kQuads / 32;
    constexpr int kQBits = (GSIZE == 2048) ? 9 : 10;
    constexpr uint32_t kQMask = uint32_t(kQuads - 1);
    __shared__ uint32_t s_c[8][32];

    const int grp = int(blockIdx.x);
    const int lane = int(threadIdx.x);
    const int g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    uint8_t* qused = ws->q_used + grp * kQuads;
    const uint16_t* qv_base = ws->q_verts + grp * kQuads * 4;

    if (lane < kChains) {
        if (s == 1) {
            const int gch0 = grp * kChains + lane;
            const int slot0 = (lane >> 1) * 64 + (lane & 1);
            perm[g0 + 4 * slot0 + 0] = uint16_t(base_row + ws->ch_first[gch0 * 4 + 0]);
            perm[g0 + 4 * slot0 + 1] = uint16_t(base_row + ws->ch_first[gch0 * 4 + 1]);
            perm[g0 + 4 * slot0 + 2] = uint16_t(base_row + ws->ch_first[gch0 * 4 + 2]);
            perm[g0 + 4 * slot0 + 3] = uint16_t(base_row + ws->ch_first[gch0 * 4 + 3]);
        }
        const uint32_t* src = ws->cands + (grp * kChains + lane) * 8;
        #pragma unroll
        for (int i = 0; i < 8; ++i) s_c[i][lane] = src[i];
    }
    int ptr = 0;
    bool done = (lane >= kChains);
    int win_q = -1, win_ori = 0;

    for (int iter = 0; iter < kChains; ++iter) {
        if (!done) {
            while (ptr < 8) {
                const uint32_t v = s_c[ptr][lane];
                if (v == 0xffffffffu) { ptr = 8; break; }
                if (!qused[(v >> 3) & kQMask]) break;
                ++ptr;
            }
        }
        const uint32_t offer = (!done && ptr < 8)
            ? (((s_c[ptr][lane] >> (kQBits + 3)) << 5) | uint32_t(lane))
            : 0xffffffffu;
        const uint32_t w = __reduce_min_sync(0xffffffffu, offer);
        if (w == 0xffffffffu) break;
        if (lane == int(w & 31u)) {
            const uint32_t v = s_c[ptr][lane];
            win_q = int((v >> 3) & kQMask);
            win_ori = int(v & 7u);
            qused[win_q] = 1u;
            done = true;
        }
        __syncwarp();
    }

    const unsigned rem_mask = __ballot_sync(0xffffffffu, !done);
    if (rem_mask) {
        if (lane == 0) {
            int scan = 0;
            for (int ch = 0; ch < kChains; ++ch) {
                if (rem_mask & (1u << ch)) {
                    while (scan < kQuads && qused[scan]) ++scan;
                    qused[scan] = 1u;
                    const uint16_t q0 = qv_base[scan * 4 + 0], q1 = qv_base[scan * 4 + 1];
                    const uint16_t q2 = qv_base[scan * 4 + 2], q3 = qv_base[scan * 4 + 3];
                    const int gch = grp * kChains + ch;
                    ws->ch_prev[gch * 4 + 0] = q0; ws->ch_prev[gch * 4 + 1] = q1;
                    ws->ch_prev[gch * 4 + 2] = q2; ws->ch_prev[gch * 4 + 3] = q3;
                    const int slot = (ch >> 1) * 64 + s * 2 + (ch & 1);
                    perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
                    perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
                    perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
                    perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
                }
            }
        }
        __syncwarp();
    }

    if (lane < kChains && win_q >= 0) {
        const int d4_step = (win_ori & 4) ? -1 : 1, d4_start = win_ori & 3;
        const uint16_t q0 = qv_base[win_q * 4 + d4_start];
        const uint16_t q1 = qv_base[win_q * 4 + ((d4_start + d4_step) & 3)];
        const uint16_t q2 = qv_base[win_q * 4 + ((d4_start + 2 * d4_step) & 3)];
        const uint16_t q3 = qv_base[win_q * 4 + ((d4_start + 3 * d4_step) & 3)];
        const int gch = grp * kChains + lane;
        ws->ch_prev[gch * 4 + 0] = q0; ws->ch_prev[gch * 4 + 1] = q1;
        ws->ch_prev[gch * 4 + 2] = q2; ws->ch_prev[gch * 4 + 3] = q3;
        const int slot = (lane >> 1) * 64 + s * 2 + (lane & 1);
        perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
        perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
        perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
        perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
    }

    if (s == 30) {
        __syncwarp();
        if (lane == 0) {
            int cnt = 0;
            uint16_t* rq = ws->rem_q + grp * kChains;
            for (int q = 0; q < kQuads; ++q) {
                if (!qused[q]) rq[cnt++] = uint16_t(q);
            }
        }
    }
}

template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 4)
d4_par32_close_kernel(const uint8_t* __restrict__ dist_u8,
                      uint16_t* __restrict__ perm,
                      Workspace* __restrict__ ws) {
    constexpr int kQuads = GSIZE / 4;
    constexpr int kChains = kQuads / 32;
    constexpr int kThreads = kChains * kChains;
    __shared__ uint32_t s_mat[kChains][kChains];
    __shared__ uint16_t s_rq[kChains];

    const int grp = int(blockIdx.x);
    const int tid = int(threadIdx.x);
    if (tid >= kThreads) return;
    const int ch = tid / kChains;
    const int j  = tid % kChains;
    const int g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * GSIZE * GSIZE;
    const uint16_t* qv_base = ws->q_verts + grp * kQuads * 4;
    const uint16_t* pi_base = ws->q_pi + grp * kQuads * 8;

    if (tid < kChains) s_rq[tid] = ws->rem_q[grp * kChains + tid];
    __syncthreads();

    const int q = int(s_rq[j]);
    const int gch = grp * kChains + ch;
    const uint16_t pr0 = ws->ch_prev[gch * 4 + 0], pr1 = ws->ch_prev[gch * 4 + 1];
    const uint16_t pr2 = ws->ch_prev[gch * 4 + 2], pr3 = ws->ch_prev[gch * 4 + 3];
    const uint16_t fr0 = ws->ch_first[gch * 4 + 0], fr1 = ws->ch_first[gch * 4 + 1];
    const uint16_t fr2 = ws->ch_first[gch * 4 + 2], fr3 = ws->ch_first[gch * 4 + 3];
    const uint16_t a0 = qv_base[q * 4 + 0], a1 = qv_base[q * 4 + 1];
    const uint16_t a2 = qv_base[q * 4 + 2], a3 = qv_base[q * 4 + 3];

    auto sc_of = [&](uint16_t ak, uint32_t& o0, uint32_t& o1, uint32_t& o2, uint32_t& o3) {
        const uint32_t dr0 = dgrp[size_t(pr0)*GSIZE+ak], dr1 = dgrp[size_t(pr1)*GSIZE+ak];
        const uint32_t dr2 = dgrp[size_t(pr2)*GSIZE+ak], dr3 = dgrp[size_t(pr3)*GSIZE+ak];
        const uint32_t df0 = dgrp[size_t(fr0)*GSIZE+ak], df1 = dgrp[size_t(fr1)*GSIZE+ak];
        const uint32_t df2 = dgrp[size_t(fr2)*GSIZE+ak], df3 = dgrp[size_t(fr3)*GSIZE+ak];
        o0 = 30u*(dr3 + df1) + 7u*(dr0 + df0);
        o1 = 30u*(dr0 + df2) + 7u*(dr1 + df1);
        o2 = 30u*(dr1 + df3) + 7u*(dr2 + df2);
        o3 = 30u*(dr2 + df0) + 7u*(dr3 + df3);
    };
    uint32_t s00, s10, s20, s30, s01, s11, s21, s31, s02, s12, s22, s32, s03, s13, s23, s33;
    sc_of(a0, s00, s10, s20, s30); sc_of(a1, s01, s11, s21, s31);
    sc_of(a2, s02, s12, s22, s32); sc_of(a3, s03, s13, s23, s33);
    const uint16_t* pi = pi_base + q * 8;
    const uint32_t c0 = s00+s11+s22+s33+pi[0], c1 = s01+s12+s23+s30+pi[1];
    const uint32_t c2 = s02+s13+s20+s31+pi[2], c3 = s03+s10+s21+s32+pi[3];
    const uint32_t c4 = s00+s13+s22+s31+pi[4], c5 = s01+s10+s23+s32+pi[5];
    const uint32_t c6 = s02+s11+s20+s33+pi[6], c7 = s03+s12+s21+s30+pi[7];
    s_mat[ch][j] = min(min(min((c0<<3)|0u, (c1<<3)|1u), min((c2<<3)|2u, (c3<<3)|3u)),
                       min(min((c4<<3)|4u, (c5<<3)|5u), min((c6<<3)|6u, (c7<<3)|7u)));
    __syncthreads();

    if (tid < 32) {
        const int lane = tid;
        uint32_t used_j = 0u;
        bool done = (lane >= kChains);
        int my_j = -1, my_ori = 0;
        for (int it = 0; it < kChains; ++it) {
            uint32_t best = 0xffffffffu;
            int bj = -1, bo = 0;
            if (!done) {
                for (int jj = 0; jj < kChains; ++jj) {
                    if (!(used_j & (1u << jj))) {
                        const uint32_t v = s_mat[lane][jj];
                        const uint32_t k = ((v >> 3) << 5) | uint32_t(lane);
                        if (k < best) { best = k; bj = jj; bo = int(v & 7u); }
                    }
                }
            }
            const uint32_t w = __reduce_min_sync(0xffffffffu, best);
            const int wch = int(w & 31u);
            const int wj = __shfl_sync(0xffffffffu, bj, wch);
            used_j |= (1u << wj);
            if (lane == wch) { my_j = bj; my_ori = bo; done = true; }
        }
        if (lane < kChains) {
            const int wq = int(s_rq[my_j]);
            const int d4_step = (my_ori & 4) ? -1 : 1, d4_start = my_ori & 3;
            const uint16_t q0 = qv_base[wq * 4 + d4_start];
            const uint16_t q1 = qv_base[wq * 4 + ((d4_start + d4_step) & 3)];
            const uint16_t q2 = qv_base[wq * 4 + ((d4_start + 2 * d4_step) & 3)];
            const uint16_t q3 = qv_base[wq * 4 + ((d4_start + 3 * d4_step) & 3)];
            const int slot = (lane >> 1) * 64 + 31 * 2 + (lane & 1);
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
    }
}

template<int GSIZE, int K_MAX, int ROUNDS, int REF_RD, bool SYM_CUT, int N_LAYERS = 1>
inline void launch_parc4_quads_only(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm, cudaStream_t st) {
    constexpr int kNGrp = (N_LAYERS * 4096) / GSIZE;

    topk32_extract_kernel<GSIZE, false><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
    for (int rd = 0; rd < ROUNDS; ++rd) {
        if (REF_RD > 0 && rd == REF_RD) {
            topk32_extract_kernel<GSIZE, true><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
        }
        parc4_compact_pot_kernel<GSIZE, 3><<<dim3(GSIZE / 256, kNGrp), 256, 0, st>>>(ws);
        parc4_propose_kernel<GSIZE, K_MAX, 3, SYM_CUT><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
        parc4_accept_kernel<GSIZE><<<dim3(GSIZE / 256, kNGrp), 256, 0, st>>>(ws, perm);
    }
    parc4_tail_kernel<GSIZE><<<kNGrp, GSIZE / 4, 0, st>>>(dist_u8, ws, perm);
}

template<int GSIZE, int K_MAX, int ROUNDS, int REF_RD, bool SYM_CUT, int N_LAYERS = 4>
inline void launch_parc4_d4_steps(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm, cudaStream_t st) {
    constexpr int kNGrp = (N_LAYERS * 4096) / GSIZE;
    constexpr int kQuads = GSIZE / 4;
    constexpr int kChains = kQuads / 32;

    topk32_extract_kernel<GSIZE, false><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
    for (int rd = 0; rd < ROUNDS; ++rd) {
        if (REF_RD > 0 && rd == REF_RD) {
            topk32_extract_kernel<GSIZE, true><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
        }
        parc4_compact_pot_kernel<GSIZE, 3><<<dim3(GSIZE / 256, kNGrp), 256, 0, st>>>(ws);
        parc4_propose_kernel<GSIZE, K_MAX, 3, SYM_CUT><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
        parc4_accept_kernel<GSIZE><<<dim3(GSIZE / 256, kNGrp), 256, 0, st>>>(ws, perm);
    }
    parc4_tail_kernel<GSIZE><<<kNGrp, GSIZE / 4, 0, st>>>(dist_u8, ws, perm);

    d4_par32_init_kernel<GSIZE><<<dim3(kQuads / 256, kNGrp), 256, 0, st>>>(dist_u8, perm, ws);
    for (int s = 1; s < 31; ++s) {
        d4_par32_eval_kernel<GSIZE><<<dim3(kChains, kNGrp), 256, 0, st>>>(dist_u8, ws);
        d4_par32_arbiter_kernel<GSIZE><<<kNGrp, 32, 0, st>>>(perm, ws, s);
    }
    d4_par32_close_kernel<GSIZE><<<kNGrp, GSIZE / 4, 0, st>>>(dist_u8, perm, ws);
}

// =========================================================================
// Mode 1: Bugfixed PR #668 32-chain parallel Joint-Greedy + Arbiter (G=4096)
// Fixes the divergent __ballot_sync/__syncwarp deadlock in fallback!
// =========================================================================
template<int N_LAYERS = 4>
__global__ void __launch_bounds__(256)
jg4096_init_kernel(uint16_t* __restrict__ perm, Workspace* __restrict__ ws) {
    const int grp = int(blockIdx.y);
    const int u = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (u >= 4096) return;
    const bool is_seed = (u < 32);
    ws->used_flags[size_t(grp) * 4096u + u] = is_seed ? 1u : 0u;
    if (is_seed) {
        const int gch = grp * 32 + u;
        ws->q_verts[gch * 4 + 0] = uint16_t(u);
        ws->ch_first[gch * 4 + 0] = uint16_t(u);
        const int slot = (u >> 1) * 64 + (u & 1);
        perm[size_t(grp) * 4096u + 4 * slot + 0] = uint16_t(u);
    }
}

template<int P, int STAGE>
__global__ void __launch_bounds__(256)
jg4096_eval_kernel(const uint8_t* __restrict__ dist_u8, Workspace* __restrict__ ws) {
    __shared__ uint32_t s_wbest[8];
    const int c = int(blockIdx.x);
    const int grp = int(blockIdx.y);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 4096u * 4096u;
    const uint8_t* ugrp = ws->used_flags + size_t(grp) * 4096u;
    const int gch = grp * 32 + c;

    const uint8_t* d_pr_rot = (STAGE > 0) ? (dgrp + size_t(ws->ch_prev[gch * 4 + ((P + 3) & 3)]) * 4096u) : nullptr;
    const uint8_t* d_pr_id  = (STAGE > 0) ? (dgrp + size_t(ws->ch_prev[gch * 4 + P]) * 4096u) : nullptr;
    const uint8_t* d_in     = (P > 0)     ? (dgrp + size_t(ws->q_verts[gch * 4 + (P - 1)]) * 4096u) : nullptr;
    const uint8_t* d_nx_rot = (STAGE == 2) ? (dgrp + size_t(ws->ch_first[gch * 4 + ((P + 1) & 3)]) * 4096u) : nullptr;
    const uint8_t* d_nx_id  = (STAGE == 2) ? (dgrp + size_t(ws->ch_first[gch * 4 + P]) * 4096u) : nullptr;
    constexpr int kWIn = (P == 1) ? 32 : ((P == 2) ? 23 : ((P == 3) ? 30 : 0));

    uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu;
    #pragma unroll 4
    for (int m = 0; m < 16; ++m) {
        const int v = tid + m * 256;
        if (!ugrp[v]) {
            uint32_t cost = 0u;
            if constexpr (STAGE > 0) {
                cost += 30u * uint32_t(__ldg(d_pr_rot + v)) + 7u * uint32_t(__ldg(d_pr_id + v));
            }
            if constexpr (P > 0) {
                cost += uint32_t(kWIn) * uint32_t(__ldg(d_in + v));
            }
            if constexpr (STAGE == 2) {
                cost += 30u * uint32_t(__ldg(d_nx_rot + v)) + 7u * uint32_t(__ldg(d_nx_id + v));
            }
            const uint32_t packed = (cost << 12) | uint32_t(v);
            if (packed < r1) {
                if (packed < r0) { r1 = r0; r0 = packed; }
                else             { r1 = packed; }
            }
        }
    }

    uint32_t* out = ws->cands + gch * 8;
    #pragma unroll
    for (int k = 0; k < 8; ++k) {
        const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
        if (lane == 0) s_wbest[warp] = wm;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_wbest[lane] : 0xffffffffu;
        const uint32_t bm = __reduce_min_sync(0xffffffffu, wv);
        if (tid == 0) out[k] = bm;
        if (r0 == bm) { r0 = r1; r1 = 0xffffffffu; }
        __syncthreads();
    }
}

__global__ void __launch_bounds__(32, 4)
jg4096_arbiter_kernel(uint16_t* __restrict__ perm, Workspace* __restrict__ ws, int s, int p) {
    __shared__ uint32_t s_c[8][32];
    const int grp = int(blockIdx.x);
    const int lane = int(threadIdx.x);
    uint8_t* ugrp = ws->used_flags + size_t(grp) * 4096u;

    const uint32_t* src = ws->cands + (grp * 32 + lane) * 8;
    #pragma unroll
    for (int i = 0; i < 8; ++i) s_c[i][lane] = src[i];

    int ptr = 0;
    bool done = false;
    int win_v = -1;

    for (int it = 0; it < 32; ++it) {
        if (!done) {
            while (ptr < 8) {
                const uint32_t v = s_c[ptr][lane];
                if (v == 0xffffffffu || !ugrp[v & 4095u]) break;
                ++ptr;
            }
        }
        uint32_t key = 0xffffffffu;
        if (!done && ptr < 8) {
            const uint32_t v = s_c[ptr][lane];
            if (v != 0xffffffffu) key = ((v >> 12) << 5) | uint32_t(lane);
        }
        const uint32_t w = __reduce_min_sync(0xffffffffu, key);
        if (w == 0xffffffffu) break;
        __syncwarp();
        const int wch = int(w & 31u);
        if (lane == wch) {
            win_v = int(s_c[ptr][lane] & 4095u);
            ugrp[win_v] = 1u;
            done = true;
        }
        __syncwarp();
    }

    // 100% uniform warp-level fallback (all 32 lanes participate in __ballot_sync/__syncwarp!)
    if (__any_sync(0xffffffffu, !done)) {
        for (int it = 0; it < 32; ++it) {
            const unsigned mask = __ballot_sync(0xffffffffu, !done);
            if (!mask) break;
            const int wch = __ffs(int(mask)) - 1;
            if (lane == wch) {
                for (int v = 0; v < 4096; ++v) {
                    if (!ugrp[v]) { win_v = v; ugrp[v] = 1u; done = true; break; }
                }
            }
            __syncwarp();
        }
    }

    const int gch = grp * 32 + lane;
    ws->q_verts[gch * 4 + p] = uint16_t(win_v);
    if (s == 0) ws->ch_first[gch * 4 + p] = uint16_t(win_v);
    if (p == 3) {
        #pragma unroll
        for (int k = 0; k < 4; ++k) ws->ch_prev[gch * 4 + k] = ws->q_verts[gch * 4 + k];
    }
    const int slot = (lane >> 1) * 64 + s * 2 + (lane & 1);
    perm[size_t(grp) * 4096u + 4 * slot + p] = uint16_t(win_v);
}

template<int N_LAYERS = 4>
inline void launch_jg_arb_4096(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm, cudaStream_t st) {
    jg4096_init_kernel<N_LAYERS><<<dim3(16, N_LAYERS), 256, 0, st>>>(perm, ws);
    jg4096_eval_kernel<1, 0><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 0, 1);
    jg4096_eval_kernel<2, 0><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 0, 2);
    jg4096_eval_kernel<3, 0><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 0, 3);
    for (int s = 1; s < 31; ++s) {
        jg4096_eval_kernel<0, 1><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
        jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, s, 0);
        jg4096_eval_kernel<1, 1><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
        jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, s, 1);
        jg4096_eval_kernel<2, 1><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
        jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, s, 2);
        jg4096_eval_kernel<3, 1><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
        jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, s, 3);
    }
    jg4096_eval_kernel<0, 2><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 31, 0);
    jg4096_eval_kernel<1, 2><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 31, 1);
    jg4096_eval_kernel<2, 2><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 31, 2);
    jg4096_eval_kernel<3, 2><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws);
    jg4096_arbiter_kernel<<<N_LAYERS, 32, 0, st>>>(perm, ws, 31, 3);
}

// =========================================================================
// Mode 2: JG32_CBM (BW=8, CH=4, a=0.00) Chunked Parallel 32-Chain Beam Search
// 0 topk32, 0 cluster barriers, 0 CCTL.IVALL, 0 MEMBAR.ALL.GPU, 32 chunks!
// Each CTA (32 chains x N_LAYERS) builds an exact BW=8 beam over 1 full quad
// (len=3 at s=0; len=4 at s=1..31) using 8 warps = 1 warp/beam with coalesced
// LDG.E.128 + bank-conflict-free SMEM base-cost precompute, then commits via
// a 1-warp min-cost arbiter with 100% uniform cooperative fallback.
// =========================================================================
__device__ __forceinline__ void jg32_ins4(uint32_t key, uint32_t& r0, uint32_t& r1, uint32_t& r2, uint32_t& r3) {
    if (key < r3) {
        if (key < r1) {
            if (key < r0) { r3 = r2; r2 = r1; r1 = r0; r0 = key; }
            else          { r3 = r2; r2 = r1; r1 = key; }
        } else {
            if (key < r2) { r3 = r2; r2 = key; }
            else          { r3 = key; }
        }
    }
}

__global__ void __launch_bounds__(256)
jg32_cbm_init_kernel(Workspace* __restrict__ ws) {
    const int grp = int(blockIdx.x);
    const int tid = int(threadIdx.x);
    uint4* u4 = reinterpret_cast<uint4*>(ws->used_flags + size_t(grp) * 4096u);
    u4[tid] = (tid < 2)
        ? make_uint4(0x01010101u, 0x01010101u, 0x01010101u, 0x01010101u)
        : make_uint4(0u, 0u, 0u, 0u);
    if (tid < 32) {
        ws->ch_hist[(size_t(grp) * 32u + size_t(tid)) * 128u] = uint16_t(tid);
    }
}

template<int BW, int STAGE>
__global__ void __launch_bounds__(256, 2)
jg32_cbm_chunk_kernel(const uint8_t* __restrict__ dist_u8, Workspace* __restrict__ ws, int t0) {
    static_assert(BW == 8);
    static_assert(STAGE >= 0 && STAGE <= 2);
    constexpr int kLen = (STAGE == 0) ? 3 : 4;

    __shared__ __align__(16) uint8_t  s_used[4096];
    __shared__ __align__(16) uint4    s_bc_lo[256];
    __shared__ __align__(16) uint4    s_bc_hi[256];
    __shared__ __align__(16) uint32_t s_cands[64];
    __shared__ __align__(16) int32_t  s_bcost[2][8];
    __shared__ __align__(16) uint16_t s_bpath[2][8][4];

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y);
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int gch  = grp * 32 + c;
    const int s    = (STAGE == 0) ? 0 : (t0 >> 2);

    const uint8_t* dgrp  = dist_u8 + size_t(grp) * 4096u * 4096u;
    const uint16_t* ch_c = ws->ch_hist + size_t(gch) * 128u;

    // Coalesced 16 B/thread load of used_flags[grp][0..4095] into registers & SMEM
    const uint4 u_my = reinterpret_cast<const uint4*>(ws->used_flags + size_t(grp) * 4096u)[tid];
    if constexpr (STAGE == 0) {
        reinterpret_cast<uint4*>(s_used)[tid] = u_my;
    }
    if (tid < 8) {
        s_bcost[0][tid] = 0;
        reinterpret_cast<uint64_t*>(s_bpath[0][tid])[0] = 0ull;
    }
    __syncthreads();

    auto merge_64_to_8 = [&]<int DT>() {
        constexpr int cur = DT & 1;
        constexpr int nxt = cur ^ 1;
        if (warp == 0) {
            uint32_t c0 = s_cands[lane];
            uint32_t c1 = s_cands[lane + 32];
            if (c1 < c0) { uint32_t tmp = c0; c0 = c1; c1 = tmp; }
            #pragma unroll
            for (int k = 0; k < 8; ++k) {
                const uint32_t mn = __reduce_min_sync(0xffffffffu, c0);
                if (lane == 0) {
                    if (mn != 0xffffffffu) {
                        const int32_t tot = int32_t(mn >> 15);
                        const int par     = int((mn >> 12) & 7u);
                        const uint16_t nv = uint16_t(mn & 4095u);
                        s_bcost[nxt][k] = tot;
                        if constexpr (DT == 0) {
                            reinterpret_cast<uint64_t*>(s_bpath[nxt][k])[0] = uint64_t(nv);
                        } else {
                            reinterpret_cast<uint64_t*>(s_bpath[nxt][k])[0] =
                                reinterpret_cast<const uint64_t*>(s_bpath[cur][par])[0];
                            s_bpath[nxt][k][DT] = nv;
                        }
                    } else {
                        s_bcost[nxt][k] = 0x3fffffff;
                    }
                }
                if (c0 == mn) { c0 = c1; c1 = 0xffffffffu; }
            }
        }
        __syncthreads();
    };

    // DT == 0: nb == 1 -> all 8 warps cooperate (16 vertices/thread, 1 LDG.E.128 per row)
    {
        uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
        const int v0 = tid * 16;
        if constexpr (STAGE == 0) {
            const uint8_t* din = dgrp + size_t(ch_c[0]) * 4096u;
            const uint4 vin = __ldg(reinterpret_cast<const uint4*>(din) + tid);
            auto scan0 = [&](uint32_t uw, uint32_t win, int vb) {
                if (uw == 0x01010101u) return;
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    if (((uw >> (b * 8)) & 0xffu) == 0u) {
                        const uint32_t sc = 32u * ((win >> (b * 8)) & 0xffu);
                        jg32_ins4((sc << 12) | uint32_t(vb + b), r0, r1, r2, r3);
                    }
                }
            };
            scan0(u_my.x, vin.x, v0 + 0);
            scan0(u_my.y, vin.y, v0 + 4);
            scan0(u_my.z, vin.z, v0 + 8);
            scan0(u_my.w, vin.w, v0 + 12);
        } else {
            const uint8_t* dpr = dgrp + size_t(ch_c[(s - 1) * 4 + 3]) * 4096u;
            const uint8_t* dpi = dgrp + size_t(ch_c[(s - 1) * 4 + 0]) * 4096u;
            const uint4 vpr = __ldg(reinterpret_cast<const uint4*>(dpr) + tid);
            const uint4 vpi = __ldg(reinterpret_cast<const uint4*>(dpi) + tid);
            uint4 vnr = make_uint4(0u, 0u, 0u, 0u), vni = make_uint4(0u, 0u, 0u, 0u);
            if constexpr (STAGE == 2) {
                const uint8_t* dnr = dgrp + size_t(ch_c[1]) * 4096u;
                const uint8_t* dni = dgrp + size_t(ch_c[0]) * 4096u;
                vnr = __ldg(reinterpret_cast<const uint4*>(dnr) + tid);
                vni = __ldg(reinterpret_cast<const uint4*>(dni) + tid);
            }
            auto scan0 = [&](uint32_t uw, uint32_t wpr, uint32_t wpi, uint32_t wnr, uint32_t wni, int vb) {
                if (uw == 0x01010101u) return;
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    if (((uw >> (b * 8)) & 0xffu) == 0u) {
                        uint32_t pr = (wpr >> (b * 8)) & 0xffu;
                        uint32_t pi = (wpi >> (b * 8)) & 0xffu;
                        if constexpr (STAGE == 2) {
                            pr += (wnr >> (b * 8)) & 0xffu;
                            pi += (wni >> (b * 8)) & 0xffu;
                        }
                        const uint32_t sc = 30u * pr + 7u * pi;
                        jg32_ins4((sc << 12) | uint32_t(vb + b), r0, r1, r2, r3);
                    }
                }
            };
            scan0(u_my.x, vpr.x, vpi.x, vnr.x, vni.x, v0 + 0);
            scan0(u_my.y, vpr.y, vpi.y, vnr.y, vni.y, v0 + 4);
            scan0(u_my.z, vpr.z, vpi.z, vnr.z, vni.z, v0 + 8);
            scan0(u_my.w, vpr.w, vpi.w, vnr.w, vni.w, v0 + 12);
        }
        #pragma unroll
        for (int k = 0; k < 8; ++k) {
            const uint32_t mn = __reduce_min_sync(0xffffffffu, r0);
            if (lane == 0) {
                s_cands[warp * 8 + k] = (mn != 0xffffffffu)
                    ? (((mn >> 12) << 15) | (mn & 4095u))
                    : 0xffffffffu;
            }
            if (r0 == mn) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
        }
        __syncthreads();
        merge_64_to_8.template operator()<0>();
    }

    // DT >= 1: nb == 8 -> 1 warp per active beam b = warp (0..7)
    auto step_beam = [&]<int DT>() {
        constexpr int cur  = DT & 1;
        constexpr int P    = (STAGE == 0) ? (DT + 1) : DT;
        constexpr uint32_t kWIn = (P == 1) ? 32u : ((P == 2) ? 23u : 30u);

        if constexpr (STAGE >= 1) {
            const uint8_t* dpr = dgrp + size_t(ch_c[(s - 1) * 4 + ((P + 3) & 3)]) * 4096u;
            const uint8_t* dpi = dgrp + size_t(ch_c[(s - 1) * 4 + P]) * 4096u;
            const uint4 vpr = __ldg(reinterpret_cast<const uint4*>(dpr) + tid);
            const uint4 vpi = __ldg(reinterpret_cast<const uint4*>(dpi) + tid);
            uint4 vnr = make_uint4(0u, 0u, 0u, 0u), vni = make_uint4(0u, 0u, 0u, 0u);
            if constexpr (STAGE == 2) {
                const uint8_t* dnr = dgrp + size_t(ch_c[(P + 1) & 3]) * 4096u;
                const uint8_t* dni = dgrp + size_t(ch_c[P]) * 4096u;
                vnr = __ldg(reinterpret_cast<const uint4*>(dnr) + tid);
                vni = __ldg(reinterpret_cast<const uint4*>(dni) + tid);
            }
            auto pack_pair = [&](uint32_t uw, uint32_t wpr, uint32_t wpi, uint32_t wnr, uint32_t wni,
                                 uint32_t& out01, uint32_t& out23) {
                auto c_of = [&](int b) -> uint32_t {
                    if (((uw >> (b * 8)) & 0xffu) != 0u) return 0xffffu;
                    uint32_t pr = (wpr >> (b * 8)) & 0xffu;
                    uint32_t pi = (wpi >> (b * 8)) & 0xffu;
                    if constexpr (STAGE == 2) {
                        pr += (wnr >> (b * 8)) & 0xffu;
                        pi += (wni >> (b * 8)) & 0xffu;
                    }
                    return 30u * pr + 7u * pi;
                };
                out01 = c_of(0) | (c_of(1) << 16);
                out23 = c_of(2) | (c_of(3) << 16);
            };
            uint4 lo, hi;
            pack_pair(u_my.x, vpr.x, vpi.x, vnr.x, vni.x, lo.x, lo.y);
            pack_pair(u_my.y, vpr.y, vpi.y, vnr.y, vni.y, lo.z, lo.w);
            pack_pair(u_my.z, vpr.z, vpi.z, vnr.z, vni.z, hi.x, hi.y);
            pack_pair(u_my.w, vpr.w, vpi.w, vnr.w, vni.w, hi.z, hi.w);
            s_bc_lo[tid] = lo;
            s_bc_hi[tid] = hi;
            __syncthreads();
        }

        const int32_t base_c = s_bcost[cur][warp];
        const uint16_t bp0   = s_bpath[cur][warp][0];
        const uint16_t bp1   = (DT >= 2) ? s_bpath[cur][warp][1] : 0xffffu;
        const uint16_t bp2   = (DT >= 3) ? s_bpath[cur][warp][2] : 0xffffu;
        const uint16_t row_in = (DT == 1) ? bp0 : ((DT == 2) ? bp1 : bp2);
        const uint4* din_u4  = reinterpret_cast<const uint4*>(dgrp + size_t(row_in) * 4096u);

        uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
        if (base_c < 0x3fffffff) {
            #pragma unroll 1
            for (int it = 0; it < 8; ++it) {
                const int idx = it * 32 + lane;
                const int v0  = idx * 16;
                const uint4 vin = __ldg(din_u4 + idx);
                uint32_t bp_mask = 0u;
                if (uint32_t(v0 ^ int(bp0)) < 16u) bp_mask |= (1u << (bp0 & 15u));
                if constexpr (DT >= 2) {
                    if (uint32_t(v0 ^ int(bp1)) < 16u) bp_mask |= (1u << (bp1 & 15u));
                }
                if constexpr (DT >= 3) {
                    if (uint32_t(v0 ^ int(bp2)) < 16u) bp_mask |= (1u << (bp2 & 15u));
                }

                if constexpr (STAGE == 0) {
                    const uint4 u4 = reinterpret_cast<const uint4*>(s_used)[idx];
                    auto scan_u4 = [&](uint32_t win, uint32_t uw, uint32_t m4, int vb) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            if (((uw >> (b * 8)) & 0xffu) == 0u && !(m4 & (1u << b))) {
                                const uint32_t sc = kWIn * ((win >> (b * 8)) & 0xffu);
                                jg32_ins4((sc << 12) | uint32_t(vb + b), r0, r1, r2, r3);
                            }
                        }
                    };
                    scan_u4(vin.x, u4.x, bp_mask,       v0 + 0);
                    scan_u4(vin.y, u4.y, bp_mask >> 4,  v0 + 4);
                    scan_u4(vin.z, u4.z, bp_mask >> 8,  v0 + 8);
                    scan_u4(vin.w, u4.w, bp_mask >> 12, v0 + 12);
                } else {
                    const uint4 bclo = s_bc_lo[idx];
                    const uint4 bchi = s_bc_hi[idx];
                    auto scan_w4 = [&](uint32_t win, uint32_t bc01, uint32_t bc23, uint32_t m4, int vb) {
                        if (bc01 != 0xffffffffu) {
                            const uint32_t c0 = bc01 & 0xffffu;
                            if (c0 != 0xffffu && !(m4 & 1u)) {
                                jg32_ins4(((c0 + kWIn * (win & 0xffu)) << 12) | uint32_t(vb + 0), r0, r1, r2, r3);
                            }
                            const uint32_t c1 = bc01 >> 16;
                            if (c1 != 0xffffu && !(m4 & 2u)) {
                                jg32_ins4(((c1 + kWIn * ((win >> 8) & 0xffu)) << 12) | uint32_t(vb + 1), r0, r1, r2, r3);
                            }
                        }
                        if (bc23 != 0xffffffffu) {
                            const uint32_t c2 = bc23 & 0xffffu;
                            if (c2 != 0xffffu && !(m4 & 4u)) {
                                jg32_ins4(((c2 + kWIn * ((win >> 16) & 0xffu)) << 12) | uint32_t(vb + 2), r0, r1, r2, r3);
                            }
                            const uint32_t c3 = bc23 >> 16;
                            if (c3 != 0xffffu && !(m4 & 8u)) {
                                jg32_ins4(((c3 + kWIn * (win >> 24)) << 12) | uint32_t(vb + 3), r0, r1, r2, r3);
                            }
                        }
                    };
                    scan_w4(vin.x, bclo.x, bclo.y, bp_mask,       v0 + 0);
                    scan_w4(vin.y, bclo.z, bclo.w, bp_mask >> 4,  v0 + 4);
                    scan_w4(vin.z, bchi.x, bchi.y, bp_mask >> 8,  v0 + 8);
                    scan_w4(vin.w, bchi.z, bchi.w, bp_mask >> 12, v0 + 12);
                }
            }
        }

        const uint32_t par_bits = uint32_t(warp) << 12;
        #pragma unroll
        for (int k = 0; k < 8; ++k) {
            const uint32_t mn = __reduce_min_sync(0xffffffffu, r0);
            if (lane == 0) {
                if (mn != 0xffffffffu) {
                    const uint32_t sc = mn >> 12;
                    s_cands[warp * 8 + k] = ((uint32_t(base_c) + sc) << 15) | par_bits | (mn & 4095u);
                } else {
                    s_cands[warp * 8 + k] = 0xffffffffu;
                }
            }
            if (r0 == mn) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
        }
        __syncthreads();
        merge_64_to_8.template operator()<DT>();
    };

    step_beam.template operator()<1>();
    step_beam.template operator()<2>();
    if constexpr (kLen == 4) {
        step_beam.template operator()<3>();
    }

    constexpr int kFinalBuf = kLen & 1;
    if (tid < BW) {
        ws->prop_cost[gch * BW + tid] = s_bcost[kFinalBuf][tid];
        reinterpret_cast<uint64_t*>(ws->prop_v)[gch * BW + tid] =
            reinterpret_cast<const uint64_t*>(s_bpath[kFinalBuf][tid])[0];
    }
}

template<int BW = 8>
__global__ void __launch_bounds__(32, 4)
jg32_cbm_arbiter_kernel(const uint8_t* __restrict__ dist_u8, Workspace* __restrict__ ws, int t0, int len) {
    static_assert(BW == 8);
    __shared__ __align__(16) uint8_t s_ugrp[4096];
    __shared__ uint32_t s_pcost[BW][32];
    __shared__ uint32_t s_pv01[BW][32];
    __shared__ uint32_t s_pv23[BW][32];

    const int grp  = int(blockIdx.x);
    const int lane = int(threadIdx.x);
    const int gch  = grp * 32 + lane;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint8_t* ugrp_g = ws->used_flags + size_t(grp) * 4096u;

    const uint4* u_in = reinterpret_cast<const uint4*>(ugrp_g);
    uint4* su4 = reinterpret_cast<uint4*>(s_ugrp);
    #pragma unroll
    for (int i = 0; i < 8; ++i) su4[i * 32 + lane] = __ldg(u_in + i * 32 + lane);

    const int32_t* pc_src = ws->prop_cost + gch * BW;
    const uint32_t* pv32  = reinterpret_cast<const uint32_t*>(ws->prop_v + gch * BW * 4);
    #pragma unroll
    for (int b = 0; b < BW; ++b) {
        s_pcost[b][lane] = uint32_t(pc_src[b]);
        s_pv01[b][lane]  = pv32[b * 2 + 0];
        s_pv23[b][lane]  = pv32[b * 2 + 1];
    }
    __syncwarp();

    int ptr = 0;
    bool done = false;
    for (int it = 0; it < 32; ++it) {
        if (!done) {
            while (ptr < BW && s_pcost[ptr][lane] < 0x07ffffffu) {
                const uint32_t p01 = s_pv01[ptr][lane];
                const uint32_t p23 = s_pv23[ptr][lane];
                const int v0 = int(p01 & 0x0fffu);
                const int v1 = int((p01 >> 16) & 0x0fffu);
                const int v2 = int(p23 & 0x0fffu);
                const int v3 = int((p23 >> 16) & 0x0fffu);
                if (!s_ugrp[v0] && !s_ugrp[v1] && !s_ugrp[v2] && (len < 4 || !s_ugrp[v3])) break;
                ++ptr;
            }
        }
        const uint32_t key = (!done && ptr < BW && s_pcost[ptr][lane] < 0x07ffffffu)
            ? ((s_pcost[ptr][lane] << 5) | uint32_t(lane))
            : 0xffffffffu;
        const uint32_t win = __reduce_min_sync(0xffffffffu, key);
        if (win == 0xffffffffu) break;
        __syncwarp();
        if (lane == int(win & 31u)) {
            const uint32_t p01 = s_pv01[ptr][lane];
            const uint32_t p23 = s_pv23[ptr][lane];
            const uint16_t v0 = uint16_t(p01 & 0xffffu);
            const uint16_t v1 = uint16_t(p01 >> 16);
            const uint16_t v2 = uint16_t(p23 & 0xffffu);
            const uint16_t v3 = uint16_t(p23 >> 16);
            s_ugrp[v0] = 1u;
            s_ugrp[v1] = 1u;
            s_ugrp[v2] = 1u;
            uint16_t* ch_dst = ws->ch_hist + size_t(gch) * 128u + t0;
            ch_dst[0] = v0;
            ch_dst[1] = v1;
            ch_dst[2] = v2;
            if (len == 4) {
                s_ugrp[v3] = 1u;
                ch_dst[3] = v3;
            }
            done = true;
        }
        __syncwarp();
    }

    // 100% uniform cooperative fallback (all 32 lanes participate in every warp op!)
    if (__any_sync(0xffffffffu, !done)) {
        for (int it = 0; it < 32; ++it) {
            const unsigned pending = __ballot_sync(0xffffffffu, !done);
            if (!pending) break;
            const int fc = __ffs(int(pending)) - 1;
            uint16_t* ch_f = ws->ch_hist + (size_t(grp) * 32u + size_t(fc)) * 128u;
            uint16_t prev_v = (t0 == 1) ? uint16_t(fc) : 0u;
            for (int dt = 0; dt < len; ++dt) {
                const int t = t0 + dt;
                const int s = t >> 2;
                const int p = t & 3;
                const uint32_t w_in = (p == 1) ? 32u : ((p == 2) ? 23u : ((p == 3) ? 30u : 0u));
                const uint8_t* din = (p > 0)   ? (dgrp + size_t(prev_v) * 4096u) : nullptr;
                const uint8_t* dpr = (s > 0)   ? (dgrp + size_t(ch_f[(s - 1) * 4 + ((p + 3) & 3)]) * 4096u) : nullptr;
                const uint8_t* dpi = (s > 0)   ? (dgrp + size_t(ch_f[(s - 1) * 4 + p]) * 4096u) : nullptr;
                const uint8_t* dnr = (s == 31) ? (dgrp + size_t(ch_f[(p + 1) & 3]) * 4096u) : nullptr;
                const uint8_t* dni = (s == 31) ? (dgrp + size_t(ch_f[p]) * 4096u) : nullptr;

                uint32_t best = 0xffffffffu;
                #pragma unroll 1
                for (int blk = 0; blk < 8; ++blk) {
                    const int idx = blk * 32 + lane;
                    const int v0 = idx * 16;
                    const uint4 u4 = su4[idx];
                    if ((u4.x & u4.y & u4.z & u4.w) == 0x01010101u) continue;
                    const uint4 vin = (p > 0)   ? __ldg(reinterpret_cast<const uint4*>(din) + idx) : make_uint4(0u, 0u, 0u, 0u);
                    const uint4 vpr = (s > 0)   ? __ldg(reinterpret_cast<const uint4*>(dpr) + idx) : make_uint4(0u, 0u, 0u, 0u);
                    const uint4 vpi = (s > 0)   ? __ldg(reinterpret_cast<const uint4*>(dpi) + idx) : make_uint4(0u, 0u, 0u, 0u);
                    const uint4 vnr = (s == 31) ? __ldg(reinterpret_cast<const uint4*>(dnr) + idx) : make_uint4(0u, 0u, 0u, 0u);
                    const uint4 vni = (s == 31) ? __ldg(reinterpret_cast<const uint4*>(dni) + idx) : make_uint4(0u, 0u, 0u, 0u);
                    auto scan_fw = [&](uint32_t uw, uint32_t win, uint32_t wpr, uint32_t wpi, uint32_t wnr, uint32_t wni, int vb) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            if (((uw >> (b * 8)) & 0xffu) == 0u) {
                                uint32_t sc = 0u;
                                if (p > 0)   sc += w_in * ((win >> (b * 8)) & 0xffu);
                                if (s > 0)   sc += 30u * ((wpr >> (b * 8)) & 0xffu) + 7u * ((wpi >> (b * 8)) & 0xffu);
                                if (s == 31) sc += 30u * ((wnr >> (b * 8)) & 0xffu) + 7u * ((wni >> (b * 8)) & 0xffu);
                                const uint32_t k = (sc << 12) | uint32_t(vb + b);
                                if (k < best) best = k;
                            }
                        }
                    };
                    scan_fw(u4.x, vin.x, vpr.x, vpi.x, vnr.x, vni.x, v0 + 0);
                    scan_fw(u4.y, vin.y, vpr.y, vpi.y, vnr.y, vni.y, v0 + 4);
                    scan_fw(u4.z, vin.z, vpr.z, vpi.z, vnr.z, vni.z, v0 + 8);
                    scan_fw(u4.w, vin.w, vpr.w, vpi.w, vnr.w, vni.w, v0 + 12);
                }
                const uint32_t gbest = __reduce_min_sync(0xffffffffu, best);
                const uint16_t bv = uint16_t(gbest & 4095u);
                prev_v = bv;
                if (lane == 0) {
                    ch_f[t] = bv;
                    s_ugrp[bv] = 1u;
                }
                __syncwarp();
            }
            if (lane == fc) done = true;
            __syncwarp();
        }
    }

    __syncwarp();
    uint4* u_out = reinterpret_cast<uint4*>(ugrp_g);
    #pragma unroll
    for (int i = 0; i < 8; ++i) u_out[i * 32 + lane] = su4[i * 32 + lane];
}

__global__ void __launch_bounds__(256)
jg32_cbm_write_perm_kernel(const Workspace* __restrict__ ws, uint16_t* __restrict__ perm) {
    const int grp = int(blockIdx.x);
    const int tid = int(threadIdx.x);
    const uint2* src2 = reinterpret_cast<const uint2*>(ws->ch_hist + size_t(grp) * 4096u);
    uint2* dst2 = reinterpret_cast<uint2*>(perm + size_t(grp) * 4096u);
    #pragma unroll
    for (int m = 0; m < 4; ++m) {
        const int q = tid + m * 256;
        const int c = q >> 5;
        const int s = q & 31;
        const int slot = (c >> 1) * 64 + s * 2 + (c & 1);
        dst2[slot] = src2[q];
    }
}

template<int BW = 8, int N_LAYERS = 4>
inline void launch_jg32_cbm_4096(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm, cudaStream_t st) {
    static_assert(BW == 8);
    jg32_cbm_init_kernel<<<N_LAYERS, 256, 0, st>>>(ws);
    // Chunk 0: s=0, t0=1, len=3 (completes quad 0: p=1,2,3)
    jg32_cbm_chunk_kernel<BW, 0><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, 1);
    jg32_cbm_arbiter_kernel<BW><<<N_LAYERS, 32, 0, st>>>(dist_u8, ws, 1, 3);
    // Chunks 1..30: s=1..30, t0=4*s, len=4
    for (int s = 1; s < 31; ++s) {
        jg32_cbm_chunk_kernel<BW, 1><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, s * 4);
        jg32_cbm_arbiter_kernel<BW><<<N_LAYERS, 32, 0, st>>>(dist_u8, ws, s * 4, 4);
    }
    // Chunk 31: s=31, t0=124, len=4 (cycle closure to quad 0)
    jg32_cbm_chunk_kernel<BW, 2><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, 124);
    jg32_cbm_arbiter_kernel<BW><<<N_LAYERS, 32, 0, st>>>(dist_u8, ws, 124, 4);
    jg32_cbm_write_perm_kernel<<<N_LAYERS, 256, 0, st>>>(ws, perm);
}

} // namespace tpow_parc4
