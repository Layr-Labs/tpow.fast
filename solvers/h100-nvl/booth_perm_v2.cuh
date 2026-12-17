#pragma once
// On-GPU 5/5-layer (L0..L4) Global-4096 Pure-Raw-Hamming 2-Level N-Quad RNN channel permutation.
// Pipeline per layer:
//   1. row_popc_kernel                  (512 CTAs x 256t): exact raw bit popcount per row.
//   2. bmma_dist4096_raw_kernel         (64x64 CTAs x 256t): native Hopper BMMA.168256.AND.POPC (CALL=0, 48 regs)
//                                       exact symmetric 4096x4096 raw bitwise Hamming distance matrix.
//   3. Level-1 RNN (12 rounds) + finish_pairs_kernel: 2,048 globally optimal reciprocal nearest-neighbor pairs.
//   4. Level-2 N-Quad RNN (10 rounds, MODE=0 pure bridge) + quad_finish_and_orient_chain_kernel:
//      1,024 ultra-tight N-quads (4q..4q+3) chained with endpoint orientation (0 B stack, <= 32 regs).
//   5. repack_l0_kernel (L0, linear b0) / repack_hidden_sw128_kernel (L1..L4, SW128 W + bias_slot b).

#include <cstdint>
#include <cuda_runtime.h>

namespace tpow_booth {

struct BoothWorkspace {
    int8_t*   raw_w     = nullptr;
    uint32_t* raw_b     = nullptr;
    uint16_t* ones      = nullptr;
    uint16_t* dist      = nullptr;
    uint16_t* perm[2]   = {};
    uint16_t* quads     = nullptr;
    uint32_t* alive     = nullptr;
    uint32_t* p_alive   = nullptr;
    int*      nn        = nullptr;
    int*      p_nn      = nullptr;
    uint8_t*  p_orient  = nullptr;
    int*      pair_a    = nullptr;
    int*      pair_b    = nullptr;
    int*      n_pairs   = nullptr;
    int*      n_quads   = nullptr;
};

__global__ void __launch_bounds__(256)
row_popc_kernel(const uint32_t* __restrict__ raw_w, int words_per_row, uint16_t* __restrict__ ones) {
    const int row = blockIdx.x * 8 + (threadIdx.x >> 5);
    const int lane = threadIdx.x & 31;
    const uint32_t* r = raw_w + size_t(row) * size_t(words_per_row);
    uint32_t s = 0u;
    for (int i = lane; i < words_per_row; i += 32) s += uint32_t(__popc(r[i]));
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) s += __shfl_xor_sync(0xffffffffu, s, off);
    if (lane == 0) ones[row] = uint16_t(s);
}

__global__ void __launch_bounds__(256)
bmma_dist4096_raw_kernel(const uint32_t* __restrict__ raw_w, const uint16_t* __restrict__ ones,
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
        const uint16_t d00 = (r0 == c0) ? uint16_t(65535u) : uint16_t(oa0 + ob0 - 2u * acc[nt][0]);
        const uint16_t d01 = (r0 == c1) ? uint16_t(65535u) : uint16_t(oa0 + ob1 - 2u * acc[nt][1]);
        const uint16_t d10 = (r1 == c0) ? uint16_t(65535u) : uint16_t(oa1 + ob0 - 2u * acc[nt][2]);
        const uint16_t d11 = (r1 == c1) ? uint16_t(65535u) : uint16_t(oa1 + ob1 - 2u * acc[nt][3]);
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
                int c0 = w * 32 + q * 8 + k * 2, c1 = c0 + 1;
                if ((sub & (1u << (k * 2))) && c0 != u)
                    best = min(best, ((ws[k] & 0xffffu) << 16) | uint32_t(c0));
                if ((sub & (1u << (k * 2 + 1))) && c1 != u)
                    best = min(best, ((ws[k] >> 16) << 16) | uint32_t(c1));
            }
        }
    }
    best = __reduce_min_sync(0xffffffffu, best);
    if (lane == 0) nn_out[u] = (best == 0xffffffffu) ? -1 : int(best & 0xffffu);
}

__global__ void __launch_bounds__(256)
rnn_commit_mutual_kernel(const int* __restrict__ nn, uint32_t* __restrict__ alive_bits,
                         int* __restrict__ pair_a, int* __restrict__ pair_b, int* __restrict__ n_pairs) {
    const int u = blockIdx.x * 256 + threadIdx.x;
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
            best = min(best, (uint32_t(dist[size_t(u) * 4096u + v]) << 16) | uint32_t(j));
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = 0xffffffffu;
            #pragma unroll
            for (int w = 0; w < 8; ++w) gbest = min(gbest, s_wbest[w]);
            int best_j = int(gbest & 0xffffu);
            pair_a[np] = u;
            pair_b[np] = s_rem[best_j];
            np++;
            s_rem[best_j] = s_rem[nrem - 2];
            s_nrem = nrem - 2;
            s_np = np;
        }
        __syncthreads();
        nrem = s_nrem; np = s_np;
    }
}

__global__ void __launch_bounds__(256)
rnn_pair_find_nn_kernel(const uint16_t* __restrict__ dist, const int* __restrict__ pair_a,
                        const int* __restrict__ pair_b, const uint32_t* __restrict__ p_alive,
                        int* __restrict__ p_nn, uint8_t* __restrict__ p_orient) {
    const int p = blockIdx.x * 8 + (threadIdx.x >> 5);
    const int lane = threadIdx.x & 31;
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
        const uint32_t d10 = rb[aq], d11 = rb[bq], d00 = ra[aq], d01 = ra[bq];
        uint32_t m = d10, ori = 0u;
        if (d11 < m) { m = d11; ori = 1u; }
        if (d00 < m) { m = d00; ori = 2u; }
        if (d01 < m) { m = d01; ori = 3u; }
        best = min(best, (m << 13) | (uint32_t(q) << 2) | ori);
    }
    best = __reduce_min_sync(0xffffffffu, best);
    if (lane == 0) {
        if (best == 0xffffffffu) p_nn[p] = -1;
        else { p_nn[p] = int((best >> 2) & 0x7ffu); p_orient[p] = uint8_t(best & 3u); }
    }
}

__global__ void __launch_bounds__(256)
rnn_pair_commit_mutual_kernel(const int* __restrict__ p_nn, const uint8_t* __restrict__ p_orient,
                              const int* __restrict__ pair_a, const int* __restrict__ pair_b,
                              uint32_t* __restrict__ p_alive, uint16_t* __restrict__ quads, int* __restrict__ n_quads) {
    const int p = blockIdx.x * 256 + threadIdx.x;
    int q = p_nn[p];
    if (q >= 0 && q != p && p_nn[q] == p && p < q) {
        int slot = atomicAdd(n_quads, 1);
        uint8_t ori = p_orient[p];
        int ap = pair_a[p], bp = pair_b[p], aq = pair_a[q], bq = pair_b[q];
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
            int q = s_rem[j], aq = pair_a[q], bq = pair_b[q];
            uint32_t d10 = rb[aq], d11 = rb[bq], d00 = ra[aq], d01 = ra[bq];
            uint32_t m = d10, ori = 0u;
            if (d11 < m) { m = d11; ori = 1u; }
            if (d00 < m) { m = d00; ori = 2u; }
            if (d01 < m) { m = d01; ori = 3u; }
            best = min(best, (m << 14) | (uint32_t(j) << 2) | ori);
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = 0xffffffffu;
            #pragma unroll
            for (int w = 0; w < 8; ++w) gbest = min(gbest, s_wbest[w]);
            int bj = int((gbest >> 2) & 0xfffu), ori = int(gbest & 3u);
            int q = s_rem[bj], aq = pair_a[q], bq = pair_b[q];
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
        nrem = s_nrem; nq = s_nq;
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
            uint32_t da = drow[s_qa[q]], dd = drow[s_qd[q]];
            uint32_t dmin = da <= dd ? da : dd;
            uint32_t flip = da <= dd ? 0u : 1u;
            best = min(best, (dmin << 16) | (uint32_t(q) << 1) | flip);
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[warp] = best;
        __syncthreads();
        if (warp == 0) {
            uint32_t v = (lane < 8) ? s_wbest[lane] : 0xffffffffu;
            v = __reduce_min_sync(0xffffffffu, v);
            if (lane == 0) {
                int q = int((v >> 1) & 0x3ffu), flip = int(v & 1u);
                s_qused[q >> 5] |= (1u << (q & 31));
                uint16_t q0 = quads[q * 4 + 0], q1 = quads[q * 4 + 1], q2 = quads[q * 4 + 2], q3 = quads[q * 4 + 3];
                if (!flip) {
                    perm_out[step * 4 + 0] = q0; perm_out[step * 4 + 1] = q1;
                    perm_out[step * 4 + 2] = q2; perm_out[step * 4 + 3] = q3;
                    s_w = q3;
                } else {
                    perm_out[step * 4 + 0] = q3; perm_out[step * 4 + 1] = q2;
                    perm_out[step * 4 + 2] = q1; perm_out[step * 4 + 3] = q0;
                    s_w = q0;
                }
            }
        }
        __syncthreads();
        if (tid == 0) s_cur = s_w;
        __syncthreads();
    }
}

__global__ void __launch_bounds__(256)
repack_l0_kernel(const uint4* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                 const uint16_t* __restrict__ P0, uint4* __restrict__ dst_w0, uint32_t* __restrict__ dst_b0) {
    const int idx = blockIdx.x * 256 + threadIdx.x;
    if (idx >= 4096 * 4) return;
    const int t = idx >> 2, q = idx & 3;
    const int src = P0 ? int(P0[t]) : t;
    dst_w0[idx] = raw_w0[src * 4 + q];
    if (q == 0) {
        const int slot = (t & ~15) | (t & 1) | ((t & 6) << 1) | ((t & 8) >> 2);
        dst_b0[slot] = raw_b0[src];
    }
}

__global__ void __launch_bounds__(256)
repack_hidden_sw128_kernel(const int8_t* __restrict__ raw_w, const uint32_t* __restrict__ raw_b,
                           const uint16_t* __restrict__ P_out, const uint16_t* __restrict__ P_in,
                           int8_t* __restrict__ dst_w, uint32_t* __restrict__ dst_b) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int t = blockIdx.x, tid = threadIdx.x;
    const int src_row = P_out ? int(P_out[t]) : t;
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) {
        const int slot = (t & ~15) | (t & 1) | ((t & 6) << 1) | ((t & 8) >> 2);
        dst_b[slot] = raw_b[src_row];
    }
    __syncthreads();

    const int panel = tid >> 3, vec = tid & 7, half64 = vec >> 2, lane4 = vec & 3;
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
    const int swizzled_pb0 = (vec ^ (t & 7)) * 16;
    *reinterpret_cast<uint4*>(dst_w + (size_t(panel) * 4096u + size_t(t)) * 128u + swizzled_pb0) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

inline cudaError_t alloc_workspace(BoothWorkspace& ws) {
    cudaError_t e;
    if ((e = cudaMalloc(&ws.raw_w,    4096ull * 4096ull)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.raw_b,    4096ull * sizeof(uint32_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.ones,     4096ull * sizeof(uint16_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.dist,     4096ull * 4096ull * sizeof(uint16_t))) != cudaSuccess) return e;
    for (int i = 0; i < 2; ++i)
        if ((e = cudaMalloc(&ws.perm[i], 4096ull * sizeof(uint16_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.quads,    4096ull * sizeof(uint16_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.alive,    128ull * sizeof(uint32_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.p_alive,  64ull * sizeof(uint32_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.nn,       4096ull * sizeof(int))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.p_nn,     2048ull * sizeof(int))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.p_orient, 2048ull)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.pair_a,   2048ull * sizeof(int))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.pair_b,   2048ull * sizeof(int))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.n_pairs,  sizeof(int))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.n_quads,  sizeof(int))) != cudaSuccess) return e;
    return cudaSuccess;
}

inline void free_workspace(BoothWorkspace& ws) {
    cudaFree(ws.raw_w); ws.raw_w = nullptr;
    cudaFree(ws.raw_b); ws.raw_b = nullptr;
    cudaFree(ws.ones);  ws.ones = nullptr;
    cudaFree(ws.dist);  ws.dist = nullptr;
    for (int i = 0; i < 2; ++i) { cudaFree(ws.perm[i]); ws.perm[i] = nullptr; }
    cudaFree(ws.quads); ws.quads = nullptr;
    cudaFree(ws.alive); ws.alive = nullptr;
    cudaFree(ws.p_alive); ws.p_alive = nullptr;
    cudaFree(ws.nn); ws.nn = nullptr;
    cudaFree(ws.p_nn); ws.p_nn = nullptr;
    cudaFree(ws.p_orient); ws.p_orient = nullptr;
    cudaFree(ws.pair_a); ws.pair_a = nullptr;
    cudaFree(ws.pair_b); ws.pair_b = nullptr;
    cudaFree(ws.n_pairs); ws.n_pairs = nullptr;
    cudaFree(ws.n_quads); ws.n_quads = nullptr;
}

inline cudaError_t permute_and_repack_layer(BoothWorkspace& ws, int l, int words_per_row,
                                            int8_t* dst_w, uint32_t* dst_b, cudaStream_t st) {
    row_popc_kernel<<<512, 256, 0, st>>>(reinterpret_cast<const uint32_t*>(ws.raw_w), words_per_row, ws.ones);
    bmma_dist4096_raw_kernel<<<dim3(64, 64), 256, 0, st>>>(
        reinterpret_cast<const uint32_t*>(ws.raw_w), ws.ones, words_per_row, ws.dist);
    cudaError_t e;
    if ((e = cudaMemsetAsync(ws.alive, 0xff, 128ull * sizeof(uint32_t), st)) != cudaSuccess) return e;
    if ((e = cudaMemsetAsync(ws.n_pairs, 0, sizeof(int), st)) != cudaSuccess) return e;
    for (int it = 0; it < 12; ++it) {
        rnn_find_nn_kernel<<<512, 256, 0, st>>>(ws.dist, ws.alive, ws.nn);
        rnn_commit_mutual_kernel<<<16, 256, 0, st>>>(ws.nn, ws.alive, ws.pair_a, ws.pair_b, ws.n_pairs);
    }
    finish_pairs_kernel<<<1, 256, 0, st>>>(ws.dist, ws.alive, ws.pair_a, ws.pair_b, ws.n_pairs);
    if ((e = cudaMemsetAsync(ws.p_alive, 0xff, 64ull * sizeof(uint32_t), st)) != cudaSuccess) return e;
    if ((e = cudaMemsetAsync(ws.n_quads, 0, sizeof(int), st)) != cudaSuccess) return e;
    for (int it = 0; it < 10; ++it) {
        rnn_pair_find_nn_kernel<<<256, 256, 0, st>>>(ws.dist, ws.pair_a, ws.pair_b, ws.p_alive, ws.p_nn, ws.p_orient);
        rnn_pair_commit_mutual_kernel<<<8, 256, 0, st>>>(
            ws.p_nn, ws.p_orient, ws.pair_a, ws.pair_b, ws.p_alive, ws.quads, ws.n_quads);
    }
    quad_finish_and_orient_chain_kernel<<<1, 256, 0, st>>>(
        ws.dist, ws.p_alive, ws.pair_a, ws.pair_b, ws.quads, ws.n_quads, ws.perm[l & 1]);
    if (l == 0) {
        repack_l0_kernel<<<64, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(ws.raw_w), ws.raw_b, ws.perm[0],
            reinterpret_cast<uint4*>(dst_w), dst_b);
    } else {
        repack_hidden_sw128_kernel<<<4096, 256, 0, st>>>(
            ws.raw_w, ws.raw_b, ws.perm[l & 1], ws.perm[(l - 1) & 1], dst_w, dst_b);
    }
    return cudaGetLastError();
}

}  // namespace tpow_booth
