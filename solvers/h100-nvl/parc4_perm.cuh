#pragma once
// GPU-native zero-sort Dual-Potential Parallel 4-Cycle Packing (Dual-ParC4),
// 32-Chain Parallel D4 Quad Chaining (Par32-D4), and 128x128 native BMMA.AND.POPC
// distance matrix for exact bit-preserving channel permutation of W1..W4.
// All kernels compile to STACK:0 LOCAL:0 on sm_90a and capture cleanly into cudaGraphExec_t.

#include <cuda_runtime.h>
#include <cstdint>

#include "lap_edges.cuh"

// Wave 14 Astra K16 breakthroughs (default 0 = exact b68_stack parity).
#ifndef TPOW_DIAG_PROPOSE
#define TPOW_DIAG_PROPOSE 0
#endif
#ifndef TPOW_DIAG_P0
#define TPOW_DIAG_P0 0
#endif
#ifndef TPOW_DIAG_VERTEX
#define TPOW_DIAG_VERTEX 0
#endif
#ifndef TPOW_LAP_S4_QUAD
#define TPOW_LAP_S4_QUAD 0
#endif
#ifndef TPOW_P0_K32_LAP
#define TPOW_P0_K32_LAP 0
#endif
#ifndef TPOW_P0_K32_PATH_SWEEPS
#define TPOW_P0_K32_PATH_SWEEPS 4
#endif
#ifndef TPOW_P0_K32_VERT_SWEEPS
#define TPOW_P0_K32_VERT_SWEEPS 4
#endif
static_assert(0 <= TPOW_DIAG_PROPOSE && TPOW_DIAG_PROPOSE <= 12);
static_assert(0 <= TPOW_DIAG_P0 && TPOW_DIAG_P0 <= 2);
static_assert(TPOW_DIAG_VERTEX == 0 || TPOW_DIAG_VERTEX == 1);
static_assert(TPOW_LAP_S4_QUAD == 0 || TPOW_LAP_S4_QUAD == 1);
static_assert(0 <= TPOW_P0_K32_LAP && TPOW_P0_K32_LAP <= 3);
static_assert(!TPOW_DIAG_PROPOSE || (TPOW_D4_K_WEIGHT > 0 && TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE),
              "K16 proposals require precomputed W2..W4 columns in mode 3");

#ifndef TPOW_PERM_OVERLAP
#define TPOW_PERM_OVERLAP 0
#endif
#define TPOW_PERM_OVERLAP_ACTIVE (TPOW_PERM_OVERLAP && TPOW_PAR32_PARC4_ACTIVE && TPOW_JOINT_K && \
                                  TPOW_D4_K_WEIGHT > 0 && TPOW_SIDE_TOPO == 2 && TPOW_QB8_WAVES == 1 && \
                                  !(TPOW_TAIL_FUSE & 4) && TPOW_DIAG_PROPOSE == 0)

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

#ifndef TPOW_BOOTH_MSB
#define TPOW_BOOTH_MSB 0
#endif
static_assert(TPOW_BOOTH_MSB == 0 || TPOW_BOOTH_MSB == 1);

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
#if TPOW_BOOTH_MSB
                a0 &= 0x80808080u; a1 &= 0x80808080u;
                a2 &= 0x80808080u; a3 &= 0x80808080u;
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
#endif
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
#if TPOW_BOOTH_MSB
        int q = (v - 17792) >> 2;
#else
        int q = (v - 15744) >> 2;
#endif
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
template<int GSIZE, int K_MAX, int R_POT, bool SYM_CUT, bool OpenPath = false>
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
                int score;
                if constexpr (OpenPath) {
                    // Open 4-path a-b-c-d (no wrap d->a): exact 12:12 dual balance (4*3 edges vs 4*top3 pot), 0 global LDGs!
                    score = 4 * (dab + dbc + d_cd) - (pa + pb + pc + d_p);
                } else {
                    const int dda = int(__ldg(dgrp + size_t(a) * GSIZE + d_v));
                    score = R_POT * (dab + dbc + dda) - (pa + pb + pc) + d_term;
                }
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

template<int GSIZE, bool OpenPath = false>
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
                const uint32_t d = OpenPath
                    ? ((vc >> (b * 8)) & 255u)
                    : (10u * ((vc >> (b * 8)) & 255u) + 7u * ((va >> (b * 8)) & 255u));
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

template<int GSIZE, int K_MAX, int ROUNDS, int REF_RD, bool SYM_CUT, int N_LAYERS = 1, bool OpenPath = false>
inline void launch_parc4_quads_only(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm, cudaStream_t st) {
    constexpr int kNGrp = (N_LAYERS * 4096) / GSIZE;

    topk32_extract_kernel<GSIZE, false><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
    for (int rd = 0; rd < ROUNDS; ++rd) {
        if (REF_RD > 0 && rd == REF_RD) {
            topk32_extract_kernel<GSIZE, true><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
        }
        parc4_compact_pot_kernel<GSIZE, 3><<<dim3(GSIZE / 256, kNGrp), 256, 0, st>>>(ws);
        parc4_propose_kernel<GSIZE, K_MAX, 3, SYM_CUT, OpenPath><<<dim3(GSIZE / 8, kNGrp), 256, 0, st>>>(dist_u8, ws);
        parc4_accept_kernel<GSIZE><<<dim3(GSIZE / 256, kNGrp), 256, 0, st>>>(ws, perm);
    }
    parc4_tail_kernel<GSIZE, OpenPath><<<kNGrp, GSIZE / 4, 0, st>>>(dist_u8, ws, perm);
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
            asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(s) : "l"(bar_sense) : "memory");
            while (s != local_sense) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 700)
                asm volatile("nanosleep.u32 64;");
#endif
                asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(s) : "l"(bar_sense) : "memory");
            }
            asm volatile("fence.acquire.gpu;" ::: "memory");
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

#ifndef TPOW_K16_CROSS
#define TPOW_K16_CROSS 4u
#endif
#ifndef TPOW_D4_K16_CROSS
#define TPOW_D4_K16_CROSS 1
#endif
static_assert((TPOW_K16_CROSS & 1u) == 0u);
constexpr unsigned kLapK16Cross = unsigned(TPOW_K16_CROSS);
constexpr unsigned kLapK16CrossSeam = kLapK16Cross / 2u;

#if TPOW_D4_K_WEIGHT > 0
// Odd output chains lag four positions. Walking the physical K+32 wire
// advances a quad by either parity or eight positions with opposite parity.
// Both transitions advance the construction step by four modulo 32.
__host__ __device__ constexpr int d4_slot(int chain, int step, int group) {
    const int lag = TPOW_JOINT_K && group < 3 ? 4 * (chain & 1) : 0;
    return (chain >> 1) * 64 + ((step + 32 - lag) & 31) * 2 + (chain & 1);
}

// Chain owning the earlier endpoint, or -1 at an unscored boundary.
// W4 visits panels in reverse. Skip transitions between four-panel sets
// as in PR #1134 since their order depends on the weight bank.
__host__ __device__ constexpr int d4_k_source(int chain, int step, int group) {
    if (!TPOW_JOINT_K || group >= 3 || step < 4) return -1;
    if (chain & 1) return chain - 1;
    const int q = d4_slot(chain, step, group);
    const bool internal = (q & 16) != 0, reverse = group == 2;
    if (!internal && ((q >> 5) & 3) == (reverse ? 3 : 0)) return -1;
    const int prev = q + ((!internal && reverse) ? 49 : -15);
    return 2 * (prev >> 6) + 1;
}

#ifndef TPOW_FULL_WRAP960
#define TPOW_FULL_WRAP960 0
#endif
#if TPOW_FULL_WRAP960
__host__ __device__ constexpr int d4_k_wrap_target(int chain, int step, int group) {
    if (!TPOW_JOINT_K || group >= 3 || step < 28) return -1;
    if ((chain & 1) == 0) return chain + 1;
    const int q = d4_slot(chain, step, group);
    const bool internal = (q & 16) == 0, reverse = group == 2;
    if (!internal && ((q >> 5) & 3) == (reverse ? 0 : 3)) return -1;
    const int nxt = (q + ((!internal && reverse) ? -49 : 15)) & 1023;
    return 2 * (nxt >> 6);
}
#endif

#endif
// PART 0: the whole search. PART 1: phases 0 to 3, which pack the quads and read row distances only. PART 2: phases 4 and
// 5, which chain the quads and are the first to read the column distances. All state between the two is in Workspace.
#if TPOW_PERM_OVERLAP_ACTIVE
template<int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8, int PART = 0>
#else
template<int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8>
#endif
__global__ void __launch_bounds__(256, 2)
par32_parc4_d4_persistent_kernel(const uint8_t* __restrict__ dist_u8,
                                 Workspace* __restrict__ ws,
                                 uint16_t* __restrict__ perm,
                                 int grp_offset) {
#if !TPOW_PERM_OVERLAP_ACTIVE
    constexpr int PART = 0;
#endif
    union SharedBuf {
        struct {
            uint32_t top[32][128];  // CTA-local lists, unit stride in compact
            uint8_t  used[4096];    //  4,096 B
            uint32_t wbest[2][8];   //     64 B
        } p1;
        struct {
            union {
                struct {
                    uint32_t tail[4096];    // 16,384 B (packed [dr0,dr1,dr2,dr3])
                    uint32_t wtop[8][8];    //    256 B
                    uint32_t top8[8];       //     32 B
                } eval;
                struct {
                    uint32_t owner[1024];   //  4,096 B (rank, score and chain)
                    uint32_t arb_c[8][33];  //  1,056 B
                    uint32_t mat[32][33];   //  4,224 B
                } arb;
            };
            uint8_t  qused[1024];           //  1,024 B (persistent across Phase 4 & 5)
            uint16_t rq[32];                //     64 B (persistent across Phase 4b & 5)
        } d4;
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
    uint32_t* cnb_grp    = ws->comp_nb    + size_t(g0) * 8u; // compact K=8 stride -> 128 KiB/layer
    uint64_t* clm_grp    = ws->claim      + size_t(g0);
    uint64_t* pkey_grp   = ws->prop_key   + size_t(g0);
    uint64_t* pabcd_grp  = ws->prop_abcd  + size_t(g0);

    // PART 2 counts on words of its own, so it does not depend on how many barriers PART 1 passed.
    static_assert(PART >= 0 && PART <= 2);
    uint32_t* bar_cnt    = ws->bar_sync + grp * 64 + (PART == 2 ? 8 : 0);
    uint32_t* bar_sense  = ws->bar_sync + grp * 64 + (PART == 2 ? 40 : 32);
    uint32_t local_sense = 0u;

    if constexpr (PART != 2) {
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
                r3 = min(r3, max(r2, key));
                r2 = min(r2, max(r1, key));
                r1 = min(r1, max(r0, key));
                r0 = min(r0, key);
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
                r3_splat = min(255u, r3 >> 12) * 0x01010101u;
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
                // Price <= 3*255. Compact count <= 8 shares the same read.
                par32_st_gpu_u16(pgrp + u, uint16_t((cnt << 10) | sum_d));
            }
        }

        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

#if TPOW_DIAG_PROPOSE > 0
        // P1..P3 use the next weight matrix. P4 has no column table.
        const uint8_t* diag = grp < 3 ? dgrp + (size_t(4) << 24) : nullptr;
#endif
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
            const unsigned bp = par32_ld_gpu_u16(pgrp + b);
            const int nb = int(bp >> 10), pb = int(bp & 1023u);
            const uint32_t e = lane < nb
                ? par32_ld_gpu_u32(cnb_grp + size_t(b) * 8u + lane) : 0u;
            const int v = int(e & 4095u), dist = int(e >> 12);
            const unsigned vp = lane < nb ? par32_ld_gpu_u16(pgrp + v) : 0u;
            const int price = int(vp & 1023u), count = int(vp >> 10);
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
                const int pd = valid ? int(par32_ld_gpu_u16(pgrp + dv) & 1023u) : 0;
#if TPOW_DIAG_PROPOSE > 0
                const int bd = (valid && diag) ? int(__ldg(diag + size_t(b) * 4096u + dv)) : 160;
#endif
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
                        int score = 3 * cycle - 16 * (pa + pb + pc + pd);
#if TPOW_DIAG_PROPOSE > 0
                        if (diag) {
                            const int ac = int(__ldg(diag + size_t(av) * 4096u + cv));
                            // Minimum >= -16*4*765 - 3*12*320 = -60480 (fits uint32_t(wmin + 65536)).
                            score += 3 * TPOW_DIAG_PROPOSE * (ac + bd - 320);
                        }
#endif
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
#if TPOW_D4_K_WEIGHT <= 0
            const int slot0 = (q >> 1) * 64 + (q & 1);
#else
            const int slot0 = d4_slot(q, 0, grp);
#endif
            perm[g0 + 4 * slot0 + 0] = q0;
            perm[g0 + 4 * slot0 + 1] = q1;
            perm[g0 + 4 * slot0 + 2] = q2;
            perm[g0 + 4 * slot0 + 3] = q3;
        } else {
            par32_st_gpu_u8(ws->q_used + gq, 0u);
        }
    }

    if constexpr (PART == 0) par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);
    } // PART != 2

    if constexpr (PART != 1) {
    // -------------------------------------------------------------------------
    // Phase 4: Persistent 32-Chain Par32-D4 (s = 1..30, 1 barrier/step via
    // replicated 1-warp deterministic auction) + Parallel 32-CTA Phase 5 Close
    // -------------------------------------------------------------------------
    const uint16_t* qv_base = ws->q_verts + gq0 * 4;
    const uint16_t* pi_base = ws->q_pi    + gq0 * 8;
    uint32_t* cands_ping    = reinterpret_cast<uint32_t*>(pkey_grp);  // dead after Phase 2: 2 x 256 u32
    uint32_t* close_mat     = reinterpret_cast<uint32_t*>(pabcd_grp); // dead after Phase 2: 32 x 32 u32

#if TPOW_D4_K_WEIGHT <= 0
    auto store_pack4 = [&](int dst_q4, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
#else
    auto store_tail = [&](uint32_t* tail, int dst_q4, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
#endif
        const uint32_t t01_lo = __byte_perm(w0, w1, 0x5140u);
        const uint32_t t23_lo = __byte_perm(w2, w3, 0x5140u);
        const uint32_t t01_hi = __byte_perm(w0, w1, 0x7362u);
        const uint32_t t23_hi = __byte_perm(w2, w3, 0x7362u);
#if TPOW_D4_K_WEIGHT <= 0
        reinterpret_cast<uint4*>(smem.d4.eval.tail)[dst_q4] = make_uint4(
#else
        reinterpret_cast<uint4*>(tail)[dst_q4] = make_uint4(
#endif
            __byte_perm(t01_lo, t23_lo, 0x5410u),
            __byte_perm(t01_lo, t23_lo, 0x7632u),
            __byte_perm(t01_hi, t23_hi, 0x5410u),
            __byte_perm(t01_hi, t23_hi, 0x7632u));
    };

#if TPOW_D4_K_WEIGHT > 0
    auto store_pack4 = [&](int dst, uint32_t v0, uint32_t v1, uint32_t v2, uint32_t v3) {
        store_tail(smem.d4.eval.tail, dst, v0, v1, v2, v3);
    };

#endif
    // Phase 3b published all 1024 immutable quads and costs.
    // The same thread owns these four candidates on all thirty steps.
    __shared__ uint64_t vertices[4][256];
#if TPOW_D4_K_WEIGHT <= 0
    __shared__ uint4 costs[4][256];
#else
    // Keep four D4 price vectors per thread and reuse their former 16 KiB
    // of SMEM for the K distances. Each CTA already computes all 32 winners.
    // A local four-step history avoids adding any inter-CTA dependencies.
    uint4 costs[4];
    __shared__ __align__(16) uint32_t k_tail[4096];
    __shared__ uint64_t k_history[4][32];
#if TPOW_FULL_WRAP960
    __shared__ uint64_t k_first[4][32];
    if (tid < 32) {
        const uint64_t h0 = par32_ld_gpu_u64(
            reinterpret_cast<const uint64_t*>(ws->ch_first) + grp * 32 + tid);
        k_history[0][tid] = h0;
        k_first[0][tid] = h0;
    }
#else
    if (tid < 32)
        k_history[0][tid] = par32_ld_gpu_u64(
            reinterpret_cast<const uint64_t*>(ws->ch_first) + grp * 32 + tid);
#endif
#endif
    #pragma unroll
    for (int m = 0; m < 4; ++m) {
        const int q = tid + m * 256;
        vertices[m][tid] = par32_ld_gpu_u64(reinterpret_cast<const uint64_t*>(qv_base) + q);
#if TPOW_D4_K_WEIGHT <= 0
        costs[m][tid] = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pi_base) + q);
#else
        costs[m] = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pi_base) + q);
#endif
        smem.d4.qused[q] = (q < 32) ? 1u : 0u;
    }
    uint16_t pr0 = par32_ld_gpu_u16(ws->ch_first + gch * 4 + 0);
    uint16_t pr1 = par32_ld_gpu_u16(ws->ch_first + gch * 4 + 1);
    uint16_t pr2 = par32_ld_gpu_u16(ws->ch_first + gch * 4 + 2);
    uint16_t pr3 = par32_ld_gpu_u16(ws->ch_first + gch * 4 + 3);
    const uint16_t fr0 = pr0, fr1 = pr1, fr2 = pr2, fr3 = pr3;
    __syncthreads();

    #pragma unroll 1
    for (int s = 1; s <= 30; ++s) {
        uint8_t used[4];
        #pragma unroll
        for (int m = 0; m < 4; ++m)
            used[m] = smem.d4.qused[tid + m * 256];
#if TPOW_D4_K_WEIGHT > 0
        // The previous iteration ended with a CTA barrier. Read phase s-4
        // locally before the next auction replaces this history slot.
        const int from = d4_k_source(c, s, grp);
        if (from >= 0) {
            const uint64_t parent = k_history[s & 3][from];
            const uint8_t* cols = dgrp + size_t(4) * 4096u * 4096u;
            auto col = [&](int j) {
                const uint16_t k = uint16_t(parent >> (16 * j));
                return __ldg(reinterpret_cast<const uint4*>(cols + size_t(k) * 4096u) + tid);
            };
            const uint4 a = col(0), b = col(1), d = col(2), e = col(3);
            store_tail(k_tail, tid * 4 + 0, a.x, b.x, d.x, e.x);
            store_tail(k_tail, tid * 4 + 1, a.y, b.y, d.y, e.y);
            store_tail(k_tail, tid * 4 + 2, a.z, b.z, d.z, e.z);
            store_tail(k_tail, tid * 4 + 3, a.w, b.w, d.w, e.w);
        } else {
            #pragma unroll
            for (int j = 0; j < 4; ++j)
                reinterpret_cast<uint4*>(k_tail)[tid + 256 * j] = make_uint4(0u, 0u, 0u, 0u);
        }

#endif
        // Step 4a: All 32 CTAs evaluate 1024 quads against pr0..3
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
            if (!used[m]) {
                const uint64_t quad = vertices[m][tid];
                const uint16_t a0 = uint16_t(quad), a1 = uint16_t(quad >> 16);
                const uint16_t a2 = uint16_t(quad >> 32), a3 = uint16_t(quad >> 48);
                // Score rotations two apart as independent 16-bit lanes.
#if TPOW_D4_K_WEIGHT <= 0
                // Four links plus a penalty are at most 4*14*255 + 5618 < 65536.
#else
                // Include the column endpoint on the same D4 lane.
                constexpr unsigned wk = TPOW_D4_K_WEIGHT;
                static_assert(4u * (WR1 + WID + wk) * 255u + 5618u < 65536u);
#endif
                auto score_pair = [&](uint16_t ak, uint32_t& even, uint32_t& odd) {
                    const uint32_t pk = smem.d4.eval.tail[ak];
                    const uint32_t e = pk & 0x00ff00ffu;
                    const uint32_t o = (pk >> 8) & 0x00ff00ffu;
                    even = WR1 * __byte_perm(pk, 0u, 0x4143u) + WID * e;
                    odd  = WR1 * e + WID * o;
#if TPOW_D4_K_WEIGHT > 0
                    const uint32_t ck = k_tail[ak];
                    even += wk * (ck & 0x00ff00ffu);
                    odd  += wk * ((ck >> 8) & 0x00ff00ffu);
#if TPOW_D4_K16_CROSS
                    static_assert((4u * (WR1 + WID + wk) + 2u * unsigned(TPOW_K16_CROSS)) * 255u + 5618u < 65536u);
                    even += unsigned(TPOW_K16_CROSS) * ((ck >> 16) & 255u);
                    odd  += unsigned(TPOW_K16_CROSS) * (ck >> 24);
#endif
#if TPOW_FULL_WRAP960
                    if (s >= 28) {
                        const int to = d4_k_wrap_target(c, s, grp);
                        if (to >= 0) {
                            constexpr unsigned wkw = (wk > 18u) ? 18u : wk;
                            static_assert(4u * (WR1 + WID + wk + wkw) * 255u + 5618u < 65536u);
                            const uint64_t fpar = k_first[s - 28][to];
                            const uint8_t* cols = dgrp + size_t(4) * 4096u * 4096u;
                            const uint32_t w0 = __ldg(cols + size_t(uint16_t(fpar)) * 4096u + ak);
                            const uint32_t w1 = __ldg(cols + size_t(uint16_t(fpar >> 16)) * 4096u + ak);
                            const uint32_t w2 = __ldg(cols + size_t(uint16_t(fpar >> 32)) * 4096u + ak);
                            const uint32_t w3 = __ldg(cols + size_t(uint16_t(fpar >> 48)) * 4096u + ak);
                            even += wkw * (w0 | (w2 << 16));
                            odd  += wkw * (w1 | (w3 << 16));
                        }
                    }
#endif
#endif
                };
                uint32_t e0, e1, e2, e3, o0, o1, o2, o3;
                score_pair(a0, e0, o0); score_pair(a1, e1, o1);
                score_pair(a2, e2, o2); score_pair(a3, e3, o3);
#if TPOW_D4_K_WEIGHT <= 0
                const uint4 pv = costs[m][tid];
#else
                const uint4 pv = costs[m];
#endif
                auto swap16 = [](uint32_t x) { return __byte_perm(x, 0u, 0x1032u); };
                const uint32_t c02 = e0 + o1 + swap16(e2 + o3) + __byte_perm(pv.x, pv.y, 0x5410u);
                const uint32_t c13 = e1 + o2 + swap16(e3 + o0) + __byte_perm(pv.x, pv.y, 0x7632u);
                const uint32_t c46 = e0 + o3 + swap16(e2 + o1) + __byte_perm(pv.z, pv.w, 0x5410u);
                const uint32_t c57 = e1 + o0 + swap16(e3 + o2) + __byte_perm(pv.z, pv.w, 0x7632u);
                const uint32_t c0 = c02 & 65535u, c2 = c02 >> 16;
                const uint32_t c1 = c13 & 65535u, c3 = c13 >> 16;
                const uint32_t c4 = c46 & 65535u, c6 = c46 >> 16;
                const uint32_t c5 = c57 & 65535u, c7 = c57 >> 16;
                const uint32_t bv = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                        min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u)));
                par32_ins_top4(((bv >> 3) << 13) | (uint32_t(q) << 3) | (bv & 7u), r0, r1, r2, r3);
            }
        }

        // 1-barrier warp top-8 -> Warp-0 8-way merge -> 2x STG.E.128 into ping-pong slot (s & 1)
        uint32_t* cands_s = cands_ping + (s & 1) * 256;
        #pragma unroll
        for (int k = 0; k < 8; ++k) {
            const uint32_t wm = __reduce_min_sync(0xffffffffu, r0);
            if (lane == 0) smem.d4.eval.wtop[warp][k] = wm;
            if (wm != 0xffffffffu && r0 == wm) { r0 = r1; r1 = r2; r2 = r3; r3 = 0xffffffffu; }
        }
        __syncthreads();
        if (warp == 0) {
            uint32_t cur = smem.d4.eval.wtop[lane >> 2][lane & 3];
            uint32_t alt = smem.d4.eval.wtop[lane >> 2][4 + (lane & 3)];
            #pragma unroll
            for (int k = 0; k < 8; ++k) {
                const uint32_t bm = __reduce_min_sync(0xffffffffu, cur);
                if (lane == 0) smem.d4.eval.top8[k] = bm;
                if (cur == bm) { cur = alt; alt = 0xffffffffu; }
            }
            if (lane == 0) {
                uint4* out4 = reinterpret_cast<uint4*>(cands_s + c * 8);
                par32_st_gpu_u4(out4 + 0, make_uint4(smem.d4.eval.top8[0], smem.d4.eval.top8[1], smem.d4.eval.top8[2], smem.d4.eval.top8[3]));
                par32_st_gpu_u4(out4 + 1, make_uint4(smem.d4.eval.top8[4], smem.d4.eval.top8[5], smem.d4.eval.top8[6], smem.d4.eval.top8[7]));
            }
        }

        // Single barrier per step: all 32 CTAs finish writing cands_s before any reads cands_s.
        // Ping-pong (s & 1) guarantees cands_s cannot be overwritten until step s+2 (after barrier s+1).
        par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

        // Step 4b: All 32 CTAs run the exact same deterministic 1-warp auction locally in SMEM
        // (eliminates 29 global barriers, all CTA-0 idle bubbles, and all global q_used/ch_prev R/W).
        smem.d4.arb.arb_c[tid & 7][tid >> 3] = par32_ld_gpu_u32(cands_s + tid);
        #pragma unroll
        for (int j = 0; j < 4; ++j) smem.d4.arb.owner[tid + j * 256] = 0xffffffffu;
        __syncthreads();
        if (tid < 32) {
            int win_q = -1, win_ori = 0;
            for (unsigned k = 0; k < 8 && __any_sync(0xffffffffu, win_q < 0); ++k) {
                const uint32_t v = smem.d4.arb.arb_c[k][lane];
                const int q = int((v >> 3) & 1023u);
                const bool bid = win_q < 0 && v != 0xffffffffu;
                const uint32_t key = (k << 24) | ((v >> 13) << 5) | uint32_t(lane);
                if (bid) atomicMin(&smem.d4.arb.owner[q], key);
                __syncwarp();
                if (bid && smem.d4.arb.owner[q] == key) {
                    win_q = q;
                    win_ori = int(v & 7u);
                }
                __syncwarp();
            }
            unsigned pending = __ballot_sync(0xffffffffu, win_q < 0);
            for (int base = 0; pending && base < 1024; base += 32) {
                const int q = base + lane;
                unsigned avail = __ballot_sync(0xffffffffu,
                    smem.d4.arb.owner[q] == 0xffffffffu && !smem.d4.qused[q]);
                while (pending && avail) {
                    if (lane == __ffs(int(pending)) - 1) win_q = base + __ffs(int(avail)) - 1;
                    pending &= pending - 1;
                    avail &= avail - 1;
                }
            }
            __syncwarp();
            smem.d4.qused[win_q] = 1u;
#if TPOW_D4_K_WEIGHT > 0
            const uint64_t wquad = vertices[win_q >> 8][win_q & 255];
            const int d4_step = (win_ori & 4) ? -1 : 1, d4_start = win_ori & 3;
            auto pickq = [&](int idx) -> uint16_t { return uint16_t(wquad >> (16 * idx)); };
            const uint16_t q0 = pickq(d4_start);
            const uint16_t q1 = pickq((d4_start + d4_step) & 3);
            const uint16_t q2 = pickq((d4_start + 2 * d4_step) & 3);
            const uint16_t q3 = pickq((d4_start + 3 * d4_step) & 3);
#if TPOW_FULL_WRAP960
            const uint64_t kh_val = uint64_t(q0) | (uint64_t(q1) << 16) |
                                    (uint64_t(q2) << 32) | (uint64_t(q3) << 48);
            k_history[s & 3][lane] = kh_val;
            if (s <= 3) k_first[s][lane] = kh_val;
#else
            k_history[s & 3][lane] = uint64_t(q0) | (uint64_t(q1) << 16) |
                                       (uint64_t(q2) << 32) | (uint64_t(q3) << 48);
#endif
#endif
            if (lane == c) {
#if TPOW_D4_K_WEIGHT <= 0
                const uint64_t wquad = vertices[win_q >> 8][win_q & 255];
                const int d4_step = (win_ori & 4) ? -1 : 1, d4_start = win_ori & 3;
                auto pickq = [&](int idx) -> uint16_t { return uint16_t(wquad >> (16 * idx)); };
                const uint16_t q0 = pickq(d4_start);
                const uint16_t q1 = pickq((d4_start + d4_step) & 3);
                const uint16_t q2 = pickq((d4_start + 2 * d4_step) & 3);
                const uint16_t q3 = pickq((d4_start + 3 * d4_step) & 3);
#endif
                smem.d4.rq[0] = q0; smem.d4.rq[1] = q1; smem.d4.rq[2] = q2; smem.d4.rq[3] = q3;
#if TPOW_D4_K_WEIGHT <= 0
                const int slot = (c >> 1) * 64 + s * 2 + (c & 1);
#else
                const int slot = d4_slot(c, s, grp);
#endif
                perm[g0 + 4 * slot + 0] = q0;
                perm[g0 + 4 * slot + 1] = q1;
                perm[g0 + 4 * slot + 2] = q2;
                perm[g0 + 4 * slot + 3] = q3;
            }
        }
        __syncthreads();
        pr0 = smem.d4.rq[0]; pr1 = smem.d4.rq[1]; pr2 = smem.d4.rq[2]; pr3 = smem.d4.rq[3];
        __syncthreads();
    }

    // -------------------------------------------------------------------------
    // Phase 5: All 32 CTAs compact remaining 32 quads in SMEM and score their
    // own row of the 32x32 close matrix via coalesced uint4 loads (0 random
    // byte loads), then CTA-0 runs the exact 32x32 greedy assignment.
    // -------------------------------------------------------------------------
    {
        const uint32_t flags = reinterpret_cast<const uint32_t*>(smem.d4.qused)[tid];
        unsigned free4 = 0;
        #pragma unroll
        for (int b = 0; b < 4; ++b)
            if (((flags >> (8 * b)) & 255u) == 0) free4 |= 1u << b;
        const unsigned n = __popc(free4);
        unsigned scan = n;
        #pragma unroll
        for (int h = 1; h < 32; h <<= 1) {
            const unsigned v = __shfl_up_sync(0xffffffffu, scan, h);
            if (lane >= h) scan += v;
        }
        if (lane == 31) smem.d4.arb.owner[warp] = scan;
        __syncthreads();
        unsigned pos = scan - n;
        #pragma unroll
        for (int w = 0; w < 7; ++w) if (w < warp) pos += smem.d4.arb.owner[w];
        while (free4) {
            smem.d4.rq[pos++] = uint16_t(tid * 4 + __ffs(int(free4)) - 1);
            free4 &= free4 - 1;
        }
        __syncthreads();

        // Pass 5a: Coalesced uint4 load of pr0..3 into smem.d4.eval.tail
        {
#if TPOW_D4_K_WEIGHT > 0 && TPOW_FULL_WRAP960
            const int from31 = d4_k_source(c, 31, grp);
            if (from31 >= 0) {
                const uint64_t parent = k_history[31 & 3][from31];
                const uint8_t* cols = dgrp + size_t(4) * 4096u * 4096u;
                auto col31 = [&](int j) {
                    const uint16_t k = uint16_t(parent >> (16 * j));
                    return __ldg(reinterpret_cast<const uint4*>(cols + size_t(k) * 4096u) + tid);
                };
                const uint4 a = col31(0), b = col31(1), d = col31(2), e = col31(3);
                store_tail(k_tail, tid * 4 + 0, a.x, b.x, d.x, e.x);
                store_tail(k_tail, tid * 4 + 1, a.y, b.y, d.y, e.y);
                store_tail(k_tail, tid * 4 + 2, a.z, b.z, d.z, e.z);
                store_tail(k_tail, tid * 4 + 3, a.w, b.w, d.w, e.w);
            } else {
                #pragma unroll
                for (int j = 0; j < 4; ++j)
                    reinterpret_cast<uint4*>(k_tail)[tid + 256 * j] = make_uint4(0u, 0u, 0u, 0u);
            }
#endif
            const uint4 v0 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr0) * 4096u) + tid);
            const uint4 v1 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr1) * 4096u) + tid);
            const uint4 v2 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr2) * 4096u) + tid);
            const uint4 v3 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(pr3) * 4096u) + tid);
            store_pack4(tid * 4 + 0, v0.x, v1.x, v2.x, v3.x);
            store_pack4(tid * 4 + 1, v0.y, v1.y, v2.y, v3.y);
            store_pack4(tid * 4 + 2, v0.z, v1.z, v2.z, v3.z);
            store_pack4(tid * 4 + 3, v0.w, v1.w, v2.w, v3.w);
        }
        __syncthreads();

        uint32_t c02 = 0u, c13 = 0u, c46 = 0u, c57 = 0u;
        uint16_t a0 = 0u, a1 = 0u, a2 = 0u, a3 = 0u;
        int my_q = 0;
        auto swap16 = [](uint32_t x) { return __byte_perm(x, 0u, 0x1032u); };
        if (tid < 32) {
            my_q = int(smem.d4.rq[tid]);
            const uint64_t quad = vertices[my_q >> 8][my_q & 255];
            a0 = uint16_t(quad); a1 = uint16_t(quad >> 16);
            a2 = uint16_t(quad >> 32); a3 = uint16_t(quad >> 48);
            auto score_pr = [&](uint16_t ak, uint32_t& even, uint32_t& odd) {
                const uint32_t pk = smem.d4.eval.tail[ak];
                const uint32_t e = pk & 0x00ff00ffu;
                const uint32_t o = (pk >> 8) & 0x00ff00ffu;
                even = WR1 * __byte_perm(pk, 0u, 0x4143u) + WID * e;
                odd  = WR1 * e + WID * o;
#if TPOW_D4_K_WEIGHT > 0 && TPOW_FULL_WRAP960
                constexpr unsigned wk = TPOW_D4_K_WEIGHT;
                static_assert(4u * (2u * (WR1 + WID) + wk) * 255u + 5618u < 65536u);
                const uint32_t ck = k_tail[ak];
                even += wk * (ck & 0x00ff00ffu);
                odd  += wk * ((ck >> 8) & 0x00ff00ffu);
#endif
            };
            uint32_t e0, e1, e2, e3, o0, o1, o2, o3;
            score_pr(a0, e0, o0); score_pr(a1, e1, o1);
            score_pr(a2, e2, o2); score_pr(a3, e3, o3);
#if TPOW_D4_K_WEIGHT <= 0
            const uint4 pv = costs[my_q >> 8][my_q & 255];
#else
            const uint4 pv = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pi_base) + my_q);
#endif
            c02 = e0 + o1 + swap16(e2 + o3) + __byte_perm(pv.x, pv.y, 0x5410u);
            c13 = e1 + o2 + swap16(e3 + o0) + __byte_perm(pv.x, pv.y, 0x7632u);
            c46 = e0 + o3 + swap16(e2 + o1) + __byte_perm(pv.z, pv.w, 0x5410u);
            c57 = e1 + o0 + swap16(e3 + o2) + __byte_perm(pv.z, pv.w, 0x7632u);
        }
        __syncthreads();

        // Pass 5b: Coalesced uint4 load of fr0..3 into smem.d4.eval.tail
        {
            const uint4 v0 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(fr0) * 4096u) + tid);
            const uint4 v1 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(fr1) * 4096u) + tid);
            const uint4 v2 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(fr2) * 4096u) + tid);
            const uint4 v3 = __ldg(reinterpret_cast<const uint4*>(dgrp + size_t(fr3) * 4096u) + tid);
            store_pack4(tid * 4 + 0, v0.x, v1.x, v2.x, v3.x);
            store_pack4(tid * 4 + 1, v0.y, v1.y, v2.y, v3.y);
            store_pack4(tid * 4 + 2, v0.z, v1.z, v2.z, v3.z);
            store_pack4(tid * 4 + 3, v0.w, v1.w, v2.w, v3.w);
        }
        __syncthreads();

        if (tid < 32) {
            auto score_fr = [&](uint16_t ak, uint32_t& even, uint32_t& odd) {
                const uint32_t pk = smem.d4.eval.tail[ak];
                const uint32_t e = pk & 0x00ff00ffu;
                const uint32_t o = (pk >> 8) & 0x00ff00ffu;
                even = WR1 * __byte_perm(pk, 0u, 0x4341u) + WID * e;
                odd  = WR1 * __byte_perm(pk, 0u, 0x4042u) + WID * o;
            };
            uint32_t e0, e1, e2, e3, o0, o1, o2, o3;
            score_fr(a0, e0, o0); score_fr(a1, e1, o1);
            score_fr(a2, e2, o2); score_fr(a3, e3, o3);
            c02 += e0 + o1 + swap16(e2 + o3);
            c13 += e1 + o2 + swap16(e3 + o0);
            c46 += e0 + o3 + swap16(e2 + o1);
            c57 += e1 + o0 + swap16(e3 + o2);
            const uint32_t c0 = c02 & 65535u, c2 = c02 >> 16;
            const uint32_t c1 = c13 & 65535u, c3 = c13 >> 16;
            const uint32_t c4 = c46 & 65535u, c6 = c46 >> 16;
            const uint32_t c5 = c57 & 65535u, c7 = c57 >> 16;
#if TPOW_D4_K_WEIGHT > 0 && TPOW_FULL_WRAP960
            uint32_t k0 = 0u, k1 = 0u, k2 = 0u, k3 = 0u, k4 = 0u, k5 = 0u, k6 = 0u, k7 = 0u;
            const int to31 = d4_k_wrap_target(c, 31, grp);
            if (to31 >= 0) {
                constexpr unsigned wk = TPOW_D4_K_WEIGHT;
                const uint64_t fpar = k_first[3][to31];
                const uint8_t* cols = dgrp + size_t(4) * 4096u * 4096u;
                const uint16_t p0 = uint16_t(fpar), p1 = uint16_t(fpar >> 16), p2 = uint16_t(fpar >> 32), p3 = uint16_t(fpar >> 48);
                auto dcol = [&](uint16_t pp, uint16_t qq) -> uint32_t { return __ldg(cols + size_t(pp) * 4096u + qq); };
                const uint16_t av[4] = {a0, a1, a2, a3};
                uint32_t d[4][4];
                #pragma unroll
                for (int i = 0; i < 4; ++i) {
                    const uint16_t pp = (i == 0) ? p0 : (i == 1) ? p1 : (i == 2) ? p2 : p3;
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) d[i][j] = dcol(pp, av[j]);
                }
                k0 = wk * (d[0][0] + d[1][1] + d[2][2] + d[3][3]);
                k1 = wk * (d[0][1] + d[1][2] + d[2][3] + d[3][0]);
                k2 = wk * (d[0][2] + d[1][3] + d[2][0] + d[3][1]);
                k3 = wk * (d[0][3] + d[1][0] + d[2][1] + d[3][2]);
                k4 = wk * (d[0][0] + d[1][3] + d[2][2] + d[3][1]);
                k5 = wk * (d[0][1] + d[1][0] + d[2][3] + d[3][2]);
                k6 = wk * (d[0][2] + d[1][1] + d[2][0] + d[3][3]);
                k7 = wk * (d[0][3] + d[1][2] + d[2][1] + d[3][0]);
            }
            const uint32_t shift = par32_ld_gpu_u16(pgrp + my_q);
            const uint32_t mv = min(min(min(((c0 + k0) << 3) | 0u, ((c1 + k1) << 3) | 1u), min(((c2 + k2) << 3) | 2u, ((c3 + k3) << 3) | 3u)),
                                    min(min(((c4 + k4) << 3) | 4u, ((c5 + k5) << 3) | 5u), min(((c6 + k6) << 3) | 6u, ((c7 + k7) << 3) | 7u))) - (shift << 3);
#else
            const uint32_t shift = par32_ld_gpu_u16(pgrp + my_q);
            const uint32_t mv = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                    min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u))) - (shift << 3);
#endif
            par32_st_gpu_u32(close_mat + c * 32 + tid, mv);
        }
    }

    par32_layer_barrier(bar_cnt, bar_sense, tid, local_sense);

    if (c == 0) {
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            const int idx = tid + m * 256;
            smem.d4.arb.mat[idx >> 5][idx & 31] = par32_ld_gpu_u32(close_mat + idx);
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
                            const uint32_t v = smem.d4.arb.mat[lane][jj];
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
            const int wq = int(smem.d4.rq[my_j]);
            const uint64_t wquad = vertices[wq >> 8][wq & 255];
            const int d4_step = (my_ori & 4) ? -1 : 1, d4_start = my_ori & 3;
            auto pickq = [&](int idx) -> uint16_t { return uint16_t(wquad >> (16 * idx)); };
            const uint16_t q0 = pickq(d4_start);
            const uint16_t q1 = pickq((d4_start + d4_step) & 3);
            const uint16_t q2 = pickq((d4_start + 2 * d4_step) & 3);
            const uint16_t q3 = pickq((d4_start + 3 * d4_step) & 3);
#if TPOW_D4_K_WEIGHT <= 0
            const int slot = (lane >> 1) * 64 + 31 * 2 + (lane & 1);
#else
            const int slot = d4_slot(lane, 31, grp);
#endif
            perm[g0 + 4 * slot + 0] = q0;
            perm[g0 + 4 * slot + 1] = q1;
            perm[g0 + 4 * slot + 2] = q2;
            perm[g0 + 4 * slot + 3] = q3;
        }
    }
    } // PART != 1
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

#if TPOW_PERM_OVERLAP_ACTIVE
// One part of the search for all four layers. The caller clears bar_sync once before PART 1 and orders PART 2 behind it.
template<int PART, int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8, int N_LAYERS = 4>
inline void launch_par32_part(const uint8_t* dist_u8, Workspace* ws, uint16_t* perm, cudaStream_t st) {
    par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2, PART>
        <<<dim3(32, N_LAYERS), 256, 0, st>>>(dist_u8, ws, perm, 0);
}

template<int W01 = 35, int W12 = 31, int W23 = 34, int W30 = 24,
         int WR1 = 11, int WID = 3, int ROUNDS = 11, int REF1 = 5, int REF2 = 8>
inline bool query_par32_split_ok(int sm_count, int n_layers = 4) {
    int one = 0, two = 0;
    return cudaOccupancyMaxActiveBlocksPerMultiprocessor(
               &one, par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2, 1>, 256, 0) == cudaSuccess &&
           cudaOccupancyMaxActiveBlocksPerMultiprocessor(
               &two, par32_parc4_d4_persistent_kernel<W01, W12, W23, W30, WR1, WID, ROUNDS, REF1, REF2, 2>, 256, 0) == cudaSuccess &&
           (one < two ? one : two) * sm_count >= 32 * n_layers;
}
#endif

// Build column rows of W_l (1 layer W1 or 3 layers W2..W4) for native BMMA.AND.POPC.
// Each CTA owns 32 columns; each warp transposes 4 byte columns & accumulates exact 32768-bit popcounts.
__global__ void __launch_bounds__(256)
column_rows(const int8_t* __restrict__ src, int8_t* __restrict__ dst, uint16_t* __restrict__ ones) {
    __shared__ uint32_t tile[128][9];
    const unsigned tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const unsigned first = blockIdx.x * 32u, layer = blockIdx.y;
    const unsigned col = first + warp * 4u;
    const uint32_t* in = reinterpret_cast<const uint32_t*>(src) + size_t(layer) * 4096u * 1024u;
    uint32_t* out = reinterpret_cast<uint32_t*>(dst) + size_t(layer) * 4096u * 1024u;
    unsigned sum[4] = {};
    #pragma unroll 1
    for (unsigned base = 0; base < 4096u; base += 128u) {
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const unsigned r = (tid >> 3) + unsigned(j) * 32u;
            tile[r][tid & 7u] = in[size_t(base + r) * 1024u + (first >> 2) + (tid & 7u)];
        }
        __syncthreads();
        const unsigned a = tile[4u * lane][warp],     b = tile[4u * lane + 1u][warp];
        const unsigned c = tile[4u * lane + 2u][warp], d = tile[4u * lane + 3u][warp];
        __syncthreads();
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const unsigned ab = __byte_perm(a, b, 0x40u + unsigned(j) * 0x11u);
            const unsigned cd = __byte_perm(c, d, 0x40u + unsigned(j) * 0x11u);
            const unsigned x  = __byte_perm(ab, cd, 0x5410u);
            out[size_t(col + unsigned(j)) * 1024u + (base >> 2) + lane] = x;
            sum[j] += __popc(x);
#if TPOW_BOOTH_MSB
            sum[j] += __popc(x & 0x80808080u);
#endif
        }
    }
    #pragma unroll
    for (int j = 0; j < 4; ++j) {
        const unsigned total = __reduce_add_sync(0xffffffffu, sum[j]);
        if (!lane) ones[size_t(layer) * 4096u + col + unsigned(j)] = uint16_t(total);
    }
}

// Wave #63 P0 = KStep-OpenPath(D_col(W1)) panel chainer & exact K-step bijection scatter.
// Takes 1024 open 4-paths in q_in[4096] (32 panels x 32 lanes), runs global-min greedy + 2-opt
// bipartite matching over prev_end[0..31] -> next_quad[0..31] (fwd/rev) for panels p=1..31,
// and scatters into exact repack_hidden_sw128_4_kernel K-step bijection base+{0,4,64,68}.
__host__ __device__ constexpr unsigned w1_kstep_base(unsigned p, unsigned l) {
    const unsigned s  = (l & 15u) >> 1;
    const unsigned q2 = ((l >> 4) << 1) | (l & 1u);
    return (p << 7) | (s << 3) | q2;
}

#if TPOW_DIAG_P0
// Two adjacent K32 steps use both halves of a physical lane pair.
// The path a-b-c-d yields K16 rungs (a,b), (d,c) and K32 rail (b,c).
__device__ __forceinline__ void p0_store_rungs(uint16_t* p, unsigned panel, unsigned lane,
                                               uint16_t a, uint16_t b, uint16_t c, uint16_t d) {
    const unsigned base = w1_kstep_base(panel, lane & 15u) + ((lane >> 4) << 6);
    p[base + 0] = a;
    p[base + 2] = b;
    p[base + 4] = d;
    p[base + 6] = c;
}
#if TPOW_DIAG_P0 == 2
__global__ void __launch_bounds__(256)
p0_rungs_direct_kernel(const uint16_t* __restrict__ paths, uint16_t* __restrict__ p) {
    const unsigned u = blockIdx.x * 256u + threadIdx.x;
    const uint16_t* v = paths + 4u * u;
    p0_store_rungs(p, u >> 5, u & 31u, v[0], v[1], v[2], v[3]);
}
#endif
#endif

__global__ void __launch_bounds__(256)
kpath_w1_chain_scatter_kernel(const uint8_t* __restrict__ dgrp,
                              const uint16_t* __restrict__ q_in,
                              uint16_t* __restrict__ perm_w0) {
    __shared__ uint16_t qv[32][4];
    __shared__ uint16_t prev_end[32];
    __shared__ uint8_t  cost[32][33];
    __shared__ uint8_t  rev[32][33];
    __shared__ uint8_t  match[32];
    const unsigned tid = threadIdx.x;

    // Panel 0: direct scatter of quads 0..31 to lanes 0..31
    if (tid < 32u) {
        const uint16_t v0 = q_in[tid * 4u + 0u];
        const uint16_t v1 = q_in[tid * 4u + 1u];
        const uint16_t v2 = q_in[tid * 4u + 2u];
        const uint16_t v3 = q_in[tid * 4u + 3u];
#if TPOW_DIAG_P0 == 1
        p0_store_rungs(perm_w0, 0u, tid, v0, v1, v2, v3);
#else
        const unsigned base = w1_kstep_base(0u, tid);
        perm_w0[base +  0u] = v0;
        perm_w0[base +  4u] = v1;
        perm_w0[base + 64u] = v2;
        perm_w0[base + 68u] = v3;
#endif
        prev_end[tid] = v3;
    }
    __syncthreads();

    #pragma unroll 1
    for (unsigned p = 1u; p < 32u; ++p) {
        if (tid < 128u) qv[tid >> 2][tid & 3u] = q_in[p * 128u + tid];
        __syncthreads();
        #pragma unroll
        for (unsigned k = 0u; k < 4u; ++k) {
            const unsigned idx = tid + k * 256u;
            const unsigned l = idx >> 5, u = idx & 31u;
            const size_t row_off = size_t(prev_end[l]) * 4096u;
            const uint8_t df = __ldg(dgrp + row_off + qv[u][0]);
            const uint8_t dr = __ldg(dgrp + row_off + qv[u][3]);
            const bool is_rev = (dr < df);
            cost[l][u] = is_rev ? dr : df;
            rev[l][u]  = is_rev ? 1u : 0u;
        }
        __syncthreads();

        if (tid < 32u) {
            const unsigned l = tid;
            uint32_t avail = 0xffffffffu;
            bool matched = false;
            unsigned my_u = 0u;
            #pragma unroll 1
            for (unsigned step = 0u; step < 32u; ++step) {
                uint32_t best = 0xffffffffu;
                if (!matched) {
                    #pragma unroll 4
                    for (unsigned u = 0u; u < 32u; ++u) {
                        if ((avail >> u) & 1u) {
                            const uint32_t cand = (uint32_t(cost[l][u]) << 10) | (l << 5) | u;
                            if (cand < best) best = cand;
                        }
                    }
                }
                const uint32_t gwin = __reduce_min_sync(0xffffffffu, best);
                const unsigned wl = (gwin >> 5) & 31u;
                const unsigned wu = gwin & 31u;
                avail &= ~(1u << wu);
                if (l == wl) { matched = true; my_u = wu; }
            }
            match[l] = uint8_t(my_u);
            __syncwarp();
            #pragma unroll 1
            for (unsigned pass = 0u; pass < 2u; ++pass) {
                #pragma unroll 1
                for (unsigned l1 = 0u; l1 < 32u; ++l1) {
                    const unsigned u1 = match[l1];
                    const unsigned u2 = match[l];
                    const int gain = (int(cost[l1][u1]) + int(cost[l][u2]))
                                   - (int(cost[l1][u2]) + int(cost[l][u1]));
                    const uint32_t key = (gain > 0 && l != l1) ? ((uint32_t(gain) << 5) | l) : 0u;
                    const uint32_t mx = __reduce_max_sync(0xffffffffu, key);
                    if (mx > 0u) {
                        const unsigned l2 = mx & 31u;
                        if (l == 0u) {
                            const uint8_t tmp = match[l1];
                            match[l1] = match[l2];
                            match[l2] = tmp;
                        }
                    }
                    __syncwarp();
                }
            }
        }
        __syncthreads();

        if (tid < 32u) {
            const unsigned l = tid;
            const unsigned u = match[l];
            const bool is_rev = (rev[l][u] != 0u);
            const uint16_t v0 = qv[u][is_rev ? 3 : 0];
            const uint16_t v1 = qv[u][is_rev ? 2 : 1];
            const uint16_t v2 = qv[u][is_rev ? 1 : 2];
            const uint16_t v3 = qv[u][is_rev ? 0 : 3];
#if TPOW_DIAG_P0 == 1
            p0_store_rungs(perm_w0, p, l, v0, v1, v2, v3);
#else
            const unsigned base = w1_kstep_base(p, l);
            perm_w0[base +  0u] = v0;
            perm_w0[base +  4u] = v1;
            perm_w0[base + 64u] = v2;
            perm_w0[base + 68u] = v3;
#endif
            prev_end[l] = v3;
        }
        __syncthreads();
    }
}

// Astra Wave #5 Breakthrough #2B: P0 32x32 whole-path l <-> l^16 K16 diagonal matching.
// Permuting the 32 lanes identically across all 32 panels preserves 100% of W1 K32 path costs
// (since k_phys(p, l, step) = p*128 + step*32 + l), while pairing matched paths at (l, l^16)
// minimizes the physical k^16 (logical^2) intra-K32 switching cost across all 2,048 pairs.
__global__ void __launch_bounds__(256)
p0_k16_pair_match_kernel(const uint8_t* __restrict__ dgrp,
                         uint16_t* __restrict__ perm_w0) {
    __shared__ uint16_t path[32][128];  // 8,192 B: path[l][p*4 + ds]
    __shared__ uint16_t C[32][33];      // 2,112 B: exact symmetric 32x32 whole-path K16 cost
    __shared__ uint8_t  pair_u[8][16];  //   128 B
    __shared__ uint8_t  pair_v[8][16];  //   128 B
    __shared__ uint32_t warp_cost[8];   //    32 B
    __shared__ uint8_t  sigma[32];      //    32 B
    __shared__ unsigned win_warp;

    const unsigned tid  = threadIdx.x;
    const unsigned warp = tid >> 5;
    const unsigned lane = tid & 31u;

    // 1. Gather all 32 length-128 K32 paths from perm_w0 into contiguous SMEM.
    #pragma unroll
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned idx = tid + k * 256u;
        const unsigned l   = idx >> 7;
        const unsigned t   = idx & 127u;
        const unsigned p   = t >> 2;
        const unsigned ds  = t & 3u;
        const unsigned d   = ((ds & 2u) << 5) | ((ds & 1u) << 2); // {0, 4, 64, 68}
        path[l][t] = perm_w0[w1_kstep_base(p, l) + d];
    }
    if (tid < 32u) C[tid][tid] = 0u;
    __syncthreads();

    // 2. Compute exact symmetric 32x32 cost matrix C[a][b] across 8 warps (62 pairs/warp).
    unsigned pid = 0u;
    #pragma unroll 1
    for (unsigned a = 0u; a < 31u; ++a) {
        #pragma unroll 1
        for (unsigned b = a + 1u; b < 32u; ++b) {
            if ((pid++ & 7u) == warp) {
                uint32_t acc = 0u;
                #pragma unroll
                for (unsigned r = 0u; r < 4u; ++r) {
                    const unsigned t = lane + r * 32u;
                    acc += __ldg(dgrp + size_t(path[a][t]) * 4096u + path[b][t]);
                }
                const uint32_t tot = __reduce_add_sync(0xffffffffu, acc);
                if (lane == 0u) {
                    C[a][b] = uint16_t(tot);
                    C[b][a] = uint16_t(tot);
                }
            }
        }
    }
    __syncthreads();

    // 3. 8-warp diverse multi-start MWPM + exact steepest-descent 2-opt & 3-opt.
    //   warp 0: identity (k, k+16)  -> guarantees cost <= initial layout
    //   warp 1: exact global-min greedy
    //   warp 2: regret-greedy (max second_best - first_best)
    //   warp 3: worst-first greedy (max min-edge)
    //   warps 4..7: deterministic symmetric-perturbed greedy basins
    uint8_t* u = pair_u[warp];
    uint8_t* v = pair_v[warp];

    if (warp == 0u) {
        if (lane < 16u) {
            u[lane] = uint8_t(lane);
            v[lane] = uint8_t(lane + 16u);
        }
    } else if (warp == 2u || warp == 3u) {
        uint32_t avail = 0xffffffffu;
        #pragma unroll 1
        for (unsigned step = 0u; step < 16u; ++step) {
            uint32_t my_key = 0u;
            if ((avail >> lane) & 1u) {
                uint32_t m1 = 0xffffu, m2 = 0xffffu;
                unsigned b1 = 0u;
                #pragma unroll 4
                for (unsigned b = 0u; b < 32u; ++b) {
                    if (b != lane && ((avail >> b) & 1u)) {
                        const uint32_t w = uint32_t(C[lane][b]);
                        if (w < m1) { m2 = m1; m1 = w; b1 = b; }
                        else if (w < m2) { m2 = w; }
                    }
                }
                const uint32_t prio = (warp == 2u) ? ((step < 15u) ? (m2 - m1) : 0u) : m1;
                my_key = (1u << 31) | (prio << 10) | ((31u - lane) << 5) | (31u - b1);
            }
            const uint32_t gwin = __reduce_max_sync(0xffffffffu, my_key);
            const unsigned wa = 31u - ((gwin >> 5) & 31u);
            const unsigned wb = 31u - (gwin & 31u);
            avail &= ~((1u << wa) | (1u << wb));
            if (lane == 0u) { u[step] = uint8_t(wa); v[step] = uint8_t(wb); }
        }
    } else {
        uint32_t avail = 0xffffffffu;
        #pragma unroll 1
        for (unsigned step = 0u; step < 16u; ++step) {
            uint32_t my_best = 0xffffffffu;
            if ((avail >> lane) & 1u) {
                #pragma unroll 4
                for (unsigned b = 0u; b < 32u; ++b) {
                    if (b != lane && ((avail >> b) & 1u)) {
                        uint32_t w = uint32_t(C[lane][b]);
                        if (warp >= 4u) {
                            const unsigned s_ab = lane + b;
                            const unsigned x_ab = lane ^ b;
                            const unsigned noise = ((s_ab * 137u + x_ab * 73u + warp * 193u)
                                                  ^ (s_ab * x_ab * 17u)) & 255u;
                            w += noise * (warp - 3u);
                        }
                        const uint32_t cand = (w << 10) | (lane << 5) | b;
                        if (cand < my_best) my_best = cand;
                    }
                }
            }
            const uint32_t gwin = __reduce_min_sync(0xffffffffu, my_best);
            const unsigned wa = (gwin >> 5) & 31u;
            const unsigned wb = gwin & 31u;
            avail &= ~((1u << wa) | (1u << wb));
            if (lane == 0u) { u[step] = uint8_t(wa); v[step] = uint8_t(wb); }
        }
    }
    __syncwarp();

    // Alternating steepest-descent 2-opt (to local opt) + 3-opt (560 triples x 8 pure 3-cycles).
    #pragma unroll 1
    for (unsigned outer = 0u; outer < 8u; ++outer) {
        #pragma unroll 1
        for (unsigned it2 = 0u; it2 < 64u; ++it2) {
            uint32_t lane_best2 = 0u;
            const unsigned q   = lane & 15u;
            const unsigned alt = lane >> 4;
            const unsigned c   = u[q], d = v[q];
            const unsigned ccd = C[c][d];
            #pragma unroll 1
            for (unsigned p = 0u; p < 15u; ++p) {
                if (q > p) {
                    const unsigned a = u[p], b = v[p];
                    const int cur = int(C[a][b]) + int(ccd);
                    const int nw  = alt ? (int(C[a][d]) + int(C[b][c]))
                                        : (int(C[a][c]) + int(C[b][d]));
                    const int gain = cur - nw;
                    if (gain > 0) {
                        const uint32_t cand = (uint32_t(gain) << 9) | (alt << 8) | (p << 4) | q;
                        if (cand > lane_best2) lane_best2 = cand;
                    }
                }
            }
            const uint32_t best2 = __reduce_max_sync(0xffffffffu, lane_best2);
            if (best2 == 0u) break;
            if (lane == 0u) {
                const unsigned bq   = best2 & 15u;
                const unsigned bp   = (best2 >> 4) & 15u;
                const unsigned balt = (best2 >> 8) & 1u;
                if (balt == 0u) {
                    const uint8_t tmp = v[bp]; v[bp] = u[bq]; u[bq] = tmp;
                } else {
                    const uint8_t tmp = v[bp]; v[bp] = v[bq]; v[bq] = tmp;
                }
            }
            __syncwarp();
        }

        uint32_t lane_best3 = 0u;
        const unsigned m     = lane & 7u;
        const unsigned r_off = lane >> 3;
        #pragma unroll 1
        for (unsigned p = 0u; p < 14u; ++p) {
            const unsigned a = u[p], b = v[p];
            const unsigned cab = C[a][b];
            #pragma unroll 1
            for (unsigned q = p + 1u; q < 15u; ++q) {
                const unsigned c = u[q], d = v[q];
                const unsigned ccd = C[c][d];
                const unsigned c1 = (m & 1u) ? d : c;
                const unsigned d1 = (m & 1u) ? c : d;
                const unsigned cb_c1 = C[b][c1];
                const unsigned ca_c1 = C[a][c1];
                #pragma unroll 1
                for (unsigned r_base = q + 1u; r_base < 16u; r_base += 4u) {
                    const unsigned r = r_base + r_off;
                    if (r < 16u) {
                        const unsigned e = u[r], f = v[r];
                        const unsigned e1 = (m & 2u) ? f : e;
                        const unsigned f1 = (m & 2u) ? e : f;
                        const int cur = int(cab + ccd + C[e][f]);
                        const int nw  = (m & 4u)
                            ? (int(C[a][e1]) + int(cb_c1) + int(C[d1][f1]))
                            : (int(ca_c1) + int(C[b][e1]) + int(C[d1][f1]));
                        const int gain = cur - nw;
                        if (gain > 0) {
                            const uint32_t cand = (uint32_t(gain) << 15) | (p << 11) | (q << 7) | (r << 3) | m;
                            if (cand > lane_best3) lane_best3 = cand;
                        }
                    }
                }
            }
        }
        const uint32_t best3 = __reduce_max_sync(0xffffffffu, lane_best3);
        if (best3 == 0u) break;
        if (lane == 0u) {
            const unsigned bm = best3 & 7u;
            const unsigned br = (best3 >> 3) & 15u;
            const unsigned bq = (best3 >> 7) & 15u;
            const unsigned bp = (best3 >> 11) & 15u;
            const uint8_t a = u[bp], b = v[bp], c = u[bq], d = v[bq], e = u[br], f = v[br];
            const uint8_t c1 = (bm & 1u) ? d : c, d1 = (bm & 1u) ? c : d;
            const uint8_t e1 = (bm & 2u) ? f : e, f1 = (bm & 2u) ? e : f;
            if ((bm & 4u) == 0u) {
                u[bp] = a;  v[bp] = c1;
                u[bq] = b;  v[bq] = e1;
                u[br] = d1; v[br] = f1;
            } else {
                u[bp] = a;  v[bp] = e1;
                u[bq] = b;  v[bq] = c1;
                u[br] = d1; v[br] = f1;
            }
        }
        __syncwarp();
    }

    const uint32_t edge_c = (lane < 16u) ? uint32_t(C[u[lane]][v[lane]]) : 0u;
    const uint32_t tot_c  = __reduce_add_sync(0xffffffffu, edge_c);
    if (lane == 0u) warp_cost[warp] = tot_c;
    __syncthreads();

    if (tid == 0u) {
        uint32_t best_c = warp_cost[0];
        unsigned best_w = 0u;
        #pragma unroll
        for (unsigned w = 1u; w < 8u; ++w) {
            if (warp_cost[w] < best_c) {
                best_c = warp_cost[w];
                best_w = w;
            }
        }
        win_warp = best_w;
    }
    __syncthreads();

    if (tid < 16u) {
        sigma[tid]       = pair_u[win_warp][tid];
        sigma[tid + 16u] = pair_v[win_warp][tid];
    }
    __syncthreads();

    // 4. Scatter remapped paths back into perm_w0 so matched pairs sit at (l, l^16).
    #pragma unroll
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned idx = tid + k * 256u;
        const unsigned l   = idx >> 7;
        const unsigned t   = idx & 127u;
        const unsigned p   = t >> 2;
        const unsigned ds  = t & 3u;
        const unsigned d   = ((ds & 2u) << 5) | ((ds & 1u) << 2);
        perm_w0[w1_kstep_base(p, l) + d] = path[sigma[l]][t];
    }
}

// Astra Round 2 Candidate 4: P0 segment-level K16 refinement (8 x 512-channel groups,
// 2 disjoint phases, 1,088 B SMEM, zero cross-CTA races, 100% K32 internal preservation).
__global__ void __launch_bounds__(256)
p0_segment_refine(const uint8_t* __restrict__ d, uint16_t* __restrict__ p,
                  unsigned phase) {
    __shared__ int C[16][17];
    const unsigned g = blockIdx.x;
    const unsigned i = threadIdx.x & 15u;
    const unsigned s = threadIdx.x >> 4;
    const unsigned r = ((g ^ phase) & 1u) << 4;

    auto at = [](unsigned grp, unsigned l, unsigned k) {
        return w1_kstep_base(4u * grp + (k >> 2), l)
             + ((k & 2u) << 5) + ((k & 1u) << 2);
    };
    auto D = [&](unsigned a, unsigned b) {
        return int(__ldg(d + size_t(a) * 4096u + b));
    };

    const unsigned val = p[at(g, r + i, s)];
    int cost = 0;
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k)
        cost += D(p[at(g, (r ^ 16u) + i, k)], p[at(g, r + s, k)]);

    #pragma unroll
    for (int h = -1; h <= 1; h += 2) {
        const unsigned n = g + unsigned(h);
        if (n < 8u) {
            cost += 2 * D(p[at(n, r + i, 15u)], p[at(g, r + s, 0u)]);
            cost += 2 * D(p[at(n, r + i, 0u)],  p[at(g, r + s, 15u)]);
        }
    }
    C[i][s] = cost;
    __syncthreads();

    unsigned z = i;
    #pragma unroll 1
    for (unsigned m = 1u; m < 16u; ++m) {
        const unsigned w = __shfl_xor_sync(0xffffffffu, z, m, 16);
        int gain = C[i][z] - C[i][w];
        gain += __shfl_xor_sync(0xffffffffu, gain, m, 16);
        if (gain > 0) z = w;
    }
    const unsigned v = __shfl_sync(0xffffffffu, val, z, 16);
    p[at(g, r + i, s)] = uint16_t(v);
}

// =========================================================================
// Astra Round 5 Candidate 3: W4 SW32 physical-bank odd-chain alignment
// Exploits W4's exact 16! x 32^16 odd-chain symmetry (zero change to any
// existing W4 row-cost component) to minimize SW32 r <-> r+4 (j <-> j^2)
// Booth-4 Sign-Bit 2:1 Hamming transitions across all 16 tiles.
// =========================================================================
__global__ void __launch_bounds__(256)
w4_sw32_gather_eo_kernel(const int8_t* __restrict__ raw_w4,
                         const uint16_t* __restrict__ p3,
                         const uint16_t* __restrict__ p4,
                         uint32_t* __restrict__ scratch_eo) {
    __shared__ uint16_t s_p3[4096];
    const unsigned tid = threadIdx.x;
    #pragma unroll 4
    for (unsigned i = tid; i < 4096u; i += 256u) s_p3[i] = p3[i];
    __syncthreads();

    const unsigned blk = blockIdx.x; // 0..4095
    const unsigned tile = blk >> 8;
    const unsigned u = (blk >> 3) & 31u;
    const unsigned is_odd = (blk >> 2) & 1u;
    const unsigned l = blk & 3u;
    const unsigned xor_m = is_odd ? 2u : 0u;

    const uint8_t* src = reinterpret_cast<const uint8_t*>(raw_w4) + size_t(p4[blk]) * 4096u;
    uint32_t* dst = scratch_eo + size_t(is_odd * 2048u + tile * 128u + l * 32u + u) * 1024u;
    #pragma unroll 2
    for (unsigned k = tid; k < 1024u; k += 256u) {
        const unsigned j0 = k << 2;
        const uint32_t b0 = src[s_p3[(j0 + 0u) ^ xor_m]];
        const uint32_t b1 = src[s_p3[(j0 + 1u) ^ xor_m]];
        const uint32_t b2 = src[s_p3[(j0 + 2u) ^ xor_m]];
        const uint32_t b3 = src[s_p3[(j0 + 3u) ^ xor_m]];
        dst[k] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
    }
}

__global__ void __launch_bounds__(256)
w4_sw32_chain_cost_kernel(const uint32_t* __restrict__ scratch_eo,
                          uint32_t* __restrict__ out_256) {
    __shared__ uint32_t sE[32][16];
    __shared__ uint32_t sO[32][16];
    const unsigned A = blockIdx.x;
    const unsigned B = blockIdx.y;
    const unsigned tid = threadIdx.x;
    const unsigned load_u = tid >> 3;        // 0..31
    const unsigned load_w = (tid & 7u) << 1; // 0,2,..,14
    const unsigned u0 = tid >> 5;            // 0..7
    const unsigned s = tid & 31u;            // 0..31

    uint32_t acc = 0u;
    #pragma unroll 1
    for (unsigned l = 0u; l < 4u; ++l) {
        const uint32_t* e_base = scratch_eo + size_t(A * 128u + l * 32u + load_u) * 1024u;
        const uint32_t* o_base = scratch_eo + size_t(2048u + B * 128u + l * 32u + load_u) * 1024u;
        #pragma unroll 1
        for (unsigned kb = 0u; kb < 64u; ++kb) {
            const uint2 ev = *reinterpret_cast<const uint2*>(e_base + kb * 16u + load_w);
            const uint2 ov = *reinterpret_cast<const uint2*>(o_base + kb * 16u + load_w);
            sE[load_u][load_w]      = ev.x;
            sE[load_u][load_w + 1u] = ev.y;
            sO[load_u][load_w]      = ov.x;
            sO[load_u][load_w + 1u] = ov.y;
            __syncthreads();
            #pragma unroll
            for (unsigned rep = 0u; rep < 4u; ++rep) {
                const unsigned u = u0 + (rep << 3);
                const unsigned v = (u + s) & 31u;
                const unsigned vm = (v + 31u) & 31u;
                const bool has_prev = (u != 0u);
                #pragma unroll
                for (unsigned w = 0u; w < 16u; ++w) {
                    const uint32_t e = sE[u][w];
                    const uint32_t d1 = e ^ sO[v][w];
                    acc += __popc(d1) + __popc(d1 & 0x80808080u);
                    if (has_prev) {
                        const uint32_t d2 = e ^ sO[vm][w];
                        acc += __popc(d2) + __popc(d2 & 0x80808080u);
                    }
                }
            }
            __syncthreads();
        }
    }
    // Reuse sE[0..7][0..31] (as flat 256 words) to sum across u0 = 0..7 for each shift s = 0..31
    uint32_t* red = &sE[0][0];
    red[u0 * 32u + s] = acc;
    __syncthreads();
    if (tid < 32u) {
        uint32_t tot = 0u;
        #pragma unroll
        for (unsigned r = 0u; r < 8u; ++r) tot += red[r * 32u + tid];
        uint32_t packed = (tot << 5) | tid;
        #pragma unroll
        for (unsigned off = 16u; off > 0u; off >>= 1) {
            const uint32_t other = __shfl_xor_sync(0xffffffffu, packed, off);
            if (other < packed) packed = other;
        }
        if (tid == 0u) out_256[A * 16u + B] = packed;
    }
}

__global__ void __launch_bounds__(256)
w4_sw32_align_apply_kernel(const uint32_t* __restrict__ in_256,
                           uint16_t* __restrict__ p4) {
    __shared__ uint16_t old_odd[2048];
    __shared__ int s_cost[16][16];
    __shared__ uint8_t s_sh[16][16];
    __shared__ int s_u[17], s_v[17], s_p[17], s_way[17], s_minv[17];
    __shared__ uint8_t s_used[17];
    __shared__ uint8_t assign[16];
    __shared__ uint8_t shift_s[16];
    const unsigned tid = threadIdx.x;

    // 1. Copy all 2,048 odd entries of P4 + 256 cost entries into SMEM (0 stack / 0 lmem).
    #pragma unroll
    for (unsigned k = tid; k < 2048u; k += 256u) {
        const unsigned A = k >> 7;
        const unsigned u = (k >> 2) & 31u;
        const unsigned l = k & 3u;
        old_odd[k] = p4[256u * A + 8u * u + 4u + l];
    }
    {
        const uint32_t pk = in_256[tid];
        s_cost[tid >> 4][tid & 15u] = int(pk >> 5);
        s_sh[tid >> 4][tid & 15u] = uint8_t(pk & 31u);
    }
    __syncthreads();

    // 2. Exact 16x16 Hungarian algorithm on thread 0 (O(16^3) = 4,096 ops, < 5 us, 0 stack).
    if (tid == 0u) {
        for (int j = 0; j <= 16; ++j) { s_u[j] = 0; s_v[j] = 0; s_p[j] = 0; s_way[j] = 0; }
        for (int i = 1; i <= 16; ++i) {
            s_p[0] = i;
            int j0 = 0;
            for (int j = 0; j <= 16; ++j) { s_minv[j] = 0x3fffffff; s_used[j] = 0u; }
            do {
                s_used[j0] = 1u;
                const int i0 = s_p[j0];
                int delta = 0x3fffffff, j1 = 0;
                for (int j = 1; j <= 16; ++j) {
                    if (!s_used[j]) {
                        const int cur = s_cost[i0 - 1][j - 1] - s_u[i0] - s_v[j];
                        if (cur < s_minv[j]) { s_minv[j] = cur; s_way[j] = j0; }
                        if (s_minv[j] < delta) { delta = s_minv[j]; j1 = j; }
                    }
                }
                for (int j = 0; j <= 16; ++j) {
                    if (s_used[j]) { s_u[s_p[j]] += delta; s_v[j] -= delta; }
                    else           { s_minv[j] -= delta; }
                }
                j0 = j1;
            } while (s_p[j0] != 0);
            do {
                const int j1 = s_way[j0];
                s_p[j0] = s_p[j1];
                j0 = j1;
            } while (j0 != 0);
        }
        for (int j = 1; j <= 16; ++j) {
            const int a = s_p[j] - 1;
            const int b = j - 1;
            assign[a] = uint8_t(b);
            shift_s[a] = s_sh[a][b];
        }
    }
    __syncthreads();

    // 3. Scatter aligned odd chains back into P4 (even chains 100% untouched).
    #pragma unroll
    for (unsigned k = tid; k < 2048u; k += 256u) {
        const unsigned A = k >> 7;
        const unsigned u = (k >> 2) & 31u;
        const unsigned l = k & 3u;
        const unsigned B = assign[A];
        const unsigned v = (u + shift_s[A]) & 31u;
        p4[256u * A + 8u * u + 4u + l] = old_odd[(B << 7) | (v << 2) | l];
    }
}

// Joint (row W_l + col W_{l+1}) K+32 exchange (adapted from Wave #63 Astra C2):
// q's color is bit0 XOR bit1. All N-chain neighbors and both K32 neighbors have the other color.
// Each half pass permutes only its own color in disjoint groups of 16, zero grid-wide barrier.
__host__ __device__ constexpr unsigned joint_slot(unsigned a, unsigned color, unsigned pass) {
    unsigned h = (a * (1u + 54u * pass) + 97u * pass) & 511u;
    unsigned r = (4u * pass) % 9u;
    h = ((h << r) | (h >> (9u - r))) & 511u;
    return h * 2u + ((h ^ color) & 1u);
}

__host__ __device__ __forceinline__ unsigned joint_cost(
        const uint8_t* rows, const uint8_t* cols, const uint16_t* p,
        unsigned q, const uint16_t* src, bool reverse) {
    const unsigned left = (q & ~63u) | ((q + 62u) & 63u);
    const unsigned right = (q & ~63u) | ((q + 2u) & 63u);
    // Packed K advances by 32 bytes. Within a panel it connects q^1 and q+/-15.
    // W4 visits panels backwards (delta = -49). Skip the 7 four-panel parity boundaries.
    const unsigned same = q ^ 1u;
    const bool internal = (((q >> 4) ^ q) & 1u) != 0u;
    const int delta = (!internal && reverse) ? -49 : 15;
    const unsigned other = (q + ((q & 1u) ? delta : -delta)) & 1023u;
    const bool valid = internal || ((q >> 5) & 3u) != (((q & 1u) ^ unsigned(reverse)) ? 3u : 0u);
    constexpr unsigned kw = 32u;
    unsigned arc[4], link[4][4];
    #pragma unroll
    for (int j = 0; j < 4; ++j) {
        const unsigned z = src[j] * 4096u;
        arc[j] = rows[z + src[(j + 1) & 3]];
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const unsigned rot = rows[z + p[left * 4u + ((i + 3) & 3)]] +
                                 rows[z + p[right * 4u + ((i + 1) & 3)]];
            const unsigned id  = rows[z + p[left * 4u + i]] + rows[z + p[right * 4u + i]];
            const unsigned k   = cols[z + p[same * 4u + i]] + (valid ? cols[z + p[other * 4u + i]] : 0u);
            link[i][j] = 11u * rot + 3u * id + kw * k;
        }
    }
    unsigned best = ~0u;
    #pragma unroll
    for (unsigned r = 0u; r < 8u; ++r) {
        unsigned c = 0u;
        #pragma unroll
        for (unsigned i = 0u; i < 4u; ++i) {
            const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
            const unsigned w = (i == 0u) ? 35u : (i == 1u) ? 31u : (i == 2u) ? 34u : 24u;
            c += w * arc[(j + ((r & 4u) ? 3u : 0u)) & 3u] + link[i][j];
        }
        const unsigned key = (c << 3) | r;
        if (key < best) best = key;
    }
    return best;
}

__global__ void __launch_bounds__(256)
joint_exchange(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
               uint16_t* __restrict__ perm, unsigned color, unsigned pass) {
    __shared__ uint16_t quad[16][4];
    __shared__ unsigned cost[16][17], pick[16];
    const unsigned layer = blockIdx.y, tid = threadIdx.x, i = tid >> 4, j = tid & 15u;
    const unsigned q = joint_slot(blockIdx.x * 16u + i, color, pass);
    uint16_t* p = perm + layer * 4096u;
    if (j < 4u) quad[i][j] = p[q * 4u + j];
    __syncthreads();
    cost[i][j] = joint_cost(dist + (size_t(layer) << 24), column_dist + (size_t(layer) << 24),
                            p, q, quad[j], layer == 2u);
    __syncthreads();
    if (j == 0u) {
        unsigned winner = i;
        int best = 0;
        #pragma unroll
        for (unsigned k = 0u; k < 16u; ++k) {
            const int diff = int(cost[i][k] >> 3) + int(cost[k][i] >> 3)
                           - int(cost[i][i] >> 3) - int(cost[k][k] >> 3);
            if (diff < best) { best = diff; winner = k; }
        }
        pick[i] = winner;
    }
    __syncthreads();
    if (j < 4u) {
        const unsigned k = (pick[pick[i]] == i) ? pick[i] : i;
        const unsigned r = cost[i][k] & 7u;
        p[q * 4u + j] = quad[k][(r + ((r & 4u) ? (4u - j) : j)) & 3u];
    }
}

// Astra Wave #5 Breakthrough #2A: Exact 4-Color Physical-Wire S_4 Refinement.
// wire_color(q) = ((q ^ (q >> 1)) & 1) | ((((q >> 2) ^ (q >> 3)) & 1) << 1)
// partitions the 1,024 quartets into 4 independent sets of 256 quartets with zero
// same-color conflicts across row-chain (left/right), ALL K32 (same/other, forward
// and L4 reversed-panel), K8 (q^8), K4 (q^4), and intra-quartet K16 (logical^2) edges.
__host__ __device__ constexpr unsigned wire_color(unsigned q) {
    return ((q ^ (q >> 1)) & 1u) | ((((q >> 2) ^ (q >> 3)) & 1u) << 1);
}

__host__ __device__ constexpr unsigned wire_color_quartet(unsigned idx, unsigned color) {
    const unsigned c0 = color & 1u;
    const unsigned c1 = (color >> 1) & 1u;
    const unsigned b1 = idx & 1u;
    const unsigned b0 = b1 ^ c0;
    const unsigned b3 = (idx >> 1) & 1u;
    const unsigned b2 = b3 ^ c1;
    return ((idx & ~3u) << 2) | (b3 << 3) | (b2 << 2) | (b1 << 1) | b0;
}

// Bijection from ori in [0..23] to all 24 permutations of S_4, with ori == 0 -> (0,1,2,3).
// ori = (pt << 3) | r: pt in {0,1,2} selects the diagonal partition (K16 pairs {0,2},{1,3}),
// r in {0..7} selects the D_4 rotation/reflection within that partition.
__host__ __device__ constexpr unsigned wire_s4_idx(unsigned ori, unsigned pos) {
    const unsigned pt   = ori >> 3;
    const unsigned step = (ori & 4u) ? 3u : 1u;
    const unsigned k    = ((ori & 3u) + pos * step) & 3u;
    return (0x00B4D8E4u >> ((pt << 3) + (k << 1))) & 3u;
}

template<unsigned W_K32 = 16u, unsigned W_K16 = 16u, unsigned W_K8 = 4u, unsigned W_K4 = 2u>
__global__ void __launch_bounds__(256)
refine_wire_4color_kernel(const uint8_t* __restrict__ dist,
                          const uint8_t* __restrict__ column_dist,
                          uint16_t* __restrict__ perm,
                          unsigned color) {
    static_assert((236u + 8u * W_K32 + 2u * W_K16 + 4u * W_K8 + 4u * W_K4) * 255u < (1u << 27),
                  "refine_wire_4color_kernel cost<<5 overflow guard");
    const unsigned tid   = threadIdx.x;
    const unsigned warp  = tid >> 5;
    const unsigned lane  = tid & 31u;
    const unsigned layer = blockIdx.y;
    static_assert(W_K8 == 0u && W_K4 == 0u);
    const unsigned idx   = blockIdx.x * 8u + warp; // 0..511
    const unsigned q     = 2u * idx + ((idx ^ color) & 1u);

    uint16_t* p = perm + size_t(layer) * 4096u;
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const bool has_col  = (layer < 3u) && (column_dist != nullptr);
    const uint8_t* cols = has_col ? (column_dist + (size_t(layer) << 24)) : nullptr;
    (void)cols;

    const uint64_t qv_self  = *reinterpret_cast<const uint64_t*>(p + q * 4u);
    const unsigned left     = (q & ~63u) | ((q + 62u) & 63u);
    const unsigned right    = (q & ~63u) | ((q + 2u) & 63u);
    const uint64_t qv_left  = *reinterpret_cast<const uint64_t*>(p + left * 4u);
    const uint64_t qv_right = *reinterpret_cast<const uint64_t*>(p + right * 4u);

    // 1. Parallel 32-lane load of external row neighbor distances:
    //    lanes 0..15 load (v[j], left[i]), lanes 16..31 load (v[j], right[i]).
    const unsigned j = (lane >> 2) & 3u;
    const unsigned i = lane & 3u;
    const uint16_t vj = uint16_t(qv_self >> (16u * j));
    const size_t row_off = size_t(vj) * 4096u;
    const uint16_t nb_r = (lane < 16u)
        ? uint16_t(qv_left  >> (16u * i))
        : uint16_t(qv_right >> (16u * i));
    const uint32_t d_row_nb = __ldg(rows + row_off + nb_r);

    const uint32_t d_l_id  = d_row_nb;
    const uint32_t d_l_rot = __shfl_sync(0xffffffffu, d_row_nb, (j << 2) | ((i + 3u) & 3u));
    const uint32_t d_r_id  = __shfl_sync(0xffffffffu, d_row_nb, 16u | (j << 2) | i);
    const uint32_t d_r_rot = __shfl_sync(0xffffffffu, d_row_nb, 16u | (j << 2) | ((i + 1u) & 3u));
    uint32_t my_link = 11u * (d_l_rot + d_r_rot) + 3u * (d_l_id + d_r_id);

    // 2. Parallel 32-lane load of complete K32 (all 960/layer), K8 (q^8), and K4 (q^4) column distances.
    if constexpr (W_K32 > 0u || W_K8 > 0u || W_K4 > 0u) {
        if (has_col) {
            const size_t col_off = size_t(vj) * 4096u;
            if constexpr (W_K32 > 0u) {
                const bool reverse = (layer == 2u);
                const LapNear n = lap_near(q, reverse);
                auto edge = [&](unsigned other) {
                    const unsigned v = p[4u * other + i];
                    return unsigned(__ldg(cols + col_off + v));
                };
                uint32_t dk;
                if (lane < 16u) {
                    dk = W_K32 * edge(n.same);
                    if constexpr (TPOW_K16_CROSS > 0u) {
                        if ((q & 1u) != (i >> 1))
                            dk += TPOW_K16_CROSS * unsigned(__ldg(cols + col_off + p[4u * n.same + (i ^ 2u)]));
                    }
                } else if (n.valid) {
                    dk = W_K32 * edge(n.other);
                    if constexpr (TPOW_K16_CROSS > 0u) {
                        if ((q & 1u) == (i >> 1))
                            dk += TPOW_K16_CROSS * unsigned(__ldg(cols + col_off + p[4u * n.other + (i ^ 2u)]));
                    }
                } else {
                    static_assert((W_K32 & 1u) == 0u);
                    const unsigned up = lap_seam(q, reverse, true), dn = lap_seam(q, reverse, false);
                    dk = (W_K32 / 2u) * (edge(up) + edge(dn));
                    if constexpr (TPOW_K16_CROSS > 0u) {
                        if ((q & 1u) == (i >> 1))
                            dk += (TPOW_K16_CROSS / 2u) * (
                                unsigned(__ldg(cols + col_off + p[4u * up + (i ^ 2u)])) +
                                unsigned(__ldg(cols + col_off + p[4u * dn + (i ^ 2u)])));
                    }
                }
                my_link += dk + __shfl_xor_sync(0xffffffffu, dk, 16);
            }
            if constexpr (W_K8 > 0u || W_K4 > 0u) {
                uint32_t d_k84 = 0u;
                if (lane < 16u) {
                    if constexpr (W_K8 > 0u) {
                        const uint64_t qv_k8 = *reinterpret_cast<const uint64_t*>(p + (q ^ 8u) * 4u);
                        d_k84 = W_K8 * __ldg(cols + col_off + uint16_t(qv_k8 >> (16u * i)));
                    }
                } else {
                    if constexpr (W_K4 > 0u) {
                        const uint64_t qv_k4 = *reinterpret_cast<const uint64_t*>(p + (q ^ 4u) * 4u);
                        d_k84 = W_K4 * __ldg(cols + col_off + uint16_t(qv_k4 >> (16u * i)));
                    }
                }
                const uint32_t d_partner = __shfl_xor_sync(0xffffffffu, d_k84, 16);
                my_link += d_k84 + d_partner;
            }
        }
    }

    // 3. Parallel load of the 6 intra-quartet row distances & 6 intra-quartet col (K16) distances.
    uint32_t raw_int = 0u;
    if (j < i) {
        const uint16_t vb = uint16_t(qv_self >> (16u * i));
        if (lane < 16u) {
            raw_int = __ldg(rows + row_off + vb);
        } else {
            if constexpr (W_K16 > 0u) {
                if (has_col) raw_int = __ldg(cols + row_off + vb);
            }
        }
    }
    const unsigned lo_ab = (j < i) ? j : i;
    const unsigned hi_ab = (j < i) ? i : j;
    const unsigned pair_idx = (lo_ab << 2) | hi_ab;
    const uint32_t my_dr = __shfl_sync(0xffffffffu, raw_int, pair_idx);
    uint32_t my_dc = 0u;
    if constexpr (W_K16 > 0u) {
        if (has_col) my_dc = __shfl_sync(0xffffffffu, raw_int, 16u | pair_idx);
    }

    // 4. Lanes 0..23 evaluate all 24 permutations of S_4; deterministic tie-break keeps ori=0 (identity).
    const unsigned ori = (lane < 24u) ? lane : 0u;
    const unsigned p0 = wire_s4_idx(ori, 0u);
    const unsigned p1 = wire_s4_idx(ori, 1u);
    const unsigned p2 = wire_s4_idx(ori, 2u);
    const unsigned p3 = wire_s4_idx(ori, 3u);

    const uint32_t c_link =
        __shfl_sync(0xffffffffu, my_link, (p0 << 2) | 0u) +
        __shfl_sync(0xffffffffu, my_link, (p1 << 2) | 1u) +
        __shfl_sync(0xffffffffu, my_link, (p2 << 2) | 2u) +
        __shfl_sync(0xffffffffu, my_link, (p3 << 2) | 3u);

    const uint32_t c_row_int =
        35u * __shfl_sync(0xffffffffu, my_dr, (p0 << 2) | p1) +
        31u * __shfl_sync(0xffffffffu, my_dr, (p1 << 2) | p2) +
        34u * __shfl_sync(0xffffffffu, my_dr, (p2 << 2) | p3) +
        24u * __shfl_sync(0xffffffffu, my_dr, (p3 << 2) | p0);

    uint32_t c_k16 = 0u;
    if constexpr (W_K16 > 0u) {
        if (has_col) {
            c_k16 = W_K16 * (__shfl_sync(0xffffffffu, my_dc, (p0 << 2) | p2) +
                             __shfl_sync(0xffffffffu, my_dc, (p1 << 2) | p3));
        }
    }

    const uint32_t cost = c_link + c_row_int + c_k16;
    const uint32_t key  = (lane < 24u) ? ((cost << 5) | lane) : 0xffffffffu;
    const uint32_t best = __reduce_min_sync(0xffffffffu, key);
    const unsigned win_ori = best & 31u;

    if (win_ori != 0u) {
        const uint32_t wp = __shfl_sync(0xffffffffu, p0 | (p1 << 2) | (p2 << 4) | (p3 << 6), win_ori);
        if (lane == 0u) {
            const uint64_t nv0 = (qv_self >> (16u * (wp & 3u))) & 0xffffull;
            const uint64_t nv1 = (qv_self >> (16u * ((wp >> 2) & 3u))) & 0xffffull;
            const uint64_t nv2 = (qv_self >> (16u * ((wp >> 4) & 3u))) & 0xffffull;
            const uint64_t nv3 = (qv_self >> (16u * ((wp >> 6) & 3u))) & 0xffffull;
            *reinterpret_cast<uint64_t*>(p + q * 4u) =
                nv0 | (nv1 << 16) | (nv2 << 32) | (nv3 << 48);
        }
    }
}

#if TPOW_LAP_ACTIVE
#ifndef TPOW_LAP_C64_ZVRAM
#define TPOW_LAP_C64_ZVRAM 0
#endif
// =========================================================================
// V-cycle refinement of the four row orders with exact neighborhoods.
// The 1024 quad slots split into two colors with no scored edge inside a color. The 4096 row slots split into four
// colors the same way, since an arc inside a quad joins an even and an odd lane. With the other colors fixed, the cost
// of a color is a sum over its slots, so the best rearrangement is a linear assignment problem: 512 quads with eight
// orientations each, or 1024 single rows. Each problem is solved by an auction and applied in place.
// =========================================================================
__host__ __device__ constexpr unsigned lap_arc(unsigned i) { return (0x18221f23u >> (8u * (i & 3u))) & 255u; }  // 35, 31, 34, 24
constexpr unsigned kLapRot = 11u, kLapId = 3u, kLapKw = TPOW_LAP_KW;
constexpr unsigned kLapCand = 32u;       // legacy candidates per slot
#ifndef TPOW_LAP_ROW_CAND
#define TPOW_LAP_ROW_CAND 128
#endif
#ifndef TPOW_LAP_JV
#define TPOW_LAP_JV 1
#endif
#ifndef TPOW_LAP_PAIR_SWEEPS
#define TPOW_LAP_PAIR_SWEEPS 0
#endif
#ifndef TPOW_LAP_PAIR_MODES
#define TPOW_LAP_PAIR_MODES 2
#endif
static_assert(1 <= TPOW_LAP_PAIR_MODES && TPOW_LAP_PAIR_MODES <= 3);
#if TPOW_LAP_C64_ZVRAM
constexpr unsigned kLapQuadCand = 64u;   // 64 quarter-warp bucket minima per slot (2x candidate density, 12.5% of 512)
constexpr unsigned kLapRowCand  = unsigned(TPOW_LAP_ROW_CAND); // 128 quarter-warp bucket minima per slot (4x density, 12.5% of 1024)
static_assert(kLapRowCand == 32u || kLapRowCand == 128u);
#ifndef TPOW_LAP_LEVELS
#define TPOW_LAP_LEVELS 5
#endif
constexpr unsigned kLapLevels = unsigned(TPOW_LAP_LEVELS);
static_assert(1u <= kLapLevels && kLapLevels <= 5u);
#else
constexpr unsigned kLapLevels = 4u;      // epsilon 256, 64, 16, 4
#endif
#ifndef TPOW_LAP_ITERS
#define TPOW_LAP_ITERS 40
#endif
constexpr unsigned kLapIterations = unsigned(TPOW_LAP_ITERS); // cap per level

// Slot number a of a color, and back to a physical position.
__host__ __device__ constexpr unsigned lap_quad_slot(unsigned a, unsigned color) { return 2u * a + ((a ^ color) & 1u); }
__host__ __device__ constexpr unsigned lap_row_slot(unsigned a, unsigned color) {
#if TPOW_DIAG_VERTEX
    // One lane per quad; independent across row, K16, ROT1, ID, K32, seams, and cross-step K16.
    return 4u * a + ((color + a) & 3u);
#else
    return 4u * lap_quad_slot(a >> 1, color >> 1) + 2u * (a & 1u) + (color & 1u);
#endif
}
constexpr bool lap_colors_independent(bool reverse) {
    for (unsigned q = 0; q < 1024u; ++q) {
        const LapNear n = lap_near(q, reverse);
        const unsigned c = lap_quad_color(q);
        if (lap_quad_color(n.left) == c || lap_quad_color(n.right) == c || lap_quad_color(n.same) == c) return false;
        if (n.valid && lap_quad_color(n.other) == c) return false;
        // Every edge is seen from both ends, so a local change equals the global change.
        if (lap_near(n.left, reverse).right != q || lap_near(n.same, reverse).same != q) return false;
        if (n.valid && (lap_near(n.other, reverse).other != q || !lap_near(n.other, reverse).valid)) return false;
        if (!n.valid) {
            const unsigned up = lap_seam(q, reverse, true), down = lap_seam(q, reverse, false);
            if (lap_quad_color(up) == c || lap_quad_color(down) == c) return false;
            // At a turn the edge leads to the other end of the same group, which sees it the same way.
            if (lap_seam(up, reverse, (up >> 7) == (q >> 7)) != q || lap_seam(down, reverse, (down >> 7) != (q >> 7)) != q) return false;
        }
        if (lap_quad_slot(q >> 1, c) != q) return false;
    }
    return true;
}
static_assert(lap_colors_independent(false) && lap_colors_independent(true));

// Each of the two seam neighbors is met on every other visit. Together they weigh no more than one K+32 edge, so the
// bounds below hold with and without them.
constexpr unsigned kLapSeam = kLapKw / 2u;
constexpr unsigned kLapLinkWeight = 2u * kLapRot + 2u * kLapId + 2u * kLapKw + kLapK16Cross;
constexpr unsigned kLapQuadK16 = TPOW_LAP_S4_QUAD ? unsigned(TPOW_WIRE4_K16) : 0u;
constexpr unsigned kLapQuadMax = 255u * (lap_arc(0) + lap_arc(1) + lap_arc(2) + lap_arc(3) + 2u * kLapQuadK16 + 4u * kLapLinkWeight);
constexpr unsigned kLapRowMax  = 255u * (lap_arc(0) + lap_arc(1) + kLapLinkWeight + TPOW_DIAG_VERTEX * TPOW_WIRE4_K16);
static_assert(lap_arc(0) + lap_arc(1) >= lap_arc(1) + lap_arc(2) && lap_arc(0) + lap_arc(1) >= lap_arc(2) + lap_arc(3) &&
              lap_arc(0) + lap_arc(1) >= lap_arc(3) + lap_arc(0));
static_assert(255u * kLapLinkWeight <= 65535u && kLapRowMax <= 65535u);

#if TPOW_LAP_C64_ZVRAM
constexpr unsigned kLapM = 512u;
constexpr unsigned kLapMask = kLapM - 1u;
static_assert(kLapQuadMax < (1u << (TPOW_LAP_S4_QUAD ? 21 : 23)));
struct LapScratch {
    // All four layers fit in the expired W2 transpose (4.5 MiB + 8.5 MiB RowScratch = 13.0 MiB <= 16 MiB).
    uint32_t cost[4][kLapM][kLapM];         // centered exact cost << (S4 ? 5 : 3) | orientation
    uint32_t cand[4][kLapQuadCand][kLapM];  // centered exact cost << 9 | source
};
static_assert(sizeof(LapScratch) == 18u * (1u << 18));

struct RowScratch {
    uint16_t cost[4][1024][1024];
    uint32_t cand[4][kLapRowCand][1024];
};
// LapScratch (4.5 MiB) and RowScratch (8.5 or 10.0 MiB) are never live concurrently; alias as union in S.layers[2].w (16 MiB).
static_assert(sizeof(LapScratch) <= (16u << 20) && sizeof(RowScratch) <= (16u << 20));
#else
static_assert(4u * 255u * kLapLinkWeight <= 65535u);
struct LapScratch {
    uint16_t* cost;  // 4 x 1024 x 1024, [slot][source]
    uint8_t*  rot;   // 4 x 512 x 512
    uint32_t* cand;  // 4 x 32 x 1024, [bucket][slot], cost << 16 | source
};
constexpr size_t kLapCostBytes = size_t(4) * 1024u * 1024u * sizeof(uint16_t);
constexpr size_t kLapRotBytes  = size_t(4) * 512u * 512u;
constexpr size_t kLapCandBytes = size_t(4) * kLapCand * 1024u * sizeof(uint32_t);
#endif

// Weighted sums of 16 distances, as u16 pairs of the even and the odd bytes.
struct LapSum { unsigned e[4], o[4]; };
__device__ __forceinline__ void lap_add(LapSum& s, const uint4& v, unsigned w) {
    const unsigned x[4] = {v.x, v.y, v.z, v.w};
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        s.e[i] += w * (x[i] & 0x00ff00ffu);
        s.o[i] += w * ((x[i] >> 8) & 0x00ff00ffu);
    }
}
__device__ __forceinline__ uint4 lap_row16(const uint8_t* table, unsigned row, unsigned tid) {
    return reinterpret_cast<const uint4*>(table + size_t(row) * 4096u)[tid];
}
// Table index of source row v. Thread v / 16 writes entry v; the lanes of a warp write adjacent words.
__device__ __forceinline__ unsigned lap_spread(unsigned v) { return ((v & 15u) << 8) | (v >> 4); }

#if TPOW_LAP_C64_ZVRAM
// Cost of all 512 quads of a color in 16 slots per block. Exact per-source centering (c - floor_cost[n])
// with 32-bit exact (cost << 3 | rot) and 64 quarter-warp candidate minima in zero-VRAM S.layers[2].w.
__global__ void __launch_bounds__(256)
lap_quad_cost_kernel(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
                     const uint16_t* __restrict__ perm, LapScratch* __restrict__ out, unsigned color) {
    __shared__ uint2 link[4096];  // four u16, one per target lane
    const unsigned tid = threadIdx.x, lane = tid & 31u, layer = blockIdx.y;
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const uint8_t* cols = column_dist + (size_t(layer) << 24);
    const uint16_t* p = perm + layer * 4096u;
    uint16_t src[2][4];
#if TPOW_LAP_S4_QUAD
    uint32_t dr_lo[2], dc_lo[2], d_hi[2];  // packed symmetric 6-edge upper triangles (0 spill)
    auto get_dr = [&](unsigned n, unsigned a, unsigned b) __attribute__((always_inline)) -> unsigned {
        const unsigned lo = a < b ? a : b, hi = a < b ? b : a;
        if (lo == 0u) return (dr_lo[n] >> (8u * (hi - 1u))) & 255u;
        if (lo == 1u && hi == 2u) return (dr_lo[n] >> 24) & 255u;
        if (lo == 1u && hi == 3u) return d_hi[n] & 255u;
        return (d_hi[n] >> 8) & 255u;
    };
    auto get_dc = [&](unsigned n, unsigned a, unsigned b) __attribute__((always_inline)) -> unsigned {
        const unsigned lo = a < b ? a : b, hi = a < b ? b : a;
        if (lo == 0u) return (dc_lo[n] >> (8u * (hi - 1u))) & 255u;
        if (lo == 1u && hi == 2u) return (dc_lo[n] >> 24) & 255u;
        if (lo == 1u && hi == 3u) return (d_hi[n] >> 16) & 255u;
        return (d_hi[n] >> 24) & 255u;
    };
#else
    unsigned arc[2][4];
#endif
    unsigned floor_cost[2];
    #pragma unroll
    for (unsigned n = 0u; n < 2u; ++n) {
        const unsigned q = lap_quad_slot(2u * tid + n, color);
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) src[n][j] = p[4u * q + j];
#if TPOW_LAP_S4_QUAD
        const unsigned r01 = __ldg(rows + size_t(src[n][0]) * 4096u + src[n][1]);
        const unsigned r02 = __ldg(rows + size_t(src[n][0]) * 4096u + src[n][2]);
        const unsigned r03 = __ldg(rows + size_t(src[n][0]) * 4096u + src[n][3]);
        const unsigned r12 = __ldg(rows + size_t(src[n][1]) * 4096u + src[n][2]);
        const unsigned r13 = __ldg(rows + size_t(src[n][1]) * 4096u + src[n][3]);
        const unsigned r23 = __ldg(rows + size_t(src[n][2]) * 4096u + src[n][3]);
        const bool use_c = (layer < 3u && kLapQuadK16 > 0u);
        const unsigned c01 = use_c ? __ldg(cols + size_t(src[n][0]) * 4096u + src[n][1]) : 0u;
        const unsigned c02 = use_c ? __ldg(cols + size_t(src[n][0]) * 4096u + src[n][2]) : 0u;
        const unsigned c03 = use_c ? __ldg(cols + size_t(src[n][0]) * 4096u + src[n][3]) : 0u;
        const unsigned c12 = use_c ? __ldg(cols + size_t(src[n][1]) * 4096u + src[n][2]) : 0u;
        const unsigned c13 = use_c ? __ldg(cols + size_t(src[n][1]) * 4096u + src[n][3]) : 0u;
        const unsigned c23 = use_c ? __ldg(cols + size_t(src[n][2]) * 4096u + src[n][3]) : 0u;
        dr_lo[n] = r01 | (r02 << 8) | (r03 << 16) | (r12 << 24);
        dc_lo[n] = c01 | (c02 << 8) | (c03 << 16) | (c12 << 24);
        d_hi[n]  = r13 | (r23 << 8) | (c13 << 16) | (c23 << 24);
        unsigned fc = ~0u;
        #pragma unroll
        for (unsigned ori = 0u; ori < 24u; ++ori) {
            const unsigned p0 = wire_s4_idx(ori, 0u), p1 = wire_s4_idx(ori, 1u),
                           p2 = wire_s4_idx(ori, 2u), p3 = wire_s4_idx(ori, 3u);
            unsigned a = 35u * get_dr(n, p0, p1) + 31u * get_dr(n, p1, p2)
                       + 34u * get_dr(n, p2, p3) + 24u * get_dr(n, p3, p0);
            if (use_c)
                a += kLapQuadK16 * (get_dc(n, p0, p2) + get_dc(n, p1, p3));
            fc = min(fc, a);
        }
        floor_cost[n] = fc;
#else
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) arc[n][j] = rows[size_t(src[n][j]) * 4096u + src[n][(j + 1u) & 3u]];
        unsigned fc = ~0u;
        #pragma unroll
        for (unsigned r = 0u; r < 8u; ++r) {
            unsigned a = 0u;
            #pragma unroll
            for (unsigned i = 0u; i < 4u; ++i) {
                const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
                a += lap_arc(i) * arc[n][(j + ((r & 4u) ? 3u : 0u)) & 3u];
            }
            fc = min(fc, a);
        }
        floor_cost[n] = fc;
#endif
    }
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned at = lap_quad_slot(slot, color);
        const LapNear near = lap_near(at, layer == 2u);
        LapSum sum[4] = {};
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) {
            const uint4 l = lap_row16(rows, p[4u * near.left + j], tid);
            const uint4 r = lap_row16(rows, p[4u * near.right + j], tid);
            lap_add(sum[(j + 1u) & 3u], l, kLapRot);
            lap_add(sum[j], l, kLapId);
            lap_add(sum[(j + 3u) & 3u], r, kLapRot);
            lap_add(sum[j], r, kLapId);
        }
        if (layer < 3u) {
#if TPOW_K_STEP_ORDER
            const unsigned other = near.valid ? near.other : lap_seam(at, layer == 2u, true);
            const unsigned kw_other = near.valid ? kLapKw : kLapSeam;
            const unsigned kc_other = near.valid ? kLapK16Cross : kLapK16CrossSeam;
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) {
                const uint4 s_row = lap_row16(cols, p[4u * near.same + j], tid);
                const uint4 o_row = lap_row16(cols, p[4u * other + j], tid);
                lap_add(sum[j], s_row, kLapKw);
                lap_add(sum[j], o_row, kw_other);
                if constexpr (kLapK16Cross > 0u) {
                    if ((at & 1u) == (j >> 1)) lap_add(sum[j ^ 2u], s_row, kLapK16Cross);
                    else                       lap_add(sum[j ^ 2u], o_row, kc_other);
                }
            }
            if (!near.valid) {
                const unsigned down = lap_seam(at, layer == 2u, false);
                #pragma unroll
                for (unsigned j = 0u; j < 4u; ++j) {
                    const uint4 d_row = lap_row16(cols, p[4u * down + j], tid);
                    lap_add(sum[j], d_row, kLapSeam);
                    if constexpr (kLapK16Cross > 0u) {
                        if ((at & 1u) != (j >> 1)) lap_add(sum[j ^ 2u], d_row, kLapK16CrossSeam);
                    }
                }
            }
#else
            const unsigned kw_other = near.valid ? kLapKw : 0u;
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) {
                lap_add(sum[j], lap_row16(cols, p[4u * near.same + j], tid), kLapKw);
                if (near.valid) lap_add(sum[j], lap_row16(cols, p[4u * near.other + j], tid), kw_other);
            }
#endif
        }
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b) {
            const unsigned w = b >> 2, sel = (b & 2u) ? 0x7632u : 0x5410u;
            link[(b << 8) | tid] = (b & 1u)
                ? make_uint2(__byte_perm(sum[0].o[w], sum[1].o[w], sel), __byte_perm(sum[2].o[w], sum[3].o[w], sel))
                : make_uint2(__byte_perm(sum[0].e[w], sum[1].e[w], sel), __byte_perm(sum[2].e[w], sum[3].e[w], sel));
        }
        __syncthreads();
        unsigned value[2];
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            unsigned part[4][4];
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) {
                const uint2 v = link[lap_spread(src[n][j])];
                part[0][j] = v.x & 65535u; part[1][j] = v.x >> 16;
                part[2][j] = v.y & 65535u; part[3][j] = v.y >> 16;
            }
            unsigned best = ~0u;
#if TPOW_LAP_S4_QUAD
            #pragma unroll
            for (unsigned ori = 0u; ori < 24u; ++ori) {
                const unsigned p0 = wire_s4_idx(ori, 0u), p1 = wire_s4_idx(ori, 1u),
                               p2 = wire_s4_idx(ori, 2u), p3 = wire_s4_idx(ori, 3u);
                unsigned c = 35u * get_dr(n, p0, p1) + 31u * get_dr(n, p1, p2)
                           + 34u * get_dr(n, p2, p3) + 24u * get_dr(n, p3, p0)
                           + part[0][p0] + part[1][p1] + part[2][p2] + part[3][p3];
                if (layer < 3u && kLapQuadK16 > 0u)
                    c += kLapQuadK16 * (get_dc(n, p0, p2) + get_dc(n, p1, p3));
                best = min(best, ((c - floor_cost[n]) << 5) | ori);
            }
#else
            #pragma unroll
            for (unsigned r = 0u; r < 8u; ++r) {
                unsigned c = 0u;
                #pragma unroll
                for (unsigned i = 0u; i < 4u; ++i) {
                    const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
                    c += lap_arc(i) * arc[n][(j + ((r & 4u) ? 3u : 0u)) & 3u] + part[i][j];
                }
                best = min(best, ((c - floor_cost[n]) << 3) | r);
            }
#endif
            value[n] = best;
        }
        __syncthreads();
        reinterpret_cast<uint2*>(out->cost[layer][slot])[tid] = make_uint2(value[0], value[1]);
        const unsigned qtr = lane >> 3;
        constexpr unsigned kOriShift = TPOW_LAP_S4_QUAD ? 5u : 3u;
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            unsigned low = ((value[n] >> kOriShift) << 9u) | (2u * tid + n);
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 4));
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 2));
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 1));
            if ((lane & 7u) == 0u)
                out->cand[layer][8u * (tid >> 5) + 4u * n + qtr][slot] = low;
        }
    }
}

#ifndef TPOW_W16_LAP2
#define TPOW_W16_LAP2 0
#endif
// Centered-64 exact-cost Q-LAP auction (64 quarter-warp candidates, 5 eps levels 256->1).
__global__ void __launch_bounds__(512)
lap_auction_solve_kernel(const LapScratch* __restrict__ in, uint16_t* __restrict__ perm, unsigned color) {
    constexpr unsigned M = kLapM, kLanes = 4;
    constexpr unsigned kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old[M][kLanes];
#if TPOW_LAP_JV
    __shared__ int16_t owner_s[M];
    __shared__ int16_t pred[M];
    __shared__ uint8_t in_tree[M];
    __shared__ unsigned long long warp_min[M / 32u];
    __shared__ int s_i0, s_j_best, s_d_best;
#endif
    const unsigned tid = threadIdx.x, layer = blockIdx.y;
    uint16_t* p = perm + layer * 4096u + 4u * lap_quad_slot(tid, color);
    const uint32_t* cost = in->cost[layer][tid];

    constexpr unsigned kOriShift = TPOW_LAP_S4_QUAD ? 5u : 3u;
    const unsigned stay = cost[tid] >> kOriShift;
#if TPOW_LAP_JV
    const uint32_t* const cand_base = &in->cand[layer][0][tid];
#else
    unsigned cand[kLapQuadCand + 1u];
    #pragma unroll
    for (unsigned k = 0u; k < kLapQuadCand; ++k) cand[k] = in->cand[layer][k][tid];
    cand[kLapQuadCand] = (stay << 9u) | tid;
#endif
    #pragma unroll
    for (unsigned j = 0u; j < kLanes; ++j) old[tid][j] = p[j];
    price[tid] = 0;
    bid[tid] = 0u;

    int owner = -1;
    unsigned open = unsigned(M);  // free sources
    #pragma unroll 1
    for (unsigned level = 0u; level < kLapLevels; ++level) {
        const int eps = 256 >> (2u * level);
        const unsigned enough = level + 1u < kLapLevels ? unsigned(M) / 64u : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < kLapIterations; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff;
                unsigned want = 0u;
#if TPOW_W16_LAP2
                static_assert(kLapQuadCand == 64u);
                int f = 0x7fffffff, s = 0x7fffffff;
                unsigned w = 0u;
#if TPOW_LAP_JV
                #pragma unroll 4
                for (unsigned k = 0; k < 32; ++k) {
                    const unsigned a = cand_base[size_t(k) * kLapM];
                    const unsigned b = cand_base[size_t(k + 32) * kLapM];
#else
                #pragma unroll
                for (unsigned k = 0; k < 32; ++k) {
                    const unsigned a = cand[k], b = cand[k + 32];
#endif
                    const unsigned x = a & kLapMask, y = b & kLapMask;
                    const int u = x == tid ? 0x7fffffff : int(a >> 9) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 9) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                // Earlier bucket wins ties, including ties with stay at position 64.
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
#else
                #pragma unroll
                for (unsigned k = 0u; k <= kLapQuadCand; ++k) {
                    const unsigned to = cand[k] & kLapMask;
                    // The present source can also be a bucket minimum. Count it once.
                    if (k < kLapQuadCand && to == tid) continue;
                    const int v = int(cand[k] >> 9u) + price[to];
                    second = min(second, max(first, v));
                    if (v < first) { first = v; want = to; }
                }
#endif
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & 1023u);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    // Successor in the high half, smallest slot seen in the low half.
    unsigned* walk = bid;
    if (open != 0u) {
#if TPOW_LAP_JV
        int* dist = reinterpret_cast<int*>(bid);
        owner_s[tid] = int16_t(owner);
        __syncthreads();
        #pragma unroll 1
        while (open != 0u) {
            if (tid == 0u) s_i0 = int(M);
            __syncthreads();
            if (source[tid] < 0) atomicMin(&s_i0, int(tid));
            __syncthreads();
            const unsigned i0 = unsigned(s_i0);
            dist[tid] = int(in->cost[layer][i0][tid] >> kOriShift) + price[tid];
            pred[tid] = int16_t(i0);
            in_tree[tid] = 0u;
            __syncthreads();
            #pragma unroll 1
            for (unsigned step = 0u; step < M; ++step) {
                unsigned long long my_pair = (!in_tree[tid])
                    ? ((static_cast<unsigned long long>(static_cast<uint32_t>(dist[tid]) ^ 0x80000000u) << 16) | tid)
                    : 0xffffffffffffffffull;
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const unsigned long long o = __shfl_xor_sync(0xffffffffu, my_pair, off);
                    if (o < my_pair) my_pair = o;
                }
                if ((tid & 31u) == 0u) warp_min[tid >> 5] = my_pair;
                __syncthreads();
                if (tid < 32u) {
                    unsigned long long v = (tid < (M / 32u)) ? warp_min[tid] : 0xffffffffffffffffull;
                    #pragma unroll
                    for (int off = 16; off > 0; off >>= 1) {
                        const unsigned long long o = __shfl_xor_sync(0xffffffffu, v, off);
                        if (o < v) v = o;
                    }
                    if (tid == 0u) {
                        s_j_best = int(v & 0xffffu);
                        s_d_best = int(static_cast<uint32_t>(v >> 16) ^ 0x80000000u);
                    }
                }
                __syncthreads();
                const unsigned best_j = unsigned(s_j_best);
                const int best_d = s_d_best;
                const int i_cur = owner_s[best_j];
                if (i_cur < 0) break;
                if (tid == 0u) in_tree[best_j] = 1u;
                const int base_c = int(in->cost[layer][i_cur][best_j] >> kOriShift) + price[best_j];
                __syncthreads();
                if (!in_tree[tid]) {
                    const int nd = best_d + (int(in->cost[layer][i_cur][tid] >> kOriShift) + price[tid]) - base_c;
                    if (nd < dist[tid]) { dist[tid] = nd; pred[tid] = int16_t(i_cur); }
                }
                __syncthreads();
            }
            const unsigned j_end = unsigned(s_j_best);
            const int d_end = s_d_best;
            if (in_tree[tid]) price[tid] += d_end - dist[tid];
            if (tid == 0u) {
                unsigned j = j_end;
                while (true) {
                    const unsigned ip = unsigned(pred[j]);
                    const int pj = source[ip];
                    owner_s[j] = int16_t(ip);
                    source[ip] = int16_t(j);
                    if (ip == i0) break;
                    j = unsigned(pj);
                }
            }
            --open;
            __syncthreads();
        }
#else
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 10u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
#endif
    }
    unsigned from = unsigned(source[tid]);
    const int change = int(cost[from] >> kOriShift) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 10u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;
    // Even a stationary quad may use its best local orientation.
#if TPOW_LAP_S4_QUAD
    const unsigned ori = cost[from] & 31u;
    #pragma unroll
    for (unsigned j = 0u; j < 4u; ++j) p[j] = old[from][wire_s4_idx(ori, j)];
#else
    const unsigned r = cost[from] & 7u;
    #pragma unroll
    for (unsigned j = 0u; j < 4u; ++j) p[j] = old[from][(r + ((r & 4u) ? (4u - j) : j)) & 3u];
#endif
}

#if TPOW_LAP_PAIR_SWEEPS > 0
static_assert(255u * (kLapLinkWeight + 65u) <= 65535u);
// Level-2 Multigrid PAIR-LAP: moves 2-vertex pair {i0, i1} across all 512 quartets of a color
// with 2 orientations (i0,i1) vs (i1,i0), reusing LapScratch (0 B extra VRAM).
__global__ void __launch_bounds__(256)
lap_pair_cost_kernel(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
                     const uint16_t* __restrict__ perm, LapScratch* __restrict__ out,
                     unsigned color, unsigned i0, unsigned i1) {
    __shared__ uint32_t link[4096];  // packed u16 pair: low = lane i0 cost, high = lane i1 cost
    const unsigned tid = threadIdx.x, lane = tid & 31u, layer = blockIdx.y;
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const uint8_t* cols = column_dist + (size_t(layer) << 24);
    const uint16_t* p = perm + layer * 4096u;
    unsigned src[2][2];
    #pragma unroll
    for (unsigned n = 0u; n < 2u; ++n) {
        const unsigned q = lap_quad_slot(2u * tid + n, color);
        src[n][0] = lap_spread(p[4u * q + i0]);
        src[n][1] = lap_spread(p[4u * q + i1]);
    }
    const unsigned lanes[2] = {i0, i1};
    const unsigned other_p[2] = {i1, i0};
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned at = lap_quad_slot(slot, color);
        const LapNear near = lap_near(at, layer == 2u);
        LapSum sum[2] = {};
        #pragma unroll
        for (unsigned m = 0u; m < 2u; ++m) {
            const unsigned i = lanes[m], op = other_p[m];
            const unsigned after = (i + 1u) & 3u, before = (i + 3u) & 3u;
            lap_add(sum[m], lap_row16(rows, p[4u * near.left + before], tid), kLapRot);
            lap_add(sum[m], lap_row16(rows, p[4u * near.right + after], tid), kLapRot);
            lap_add(sum[m], lap_row16(rows, p[4u * near.left + i], tid), kLapId);
            lap_add(sum[m], lap_row16(rows, p[4u * near.right + i], tid), kLapId);
            if (after != op)
                lap_add(sum[m], lap_row16(rows, p[4u * at + after], tid), lap_arc(i));
            if (before != op)
                lap_add(sum[m], lap_row16(rows, p[4u * at + before], tid), lap_arc(before));
            if (layer < 3u) {
                if (kLapQuadK16 > 0u && (i ^ 2u) != op)
                    lap_add(sum[m], lap_row16(cols, p[4u * at + (i ^ 2u)], tid), kLapQuadK16);
                lap_add(sum[m], lap_row16(cols, p[4u * near.same + i], tid), kLapKw);
#if TPOW_K_STEP_ORDER
                const unsigned other = near.valid ? near.other : lap_seam(at, layer == 2u, true);
                lap_add(sum[m], lap_row16(cols, p[4u * other + i], tid), near.valid ? kLapKw : kLapSeam);
                if (!near.valid)
                    lap_add(sum[m], lap_row16(cols, p[4u * lap_seam(at, layer == 2u, false) + i], tid), kLapSeam);
                if constexpr (kLapK16Cross > 0u) {
                    const unsigned pi = i ^ 2u;
                    if ((at & 1u) != (i >> 1)) {
                        lap_add(sum[m], lap_row16(cols, p[4u * near.same + pi], tid), kLapK16Cross);
                    } else {
                        lap_add(sum[m], lap_row16(cols, p[4u * other + pi], tid), near.valid ? kLapK16Cross : kLapK16CrossSeam);
                        if (!near.valid)
                            lap_add(sum[m], lap_row16(cols, p[4u * lap_seam(at, layer == 2u, false) + pi], tid), kLapK16CrossSeam);
                    }
                }
#else
                if (near.valid)
                    lap_add(sum[m], lap_row16(cols, p[4u * near.other + i], tid), kLapKw);
#endif
            }
        }
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b) {
            const unsigned w = b >> 2, sel = (b & 2u) ? 0x7632u : 0x5410u;
            link[(b << 8) | tid] = (b & 1u)
                ? __byte_perm(sum[0].o[w], sum[1].o[w], sel)
                : __byte_perm(sum[0].e[w], sum[1].e[w], sel);
        }
        __syncthreads();
        unsigned value[2];
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            const uint32_t v0 = link[src[n][0]];
            const uint32_t v1 = link[src[n][1]];
            const unsigned c0 = (v0 & 65535u) + (v1 >> 16);
            const unsigned c1 = (v1 & 65535u) + (v0 >> 16);
            value[n] = (c0 <= c1) ? (c0 << 1) : ((c1 << 1) | 1u);
        }
        __syncthreads();
        reinterpret_cast<uint2*>(out->cost[layer][slot])[tid] = make_uint2(value[0], value[1]);
        const unsigned qtr = lane >> 3;
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            unsigned low = ((value[n] >> 1) << 9u) | (2u * tid + n);
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 4));
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 2));
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 1));
            if ((lane & 7u) == 0u)
                out->cand[layer][8u * (tid >> 5) + 4u * n + qtr][slot] = low;
        }
    }
}

// Level-2 PAIR-LAP exact 512x512 auction + Jonker-Volgenant (1987) parallel SAP solver.
__global__ void __launch_bounds__(512)
lap_pair_solve_kernel(const LapScratch* __restrict__ in, uint16_t* __restrict__ perm,
                      unsigned color, unsigned i0, unsigned i1) {
    constexpr unsigned M = kLapM;
    constexpr unsigned kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old[M][2];
#if TPOW_LAP_JV
    __shared__ int16_t owner_s[M];
    __shared__ int16_t pred[M];
    __shared__ uint8_t in_tree[M];
    __shared__ unsigned long long warp_min[M / 32u];
    __shared__ int s_i0, s_j_best, s_d_best;
#endif
    const unsigned tid = threadIdx.x, layer = blockIdx.y;
    uint16_t* p = perm + layer * 4096u + 4u * lap_quad_slot(tid, color);
    const uint32_t* cost = in->cost[layer][tid];

    const unsigned stay = cost[tid] >> 1;
    const uint32_t* const cand_base = &in->cand[layer][0][tid];
    old[tid][0] = p[i0];
    old[tid][1] = p[i1];
    price[tid] = 0;
    bid[tid] = 0u;

    int owner = -1;
    unsigned open = unsigned(M);
    #pragma unroll 1
    for (unsigned level = 0u; level < kLapLevels; ++level) {
        const int eps = 256 >> (2u * level);
        const unsigned enough = level + 1u < kLapLevels ? unsigned(M) / 64u : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < kLapIterations; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff;
                unsigned want = 0u;
                int f = 0x7fffffff, s = 0x7fffffff;
                unsigned w = 0u;
                #pragma unroll 4
                for (unsigned k = 0; k < 32; ++k) {
                    const unsigned a = cand_base[size_t(k) * kLapM];
                    const unsigned b = cand_base[size_t(k + 32) * kLapM];
                    const unsigned x = a & kLapMask, y = b & kLapMask;
                    const int u = x == tid ? 0x7fffffff : int(a >> 9) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 9) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & 1023u);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    unsigned* walk = bid;
    if (open != 0u) {
#if TPOW_LAP_JV
        int* dist = reinterpret_cast<int*>(bid);
        owner_s[tid] = int16_t(owner);
        __syncthreads();
        #pragma unroll 1
        while (open != 0u) {
            if (tid == 0u) s_i0 = int(M);
            __syncthreads();
            if (source[tid] < 0) atomicMin(&s_i0, int(tid));
            __syncthreads();
            const unsigned i0_s = unsigned(s_i0);
            dist[tid] = int(in->cost[layer][i0_s][tid] >> 1) + price[tid];
            pred[tid] = int16_t(i0_s);
            in_tree[tid] = 0u;
            __syncthreads();
            #pragma unroll 1
            for (unsigned step = 0u; step < M; ++step) {
                unsigned long long my_pair = (!in_tree[tid])
                    ? ((static_cast<unsigned long long>(static_cast<uint32_t>(dist[tid]) ^ 0x80000000u) << 16) | tid)
                    : 0xffffffffffffffffull;
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const unsigned long long o = __shfl_xor_sync(0xffffffffu, my_pair, off);
                    if (o < my_pair) my_pair = o;
                }
                if ((tid & 31u) == 0u) warp_min[tid >> 5] = my_pair;
                __syncthreads();
                if (tid < 32u) {
                    unsigned long long v = (tid < (M / 32u)) ? warp_min[tid] : 0xffffffffffffffffull;
                    #pragma unroll
                    for (int off = 16; off > 0; off >>= 1) {
                        const unsigned long long o = __shfl_xor_sync(0xffffffffu, v, off);
                        if (o < v) v = o;
                    }
                    if (tid == 0u) {
                        s_j_best = int(v & 0xffffu);
                        s_d_best = int(static_cast<uint32_t>(v >> 16) ^ 0x80000000u);
                    }
                }
                __syncthreads();
                const unsigned best_j = unsigned(s_j_best);
                const int best_d = s_d_best;
                const int i_cur = owner_s[best_j];
                if (i_cur < 0) break;
                if (tid == 0u) in_tree[best_j] = 1u;
                const int base_c = int(in->cost[layer][i_cur][best_j] >> 1) + price[best_j];
                __syncthreads();
                if (!in_tree[tid]) {
                    const int nd = best_d + (int(in->cost[layer][i_cur][tid] >> 1) + price[tid]) - base_c;
                    if (nd < dist[tid]) { dist[tid] = nd; pred[tid] = int16_t(i_cur); }
                }
                __syncthreads();
            }
            const unsigned j_end = unsigned(s_j_best);
            const int d_end = s_d_best;
            if (in_tree[tid]) price[tid] += d_end - dist[tid];
            if (tid == 0u) {
                unsigned j = j_end;
                while (true) {
                    const unsigned ip = unsigned(pred[j]);
                    const int pj = source[ip];
                    owner_s[j] = int16_t(ip);
                    source[ip] = int16_t(j);
                    if (ip == i0_s) break;
                    j = unsigned(pj);
                }
            }
            --open;
            __syncthreads();
        }
#else
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 10u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
#endif
    }
    unsigned from = unsigned(source[tid]);
    const int change = int(cost[from] >> 1) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 10u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;
    const unsigned ori = cost[from] & 1u;
    p[i0] = old[from][ori];
    p[i1] = old[from][ori ^ 1u];
}
#endif

// Cost of all 1024 rows of a color in 16 slots per block (zero-VRAM RowScratch).
__global__ void __launch_bounds__(256)
lap_vert_cost_kernel(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
                     const uint16_t* __restrict__ perm, RowScratch* __restrict__ out, unsigned color) {
    __shared__ uint16_t total[4096];
    const unsigned tid = threadIdx.x, lane = tid & 31u, layer = blockIdx.y;
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const uint8_t* cols = column_dist + (size_t(layer) << 24);
    const uint16_t* p = perm + layer * 4096u;
    unsigned src[4];
    #pragma unroll
    for (unsigned n = 0u; n < 4u; ++n) src[n] = lap_spread(p[lap_row_slot(4u * tid + n, color)]);
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned at = lap_row_slot(slot, color), q = at >> 2, i = at & 3u;
        const LapNear near = lap_near(q, layer == 2u);
        const unsigned after = (i + 1u) & 3u, before = (i + 3u) & 3u;
        LapSum sum = {};
        lap_add(sum, lap_row16(rows, p[4u * q + after], tid), lap_arc(i));
        lap_add(sum, lap_row16(rows, p[4u * q + before], tid), lap_arc(before));
        lap_add(sum, lap_row16(rows, p[4u * near.left + before], tid), kLapRot);
        lap_add(sum, lap_row16(rows, p[4u * near.right + after], tid), kLapRot);
        lap_add(sum, lap_row16(rows, p[4u * near.left + i], tid), kLapId);
        lap_add(sum, lap_row16(rows, p[4u * near.right + i], tid), kLapId);
        if (layer < 3u) {
#if TPOW_DIAG_VERTEX
            lap_add(sum, lap_row16(cols, p[at ^ 2u], tid), TPOW_WIRE4_K16);
#endif
            lap_add(sum, lap_row16(cols, p[4u * near.same + i], tid), kLapKw);
#if TPOW_K_STEP_ORDER
            const unsigned other = near.valid ? near.other : lap_seam(q, layer == 2u, true);
            lap_add(sum, lap_row16(cols, p[4u * other + i], tid), near.valid ? kLapKw : kLapSeam);
            if (!near.valid)
                lap_add(sum, lap_row16(cols, p[4u * lap_seam(q, layer == 2u, false) + i], tid), kLapSeam);
            if constexpr (kLapK16Cross > 0u) {
                const unsigned pi = i ^ 2u;
                if ((q & 1u) != (i >> 1)) {
                    lap_add(sum, lap_row16(cols, p[4u * near.same + pi], tid), kLapK16Cross);
                } else {
                    lap_add(sum, lap_row16(cols, p[4u * other + pi], tid), near.valid ? kLapK16Cross : kLapK16CrossSeam);
                    if (!near.valid)
                        lap_add(sum, lap_row16(cols, p[4u * lap_seam(q, layer == 2u, false) + pi], tid), kLapK16CrossSeam);
                }
            }
#else
            if (near.valid) lap_add(sum, lap_row16(cols, p[4u * near.other + i], tid), kLapKw);
#endif
        }
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b)
            total[(b << 8) | tid] = uint16_t(((b & 1u) ? sum.o[b >> 2] : sum.e[b >> 2]) >> (8u * (b & 2u)));
        __syncthreads();
        unsigned value[4];
        #pragma unroll
        for (unsigned n = 0u; n < 4u; ++n) value[n] = total[src[n]];
        __syncthreads();
        reinterpret_cast<uint2*>(out->cost[layer][slot])[tid] =
            make_uint2(value[0] | (value[1] << 16), value[2] | (value[3] << 16));
        if constexpr (kLapRowCand == 128u) {
            const unsigned qtr = lane >> 3u;
            #pragma unroll
            for (unsigned n = 0u; n < 4u; ++n) {
                unsigned low = (value[n] << 16) | (4u * tid + n);
                low = min(low, __shfl_xor_sync(0xffffffffu, low, 4));
                low = min(low, __shfl_xor_sync(0xffffffffu, low, 2));
                low = min(low, __shfl_xor_sync(0xffffffffu, low, 1));
                if ((lane & 7u) == 0u)
                    out->cand[layer][16u * (tid >> 5) + 4u * n + qtr][slot] = low;
            }
        } else {
            #pragma unroll
            for (unsigned n = 0u; n < 4u; ++n) {
                const unsigned low = __reduce_min_sync(0xffffffffu, (value[n] << 16) | (4u * tid + n));
                if (lane == 0u) out->cand[layer][4u * (tid >> 5) + n][slot] = low;
            }
        }
    }
}

__global__ void __launch_bounds__(1024)
lap_row_solve(const RowScratch* __restrict__ in, uint16_t* __restrict__ perm, unsigned color) {
    constexpr unsigned M = 1024;
    constexpr unsigned kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old[M];
#if TPOW_LAP_JV
    __shared__ int16_t owner_s[M];
    __shared__ int16_t pred[M];
    __shared__ uint8_t in_tree[M];
    __shared__ unsigned long long warp_min[M / 32u];
    __shared__ int s_i0, s_j_best, s_d_best;
#endif
    const unsigned tid = threadIdx.x, layer = blockIdx.y;
    uint16_t* p = perm + layer * 4096u + lap_row_slot(tid, color);
    const uint16_t* cost = in->cost[layer][tid];

    const unsigned stay = cost[tid];
#if TPOW_LAP_ROW_CAND == 32
    unsigned cand[kLapRowCand + 1u];
    #pragma unroll
    for (unsigned k = 0u; k < kLapRowCand; ++k) cand[k] = in->cand[layer][k][tid];
    cand[kLapRowCand] = (stay << 16) | tid;
#else
    const uint32_t* const cand_base = &in->cand[layer][0][tid];
#endif
    old[tid] = p[0];
    price[tid] = 0;
    bid[tid] = 0u;

    int owner = -1;
    unsigned open = unsigned(M);  // free sources
    #pragma unroll 1
    for (unsigned level = 0u; level < kLapLevels; ++level) {
        const int eps = 256 >> (2u * level);
        const unsigned enough = level + 1u < kLapLevels ? unsigned(M) / 64u : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < kLapIterations; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff;
                unsigned want = 0u;
#if TPOW_LAP_ROW_CAND == 128
                int f = 0x7fffffff, s = 0x7fffffff;
                unsigned w = 0u;
                #pragma unroll 4
                for (unsigned k = 0u; k < kLapRowCand / 2u; ++k) {
                    const unsigned a = cand_base[size_t(k) * 1024u];
                    const unsigned b = cand_base[size_t(k + kLapRowCand / 2u) * 1024u];
                    const unsigned x = a & 65535u, y = b & 65535u;
                    const int u = x == tid ? 0x7fffffff : int(a >> 16) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 16) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
#elif TPOW_W16_LAP2
                static_assert(kLapRowCand == 32u);
                int f = 0x7fffffff, s = 0x7fffffff;
                unsigned w = 0u;
                #pragma unroll
                for (unsigned k = 0u; k < 16u; ++k) {
                    const unsigned a = cand[k], b = cand[k + 16u];
                    const unsigned x = a & 65535u, y = b & 65535u;
                    const int u = x == tid ? 0x7fffffff : int(a >> 16) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 16) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
#else
                #pragma unroll
                for (unsigned k = 0u; k <= kLapRowCand; ++k) {
                    const unsigned to = cand[k] & 65535u;
                    // The present source can also be a bucket minimum. Count it once.
                    if (k < kLapRowCand && to == tid) continue;
                    const int v = int(cand[k] >> 16) + price[to];
                    second = min(second, max(first, v));
                    if (v < first) { first = v; want = to; }
                }
#endif
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & 1023u);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    // Successor in the high half, smallest slot seen in the low half.
    unsigned* walk = bid;
    if (open != 0u) {
#if TPOW_LAP_JV
        int* dist = reinterpret_cast<int*>(bid);
        owner_s[tid] = int16_t(owner);
        __syncthreads();
        #pragma unroll 1
        while (open != 0u) {
            if (tid == 0u) s_i0 = int(M);
            __syncthreads();
            if (source[tid] < 0) atomicMin(&s_i0, int(tid));
            __syncthreads();
            const unsigned i0 = unsigned(s_i0);
            dist[tid] = int(in->cost[layer][i0][tid]) + price[tid];
            pred[tid] = int16_t(i0);
            in_tree[tid] = 0u;
            __syncthreads();
            #pragma unroll 1
            for (unsigned step = 0u; step < M; ++step) {
                unsigned long long my_pair = (!in_tree[tid])
                    ? ((static_cast<unsigned long long>(static_cast<uint32_t>(dist[tid]) ^ 0x80000000u) << 16) | tid)
                    : 0xffffffffffffffffull;
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const unsigned long long o = __shfl_xor_sync(0xffffffffu, my_pair, off);
                    if (o < my_pair) my_pair = o;
                }
                if ((tid & 31u) == 0u) warp_min[tid >> 5] = my_pair;
                __syncthreads();
                if (tid < 32u) {
                    unsigned long long v = warp_min[tid];
                    #pragma unroll
                    for (int off = 16; off > 0; off >>= 1) {
                        const unsigned long long o = __shfl_xor_sync(0xffffffffu, v, off);
                        if (o < v) v = o;
                    }
                    if (tid == 0u) {
                        s_j_best = int(v & 0xffffu);
                        s_d_best = int(static_cast<uint32_t>(v >> 16) ^ 0x80000000u);
                    }
                }
                __syncthreads();
                const unsigned best_j = unsigned(s_j_best);
                const int best_d = s_d_best;
                const int i_cur = owner_s[best_j];
                if (i_cur < 0) break;
                if (tid == 0u) in_tree[best_j] = 1u;
                const int base_c = int(in->cost[layer][i_cur][best_j]) + price[best_j];
                __syncthreads();
                if (!in_tree[tid]) {
                    const int nd = best_d + (int(in->cost[layer][i_cur][tid]) + price[tid]) - base_c;
                    if (nd < dist[tid]) { dist[tid] = nd; pred[tid] = int16_t(i_cur); }
                }
                __syncthreads();
            }
            const unsigned j_end = unsigned(s_j_best);
            const int d_end = s_d_best;
            if (in_tree[tid]) price[tid] += d_end - dist[tid];
            if (tid == 0u) {
                unsigned j = j_end;
                while (true) {
                    const unsigned ip = unsigned(pred[j]);
                    const int pj = source[ip];
                    owner_s[j] = int16_t(ip);
                    source[ip] = int16_t(j);
                    if (ip == i0) break;
                    j = unsigned(pj);
                }
            }
            --open;
            __syncthreads();
        }
#else
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 10u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
#endif
    }
    unsigned from = unsigned(source[tid]);
    const int change = int(cost[from]) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 10u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;
    if (from != tid) p[0] = old[from];
}

inline void launch_lap_vcycle(const uint8_t* dist, const uint8_t* column_dist, LapScratch* s, uint16_t* perm,
                              cudaStream_t st) {
    constexpr unsigned s_qv = TPOW_LAP_QUAD_SWEEPS > TPOW_LAP_VERT_SWEEPS ? TPOW_LAP_QUAD_SWEEPS : TPOW_LAP_VERT_SWEEPS;
    constexpr unsigned sweeps = s_qv > TPOW_LAP_PAIR_SWEEPS ? s_qv : TPOW_LAP_PAIR_SWEEPS;
#if TPOW_LAP_VERT_SWEEPS > 0
    // Alias LapScratch and RowScratch as a union in S.layers[2].w (never live concurrently on stream st).
    auto* rows = reinterpret_cast<RowScratch*>(s);
#endif
    for (unsigned sweep = 0u; sweep < sweeps; ++sweep) {
        for (unsigned color = 0u; sweep < unsigned(TPOW_LAP_QUAD_SWEEPS) && color < 2u; ++color) {
            lap_quad_cost_kernel<<<dim3(32, 4), 256, 0, st>>>(dist, column_dist, perm, s, color);
            lap_auction_solve_kernel<<<dim3(1, 4), 512, 0, st>>>(s, perm, color);
        }
#if TPOW_LAP_PAIR_SWEEPS > 0
        if (sweep < unsigned(TPOW_LAP_PAIR_SWEEPS)) {
            constexpr unsigned kPairLanes[3][2] = {{0u, 1u}, {1u, 2u}, {0u, 2u}};
            for (unsigned pm = 0u; pm < unsigned(TPOW_LAP_PAIR_MODES); ++pm) {
                const unsigned i0 = kPairLanes[pm][0], i1 = kPairLanes[pm][1];
                for (unsigned color = 0u; color < 2u; ++color) {
                    lap_pair_cost_kernel<<<dim3(32, 4), 256, 0, st>>>(dist, column_dist, perm, s, color, i0, i1);
                    lap_pair_solve_kernel<<<dim3(1, 4), 512, 0, st>>>(s, perm, color, i0, i1);
                }
            }
        }
#endif
#if TPOW_LAP_VERT_SWEEPS > 0
        for (unsigned color = 0u; sweep < unsigned(TPOW_LAP_VERT_SWEEPS) && color < 4u; ++color) {
            lap_vert_cost_kernel<<<dim3(64, 4), 256, 0, st>>>(dist, column_dist, perm, rows, color);
            lap_row_solve<<<dim3(1, 4), 1024, 0, st>>>(rows, perm, color);
        }
#endif
    }
}
#else
// Cost of all 512 quads of a color in 16 slots per block. The distance tables are symmetric, so the rows of the
// neighbors give the link cost of every source in one pass.
__global__ void __launch_bounds__(256)
lap_quad_cost_kernel(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
                     const uint16_t* __restrict__ perm, LapScratch out, unsigned color) {
    __shared__ uint2 link[4096];  // four u16, one per target lane
    const unsigned tid = threadIdx.x, lane = tid & 31u, layer = blockIdx.y;
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const uint8_t* cols = column_dist + (size_t(layer) << 24);
    const uint16_t* p = perm + layer * 4096u;
    uint16_t src[2][4];
    unsigned arc[2][4], floor_cost[2] = {~0u, ~0u};
    #pragma unroll
    for (unsigned n = 0u; n < 2u; ++n) {
        const unsigned q = lap_quad_slot(2u * tid + n, color);
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) src[n][j] = p[4u * q + j];
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) arc[n][j] = rows[size_t(src[n][j]) * 4096u + src[n][(j + 1u) & 3u]];
        #pragma unroll
        for (unsigned r = 0u; r < 8u; ++r) {
            unsigned c = 0u;
            #pragma unroll
            for (unsigned i = 0u; i < 4u; ++i) {
                const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
                c += lap_arc(i) * arc[n][(j + ((r & 4u) ? 3u : 0u)) & 3u];
            }
            floor_cost[n] = min(floor_cost[n], c);
        }
    }
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned at = lap_quad_slot(slot, color);
        const LapNear near = lap_near(at, layer == 2u);
        LapSum sum[4] = {};
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) {
            const uint4 l = lap_row16(rows, p[4u * near.left + j], tid);
            const uint4 r = lap_row16(rows, p[4u * near.right + j], tid);
            lap_add(sum[(j + 1u) & 3u], l, kLapRot);
            lap_add(sum[j], l, kLapId);
            lap_add(sum[(j + 3u) & 3u], r, kLapRot);
            lap_add(sum[j], r, kLapId);
        }
        if (layer < 3u) {
#if TPOW_K_STEP_ORDER
            const unsigned other = near.valid ? near.other : lap_seam(at, layer == 2u, true);
            const unsigned kw_other = near.valid ? kLapKw : kLapSeam;
            const unsigned kc_other = near.valid ? kLapK16Cross : kLapK16CrossSeam;
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) {
                const uint4 s_row = lap_row16(cols, p[4u * near.same + j], tid);
                const uint4 o_row = lap_row16(cols, p[4u * other + j], tid);
                lap_add(sum[j], s_row, kLapKw);
                lap_add(sum[j], o_row, kw_other);
                if constexpr (kLapK16Cross > 0u) {
                    if ((at & 1u) == (j >> 1)) lap_add(sum[j ^ 2u], s_row, kLapK16Cross);
                    else                       lap_add(sum[j ^ 2u], o_row, kc_other);
                }
            }
            if (!near.valid) {
                const unsigned down = lap_seam(at, layer == 2u, false);
                #pragma unroll
                for (unsigned j = 0u; j < 4u; ++j) {
                    const uint4 d_row = lap_row16(cols, p[4u * down + j], tid);
                    lap_add(sum[j], d_row, kLapSeam);
                    if constexpr (kLapK16Cross > 0u) {
                        if ((at & 1u) != (j >> 1)) lap_add(sum[j ^ 2u], d_row, kLapK16CrossSeam);
                    }
                }
            }
#else
            const unsigned kw_other = near.valid ? kLapKw : 0u;
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) {
                lap_add(sum[j], lap_row16(cols, p[4u * near.same + j], tid), kLapKw);
                if (near.valid) lap_add(sum[j], lap_row16(cols, p[4u * near.other + j], tid), kw_other);
            }
#endif
        }
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b) {
            const unsigned w = b >> 2, sel = (b & 2u) ? 0x7632u : 0x5410u;
            link[(b << 8) | tid] = (b & 1u)
                ? make_uint2(__byte_perm(sum[0].o[w], sum[1].o[w], sel), __byte_perm(sum[2].o[w], sum[3].o[w], sel))
                : make_uint2(__byte_perm(sum[0].e[w], sum[1].e[w], sel), __byte_perm(sum[2].e[w], sum[3].e[w], sel));
        }
        __syncthreads();
        unsigned value[2], turn[2];
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            unsigned part[4][4];
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) {
                const uint2 v = link[lap_spread(src[n][j])];
                part[0][j] = v.x & 65535u; part[1][j] = v.x >> 16;
                part[2][j] = v.y & 65535u; part[3][j] = v.y >> 16;
            }
            unsigned best = ~0u;
            #pragma unroll
            for (unsigned r = 0u; r < 8u; ++r) {
                unsigned c = 0u;
                #pragma unroll
                for (unsigned i = 0u; i < 4u; ++i) {
                    const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
                    c += lap_arc(i) * arc[n][(j + ((r & 4u) ? 3u : 0u)) & 3u] + part[i][j];
                }
                best = min(best, (c << 3) | r);
            }
            value[n] = (best >> 3u) - floor_cost[n];
            turn[n] = best & 7u;
        }
        __syncthreads();
        reinterpret_cast<uint32_t*>(out.cost + (size_t(layer) << 20) + slot * 512u)[tid] = value[0] | (value[1] << 16);
        reinterpret_cast<uint16_t*>(out.rot + (size_t(layer) << 18) + slot * 512u)[tid] = uint16_t(turn[0] | (turn[1] << 8));
        const unsigned half = lane >> 4, mask = half ? 0xffff0000u : 0x0000ffffu;
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            const unsigned low = __reduce_min_sync(mask, (value[n] << 16) | (2u * tid + n));
            if ((lane & 15u) == 0u)
                out.cand[(layer * kLapCand + 4u * (tid >> 5) + 2u * n + half) * 1024u + slot] = low;
        }
    }
}

// Cost of all 1024 rows of a color in 16 slots per block.
__global__ void __launch_bounds__(256)
lap_vert_cost_kernel(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
                     const uint16_t* __restrict__ perm, LapScratch out, unsigned color) {
    __shared__ uint16_t total[4096];
    const unsigned tid = threadIdx.x, lane = tid & 31u, layer = blockIdx.y;
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const uint8_t* cols = column_dist + (size_t(layer) << 24);
    const uint16_t* p = perm + layer * 4096u;
    unsigned src[4];
    #pragma unroll
    for (unsigned n = 0u; n < 4u; ++n) src[n] = lap_spread(p[lap_row_slot(4u * tid + n, color)]);
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned at = lap_row_slot(slot, color), q = at >> 2, i = at & 3u;
        const LapNear near = lap_near(q, layer == 2u);
        const unsigned after = (i + 1u) & 3u, before = (i + 3u) & 3u;
        LapSum sum = {};
        lap_add(sum, lap_row16(rows, p[4u * q + after], tid), lap_arc(i));
        lap_add(sum, lap_row16(rows, p[4u * q + before], tid), lap_arc(before));
        lap_add(sum, lap_row16(rows, p[4u * near.left + before], tid), kLapRot);
        lap_add(sum, lap_row16(rows, p[4u * near.right + after], tid), kLapRot);
        lap_add(sum, lap_row16(rows, p[4u * near.left + i], tid), kLapId);
        lap_add(sum, lap_row16(rows, p[4u * near.right + i], tid), kLapId);
        if (layer < 3u) {
#if TPOW_DIAG_VERTEX
            lap_add(sum, lap_row16(cols, p[at ^ 2u], tid), TPOW_WIRE4_K16);
#endif
            lap_add(sum, lap_row16(cols, p[4u * near.same + i], tid), kLapKw);
#if TPOW_K_STEP_ORDER
            const unsigned other = near.valid ? near.other : lap_seam(q, layer == 2u, true);
            lap_add(sum, lap_row16(cols, p[4u * other + i], tid), near.valid ? kLapKw : kLapSeam);
            if (!near.valid)
                lap_add(sum, lap_row16(cols, p[4u * lap_seam(q, layer == 2u, false) + i], tid), kLapSeam);
            if constexpr (kLapK16Cross > 0u) {
                const unsigned pi = i ^ 2u;
                if ((q & 1u) != (i >> 1)) {
                    lap_add(sum, lap_row16(cols, p[4u * near.same + pi], tid), kLapK16Cross);
                } else {
                    lap_add(sum, lap_row16(cols, p[4u * other + pi], tid), near.valid ? kLapK16Cross : kLapK16CrossSeam);
                    if (!near.valid)
                        lap_add(sum, lap_row16(cols, p[4u * lap_seam(q, layer == 2u, false) + pi], tid), kLapK16CrossSeam);
                }
            }
#else
            if (near.valid) lap_add(sum, lap_row16(cols, p[4u * near.other + i], tid), kLapKw);
#endif
        }
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b)
            total[(b << 8) | tid] = uint16_t(((b & 1u) ? sum.o[b >> 2] : sum.e[b >> 2]) >> (8u * (b & 2u)));
        __syncthreads();
        unsigned value[4];
        #pragma unroll
        for (unsigned n = 0u; n < 4u; ++n) value[n] = total[src[n]];
        __syncthreads();
        reinterpret_cast<uint2*>(out.cost + (size_t(layer) << 20) + slot * 1024u)[tid] =
            make_uint2(value[0] | (value[1] << 16), value[2] | (value[3] << 16));
        #pragma unroll
        for (unsigned n = 0u; n < 4u; ++n) {
            const unsigned low = __reduce_min_sync(0xffffffffu, (value[n] << 16) | (4u * tid + n));
            if (lane == 0u) out.cand[(layer * kLapCand + 4u * (tid >> 5) + n) * 1024u + slot] = low;
        }
    }
}

// Auction for one color of one layer. Thread t owns slot t and source t. A free slot bids on its cheapest candidate and
// the highest raise takes the source. The bids need a slot's 32 bucket minima and its present source, held in
// registers, so no iteration leaves shared memory.
// The result is a permutation at any iteration count: accepted bids form a partial one-to-one map, whose open paths
// start at a free source and end at a free slot, and each path is closed on itself. Then a cycle is kept only
// if it lowers the stored cost, so a pass never makes the order worse beyond the rounding of kLapQuadShift.
template<int M>
__global__ void __launch_bounds__(M)
lap_auction_solve_kernel(LapScratch in, uint16_t* __restrict__ perm, unsigned color) {
    static_assert(M == 512 || M == 1024);
    constexpr bool kQuad = M == 512;
    constexpr unsigned kLanes = kQuad ? 4u : 1u;
    constexpr unsigned kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old[M][kLanes];
#if TPOW_LAP_JV
    __shared__ int16_t owner_s[M];
    __shared__ int16_t pred[M];
    __shared__ uint8_t in_tree[M];
    __shared__ unsigned long long warp_min[M / 32u];
    __shared__ int s_i0, s_j_best, s_d_best;
#endif
    const unsigned tid = threadIdx.x, layer = blockIdx.y;
    uint16_t* p = perm + layer * 4096u + (kQuad ? 4u * lap_quad_slot(tid, color) : lap_row_slot(tid, color));
    const uint16_t* cost = in.cost + (size_t(layer) << 20) + tid * unsigned(M);

    unsigned cand[kLapCand + 1u];
    #pragma unroll
    for (unsigned k = 0u; k < kLapCand; ++k) cand[k] = in.cand[(layer * kLapCand + k) * 1024u + tid];
    const unsigned stay = cost[tid];
    cand[kLapCand] = (stay << 16) | tid;
    #pragma unroll
    for (unsigned j = 0u; j < kLanes; ++j) old[tid][j] = p[j];
    price[tid] = 0;
    bid[tid] = 0u;

    int owner = -1;
    unsigned open = unsigned(M);  // free sources
    #pragma unroll 1
    for (unsigned level = 0u; level < kLapLevels; ++level) {
        const int eps = 256 >> (2u * level);
        const unsigned enough = level + 1u < kLapLevels ? unsigned(M) / 64u : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < kLapIterations; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff;
                unsigned want = 0u;
#if TPOW_W16_LAP2
                static_assert(kLapCand == 32u);
                int f = 0x7fffffff, s = 0x7fffffff;
                unsigned w = 0u;
                #pragma unroll
                for (unsigned k = 0u; k < 16u; ++k) {
                    const unsigned a = cand[k], b = cand[k + 16u];
                    const unsigned x = a & 65535u, y = b & 65535u;
                    const int u = x == tid ? 0x7fffffff : int(a >> 16) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 16) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
#else
                #pragma unroll
                for (unsigned k = 0u; k <= kLapCand; ++k) {
                    const unsigned to = cand[k] & 65535u;
                    // The present source can also be a bucket minimum. Count it once.
                    if (k < kLapCand && to == tid) continue;
                    const int v = int(cand[k] >> 16) + price[to];
                    second = min(second, max(first, v));
                    if (v < first) { first = v; want = to; }
                }
#endif
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & 1023u);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    // Successor in the high half, smallest slot seen in the low half.
    unsigned* walk = bid;
    if (open != 0u) {
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 10u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
    }
    unsigned from = unsigned(source[tid]);
    const int change = int(cost[from]) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 10u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;
    if (from != tid) {
        if constexpr (kQuad) {
            const unsigned r = in.rot[(size_t(layer) << 18) + tid * 512u + from];
            #pragma unroll
            for (unsigned j = 0u; j < 4u; ++j) p[j] = old[from][(r + ((r & 4u) ? (4u - j) : j)) & 3u];
        } else {
            p[0] = old[from][0];
        }
    } else if constexpr (kQuad) {
        // The quad stays. Its best orientation may still differ, and it costs no more than the present one.
        const unsigned r = in.rot[(size_t(layer) << 18) + tid * 512u + tid];
        #pragma unroll
        for (unsigned j = 0u; j < 4u; ++j) p[j] = old[tid][(r + ((r & 4u) ? (4u - j) : j)) & 3u];
    }
}

inline void launch_lap_vcycle(const uint8_t* dist, const uint8_t* column_dist, const LapScratch& s, uint16_t* perm,
                              cudaStream_t st) {
    constexpr unsigned sweeps = TPOW_LAP_QUAD_SWEEPS > TPOW_LAP_VERT_SWEEPS ? TPOW_LAP_QUAD_SWEEPS : TPOW_LAP_VERT_SWEEPS;
    for (unsigned sweep = 0u; sweep < sweeps; ++sweep) {
        for (unsigned color = 0u; sweep < unsigned(TPOW_LAP_QUAD_SWEEPS) && color < 2u; ++color) {
            lap_quad_cost_kernel<<<dim3(32, 4), 256, 0, st>>>(dist, column_dist, perm, s, color);
            lap_auction_solve_kernel<512><<<dim3(1, 4), 512, 0, st>>>(s, perm, color);
        }
        for (unsigned color = 0u; sweep < unsigned(TPOW_LAP_VERT_SWEEPS) && color < 4u; ++color) {
            lap_vert_cost_kernel<<<dim3(64, 4), 256, 0, st>>>(dist, column_dist, perm, s, color);
            lap_auction_solve_kernel<1024><<<dim3(1, 4), 1024, 0, st>>>(s, perm, color);
        }
    }
}
#endif
#endif

#if TPOW_P0_K32_LAP
// =========================================================================
// Pure-K32-Monotonic Global P0 (W1 K-dim) Auction LAP (0.0 ms hidden on S.side,
// zero extra VRAM inside expired S.layers[1].w).
// Preserves 100% of W1 K32 monotonicity via exact transfer<false> intra-group
// (weight 2) + ascending/descending/turn seam (weight 1+1) 2-coloring (Path4
// 512x512, color = panel&1) and 4-coloring (Step4 1024x1024, color = step).
// Followed by p0_k16_pair_match_kernel for zero-K32-loss K16 matching.
// =========================================================================
__host__ __device__ constexpr unsigned p0_kstep_idx(unsigned p, unsigned l, unsigned ds) {
    return w1_kstep_base(p, l) + (((ds & 2u) << 5) | ((ds & 1u) << 2));
}
__host__ __device__ constexpr unsigned p0_pred_dn(unsigned p) {
    return (p & 3u) ? (p - 1u) : ((p >= 4u) ? (p - 1u) : 3u);
}
__host__ __device__ constexpr unsigned p0_pred_up(unsigned p) {
    return (p & 3u) ? (p - 1u) : ((p < 28u) ? (p + 7u) : 31u);
}
__host__ __device__ constexpr unsigned p0_succ_up(unsigned p) {
    return ((p & 3u) != 3u) ? (p + 1u) : ((p < 31u) ? (p + 1u) : 28u);
}
__host__ __device__ constexpr unsigned p0_succ_dn(unsigned p) {
    return ((p & 3u) != 3u) ? (p + 1u) : ((p >= 7u) ? (p - 7u) : 0u);
}
constexpr bool p0_k32_edges_valid() {
    bool seen[4096]{};
    for (unsigned p = 0u; p < 32u; ++p) {
        const unsigned c = p & 1u;
        const unsigned pd = p0_pred_dn(p), pu = p0_pred_up(p);
        const unsigned su = p0_succ_up(p), sd = p0_succ_dn(p);
        if ((pd & 1u) == c || (pu & 1u) == c || (su & 1u) == c || (sd & 1u) == c) return false;
        if (pd >= 32u || pu >= 32u || su >= 32u || sd >= 32u) return false;
        // Every directed edge u->v has identical multiplicity in out(u) and in(v).
        unsigned out_cnt[32]{};
        out_cnt[su]++; out_cnt[sd]++;
        for (unsigned q = 0u; q < 32u; ++q) {
            unsigned in_cnt = (p0_pred_dn(q) == p ? 1u : 0u) + (p0_pred_up(q) == p ? 1u : 0u);
            if (in_cnt != out_cnt[q]) return false;
        }
        for (unsigned l = 0u; l < 32u; ++l) {
            for (unsigned ds = 0u; ds < 4u; ++ds) {
                const unsigned idx = p0_kstep_idx(p, l, ds);
                if (idx >= 4096u || seen[idx]) return false;
                seen[idx] = true;
            }
        }
    }
    return true;
}
static_assert(p0_k32_edges_valid());

struct P0PathScratch {
    uint16_t cost[512][512];  // (in_cost + out_cost) << 1 | rev (max 2041)
    uint32_t cand[64][512];   // ((in_cost + out_cost) << 9) | source
};
struct P0VertScratch {
    uint16_t cost[1024][1024]; // exact 4-edge K32 cost (max 1020)
    uint32_t cand[32][1024];   // (cost << 16) | source
};
static_assert(sizeof(P0PathScratch) <= (16u << 20));
static_assert(sizeof(P0VertScratch) <= (16u << 20));

__device__ __forceinline__ unsigned p0_spread(unsigned v) { return ((v & 15u) << 8) | (v >> 4); }
__device__ __forceinline__ uint4 p0_row16(const uint8_t* table, unsigned row, unsigned tid) {
    return reinterpret_cast<const uint4*>(table + size_t(row) * 4096u)[tid];
}

__global__ void __launch_bounds__(256)
p0_k32_path_cost_kernel(const uint8_t* __restrict__ dgrp, const uint16_t* __restrict__ perm_w0,
                        P0PathScratch* __restrict__ out, unsigned color) {
    __shared__ uint32_t in_out[4096]; // lo16 = in_cost(v), hi16 = out_cost(v)
    const unsigned tid = threadIdx.x, lane = tid & 31u;
    unsigned sp0[2], sp3[2];
    #pragma unroll
    for (unsigned n = 0u; n < 2u; ++n) {
        const unsigned s = 2u * tid + n;
        const unsigned ps = ((s >> 5) << 1) | color, ls = s & 31u;
        sp0[n] = p0_spread(perm_w0[p0_kstep_idx(ps, ls, 0u)]);
        sp3[n] = p0_spread(perm_w0[p0_kstep_idx(ps, ls, 3u)]);
    }
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned p = ((slot >> 5) << 1) | color, l = slot & 31u;
        const unsigned vin0  = perm_w0[p0_kstep_idx(p0_pred_dn(p), l, 3u)];
        const unsigned vin1  = perm_w0[p0_kstep_idx(p0_pred_up(p), l, 3u)];
        const unsigned vout0 = perm_w0[p0_kstep_idx(p0_succ_up(p), l, 0u)];
        const unsigned vout1 = perm_w0[p0_kstep_idx(p0_succ_dn(p), l, 0u)];
        unsigned ie[4] = {}, io[4] = {}, oe[4] = {}, oo[4] = {};
        auto acc_row = [&](unsigned row, unsigned (&e)[4], unsigned (&o)[4]) {
            const uint4 v = p0_row16(dgrp, row, tid);
            const unsigned x[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll
            for (int i = 0; i < 4; ++i) {
                e[i] += x[i] & 0x00ff00ffu;
                o[i] += (x[i] >> 8) & 0x00ff00ffu;
            }
        };
        acc_row(vin0, ie, io);
        acc_row(vin1, ie, io);
        acc_row(vout0, oe, oo);
        acc_row(vout1, oe, oo);
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b) {
            const unsigned w = b >> 2, sel = (b & 2u) ? 0x7632u : 0x5410u;
            in_out[(b << 8) | tid] = (b & 1u)
                ? __byte_perm(io[w], oo[w], sel)
                : __byte_perm(ie[w], oe[w], sel);
        }
        __syncthreads();
        unsigned val[2];
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            const uint32_t e0 = in_out[sp0[n]], e3 = in_out[sp3[n]];
            const unsigned cf = (e0 & 65535u) + (e3 >> 16);
            const unsigned cr = (e3 & 65535u) + (e0 >> 16);
            val[n] = min((cf << 1) | 0u, (cr << 1) | 1u);
        }
        __syncthreads();
        reinterpret_cast<uint32_t*>(out->cost[slot])[tid] = val[0] | (val[1] << 16);
        const unsigned qtr = lane >> 3;
        #pragma unroll
        for (unsigned n = 0u; n < 2u; ++n) {
            unsigned low = ((val[n] >> 1u) << 9u) | (2u * tid + n);
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 4));
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 2));
            low = min(low, __shfl_xor_sync(0xffffffffu, low, 1));
            if ((lane & 7u) == 0u) out->cand[8u * (tid >> 5) + 4u * n + qtr][slot] = low;
        }
    }
}

__global__ void __launch_bounds__(512)
p0_k32_path_solve_kernel(const P0PathScratch* __restrict__ in, uint16_t* __restrict__ perm_w0, unsigned color) {
    constexpr unsigned M = 512u, kMask = 511u, kCand = 64u, kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old[M][4];
    const unsigned tid = threadIdx.x;
    const unsigned p = ((tid >> 5) << 1) | color, l = tid & 31u;
    const uint16_t* cost = in->cost[tid];
    unsigned cand[kCand + 1u];
    #pragma unroll
    for (unsigned k = 0u; k < kCand; ++k) cand[k] = in->cand[k][tid];
    const unsigned stay = cost[tid] >> 1u;
    cand[kCand] = (stay << 9u) | tid;
    #pragma unroll
    for (unsigned ds = 0u; ds < 4u; ++ds) old[tid][ds] = perm_w0[p0_kstep_idx(p, l, ds)];
    price[tid] = 0;
    bid[tid] = 0u;

    int owner = -1;
    unsigned open = M;
    #pragma unroll 1
    for (unsigned level = 0u; level < 4u; ++level) {
        const int eps = 64 >> (2u * level); // 64, 16, 4, 1 (matched to 0..1020 exact K32 cost scale)
        const unsigned enough = level < 3u ? (M / 64u) : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < 40u; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff, f = 0x7fffffff, s = 0x7fffffff;
                unsigned want = 0u, w = 0u;
                #pragma unroll
                for (unsigned k = 0u; k < 32u; ++k) {
                    const unsigned a = cand[k], b = cand[k + 32u];
                    const unsigned x = a & kMask, y = b & kMask;
                    const int u = x == tid ? 0x7fffffff : int(a >> 9) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 9) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & 1023u);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    unsigned* walk = bid;
    if (open != 0u) {
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 9u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
    }
    unsigned from = unsigned(source[tid]);
    const int change = int(cost[from] >> 1u) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 9u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;
    const bool rev = (cost[from] & 1u) != 0u;
    #pragma unroll
    for (unsigned ds = 0u; ds < 4u; ++ds) {
        perm_w0[p0_kstep_idx(p, l, ds)] = old[from][rev ? (3u - ds) : ds];
    }
}

#if TPOW_P0_K32_LAP == 1 || TPOW_P0_K32_LAP == 3
__global__ void __launch_bounds__(256)
p0_k32_vert_cost_kernel(const uint8_t* __restrict__ dgrp, const uint16_t* __restrict__ perm_w0,
                        P0VertScratch* __restrict__ out, unsigned ds) {
    __shared__ uint16_t total[4096];
    const unsigned tid = threadIdx.x, lane = tid & 31u;
    unsigned src[4];
    #pragma unroll
    for (unsigned n = 0u; n < 4u; ++n) {
        const unsigned s = 4u * tid + n;
        src[n] = p0_spread(perm_w0[p0_kstep_idx(s >> 5, s & 31u, ds)]);
    }
    #pragma unroll 1
    for (unsigned k = 0u; k < 16u; ++k) {
        const unsigned slot = blockIdx.x * 16u + k;
        const unsigned p = slot >> 5, l = slot & 31u;
        unsigned se[4] = {}, so[4] = {};
        auto acc_w = [&](unsigned row, unsigned w) {
            const uint4 v = p0_row16(dgrp, row, tid);
            const unsigned x[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll
            for (int i = 0; i < 4; ++i) {
                se[i] += w * (x[i] & 0x00ff00ffu);
                so[i] += w * ((x[i] >> 8) & 0x00ff00ffu);
            }
        };
        if (ds == 0u) {
            acc_w(perm_w0[p0_kstep_idx(p0_pred_dn(p), l, 3u)], 1u);
            acc_w(perm_w0[p0_kstep_idx(p0_pred_up(p), l, 3u)], 1u);
            acc_w(perm_w0[p0_kstep_idx(p, l, 1u)], 2u);
        } else if (ds == 3u) {
            acc_w(perm_w0[p0_kstep_idx(p, l, 2u)], 2u);
            acc_w(perm_w0[p0_kstep_idx(p0_succ_up(p), l, 0u)], 1u);
            acc_w(perm_w0[p0_kstep_idx(p0_succ_dn(p), l, 0u)], 1u);
        } else {
            acc_w(perm_w0[p0_kstep_idx(p, l, ds - 1u)], 2u);
            acc_w(perm_w0[p0_kstep_idx(p, l, ds + 1u)], 2u);
        }
        #pragma unroll
        for (unsigned b = 0u; b < 16u; ++b)
            total[(b << 8) | tid] = uint16_t(((b & 1u) ? so[b >> 2] : se[b >> 2]) >> (8u * (b & 2u)));
        __syncthreads();
        unsigned val[4];
        #pragma unroll
        for (unsigned n = 0u; n < 4u; ++n) val[n] = total[src[n]];
        __syncthreads();
        reinterpret_cast<uint2*>(out->cost[slot])[tid] =
            make_uint2(val[0] | (val[1] << 16), val[2] | (val[3] << 16));
        #pragma unroll
        for (unsigned n = 0u; n < 4u; ++n) {
            const unsigned low = __reduce_min_sync(0xffffffffu, (val[n] << 16) | (4u * tid + n));
            if (lane == 0u) out->cand[4u * (tid >> 5) + n][slot] = low;
        }
    }
}

__global__ void __launch_bounds__(1024)
p0_k32_vert_solve_kernel(const P0VertScratch* __restrict__ in, uint16_t* __restrict__ perm_w0, unsigned ds) {
    constexpr unsigned M = 1024u, kCand = 32u, kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old[M];
    const unsigned tid = threadIdx.x;
    const unsigned idx = p0_kstep_idx(tid >> 5, tid & 31u, ds);
    const uint16_t* cost = in->cost[tid];
    unsigned cand[kCand + 1u];
    #pragma unroll
    for (unsigned k = 0u; k < kCand; ++k) cand[k] = in->cand[k][tid];
    const unsigned stay = cost[tid];
    cand[kCand] = (stay << 16) | tid;
    old[tid] = perm_w0[idx];
    price[tid] = 0;
    bid[tid] = 0u;

    int owner = -1;
    unsigned open = M;
    #pragma unroll 1
    for (unsigned level = 0u; level < 4u; ++level) {
        const int eps = 64 >> (2u * level); // 64, 16, 4, 1
        const unsigned enough = level < 3u ? (M / 64u) : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < 40u; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff, f = 0x7fffffff, s = 0x7fffffff;
                unsigned want = 0u, w = 0u;
                #pragma unroll
                for (unsigned k = 0u; k < 16u; ++k) {
                    const unsigned a = cand[k], b = cand[k + 16u];
                    const unsigned x = a & 65535u, y = b & 65535u;
                    const int u = x == tid ? 0x7fffffff : int(a >> 16) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 16) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & 1023u);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    unsigned* walk = bid;
    if (open != 0u) {
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 10u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
    }
    unsigned from = unsigned(source[tid]);
    const int change = int(cost[from]) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 10u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;
    if (from != tid) perm_w0[idx] = old[from];
}
#endif

inline void launch_p0_k32_lap(const uint8_t* dgrp, void* scratch16m, uint16_t* perm_w0, cudaStream_t st) {
#if TPOW_P0_K32_LAP == 1 || TPOW_P0_K32_LAP == 2
    auto* ps = reinterpret_cast<P0PathScratch*>(scratch16m);
    for (unsigned sw = 0u; sw < unsigned(TPOW_P0_K32_PATH_SWEEPS); ++sw) {
        for (unsigned color = 0u; color < 2u; ++color) {
            p0_k32_path_cost_kernel<<<32, 256, 0, st>>>(dgrp, perm_w0, ps, color);
            p0_k32_path_solve_kernel<<<1, 512, 0, st>>>(ps, perm_w0, color);
        }
    }
#endif
#if TPOW_P0_K32_LAP == 1 || TPOW_P0_K32_LAP == 3
    auto* vs = reinterpret_cast<P0VertScratch*>(scratch16m);
    for (unsigned sw = 0u; sw < unsigned(TPOW_P0_K32_VERT_SWEEPS); ++sw) {
        for (unsigned ds = 0u; ds < 4u; ++ds) {
            p0_k32_vert_cost_kernel<<<64, 256, 0, st>>>(dgrp, perm_w0, vs, ds);
            p0_k32_vert_solve_kernel<<<1, 1024, 0, st>>>(vs, perm_w0, ds);
        }
    }
#endif
}
#endif

#if TPOW_PRECHAIN_PAIR_LAP
// =========================================================================
// Astra Round 5 Candidate 2: Pre-Chain Joint (Row + K16 Col) Pair Recombination
// Splits each D4-oriented quartet (a,b,c,d) into A_i=(a,b) and B_j=(c,d),
// scores exact C_row(W01=35,W12=31,W23=34,W30=24) + 16*(C_col(a,c)+C_col(b,d))
// over both B orientations, runs 1024x1024 auction+cycle-guard LAP for P1..P3
// (leaving P4 untouched), and rebuilds D4 Phase 3b state before launch_par32_part<2>.
// =========================================================================
struct PrechainPairScratch {
    uint32_t cost[3][1024][1024]; // (exact_C << 1) | flip_B (max C = 39,780)
    uint32_t cand[3][32][1024];   // (exact_C << 10) | src_j (32 candidates/row)
};
static_assert(sizeof(PrechainPairScratch) <= (16u << 20));

__global__ void __launch_bounds__(256)
prechain_pair_cost_kernel(const uint8_t* __restrict__ dist_row,
                          const uint8_t* __restrict__ dist_col,
                          const Workspace* __restrict__ ws,
                          PrechainPairScratch* __restrict__ out) {
    const unsigned grp = blockIdx.y; // 0..2 (P1..P3)
    const unsigned i = blockIdx.x;   // 0..1023 (A_i)
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u;
    const unsigned warp = tid >> 5;

    const uint8_t* drow = dist_row + (size_t(grp) << 24);
    const uint8_t* dcol = dist_col + (size_t(grp) << 24);
    const uint16_t* qv = ws->q_verts + size_t(grp) * 4096u;

    const unsigned a = qv[i * 4u + 0u];
    const unsigned b = qv[i * 4u + 1u];
    const unsigned m = unsigned(__ldg(drow + size_t(a) * 4096u + b));
    const uint8_t* ra = drow + size_t(a) * 4096u;
    const uint8_t* rb = drow + size_t(b) * 4096u;
    const uint8_t* ca = dcol + size_t(a) * 4096u;
    const uint8_t* cb = dcol + size_t(b) * 4096u;

    auto H = [](unsigned x, unsigned y) -> unsigned { return 34u * (x + y) + min(x, y); };
    auto L = [](unsigned x, unsigned y) -> unsigned { return 24u * (x + y) + 7u * min(x, y); };

    #pragma unroll 1
    for (unsigned k = 0u; k < 4u; ++k) {
        const unsigned j = k * 256u + tid;
        const unsigned c = qv[j * 4u + 2u];
        const unsigned d = qv[j * 4u + 3u];
        const unsigned n = unsigned(__ldg(drow + size_t(c) * 4096u + d));

        const unsigned h_mn = H(m, n), l_mn = L(m, n);
        const unsigned rbc = unsigned(__ldg(rb + c));
        const unsigned rda = unsigned(__ldg(ra + d));
        const unsigned rbd = unsigned(__ldg(rb + d));
        const unsigned rca = unsigned(__ldg(ra + c));
        const unsigned cac = unsigned(__ldg(ca + c));
        const unsigned cbd = unsigned(__ldg(cb + d));
        const unsigned cad = unsigned(__ldg(ca + d));
        const unsigned cbc = unsigned(__ldg(cb + c));

        const unsigned crow_f = min(h_mn + L(rbc, rda), l_mn + H(rbc, rda));
        const unsigned crow_r = min(h_mn + L(rbd, rca), l_mn + H(rbd, rca));
        const unsigned cf = crow_f + 16u * (cac + cbd);
        const unsigned cr = crow_r + 16u * (cad + cbc);
#ifndef TPOW_PRECHAIN_CENTER
#define TPOW_PRECHAIN_CENTER 34u
#endif
        const uint32_t packed = min((cf << 1u) | 0u, (cr << 1u) | 1u)
                              + 2u * unsigned(TPOW_PRECHAIN_CENTER) * (255u - n);
        out->cost[grp][i][j] = packed;

        uint32_t key = ((packed >> 1u) << 10u) | j;
#if __CUDA_ARCH__ >= 800
        key = __reduce_min_sync(0xffffffffu, key);
#else
        key = min(key, __shfl_xor_sync(0xffffffffu, key, 16));
        key = min(key, __shfl_xor_sync(0xffffffffu, key, 8));
        key = min(key, __shfl_xor_sync(0xffffffffu, key, 4));
        key = min(key, __shfl_xor_sync(0xffffffffu, key, 2));
        key = min(key, __shfl_xor_sync(0xffffffffu, key, 1));
#endif
        if (lane == 0u) out->cand[grp][k * 8u + warp][i] = key;
    }
}

__global__ void __launch_bounds__(1024)
prechain_pair_assign_kernel(const PrechainPairScratch* __restrict__ in,
                            Workspace* __restrict__ ws) {
    constexpr unsigned M = 1024u, kMask = 1023u, kRaiseMax = (1u << 21) - 1u;
    __shared__ int price[M];
    __shared__ unsigned bid[M];
    __shared__ int16_t source[M];
    __shared__ uint16_t old_c[M];
    __shared__ uint16_t old_d[M];

    const unsigned grp = blockIdx.x; // 0..2
    const unsigned tid = threadIdx.x;
    uint16_t* qv = ws->q_verts + size_t(grp) * 4096u;
    const uint16_t my_a = qv[tid * 4u + 0u];
    const uint16_t my_b = qv[tid * 4u + 1u];
    old_c[tid] = qv[tid * 4u + 2u];
    old_d[tid] = qv[tid * 4u + 3u];

    const uint32_t* cost = in->cost[grp][tid];
    uint32_t cand[32];
    #pragma unroll
    for (unsigned k = 0u; k < 32u; ++k) cand[k] = in->cand[grp][k][tid];
    const uint32_t stay = cost[tid] >> 1u;

    price[tid] = 0;
    bid[tid] = 0u;
    int owner = -1;
    unsigned open = M;

    #pragma unroll 1
    for (unsigned level = 0u; level < 5u; ++level) {
        const int eps = max(1, 256 >> (2u * level)); // 256, 64, 16, 4, 1
        const unsigned enough = level < 4u ? (M / 64u) : 0u;
        source[tid] = -1;
        owner = -1;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it = 0u; it < 40u; ++it) {
            if (source[tid] < 0) {
                int first = 0x7fffffff, second = 0x7fffffff, f = 0x7fffffff, s = 0x7fffffff;
                unsigned want = 0u, w = 0u;
                #pragma unroll
                for (unsigned k = 0u; k < 16u; ++k) {
                    const uint32_t a = cand[k], b = cand[k + 16u];
                    const unsigned x = a & kMask, y = b & kMask;
                    const int u = x == tid ? 0x7fffffff : int(a >> 10) + price[x];
                    const int v = y == tid ? 0x7fffffff : int(b >> 10) + price[y];
                    second = min(second, max(first, u));
                    s = min(s, max(f, v));
                    if (u < first) { first = u; want = x; }
                    if (v < f) { f = v; w = y; }
                }
                second = min(min(second, s), max(first, f));
                if (f < first) { first = f; want = w; }
                const int v = int(stay) + price[tid];
                second = min(second, max(first, v));
                if (v < first) { first = v; want = tid; }
                const unsigned raise = min(unsigned(second - first) + unsigned(eps), kRaiseMax);
                atomicMax(&bid[want], (raise << 10) | tid);
            }
            __syncthreads();
            const unsigned top = bid[tid];
            if (top != 0u) {
                if (owner >= 0) source[owner] = -1;
                owner = int(top & kMask);
                source[owner] = int16_t(tid);
                price[tid] += int(top >> 10);
                bid[tid] = 0u;
            }
            open = unsigned(__syncthreads_count(owner < 0));
            if (open <= enough) break;
        }
    }

    unsigned* walk = bid;
    if (open != 0u) {
        const int to = source[tid];
        walk[tid] = to < 0 ? tid : unsigned(to);
        __syncthreads();
        #pragma unroll 1
        for (unsigned step = 0u; step < 10u; ++step) {
            const unsigned next = walk[walk[tid]];
            __syncthreads();
            walk[tid] = next;
            __syncthreads();
        }
        if (owner < 0) source[walk[tid]] = int16_t(tid);
        __syncthreads();
    }

    unsigned from = unsigned(source[tid]);
    const uint32_t packed = cost[from];
    const int change = int(packed >> 1u) - int(stay);
    int* gain = price;
    gain[tid] = 0;
    walk[tid] = (from << 16) | min(from, tid);
    __syncthreads();
    #pragma unroll 1
    for (unsigned step = 0u; step < 10u; ++step) {
        const unsigned here = walk[tid], next = walk[here >> 16];
        __syncthreads();
        walk[tid] = (next & 0xffff0000u) | min(here & 65535u, next & 65535u);
        __syncthreads();
    }
    const unsigned leader = walk[tid] & 65535u;
    atomicAdd(&gain[leader], change);
    __syncthreads();
    if (gain[leader] >= 0) from = tid;

    const unsigned flip = (from == tid && gain[leader] >= 0) ? 0u : (cost[from] & 1u);
    const uint16_t nc = flip ? old_d[from] : old_c[from];
    const uint16_t nd = flip ? old_c[from] : old_d[from];
    qv[tid * 4u + 0u] = my_a;
    qv[tid * 4u + 1u] = my_b;
    qv[tid * 4u + 2u] = nc;
    qv[tid * 4u + 3u] = nd;
}

template<int W01, int W12, int W23, int W30, int WR1, int WID>
__global__ void __launch_bounds__(256)
prechain_rebuild_d4_kernel(const uint8_t* __restrict__ dist_row,
                           Workspace* __restrict__ ws,
                           uint16_t* __restrict__ perm) {
    const int tid = int(threadIdx.x);
    if (tid >= 32) return;
    const int grp = int(blockIdx.y); // 0..2 (P1..P3)
    const int c = int(blockIdx.x);   // 0..31
    const int g0 = grp * 4096;
    const int gq0 = grp * 1024;
    const int q = c * 32 + tid;
    const int gq = gq0 + q;
    const uint8_t* dgrp = dist_row + (size_t(grp) << 24);
    uint16_t* pgrp = ws->pot + size_t(g0);

    const uint16_t* qsrc = ws->q_verts + size_t(gq) * 4u;
    const uint16_t a0 = qsrc[0];
    const uint16_t a1 = qsrc[1];
    const uint16_t a2 = qsrc[2];
    const uint16_t a3 = qsrc[3];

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
    static_assert(W01 == 35 && W12 == 31 && W23 == 34 && W30 == 24);
    static_assert(WR1 == 11 && WID == 3);
    const uint32_t shift = 2048u - ((r0 + r1 + r2 + r3 + r4 + r5 + r6 + r7 - 8u * mn) >> 4);
    pgrp[q] = uint16_t(shift);
    uint16_t* pi = ws->q_pi + size_t(gq) * 8u;
    pi[0] = uint16_t(r0 - mn + shift); pi[1] = uint16_t(r1 - mn + shift);
    pi[2] = uint16_t(r2 - mn + shift); pi[3] = uint16_t(r3 - mn + shift);
    pi[4] = uint16_t(r4 - mn + shift); pi[5] = uint16_t(r5 - mn + shift);
    pi[6] = uint16_t(r6 - mn + shift); pi[7] = uint16_t(r7 - mn + shift);

    if (q < 32) {
        ws->q_used[gq] = 1u;
        const int d4_step = (init_ori & 4) ? -1 : 1, d4_start = int(init_ori & 3u);
        auto pick4 = [&](int idx) -> uint16_t {
            return (idx == 0) ? a0 : ((idx == 1) ? a1 : ((idx == 2) ? a2 : a3));
        };
        const uint16_t q0 = pick4(d4_start);
        const uint16_t q1 = pick4((d4_start + d4_step) & 3);
        const uint16_t q2 = pick4((d4_start + 2 * d4_step) & 3);
        const uint16_t q3 = pick4((d4_start + 3 * d4_step) & 3);
        const int gch0 = grp * 32 + q;
        ws->ch_prev[gch0 * 4 + 0] = q0;
        ws->ch_prev[gch0 * 4 + 1] = q1;
        ws->ch_prev[gch0 * 4 + 2] = q2;
        ws->ch_prev[gch0 * 4 + 3] = q3;
        ws->ch_first[gch0 * 4 + 0] = q0;
        ws->ch_first[gch0 * 4 + 1] = q1;
        ws->ch_first[gch0 * 4 + 2] = q2;
        ws->ch_first[gch0 * 4 + 3] = q3;
#if TPOW_D4_K_WEIGHT <= 0
        const int slot0 = (q >> 1) * 64 + (q & 1);
#else
        const int slot0 = d4_slot(q, 0, grp);
#endif
        perm[g0 + 4 * slot0 + 0] = q0;
        perm[g0 + 4 * slot0 + 1] = q1;
        perm[g0 + 4 * slot0 + 2] = q2;
        perm[g0 + 4 * slot0 + 3] = q3;
    } else {
        ws->q_used[gq] = 0u;
    }
}

template<int W01, int W12, int W23, int W30, int WR1, int WID>
inline void launch_prechain_pair_lap(const uint8_t* dist_row, const uint8_t* dist_col,
                                     Workspace* ws, void* scratch,
                                     uint16_t* perm, cudaStream_t st) {
    auto* ps = reinterpret_cast<PrechainPairScratch*>(scratch);
    prechain_pair_cost_kernel<<<dim3(1024, 3), 256, 0, st>>>(dist_row, dist_col, ws, ps);
    prechain_pair_assign_kernel<<<3, 1024, 0, st>>>(ps, ws);
    prechain_rebuild_d4_kernel<W01, W12, W23, W30, WR1, WID><<<dim3(32, 3), 256, 0, st>>>(dist_row, ws, perm);
}
#endif

} // namespace tpow_parc4
