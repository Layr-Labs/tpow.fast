// 5/5-Layer (P0..P4) Raw Bitwise Hamming 2-Level N-Quad RNN Channel Permutation
// Repacks W_l into contiguous stage-major [16 stages][16 col_tiles][2 panels][256 rows][128 B SW128] (64 KiB/stage-col)
// so Cluster<1,16>/<1,8>/<1,2> loads W in ONE single 64 KiB contiguous L2 cp.async.bulk per stage!
#pragma once

#include <cuda_runtime.h>
#include <cstdint>

namespace tpow_perm {

struct Workspace {
    int8_t*   raw_w     = nullptr;
    uint32_t* raw_b     = nullptr;
    uint16_t* ones      = nullptr;
    uint16_t* dist      = nullptr;
    uint16_t* perm_out  = nullptr;
    uint32_t* alive     = nullptr;
    uint32_t* p_alive   = nullptr;
    int*      nn        = nullptr;
    int*      p_nn      = nullptr;
    uint8_t*  p_orient  = nullptr;
    int*      pair_a    = nullptr;
    int*      pair_b    = nullptr;
    uint16_t* quads     = nullptr;
    int*      n_pairs   = nullptr;
    int*      n_quads   = nullptr;
};

inline cudaError_t alloc_workspace(Workspace& ws) {
    cudaError_t e;
    if ((e = cudaMalloc(&ws.raw_w,    4096u * 4096u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.raw_b,    4096u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.ones,     4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.dist,     4096u * 4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.perm_out, 4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.alive,    128u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.p_alive,  64u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.nn,       4096u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.p_nn,     2048u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.p_orient, 2048u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.pair_a,   2048u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.pair_b,   2048u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.quads,    4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.n_pairs,  4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.n_quads,  4u)) != cudaSuccess) return e;
    return cudaSuccess;
}

__device__ __forceinline__ int interleave_bias_idx(int t) {
    const int base16 = t & ~15;
    const int r = t & 15;
    const int half8 = r >> 3;
    const int lane4 = (r >> 1) & 3;
    const int sub2  = r & 1;
    return base16 + (lane4 << 2) + (half8 << 1) + sub2;
}

__global__ void __launch_bounds__(256)
row_popc_kernel(const uint32_t* __restrict__ raw_w, int words_per_row, uint16_t* __restrict__ ones) {
    const int row = blockIdx.x * 8 + (threadIdx.x >> 5);
    if (row >= 4096) return;
    const int lane = threadIdx.x & 31;
    const uint32_t* p = raw_w + size_t(row) * size_t(words_per_row);
    uint32_t s = 0;
    for (int k = lane; k < words_per_row; k += 32) s += uint32_t(__popc(p[k]));
    #pragma unroll
    for (int o = 16; o > 0; o >>= 1) s += __shfl_down_sync(0xffffffffu, s, o);
    if (lane == 0) ones[row] = uint16_t(s);
}

__global__ void __launch_bounds__(256)
bmma_dist4096_kernel(const uint32_t* __restrict__ raw_w, const uint16_t* __restrict__ ones,
                     int words_per_row, uint16_t* __restrict__ dist) {
    const int bm = blockIdx.x, bn = blockIdx.y;
    if (bm > bn) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];

    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wm = warp >> 1, wn = warp & 1;
    const int m_off = wm * 16, n_off = wn * 32;
    const int g8 = lane >> 2, t4 = lane & 3;

    uint32_t acc[4][4] = {};
    const int chunk_words = words_per_row < 32 ? words_per_row : 32;
    const int q_per_row = chunk_words >> 2;
    const int total_q = 64 * q_per_row;
    const int n_k256 = chunk_words >> 3;

    for (int k0 = 0; k0 < words_per_row; k0 += chunk_words) {
        for (int idx = tid; idx < total_q; idx += 256) {
            const int r = idx / q_per_row;
            const int q = (idx % q_per_row) * 4;
            *reinterpret_cast<uint4*>(&sA[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bm * 64 + r) * size_t(words_per_row) + k0 + q);
            *reinterpret_cast<uint4*>(&sB[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bn * 64 + r) * size_t(words_per_row) + k0 + q);
        }
        __syncthreads();

        for (int ks = 0; ks < n_k256; ++ks) {
            const uint32_t a0 = sA[m_off + g8    ][ks * 8 + t4];
            const uint32_t a1 = sA[m_off + g8 + 8][ks * 8 + t4];
            const uint32_t a2 = sA[m_off + g8    ][ks * 8 + 4 + t4];
            const uint32_t a3 = sA[m_off + g8 + 8][ks * 8 + 4 + t4];
            #pragma unroll
            for (int nt = 0; nt < 4; ++nt) {
                const uint32_t b0 = sB[n_off + nt * 8 + g8][ks * 8 + t4];
                const uint32_t b1 = sB[n_off + nt * 8 + g8][ks * 8 + 4 + t4];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                asm volatile(
                    "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                    "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {%0, %1, %2, %3};\n"
                    : "+r"(acc[nt][0]), "+r"(acc[nt][1]), "+r"(acc[nt][2]), "+r"(acc[nt][3])
                    : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
                (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
                for (int e = 0; e < 2; ++e) {
                    const int col_local = n_off + nt * 8 + 2 * t4 + e;
                    for (int w = 0; w < 8; ++w) {
                        const uint32_t bw = sB[col_local][ks * 8 + w];
                        acc[nt][e]     += uint32_t(__popc(sA[m_off + g8    ][ks * 8 + w] & bw));
                        acc[nt][2 + e] += uint32_t(__popc(sA[m_off + g8 + 8][ks * 8 + w] & bw));
                    }
                }
#endif
            }
        }
        __syncthreads();
    }

    const int r0 = bm * 64 + m_off + g8, r1 = r0 + 8;
    const uint32_t oa0 = ones[r0], oa1 = ones[r1];
    #pragma unroll
    for (int nt = 0; nt < 4; ++nt) {
        const int c0 = bn * 64 + n_off + nt * 8 + 2 * t4, c1 = c0 + 1;
        const uint32_t ob0 = ones[c0], ob1 = ones[c1];
        const uint16_t d00 = (r0 == c0) ? 0u : uint16_t(oa0 + ob0 - 2u * acc[nt][0]);
        const uint16_t d01 = (r0 == c1) ? 0u : uint16_t(oa0 + ob1 - 2u * acc[nt][1]);
        const uint16_t d10 = (r1 == c0) ? 0u : uint16_t(oa1 + ob0 - 2u * acc[nt][2]);
        const uint16_t d11 = (r1 == c1) ? 0u : uint16_t(oa1 + ob1 - 2u * acc[nt][3]);
        dist[size_t(r0) * 4096u + c0] = d00;
        dist[size_t(r0) * 4096u + c1] = d01;
        dist[size_t(r1) * 4096u + c0] = d10;
        dist[size_t(r1) * 4096u + c1] = d11;
        if (bm != bn) {
            dist[size_t(c0) * 4096u + r0] = d00;
            dist[size_t(c1) * 4096u + r0] = d01;
            dist[size_t(c0) * 4096u + r1] = d10;
            dist[size_t(c1) * 4096u + r1] = d11;
        }
    }
}

__global__ void __launch_bounds__(256)
rnn_find_nn_kernel(const uint16_t* __restrict__ dist, const uint32_t* __restrict__ alive_bits,
                   int* __restrict__ nn_out) {
    const int u = blockIdx.x * 8 + (threadIdx.x >> 5);
    const int lane = threadIdx.x & 31;
    if (!((alive_bits[u >> 5] >> (u & 31)) & 1u)) {
        if (lane == 0) nn_out[u] = -1;
        return;
    }
    const uint4* row4 = reinterpret_cast<const uint4*>(dist + size_t(u) * 4096u);
    uint32_t best = 0xffffffffu;
    for (int w = lane; w < 128; w += 32) {
        uint32_t mask = alive_bits[w];
        if (!mask) continue;
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            uint32_t sub = (mask >> (q * 8)) & 0xffu;
            if (!sub) continue;
            uint4 d4 = row4[w * 4 + q];
            const uint32_t ws[4] = {d4.x, d4.y, d4.z, d4.w};
            #pragma unroll
            for (int k = 0; k < 4; ++k) {
                int c0 = w * 32 + q * 8 + k * 2;
                int c1 = c0 + 1;
                if ((sub & (1u << (k * 2))) && c0 != u) {
                    uint32_t cand = ((ws[k] & 0xffffu) << 16) | uint32_t(c0);
                    if (cand < best) best = cand;
                }
                if ((sub & (1u << (k * 2 + 1))) && c1 != u) {
                    uint32_t cand = ((ws[k] >> 16) << 16) | uint32_t(c1);
                    if (cand < best) best = cand;
                }
            }
        }
    }
    best = __reduce_min_sync(0xffffffffu, best);
    if (lane == 0) nn_out[u] = (best == 0xffffffffu) ? -1 : int(best & 0xffffu);
}

__global__ void __launch_bounds__(256)
rnn_commit_mutual_kernel(const int* __restrict__ nn, uint32_t* __restrict__ alive_bits,
                         int* __restrict__ pair_a, int* __restrict__ pair_b, int* __restrict__ n_pairs) {
    const int u = blockIdx.x * blockDim.x + threadIdx.x;
    if (u >= 4096) return;
    int v = nn[u];
    if (v >= 0 && v != u && nn[v] == u && u < v) {
        int slot = atomicAdd(n_pairs, 1);
        pair_a[slot] = u;
        pair_b[slot] = v;
        atomicAnd(&alive_bits[u >> 5], ~(1u << (u & 31)));
        atomicAnd(&alive_bits[v >> 5], ~(1u << (v & 31)));
    }
}

__global__ void __launch_bounds__(256)
finish_pairs_kernel(const uint16_t* __restrict__ dist, const uint32_t* __restrict__ alive_bits,
                    int* __restrict__ pair_a, int* __restrict__ pair_b, int* __restrict__ n_pairs) {
    __shared__ uint16_t s_rem[4096];
    __shared__ int s_nrem, s_np;
    __shared__ uint32_t s_wbest[8];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    if (tid == 0) {
        int cnt = 0;
        for (int w = 0; w < 128; ++w) {
            uint32_t m = alive_bits[w];
            while (m) {
                int b = __ffs(m) - 1;
                s_rem[cnt++] = uint16_t(w * 32 + b);
                m &= (m - 1);
            }
        }
        s_nrem = cnt;
        s_np = *n_pairs;
    }
    __syncthreads();
    int nrem = s_nrem, np = s_np;
    while (nrem >= 2) {
        int u = s_rem[nrem - 1];
        uint32_t best = 0xffffffffu;
        for (int j = tid; j < nrem - 1; j += 256) {
            int v = s_rem[j];
            uint32_t cand = (uint32_t(dist[size_t(u) * 4096u + v]) << 16) | uint32_t(j);
            if (cand < best) best = cand;
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = 0xffffffffu;
            for (int w = 0; w < 8; ++w) if (s_wbest[w] < gbest) gbest = s_wbest[w];
            int best_j = int(gbest & 0xffffu);
            pair_a[np] = u;
            pair_b[np] = s_rem[best_j];
            np++;
            s_rem[best_j] = s_rem[nrem - 2];
            s_nrem = nrem - 2;
            s_np = np;
        }
        __syncthreads();
        nrem = s_nrem;
        np = s_np;
    }
}

template<int MODE>
__global__ void __launch_bounds__(256)
rnn_pair_find_nn_kernel(const uint16_t* __restrict__ dist, const int* __restrict__ pair_a,
                        const int* __restrict__ pair_b, const uint32_t* __restrict__ p_alive,
                        int* __restrict__ p_nn, uint8_t* __restrict__ p_orient) {
    const int p = blockIdx.x * 8 + (threadIdx.x >> 5);
    const int lane = threadIdx.x & 31;
    if (p >= 2048) return;
    if (!((p_alive[p >> 5] >> (p & 31)) & 1u)) {
        if (lane == 0) p_nn[p] = -1;
        return;
    }
    const int ap = pair_a[p], bp = pair_b[p];
    const uint16_t* ra = dist + size_t(ap) * 4096u;
    const uint16_t* rb = dist + size_t(bp) * 4096u;
    uint32_t best = 0xffffffffu;
    for (int q = lane; q < 2048; q += 32) {
        if (q == p || !((p_alive[q >> 5] >> (q & 31)) & 1u)) continue;
        const int aq = pair_a[q], bq = pair_b[q];
        const uint32_t d10 = rb[aq];
        const uint32_t d11 = rb[bq];
        const uint32_t d00 = ra[aq];
        const uint32_t d01 = ra[bq];
        uint32_t m = d10, ori = 0;
        if (d11 < m) { m = d11; ori = 1; }
        if (d00 < m) { m = d00; ori = 2; }
        if (d01 < m) { m = d01; ori = 3; }
        uint32_t score = (MODE == 0) ? m : ((m * 7u + (d00 + d01 + d10 + d11)) >> 3);
        uint32_t cand = (score << 13) | (uint32_t(q) << 2) | ori;
        if (cand < best) best = cand;
    }
    best = __reduce_min_sync(0xffffffffu, best);
    if (lane == 0) {
        if (best == 0xffffffffu) { p_nn[p] = -1; }
        else { p_nn[p] = int((best >> 2) & 0x7ffu); p_orient[p] = uint8_t(best & 3u); }
    }
}

__global__ void __launch_bounds__(256)
rnn_pair_commit_mutual_kernel(const int* __restrict__ p_nn, const uint8_t* __restrict__ p_orient,
                              const int* __restrict__ pair_a, const int* __restrict__ pair_b,
                              uint32_t* __restrict__ p_alive, uint16_t* __restrict__ quads,
                              int* __restrict__ n_quads) {
    const int p = blockIdx.x * blockDim.x + threadIdx.x;
    if (p >= 2048) return;
    int q = p_nn[p];
    if (q >= 0 && q != p && p_nn[q] == p && p < q) {
        int slot = atomicAdd(n_quads, 1);
        uint8_t ori = p_orient[p];
        int ap = pair_a[p], bp = pair_b[p];
        int aq = pair_a[q], bq = pair_b[q];
        quads[slot * 4 + 0] = uint16_t((ori & 2) ? bp : ap);
        quads[slot * 4 + 1] = uint16_t((ori & 2) ? ap : bp);
        quads[slot * 4 + 2] = uint16_t((ori & 1) ? bq : aq);
        quads[slot * 4 + 3] = uint16_t((ori & 1) ? aq : bq);
        atomicAnd(&p_alive[p >> 5], ~(1u << (p & 31)));
        atomicAnd(&p_alive[q >> 5], ~(1u << (q & 31)));
    }
}

__global__ void __launch_bounds__(256)
quad_finish_and_orient_chain_kernel(const uint16_t* __restrict__ dist, const uint32_t* __restrict__ p_alive,
                                    const int* __restrict__ pair_a, const int* __restrict__ pair_b,
                                    uint16_t* __restrict__ quads, int* __restrict__ n_quads,
                                    uint16_t* __restrict__ perm_out) {
    __shared__ uint16_t s_rem[2048];
    __shared__ int s_nrem, s_nq, s_w, s_cur;
    __shared__ uint32_t s_qused[32];
    __shared__ uint32_t s_wbest[8];
    __shared__ uint16_t s_qa[1024], s_qd[1024];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;

    if (tid == 0) {
        int cnt = 0;
        for (int w = 0; w < 64; ++w) {
            uint32_t m = p_alive[w];
            while (m) {
                int b = __ffs(m) - 1;
                s_rem[cnt++] = uint16_t(w * 32 + b);
                m &= (m - 1);
            }
        }
        s_nrem = cnt;
        s_nq = *n_quads;
    }
    __syncthreads();

    int nrem = s_nrem, nq = s_nq;
    while (nrem >= 2) {
        int p = s_rem[nrem - 1];
        int ap = pair_a[p], bp = pair_b[p];
        const uint16_t* ra = dist + size_t(ap) * 4096u;
        const uint16_t* rb = dist + size_t(bp) * 4096u;
        uint32_t best = 0xffffffffu;
        for (int j = tid; j < nrem - 1; j += 256) {
            int q = s_rem[j];
            int aq = pair_a[q], bq = pair_b[q];
            uint32_t d10 = rb[aq], d11 = rb[bq], d00 = ra[aq], d01 = ra[bq];
            uint32_t m = d10, ori = 0;
            if (d11 < m) { m = d11; ori = 1; }
            if (d00 < m) { m = d00; ori = 2; }
            if (d01 < m) { m = d01; ori = 3; }
            uint32_t cand = (m << 14) | (uint32_t(j) << 2) | ori;
            if (cand < best) best = cand;
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = 0xffffffffu;
            for (int w = 0; w < 8; ++w) if (s_wbest[w] < gbest) gbest = s_wbest[w];
            int bj = int((gbest >> 2) & 0xfffu);
            int ori = int(gbest & 3u);
            int q = s_rem[bj];
            int aq = pair_a[q], bq = pair_b[q];
            quads[nq * 4 + 0] = uint16_t((ori & 2) ? bp : ap);
            quads[nq * 4 + 1] = uint16_t((ori & 2) ? ap : bp);
            quads[nq * 4 + 2] = uint16_t((ori & 1) ? bq : aq);
            quads[nq * 4 + 3] = uint16_t((ori & 1) ? aq : bq);
            nq++;
            s_rem[bj] = s_rem[nrem - 2];
            s_nrem = nrem - 2;
            s_nq = nq;
        }
        __syncthreads();
        nrem = s_nrem;
        nq = s_nq;
    }

    for (int i = tid; i < 1024; i += 256) {
        s_qa[i] = quads[i * 4 + 0];
        s_qd[i] = quads[i * 4 + 3];
    }
    if (tid < 32) s_qused[tid] = (tid == 0) ? 1u : 0u;
    if (tid == 0) {
        for (int k = 0; k < 4; ++k) perm_out[k] = quads[k];
        s_cur = quads[3];
    }
    __syncthreads();

    for (int step = 1; step < 1024; ++step) {
        const uint16_t* drow = dist + size_t(s_cur) * 4096u;
        uint32_t best = 0xffffffffu;
        for (int q = tid; q < 1024; q += 256) {
            if ((s_qused[q >> 5] >> (q & 31)) & 1u) continue;
            uint32_t da = drow[s_qa[q]];
            uint32_t dd = drow[s_qd[q]];
            uint32_t dmin = da <= dd ? da : dd;
            uint32_t flip = da <= dd ? 0u : 1u;
            uint32_t cand = (dmin << 16) | (uint32_t(q) << 1) | flip;
            if (cand < best) best = cand;
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[warp] = best;
        __syncthreads();
        if (warp == 0) {
            uint32_t v = (lane < 8) ? s_wbest[lane] : 0xffffffffu;
            v = __reduce_min_sync(0xffffffffu, v);
            if (lane == 0) {
                int q = int((v >> 1) & 0x3ffu);
                int flip = int(v & 1u);
                s_qused[q >> 5] |= (1u << (q & 31));
                uint16_t q0 = quads[q*4+0], q1 = quads[q*4+1], q2 = quads[q*4+2], q3 = quads[q*4+3];
                if (!flip) {
                    perm_out[step*4+0] = q0; perm_out[step*4+1] = q1;
                    perm_out[step*4+2] = q2; perm_out[step*4+3] = q3;
                    s_w = q3;
                } else {
                    perm_out[step*4+0] = q3; perm_out[step*4+1] = q2;
                    perm_out[step*4+2] = q1; perm_out[step*4+3] = q0;
                    s_w = q0;
                }
            }
        }
        __syncthreads();
        if (tid == 0) s_cur = s_w;
        __syncthreads();
    }
}

template<bool BIAS_V4>
__global__ void __launch_bounds__(256)
repack_b0_bias_slot_kernel(const uint32_t* __restrict__ raw_b0, uint32_t* __restrict__ dst_b0) {
    const int t = blockIdx.x * 256 + threadIdx.x;
    if (t >= 4096) return;
    const int b_dst = BIAS_V4 ? interleave_bias_idx(t) : t;
    dst_b0[b_dst] = raw_b0[t];
}

// Writes contiguous 64 KiB stage-col blocks: dst_w[stage 0..15][col_tile 0..15][half 0..1][row_in_col 0..255][128 B SW128]!
template<bool BIAS_V4>
__global__ void __launch_bounds__(256)
repack_hidden_stage64k_kernel(const int8_t* __restrict__ raw_w, const uint32_t* __restrict__ raw_b,
                              const uint16_t* __restrict__ P_out, const uint16_t* __restrict__ P_in,
                              int8_t* __restrict__ dst_w, uint32_t* __restrict__ dst_b) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int t = blockIdx.x;          // 0..4095 output row
    const int tid = threadIdx.x;
    const int src_row = P_out[t];

    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) {
        const int b_dst = BIAS_V4 ? interleave_bias_idx(t) : t;
        dst_b[b_dst] = raw_b[src_row];
    }
    __syncthreads();

    const int panel = tid >> 3;        // 0..31
    const int stage_k = panel >> 1;    // 0..15
    const int half = panel & 1;        // 0..1
    const int col_tile = t >> 8;       // 0..15
    const int r_in_col = t & 255;      // 0..255
    const int vec = tid & 7;           // 0..7 (16 B each)
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    const int base_k = (panel << 7) | (half64 << 6) | (lane4 << 1);

    uint32_t out_words[4];
    if (P_in) {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
            const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
            const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
            const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    } else {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)];
            const uint32_t b1 = s_row[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)];
            const uint32_t b2 = s_row[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)];
            const uint32_t b3 = s_row[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    }
    const int swizzled_pb0 = (vec ^ (r_in_col & 7)) * 16;
    const size_t dst_off = (((size_t(stage_k) * 16u + size_t(col_tile)) * 2u + size_t(half)) * 256u + size_t(r_in_col)) * 128u + size_t(swizzled_pb0);
    *reinterpret_cast<uint4*>(dst_w + dst_off) = make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + (P4 ? P4[k_phys] : k_phys)];
}

template<int QUAD_MODE = 0>
inline cudaError_t compute_perm_only(Workspace& ws, int words_per_row, cudaStream_t st) {
    cudaError_t e;
    row_popc_kernel<<<512, 256, 0, st>>>(reinterpret_cast<const uint32_t*>(ws.raw_w), words_per_row, ws.ones);
    bmma_dist4096_kernel<<<dim3(64, 64), 256, 0, st>>>(
        reinterpret_cast<const uint32_t*>(ws.raw_w), ws.ones, words_per_row, ws.dist);
    if ((e = cudaMemsetAsync(ws.alive, 0xff, 128u * 4u, st)) != cudaSuccess) return e;
    if ((e = cudaMemsetAsync(ws.n_pairs, 0, 4u, st)) != cudaSuccess) return e;
    for (int it = 0; it < 12; ++it) {
        rnn_find_nn_kernel<<<512, 256, 0, st>>>(ws.dist, ws.alive, ws.nn);
        rnn_commit_mutual_kernel<<<16, 256, 0, st>>>(ws.nn, ws.alive, ws.pair_a, ws.pair_b, ws.n_pairs);
    }
    finish_pairs_kernel<<<1, 256, 0, st>>>(ws.dist, ws.alive, ws.pair_a, ws.pair_b, ws.n_pairs);
    if ((e = cudaMemsetAsync(ws.p_alive, 0xff, 64u * 4u, st)) != cudaSuccess) return e;
    if ((e = cudaMemsetAsync(ws.n_quads, 0, 4u, st)) != cudaSuccess) return e;
    for (int it = 0; it < 10; ++it) {
        rnn_pair_find_nn_kernel<QUAD_MODE><<<256, 256, 0, st>>>(
            ws.dist, ws.pair_a, ws.pair_b, ws.p_alive, ws.p_nn, ws.p_orient);
        rnn_pair_commit_mutual_kernel<<<8, 256, 0, st>>>(
            ws.p_nn, ws.p_orient, ws.pair_a, ws.pair_b, ws.p_alive, ws.quads, ws.n_quads);
    }
    quad_finish_and_orient_chain_kernel<<<1, 256, 0, st>>>(
        ws.dist, ws.p_alive, ws.pair_a, ws.pair_b, ws.quads, ws.n_quads, ws.perm_out);
    return cudaGetLastError();
}

} // namespace tpow_perm
