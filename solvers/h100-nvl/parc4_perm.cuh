#pragma once
// GPU-native zero-sort Dual-Potential Parallel 4-Cycle Packing (Dual-ParC4),
// 32-Chain Parallel D4 Quad Chaining (Par32-D4), and 128x128 native BMMA.AND.POPC
// distance matrix for exact bit-preserving channel permutation of W1..W4.
// All kernels compile to STACK:0 LOCAL:0 on sm_90a and capture cleanly into cudaGraphExec_t.

#include <cuda_runtime.h>
#include <cstdint>
#include <type_traits>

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
};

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
// Persistent 1-Launch 32-Chain Parallel Solvers (GSIZE=4096, 128 CTAs <= 132 H100 SMs):
//   - MODE 1: Persistent 1-Launch PR #668 (128 parallel steps, ~0.38 ms, exact 201.53 sav233)
//   - MODE 2: Par32-QuadBeam QB4 (BW=16, L=0, pot=52.2, RETRY, 32 steps, ~0.55 ms, +5.58% vs #668)
//   - MODE 3: Par32-QuadBeam LA5 (BW=16, L=4, pot=52.2, RETRY, 32 steps, ~0.95 ms, +6.33% vs #668)
// Zero extra cudaMalloc (reuses Workspace), <= 29 KiB static SMEM (zero dynamic SMEM),
// lock-free PTX .gpu-scope sense-reversing 32-CTA per-layer barrier, 100% warp-uniform
// arbiter + fallback, automatic dim3(32,1)x4 fallback when active_ctas < 128.
// =========================================================================

__device__ __forceinline__ uint16_t par32_ld_gpu_u16(const uint16_t* p) {
    uint16_t v;
    asm volatile("ld.relaxed.gpu.global.u16 %0, [%1];" : "=h"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u16(uint16_t* p, uint16_t v) {
    asm volatile("st.relaxed.gpu.global.u16 [%0], %1;" :: "l"(p), "h"(v) : "memory");
}
__device__ __forceinline__ uint32_t par32_ld_gpu_u32(const uint32_t* p) {
    uint32_t v;
    asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u32(uint32_t* p, uint32_t v) {
    asm volatile("st.relaxed.gpu.global.u32 [%0], %1;" :: "l"(p), "r"(v) : "memory");
}
__device__ __forceinline__ uint4 par32_ld_gpu_u4(const uint4* p) {
    uint4 v;
    asm volatile("ld.relaxed.gpu.global.v4.u32 {%0,%1,%2,%3}, [%4];"
                 : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u4(uint4* p, uint4 v) {
    asm volatile("st.relaxed.gpu.global.v4.u32 [%0], {%1,%2,%3,%4};"
                 :: "l"(p), "r"(v.x), "r"(v.y), "r"(v.z), "r"(v.w) : "memory");
}

__device__ __forceinline__ void par32_layer_barrier(uint32_t* bar_cnt, uint32_t* bar_sense,
                                                    int tid, uint32_t& local_sense) {
    __syncthreads();
    local_sense ^= 1u;
    if (tid == 0) {
        uint32_t arrived;
        asm volatile("atom.acq_rel.gpu.global.add.u32 %0, [%1], 1;"
                     : "=r"(arrived) : "l"(bar_cnt) : "memory");
        if (arrived == 31u) {
            asm volatile("st.relaxed.gpu.global.u32 [%0], 0;" :: "l"(bar_cnt) : "memory");
            asm volatile("st.release.gpu.global.u32 [%0], %1;" :: "l"(bar_sense), "r"(local_sense) : "memory");
        } else {
            uint32_t s;
            for (;;) {
                asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(s) : "l"(bar_sense) : "memory");
                if (s == local_sense) break;
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 700)
                asm volatile("nanosleep.u32 64;");
#endif
            }
        }
    }
    __syncthreads();
}

__device__ __forceinline__ int par32_perm_idx(int c, int s, int p) {
    return 4 * ((c >> 1) * 64 + s * 2 + (c & 1)) + p;
}

// MODE 1: Persistent 1-Launch PR #668 (32 parallel chains x 128 steps, exact 233-weight greedy)
__global__ void __launch_bounds__(256)
par32_jg668_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                              Workspace* __restrict__ ws,
                              uint16_t* __restrict__ perm,
                              int grp_offset) {
    __shared__ __align__(16) uint8_t  s_used[4096];
    __shared__ __align__(16) uint32_t s_wbest[8];
    __shared__ __align__(16) uint32_t s_arb_c[8][32];
    __shared__ uint16_t s_qv[4], s_cp[4], s_cf[4];

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int gch  = grp * 32 + c;

    const uint8_t* dgrp  = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t* bar_cnt    = &ws->quad_cnt[grp * 4 + 0];
    uint32_t* bar_sense  = &ws->quad_cnt[grp * 4 + 1];
    uint16_t* g_winv     = ws->rem_q + grp * 32;
    uint32_t local_sense = 0u;

    // Initialize local s_used[4096] (0..31 seeded at s=0, p=0)
    reinterpret_cast<uint4*>(s_used)[tid] = make_uint4(0u, 0u, 0u, 0u);
    __syncthreads();
    if (tid < 32) s_used[tid] = 1u;
    if (tid == 0) {
        s_qv[0] = uint16_t(c);
        s_cf[0] = uint16_t(c);
        perm[size_t(grp) * 4096u + par32_perm_idx(c, 0, 0)] = uint16_t(c);
    }
    __syncthreads();

    for (int s = 0; s < 32; ++s) {
        const int stg = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int p0  = (s == 0) ? 1 : 0;
        for (int p = p0; p < 4; ++p) {
            const uint32_t w_in = (p == 1) ? 32u : ((p == 2) ? 23u : ((p == 3) ? 30u : 0u));
            const uint8_t* dpr = (stg > 0)  ? (dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u) : nullptr;
            const uint8_t* dpi = (stg > 0)  ? (dgrp + size_t(s_cp[p]) * 4096u)           : nullptr;
            const uint8_t* din = (p > 0)    ? (dgrp + size_t(s_qv[p - 1]) * 4096u)       : nullptr;
            const uint8_t* dnr = (stg == 2) ? (dgrp + size_t(s_cf[(p + 1) & 3]) * 4096u) : nullptr;
            const uint8_t* dni = (stg == 2) ? (dgrp + size_t(s_cf[p]) * 4096u)           : nullptr;

            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu;
            #pragma unroll 4
            for (int m = 0; m < 16; ++m) {
                const int v = tid + m * 256;
                if (!s_used[v]) {
                    uint32_t cost = 0u;
                    if (stg > 0)  cost += 30u * uint32_t(__ldg(dpr + v)) + 7u * uint32_t(__ldg(dpi + v));
                    if (p > 0)    cost += w_in * uint32_t(__ldg(din + v));
                    if (stg == 2) cost += 30u * uint32_t(__ldg(dnr + v)) + 7u * uint32_t(__ldg(dni + v));
                    const uint32_t pk = (cost << 12) | uint32_t(v);
                    if (pk < r1) {
                        if (pk < r0) { r1 = r0; r0 = pk; }
                        else         { r1 = pk; }
                    }
                }
            }
            uint32_t* out = ws->cands + gch * 8;
            #pragma unroll
            for (int k = 0; k < 8; ++k) {
                const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) s_wbest[warp] = wm;
                __syncthreads();
                const uint32_t bm = __reduce_min_sync(0xffffffffu, (lane < 8) ? s_wbest[lane] : 0xffffffffu);
                if (tid == 0) par32_st_gpu_u32(out + k, bm);
                if (r0 == bm) { r0 = r1; r1 = 0xffffffffu; }
                __syncthreads();
            }

            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

            if (c == 0) {
                // Load 32 x 8 = 256 candidates (1 per thread, coherent L2 bypass of L1)
                s_arb_c[tid & 7][tid >> 3] = par32_ld_gpu_u32(ws->cands + grp * 256 + tid);
                __syncthreads();
                if (tid < 32) {
                    int ptr = 0;
                    bool done = false;
                    int win_v = -1;
                    for (int it = 0; it < 32; ++it) {
                        if (!done) {
                            while (ptr < 8) {
                                const uint32_t e = s_arb_c[ptr][lane];
                                if (e == 0xffffffffu || !s_used[e & 4095u]) break;
                                ++ptr;
                            }
                        }
                        uint32_t key = 0xffffffffu;
                        if (!done && ptr < 8) {
                            const uint32_t e = s_arb_c[ptr][lane];
                            if (e != 0xffffffffu) key = ((e >> 12) << 5) | uint32_t(lane);
                        }
                        const uint32_t w = __reduce_min_sync(0xffffffffu, key);
                        if (w == 0xffffffffu) break;
                        const int wc = int(w & 31u);
                        if (lane == wc) {
                            win_v = int(s_arb_c[ptr][lane] & 4095u);
                            s_used[win_v] = 1u;
                            done = true;
                        }
                        __syncwarp();
                    }
                    // Uniform-warp fallback
                    for (int it = 0; it < 32; ++it) {
                        const unsigned mask = __ballot_sync(0xffffffffu, !done);
                        if (!mask) break;
                        const int wc = __ffs(int(mask)) - 1;
                        if (lane == wc) {
                            for (int v = 0; v < 4096; ++v) {
                                if (!s_used[v]) { win_v = v; s_used[v] = 1u; done = true; break; }
                            }
                        }
                        __syncwarp();
                    }
                    par32_st_gpu_u16(g_winv + lane, uint16_t(win_v));
                    perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, p)] = uint16_t(win_v);
                }
            }

            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

            if (tid < 32) {
                const uint16_t wv = par32_ld_gpu_u16(g_winv + tid);
                s_used[wv] = 1u;
                if (tid == c) {
                    s_qv[p] = wv;
                    if (s == 0) s_cf[p] = wv;
                    if (p == 3) {
                        #pragma unroll
                        for (int k = 0; k < 4; ++k) s_cp[k] = s_qv[k];
                    }
                }
            }
            __syncthreads();
        }
    }
}

// MODES 2 & 3: Persistent 1-Launch Par32-QuadBeam (QB4: BW=16, LOOK_P=0; LA5: BW=16, LOOK_P=4)
// 32 parallel chains x 32 quads, 1 CTA per chain (128 CTAs for 4 layers <= 132 H100 SMs),
// exact DynCB LP dual potential r_pot16 = (261 * sum_top16_alive + 40) / 80,
// in-place SIMD __vcmpltu4 topk32 refresh at s=0, 16, 24 + r_pot update every 4 quads,
// O(1) SMEM bitmask dup check, 1-warp Quad Arbiter + 1-round collision retry + uniform-warp fallback.
template<int BW = 16, int LOOK_P = 4, int OUT_K = 16>
__global__ void __launch_bounds__(256, 2)
par32_quadbeam_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                 Workspace* __restrict__ ws,
                                 uint16_t* __restrict__ perm,
                                 int grp_offset) {
    static_assert(BW == 8 || BW == 16);
    static_assert(LOOK_P == 0 || LOOK_P == 4);
    static_assert(OUT_K == 16);
    constexpr int kMaxSteps = 4 + LOOK_P;
    constexpr int kKeepLast = 32; // OUT_K * 2 for unique quad extraction
    constexpr int32_t kScoreBias = 131072; // shifts [-110k..+160k] cleanly into [0..300k] < 2^19

    __shared__ __align__(16) uint8_t  s_used[4096];            // 4,096 B
    __shared__ __align__(16) uint16_t s_pot[4096];             // 8,192 B
    __shared__ __align__(16) uint32_t s_bmask_pair[2048];      // 8,192 B
    __shared__ __align__(16) int32_t  s_bscore[2][32];         //   256 B
    __shared__ __align__(16) uint16_t s_bv[2][32][kMaxSteps];  // 1,024 B (max)
    __shared__ __align__(16) uint32_t s_wbest[8];              //    32 B
    __shared__ __align__(16) uint32_t s_cand_key[32];          //   128 B
    __shared__ __align__(16) uint8_t  s_cand_par[32];          //    32 B
    __shared__ __align__(16) uint32_t s_arb_sc[32][OUT_K];     // 2,048 B
    __shared__ __align__(16) uint16_t s_arb_v[32][OUT_K][4];   // 4,096 B
    __shared__ __align__(16) uint16_t s_win_q[32][4];          //   256 B
    __shared__ __align__(16) uint16_t s_all_cp[32][4];         //   256 B
    __shared__ __align__(16) uint16_t s_all_cf[32][4];         //   256 B
    __shared__ uint16_t s_cp[4], s_cf[4];                      //    16 B
    __shared__ uint16_t s_seeds[32];                           //    64 B
    __shared__ uint16_t s_row_in[BW], s_row_pr[BW], s_row_pi[BW];
    __shared__ uint16_t s_emit[OUT_K][4];                      //   128 B (avoids local stack array!)
    __shared__ uint32_t s_done_mask;

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const uint8_t* dgrp  = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t* g_topk     = ws->topk + size_t(grp) * 4096u * 32u;
    uint16_t* g_pot      = ws->pot + size_t(grp) * 4096u;
    uint4*    g_cands    = reinterpret_cast<uint4*>(ws->comp_nb) + size_t(grp) * (32u * OUT_K);
    uint16_t* g_winq     = ws->q_verts + size_t(grp) * 128u;
    uint32_t* bar_cnt    = &ws->quad_cnt[grp * 4 + 0];
    uint32_t* bar_sense  = &ws->quad_cnt[grp * 4 + 1];
    uint32_t* done_mask_g= &ws->quad_cnt[grp * 4 + 2];
    uint32_t local_sense = 0u;

    // 1. Zero s_used[4096]
    reinterpret_cast<uint4*>(s_used)[tid] = make_uint4(0u, 0u, 0u, 0u);
    __syncthreads();

    // Helper: in-place SIMD topk32 extraction across all 32 CTAs (16 rows per warp = 4,096 rows/layer)
    // + simultaneous exact r_pot16 = (261 * sum_top16_alive + 40) / 80!
    auto refresh_topk32_and_pot = [&](bool check_used) {
        const int gw = c * 8 + warp;
        #pragma unroll 1
        for (int r = 0; r < 16; ++r) {
            const int row = gw * 16 + r;
            if (check_used && s_used[row]) {
                if (lane == 0) par32_st_gpu_u16(g_pot + row, 0u);
                continue;
            }
            const uint32_t* drow32 = reinterpret_cast<const uint32_t*>(dgrp + size_t(row) * 4096u);
            const uint32_t* sused32 = reinterpret_cast<const uint32_t*>(s_used);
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

            #pragma unroll 1
            for (int ch = 0; ch < 32; ++ch) {
                const int col0 = ch * 128 + lane * 4;
                const uint32_t w = __ldg(drow32 + ch * 32 + lane);
                const uint32_t lt = __vcmpltu4(w, r3_splat);
                if (lt) {
                    const uint32_t u4 = check_used ? sused32[ch * 32 + lane] : 0u;
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        if ((lt >> (b * 8)) & 0xffu) {
                            const int col = col0 + b;
                            if (col != row && (!check_used || (((u4 >> (b * 8)) & 0xffu) == 0u))) {
                                ins((((w >> (b * 8)) & 0xffu) << 12) | uint32_t(col));
                            }
                        }
                    }
                }
            }

            uint32_t* dst = g_topk + size_t(row) * 32u;
            int sum_d = 0, last_d = 160;
            #pragma unroll
            for (int k = 0; k < 32; ++k) {
                const uint32_t mn = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) {
                    par32_st_gpu_u32(dst + k, mn);
                    if (k < 16) {
                        if (mn != 0xffffffffu) last_d = int(mn >> 12);
                        sum_d += last_d;
                    }
                }
                if (r0 == mn) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
            }
            if (lane == 0) par32_st_gpu_u16(g_pot + row, uint16_t((261 * sum_d + 40) / 80));
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
        // Load all 4,096 uint16s of r_pot into s_pot (2 coherent uint4 loads/thread)
        uint4* sp4 = reinterpret_cast<uint4*>(s_pot);
        const uint4* gp4 = reinterpret_cast<const uint4*>(g_pot);
        sp4[tid]       = par32_ld_gpu_u4(gp4 + tid);
        sp4[tid + 256] = par32_ld_gpu_u4(gp4 + tid + 256);
        __syncthreads();
    };

    // Helper: fast r_pot16 refresh from cached g_topk (128 vertices per CTA, ~2 us!)
    auto update_pot_from_topk = [&]() {
        if (tid < 128) {
            const int v = c * 128 + tid;
            if (s_used[v]) {
                par32_st_gpu_u16(g_pot + v, 0u);
            } else {
                const uint32_t* src = g_topk + size_t(v) * 32u;
                int cnt = 0, sum_d = 0, last_d = 160;
                for (int i = 0; i < 32 && cnt < 16; ++i) {
                    const uint32_t e = par32_ld_gpu_u32(src + i);
                    if (e == 0xffffffffu) break;
                    if (!s_used[e & 4095u]) {
                        last_d = int(e >> 12);
                        sum_d += last_d;
                        ++cnt;
                    }
                }
                while (cnt < 16) { sum_d += last_d; ++cnt; }
                par32_st_gpu_u16(g_pot + v, uint16_t((261 * sum_d + 40) / 80));
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
        uint4* sp4 = reinterpret_cast<uint4*>(s_pot);
        const uint4* gp4 = reinterpret_cast<const uint4*>(g_pot);
        sp4[tid]       = par32_ld_gpu_u4(gp4 + tid);
        sp4[tid + 256] = par32_ld_gpu_u4(gp4 + tid + 256);
        __syncthreads();
    };

    // Helper: extract top-K minima across 256 threads from per-thread top-4 (r0..r3, b0..b3)
    auto extract_topk_beam = [&](int K,
                                 uint32_t r0, uint32_t r1, uint32_t r2, uint32_t r3,
                                 uint32_t b_pack) -> int {
        int cnt = 0;
        for (int i = 0; i < K; ++i) {
            const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
            if (lane == 0) s_wbest[warp] = wm;
            __syncthreads();
            const uint32_t bm = __reduce_min_sync(0xffffffffu, (lane < 8) ? s_wbest[lane] : 0xffffffffu);
            if (bm == 0xffffffffu) break;
            if (r0 == bm) {
                s_cand_key[i] = bm;
                s_cand_par[i] = uint8_t(b_pack & 255u);
                r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu;
                b_pack >>= 8;
            }
            ++cnt;
            __syncthreads();
        }
        __syncthreads();
        return cnt;
    };

    // 2. Initial topk32 + r_pot16 across all 4,096 vertices
    refresh_topk32_and_pot(false);

    // 3. Deterministically pick 32 highest-r_pot seeds (identical across all 32 CTAs, zero sync!)
    {
        uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
        #pragma unroll 4
        for (int m = 0; m < 16; ++m) {
            const int v = tid + m * 256;
            const uint32_t key = (uint32_t(65535u - uint32_t(s_pot[v])) << 12) | uint32_t(v);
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
        (void)extract_topk_beam(32, r0, r1, r2, r3, 0u);
        if (tid < 32) {
            const uint16_t sv = uint16_t(s_cand_key[tid] & 4095u);
            s_seeds[tid] = sv;
            s_used[sv] = 1u;
        }
        __syncthreads();
    }

    // Beam evaluation lambda for CTA c at quad s (populates g_cands + c * OUT_K)
    auto eval_chain_beam = [&](int s, int stg0, int total_steps) {
        int nb = 0;
        // Step k = 0 (quad s, p = 0)
        if (s == 0) {
            if (tid == 0) {
                s_bscore[0][0] = 0;
                s_bv[0][0][0]  = s_seeds[c];
            }
            nb = 1;
            __syncthreads();
        } else {
            const uint8_t* dpr = dgrp + size_t(s_cp[3]) * 4096u;
            const uint8_t* dpi = dgrp + size_t(s_cp[0]) * 4096u;
            const uint8_t* dnr = (stg0 == 2) ? (dgrp + size_t(s_cf[1]) * 4096u) : nullptr;
            const uint8_t* dni = (stg0 == 2) ? (dgrp + size_t(s_cf[0]) * 4096u) : nullptr;
            const bool use_pot = (s < 31);
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
            #pragma unroll 4
            for (int m = 0; m < 16; ++m) {
                const int v = tid + m * 256;
                if (!s_used[v]) {
                    int32_t cost = 30 * int32_t(__ldg(dpr + v)) + 7 * int32_t(__ldg(dpi + v));
                    if (stg0 == 2) cost += 30 * int32_t(__ldg(dnr + v)) + 7 * int32_t(__ldg(dni + v));
                    if (use_pot)   cost -= int32_t(s_pot[v]);
                    const uint32_t pk = (uint32_t(cost + kScoreBias) << 12) | uint32_t(v);
                    if (pk < r3) {
                        if (pk < r1) {
                            if (pk < r0) { r3 = r2; r2 = r1; r1 = r0; r0 = pk; }
                            else         { r3 = r2; r2 = r1; r1 = pk; }
                        } else {
                            if (pk < r2) { r3 = r2; r2 = pk; }
                            else         { r3 = pk; }
                        }
                    }
                }
            }
            nb = extract_topk_beam(BW, r0, r1, r2, r3, 0u);
            if (tid < nb) {
                s_bscore[0][tid] = int32_t(s_cand_key[tid] >> 12) - kScoreBias;
                s_bv[0][tid][0]  = uint16_t(s_cand_key[tid] & 4095u);
            }
            __syncthreads();
        }

        // Steps k = 1 .. total_steps - 1
        #pragma unroll 1
        for (int k = 1; k < total_steps; ++k) {
            const int cur  = (k - 1) & 1;
            const int nxt  = k & 1;
            const int sq   = s + (k >> 2);
            const int p    = k & 3;
            const int stg  = (sq == 0) ? 0 : ((sq == 31) ? 2 : 1);
            const int32_t w_in = (p == 1) ? 32 : ((p == 2) ? 23 : ((p == 3) ? 30 : 0));
            const int keep = (k == total_steps - 1) ? kKeepLast : BW;
            const bool use_pot = (sq < 31);

            // Build O(1) per-vertex beam duplicate bitmask in s_bmask_pair[2048]
            uint4* bm4 = reinterpret_cast<uint4*>(s_bmask_pair);
            bm4[tid]       = make_uint4(0u, 0u, 0u, 0u);
            bm4[tid + 256] = make_uint4(0u, 0u, 0u, 0u);
            if (tid < nb) {
                if (p > 0)  s_row_in[tid] = s_bv[cur][tid][k - 1];
                if (k >= 4) {
                    s_row_pr[tid] = s_bv[cur][tid][(p + 3) & 3];
                    s_row_pi[tid] = s_bv[cur][tid][p];
                }
            }
            __syncthreads();

            const int total_pairs = nb * k;
            if (tid < total_pairs) {
                const int b = tid / k;
                const int j = tid - b * k;
                const int u = int(s_bv[cur][b][j]);
                atomicOr(&s_bmask_pair[u >> 1], 1u << ((u & 1) * 16 + b));
            }
            __syncthreads();

            const uint8_t* dpr_fix = (k < 4 && stg > 0) ? (dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u) : nullptr;
            const uint8_t* dpi_fix = (k < 4 && stg > 0) ? (dgrp + size_t(s_cp[p]) * 4096u)           : nullptr;
            const uint8_t* dnr_fix = (stg == 2 && sq > 0) ? (dgrp + size_t(s_cf[(p + 1) & 3]) * 4096u) : nullptr;
            const uint8_t* dni_fix = (stg == 2 && sq > 0) ? (dgrp + size_t(s_cf[p]) * 4096u)           : nullptr;

            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
            uint32_t b_pack = 0u;

            #pragma unroll 1
            for (int m = 0; m < 16; ++m) {
                const int v = tid + m * 256;
                if (!s_used[v]) {
                    int32_t ext = 0;
                    if (k < 4 && stg > 0)   ext += 30 * int32_t(__ldg(dpr_fix + v)) + 7 * int32_t(__ldg(dpi_fix + v));
                    if (stg == 2 && sq > 0) ext += 30 * int32_t(__ldg(dnr_fix + v)) + 7 * int32_t(__ldg(dni_fix + v));
                    if (use_pot)            ext -= int32_t(s_pot[v]);

                    const uint32_t dmask = (s_bmask_pair[v >> 1] >> ((v & 1) * 16)) & 0xffffu;
                    int32_t best_c = 0x3fffffff;
                    int best_b = -1;
                    #pragma unroll 1
                    for (int b = 0; b < nb; ++b) {
                        if ((dmask >> b) & 1u) continue;
                        int32_t cv = s_bscore[cur][b] + ext;
                        if (p > 0)  cv += w_in * int32_t(__ldg(dgrp + size_t(s_row_in[b]) * 4096u + v));
                        if (k >= 4) cv += 30 * int32_t(__ldg(dgrp + size_t(s_row_pr[b]) * 4096u + v))
                                        +  7 * int32_t(__ldg(dgrp + size_t(s_row_pi[b]) * 4096u + v));
                        if (cv < best_c) { best_c = cv; best_b = b; }
                    }
                    if (best_b >= 0) {
                        const uint32_t pk = (uint32_t(best_c + kScoreBias) << 12) | uint32_t(v);
                        if (pk < r3) {
                            const uint32_t bb = uint32_t(best_b);
                            if (pk < r1) {
                                if (pk < r0) {
                                    r3 = r2; r2 = r1; r1 = r0; r0 = pk;
                                    b_pack = (b_pack << 8) | bb;
                                } else {
                                    r3 = r2; r2 = r1; r1 = pk;
                                    b_pack = ((b_pack & 0x00ffff00u) << 8) | (bb << 8) | (b_pack & 0xffu);
                                }
                            } else {
                                if (pk < r2) {
                                    r3 = r2; r2 = pk;
                                    b_pack = ((b_pack & 0x00ff0000u) << 8) | (bb << 16) | (b_pack & 0xffffu);
                                } else {
                                    r3 = pk;
                                    b_pack = (b_pack & 0x00ffffffu) | (bb << 24);
                                }
                            }
                        }
                    }
                }
            }

            const int kn = extract_topk_beam(keep, r0, r1, r2, r3, b_pack);
            if (tid < kn) {
                const int par = int(s_cand_par[tid]);
                s_bscore[nxt][tid] = int32_t(s_cand_key[tid] >> 12) - kScoreBias;
                #pragma unroll
                for (int j = 0; j < kMaxSteps; ++j) {
                    if (j < k) s_bv[nxt][tid][j] = s_bv[cur][par][j];
                }
                s_bv[nxt][tid][k] = uint16_t(s_cand_key[tid] & 4095u);
            }
            nb = kn;
            __syncthreads();
        }

        // Write up to OUT_K unique candidate quads (v0..v3) to g_cands + c * OUT_K
        if (tid == 0) {
            const int last = (total_steps - 1) & 1;
            uint4* dst = g_cands + c * OUT_K;
            int ne = 0;
            for (int i = 0; i < nb && ne < OUT_K; ++i) {
                const uint16_t v0 = s_bv[last][i][0], v1 = s_bv[last][i][1];
                const uint16_t v2 = s_bv[last][i][2], v3 = s_bv[last][i][3];
                bool dup = false;
                for (int j = 0; j < ne; ++j) {
                    if (s_emit[j][0] == v0 && s_emit[j][1] == v1 &&
                        s_emit[j][2] == v2 && s_emit[j][3] == v3) { dup = true; break; }
                }
                if (dup) continue;
                s_emit[ne][0] = v0; s_emit[ne][1] = v1; s_emit[ne][2] = v2; s_emit[ne][3] = v3;
                const uint32_t sc_u = uint32_t(s_bscore[last][i] + kScoreBias);
                par32_st_gpu_u4(dst + ne, make_uint4(sc_u,
                                                     uint32_t(v0) | (uint32_t(v1) << 16),
                                                     uint32_t(v2) | (uint32_t(v3) << 16),
                                                     0u));
                ++ne;
            }
            for (int j = ne; j < OUT_K; ++j) {
                par32_st_gpu_u4(dst + j, make_uint4(0xffffffffu, 0u, 0u, 0u));
            }
        }
        __syncthreads();
    };

    // 4. Main 32-quad loop (32 parallel steps total!)
    #pragma unroll 1
    for (int s = 0; s < 32; ++s) {
        if (s == 16 || s == 24) {
            refresh_topk32_and_pot(true);
        } else if (s > 0 && (s & 3) == 0) {
            update_pot_from_topk();
        }
        const int stg0 = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int total_steps = (s == 31) ? 4 : (4 + LOOK_P);
        const int p_chk = (s == 0) ? 1 : 0;

        #pragma unroll 1
        for (int rd = 0; rd < 2; ++rd) {
            if (rd == 1) {
                if (tid == 0) s_done_mask = par32_ld_gpu_u32(done_mask_g);
                __syncthreads();
                if (s_done_mask == 0xffffffffu) break;
            }
            const bool need_eval = (rd == 0) || (((s_done_mask >> c) & 1u) == 0u);
            if (need_eval) {
                eval_chain_beam(s, stg0, total_steps);
            }

            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

            if (c == 0) {
                // Load 32 * OUT_K = 512 uint4 candidate quads into SMEM (2 coherent uint4 loads/thread)
                #pragma unroll
                for (int pass = 0; pass < 2; ++pass) {
                    const int idx = pass * 256 + tid;
                    const int ch  = idx / OUT_K;
                    const int qi  = idx - ch * OUT_K;
                    const uint4 q = par32_ld_gpu_u4(g_cands + idx);
                    s_arb_sc[ch][qi]   = q.x;
                    s_arb_v[ch][qi][0] = uint16_t(q.y & 0xffffu);
                    s_arb_v[ch][qi][1] = uint16_t(q.y >> 16);
                    s_arb_v[ch][qi][2] = uint16_t(q.z & 0xffffu);
                    s_arb_v[ch][qi][3] = uint16_t(q.z >> 16);
                }
                __syncthreads();

                if (tid < 32) {
                    bool done = (rd == 1) ? (((s_done_mask >> lane) & 1u) != 0u) : false;
                    int ptr = 0;
                    for (int it = 0; it < 32; ++it) {
                        if (!done) {
                            while (ptr < OUT_K) {
                                if (s_arb_sc[lane][ptr] == 0xffffffffu) { ptr = OUT_K; break; }
                                bool ok = true;
                                #pragma unroll
                                for (int p = 0; p < 4; ++p) {
                                    if (p >= p_chk && s_used[s_arb_v[lane][ptr][p]]) ok = false;
                                }
                                if (ok) break;
                                ++ptr;
                            }
                        }
                        uint32_t key = (!done && ptr < OUT_K)
                            ? ((s_arb_sc[lane][ptr] << 5) | uint32_t(lane))
                            : 0xffffffffu;
                        const uint32_t w = __reduce_min_sync(0xffffffffu, key);
                        if (w == 0xffffffffu) break;
                        const int wc = int(w & 31u);
                        if (lane == wc) {
                            #pragma unroll
                            for (int p = 0; p < 4; ++p) {
                                const uint16_t v = s_arb_v[lane][ptr][p];
                                s_win_q[lane][p] = v;
                                s_used[v] = 1u;
                            }
                            done = true;
                        }
                        __syncwarp();
                    }

                    unsigned rem_mask = __ballot_sync(0xffffffffu, !done);
                    if (rd == 0) {
                        if (lane == 0) par32_st_gpu_u32(done_mask_g, ~rem_mask);
                    } else if (rem_mask != 0u) {
                        // Uniform-warp greedy fallback on any remaining chains (rare/adversarial guarantee)
                        for (int it = 0; it < 32; ++it) {
                            const unsigned m = __ballot_sync(0xffffffffu, !done);
                            if (!m) break;
                            const int wc = __ffs(int(m)) - 1;
                            if (lane == wc) {
                                if (s == 0) s_win_q[lane][0] = s_seeds[lane];
                                for (int p = p_chk; p < 4; ++p) {
                                    const int32_t w_in = (p == 1) ? 32 : ((p == 2) ? 23 : ((p == 3) ? 30 : 0));
                                    const uint8_t* dpr = (stg0 > 0) ? (dgrp + size_t(s_all_cp[lane][(p + 3) & 3]) * 4096u) : nullptr;
                                    const uint8_t* dpi = (stg0 > 0) ? (dgrp + size_t(s_all_cp[lane][p]) * 4096u)           : nullptr;
                                    const uint8_t* din = (p > 0)    ? (dgrp + size_t(s_win_q[lane][p - 1]) * 4096u)        : nullptr;
                                    const uint8_t* dnr = (stg0 == 2) ? (dgrp + size_t(s_all_cf[lane][(p + 1) & 3]) * 4096u) : nullptr;
                                    const uint8_t* dni = (stg0 == 2) ? (dgrp + size_t(s_all_cf[lane][p]) * 4096u)           : nullptr;
                                    int32_t bc = 0x3fffffff;
                                    int bv = 0;
                                    for (int v = 0; v < 4096; ++v) {
                                        if (!s_used[v]) {
                                            int32_t cost = (s < 31) ? -int32_t(s_pot[v]) : 0;
                                            if (stg0 > 0)  cost += 30 * int32_t(__ldg(dpr + v)) + 7 * int32_t(__ldg(dpi + v));
                                            if (p > 0)     cost += w_in * int32_t(__ldg(din + v));
                                            if (stg0 == 2) cost += 30 * int32_t(__ldg(dnr + v)) + 7 * int32_t(__ldg(dni + v));
                                            if (cost < bc) { bc = cost; bv = v; }
                                        }
                                    }
                                    s_win_q[lane][p] = uint16_t(bv);
                                    s_used[bv] = 1u;
                                }
                                done = true;
                            }
                            __syncwarp();
                        }
                        rem_mask = 0u;
                    }

                    // Publish committed winners to g_winq (0xffffu for still-undone chains on rd==0)
                    #pragma unroll
                    for (int p = 0; p < 4; ++p) {
                        const uint16_t v = done ? s_win_q[lane][p] : 0xffffu;
                        par32_st_gpu_u16(g_winq + lane * 4 + p, v);
                        if (done && rem_mask == 0u) {
                            perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, p)] = v;
                            s_all_cp[lane][p] = v;
                            if (s == 0) s_all_cf[lane][p] = v;
                        }
                    }
                }
            }

            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

            // All 32 CTAs update local s_used with newly committed vertices!
            if (tid < 128) {
                const uint16_t u = par32_ld_gpu_u16(g_winq + tid);
                if (u < 4096u) s_used[u] = 1u;
            }
            __syncthreads();
        }

        // Update CTA c's s_cp (and s_cf if s==0) from finalized g_winq
        if (tid < 4) {
            const uint16_t v = par32_ld_gpu_u16(g_winq + c * 4 + tid);
            s_cp[tid] = v;
            if (s == 0) s_cf[tid] = v;
        }
        __syncthreads();
    }
}

template<int MODE>
inline bool query_par32_all4_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    cudaError_t err = cudaSuccess;
    if constexpr (MODE == 1) {
        err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(&active, par32_jg668_persistent_kernel, 256, 0);
    } else if constexpr (MODE == 2) {
        err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(&active, par32_quadbeam_persistent_kernel<16, 0, 16>, 256, 0);
    } else {
        err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(&active, par32_quadbeam_persistent_kernel<16, 4, 16>, 256, 0);
    }
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int MODE, int N_LAYERS = 4>
inline void launch_par32_perm(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                              bool all4_ok, cudaStream_t st) {
    cudaMemsetAsync(ws->quad_cnt, 0, sizeof(ws->quad_cnt), st);
    if (all4_ok) {
        if constexpr (MODE == 1) {
            par32_jg668_persistent_kernel<<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
        } else if constexpr (MODE == 2) {
            par32_quadbeam_persistent_kernel<16, 0, 16><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
        } else {
            par32_quadbeam_persistent_kernel<16, 4, 16><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
        }
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            if constexpr (MODE == 1) {
                par32_jg668_persistent_kernel<<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
            } else if constexpr (MODE == 2) {
                par32_quadbeam_persistent_kernel<16, 0, 16><<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
            } else {
                par32_quadbeam_persistent_kernel<16, 4, 16><<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
            }
        }
    }
}

} // namespace tpow_parc4
