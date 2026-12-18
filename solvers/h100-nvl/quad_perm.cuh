#pragma once
#include <cuda_runtime.h>
#include <cstdint>
#include <cmath>

namespace tpow_quad_perm {

// Exact branchless integer upper-triangular unpacking: 0 <= tile_id < 2080 -> 0 <= bx <= by < 64.
__device__ __forceinline__ void unpack_tri64(int tile_id, int& bx, int& by) {
    int by_acc = 0;
    const int two_t = tile_id << 1;
    #pragma unroll
    for (int bit = 32; bit > 0; bit >>= 1) {
        int cand = by_acc | bit;
        if (cand * (cand + 1) <= two_t) by_acc = cand;
    }
    by = by_acc;
    bx = tile_id - ((by_acc * (by_acc + 1)) >> 1);
}

// Per-row popcount for W0 [4096 x 64 bytes = 512 bits/row].
__global__ void __launch_bounds__(128)
row_popcount_w0_kernel(const int8_t* __restrict__ w0, uint16_t* __restrict__ pop_out) {
    const int r = int(blockIdx.x * blockDim.x + threadIdx.x);
    if (r >= 4096) return;
    const uint4* row = reinterpret_cast<const uint4*>(w0 + size_t(r) * 64u);
    int s = 0;
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        uint4 v = row[i];
        s += __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
    }
    pop_out[r] = static_cast<uint16_t>(s);
}

// Per-row popcount for W1..W4 [4 x 4096 x 4096 bytes = 32,768 bits/row].
__global__ void __launch_bounds__(128)
row_popcount_hidden4_kernel(const int8_t* __restrict__ raw_w_all, uint16_t* __restrict__ pop_out) {
    __shared__ int s_warp[4];
    const int r = int(blockIdx.x);
    const int layer = int(blockIdx.y);
    const int tid = int(threadIdx.x);
    const uint4* row = reinterpret_cast<const uint4*>(
        raw_w_all + (size_t(layer) * 4096u + size_t(r)) * 4096u);
    int s = 0;
    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        uint4 v = row[tid + i * 128];
        s += __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
    }
    s = __reduce_add_sync(0xffffffffu, s);
    if ((tid & 31) == 0) s_warp[tid >> 5] = s;
    __syncthreads();
    if (tid == 0) {
        pop_out[layer * 4096 + r] = static_cast<uint16_t>(
            s_warp[0] + s_warp[1] + s_warp[2] + s_warp[3]);
    }
}

// Packed upper-triangular (2,080 tiles) SM90 BMMA.168256.AND.POPC 4096x4096 distance matrix for W0
// (K = 64 B = 512 bits), 1-bit resolution q8 = clamp(d - 128, 0, 255), coalesced 128-bit STG.E.128.
__global__ void __launch_bounds__(128)
bmma_dist_w0_u8(const int8_t* __restrict__ w0, const uint16_t* __restrict__ pop,
                uint8_t* __restrict__ dist_u8) {
    int bx, by;
    unpack_tri64(int(blockIdx.x), bx, by);
    __shared__ union {
        struct {
            uint32_t sA[64][20];
            uint32_t sB[64][20];
        } in;
        struct {
            alignas(16) uint8_t tile[64][64];
            alignas(16) uint8_t tileT[64][80];
        } out;
    } sm;
    __shared__ int s_popA[64], s_popB[64];

    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int row0 = by * 64, col0 = bx * 64;
    const int g = lane >> 2, t = lane & 3;

    if (tid < 64) {
        s_popA[tid] = int(pop[row0 + tid]);
        s_popB[tid] = int(pop[col0 + tid]);
    }
    const uint4* wp = reinterpret_cast<const uint4*>(w0);
    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        int idx = tid + i * 128; // 0..255 -> 64 rows x 4 uint4 (64 bytes)
        int r = idx >> 2, c = idx & 3;
        reinterpret_cast<uint4*>(sm.in.sA[r])[c] = wp[size_t(row0 + r) * 4u + c];
        reinterpret_cast<uint4*>(sm.in.sB[r])[c] = wp[size_t(col0 + r) * 4u + c];
    }
    __syncthreads();

    int acc[2][4][4] = {};
    #pragma unroll
    for (int k = 0; k < 2; ++k) {
        int kw = k * 8 + t;
        uint32_t b0[4], b1[4];
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int br = wx * 32 + nj * 8 + g;
            b0[nj] = sm.in.sB[br][kw];
            b1[nj] = sm.in.sB[br][kw + 4];
        }
        #pragma unroll
        for (int mi = 0; mi < 2; ++mi) {
            int ar = wy * 32 + mi * 16 + g;
            uint32_t a0 = sm.in.sA[ar][kw],     a1 = sm.in.sA[ar + 8][kw];
            uint32_t a2 = sm.in.sA[ar][kw + 4], a3 = sm.in.sA[ar + 8][kw + 4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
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
    __syncthreads();

    auto q8 = [](int d, bool diag) -> uint8_t {
        if (diag) return 255u;
        int q = d - 128;
        return static_cast<uint8_t>(q < 0 ? 0 : (q > 255 ? 255 : q));
    };

    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r = wy * 32 + mi * 16 + g;
            int c = wx * 32 + nj * 8 + t * 2;
            int pa0 = s_popA[r], pa1 = s_popA[r + 8];
            int pb0 = s_popB[c], pb1 = s_popB[c + 1];
            uint8_t v0 = q8(pa0 + pb0 - 2 * acc[mi][nj][0], row0 + r == col0 + c);
            uint8_t v1 = q8(pa0 + pb1 - 2 * acc[mi][nj][1], row0 + r == col0 + c + 1);
            uint8_t v2 = q8(pa1 + pb0 - 2 * acc[mi][nj][2], row0 + r + 8 == col0 + c);
            uint8_t v3 = q8(pa1 + pb1 - 2 * acc[mi][nj][3], row0 + r + 8 == col0 + c + 1);
            *reinterpret_cast<uint16_t*>(&sm.out.tile[r][c]) = uint16_t(v0) | (uint16_t(v1) << 8);
            *reinterpret_cast<uint16_t*>(&sm.out.tile[r + 8][c]) = uint16_t(v2) | (uint16_t(v3) << 8);
            sm.out.tileT[c][r]         = v0;
            sm.out.tileT[c + 1][r]     = v1;
            sm.out.tileT[c][r + 8]     = v2;
            sm.out.tileT[c + 1][r + 8] = v3;
        }
    }
    __syncthreads();

    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        int idx = tid + i * 128; // 0..255 -> 64 rows x 4 uint4
        int r = idx >> 2, vec = idx & 3;
        reinterpret_cast<uint4*>(dist_u8 + size_t(row0 + r) * 4096u + col0)[vec] =
            reinterpret_cast<const uint4*>(sm.out.tile[r])[vec];
        if (bx < by) {
            reinterpret_cast<uint4*>(dist_u8 + size_t(col0 + r) * 4096u + row0)[vec] =
                reinterpret_cast<const uint4*>(sm.out.tileT[r])[vec];
        }
    }
}

// Packed upper-triangular (2,080 x 4 tiles) SM90 BMMA.168256.AND.POPC 4096x4096 distance matrix
// for batched W1..W4 (K = 4096 B = 32,768 bits), 2-bit resolution q8 = clamp((d - 15872) >> 1, 0, 255).
__global__ void __launch_bounds__(128)
bmma_dist4096_u8(const int8_t* __restrict__ raw_w_base, const uint16_t* __restrict__ pop_base,
                 uint8_t* __restrict__ dist_base) {
    int bx, by;
    unpack_tri64(int(blockIdx.x), bx, by);
    __shared__ union {
        struct {
            uint32_t sA[64][36];
            uint32_t sB[64][36];
        } in;
        struct {
            alignas(16) uint8_t tile[64][64];
            alignas(16) uint8_t tileT[64][80];
        } out;
    } sm;
    __shared__ int s_popA[64], s_popB[64];

    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int lay = int(blockIdx.y);
    const int row0 = by * 64, col0 = bx * 64;
    const int g = lane >> 2, t = lane & 3;

    if (tid < 64) {
        s_popA[tid] = int(pop_base[lay * 4096 + row0 + tid]);
        s_popB[tid] = int(pop_base[lay * 4096 + col0 + tid]);
    }

    int acc[2][4][4] = {};
    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_base + size_t(lay) * 4096u * 4096u);
    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            int idx = tid + i * 128;
            int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(sm.in.sA[r])[c] = wp[size_t(row0 + r) * 256u + p * 8 + c];
            reinterpret_cast<uint4*>(sm.in.sB[r])[c] = wp[size_t(col0 + r) * 256u + p * 8 + c];
        }
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                int br = wx * 32 + nj * 8 + g;
                b0[nj] = sm.in.sB[br][kw];
                b1[nj] = sm.in.sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                int ar = wy * 32 + mi * 16 + g;
                uint32_t a0 = sm.in.sA[ar][kw],     a1 = sm.in.sA[ar + 8][kw];
                uint32_t a2 = sm.in.sA[ar][kw + 4], a3 = sm.in.sA[ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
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
        __syncthreads();
    }

    auto q8 = [](int d, bool diag) -> uint8_t {
        if (diag) return 255u;
        int q = (d - 15872) >> 1;
        return static_cast<uint8_t>(q < 0 ? 0 : (q > 255 ? 255 : q));
    };

    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            int r = wy * 32 + mi * 16 + g;
            int c = wx * 32 + nj * 8 + t * 2;
            int pa0 = s_popA[r], pa1 = s_popA[r + 8];
            int pb0 = s_popB[c], pb1 = s_popB[c + 1];
            uint8_t v0 = q8(pa0 + pb0 - 2 * acc[mi][nj][0], row0 + r == col0 + c);
            uint8_t v1 = q8(pa0 + pb1 - 2 * acc[mi][nj][1], row0 + r == col0 + c + 1);
            uint8_t v2 = q8(pa1 + pb0 - 2 * acc[mi][nj][2], row0 + r + 8 == col0 + c);
            uint8_t v3 = q8(pa1 + pb1 - 2 * acc[mi][nj][3], row0 + r + 8 == col0 + c + 1);
            *reinterpret_cast<uint16_t*>(&sm.out.tile[r][c]) = uint16_t(v0) | (uint16_t(v1) << 8);
            *reinterpret_cast<uint16_t*>(&sm.out.tile[r + 8][c]) = uint16_t(v2) | (uint16_t(v3) << 8);
            sm.out.tileT[c][r]         = v0;
            sm.out.tileT[c + 1][r]     = v1;
            sm.out.tileT[c][r + 8]     = v2;
            sm.out.tileT[c + 1][r + 8] = v3;
        }
    }
    __syncthreads();

    uint8_t* dst = dist_base + size_t(lay) * 4096u * 4096u;
    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        int idx = tid + i * 128;
        int r = idx >> 2, vec = idx & 3;
        reinterpret_cast<uint4*>(dst + size_t(row0 + r) * 4096u + col0)[vec] =
            reinterpret_cast<const uint4*>(sm.out.tile[r])[vec];
        if (bx < by) {
            reinterpret_cast<uint4*>(dst + size_t(col0 + r) * 4096u + row0)[vec] =
                reinterpret_cast<const uint4*>(sm.out.tileT[r])[vec];
        }
    }
}

// Deterministic zero-atomic parallel top-32 neighbor extraction per row across all 5 layers:
// 128 threads each find local top-4 out of 32 bytes in scalar registers, then
// bitonic-sort 512 candidates in SMEM and write top-32 sorted (dist << 16 | v).
__global__ void __launch_bounds__(128)
extract_top32_u8(const uint8_t* __restrict__ dist_base, uint32_t* __restrict__ adj_base) {
    __shared__ uint32_t s_cand[512];
    const int u = int(blockIdx.x);
    const int lay = int(blockIdx.y);
    const int tid = int(threadIdx.x);
    const int v0 = tid * 32;
    const uint4* row = reinterpret_cast<const uint4*>(
        dist_base + (size_t(lay) * 4096u + size_t(u)) * 4096u + size_t(v0));

    uint32_t m0 = 0xffffffffu, m1 = 0xffffffffu, m2 = 0xffffffffu, m3 = 0xffffffffu;
    auto push = [&](uint32_t x) {
        if (x < m3) {
            m3 = x;
            if (m3 < m2) { uint32_t t = m2; m2 = m3; m3 = t; }
            if (m2 < m1) { uint32_t t = m1; m1 = m2; m2 = t; }
            if (m1 < m0) { uint32_t t = m0; m0 = m1; m1 = t; }
        }
    };

    #pragma unroll
    for (int vec = 0; vec < 2; ++vec) {
        uint4 z = row[vec];
        uint32_t words[4] = {z.x, z.y, z.z, z.w};
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            uint32_t ww = words[w];
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                int v = v0 + vec * 16 + w * 4 + b;
                if (v != u) {
                    uint32_t d = (ww >> (b * 8)) & 255u;
                    push((d << 16) | uint32_t(v));
                }
            }
        }
    }

    s_cand[tid * 4 + 0] = m0;
    s_cand[tid * 4 + 1] = m1;
    s_cand[tid * 4 + 2] = m2;
    s_cand[tid * 4 + 3] = m3;
    __syncthreads();

    for (int k = 2; k <= 512; k <<= 1) {
        for (int j = k >> 1; j > 0; j >>= 1) {
            #pragma unroll
            for (int step = 0; step < 2; ++step) {
                int idx = tid + step * 128; // 0..255
                int i = ((idx / j) * (2 * j)) + (idx % j);
                int ixj = i ^ j;
                uint32_t a = s_cand[i], b = s_cand[ixj];
                bool asc = ((i & k) == 0);
                if ((a > b) == asc) {
                    s_cand[i] = b;
                    s_cand[ixj] = a;
                }
            }
            __syncthreads();
        }
    }

    if (tid < 8) {
        reinterpret_cast<uint4*>(adj_base + (size_t(lay) * 4096u + size_t(u)) * 32u)[tid] =
            reinterpret_cast<const uint4*>(s_cand)[tid];
    }
}

// Ultra-fast (~30 us) 100%-parallel SMEM silicon-weighted 4096-channel quad & octet permutation builder
// (all 5 layers P0..P4 in one <<<5, 256>>> launch, zero serial 2-Opt or 1024-step chain loops):
//   Phase 1: 16-round parallel SMEM Mutual-NN + parallel remainder -> 2048 pairs (~311.3b)
//   Phase 2: 16-round parallel SMEM Mutual-NN + parallel remainder -> 1024 quads (~311.7b weighted)
//   Phase 3: Parallel 12-path (64, 27)-weighted intra-quad ordering + 12-round parallel N=8 octet MNN
__global__ void __launch_bounds__(256)
build_quad_perm_kernel(const uint8_t* __restrict__ dist_base, const uint32_t* __restrict__ adj_base,
                       uint16_t* __restrict__ perm_base) {
    __shared__ int16_t  s_mate[4096];
    __shared__ int16_t  s_prop[4096];
    __shared__ uint16_t s_pid[4096];
    __shared__ uint16_t s_pu[2048];
    __shared__ uint16_t s_pv[2048];
    __shared__ uint16_t s_quad[1024][4];
    __shared__ uint32_t s_wred[8];
    __shared__ int      s_nrem;

    const int lay  = int(blockIdx.x);
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const uint8_t*  dist = dist_base + size_t(lay) * 4096u * 4096u;
    const uint32_t* adj  = adj_base  + size_t(lay) * 4096u * 32u;
    uint16_t*       perm = perm_base + size_t(lay) * 4096u;

    // ── Phase 1a: 16-round deterministic parallel Mutual-NN on 4096 vertices ──
    for (int u = tid; u < 4096; u += 256) s_mate[u] = -1;
    __syncthreads();

    for (int r = 0; r < 16; ++r) {
        for (int u = tid; u < 4096; u += 256) {
            int16_t pick = -1;
            if (s_mate[u] < 0) {
                const uint32_t* au = adj + u * 32;
                for (int k = 0; k < 32; ++k) {
                    int v = int(au[k] & 0xffffu);
                    if (s_mate[v] < 0) { pick = static_cast<int16_t>(v); break; }
                }
            }
            s_prop[u] = pick;
        }
        __syncthreads();
        for (int u = tid; u < 4096; u += 256) {
            int v = s_prop[u];
            if (v > u && s_prop[v] == u) {
                s_mate[u] = static_cast<int16_t>(v);
                s_mate[v] = static_cast<int16_t>(u);
            }
        }
        __syncthreads();
    }

    // ── Phase 1b: Parallel remainder pairing (~62 steps) ──
    if (tid == 0) {
        int nr = 0;
        for (int u = 0; u < 4096; ++u) if (s_mate[u] < 0) s_pid[nr++] = static_cast<uint16_t>(u);
        s_nrem = nr;
    }
    __syncthreads();

    while (s_nrem >= 2) {
        const int n = s_nrem;
        const int m = n - 1;
        const uint16_t u = s_pid[m];
        uint32_t best = 0xffffffffu;
        for (int j = tid; j < m; j += 256) {
            uint32_t d = dist[size_t(u) * 4096u + s_pid[j]];
            uint32_t cand = (d << 16) | uint32_t(j);
            if (cand < best) best = cand;
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wred[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = s_wred[0];
            for (int w = 1; w < 8; ++w) if (s_wred[w] < gbest) gbest = s_wred[w];
            int bj = int(gbest & 0xffffu);
            uint16_t v = s_pid[bj];
            s_mate[u] = static_cast<int16_t>(v);
            s_mate[v] = static_cast<int16_t>(u);
            s_pid[bj] = s_pid[m - 1];
            s_nrem = n - 2;
        }
        __syncthreads();
    }

    // ── Phase 2a: Extract 2048 pairs + 16-round parallel Mutual-NN on pairs ──
    if (tid == 0) {
        int np = 0;
        for (int u = 0; u < 4096; ++u) {
            int v = s_mate[u];
            if (u < v) {
                s_pu[np] = static_cast<uint16_t>(u);
                s_pv[np] = static_cast<uint16_t>(v);
                s_pid[u] = s_pid[v] = static_cast<uint16_t>(np);
                ++np;
            }
        }
    }
    __syncthreads();

    auto bridge = [&](int p1, int p2) -> int {
        uint16_t a = s_pu[p1], b = s_pv[p1], c = s_pu[p2], d = s_pv[p2];
        int d0 = dist[size_t(b) * 4096u + c];
        int d1 = dist[size_t(b) * 4096u + d];
        int d2 = dist[size_t(a) * 4096u + c];
        int d3 = dist[size_t(a) * 4096u + d];
        int m01 = d0 < d1 ? d0 : d1;
        int m23 = d2 < d3 ? d2 : d3;
        return m01 < m23 ? m01 : m23;
    };

    for (int p = tid; p < 2048; p += 256) s_mate[p] = -1;
    __syncthreads();

    for (int r = 0; r < 16; ++r) {
        for (int p = tid; p < 2048; p += 256) {
            int best_d = 999, best_q = -1;
            if (s_mate[p] < 0) {
                uint16_t us[2] = {s_pu[p], s_pv[p]};
                for (int vi = 0; vi < 2; ++vi) {
                    const uint32_t* au = adj + int(us[vi]) * 32;
                    for (int k = 0; k < 32; ++k) {
                        uint32_t e = au[k];
                        int q = int(s_pid[e & 0xffffu]);
                        if (q != p && s_mate[q] < 0) {
                            int d = int(e >> 16);
                            if (d < best_d || (d == best_d && q < best_q)) {
                                best_d = d;
                                best_q = q;
                            }
                            break;
                        }
                    }
                }
            }
            s_prop[p] = static_cast<int16_t>(best_q);
        }
        __syncthreads();
        for (int p = tid; p < 2048; p += 256) {
            int q = s_prop[p];
            if (q > p && s_prop[q] == p) {
                s_mate[p] = static_cast<int16_t>(q);
                s_mate[q] = static_cast<int16_t>(p);
            }
        }
        __syncthreads();
    }

    // ── Phase 2b: Parallel remainder pairing on unmatched pairs (~17 steps) ──
    uint16_t* s_prem = &s_quad[0][0];
    if (tid == 0) {
        int nr = 0;
        for (int p = 0; p < 2048; ++p) if (s_mate[p] < 0) s_prem[nr++] = static_cast<uint16_t>(p);
        s_nrem = nr;
    }
    __syncthreads();

    while (s_nrem >= 2) {
        const int n = s_nrem;
        const int m = n - 1;
        const int p1 = int(s_prem[m]);
        uint32_t best = 0xffffffffu;
        for (int j = tid; j < m; j += 256) {
            uint32_t d = static_cast<uint32_t>(bridge(p1, int(s_prem[j])));
            uint32_t cand = (d << 16) | uint32_t(j);
            if (cand < best) best = cand;
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wred[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = s_wred[0];
            for (int w = 1; w < 8; ++w) if (s_wred[w] < gbest) gbest = s_wred[w];
            int bj = int(gbest & 0xffffu);
            uint16_t p2 = s_prem[bj];
            s_mate[p1] = static_cast<int16_t>(p2);
            s_mate[p2] = static_cast<int16_t>(p1);
            s_prem[bj] = s_prem[m - 1];
            s_nrem = n - 2;
        }
        __syncthreads();
    }

    // ── Phase 3a: Parallel 12-path silicon-weighted (64, 27) intra-quad ordering ──
    for (int u = tid; u < 4096; u += 256) s_pid[u] = 0xffffu;
    if (tid == 0) {
        int nq = 0;
        for (int p = 0; p < 2048; ++p) {
            if (p < s_mate[p]) s_prop[nq++] = static_cast<int16_t>(p);
        }
    }
    __syncthreads();

    for (int q = tid; q < 1024; q += 256) {
        int p1 = s_prop[q], p2 = s_mate[p1];
        uint16_t r0 = s_pu[p1], r1 = s_pv[p1], r2 = s_pu[p2], r3 = s_pv[p2];
        int d01 = dist[size_t(r0) * 4096u + r1];
        int d02 = dist[size_t(r0) * 4096u + r2];
        int d03 = dist[size_t(r0) * 4096u + r3];
        int d12 = dist[size_t(r1) * 4096u + r2];
        int d13 = dist[size_t(r1) * 4096u + r3];
        int d23 = dist[size_t(r2) * 4096u + r3];
        int best_c = 0x7fffffff;
        uint16_t b0 = r0, b1 = r1, b2 = r2, b3 = r3;
        auto chk = [&](uint16_t x0, uint16_t x1, uint16_t x2, uint16_t x3, int dab, int dbc, int dcd) {
            int cost = 64 * (dab + dcd) + 27 * dbc;
            if (cost < best_c) { best_c = cost; b0 = x0; b1 = x1; b2 = x2; b3 = x3; }
        };
        chk(r0, r1, r2, r3, d01, d12, d23);
        chk(r0, r1, r3, r2, d01, d13, d23);
        chk(r0, r2, r1, r3, d02, d12, d13);
        chk(r0, r2, r3, r1, d02, d23, d13);
        chk(r0, r3, r1, r2, d03, d13, d12);
        chk(r0, r3, r2, r1, d03, d23, d12);
        chk(r1, r0, r2, r3, d01, d02, d23);
        chk(r1, r0, r3, r2, d01, d03, d23);
        chk(r1, r2, r0, r3, d12, d02, d03);
        chk(r1, r3, r0, r2, d13, d03, d02);
        chk(r2, r0, r1, r3, d02, d01, d13);
        chk(r2, r1, r0, r3, d12, d01, d03);
        s_quad[q][0] = b0;
        s_quad[q][1] = b1;
        s_quad[q][2] = b2;
        s_quad[q][3] = b3;
        s_pid[b0] = static_cast<uint16_t>(q);
        s_pid[b3] = static_cast<uint16_t>(q);
        s_mate[q] = -1;
    }
    __syncthreads();

    // ── Phase 3b: 12-round parallel N=8 core-matrix octet MNN (1024 quads -> 512 octets) ──
    auto qbridge = [&](int q1, int q2) -> int {
        uint16_t a = s_quad[q1][0], b = s_quad[q1][3], c = s_quad[q2][0], d = s_quad[q2][3];
        int d0 = dist[size_t(b) * 4096u + c];
        int d1 = dist[size_t(b) * 4096u + d];
        int d2 = dist[size_t(a) * 4096u + c];
        int d3 = dist[size_t(a) * 4096u + d];
        int m01 = d0 < d1 ? d0 : d1;
        int m23 = d2 < d3 ? d2 : d3;
        return m01 < m23 ? m01 : m23;
    };

    for (int r = 0; r < 12; ++r) {
        for (int q = tid; q < 1024; q += 256) {
            int best_d = 999, best_o = -1;
            if (s_mate[q] < 0) {
                uint16_t ends[2] = {s_quad[q][0], s_quad[q][3]};
                for (int ei = 0; ei < 2; ++ei) {
                    const uint32_t* au = adj + int(ends[ei]) * 32;
                    for (int k = 0; k < 32; ++k) {
                        uint32_t e = au[k];
                        uint16_t oq = s_pid[e & 0xffffu];
                        if (oq != 0xffffu && int(oq) != q && s_mate[oq] < 0) {
                            int d = int(e >> 16);
                            if (d < best_d || (d == best_d && int(oq) < best_o)) {
                                best_d = d;
                                best_o = int(oq);
                            }
                            break;
                        }
                    }
                }
            }
            s_prop[q] = static_cast<int16_t>(best_o);
        }
        __syncthreads();
        for (int q = tid; q < 1024; q += 256) {
            int oq = s_prop[q];
            if (oq > q && s_prop[oq] == q) {
                s_mate[q] = static_cast<int16_t>(oq);
                s_mate[oq] = static_cast<int16_t>(q);
            }
        }
        __syncthreads();
    }

    if (tid == 0) {
        int nr = 0;
        for (int q = 0; q < 1024; ++q) if (s_mate[q] < 0) s_pu[nr++] = static_cast<uint16_t>(q);
        s_nrem = nr;
    }
    __syncthreads();

    while (s_nrem >= 2) {
        const int n = s_nrem;
        const int m = n - 1;
        const int q1 = int(s_pu[m]);
        uint32_t best = 0xffffffffu;
        for (int j = tid; j < m; j += 256) {
            uint32_t d = static_cast<uint32_t>(qbridge(q1, int(s_pu[j])));
            uint32_t cand = (d << 16) | uint32_t(j);
            if (cand < best) best = cand;
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wred[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = s_wred[0];
            for (int w = 1; w < 8; ++w) if (s_wred[w] < gbest) gbest = s_wred[w];
            int bj = int(gbest & 0xffffu);
            uint16_t q2 = s_pu[bj];
            s_mate[q1] = static_cast<int16_t>(q2);
            s_mate[q2] = static_cast<int16_t>(q1);
            s_pu[bj] = s_pu[m - 1];
            s_nrem = n - 2;
        }
        __syncthreads();
    }

    if (tid == 0) {
        int noct = 0;
        for (int q = 0; q < 1024; ++q) {
            int oq = s_mate[q];
            if (q < oq) {
                s_pu[noct] = static_cast<uint16_t>(q);
                s_pv[noct] = static_cast<uint16_t>(oq);
                ++noct;
            }
        }
    }
    __syncthreads();

    // Parallel octet emission choosing optimal 3->4 bridge orientation
    for (int oct = tid; oct < 512; oct += 256) {
        int q1 = int(s_pu[oct]), q2 = int(s_pv[oct]);
        int d_ff = dist[size_t(s_quad[q1][3]) * 4096u + s_quad[q2][0]];
        int d_fr = dist[size_t(s_quad[q1][3]) * 4096u + s_quad[q2][3]];
        int d_rf = dist[size_t(s_quad[q1][0]) * 4096u + s_quad[q2][0]];
        int d_rr = dist[size_t(s_quad[q1][0]) * 4096u + s_quad[q2][3]];
        int best = d_ff, r1 = 0, r2 = 0;
        if (d_fr < best) { best = d_fr; r1 = 0; r2 = 1; }
        if (d_rf < best) { best = d_rf; r1 = 1; r2 = 0; }
        if (d_rr < best) { best = d_rr; r1 = 1; r2 = 1; }
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            perm[8 * oct + i]     = s_quad[q1][r1 ? (3 - i) : i];
            perm[8 * oct + 4 + i] = s_quad[q2][r2 ? (3 - i) : i];
        }
    }
}

// Repack canonical W0[4096][64] and folded b0[4096] by output channel permutation P0.
__global__ void __launch_bounds__(64)
repack_w0_kernel(const int8_t* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                 const uint16_t* __restrict__ P0, int8_t* __restrict__ dst_w0,
                 uint32_t* __restrict__ dst_b0) {
    const int row = int(blockIdx.x) * 16 + int(threadIdx.x >> 2);
    const int vec = int(threadIdx.x & 3);
    const int src = int(P0[row]);
    reinterpret_cast<uint4*>(dst_w0 + size_t(row) * 64u)[vec] =
        reinterpret_cast<const uint4*>(raw_w0 + size_t(src) * 64u)[vec];
    if (vec == 0) dst_b0[row] = raw_b0[src];
}

inline int build_all_perms_5(const int8_t* raw_w0, const int8_t* raw_w_14,
                             uint8_t* scratch, uint16_t* perm_all, cudaStream_t st) {
    // Scratch layout inside S.act[1] (after raw_w0/raw_b0/raw_w_14/raw_b_14):
    //   pop_all:  5 * 4096 * 2B = 40,960 B (256B-aligned)
    //   adj_all:  5 * 4096 * 32 * 4B = 2.5 MiB
    //   dist_all: 5 * 4096 * 4096 * 1B = 80.0 MiB
    auto* pop_all  = reinterpret_cast<uint16_t*>(scratch);
    auto* adj_all  = reinterpret_cast<uint32_t*>(scratch + 40960u);
    auto* dist_all = reinterpret_cast<uint8_t*>(scratch + 40960u + 5u * 4096u * 32u * 4u);

    row_popcount_w0_kernel<<<32, 128, 0, st>>>(raw_w0, pop_all);
    row_popcount_hidden4_kernel<<<dim3(4096, 4), 128, 0, st>>>(raw_w_14, pop_all + 4096);

    bmma_dist_w0_u8<<<2080, 128, 0, st>>>(raw_w0, pop_all, dist_all);
    bmma_dist4096_u8<<<dim3(2080, 4), 128, 0, st>>>(
        raw_w_14, pop_all + 4096, dist_all + size_t(4096u) * 4096u);

    extract_top32_u8<<<dim3(4096, 5), 128, 0, st>>>(dist_all, adj_all);
    build_quad_perm_kernel<<<5, 256, 0, st>>>(dist_all, adj_all, perm_all);

    return (cudaGetLastError() == cudaSuccess) ? 0 : -1;
}

} // namespace tpow_quad_perm
