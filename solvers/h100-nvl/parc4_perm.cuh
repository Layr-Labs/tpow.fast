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
            // Non-transposed x4 reads return one 32-bit word per lane
            // from each 8x8 b16 matrix. Pair adjacent B row groups.
            uint32_t b0[8], b1[8];
            #pragma unroll
            for (int nj = 0; nj < 8; nj += 2) {
                const int br = wx * 64 + nj * 8 + (lane & 7) + ((lane >> 4) * 8);
                const int bc = k * 8 + ((lane >> 3) & 1) * 4;
                const uint32_t addr = uint32_t(__cvta_generic_to_shared(&sB_st[br][bc]));
                asm volatile("ldmatrix.sync.aligned.x4.m8n8.shared.b16 {%0,%1,%2,%3}, [%4];"
                             : "=r"(b0[nj]), "=r"(b1[nj]), "=r"(b0[nj+1]), "=r"(b1[nj+1])
                             : "r"(addr) : "memory");
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + (lane & 15);
                const int ac = k * 8 + (lane >> 4) * 4;
                const uint32_t addr = uint32_t(__cvta_generic_to_shared(&sA[st][ar][ac]));
                uint32_t a0, a1, a2, a3;
                asm volatile("ldmatrix.sync.aligned.x4.m8n8.shared.b16 {%0,%1,%2,%3}, [%4];"
                             : "=r"(a0), "=r"(a1), "=r"(a2), "=r"(a3)
                             : "r"(addr) : "memory");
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
#define TPOW_QB8_NPROP 32
#endif
constexpr int kQBeam = 32;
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
__global__ void __launch_bounds__(kQThreads, 1024 / kQThreads)
par32_beam_pot_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                Workspace* __restrict__ ws,
                                uint16_t* __restrict__ perm,
                                int grp_offset) {
    static_assert(W01 >= 0 && W01 <= 64 && W12 >= 0 && W12 <= 64 && W23 >= 0 && W23 <= 64 && W30 >= 0 && W30 <= 64);
    static_assert(WR1 + WID <= 64, "s_scr.base uint16_t sentinel headroom");

    __shared__ __align__(16) uint8_t s_used[4096], s_pot[4096];
    __shared__ __align__(16) union {
        struct { uint16_t lo[2048], hi[2048]; } base;
        struct { uint32_t cost[kQProp][33]; uint64_t quad[kQProp][33]; } arb;
        uint16_t free_v[4096];
    } s_scr;
    __shared__ uint32_t s_wtop[kQBeam][kQBeam + 1];
    __shared__ uint32_t s_beam_sc[kQBeam], s_prop_cost[kQBeam];
    __shared__ uint64_t s_beam_q[kQBeam], s_prop_quad[kQBeam];
    __shared__ uint16_t s_cp[4], s_cf[4];
    __shared__ uint16_t s_prev[32][4], s_first[32][4], s_win[32][4];
    __shared__ uint32_t s_rem, s_nfree, s_choices[4][32];

    const int c    = int(blockIdx.x);
    const int grp  = int(blockIdx.y) + grp_offset;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const uint8_t* dgrp = dist_u8 + size_t(grp) * 4096u * 4096u;
    uint32_t* sync_base = ws->topk + kPar32SyncOff;
    uint32_t* bar_cnt   = sync_base + grp * 64 + 0;
    uint32_t* bar_sense = sync_base + grp * 64 + 32;
    uint64_t* g_win_q   = reinterpret_cast<uint64_t*>(sync_base + 512 + grp * 64);
    uint32_t* g_prop_c  = sync_base + 768 + grp * (32 * kQProp);
    uint64_t* g_prop_q  = reinterpret_cast<uint64_t*>(sync_base + 768 + 4 * 32 * kQProp + grp * (64 * kQProp));
    uint32_t local_sense = 0u;

    if (tid < 256) {
        reinterpret_cast<uint4*>(s_used)[tid] = make_uint4(0u, 0u, 0u, 0u);
        if constexpr (POT_NUM > 0) {
            reinterpret_cast<uint4*>(s_pot)[tid] =
                __ldg(reinterpret_cast<const uint4*>(ws->used_flags + size_t(grp) * 4096u) + tid);
        } else {
            reinterpret_cast<uint4*>(s_pot)[tid] = make_uint4(0u, 0u, 0u, 0u);
        }
    }
    __syncthreads();
    if (tid < 32) {
        s_used[tid] = 1u;
        s_win[tid][0] = uint16_t(tid);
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
    };

    uint8_t* g_pot = ws->used_flags + size_t(grp) * 4096u;
    auto refresh_pot_dyn = [&]() {
        // 32 CTAs x 32 warps = 1,024 warps refresh all 4,096 rows (4 rows/warp, ~8 us/refresh).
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
            uint32_t acc = 0u;
            #pragma unroll 2
            for (int ch = 0; ch < 8; ++ch) {
                const int idx = ch * 32 + lane;
                const uint4 u = reinterpret_cast<const uint4*>(s_used)[idx];
                if ((u.x & u.y & u.z & u.w) == 0x01010101u) continue;
                const uint4 v = __ldg(drow4 + idx);
                acc = score4(v.x | (u.x * 255u), acc);
                acc = score4(v.y | (u.y * 255u), acc);
                acc = score4(v.z | (u.z * 255u), acc);
                acc = score4(v.w | (u.w * 255u), acc);
            }
            const uint32_t tot = __reduce_add_sync(0xffffffffu, acc);
            if (lane == 0) {
                const uint32_t diag = uint32_t(dgrp[row_off_g + size_t(r)]);
                const uint32_t diag_c = 4u * (105u - min(diag, 105u)) + (125u - min(diag, 125u));
                const uint32_t sum_off = (tot >= diag_c) ? (tot - diag_c) : 0u;
                const uint32_t q = sum_off >> 4;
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
        if constexpr (POT_NUM > 0) {
            if (s == 8 || s == 16 || s == 24) refresh_pot_dyn();
        }
        const int stg = (s == 0) ? 0 : ((s == 31) ? 2 : 1);
        const int p0  = (s == 0) ? 1 : 0;
        const uint32_t pot_m = (POT_NUM > 0 && s < 31) ? uint32_t(POT_NUM) : 0u;

        // Step 1: Cooperative top-k roots at p0
        {
            if (tid < 256) {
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
                #pragma unroll 4
                for (int k = 0; k < kQBeam; ++k) {
                    const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
                    if (lane == 0) s_wtop[warp][k] = wm;
                    if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
                }
            }
            __syncthreads();
            if (warp == 0) {
                int wptr = 0;
                uint32_t cur = (lane < 8) ? s_wtop[lane][0] : 0xffffffffu;
                #pragma unroll 2
                for (int k = 0; k < kQBeam; ++k) {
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
                        cur = (wptr < kQBeam) ? s_wtop[lane][wptr] : 0xffffffffu;
                    }
                }
            }
            __syncthreads();
        }

        #pragma unroll 1
        for (int p = p0 + 1; p < 4; ++p) {
            if (tid < 256) fill_s_base(stg, p, pot_m);
            __syncthreads();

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

                auto eval4_w1 = [&](uint32_t b_lo, uint32_t b_hi, uint32_t inw, uint32_t wrap, uint32_t bv) {
                    if ((b_lo & b_hi) == 0xffffffffu) return;
                    #pragma unroll
                    for (int k = 0; k < 4; ++k) {
                        const uint32_t base = ((k < 2) ? (b_lo >> (k * 16)) : (b_hi >> ((k - 2) * 16))) & 0xffffu;
                        const uint32_t v = bv + uint32_t(k);
                        if (base != 0xffffu && v != dv0 && v != dv1 && v != dv2) {
                            const uint32_t key = ((b_sc + base + w_in * ((inw >> (k * 8)) & 0xffu) + uint32_t(W30) * ((wrap >> (k * 8)) & 0xffu)) << 12) | v;
                            if (p < 3) par32_ins_top4(key, r0, r1, r2, r3);
                            else r0 = min(r0, key);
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
                    const uint4 close = p == 3 ? __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(dv0) * 4096u) + idx) : make_uint4(0,0,0,0);
                    const uint32_t bv0 = uint32_t(idx) * 16u;
                    eval4_w1(blo.x, blo.y, inv.x, close.x, bv0 + 0u);
                    eval4_w1(blo.z, blo.w, inv.y, close.y, bv0 + 4u);
                    eval4_w1(bhi.x, bhi.y, inv.z, close.z, bv0 + 8u);
                    eval4_w1(bhi.z, bhi.w, inv.w, close.w, bv0 + 12u);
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
                    // Four children per parent, split across the warp. Cost
                    // ties go to the lower parent, then its earlier child.
                    constexpr int items = kQBeam * 4 / 32;
                    uint32_t keys[items], ids[items];
                    #pragma unroll
                    for (int j = 0; j < items; ++j) {
                        const int idx = j * 32 + lane;
                        const uint32_t e = s_wtop[idx >> 2][idx & 3];
                        keys[j] = e == ~0u ? ~0u : ((e >> 12) << 7) | uint32_t(idx);
                        ids[j] = e & 4095u;
                    }
                    uint32_t my_sc = ~0u;
                    uint64_t my_q = 0ull;
                    #pragma unroll 1
                    for (int out = 0; out < kQBeam; ++out) {
                        uint32_t k = keys[0], v = ids[0];
                        #pragma unroll
                        for (int j = 1; j < items; ++j) {
                            if (keys[j] < k) { k = keys[j]; v = ids[j]; }
                        }
                        const uint32_t best = __reduce_min_sync(0xffffffffu, k);
                        if (best == ~0u) break;
                        const uint32_t vv = __shfl_sync(0xffffffffu, v, best & 31u);
                        #pragma unroll
                        for (int j = 0; j < items; ++j) if (ids[j] == vv) keys[j] = ~0u;
                        if (lane == out) {
                            my_sc = best >> 7;
                            const uint64_t pq = s_beam_q[(best & 127u) >> 2];
                            my_q = (p == 1) ? ((pq & 0xffffull) | (uint64_t(vv) << 16))
                                            : ((pq & 0xffffffffull) | (uint64_t(vv) << 32));
                        }
                    }
                    __syncwarp();
                    if (lane < kQBeam) {
                        s_beam_sc[lane] = my_sc;
                        s_beam_q[lane]  = my_q;
                    }
                }
                __syncthreads();
            } else {
                const uint32_t m0 = __reduce_min_sync(0xffffffffu, r0);
                if (lane == 0) {
                    s_prop_cost[warp] = (m0 == ~0u) ? ~0u : (m0 >> 12);
                    s_prop_quad[warp] = (b_q & 0xffffffffffffull) | (uint64_t(m0 & 4095u) << 48);
                }
                __syncthreads();
            }
        }

        // Step 3: Warp 0 sorts all beams, keeps 16 and publishes to global workspace
        if (warp == 0) {
            uint32_t pk = (lane < kQBeam) ? s_prop_cost[lane] : 0xffffffffu;
            uint64_t pq = (lane < kQBeam) ? s_prop_quad[lane] : 0ull;
            par32_warp_sort_beams(pk, pq, lane);
            if (lane < kQProp) {
                par32_st_gpu_u32(g_prop_c + c * kQProp + lane, pk);
                par32_st_gpu_u64(g_prop_q + c * kQProp + lane, pq);
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 4: CTA 0 arbiter (reuses s_scr.arb)
        if (c == 0) {
            if (tid < 32 * kQProp) {
                const int i = tid;
                s_scr.arb.cost[i & (kQProp - 1)][i / kQProp] = par32_ld_gpu_u32(g_prop_c + i);
                s_scr.arb.quad[i & (kQProp - 1)][i / kQProp] = par32_ld_gpu_u64(g_prop_q + i);
            }
            __syncthreads();
            if (tid < 32) {
                int ptr = 0; bool done = false; uint64_t win_q = 0ull;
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
                        if (pc != 0xffffffffu) key = (pc << 5) | uint32_t(lane);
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
                if (done) {
                    #pragma unroll
                    for (int p = 0; p < 4; ++p) s_win[lane][p] = uint16_t(win_q >> (16 * p));
                }
            }
            __syncthreads();

            // Only CTA 0 repairs collisions. The proposal buffer is now dead.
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
            if (tid < 32) {
                #pragma unroll
                for (int p = 0; p < 4; ++p) {
                    const uint16_t v = s_win[lane][p];
                    s_prev[lane][p] = v;
                    if (s == 0) s_first[lane][p] = v;
                    perm[size_t(grp) * 4096u + par32_perm_idx(lane, s, p)] = v;
                }
                par32_st_gpu_u64(g_win_q + lane, par32_pack_quad(s_win[lane][0], s_win[lane][1],
                                                                s_win[lane][2], s_win[lane][3]));
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        if (tid < 32) {
            const uint64_t q = par32_ld_gpu_u64(g_win_q + tid);
            #pragma unroll
            for (int p = 0; p < 4; ++p) {
                const uint16_t v = uint16_t(q >> (16 * p));
                s_used[v] = 1u;
                if (tid == c) {
                    s_cp[p] = v;
                    if (s == 0) s_cf[p] = v;
                }
            }
        }
        __syncthreads();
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

template<int W01 = 35, int P12 = 31, int P23 = 34, int P30 = 24,
         int WR1 = 11, int PID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8>
__global__ void __launch_bounds__(256, 3)
par32_parc4_d4_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                 Workspace* __restrict__ ws,
                                 uint16_t* __restrict__ perm,
                                 int grp_offset) {
    constexpr int W12=P12, W23=W01, W30=P30, WID=PID;
    union SharedBuf {
        struct {
            uint32_t top[32][128]; // Store vertex ID and distance.
            uint8_t  used[4096];    //  4,096 B
            uint16_t pc[4096];     // packed (six-neighbor price, list length)
            union { uint32_t wbest[2][8]; uint64_t picks[128][4]; };
        } p1;
        struct {
            uint8_t d[160][160];
            uint16_t ids[160],pair[160],pen[160],active[160];
            int count[8];  // fits below p1.wbest
        } last;
        struct {
            uint32_t tail[4096];    // 16,384 B (packed [dr0,dr1,dr2,dr3])
            uint32_t wtop[8][8];    //    256 B
            uint32_t top8[8];       //     32 B
            uint64_t vertices[1024];
            uint32_t costs[1024];
            uint32_t prev[4];
            uint16_t intra[1024];
            int gaps[32];
            uint32_t dp[8], nxt[8][8], advance[8];
            uint8_t taken[1024];
        } d4;
        struct {
            uint32_t owner[1024];    // rank, score and chain for this step
            uint32_t arb_c[8][33];  //  1,056 B
            uint16_t rq[32];        //     64 B
            uint32_t mat[32][33];   //  4,224 B
        } cl;
        struct {
            uint8_t mat[128][128];
            uint16_t v[128];
            int order[128], dp[32][64], buf[1024], ori[32];
        } pol;
        struct {
            int which[2],excess,verts[256],sum[2][32],in[2][32],solution[256];
            unsigned best[8];
            uint8_t d[16][256];
            union { int seam[4][1024]; uint8_t links[64][16]; }; int ue[512],us[512],flip[2][32];
        } arc;
        struct {
            uint16_t v[256];
            uint8_t edge[96][16],ring[256];
            int dp[32][64], tmp[1024];
            uint16_t wing[64][64];
        } bridge;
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
    uint16_t* pgrp       = ws->pot        + size_t(g0);
    uint32_t* cnb_grp    = ws->comp_nb    + size_t(g0) * 16u; // 16-word neighbor stride
    uint64_t* clm_grp    = ws->claim      + size_t(g0);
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

            #pragma unroll 1
            for (int tile = 0; tile < 8; ++tile) {
              const int group = tile * 32 + lane;
              const uint4 pack = __ldg(reinterpret_cast<const uint4*>(drow32) + group);
              #pragma unroll
              for (int i = 0; i < 4; ++i) {
                const int col0 = group * 16 + i * 4;
                const uint32_t w = i == 0 ? pack.x : i == 1 ? pack.y : i == 2 ? pack.z : pack.w;
                const uint32_t lt = __vcmpltu4(w, r3_splat);
                if (lt) {
                    const uint32_t u4 = check_used ? su32[group * 4 + i] : 0u;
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
    // Phase 2: compact neighbor lists and a product budget on candidate ranks
    // -------------------------------------------------------------------------
    #pragma unroll 1
    for (int rd = 0; rd < 9; ++rd) {
        if (rd > 0) {
            reinterpret_cast<uint4*>(smem.p1.used)[tid] =
                par32_ld_gpu_u4(reinterpret_cast<const uint4*>(ugrp) + tid);
            __syncthreads();
            if ((REF1 > 0 && rd == 4) || (REF2 > 0 && rd == 8)) {
                extract_topk32(true);
            }
        }

        // Store the shortlist and triple-buffered price messages in retired topk.
        uint32_t* msg = ws->topk + g0*32;

        const int steps = rd<4 ? 8 : (rd<6 ? 6 : (rd==6?3:1));
        // Step 2a: Compact alive neighbors & dual potential pot[u] = sum(top 6 alive)
        if (tid < 128) {
            const int u = c * 128 + tid;
            par32_st_gpu_u64(clm_grp + u, ~0ull);
            par32_st_gpu_u32(msg+u,~0u);
            par32_st_gpu_u32(msg+4096+u,~0u);
            if (smem.p1.used[u]) {
                par32_st_gpu_u16(pgrp + u, 0u);
            } else {
                uint32_t* dst = cnb_grp + size_t(u) * 16u;
                int cnt = 0, pcnt = 0, sum_d = 0, last_d = 160;
                for (int i = 0; i < 32 && cnt < 15; ++i) {
                    const uint32_t e=smem.p1.top[i][tid];
                    if(e==~0u)break;
                    const int v=int(e&4095);
                    if (!smem.p1.used[v]) {
                        par32_st_gpu_u32(dst + cnt, e);
                        ++cnt;
                        if (pcnt < 6) {
                            const int d = int(e >> 12);
                            last_d = d; sum_d += d; ++pcnt;
                        }
                    }
                }
                while (pcnt < 6) { sum_d += last_d; ++pcnt; }
                par32_st_gpu_u16(pgrp + u, uint16_t(16*sum_d+cnt));
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        #pragma unroll
        for (int k=0;k<2;k++) {
            int t=k*256+tid;
            reinterpret_cast<uint4*>(smem.p1.pc)[t]=
                par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pgrp)+t);
        }
        __syncthreads();

        // Step 2b. Each lane owns a (c,d) pair in each half. The four
        // eight-lane groups fetch contiguous lists, then share a via shuffle.
        const int di = lane & 7;
        #pragma unroll 1
        for (int ri = 0; ri < 16; ++ri) {
            const int b = c * 128 + warp * 16 + ri;
            if (smem.p1.used[b]) {

                continue;
            }
            const int nb = smem.p1.pc[b]&15, pb=smem.p1.pc[b]>>4;
            const uint32_t e = lane < nb
                ? par32_ld_gpu_u32(cnb_grp + size_t(b) * 16u + lane) : 0u;
            const unsigned data=e|(unsigned(smem.p1.pc[e&4095]>>4)<<20);
            int best_score = 0x3fffffff, best_a = -1, best_c = -1, best_d = -1, raw=0;
            #pragma unroll 1
            for (int half = 0; half < nb; half += 4) {
                const int ci = half + (lane >> 3);
                const unsigned cc=__shfl_sync(0xffffffffu,data,ci);
                const int cv=int(cc&4095), dbc=int((cc>>12)&255), pc=int(cc>>20);
                const int nc=ci<nb ? smem.p1.pc[cv]&15 : 0;
                const uint32_t cd = di < nc
                    ? par32_ld_gpu_u32(cnb_grp + size_t(cv) * 16u + di) : 0u;
                const int dv = int(cd & 4095u), dcd = int(cd >> 12);
                const bool valid = di < nc && dv != b && (ci+1)*(di+1) <= 80;
                const int pd = smem.p1.pc[dv]>>4;
                // The path d-c-b-a is also tested by c. Assign it to
                // one endpoint of b-c when both rank budgets admit it.
                unsigned rev=__ballot_sync(0xffffffffu,di<nc && dv==b);
                int rci=__ffs(int((rev >> (lane&24))&255))-1;
                bool mirror=(rci>=0 && (rci<ci || (rci==ci && cv<b)));
                #pragma unroll
                for (int ai = 0; ai < 15; ++ai) {
                    const unsigned aa=__shfl_sync(0xffffffffu,data,ai);
                    const int av=int(aa&4095), dab=int((aa>>12)&255), pa=int(aa>>20);
                    if (valid && (!mirror || ai>=8) && ai < nb && ai != ci && dv != av && (ai+1)*(ci+1)*(di+1) <= 80) {
                        const int dda = int(__ldg(dgrp + size_t(av) * 4096u + dv));
                        // Discount the cold wrap edge, retaining flexibility for links.
                        const int odd = dab+dcd, even = dbc+dda;
                        const int peak=max(max(dab,dcd),max(dbc,dda));
                        const int cycle = 198*(odd+even)+17*min(odd,even)-30*peak;
                        const int score = cycle - 54*(pa+pb+pc+pd);
                        if (score < best_score) {
                            best_score = score; raw=cycle;
                            best_a = av; best_c = cv; best_d = dv;
                        }
                    }
                }
            }

            // Keep distinct lane winners: each represents a different continuation.
            uint32_t rank = best_a<0 ? ~0u : (unsigned(best_score+524288)<<5)+lane;
            #pragma unroll 1
            for(int j=0;j<4;++j){
                unsigned win=__reduce_min_sync(0xffffffffu,rank);
                if(lane==int(win&31u)){
                    uint64_t val = win==~0u ? ~0ull : (uint64_t(raw)<<36) | (uint64_t(best_a)<<24) |
                                       (uint64_t(best_c)<<12) | uint64_t(best_d);
                    smem.p1.picks[b&127][j]=val;
                    rank=~0u;
                }
            }
        }
        __syncthreads();
        // Damped cavity prices. A message on a given 4-cycle excludes
        // that cycle at every vertex where it was the cheapest bidder.
        // Otherwise interpolate the two cheapest distinct incoming offers.
        uint64_t prev0=0, prev1=0;
        #pragma unroll 1
        for(int it=0; it<=steps; ++it){
            uint32_t* out = msg+8192*(it%3);
            if(tid<128 && it+1<steps){
                uint32_t* next=msg+8192*((it+1)%3)+128*c+tid;
                par32_st_gpu_u32(next,~0u);
                par32_st_gpu_u32(next+4096,~0u);
            }
            // The first and second prices are adjacent; gather just the
            // four pairs needed per local candidate rather than replicating
            // the entire bid book across all CTAs in every iteration.
            const uint64_t* src=reinterpret_cast<const uint64_t*>(msg+8192*((it+2)%3));
            #pragma unroll 1
            for(int g=tid;g<512;g+=256){
                const int z=(g>>2)*8+(g&3);
                const int b=128*c+(z>>3);
                if(smem.p1.used[b])continue;
                const uint64_t q=smem.p1.picks[g>>2][g&3];
                if(q==~0ull)continue;
                const int a=(q>>24)&4095, cv=(q>>12)&4095, d=q&4095;
                uint64_t prev=g<256?prev0:prev1;
                auto price = [&](int v,int j) -> int {
                    uint64_t pair=it?par32_ld_gpu_u64(src+v):0;
                    const int best=int(uint32_t(pair));
                    const int p=it ? (uint32_t(pair>>32)==~0u ? best : int(pair>>32)) : int(smem.p1.pc[v]);
                    return it ? (uint16_t(prev>>(16*j))==best?p+((3*(p-best))>>3):best+(2*(p-best)>>3)) : 54*(p>>4);
                };
                int pa=price(a,0),pb=price(b,1),pc=price(cv,2),pd=price(d,3);
                const int score=int(q>>36)-pa-pb-pc-pd;
                if(it<steps){
                    auto offer = [&](int v,int p)->uint64_t{
                        unsigned bid=unsigned(max(0,min(65535,p+((score*5)>>4))));
                        unsigned was=atomicMin(out+2*v,bid);
                        if(was!=bid && was!=~0u)atomicMin(out+2*v+1,max(was,bid));
                        return bid;
                    };
                    uint64_t val=offer(a,pa)+(offer(b,pb)<<16)+(offer(cv,pc)<<32)+(offer(d,pd)<<48);
                    if(g<256)prev0=val;else prev1=val;
                }else if(rd>=7 || score < -420){
                    const unsigned long long key=(uint64_t(524288+score)<<16) | (8*b+(z&7));
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp+a),key);
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp+b),key);
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp+cv),key);
                    atomicMin(reinterpret_cast<unsigned long long*>(clm_grp+d),key);
                }
            }
            par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
        }

        // Step 2c: Accept vertex-disjoint winning 4-cycles directly into ws->q_verts
        if (tid < 128) {
            const int b = c * 128 + tid;
            const uint64_t key = par32_ld_gpu_u64(clm_grp + b);
            if (key != ~0ull && int((key>>3)&4095)==b) {
                const uint64_t pk = smem.p1.picks[tid][key&3];
                const uint16_t a  = (pk>>24)&4095;
                const uint16_t bb = b;
                const uint16_t cv = (pk>>12)&4095;
                const uint16_t dv = pk&4095;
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
    // Phase 3a: CTA-0 greedy overflow and priced two-hop completion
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
        for (int q = q_start; q < 984; ++q) {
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
        // Tail: exact minimum reduced 4-cycle containing a chosen anchor.
        // Fixing its opposite leaves two independent 2-hop paths, except
        // that their intermediates must differ (top two on each suffice).
        __syncthreads();
        auto& t=smem.last;
        static_assert(sizeof(smem.last)<=28672, "Tail storage must end before p1.wbest");
        int first=max(q_start,984), n=(1024-first)*4;
        unsigned live=(~umask)&65535u;
        int num=__popc(live),scan=num;
        #pragma unroll
        for(int h=1;h<=16;h*=2){
            int v=__shfl_up_sync(0xffffffffu,scan,h);
            if(lane>=h)scan+=v;
        }
        if(lane==31)t.count[warp]=scan;
        __syncthreads();
        int pos=scan-num;
        #pragma unroll
        for(int w=0;w<7;++w)if(w<warp)pos+=t.count[w];
        while(live){t.ids[pos++]=base_v+__ffs(live)-1;live&=live-1;}
        if(tid<n)t.active[tid]=1;
        __syncthreads();
        #pragma unroll 1
        for(int i=tid;i<n*n;i+=256){
            int x=i/n,y=i%n;
            t.d[x][y]=__ldg(dgrp+4096*t.ids[x]+t.ids[y]);
        }
        __syncthreads();
        #pragma unroll 1
        for(int q=first;q<1024;q++){
            bool present=tid<n && t.active[tid];
            int m0=256,m1=256,m2=256;
            if(present){
                #pragma unroll 1
                for(int h=0;h<n;h++)if(t.active[h]&&h!=tid){
                    int v=t.d[h][tid];
                    m2=min(m2,max(m1,v));m1=min(m1,max(m0,v));m0=min(m0,v);
                }
                t.pen[tid]=14*(m0+m1+m2);
            }
            int a=block_min_p1(present?unsigned((768-m0-m1-m2)*256+tid):~0u,0)&255;
            unsigned candidate=~0u;
            if(present && tid!=a){
                int p=1<<29,pp=p,r=p,rr=p;
                #pragma unroll 1
                for(int h=0;h<n;h++)if(t.active[h]&&h!=a&&h!=tid){
                    int x=t.d[h][a],y=t.d[h][tid],z=t.pen[h];
                    int l=(35*x+28*y-z)*256+h, b=(28*x+35*y-z)*256+h;
                    pp=min(pp,max(p,l));p=min(p,l);
                    rr=min(rr,max(r,b));r=min(r,b);
                }
                if((p&255)==(r&255)){
                    if(pp-p<rr-r)p=pp;else r=rr;
                }
                t.pair[tid]=(p&255)+256*(r&255);
                candidate=unsigned(40000+(p>>8)+(r>>8)-t.pen[tid])*256+tid;
            }
            int j=block_min_p1(candidate,1)&255;
            if(!tid){
                int b=t.pair[j]&255,d1=t.pair[j]>>8;
                t.active[a]=t.active[b]=t.active[j]=t.active[d1]=0;
                uint16_t* out=ws->q_verts+(gq0+q)*4;
                par32_st_gpu_u16(out,t.ids[a]);par32_st_gpu_u16(out+1,t.ids[b]);
                par32_st_gpu_u16(out+2,t.ids[j]);par32_st_gpu_u16(out+3,t.ids[d1]);
            }
            __syncthreads();
        }
    }

    // Overlap D4 initialization of the committed prefix with CTA 0's
    // fallback completion. Only CTA 0 consumes the just-written tail.
    __syncthreads();
    const int prefix = int(par32_ld_gpu_u32(&ws->quad_cnt[grp]));
    const int first_q = c ? (c-1)*64 : prefix;
    const int end_q = c ? min(prefix,first_q+64) : 1024;
    #pragma unroll 1
    for(int q=first_q+tid;q<end_q;q+=256){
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
        // An inflexible quad is harder to fit later. Discount a quarter of its
        // mean orientation penalty. A common shift keeps packed costs unsigned.
        // Proposal DP approximates 23 by 01 so that each ring and its
        // reversal cost the same. Relative D4 penalties fit in 8 bits
        // per rotation at 32 units per tick, including the scarcity bias.
        const uint32_t shift = 2048u - ((r0+r1+r2+r3+r4+r5+r6+r7 - 8u*mn) >> 5);
        par32_st_gpu_u16(pgrp + q, uint16_t(shift)); // retired prices, for close only
        uint16_t* pi = ws->q_pi + size_t(gq) * 8u;
        par32_st_gpu_u16(pi + 0, uint16_t(r0 - mn + shift)); par32_st_gpu_u16(pi + 1, uint16_t(r1 - mn + shift));
        par32_st_gpu_u16(pi + 2, uint16_t(r2 - mn + shift)); par32_st_gpu_u16(pi + 3, uint16_t(r3 - mn + shift));
        par32_st_gpu_u16(pi + 4, uint16_t(r4 - mn + shift)); par32_st_gpu_u16(pi + 5, uint16_t(r5 - mn + shift));
        par32_st_gpu_u16(pi + 6, uint16_t(r6 - mn + shift)); par32_st_gpu_u16(pi + 7, uint16_t(r7 - mn + shift));

        par32_st_gpu_u16(pgrp+1024+q,uint16_t(mn));
        if (q < 32) {
            par32_st_gpu_u32(cnb_grp+q,mn-11340u);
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

    // Cache immutable quads and the four distinct wrap costs above
    // both the transposed distance rows and CTA-0 arbitration scratch.
    #pragma unroll 1
    for (int q=tid; q<1024; q+=256) {
        smem.d4.taken[q]=uint8_t(q<32);
        smem.d4.intra[q]=par32_ld_gpu_u16(pgrp+1024+q);
        smem.d4.vertices[q]=par32_ld_gpu_u64(reinterpret_cast<const uint64_t*>(qv_base)+q);
        unsigned pc=0;
        uint64_t raw=par32_ld_gpu_u64(reinterpret_cast<const uint64_t*>(pi_base)+2*q);
        #pragma unroll
        for(int j=0;j<4;j++)pc|=unsigned((uint16_t(raw>>(16*j))+16)>>5)<<(8*j);
        smem.d4.costs[q]=pc;
    }
    // A chain with above-average cumulative cost bids a little harder
    // for the cheaper quads. Limit the feedback to protect total savings.
    auto bias = [&](int q, int gap) -> int {
        return (max(-8000,min(8000,gap))*max(-4000,min(4000,int(smem.d4.intra[q])-11340))) >> 16;
    };
    uint4* forecast = reinterpret_cast<uint4*>(ws->topk+g0*32);
    // Sparse transition table, then ping-pong buffers for directed
    // continuation prices. Each entry identifies both quad and D4 state.
    uint32_t* arcs=ws->topk+g0*32+8192;
    uint32_t* prices=arcs+8192*4;
    unsigned f0=~0u,f1=~0u,f2=~0u,f3=~0u,f4=~0u,f5=~0u,f6=~0u,f7=~0u;
    auto ringprice=[](unsigned pc,int o){return ((pc>>(8*((o&4)?((o+1)&3):o)))&255u)<<5;};
    auto baseprice=[&](unsigned pc){return min(min(ringprice(pc,0),ringprice(pc,1)),min(ringprice(pc,2),ringprice(pc,3)));};
    // Eight-state forward DP. Reuse the circulant D4 diagonals for all
    // source/destination comparisons, both in forecasting and assembly.
        auto extend = [&](int q, int slot) -> uint32_t {
                const uint64_t quad = smem.d4.vertices[q];
                const uint16_t a0 = uint16_t(quad), a1 = uint16_t(quad >> 16);
                const uint16_t a2 = uint16_t(quad >> 32), a3 = uint16_t(quad >> 48);
                const uint32_t u0=smem.d4.tail[a0];
                const uint32_t u1=smem.d4.tail[a1];
                const uint32_t u2=smem.d4.tail[a2];
                const uint32_t u3=smem.d4.tail[a3];
                const uint32_t m0=((u0>>0)&255u)+((u1>>8)&255u)+((u2>>16)&255u)+((u3>>24)&255u);
                const uint32_t m1=((u1>>0)&255u)+((u2>>8)&255u)+((u3>>16)&255u)+((u0>>24)&255u);
                const uint32_t m2=((u2>>0)&255u)+((u3>>8)&255u)+((u0>>16)&255u)+((u1>>24)&255u);
                const uint32_t m3=((u3>>0)&255u)+((u0>>8)&255u)+((u1>>16)&255u)+((u2>>24)&255u);
                const uint32_t m4=((u0>>0)&255u)+((u3>>8)&255u)+((u2>>16)&255u)+((u1>>24)&255u);
                const uint32_t m5=((u1>>0)&255u)+((u0>>8)&255u)+((u3>>16)&255u)+((u2>>24)&255u);
                const uint32_t m6=((u2>>0)&255u)+((u1>>8)&255u)+((u0>>16)&255u)+((u3>>24)&255u);
                const uint32_t m7=((u3>>0)&255u)+((u2>>8)&255u)+((u1>>16)&255u)+((u0>>24)&255u);
                const uint32_t pc = smem.d4.costs[q];
                const unsigned L01=PID*m0+WR1*m1;
                const unsigned L12=PID*m1+WR1*m2;
                const unsigned L23=PID*m2+WR1*m3;
                const unsigned L30=PID*m3+WR1*m0;
                const unsigned L47=PID*m4+WR1*m7;
                const unsigned L54=PID*m5+WR1*m4;
                const unsigned L65=PID*m6+WR1*m5;
                const unsigned L76=PID*m7+WR1*m6;
                const unsigned L45=PID*m4+WR1*m5;
                const unsigned L56=PID*m5+WR1*m6;
                const unsigned L67=PID*m6+WR1*m7;
                const unsigned L74=PID*m7+WR1*m4;
                const unsigned L03=PID*m0+WR1*m3;
                const unsigned L10=PID*m1+WR1*m0;
                const unsigned L21=PID*m2+WR1*m1;
                const unsigned L32=PID*m3+WR1*m2;
                unsigned base=baseprice(pc);
                if(slot==-2){
                    unsigned best=~0u;
                    unsigned pick0=min(min(min((ringprice(pc,0)+L01-base)*8u+0,(ringprice(pc,1)+L12-base)*8u+1),min((ringprice(pc,2)+L23-base)*8u+2,(ringprice(pc,3)+L30-base)*8u+3)),min(min((ringprice(pc,4)+L47-base)*8u+4,(ringprice(pc,5)+L54-base)*8u+5),min((ringprice(pc,6)+L65-base)*8u+6,(ringprice(pc,7)+L76-base)*8u+7)));
                    unsigned a0=pick0>>3;
                    f0=min(f0,(pick0<<10)+q);
                    best=min(best,a0+smem.d4.dp[0]);
                    unsigned pick1=min(min(min((ringprice(pc,0)+L30-base)*8u+0,(ringprice(pc,1)+L01-base)*8u+1),min((ringprice(pc,2)+L12-base)*8u+2,(ringprice(pc,3)+L23-base)*8u+3)),min(min((ringprice(pc,4)+L54-base)*8u+4,(ringprice(pc,5)+L65-base)*8u+5),min((ringprice(pc,6)+L76-base)*8u+6,(ringprice(pc,7)+L47-base)*8u+7)));
                    unsigned a1=pick1>>3;
                    f1=min(f1,(pick1<<10)+q);
                    best=min(best,a1+smem.d4.dp[1]);
                    unsigned pick2=min(min(min((ringprice(pc,0)+L23-base)*8u+0,(ringprice(pc,1)+L30-base)*8u+1),min((ringprice(pc,2)+L01-base)*8u+2,(ringprice(pc,3)+L12-base)*8u+3)),min(min((ringprice(pc,4)+L65-base)*8u+4,(ringprice(pc,5)+L76-base)*8u+5),min((ringprice(pc,6)+L47-base)*8u+6,(ringprice(pc,7)+L54-base)*8u+7)));
                    unsigned a2=pick2>>3;
                    f2=min(f2,(pick2<<10)+q);
                    best=min(best,a2+smem.d4.dp[2]);
                    unsigned pick3=min(min(min((ringprice(pc,0)+L12-base)*8u+0,(ringprice(pc,1)+L23-base)*8u+1),min((ringprice(pc,2)+L30-base)*8u+2,(ringprice(pc,3)+L01-base)*8u+3)),min(min((ringprice(pc,4)+L76-base)*8u+4,(ringprice(pc,5)+L47-base)*8u+5),min((ringprice(pc,6)+L54-base)*8u+6,(ringprice(pc,7)+L65-base)*8u+7)));
                    unsigned a3=pick3>>3;
                    f3=min(f3,(pick3<<10)+q);
                    best=min(best,a3+smem.d4.dp[3]);
                    unsigned pick4=min(min(min((ringprice(pc,0)+L45-base)*8u+0,(ringprice(pc,1)+L56-base)*8u+1),min((ringprice(pc,2)+L67-base)*8u+2,(ringprice(pc,3)+L74-base)*8u+3)),min(min((ringprice(pc,4)+L03-base)*8u+4,(ringprice(pc,5)+L10-base)*8u+5),min((ringprice(pc,6)+L21-base)*8u+6,(ringprice(pc,7)+L32-base)*8u+7)));
                    unsigned a4=pick4>>3;
                    f4=min(f4,(pick4<<10)+q);
                    best=min(best,a4+smem.d4.dp[4]);
                    unsigned pick5=min(min(min((ringprice(pc,0)+L56-base)*8u+0,(ringprice(pc,1)+L67-base)*8u+1),min((ringprice(pc,2)+L74-base)*8u+2,(ringprice(pc,3)+L45-base)*8u+3)),min(min((ringprice(pc,4)+L32-base)*8u+4,(ringprice(pc,5)+L03-base)*8u+5),min((ringprice(pc,6)+L10-base)*8u+6,(ringprice(pc,7)+L21-base)*8u+7)));
                    unsigned a5=pick5>>3;
                    f5=min(f5,(pick5<<10)+q);
                    best=min(best,a5+smem.d4.dp[5]);
                    unsigned pick6=min(min(min((ringprice(pc,0)+L67-base)*8u+0,(ringprice(pc,1)+L74-base)*8u+1),min((ringprice(pc,2)+L45-base)*8u+2,(ringprice(pc,3)+L56-base)*8u+3)),min(min((ringprice(pc,4)+L21-base)*8u+4,(ringprice(pc,5)+L32-base)*8u+5),min((ringprice(pc,6)+L03-base)*8u+6,(ringprice(pc,7)+L10-base)*8u+7)));
                    unsigned a6=pick6>>3;
                    f6=min(f6,(pick6<<10)+q);
                    best=min(best,a6+smem.d4.dp[6]);
                    unsigned pick7=min(min(min((ringprice(pc,0)+L74-base)*8u+0,(ringprice(pc,1)+L45-base)*8u+1),min((ringprice(pc,2)+L56-base)*8u+2,(ringprice(pc,3)+L67-base)*8u+3)),min(min((ringprice(pc,4)+L10-base)*8u+4,(ringprice(pc,5)+L21-base)*8u+5),min((ringprice(pc,6)+L32-base)*8u+6,(ringprice(pc,7)+L03-base)*8u+7)));
                    unsigned a7=pick7>>3;
                    f7=min(f7,(pick7<<10)+q);
                    best=min(best,a7+smem.d4.dp[7]);
                    return best;
                }
                const unsigned z0=ringprice(pc,0)+min(min(min(smem.d4.dp[0]+L01,smem.d4.dp[1]+L30),min(smem.d4.dp[2]+L23,smem.d4.dp[3]+L12)),min(min(smem.d4.dp[4]+L45,smem.d4.dp[5]+L56),min(smem.d4.dp[6]+L67,smem.d4.dp[7]+L74)));
                const unsigned z1=ringprice(pc,1)+min(min(min(smem.d4.dp[0]+L12,smem.d4.dp[1]+L01),min(smem.d4.dp[2]+L30,smem.d4.dp[3]+L23)),min(min(smem.d4.dp[4]+L56,smem.d4.dp[5]+L67),min(smem.d4.dp[6]+L74,smem.d4.dp[7]+L45)));
                const unsigned z2=ringprice(pc,2)+min(min(min(smem.d4.dp[0]+L23,smem.d4.dp[1]+L12),min(smem.d4.dp[2]+L01,smem.d4.dp[3]+L30)),min(min(smem.d4.dp[4]+L67,smem.d4.dp[5]+L74),min(smem.d4.dp[6]+L45,smem.d4.dp[7]+L56)));
                const unsigned z3=ringprice(pc,3)+min(min(min(smem.d4.dp[0]+L30,smem.d4.dp[1]+L23),min(smem.d4.dp[2]+L12,smem.d4.dp[3]+L01)),min(min(smem.d4.dp[4]+L74,smem.d4.dp[5]+L45),min(smem.d4.dp[6]+L56,smem.d4.dp[7]+L67)));
                const unsigned z4=ringprice(pc,4)+min(min(min(smem.d4.dp[0]+L47,smem.d4.dp[1]+L54),min(smem.d4.dp[2]+L65,smem.d4.dp[3]+L76)),min(min(smem.d4.dp[4]+L03,smem.d4.dp[5]+L32),min(smem.d4.dp[6]+L21,smem.d4.dp[7]+L10)));
                const unsigned z5=ringprice(pc,5)+min(min(min(smem.d4.dp[0]+L54,smem.d4.dp[1]+L65),min(smem.d4.dp[2]+L76,smem.d4.dp[3]+L47)),min(min(smem.d4.dp[4]+L10,smem.d4.dp[5]+L03),min(smem.d4.dp[6]+L32,smem.d4.dp[7]+L21)));
                const unsigned z6=ringprice(pc,6)+min(min(min(smem.d4.dp[0]+L65,smem.d4.dp[1]+L76),min(smem.d4.dp[2]+L47,smem.d4.dp[3]+L54)),min(min(smem.d4.dp[4]+L21,smem.d4.dp[5]+L10),min(smem.d4.dp[6]+L03,smem.d4.dp[7]+L32)));
                const unsigned z7=ringprice(pc,7)+min(min(min(smem.d4.dp[0]+L76,smem.d4.dp[1]+L47),min(smem.d4.dp[2]+L54,smem.d4.dp[3]+L65)),min(min(smem.d4.dp[4]+L32,smem.d4.dp[5]+L21),min(smem.d4.dp[6]+L10,smem.d4.dp[7]+L03)));
                const unsigned bv=min(min(min(8*z0+0,8*z1+1),min(8*z2+2,8*z3+3)),min(min(8*z4+4,8*z5+5),min(8*z6+6,8*z7+7)));
                if(slot>=0){
                    smem.d4.advance[slot]=bv>>3;
                    smem.d4.nxt[slot][0]=z0-(bv>>3);
                    smem.d4.nxt[slot][1]=z1-(bv>>3);
                    smem.d4.nxt[slot][2]=z2-(bv>>3);
                    smem.d4.nxt[slot][3]=z3-(bv>>3);
                    smem.d4.nxt[slot][4]=z4-(bv>>3);
                    smem.d4.nxt[slot][5]=z5-(bv>>3);
                    smem.d4.nxt[slot][6]=z6-(bv>>3);
                    smem.d4.nxt[slot][7]=z7-(bv>>3);
                }
                if(slot==-1){
                    // Even an excellent successor is unlikely to compensate a
                    // large prefix deficit. Use static pricing on distant bids.
                    if((bv>>3)>8800u)return bv+8*475u;
                    auto two=[&](unsigned opts){
                        unsigned first=(6380u<<10),second=first;
                        auto offer=[&](unsigned x){
                            if(!smem.d4.taken[x&1023u]){
                                second=first;
                                first=((3800u+((x>>10)&63u)*44u)<<10)+(x&1023u);
                            }
                        };
                        offer(opts>>16);offer(opts);
                        return make_uint4(first>>10,second>>10,first&1023,0);
                    };
                    auto paircost=[&](uint4 a,uint4 b){
                        return a.z==b.z?min(a.y+b.x,b.y+a.x):a.x+b.x;
                    };
                    unsigned m=~0u,dual=~0u;
                    uint4 p0=par32_ld_gpu_u4(forecast+2*q+0);
                    {
                        uint4 a=two(p0.x),b=two(p0.y);
                        m=min(m,min((z0+a.x*11/16)*8+0,(z7+b.x*11/16)*8+7));
                        dual=min(dual,paircost(a,b)+ringprice(pc,0)-base);
                    }
                    {
                        uint4 a=two(p0.z),b=two(p0.w);
                        m=min(m,min((z1+a.x*11/16)*8+1,(z4+b.x*11/16)*8+4));
                        dual=min(dual,paircost(a,b)+ringprice(pc,1)-base);
                    }
                    uint4 p1=par32_ld_gpu_u4(forecast+2*q+1);
                    {
                        uint4 a=two(p1.x),b=two(p1.y);
                        m=min(m,min((z2+a.x*11/16)*8+2,(z5+b.x*11/16)*8+5));
                        dual=min(dual,paircost(a,b)+ringprice(pc,2)-base);
                    }
                    {
                        uint4 a=two(p1.z),b=two(p1.w);
                        m=min(m,min((z3+a.x*11/16)*8+3,(z6+b.x*11/16)*8+6));
                        dual=min(dual,paircost(a,b)+ringprice(pc,3)-base);
                    }
                    return m+8*(1500u-dual*13/32);
                }
                return bv;
        };
    // Estimate a scarcity price for each quad. Average its best eight
    // incident links under independent reorientation of both endpoints.
    __syncthreads();
    #pragma unroll 1
    for (int ri=0; ri<32; ++ri) {
        const int row=c*32+ri;
        const uint64_t pv=smem.d4.vertices[row];
        if(tid<8){
            unsigned p=smem.d4.costs[row];
            smem.d4.dp[tid]=ringprice(p,tid)-baseprice(p);
        }
        const int pr0=uint16_t(pv), pr1=uint16_t(pv>>16), pr2=uint16_t(pv>>32), pr3=uint16_t(pv>>48);
        const uint4 v0 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr0) * 4096u) + tid);
        const uint4 v1 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr1) * 4096u) + tid);
        const uint4 v2 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr2) * 4096u) + tid);
        const uint4 v3 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr3) * 4096u) + tid);
        store_pack4(tid * 4 + 0, v0.x, v1.x, v2.x, v3.x);
        store_pack4(tid * 4 + 1, v0.y, v1.y, v2.y, v3.y);
        store_pack4(tid * 4 + 2, v0.z, v1.z, v2.z, v3.z);
        store_pack4(tid * 4 + 3, v0.w, v1.w, v2.w, v3.w);
        __syncthreads();

        f0=f1=f2=f3=f4=f5=f6=f7=~0u;
        #pragma unroll 1
        for (int m=0;m<4;++m) {
            const int q=4*tid+m;
            if(q!=row)extend(q,-2);
        }
        __syncthreads();
        smem.d4.tail[tid]=f0;
        smem.d4.tail[256+tid]=f1;
        smem.d4.tail[512+tid]=f2;
        smem.d4.tail[768+tid]=f3;
        smem.d4.tail[1024+tid]=f4;
        smem.d4.tail[1280+tid]=f5;
        smem.d4.tail[1536+tid]=f6;
        smem.d4.tail[1792+tid]=f7;

        __syncthreads();
        {
            // Four best successors per state from independent 4-quad groups.
            uint32_t a=~0u,b=~0u,h=~0u,j=~0u;
            #pragma unroll
            for(int t=0;t<8;++t)par32_ins_top4(smem.d4.tail[256*warp+32*t+lane],a,b,h,j);
            #pragma unroll
            for(int t=0;t<4;t++){
                unsigned win=__reduce_min_sync(0xffffffffu,a);
                if(!lane)par32_st_gpu_u32(arcs+32*row+4*warp+t,win);
                if(win==a){a=b;b=h;h=j;j=~0u;}
            }
        }
        __syncthreads();
    }
    par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    // Sparse min-sum on the eight oriented continuations. Reversing a
    // chain and reflecting around the wrap edge exchanges its two ports.
    // Require distinct neighbours, and suppress immediate backtracking.
    {
        int u=c*256+tid, row=u>>3, x=tid&7;
        uint4 near4=par32_ld_gpu_u4(reinterpret_cast<uint4*>(arcs)+u);
        unsigned pc=smem.d4.costs[row];
        int penalty=ringprice(pc,x)-baseprice(pc);
        int old=0;
        #pragma unroll 1
        for(int iter=0;iter<=3;++iter){
            unsigned a=~0u,b=~0u;
            #pragma unroll 2
            for(int j=0;j<4;++j){
                unsigned h=j<2?(j?near4.y:near4.x):(j==2?near4.z:near4.w);
                int next=h&1023, y=(h>>10)&7;
                int val=h>>13;
                if(iter){
                    unsigned msg=par32_ld_gpu_u32(prices+8192*((iter-1)&1)+8*next+y);
                    val+=int(msg>>20)-2048;
                    if((msg&1023)==row)val+=(msg>>10)&1023;
                }
                unsigned k=unsigned(max(0,val))*1024+next;
                b=min(b,max(a,k));a=min(a,k);
            }
            int rev=(x&4)?((x+1)&3):4+((x+3)&3);
            unsigned d=__shfl_sync(0xffffffffu,a,(lane&24)+rev);
            unsigned e=__shfl_sync(0xffffffffu,b,(lane&24)+rev);
            int delta=int(b>>10)-int(a>>10);
            int joint=penalty+int(a>>10)+int(d>>10);
            if((d&1023)==(a&1023))joint+=min(delta,int(e>>10)-int(d>>10));
            #pragma unroll
            for(int k=1;k<=4;k*=2)joint=min(joint,__shfl_sync(0xffffffffu,joint,lane^k));
            if(!iter && !x)par32_st_gpu_u16(pgrp+2048+row,uint16_t(joint/2));
            int p=int(a>>10)-joint/2;
            old=(old+3*p)/4;
            if(iter<3){
                unsigned msg=(unsigned(max(0,min(4095,old+2048)))<<20)+(min(1023,delta)<<10)+(a&1023);
                par32_st_gpu_u32(prices+8192*(iter&1)+u,msg);
            }else{
                auto pack=[&](unsigned v){return (v&1023)|(max(0,min(63,(int(v>>10)-3778)/44))<<10);};
                int state=x<4?2*x:2*((x+1)&3)+1;
                par32_st_gpu_u32(reinterpret_cast<uint32_t*>(forecast+2*row)+state,pack(a)|(pack(b)<<16));
            }
            par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
        }
    }
    #pragma unroll 1
    for (int q=tid;q<1024;q+=256) {
        const int scarcity=int(par32_ld_gpu_u16(pgrp+2048+q));
        const int adjust=max(-960,min(960,(5860-scarcity)*2/8));
        smem.d4.costs[q]+=unsigned(adjust>>5)*0x01010101u;
    }
    if (tid<32) smem.d4.gaps[tid]=int(par32_ld_gpu_u32(cnb_grp+tid));
    if(tid<4)smem.d4.prev[tid]=uint16_t(smem.d4.vertices[c]>>(16*tid));
    __syncthreads();
    if(tid<8){
        unsigned p=smem.d4.costs[c];
        smem.d4.dp[tid]=ringprice(p,tid)-baseprice(p);
    }
    __syncthreads();
    #pragma unroll 1
    for (int s = 1; s <= 30; ++s) {
        // Ping-pong proposals. All CTAs reproduce the same arbitration
        // locally; this step's layer fence also retires last step's reads.
        uint32_t* bids = cnb_grp+256+256*(s&1);
        const int pr0 = smem.d4.prev[0], pr1 = smem.d4.prev[1], pr2 = smem.d4.prev[2], pr3 = smem.d4.prev[3];
        const unsigned flags=reinterpret_cast<const uint32_t*>(smem.d4.taken)[tid];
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
        #pragma unroll 1
        for (int m = 0; m < 4; ++m) {
            const int q = 4*tid+m;
            if (!(flags & (255u<<(8*m)))) {
                const uint32_t bv = extend(q,-1);
                par32_ins_top4(((bv >> 3) + 1024u + unsigned(bias(q,smem.d4.gaps[c]))) << 13 | (uint32_t(q) << 3) | (bv & 7u), r0, r1, r2, r3);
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
            __syncwarp();
            if (lane<8) extend((smem.d4.top8[lane]>>3)&1023, lane);
            __syncwarp();
            // Preserve the forecast order, but use the true prefix increment
            // for arbitration and chain cost feedback.
            if(lane<8){
                unsigned key=smem.d4.top8[lane];
                if(key!=~0u)smem.d4.top8[lane]=(key&8191u)|(smem.d4.advance[lane]<<13);
            }
            __syncwarp();
            if (lane == 0) {
                uint4* out4 = reinterpret_cast<uint4*>(bids + c * 8);
                par32_st_gpu_u4(out4 + 0, make_uint4(smem.d4.top8[0], smem.d4.top8[1], smem.d4.top8[2], smem.d4.top8[3]));
                par32_st_gpu_u4(out4 + 1, make_uint4(smem.d4.top8[4], smem.d4.top8[5], smem.d4.top8[6], smem.d4.top8[7]));
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 4b. One parallel auction per proposal rank. A later
        // rank cannot displace an earlier winner, even on a cost tie.
        {
            if(tid<64){
                uint4 t=par32_ld_gpu_u4(reinterpret_cast<const uint4*>(bids)+tid);
                auto* dest=smem.d4.tail+1024+(tid&1)*132+(tid>>1);
                dest[0]=t.x;dest[33]=t.y;dest[66]=t.z;dest[99]=t.w;
            }
            #pragma unroll
            for (int j = 0; j < 4; ++j) smem.d4.tail[tid + j * 256] = 0xffffffffu;
            __syncthreads();
            if (tid < 32) {
                int win_q = -1, win_ori = 0, win_score = 9400, chosen = -1;
                for (unsigned k = 0; k < 8 && __any_sync(0xffffffffu, win_q < 0); ++k) {
                    const uint32_t v = smem.d4.tail[1024+k*33+lane];
                    const int q = int((v >> 3) & 1023u);
                    const bool bid = win_q < 0 && v != 0xffffffffu;
                    const uint32_t key = (k << 24) | ((v >> 13) << 5) | uint32_t(lane);
                    if (bid) atomicMin(&smem.d4.tail[q], key);
                    __syncwarp();
                    if (bid && smem.d4.tail[q] == key) {
                        win_q = q;
                        win_ori = int(v & 7u);
                        win_score = int(v >> 13);
                        chosen = int(k);
                    }
                    __syncwarp();
                }
                // Exhausted lists take unused quads in ascending order.
                // All owners remain visible until the last lane has a winner.
                unsigned pending = __ballot_sync(0xffffffffu, win_q < 0);
                for (int base = 0; pending && base < 1024; base += 32) {
                    const int q = base + lane;
                    unsigned avail = __ballot_sync(0xffffffffu,
                        smem.d4.tail[q] == 0xffffffffu && !smem.d4.taken[q]);
                    while (pending && avail) {
                        if (lane == __ffs(int(pending)) - 1) win_q = base + __ffs(int(avail)) - 1;
                        pending &= pending - 1;
                        avail &= avail - 1;
                    }
                }
                __syncwarp();
                const int prev = smem.d4.gaps[lane];
                const unsigned pc = smem.d4.costs[win_q];
                const int step = win_score + int(smem.d4.intra[win_q])
                               - int(baseprice(pc));
                const int mean = int(__reduce_add_sync(0xffffffffu,unsigned(step))>>5);
                smem.d4.gaps[lane] = prev+step-mean;
                smem.d4.taken[win_q] = 1;
                const int d4_step = (win_ori & 4) ? -1 : 1, d4_start = win_ori & 3;
                const uint64_t vertices = smem.d4.vertices[win_q];
                const uint16_t q0 = uint16_t(vertices>>(16*d4_start));
                const uint16_t q1 = uint16_t(vertices>>(16*((d4_start+d4_step)&3)));
                const uint16_t q2 = uint16_t(vertices>>(16*((d4_start+2*d4_step)&3)));
                const uint16_t q3 = uint16_t(vertices>>(16*((d4_start+3*d4_step)&3)));
                if (lane==c) {
                    #pragma unroll
                    for (int j=0; j<8; ++j) {
                        if(j<4)smem.d4.prev[j]=uint16_t(vertices>>(16*j));
                        smem.d4.dp[j]= chosen>=0 ? smem.d4.nxt[chosen][j] : ringprice(pc,j)-baseprice(pc);
                    }
                }
                // Ownership stays with the same CTA through cyclic close.
                if (lane==c) {
                    const int slot = (lane >> 1) * 64 + s * 2 + (lane & 1);
                    par32_st_gpu_u16(perm + g0 + 4 * slot + 0,q0);
                    par32_st_gpu_u16(perm + g0 + 4 * slot + 1,q1);
                    par32_st_gpu_u16(perm + g0 + 4 * slot + 2,q2);
                    par32_st_gpu_u16(perm + g0 + 4 * slot + 3,q3);
                }
            }
            __syncthreads();
        }
    }

    // -------------------------------------------------------------------------
    // Phase 5: compact each copy of the taken vector locally. This is
    // disjoint from cl.owner and cl.rq in shared memory.
    // -------------------------------------------------------------------------
    {
        const uint32_t flags = reinterpret_cast<const uint32_t*>(smem.d4.taken)[tid];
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
        if(!c && tid<32)par32_st_gpu_u32(cnb_grp+5200+tid,smem.cl.rq[tid]);
    }
    // Final scoring uses the asymmetric intra weights, even though
    // the forward proposal DP approximates 23 by 01.
    auto wt=[](int k){return (k&2)?((k&1)?P30:P23):((k&1)?P12:W01);};
    // Each CTA solves its row. Use a min-plus reduction of the 30 existing
    // transitions, retaining the cost for every pair of endpoint states.
    // Closing a row now accounts for the complete cyclic orientation DP,
    // including the possible relative half-turn of the two ends.
    {
        auto& z=smem.bridge;
        int s=tid>>2, k=tid&3;
        if(s<31)z.v[tid]=par32_ld_gpu_u16(perm+g0+par32_perm_idx(c,s,k));
        if(s>=32){
            int q=smem.cl.rq[s-32];
            z.v[tid]=par32_ld_gpu_u16(qv_base+4*q+k);
        }
        __syncthreads();
        if(s!=31) z.ring[tid]=__ldg(dgrp+4096*z.v[tid]+z.v[s*4+((k+1)&3)]);
        #pragma unroll 1
        for(int i=tid;i<96*16;i+=256){
            int l=i>>4, a=l<32?l:(l<64?30:l-32), b=l<32?l+1:(l<64?l:0);
            if(l!=30 && l!=31)z.edge[l][i&15]=__ldg(dgrp+4096*z.v[4*a+((i>>2)&3)]+z.v[4*b+(i&3)]);
        }
        __syncthreads();
        auto idx=[&](int o,int u){return (o+((o&4)?-u:u))&3;};
        auto hcost=[&](int q,int o){
            int val=0;
            #pragma unroll
            for(int j=0;j<4;j++)val+=wt(j)*z.ring[4*q+idx(o,j+(o>>2))];
            return val;
        };
        #pragma unroll 1
        for(int i=tid;i<96*64;i+=256){
            int l=i>>6, x=(i>>3)&7,y=i&7;
            if(l==30||l==31) {
                z.dp[l][i&63]=x==y?(l==30?hcost(30,x):0):10000000;
            }else{
                int score=0;
                #pragma unroll
                for(int u=0;u<4;++u){
                    int a=4*idx(x,u);
                    score+=WR1*int(z.edge[l][a+idx(y,u+1)])+PID*int(z.edge[l][a+idx(y,u)]);
                }
                if(l<30)z.dp[l][i&63]=score+hcost(l,x);
                else z.wing[l-32][i&63]=uint16_t(score);
            }
        }
        __syncthreads();
        #pragma unroll 1
        for(int h=1;h<=16;h*=2){
            for(int i=tid;i<1024/h;i+=256){
                int left=(i>>6)*2*h, x=(i>>3)&7, y=i&7, val=100000000;
                #pragma unroll
                for(int j=0;j<8;++j)val=min(val,z.dp[left][8*x+j]+z.dp[left+h][8*j+y]);
                z.tmp[i]=val;
            }
            __syncthreads();
            for(int i=tid;i<1024/h;i+=256)z.dp[(i>>6)*2*h][i&63]=z.tmp[i];
            __syncthreads();
        }
        // Lane indexes candidate; each warp tries one orientation of it.
        int val=100000000;
        #pragma unroll 1
        for(int x=0;x<8;++x){
            int path=100000000;
            #pragma unroll
            for(int y=0;y<8;++y)path=min(path,z.dp[0][8*x+y]+int(z.wing[lane][8*y+warp]));
            val=min(val,path+int(z.wing[lane+32][8*warp+x]));
        }
        z.tmp[tid]=val+hcost(32+lane,warp);
        __syncthreads();
        if(!warp){
            int cost=z.tmp[lane];
            #pragma unroll
            for(int o=1;o<8;++o)cost=min(cost,z.tmp[32*o+lane]);
            par32_st_gpu_u32(cnb_grp+4096+32*c+lane,cost);
        }
    }
    par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    // Same deterministic Hungarian in each block. Consume just our row.
    {
        if(tid<32)smem.cl.rq[tid]=par32_ld_gpu_u32(cnb_grp+5200+tid);
        #pragma unroll
        for(int i=tid;i<1024;i+=256){
            int cost=par32_ld_gpu_u32(cnb_grp+4096+i);
            int over=max(0,cost-558500);
            smem.cl.mat[i>>5][lane]=8*(cost+2*over);
        }
        __syncthreads();

        if (tid < 32) {
            // One lane per column; price = negated column dual.
            // Dijkstra on alternating paths, then augment along the predecessors.
            int price = 0, row = -1;
            #pragma unroll 1
            for (int root = 0; root < 32; ++root) {
                int r = root, from = -1, pred = -1, offset = 0;
                int slack = 1 << 24;
                bool settled = false;
                while (true) {
                    const int cost = int(smem.cl.mat[r][lane] >> 3) + price - offset;
                    if (!settled && cost < slack) { slack = cost; pred = from; }
                    const unsigned next = __reduce_min_sync(0xffffffffu,
                        settled ? 0xffffffffu : (unsigned(slack) << 5) | unsigned(lane));
                    const int delta = int(next >> 5);
                    if (settled) price += delta;
                    else slack -= delta;
                    from = int(next & 31u);
                    settled |= lane == from;
                    r = __shfl_sync(0xffffffffu, row, from);
                    if (r < 0) break;
                    // Normalize the next row by its assigned cost.
                    offset = __shfl_sync(0xffffffffu, price, from)
                           + int(smem.cl.mat[r][from] >> 3);
                }
                while (from >= 0) {
                    const int prev = __shfl_sync(0xffffffffu, pred, from);
                    const int v = __shfl_sync(0xffffffffu, row, prev & 31);
                    if (lane == from) row = prev < 0 ? root : v;
                    from = prev;
                }
            }
            smem.cl.owner[row] = lane;
            __syncwarp();
            if(lane==c){
            const int my_j = int(smem.cl.owner[lane]);
            const int my_ori = int(smem.cl.mat[lane][my_j] & 7u);
            const int wq = int(smem.cl.rq[my_j]);
            const int d4_step = (my_ori & 4) ? -1 : 1, d4_start = my_ori & 3;
            const uint16_t q0 = par32_ld_gpu_u16(qv_base + wq * 4 + d4_start);
            const uint16_t q1 = par32_ld_gpu_u16(qv_base + wq * 4 + ((d4_start + d4_step) & 3));
            const uint16_t q2 = par32_ld_gpu_u16(qv_base + wq * 4 + ((d4_start + 2 * d4_step) & 3));
            const uint16_t q3 = par32_ld_gpu_u16(qv_base + wq * 4 + ((d4_start + 3 * d4_step) & 3));
            const int slot = (lane >> 1) * 64 + 31 * 2 + (lane & 1);
            par32_st_gpu_u16(perm + g0 + 4 * slot + 0,q0);
            par32_st_gpu_u16(perm + g0 + 4 * slot + 1,q1);
            par32_st_gpu_u16(perm + g0 + 4 * slot + 2,q2);
            par32_st_gpu_u16(perm + g0 + 4 * slot + 3,q3);
            }
        }
    }
    // Phase 6. Work independently on 32 cyclic chains.
    __syncthreads();
    auto& p = smem.pol;
    const int dst = g0 + (c >> 1)*256 + (c & 1)*4 + (tid >> 2)*8 + (tid & 3);
    if (tid < 128) {
        p.v[tid] = par32_ld_gpu_u16(perm + dst);
        p.order[tid] = tid;
    }
    __syncthreads();
    #pragma unroll 4
    for (int i = tid; i < 128*128; i += 256) {
        const int a = i >> 7, b = i & 127;
        if (a < b) {
            uint8_t d = __ldg(dgrp + int(p.v[a])*4096 + int(p.v[b]));
            p.mat[a][b] = d;
            p.mat[b][a] = d;
        }
    }
    __syncthreads();
    auto at = [&](int s, int k, int o) -> int {
        const int j = (o + ((o & 4) ? -k : k)) & 3;
        return p.order[(s & 31)*4 + j];
    };
    auto link = [&](int a, int b, int oa, int ob) -> int {
        int sum = 0;
        #pragma unroll 2
        for (int k = 0; k < 4; ++k) {
            const int v = at(a,k,oa);
            sum += WR1*int(p.mat[v][at(b,k+1,ob)]) + PID*int(p.mat[v][at(b,k,ob)]);
        }
        return sum;
    };
    // Cyclic Viterbi via a balanced tree of min-plus products. Reuse each
    // right child's storage for the argmin table of the parent.
    auto orient = [&]() {
        const int u = tid >> 3, x = tid & 7;
        int cost = 0;
        #pragma unroll
        for (int k=0; k<4; ++k)
            cost += (k==0?3237:k==1?2960:k==2?3156:2268)*int(p.mat[at(u,k,x)][at(u,k+1,x)]);
        #pragma unroll 1
        for(int y=0;y<8;++y){
            // Centiwatt precision for all 32*8*8 states. The packed
            // min-plus product is bounded by 8*32*255*16145+7.
            int val=cost;
            #pragma unroll 2
            for(int j=0;j<4;++j){
                int v=at(u,j,x);
                val+=917*int(p.mat[v][at(u+1,j+1,y)])+214*int(p.mat[v][at(u+1,j,y)]);
            }
            p.dp[u][8*x+y]=val;
        }
        __syncthreads();
        #pragma unroll 1
        for (int h=1; h<32; h*=2) {
            #pragma unroll 1
            for (int i=tid; i<1024/h; i+=256) {
                int left = (i >> 6)*2*h, r = (i>>3)&7, col = i&7;
                int best = 0x7fffffff;
                #pragma unroll
                for (int j=0; j<8; ++j)
                    best = min(best, (p.dp[left][8*r+j]+p.dp[left+h][8*j+col])*8+j);
                p.buf[i] = best;
            }
            __syncthreads();
            for (int i=tid; i<1024/h; i+=256) {
                int left = (i >> 6)*2*h;
                p.dp[left][i&63] = p.buf[i]>>3;
                p.dp[left+h][i&63] = p.buf[i]&7;
            }
            __syncthreads();
        }
        if (tid<32) {
            const unsigned v = __reduce_min_sync(0xffffffffu, unsigned(p.dp[0][9*x]*8+x));
            if (tid==0) p.ori[0] = v&7;
            __syncwarp();
            #pragma unroll
            for (int h=16; h>0; h/=2) {
                if ((tid & (2*h-1)) == h)
                    p.ori[tid] = p.dp[tid][8*p.ori[tid-h]+p.ori[(tid+h)&31]];
                __syncwarp();
            }
        }
        __syncthreads();
        int out = at(tid>>2,tid&3,p.ori[(tid>>2)&31]);
        __syncthreads();
        if (tid<128) p.order[tid]=out;
        __syncthreads();
    };
    orient();
    // One transformation per warp. Scan intra and reversed connector
    // changes together. The link at the first quad is external, so omit it.
    auto ring=[&](int a,int o){
        int v=0;
        #pragma unroll
        for(int j=0;j<4;++j)v+=wt(j)*p.mat[at(a,j,o)][at(a,j+1,o)];
        return v;
    };
    #pragma unroll 1
    for(int it=0;it<4;++it){
        int a=lane,o=warp,cur=link(a-1,a,0,0);
        if(!warp)p.ori[a]=cur;
        int inc=link(a,a-1,o,o)-cur;
        int acc=ring(a,o)-ring(a,0)+inc;
        #pragma unroll
        for(int h=1;h<=16;h*=2){
            int v=__shfl_up_sync(0xffffffffu,acc,h);
            if(lane>=h)acc+=v;
        }
        p.dp[warp][a]=acc;
        __syncthreads();
        int total=p.dp[warp][31],base=(a?p.dp[warp][a-1]:0)+inc;
        unsigned best=~0u;
        #pragma unroll 1
        for(int len=0;len<=30;len++){
            int b=a+len;
            int inner=p.dp[warp][b&31]+(b>=32?total:0)-base;
            int d=inner+link(a-1,b,0,o)+link(a,b+1,o,0)-cur-p.ori[(b+1)&31];
            if(d<0)best=min(best,(unsigned(400000+d)<<13)|unsigned(len*256+tid));
        }
        best=__reduce_min_sync(0xffffffffu,best);
        if(!lane)p.buf[warp]=best;
        __syncthreads();
        best=__reduce_min_sync(0xffffffffu,unsigned(p.buf[lane&7]));
        if(best==~0u)break;
        int start=best&31,len=(best>>8)&31,ori=(best>>5)&7;
        int i=((tid>>2)-start)&31;
        int v=at(start+len-i,tid&3,ori);
        __syncthreads();
        if(tid<128&&i<=len)p.order[tid]=v;
        __syncthreads();
    }
    __syncthreads();
    // Relocate a one- or two-quad run, reversing reflected pairs.
    #pragma unroll 1
    for(int it=0;it<4;++it){
        int a=lane,o=warp,two=(it>>1),rev=two*(o>>2);
        int change=ring(a,o)-ring(a,0);
        if(two)change+=ring(a+1,o)-ring(a+1,0)+link(a+rev,a+1-rev,o,o)-link(a,a+1,0,0);
        if(!warp)p.ori[a]=link(a-1,a,0,0);
        __syncthreads();
        change+=link(a-1,a+1+two,0,0)-p.ori[a]-p.ori[(a+1+two)&31];
        unsigned best=~0u;
        #pragma unroll 1
        for(int len=1+two;len<=30;++len){
            int b=a+len;
            int d=change+link(b,a+rev,0,o)+link(a+two-rev,b+1,o,0)-p.ori[(b+1)&31];
            if(d<0)best=min(best,(unsigned(100000+d)<<13)|unsigned(len*256+tid));
        }
        best=__reduce_min_sync(0xffffffffu,best);
        if(!lane)p.buf[warp]=int(best);
        __syncthreads();
        best=__reduce_min_sync(0xffffffffu,unsigned(p.buf[lane&7]));
        if(best==~0u){__syncthreads();if(two)break;it=1;continue;}
        int start=best&31,len=(best>>8)&31,ori=(best>>5)&7;
        int i=((tid>>2)-start)&31;
        bool moved=i>=len-two;
        int k=moved?((ori&4)?len-i:i-len+two):i+1+two;
        int v=at(start+k,tid&3,moved?ori:0);
        __syncthreads();
        if(tid<128&&i<=len)p.order[tid]=v;
        __syncthreads();
    }
    __syncthreads();
    orient();
    // Round-robin tournament within each parity, then adjacent joint
    // exchanges. Four colors (not two) isolate boundaries: each warp
    // owns two quads and never reads a neighbor modified this round.
    #pragma unroll 1
    for(int round=0;round<34;++round) {
        bool adj=round>=30;
        const int center=round>>1;
        const int sa=adj?(warp*4+((round-30)*3&3)):2*(warp==0?15:(center+warp)%15)+(round&1);
        const int sb=adj?((sa+1)&31):2*((center+15-warp)%15)+(round&1);
        int* u=p.dp[warp];                 // 8 positions by 8 vertices
        int* v=p.dp[8+warp];                // snapshots, bounds and winners
        if(lane<8) v[lane]=at(lane<4?sa:sb,lane&3,0);
        __syncwarp();
        int lv=lane&7, pos=lane>>3;
        #pragma unroll
        for(int side=0;side<2;++side) {
            int st=side?sb:sa, x=v[lv];
            // In adjacent rounds the central interface is a joint cost, not unary.
            int left=WR1*p.mat[x][at(st-1,pos-1,0)]+PID*p.mat[x][at(st-1,pos,0)];
            int right=WR1*p.mat[x][at(st+1,pos+1,0)]+PID*p.mat[x][at(st+1,pos,0)];
            u[side*32+lane]=adj?(side?right:left):left+right;
        }
        __syncwarp();
        if(lane<16){
            int off=(lane&8)*4+lv;
            v[8+lane]=min(min(u[off],u[off+8]),min(u[off+16],u[off+24]));
        }
        if(!lane){
            int now=0;
            #pragma unroll 2
            for(int j=0;j<8;++j)now+=u[9*j]+wt(j)*p.mat[v[j]][v[(j&4)|((j+1)&3)]];
            if(adj) {
                #pragma unroll
                for(int j=0;j<4;++j)now+=WR1*p.mat[v[j]][v[4+((j+1)&3)]]+PID*p.mat[v[j]][v[j+4]];
            }
            v[24]=now;
        }
        __syncwarp();
        int ceiling=v[24];
        unsigned best=~0u;
        int sol=0;
        // 16 single exchanges and complements, 36 double exchanges,
        // unchanged and fully exchanged sets. Packed nibble lists encode
        // only membership; all 24 orderings of a set are considered below.
        #pragma unroll 1
        for(int split=lane;split<70;split+=32){
            auto rot=[&](int i)->unsigned {
                if(i>=4)return i==4?0x3120u:0x2031u;
                return (0x32103210u>>(4*i))&65535u;
            };
            int m=split-32;
            unsigned a=rot(split<32?(split&3):m<36?m/6:0);
            unsigned b=rot(split<32?((split>>2)&3):m<36?m%6:0)+0x4444;
            unsigned mask=split<32?(split<16?15u:65520u):(m<36?255u:(split==68?0u:65535u));
            unsigned x=(a&~mask)|(b&mask), y=(b&~mask)|(a&mask);
            auto eval=[&](unsigned q,int side,int lim,bool bound)->unsigned {
                int i=q&7,j=(q>>4)&7,k=(q>>8)&7,l=(q>>12)&7;
                auto d=[&](int g,int h){return int(p.mat[v[g]][v[h]]);};
                int ij=d(i,j)+d(k,l),ik=d(i,k)+d(j,l),il=d(i,l)+d(j,k);
                
                int *lb=v+8+8*side;
                int unary=lb[i]+lb[j]+lb[k]+lb[l];
                // Pair the cheaper matching with the two larger weights;
                // bound the saving from swapping the two within each pair.
                auto lower=[&](int a,int b){
                    return P23*(a+b)+(W01-P23)*min(a,b);
                };
                auto upper=[&](int a,int b){
                    return P30*(a+b)+(P12-P30)*min(a,b);
                };
                int A=lower(d(i,j),d(k,l)),B=lower(d(i,k),d(j,l)),C=lower(d(i,l),d(j,k));
                int D=upper(d(i,j),d(k,l)),E=upper(d(i,k),d(j,l)),F=upper(d(i,l),d(j,k));
                int low=min(A+min(E,F),min(B+min(D,F),C+min(D,E)))+unary;
                if(bound || low>=lim)return unsigned(low)<<16;
                unsigned result=~0u;
                int *w=u+32*side;
                #pragma unroll 1
                for(int pattern=0;pattern<3;++pattern){
                    int r=pattern==1?k:j, t=pattern==0?k:pattern==1?j:l, h=pattern==2?k:l;
                    int f=pattern==1?ik:ij, g=pattern==2?ik:il;
                    int even=P23*f+P30*g, odd=P30*f+P23*g;
                    auto take=[&](int e,int b0,int b1,int b2,int b3){
                        unsigned val=e+(W01-P23)*d(b0,b1)+(P12-P30)*d(b1,b2)+w[b0]+w[8+b1]+w[16+b2]+w[24+b3];
                        result=min(result,(val<<16)|unsigned(b0+16*b1+256*b2+4096*b3));
                    };
                    take(even,i,r,t,h);take(even,t,h,i,r);take(even,r,i,h,t);take(even,h,t,r,i);
                    take(odd,r,t,h,i);take(odd,h,i,r,t);take(odd,i,h,t,r);take(odd,t,r,i,h);
                }
                return result;
            };
            int bx=eval(x,0,ceiling,true)>>16, by=eval(y,1,ceiling,true)>>16;
            if(bx+by>=ceiling) continue;
            if(adj){
                // Lower bound each source's two distinct middle edges independently.
                int a=y&7,b=(y>>4)&7,c1=(y>>8)&7,d=(y>>12)&7;
                auto dist=[&](int g,int h){return int(p.mat[v[g]][v[h]]);};
                int mid=0;
                #pragma unroll 1
                for(int j=0;j<4;++j){
                    int g=(x>>(4*j))&7;
                    int A=dist(g,a),B=dist(g,b),C=dist(g,c1),D=dist(g,d);
                    int lo=min(A,B),hi=min(C,D);
                    mid+=(WR1-PID)*min(lo,hi)+PID*min(min(A+B,C+D),lo+hi);
                }
                if(bx+by+mid>=ceiling)continue;
                // All permutations of a set: 3 diagonal choices and D4.
                auto perm4=[&](unsigned z,int j){
                    unsigned f=j<8?z:j<16?(z&0xf00f)|((z>>4)&0xf0)|((z<<4)&0xf00):
                            (z&0xff)|((z>>4)&0xf00)|((z<<4)&0xf000);
                    if(j&4)f=(f&0xf0f)|((f>>8)&0xf0)|((f<<8)&0xf000);
                    return ((f|(f<<16))>>(4*(j&3)))&65535u;
                };
                auto halfcost=[&](int off,unsigned z){
                    int g=z&7,h=(z>>4)&7,i=(z>>8)&7,j=(z>>12)&7;
                    return u[off+g]+u[off+8+h]+u[off+16+i]+u[off+24+j]+W01*dist(g,h)+P23*dist(i,j)+P30*dist(g,j)+P12*dist(h,i);
                };
                #pragma unroll 1
                for(int h=0;h<24;++h){
                    unsigned xx=perm4(x,h);
                    int l=halfcost(0,xx);
                    if(l+mid+by>=ceiling)continue;
                    #pragma unroll 1
                    for(int t=0;t<24;++t){
                        unsigned yy=perm4(y,t);
                        int cost=l+halfcost(32,yy);
                        if(cost+mid>=ceiling)continue;
                        #pragma unroll
                        for(int j=0;j<4;++j){
                            int g=(xx>>(4*j))&7;
                            cost+=PID*dist(g,(yy>>(4*j))&7)+WR1*dist(g,(yy>>(4*((j+1)&3)))&7);
                        }
                        if(cost<ceiling){best=unsigned(cost*32+lane);sol=int(xx|(yy<<16));ceiling=cost;}
                    }
                }
                continue;
            }
            unsigned tx=eval(x,0,ceiling-by,false);
            if(int(tx>>16)+by>=ceiling)continue;
            unsigned ty=eval(y,1,ceiling-int(tx>>16),false);
            int cost=int(tx>>16)+int(ty>>16);
            if(cost<ceiling){
                best=unsigned(cost*32+lane);sol=int((tx&65535u)|(ty<<16));ceiling=cost;
            }
        }
        best=__reduce_min_sync(0xffffffffu,best);
        if(best!=~0u){
            int out=__shfl_sync(0xffffffffu,sol,best&31);
            if(lane<8)p.order[(lane<4?sa:sb)*4+(lane&3)]=v[(unsigned(out)>>(4*lane))&7];
        }
        __syncthreads();
    }
    if (tid<128) par32_st_gpu_u16(perm+dst,p.v[p.order[tid]]);
    // Phase 7: pair weak and strong chains. Recompute six-axis costs in
    // centiwatts, including the 01/23 asymmetry when reversing each arc.
    #pragma unroll 1
    for(int pass=0;pass<2;++pass){
    const int cutoff=pass+1==2?115000:135000;
    // The first pass analyzes our own freshly stored chain. Only
    // subsequent passes require cross-CTA visibility of the swaps.
    if(pass) par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    else __syncthreads();
    if(tid<128)p.v[tid]=par32_ld_gpu_u16(perm+dst);
    __syncthreads();
    if(!warp){
        int edge=0,ringval=0,flip=0;
        #pragma unroll
        for(int j=0;j<4;j++){
            auto vd=[&](int i,int k){return int(p.v[4*(i&31)+(k&3)]);};
            auto dist=[&](int a,int b){return int(__ldg(dgrp+4096*a+b));};
            edge+=917*dist(vd(lane-1,j),vd(lane,j+1))+214*dist(vd(lane-1,j),vd(lane,j));
            int len=dist(vd(lane,j),vd(lane,j+1));
            ringval+=len*(j==0?3237:j==1?2960:j==2?3156:2268);
            flip+=len*(j==0?-81:j==2?81:0);
        }
        int x=edge+ringval;
        #pragma unroll
        for(int h=1;h<=16;h*=2){
            int a=__shfl_up_sync(0xffffffffu,x,h);
            int b=__shfl_up_sync(0xffffffffu,flip,h);
            if(lane>=h){x+=a;flip+=b;}
        }
        par32_st_gpu_u32(cnb_grp+c*64+lane,x);
        par32_st_gpu_u32(cnb_grp+c*64+32+lane,edge);
        par32_st_gpu_u32(cnb_grp+2112+c*32+lane,flip);
        if(lane==31)par32_st_gpu_u32(cnb_grp+2048+c,x);
    }
    par32_layer_barrier(bar_cnt,bar_sense,tid,local_sense);
    if(c<16){
        auto& m=smem.arc;
        if(!warp){
            int val=par32_ld_gpu_u32(cnb_grp+2048+lane);
            int avg=int(__reduce_add_sync(0xffffffffu,unsigned(val))>>5);
            unsigned key=unsigned(val)*32+lane; int rank=0;
            #pragma unroll
            for(int j=0;j<32;j++)rank+=key>__shfl_sync(0xffffffffu,key,j);
            if(rank==c)m.which[1]=lane;
            if(rank==31-c){m.which[0]=lane;m.excess=val-avg;}
        }
        __syncthreads();
        if(m.excess>cutoff){
            int side=tid>>7;
            m.verts[tid]=par32_ld_gpu_u16(perm+g0+par32_perm_idx(m.which[side],(tid>>2)&31,tid&3));
            if(tid<64){
                m.flip[tid>>5][lane]=par32_ld_gpu_u32(cnb_grp+2112+32*m.which[tid>>5]+lane);
            }
            if(tid<128){
                int s=tid>>6;
                int v=par32_ld_gpu_u32(cnb_grp+64*m.which[s]+(tid&63));
                if(tid&32)m.in[s][lane]=v;
                else m.sum[s][lane]=v;
            }
            __syncthreads();
            // Use one 4x4 tile per boundary, not five lookups per state
            // and position. Cache ring edges in the same scratch.
            #pragma unroll
            for(int j=0;j<4;++j){
                int q=tid>>2,n=(q&32)|((q+1)&31);
                m.links[q][(tid&3)*4+j]=__ldg(dgrp+4096*m.verts[tid]+m.verts[4*n+j]);
            }
            m.d[0][tid]=__ldg(dgrp+4096*m.verts[tid]+m.verts[(tid&252)+((tid+1)&3)]);
            __syncthreads();
            // Unary price for exposing either end of a fragment: reorient
            // the exposed quad but retain the link to the interior. E=0,
            // S=1. These prices add independently for length at least 3.
            auto rot=[](int o,int k){return (o+((o&4)?-k:k))&3;};
            for(int i=tid;i<64*8;i+=256){
                int q=i>>3, o=i&7;
                const int prev=(q&32)|((q-1)&31);
                int x=0,y=0;
                #pragma unroll 1
                for(int j=0;j<4;j++){
                    int k=rot(o,j);
                    int ring=(j==3?2268:j==1?2960:3197)*int(m.d[0][4*q+((k-((o>>2)&1))&3)]);
                    x+=ring+917*m.links[prev][4*((j-1)&3)+k]+214*m.links[prev][4*j+k];
                    y+=ring+917*m.links[q][4*k+((j+1)&3)]+214*m.links[q][4*k+j];
                }
                m.ue[i]=x;m.us[i]=y;
            }
            __syncthreads();
            // Record the best pair of D4 states for each of the four
            // boundary types. A simultaneous reversal preserves every
            // link; use the same end table in both traversal directions.
            #pragma unroll 1
            for(int cell=tid;cell<1024;cell+=256){
                int a=cell>>5,b=cell&31;
                #pragma unroll 4
                for(int j=0;j<16;j++)m.d[j][tid]=__ldg(dgrp+4096*m.verts[4*a+j/4]+m.verts[128+4*b+(j&3)]);
                int ee=0x7fffffff,es=ee,se=ee,ss=ee;
                #pragma unroll 1
                for(int r=0;r<64;r++){
                    int x=r&7,y=r>>3,i=8*a,j=256+8*b;
                    int ae=m.ue[i+x]-m.ue[i],as=m.us[i+x]-m.us[i];
                    int be=m.ue[j+y]-m.ue[j],bs=m.us[j+y]-m.us[j];
                    int u=0,v=0,w=0,h=0;
                    #pragma unroll
                    for(int k=0;k<4;k++){
                        auto dist=[&](int z){return int(m.d[4*rot(x,k)+rot(y,z)][tid]);};
                        int f=214*dist(k),g=214*dist(3-k);
                        u+=917*dist(k+1)+f;
                        v+=917*dist(k-1)+f;
                        w+=917*dist(2-k)+g;
                        h+=917*dist(-k)+g;
                    }
                    ee=min(ee,64*(ae+be+w)+r);
                    es=min(es,64*(ae+bs+u)+r);
                    se=min(se,64*(as+be+v)+r);
                    ss=min(ss,64*(as+bs+h)+r);
                }
                m.seam[0][cell]=ee;m.seam[1][cell]=es;
                m.seam[2][cell]=se;m.seam[3][cell]=ss;
            }
            __syncthreads();
            auto idx=[&](int a,int b){return 32*(a&31)+(b&31);};
            auto seam=[&](int side,int x,int y,int l,int rev,int end){
                int d=(side?y:x)+(end?l:-1), s=(side?x:y)+((end^rev)?l-1:0);
                int t=rev?end*3:1+(end^side);
                return m.seam[t][side?idx(s,d):idx(d,s)];
            };
            auto segment=[&](int s,int x,int l){
                int end=x+l-1;
                return m.sum[s][end&31]-(x?m.sum[s][x-1]:0)+(end>=32?m.sum[s][31]:0)-m.in[s][x];
            };
            auto reversal=[&](int side,int start,int len){
                int end=start+len-1;
                return m.flip[side][end&31]-(start?m.flip[side][start-1]:0)+(end>=32?m.flip[side][31]:0);
            };
            int ca=m.sum[0][31],cb=m.sum[1][31],ex=m.excess;
            unsigned best=~0u;
            int sol=0;
            #pragma unroll 1
            for(int z=tid+2048;z<16384;z+=256){
                int x=(z>>5)&31,y=z&31,l=1+(z>>10);
                int da=segment(1,y,l)-segment(0,x,l);
                int a=ca+da-m.in[0][x]-m.in[0][(x+l)&31];
                int b=cb-da-m.in[1][y]-m.in[1][(y+l)&31];
                int ma=0x7fffffff,mb=0x7fffffff;
                #pragma unroll
                for(int o=0;o<2;o++){
                    int ua=(seam(0,x,y,l,o,0)>>6)+(seam(0,x,y,l,o,1)>>6);
                    int ub=(seam(1,x,y,l,o,0)>>6)+(seam(1,x,y,l,o,1)>>6);
                    if(o){ua+=reversal(1,y,l);ub+=reversal(0,x,l);}
                    ma=min(ma,ua*4+o);mb=min(mb,ub*4+o);
                }
                a+=ma>>2;b+=mb>>2;
                int delta=a+b-ca-cb;
                int gain=min(ex-cutoff,ca-max(a,b));
                int score=gain-delta;
                if(score>0 && delta<310000 && gain>0){
                    unsigned k=unsigned(10000000-min(score/16,9999999))*256+tid;
                    if(k<best){best=k;sol=z+((ma&3)<<14)+((mb&3)<<16);}
                }
            }
            unsigned val=__reduce_min_sync(0xffffffffu,best);
            m.solution[tid]=sol;
            if(!lane)m.best[warp]=val;
            __syncthreads();
            val=__reduce_min_sync(0xffffffffu,m.best[lane&7]);
            if(val!=~0u){
                int z=m.solution[val&255],x=(z>>5)&31,y=z&31,l=1+((z>>10)&15);
                int rev=(z>>(14+side*2))&1, j=tid&3,i=(tid&127)>>2;
                if(i<l+2){
                    int h=(side?y:x)+i-1;
                    bool mobile=i>0&&i<=l;
                    int src=mobile?(side?x:y)+(rev?l-i:i-1):h;
                    int chain=side^int(mobile),r=0;
                    if(i<=1||i>=l)r=(seam(side,x,y,l,rev,i>=l)>>(3*chain))&7;
                    int v=m.verts[chain*128+4*(src&31)+rot(r,mobile&&rev?3-j:j)];
                    par32_st_gpu_u16(perm+g0+par32_perm_idx(m.which[side],h&31,j),v);
                }
            }
        }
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
