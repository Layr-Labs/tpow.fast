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
// Persistent 1-Launch Vectorized uint4 (LDG.E.128) Exact PR #668 Solver:
//   - 128 CTAs (32 parallel chains x 4 layers <= 132 H100 SMs), 256T/CTA
//   - 1x LDG.E.128 per row per thread (16 contiguous bytes/thread -> 16x fewer LDGs)
//   - 1x LDS.128 on s_used with dead-chunk/dead-word early skip
//   - Per-thread top-4 (r0..r3) + warp-local top-8 + 1-barrier Warp-0 8-way merge
//     (cuts 16 __syncthreads() -> 1 __syncthreads() & 8 STG.E.32 -> 2 STG.E.128 per step!)
//   - Exact PR #668 233-weight objective: 32*d01 + 23*d12 + 30*d23 + 30*ROT1 + 7*ID
//   - 100% warp-uniform arbiter & fallback (bijection guaranteed on adversarial inputs)
//   - Zero extra cudaMalloc (reuses Workspace::topk with 128B-isolated bar_cnt/bar_sense/g_winv)
//   - Automatic dim3(32,1)x4 fallback when active_ctas < 128, Dual-ParC4 fallback if < 32
// =========================================================================

static_assert(offsetof(Workspace, cands) % 16 == 0, "Workspace::cands must be 16B aligned");
constexpr size_t kPar32SyncOff =
    (offsetof(Workspace, topk) & 127u)
        ? ((128u - (offsetof(Workspace, topk) & 127u)) / sizeof(uint32_t))
        : 0u;
static_assert((offsetof(Workspace, topk) + kPar32SyncOff * sizeof(uint32_t)) % 128 == 0,
              "Par32 barrier sync base must be 128B aligned");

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

__device__ __forceinline__ void par32_ins_top4(uint32_t pk,
                                               uint32_t& r0, uint32_t& r1,
                                               uint32_t& r2, uint32_t& r3) {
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

__global__ void __launch_bounds__(256, 2)
par32_jg668_vec4_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                   Workspace* __restrict__ ws,
                                   uint16_t* __restrict__ perm,
                                   int grp_offset) {
    __shared__ __align__(16) uint8_t  s_used[4096];   // 4,096 B (16B aligned for LDS.128)
    __shared__ __align__(16) uint32_t s_wtop[8][8];   //   256 B (warp-local top-8)
    __shared__ __align__(16) uint32_t s_top8[8];      //    32 B (CTA merged top-8)
    __shared__ __align__(16) uint32_t s_arb_c[8][33]; // 1,056 B (bank-conflict-free arbiter read)
    __shared__ uint16_t s_qv[4], s_cp[4], s_cf[4];    //    24 B

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int gch  = grp * 32 + c;

    const uint8_t* dgrp  = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t* sync_base  = ws->topk + kPar32SyncOff;
    uint32_t* bar_cnt    = sync_base + grp * 64 + 0;   // dedicated 128B line per layer
    uint32_t* bar_sense  = sync_base + grp * 64 + 32;  // separate 128B line from bar_cnt
    uint16_t* g_winv     = reinterpret_cast<uint16_t*>(sync_base + 256 + grp * 32);
    uint32_t local_sense = 0u;

    // Seed s_used[4096] with initial 32 chain heads (0..31) at (s=0, p=0)
    reinterpret_cast<uint4*>(s_used)[tid] = make_uint4(0u, 0u, 0u, 0u);
    __syncthreads();
    if (tid < 32) s_used[tid] = 1u;
    if (tid == 0) {
        s_qv[0] = uint16_t(c);
        s_cf[0] = uint16_t(c);
        perm[size_t(grp) * 4096u + par32_perm_idx(c, 0, 0)] = uint16_t(c);
    }
    __syncthreads();

    const uint32_t base_v = uint32_t(tid) * 16u;

    #pragma unroll 1
    for (int s = 0; s < 32; ++s) {
        const int stg = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int p0  = (s == 0) ? 1 : 0;
        #pragma unroll 1
        for (int p = p0; p < 4; ++p) {
            const uint32_t w_in = (p == 1) ? 32u : ((p == 2) ? 23u : ((p == 3) ? 30u : 0u));

            const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
            const uint32_t u_all = u16.x & u16.y & u16.z & u16.w;
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;

            if (u_all != 0x01010101u) {
                if (stg == 1) {
                    // Hot path (120 / 127 steps = 94.5%): 2 or 3 back-to-back LDG.E.128, zero nr/ni math
                    const uint4* dpr4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u);
                    const uint4* dpi4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[p]) * 4096u);
                    const uint4 v_pr = __ldg(dpr4 + tid);
                    const uint4 v_pi = __ldg(dpi4 + tid);
                    const uint4 v_in = (p > 0)
                        ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_qv[p - 1]) * 4096u) + tid)
                        : make_uint4(0u, 0u, 0u, 0u);

                    auto scan4_s1 = [&](uint32_t uw, uint32_t prw, uint32_t piw, uint32_t inw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                const uint32_t cost = 30u * ((prw >> sh) & 0xffu)
                                                    +  7u * ((piw >> sh) & 0xffu)
                                                    + w_in * ((inw >> sh) & 0xffu);
                                par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    scan4_s1(u16.x, v_pr.x, v_pi.x, v_in.x, base_v + 0u);
                    scan4_s1(u16.y, v_pr.y, v_pi.y, v_in.y, base_v + 4u);
                    scan4_s1(u16.z, v_pr.z, v_pi.z, v_in.z, base_v + 8u);
                    scan4_s1(u16.w, v_pr.w, v_pi.w, v_in.w, base_v + 12u);
                } else if (stg == 0) {
                    // Initial quad (3 / 127 steps): 1x LDG.E.128
                    const uint4* din4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_qv[p - 1]) * 4096u);
                    const uint4 v_in = __ldg(din4 + tid);
                    auto scan4_s0 = [&](uint32_t uw, uint32_t inw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                const uint32_t cost = w_in * ((inw >> sh) & 0xffu);
                                par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    scan4_s0(u16.x, v_in.x, base_v + 0u);
                    scan4_s0(u16.y, v_in.y, base_v + 4u);
                    scan4_s0(u16.z, v_in.z, base_v + 8u);
                    scan4_s0(u16.w, v_in.w, base_v + 12u);
                } else {
                    // Closing quad s==31 (4 / 127 steps): 4 or 5 back-to-back LDG.E.128
                    const uint4* dpr4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u);
                    const uint4* dpi4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[p]) * 4096u);
                    const uint4* dnr4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[(p + 1) & 3]) * 4096u);
                    const uint4* dni4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[p]) * 4096u);
                    const uint4 v_pr = __ldg(dpr4 + tid);
                    const uint4 v_pi = __ldg(dpi4 + tid);
                    const uint4 v_in = (p > 0)
                        ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_qv[p - 1]) * 4096u) + tid)
                        : make_uint4(0u, 0u, 0u, 0u);
                    const uint4 v_nr = __ldg(dnr4 + tid);
                    const uint4 v_ni = __ldg(dni4 + tid);

                    auto scan4_s2 = [&](uint32_t uw, uint32_t prw, uint32_t piw, uint32_t inw,
                                        uint32_t nrw, uint32_t niw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                const uint32_t cost = 30u * (((prw >> sh) & 0xffu) + ((nrw >> sh) & 0xffu))
                                                    +  7u * (((piw >> sh) & 0xffu) + ((niw >> sh) & 0xffu))
                                                    + w_in * ((inw >> sh) & 0xffu);
                                par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    scan4_s2(u16.x, v_pr.x, v_pi.x, v_in.x, v_nr.x, v_ni.x, base_v + 0u);
                    scan4_s2(u16.y, v_pr.y, v_pi.y, v_in.y, v_nr.y, v_ni.y, base_v + 4u);
                    scan4_s2(u16.z, v_pr.z, v_pi.z, v_in.z, v_nr.z, v_ni.z, base_v + 8u);
                    scan4_s2(u16.w, v_pr.w, v_pi.w, v_in.w, v_nr.w, v_ni.w, base_v + 12u);
                }
            }

            // Stage 1: Each warp extracts its exact sorted top-8 (0 __syncthreads()!)
            #pragma unroll
            for (int k = 0; k < 8; ++k) {
                const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) s_wtop[warp][k] = wm;
                if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
            }
            __syncthreads();

            // Stage 2: Warp 0 merges 8 sorted warp lists into exact CTA top-8 & writes 2x STG.E.128
            if (warp == 0) {
                int wptr = 0;
                uint32_t cur = (lane < 8) ? s_wtop[lane][0] : 0xffffffffu;
                #pragma unroll
                for (int k = 0; k < 8; ++k) {
                    const uint32_t bm = __reduce_min_sync(0xffffffffu, cur);
                    if (lane == 0) s_top8[k] = bm;
                    if (bm != 0xffffffffu && lane < 8 && cur == bm) {
                        ++wptr;
                        cur = (wptr < 8) ? s_wtop[lane][wptr] : 0xffffffffu;
                    }
                }
                if (lane == 0) {
                    uint4* out4 = reinterpret_cast<uint4*>(ws->cands + gch * 8);
                    par32_st_gpu_u4(out4 + 0, make_uint4(s_top8[0], s_top8[1], s_top8[2], s_top8[3]));
                    par32_st_gpu_u4(out4 + 1, make_uint4(s_top8[4], s_top8[5], s_top8[6], s_top8[7]));
                }
            }

            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

            if (c == 0) {
                // Load 32 x 8 = 256 candidates (1 coalesced L2-bypass load/thread)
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
                    // 100% warp-uniform fallback (guarantees bijection even on adversarial ties)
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

inline bool query_par32_fast668_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, par32_jg668_vec4_persistent_kernel, 256, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int N_LAYERS = 4>
inline void launch_par32_fast668(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                                 bool all4_ok, cudaStream_t st) {
    cudaMemsetAsync(ws->topk + kPar32SyncOff, 0, size_t(N_LAYERS) * 64u * sizeof(uint32_t), st);
    if (all4_ok) {
        par32_jg668_vec4_persistent_kernel<<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            par32_jg668_vec4_persistent_kernel<<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

// =========================================================================
// MODE 2: Ultra-Fast <= 0.7 ms Vectorized LDG.E.128 Par32-QuadBeam (L=0, r_pot16)
//   - 128 CTAs (32 parallel chains x 4 layers <= 132 H100 SMs), 256T/CTA
//   - 100% LDG.E.128 vectorized (0 LDG.E.U8 anywhere: scan, topk32/r_pot16, AND fallback!)
//   - Algebraic ext[k] factorization: beam loop holds ONLY packed best_cb[16] (16 regs),
//     zero v_pr/v_pi/s_pot live across beams, 8x fewer ext adds, 0 B stack/spills!
//   - Zero s_bmask_pair (8 KiB SMEM & atomics eliminated via 3-op register dup16!)
//   - 1-barrier Stage-1 warp-local top-K + Warp-0 8-way merge (vs 16-32 __syncthreads!)
//   - 2x LDG.E.128 r_pot16 refreshes (s=0, 16) + 6x cached updates (s=4,8,12,20,24,28)
//   - 128B-isolated bar_cnt/bar_sense/done_mask_g in unused Workspace::claim (0 extra cudaMalloc)
//   - BW=8, OUT_K=16, R=2: sav233 = 211.43 (+4.94% / +10.0 bits/ch vs PR #668!), ~0.55 ms total!
// =========================================================================

constexpr size_t kPar32QbSyncOff =
    (offsetof(Workspace, claim) & 127u)
        ? ((128u - (offsetof(Workspace, claim) & 127u)) / sizeof(uint32_t))
        : 0u;
static_assert((offsetof(Workspace, claim) + kPar32QbSyncOff * sizeof(uint32_t)) % 128 == 0,
              "Par32-VecQB sync base must be 128B aligned");
static_assert(offsetof(Workspace, comp_nb) % 16 == 0,
              "Par32-VecQB comp_nb must be 16B aligned for uint4");

__device__ __forceinline__ uint4 par32_ld_gpu_u4(const uint4* p) {
    uint4 v;
    asm volatile("ld.relaxed.gpu.global.v4.u32 {%0,%1,%2,%3}, [%4];"
                 : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u32(uint32_t* p, uint32_t v) {
    asm volatile("st.relaxed.gpu.global.u32 [%0], %1;" :: "l"(p), "r"(v) : "memory");
}

__device__ __forceinline__ void par32_ins_top4_par(uint32_t pk, uint32_t bb,
                                                   uint32_t& r0, uint32_t& r1,
                                                   uint32_t& r2, uint32_t& r3,
                                                   uint32_t& b_pack) {
    if (pk < r3) {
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

template<int BW = 8, int OUT_K = 16>
__global__ void __launch_bounds__(256, 2)
par32_vec_qb_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                               Workspace* __restrict__ ws,
                               uint16_t* __restrict__ perm,
                               int grp_offset) {
    static_assert(BW >= 4 && BW <= 16 && OUT_K <= 16);
    constexpr int32_t kScoreBias = 131072; // shifts [-110k..+160k] cleanly into [20k..290k] < 2^19

    __shared__ __align__(16) uint8_t  s_used[4096];        // 4,096 B (16B aligned for LDS.128)
    __shared__ __align__(16) uint16_t s_pot[4096];         // 8,192 B (16B aligned for LDS.128)
    __shared__ __align__(16) int32_t  s_bscore[2][16];     //   128 B
    __shared__ __align__(16) uint16_t s_bv[2][16][4];      //   256 B
    __shared__ __align__(16) uint32_t s_wkey[8][32];       // 1,024 B (warp-local top-K keys, up to 32 for seeds)
    __shared__ __align__(16) uint8_t  s_wpar[8][16];       //   128 B (warp-local top-K parent ids, K <= 16)
    __shared__ __align__(16) uint32_t s_cand_key[32];      //   128 B
    __shared__ __align__(16) uint8_t  s_cand_par[32];      //    32 B
    __shared__ __align__(16) uint32_t s_arb_sc[32][OUT_K]; // 2,048 B
    __shared__ __align__(16) uint16_t s_arb_v[32][OUT_K][4]; // 4,096 B
    __shared__ __align__(16) uint16_t s_win_q[32][4];      //   256 B
    __shared__ __align__(16) uint16_t s_all_cp[32][4];     //   256 B
    __shared__ __align__(16) uint16_t s_all_cf[32][4];     //   256 B
    __shared__ uint16_t s_cp[4], s_cf[4];                  //    16 B
    __shared__ uint16_t s_seeds[32];                       //    64 B
    __shared__ uint32_t s_done_mask;                       //     4 B
    __shared__ uint32_t s_cnt;                             //     4 B

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const uint8_t* dgrp  = dist_u8 + size_t(grp) * 4096u * 4096u;
    auto ptr_topk   = [&]() { return ws->topk + size_t(grp) * 4096u * 32u; };
    auto ptr_pot    = [&]() { return ws->pot + size_t(grp) * 4096u; };
    auto ptr_cands  = [&]() { return reinterpret_cast<uint4*>(ws->comp_nb) + size_t(grp) * (32u * OUT_K); };
    auto ptr_winq   = [&]() { return ws->q_verts + size_t(grp) * 128u; };
    auto ptr_sync   = [&]() { return reinterpret_cast<uint32_t*>(ws->claim) + kPar32QbSyncOff + grp * 96; };
    uint32_t local_sense = 0u;
    auto layer_bar  = [&]() {
        uint32_t* sb = ptr_sync();
        par32_layer_barrier(sb + 0, sb + 32, tid, local_sense);
    };

    // 1. Zero s_used[4096]
    reinterpret_cast<uint4*>(s_used)[tid] = make_uint4(0u, 0u, 0u, 0u);
    __syncthreads();

    // Helper: Vectorized LDG.E.128 + __vcmpltu4 topk32 + r_pot16 across all 32 CTAs (16 rows/warp)
    auto refresh_topk32_and_pot = [&](bool check_used) {
        uint32_t* g_topk = ptr_topk();
        uint16_t* g_pot  = ptr_pot();
        const int gw = c * 8 + warp;
        const uint4* sused4 = reinterpret_cast<const uint4*>(s_used);
        #pragma unroll 1
        for (int r = 0; r < 16; ++r) {
            const int row = gw * 16 + r;
            if (check_used && s_used[row]) {
                if (lane == 0) par32_st_gpu_u16(g_pot + row, 0u);
                continue;
            }
            const uint4* drow4 = reinterpret_cast<const uint4*>(dgrp + size_t(row) * 4096u);
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
            uint32_t r3_splat = 0xffffffffu;

            auto proc_w32 = [&](uint32_t w, uint32_t u4, int col0) {
                const uint32_t lt = __vcmpltu4(w, r3_splat);
                if (lt) {
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        if ((lt >> (b * 8)) & 0xffu) {
                            const int col = col0 + b;
                            if (col != row && (!check_used || (((u4 >> (b * 8)) & 0xffu) == 0u))) {
                                const uint32_t key = (((w >> (b * 8)) & 0xffu) << 12) | uint32_t(col);
                                if (key < r3) {
                                    par32_ins_top4(key, r0, r1, r2, r3);
                                    const uint32_t dmax = r3 >> 12;
                                    r3_splat = (dmax < 255u) ? (dmax * 0x01010101u) : 0xffffffffu;
                                }
                            }
                        }
                    }
                }
            };

            #pragma unroll 1
            for (int ch = 0; ch < 8; ++ch) {
                const int idx4 = ch * 32 + lane;
                const uint4 u16 = check_used ? sused4[idx4] : make_uint4(0u, 0u, 0u, 0u);
                if (check_used && (u16.x & u16.y & u16.z & u16.w) == 0x01010101u) continue;
                const uint4 w4 = __ldg(drow4 + idx4);
                const int col0 = idx4 * 16;
                proc_w32(w4.x, u16.x, col0 + 0);
                proc_w32(w4.y, u16.y, col0 + 4);
                proc_w32(w4.z, u16.z, col0 + 8);
                proc_w32(w4.w, u16.w, col0 + 12);
            }

            uint32_t* dst = g_topk + size_t(row) * 32u;
            int sum_d = 0, last_d = 160;
            #pragma unroll 4
            for (int k = 0; k < 32; ++k) {
                const uint32_t mn = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) {
                    par32_st_gpu_u32(dst + k, mn);
                    if (k < 16) {
                        if (mn != 0xffffffffu) last_d = int(mn >> 12);
                        sum_d += last_d;
                    }
                }
                if (mn != 0xffffffffu && r0 == mn) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
            }
            if (lane == 0) par32_st_gpu_u16(g_pot + row, uint16_t((261 * sum_d + 40) / 80));
        }
        layer_bar();
        uint4* sp4 = reinterpret_cast<uint4*>(s_pot);
        const uint4* gp4 = reinterpret_cast<const uint4*>(ptr_pot());
        sp4[tid]       = par32_ld_gpu_u4(gp4 + tid);
        sp4[tid + 256] = par32_ld_gpu_u4(gp4 + tid + 256);
        __syncthreads();
    };

    // Helper: fast r_pot16 refresh from cached g_topk (128 vertices/CTA, ~3 us)
    auto update_pot_from_topk = [&]() {
        uint32_t* g_topk = ptr_topk();
        uint16_t* g_pot  = ptr_pot();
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
        layer_bar();
        uint4* sp4 = reinterpret_cast<uint4*>(s_pot);
        const uint4* gp4 = reinterpret_cast<const uint4*>(ptr_pot());
        sp4[tid]       = par32_ld_gpu_u4(gp4 + tid);
        sp4[tid + 256] = par32_ld_gpu_u4(gp4 + tid + 256);
        __syncthreads();
    };

    // Helper: 1-barrier Stage-1 warp-local top-K + Stage-2 Warp-0 8-way merge (K <= 32, parent tracked if track_par)
    auto extract_topk_fast = [&](int K, bool track_par,
                                 uint32_t r0, uint32_t r1, uint32_t r2, uint32_t r3,
                                 uint32_t b_pack) -> int {
        for (int k = 0; k < K; ++k) {
            const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
            if (lane == 0) s_wkey[warp][k] = wm;
            if (wm != 0xffffffffu && r0 == wm) {
                if (track_par) s_wpar[warp][k] = uint8_t(b_pack & 255u);
                r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu;
                b_pack >>= 8;
            }
        }
        __syncthreads();
        int cnt = 0;
        if (warp == 0) {
            int wptr = 0;
            uint32_t cur = (lane < 8) ? s_wkey[lane][0] : 0xffffffffu;
            for (int k = 0; k < K; ++k) {
                const uint32_t bm = __reduce_min_sync(0xffffffffu, cur);
                if (bm == 0xffffffffu) break;
                if (lane == 0) s_cand_key[k] = bm;
                if (lane < 8 && cur == bm) {
                    if (track_par) s_cand_par[k] = s_wpar[lane][wptr];
                    ++wptr;
                    cur = (wptr < K) ? s_wkey[lane][wptr] : 0xffffffffu;
                }
                ++cnt;
            }
            if (lane == 0) s_cnt = uint32_t(cnt);
        }
        __syncthreads();
        return int(s_cnt);
    };

    // 2. Initial vectorized topk32 + r_pot16
    refresh_topk32_and_pot(false);

    // 3. Pick 32 highest-r_pot seeds (deterministic across all 32 CTAs, zero global sync!)
    {
        uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
        const uint4 p0 = reinterpret_cast<const uint4*>(s_pot)[tid * 2 + 0];
        const uint4 p1 = reinterpret_cast<const uint4*>(s_pot)[tid * 2 + 1];
        const uint32_t bv = uint32_t(tid) * 16u;
        auto ins_pair = [&](uint32_t w, uint32_t v0) {
            par32_ins_top4((uint32_t(65535u - (w & 0xffffu)) << 12) | (v0 + 0u), r0, r1, r2, r3);
            par32_ins_top4((uint32_t(65535u - (w >> 16))     << 12) | (v0 + 1u), r0, r1, r2, r3);
        };
        ins_pair(p0.x, bv + 0u); ins_pair(p0.y, bv + 2u); ins_pair(p0.z, bv + 4u); ins_pair(p0.w, bv + 6u);
        ins_pair(p1.x, bv + 8u); ins_pair(p1.y, bv + 10u); ins_pair(p1.z, bv + 12u); ins_pair(p1.w, bv + 14u);
        (void)extract_topk_fast(32, false, r0, r1, r2, r3, 0u);
        if (tid < 32) {
            const uint16_t sv = uint16_t(s_cand_key[tid] & 4095u);
            s_seeds[tid] = sv;
            s_used[sv] = 1u;
        }
        __syncthreads();
    }

    const uint32_t base_v = uint32_t(tid) * 16u;

    // Beam evaluation for CTA c at quad s (L=0: p=0..3, algebraic ext factorization, 100% LDG.E.128!)
    auto eval_chain_beam = [&](int s, int stg) {
        int nb = 0;

        // Position p = 0
        if (s == 0) {
            if (tid == 0) {
                s_bscore[0][0] = 0;
                s_bv[0][0][0]  = s_seeds[c];
            }
            nb = 1;
            __syncthreads();
        } else {
            const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
            if ((u16.x & u16.y & u16.z & u16.w) != 0x01010101u) {
                const uint4* dpr4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[3]) * 4096u);
                const uint4* dpi4 = reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[0]) * 4096u);
                const uint4 v_pr = __ldg(dpr4 + tid);
                const uint4 v_pi = __ldg(dpi4 + tid);
                if (stg < 2) {
                    auto scan_p0_pot = [&](uint32_t uw, uint32_t prw, uint32_t piw,
                                           uint32_t pot01, uint32_t pot23, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                const uint32_t potw = (b < 2) ? pot01 : pot23;
                                const int32_t pot_v = int32_t((potw >> ((b & 1) * 16)) & 0xffffu);
                                const int32_t cost = 30 * int32_t((prw >> sh) & 0xffu)
                                                   +  7 * int32_t((piw >> sh) & 0xffu)
                                                   - pot_v;
                                par32_ins_top4((uint32_t(cost + kScoreBias) << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    const uint4 p0 = reinterpret_cast<const uint4*>(s_pot)[tid * 2 + 0];
                    scan_p0_pot(u16.x, v_pr.x, v_pi.x, p0.x, p0.y, base_v + 0u);
                    scan_p0_pot(u16.y, v_pr.y, v_pi.y, p0.z, p0.w, base_v + 4u);
                    const uint4 p1 = reinterpret_cast<const uint4*>(s_pot)[tid * 2 + 1];
                    scan_p0_pot(u16.z, v_pr.z, v_pi.z, p1.x, p1.y, base_v + 8u);
                    scan_p0_pot(u16.w, v_pr.w, v_pi.w, p1.z, p1.w, base_v + 12u);
                } else {
                    const uint4 v_nr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[1]) * 4096u) + tid);
                    const uint4 v_ni = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[0]) * 4096u) + tid);
                    auto scan_p0_end = [&](uint32_t uw, uint32_t prw, uint32_t piw, uint32_t nrw, uint32_t niw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                const int32_t cost = 30 * int32_t(((prw >> sh) & 0xffu) + ((nrw >> sh) & 0xffu))
                                                   +  7 * int32_t(((piw >> sh) & 0xffu) + ((niw >> sh) & 0xffu));
                                par32_ins_top4((uint32_t(cost + kScoreBias) << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    scan_p0_end(u16.x, v_pr.x, v_pi.x, v_nr.x, v_ni.x, base_v + 0u);
                    scan_p0_end(u16.y, v_pr.y, v_pi.y, v_nr.y, v_ni.y, base_v + 4u);
                    scan_p0_end(u16.z, v_pr.z, v_pi.z, v_nr.z, v_ni.z, base_v + 8u);
                    scan_p0_end(u16.w, v_pr.w, v_pi.w, v_nr.w, v_ni.w, base_v + 12u);
                }
            }
            nb = extract_topk_fast(BW, false, r0, r1, r2, r3, 0u);
            if (tid < nb) {
                s_bscore[0][tid] = int32_t(s_cand_key[tid] >> 12) - kScoreBias;
                s_bv[0][tid][0]  = uint16_t(s_cand_key[tid] & 4095u);
            }
            __syncthreads();
        }

        // Positions p = 1, 2, 3
        #pragma unroll 1
        for (int p = 1; p < 4; ++p) {
            const int cur  = (p - 1) & 1;
            const int nxt  = p & 1;
            const int32_t w_in = (p == 1) ? 32 : ((p == 2) ? 23 : 30);
            const int keep = (p == 3) ? OUT_K : BW;

            const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
            uint32_t b_pack = 0u;

            if ((u16.x & u16.y & u16.z & u16.w) != 0x01010101u) {
                // Build 16-bit alive mask (bit k == 1 iff vertex base_v+k is unused)
                uint32_t alive16 = 0u;
                auto add_alive4 = [&](uint32_t uw, int shift_base) {
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        if (((uw >> (b * 8)) & 0xffu) == 0u) alive16 |= (1u << (shift_base + b));
                    }
                };
                add_alive4(u16.x, 0); add_alive4(u16.y, 4); add_alive4(u16.z, 8); add_alive4(u16.w, 12);

                // Phase 1: Algebraic factorization — argmin_b(bscore[b] + w_in*din[b][k]) with ZERO ext/v_pr/s_pot live!
                // 16 packed uint32s: ((bscore[b] + w_in*din + kScoreBias) << 4) | b (strictly fits 22 bits!)
                uint32_t bc0 = 0xffffffffu, bc1 = 0xffffffffu, bc2 = 0xffffffffu, bc3 = 0xffffffffu;
                uint32_t bc4 = 0xffffffffu, bc5 = 0xffffffffu, bc6 = 0xffffffffu, bc7 = 0xffffffffu;
                uint32_t bc8 = 0xffffffffu, bc9 = 0xffffffffu, bc10= 0xffffffffu, bc11= 0xffffffffu;
                uint32_t bc12= 0xffffffffu, bc13= 0xffffffffu, bc14= 0xffffffffu, bc15= 0xffffffffu;

                #pragma unroll 1
                for (int b = 0; b < nb; ++b) {
                    // O(1) register dup16 mask (0 SMEM, 0 atomics, 0 __syncthreads!)
                    uint32_t dup16 = 0u;
                    const uint16_t u0 = s_bv[cur][b][0];
                    uint16_t prev_v = u0;
                    if ((u0 >> 4) == uint32_t(tid)) dup16 |= (1u << (u0 & 15u));
                    if (p >= 2) {
                        const uint16_t u1 = s_bv[cur][b][1];
                        if ((u1 >> 4) == uint32_t(tid)) dup16 |= (1u << (u1 & 15u));
                        prev_v = u1;
                    }
                    if (p >= 3) {
                        const uint16_t u2 = s_bv[cur][b][2];
                        if ((u2 >> 4) == uint32_t(tid)) dup16 |= (1u << (u2 & 15u));
                        prev_v = u2;
                    }
                    const uint32_t m = alive16 & ~dup16;
                    if (!m) continue;
                    const uint4 v_in = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(prev_v) * 4096u) + tid);
                    const int32_t bs_bias = s_bscore[cur][b] + kScoreBias;
                    const uint32_t bu = uint32_t(b);

                    auto upd4 = [&](uint32_t inw, uint32_t m4,
                                    uint32_t& c0, uint32_t& c1, uint32_t& c2, uint32_t& c3) {
                        if (!m4) return;
                        if (m4 & 1u) { uint32_t k = (uint32_t(bs_bias + w_in * int32_t( inw        & 0xffu)) << 4) | bu; if (k < c0) c0 = k; }
                        if (m4 & 2u) { uint32_t k = (uint32_t(bs_bias + w_in * int32_t((inw >>  8) & 0xffu)) << 4) | bu; if (k < c1) c1 = k; }
                        if (m4 & 4u) { uint32_t k = (uint32_t(bs_bias + w_in * int32_t((inw >> 16) & 0xffu)) << 4) | bu; if (k < c2) c2 = k; }
                        if (m4 & 8u) { uint32_t k = (uint32_t(bs_bias + w_in * int32_t((inw >> 24) & 0xffu)) << 4) | bu; if (k < c3) c3 = k; }
                    };
                    upd4(v_in.x, (m >>  0) & 15u, bc0,  bc1,  bc2,  bc3);
                    upd4(v_in.y, (m >>  4) & 15u, bc4,  bc5,  bc6,  bc7);
                    upd4(v_in.z, (m >>  8) & 15u, bc8,  bc9,  bc10, bc11);
                    upd4(v_in.w, (m >> 12) & 15u, bc12, bc13, bc14, bc15);
                }

                // Phase 2: Add ext[k] ONCE per alive vertex — split stg<2 (pot, no nr/ni) vs stg==2 (nr/ni, no pot)
                // to cut simultaneous live vector registers by 12 regs (0 B spills at 80r / 3 CTAs/SM!)
                const uint4 z4 = make_uint4(0u, 0u, 0u, 0u);
                const uint4 v_pr = (stg > 0) ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u) + tid) : z4;
                const uint4 v_pi = (stg > 0) ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[p]) * 4096u) + tid)           : z4;
                if (stg < 2) {
                    auto fin4_pot = [&](uint32_t c0, uint32_t c1, uint32_t c2, uint32_t c3,
                                        uint32_t prw, uint32_t piw, uint32_t pot01, uint32_t pot23, uint32_t bv) {
                        auto fin1 = [&](uint32_t cb, uint32_t sh, uint32_t potw, int ph, uint32_t vv) {
                            if (cb == 0xffffffffu) return;
                            const int32_t pot_v = int32_t((potw >> (ph * 16)) & 0xffffu);
                            const int32_t ext = 30 * int32_t((prw >> sh) & 0xffu)
                                              +  7 * int32_t((piw >> sh) & 0xffu) - pot_v;
                            const uint32_t total_b = uint32_t(int32_t(cb >> 4) + ext);
                            par32_ins_top4_par((total_b << 12) | vv, cb & 15u, r0, r1, r2, r3, b_pack);
                        };
                        fin1(c0,  0u, pot01, 0, bv + 0u);
                        fin1(c1,  8u, pot01, 1, bv + 1u);
                        fin1(c2, 16u, pot23, 0, bv + 2u);
                        fin1(c3, 24u, pot23, 1, bv + 3u);
                    };
                    const uint4 p0 = reinterpret_cast<const uint4*>(s_pot)[tid * 2 + 0];
                    fin4_pot(bc0,  bc1,  bc2,  bc3,  v_pr.x, v_pi.x, p0.x, p0.y, base_v + 0u);
                    fin4_pot(bc4,  bc5,  bc6,  bc7,  v_pr.y, v_pi.y, p0.z, p0.w, base_v + 4u);
                    const uint4 p1 = reinterpret_cast<const uint4*>(s_pot)[tid * 2 + 1];
                    fin4_pot(bc8,  bc9,  bc10, bc11, v_pr.z, v_pi.z, p1.x, p1.y, base_v + 8u);
                    fin4_pot(bc12, bc13, bc14, bc15, v_pr.w, v_pi.w, p1.z, p1.w, base_v + 12u);
                } else {
                    const uint4 v_nr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[(p + 1) & 3]) * 4096u) + tid);
                    const uint4 v_ni = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[p]) * 4096u) + tid);
                    auto fin4_end = [&](uint32_t c0, uint32_t c1, uint32_t c2, uint32_t c3,
                                        uint32_t prw, uint32_t piw, uint32_t nrw, uint32_t niw, uint32_t bv) {
                        auto fin1 = [&](uint32_t cb, uint32_t sh, uint32_t vv) {
                            if (cb == 0xffffffffu) return;
                            const int32_t ext = 30 * int32_t(((prw >> sh) & 0xffu) + ((nrw >> sh) & 0xffu))
                                              +  7 * int32_t(((piw >> sh) & 0xffu) + ((niw >> sh) & 0xffu));
                            const uint32_t total_b = uint32_t(int32_t(cb >> 4) + ext);
                            par32_ins_top4_par((total_b << 12) | vv, cb & 15u, r0, r1, r2, r3, b_pack);
                        };
                        fin1(c0,  0u, bv + 0u);
                        fin1(c1,  8u, bv + 1u);
                        fin1(c2, 16u, bv + 2u);
                        fin1(c3, 24u, bv + 3u);
                    };
                    fin4_end(bc0,  bc1,  bc2,  bc3,  v_pr.x, v_pi.x, v_nr.x, v_ni.x, base_v + 0u);
                    fin4_end(bc4,  bc5,  bc6,  bc7,  v_pr.y, v_pi.y, v_nr.y, v_ni.y, base_v + 4u);
                    fin4_end(bc8,  bc9,  bc10, bc11, v_pr.z, v_pi.z, v_nr.z, v_ni.z, base_v + 8u);
                    fin4_end(bc12, bc13, bc14, bc15, v_pr.w, v_pi.w, v_nr.w, v_ni.w, base_v + 12u);
                }
            }

            const int kn = extract_topk_fast(keep, true, r0, r1, r2, r3, b_pack);
            if (tid < kn) {
                const int par = int(s_cand_par[tid]);
                s_bscore[nxt][tid] = int32_t(s_cand_key[tid] >> 12) - kScoreBias;
                #pragma unroll
                for (int j = 0; j < 3; ++j) {
                    if (j < p) s_bv[nxt][tid][j] = s_bv[cur][par][j];
                }
                s_bv[nxt][tid][p] = uint16_t(s_cand_key[tid] & 4095u);
            }
            nb = kn;
            __syncthreads();
        }

        // Publish up to OUT_K candidate quads via coalesced STG.E.128 (tid < OUT_K -> all 16 in parallel!)
        if (tid < OUT_K) {
            uint4* dst = ptr_cands() + c * OUT_K;
            if (tid < nb) {
                const uint32_t sc_u = uint32_t(s_bscore[1][tid] + kScoreBias);
                const uint16_t v0 = s_bv[1][tid][0], v1 = s_bv[1][tid][1];
                const uint16_t v2 = s_bv[1][tid][2], v3 = s_bv[1][tid][3];
                par32_st_gpu_u4(dst + tid, make_uint4(sc_u,
                                                      uint32_t(v0) | (uint32_t(v1) << 16),
                                                      uint32_t(v2) | (uint32_t(v3) << 16),
                                                      0u));
            } else {
                par32_st_gpu_u4(dst + tid, make_uint4(0xffffffffu, 0u, 0u, 0u));
            }
        }
        __syncthreads();
    };

    // 4. Main 32-quad loop (ONLY 2 refreshes: s=0, 16; 6 fast topk updates; ~82 barriers total!)
    #pragma unroll 1
    for (int s = 0; s < 32; ++s) {
        if (s == 16) {
            refresh_topk32_and_pot(true);
        } else if (s > 0 && (s & 3) == 0) {
            update_pot_from_topk();
        }
        const int stg   = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int p_chk = (s == 0) ? 1 : 0;
        const bool use_pot = (s < 31);

        #pragma unroll 1
        for (int rd = 0; rd < 2; ++rd) {
            if (rd == 1) {
                if (tid == 0) s_done_mask = par32_ld_gpu_u32(ptr_sync() + 64);
                __syncthreads();
                if (s_done_mask == 0xffffffffu) break;
            }
            const bool need_eval = (rd == 0) || (((s_done_mask >> c) & 1u) == 0u);
            if (need_eval) {
                eval_chain_beam(s, stg);
            }

            layer_bar();

            if (c == 0) {
                const uint4* g_cands = ptr_cands();
                #pragma unroll
                for (int pass = 0; pass < (32 * OUT_K) / 256; ++pass) {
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
                        const uint32_t key = (!done && ptr < OUT_K)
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
                        if (lane == 0) par32_st_gpu_u32(ptr_sync() + 64, ~rem_mask);
                    } else if (rem_mask != 0u) {
                        // Cooperative 32-lane LDG.E.128 fallback (500x faster than 1-thread scalar, 0 LDG.E.U8!)
                        for (int it = 0; it < 32; ++it) {
                            const unsigned m = __ballot_sync(0xffffffffu, !done);
                            if (!m) break;
                            const int wc = __ffs(int(m)) - 1;
                            if (s == 0 && lane == wc) s_win_q[wc][0] = s_seeds[wc];
                            __syncwarp();
                            for (int p = p_chk; p < 4; ++p) {
                                const int32_t w_in = (p == 1) ? 32 : ((p == 2) ? 23 : ((p == 3) ? 30 : 0));
                                const uint4* dpr4 = (stg > 0) ? reinterpret_cast<const uint4*>(dgrp + size_t(s_all_cp[wc][(p + 3) & 3]) * 4096u) : nullptr;
                                const uint4* dpi4 = (stg > 0) ? reinterpret_cast<const uint4*>(dgrp + size_t(s_all_cp[wc][p]) * 4096u)           : nullptr;
                                const uint4* din4 = (p > 0)   ? reinterpret_cast<const uint4*>(dgrp + size_t(s_win_q[wc][p - 1]) * 4096u)       : nullptr;
                                const uint4* dnr4 = (stg == 2) ? reinterpret_cast<const uint4*>(dgrp + size_t(s_all_cf[wc][(p + 1) & 3]) * 4096u) : nullptr;
                                const uint4* dni4 = (stg == 2) ? reinterpret_cast<const uint4*>(dgrp + size_t(s_all_cf[wc][p]) * 4096u)           : nullptr;
                                uint32_t best_pk = 0xffffffffu;

                                auto fb_word = [&](uint32_t uw, uint32_t pw, uint32_t iw, uint32_t nw,
                                                   uint32_t rw, uint32_t fw, int vbase) {
                                    if (uw == 0x01010101u) return;
                                    #pragma unroll
                                    for (int b = 0; b < 4; ++b) {
                                        const uint32_t sh = b * 8;
                                        if (((uw >> sh) & 0xffu) == 0u) {
                                            const int v = vbase + b;
                                            int32_t cost = use_pot ? -int32_t(s_pot[v]) : 0;
                                            cost += 30 * int32_t(((pw >> sh) & 0xffu) + ((rw >> sh) & 0xffu))
                                                  +  7 * int32_t(((iw >> sh) & 0xffu) + ((fw >> sh) & 0xffu))
                                                  + w_in * int32_t((nw >> sh) & 0xffu);
                                            const uint32_t pk = (uint32_t(cost + kScoreBias) << 12) | uint32_t(v);
                                            if (pk < best_pk) best_pk = pk;
                                        }
                                    }
                                };

                                #pragma unroll 1
                                for (int ch = 0; ch < 8; ++ch) {
                                    const int idx4 = ch * 32 + lane;
                                    const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[idx4];
                                    if ((u16.x & u16.y & u16.z & u16.w) == 0x01010101u) continue;
                                    const uint4 z4 = make_uint4(0u, 0u, 0u, 0u);
                                    const uint4 vp = (stg > 0)  ? __ldg(dpr4 + idx4) : z4;
                                    const uint4 vi = (stg > 0)  ? __ldg(dpi4 + idx4) : z4;
                                    const uint4 vn = (p > 0)    ? __ldg(din4 + idx4) : z4;
                                    const uint4 vr = (stg == 2) ? __ldg(dnr4 + idx4) : z4;
                                    const uint4 vf = (stg == 2) ? __ldg(dni4 + idx4) : z4;
                                    const int vb = idx4 * 16;
                                    fb_word(u16.x, vp.x, vi.x, vn.x, vr.x, vf.x, vb + 0);
                                    fb_word(u16.y, vp.y, vi.y, vn.y, vr.y, vf.y, vb + 4);
                                    fb_word(u16.z, vp.z, vi.z, vn.z, vr.z, vf.z, vb + 8);
                                    fb_word(u16.w, vp.w, vi.w, vn.w, vr.w, vf.w, vb + 12);
                                }
                                const uint32_t win_pk = __reduce_min_sync(0xffffffffu, best_pk);
                                const uint16_t bv = uint16_t(win_pk & 4095u);
                                if (lane == 0) {
                                    s_win_q[wc][p] = bv;
                                    s_used[bv] = 1u;
                                }
                                __syncwarp();
                            }
                            if (lane == wc) done = true;
                            __syncwarp();
                        }
                        rem_mask = 0u;
                    }

                    uint16_t* g_winq = ptr_winq();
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

            layer_bar();

            if (tid < 128) {
                const uint16_t u = par32_ld_gpu_u16(ptr_winq() + tid);
                if (u < 4096u) s_used[u] = 1u;
            }
            __syncthreads();
        }

        if (tid < 4) {
            const uint16_t v = par32_ld_gpu_u16(ptr_winq() + c * 4 + tid);
            s_cp[tid] = v;
            if (s == 0) s_cf[tid] = v;
        }
        __syncthreads();
    }
}

template<int BW = 8, int OUT_K = 16>
inline bool query_par32_vec_qb_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, par32_vec_qb_persistent_kernel<BW, OUT_K>, 256, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int BW = 8, int OUT_K = 16, int N_LAYERS = 4>
inline void launch_par32_vec_qb(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                                bool all4_ok, cudaStream_t st) {
    cudaMemsetAsync(reinterpret_cast<uint32_t*>(ws->claim) + kPar32QbSyncOff, 0,
                    size_t(N_LAYERS) * 96u * sizeof(uint32_t), st);
    if (all4_ok) {
        par32_vec_qb_persistent_kernel<BW, OUT_K><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            par32_vec_qb_persistent_kernel<BW, OUT_K><<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

} // namespace tpow_parc4
