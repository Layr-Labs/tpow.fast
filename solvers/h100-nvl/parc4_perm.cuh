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
    // Phase 4: Persistent 32-Chain Par32-D4 (s = 1..30, 1 barrier/step via
    // replicated 1-warp deterministic auction) + Parallel 32-CTA Phase 5 Close
    // -------------------------------------------------------------------------
    const uint16_t* qv_base = ws->q_verts + gq0 * 4;
    const uint16_t* pi_base = ws->q_pi    + gq0 * 8;
    uint32_t* cands_ping    = reinterpret_cast<uint32_t*>(pkey_grp);  // dead after Phase 2: 2 x 256 u32
    uint32_t* close_mat     = reinterpret_cast<uint32_t*>(pabcd_grp); // dead after Phase 2: 32 x 32 u32

    auto store_pack4 = [&](int dst_q4, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
        const uint32_t t01_lo = __byte_perm(w0, w1, 0x5140u);
        const uint32_t t23_lo = __byte_perm(w2, w3, 0x5140u);
        const uint32_t t01_hi = __byte_perm(w0, w1, 0x7362u);
        const uint32_t t23_hi = __byte_perm(w2, w3, 0x7362u);
        reinterpret_cast<uint4*>(smem.d4.eval.tail)[dst_q4] = make_uint4(
            __byte_perm(t01_lo, t23_lo, 0x5410u),
            __byte_perm(t01_lo, t23_lo, 0x7632u),
            __byte_perm(t01_hi, t23_hi, 0x5410u),
            __byte_perm(t01_hi, t23_hi, 0x7632u));
    };

    // Phase 3b published all 1024 immutable quads and costs.
    // The same thread owns these four candidates on all thirty steps.
    __shared__ uint64_t vertices[4][256];
    __shared__ uint4 costs[4][256];
    #pragma unroll
    for (int m = 0; m < 4; ++m) {
        const int q = tid + m * 256;
        vertices[m][tid] = par32_ld_gpu_u64(reinterpret_cast<const uint64_t*>(qv_base) + q);
        costs[m][tid] = par32_ld_gpu_u4(reinterpret_cast<const uint4*>(pi_base) + q);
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
                // Four links plus a penalty are at most 4*14*255 + 5618 < 65536.
                auto score_pair = [&](uint16_t ak, uint32_t& even, uint32_t& odd) {
                    const uint32_t pk = smem.d4.eval.tail[ak];
                    const uint32_t e = pk & 0x00ff00ffu;
                    const uint32_t o = (pk >> 8) & 0x00ff00ffu;
                    even = WR1 * __byte_perm(pk, 0u, 0x4143u) + WID * e;
                    odd  = WR1 * e + WID * o;
                };
                uint32_t e0, e1, e2, e3, o0, o1, o2, o3;
                score_pair(a0, e0, o0); score_pair(a1, e1, o1);
                score_pair(a2, e2, o2); score_pair(a3, e3, o3);
                const uint4 pv = costs[m][tid];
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
            if (lane == c) {
                const uint64_t wquad = vertices[win_q >> 8][win_q & 255];
                const int d4_step = (win_ori & 4) ? -1 : 1, d4_start = win_ori & 3;
                auto pickq = [&](int idx) -> uint16_t { return uint16_t(wquad >> (16 * idx)); };
                const uint16_t q0 = pickq(d4_start);
                const uint16_t q1 = pickq((d4_start + d4_step) & 3);
                const uint16_t q2 = pickq((d4_start + 2 * d4_step) & 3);
                const uint16_t q3 = pickq((d4_start + 3 * d4_step) & 3);
                smem.d4.rq[0] = q0; smem.d4.rq[1] = q1; smem.d4.rq[2] = q2; smem.d4.rq[3] = q3;
                const int slot = (c >> 1) * 64 + s * 2 + (c & 1);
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
            };
            uint32_t e0, e1, e2, e3, o0, o1, o2, o3;
            score_pr(a0, e0, o0); score_pr(a1, e1, o1);
            score_pr(a2, e2, o2); score_pr(a3, e3, o3);
            const uint4 pv = costs[my_q >> 8][my_q & 255];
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
            const uint32_t shift = par32_ld_gpu_u16(pgrp + my_q);
            const uint32_t mv = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                    min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u))) - (shift << 3);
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
__host__ __device__ __forceinline__ unsigned w1_kstep_base(unsigned p, unsigned l) {
    const unsigned s  = (l & 15u) >> 1;
    const unsigned q2 = ((l >> 4) << 1) | (l & 1u);
    return (p << 7) | (s << 3) | q2;
}

__global__ void __launch_bounds__(256)
kpath_w1_chain_scatter_kernel(const uint8_t* __restrict__ dgrp,
                              uint16_t* __restrict__ q_in,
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
        const unsigned base = w1_kstep_base(0u, tid);
        perm_w0[base +  0u] = v0;
        perm_w0[base +  4u] = v1;
        perm_w0[base + 64u] = v2;
        perm_w0[base + 68u] = v3;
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
            const unsigned base = w1_kstep_base(p, l);
            perm_w0[base +  0u] = v0;
            perm_w0[base +  4u] = v1;
            perm_w0[base + 64u] = v2;
            perm_w0[base + 68u] = v3;
            q_in[(p * 32u + l) * 4u + 0u] = v0;
            q_in[(p * 32u + l) * 4u + 1u] = v1;
            q_in[(p * 32u + l) * 4u + 2u] = v2;
            q_in[(p * 32u + l) * 4u + 3u] = v3;
            prev_end[l] = v3;
        }
        __syncthreads();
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

__host__ __device__ __forceinline__ void joint_k_others(
        unsigned q, bool reverse, unsigned& oe, unsigned& oo) {
    const bool internal = (((q >> 4) ^ q) & 1u) != 0u;
    if (internal) {
        oe = oo = (q + ((q & 1u) ? 15u : 1009u)) & 1023u;
        return;
    }
    const unsigned p = q >> 5;
    if (!reverse) {
        if (q & 1u) {
            if ((p & 3u) != 3u) {
                oe = oo = (q + 15u) & 1023u;
            } else {
                oe = ((p < 31u) ? (q + 15u) : (q + 911u)) & 1023u;
                oo = ((p >= 7u) ? (q + 783u) : (q + 911u)) & 1023u;
            }
        } else {
            if ((p & 3u) != 0u) {
                oe = oo = (q + 1009u) & 1023u;
            } else {
                oe = ((p >= 4u)  ? (q + 1009u) : (q + 113u)) & 1023u;
                oo = ((p <= 24u) ? (q + 241u)  : (q + 113u)) & 1023u;
            }
        }
    } else {
        if (q & 1u) {
            if ((p & 3u) != 0u) {
                oe = oo = (q + 975u) & 1023u;
            } else {
                oe = ((p >= 4u)  ? (q + 975u) : (q + 79u)) & 1023u;
                oo = ((p <= 24u) ? (q + 207u) : (q + 79u)) & 1023u;
            }
        } else {
            if ((p & 3u) != 3u) {
                oe = oo = (q + 49u) & 1023u;
            } else {
                oe = ((p <= 27u) ? (q + 49u)  : (q + 945u)) & 1023u;
                oo = ((p >= 7u)  ? (q + 817u) : (q + 945u)) & 1023u;
            }
        }
    }
}

__host__ __device__ __forceinline__ unsigned joint_cost(
        const uint8_t* rows, const uint8_t* cols, const uint16_t* p,
        unsigned q, const uint16_t* src, bool reverse) {
    const unsigned left = (q & ~63u) | ((q + 62u) & 63u);
    const unsigned right = (q & ~63u) | ((q + 2u) & 63u);
    const unsigned same = q ^ 1u;
    unsigned oe, oo;
    joint_k_others(q, reverse, oe, oo);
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
            const unsigned k2  = 2u * cols[z + p[same * 4u + i]] + cols[z + p[oe * 4u + i]] + cols[z + p[oo * 4u + i]];
            link[i][j] = 11u * rot + 3u * id + 16u * k2;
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

// Novel Forge optimization: exploit D[u,v] == D[v,u] symmetry + half-warp-uniform q
// so all 16 lanes j=0..15 read from the same 4 KiB row and deduplicate rot/id neighbor loads
// (84 vs 196 global loads/thread, bit-exact cost[i][j]).
__device__ __forceinline__ unsigned joint_cost_fast(
        const uint8_t* __restrict__ rows, const uint8_t* __restrict__ cols,
        const uint16_t* __restrict__ p,
        unsigned q, const uint16_t* src, bool reverse) {
    const unsigned left = (q & ~63u) | ((q + 62u) & 63u);
    const unsigned right = (q & ~63u) | ((q + 2u) & 63u);
    const unsigned same = q ^ 1u;
    unsigned oe, oo;
    joint_k_others(q, reverse, oe, oo);
    const bool same_o = (oe == oo);

    const unsigned s0 = src[0], s1 = src[1], s2 = src[2], s3 = src[3];
    unsigned arc[4];
    arc[0] = __ldg(rows + size_t(s0) * 4096u + s1);
    arc[1] = __ldg(rows + size_t(s1) * 4096u + s2);
    arc[2] = __ldg(rows + size_t(s2) * 4096u + s3);
    arc[3] = __ldg(rows + size_t(s3) * 4096u + s0);

    unsigned vl[4], vr[4], vs[4], voe[4], voo[4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        vl[i]  = __ldg(p + left  * 4u + i);
        vr[i]  = __ldg(p + right * 4u + i);
        vs[i]  = __ldg(p + same  * 4u + i);
        voe[i] = __ldg(p + oe    * 4u + i);
        voo[i] = same_o ? voe[i] : __ldg(p + oo * 4u + i);
    }

    unsigned dl[4][4], dr[4][4], ks[4][4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const uint8_t* rl  = rows + size_t(vl[i]) * 4096u;
        const uint8_t* rr  = rows + size_t(vr[i]) * 4096u;
        const uint8_t* cs  = cols + size_t(vs[i]) * 4096u;
        const uint8_t* coe = cols + size_t(voe[i]) * 4096u;
        const uint8_t* coo = cols + size_t(voo[i]) * 4096u;
        dl[i][0] = __ldg(rl + s0); dl[i][1] = __ldg(rl + s1); dl[i][2] = __ldg(rl + s2); dl[i][3] = __ldg(rl + s3);
        dr[i][0] = __ldg(rr + s0); dr[i][1] = __ldg(rr + s1); dr[i][2] = __ldg(rr + s2); dr[i][3] = __ldg(rr + s3);
        if (same_o) {
            ks[i][0] = 32u * (unsigned(__ldg(cs + s0)) + unsigned(__ldg(coe + s0)));
            ks[i][1] = 32u * (unsigned(__ldg(cs + s1)) + unsigned(__ldg(coe + s1)));
            ks[i][2] = 32u * (unsigned(__ldg(cs + s2)) + unsigned(__ldg(coe + s2)));
            ks[i][3] = 32u * (unsigned(__ldg(cs + s3)) + unsigned(__ldg(coe + s3)));
        } else {
            ks[i][0] = 16u * (2u * unsigned(__ldg(cs + s0)) + unsigned(__ldg(coe + s0)) + unsigned(__ldg(coo + s0)));
            ks[i][1] = 16u * (2u * unsigned(__ldg(cs + s1)) + unsigned(__ldg(coe + s1)) + unsigned(__ldg(coo + s1)));
            ks[i][2] = 16u * (2u * unsigned(__ldg(cs + s2)) + unsigned(__ldg(coe + s2)) + unsigned(__ldg(coo + s2)));
            ks[i][3] = 16u * (2u * unsigned(__ldg(cs + s3)) + unsigned(__ldg(coe + s3)) + unsigned(__ldg(coo + s3)));
        }
    }

    unsigned link[4][4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int im1 = (i + 3) & 3;
        const int ip1 = (i + 1) & 3;
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const unsigned rot = dl[im1][j] + dr[ip1][j];
            const unsigned id  = dl[i][j]   + dr[i][j];
            link[i][j] = 11u * rot + 3u * id + ks[i][j];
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

// 49a5e251 (0x471, PR #1185): Solve the 16x16 joint assignment exactly on one half-warp.
__device__ __forceinline__ void joint_assign(
        const unsigned cost[16][17], unsigned* pick, unsigned col) {
    constexpr unsigned mask = 0xffffu;
    unsigned owner = 16u;
    int price = 0;
    #pragma unroll 1
    for (unsigned root = 0u; root < 16u; ++root) {
        const int my_match = (owner < 16u) ? (int(cost[owner][col] >> 3) + price) : 0;
        bool settled = false;
        int distance = 1 << 26;
        unsigned incoming = 16u, prior = 16u;
        unsigned row = root, from = 16u, end = 16u;
        int base = 0, shortest = 0;
        #pragma unroll 1
        for (;;) {
            const int edge = int(cost[row][col] >> 3) + price;
            const int next = base + edge;
            if (!settled && next < distance) {
                distance = next;
                incoming = row;
                prior = from;
            }
            const unsigned key = settled ? ~0u :
                (unsigned(distance) << 5) | (unsigned(owner < 16u) << 4) | col;
            const unsigned best = __reduce_min_sync(mask, key);
            end = best & 15u;
            shortest = int(best >> 5);
            if ((best & 16u) == 0u) break;
            settled |= (end == col);
            row = __shfl_sync(mask, owner, end, 16);
            const int match = __shfl_sync(mask, my_match, end, 16);
            base = shortest - match;
            from = end;
        }
        if (settled) price += shortest - distance;
        #pragma unroll 1
        do {
            if (end == col) owner = incoming;
            end = __shfl_sync(mask, prior, end, 16);
        } while (end != 16u);
    }
    pick[owner] = col;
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
    cost[i][j] = joint_cost_fast(dist + (size_t(layer) << 24), column_dist + (size_t(layer) << 24),
                                 p, q, quad[j], layer == 2u);
    __syncthreads();
    if (tid < 16u) joint_assign(cost, pick, tid);
    __syncthreads();
    if (j < 4u) {
        const unsigned k = pick[i];
        const unsigned r = cost[i][k] & 7u;
        p[q * 4u + j] = quad[k][(r + ((r & 4u) ? (4u - j) : j)) & 3u];
    }
}

__host__ __device__ constexpr unsigned joint_slot_xcolor(unsigned a, unsigned phase, unsigned pass) {
    const unsigned side = a & 1u;
    const unsigned pair_idx = a >> 1;
    const unsigned mul = side ? (1u + 26u * pass + 18u) : (1u + 38u * pass);
    const unsigned add = side ? (53u * pass + 29u)      : (73u * pass);
    unsigned u = (pair_idx * mul + add) & 127u;
    const unsigned r = (3u * pass + side * 2u) % 7u;
    if (r) u = ((u << r) | (u >> (7u - r))) & 127u;
    const unsigned half = (phase >> 1) & 1u;
    const unsigned c = phase & 1u;
    const unsigned blk = half + 2u * side;
    const unsigned col = c ^ side;
    const unsigned h = blk * 128u + u;
    const unsigned qs = h * 2u + ((h ^ col) & 1u);
    const unsigned shift = ((pass & 1u) ? 128u : 0u) + ((pass & 2u) ? 64u : 0u);
    return (qs - shift) & 1023u;
}

__global__ void __launch_bounds__(256)
joint_exchange_xcolor(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ column_dist,
                      uint16_t* __restrict__ perm, unsigned phase, unsigned pass) {
    __shared__ uint16_t quad[16][4];
    __shared__ unsigned cost[16][17], pick[16];
    const unsigned layer = blockIdx.y, tid = threadIdx.x, i = tid >> 4, j = tid & 15u;
    const unsigned q = joint_slot_xcolor(blockIdx.x * 16u + i, phase, pass);
    uint16_t* p = perm + layer * 4096u;
    if (j < 4u) quad[i][j] = p[q * 4u + j];
    __syncthreads();
    cost[i][j] = joint_cost_fast(dist + (size_t(layer) << 24), column_dist + (size_t(layer) << 24),
                                 p, q, quad[j], layer == 2u);
    __syncthreads();
    if (tid < 16u) joint_assign(cost, pick, tid);
    __syncthreads();
    if (j < 4u) {
        const unsigned k = pick[i];
        const unsigned r = cost[i][k] & 7u;
        p[q * 4u + j] = quad[k][(r + ((r & 4u) ? (4u - j) : j)) & 3u];
    }
}


// ============================================================================
// Wave-10 1-Launch Persistent Whole-Quad 16x16 Hungarian + Tabu-NN Top-8
// C(8,4)=70 x 24-Perm (= 8! = 40,320) Exact Intra-Quad Re-Partitioner on P1..P3
//   - 96 CTAs (dim3(32, 3) <= 128 NVL SMs), 256 threads/CTA, STACK:0 LOCAL:0
//   - Replaces 16 separate joint_exchange/xcolor launches with 1 persistent launch (-15 launches!)
//   - L2-coherent ld/st.relaxed.gpu.global.u16 on perm[] across par32_layer_barrier
//   - 100% deterministic Warp-0 ballot compaction (zero non-deterministic SMEM atomicAdd order)
// ============================================================================
__device__ __constant__ uint16_t kSplit8Subsets70[70] = {
    0x3210u, 0x4210u, 0x5210u, 0x6210u, 0x7210u, 0x4310u, 0x5310u, 0x6310u, 0x7310u, 0x5410u, 0x6410u, 0x7410u, 0x6510u, 0x7510u, 0x7610u, 0x4320u, 0x5320u, 0x6320u, 0x7320u, 0x5420u, 0x6420u, 0x7420u, 0x6520u, 0x7520u, 0x7620u, 0x5430u, 0x6430u, 0x7430u, 0x6530u, 0x7530u, 0x7630u, 0x6540u, 0x7540u, 0x7640u, 0x7650u, 0x4321u, 0x5321u, 0x6321u, 0x7321u, 0x5421u, 0x6421u, 0x7421u, 0x6521u, 0x7521u, 0x7621u, 0x5431u, 0x6431u, 0x7431u, 0x6531u, 0x7531u, 0x7631u, 0x6541u, 0x7541u, 0x7641u, 0x7651u, 0x5432u, 0x6432u, 0x7432u, 0x6532u, 0x7532u, 0x7632u, 0x6542u, 0x7542u, 0x7642u, 0x7652u, 0x6543u, 0x7543u, 0x7643u, 0x7653u, 0x7654u
};

__host__ __device__ __forceinline__ unsigned split8_color_quad(unsigned k512, unsigned color) {
    return (k512 << 1) | ((k512 ^ color) & 1u);
}

// L2-coherent version of joint_cost_fast for persistent multi-CTA execution on perm[]
__device__ __forceinline__ unsigned joint_cost_fast_coh(
        const uint8_t* __restrict__ rows, const uint8_t* __restrict__ cols,
        const uint16_t* __restrict__ p,
        unsigned q, const uint16_t* src, bool reverse) {
    const unsigned left = (q & ~63u) | ((q + 62u) & 63u);
    const unsigned right = (q & ~63u) | ((q + 2u) & 63u);
    const unsigned same = q ^ 1u;
    unsigned oe, oo;
    joint_k_others(q, reverse, oe, oo);
    const bool same_o = (oe == oo);

    const unsigned s0 = src[0], s1 = src[1], s2 = src[2], s3 = src[3];
    unsigned arc[4];
    arc[0] = __ldg(rows + size_t(s0) * 4096u + s1);
    arc[1] = __ldg(rows + size_t(s1) * 4096u + s2);
    arc[2] = __ldg(rows + size_t(s2) * 4096u + s3);
    arc[3] = __ldg(rows + size_t(s3) * 4096u + s0);

    unsigned vl[4], vr[4], vs[4], voe[4], voo[4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        vl[i]  = par32_ld_gpu_u16(p + left  * 4u + i);
        vr[i]  = par32_ld_gpu_u16(p + right * 4u + i);
        vs[i]  = par32_ld_gpu_u16(p + same  * 4u + i);
        voe[i] = par32_ld_gpu_u16(p + oe    * 4u + i);
        voo[i] = same_o ? voe[i] : par32_ld_gpu_u16(p + oo * 4u + i);
    }

    unsigned dl[4][4], dr[4][4], ks[4][4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const uint8_t* rl  = rows + size_t(vl[i]) * 4096u;
        const uint8_t* rr  = rows + size_t(vr[i]) * 4096u;
        const uint8_t* cs  = cols + size_t(vs[i]) * 4096u;
        const uint8_t* coe = cols + size_t(voe[i]) * 4096u;
        const uint8_t* coo = cols + size_t(voo[i]) * 4096u;
        dl[i][0] = __ldg(rl + s0); dl[i][1] = __ldg(rl + s1); dl[i][2] = __ldg(rl + s2); dl[i][3] = __ldg(rl + s3);
        dr[i][0] = __ldg(rr + s0); dr[i][1] = __ldg(rr + s1); dr[i][2] = __ldg(rr + s2); dr[i][3] = __ldg(rr + s3);
        if (same_o) {
            ks[i][0] = 32u * (unsigned(__ldg(cs + s0)) + unsigned(__ldg(coe + s0)));
            ks[i][1] = 32u * (unsigned(__ldg(cs + s1)) + unsigned(__ldg(coe + s1)));
            ks[i][2] = 32u * (unsigned(__ldg(cs + s2)) + unsigned(__ldg(coe + s2)));
            ks[i][3] = 32u * (unsigned(__ldg(cs + s3)) + unsigned(__ldg(coe + s3)));
        } else {
            ks[i][0] = 16u * (2u * unsigned(__ldg(cs + s0)) + unsigned(__ldg(coe + s0)) + unsigned(__ldg(coo + s0)));
            ks[i][1] = 16u * (2u * unsigned(__ldg(cs + s1)) + unsigned(__ldg(coe + s1)) + unsigned(__ldg(coo + s1)));
            ks[i][2] = 16u * (2u * unsigned(__ldg(cs + s2)) + unsigned(__ldg(coe + s2)) + unsigned(__ldg(coo + s2)));
            ks[i][3] = 16u * (2u * unsigned(__ldg(cs + s3)) + unsigned(__ldg(coe + s3)) + unsigned(__ldg(coo + s3)));
        }
    }

    unsigned link[4][4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int im1 = (i + 3) & 3;
        const int ip1 = (i + 1) & 3;
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const unsigned rot = dl[im1][j] + dr[ip1][j];
            const unsigned id  = dl[i][j]   + dr[i][j];
            link[i][j] = 11u * rot + 3u * id + ks[i][j];
        }
    }

    unsigned best = ~0u;
    #pragma unroll
    for (unsigned r = 0u; r < 8u; ++r) {
        unsigned cc = 0u;
        #pragma unroll
        for (unsigned i = 0u; i < 4u; ++i) {
            const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
            const unsigned w = (i == 0u) ? 35u : (i == 1u) ? 31u : (i == 2u) ? 34u : 24u;
            cc += w * arc[(j + ((r & 4u) ? 3u : 0u)) & 3u] + link[i][j];
        }
        const unsigned key = (cc << 3) | r;
        if (key < best) best = key;
    }
    return best;
}

__device__ __forceinline__ void split8_decode_perm24(uint16_t sub_nibbles, unsigned perm24,
                                                     uint8_t& o0, uint8_t& o1, uint8_t& o2, uint8_t& o3) {
    const uint8_t s0 = uint8_t(sub_nibbles & 15u);
    const uint8_t s1 = uint8_t((sub_nibbles >> 4) & 15u);
    const uint8_t s2 = uint8_t((sub_nibbles >> 8) & 15u);
    const uint8_t s3 = uint8_t((sub_nibbles >> 12) & 15u);
    const unsigned cyc = perm24 >> 3;
    const unsigned r   = perm24 & 7u;
    const uint8_t y0 = s0;
    const uint8_t y1 = (cyc == 2u) ? s2 : s1;
    const uint8_t y2 = (cyc == 0u) ? s2 : ((cyc == 1u) ? s3 : s1);
    const uint8_t y3 = (cyc == 1u) ? s2 : s3;
    auto pick4 = [&](unsigned idx) -> uint8_t {
        return (idx == 0u) ? y0 : ((idx == 1u) ? y1 : ((idx == 2u) ? y2 : y3));
    };
    o0 = pick4((r + 0u) & 3u);
    o1 = pick4((r + ((r & 4u) ? 3u : 1u)) & 3u);
    o2 = pick4((r + 2u) & 3u);
    o3 = pick4((r + ((r & 4u) ? 1u : 3u)) & 3u);
}

struct alignas(16) Split8WarpBuf {
    uint32_t bestA[70];
    uint32_t bestB[70];
    uint16_t LA[4][8];
    uint16_t LB[4][8];
    uint16_t V[8];
    uint8_t  dr8[8][8];
};

template<int R_SPLIT>
__global__ void __launch_bounds__(256, 2)
p123_split8_persistent_kernel(const uint8_t* __restrict__ dist,
                              const uint8_t* __restrict__ column_dist,
                              Workspace* __restrict__ ws,
                              uint16_t* __restrict__ perm,
                              int layer_offset) {
    union SharedScanFreeS8 {
        struct {
            uint16_t quad[16][4];
            unsigned cost[16][17];
            unsigned pick[16];
            uint32_t pairs8[8];
        } lap;
        Split8WarpBuf wbuf[8];
    };
    __shared__ __align__(16) SharedScanFreeS8 smem;
    __shared__ uint32_t s_in_cta_pairs[8];

    const unsigned c     = blockIdx.x;
    const unsigned layer = blockIdx.y + unsigned(layer_offset);
    const unsigned tid   = threadIdx.x;
    const unsigned warp  = tid >> 5;
    const unsigned lane  = tid & 31u;
    const unsigned i16   = tid >> 4;
    const unsigned j16   = tid & 15u;
    const bool reverse   = (layer == 2u);

    const uint8_t* rows  = dist        + (size_t(layer) << 24);
    const uint8_t* cols  = column_dist + (size_t(layer) << 24);
    uint16_t* p          = perm        + size_t(layer) * 4096u;
    uint32_t* bar_cnt    = ws->bar_sync + layer * 64u + 0u;
    uint32_t* bar_sense  = ws->bar_sync + layer * 64u + 32u;
    uint32_t local_sense = 0u;

    auto run_warp_split8 = [&](unsigned qA, unsigned qB) {
        Split8WarpBuf& wb = smem.wbuf[warp];
        if (lane < 4u)      wb.V[lane] = par32_ld_gpu_u16(p + qA * 4u + lane);
        else if (lane < 8u) wb.V[lane] = par32_ld_gpu_u16(p + qB * 4u + (lane - 4u));
        __syncwarp();

        const unsigned r_lo = lane >> 3;
        const unsigned c_lo = lane & 7u;
        wb.dr8[r_lo][c_lo]      = __ldg(rows + size_t(wb.V[r_lo])      * 4096u + wb.V[c_lo]);
        wb.dr8[r_lo + 4u][c_lo] = __ldg(rows + size_t(wb.V[r_lo + 4u]) * 4096u + wb.V[c_lo]);

        const unsigned slot_i = r_lo;
        const unsigned va_idx = c_lo;
        const unsigned u_ch   = wb.V[va_idx];

        auto fill_link = [&](unsigned q, uint16_t dst_L[4][8]) {
            const unsigned lq = (q & ~63u) | ((q + 62u) & 63u);
            const unsigned rq = (q & ~63u) | ((q + 2u)  & 63u);
            const unsigned sq = q ^ 1u;
            unsigned oeq, ooq;
            joint_k_others(q, reverse, oeq, ooq);
            const unsigned vl_rot = par32_ld_gpu_u16(p + lq  * 4u + ((slot_i + 3u) & 3u));
            const unsigned vr_rot = par32_ld_gpu_u16(p + rq  * 4u + ((slot_i + 1u) & 3u));
            const unsigned vl_id  = par32_ld_gpu_u16(p + lq  * 4u + slot_i);
            const unsigned vr_id  = par32_ld_gpu_u16(p + rq  * 4u + slot_i);
            const unsigned vs_k   = par32_ld_gpu_u16(p + sq  * 4u + slot_i);
            const unsigned voe_k  = par32_ld_gpu_u16(p + oeq * 4u + slot_i);
            const unsigned rot = unsigned(__ldg(rows + size_t(vl_rot) * 4096u + u_ch))
                               + unsigned(__ldg(rows + size_t(vr_rot) * 4096u + u_ch));
            const unsigned idd = unsigned(__ldg(rows + size_t(vl_id)  * 4096u + u_ch))
                               + unsigned(__ldg(rows + size_t(vr_id)  * 4096u + u_ch));
            unsigned kcost;
            if (oeq == ooq) {
                kcost = 32u * (unsigned(__ldg(cols + size_t(vs_k)  * 4096u + u_ch))
                             + unsigned(__ldg(cols + size_t(voe_k) * 4096u + u_ch)));
            } else {
                const unsigned voo_k = par32_ld_gpu_u16(p + ooq * 4u + slot_i);
                kcost = 16u * (2u * unsigned(__ldg(cols + size_t(vs_k)  * 4096u + u_ch))
                             + unsigned(__ldg(cols + size_t(voe_k) * 4096u + u_ch))
                             + unsigned(__ldg(cols + size_t(voo_k) * 4096u + u_ch)));
            }
            dst_L[slot_i][va_idx] = uint16_t(11u * rot + 3u * idd + kcost);
        };
        fill_link(qA, wb.LA);
        fill_link(qB, wb.LB);
        __syncwarp();

        #pragma unroll 1
        for (unsigned m = lane; m < 70u; m += 32u) {
            const uint16_t nib = kSplit8Subsets70[m];
            const uint8_t s0 = uint8_t(nib & 15u);
            const uint8_t s1 = uint8_t((nib >> 4) & 15u);
            const uint8_t s2 = uint8_t((nib >> 8) & 15u);
            const uint8_t s3 = uint8_t((nib >> 12) & 15u);
            uint32_t bA = 0xffffffffu, bB = 0xffffffffu;

            #pragma unroll
            for (unsigned cyc = 0u; cyc < 3u; ++cyc) {
                const uint8_t y0 = s0;
                const uint8_t y1 = (cyc == 2u) ? s2 : s1;
                const uint8_t y2 = (cyc == 0u) ? s2 : ((cyc == 1u) ? s3 : s1);
                const uint8_t y3 = (cyc == 1u) ? s2 : s3;
                const unsigned e0 = wb.dr8[y0][y1];
                const unsigned e1 = wb.dr8[y1][y2];
                const unsigned e2 = wb.dr8[y2][y3];
                const unsigned e3 = wb.dr8[y3][y0];

                auto eval_cyc = [&](const uint16_t L[4][8], uint32_t& best) {
                    const unsigned c0 = 35u*e0 + 31u*e1 + 34u*e2 + 24u*e3 + L[0][y0] + L[1][y1] + L[2][y2] + L[3][y3];
                    const unsigned c1 = 35u*e1 + 31u*e2 + 34u*e3 + 24u*e0 + L[0][y1] + L[1][y2] + L[2][y3] + L[3][y0];
                    const unsigned c2 = 35u*e2 + 31u*e3 + 34u*e0 + 24u*e1 + L[0][y2] + L[1][y3] + L[2][y0] + L[3][y1];
                    const unsigned c3 = 35u*e3 + 31u*e0 + 34u*e1 + 24u*e2 + L[0][y3] + L[1][y0] + L[2][y1] + L[3][y2];
                    const unsigned c4 = 35u*e3 + 31u*e2 + 34u*e1 + 24u*e0 + L[0][y0] + L[1][y3] + L[2][y2] + L[3][y1];
                    const unsigned c5 = 35u*e0 + 31u*e3 + 34u*e2 + 24u*e1 + L[0][y1] + L[1][y0] + L[2][y3] + L[3][y2];
                    const unsigned c6 = 35u*e1 + 31u*e0 + 34u*e3 + 24u*e2 + L[0][y2] + L[1][y1] + L[2][y0] + L[3][y3];
                    const unsigned c7 = 35u*e2 + 31u*e1 + 34u*e0 + 24u*e3 + L[0][y3] + L[1][y2] + L[2][y1] + L[3][y0];
                    const unsigned b8 = cyc * 8u;
                    best = min(best, min(min(min((c0<<5)|(b8+0u), (c1<<5)|(b8+1u)), min((c2<<5)|(b8+2u), (c3<<5)|(b8+3u))),
                                         min(min((c4<<5)|(b8+4u), (c5<<5)|(b8+5u)), min((c6<<5)|(b8+6u), (c7<<5)|(b8+7u)))));
                };
                eval_cyc(wb.LA, bA);
                eval_cyc(wb.LB, bB);
            }
            wb.bestA[m] = bA;
            wb.bestB[m] = bB;
        }
        __syncwarp();

        const unsigned orig_tot =
            (35u*wb.dr8[0][1] + 31u*wb.dr8[1][2] + 34u*wb.dr8[2][3] + 24u*wb.dr8[3][0]
             + wb.LA[0][0] + wb.LA[1][1] + wb.LA[2][2] + wb.LA[3][3]) +
            (35u*wb.dr8[4][5] + 31u*wb.dr8[5][6] + 34u*wb.dr8[6][7] + 24u*wb.dr8[7][4]
             + wb.LB[0][4] + wb.LB[1][5] + wb.LB[2][6] + wb.LB[3][7]);

        uint32_t my_best = 0xffffffffu;
        #pragma unroll
        for (unsigned k = 0u; k < 3u; ++k) {
            const unsigned m = lane + k * 32u;
            if (m < 70u) {
                const unsigned tot = (wb.bestA[m] >> 5) + (wb.bestB[69u - m] >> 5);
                my_best = min(my_best, (tot << 7) | m);
            }
        }
        const uint32_t gbest = __reduce_min_sync(0xffffffffu, my_best);
        if ((gbest >> 7) < orig_tot) {
            const unsigned win_m = gbest & 127u;
            uint8_t a0, a1, a2, a3, b0, b1, b2, b3;
            split8_decode_perm24(kSplit8Subsets70[win_m], wb.bestA[win_m] & 31u, a0, a1, a2, a3);
            split8_decode_perm24(kSplit8Subsets70[69u - win_m], wb.bestB[69u - win_m] & 31u, b0, b1, b2, b3);
            if (lane == 0u) {
                par32_st_gpu_u16(p + qA * 4u + 0u, wb.V[a0]);
                par32_st_gpu_u16(p + qA * 4u + 1u, wb.V[a1]);
                par32_st_gpu_u16(p + qA * 4u + 2u, wb.V[a2]);
                par32_st_gpu_u16(p + qA * 4u + 3u, wb.V[a3]);
                par32_st_gpu_u16(p + qB * 4u + 0u, wb.V[b0]);
                par32_st_gpu_u16(p + qB * 4u + 1u, wb.V[b1]);
                par32_st_gpu_u16(p + qB * 4u + 2u, wb.V[b2]);
                par32_st_gpu_u16(p + qB * 4u + 3u, wb.V[b3]);
            }
        }
        __syncwarp();
    };

    auto run_lap_pass = [&](bool xcolor, unsigned a0, unsigned a1, bool post_split8) {
        if (!xcolor || c < 16u) {
            const unsigned q = xcolor ? joint_slot_xcolor(c * 16u + i16, a0, a1)
                                      : joint_slot(c * 16u + i16, a0, a1);
            if (j16 < 4u) smem.lap.quad[i16][j16] = par32_ld_gpu_u16(p + q * 4u + j16);
            __syncthreads();
            smem.lap.cost[i16][j16] = joint_cost_fast_coh(rows, cols, p, q, smem.lap.quad[j16], reverse);
            __syncthreads();
            if (tid < 16u) joint_assign(smem.lap.cost, smem.lap.pick, tid);
            __syncthreads();
            if (j16 < 4u) {
                const unsigned k = smem.lap.pick[i16];
                const unsigned r = smem.lap.cost[i16][k] & 7u;
                const uint16_t v = smem.lap.quad[k][(r + ((r & 4u) ? (4u - j16) : j16)) & 3u];
                par32_st_gpu_u16(p + q * 4u + j16, v);
            }
            if (post_split8 && !xcolor) {
                // Zero-scan in-CTA 8-pair affinity matching directly from smem.lap.cost[16][17] (0 extra barriers!)
                __syncthreads();
                if (tid == 0u) {
                    unsigned used_m = 0u;
                    for (unsigned pr = 0u; pr < 8u; ++pr) {
                        unsigned ia = __ffs(int(~used_m & 0xffffu)) - 1u;
                        used_m |= (1u << ia);
                        const unsigned ka = smem.lap.pick[ia];
                        const int ca = int(smem.lap.cost[ia][ka] >> 3);
                        int best_d = 0x3fffffff;
                        unsigned best_ib = ia;
                        for (unsigned ib = 0u; ib < 16u; ++ib) {
                            if (!(used_m & (1u << ib))) {
                                const unsigned kb = smem.lap.pick[ib];
                                const int cb = int(smem.lap.cost[ib][kb] >> 3);
                                const int sw = int(smem.lap.cost[ia][kb] >> 3) + int(smem.lap.cost[ib][ka] >> 3) - ca - cb;
                                if (sw < best_d) { best_d = sw; best_ib = ib; }
                            }
                        }
                        used_m |= (1u << best_ib);
                        const unsigned qA = joint_slot(c * 16u + ia, a0, a1);
                        const unsigned qB = joint_slot(c * 16u + best_ib, a0, a1);
                        s_in_cta_pairs[pr] = (qA << 16) | qB;
                    }
                }
                __syncthreads();
                const uint32_t pk = s_in_cta_pairs[warp];
                run_warp_split8(pk >> 16, pk & 0xffffu);
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, int(tid), local_sense);
    };

    // O(1) Scan-Free Topological 256-Warp Split8 (2D N x K plaquette + N-chain 2-hop, ~1.5 us/pass!)
    auto run_topo_split8 = [&](unsigned color, unsigned mode) {
        const unsigned w256 = c * 8u + warp;
        unsigned qA, qB;
        if (mode < 2u) {
            // 2D N x K plaquette diagonal: qA <-> left(same(qA))
            const unsigned cp   = w256 >> 4;
            const unsigned si   = w256 & 15u;
            const unsigned step = (si << 1) | (mode & 1u);
            const unsigned par  = (step ^ color) & 1u;
            qA = (cp << 6) | (step << 1) | par;
            qB = ((qA & ~63u) | ((qA + 62u) & 63u)) ^ 1u;
        } else {
            // N-chain 2-hop: qA <-> (qA & ~63) | ((qA + 4) & 63)
            const unsigned cp    = w256 >> 4;
            const unsigned par   = (w256 >> 3) & 1u;
            const unsigned idx8  = w256 & 7u;
            const unsigned s_odd = (color ^ par) & 1u;
            const unsigned s0    = (((idx8 * 2u + (mode & 1u)) & 15u) << 1) | s_odd;
            const unsigned s1    = (s0 + 2u) & 31u;
            qA = (cp << 6) | (s0 << 1) | par;
            qB = (cp << 6) | (s1 << 1) | par;
        }
        run_warp_split8(qA, qB);
        par32_layer_barrier(bar_cnt, bar_sense, int(tid), local_sense);
    };

    // Stage 1: Whole-quad Hungarian + 4-shift transitive xcolor {0, 128, 64, 192} + scan-free Split8
    for (unsigned pass = 0u; pass < 2u; ++pass)
        for (unsigned col = 0u; col < 2u; ++col)
            run_lap_pass(false, col, pass, pass == 1u);
    for (unsigned ph = 0u; ph < 4u; ++ph)
        run_lap_pass(true, ph, 0u, false); // shift 0
    for (unsigned col = 0u; col < 2u; ++col)
        run_topo_split8(col, 0u);          // 2D N x K plaquette ph=0
    for (unsigned col = 0u; col < 2u; ++col)
        run_topo_split8(col, 2u);          // N-chain 2-hop ph=0
    for (unsigned ph = 0u; ph < 4u; ++ph)
        run_lap_pass(true, ph, 1u, false); // shift 128
    for (unsigned col = 0u; col < 2u; ++col)
        run_lap_pass(false, col, 2u, true);
    for (unsigned ph = 0u; ph < 4u; ++ph)
        run_lap_pass(true, ph, 2u, false); // shift 64
    for (unsigned col = 0u; col < 2u; ++col)
        run_topo_split8(col, 1u);          // 2D N x K plaquette ph=1
    for (unsigned ph = 0u; ph < 4u; ++ph)
        run_lap_pass(true, ph, 3u, false); // shift 192
    for (unsigned col = 0u; col < 2u; ++col)
        run_lap_pass(false, col, 3u, false);
}

template<int R_SPLIT>
inline bool query_p123_split8_ok(int sm_count, int n_layers = 3) {
    int active = 0;
    const cudaError_t err = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &active, p123_split8_persistent_kernel<R_SPLIT>, 256, 0);
    return (err == cudaSuccess) && (active * sm_count >= 32 * n_layers);
}

template<int R_SPLIT>
inline void launch_p123_split8_persistent(const uint8_t* dist, const uint8_t* costs,
                                          Workspace* ws, uint16_t* perm,
                                          bool all3_ok, cudaStream_t st) {
    cudaMemsetAsync(ws->bar_sync, 0, 3u * 64u * sizeof(uint32_t), st);
    if (all3_ok) {
        p123_split8_persistent_kernel<R_SPLIT><<<dim3(32, 3), 256, 0, st>>>(dist, costs, ws, perm, 0);
    } else {
        for (int g = 0; g < 3; ++g) {
            p123_split8_persistent_kernel<R_SPLIT><<<dim3(32, 1), 256, 0, st>>>(dist, costs, ws, perm, g);
        }
    }
}

__host__ __device__ __forceinline__ void p0_slot(unsigned idx, unsigned mode, unsigned pass,
                                                 unsigned& p_out, unsigned& l_out) {
    unsigned h = (idx * (1u + 54u * pass) + 97u * pass) & 511u;
    const unsigned r = (4u * pass) % 9u;
    h = ((h << r) | (h >> (9u - r))) & 511u;
    l_out = h & 31u;
    const unsigned p_half = h >> 5;
    p_out = (mode < 2u) ? ((p_half << 1) | (mode & 1u))
                        : ((p_half << 1) | ((l_out ^ mode) & 1u));
}

// Half-warp-coalesced symmetric closed 2-regular even+odd (kt = t ^ 14) + turnaround Hungarian solver for P0 <-> W1.
__global__ void __launch_bounds__(256)
p0_closed_lap_fast_kernel(const uint8_t* __restrict__ dgrp, uint16_t* __restrict__ qv,
                          unsigned mode, unsigned pass) {
    __shared__ uint16_t quad[16][4];
    __shared__ unsigned cost[16][17], pick[16];
    const unsigned tid = threadIdx.x, i = tid >> 4, j = tid & 15u;
    unsigned p, l;
    p0_slot(blockIdx.x * 16u + i, mode, pass, p, l);
    const unsigned q = p * 32u + l;
    if (j < 4u) quad[i][j] = qv[q * 4u + j];
    __syncthreads();

    const bool bndL = ((p & 3u) == 0u);
    const bool bndR = ((p & 3u) == 3u);
    const unsigned pL_ev = (!bndL || p >= 4u)  ? (p - 1u) : 3u;
    const unsigned pL_od = !bndL ? (p - 1u)    : ((p <= 24u) ? (p + 7u) : 31u);
    const unsigned pR_ev = (!bndR || p <= 27u) ? (p + 1u) : 28u;
    const unsigned pR_od = !bndR ? (p + 1u)    : ((p >= 7u)  ? (p - 7u) : 0u);

    const unsigned uL_ev = __ldg(qv + (pL_ev * 32u + l) * 4u + 3u);
    const unsigned uL_od = bndL ? __ldg(qv + (pL_od * 32u + l) * 4u + 3u) : uL_ev;
    const unsigned uR_ev = __ldg(qv + (pR_ev * 32u + l) * 4u + 0u);
    const unsigned uR_od = bndR ? __ldg(qv + (pR_od * 32u + l) * 4u + 0u) : uR_ev;

    const uint8_t* rL_ev = dgrp + size_t(uL_ev) * 4096u;
    const uint8_t* rL_od = dgrp + size_t(uL_od) * 4096u;
    const uint8_t* rR_ev = dgrp + size_t(uR_ev) * 4096u;
    const uint8_t* rR_od = dgrp + size_t(uR_od) * 4096u;

    const unsigned v0 = quad[j][0], v3 = quad[j][3];
    const unsigned cL0 = bndL ? (unsigned(__ldg(rL_ev + v0)) + unsigned(__ldg(rL_od + v0)))
                              : (2u * unsigned(__ldg(rL_ev + v0)));
    const unsigned cL3 = bndL ? (unsigned(__ldg(rL_ev + v3)) + unsigned(__ldg(rL_od + v3)))
                              : (2u * unsigned(__ldg(rL_ev + v3)));
    const unsigned cR0 = bndR ? (unsigned(__ldg(rR_ev + v0)) + unsigned(__ldg(rR_od + v0)))
                              : (2u * unsigned(__ldg(rR_ev + v0)));
    const unsigned cR3 = bndR ? (unsigned(__ldg(rR_ev + v3)) + unsigned(__ldg(rR_od + v3)))
                              : (2u * unsigned(__ldg(rR_ev + v3)));

    const unsigned cf = cL0 + cR3;
    const unsigned cr = cL3 + cR0;
    cost[i][j] = (cr < cf) ? ((cr << 3) | 1u) : (cf << 3);
    __syncthreads();
    if (tid < 16u) joint_assign(cost, pick, tid);
    __syncthreads();
    if (j < 4u) {
        const unsigned k = pick[i];
        const bool rev = (cost[i][k] & 1u) != 0u;
        qv[q * 4u + j] = quad[k][rev ? (3u - j) : j];
    }
}

// ============================================================================
// Wave-15 Zero-Overflow <=32-CTA S.side P0 (D_col(W1)) & P4 (Pure D_row(W4))
// 1-Launch Persistent Whole-Quad Hungarian + C(8,4)=70 x 24 Split8 Solvers
//   - Runs inside 96-CTA p123_split8_persistent's 36-SM free pocket (96 + 32 = 128 <= 132 SMs!)
//   - 0 SM overflow, -3 prologue kernel launches, STACK:0 LOCAL:0, L2-coherent par32_ld/st_gpu_u16
// ============================================================================
struct alignas(16) P0PersistWarpBuf {
    uint32_t bestA[70];
    uint32_t bestB[70];
    uint16_t LA0[8], LA3[8], LB0[8], LB3[8];
    uint16_t V[8];
    uint8_t  d8[8][8];
};

template<int N_PASSES = 8, int FIRST_SPLIT8 = 4>
__global__ void __launch_bounds__(256, 2)
p0_split8_persistent_kernel(const uint8_t* __restrict__ dgrp,
                            Workspace* __restrict__ w0_ws,
                            uint16_t* __restrict__ qv) {
    union SharedP0P {
        struct {
            uint16_t quad[16][4];
            unsigned cost[16][17];
            unsigned pick[16];
        } lap;
        P0PersistWarpBuf wbuf[8];
    };
    __shared__ __align__(16) SharedP0P smem;
    __shared__ uint16_t s_q[16];
    __shared__ uint16_t s_ends[16][4];
    __shared__ uint16_t s_pairs[8];

    const unsigned c    = blockIdx.x;
    const unsigned tid  = threadIdx.x;
    const unsigned warp = tid >> 5;
    const unsigned lane = tid & 31u;
    const unsigned i    = tid >> 4;
    const unsigned j    = tid & 15u;

    uint32_t* bar_cnt    = w0_ws->bar_sync + 0u;
    uint32_t* bar_sense  = w0_ws->bar_sync + 32u;
    uint32_t local_sense = 0u;

    #pragma unroll 1
    for (unsigned pass = 0u; pass < unsigned(N_PASSES); ++pass) {
        const unsigned mode = pass & 3u;
        const bool do_split8 = (int(pass) >= FIRST_SPLIT8);
        unsigned p, l;
        p0_slot(c * 16u + i, mode, pass, p, l);
        const unsigned q = p * 32u + l;
        if (j < 4u) smem.lap.quad[i][j] = par32_ld_gpu_u16(qv + q * 4u + j);

        const bool bndL = ((p & 3u) == 0u);
        const bool bndR = ((p & 3u) == 3u);
        const unsigned pL_ev = (!bndL || p >= 4u)  ? (p - 1u) : 3u;
        const unsigned pL_od = !bndL ? (p - 1u)    : ((p <= 24u) ? (p + 7u) : 31u);
        const unsigned pR_ev = (!bndR || p <= 27u) ? (p + 1u) : 28u;
        const unsigned pR_od = !bndR ? (p + 1u)    : ((p >= 7u)  ? (p - 7u) : 0u);

        const unsigned uL_ev = par32_ld_gpu_u16(qv + (pL_ev * 32u + l) * 4u + 3u);
        const unsigned uL_od = bndL ? par32_ld_gpu_u16(qv + (pL_od * 32u + l) * 4u + 3u) : uL_ev;
        const unsigned uR_ev = par32_ld_gpu_u16(qv + (pR_ev * 32u + l) * 4u + 0u);
        const unsigned uR_od = bndR ? par32_ld_gpu_u16(qv + (pR_od * 32u + l) * 4u + 0u) : uR_ev;

        if (do_split8 && j == 0u) {
            s_q[i]       = uint16_t(q);
            s_ends[i][0] = uint16_t(uL_ev);
            s_ends[i][1] = uint16_t(uL_od);
            s_ends[i][2] = uint16_t(uR_ev);
            s_ends[i][3] = uint16_t(uR_od);
        }
        __syncthreads();

        const uint8_t* rL_ev = dgrp + size_t(uL_ev) * 4096u;
        const uint8_t* rL_od = dgrp + size_t(uL_od) * 4096u;
        const uint8_t* rR_ev = dgrp + size_t(uR_ev) * 4096u;
        const uint8_t* rR_od = dgrp + size_t(uR_od) * 4096u;

        const unsigned v0 = smem.lap.quad[j][0], v3 = smem.lap.quad[j][3];
        const unsigned cL0 = bndL ? (unsigned(__ldg(rL_ev + v0)) + unsigned(__ldg(rL_od + v0)))
                                  : (2u * unsigned(__ldg(rL_ev + v0)));
        const unsigned cL3 = bndL ? (unsigned(__ldg(rL_ev + v3)) + unsigned(__ldg(rL_od + v3)))
                                  : (2u * unsigned(__ldg(rL_ev + v3)));
        const unsigned cR0 = bndR ? (unsigned(__ldg(rR_ev + v0)) + unsigned(__ldg(rR_od + v0)))
                                  : (2u * unsigned(__ldg(rR_ev + v0)));
        const unsigned cR3 = bndR ? (unsigned(__ldg(rR_ev + v3)) + unsigned(__ldg(rR_od + v3)))
                                  : (2u * unsigned(__ldg(rR_ev + v3)));

        const unsigned cf = cL0 + cR3;
        const unsigned cr = cL3 + cR0;
        smem.lap.cost[i][j] = (cr < cf) ? ((cr << 3) | 1u) : (cf << 3);
        __syncthreads();
        if (tid < 16u) joint_assign(smem.lap.cost, smem.lap.pick, tid);
        __syncthreads();
        if (j < 4u) {
            const unsigned k = smem.lap.pick[i];
            const bool rev = (smem.lap.cost[i][k] & 1u) != 0u;
            par32_st_gpu_u16(qv + q * 4u + j, smem.lap.quad[k][rev ? (3u - j) : j]);
        }

        if (do_split8) {
            __syncthreads();
            if (tid == 0u) {
                unsigned used_m = 0u;
                for (unsigned pr = 0u; pr < 8u; ++pr) {
                    unsigned ia = __ffs(int(~used_m & 0xffffu)) - 1u;
                    used_m |= (1u << ia);
                    const unsigned ka = smem.lap.pick[ia];
                    const int ca = int(smem.lap.cost[ia][ka] >> 3);
                    int best_d = 0x3fffffff;
                    unsigned best_ib = ia;
                    for (unsigned ib = 0u; ib < 16u; ++ib) {
                        if (!(used_m & (1u << ib))) {
                            const unsigned kb = smem.lap.pick[ib];
                            const int cb = int(smem.lap.cost[ib][kb] >> 3);
                            const int sw = int(smem.lap.cost[ia][kb] >> 3) + int(smem.lap.cost[ib][ka] >> 3) - ca - cb;
                            if (sw < best_d) { best_d = sw; best_ib = ib; }
                        }
                    }
                    used_m |= (1u << best_ib);
                    s_pairs[pr] = uint16_t((ia << 8) | best_ib);
                }
            }
            __syncthreads();

            const unsigned pk = s_pairs[warp];
            const unsigned ia = pk >> 8;
            const unsigned ib = pk & 0xffu;
            const unsigned qA = s_q[ia];
            const unsigned qB = s_q[ib];

            P0PersistWarpBuf& wb = smem.wbuf[warp];
            if (lane < 4u)      wb.V[lane] = par32_ld_gpu_u16(qv + qA * 4u + lane);
            else if (lane < 8u) wb.V[lane] = par32_ld_gpu_u16(qv + qB * 4u + (lane - 4u));
            __syncwarp();

            const unsigned r_lo = lane >> 3;
            const unsigned c_lo = lane & 7u;
            wb.d8[r_lo][c_lo]      = __ldg(dgrp + size_t(wb.V[r_lo])      * 4096u + wb.V[c_lo]);
            wb.d8[r_lo + 4u][c_lo] = __ldg(dgrp + size_t(wb.V[r_lo + 4u]) * 4096u + wb.V[c_lo]);

            if (lane < 8u) {
                const unsigned u_ch = wb.V[lane];
                wb.LA0[lane] = uint16_t(unsigned(__ldg(dgrp + size_t(s_ends[ia][0]) * 4096u + u_ch))
                                      + unsigned(__ldg(dgrp + size_t(s_ends[ia][1]) * 4096u + u_ch)));
                wb.LA3[lane] = uint16_t(unsigned(__ldg(dgrp + size_t(s_ends[ia][2]) * 4096u + u_ch))
                                      + unsigned(__ldg(dgrp + size_t(s_ends[ia][3]) * 4096u + u_ch)));
                wb.LB0[lane] = uint16_t(unsigned(__ldg(dgrp + size_t(s_ends[ib][0]) * 4096u + u_ch))
                                      + unsigned(__ldg(dgrp + size_t(s_ends[ib][1]) * 4096u + u_ch)));
                wb.LB3[lane] = uint16_t(unsigned(__ldg(dgrp + size_t(s_ends[ib][2]) * 4096u + u_ch))
                                      + unsigned(__ldg(dgrp + size_t(s_ends[ib][3]) * 4096u + u_ch)));
            }
            __syncwarp();

            #pragma unroll 1
            for (unsigned m = lane; m < 70u; m += 32u) {
                const uint16_t nib = kSplit8Subsets70[m];
                const uint8_t s0 = uint8_t(nib & 15u);
                const uint8_t s1 = uint8_t((nib >> 4) & 15u);
                const uint8_t s2 = uint8_t((nib >> 8) & 15u);
                const uint8_t s3 = uint8_t((nib >> 12) & 15u);
                uint32_t bA = 0xffffffffu, bB = 0xffffffffu;

                #pragma unroll
                for (unsigned cyc = 0u; cyc < 3u; ++cyc) {
                    const uint8_t y0 = s0;
                    const uint8_t y1 = (cyc == 2u) ? s2 : s1;
                    const uint8_t y2 = (cyc == 0u) ? s2 : ((cyc == 1u) ? s3 : s1);
                    const uint8_t y3 = (cyc == 1u) ? s2 : s3;
                    const unsigned e0 = 2u * unsigned(wb.d8[y0][y1]);
                    const unsigned e1 = 2u * unsigned(wb.d8[y1][y2]);
                    const unsigned e2 = 2u * unsigned(wb.d8[y2][y3]);
                    const unsigned e3 = 2u * unsigned(wb.d8[y3][y0]);

                    auto eval_p0 = [&](const uint16_t* L0, const uint16_t* L3, uint32_t& best) {
                        const unsigned c0 = e0 + e1 + e2 + L0[y0] + L3[y3];
                        const unsigned c1 = e1 + e2 + e3 + L0[y1] + L3[y0];
                        const unsigned c2 = e2 + e3 + e0 + L0[y2] + L3[y1];
                        const unsigned c3 = e3 + e0 + e1 + L0[y3] + L3[y2];
                        const unsigned c4 = e3 + e2 + e1 + L0[y0] + L3[y1];
                        const unsigned c5 = e0 + e3 + e2 + L0[y1] + L3[y2];
                        const unsigned c6 = e1 + e0 + e3 + L0[y2] + L3[y3];
                        const unsigned c7 = e2 + e1 + e0 + L0[y3] + L3[y0];
                        const unsigned b8 = cyc * 8u;
                        best = min(best, min(min(min((c0<<5)|(b8+0u), (c1<<5)|(b8+1u)), min((c2<<5)|(b8+2u), (c3<<5)|(b8+3u))),
                                             min(min((c4<<5)|(b8+4u), (c5<<5)|(b8+5u)), min((c6<<5)|(b8+6u), (c7<<5)|(b8+7u)))));
                    };
                    eval_p0(wb.LA0, wb.LA3, bA);
                    eval_p0(wb.LB0, wb.LB3, bB);
                }
                wb.bestA[m] = bA;
                wb.bestB[m] = bB;
            }
            __syncwarp();

            const unsigned orig_tot =
                (2u * (unsigned(wb.d8[0][1]) + unsigned(wb.d8[1][2]) + unsigned(wb.d8[2][3])) + wb.LA0[0] + wb.LA3[3]) +
                (2u * (unsigned(wb.d8[4][5]) + unsigned(wb.d8[5][6]) + unsigned(wb.d8[6][7])) + wb.LB0[4] + wb.LB3[7]);

            uint32_t my_best = 0xffffffffu;
            #pragma unroll
            for (unsigned k = 0u; k < 3u; ++k) {
                const unsigned m = lane + k * 32u;
                if (m < 70u) {
                    const unsigned tot = (wb.bestA[m] >> 5) + (wb.bestB[69u - m] >> 5);
                    my_best = min(my_best, (tot << 7) | m);
                }
            }
            const uint32_t gbest = __reduce_min_sync(0xffffffffu, my_best);
            if ((gbest >> 7) < orig_tot) {
                const unsigned win_m = gbest & 127u;
                uint8_t a0, a1, a2, a3, b0, b1, b2, b3;
                split8_decode_perm24(kSplit8Subsets70[win_m], wb.bestA[win_m] & 31u, a0, a1, a2, a3);
                split8_decode_perm24(kSplit8Subsets70[69u - win_m], wb.bestB[69u - win_m] & 31u, b0, b1, b2, b3);
                if (lane == 0u) {
                    par32_st_gpu_u16(qv + qA * 4u + 0u, wb.V[a0]);
                    par32_st_gpu_u16(qv + qA * 4u + 1u, wb.V[a1]);
                    par32_st_gpu_u16(qv + qA * 4u + 2u, wb.V[a2]);
                    par32_st_gpu_u16(qv + qA * 4u + 3u, wb.V[a3]);
                    par32_st_gpu_u16(qv + qB * 4u + 0u, wb.V[b0]);
                    par32_st_gpu_u16(qv + qB * 4u + 1u, wb.V[b1]);
                    par32_st_gpu_u16(qv + qB * 4u + 2u, wb.V[b2]);
                    par32_st_gpu_u16(qv + qB * 4u + 3u, wb.V[b3]);
                }
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, int(tid), local_sense);
    }
}

__device__ __forceinline__ unsigned row_cost_p4_fast_coh(
        const uint8_t* __restrict__ rows,
        const uint16_t* __restrict__ p,
        unsigned q, const uint16_t* src) {
    const unsigned left  = (q & ~63u) | ((q + 62u) & 63u);
    const unsigned right = (q & ~63u) | ((q + 2u)  & 63u);
    const unsigned s0 = src[0], s1 = src[1], s2 = src[2], s3 = src[3];
    unsigned arc[4];
    arc[0] = __ldg(rows + size_t(s0) * 4096u + s1);
    arc[1] = __ldg(rows + size_t(s1) * 4096u + s2);
    arc[2] = __ldg(rows + size_t(s2) * 4096u + s3);
    arc[3] = __ldg(rows + size_t(s3) * 4096u + s0);

    unsigned vl[4], vr[4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        vl[i] = par32_ld_gpu_u16(p + left  * 4u + i);
        vr[i] = par32_ld_gpu_u16(p + right * 4u + i);
    }
    unsigned dl[4][4], dr[4][4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const uint8_t* rl = rows + size_t(vl[i]) * 4096u;
        const uint8_t* rr = rows + size_t(vr[i]) * 4096u;
        dl[i][0] = __ldg(rl + s0); dl[i][1] = __ldg(rl + s1); dl[i][2] = __ldg(rl + s2); dl[i][3] = __ldg(rl + s3);
        dr[i][0] = __ldg(rr + s0); dr[i][1] = __ldg(rr + s1); dr[i][2] = __ldg(rr + s2); dr[i][3] = __ldg(rr + s3);
    }
    unsigned link[4][4];
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int im1 = (i + 3) & 3;
        const int ip1 = (i + 1) & 3;
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            link[i][j] = 11u * (dl[im1][j] + dr[ip1][j]) + 3u * (dl[i][j] + dr[i][j]);
        }
    }
    unsigned best = ~0u;
    #pragma unroll
    for (unsigned r = 0u; r < 8u; ++r) {
        unsigned cc = 0u;
        #pragma unroll
        for (unsigned i = 0u; i < 4u; ++i) {
            const unsigned j = (r + ((r & 4u) ? (4u - i) : i)) & 3u;
            const unsigned w = (i == 0u) ? 35u : (i == 1u) ? 31u : (i == 2u) ? 34u : 24u;
            cc += w * arc[(j + ((r & 4u) ? 3u : 0u)) & 3u] + link[i][j];
        }
        const unsigned key = (cc << 3) | r;
        if (key < best) best = key;
    }
    return best;
}

__global__ void __launch_bounds__(256, 2)
p4_row_split8_persistent_kernel(const uint8_t* __restrict__ rows,
                                Workspace* __restrict__ ws,
                                uint16_t* __restrict__ p) {
    union SharedP4S8 {
        struct {
            uint16_t quad[16][4];
            unsigned cost[16][17];
            unsigned pick[16];
        } lap;
        Split8WarpBuf wbuf[8];
    };
    __shared__ __align__(16) SharedP4S8 smem;
    __shared__ uint32_t s_in_cta_pairs[8];

    const unsigned c     = blockIdx.x;
    const unsigned tid   = threadIdx.x;
    const unsigned warp  = tid >> 5;
    const unsigned lane  = tid & 31u;
    const unsigned i16   = tid >> 4;
    const unsigned j16   = tid & 15u;

    uint32_t* bar_cnt    = ws->bar_sync + 3u * 64u + 0u;
    uint32_t* bar_sense  = ws->bar_sync + 3u * 64u + 32u;
    uint32_t local_sense = 0u;

    auto run_warp_split8 = [&](unsigned qA, unsigned qB) {
        Split8WarpBuf& wb = smem.wbuf[warp];
        if (lane < 4u)      wb.V[lane] = par32_ld_gpu_u16(p + qA * 4u + lane);
        else if (lane < 8u) wb.V[lane] = par32_ld_gpu_u16(p + qB * 4u + (lane - 4u));
        __syncwarp();

        const unsigned r_lo = lane >> 3;
        const unsigned c_lo = lane & 7u;
        wb.dr8[r_lo][c_lo]      = __ldg(rows + size_t(wb.V[r_lo])      * 4096u + wb.V[c_lo]);
        wb.dr8[r_lo + 4u][c_lo] = __ldg(rows + size_t(wb.V[r_lo + 4u]) * 4096u + wb.V[c_lo]);

        const unsigned slot_i = r_lo;
        const unsigned va_idx = c_lo;
        const unsigned u_ch   = wb.V[va_idx];

        auto fill_link = [&](unsigned q, uint16_t dst_L[4][8]) {
            const unsigned lq = (q & ~63u) | ((q + 62u) & 63u);
            const unsigned rq = (q & ~63u) | ((q + 2u)  & 63u);
            const unsigned vl_rot = par32_ld_gpu_u16(p + lq * 4u + ((slot_i + 3u) & 3u));
            const unsigned vr_rot = par32_ld_gpu_u16(p + rq * 4u + ((slot_i + 1u) & 3u));
            const unsigned vl_id  = par32_ld_gpu_u16(p + lq * 4u + slot_i);
            const unsigned vr_id  = par32_ld_gpu_u16(p + rq * 4u + slot_i);
            const unsigned rot = unsigned(__ldg(rows + size_t(vl_rot) * 4096u + u_ch))
                               + unsigned(__ldg(rows + size_t(vr_rot) * 4096u + u_ch));
            const unsigned idd = unsigned(__ldg(rows + size_t(vl_id)  * 4096u + u_ch))
                               + unsigned(__ldg(rows + size_t(vr_id)  * 4096u + u_ch));
            dst_L[slot_i][va_idx] = uint16_t(11u * rot + 3u * idd);
        };
        fill_link(qA, wb.LA);
        fill_link(qB, wb.LB);
        __syncwarp();

        #pragma unroll 1
        for (unsigned m = lane; m < 70u; m += 32u) {
            const uint16_t nib = kSplit8Subsets70[m];
            const uint8_t s0 = uint8_t(nib & 15u);
            const uint8_t s1 = uint8_t((nib >> 4) & 15u);
            const uint8_t s2 = uint8_t((nib >> 8) & 15u);
            const uint8_t s3 = uint8_t((nib >> 12) & 15u);
            uint32_t bA = 0xffffffffu, bB = 0xffffffffu;

            #pragma unroll
            for (unsigned cyc = 0u; cyc < 3u; ++cyc) {
                const uint8_t y0 = s0;
                const uint8_t y1 = (cyc == 2u) ? s2 : s1;
                const uint8_t y2 = (cyc == 0u) ? s2 : ((cyc == 1u) ? s3 : s1);
                const uint8_t y3 = (cyc == 1u) ? s2 : s3;
                const unsigned e0 = wb.dr8[y0][y1];
                const unsigned e1 = wb.dr8[y1][y2];
                const unsigned e2 = wb.dr8[y2][y3];
                const unsigned e3 = wb.dr8[y3][y0];

                auto eval_cyc = [&](const uint16_t L[4][8], uint32_t& best) {
                    const unsigned c0 = 35u*e0 + 31u*e1 + 34u*e2 + 24u*e3 + L[0][y0] + L[1][y1] + L[2][y2] + L[3][y3];
                    const unsigned c1 = 35u*e1 + 31u*e2 + 34u*e3 + 24u*e0 + L[0][y1] + L[1][y2] + L[2][y3] + L[3][y0];
                    const unsigned c2 = 35u*e2 + 31u*e3 + 34u*e0 + 24u*e1 + L[0][y2] + L[1][y3] + L[2][y0] + L[3][y1];
                    const unsigned c3 = 35u*e3 + 31u*e0 + 34u*e1 + 24u*e2 + L[0][y3] + L[1][y0] + L[2][y1] + L[3][y2];
                    const unsigned c4 = 35u*e3 + 31u*e2 + 34u*e1 + 24u*e0 + L[0][y0] + L[1][y3] + L[2][y2] + L[3][y1];
                    const unsigned c5 = 35u*e0 + 31u*e3 + 34u*e2 + 24u*e1 + L[0][y1] + L[1][y0] + L[2][y3] + L[3][y2];
                    const unsigned c6 = 35u*e1 + 31u*e0 + 34u*e3 + 24u*e2 + L[0][y2] + L[1][y1] + L[2][y0] + L[3][y3];
                    const unsigned c7 = 35u*e2 + 31u*e1 + 34u*e0 + 24u*e3 + L[0][y3] + L[1][y2] + L[2][y1] + L[3][y0];
                    const unsigned b8 = cyc * 8u;
                    best = min(best, min(min(min((c0<<5)|(b8+0u), (c1<<5)|(b8+1u)), min((c2<<5)|(b8+2u), (c3<<5)|(b8+3u))),
                                         min(min((c4<<5)|(b8+4u), (c5<<5)|(b8+5u)), min((c6<<5)|(b8+6u), (c7<<5)|(b8+7u)))));
                };
                eval_cyc(wb.LA, bA);
                eval_cyc(wb.LB, bB);
            }
            wb.bestA[m] = bA;
            wb.bestB[m] = bB;
        }
        __syncwarp();

        const unsigned orig_tot =
            (35u*wb.dr8[0][1] + 31u*wb.dr8[1][2] + 34u*wb.dr8[2][3] + 24u*wb.dr8[3][0]
             + wb.LA[0][0] + wb.LA[1][1] + wb.LA[2][2] + wb.LA[3][3]) +
            (35u*wb.dr8[4][5] + 31u*wb.dr8[5][6] + 34u*wb.dr8[6][7] + 24u*wb.dr8[7][4]
             + wb.LB[0][4] + wb.LB[1][5] + wb.LB[2][6] + wb.LB[3][7]);

        uint32_t my_best = 0xffffffffu;
        #pragma unroll
        for (unsigned k = 0u; k < 3u; ++k) {
            const unsigned m = lane + k * 32u;
            if (m < 70u) {
                const unsigned tot = (wb.bestA[m] >> 5) + (wb.bestB[69u - m] >> 5);
                my_best = min(my_best, (tot << 7) | m);
            }
        }
        const uint32_t gbest = __reduce_min_sync(0xffffffffu, my_best);
        if ((gbest >> 7) < orig_tot) {
            const unsigned win_m = gbest & 127u;
            uint8_t a0, a1, a2, a3, b0, b1, b2, b3;
            split8_decode_perm24(kSplit8Subsets70[win_m], wb.bestA[win_m] & 31u, a0, a1, a2, a3);
            split8_decode_perm24(kSplit8Subsets70[69u - win_m], wb.bestB[69u - win_m] & 31u, b0, b1, b2, b3);
            if (lane == 0u) {
                par32_st_gpu_u16(p + qA * 4u + 0u, wb.V[a0]);
                par32_st_gpu_u16(p + qA * 4u + 1u, wb.V[a1]);
                par32_st_gpu_u16(p + qA * 4u + 2u, wb.V[a2]);
                par32_st_gpu_u16(p + qA * 4u + 3u, wb.V[a3]);
                par32_st_gpu_u16(p + qB * 4u + 0u, wb.V[b0]);
                par32_st_gpu_u16(p + qB * 4u + 1u, wb.V[b1]);
                par32_st_gpu_u16(p + qB * 4u + 2u, wb.V[b2]);
                par32_st_gpu_u16(p + qB * 4u + 3u, wb.V[b3]);
            }
        }
        __syncwarp();
    };

    auto run_lap_pass = [&](bool xcolor, unsigned a0, unsigned a1, bool post_split8) {
        if (!xcolor || c < 16u) {
            const unsigned q = xcolor ? joint_slot_xcolor(c * 16u + i16, a0, a1)
                                      : joint_slot(c * 16u + i16, a0, a1);
            if (j16 < 4u) smem.lap.quad[i16][j16] = par32_ld_gpu_u16(p + q * 4u + j16);
            __syncthreads();
            smem.lap.cost[i16][j16] = row_cost_p4_fast_coh(rows, p, q, smem.lap.quad[j16]);
            __syncthreads();
            if (tid < 16u) joint_assign(smem.lap.cost, smem.lap.pick, tid);
            __syncthreads();
            if (j16 < 4u) {
                const unsigned k = smem.lap.pick[i16];
                const unsigned r = smem.lap.cost[i16][k] & 7u;
                const uint16_t v = smem.lap.quad[k][(r + ((r & 4u) ? (4u - j16) : j16)) & 3u];
                par32_st_gpu_u16(p + q * 4u + j16, v);
            }
            if (post_split8 && !xcolor) {
                __syncthreads();
                if (tid == 0u) {
                    unsigned used_m = 0u;
                    for (unsigned pr = 0u; pr < 8u; ++pr) {
                        unsigned ia = __ffs(int(~used_m & 0xffffu)) - 1u;
                        used_m |= (1u << ia);
                        const unsigned ka = smem.lap.pick[ia];
                        const int ca = int(smem.lap.cost[ia][ka] >> 3);
                        int best_d = 0x3fffffff;
                        unsigned best_ib = ia;
                        for (unsigned ib = 0u; ib < 16u; ++ib) {
                            if (!(used_m & (1u << ib))) {
                                const unsigned kb = smem.lap.pick[ib];
                                const int cb = int(smem.lap.cost[ib][kb] >> 3);
                                const int sw = int(smem.lap.cost[ia][kb] >> 3) + int(smem.lap.cost[ib][ka] >> 3) - ca - cb;
                                if (sw < best_d) { best_d = sw; best_ib = ib; }
                            }
                        }
                        used_m |= (1u << best_ib);
                        const unsigned qA = joint_slot(c * 16u + ia, a0, a1);
                        const unsigned qB = joint_slot(c * 16u + best_ib, a0, a1);
                        s_in_cta_pairs[pr] = (qA << 16) | qB;
                    }
                }
                __syncthreads();
                const uint32_t pk = s_in_cta_pairs[warp];
                run_warp_split8(pk >> 16, pk & 0xffffu);
            }
        }
        par32_layer_barrier(bar_cnt, bar_sense, int(tid), local_sense);
    };

    auto run_topo_split8 = [&](unsigned color, unsigned mode) {
        const unsigned w256  = c * 8u + warp;
        const unsigned cp    = w256 >> 4;
        const unsigned par   = (w256 >> 3) & 1u;
        const unsigned idx8  = w256 & 7u;
        const unsigned s_odd = (color ^ par) & 1u;
        const unsigned s0    = (((idx8 * 2u + (mode & 1u)) & 15u) << 1) | s_odd;
        const unsigned s1    = (s0 + 2u) & 31u;
        const unsigned qA    = (cp << 6) | (s0 << 1) | par;
        const unsigned qB    = (cp << 6) | (s1 << 1) | par;
        run_warp_split8(qA, qB);
        par32_layer_barrier(bar_cnt, bar_sense, int(tid), local_sense);
    };

    for (unsigned pass = 0u; pass < 2u; ++pass)
        for (unsigned col = 0u; col < 2u; ++col)
            run_lap_pass(false, col, pass, pass == 1u);
    for (unsigned ph = 0u; ph < 4u; ++ph)
        run_lap_pass(true, ph, 0u, false);
    for (unsigned col = 0u; col < 2u; ++col)
        run_topo_split8(col, 0u);
    for (unsigned ph = 0u; ph < 4u; ++ph)
        run_lap_pass(true, ph, 1u, false);
    for (unsigned col = 0u; col < 2u; ++col)
        run_lap_pass(false, col, 2u, true);
    for (unsigned col = 0u; col < 2u; ++col)
        run_lap_pass(false, col, 3u, false);
}

inline bool query_p04_side_ok(int sm_count) {
    int a0 = 0, a4 = 0;
    const cudaError_t e0 = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &a0, p0_split8_persistent_kernel<8, 4>, 256, 0);
    const cudaError_t e4 = cudaOccupancyMaxActiveBlocksPerMultiprocessor(
        &a4, p4_row_split8_persistent_kernel, 256, 0);
    return (e0 == cudaSuccess) && (e4 == cudaSuccess) && (a0 * sm_count >= 32) && (a4 * sm_count >= 32);
}

inline void launch_p0_split8_persistent(const uint8_t* dgrp, Workspace* w0_ws, uint16_t* qv,
                                        bool ok32, cudaStream_t st) {
    if (ok32) {
        cudaMemsetAsync(w0_ws->bar_sync, 0, 64u * sizeof(uint32_t), st);
        p0_split8_persistent_kernel<8, 4><<<32, 256, 0, st>>>(dgrp, w0_ws, qv);
    } else {
        for (unsigned pass = 0u; pass < 6u; ++pass)
            p0_closed_lap_fast_kernel<<<32, 256, 0, st>>>(dgrp, qv, pass & 3u, pass);
    }
}

inline void launch_p4_row_split8_persistent(const uint8_t* rows_w4, Workspace* ws, uint16_t* p4,
                                            bool ok32, cudaStream_t st) {
    if (ok32) {
        cudaMemsetAsync(ws->bar_sync + 3u * 64u, 0, 64u * sizeof(uint32_t), st);
        p4_row_split8_persistent_kernel<<<32, 256, 0, st>>>(rows_w4, ws, p4);
    }
}

} // namespace tpow_parc4
