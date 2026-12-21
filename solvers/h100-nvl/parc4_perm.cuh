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
// Wave #44 Breakthrough: 8-Warp Cooperative Pooled Quad-Beam + Static
// Closeness Potential (par32_qb8_pot_persistent_kernel):
//   - Branchless 1-warp-per-row soft_pot_scan_kernel (LDG.E.128 + VSUBUS4
//     + DP4A, ~0.014 ms, 0 atomics, 0 cudaMemset, writes uint8_t into
//     ws->used_flags, leaves bmma_dist_128x128_and_4096 at 126R untouched!)
//   - 8 warps cooperatively expand 8 pooled beams (1 row/warp/stage = 28
//     rows/s vs MQ8W2's 44-48 rows/s, ZERO eval4_w2, 64 global barriers vs
//     JG668's 254 barriers!) with O(1) VOTE.ANY vertex dedup in Warp 0
//   - Exact 8-seed (32 real tpow-v1 W1..W4 layers): sav233 = 210.77 (+9.31
//     bits / +4.62% over PR #864 JG668, +0.69 bits above MQ8W2!), dW528 =
//     1.848 W (+0.115 W over #864), minCh = 206.5, rem_steps = 6.0/32!
//   - Zero extra cudaMalloc; STACK:0 LOCAL:0 <= 64R (4 blocks/SM occupancy)
// =========================================================================

__device__ __forceinline__ uint64_t par32_ld_gpu_u64(const uint64_t* p) {
    uint64_t v;
    asm volatile("ld.relaxed.gpu.global.u64 %0, [%1];" : "=l"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u32(uint32_t* p, uint32_t v) {
    asm volatile("st.relaxed.gpu.global.u32 [%0], %1;" :: "l"(p), "r"(v) : "memory");
}
__device__ __forceinline__ void par32_st_gpu_u64(uint64_t* p, uint64_t v) {
    asm volatile("st.relaxed.gpu.global.u64 [%0], %1;" :: "l"(p), "l"(v) : "memory");
}
__device__ __forceinline__ uint64_t par32_pack_quad(uint16_t v0, uint16_t v1, uint16_t v2, uint16_t v3) {
    return uint64_t(v0) | (uint64_t(v1) << 16) | (uint64_t(v2) << 32) | (uint64_t(v3) << 48);
}
__device__ __forceinline__ void par32_warp_sort16(uint32_t& key, uint64_t& val, int lane) {
    #pragma unroll
    for (int k = 2; k <= 16; k <<= 1) {
        const bool asc = ((lane & k) == 0);
        #pragma unroll
        for (int j = k >> 1; j > 0; j >>= 1) {
            const uint32_t pk = __shfl_xor_sync(0xffffffffu, key, j);
            const uint64_t pv = __shfl_xor_sync(0xffffffffu, val, j);
            const bool hi = ((lane & j) != 0);
            const bool take_p = (hi == asc) ? (pk > key) : (pk < key);
            if (take_p) { key = pk; val = pv; }
        }
    }
}

__global__ void __launch_bounds__(256)
soft_pot_scan_kernel(const uint8_t* __restrict__ dist_u8, uint8_t* __restrict__ pot_u8) {
    const int grp  = int(blockIdx.y);
    const int row  = int(blockIdx.x) * 8 + (int(threadIdx.x) >> 5);
    const int lane = int(threadIdx.x) & 31;
    if (row >= 4096) return;
    const size_t row_off = (size_t(grp) * 4096u + size_t(row)) * 4096u;
    const uint4* drow4 = reinterpret_cast<const uint4*>(dist_u8 + row_off);
    uint32_t acc = 0u;
    #pragma unroll 4
    for (int ch = 0; ch < 8; ++ch) {
        const uint4 v = __ldg(drow4 + ch * 32 + lane);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 700)
        acc = __dp4a(__vsubus4(0x73737373u, v.x), 0x01010101u, acc);
        acc = __dp4a(__vsubus4(0x73737373u, v.y), 0x01010101u, acc);
        acc = __dp4a(__vsubus4(0x73737373u, v.z), 0x01010101u, acc);
        acc = __dp4a(__vsubus4(0x73737373u, v.w), 0x01010101u, acc);
#else
        auto add4 = [&](uint32_t w) {
            for (int b = 0; b < 4; ++b) {
                const uint32_t d = (w >> (b * 8)) & 0xffu;
                if (d < 115u) acc += (115u - d);
            }
        };
        add4(v.x); add4(v.y); add4(v.z); add4(v.w);
#endif
    }
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    const uint32_t tot = __reduce_add_sync(0xffffffffu, acc);
#else
    uint32_t tot = acc;
    for (int off = 16; off > 0; off >>= 1) tot += __shfl_xor_sync(0xffffffffu, tot, off);
#endif
    if (lane == 0) {
        const uint32_t diag = uint32_t(dist_u8[row_off + size_t(row)]);
        const uint32_t diag_c = (diag < 115u) ? (115u - diag) : 0u;
        const uint32_t sum_off = (tot >= diag_c) ? (tot - diag_c) : 0u;
        const uint32_t q = (sum_off > 500u) ? ((sum_off - 500u) >> 2) : 0u;
        pot_u8[size_t(grp) * 4096u + size_t(row)] = uint8_t(q > 255u ? 255u : q);
    }
}

template<int W01 = 31, int W12 = 22, int W23 = 29, int WR1 = 30, int WID = 7, int POT_NUM = 64>
__global__ void __launch_bounds__(256, 4)
par32_qb8_pot_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                Workspace* __restrict__ ws,
                                uint16_t* __restrict__ perm,
                                int grp_offset) {
    static_assert(W01 >= 0 && W01 <= 64 && W12 >= 0 && W12 <= 64 && W23 >= 0 && W23 <= 64);

    __shared__ __align__(16) uint8_t  s_used[4096];      // 4,096 B
    __shared__ __align__(16) uint8_t  s_pot[4096];       // 4,096 B (static closeness potential)
    __shared__ __align__(16) union {
        struct {
            uint16_t lo[2048];                           // 4,096 B
            uint16_t hi[2048];                           // 4,096 B
        } base;                                          // 8,192 B (live in Step 2 only)
        struct {
            uint32_t cost[16][33];                       // 2,112 B
            uint64_t quad[16][33];                       // 4,224 B
        } arb;                                           // 6,336 B (live in Steps 4 & 6 on c==0 only)
    } s_scr;
    __shared__ __align__(16) uint32_t s_wtop[8][8];      //   256 B
    __shared__ __align__(16) uint32_t s_beam_sc[8];      //    32 B
    __shared__ __align__(16) uint64_t s_beam_q[8];       //    64 B
    __shared__ __align__(16) uint32_t s_prop_cost[16];   //    64 B
    __shared__ __align__(16) uint64_t s_prop_quad[16];   //   128 B
    __shared__ uint16_t s_qv[4], s_cp[4], s_cf[4];       //    24 B

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int gch  = grp * 32 + c;

    const uint8_t* dgrp = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t* sync_base = ws->topk + kPar32SyncOff;
    uint32_t* bar_cnt   = sync_base + grp * 64 + 0;
    uint32_t* bar_sense = sync_base + grp * 64 + 32;
    uint32_t* g_rem_m   = sync_base + 256 + grp * 32;
    uint16_t* g_winv    = reinterpret_cast<uint16_t*>(sync_base + 384 + grp * 32);
    uint64_t* g_win_q   = reinterpret_cast<uint64_t*>(sync_base + 512 + grp * 64);
    uint32_t* g_prop_c  = sync_base + 768 + grp * 512;
    uint64_t* g_prop_q  = reinterpret_cast<uint64_t*>(sync_base + 2816 + grp * 1024);
    uint32_t local_sense = 0u;

    reinterpret_cast<uint4*>(s_used)[tid] = make_uint4(0u, 0u, 0u, 0u);
    if constexpr (POT_NUM > 0) {
        reinterpret_cast<uint4*>(s_pot)[tid] =
            __ldg(reinterpret_cast<const uint4*>(ws->used_flags + size_t(grp) * 4096u) + tid);
    } else {
        reinterpret_cast<uint4*>(s_pot)[tid] = make_uint4(0u, 0u, 0u, 0u);
    }
    __syncthreads();
    if (tid < 32) s_used[tid] = 1u;
    if (tid == 0) {
        s_qv[0] = uint16_t(c);
        s_cf[0] = uint16_t(c);
        perm[size_t(grp) * 4096u + par32_perm_idx(c, 0, 0)] = uint16_t(c);
    }
    __syncthreads();

    const uint32_t base_v = uint32_t(tid) * 16u;
    auto pack2_u16 = [](uint32_t a, uint32_t b) -> uint32_t {
        return (a & 0xffffu) | (b << 16);
    };

    auto fill_s_base = [&](int stg, int p, uint32_t pot_m) {
        const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
        const uint4 p16 = (POT_NUM > 0 && pot_m > 0u)
            ? reinterpret_cast<const uint4*>(s_pot)[tid] : make_uint4(0u, 0u, 0u, 0u);
        uint4 out_lo, out_hi;
        auto pt_of = [&](uint32_t pw, uint32_t sh) -> uint32_t {
            if constexpr (POT_NUM > 0) {
                return (pot_m > 0u) ? ((pot_m * ((pw >> sh) & 0xffu)) >> 4) : 0u;
            } else {
                return 0u;
            }
        };
        if (stg == 0) {
            auto mk4_s0 = [&](uint32_t uw, uint32_t pw, uint32_t& lo_w, uint32_t& hi_w) {
                const uint32_t b0 = ((uw       & 0xffu) == 0u) ? pt_of(pw,  0u) : 0xffffu;
                const uint32_t b1 = (((uw>>8)  & 0xffu) == 0u) ? pt_of(pw,  8u) : 0xffffu;
                const uint32_t b2 = (((uw>>16) & 0xffu) == 0u) ? pt_of(pw, 16u) : 0xffffu;
                const uint32_t b3 = (((uw>>24) & 0xffu) == 0u) ? pt_of(pw, 24u) : 0xffffu;
                lo_w = pack2_u16(b0, b1); hi_w = pack2_u16(b2, b3);
            };
            mk4_s0(u16.x, p16.x, out_lo.x, out_lo.y); mk4_s0(u16.y, p16.y, out_lo.z, out_lo.w);
            mk4_s0(u16.z, p16.z, out_hi.x, out_hi.y); mk4_s0(u16.w, p16.w, out_hi.z, out_hi.w);
        } else if (stg == 1) {
            const uint4 v_pr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u) + tid);
            const uint4 v_pi = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[p]) * 4096u) + tid);
            auto mk4_s1 = [&](uint32_t uw, uint32_t pw, uint32_t prw, uint32_t piw, uint32_t& lo_w, uint32_t& hi_w) {
                const uint32_t b0 = ((uw       & 0xffu) == 0u) ? (pt_of(pw,  0u) + uint32_t(WR1)*(prw       & 0xffu) + uint32_t(WID)*(piw       & 0xffu)) : 0xffffu;
                const uint32_t b1 = (((uw>>8)  & 0xffu) == 0u) ? (pt_of(pw,  8u) + uint32_t(WR1)*((prw>>8)  & 0xffu) + uint32_t(WID)*((piw>>8)  & 0xffu)) : 0xffffu;
                const uint32_t b2 = (((uw>>16) & 0xffu) == 0u) ? (pt_of(pw, 16u) + uint32_t(WR1)*((prw>>16) & 0xffu) + uint32_t(WID)*((piw>>16) & 0xffu)) : 0xffffu;
                const uint32_t b3 = (((uw>>24) & 0xffu) == 0u) ? (pt_of(pw, 24u) + uint32_t(WR1)*((prw>>24) & 0xffu) + uint32_t(WID)*((piw>>24) & 0xffu)) : 0xffffu;
                lo_w = pack2_u16(b0, b1); hi_w = pack2_u16(b2, b3);
            };
            mk4_s1(u16.x, p16.x, v_pr.x, v_pi.x, out_lo.x, out_lo.y);
            mk4_s1(u16.y, p16.y, v_pr.y, v_pi.y, out_lo.z, out_lo.w);
            mk4_s1(u16.z, p16.z, v_pr.z, v_pi.z, out_hi.x, out_hi.y);
            mk4_s1(u16.w, p16.w, v_pr.w, v_pi.w, out_hi.z, out_hi.w);
        } else {
            const uint4 v_pr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u) + tid);
            const uint4 v_pi = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[p]) * 4096u) + tid);
            const uint4 v_nr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[(p + 1) & 3]) * 4096u) + tid);
            const uint4 v_ni = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[p]) * 4096u) + tid);
            auto mk4_s2 = [&](uint32_t uw, uint32_t prw, uint32_t piw, uint32_t nrw, uint32_t niw, uint32_t& lo_w, uint32_t& hi_w) {
                const uint32_t b0 = ((uw       & 0xffu) == 0u) ? (uint32_t(WR1)*((prw       & 0xffu)+(nrw       & 0xffu)) + uint32_t(WID)*((piw       & 0xffu)+(niw       & 0xffu))) : 0xffffu;
                const uint32_t b1 = (((uw>>8)  & 0xffu) == 0u) ? (uint32_t(WR1)*(((prw>>8)  & 0xffu)+((nrw>>8)  & 0xffu)) + uint32_t(WID)*(((piw>>8)  & 0xffu)+((niw>>8)  & 0xffu))) : 0xffffu;
                const uint32_t b2 = (((uw>>16) & 0xffu) == 0u) ? (uint32_t(WR1)*(((prw>>16) & 0xffu)+((nrw>>16) & 0xffu)) + uint32_t(WID)*(((piw>>16) & 0xffu)+((niw>>16) & 0xffu))) : 0xffffu;
                const uint32_t b3 = (((uw>>24) & 0xffu) == 0u) ? (uint32_t(WR1)*(((prw>>24) & 0xffu)+((nrw>>24) & 0xffu)) + uint32_t(WID)*(((piw>>24) & 0xffu)+((niw>>24) & 0xffu))) : 0xffffu;
                lo_w = pack2_u16(b0, b1); hi_w = pack2_u16(b2, b3);
            };
            mk4_s2(u16.x, v_pr.x, v_pi.x, v_nr.x, v_ni.x, out_lo.x, out_lo.y);
            mk4_s2(u16.y, v_pr.y, v_pi.y, v_nr.y, v_ni.y, out_lo.z, out_lo.w);
            mk4_s2(u16.z, v_pr.z, v_pi.z, v_nr.z, v_ni.z, out_hi.x, out_hi.y);
            mk4_s2(u16.w, v_pr.w, v_pi.w, v_nr.w, v_ni.w, out_hi.z, out_hi.w);
        }
        reinterpret_cast<uint4*>(s_scr.base.lo)[tid] = out_lo;
        reinterpret_cast<uint4*>(s_scr.base.hi)[tid] = out_hi;
        __syncthreads();
    };

    #pragma unroll 1
    for (int s = 0; s < 32; ++s) {
        const int stg = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int p0  = (s == 0) ? 1 : 0;
        const uint32_t pot_m = (POT_NUM > 0 && s < 31)
            ? ((uint32_t(31 - s) * uint32_t(POT_NUM)) >> 5) : 0u;

        // Step 1: Cooperative top-8 roots at p0
        {
            const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
            const uint4 p16 = (POT_NUM > 0 && pot_m > 0u)
                ? reinterpret_cast<const uint4*>(s_pot)[tid] : make_uint4(0u, 0u, 0u, 0u);
            const uint32_t u_all = u16.x & u16.y & u16.z & u16.w;
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
            if (u_all != 0x01010101u) {
                if (stg == 1) {
                    const uint4 v_pr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[3]) * 4096u) + tid);
                    const uint4 v_pi = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[0]) * 4096u) + tid);
                    auto sc4 = [&](uint32_t uw, uint32_t pw, uint32_t prw, uint32_t piw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                uint32_t cost = uint32_t(WR1)*((prw >> sh) & 0xffu) + uint32_t(WID)*((piw >> sh) & 0xffu);
                                if constexpr (POT_NUM > 0) {
                                    if (pot_m > 0u) cost += (pot_m * ((pw >> sh) & 0xffu)) >> 4;
                                }
                                par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    sc4(u16.x, p16.x, v_pr.x, v_pi.x, base_v + 0u);
                    sc4(u16.y, p16.y, v_pr.y, v_pi.y, base_v + 4u);
                    sc4(u16.z, p16.z, v_pr.z, v_pi.z, base_v + 8u);
                    sc4(u16.w, p16.w, v_pr.w, v_pi.w, base_v + 12u);
                } else if (stg == 0) {
                    const uint4 v_in = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(c) * 4096u) + tid);
                    auto sc4 = [&](uint32_t uw, uint32_t pw, uint32_t inw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                uint32_t cost = uint32_t(W01) * ((inw >> sh) & 0xffu);
                                if constexpr (POT_NUM > 0) {
                                    if (pot_m > 0u) cost += (pot_m * ((pw >> sh) & 0xffu)) >> 4;
                                }
                                par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    sc4(u16.x, p16.x, v_in.x, base_v + 0u);
                    sc4(u16.y, p16.y, v_in.y, base_v + 4u);
                    sc4(u16.z, p16.z, v_in.z, base_v + 8u);
                    sc4(u16.w, p16.w, v_in.w, base_v + 12u);
                } else {
                    const uint4 v_pr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[3]) * 4096u) + tid);
                    const uint4 v_pi = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[0]) * 4096u) + tid);
                    const uint4 v_nr = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[1]) * 4096u) + tid);
                    const uint4 v_ni = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[0]) * 4096u) + tid);
                    auto sc4 = [&](uint32_t uw, uint32_t prw, uint32_t piw, uint32_t nrw, uint32_t niw, uint32_t bv) {
                        if (uw == 0x01010101u) return;
                        #pragma unroll
                        for (int b = 0; b < 4; ++b) {
                            const uint32_t sh = b * 8;
                            if (((uw >> sh) & 0xffu) == 0u) {
                                const uint32_t cost = uint32_t(WR1)*(((prw >> sh) & 0xffu) + ((nrw >> sh) & 0xffu))
                                                    + uint32_t(WID)*(((piw >> sh) & 0xffu) + ((niw >> sh) & 0xffu));
                                par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                            }
                        }
                    };
                    sc4(u16.x, v_pr.x, v_pi.x, v_nr.x, v_ni.x, base_v + 0u);
                    sc4(u16.y, v_pr.y, v_pi.y, v_nr.y, v_ni.y, base_v + 4u);
                    sc4(u16.z, v_pr.z, v_pi.z, v_nr.z, v_ni.z, base_v + 8u);
                    sc4(u16.w, v_pr.w, v_pi.w, v_nr.w, v_ni.w, base_v + 12u);
                }
            }
            #pragma unroll
            for (int k = 0; k < 8; ++k) {
                const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) s_wtop[warp][k] = wm;
                if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
            }
            __syncthreads();
            if (warp == 0) {
                int wptr = 0;
                uint32_t cur = (lane < 8) ? s_wtop[lane][0] : 0xffffffffu;
                #pragma unroll
                for (int k = 0; k < 8; ++k) {
                    const uint32_t bm = __reduce_min_sync(0xffffffffu, cur);
                    if (lane == 0) {
                        if (bm != 0xffffffffu) {
                            s_beam_sc[k] = bm >> 12;
                            const uint16_t rv = uint16_t(bm & 4095u);
                            s_beam_q[k] = (s == 0) ? par32_pack_quad(uint16_t(c), rv, 0u, 0u)
                                                   : par32_pack_quad(rv, 0u, 0u, 0u);
                        } else {
                            s_beam_sc[k] = 0xffffffffu;
                            s_beam_q[k]  = 0ull;
                        }
                    }
                    if (bm != 0xffffffffu && lane < 8 && cur == bm) {
                        ++wptr;
                        cur = (wptr < 8) ? s_wtop[lane][wptr] : 0xffffffffu;
                    }
                }
            }
            __syncthreads();
        }

        // Step 2: 8-Warp Cooperative Pooled Beam (1 row/warp/stage — ZERO eval4_w2!)
        #pragma unroll 1
        for (int p = p0 + 1; p < 4; ++p) {
            fill_s_base(stg, p, pot_m);

            const uint32_t b_sc = s_beam_sc[warp];
            const uint64_t b_q  = s_beam_q[warp];
            uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;

            if (b_sc != 0xffffffffu) {
                const uint32_t w_in = (p == 1) ? uint32_t(W01) : ((p == 2) ? uint32_t(W12) : uint32_t(W23));
                const uint32_t dv0  = uint32_t(b_q & 0xffffu);
                const uint32_t dv1  = (p >= 2) ? uint32_t((b_q >> 16) & 0xffffu) : 4096u;
                const uint32_t dv2  = (p >= 3) ? uint32_t((b_q >> 32) & 0xffffu) : 4096u;
                const uint32_t prev = (p == 1) ? dv0 : ((p == 2) ? dv1 : dv2);
                const uint4* din4 = reinterpret_cast<const uint4*>(dgrp + size_t(prev) * 4096u);

                auto eval4_w1 = [&](uint32_t b_lo, uint32_t b_hi, uint32_t inw, uint32_t bv) {
                    if ((b_lo & b_hi) == 0xffffffffu) return;
                    #pragma unroll
                    for (int k = 0; k < 4; ++k) {
                        const uint32_t base = ((k < 2) ? (b_lo >> (k * 16)) : (b_hi >> ((k - 2) * 16))) & 0xffffu;
                        const uint32_t v = bv + uint32_t(k);
                        if (base != 0xffffu && v != dv0 && v != dv1 && v != dv2) {
                            const uint32_t key = ((b_sc + base + w_in * ((inw >> (k * 8)) & 0xffu)) << 12) | v;
                            if (p < 3) {
                                par32_ins_top4(key, r0, r1, r2, r3);
                            } else if (key < r1) {
                                if (key < r0) { r1 = r0; r0 = key; }
                                else          { r1 = key; }
                            }
                        }
                    }
                };

                #pragma unroll 2
                for (int ch = 0; ch < 8; ++ch) {
                    const int idx = ch * 32 + lane;
                    const uint4 blo = reinterpret_cast<const uint4*>(s_scr.base.lo)[idx];
                    const uint4 bhi = reinterpret_cast<const uint4*>(s_scr.base.hi)[idx];
                    if ((blo.x & blo.y & blo.z & blo.w & bhi.x & bhi.y & bhi.z & bhi.w) == 0xffffffffu) continue;
                    const uint4 inv = __ldg(din4 + idx);
                    const uint32_t bv0 = uint32_t(idx) * 16u;
                    eval4_w1(blo.x, blo.y, inv.x, bv0 + 0u);
                    eval4_w1(blo.z, blo.w, inv.y, bv0 + 4u);
                    eval4_w1(bhi.x, bhi.y, inv.z, bv0 + 8u);
                    eval4_w1(bhi.z, bhi.w, inv.w, bv0 + 12u);
                }
            }

            if (p < 3) {
                #pragma unroll
                for (int k = 0; k < 4; ++k) {
                    const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
                    if (lane == 0) s_wtop[warp][k] = wm;
                    if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
                }
                __syncthreads();
                if (warp == 0) {
                    int wptr = 0;
                    uint32_t cur = (lane < 8) ? s_wtop[lane][0] : 0xffffffffu;
                    uint32_t seen_v = 0xffffffffu;
                    uint32_t my_sc = 0xffffffffu;
                    uint64_t my_q  = 0ull;
                    int out = 0;
                    #pragma unroll 1
                    for (int step = 0; step < 32 && out < 8; ++step) {
                        const uint32_t key = (cur != 0xffffffffu) ? (((cur >> 12) << 3) | uint32_t(lane)) : 0xffffffffu;
                        const uint32_t wm = __reduce_min_sync(0xffffffffu, key);
                        if (wm == 0xffffffffu) break;
                        const int ww = int(wm & 7u);
                        const uint32_t win_e = __shfl_sync(0xffffffffu, cur, ww);
                        const uint32_t vv = win_e & 4095u;
                        if (lane == ww) {
                            ++wptr;
                            cur = (wptr < 4) ? s_wtop[lane][wptr] : 0xffffffffu;
                        }
                        if (!__any_sync(0xffffffffu, seen_v == vv)) {
                            if (lane == out) {
                                seen_v = vv;
                                my_sc = win_e >> 12;
                                const uint64_t pq = s_beam_q[ww];
                                my_q = (p == 1) ? ((pq & 0xffffull) | (uint64_t(vv) << 16))
                                                : ((pq & 0xffffffffull) | (uint64_t(vv) << 32));
                            }
                            ++out;
                        }
                    }
                    __syncwarp();
                    if (lane < 8) {
                        s_beam_sc[lane] = my_sc;
                        s_beam_q[lane]  = my_q;
                    }
                }
                __syncthreads();
            } else {
                const uint32_t m0 = __reduce_min_sync(0xffffffffu, r0);
                if (m0 != 0xffffffffu && r0 == m0) r0 = r1;
                const uint32_t m1 = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) {
                    if (m0 != 0xffffffffu) {
                        s_prop_cost[warp * 2 + 0] = m0 >> 12;
                        s_prop_quad[warp * 2 + 0] = (b_q & 0xffffffffffffull) | (uint64_t(m0 & 4095u) << 48);
                    } else { s_prop_cost[warp * 2 + 0] = 0xffffffffu; s_prop_quad[warp * 2 + 0] = 0ull; }
                    if (m1 != 0xffffffffu) {
                        s_prop_cost[warp * 2 + 1] = m1 >> 12;
                        s_prop_quad[warp * 2 + 1] = (b_q & 0xffffffffffffull) | (uint64_t(m1 & 4095u) << 48);
                    } else { s_prop_cost[warp * 2 + 1] = 0xffffffffu; s_prop_quad[warp * 2 + 1] = 0ull; }
                }
                __syncthreads();
            }
        }

        // Step 3: Warp 0 sorts 16 proposals and publishes to global workspace
        if (warp == 0) {
            uint32_t pk = (lane < 16) ? s_prop_cost[lane] : 0xffffffffu;
            uint64_t pq = (lane < 16) ? s_prop_quad[lane] : 0ull;
            par32_warp_sort16(pk, pq, lane);
            if (lane < 16) {
                par32_st_gpu_u32(g_prop_c + c * 16 + lane, pk);
                par32_st_gpu_u64(g_prop_q + c * 16 + lane, pq);
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 4: CTA 0 arbiter (reuses s_scr.arb)
        if (c == 0) {
            #pragma unroll
            for (int t2 = 0; t2 < 2; ++t2) {
                const int i = tid + t2 * 256;
                s_scr.arb.cost[i & 15][i >> 4] = par32_ld_gpu_u32(g_prop_c + i);
                s_scr.arb.quad[i & 15][i >> 4] = par32_ld_gpu_u64(g_prop_q + i);
            }
            __syncthreads();
            if (tid < 32) {
                int ptr = 0; bool done = false; uint64_t win_q = 0ull;
                #pragma unroll 1
                for (int it = 0; it < 32; ++it) {
                    if (!done) {
                        while (ptr < 16) {
                            const uint32_t pc = s_scr.arb.cost[ptr][lane];
                            if (pc == 0xffffffffu) break;
                            const uint64_t pq = s_scr.arb.quad[ptr][lane];
                            const bool busy = (p0 == 0 && s_used[uint16_t(pq & 0xffffu)]) ||
                                              s_used[uint16_t((pq >> 16) & 0xffffu)] ||
                                              s_used[uint16_t((pq >> 32) & 0xffffu)] ||
                                              s_used[uint16_t((pq >> 48) & 0xffffu)];
                            if (!busy) break;
                            ++ptr;
                        }
                    }
                    uint32_t key = 0xffffffffu;
                    if (!done && ptr < 16) {
                        const uint32_t pc = s_scr.arb.cost[ptr][lane];
                        if (pc != 0xffffffffu) key = (pc << 5) | uint32_t(lane);
                    }
                    const uint32_t w = __reduce_min_sync(0xffffffffu, key);
                    if (w == 0xffffffffu) break;
                    if (lane == int(w & 31u)) {
                        win_q = s_scr.arb.quad[ptr][lane];
                        if (p0 == 0) s_used[uint16_t(win_q & 0xffffu)] = 1u;
                        s_used[uint16_t((win_q >> 16) & 0xffffu)] = 1u;
                        s_used[uint16_t((win_q >> 32) & 0xffffu)] = 1u;
                        s_used[uint16_t((win_q >> 48) & 0xffffu)] = 1u;
                        done = true;
                    }
                    __syncwarp();
                }
                const uint32_t rem_mask = __ballot_sync(0xffffffffu, !done);
                if (lane == 0) par32_st_gpu_u32(g_rem_m, rem_mask);
                if (done) {
                    par32_st_gpu_u64(g_win_q + lane, win_q);
                    if (p0 == 0) perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, 0)] = uint16_t(win_q & 0xffffu);
                    perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, 1)] = uint16_t((win_q >> 16) & 0xffffu);
                    perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, 2)] = uint16_t((win_q >> 32) & 0xffffu);
                    perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, 3)] = uint16_t((win_q >> 48) & 0xffffu);
                }
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 5: Broadcast committed quads
        const uint32_t rem_mask = par32_ld_gpu_u32(g_rem_m);
        if (tid < 32 && (((rem_mask >> tid) & 1u) == 0u)) {
            const uint64_t wq = par32_ld_gpu_u64(g_win_q + tid);
            const uint16_t v0 = uint16_t(wq & 0xffffu), v1 = uint16_t((wq >> 16) & 0xffffu);
            const uint16_t v2 = uint16_t((wq >> 32) & 0xffffu), v3 = uint16_t((wq >> 48) & 0xffffu);
            if (p0 == 0) s_used[v0] = 1u;
            s_used[v1] = 1u; s_used[v2] = 1u; s_used[v3] = 1u;
            if (tid == c) {
                s_cp[0] = v0; s_cp[1] = v1; s_cp[2] = v2; s_cp[3] = v3;
                if (s == 0) { s_cf[0] = v0; s_cf[1] = v1; s_cf[2] = v2; s_cf[3] = v3; }
            }
        }
        __syncthreads();

        // Step 6: Vectorized uint4 rare rescue (~6.0/32 steps) + 100% guaranteed bijection!
        if (rem_mask != 0u) {
            const bool my_res = ((rem_mask >> c) & 1u) != 0u;
            #pragma unroll 1
            for (int p = p0; p < 4; ++p) {
                if (my_res) {
                    const uint32_t w_in = (p == 1) ? uint32_t(W01) : ((p == 2) ? uint32_t(W12) : ((p == 3) ? uint32_t(W23) : 0u));
                    const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
                    const uint4 p16 = (POT_NUM > 0 && pot_m > 0u)
                        ? reinterpret_cast<const uint4*>(s_pot)[tid] : make_uint4(0u, 0u, 0u, 0u);
                    const uint32_t u_all = u16.x & u16.y & u16.z & u16.w;
                    uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
                    if (u_all != 0x01010101u) {
                        const uint4 v_pr = (stg > 0) ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[(p + 3) & 3]) * 4096u) + tid) : make_uint4(0u,0u,0u,0u);
                        const uint4 v_pi = (stg > 0) ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cp[p]) * 4096u) + tid) : make_uint4(0u,0u,0u,0u);
                        const uint4 v_in = (p > 0)   ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_qv[p - 1]) * 4096u) + tid) : make_uint4(0u,0u,0u,0u);
                        const uint4 v_nr = (stg == 2) ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[(p + 1) & 3]) * 4096u) + tid) : make_uint4(0u,0u,0u,0u);
                        const uint4 v_ni = (stg == 2) ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(s_cf[p]) * 4096u) + tid) : make_uint4(0u,0u,0u,0u);
                        auto sc4_r = [&](uint32_t uw, uint32_t pw, uint32_t prw, uint32_t piw, uint32_t inw, uint32_t nrw, uint32_t niw, uint32_t bv) {
                            if (uw == 0x01010101u) return;
                            #pragma unroll
                            for (int b = 0; b < 4; ++b) {
                                const uint32_t sh = b * 8;
                                if (((uw >> sh) & 0xffu) == 0u) {
                                    uint32_t cost = uint32_t(WR1)*(((prw >> sh) & 0xffu) + ((nrw >> sh) & 0xffu))
                                                  + uint32_t(WID)*(((piw >> sh) & 0xffu) + ((niw >> sh) & 0xffu))
                                                  + w_in * ((inw >> sh) & 0xffu);
                                    if constexpr (POT_NUM > 0) {
                                        if (pot_m > 0u) cost += (pot_m * ((pw >> sh) & 0xffu)) >> 4;
                                    }
                                    par32_ins_top4((cost << 12) | (bv + uint32_t(b)), r0, r1, r2, r3);
                                }
                            }
                        };
                        sc4_r(u16.x, p16.x, v_pr.x, v_pi.x, v_in.x, v_nr.x, v_ni.x, base_v + 0u);
                        sc4_r(u16.y, p16.y, v_pr.y, v_pi.y, v_in.y, v_nr.y, v_ni.y, base_v + 4u);
                        sc4_r(u16.z, p16.z, v_pr.z, v_pi.z, v_in.z, v_nr.z, v_ni.z, base_v + 8u);
                        sc4_r(u16.w, p16.w, v_pr.w, v_pi.w, v_in.w, v_nr.w, v_ni.w, base_v + 12u);
                    }
                    #pragma unroll
                    for (int k = 0; k < 8; ++k) {
                        const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
                        if (lane == 0) s_wtop[warp][k] = wm;
                        if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
                    }
                    __syncthreads();
                    if (warp == 0) {
                        int wptr = 0;
                        uint32_t cur = (lane < 8) ? s_wtop[lane][0] : 0xffffffffu;
                        #pragma unroll
                        for (int k = 0; k < 8; ++k) {
                            const uint32_t bm = __reduce_min_sync(0xffffffffu, cur);
                            if (lane == 0) s_beam_sc[k] = bm;
                            if (bm != 0xffffffffu && lane < 8 && cur == bm) { ++wptr; cur = (wptr < 8) ? s_wtop[lane][wptr] : 0xffffffffu; }
                        }
                        if (lane == 0) {
                            uint4* out4 = reinterpret_cast<uint4*>(ws->cands + gch * 8);
                            par32_st_gpu_u4(out4 + 0, make_uint4(s_beam_sc[0], s_beam_sc[1], s_beam_sc[2], s_beam_sc[3]));
                            par32_st_gpu_u4(out4 + 1, make_uint4(s_beam_sc[4], s_beam_sc[5], s_beam_sc[6], s_beam_sc[7]));
                        }
                    }
                }
                par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
                if (c == 0) {
                    s_scr.arb.cost[tid & 7][tid >> 3] = par32_ld_gpu_u32(ws->cands + grp * 256 + tid);
                    __syncthreads();
                    if (tid < 32) {
                        int ptr = 0; bool done = (((rem_mask >> lane) & 1u) == 0u); int win_v = -1;
                        #pragma unroll 1
                        for (int it = 0; it < 32; ++it) {
                            if (!done) {
                                while (ptr < 8) {
                                    const uint32_t e = s_scr.arb.cost[ptr][lane];
                                    if (e == 0xffffffffu || !s_used[e & 4095u]) break;
                                    ++ptr;
                                }
                            }
                            uint32_t key = 0xffffffffu;
                            if (!done && ptr < 8) {
                                const uint32_t e = s_scr.arb.cost[ptr][lane];
                                if (e != 0xffffffffu) key = ((e >> 12) << 5) | uint32_t(lane);
                            }
                            const uint32_t w = __reduce_min_sync(0xffffffffu, key);
                            if (w == 0xffffffffu) break;
                            if (lane == int(w & 31u)) {
                                win_v = int(s_scr.arb.cost[ptr][lane] & 4095u);
                                s_used[win_v] = 1u; done = true;
                            }
                            __syncwarp();
                        }
                        #pragma unroll 1
                        for (int it = 0; it < 32; ++it) {
                            const unsigned mask = __ballot_sync(0xffffffffu, !done);
                            if (!mask) break;
                            const int wc = __ffs(int(mask)) - 1;
                            if (lane == wc) {
                                #pragma unroll 1
                                for (int v = 0; v < 4096; ++v) if (!s_used[v]) { win_v = v; s_used[v] = 1u; done = true; break; }
                            }
                            __syncwarp();
                        }
                        if ((rem_mask >> lane) & 1u) {
                            par32_st_gpu_u16(g_winv + lane, uint16_t(win_v));
                            perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, p)] = uint16_t(win_v);
                        }
                    }
                }
                par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
                if (tid < 32 && ((rem_mask >> tid) & 1u)) {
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
}

template<int W01 = 31, int W12 = 22, int W23 = 29, int WR1 = 30, int WID = 7, int POT_NUM = 64>
inline bool query_par32_qb8_pot_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, par32_qb8_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM>, 256, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int W01 = 31, int W12 = 22, int W23 = 29, int WR1 = 30, int WID = 7, int POT_NUM = 64, int N_LAYERS = 4, int WAVES = 1>
inline void launch_par32_qb8_pot(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                                 bool all4_ok, bool two_ok, cudaStream_t st) {
    if constexpr (POT_NUM > 0) {
        soft_pot_scan_kernel<<<dim3(4096 / 8, N_LAYERS), 256, 0, st>>>(dist_u8, ws->used_flags);
    }
    cudaMemsetAsync(ws->topk + kPar32SyncOff, 0, size_t(N_LAYERS) * 64u * sizeof(uint32_t), st);
    if (WAVES == 1 && all4_ok) {
        par32_qb8_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM><<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (N_LAYERS == 4 && two_ok) {
        // Run layers (2,3) first while warmest in L2 from BMMA, then (0,1).
        par32_qb8_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM><<<dim3(32, 2), 256, 0, st>>>(dist_u8, ws, perm, 2);
        par32_qb8_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM><<<dim3(32, 2), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            par32_qb8_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM><<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

// ============================================================================
// Wave #45: Sparse Top-K Continuous Beam Search (Sparse DynCB-128 / DynCB-64)
// Ported from the Wave 45 Neon solver. 16 CTAs use BW 128 and 8 use BW 64.
// Zero CCTL.IVALL in all 4,064 inner beam steps via TMA cp.async.bulk +
// double-buffered mbarrier with explicit peer releases + per-CTA 8-beam DSM pull.
// ============================================================================

__device__ __forceinline__ uint32_t dyncb_warp_bitonic_sort32(uint32_t v, int lane) {
    #pragma unroll
    for (int k = 2; k <= 32; k <<= 1) {
        const bool asc = ((lane & k) == 0);
        #pragma unroll
        for (int j = k >> 1; j > 0; j >>= 1) {
            const uint32_t o = __shfl_xor_sync(0xffffffffu, v, j);
            const bool hi = ((lane & j) != 0);
            const bool take_max = (hi == asc);
            v = take_max ? (v > o ? v : o) : (v < o ? v : o);
        }
    }
    return v;
}

__device__ __forceinline__ uint32_t dyncb_warp_bitonic_clean32(uint32_t v, int lane) {
    #pragma unroll
    for (int j = 16; j > 0; j >>= 1) {
        const uint32_t o = __shfl_xor_sync(0xffffffffu, v, j);
        const bool hi = ((lane & j) != 0);
        v = hi ? (v > o ? v : o) : (v < o ? v : o);
    }
    return v;
}

// Exact 1-warp top-32 smallest ((d << 12) | col) extractor over 4096 columns of row r.
// If used_smem != nullptr, skips vertices with used_smem[col] != 0.
template <bool CHECK_USED>
__device__ __forceinline__ void dyncb_extract_row_topk32(
    const uint8_t* __restrict__ row_d,
    const uint8_t* __restrict__ used_smem,
    int r,
    int lane,
    uint32_t* __restrict__ dst_row) {
    uint32_t best = 0xffffffffu;
    uint32_t max_in_top = 0xffffffffu;
    const uint4* row4 = reinterpret_cast<const uint4*>(row_d);
    #pragma unroll 1
    for (int blk = 0; blk < 8; ++blk) {
        const uint4 v4 = row4[blk * 32 + lane];
        const int base_col = (blk * 32 + lane) * 16;
        #pragma unroll 1
        for (int q = 0; q < 4; ++q) {
            const uint32_t word = (q == 0) ? v4.x : ((q == 1) ? v4.y : ((q == 2) ? v4.z : v4.w));
            const int c0 = base_col + q * 4;
            #pragma unroll 1
            for (int b = 0; b < 4; ++b) {
                const int col = c0 + b;
                const uint32_t d = (word >> (b * 8)) & 255u;
                bool skip = (col == r);
                if constexpr (CHECK_USED) {
                    if (!skip && used_smem[col] != 0u) skip = true;
                }
                const uint32_t cand = skip ? 0xffffffffu : ((d << 12) | uint32_t(col));
                if (__ballot_sync(0xffffffffu, cand < max_in_top) != 0u) {
                    const uint32_t sc = dyncb_warp_bitonic_sort32(cand, lane);
                    const uint32_t rev = __shfl_sync(0xffffffffu, sc, 31 - lane);
                    if (rev < best) best = rev;
                    best = dyncb_warp_bitonic_clean32(best, lane);
                    max_in_top = __shfl_sync(0xffffffffu, best, 31);
                }
            }
        }
    }
    dst_row[lane] = best;
}

// Initial full-device coalesced Top-32 extraction for all N_LAYERS.
__global__ void __launch_bounds__(256)
topk32_extract_kernel(const uint8_t* __restrict__ dist_u8,
                      uint32_t* __restrict__ topk_out) {
    const int grp  = int(blockIdx.y);
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int r    = int(blockIdx.x) * 8 + warp;
    if (r >= 4096) return;
    const uint8_t* row_d = dist_u8 + (size_t(grp) * 4096u + size_t(r)) * 4096u;
    uint32_t* dst_row = topk_out + (size_t(grp) * 4096u + size_t(r)) * 32u;
    dyncb_extract_row_topk32<false>(row_d, nullptr, r, lane, dst_row);
}

__device__ __forceinline__ uint32_t dyncb_pack32(int32_t cv, uint32_t v) {
    int32_t sh = cv + 262144;
    if (sh < 0) sh = 0;
    if (sh > 1048574) sh = 1048574;
    return (uint32_t(sh) << 12) | v;
}

__device__ __forceinline__ void dyncb_wait_shared(uint32_t mbar_addr, uint32_t phase) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
    uint32_t ok = 0u;
    while (!ok) {
        asm volatile(
            "{ .reg .pred p; "
            "mbarrier.try_wait.parity.relaxed.cluster.shared::cta.b64 p, [%1], %2; "
            "selp.u32 %0, 1, 0, p; }"
            : "=r"(ok) : "r"(mbar_addr), "r"(phase) : "memory");
    }
    // Pair the successful cluster observation with a shared-only acquire.
    // A copy's implicit complete_tx alone does not publish other DSM state.
    asm volatile("fence.acquire.sync_restrict::shared::cluster.cluster;" ::: "memory");
#else
    (void)mbar_addr; (void)phase;
#endif
}

template <int LEN>
__device__ __forceinline__ void dyncb_bitonic_clean_asc_warp(uint64_t* arr, int lane) {
    static_assert(LEN == 64 || LEN == 128);
    constexpr int kPairsPerLane = LEN / 64;
    #pragma unroll 1
    for (int j = LEN >> 1; j > 0; j >>= 1) {
        #pragma unroll
        for (int p = 0; p < kPairsPerLane; ++p) {
            const int idx = lane + p * 32;
            const int blk = idx / j;
            const int inb = idx & (j - 1);
            const int i0  = blk * (2 * j) + inb;
            const int i1  = i0 + j;
            const uint64_t a = arr[i0];
            const uint64_t x = arr[i1];
            if (a > x) { arr[i0] = x; arr[i1] = a; }
        }
        __syncwarp();
    }
}

__device__ __forceinline__ void dyncb_sort64_warp(uint64_t* arr, int lane) {
    #pragma unroll 1
    for (int k = 2; k <= 64; k <<= 1) {
        #pragma unroll 1
        for (int j = k >> 1; j > 0; j >>= 1) {
            const int blk = lane / j;
            const int inb = lane & (j - 1);
            const int i0  = blk * (2 * j) + inb;
            const int i1  = i0 + j;
            const bool asc = ((i0 & k) == 0);
            const uint64_t a = arr[i0];
            const uint64_t b = arr[i1];
            if ((a > b) == asc) { arr[i0] = b; arr[i1] = a; }
            __syncwarp();
        }
    }
}

template <int N_CTA, int W30 = 3, int POT_MUL = 64>
__global__ void __launch_bounds__(256, 1) __cluster_dims__(N_CTA, 1, 1)
sparse_dyncb_cluster_kernel(const uint8_t* __restrict__ dist_u8,
                            Workspace* __restrict__ ws,
                            uint16_t* __restrict__ perm_out,
                            int layer_offset) {
    static_assert(N_CTA == 8 || N_CTA == 16);
    constexpr int BW = N_CTA * 8;        // 128 for N_CTA=16, 64 for N_CTA=8
    constexpr int kT = 8;                // per-beam top-T candidates -> 64/CTA
    constexpr int kGatherBytes = (N_CTA - 1) * 64 * sizeof(uint64_t); // peers 1..N_CTA-1 only (CTA 0 local copy!)
    constexpr int kBcastBytes  = BW * sizeof(uint64_t);         // 1024 B (16) or  512 B (8)
    constexpr int kCommitBytes = 128 * sizeof(uint16_t);        //  256 B
    constexpr uint32_t kRefMask = (1u << 14) | (1u << 24) | (1u << 28);

    struct alignas(16) DyncbSmem {
        alignas(16) uint64_t mbar_gather[2];
        alignas(16) uint64_t mbar_bcast[2];
        alignas(16) uint64_t send_buf[64];
        alignas(16) uint64_t gather_buf[N_CTA * 64];
        alignas(16) uint64_t bcast_buf[BW];
        alignas(16) uint32_t bmask[2][8][128];  // 8 KiB: per-CTA 8 local beams, ping-pong
        alignas(16) uint16_t ring8[2][8][8];    // 256 B: last 2 quads per local beam
        alignas(16) uint16_t first4[2][8][4];   // 128 B: quad s=0 per local beam
        alignas(16) int32_t  beam_sc[BW];       // 512 B / 256 B
        alignas(16) uint16_t commit_chain[128]; // 256 B
        alignas(16) uint16_t alive[4096];       // 8 KiB
        alignas(16) int16_t  pot[4096];         // 8 KiB
        alignas(16) uint8_t  used[4096];        // 4 KiB
        alignas(16) uint32_t warp_cnt[8];       //  32 B
        alignas(16) uint32_t n_alive;           //   4 B
    };
    __shared__ DyncbSmem sm;

    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int grp  = layer_offset + int(blockIdx.y);

#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
    uint32_t cta_rank = 0u;
    asm("mov.u32 %0, %%cluster_ctarank;" : "=r"(cta_rank));
#else
    const uint32_t cta_rank = uint32_t(blockIdx.x % N_CTA);
#endif
    const int b_local = int(cta_rank) * 8 + warp;

    const uint8_t*  dist_g = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t*       topk_g = ws->topk + size_t(grp) * 4096u * 32u;
    // Reuse ws->comp_nb (1 MiB) as per-layer parent-pointer tree: 4 x 128 x 128 x 4 B = 256 KiB!
    uint32_t*       tree_g = ws->comp_nb + size_t(grp) * 128u * 128u;
    uint16_t*       perm_g = perm_out + size_t(grp) * 4096u;

    // Zero s_used (16 B per thread -> 256 * 16 = 4096 B)
    reinterpret_cast<uint4*>(sm.used)[tid] = make_uint4(0u, 0u, 0u, 0u);

    // DSM copies move whole vectors, including initially unused tail entries.
    if (tid < 8) {
        *reinterpret_cast<uint4*>(sm.ring8[0][tid]) = make_uint4(0,0,0,0);
        *reinterpret_cast<uint2*>(sm.first4[0][tid]) = make_uint2(0,0);
    }
    const uint32_t mg_loc0 = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.mbar_gather[0]));
    const uint32_t mg_loc1 = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.mbar_gather[1]));
    const uint32_t mb_loc0 = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.mbar_bcast[0]));
    const uint32_t mb_loc1 = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.mbar_bcast[1]));
    const uint32_t sbuf_loc   = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.send_buf[0]));
    const uint32_t bbuf_loc   = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.bcast_buf[0]));
    const uint32_t cbuf_loc   = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.commit_chain[0]));
    const uint32_t bmask0_loc = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.bmask[0][0][0]));
    const uint32_t bmask1_loc = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.bmask[1][0][0]));
    const uint32_t ring0_loc  = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ring8[0][0][0]));
    const uint32_t ring1_loc  = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.ring8[1][0][0]));
    const uint32_t first0_loc = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.first4[0][0][0]));
    const uint32_t first1_loc = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.first4[1][0][0]));

    uint32_t mg_cta0_0 = 0u, mg_cta0_1 = 0u, gbuf_cta0 = 0u;
    uint32_t peer_bbuf = 0u, peer_cbuf = 0u, peer_mb0 = 0u, peer_mb1 = 0u;
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
    if (tid == 0) {
        asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(mg_loc0), "r"(N_CTA) : "memory");
        asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(mg_loc1), "r"(N_CTA) : "memory");
        asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(mb_loc0), "r"(2) : "memory");
        asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(mb_loc1), "r"(2) : "memory");
        if (cta_rank == 0u) {
            // Pre-arm gather slot 0 for step 0 before initial cluster barrier!
            asm volatile("mbarrier.arrive.expect_tx.relaxed.cta.shared::cta.b64 _, [%0], %1;"
                         :: "r"(mg_loc0), "r"(kGatherBytes) : "memory");
        }
    }
    __syncthreads();
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive.relaxed.aligned;" ::: "memory");
    asm volatile("barrier.cluster.wait.acquire.aligned;" ::: "memory");

    asm("mapa.shared::cluster.u32 %0, %1, 0;" : "=r"(mg_cta0_0) : "r"(mg_loc0));
    asm("mapa.shared::cluster.u32 %0, %1, 0;" : "=r"(mg_cta0_1) : "r"(mg_loc1));
    const uint32_t gbuf_my_loc = static_cast<uint32_t>(__cvta_generic_to_shared(&sm.gather_buf[cta_rank * 64u]));
    asm("mapa.shared::cluster.u32 %0, %1, 0;" : "=r"(gbuf_cta0) : "r"(gbuf_my_loc));

    // Pre-map peer broadcast destinations & mbarriers for CTA 0's threads 1..N_CTA-1
    if (cta_rank == 0u && tid > 0 && tid < N_CTA) {
        asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_bbuf) : "r"(bbuf_loc), "r"(tid));
        asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_cbuf) : "r"(cbuf_loc), "r"(tid));
        asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_mb0)  : "r"(mb_loc0),  "r"(tid));
        asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_mb1)  : "r"(mb_loc1),  "r"(tid));
    }
#endif

    // Monotonic exchange counter across ALL chains and steps (step 0 = t=0 seed, 1..127 = beam steps)
    uint32_t exch = 0u;

    // Helper lambda: gather 64 sorted uint64_t per CTA -> CTA 0 merges top-BW -> broadcast!
    // Each barrier counts the local expect_tx arrival and one explicit
    // release per remote sender, in addition to the transferred byte count.
    auto gather_and_merge = [&](uint32_t ex_id, uint32_t next_bcast_bytes) {
        const uint32_t slot  = ex_id & 1u;
        const uint32_t phase = (ex_id >> 1) & 1u;
        const uint32_t cur_mg     = slot ? mg_loc1 : mg_loc0;
        const uint32_t nxt_mg     = slot ? mg_loc0 : mg_loc1;
        const uint32_t cur_mb     = slot ? mb_loc1 : mb_loc0;
        const uint32_t cur_mg_c0  = slot ? mg_cta0_1 : mg_cta0_0;
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
        // Eight warp leaders wrote disjoint eight-entry runs. Warp 0
        // immediately reads all 64 entries, so join BEFORE its first LDS.
        __syncthreads();
        if (tid < 32) dyncb_sort64_warp(sm.send_buf, lane);
        __syncthreads();
        if (cta_rank == 0u) {
            if (tid < 32) {
                reinterpret_cast<uint4*>(sm.gather_buf)[tid] = reinterpret_cast<const uint4*>(sm.send_buf)[tid];
            }
            if (tid == 0) {
                dyncb_wait_shared(cur_mg, phase);
            }
            __syncthreads();
        } else if (tid == 0) {
            if (next_bcast_bytes > 0u) {
                // Pre-arm our local bcast mbarrier BEFORE sending gather!
                asm volatile("mbarrier.arrive.expect_tx.relaxed.cta.shared::cta.b64 _, [%0], %1;"
                             :: "r"(cur_mb), "r"(next_bcast_bytes) : "memory");
            }
            // Ensure local SMEM writes (send_buf + prior bmask/ring8/first4) are cluster-visible before TMA gather!
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                         :: "r"(cur_mg_c0) : "memory");
            asm volatile("cp.async.bulk.shared::cluster.shared::cta.mbarrier::complete_tx::bytes [%0], [%1], %2, [%3];"
                         :: "r"(gbuf_cta0), "r"(sbuf_loc), "r"(512), "r"(cur_mg_c0) : "memory");
        }
        if (cta_rank == 0u) {
            if constexpr (N_CTA == 16) {
                // Stage 0: 8 warps merge 16 sorted 64-lists -> 8 sorted 128-lists in gather_buf[w*128]
                {
                    uint64_t* arr = sm.gather_buf + warp * 128;
                    // Reverse arr[64..127]
                    const uint64_t lo = arr[64 + lane];
                    const uint64_t hi = arr[127 - lane];
                    __syncwarp();
                    arr[64 + lane] = hi;
                    arr[127 - lane] = lo;
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<128>(arr, lane);
                }
                __syncthreads();
                // Stage 1: 4 warps merge (0,1)->0, (2,3)->2, (4,5)->4, (6,7)->6
                if (warp < 4) {
                    uint64_t* A = sm.gather_buf + (warp * 2) * 128;
                    const uint64_t* B = A + 128;
                    #pragma unroll
                    for (int r = 0; r < 4; ++r) {
                        const int i = lane + r * 32;
                        const uint64_t bv = B[127 - i];
                        if (bv < A[i]) A[i] = bv;
                    }
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<128>(A, lane);
                }
                __syncthreads();
                // Stage 2: 2 warps merge (0,2)->0, (4,6)->4
                if (warp < 2) {
                    uint64_t* A = sm.gather_buf + (warp * 4) * 128;
                    const uint64_t* B = A + 256;
                    #pragma unroll
                    for (int r = 0; r < 4; ++r) {
                        const int i = lane + r * 32;
                        const uint64_t bv = B[127 - i];
                        if (bv < A[i]) A[i] = bv;
                    }
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<128>(A, lane);
                }
                __syncthreads();
                // Stage 3: Warp 0 merges (0,4) -> bcast_buf[0..127]
                if (warp == 0) {
                    const uint64_t* A = sm.gather_buf;
                    const uint64_t* B = sm.gather_buf + 512;
                    #pragma unroll
                    for (int r = 0; r < 4; ++r) {
                        const int i = lane + r * 32;
                        const uint64_t av = A[i], bv = B[127 - i];
                        sm.bcast_buf[i] = (bv < av) ? bv : av;
                    }
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<128>(sm.bcast_buf, lane);
                }
            } else {
                // N_CTA == 8, BW == 64: 8 sorted 64-lists -> top 64
                // Stage 1: 4 warps merge (0,1)->0, (2,3)->2, (4,5)->4, (6,7)->6
                if (warp < 4) {
                    uint64_t* A = sm.gather_buf + (warp * 2) * 64;
                    const uint64_t* B = A + 64;
                    #pragma unroll
                    for (int r = 0; r < 2; ++r) {
                        const int i = lane + r * 32;
                        const uint64_t bv = B[63 - i];
                        if (bv < A[i]) A[i] = bv;
                    }
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<64>(A, lane);
                }
                __syncthreads();
                // Stage 2: 2 warps merge (0,2)->0, (4,6)->4
                if (warp < 2) {
                    uint64_t* A = sm.gather_buf + (warp * 4) * 64;
                    const uint64_t* B = A + 128;
                    #pragma unroll
                    for (int r = 0; r < 2; ++r) {
                        const int i = lane + r * 32;
                        const uint64_t bv = B[63 - i];
                        if (bv < A[i]) A[i] = bv;
                    }
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<64>(A, lane);
                }
                __syncthreads();
                // Stage 3: Warp 0 merges (0,4) -> bcast_buf[0..63]
                if (warp == 0) {
                    const uint64_t* A = sm.gather_buf;
                    const uint64_t* B = sm.gather_buf + 256;
                    #pragma unroll
                    for (int r = 0; r < 2; ++r) {
                        const int i = lane + r * 32;
                        const uint64_t av = A[i], bv = B[63 - i];
                        sm.bcast_buf[i] = (bv < av) ? bv : av;
                    }
                    __syncwarp();
                    dyncb_bitonic_clean_asc_warp<64>(sm.bcast_buf, lane);
                }
            }
            __syncthreads();
            // Pre-arm gather[slot ^ 1] for the NEXT exchange before broadcasting!
            if (tid == 0) {
                asm volatile("mbarrier.arrive.expect_tx.relaxed.cta.shared::cta.b64 _, [%0], %1;"
                             :: "r"(nxt_mg), "r"(kGatherBytes) : "memory");
            }
        }
#else
        (void)slot; (void)phase; (void)next_bcast_bytes; (void)cur_mg; (void)nxt_mg; (void)cur_mb; (void)cur_mg_c0;
#endif
    };

    auto bcast_from_cta0 = [&](uint32_t ex_id, uint32_t src_loc, uint32_t dst_peer_loc, uint32_t nbytes) {
        const uint32_t slot  = ex_id & 1u;
        const uint32_t phase = (ex_id >> 1) & 1u;
        const uint32_t cur_peer_mb = slot ? peer_mb1 : peer_mb0;
        const uint32_t cur_mb      = slot ? mb_loc1  : mb_loc0;
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
        if (cta_rank == 0u) {
            if (tid > 0 && tid < N_CTA) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                             :: "r"(cur_peer_mb) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.shared::cta.mbarrier::complete_tx::bytes [%0], [%1], %2, [%3];"
                             :: "r"(dst_peer_loc), "r"(src_loc), "r"(nbytes), "r"(cur_peer_mb) : "memory");
                // This copy uses complete_tx, not a bulk group. Every peer
                // acknowledges via the next gather or the final cluster join.
            }
        } else {
            if (tid == 0) dyncb_wait_shared(cur_mb, phase);
        }
        __syncthreads();
#else
        (void)slot; (void)phase; (void)src_loc; (void)dst_peer_loc; (void)nbytes; (void)cur_peer_mb; (void)cur_mb;
#endif
    };

    #pragma unroll 1
    for (int c = 0; c < 32; ++c) {
        // 1. Optional in-kernel topk32 refresh (only 3x total: c = 14, 24, 28)
        if (c > 0 && (((kRefMask >> c) & 1u) != 0u)) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
            // Finish peer reads of the old global lists before refreshing.
            asm volatile("barrier.cluster.arrive.release.aligned; barrier.cluster.wait.acquire.aligned;" ::: "memory");
#endif
            constexpr int kTotalWarps = N_CTA * 8;
            const int g_warp = int(cta_rank) * 8 + warp;
            #pragma unroll 1
            for (int r = g_warp; r < 4096; r += kTotalWarps) {
                if (sm.used[r] == 0u) {
                    dyncb_extract_row_topk32<true>(dist_g + size_t(r) * 4096u, sm.used, r, lane, topk_g + size_t(r) * 32u);
                }
            }
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
            asm volatile("barrier.cluster.arrive.release.aligned;" ::: "memory");
            asm volatile("barrier.cluster.wait.acquire.aligned;" ::: "memory");
#endif
        }

        // 2. Compact s_alive[0..n_alive-1] deterministically in SMEM + update s_pot[0..4095]
        {
            uint32_t my_cnt = 0u;
            const int base_v = warp * 512;
            #pragma unroll
            for (int k = 0; k < 16; ++k) {
                const int v = base_v + k * 32 + lane;
                if (sm.used[v] == 0u) ++my_cnt;
            }
            // Warp sum of my_cnt
            #pragma unroll
            for (int off = 16; off > 0; off >>= 1) my_cnt += __shfl_xor_sync(0xffffffffu, my_cnt, off);
            if (lane == 0) sm.warp_cnt[warp] = my_cnt;
            __syncthreads();
            uint32_t w_off = 0u;
            #pragma unroll
            for (int w = 0; w < 8; ++w) {
                if (w < warp) w_off += sm.warp_cnt[w];
            }
            if (tid == 0) {
                uint32_t tot = 0u;
                #pragma unroll
                for (int w = 0; w < 8; ++w) tot += sm.warp_cnt[w];
                sm.n_alive = tot;
            }
            uint32_t cur_off = w_off;
            #pragma unroll
            for (int k = 0; k < 16; ++k) {
                const int v = base_v + k * 32 + lane;
                const bool alv = (sm.used[v] == 0u);
                const uint32_t m = __ballot_sync(0xffffffffu, alv);
                if (alv) {
                    const uint32_t pos = cur_off + uint32_t(__popc(m & ((1u << lane) - 1u)));
                    sm.alive[pos] = uint16_t(v);
                }
                cur_off += uint32_t(__popc(m));
            }
        }

        // Update dynamic s_pot[0..4095] from alive entries in topk_g
        if (c < 31) {
            #pragma unroll 1
            for (int r = tid; r < 4096; r += 256) {
                if (sm.used[r] != 0u) {
                    sm.pot[r] = 0;
                } else {
                    const uint32_t* src = topk_g + size_t(r) * 32u;
                    int sum = 0, cnt = 0, last_d = 155;
                    #pragma unroll 1
                    for (int i = 0; i < 32 && cnt < 16; ++i) {
                        const uint32_t e = src[i];
                        if (e == 0xffffffffu) break;
                        if (sm.used[e & 4095u] == 0u) {
                            last_d = int(e >> 12);
                            sum += last_d;
                            ++cnt;
                        }
                    }
                    while (cnt < 16) { sum += last_d; ++cnt; }
                    int val = (sum * POT_MUL) >> 4;
                    if (val > 32767) val = 32767;
                    sm.pot[r] = int16_t(val);
                }
            }
        } else {
            #pragma unroll 1
            for (int r = tid; r < 4096; r += 256) sm.pot[r] = 0;
        }
        __syncthreads();

        const int n_alive = int(sm.n_alive);

        // 3. Step t = 0: distributed strided multi-seed selection (top BW loneliest alive vertices)
        {
            uint32_t k0 = 0xffffffffu;
            const int idx0 = b_local + lane * BW;
            if (idx0 < n_alive) {
                const uint32_t v = uint32_t(sm.alive[idx0]);
                const int32_t sc = (c < 31) ? -int32_t(sm.pot[v]) : 0;
                k0 = dyncb_pack32(sc, v);
            }
            #pragma unroll
            for (int k = 0; k < kT; ++k) {
                const uint32_t best = __reduce_min_sync(0xffffffffu, k0);
                if (lane == 0) {
                    if (best == 0xffffffffu) {
                        sm.send_buf[warp * 8 + k] = 0xffffffffffffffffull;
                    } else {
                        const uint32_t bv  = best & 4095u;
                        const uint32_t bsc = (best >> 12) + (0x40000000u - 262144u);
                        sm.send_buf[warp * 8 + k] = (uint64_t(bsc) << 32) | (uint64_t(bv) << 16);
                    }
                }
                if (best != 0xffffffffu && k0 == best) k0 = 0xffffffffu;
            }
            gather_and_merge(exch, kBcastBytes);
            if (cta_rank == 0u && tid < BW) {
                const uint64_t e = sm.bcast_buf[tid];
                tree_g[tid] = uint32_t((e >> 16) & 4095u);
            }
            bcast_from_cta0(exch, bbuf_loc, peer_bbuf, kBcastBytes);
            ++exch;
        }

        // Initialize t = 0 local beam state in ping slot 0
        {
            const uint32_t msc = uint32_t(sm.bcast_buf[0] >> 32);
            if (tid < BW) {
                const uint64_t e = sm.bcast_buf[tid];
                int32_t sc = (e == 0xffffffffffffffffull) ? 500000 : int32_t(uint32_t(e >> 32) - msc);
                if (sc < 0) sc = 0;
                if (sc > 500000) sc = 500000;
                sm.beam_sc[tid] = sc;
            }
            // Clear bmask[0][warp][0..127] (4 uint32_t per lane)
            reinterpret_cast<uint4*>(&sm.bmask[0][warp][0])[lane] = make_uint4(0u, 0u, 0u, 0u);
            __syncwarp();
            if (lane == 0) {
                const uint16_t v0 = uint16_t((sm.bcast_buf[b_local] >> 16) & 4095u);
                sm.bmask[0][warp][v0 >> 5] = (1u << (v0 & 31));
                sm.ring8[0][warp][0]  = v0;
                sm.first4[0][warp][0] = v0;
            }
            __syncthreads();
        }

        // 4. Inner beam loop t = 1 .. 127 (ZERO CCTL.IVALL!)
        const bool use_dense = (c == 31);
        #pragma unroll 1
        for (int t = 1; t < 128; ++t) {
            const int cur = (t - 1) & 1;
            const int nxt = t & 1;
            const int s   = t >> 2;
            const int p   = t & 3;
            const int w_in = (p == 1) ? 32 : ((p == 2) ? 23 : ((p == 3) ? 30 : 0));

            const int32_t b_sc = sm.beam_sc[b_local];
            const uint32_t* bm_cur = &sm.bmask[cur][warp][0];
            const uint16_t* r8_cur = &sm.ring8[cur][warp][0];
            const uint16_t* f4_cur = &sm.first4[cur][warp][0];

            const uint16_t v_in = (p > 0) ? r8_cur[(t - 1) & 7] : 0u;
            const uint16_t v_q0 = r8_cur[(s * 4) & 7];
            const uint16_t v_pr = (s > 0) ? r8_cur[((s - 1) * 4 + ((p + 3) & 3)) & 7] : 0u;
            const uint16_t v_pi = (s > 0) ? r8_cur[((s - 1) * 4 + p) & 7] : 0u;
            const uint16_t v_nr = (s == 31) ? f4_cur[(p + 1) & 3] : 0u;
            const uint16_t v_ni = (s == 31) ? f4_cur[p] : 0u;

            const uint8_t* d_in = (p > 0) ? (dist_g + size_t(v_in) * 4096u) : nullptr;
            const uint8_t* d_q0 = (W30 > 0 && p == 3) ? (dist_g + size_t(v_q0) * 4096u) : nullptr;
            const uint8_t* d_pr = (s > 0) ? (dist_g + size_t(v_pr) * 4096u) : nullptr;
            const uint8_t* d_pi = (s > 0) ? (dist_g + size_t(v_pi) * 4096u) : nullptr;
            const uint8_t* d_nr = (s == 31) ? (dist_g + size_t(v_nr) * 4096u) : nullptr;
            const uint8_t* d_ni = (s == 31) ? (dist_g + size_t(v_ni) * 4096u) : nullptr;

            // Phase A: Score beam b_local across 32 warp lanes and extract top-8 distinct v!
            if (use_dense) {
                uint32_t kd[4];
                #pragma unroll
                for (int r = 0; r < 4; ++r) {
                    const int idx = r * 32 + lane;
                    uint32_t ky = 0xffffffffu;
                    if (idx < n_alive) {
                        const uint32_t v = uint32_t(sm.alive[idx]);
                        if (sm.used[v] == 0u && (((bm_cur[v >> 5] >> (v & 31)) & 1u) == 0u)) {
                            int32_t cv = b_sc;
                            if (d_in) cv += w_in * int32_t(d_in[v]);
                            if constexpr (W30 > 0) { if (d_q0) cv += W30 * int32_t(d_q0[v]); }
                            if (d_pr) cv += 30 * int32_t(d_pr[v]) + 7 * int32_t(d_pi[v]);
                            if (d_nr) cv += 30 * int32_t(d_nr[v]) + 7 * int32_t(d_ni[v]);
                            ky = dyncb_pack32(cv, v);
                        }
                    }
                    kd[r] = ky;
                }
                #pragma unroll
                for (int k = 0; k < kT; ++k) {
                    uint32_t m0 = (kd[0] < kd[1]) ? kd[0] : kd[1];
                    uint32_t m1 = (kd[2] < kd[3]) ? kd[2] : kd[3];
                    const uint32_t best = __reduce_min_sync(0xffffffffu, (m0 < m1) ? m0 : m1);
                    if (lane == 0) {
                        if (best == 0xffffffffu) {
                            sm.send_buf[warp * 8 + k] = 0xffffffffffffffffull;
                        } else {
                            const uint32_t bv  = best & 4095u;
                            const uint32_t bsc = (best >> 12) + (0x40000000u - 262144u);
                            sm.send_buf[warp * 8 + k] = (uint64_t(bsc) << 32) | (uint64_t(bv) << 16) | uint64_t(b_local);
                        }
                    }
                    if (best != 0xffffffffu) {
                        const uint32_t bv = best & 4095u;
                        #pragma unroll
                        for (int r = 0; r < 4; ++r) {
                            if ((kd[r] & 4095u) == bv) kd[r] = 0xffffffffu;
                        }
                    }
                }
            } else {
                auto eval_anchor = [&](uint32_t e, int ak) -> uint32_t {
                    if (e == 0xffffffffu) return 0xffffffffu;
                    const uint32_t v = e & 4095u;
                    if (sm.used[v] != 0u || (((bm_cur[v >> 5] >> (v & 31)) & 1u) != 0u)) return 0xffffffffu;
                    const int32_t d_anc = int32_t(e >> 12);
                    int32_t cv = b_sc - int32_t(sm.pot[v]);
                    if (d_in) cv += w_in * ((ak == 0) ? d_anc : int32_t(d_in[v]));
                    if constexpr (W30 > 0) { if (d_q0) cv += W30 * int32_t(d_q0[v]); }
                    if (d_pr) cv += 30 * ((ak == 1) ? d_anc : int32_t(d_pr[v])) + 7 * int32_t(d_pi[v]);
                    if (d_nr) cv += 30 * ((ak == 2) ? d_anc : int32_t(d_nr[v])) + 7 * int32_t(d_ni[v]);
                    return dyncb_pack32(cv, v);
                };
                uint32_t ka = d_in ? eval_anchor(topk_g[size_t(v_in) * 32u + lane], 0) : 0xffffffffu;
                uint32_t kb = d_pr ? eval_anchor(topk_g[size_t(v_pr) * 32u + lane], 1) : 0xffffffffu;
                uint32_t kc = d_nr ? eval_anchor(topk_g[size_t(v_nr) * 32u + lane], 2) : 0xffffffffu;

                int emitted = 0;
                #pragma unroll
                for (int k = 0; k < kT; ++k) {
                    uint32_t lm = (ka < kb) ? ka : kb;
                    if (kc < lm) lm = kc;
                    const uint32_t best = __reduce_min_sync(0xffffffffu, lm);
                    if (best == 0xffffffffu) {
                        if (lane == 0) sm.send_buf[warp * 8 + k] = 0xffffffffffffffffull;
                    } else {
                        const uint32_t bv = best & 4095u;
                        if (lane == 0) {
                            const uint32_t bsc = (best >> 12) + (0x40000000u - 262144u);
                            sm.send_buf[warp * 8 + k] = (uint64_t(bsc) << 32) | (uint64_t(bv) << 16) | uint64_t(b_local);
                        }
                        ++emitted;
                        if ((ka & 4095u) == bv) ka = 0xffffffffu;
                        if ((kb & 4095u) == bv) kb = 0xffffffffu;
                        if ((kc & 4095u) == bv) kc = 0xffffffffu;
                    }
                }
                // Bijection fallback if all 3 topk lists had 0 unvisited alive vertices
                if (emitted == 0) {
                    uint32_t fb_best = 0xffffffffu;
                    #pragma unroll 1
                    for (int idx = lane; idx < n_alive; idx += 32) {
                        const uint32_t v = uint32_t(sm.alive[idx]);
                        if (sm.used[v] == 0u && (((bm_cur[v >> 5] >> (v & 31)) & 1u) == 0u)) {
                            int32_t cv = b_sc - int32_t(sm.pot[v]);
                            if (d_in) cv += w_in * int32_t(d_in[v]);
                            if constexpr (W30 > 0) { if (d_q0) cv += W30 * int32_t(d_q0[v]); }
                            if (d_pr) cv += 30 * int32_t(d_pr[v]) + 7 * int32_t(d_pi[v]);
                            if (d_nr) cv += 30 * int32_t(d_nr[v]) + 7 * int32_t(d_ni[v]);
                            const uint32_t ky = dyncb_pack32(cv, v);
                            if (ky < fb_best) fb_best = ky;
                        }
                    }
                    const uint32_t best = __reduce_min_sync(0xffffffffu, fb_best);
                    if (lane == 0 && best != 0xffffffffu) {
                        const uint32_t bv  = best & 4095u;
                        const uint32_t bsc = (best >> 12) + (0x40000000u - 262144u);
                        sm.send_buf[warp * 8 + 0] = (uint64_t(bsc) << 32) | (uint64_t(bv) << 16) | uint64_t(b_local);
                    }
                }
            }

            // Phase B: Gather across cluster -> CTA 0 merges top-BW -> broadcast!
            const uint32_t bcast_sz = (t < 127) ? kBcastBytes : kCommitBytes;
            gather_and_merge(exch, bcast_sz);

            if (t < 127) {
                if (cta_rank == 0u && tid < BW) {
                    const uint64_t e = sm.bcast_buf[tid];
                    const uint32_t v  = uint32_t((e >> 16) & 4095u);
                    const uint32_t pb = uint32_t(e & 255u);
                    tree_g[size_t(t) * 128u + size_t(tid)] = (pb << 16) | v;
                }
                bcast_from_cta0(exch, bbuf_loc, peer_bbuf, kBcastBytes);
                ++exch;

                // Phase C: Update beam_sc + DSM-pull parent's bmask/ring8/first4 into nxt slot!
                const uint32_t msc = uint32_t(sm.bcast_buf[0] >> 32);
                if (tid < BW) {
                    const uint64_t e = sm.bcast_buf[tid];
                    int32_t sc = (e == 0xffffffffffffffffull) ? 500000 : int32_t(uint32_t(e >> 32) - msc);
                    if (sc < 0) sc = 0;
                    if (sc > 500000) sc = 500000;
                    sm.beam_sc[tid] = sc;
                }
                const uint64_t my_e = sm.bcast_buf[b_local];
                const uint32_t new_v = uint32_t((my_e >> 16) & 4095u);
                const uint32_t par_b = uint32_t(my_e & 255u);
                const uint32_t src_cta  = par_b >> 3;
                const uint32_t src_slot = par_b & 7u;

#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
                // Pull 512 B parent bmask (1 uint4 per lane) via DSM!
                const uint32_t bm_base_cur = (cur == 0) ? bmask0_loc : bmask1_loc;
                const uint32_t bm_src_loc  = bm_base_cur + (src_slot * 128u + uint32_t(lane) * 4u) * 4u;
                uint32_t bm_src_rem;
                asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(bm_src_rem) : "r"(bm_src_loc), "r"(src_cta));
                uint4 bm_vec;
                asm volatile("ld.shared::cluster.v4.u32 {%0,%1,%2,%3}, [%4];"
                             : "=r"(bm_vec.x), "=r"(bm_vec.y), "=r"(bm_vec.z), "=r"(bm_vec.w)
                             : "r"(bm_src_rem) : "memory");
                reinterpret_cast<uint4*>(&sm.bmask[nxt][warp][0])[lane] = bm_vec;

                // Lane 0 pulls parent's ring8 (16 B = uint4) & first4 (8 B = uint2) via DSM!
                if (lane == 0) {
                    const uint32_t r8_src_loc = ((cur == 0) ? ring0_loc : ring1_loc) + src_slot * 16u;
                    const uint32_t f4_src_loc = ((cur == 0) ? first0_loc : first1_loc) + src_slot * 8u;
                    uint32_t r8_rem, f4_rem;
                    asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r8_rem) : "r"(r8_src_loc), "r"(src_cta));
                    asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(f4_rem) : "r"(f4_src_loc), "r"(src_cta));
                    uint4 r8_vec;
                    uint2 f4_vec;
                    asm volatile("ld.shared::cluster.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(r8_vec.x), "=r"(r8_vec.y), "=r"(r8_vec.z), "=r"(r8_vec.w)
                                 : "r"(r8_rem) : "memory");
                    asm volatile("ld.shared::cluster.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(f4_vec.x), "=r"(f4_vec.y)
                                 : "r"(f4_rem) : "memory");
                    *reinterpret_cast<uint4*>(&sm.ring8[nxt][warp][0])  = r8_vec;
                    *reinterpret_cast<uint2*>(&sm.first4[nxt][warp][0]) = f4_vec;
                }
#endif
                __syncwarp();
                if (lane == 0) {
                    sm.bmask[nxt][warp][new_v >> 5] |= (1u << (new_v & 31));
                    sm.ring8[nxt][warp][t & 7] = uint16_t(new_v);
                    if (t < 4) sm.first4[nxt][warp][t] = uint16_t(new_v);
                }
                __syncthreads();
            } else {
                // t == 127: CTA 0 walks parent-pointer tree backwards, writes perm_out & commit_chain!
                if (cta_rank == 0u && tid == 0) {
                    const uint64_t win = sm.bcast_buf[0];
                    uint32_t v  = uint32_t((win >> 16) & 4095u);
                    uint32_t pb = uint32_t(win & 255u);
                    sm.commit_chain[127] = uint16_t(v);
                    perm_g[par32_perm_idx(c, 31, 3)] = uint16_t(v);
                    #pragma unroll 1
                    for (int k = 126; k >= 1; --k) {
                        const uint32_t te = tree_g[size_t(k) * 128u + size_t(pb)];
                        v  = te & 4095u;
                        pb = te >> 16;
                        sm.commit_chain[k] = uint16_t(v);
                        perm_g[par32_perm_idx(c, k >> 2, k & 3)] = uint16_t(v);
                    }
                    v = tree_g[pb] & 4095u;
                    sm.commit_chain[0] = uint16_t(v);
                    perm_g[par32_perm_idx(c, 0, 0)] = uint16_t(v);
                }
                if (cta_rank == 0u) __syncthreads();
                bcast_from_cta0(exch, cbuf_loc, peer_cbuf, kCommitBytes);
                ++exch;
                if (tid < 128) sm.used[sm.commit_chain[tid]] = 1u;
                __syncthreads();
            }
        }
    }
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
    // Keep rank zero's final commit source alive until every remote wait.
    asm volatile("barrier.cluster.arrive.release.aligned; barrier.cluster.wait.acquire.aligned;" ::: "memory");
#endif
}

template <int N_CTA, int W30 = 3, int POT_MUL = 64>
inline bool query_sparse_dyncb_ok(int n_layers = 4) {
    auto fn = sparse_dyncb_cluster_kernel<N_CTA, W30, POT_MUL>;
    if constexpr (N_CTA > 8) {
        if (cudaFuncSetAttribute(fn, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess) {
            (void)cudaGetLastError();
            return false;
        }
    }
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = dim3(N_CTA, n_layers, 1);
    cfg.blockDim = 256;
    cfg.dynamicSmemBytes = 0;
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeClusterDimension;
    attr.val.clusterDim = {N_CTA, 1, 1};
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    int num_clusters = 0;
    const cudaError_t err = cudaOccupancyMaxActiveClusters(&num_clusters, fn, &cfg);
    if (err != cudaSuccess) (void)cudaGetLastError();
    return (err == cudaSuccess) && (num_clusters >= n_layers);
}

template <int W30 = 3, int POT_MUL = 64, int N_LAYERS = 4, int WAVES = 1>
inline void launch_sparse_dyncb(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                                bool c16_all4_ok, bool c16_two_ok, bool c8_all4_ok, bool c8_two_ok,
                                cudaStream_t st) {
    topk32_extract_kernel<<<dim3(4096 / 8, N_LAYERS), 256, 0, st>>>(dist_u8, ws->topk);
    if (WAVES == 1 && c16_all4_ok) {
        sparse_dyncb_cluster_kernel<16, W30, POT_MUL><<<dim3(16, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (N_LAYERS == 4 && c16_two_ok) {
        sparse_dyncb_cluster_kernel<16, W30, POT_MUL><<<dim3(16, 2), 256, 0, st>>>(dist_u8, ws, perm, 2);
        sparse_dyncb_cluster_kernel<16, W30, POT_MUL><<<dim3(16, 2), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (WAVES == 1 && c8_all4_ok) {
        sparse_dyncb_cluster_kernel<8, W30, POT_MUL><<<dim3(8, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (N_LAYERS == 4 && c8_two_ok) {
        sparse_dyncb_cluster_kernel<8, W30, POT_MUL><<<dim3(8, 2), 256, 0, st>>>(dist_u8, ws, perm, 2);
        sparse_dyncb_cluster_kernel<8, W30, POT_MUL><<<dim3(8, 2), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            sparse_dyncb_cluster_kernel<8, W30, POT_MUL><<<dim3(8, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

} // namespace tpow_parc4
