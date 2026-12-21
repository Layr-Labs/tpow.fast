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
static_assert((offsetof(Workspace, topk) & 127u) == 64u);
constexpr size_t kPar32SyncOff =
    (offsetof(Workspace, topk) & 127u)
        ? ((128u - (offsetof(Workspace, topk) & 127u)) / sizeof(uint32_t))
        : 0u;
static_assert((offsetof(Workspace, topk) + kPar32SyncOff * sizeof(uint32_t)) % 128 == 0,
              "Par32 barrier sync base must be 128B aligned");

__device__ __forceinline__ uint16_t par32_ld_gpu_u16(const uint16_t* p) {
    uint16_t v;
    asm volatile("ld.global.cg.u16 %0, [%1];" : "=h"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u16(uint16_t* p, uint16_t v) {
    asm volatile("st.global.cg.u16 [%0], %1;" :: "l"(p), "h"(v) : "memory");
}
__device__ __forceinline__ uint32_t par32_ld_gpu_u32(const uint32_t* p) {
    uint32_t v;
    asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u4(uint4* p, uint4 v) {
    asm volatile("st.global.cg.v4.u32 [%0], {%1,%2,%3,%4};"
                 :: "l"(p), "r"(v.x), "r"(v.y), "r"(v.z), "r"(v.w) : "memory");
}

__device__ __forceinline__ void par32_layer_barrier(uint32_t* bar_cnt, uint32_t* bar_sense,
                                                    int tid, uint32_t& local_sense) {
#if defined(__CUDA_ARCH__)
    asm volatile("fence.acq_rel.gpu;" ::: "memory");
#endif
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
#if defined(__CUDA_ARCH__)
    asm volatile("fence.acq_rel.gpu;" ::: "memory");
#endif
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
// One 32-warp CTA per chain. A warp scans a stripe of the sparse cycle
// pool and nominates one extension for the block-wide auction.
constexpr int kQBeam = 32;
constexpr int kQThreads = kQBeam * 32;
static_assert(kQBeam == 16 || kQBeam == 32);

__device__ __forceinline__ uint64_t par32_ld_gpu_u64(const uint64_t* p) {
    uint64_t v;
    asm volatile("ld.global.cg.u64 %0, [%1];" : "=l"(v) : "l"(p) : "memory");
    return v;
}
__device__ __forceinline__ void par32_st_gpu_u32(uint32_t* p, uint32_t v) {
    asm volatile("st.global.cg.u32 [%0], %1;" :: "l"(p), "r"(v) : "memory");
}
__device__ __forceinline__ void par32_st_gpu_u64(uint64_t* p, uint64_t v) {
    asm volatile("st.global.cg.u64 [%0], %1;" :: "l"(p), "l"(v) : "memory");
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

template<int W01 = 35, int W12 = 28, int W23 = 35, int WR1 = 11, int WID = 4, int POT_NUM = 48, int W30 = 28>
#if defined(__CUDACC__)
__global__ void __maxnreg__(56)
#else
__global__ void __launch_bounds__(kQThreads, 1024 / kQThreads)
#endif
par32_beam_pot_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                Workspace* __restrict__ ws,
                                uint16_t* __restrict__ perm,
                                int grp_offset) {
    static_assert(W01 >= 0 && W01 <= 64 && W12 >= 0 && W12 <= 64 && W23 >= 0 && W23 <= 64);

    __shared__ __align__(16) uint8_t s_used[4096], s_pot[4096];
    __shared__ __align__(16) union {
        uint8_t row[4][4096];
        struct { uint32_t cost[16][33]; uint64_t quad[16][33], par[16][33]; } arb;
        uint16_t free_v[4096];
    } s_scr;
    __shared__ uint32_t s_prop_cost[kQBeam];
    __shared__ uint64_t s_prop_quad[kQBeam];
    __shared__ uint16_t s_vertex[128];
    __shared__ uint32_t s_energy[32];
    __shared__ uint16_t s_final[32][4];
    __shared__ uint16_t s_cp[4], s_cf[4];
    __shared__ uint16_t s_prev[32][4], s_first[32][4], s_win[32][4];
    __shared__ uint32_t s_rem, s_nfree, s_choices[4][32];

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    __shared__ const uint8_t* s_dgrp;
    __shared__ Workspace* s_ws;
    __shared__ int s_grp;
    if (!tid) {
        s_dgrp = dist_u8 + size_t(grp) * 4096u * 4096u;
        s_ws = ws;
        s_grp = grp;
    }
    __syncthreads();
    const uint8_t* const& dgrp = s_dgrp;
    uint32_t local_sense = 0u;
    constexpr int K = 16, M = 8, P = 32;
    static_assert(512 + 2*4*1536 <= 16384);
    static_assert(kPar32SyncOff + 16384 + 2*4*4096*M <= 16384*32);
    static_assert(2*4*512*sizeof(uint64_t) <= sizeof(Workspace::q_verts));
    auto sync_fn = [&]() -> uint32_t* { return s_ws->topk + kPar32SyncOff; };
    #define sync_base (sync_fn())
    #define bar_cnt (sync_fn() + s_grp * 64)
    #define bar_sense (sync_fn() + s_grp * 64 + 32)
    #define nb (s_ws->comp_nb + s_grp * 4096 * 16)
    #define cycles (reinterpret_cast<uint64_t*>(sync_fn() + 16384) + s_grp * 4096 * M)
    #define potential (reinterpret_cast<uint32_t*>(s_ws->claim) + s_grp * 4096)
    if (tid<32) s_energy[tid]=0;
    for (int v = tid; v < 4096; v += kQThreads) s_used[v] = 0;
    __syncthreads();
    constexpr int WIDTH = 8;
    __shared__ uint64_t s_parent[WIDTH], s_replaced[32];
    __shared__ uint32_t s_penalty[WIDTH], s_width;
    if (!tid) { s_width = 1; s_parent[0]=0; s_penalty[0]=0; }
    __syncthreads();
    int refresh = 0;
    #pragma unroll 1
    for (int s = 0; s < 32; ++s) {
        constexpr int p0 = 0;
        constexpr unsigned pot_m = 12*16;
        const int stg = s == 0 ? 0 : (s == 31 ? 2 : 1);
        const bool rebuild=(s==refresh);
        if (rebuild) {
            refresh += max(1,(32-s)/4);
            // Warp nearest-neighbor scans. No communication for used vertices.
            #pragma unroll 1
            for (int b = c*32 + warp; b < 4096; b += 1024) {
                if (s_used[b]) continue;
                uint32_t r0 = ~0u, r1 = ~0u, r2 = ~0u, r3 = ~0u;
                #pragma unroll 1
                for (int i = lane; i < 1024; i += 32) {
                    const uint32_t u = reinterpret_cast<const uint32_t*>(s_used)[i];
                    const uint32_t w = __ldg(reinterpret_cast<const uint32_t*>(dgrp + b*4096) + i);
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        const unsigned v = i*4+j;
                        if (((u >> (8*j)) & 255u) == 0 && v != b) {
                            const unsigned k = (((w >> (8*j)) & 255u) << 12) | v;
                            par32_ins_top4(k,r0,r1,r2,r3);
                        }
                    }
                }
                unsigned sum = 0; const unsigned fallback = __reduce_min_sync(0xffffffffu,r0);
                #pragma unroll 1
                for (int j = 0; j < K; ++j) {
                    const unsigned k = __reduce_min_sync(0xffffffffu,r0);
                    // At least the first four entries exist (>=128 free);
                    // in pathological lane imbalance pad with the nearest.
                    if (lane == j) par32_st_gpu_u32(nb + 16*b+j,k == ~0u ? fallback : k);
                    if (j < 4) sum += k >> 12;
                    if (r0 == k) {r0=r1;r1=r2;r2=r3;r3=~0u;}
                }
                if (!lane) par32_st_gpu_u32(potential+b,255-((sum+2)>>2));
            }
            par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
            for (int v = tid; v < 4096; v += kQThreads)
                if (!s_used[v]) s_pot[v] = uint8_t(par32_ld_gpu_u32(potential+v));
            __syncthreads();
            // A-B-C-D paths with cheap AB, BC, CD and unrestricted closing
            // edge DA. Rank by the better of the two opposite-edge matchings.
            #pragma unroll 1
            for (int b = c*32 + warp; b < 4096; b += 1024) {
                if (s_used[b]) {
                    if (lane<M) par32_st_gpu_u64(cycles+lane*4096+b,0);
                    continue;
                }
                const unsigned bn = par32_ld_gpu_u32(nb+16*b+(lane%K));
                const unsigned ab = __shfl_sync(0xffffffffu,bn,lane&7);
                const unsigned a = ab&4095;
                const unsigned base = P*(s_pot[a]+s_pot[b]);
                unsigned best = ~0u;
                uint64_t packed = 0;
                #pragma unroll 1
                for (int k = 0; k < K; ++k) {
                    const unsigned bc = __shfl_sync(0xffffffffu,bn,k);
                    const unsigned h = bc&4095;
                    const unsigned cn = par32_ld_gpu_u32(nb+16*h+(lane%K));
                    #pragma unroll 1
                    for (int j=0; j<K; j+=4) {
                        const unsigned cd = __shfl_sync(0xffffffffu,cn,j+(lane>>3));
                        const unsigned e = cd&4095;
                        if (a == h || e == b || e == a) continue;
                        const unsigned x = (ab>>12)+(cd>>12);
                        // Prefer one direction for the path and leave the
                        // weakest edge as the unrestricted closing edge.
                        if (j+(lane>>3)<8 && (ab>>12)>(cd>>12)) continue;
                        const unsigned da = __ldg(dgrp+4096*a+e);
                        if (da<max(bc>>12,cd>>12)) continue;
                        const unsigned y = (bc>>12)+da;
                        const unsigned sc = base + P*(s_pot[h]+s_pot[e]) + 28*(x+y)+7*min(x,y);
                        if (sc < best) {
                            best = sc;
                            const unsigned diff = min(31u,(max(x,y)-min(x,y)+4u)>>3);
                            const unsigned attr = ((sc+32u)>>6) | (diff<<11);
                            const unsigned l = x<=y ? (a|(b<<12)) : (unsigned(b)|(h<<12));
                            const unsigned r = x<=y ? (h|(e<<12)) : (e|(a<<12));
                            packed = l | (uint64_t(r)<<24) | (uint64_t(attr)<<48);
                        }
                    }
                }
                #pragma unroll 1
                for (int j=0; j<M; ++j) {
                    const unsigned key = __reduce_min_sync(0xffffffffu,(best<<5)|unsigned(lane));
                    if ((key&31u)==lane) {
                        if(best==~0u) packed=0;
                        par32_st_gpu_u64(cycles+j*4096+b,packed);

                        best=~0u;
                    }
                }
            }
            par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
        }

        // Entropy-regularized fractional cover of the surviving cycle pool.
        // Each cycle has demand proportional to exp(-adjusted_cost / T).
        // Move each vertex price towards unit aggregate demand, damping
        // the Jacobi update since each cycle is charged for four vertices.
        // Use the row cache as a private histogram before loading parents.
        uint32_t* mass=reinterpret_cast<uint32_t*>(&s_scr);
        // Warm start the price vector until a refresh changes its cost basis.
        if (rebuild) for(int v=tid;v<4096;v+=1024) s_pot[v]=128;
        #pragma unroll 1
        for(int it=0;it<(rebuild?5:1);++it) {
            for(int v=tid;v<4096;v+=1024) mass[v]=0;
            __syncthreads();
            #pragma unroll 1
            for(int i=tid;i<M*4096;i+=1024) {
                if(s_used[i&4095]) continue;
                const uint64_t q=par32_ld_gpu_u64(cycles+i);
                const unsigned a=q&4095,b=(q>>12)&4095,h=(q>>24)&4095,e=(q>>36)&4095;
                if(!q||s_used[a]||s_used[b]||s_used[h]||s_used[e]) continue;
                int score=4*int((q>>48)&2047)+s_pot[a]+s_pot[b]+s_pot[h]+s_pot[e];
                // 16 price units per octave. Clamp for exact uint32 sums.
                const int z=min(255,max(0,2768-score));
                unsigned wt=((16u+(z&15))<<(z>>4))>>4;
                atomicAdd(mass+a,wt); atomicAdd(mass+b,wt);
                atomicAdd(mass+h,wt); atomicAdd(mass+e,wt);
            }
            __syncthreads();
            #pragma unroll 1
            for(int v=tid;v<4096;v+=1024) {
                unsigned value=mass[v];
                if(!value) continue;
                int lg=0;
                if (value>=32u*32768u) {value>>=16;lg+=256;}
                if (value>=32u*128u) {value>>=8;lg+=128;}
                if (value>=32u*8u) {value>>=4;lg+=64;}
                if (value>=32u*2u) {value>>=2;lg+=32;}
                if (value>=32u) {value>>=1;lg+=16;}
                int delta=lg+int(value)-144;
                s_pot[v]=uint8_t(max(0,min(255,int(s_pot[v])+((7*delta+8)>>4))));
            }
            __syncthreads();
        }
        // Try the previous winner plus a small beam of alternative parents.
        // Slots for released vertices are empty if they missed a rebuild.
        if (tid<32) {s_prop_cost[tid]=~0u; s_prop_quad[tid]=0;}
        __syncthreads();
        const unsigned width=(s<2 || s>30) ? 1u : s_width;
        #pragma unroll 1
        for (unsigned alt=0; alt<width; ++alt) {
        const uint64_t parent=s_parent[alt];
        auto qv = [](uint64_t q, int p) {return unsigned(q>>(16*p))&4095u;};
        if (alt) {
            #pragma unroll
            for (int p=0; p<4; ++p) if (tid<4 && tid==p) s_cp[p]=uint16_t(qv(parent,p));
        }
        __syncthreads();
        // Cache incoming rows. For the last slice the two identity
        // links have a different index relationship than the two Rot1
        // links. Fold all four terms into one rounded unary cost per role.
        if (s==31) {
            const unsigned p=tid>>8;
            #pragma unroll 1
            for(int w=tid&255; w<1024; w+=256) {
                auto read4 = [&](int v) {
                    return __ldg(reinterpret_cast<const uint32_t*>(dgrp+4096*v)+w);
                };
                const unsigned a=read4(s_cp[p]), b=read4(s_cf[p^2]);
                const unsigned t=read4(s_cp[(p+1)&3]), u=read4(s_cf[(p+1)&3]);
                unsigned pack=0;
                #pragma unroll
                for(int sh=0;sh<32;sh+=8) {
                    const unsigned r=((a>>sh)&255)+((b>>sh)&255);
                    const unsigned id=((t>>sh)&255)+((u>>sh)&255);
                    pack |= min(255u,(WR1*r+WID*id+16u)>>5)<<sh;
                }
                reinterpret_cast<uint32_t*>(s_scr.row[p])[w]=pack;
            }
        } else if (s) {
            const int p = tid>>8, i=tid&255;
            reinterpret_cast<uint4*>(s_scr.row[p])[i]=__ldg(reinterpret_cast<const uint4*>(dgrp+4096*s_cp[p])+i);
        }
        __syncthreads();
        if (alt) {
            if (tid<4) s_used[qv(parent,tid)] = 1;
            __syncthreads();
        }
        {
            unsigned best=~0u;
            uint64_t win=0;
            #pragma unroll 1
            for(int i = tid; i < M*4096; i += 1024) {
                if (s_used[i&4095]) continue;
                const uint64_t pack=par32_ld_gpu_u64(cycles+i);
                const unsigned a=pack&4095, b=(pack>>12)&4095, h=(pack>>24)&4095, e=(pack>>36)&4095;
                if(!pack || s_used[a] || s_used[b] || s_used[h] || s_used[e]) continue;

                if(!s && (i&31)!=c) continue;
                // Opposite positions add independently. Each assignment
                // produces a rotated-link sum and a same-position sum.
                unsigned key = 0;
                if (s) {
                    auto pair = [&](int p,unsigned u,unsigned v){return unsigned(s_scr.row[p][u])+unsigned(s_scr.row[p^2][v]);};
                    const unsigned x0=pair(3,a,h),x1=pair(0,a,h),x2=pair(1,a,h),x3=pair(2,a,h);
                    const unsigned y0=pair(3,b,e),y1=pair(0,b,e),y2=pair(1,b,e),y3=pair(2,b,e);
                    // k = starting vertex, plus 4 if reflected
                    const unsigned z0=x0+y1,z1=y0+x3,z2=x2+y3,z3=y2+x1;
                    const unsigned z4=x0+y3,z5=y0+x1,z6=x2+y1,z7=y2+x3;
                    const unsigned pen = 56u*unsigned(pack>>59);
                    auto orient = [&](unsigned k,unsigned r,unsigned id){
                        return ((((s==31)?32u*r:(WR1*r+WID*id))+((((k>>2)^k)&1)?pen:0u))<<3)|k;
                    };
                    key = min(min(orient(0,z0,z3),orient(1,z1,z0)),min(orient(2,z2,z1),orient(3,z3,z2)));
                    key = min(key,min(min(orient(4,z4,z5),orient(5,z5,z6)),min(orient(6,z6,z7),orient(7,z7,z4))));
                }
                key += (unsigned(pack>>48)&2047u)<<9;
                key += (8u*12u)*(s_pot[a]+s_pot[b]+s_pot[h]+s_pot[e]);
                if (key<best) {
                    best=key;
                    const unsigned k=key&7;
                    auto get = [&](unsigned p){return uint16_t((pack>>(12*((k+((k&4)?4-p:p))&3)))&4095);};
                    win=par32_pack_quad(get(0),get(1),get(2),get(3));
                }
            }
            const unsigned v=__reduce_min_sync(0xffffffffu,(best<<5)|unsigned(lane));
            if ((v&31u)==lane) {
                const unsigned sc=(((best>>3)+s_penalty[alt])<<3)+alt;
                if (best!=~0u && sc<s_prop_cost[warp]) {
                    s_prop_cost[warp]=sc;
                    s_prop_quad[warp]=win;
                }
            }
        }
        __syncthreads();
        if (alt && tid<4) s_used[qv(parent,tid)]=0;
        __syncthreads();
        }
        // Every CTA resolves the same proposals and writes only its own
        // chain. Double buffer the inbox so no second grid barrier is needed.
        uint32_t* inbox=sync_base+512+((s&1)*4+grp)*1536;
        uint64_t* g_parent = reinterpret_cast<uint64_t*>(ws->q_verts)+((s&1)*4+grp)*512;
        uint32_t* g_prop_c = inbox;
        uint64_t* g_prop_q = reinterpret_cast<uint64_t*>(inbox+512);
        if (warp == 0) {
            uint32_t pk = s_prop_cost[lane];
            uint64_t pq = s_prop_quad[lane];
            par32_warp_sort_beams(pk,pq,lane);
            s_prop_cost[lane]=pk;
            s_prop_quad[lane]=pq;
            if (lane < 16) {
                par32_st_gpu_u64(g_parent+c*16+lane,pk==~0u ? 0 : s_parent[pk&7]);
                par32_st_gpu_u32(g_prop_c+c*16+lane,pk);
                par32_st_gpu_u64(g_prop_q+c*16+lane,pq);
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Replicated deterministic auction.
        {
            if (tid < 512) {
                const int i = tid;
                s_scr.arb.cost[i & 15][i >> 4] = par32_ld_gpu_u32(g_prop_c + i);
                s_scr.arb.par[i & 15][i >> 4] = par32_ld_gpu_u64(g_parent + (i>>4)*16+(i&15));
                s_scr.arb.quad[i & 15][i >> 4] = par32_ld_gpu_u64(g_prop_q + i);
            }
            __syncthreads();
            if (tid < 32) {
                uint64_t repl=0ull;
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
                            const uint64_t par=s_scr.arb.par[ptr][lane];
                            bool clash=false;
                            if (par) {
                                #pragma unroll
                                for(int p=0;p<4;++p) if(s_used[(par>>(16*p))&4095]) clash=true;
                            }
                            if (!busy && !clash) break;
                            ++ptr;
                        }
                    }
                    uint32_t key = 0xffffffffu;
                    if (!done && ptr < 16) {
                        const uint32_t pc = s_scr.arb.cost[ptr][lane];
                        if (pc != 0xffffffffu) {
                            const unsigned alt=ptr<15 ? s_scr.arb.cost[ptr+1][lane] : ~0u;
                            const unsigned bonus=min(4096u,alt-pc)>>1;
                            // Use the finalized prefix, excluding mutable parent;
                            // prioritize chains with higher cumulative transition cost.
                            key=((pc+2097152u-bonus-(s_energy[lane]>>1))<<5)|unsigned(lane);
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
                        repl=s_scr.arb.par[ptr][lane];
                        if (repl) {
                            #pragma unroll
                            for(int p=0;p<4;++p) s_used[(repl>>(16*p))&4095]=1;
                        }
                        done = true;
                    }
                    __syncwarp();
                }
                const uint32_t rem = __ballot_sync(0xffffffffu, !done);
                if (lane == 0) { s_rem = rem; s_nfree = 0; }
                s_replaced[lane]=repl;
                if (done) {
                    #pragma unroll
                    for (int p = 0; p < 4; ++p) s_win[lane][p] = uint16_t(win_q >> (16 * p));
                }
            }
            __syncthreads();

            // Repair any remaining collisions. The proposal buffer is now dead.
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
                            if (p == 3) sc += unsigned(W30) * dist(s_win[ch][0]);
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
            if (tid < 32) {
                const uint64_t repl=s_replaced[tid];
                // Charge a quad only once its successor has been picked.
                // Until then it can be displaced by the beam search.
                if (s) {
                    unsigned energy=s_energy[lane];
                    auto previous = [&](int p) {
                        return repl ? uint16_t(repl>>(16*p)) : s_prev[lane][p];
                    };
                    #pragma unroll 1
                    for (int p=0; p<4; ++p) {
                        const uint8_t* row=dgrp+4096*previous(p);
                        energy += ((p&1)?28:35)*row[previous((p+1)&3)];
                        if (s>1) energy+=11*row[s_final[lane][(p+3)&3]]+4*row[s_final[lane][p]];
                    }
                    s_energy[lane]=energy;
                    #pragma unroll
                    for(int p=0;p<4;++p) s_final[lane][p]=previous(p);
                }
                #pragma unroll
                for (int p = 0; p < 4; ++p) {
                    if(repl) {
                        s_used[s_prev[tid][p]]=0;
                        if(tid==c) s_vertex[4*(s-1)+p]=uint16_t(repl>>(16*p));
                    }
                    const uint16_t v = s_win[lane][p];
                    s_prev[lane][p] = v;
                    if (s == 0) s_first[lane][p] = v;
                    if (lane==c) {
                        s_cp[p]=v;
                        if(s==0) s_cf[p]=v;
                        s_vertex[4*s+p]=v;
                    }
                }
            }
        }
        __syncthreads();
        // Save alternative endings, but only for the same prefix.
        if (!tid) {
            const uint64_t chosen=par32_pack_quad(s_cp[0],s_cp[1],s_cp[2],s_cp[3]);
            int n=1;
            uint32_t winner=~0u;
            #pragma unroll 1
            for(int j=0;j<16;++j) if(s_prop_quad[j]==chosen) winner=s_prop_cost[j];
            if (winner!=~0u) {
                uint32_t last=~0u;
                #pragma unroll 1
                for(int j=0;j<32 && n<WIDTH;++j) {
                    const unsigned k=s_prop_cost[j];
                    if (k==~0u || k==last || k<winner || (k&7)!=(winner&7)) continue;
                    const uint64_t q=s_prop_quad[j];
                    bool ok=true;
                    #pragma unroll
                    for(int p=0;p<4;++p) if(s_used[(q>>(16*p))&4095]) ok=false;
                    if (ok) {
                        s_parent[n]=q;
                        s_penalty[n]=(k-winner)>>3;
                        ++n;
                        last=k;
                    }
                }
            }
            s_width=n;
        }
        __syncthreads();
    }
    if(tid<128) par32_st_gpu_u16(perm+grp*4096+par32_perm_idx(c,tid>>2,tid&3),s_vertex[tid]);
    par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    // The full 70 ordered partitions are shared by both polish phases.
    auto *splits=reinterpret_cast<unsigned*>(s_pot+3328);
    if(tid<24) {
        unsigned a=tid/6, b=(a+1+(tid%6)/2)&3;
        unsigned x=(a+1)&3;
        if(x==b) x=(x+1)&3;
        unsigned y=a^b^x;
        s_choices[3][tid]=a|(b<<2)|((tid&1?y:x)<<4)|((tid&1?x:y)<<6);
    }
    if(tid<70) {
        unsigned split=0;
        const int rank=tid;
        if (rank<34) {
            const int x=(rank-2)&3,y=((rank-2)>>2)&3;
            #pragma unroll
            for(int i=0;i<8;++i) {
                unsigned j=i;
                if (rank>=2) j=(i==x ? 4+y : (i==4+y ? x:i));
                split |= j << (3*((rank==1 || rank>=18) ? i^4:i));
            }
        } else {
            auto combo=[](int n){
                unsigned a=n<3 ? 0u : (n==5 ? 2u:1u);
                unsigned b=n<3 ? unsigned(n+1) : (n==3 ? 2u:3u);
                unsigned x=0;
                if(x==a || x==b) ++x;
                if(x==a || x==b) ++x;
                return a|(b<<3)|(x<<12)|((x^a^b)<<15);
            };
            split=combo((rank-34)/6)|((combo((rank-34)%6)| (4u*0x9009u))<<6);
        }
        splits[tid]=split;
    }
    __syncthreads();
    // Improve the closing region. Pair chains by a round-robin tournament,
    // 64 threads per pair. For each division of eight vertices, minimize
    // both quad orderings independently over S4. Neighbors are fixed for
    // the duration of a color pass. Only store the current 8x8 external
    // cost blocks, not a dense 128x128 matrix of 16-bit costs.
    #pragma unroll 1
    for(int color=0;color<2;++color) {
        // Independent alternate tournament orders for the hardest slice.
        // The shortlist workspace is dead once all chain prefixes are fixed.
        uint32_t* trials=reinterpret_cast<uint32_t*>(cycles);
        auto *config=reinterpret_cast<uint16_t*>(trials+32);
        const bool extra=(c>=16);
        if (c<16 || color==0) {
            const int step=extra?31:(((color&1)?32:31)-2*c)&31;
            if (tid<128) {
                const int ch=tid>>2,p=tid&3;
                auto read = [&](int t){return par32_ld_gpu_u16(perm+4096*grp+par32_perm_idx(ch,t&31,p));};
                s_vertex[tid]=read(step);
                s_prev[ch][p]=read(step-1);
                s_first[ch][p]=read(step+1);
                s_win[ch][p]=uint16_t(tid);
            }
            __syncthreads();
            uint8_t* mat=reinterpret_cast<uint8_t*>(&s_scr);
            #pragma unroll 1
            for(int i=tid;i<128*128;i+=1024)
                mat[i]=__ldg(dgrp+4096*s_vertex[i>>7]+s_vertex[i&127]);
            __syncthreads();
            uint16_t* ext=reinterpret_cast<uint16_t*>(s_pot);
            uint8_t* ids=s_pot+2048;
            uint32_t* words=reinterpret_cast<uint32_t*>(s_used);
            const int group=tid>>6,rank=tid&63;
            #pragma unroll 1
            for(int round=0;round<31;++round) {
                const int rd=extra?1+((round*(c-14)+7*c)%31):round+1;
                const int bit=rd&-rd;
                const int l=(group&(bit-1))|((group&-bit)<<1),r=l^rd;
                const int col=rank&7, row=rank>>3, p=row&3, ch=row<4?l:r;
                const int idx=s_win[col<4?l:r][col&3];
                if(row==0) ids[8*group+col]=uint8_t(idx);
                const unsigned v=s_vertex[idx];
                auto dist=[&](unsigned u){return unsigned(__ldg(dgrp+4096*v+u));};
                ext[tid]=uint16_t(WR1*(dist(s_prev[ch][(p+3)&3])+dist(s_first[ch][(p+1)&3]))+
                                  WID*(dist(s_prev[ch][p])+dist(s_first[ch][p])));
                uint8_t* block=s_pot+2176+64*group;
                block[rank]=mat[128*idx+s_win[row<4?l:r][row&3]];
                __syncthreads();
                unsigned score=~0u;
                #pragma unroll 1
                for(int part=rank;part<70;part+=64){
                    const unsigned split=splits[part];
                    unsigned halves=0,sc=0;
                    #pragma unroll 1
                    for(int side=0;side<2;++side) {
                        const unsigned sel=split>>(12*side);
                        unsigned best=~0u;
                        #pragma unroll 1
                        for (int j=0;j<24;++j) {
                            const unsigned perm4=s_choices[3][j];
                            auto pick=[&](int i){return (sel>>(3*((perm4>>(2*i))&3)))&7;};
                            unsigned a=pick(0),b=pick(1),h=pick(2),e=pick(3);
                            auto* links=ext+64*group+32*side;
                            unsigned val=links[a]+links[8+b]+links[16+h]+links[24+e];
                            auto d=[&](int u,int w){return unsigned(block[u*8+w]);};
                            val+=35*(d(a,b)+d(h,e))+28*(d(b,h)+d(e,a));
                            best=min(best,(val<<12)|a|(b<<3)|(h<<6)|(e<<9));
                        }
                        // s_energy includes exactly the prefix through step 30.
                        // On closing the ring, soften the preference for total
                        // cost when one chain falls below ~225 saved bits.
                        const unsigned price=best>>12;
                        sc+=price;
                        if(step==31) sc+=max(0,int(s_energy[side?r:l]+price)-615000);
                        halves|=(best&4095u)<<(12*side);
                    }
                    if(sc<score) { words[tid]=halves; score=sc; }
                }
                const unsigned w=__reduce_min_sync(0xffffffffu,(score<<6)|unsigned(rank));
                if(!lane) s_choices[0][warp]=w;
                __syncthreads();
                if (rank<8) {
                    const unsigned win=min(s_choices[0][group*2],s_choices[0][group*2+1]);
                    const int sel=win&63;
                    if(!rank) s_choices[1][group]=win>>6;
                    unsigned j=(words[group*64+sel]>>(3*rank))&7;
                    s_win[rank<4?l:r][rank&3]=ids[8*group+j];
                }
                __syncthreads();
            }
            if(!color && (extra || !c)) {
                if(tid<128) par32_st_gpu_u16(config+128*c+tid, s_vertex[s_win[tid>>2][tid&3]]);
                if(tid<32) {
                    // The last tournament round accounts for every chain once.
                    unsigned total=tid<16?s_choices[1][tid]:0u;
                    #pragma unroll
                    for(int bit=8;bit;bit>>=1) total+=__shfl_xor_sync(0xffffffffu,total,bit);
                    if(!tid) par32_st_gpu_u32(trials+c,(total<<5)|unsigned(c));
                }
            } else if(tid<128) {
                par32_st_gpu_u16(perm+4096*grp+par32_perm_idx(tid>>2,step,tid&3),s_vertex[s_win[tid>>2][tid&3]]);
            }
        }
        if(color==0) {
            par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
            if(!c && tid<128) {
                unsigned sc=(lane==0 || lane>=16)?par32_ld_gpu_u32(trials+lane):~0u;
                unsigned pick=__reduce_min_sync(0xffffffffu,sc)&31;
                uint16_t x=par32_ld_gpu_u16(config+128*pick+tid);
                par32_st_gpu_u16(perm+4096*grp+par32_perm_idx(tid>>2,31,tid&3),x);
            }
        }
        par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    }
    // 2-opt the cyclic order of each chain independently. Reflecting
    // positions p -> 1-p or 3-p while reversing a run preserves *all*
    // its internal terms, including the directed Rot1 terms.
    if (tid < 128) {
        s_vertex[tid] = par32_ld_gpu_u16(perm + grp*4096 + par32_perm_idx(c,tid>>2,tid&3));
        s_used[tid] = uint8_t(tid);
    }
    __syncthreads();
    uint8_t* matrix = reinterpret_cast<uint8_t*>(&s_scr);
    #pragma unroll 1
    for (int i=tid; i<128*128; i+=1024)
        matrix[i] = __ldg(dgrp + 4096*s_vertex[i>>7] + s_vertex[i&127]);
    __syncthreads();
    // Exact 8! polish on adjacent pairs. Keep two frozen quads
    // between concurrent windows, so the accepted deltas are additive.
    {
        const int group=tid>>7, rank=tid&127;
        uint8_t* table=s_pot+64*group;
        auto* ext=reinterpret_cast<uint16_t*>(s_pot+512)+64*group;
        auto* ids=s_pot+1536+8*group;
        #pragma unroll 1
        for(int round=0;round<4;++round){
            const int start=16*group+4*((round*3)&3);
            auto at=[&](int i){return int(s_used[(start+i)&127]);};
            if(rank<64){
                int p=rank>>3,col=rank&7;
                const uint8_t* row=matrix+128*at(col);
                if(p==0) ids[col]=uint8_t(at(col));
                table[rank]=row[at(p)];
                int side=p<4?-4:8;
                ext[rank]=WR1*row[at(side+((p+(p<4?3:1))&3))]+WID*row[at(side+(p&3))];
            }
            __syncthreads();
            unsigned key=~0u, path=0;
            auto d=[&](int a,int b){return unsigned(table[a*8+b]);};
            auto quad=[&](int side,int a,int b,int c0,int e){
                return 35*(d(a,b)+d(c0,e))+28*(d(b,c0)+d(e,a))+
                    ext[side+a]+ext[side+8+b]+ext[side+16+c0]+ext[side+24+e];
            };
            #pragma unroll 1
            for(int i=rank;i<70*24;i+=128){
                const unsigned sel=splits[i/24], pl=s_choices[3][i%24];
                auto pick=[&](int j){return (sel>>(3*((pl>>(2*j))&3)))&7;};
                unsigned a=pick(0),b=pick(1),h=pick(2),e=pick(3);
                unsigned cost=quad(0,a,b,h,e);
                #pragma unroll 1
                for(int j=0;j<24;++j){
                    unsigned pr=s_choices[3][j];
                    auto right=[&](int k){return (sel>>(12+3*((pr>>(2*k))&3)))&7;};
                    unsigned x=right(0),y=right(1),z=right(2),w=right(3);
                    unsigned sc=cost+quad(32,x,y,z,w);
                    #pragma unroll 1
                    for(int t=0;t<4;t++) sc+=WR1*d(pick(t),right((t+1)&3))+WID*d(pick(t),right(t));
                    if((sc<<7)<key){
                        key=sc<<7;
                        path=a|(b<<3)|(h<<6)|(e<<9)|(x<<12)|(y<<15)|(z<<18)|(w<<21);
                    }
                }
            }
            const unsigned k=__reduce_min_sync(0xffffffffu,key|unsigned(rank));
            if(!lane)s_choices[0][warp]=k;
            if((k&127)==rank) s_prop_cost[warp]=path;
            __syncthreads();
            if(rank<8){
                unsigned win=~0u;
                #pragma unroll
                for(int i=0;i<4;i++) win=min(win,s_choices[0][group*4+i]);
                unsigned sel=s_prop_cost[group*4+((win>>5)&3)];
                s_used[(start+rank)&127]=ids[(sel>>(3*rank))&7];
            }
            __syncthreads();
        }
    }
    #pragma unroll 1
    for (int iter=0;iter<12;++iter) {
        auto at = [&](int q,int p) {return int(s_used[4*(q&31)+(p&3)]);};
        auto link = [&](int u,int v,int r,int t) {
            int sc = 0;
            #pragma unroll 1
            for (int p=0;p<4;++p) {
                int a = at(u,r ? r-p:p);
                sc += WR1*matrix[a*128+at(v,t ? t-p-1:p+1)]+WID*matrix[a*128+at(v,t ? t-p:p)];
            }
            return sc;
        };
        if (tid < 32) s_choices[0][tid] = link(tid,tid+1,0,0);
        __syncthreads();
        const int i=warp,j=lane;
        const int old=int(s_choices[0][(i+31)&31] + s_choices[0][j]);
        unsigned key=~0u;
        if (((j-i)&31) < 31) {
            #pragma unroll 1
            for (int r=1;r<=3;r+=2) {
                const int gain=old-link(i-1,j,0,r)-link(i,j+1,r,0);
                if (gain>0) key=min(key,((65535u-unsigned(gain))<<12) | unsigned((r<<10)+tid));
            }
        }
        const unsigned k=__reduce_min_sync(0xffffffffu,key);
        if (lane==0) s_choices[1][warp]=k;
        __syncthreads();
        const unsigned move=__reduce_min_sync(0xffffffffu,s_choices[1][lane]);
        if (move==~0u) break;
        const int a=(move>>5)&31,b=move&31,r=(move>>10)&3;
        if (tid<128) {
            const int q=tid>>2;
            s_pot[tid]=((q-a)&31)<=((b-a)&31)? at(a+b-q,r-tid):s_used[tid];
        }
        __syncthreads();
        if (tid<128) s_used[tid]=s_pot[tid];
        __syncthreads();
    }
    if (tid<128) par32_st_gpu_u16(perm+grp*4096+par32_perm_idx(c,tid>>2,tid&3),s_vertex[s_used[tid]]);
    #undef sync_base
    #undef bar_cnt
    #undef bar_sense
    #undef nb
    #undef cycles
    #undef potential
}

template<int W01 = 35, int W12 = 28, int W23 = 35, int WR1 = 11, int WID = 4, int POT_NUM = 48, int W30 = 28>
inline bool query_par32_qb8_pot_ok(int sm_count, int n_layers = 4) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, par32_beam_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM, W30>, kQThreads, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int W01 = 35, int W12 = 28, int W23 = 35, int WR1 = 11, int WID = 4, int POT_NUM = 48, int N_LAYERS = 4, int WAVES = 1, int W30 = 28>
inline void launch_par32_qb8_pot(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm,
                                 bool all4_ok, bool two_ok, cudaStream_t st) {
    if constexpr (POT_NUM > 0) {
        soft_pot_scan_kernel<<<dim3(4096 / 8, N_LAYERS), 256, 0, st>>>(dist_u8, ws->used_flags);
    }
    cudaMemsetAsync(ws->topk + kPar32SyncOff, 0, size_t(N_LAYERS) * 64u * sizeof(uint32_t), st);
    if (WAVES == 1 && all4_ok) {
        par32_beam_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM, W30><<<dim3(32, N_LAYERS), kQThreads, 0, st>>>(dist_u8, ws, perm, 0);
    } else if (N_LAYERS == 4 && two_ok) {
        // Run layers (2,3) first while warmest in L2 from BMMA, then (0,1).
        par32_beam_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM, W30><<<dim3(32, 2), kQThreads, 0, st>>>(dist_u8, ws, perm, 2);
        par32_beam_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM, W30><<<dim3(32, 2), kQThreads, 0, st>>>(dist_u8, ws, perm, 0);
    } else {
        for (int g = 0; g < N_LAYERS; ++g) {
            par32_beam_pot_persistent_kernel<W01, W12, W23, WR1, WID, POT_NUM, W30><<<dim3(32, 1), kQThreads, 0, st>>>(dist_u8, ws, perm, g);
        }
    }
}

} // namespace tpow_parc4
