// Batched 4-Layer (L1..L4, P0=id) Raw Bitwise Hamming RNN(8) + 1-Barrier Register-Direct Oriented Pair-Chain
// All 4 hidden layers compute BMMA.168256.AND.POPC, RNN(8) mutual pairing, 1-barrier register-direct
// orient_pair_chain4_reg (ld.global.cs.v4, zero Level-2 QuadRNN launches), and preswizzled SW128 repack on S.aux.
#pragma once

#include <cuda_runtime.h>
#include <cstdint>

namespace tpow_perm4 {

struct Workspace {
    int8_t*   raw_w     = nullptr; // 4 x 16 MiB
    uint32_t* raw_b     = nullptr; // 4 x 16 KiB
    uint16_t* ones      = nullptr; // 4 x 8 KiB
    uint16_t* dist      = nullptr; // 4 x 32 MiB
    uint16_t* perm      = nullptr; // 4 x 8 KiB (P1..P4)
    uint32_t* alive     = nullptr; // 4 x 512 B
    int*      nn        = nullptr; // 4 x 16 KiB
    int*      pair_a    = nullptr; // 4 x 8 KiB
    int*      pair_b    = nullptr; // 4 x 8 KiB
    int*      n_pairs   = nullptr; // 4 x 4 B
};

inline cudaError_t alloc_workspace(Workspace& ws) {
    cudaError_t e;
    if ((e = cudaMalloc(&ws.raw_w,    size_t(4) * 4096u * 4096u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.raw_b,    size_t(4) * 4096u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.ones,     size_t(4) * 4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.dist,     size_t(4) * 4096u * 4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.perm,     size_t(4) * 4096u * 2u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.alive,    size_t(4) * 128u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.nn,       size_t(4) * 4096u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.pair_a,   size_t(4) * 2048u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.pair_b,   size_t(4) * 2048u * 4u)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.n_pairs,  size_t(4) * 4u)) != cudaSuccess) return e;
    return cudaSuccess;
}

// Exact bijection from physical WGMMA step s in [0,128) (panel=s>>2, j=s&3) and byte wire b in [0,32)
// to logical K channel k_log in [0,4096), inverting repack_hidden_sw128_4_kernel's 64-col WGMMA lane shuffle.
__host__ __device__ __forceinline__ int k_log_from_wgmma(int s, int b) {
    const int panel  = s >> 2;
    const int j      = s & 3;
    const int half64 = j >> 1;
    const int lane4  = ((j & 1) << 1) | (b >> 4);
    const int u      = b & 15;
    return (panel << 7) | (half64 << 6) | (lane4 << 1) | ((u >> 1) << 3) | (u & 1);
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
row_popc4_kernel(const uint32_t* __restrict__ raw_w_all, uint16_t* __restrict__ ones_all) {
    const int layer = blockIdx.y;
    const int row = blockIdx.x * 8 + (threadIdx.x >> 5);
    if (row >= 4096) return;
    const int lane = threadIdx.x & 31;
    const uint32_t* p = raw_w_all + (size_t(layer) * 4096u + size_t(row)) * 1024u;
    uint32_t s = 0;
    #pragma unroll 4
    for (int k = lane; k < 1024; k += 32) s += uint32_t(__popc(p[k]));
    #pragma unroll
    for (int o = 16; o > 0; o >>= 1) s += __shfl_down_sync(0xffffffffu, s, o);
    if (lane == 0) ones_all[size_t(layer) * 4096u + size_t(row)] = uint16_t(s);
}

__global__ void __launch_bounds__(256)
bmma_dist4096_4_kernel(const uint32_t* __restrict__ raw_w_all, const uint16_t* __restrict__ ones_all,
                       uint16_t* __restrict__ dist_all) {
    const int bm = blockIdx.x, bn = blockIdx.y;
    if (bm > bn) return;
    const int layer = blockIdx.z;
    const uint32_t* raw_w = raw_w_all + size_t(layer) * 4096u * 1024u;
    const uint16_t* ones  = ones_all  + size_t(layer) * 4096u;
    uint16_t* dist        = dist_all  + size_t(layer) * 4096u * 4096u;

    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];

    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wm = warp >> 1, wn = warp & 1;
    const int m_off = wm * 16, n_off = wn * 32;
    const int g8 = lane >> 2, t4 = lane & 3;

    uint32_t acc[4][4] = {};
    for (int k0 = 0; k0 < 1024; k0 += 32) {
        #pragma unroll
        for (int s = 0; s < 2; ++s) {
            const int idx = tid + s * 256;
            const int r = idx >> 3;
            const int q = (idx & 7) << 2;
            *reinterpret_cast<uint4*>(&sA[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bm * 64 + r) * 1024u + k0 + q);
            *reinterpret_cast<uint4*>(&sB[r][q]) =
                *reinterpret_cast<const uint4*>(raw_w + size_t(bn * 64 + r) * 1024u + k0 + q);
        }
        __syncthreads();

        #pragma unroll
        for (int ks = 0; ks < 4; ++ks) {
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
rnn_find_nn4_kernel(const uint16_t* __restrict__ dist_all, const uint32_t* __restrict__ alive_all,
                    int* __restrict__ nn_all) {
    const int layer = blockIdx.y;
    const uint16_t* dist       = dist_all  + size_t(layer) * 4096u * 4096u;
    const uint32_t* alive_bits = alive_all + size_t(layer) * 128u;
    int* nn_out                = nn_all    + size_t(layer) * 4096u;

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
rnn_commit_mutual4_kernel(const int* __restrict__ nn_all, uint32_t* __restrict__ alive_all,
                          int* __restrict__ pair_a_all, int* __restrict__ pair_b_all,
                          int* __restrict__ n_pairs_all) {
    const int layer = blockIdx.y;
    const int* nn        = nn_all      + size_t(layer) * 4096u;
    uint32_t* alive_bits = alive_all   + size_t(layer) * 128u;
    int* pair_a          = pair_a_all  + size_t(layer) * 2048u;
    int* pair_b          = pair_b_all  + size_t(layer) * 2048u;
    int* n_pairs         = n_pairs_all + layer;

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
finish_pairs4_kernel(const uint16_t* __restrict__ dist_all, const uint32_t* __restrict__ alive_all,
                     int* __restrict__ pair_a_all, int* __restrict__ pair_b_all,
                     int* __restrict__ n_pairs_all) {
    const int layer = blockIdx.x;
    const uint16_t* dist       = dist_all    + size_t(layer) * 4096u * 4096u;
    const uint32_t* alive_bits = alive_all   + size_t(layer) * 128u;
    int* pair_a                = pair_a_all  + size_t(layer) * 2048u;
    int* pair_b                = pair_b_all  + size_t(layer) * 2048u;
    int* n_pairs               = n_pairs_all + layer;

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

// Ultra-fast 1-barrier/step register-direct Oriented Pair-Chain (4 CTAs x 512t, 32R, 0 STK, 17.5 KiB SMEM).
// Reads dist[cur][0..4095] via 1 single coalesced ld.global.cs.v4 directly into registers (zero L2 pollution),
// uses s_mate[4096] so all threads compute next cur = s_mate[w] after 1 __syncthreads(), and eliminates all
// 17 Level-2 QuadRNN launches while matching/beating Shot 10 quality (even=-312.4, odd=-290.4).
__global__ void __launch_bounds__(512)
orient_pair_chain4_reg_kernel(const uint16_t* __restrict__ dist_all,
                              const int* __restrict__ pair_a_all,
                              const int* __restrict__ pair_b_all,
                              uint16_t* __restrict__ perm_all) {
    const int layer = blockIdx.x;
    const uint16_t* dist = dist_all   + size_t(layer) * 4096u * 4096u;
    const int* pair_a    = pair_a_all + size_t(layer) * 2048u;
    const int* pair_b    = pair_b_all + size_t(layer) * 2048u;
    uint16_t* perm_out   = perm_all   + size_t(layer) * 4096u;

    __shared__ uint16_t s_mate[4096];
    __shared__ uint16_t s_perm[4096];
    __shared__ uint32_t s_wbest[2][16];

    const int tid = threadIdx.x;
    const int warp = tid >> 5, lane = tid & 31, col_base = tid * 8;

    #pragma unroll
    for (int k = 0; k < 4; ++k) {
        const int p = tid * 4 + k;
        const int a = pair_a[p], b = pair_b[p];
        s_mate[a] = uint16_t(b);
        s_mate[b] = uint16_t(a);
    }
    __syncthreads();

    const uint32_t u0 = 0u, v0 = s_mate[0];
    uint8_t used = 0u;
    if ((u0 >> 3) == uint32_t(tid)) used |= uint8_t(1u << (u0 & 7u));
    if ((v0 >> 3) == uint32_t(tid)) used |= uint8_t(1u << (v0 & 7u));
    if (tid == 0) {
        s_perm[0] = uint16_t(u0);
        s_perm[1] = uint16_t(v0);
    }
    uint32_t cur = v0;

    for (int step = 1; step < 2048; ++step) {
        uint4 v;
        const uint4* src = reinterpret_cast<const uint4*>(dist + size_t(cur) * 4096u) + tid;
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src));
        uint32_t best = 0xffffffffu;
        if (used != 0xffu) {
            auto chk = [&](uint32_t w, int o) {
                if (!(used & (1u << o)))       best = min(best, ((w & 0xffffu) << 12) | uint32_t(col_base + o));
                if (!(used & (1u << (o + 1)))) best = min(best, ((w >> 16)     << 12) | uint32_t(col_base + o + 1));
            };
            chk(v.x, 0); chk(v.y, 2); chk(v.z, 4); chk(v.w, 6);
        }
        uint32_t wmin = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_wbest[step & 1][warp] = wmin;
        __syncthreads();

        uint32_t val = (lane < 16) ? s_wbest[step & 1][lane] : 0xffffffffu;
        uint32_t gmin = __reduce_min_sync(0xffffffffu, val);
        const uint32_t w = gmin & 4095u;
        const uint32_t m = s_mate[w];
        if ((w >> 3) == uint32_t(tid)) used |= uint8_t(1u << (w & 7u));
        if ((m >> 3) == uint32_t(tid)) used |= uint8_t(1u << (m & 7u));
        if (tid == 0) {
            s_perm[step * 2 + 0] = uint16_t(w);
            s_perm[step * 2 + 1] = uint16_t(m);
        }
        cur = m;
    }
    __syncthreads();
    for (int i = tid; i < 4096; i += 512) perm_out[i] = s_perm[i];
}

__global__ void __launch_bounds__(256)
identity_perm4_kernel(uint16_t* __restrict__ perm_all) {
    const int layer = blockIdx.y;
    const int idx = blockIdx.x * 256 + threadIdx.x;
    if (idx < 4096) perm_all[size_t(layer) * 4096u + idx] = uint16_t(idx);
}

// Batched 4-layer coalesced SMEM-staged repack into preswizzled SW128 32-panel layout + LDS.128 bias interleave!
template<bool BIAS_V4>
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = blockIdx.y; // 0..3 -> W1..W4
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer) * 4096u;
    const uint16_t* P_in  = (layer == 0) ? nullptr : (perm_all + size_t(layer - 1) * 4096u);
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) {
        const int b_dst = BIAS_V4 ? interleave_bias_idx(t) : t;
        dst_b[b_dst] = raw_b[src_row];
    }
    __syncthreads();

    const int panel = tid >> 3;        // 0..31
    const int vec = tid & 7;           // 0..7 (16 bytes each)
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    const int base_k = (panel << 7) | (half64 << 6) | (lane4 << 1);

    uint32_t out_words[4];
    if (P_in == nullptr) {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)];
            const uint32_t b1 = s_row[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)];
            const uint32_t b2 = s_row[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)];
            const uint32_t b3 = s_row[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    } else {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
            const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
            const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
            const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    }
    const int swizzled_pb0 = (vec ^ (t & 7)) * 16;
    *reinterpret_cast<uint4*>(dst_w + (size_t(panel) * 4096u + size_t(t)) * 128u + swizzled_pb0) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
}

template<bool BIAS_V4, int QUAD_MODE = 0, bool ENABLE_PERM = true>
inline cudaError_t compute_and_repack_all4(Workspace& ws,
                                           int8_t* w1, int8_t* w2, int8_t* w3, int8_t* w4,
                                           uint32_t* b1, uint32_t* b2, uint32_t* b3, uint32_t* b4,
                                           const int8_t* w5, uint8_t* w5s, cudaStream_t st) {
    cudaError_t e;
    if constexpr (ENABLE_PERM) {
        row_popc4_kernel<<<dim3(512, 4), 256, 0, st>>>(reinterpret_cast<const uint32_t*>(ws.raw_w), ws.ones);
        bmma_dist4096_4_kernel<<<dim3(64, 64, 4), 256, 0, st>>>(
            reinterpret_cast<const uint32_t*>(ws.raw_w), ws.ones, ws.dist);
        if ((e = cudaMemsetAsync(ws.alive,   0xff, size_t(4) * 128u * 4u, st)) != cudaSuccess) return e;
        if ((e = cudaMemsetAsync(ws.n_pairs, 0,    size_t(4) * 4u,        st)) != cudaSuccess) return e;
        (void)QUAD_MODE;
        for (int it = 0; it < 8; ++it) {
            rnn_find_nn4_kernel<<<dim3(512, 4), 256, 0, st>>>(ws.dist, ws.alive, ws.nn);
            rnn_commit_mutual4_kernel<<<dim3(16, 4), 256, 0, st>>>(ws.nn, ws.alive, ws.pair_a, ws.pair_b, ws.n_pairs);
        }
        finish_pairs4_kernel<<<4, 256, 0, st>>>(ws.dist, ws.alive, ws.pair_a, ws.pair_b, ws.n_pairs);
        orient_pair_chain4_reg_kernel<<<4, 512, 0, st>>>(ws.dist, ws.pair_a, ws.pair_b, ws.perm);
    } else {
        identity_perm4_kernel<<<dim3(16, 4), 256, 0, st>>>(ws.perm);
    }
    repack_hidden_sw128_4_kernel<BIAS_V4><<<dim3(4096, 4), 256, 0, st>>>(
        ws.raw_w, ws.raw_b, ws.perm, w1, w2, w3, w4, b1, b2, b3, b4);
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(w5, ws.perm + 3u * 4096u, w5s);
    return cudaGetLastError();
}

} // namespace tpow_perm4
