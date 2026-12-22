#pragma once
// GPU-native zero-sort Dual-Potential Parallel 4-Cycle Packing (Dual-ParC4),
// 32-Chain Parallel D4 Quad Chaining (Par32-D4), and 128x128 native BMMA.AND.POPC
// distance matrix for exact bit-preserving channel permutation of W1..W4.
// All kernels compile to STACK:0 LOCAL:0 on sm_90a and capture cleanly into cudaGraphExec_t.

#include <cuda_runtime.h>
#include <cstdint>

namespace tpow_parc4 {

constexpr int kBmma128AndSmem = (2 * 2 * 128 * 36 * sizeof(uint32_t)) + 2 * 128 * sizeof(uint16_t);

struct alignas(128) Workspace {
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
    // Dedicated 128B-aligned cross-CTA layer barrier slots (0 aliasing with topk/comp_nb)
    alignas(128) uint32_t bar_sync[4 * 64];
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
    // The barrier following the population loads retires all stage
    // readers. Reuse their space for a 16-byte aligned padded tile.
    constexpr int pitch = 144, area = 128 * pitch;
    static_assert(2 * area <= 4 * 128 * 36 * sizeof(uint32_t));
    auto* a = reinterpret_cast<uint8_t*>(smem_b128);
    uint8_t* dst = dist_u8 + size_t(grp) * 4096u * 4096u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int lr0 = wy * 32 + mi * 16 + g;
            const int lc0 = wx * 64 + nj * 8 + t * 2;
            const int pa0 = int(sPopA[lr0]), pa8 = int(sPopA[lr0 + 8]);
            const int pb0 = int(sPopB[lc0]), pb1 = int(sPopB[lc0 + 1]);
            const uint8_t v0 = q8(pa0 + pb0 - 2 * acc[mi][nj][0]);
            const uint8_t v1 = q8(pa0 + pb1 - 2 * acc[mi][nj][1]);
            const uint8_t v2 = q8(pa8 + pb0 - 2 * acc[mi][nj][2]);
            const uint8_t v3 = q8(pa8 + pb1 - 2 * acc[mi][nj][3]);
            *reinterpret_cast<uint16_t*>(a + lr0 * pitch + lc0) =
                uint16_t(v0 | (uint32_t(v1) << 8));
            *reinterpret_cast<uint16_t*>(a + (lr0 + 8) * pitch + lc0) =
                uint16_t(v2 | (uint32_t(v3) << 8));
            a[area + lc0 * pitch + lr0] = v0;
            a[area + (lc0 + 1) * pitch + lr0] = v1;
            a[area + lc0 * pitch + lr0 + 8] = v2;
            a[area + (lc0 + 1) * pitch + lr0 + 8] = v3;
        }
    }
    __syncthreads();
    // Diagonal CTAs already computed both triangles.
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int row = (tid >> 3) + i * 32, col = (tid & 7) * 16;
        *reinterpret_cast<uint4*>(dst + (row0 + row) * 4096 + col0 + col) =
            *reinterpret_cast<const uint4*>(a + row * pitch + col);
        if (!is_diag) {
            *reinterpret_cast<uint4*>(dst + (col0 + row) * 4096 + row0 + col) =
                *reinterpret_cast<const uint4*>(a + area + row * pitch + col);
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
    asm volatile("fence.acq_rel.gpu;" ::: "memory");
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
    asm volatile("fence.acq_rel.gpu;" ::: "memory");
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
// One warp per beam. The first 256 threads cover 4096 vertices for the
// root and base scans. All warps participate in the expansion and repair.
#ifndef TPOW_QB8_NPROP
#define TPOW_QB8_NPROP 16
#endif
constexpr int kQBeam = 16;
constexpr int kQProp = TPOW_QB8_NPROP;
constexpr int kQThreads = kQBeam * 32;
static_assert(kQBeam == 16 || kQBeam == 32);
static_assert(kQProp == 16 || kQProp == 32);
static_assert(kQProp <= kQBeam && kQThreads >= 32 * kQProp);
static_assert((768 + 4 * 32 * kQProp) % 2 == 0);

__device__ __forceinline__ uint64_t par32_ld_gpu_u64(const uint64_t* p) {
    uint64_t v;
    asm volatile("ld.relaxed.gpu.global.u64 %0, [%1];" : "=l"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u32(uint32_t* p, uint32_t v) {
    asm volatile("st.relaxed.gpu.global.u32 [%0], %1;" :: "l"(p), "r"(v) : "memory");
}
__device__ __forceinline__ void par32_st_gpu_u8(uint8_t* p, uint8_t v) {
    asm volatile("st.relaxed.gpu.global.u8 [%0], %1;" :: "l"(p), "h"(uint16_t(v)) : "memory");
}
__device__ __forceinline__ uint4 par32_ld_gpu_u4(const uint4* p) {
    uint4 v;
    asm volatile("ld.relaxed.gpu.global.v4.u32 {%0,%1,%2,%3}, [%4];"
                 : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u64(uint64_t* p, uint64_t v) {
    asm volatile("st.relaxed.gpu.global.u64 [%0], %1;" :: "l"(p), "l"(v) : "memory");
}
__device__ __forceinline__ uint64_t par32_pack_quad(uint16_t v0, uint16_t v1, uint16_t v2, uint16_t v3) {
    return uint64_t(v0) | (uint64_t(v1) << 16) | (uint64_t(v2) << 32) | (uint64_t(v3) << 48);
}
__device__ __forceinline__ void par32_warp_sort_beams(uint32_t& key, uint64_t& val, int lane) {
    #pragma unroll
    for (int k = 2; k <= kQBeam; k <<= 1) {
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
    // Two soft thresholds. Give the closest neighbors four extra votes.
    auto score4 = [](uint32_t w, uint32_t acc) {
        acc = __dp4a(__vsubus4(0x69696969u, w), 0x04040404u, acc);
        return __dp4a(__vsubus4(0x7d7d7d7du, w), 0x01010101u, acc);
    };
    uint32_t acc = 0u;
    #pragma unroll 4
    for (int ch = 0; ch < 8; ++ch) {
        const uint4 v = __ldg(drow4 + ch * 32 + lane);
        acc = score4(v.x, acc);
        acc = score4(v.y, acc);
        acc = score4(v.z, acc);
        acc = score4(v.w, acc);
    }
    const uint32_t tot = __reduce_add_sync(0xffffffffu, acc);
    if (lane == 0) {
        const uint32_t diag = uint32_t(dist_u8[row_off + size_t(row)]);
        const uint32_t subtract = 2650u + 4u * (105u - min(diag, 105u)) + (125u - min(diag, 125u));
        const uint32_t q = (tot > subtract) ? ((tot - subtract) >> 4) : 0u;
        pot_u8[size_t(grp) * 4096u + size_t(row)] = uint8_t(q > 255u ? 255u : q);
    }
}

template<int W01 = 36, int W12 = 31, int W23 = 35, int W30 = 16, int WR1 = 30, int WID = 7, int POT_NUM = 80>
__global__ void __maxnreg__(88)
par32_beam_pot_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                Workspace* __restrict__ ws,
                                uint16_t* __restrict__ perm,
                                int grp_offset) {
    static_assert(W01 >= 0 && W01 <= 64 && W12 >= 0 && W12 <= 64 && W23 >= 0 && W23 <= 64 && W30 >= 0 && W30 <= 64);
    static_assert(WR1 + WID <= 64, "s_scr.base uint16_t sentinel headroom");

    __shared__ __align__(16) uint8_t s_used[4096], s_pot[4096];
    constexpr int Roll=12;
    __shared__ __align__(16) union {
        uint64_t f_q[Roll][64];
        uint8_t tri[8128];
        struct { uint16_t lo[2048], hi[2048]; } base;
        struct { uint32_t cost[kQProp][33]; uint64_t quad[kQProp][33]; } arb;
        uint16_t free_v[4096];
    } s_scr;
    constexpr int kFan=15,kKeep=8;
    constexpr int kRegret=8;

    __shared__ unsigned shortlist[16][kFan],col_sc[2][16*kKeep];
    __shared__ uint64_t col_q[2][16*kKeep];
    __shared__ union {
        struct { unsigned score[Roll][64], bucket[1024]; } dp;
        unsigned keys[16][128];
    } s_sort;
    auto& f_sc=s_sort.dp.score;
    auto& scatter=s_sort.dp.bucket;
    auto& f_q=s_scr.f_q;
    __shared__ uint32_t s_beam_sc[kQBeam], s_prop_cost[kQBeam];
    __shared__ uint64_t s_prop_quad[kQBeam];
    __shared__ uint16_t s_cp[4], s_cf[4];
    __shared__ uint16_t s_prev[32][4], s_first[32][4], s_win[32][4];
    __shared__ uint32_t s_rem, s_nfree, s_choices[4][32];
    __shared__ uint32_t s_balance[32];

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const uint8_t* dgrp = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t* sync_base = ws->topk + kPar32SyncOff;
    uint32_t* bar_cnt   = sync_base + grp * 64 + 0;
    uint32_t* bar_sense = sync_base + grp * 64 + 32;
    uint32_t* g_prop_c  = sync_base + 768 + grp * (32 * kQProp);
    uint64_t* g_prop_q  = reinterpret_cast<uint64_t*>(sync_base + 768 + 4 * 32 * kQProp + grp * (64 * kQProp));
    uint32_t local_sense = 0u;

    if(tid<256)reinterpret_cast<uint4*>(s_used)[tid]=make_uint4(0u,0u,0u,0u);
    // A zero POT_NUM selects the fused refresh path: the first potential
    // is calculated while constructing the neighbor graph at step zero.
    constexpr int Rate=POT_NUM ? POT_NUM : 64;
    __syncthreads();

    auto pack2_u16 = [](uint32_t a, uint32_t b) -> uint32_t {
        return (a & 0xffffu) | (b << 16);
    };

    auto fill_s_base = [&](int stg, int p, uint32_t pot_m) {
        const uint4 u16 = reinterpret_cast<const uint4*>(s_used)[tid];
        const uint4 p16 = (Rate > 0 && pot_m > 0u)
            ? reinterpret_cast<const uint4*>(s_pot)[tid] : make_uint4(0u, 0u, 0u, 0u);
        uint4 out_lo, out_hi;
        auto pt_of = [&](uint32_t pw, uint32_t sh) -> uint32_t {
            if constexpr (Rate > 0) {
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
    };

    uint8_t* g_pot = ws->used_flags + size_t(grp) * 4096u;
    // 32 pairs of arcs per vertex, split across the compact-graph and
    // top-k workspace. Keep exact distance for the near endpoint,
    // using the high 12 bits for a second, rollout-only endpoint.
    auto arc=[&](unsigned v, unsigned j){
        uint32_t* base=j<16?ws->comp_nb:sync_base+32768;
        return base+size_t(grp)*65536+v*16+(j&15);
    };

    __shared__ unsigned raw_pot[128];
    // Each lane deposits its sorted list of four, then computes
    // exact ranks via parallel comparisons against the other lists.
    // All non-sentinel keys are unique (they include the vertex id).
    auto rank_four = [&](unsigned a,unsigned b,unsigned d,unsigned e,auto emit){
        auto x=s_sort.keys[warp];
        x[lane]=a;x[lane+32]=b;x[lane+64]=d;x[lane+96]=e;
        __syncwarp();
        int ra=0,rb=0,rd=0,re=0;
        #pragma unroll 4
        for(int j=0;j<128;j++){
            unsigned y=x[j];
            ra+=y<a;rb+=y<b;rd+=y<d;re+=y<e;
        }
        emit(ra,a);emit(rb,b);emit(rd,d);emit(re,e);
        __syncwarp();
    };
    auto refresh_pot_dyn = [&](int step) {
        // Each of the 16 warps refreshes eight of the 128 rows owned by its CTA.
        // Mask used columns to 0xff via branchless (u * 255u) so __vsubus4 scores them as 0.
        #pragma unroll 1
        for (int row_off = warp; row_off < 128; row_off += kQBeam) {
            const int r = c * 128 + row_off;
            if (s_used[r]) {
                if (lane == 0) par32_st_gpu_u8(g_pot + r, 0u);
                continue;
            }
            const size_t row_off_g = size_t(r) * 4096u;
            const uint4* drow4 = reinterpret_cast<const uint4*>(dgrp + row_off_g);
            auto score4 = [](uint32_t w, uint32_t acc) {
                acc = __dp4a(__vsubus4(0x69696969u, w), 0x04040404u, acc);
                return __dp4a(__vsubus4(0x7d7d7d7du, w), 0x01010101u, acc);
            };
            uint32_t na=~0u,nb=~0u,nc=~0u,nd=~0u;
            uint32_t acc = 0u;
            #pragma unroll 1
            for (int ch = 0; ch < 8; ++ch) {
                const int idx = ch * 32 + lane;
                const uint4 u = reinterpret_cast<const uint4*>(s_used)[idx];
                if ((u.x & u.y & u.z & u.w) == 0x01010101u) continue;
                const uint4 v = __ldg(drow4 + idx);
                // Retain a sparse outgoing graph while refreshing the
                // potential. Discard already selected endpoints and self.
                auto add4=[&](unsigned x,unsigned mask,int col){
                    #pragma unroll
                    for(int j=0;j<4;j++){
                        unsigned t=(x>>(8*j))&255;
                        if(!((mask>>(8*j))&255)&&col+j!=r)
                            par32_ins_top4(t*4096u+col+j,na,nb,nc,nd);
                    }
                };
                add4(v.x,u.x,idx*16);add4(v.y,u.y,idx*16+4);
                add4(v.z,u.z,idx*16+8);add4(v.w,u.w,idx*16+12);
                acc = score4(v.x | (u.x * 255u), acc);
                acc = score4(v.y | (u.y * 255u), acc);
                acc = score4(v.z | (u.z * 255u), acc);
                acc = score4(v.w | (u.w * 255u), acc);
            }
            // The refresh always sees at least 255 available
            // non-self vertices before the per-lane truncation.
            auto near=s_scr.free_v+warp*128;
            auto emit=[&](int rank,unsigned value){
                if(rank<64 && value!=~0u){
                    near[rank]=uint16_t(value);
                    near[rank+64]=uint16_t(value>>16);
                }
            };
            near[lane]=near[lane+32]=near[lane+64]=near[lane+96]=65535u;
            rank_four(na,nb,nc,nd,emit);
            unsigned my=near[lane]|(unsigned(near[lane+64])<<16)|(unsigned(near[lane+32])<<20);
            __syncwarp();
            par32_st_gpu_u32(arc(r,lane),my);
            const uint32_t tot = __reduce_add_sync(0xffffffffu, acc);
            if (lane == 0) {
                const uint32_t diag = uint32_t(dgrp[row_off_g + size_t(r)]);
                const uint32_t diag_c = 4u * (105u - min(diag, 105u)) + (125u - min(diag, 125u));
                const uint32_t sum_off = (tot >= diag_c) ? (tot - diag_c) : 0u;
                raw_pot[row_off]=sum_off;
                const uint32_t q = (sum_off - min(sum_off,unsigned(max(0,(32-step)*145-1940)))) >> 4;
                par32_st_gpu_u8(g_pot + r, uint8_t(q > 255u ? 255u : q));
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
        if (tid < 256) {
            reinterpret_cast<uint4*>(s_pot)[tid] =
                par32_ld_gpu_u4(reinterpret_cast<const uint4*>(g_pot) + tid);
        }
        __syncthreads();
    };

    #pragma unroll 1
    for (int s = 0; s < 32; ++s) {
        // A one-step price pipeline lets the incremental updates ride
        // on the regular proposal barrier. Ping-pong the published prices
        // so that no landing buffer can change while a peer still reads.
        const bool updateNow=s==0 || s==8 || s==16 || s==22 || s>=26;
        auto prices=(s&1) ? ws->comp_cnt+size_t(grp)*4096 : g_pot;
        if constexpr (Rate > 0) {
            if (s==0 || s == 8 || s == 16 || s == 22 || s == 26 || s == 29) refresh_pot_dyn(s);
            else if(s<31){
                // Remove contributions of the 128 just-assigned vertices
                // from the marginal prices. Each warp covers 16 targets;
                // the 32 lanes add the incoming contributions in parallel.
                if(warp<8){
                    const int col=c*128+warp*16;
                    auto fields=[&](uint32_t x,int j){
                        unsigned z=(x>>(8*j))&255u;
                        return 4*(105u-min(105u,z))+(125u-min(125u,z));
                    };
                    auto load16=[&](int j){return __ldg(reinterpret_cast<const uint4*>(dgrp+4096*s_prev[lane][j]+col));};
                    uint4 a=load16(0),b=load16(1),d=load16(2),e=load16(3);
                    auto reduce4=[&](unsigned x,unsigned y,unsigned z,unsigned w,int k){
                        #pragma unroll
                        for(int j=0;j<4;j++){
                            unsigned dec=fields(x,j)+fields(y,j)+fields(z,j)+fields(w,j);
                            unsigned total=__reduce_add_sync(0xffffffffu,dec);
                            if(lane==k+j && !s_used[col+lane]){
                                unsigned val=raw_pot[16*warp+lane]-total;
                                raw_pot[16*warp+lane]=val;
                                unsigned bias=unsigned(max(0,(32-s)*145-1940));
                                par32_st_gpu_u8(prices+col+lane,uint8_t(min(255u,(val-min(val,bias))>>4)));
                            }
                        }
                    };
                    reduce4(a.x,b.x,d.x,e.x,0);reduce4(a.y,b.y,d.y,e.y,4);
                    reduce4(a.z,b.z,d.z,e.z,8);reduce4(a.w,b.w,d.w,e.w,12);
                }
                if(updateNow){
                    par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
                    if(tid<256)reinterpret_cast<uint4*>(s_pot)[tid]=par32_ld_gpu_u4(reinterpret_cast<const uint4*>(prices)+tid);
                    __syncthreads();
                }
            }
        }
        const int stg = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int p0  = 0;
        const int age=updateNow?s:s-1;
        const uint32_t pot_m = s < 31 ? uint32_t(Rate*68/64 + (160*age*age)/1024) : 0u;
        // A second auction on the residual graph handles most of the
        // end-game collisions before invoking the unary fallback. Keep
        // both sets of messages live by alternating on auction number.
        #pragma unroll 1
        for(int rep=0;rep<(s>=28?2:1);rep++){
            unsigned activeMask=rep?s_rem:~0u;
            int phase=(s+max(0,s-28)+rep)&1;
            uint32_t* costs=g_prop_c+phase*16384;
            uint64_t* quads=g_prop_q+phase*8192;
            if(activeMask&(1u<<c)){
                if (s != 0) {
                    // Viterbi on a sparse layered graph. Each column keeps a shortlist
                    // of low unary costs, independent of the retained partial paths.
                    // Extend ranked predecessors to each shortlisted node,
                    // then prune by distinct endpoint rather than by parent.
                    // Pruning depends on the growth direction. Solve the path
                    // both ways, reversing the column weights for the return sweep.
                    #pragma unroll 1
                    for(int rev=0;rev<(s<30?2:1);++rev){
                        #pragma unroll 1
                        for (int p = 0; p < 4; ++p) {

                            if (tid < 256) fill_s_base(stg, rev?3-p:p, pot_m);
                            __syncthreads();
                            unsigned a=~0u,b=~0u,h=~0u,e=~0u;
                            #pragma unroll
                            for (int j=0; j<8; ++j) {
                                const unsigned i=tid+512*j;
                                const unsigned val=((i&8) ? s_scr.base.hi : s_scr.base.lo)[(i>>4)*8+(i&7)];
                                if (val<65535) par32_ins_top4(val*4096+i,a,b,h,e);
                            }
                            const int width=p ? max(3,kFan-s*kFan/52) : kKeep;
                            if(lane<kFan)shortlist[warp][lane]=~0u;
                            rank_four(a,b,h,e,[&](int rank,unsigned value){
                                if(rank<width && value!=~0u)shortlist[warp][rank]=value;
                            });
                            __syncthreads();
                            scatter[tid]=scatter[tid+512]=~0u;
                            // One warp owns a stripe of endpoints. Its previous column
                            // lives in the other half of the double buffer.
                            __syncthreads();
                            // Center pruning on the mean over best-in-stripe costs.
                            // Account for missing endpoints with a neutral padding.
                            int level=0;
                            if(p){
                                unsigned anchor = lane<16?col_sc[(p-1)&1][lane]:shortlist[lane&15][0]>>12;
                                if(anchor>100000)anchor=0;
                                level=int(__reduce_add_sync(0xffffffffu,anchor)>>4);
                            }
                            // Scatter the nearest successors as well as trying the
                            // promising unary endpoints below. Merge by endpoint bucket.
                            if(p){
                                const unsigned wi=p==2?W12:((p==1)!=bool(rev))?W01:W23;
                                #pragma unroll 1
                                for(int i=tid>>3;i<kKeep*16;i+=64){
                                    unsigned pc=col_sc[(p-1)&1][i];
                                    if(pc==~0u)continue;
                                    uint64_t q=col_q[(p-1)&1][i];
                                    unsigned u=uint16_t(q>>(16*(p-1)));
                                    uint4 edges=par32_ld_gpu_u4(reinterpret_cast<const uint4*>(arc(u,(lane&7)*4)));
                                    auto visit=[&](unsigned z){
                                        unsigned v=z&4095;
                                        unsigned val=((v&8)?s_scr.base.hi:s_scr.base.lo)[(v>>4)*8+(v&7)];
                                        if(val!=65535 && v!=uint16_t(q) && (p<2||v!=uint16_t(q>>16)) && (p<3||v!=uint16_t(q>>32))){
                                            unsigned cost=pc+val+wi*((z>>12)&255);
                                            atomicMin(scatter+(v&1023),(cost<<10)|(i<<2)|(v>>10));
                                        }
                                    };
                                    visit(edges.x);visit(edges.y);visit(edges.z);visit(edges.w);
                                }
                            }
                            #pragma unroll 1
                            // Each pair of lanes handles one shortlist endpoint.
                            // The subsearches merge through the same shared atomic
                            // as the sparse successor proposals.
                            for (int j=lane/2;j<width;j+=16) {
                                unsigned u=shortlist[warp][j];
                                if (u==~0u) break;
                                unsigned v=u&4095u;
                                unsigned parent=0;
                                if(p) {
                                    const unsigned wi=p==2?W12:((p==1)!=bool(rev))?W01:W23;
                                    unsigned low=~0u;
                                    // Triangular pruning: an endpoint with less competitive
                                    // unary cost must be reached via a stronger prefix.
                                    int ranks=kKeep;
                                    #pragma unroll 1
                                    for(int z=lane&1;z<16*ranks;z+=2){
                                        const unsigned pc=col_sc[(p-1)&1][z];
                                        if (pc==~0u) continue;
                                        // Fewer edges on the 23-weight middle link. At the end
                                        // of the cycle the pool is small; widen the window to
                                        // accommodate the higher spread of the closing unaries.
                                        int budget=85+(p==2?-110:55)+160*max(0,s-27);
                                        if(int(pc+(u>>12))>level+budget)continue;
                                        const uint64_t q=col_q[(p-1)&1][z];
                                        if (v==uint16_t(q) || (p>1 && v==uint16_t(q>>16)) || (p>2 && v==uint16_t(q>>32))) continue;
                                        const unsigned last=uint16_t(q>>(16*(p-1)));
                                        const unsigned add=wi*__ldg(dgrp+last*4096+v);
                                        low=min(low,(pc+add)*128u+unsigned(z));
                                    }
                                    parent=low;
                                }
                                if(parent!=~0u){
                                    unsigned cost=(u>>12)+(parent>>7);
                                    atomicMin(scatter+(v&1023),(cost<<10)|((parent&127)<<2)|(v>>10));
                                }
                            }
                            __syncthreads();
                            // Rank the 64 bucket winners directly from the
                            // read-only scatter. Keys include the local index,
                            // so ranks are unique, even for empty buckets.
                            auto entry=[&](int i){
                                unsigned z=scatter[warp*32+(i&31)+((i&32)<<4)];
                                return ((z>>10)<<6)|i;
                            };
                            unsigned first=entry(lane),second=entry(lane+32);
                            unsigned winner=p==3?__reduce_min_sync(0xffffffffu,min(first,second)):0u;
                            int rank0=0,rank1=0;
                            if(p<3){
                                #pragma unroll 4
                                for(int i=0;i<64;i++){
                                    unsigned x=entry(i);
                                    rank0+=x<first;
                                    rank1+=x<second;
                                }
                            }
                            #pragma unroll
                            for(int i=0;i<2;++i){
                                unsigned win=i?second:first;
                                int r=i?rank1:rank0;
                                if(p==3?win==winner:r<kKeep){
                                    unsigned id=tid+512*i, z=scatter[id];
                                    unsigned v=id+((z&3u)<<10);
                                    uint64_t path=p && z!=~0u?col_q[(p-1)&1][(z>>2)&127]:0ull;
                                    col_sc[p&1][r*16+warp]=z==~0u?~0u:win>>6;
                                    col_q[p&1][r*16+warp]=path|(uint64_t(v)<<(p*16));
                                }
                            }
                            __syncthreads();
                        }
                        if(!rev){
                            if(tid<16){s_prop_cost[tid]=col_sc[1][tid];s_prop_quad[tid]=col_q[1][tid];}
                        }else if(!warp){
                            // Merge unique paths by cost, breaking ties on the
                            // packed vertex tuple. Remove duplicates in both beams.
                            unsigned cost=lane<16?s_prop_cost[lane]:col_sc[1][lane&15];
                            uint64_t r=col_q[1][lane&15];
                            uint64_t q=lane<16?s_prop_quad[lane]:par32_pack_quad(r>>48,r>>32,r>>16,r);
                            __syncwarp();
                            #pragma unroll 1
                            for(int i=0;i<16;++i){
                                unsigned low=__reduce_min_sync(0xffffffffu,cost);
                                unsigned hi=__reduce_min_sync(0xffffffffu,low==cost?unsigned(q>>32):~0u);
                                unsigned lo=__reduce_min_sync(0xffffffffu,low==cost&&hi==unsigned(q>>32)?unsigned(q):~0u);
                                uint64_t sel=(uint64_t(hi)<<32)|lo;
                                if(lane==i){s_prop_cost[i]=low;s_prop_quad[i]=sel;}
                                if(sel==q)cost=~0u;
                            }
                        }
                        __syncthreads();
                    }
                } else {
                    // Free roots. Each CTA seeds a disjoint stripe of 128 middle
                    // vertices and tests the four nearest middle edges per vertex.
                    // Grow both tails against the sparse graph. Keep one path per
                    // warp, then rank them by the same rollout as the later steps.
                    if(tid<32)s_balance[tid]=0;
                    const int a=(tid>>2)*32+c;
                    const int b=par32_ld_gpu_u32(arc(a,tid&3))&4095;
                    auto fee=[&](int u){return int((pot_m*s_pot[u])>>4);};
                    auto edge=[&](int x,int y){return int(__ldg(dgrp+4096*x+y));};
                    auto tail=[&](int u,int x,int y,int wt){
                        unsigned best=~0u;
                        #pragma unroll 2
                        for(int k=0;k<5;k++){
                            int v=par32_ld_gpu_u32(arc(u,k))&4095;
                            if(v!=x && v!=y)best=min(best,unsigned((wt*edge(u,v)+fee(v))*4096+v));
                        }
                        return best;
                    };
                    unsigned l=tail(a,b,-1,32);
                    unsigned r=tail(b,a,l&4095,30);
                    unsigned sc=fee(a)+fee(b)+23*edge(a,b)+(l>>12)+(r>>12);
                    unsigned best=__reduce_min_sync(0xffffffffu,(sc<<5)|lane);
                    if((best&31)==lane){
                        s_prop_cost[warp]=sc;
                        s_prop_quad[warp]=par32_pack_quad(l&4095,a,b,r&4095);
                    }
                    __syncthreads();
                }
                // Rank a few complete paths by a discounted one-step rollout.  The
                // continuation is itself a 4-column path DP. Warp k evaluates the
                // k-th proposal, with one endpoint per lane and a shared traceback.
                if(s<30){
                    if(warp==0){
                        unsigned sc=lane<16?s_prop_cost[lane]:~0u;
                        uint64_t q=lane<16?s_prop_quad[lane]:0ull;
                        par32_warp_sort_beams(sc,q,lane);
                        __syncwarp();
                        if(lane<16){s_prop_cost[lane]=sc;s_prop_quad[lane]=q;}
                    }
                    __syncthreads();
                    if(warp<Roll){
                        uint64_t q=s_prop_quad[warp];
                        unsigned sc=~0u;
                        if(s_prop_cost[warp]!=~0u && s_prop_cost[warp]<s_prop_cost[0]+800){
                            #pragma unroll 1
                            for(int j=0;j<4;j++){
                                unsigned r=uint16_t(q>>(16*((j+3)&3)));
                                unsigned h=uint16_t(q>>(16*j));
                                unsigned z=par32_ld_gpu_u32(arc(r,lane));
                                unsigned minsc=__reduce_min_sync(0xffffffffu,sc);
                                unsigned result[2];
                                uint64_t path[2];
                                #pragma unroll
                                for(int half=0;half<2;half++){
                                    unsigned v=half?(z>>20):(z&4095);
                                    bool valid=!s_used[v] && v!=uint16_t(q) && v!=uint16_t(q>>16)
                                        && v!=uint16_t(q>>32) && v!=uint16_t(q>>48);
                                    unsigned low=0;
                                    if(j){
                                        unsigned threshold=minsc+(s<26 ? unsigned(half?360:lane<6?1056:lane<16?642:360) : unsigned(half?270:lane<6?792:lane<16?481:270));
                                        low=~0u;
                                        unsigned wt=j==1?32:j==2?23:30;
                                        if(valid){
                                            #pragma unroll 2
                                            for(int i=0;i<64;i++){
                                                unsigned prev=f_sc[warp][i];
                                                if(prev==~0u||prev>threshold)continue;
                                                uint64_t x=f_q[warp][i];
                                                if(v==uint16_t(x)||(j>=2 && v==uint16_t(x>>16))||(j==3 && v==uint16_t(x>>32)))continue;
                                                unsigned u=uint16_t(x>>(16*(j-1)));
                                                low=min(low,((prev+wt*__ldg(dgrp+4096*v+u))<<6)|unsigned(i));
                                            }
                                        }
                                    }
                                    result[half]=~0u;path[half]=0;
                                    if(valid && low!=~0u){
                                        unsigned edge=half?__ldg(dgrp+4096*r+v):((z>>12)&255);
                                        result[half]=(low>>6)+30*edge+7*__ldg(dgrp+4096*h+v)+((pot_m*s_pot[v])>>4);
                                        path[half]=(j?f_q[warp][low&63]:0ull)|(uint64_t(v)<<(16*j));
                                    }
                                }
                                sc=min(result[0],result[1]);
                                __syncwarp();
                                #pragma unroll
                                for(int k=0;k<2;k++){
                                    f_sc[warp][lane+k*32]=result[k];
                                    f_q[warp][lane+k*32]=path[k];
                                }
                                __syncwarp();
                            }
                        }
                        unsigned pred=__reduce_min_sync(0xffffffffu,sc);
                        if(!lane)s_beam_sc[warp]=pred;
                    }
                    __syncthreads();
                    if(!warp){
                        unsigned pred=lane<Roll?s_beam_sc[lane]:~0u;
                        unsigned sum=__reduce_add_sync(0xffffffffu,pred==~0u?0u:pred);
                        unsigned n=__reduce_add_sync(0xffffffffu,pred==~0u?0u:1u);
                        unsigned avg=sum/max(1u,n);
                        if(pred==~0u)pred=avg+350;
                        else if(pred>avg)pred=avg+(pred-avg)/3;

                        if(lane<16 && s_prop_cost[lane]!=~0u)s_prop_cost[lane]=s_prop_cost[lane]*2+pred;
                    }
                    __syncthreads();
                }
                // Publish new proposals only for unresolved chains.
                if (warp == 0) {
                    uint32_t pk = (lane < kQBeam) ? s_prop_cost[lane] : 0xffffffffu;
                    uint64_t pq = (lane < kQBeam) ? s_prop_quad[lane] : 0ull;
                    par32_warp_sort_beams(pk, pq, lane);
                    if (lane < kQProp) {
                        par32_st_gpu_u32(costs + c * kQProp + lane, pk);
                        par32_st_gpu_u64(quads + c * kQProp + lane, pq);
                    }
                }
            }
            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

            // Replicated deterministic adjudication eliminates the broadcast
            // barrier. Frozen chains retain their first-round slots.
            {
                if (tid < 32 * kQProp) {
                    const int i = tid;
                    s_scr.arb.cost[i & (kQProp - 1)][i / kQProp] = par32_ld_gpu_u32(costs + i);
                    s_scr.arb.quad[i & (kQProp - 1)][i / kQProp] = par32_ld_gpu_u64(quads + i);
                }
                __syncthreads();
                if (tid < 32) {
                    int ptr = 0; const bool frozen=!(activeMask&(1u<<lane)); bool done = frozen; uint64_t win_q = 0ull;
                    #pragma unroll 1
                    for (int it = 0; it < 32; ++it) {
                        if (!done) {
                            while (ptr < kQProp) {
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
                        if (!done && ptr < kQProp) {
                            const uint32_t pc = s_scr.arb.cost[ptr][lane];
                            if (pc != 0xffffffffu) {
                                // Regret: how expensive is losing this path?
                                // Count only alternatives independent of all its
                                // vertices and the paths already committed.
                                const uint64_t first=s_scr.arb.quad[ptr][lane];
                                unsigned gap=(s<30)?1800u:900u;
                                #pragma unroll 1
                                for(int l=ptr+1;l<kQProp;++l){
                                    const unsigned alt=s_scr.arb.cost[l][lane];
                                    if(alt==~0u || alt-pc>=gap)break;
                                    const uint64_t path=s_scr.arb.quad[l][lane];
                                    bool good=true;
                                    #pragma unroll 1
                                    for(int j=p0;j<4;++j){
                                        const uint16_t x=uint16_t(path>>(16*j));
                                        if(s_used[x] || x==uint16_t(first) || x==uint16_t(first>>16) ||
                                           x==uint16_t(first>>32) || x==uint16_t(first>>48)){good=false;break;}
                                    }
                                    if(good){gap=alt-pc;break;}
                                }
                                const unsigned bonus=s_balance[lane]/(s>=24?2:6)+gap*kRegret/8u;
                                key=((pc+2000000u-bonus)<<5)|unsigned(lane);
                            }
                        }
                        const uint32_t w = __reduce_min_sync(0xffffffffu, key);
                        if (w == 0xffffffffu) break;
                        __syncwarp();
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
                    const uint32_t rem = __ballot_sync(0xffffffffu, !done);
                    if (lane == 0) { s_rem = rem; s_nfree = 0; }
                    if (done && !frozen) {
                        #pragma unroll
                        for (int p = 0; p < 4; ++p) s_win[lane][p] = uint16_t(win_q >> (16 * p));
                    }
                }
                __syncthreads();

            }
        }
        if(s<31 || !c){
            // Repair collisions locally. The proposal buffer is now dead.
            // Compact free vertices once. The keys include vertex IDs, so the
            // order of reservations has no effect, even on equal distances.
            const uint32_t rem = s_rem;
            if (rem) {
                for (int v = tid; v < 4096; v += kQThreads) {
                    const unsigned mask = __ballot_sync(0xffffffffu, !s_used[v]);
                    unsigned start = 0;
                    if (lane == 0 && mask) start = atomicAdd(&s_nfree, unsigned(__popc(mask)));
                    start = __shfl_sync(0xffffffffu, start, 0);
                    if (mask & (1u << lane))
                        s_scr.free_v[start + __popc(mask & ((1u << lane) - 1u))] = uint16_t(v);
                }
                __syncthreads();
                #pragma unroll 1
                for (int p = p0; p < 4; ++p) {
                    const unsigned wi = (p == 1) ? W01 : (p == 2) ? W12 : (p == 3) ? W23 : 0;
                    for (int ch = warp; ch < 32; ch += kQBeam) {
                        if (!(rem & (1u << ch))) continue;
                        uint32_t a = ~0u, b = ~0u, d = ~0u, e = ~0u;
                        #pragma unroll 1
                        for (unsigned i = lane; i < s_nfree; i += 32) {
                            const unsigned v = s_scr.free_v[i];
                            if (s_used[v]) continue;
                            auto dist = [&](unsigned u) { return unsigned(dgrp[u * 4096u + v]); };
                            unsigned sc = (pot_m * s_pot[v]) >> 4;
                            if (p == 3) sc += uint32_t(W30) * dist(s_win[ch][0]);
                            if (p) sc += wi * dist(s_win[ch][p - 1]);
                            if (stg) sc += WR1 * dist(s_prev[ch][(p+3)&3]) + WID * dist(s_prev[ch][p]);
                            if (stg == 2) sc += WR1 * dist(s_first[ch][(p+1)&3]) + WID * dist(s_first[ch][p]);
                            par32_ins_top4((sc << 12) | v, a, b, d, e);
                        }
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            const uint32_t best = __reduce_min_sync(0xffffffffu, a);
                            if (lane == 0) s_choices[j][ch] = best;
                            if (a == best) { a = b; b = d; d = e; e = ~0u; }
                        }
                    }
                    __syncthreads();
                    if (warp == 0) {
                        bool pending = (rem & (1u << lane)) != 0;
                        int pos = 0;
                        #pragma unroll 1
                        for (int j = 0; j < 32; ++j) {
                            uint32_t k = ~0u;
                            while (pending && pos < 4) {
                                k = s_choices[pos][lane];
                                if (k == ~0u || !s_used[k & 4095u]) break;
                                ++pos;
                                k = ~0u;
                            }
                            const uint32_t best = __reduce_min_sync(0xffffffffu,
                                k == ~0u ? ~0u : ((k >> 12) << 5) | unsigned(lane));
                            if (best == ~0u) break;
                            __syncwarp();
                            if (lane == int(best & 31u)) {
                                s_win[lane][p] = uint16_t(k & 4095u);
                                s_used[k & 4095u] = 1u;
                                pending = false;
                            }
                            __syncwarp();
                        }
                        // At least one free vertex remains per unfilled position.
                        for (unsigned mask = __ballot_sync(0xffffffffu, pending); mask; mask &= mask - 1) {
                            unsigned vmin = ~0u;
                            for (unsigned i = lane; i < s_nfree; i += 32) {
                                const unsigned v = s_scr.free_v[i];
                                if (!s_used[v]) vmin = min(vmin, v);
                            }
                            const unsigned v = __reduce_min_sync(0xffffffffu, vmin);
                            __syncwarp();
                            if (lane == 0) {
                                s_win[__ffs(mask) - 1][p] = uint16_t(v);
                                s_used[v] = 1u;
                            }
                            __syncwarp();
                        }
                    }
                    __syncthreads();
                }
            }
            if (s == 31) {
                // The two color classes of the closing 4-paths are independent
                // sets. Reassign 64 individual vertices at once; varying the
                // parity of each chain lets vertices migrate between classes.
                auto slot=[](int i,int iter){
                    unsigned z=(i/2)*0x9e3779b9u+(iter/2)*0x6759bd13u+4u*0x71a9585u;
                    z=(z^(z>>16))*0x7feb352du;
                    return 2*i+((iter^int(z>>31))&1);
                };
                #pragma unroll 1
                for (int iter=0;iter<12;iter++) {
                    // Price the full chain before each closing assignment;
                    // use the row penalty to relieve the worst chains.
                    if(!warp){
                        unsigned score=s_balance[lane];
                        #pragma unroll 1
                        for(int j=0;j<4;j++){
                            const auto row=dgrp+(s_win[lane][j]<<12);
                            auto D=[&](int i){return int(__ldg(row+i));};
                            score+=30*(D(s_prev[lane][(j+3)&3])+D(s_first[lane][(j+1)&3]))
                                   +7*(D(s_prev[lane][j])+D(s_first[lane][j]));
                            if(j)score+=(j==1?32:j==2?23:30)*D(s_win[lane][j-1]);
                        }
                        int mean=__reduce_add_sync(0xffffffffu,score)/32;
                        s_choices[3][lane]=unsigned(2000+min(3000,max(-2000,3*(int(score)-mean))));
                    }
                    __syncthreads();
                    #pragma unroll 1
                    for (int idx=tid;idx<4096;idx+=kQThreads) {
                        int r=slot(idx>>6,iter),col=slot(idx&63,iter);
                        int ch=r>>2,p=r&3;
                        int v=s_win[col>>2][col&3];
                        auto D=[&](int i){return int(__ldg(dgrp+(v<<12)+i));};
                        int sc=30*(D(s_prev[ch][(p+3)&3])+D(s_first[ch][(p+1)&3]))
                              +7*(D(s_prev[ch][p])+D(s_first[ch][p]));
                        if(p)sc+=(p==1?32:p==2?23:30)*D(s_win[ch][p-1]);
                        if(p<3)sc+=(p==0?32:p==1?23:30)*D(s_win[ch][p+1]);
                        sc+=4500+(int(s_choices[3][ch])-2000)*(sc-15000)/10000;
                        s_scr.free_v[idx]=uint16_t(sc);
                    }
                    __syncthreads();
                    if(!warp){
                        // Two columns per lane, shortest augmenting paths
                        // with nonnegative reduced edge costs.
                        int price[2]={},row[2]={-1,-1};
                        auto fetch=[&](int a,int b,int j){
                            int x=__shfl_sync(0xffffffffu,a,j&31);
                            int y=__shfl_sync(0xffffffffu,b,j&31);
                            return j&32?y:x;
                        };
                        #pragma unroll 1
                        for(int root=0;root<64;++root){
                            int r=root,from=-1,offset=0;
                            int pred[2]={-1,-1},slack[2]={1<<25,1<<25};
                            bool settled[2]={false,false};
                            while(true){
                                unsigned best=~0u;
                                #pragma unroll
                                for(int j=0;j<2;++j){
                                    int k=lane+32*j;
                                    int val=s_scr.free_v[r*64+k]+price[j]-offset;
                                    if(!settled[j]){
                                        if(val<slack[j]){slack[j]=val;pred[j]=from;}
                                        best=min(best,unsigned(slack[j]*64+k));
                                    }
                                }
                                best=__reduce_min_sync(0xffffffffu,best);
                                from=best&63;
                                #pragma unroll
                                for(int j=0;j<2;++j){
                                    if(settled[j])price[j]+=int(best>>6);
                                    else slack[j]-=int(best>>6);
                                    settled[j]|=(lane+32*j==from);
                                }
                                r=fetch(row[0],row[1],from);
                                if(r<0)break;
                                offset=fetch(price[0],price[1],from)+s_scr.free_v[r*64+from];
                            }
                            while(from>=0){
                                int prev=fetch(pred[0],pred[1],from);
                                int next=fetch(row[0],row[1],prev);
                                #pragma unroll
                                for(int j=0;j<2;++j)if(from==lane+32*j)row[j]=prev<0?root:next;
                                from=prev;
                            }
                        }
                        s_choices[0][lane]=unsigned(row[0]);
                        s_choices[1][lane]=unsigned(row[1]);
                    }
                    __syncthreads();
                    int q=slot(tid&63,iter);
                    int v=s_win[q>>2][q&3];
                    __syncthreads();
                    if(tid<64){
                        int dst=slot(s_choices[warp][lane],iter);
                        s_win[dst>>2][dst&3]=v;
                    }
                    __syncthreads();
                }
            }
            if (tid < 32) {
                unsigned total=s?s_balance[lane]:0u;
                #pragma unroll 1
                for(int p=0;p<4;p++){
                    const uint8_t* row=dgrp+4096*s_win[lane][p];
                    if(p)total+=(p==1?32:p==2?23:30)*__ldg(row+s_win[lane][p-1]);
                    if(s)total+=30*__ldg(row+s_prev[lane][(p+3)&3])+7*__ldg(row+s_prev[lane][p]);
                }
                s_balance[lane]=total;
                #pragma unroll
                for (int p = 0; p < 4; ++p) {
                    const uint16_t v = s_win[lane][p];
                    s_prev[lane][p] = v;
                    if (s == 0) s_first[lane][p] = v;
                    if(!c)par32_st_gpu_u16(perm+size_t(grp)*4096u+par32_perm_idx(lane,s,p),v);
                    if(lane==c){s_cp[p]=v;if(!s)s_cf[p]=v;}
                }
            }
        }
        __syncthreads();
        if(!updateNow){
            if(tid<256)reinterpret_cast<uint4*>(s_pot)[tid]=par32_ld_gpu_u4(reinterpret_cast<const uint4*>(prices)+tid);
            __syncthreads();
        }
    }
    par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    // Reassign individual vertices across chains. In a pass, take one slot
    // per chain at every other step. Each 32-way assignment is independent:
    // both adjacent steps are frozen, as are the three other slots.
    auto* outperm = perm + size_t(grp)*4096u;
    #pragma unroll 1
    for(int pass=0; pass<6; ++pass) {
        if(c<4){
            int step = (2*c+25+(pass&1))&31;
            if(tid<128) {
                int ch=tid>>2, j=tid&3;
                s_prev[ch][j]=par32_ld_gpu_u16(outperm+par32_perm_idx(ch,(step+31)&31,j));
                s_win[ch][j]=par32_ld_gpu_u16(outperm+par32_perm_idx(ch,step,j));
                s_first[ch][j]=par32_ld_gpu_u16(outperm+par32_perm_idx(ch,(step+1)&31,j));
            }
            __syncthreads();
            #pragma unroll 1
            for(int sub=0;sub<4;sub++) {
                auto slot=[&](int ch){return (3*sub+(pass<2?0:((ch>>(pass/2-1))^(pass&1))))&3;};
                int v=s_win[lane][slot(lane)];
                for(int ch=warp;ch<32;ch+=kQBeam){
                    int j=slot(ch);
                    auto edge=[&](int a){return int(__ldg(dgrp+v*4096+a));};
                    int cost=30*(edge(s_prev[ch][(j+3)&3])+edge(s_first[ch][(j+1)&3]))
                            +7*(edge(s_prev[ch][j])+edge(s_first[ch][j]));
                    if(j) cost+=(j==1?32:j==2?23:30)*edge(s_win[ch][j-1]);
                    if(j<3) cost+=(j==0?32:j==1?23:30)*edge(s_win[ch][j+1]);
                    s_scr.base.lo[ch*32+lane]=uint16_t(cost);
                }
                __syncthreads();
                if(warp==0){
                    // Hungarian augmenting paths. Lane owns a column, v is
                    // its resident vertex and row its assigned chain.
                    int price=0, row=-1;
                    #pragma unroll 1
                    for(int root=0;root<32;root++){
                        int r=root,from=-1,pred=-1,offset=0,slack=1<<24;
                        bool settled=false;
                        while(true){
                            int cost=int(s_scr.base.lo[32*r+lane])+price-offset;
                            if(!settled && cost<slack){slack=cost;pred=from;}
                            unsigned next=__reduce_min_sync(0xffffffffu,
                                settled?~0u:((unsigned(slack)<<5)|unsigned(lane)));
                            int delta=next>>5;
                            if(settled)price+=delta;else slack-=delta;
                            from=next&31;
                            settled|=lane==from;
                            r=__shfl_sync(0xffffffffu,row,from);
                            if(r<0)break;
                            offset=__shfl_sync(0xffffffffu,price,from)+int(s_scr.base.lo[32*r+from]);
                        }
                        while(from>=0){
                            const int prev=__shfl_sync(0xffffffffu,pred,from);
                            const int other=__shfl_sync(0xffffffffu,row,prev&31);
                            if(lane==from)row=prev<0?root:other;
                            from=prev;
                        }
                    }
                    s_win[row][slot(row)]=uint16_t(v);
                }
                __syncthreads();
            }
            if(tid<128) par32_st_gpu_u16(outperm+par32_perm_idx(tid>>2,step,tid&3),s_win[tid>>2][tid&3]);
        }
        par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    }
    // Phase 6. With the chain frozen, no more grid synchronization is
    // required. Store the strict upper triangle only (8,128 bytes).
    if(tid<128){
        s_win[tid>>2][tid&3]=par32_ld_gpu_u16(outperm+par32_perm_idx(c,tid>>2,tid&3));
        s_used[tid]=uint8_t(tid);
    }
    __syncthreads();
    auto vertex=[&](int i){return int(s_win[i>>2][i&3]);};
    auto tri=[](int a,int b){return a*(255-a)/2+b-a-1;};
    #pragma unroll 1
    for(int id=tid;id<16384;id+=512){
        int a=id>>7,b=id&127;
        if(a<b)s_scr.tri[tri(a,b)]=__ldg(dgrp+4096*vertex(a)+vertex(b));
    }
    __syncthreads();
    auto D=[&](int a,int b){return int(s_scr.tri[tri(min(a,b),max(a,b))]);};
    auto at=[&](int t,int j){return int(s_used[4*(t&31)+(j&3)]);};
    // Adjacent steps are never changed concurrently. Each half sweep
    // evaluates all 24 orderings of the four resident chain indices.
    #pragma unroll 1
    for(int pass=0;pass<4;pass++){
        const int t=2*warp+(pass&1);
        auto slot=[](int u,int j){
            int a=u/6,b=(u%6)/2;
            b+=b>=a;
            int k=(u&1)^(j==3);
            k+=k>=min(a,b);
            k+=k>=max(a,b);
            return j==0?a:j==1?b:k;
        };
        unsigned cost=0;
        int last=0;
        #pragma unroll 1
        for(int j=0;j<4;j++){
            int v=at(t,slot(lane<24?lane:0,j));
            cost+=30*(D(v,at(t-1,j+3))+D(v,at(t+1,j+1)))
                 +7*(D(v,at(t-1,j))+D(v,at(t+1,j)));
            if(j)cost+=(j==1?32:j==2?23:30)*D(last,v);
            last=v;
        }
        unsigned best=__reduce_min_sync(0xffffffffu,lane<24?cost*32u+lane:~0u)&31;
        int v=at(t,slot(best,lane&3));
        __syncwarp();
        if(lane<4)s_used[4*t+lane]=uint8_t(v);
        __syncthreads();
    }
    // A segment reversal also reflects each enclosed quad, preserving
    // every interior link. Prefix sums give the change in path weights.
    auto link=[&](int a,int b,bool flipA,bool flipB){
        int sum=0;
        #pragma unroll 1
        for(int j=0;j<4;j++){
            int v=at(a,flipA?3-j:j);
            sum+=30*D(v,at(b,flipB?2-j:j+1))+7*D(v,at(b,flipB?3-j:j));
        }
        return sum;
    };
    if(!warp){
        int delta=2*(D(at(lane,2),at(lane,3))-D(at(lane,0),at(lane,1)));
        s_choices[0][lane]=unsigned(1024+delta);
        s_choices[1][lane]=unsigned(link(lane,lane+1,false,false));
    }
    __syncthreads();
    if(!tid){
        int prefix=0;
        #pragma unroll 1
        for(int i=0;i<32;i++){
            s_choices[2][i]=unsigned(prefix+32768);
            prefix+=int(s_choices[0][i])-1024;
        }
        s_rem=unsigned(prefix+32768);
        s_nfree=unsigned(131072+min(0,prefix))*1024u;
    }
    __syncthreads();
    unsigned key=~0u;
    #pragma unroll 1
    for(int i=warp;i<31;i+=16){
        const int a=lane,b=(a+i)&31;
        int diff=int(s_choices[2][(b+1)&31])-int(s_choices[2][a]);
        if(b<a||b==31)diff+=int(s_rem)-32768;
        diff+=link(a-1,b,false,true)+link(a,b+1,true,false)
              -int(s_choices[1][(a+31)&31])-int(s_choices[1][b]);
        key=min(key,unsigned(131072+diff)*1024u+unsigned(1+i*32+a));
    }
    key=__reduce_min_sync(0xffffffffu,key);
    if(!lane)atomicMin(&s_nfree,key);
    __syncthreads();
    if(tid<128){
        int sel=int(s_nfree&1023u)-1;
        int start=sel<0?0:4*(sel&31);
        int length=sel<0?(s_rem<32768?128:0):4*(1+(sel>>5));
        int offset=(tid+128-start)&127;
        int src=offset<length?(start+length-1-offset)&127:tid;
        par32_st_gpu_u16(outperm+par32_perm_idx(c,tid>>2,tid&3),uint16_t(vertex(s_used[src])));
    }

}

template<int W01 = 36, int W12 = 31, int W23 = 35, int W30 = 16, int WR1 = 30, int WID = 7, int POT_NUM = 80>
inline bool query_par32_qb8_pot_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, par32_beam_pot_persistent_kernel<W01, W12, W23, W30, WR1, WID, POT_NUM>, kQThreads, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int W01 = 36, int W12 = 31, int W23 = 35, int W30 = 16, int WR1 = 30, int WID = 7, int POT_NUM = 80, int N_LAYERS = 4, int WAVES = 1>
inline void launch_par32_qb8_pot(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                                 bool all4_ok, bool two_ok, cudaStream_t st) {
    if constexpr (POT_NUM > 0) {
        soft_pot_scan_kernel<<<dim3(4096 / 8, N_LAYERS), 256, 0, st>>>(dist_u8, ws->used_flags);
    }
    cudaMemsetAsync(ws->topk + kPar32SyncOff, 0, size_t(N_LAYERS) * 64u * sizeof(uint32_t), st);
    if (WAVES == 1 && all4_ok) {
        par32_beam_pot_persistent_kernel<W01, W12, W23, W30, WR1, WID, POT_NUM><<<dim3(32, N_LAYERS), kQThreads, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (N_LAYERS == 4 && two_ok) {
        // Run layers (2,3) first while warmest in L2 from BMMA, then (0,1).
        par32_beam_pot_persistent_kernel<W01, W12, W23, W30, WR1, WID, POT_NUM><<<dim3(32, 2), kQThreads, 0, st>>>(dist_u8, ws, perm, 2);
        par32_beam_pot_persistent_kernel<W01, W12, W23, W30, WR1, WID, POT_NUM><<<dim3(32, 2), kQThreads, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            par32_beam_pot_persistent_kernel<W01, W12, W23, W30, WR1, WID, POT_NUM><<<dim3(32, 1), kQThreads, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

// =========================================================================
// Persistent K8 cycle packing and 32 D4 chains. Each of the 32 CTAs
// per layer owns 128 rows until the quad packing phase completes.
// =========================================================================

__device__ __forceinline__ uint8_t par32_ld_gpu_u8(const uint8_t* p) {
    uint16_t v;
    asm volatile("ld.relaxed.gpu.global.u8 %0, [%1];" : "=h"(v) : "l"(p) : "memory");
    return uint8_t(v);
}

template<int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8>
__global__ void __launch_bounds__(256, 2)
par32_parc4_d4_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                 Workspace* __restrict__ ws,
                                 uint16_t* __restrict__ perm,
                                 int grp_offset) {
    union SharedBuf {
        struct {
            uint32_t top[32][128];  // CTA-local lists, unit stride in compact
            uint8_t  used[4096];    //  4,096 B
            uint32_t wbest[2][8];   //     64 B
        } p1;
        struct {
            uint32_t tail[4096];    // 16,384 B (packed [dr0,dr1,dr2,dr3])
            uint32_t wtop[8][8];    //    256 B
            uint32_t top8[8];       //     32 B
        } d4;
        struct {
            uint32_t owner[1024];    // rank, score and chain for this step
            uint32_t arb_c[8][33];  //  1,056 B
            uint16_t rq[32];        //     64 B
            uint32_t mat[32][33];   //  4,224 B
        } cl;
    };
    __shared__ __align__(16) SharedBuf smem;

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int g0   = grp * 4096;
    const int gq0  = grp * 1024;
    const int gch  = grp * 32 + c;

    const uint8_t* dgrp  = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint8_t*  ugrp       = ws->used_flags + size_t(g0);
    uint8_t*  ccnt_grp   = ws->comp_cnt   + size_t(g0);
    uint16_t* pgrp       = ws->pot        + size_t(g0);
    uint32_t* cnb_grp    = ws->comp_nb    + size_t(g0) * 8u; // compact K=8 stride -> 128 KiB/layer
    uint64_t* clm_grp    = ws->claim      + size_t(g0);
    uint64_t* pkey_grp   = ws->prop_key   + size_t(g0);
    uint64_t* pabcd_grp  = ws->prop_abcd  + size_t(g0);

    uint32_t* bar_cnt    = ws->bar_sync + grp * 64 + 0;
    uint32_t* bar_sense  = ws->bar_sync + grp * 64 + 32;
    uint32_t local_sense = 0u;

    // -------------------------------------------------------------------------
    // Phase 0: Clear used_flags[0..4095], quad_cnt[grp], and local smem.p1.used
    // -------------------------------------------------------------------------
    if (tid < 128) par32_st_gpu_u8(ugrp + c * 128 + tid, 0u);
    if (c == 0 && tid == 0) par32_st_gpu_u32(&ws->quad_cnt[grp], 0u);
    reinterpret_cast<uint4*>(smem.p1.used)[tid] = make_uint4(0u, 0u, 0u, 0u);
    __syncthreads();

    // Coalesced Top-32 extractor helper for CTA c's 128 rows (16 rows/warp, __vcmpltu4 fast path).
    auto extract_topk32 = [&](bool check_used) {
        const uint32_t* su32 = reinterpret_cast<const uint32_t*>(smem.p1.used);
        #pragma unroll 1
        for (int ri = 0; ri < 16; ++ri) {
            const int row = c * 128 + warp * 16 + ri;
            if (check_used && smem.p1.used[row]) continue;
            const uint32_t* drow32 = reinterpret_cast<const uint32_t*>(dgrp + size_t(row) * 4096u);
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

            for (int ch = 0; ch < 32; ++ch) {
                const int col0 = ch * 128 + lane * 4;
                const uint32_t w = __ldg(drow32 + ch * 32 + lane);
                const uint32_t lt = __vcmpltu4(w, r3_splat);
                if (lt) {
                    const uint32_t u4 = check_used ? su32[ch * 32 + lane] : 0u;
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        const uint32_t sh = b * 8u;
                        if ((lt >> sh) & 0xffu) {
                            const int col = col0 + b;
                            if (col != row && (!check_used || (((u4 >> sh) & 0xffu) == 0u))) {
                                ins((((w >> sh) & 0xffu) << 12) | uint32_t(col));
                            }
                        }
                    }
                }
            }

            #pragma unroll
            for (int k = 0; k < 32; ++k) {
                const uint32_t mn = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) smem.p1.top[k][row & 127] = mn;
                if (r0 == mn) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
            }
        }
        __syncthreads();
    };

    // -------------------------------------------------------------------------
    // Phase 1: Initial Top-32 extraction (0 global barriers needed before rd==0)
    // -------------------------------------------------------------------------
    extract_topk32(false);

    // -------------------------------------------------------------------------
    // Phase 2: K=8, R_POT=3, candidate ranks sum to at most 10
    // -------------------------------------------------------------------------
    #pragma unroll 1
    for (int rd = 0; rd < ROUNDS; ++rd) {
        if (rd > 0) {
            reinterpret_cast<uint4*>(smem.p1.used)[tid] =
                par32_ld_gpu_u4(reinterpret_cast<const uint4*>(ugrp) + tid);
            __syncthreads();
            if ((REF1 > 0 && rd == REF1) || (REF2 > 0 && rd == REF2)) {
                extract_topk32(true);
            }
        }

        // Step 2a: Compact alive top-8 neighbors & dual potential pot[u] = sum(top 3 alive)
        if (tid < 128) {
            const int u = c * 128 + tid;
            par32_st_gpu_u64(clm_grp + u, ~0ull);
            if (smem.p1.used[u]) {
                par32_st_gpu_u8(ccnt_grp + u, 0u);
                par32_st_gpu_u16(pgrp + u, 0u);
            } else {
                uint32_t* dst = cnb_grp + size_t(u) * 8u;
                int cnt = 0, pcnt = 0, sum_d = 0, last_d = 160;
                for (int i = 0; i < 32 && cnt < 8; ++i) {
                    const uint32_t e = smem.p1.top[i][tid];
                    if (e == 0xffffffffu) break;
                    const int v = int(e & 4095u);
                    if (!smem.p1.used[v]) {
                        par32_st_gpu_u32(dst + cnt, e);
                        ++cnt;
                        if (pcnt < 3) {
                            const int d = int(e >> 12);
                            last_d = d; sum_d += d; ++pcnt;
                        }
                    }
                }
                while (pcnt < 3) { sum_d += last_d; ++pcnt; }
                par32_st_gpu_u8(ccnt_grp + u, uint8_t(cnt));
                par32_st_gpu_u16(pgrp + u, uint16_t(sum_d));
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 2b. Each lane owns a (c,d) pair in each half. The four
        // eight-lane groups fetch contiguous lists, then share a via shuffle.
        const int di = lane & 7;
        #pragma unroll 1
        for (int ri = 0; ri < 16; ++ri) {
            const int b = c * 128 + warp * 16 + ri;
            if (smem.p1.used[b]) {
                if (lane == 0) par32_st_gpu_u64(pkey_grp + b, ~0ull);
                continue;
            }
            const int nb = int(par32_ld_gpu_u8(ccnt_grp + b));
            const int pb = int(par32_ld_gpu_u16(pgrp + b));
            const uint32_t e = lane < nb
                ? par32_ld_gpu_u32(cnb_grp + size_t(b) * 8u + lane) : 0u;
            const int v = int(e & 4095u), dist = int(e >> 12);
            const int price = lane < nb ? int(par32_ld_gpu_u16(pgrp + v)) : 0;
            const int count = lane < nb ? int(par32_ld_gpu_u8(ccnt_grp + v)) : 0;
            int best_score = 0x3fffffff, best_a = -1, best_c = -1, best_d = -1;
            #pragma unroll 1
            for (int half = 0; half < nb; half += 4) {
                const int ci = half + (lane >> 3);
                const int cv = __shfl_sync(0xffffffffu, v, ci);
                const int dbc = __shfl_sync(0xffffffffu, dist, ci);
                const int pc = __shfl_sync(0xffffffffu, price, ci);
                const int nc = __shfl_sync(0xffffffffu, count, ci);
                const uint32_t cd = di < nc
                    ? par32_ld_gpu_u32(cnb_grp + size_t(cv) * 8u + di) : 0u;
                const int dv = int(cd & 4095u), dcd = int(cd >> 12);
                const bool valid = di < nc && dv != b && ci + di <= 10;
                const int pd = valid ? int(par32_ld_gpu_u16(pgrp + dv)) : 0;
                #pragma unroll
                for (int ai = 0; ai < 8; ++ai) {
                    const int av  = __shfl_sync(0xffffffffu, v, ai);
                    const int dab = __shfl_sync(0xffffffffu, dist, ai);
                    const int pa  = __shfl_sync(0xffffffffu, price, ai);
                    if (valid && ai < nb && ai != ci && dv != av && ai + ci + di <= 10) {
                        const int dda = int(__ldg(dgrp + size_t(av) * 4096u + dv));
                        // Let the longest edge take the cold position. Mean weight 16.
                        const int peak = max(max(dab, dbc), max(dcd, dda));
                        const int cycle = 17 * (dab + dbc + dcd + dda) - 4 * peak;
                        const int score = 3 * cycle - 16 * (pa + pb + pc + pd);
                        if (score < best_score) {
                            best_score = score;
                            best_a = av; best_c = cv; best_d = dv;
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
                    par32_st_gpu_u64(pkey_grp + b, key);
                    par32_st_gpu_u64(pabcd_grp + b,
                        uint64_t(best_a) | (uint64_t(b) << 16) | (uint64_t(best_c) << 32) | (uint64_t(best_d) << 48));
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp + best_a), (unsigned long long)key);
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp + b),      (unsigned long long)key);
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp + best_c), (unsigned long long)key);
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp + best_d), (unsigned long long)key);
                }
            } else if (lane == 0) {
                par32_st_gpu_u64(pkey_grp + b, ~0ull);
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 2c: Accept vertex-disjoint winning 4-cycles directly into ws->q_verts
        if (tid < 128) {
            const int b = c * 128 + tid;
            const uint64_t key = par32_ld_gpu_u64(pkey_grp + b);
            if (key != ~0ull) {
                const uint64_t pk = par32_ld_gpu_u64(pabcd_grp + b);
                const uint16_t a  = uint16_t(pk & 0xffffu);
                const uint16_t bb = uint16_t((pk >> 16) & 0xffffu);
                const uint16_t cv = uint16_t((pk >> 32) & 0xffffu);
                const uint16_t dv = uint16_t((pk >> 48) & 0xffffu);
                if (par32_ld_gpu_u64(clm_grp + a)  == key &&
                    par32_ld_gpu_u64(clm_grp + bb) == key &&
                    par32_ld_gpu_u64(clm_grp + cv) == key &&
                    par32_ld_gpu_u64(clm_grp + dv) == key) {
                    par32_st_gpu_u8(ugrp + a,  1u);
                    par32_st_gpu_u8(ugrp + bb, 1u);
                    par32_st_gpu_u8(ugrp + cv, 1u);
                    par32_st_gpu_u8(ugrp + dv, 1u);
                    const uint32_t q = atomicAdd(&ws->quad_cnt[grp], 1u);
                    uint16_t* qdst = ws->q_verts + (size_t(gq0) + q) * 4u;
                    par32_st_gpu_u16(qdst + 0, a);
                    par32_st_gpu_u16(qdst + 1, bb);
                    par32_st_gpu_u16(qdst + 2, cv);
                    par32_st_gpu_u16(qdst + 3, dv);
                }
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
    }

    // -------------------------------------------------------------------------
    // Phase 3a: CTA-0 vectorized uint4 tail (~13 remaining quads)
    // -------------------------------------------------------------------------
    if (c == 0) {
        const uint4 u16 = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(ugrp) + tid);
        uint32_t umask = 0u;
        #pragma unroll
        for (int b = 0; b < 4; ++b) {
            if ((u16.x >> (b * 8)) & 0xffu) umask |= (1u << (0 + b));
            if ((u16.y >> (b * 8)) & 0xffu) umask |= (1u << (4 + b));
            if ((u16.z >> (b * 8)) & 0xffu) umask |= (1u << (8 + b));
            if ((u16.w >> (b * 8)) & 0xffu) umask |= (1u << (12 + b));
        }
        const uint32_t base_v = uint32_t(tid) * 16u;

        auto block_min_p1 = [&](uint32_t v, int slot) -> uint32_t {
            v = __reduce_min_sync(0xffffffffu, v);
            if (lane == 0) smem.p1.wbest[slot][warp] = v;
            __syncthreads();
            const uint32_t wv = (lane < 8) ? smem.p1.wbest[slot][lane] : 0xffffffffu;
            return __reduce_min_sync(0xffffffffu, wv);
        };

        auto best_u4_1 = [&](const uint4& vv, uint32_t um) -> uint32_t {
            uint32_t best = 0xffffffffu;
            if (um == 0xffffu) return best;
            const uint32_t words[4] = {vv.x, vv.y, vv.z, vv.w};
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                const uint32_t m4 = (um >> (w * 4)) & 0xfu;
                if (m4 == 0xfu) continue;
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    if (!(m4 & (1u << b))) {
                        const uint32_t d = (words[w] >> (b * 8)) & 0xffu;
                        best = min(best, (d << 12) | (base_v + uint32_t(w * 4 + b)));
                    }
                }
            }
            return best;
        };

        const int q_start = int(par32_ld_gpu_u32(&ws->quad_cnt[grp]));
        #pragma unroll 1
        for (int q = q_start; q < 1024; ++q) {
            const uint32_t cand = (umask != 0xffffu)
                ? (base_v + uint32_t(__ffs(int(~umask)) - 1)) : 0xffffffffu;
            const int av = int(block_min_p1(cand, 0) & 4095u);
            if ((av >> 4) == tid) umask |= (1u << (av & 15));

            const uint4 va = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(av) * 4096u) + tid);
            const int bv = int(block_min_p1(best_u4_1(va, umask), 1) & 4095u);
            if ((bv >> 4) == tid) umask |= (1u << (bv & 15));

            const uint4 vb = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(bv) * 4096u) + tid);
            const int cv = int(block_min_p1(best_u4_1(vb, umask), 0) & 4095u);
            if ((cv >> 4) == tid) umask |= (1u << (cv & 15));

            const uint4 vc = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(cv) * 4096u) + tid);
            uint32_t best_d = 0xffffffffu;
            if (umask != 0xffffu) {
                const uint32_t wc[4] = {vc.x, vc.y, vc.z, vc.w};
                const uint32_t wa[4] = {va.x, va.y, va.z, va.w};
                #pragma unroll
                for (int w = 0; w < 4; ++w) {
                    const uint32_t m4 = (umask >> (w * 4)) & 0xfu;
                    if (m4 == 0xfu) continue;
                    #pragma unroll
                    for (int b = 0; b < 4; ++b) {
                        if (!(m4 & (1u << b))) {
                            const uint32_t dc = (wc[w] >> (b * 8)) & 0xffu;
                            const uint32_t da = (wa[w] >> (b * 8)) & 0xffu;
                            const uint32_t sc = uint32_t(W23) * dc + uint32_t(W30) * da;
                            best_d = min(best_d, (sc << 12) | (base_v + uint32_t(w * 4 + b)));
                        }
                    }
                }
            }
            const int dv = int(block_min_p1(best_d, 1) & 4095u);
            if ((dv >> 4) == tid) umask |= (1u << (dv & 15));

            if (tid == 0) {
                uint16_t* qdst = ws->q_verts + (size_t(gq0) + q) * 4u;
                par32_st_gpu_u16(qdst + 0, uint16_t(av));
                par32_st_gpu_u16(qdst + 1, uint16_t(bv));
                par32_st_gpu_u16(qdst + 2, uint16_t(cv));
                par32_st_gpu_u16(qdst + 3, uint16_t(dv));
            }
        }
    }

    par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

    // -------------------------------------------------------------------------
    // Phase 3b: Parallel 32-CTA D4 Init (32 quads/CTA, exact 4-edge W01/W12/W23/W30)
    // -------------------------------------------------------------------------
    if (tid < 32) {
        const int q = c * 32 + tid;
        const int gq = gq0 + q;
        const uint16_t* qsrc = ws->q_verts + size_t(gq) * 4u;
        const uint16_t a0 = par32_ld_gpu_u16(qsrc + 0);
        const uint16_t a1 = par32_ld_gpu_u16(qsrc + 1);
        const uint16_t a2 = par32_ld_gpu_u16(qsrc + 2);
        const uint16_t a3 = par32_ld_gpu_u16(qsrc + 3);

        const uint32_t e0 = __ldg(dgrp + size_t(a0) * 4096u + a1);
        const uint32_t e1 = __ldg(dgrp + size_t(a1) * 4096u + a2);
        const uint32_t e2 = __ldg(dgrp + size_t(a2) * 4096u + a3);
        const uint32_t e3 = __ldg(dgrp + size_t(a3) * 4096u + a0);
        const uint32_t r0 = uint32_t(W01) * e0 + uint32_t(W12) * e1 + uint32_t(W23) * e2 + uint32_t(W30) * e3;
        const uint32_t r1 = uint32_t(W01) * e1 + uint32_t(W12) * e2 + uint32_t(W23) * e3 + uint32_t(W30) * e0;
        const uint32_t r2 = uint32_t(W01) * e2 + uint32_t(W12) * e3 + uint32_t(W23) * e0 + uint32_t(W30) * e1;
        const uint32_t r3 = uint32_t(W01) * e3 + uint32_t(W12) * e0 + uint32_t(W23) * e1 + uint32_t(W30) * e2;
        const uint32_t r4 = uint32_t(W01) * e3 + uint32_t(W12) * e2 + uint32_t(W23) * e1 + uint32_t(W30) * e0;
        const uint32_t r5 = uint32_t(W01) * e0 + uint32_t(W12) * e3 + uint32_t(W23) * e2 + uint32_t(W30) * e1;
        const uint32_t r6 = uint32_t(W01) * e1 + uint32_t(W12) * e0 + uint32_t(W23) * e3 + uint32_t(W30) * e2;
        const uint32_t r7 = uint32_t(W01) * e2 + uint32_t(W12) * e1 + uint32_t(W23) * e0 + uint32_t(W30) * e3;

        const uint32_t mv = min(min(min((r0 << 3) | 0u, (r1 << 3) | 1u), min((r2 << 3) | 2u, (r3 << 3) | 3u)),
                                min(min((r4 << 3) | 4u, (r5 << 3) | 5u), min((r6 << 3) | 6u, (r7 << 3) | 7u)));
        const uint32_t mn = mv >> 3, init_ori = mv & 7u;
        // An inflexible quad is harder to fit later. Discount half its
        // mean orientation penalty. A common shift keeps packed costs unsigned.
        static_assert(W01 == 35 && W12 == 31 && W23 == 34 && W30 == 24);
        static_assert(WR1 == 11 && WID == 3);
        // Any two rotations differ by at most (11+3)*255. Discount <=1785.
        const uint32_t shift = 2048u - ((r0+r1+r2+r3+r4+r5+r6+r7 - 8u*mn) >> 4);
        par32_st_gpu_u16(pgrp + q, uint16_t(shift)); // retired prices, for close only
        uint16_t* pi = ws->q_pi + size_t(gq) * 8u;
        par32_st_gpu_u16(pi + 0, uint16_t(r0 - mn + shift)); par32_st_gpu_u16(pi + 1, uint16_t(r1 - mn + shift));
        par32_st_gpu_u16(pi + 2, uint16_t(r2 - mn + shift)); par32_st_gpu_u16(pi + 3, uint16_t(r3 - mn + shift));
        par32_st_gpu_u16(pi + 4, uint16_t(r4 - mn + shift)); par32_st_gpu_u16(pi + 5, uint16_t(r5 - mn + shift));
        par32_st_gpu_u16(pi + 6, uint16_t(r6 - mn + shift)); par32_st_gpu_u16(pi + 7, uint16_t(r7 - mn + shift));

        if (q < 32) {
            par32_st_gpu_u8(ws->q_used + gq, 1u);
            const int d4_step = (init_ori & 4) ? -1 : 1, d4_start = int(init_ori & 3u);
            auto pick4 = [&](int idx) -> uint16_t {
                return (idx == 0) ? a0 : ((idx == 1) ? a1 : ((idx == 2) ? a2 : a3));
            };
            const uint16_t q0 = pick4(d4_start);
            const uint16_t q1 = pick4((d4_start + d4_step) & 3);
            const uint16_t q2 = pick4((d4_start + 2 * d4_step) & 3);
            const uint16_t q3 = pick4((d4_start + 3 * d4_step) & 3);
            const int gch0 = grp * 32 + q;
            par32_st_gpu_u16(ws->ch_prev + gch0 * 4 + 0, q0);
            par32_st_gpu_u16(ws->ch_prev + gch0 * 4 + 1, q1);
            par32_st_gpu_u16(ws->ch_prev + gch0 * 4 + 2, q2);
            par32_st_gpu_u16(ws->ch_prev + gch0 * 4 + 3, q3);
            par32_st_gpu_u16(ws->ch_first + gch0 * 4 + 0, q0);
            par32_st_gpu_u16(ws->ch_first + gch0 * 4 + 1, q1);
            par32_st_gpu_u16(ws->ch_first + gch0 * 4 + 2, q2);
            par32_st_gpu_u16(ws->ch_first + gch0 * 4 + 3, q3);
            const int slot0 = (q >> 1) * 64 + (q & 1);
            perm[g0 + 4 * slot0 + 0] = q0;
            perm[g0 + 4 * slot0 + 1] = q1;
            perm[g0 + 4 * slot0 + 2] = q2;
            perm[g0 + 4 * slot0 + 3] = q3;
        } else {
            par32_st_gpu_u8(ws->q_used + gq, 0u);
        }
    }

    par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

    // -------------------------------------------------------------------------
    // Phase 4: Persistent 32-Chain Par32-D4 (s = 1..30) + CTA-0 32x32 Close
    // -------------------------------------------------------------------------
    const uint8_t*  qused_g = ws->q_used  + gq0;
    uint8_t*        qused_w = ws->q_used  + gq0;
    const uint16_t* qv_base = ws->q_verts + gq0 * 4;
    const uint16_t* pi_base = ws->q_pi    + gq0 * 8;

    auto store_pack4 = [&](int dst_q4, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
        const uint32_t t01_lo = __byte_perm(w0, w1, 0x5140u);
        const uint32_t t23_lo = __byte_perm(w2, w3, 0x5140u);
        const uint32_t t01_hi = __byte_perm(w0, w1, 0x7362u);
        const uint32_t t23_hi = __byte_perm(w2, w3, 0x7362u);
        reinterpret_cast<uint4*>(smem.d4.tail)[dst_q4] = make_uint4(
            __byte_perm(t01_lo, t23_lo, 0x5410u),
            __byte_perm(t01_lo, t23_lo, 0x7632u),
            __byte_perm(t01_hi, t23_hi, 0x5410u),
            __byte_perm(t01_hi, t23_hi, 0x7632u));
    };

    #pragma unroll 1
    for (int s = 1; s <= 30; ++s) {
        // Step 4a: All 32 CTAs evaluate 1024 quads against ch_prev[c]
        const uint16_t pr0 = par32_ld_gpu_u16(ws->ch_prev + gch * 4 + 0);
        const uint16_t pr1 = par32_ld_gpu_u16(ws->ch_prev + gch * 4 + 1);
        const uint16_t pr2 = par32_ld_gpu_u16(ws->ch_prev + gch * 4 + 2);
        const uint16_t pr3 = par32_ld_gpu_u16(ws->ch_prev + gch * 4 + 3);
        const uint4 v0 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr0) * 4096u) + tid);
        const uint4 v1 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr1) * 4096u) + tid);
        const uint4 v2 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr2) * 4096u) + tid);
        const uint4 v3 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr3) * 4096u) + tid);
        store_pack4(tid * 4 + 0, v0.x, v1.x, v2.x, v3.x);
        store_pack4(tid * 4 + 1, v0.y, v1.y, v2.y, v3.y);
        store_pack4(tid * 4 + 2, v0.z, v1.z, v2.z, v3.z);
        store_pack4(tid * 4 + 3, v0.w, v1.w, v2.w, v3.w);
        __syncthreads();

        uint32_t r0 = 0xffffffffu, r1 = 0xffffffffu, r2 = 0xffffffffu, r3 = 0xffffffffu;
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            const int q = tid + m * 256;
            if (!par32_ld_gpu_u8(qused_g + q)) {
                const uint64_t quad = par32_ld_gpu_u64(reinterpret_cast<const uint64_t*>(qv_base) + q);
                const uint16_t a0 = uint16_t(quad), a1 = uint16_t(quad >> 16);
                const uint16_t a2 = uint16_t(quad >> 32), a3 = uint16_t(quad >> 48);
                auto sc_of = [&](uint16_t ak, uint32_t& o0, uint32_t& o1, uint32_t& o2, uint32_t& o3) {
                    const uint32_t pk = smem.d4.tail[ak];
                    const uint32_t dr0 = pk & 255u, dr1 = (pk >> 8) & 255u;
                    const uint32_t dr2 = (pk >> 16) & 255u, dr3 = pk >> 24;
                    o0 = uint32_t(WR1) * dr3 + uint32_t(WID) * dr0;
                    o1 = uint32_t(WR1) * dr0 + uint32_t(WID) * dr1;
                    o2 = uint32_t(WR1) * dr1 + uint32_t(WID) * dr2;
                    o3 = uint32_t(WR1) * dr2 + uint32_t(WID) * dr3;
                };
                uint32_t s00, s10, s20, s30, s01, s11, s21, s31, s02, s12, s22, s32, s03, s13, s23, s33;
                sc_of(a0, s00, s10, s20, s30); sc_of(a1, s01, s11, s21, s31);
                sc_of(a2, s02, s12, s22, s32); sc_of(a3, s03, s13, s23, s33);
                const uint4 pv = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pi_base) + q);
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
                par32_ins_top4(((bv >> 3) << 13) | (uint32_t(q) << 3) | (bv & 7u), r0, r1, r2, r3);
            }
        }

        // 1-barrier warp top-8 -> Warp-0 8-way merge -> 2x STG.E.128
        #pragma unroll
        for (int k = 0; k < 8; ++k) {
            const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
            if (lane == 0) smem.d4.wtop[warp][k] = wm;
            if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
        }
        __syncthreads();
        if (warp == 0) {
            int wptr = 0;
            uint32_t cur = (lane < 8) ? smem.d4.wtop[lane][0] : 0xffffffffu;
            #pragma unroll
            for (int k = 0; k < 8; ++k) {
                const uint32_t bm = __reduce_min_sync(0xffffffffu, cur);
                if (lane == 0) smem.d4.top8[k] = bm;
                if (bm != 0xffffffffu && lane < 8 && cur == bm) {
                    ++wptr;
                    cur = (wptr < 8) ? smem.d4.wtop[lane][wptr] : 0xffffffffu;
                }
            }
            if (lane == 0) {
                uint4* out4 = reinterpret_cast<uint4*>(ws->cands + gch * 8);
                par32_st_gpu_u4(out4 + 0, make_uint4(smem.d4.top8[0], smem.d4.top8[1], smem.d4.top8[2], smem.d4.top8[3]));
                par32_st_gpu_u4(out4 + 1, make_uint4(smem.d4.top8[4], smem.d4.top8[5], smem.d4.top8[6], smem.d4.top8[7]));
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 4b. One parallel auction per proposal rank. A later
        // rank cannot displace an earlier winner, even on a cost tie.
        if (c == 0) {
            smem.cl.arb_c[tid & 7][tid >> 3] = par32_ld_gpu_u32(ws->cands + grp * 256 + tid);
            #pragma unroll
            for (int j = 0; j < 4; ++j) smem.cl.owner[tid + j * 256] = 0xffffffffu;
            __syncthreads();
            if (tid < 32) {
                int win_q = -1, win_ori = 0;
                for (unsigned k = 0; k < 8 && __any_sync(0xffffffffu, win_q < 0); ++k) {
                    const uint32_t v = smem.cl.arb_c[k][lane];
                    const int q = int((v >> 3) & 1023u);
                    const bool bid = win_q < 0 && v != 0xffffffffu;
                    const uint32_t key = (k << 24) | ((v >> 13) << 5) | uint32_t(lane);
                    if (bid) atomicMin(&smem.cl.owner[q], key);
                    __syncwarp();
                    if (bid && smem.cl.owner[q] == key) {
                        win_q = q;
                        win_ori = int(v & 7u);
                    }
                    __syncwarp();
                }
                // Exhausted lists take unused quads in ascending order.
                // All owners remain visible until the last lane has a winner.
                unsigned pending = __ballot_sync(0xffffffffu, win_q < 0);
                for (int base = 0; pending && base < 1024; base += 32) {
                    const int q = base + lane;
                    unsigned avail = __ballot_sync(0xffffffffu,
                        smem.cl.owner[q] == 0xffffffffu && !par32_ld_gpu_u8(qused_g + q));
                    while (pending && avail) {
                        if (lane == __ffs(int(pending)) - 1) win_q = base + __ffs(int(avail)) - 1;
                        pending &= pending - 1;
                        avail &= avail - 1;
                    }
                }
                __syncwarp();
                par32_st_gpu_u8(qused_w + win_q, 1u);
                const int d4_step = (win_ori & 4) ? -1 : 1, d4_start = win_ori & 3;
                const uint16_t q0 = par32_ld_gpu_u16(qv_base + win_q * 4 + d4_start);
                const uint16_t q1 = par32_ld_gpu_u16(qv_base + win_q * 4 + ((d4_start + d4_step) & 3));
                const uint16_t q2 = par32_ld_gpu_u16(qv_base + win_q * 4 + ((d4_start + 2 * d4_step) & 3));
                const uint16_t q3 = par32_ld_gpu_u16(qv_base + win_q * 4 + ((d4_start + 3 * d4_step) & 3));
                const int gch_l = grp * 32 + lane;
                par32_st_gpu_u16(ws->ch_prev + gch_l * 4 + 0, q0);
                par32_st_gpu_u16(ws->ch_prev + gch_l * 4 + 1, q1);
                par32_st_gpu_u16(ws->ch_prev + gch_l * 4 + 2, q2);
                par32_st_gpu_u16(ws->ch_prev + gch_l * 4 + 3, q3);
                const int slot = (lane >> 1) * 64 + s * 2 + (lane & 1);
                perm[g0 + 4 * slot + 0] = q0;
                perm[g0 + 4 * slot + 1] = q1;
                perm[g0 + 4 * slot + 2] = q2;
                perm[g0 + 4 * slot + 3] = q3;
            }
            __syncthreads();
        }

        if (s < 30) {
            par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
        }
    }

    // -------------------------------------------------------------------------
    // Phase 5: CTA-0 scores all 32x32 pairs, then assigns them greedily.
    // -------------------------------------------------------------------------
    if (c == 0) {
        // Four consecutive flags per thread. Compact in increasing order.
        const uint32_t flags = par32_ld_gpu_u32(reinterpret_cast<const uint32_t*>(qused_g) + tid);
        unsigned free4 = 0;
        #pragma unroll
        for (int b = 0; b < 4; ++b)
            if (((flags >> (8*b)) & 255u) == 0) free4 |= 1u << b;
        const unsigned n = __popc(free4);
        unsigned scan = n;
        #pragma unroll
        for (int h = 1; h < 32; h <<= 1) {
            const unsigned v = __shfl_up_sync(0xffffffffu, scan, h);
            if (lane >= h) scan += v;
        }
        if (lane == 31) smem.cl.owner[warp] = scan;
        __syncthreads();
        unsigned pos = scan - n;
        #pragma unroll
        for (int w = 0; w < 7; ++w) if (w < warp) pos += smem.cl.owner[w];
        while (free4) {
            smem.cl.rq[pos++] = uint16_t(tid * 4 + __ffs(int(free4)) - 1);
            free4 &= free4 - 1;
        }
        __syncthreads();

        // 256 threads evaluate 4 (ch, j) pairs each = all 1024 entries of 32x32 close matrix
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            const int idx = tid + m * 256;
            const int ch = idx >> 5;
            const int j  = idx & 31;
            const int q = int(smem.cl.rq[j]);
            const int gch_c = grp * 32 + ch;
            const uint16_t pr0 = par32_ld_gpu_u16(ws->ch_prev + gch_c * 4 + 0);
            const uint16_t pr1 = par32_ld_gpu_u16(ws->ch_prev + gch_c * 4 + 1);
            const uint16_t pr2 = par32_ld_gpu_u16(ws->ch_prev + gch_c * 4 + 2);
            const uint16_t pr3 = par32_ld_gpu_u16(ws->ch_prev + gch_c * 4 + 3);
            const uint16_t fr0 = par32_ld_gpu_u16(ws->ch_first + gch_c * 4 + 0);
            const uint16_t fr1 = par32_ld_gpu_u16(ws->ch_first + gch_c * 4 + 1);
            const uint16_t fr2 = par32_ld_gpu_u16(ws->ch_first + gch_c * 4 + 2);
            const uint16_t fr3 = par32_ld_gpu_u16(ws->ch_first + gch_c * 4 + 3);
            const uint16_t a0 = par32_ld_gpu_u16(qv_base + q * 4 + 0);
            const uint16_t a1 = par32_ld_gpu_u16(qv_base + q * 4 + 1);
            const uint16_t a2 = par32_ld_gpu_u16(qv_base + q * 4 + 2);
            const uint16_t a3 = par32_ld_gpu_u16(qv_base + q * 4 + 3);

            auto sc_cl = [&](uint16_t ak, uint32_t& o0, uint32_t& o1, uint32_t& o2, uint32_t& o3) {
                const uint32_t dr0 = __ldg(dgrp + size_t(pr0) * 4096u + ak);
                const uint32_t dr1 = __ldg(dgrp + size_t(pr1) * 4096u + ak);
                const uint32_t dr2 = __ldg(dgrp + size_t(pr2) * 4096u + ak);
                const uint32_t dr3 = __ldg(dgrp + size_t(pr3) * 4096u + ak);
                const uint32_t df0 = __ldg(dgrp + size_t(fr0) * 4096u + ak);
                const uint32_t df1 = __ldg(dgrp + size_t(fr1) * 4096u + ak);
                const uint32_t df2 = __ldg(dgrp + size_t(fr2) * 4096u + ak);
                const uint32_t df3 = __ldg(dgrp + size_t(fr3) * 4096u + ak);
                o0 = uint32_t(WR1) * (dr3 + df1) + uint32_t(WID) * (dr0 + df0);
                o1 = uint32_t(WR1) * (dr0 + df2) + uint32_t(WID) * (dr1 + df1);
                o2 = uint32_t(WR1) * (dr1 + df3) + uint32_t(WID) * (dr2 + df2);
                o3 = uint32_t(WR1) * (dr2 + df0) + uint32_t(WID) * (dr3 + df3);
            };
            uint32_t s00, s10, s20, s30, s01, s11, s21, s31, s02, s12, s22, s32, s03, s13, s23, s33;
            sc_cl(a0, s00, s10, s20, s30); sc_cl(a1, s01, s11, s21, s31);
            sc_cl(a2, s02, s12, s22, s32); sc_cl(a3, s03, s13, s23, s33);
            const uint4 pv = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pi_base) + q);
            const uint32_t c0 = s00 + s11 + s22 + s33 + (pv.x & 0xffffu);
            const uint32_t c1 = s01 + s12 + s23 + s30 + (pv.x >> 16);
            const uint32_t c2 = s02 + s13 + s20 + s31 + (pv.y & 0xffffu);
            const uint32_t c3 = s03 + s10 + s21 + s32 + (pv.y >> 16);
            const uint32_t c4 = s00 + s13 + s22 + s31 + (pv.z & 0xffffu);
            const uint32_t c5 = s01 + s10 + s23 + s32 + (pv.z >> 16);
            const uint32_t c6 = s02 + s11 + s20 + s33 + (pv.w & 0xffffu);
            const uint32_t c7 = s03 + s12 + s21 + s30 + (pv.w >> 16);
            const uint32_t shift = par32_ld_gpu_u16(pgrp + q);
            smem.cl.mat[ch][j] = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                     min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u))) - (shift << 3);
        }
        __syncthreads();

        if (tid < 32) {
            uint32_t used_j = 0u;
            bool done = false;
            int my_j = -1, my_ori = 0;
            for (int it = 0; it < 32; ++it) {
                uint32_t best = 0xffffffffu;
                int bj = -1, bo = 0;
                if (!done) {
                    for (int jj = 0; jj < 32; ++jj) {
                        if (!(used_j & (1u << jj))) {
                            const uint32_t v = smem.cl.mat[lane][jj];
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
            const int wq = int(smem.cl.rq[my_j]);
            const int d4_step = (my_ori & 4) ? -1 : 1, d4_start = my_ori & 3;
            const uint16_t q0 = par32_ld_gpu_u16(qv_base + wq * 4 + d4_start);
            const uint16_t q1 = par32_ld_gpu_u16(qv_base + wq * 4 + ((d4_start + d4_step) & 3));
            const uint16_t q2 = par32_ld_gpu_u16(qv_base + wq * 4 + ((d4_start + 2 * d4_step) & 3));
            const uint16_t q3 = par32_ld_gpu_u16(qv_base + wq * 4 + ((d4_start + 3 * d4_step) & 3));
            const int slot = (lane >> 1) * 64 + 31 * 2 + (lane & 1);
            perm[g0 + 4 * slot + 0] = q0;
            perm[g0 + 4 * slot + 1] = q1;
            perm[g0 + 4 * slot + 2] = q2;
            perm[g0 + 4 * slot + 3] = q3;
        }
    }
}

template<int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8>
inline bool query_par32_parc4_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2>, 256, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8, int N_LAYERS = 4, int WAVES = 1>
inline void launch_par32_parc4(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                               bool all4_ok, bool two_ok, cudaStream_t st) {
    cudaMemsetAsync(ws->bar_sync, 0, size_t(N_LAYERS) * 64u * sizeof(uint32_t), st);
    if (WAVES == 1 && all4_ok) {
        par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2>
            <<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (N_LAYERS == 4 && two_ok) {
        par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2>
            <<<dim3(32, 2), 256, 0, st>>>(dist_u8, ws, perm, 2);
        par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2>
            <<<dim3(32, 2), 256, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2>
                <<<dim3(32, 1), 256, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

} // namespace tpow_parc4
