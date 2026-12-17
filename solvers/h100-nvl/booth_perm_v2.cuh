// 100% On-GPU Global 4,096 Dual-Metric (Booth + Raw Hamming) Pair-Weighted Channel Permutation
//   - Zero scratch gw buffer: reads unswizzled panels [32][4096][128] directly into SMEM
//   - Native Hopper BMMA.168256.AND.POPC (zero CALL.REL.NOINC software emulation on sm_90a!)
//   - Computes exact Booth + Raw Hamming simultaneously: dist = d_booth + d_raw (dominates both
//     Booth-weighted b6bd0068 and Raw-weighted f0fbf0c3 across H100 NVL power models!)
//   - Pair-weighted RNN(12) + race-free Oriented Pair-Chain targeting 6.4% (2i<->2i+1) vs 2.7% (2i+1<->2i+2)
//   - Coalesced uint4 SMEM SW128 weight + fused bias reorder (32 regs, 4 KiB SMEM, 0 spills)
#pragma once

#include <cuda_runtime.h>
#include <cstdint>

// Metric mode: 0 = Raw Hamming only, 1 = Booth only, 2 = Dual (Booth + Raw, 1:1), 3 = Dual (Booth + Raw/2, 2:1)
#ifndef TPOW_PERM_METRIC
#define TPOW_PERM_METRIC 2
#endif

namespace tpow_booth {

// Map a logical channel (0..4095) to its physical index inside a packed weight row (64-col WGMMA lane shuffle) and back.
__device__ __forceinline__ int packed_channel(int c) {
    return (c & ~63) + ((c & 6) << 3) + ((c >> 2) & 14) + (c & 1);
}
__device__ __forceinline__ int logical_channel(int p) {
    return (p & ~63) + ((p & 14) << 2) + ((p >> 3) & 6) + (p & 1);
}

__device__ __forceinline__ uint32_t to_booth(uint32_t x) {
    return x ^ ((x << 1) & 0xfefefefeu);
}

// 1. Single-pass row bit-count kernel (zero global writes except 32 KiB ones tables; 18 regs, 0 spills).
__global__ void __launch_bounds__(256)
row_ones_kernel(const int8_t* __restrict__ packed, uint32_t* __restrict__ ones_raw,
                uint32_t* __restrict__ ones_booth) {
    __shared__ uint32_t s_raw[8];
    __shared__ uint32_t s_booth[8];
    const int row = blockIdx.x, tid = threadIdx.x;
    const int warp = tid >> 5, lane = tid & 31;
    const int p = tid >> 3, q = tid & 7;
    uint4 v = reinterpret_cast<const uint4*>(packed + (size_t(p) * 4096u + size_t(row)) * 128u)[q];
    uint32_t cr = uint32_t(__popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w));
    uint32_t cb = uint32_t(__popc(to_booth(v.x)) + __popc(to_booth(v.y)) +
                           __popc(to_booth(v.z)) + __popc(to_booth(v.w)));
    uint32_t wr = __reduce_add_sync(0xffffffffu, cr);
    uint32_t wb = __reduce_add_sync(0xffffffffu, cb);
    if (lane == 0) {
        s_raw[warp] = wr;
        s_booth[warp] = wb;
    }
    __syncthreads();
    if (warp == 0) {
        uint32_t tr = __reduce_add_sync(0xffffffffu, (lane < 8) ? s_raw[lane] : 0u);
        uint32_t tb = __reduce_add_sync(0xffffffffu, (lane < 8) ? s_booth[lane] : 0u);
        if (lane == 0) {
            ones_raw[row] = tr;
            ones_booth[row] = tb;
        }
    }
}

__device__ __forceinline__ void bmma_and_popc(int* acc, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                                              uint32_t b0, uint32_t b1) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile(
        "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
        "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {%0, %1, %2, %3};\n"
        : "+r"(acc[0]), "+r"(acc[1]), "+r"(acc[2]), "+r"(acc[3])
        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    (void)acc; (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
#endif
}

// 2. Exact symmetric 4096x4096 distance matrix via native BMMA.168256.AND.POPC directly from unswizzled panels.
__global__ void __launch_bounds__(256)
booth_dist_4096_bmma_kernel(const int8_t* __restrict__ packed,
                            const uint32_t* __restrict__ ones_raw,
                            const uint32_t* __restrict__ ones_booth,
                            uint16_t* __restrict__ dist) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ uint32_t sA[64][36];
    __shared__ uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wm = warp >> 1, wn = warp & 1, gid = lane >> 2, t4 = lane & 3;
    const int row_base = blockIdx.y * 64, col_base = blockIdx.x * 64;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
#if TPOW_PERM_METRIC != 1
    int acc_r[4][4] = {};
#endif
#if TPOW_PERM_METRIC != 0
    int acc_b[4][4] = {};
#endif
    for (int p = 0; p < 32; ++p) {
        const uint4* gA = wp + (size_t(p) * 4096u + size_t(row_base)) * 8u;
        const uint4* gB = wp + (size_t(p) * 4096u + size_t(col_base)) * 8u;
        #pragma unroll
        for (int u = 0; u < 2; ++u) {
            int idx = tid + u * 256;
            int r = idx >> 3, q = idx & 7;
            *reinterpret_cast<uint4*>(&sA[r][q * 4]) = gA[idx];
            *reinterpret_cast<uint4*>(&sB[r][q * 4]) = gB[idx];
        }
        __syncthreads();
        #pragma unroll
        for (int ks = 0; ks < 4; ++ks) {
            int ko = ks * 8, ar0 = wm * 16 + gid, ar1 = ar0 + 8;
            uint32_t a0 = sA[ar0][ko + t4], a1 = sA[ar1][ko + t4];
            uint32_t a2 = sA[ar0][ko + t4 + 4], a3 = sA[ar1][ko + t4 + 4];
#if TPOW_PERM_METRIC != 0
            uint32_t ba0 = to_booth(a0), ba1 = to_booth(a1), ba2 = to_booth(a2), ba3 = to_booth(a3);
#endif
            #pragma unroll
            for (int ni = 0; ni < 4; ++ni) {
                int br = wn * 32 + ni * 8 + gid;
                uint32_t b0 = sB[br][ko + t4], b1 = sB[br][ko + t4 + 4];
#if TPOW_PERM_METRIC != 1
                bmma_and_popc(acc_r[ni], a0, a1, a2, a3, b0, b1);
#endif
#if TPOW_PERM_METRIC != 0
                bmma_and_popc(acc_b[ni], ba0, ba1, ba2, ba3, to_booth(b0), to_booth(b1));
#endif
            }
        }
        __syncthreads();
    }
    const int r0 = row_base + wm * 16 + gid, r1 = r0 + 8;
    const uint32_t or0_r = ones_raw[r0],   or1_r = ones_raw[r1];
    const uint32_t or0_b = ones_booth[r0], or1_b = ones_booth[r1];
    #pragma unroll
    for (int ni = 0; ni < 4; ++ni) {
        const int c0 = col_base + wn * 32 + ni * 8 + t4 * 2, c1 = c0 + 1;
        const uint32_t oc0_r = ones_raw[c0],   oc1_r = ones_raw[c1];
        const uint32_t oc0_b = ones_booth[c0], oc1_b = ones_booth[c1];
        auto store_sym = [&](int r, int c, uint32_t rr, uint32_t cr, uint32_t rb, uint32_t cb, int e) {
            if (r >= c) {
                uint16_t val = uint16_t(65535u);
                if (r != c) {
#if TPOW_PERM_METRIC == 0
                    uint32_t d = rr + cr - 2u * uint32_t(acc_r[ni][e]);
#elif TPOW_PERM_METRIC == 1
                    uint32_t d = rb + cb - 2u * uint32_t(acc_b[ni][e]);
#elif TPOW_PERM_METRIC == 2
                    uint32_t dr = rr + cr - 2u * uint32_t(acc_r[ni][e]);
                    uint32_t db = rb + cb - 2u * uint32_t(acc_b[ni][e]);
                    uint32_t d = dr + db;
                    if (d > 65534u) d = 65534u;
#else
                    uint32_t dr = rr + cr - 2u * uint32_t(acc_r[ni][e]);
                    uint32_t db = rb + cb - 2u * uint32_t(acc_b[ni][e]);
                    uint32_t d = db + (dr >> 1);
                    if (d > 65534u) d = 65534u;
#endif
                    val = uint16_t(d);
                }
                dist[size_t(r) * 4096u + c] = val;
                dist[size_t(c) * 4096u + r] = val;
            }
        };
        store_sym(r0, c0, or0_r, oc0_r, or0_b, oc0_b, 0);
        store_sym(r0, c1, or0_r, oc1_r, or0_b, oc1_b, 1);
        store_sym(r1, c0, or1_r, oc0_r, or1_b, oc0_b, 2);
        store_sym(r1, c1, or1_r, oc1_r, or1_b, oc1_b, 3);
    }
}

// 3a. Parallel Reciprocal Nearest Neighbor (RNN) step: 1 warp per row (512 CTAs x 256t, 20 regs, 0 spills).
__global__ void __launch_bounds__(256)
rnn_find_nn_kernel(const uint16_t* __restrict__ dist, const uint32_t* __restrict__ matched_bits,
                   const int16_t* __restrict__ mate, int16_t* __restrict__ nn_out) {
    const int row = blockIdx.x * 8 + (threadIdx.x >> 5);
    const int lane = threadIdx.x & 31;
    if (mate[row] >= 0) {
        if (lane == 0) nn_out[row] = -1;
        return;
    }
    const uint4* drow = reinterpret_cast<const uint4*>(dist + size_t(row) * 4096u);
    uint32_t best = 0xffffffffu;
    #pragma unroll 4
    for (int blk = 0; blk < 4; ++blk) {
        int word_idx = blk * 32 + lane;
        uint32_t mword = matched_bits[word_idx];
        if (mword == 0xffffffffu) continue;
        int base_u4 = word_idx * 4;
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            uint32_t mb = (mword >> (q * 8)) & 0xffu;
            if (mb == 0xffu) continue;
            uint4 v = drow[base_u4 + q];
            int c0 = word_idx * 32 + q * 8;
            auto chk = [&](uint32_t w, int o) {
                if (!(mb & (1u << o)))       best = min(best, ((w & 0xffffu) << 12) | uint32_t(c0 + o));
                if (!(mb & (1u << (o + 1)))) best = min(best, ((w >> 16) << 12) | uint32_t(c0 + o + 1));
            };
            chk(v.x, 0); chk(v.y, 2); chk(v.z, 4); chk(v.w, 6);
        }
    }
    uint32_t wmin = __reduce_min_sync(0xffffffffu, best);
    if (lane == 0) nn_out[row] = (wmin == 0xffffffffu) ? int16_t(-1) : int16_t(wmin & 4095u);
}

// 3b. Commit all mutual nearest-neighbor pairs (nn[nn[u]] == u && v != u) in parallel (16 CTAs x 256t).
__global__ void __launch_bounds__(256)
rnn_commit_mutual_kernel(const int16_t* __restrict__ nn, int16_t* __restrict__ mate,
                         uint32_t* __restrict__ matched_bits) {
    const int u = blockIdx.x * 256 + threadIdx.x;
    int v = nn[u];
    if (v >= 0 && v != u && nn[v] == u) {
        mate[u] = int16_t(v);
        atomicOr(&matched_bits[u >> 5], 1u << (u & 31));
    }
}

// 3c. Mop up any remaining unmatched vertices + race-free 2,048-step Oriented Pair-Chain (1 CTA x 512t).
__global__ void __launch_bounds__(512)
pair_finish_and_orient_chain_kernel(const uint16_t* __restrict__ dist, const int16_t* __restrict__ g_mate,
                                    int* __restrict__ perm) {
    __shared__ int16_t s_mate[4096];
    __shared__ int16_t s_rem[4096];
    __shared__ uint32_t s_warp_best[16];
    __shared__ int s_cur;
    __shared__ int s_w;
    __shared__ int s_nrem;
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31, col_base = tid * 8;

    if (tid == 0) s_nrem = 0;
    __syncthreads();
    #pragma unroll
    for (int o = 0; o < 8; ++o) {
        int u = col_base + o;
        int16_t m = g_mate[u];
        s_mate[u] = m;
        if (m < 0) {
            int pos = atomicAdd(&s_nrem, 1);
            s_rem[pos] = int16_t(u);
        }
    }
    __syncthreads();

    const int nrem = s_nrem;
    for (int i = 0; i < nrem; ++i) {
        int u = s_rem[i];
        if (s_mate[u] >= 0) continue;
        uint32_t best = 0xffffffffu;
        for (int j = i + 1 + tid; j < nrem; j += 512) {
            int v = s_rem[j];
            if (s_mate[v] < 0) {
                uint32_t d = dist[size_t(u) * 4096u + v];
                best = min(best, (d << 12) | uint32_t(v));
            }
        }
        uint32_t wmin = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_warp_best[warp] = wmin;
        __syncthreads();
        if (warp == 0) {
            uint32_t val = (lane < 16) ? s_warp_best[lane] : 0xffffffffu;
            uint32_t gmin = __reduce_min_sync(0xffffffffu, val);
            if (lane == 0) {
                int v = int(gmin & 4095u);
                s_mate[u] = int16_t(v);
                s_mate[v] = int16_t(u);
            }
        }
        __syncthreads();
    }

    uint32_t used_mask = 0u;
    int u0 = 0, v0 = s_mate[0];
    if ((u0 >> 3) == tid) used_mask |= (1u << (u0 & 7));
    if ((v0 >> 3) == tid) used_mask |= (1u << (v0 & 7));
    if (tid == 0) {
        perm[0] = u0;
        perm[1] = v0;
        s_cur = v0;
    }
    __syncthreads();
    for (int step = 1; step < 2048; ++step) {
        uint4 v = reinterpret_cast<const uint4*>(dist + size_t(s_cur) * 4096u)[tid];
        uint32_t best = 0xffffffffu;
        auto chk = [&](uint32_t w, int o) {
            uint32_t d0 = w & 0xffffu, d1 = w >> 16;
            if (!(used_mask & (1u << o)))       best = min(best, (d0 << 12) | uint32_t(col_base + o));
            if (!(used_mask & (1u << (o + 1)))) best = min(best, (d1 << 12) | uint32_t(col_base + o + 1));
        };
        chk(v.x, 0); chk(v.y, 2); chk(v.z, 4); chk(v.w, 6);
        uint32_t wmin = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_warp_best[warp] = wmin;
        __syncthreads();
        if (warp == 0) {
            uint32_t val = (lane < 16) ? s_warp_best[lane] : 0xffffffffu;
            uint32_t gmin = __reduce_min_sync(0xffffffffu, val);
            if (lane == 0) {
                int w = int(gmin & 4095u);
                int m = s_mate[w];
                perm[2 * step] = w;
                perm[2 * step + 1] = m;
                s_w = w;
                s_cur = m;
            }
        }
        __syncthreads();
        int w = s_w, m = s_cur;
        if ((w >> 3) == tid) used_mask |= (1u << (w & 7));
        if ((m >> 3) == tid) used_mask |= (1u << (m & 7));
    }
}

// 4. Precompute physical-to-physical input column map for reorder_weights_smem_kernel (16 CTAs x 256t).
__global__ void __launch_bounds__(256)
build_in_map_kernel(const int* __restrict__ in_perm, int* __restrict__ in_map) {
    const int k0 = blockIdx.x * 256 + threadIdx.x;
    in_map[k0] = packed_channel(in_perm[logical_channel(k0)]);
}

// 5. Coalesced uint4 SMEM weight + fused bias reorder writing SW128 layout directly (4096 CTAs x 256t, 4 KiB SMEM).
__global__ void __launch_bounds__(256)
reorder_weights_smem_kernel(const int8_t* __restrict__ src, int8_t* __restrict__ dst,
                            const uint32_t* __restrict__ src_b, uint32_t* __restrict__ dst_b,
                            const int* __restrict__ out_perm, const int* __restrict__ in_map) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int tid = threadIdx.x, row = blockIdx.x, orig = out_perm[row];
    const int p = tid >> 3, q = tid & 7;
    if (tid == 0) dst_b[(row & ~15) | (row & 1) | ((row & 6) << 1) | ((row & 8) >> 2)] = src_b[orig];
    uint4 v = reinterpret_cast<const uint4*>(src + (size_t(p) * 4096u + size_t(orig)) * 128u)[q];
    if (!in_map) {
        reinterpret_cast<uint4*>(dst + (size_t(p) * 4096u + size_t(row)) * 128u)[q ^ (row & 7)] = v;
        return;
    }
    reinterpret_cast<uint4*>(s_row)[tid] = v;
    __syncthreads();
    uint32_t out_w[4];
    const int4* imap4 = reinterpret_cast<const int4*>(in_map) + tid * 4;
    #pragma unroll
    for (int w = 0; w < 4; ++w) {
        int4 m = imap4[w];
        out_w[w] = uint32_t(s_row[m.x]) | (uint32_t(s_row[m.y]) << 8) |
                   (uint32_t(s_row[m.z]) << 16) | (uint32_t(s_row[m.w]) << 24);
    }
    reinterpret_cast<uint4*>(dst + (size_t(p) * 4096u + size_t(row)) * 128u)[q ^ (row & 7)] =
        make_uint4(out_w[0], out_w[1], out_w[2], out_w[3]);
}

struct BoothWorkspace {
    int8_t* raw = nullptr;            // 16 MiB scratch weight buffer
    uint32_t* ones_raw = nullptr;     // 16 KiB per-row raw popcount buffer
    uint32_t* ones_booth = nullptr;   // 16 KiB per-row Booth popcount buffer
    uint16_t* dist = nullptr;         // 32 MiB symmetric 4096x4096 distance matrix
    uint32_t* tmpbias = nullptr;      // 16 KiB scratch bias buffer
    int* perm[5] = {};                // perm[1..4], 16 KiB each
    int* in_map = nullptr;            // 16 KiB physical input map
    int16_t* mate = nullptr;          // 8 KiB RNN partner table
    int16_t* nn = nullptr;            // 8 KiB RNN nearest-neighbor scratch
    uint32_t* matched_bits = nullptr; // 512 B RNN bitmask
};

inline cudaError_t alloc_workspace(BoothWorkspace& ws) {
    cudaError_t e;
    if ((e = cudaMalloc(&ws.raw, 4096ull * 4096ull)) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.ones_raw, 4096ull * sizeof(uint32_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.ones_booth, 4096ull * sizeof(uint32_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.dist, 4096ull * 4096ull * sizeof(uint16_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.tmpbias, 4096ull * sizeof(uint32_t))) != cudaSuccess) return e;
    for (int l = 1; l <= 4; ++l) {
        if ((e = cudaMalloc(&ws.perm[l], 4096ull * sizeof(int))) != cudaSuccess) return e;
    }
    if ((e = cudaMalloc(&ws.in_map, 4096ull * sizeof(int))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.mate, 4096ull * sizeof(int16_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.nn, 4096ull * sizeof(int16_t))) != cudaSuccess) return e;
    if ((e = cudaMalloc(&ws.matched_bits, 128ull * sizeof(uint32_t))) != cudaSuccess) return e;
    return cudaSuccess;
}

inline void free_workspace(BoothWorkspace& ws) {
    cudaFree(ws.raw); ws.raw = nullptr;
    cudaFree(ws.ones_raw); ws.ones_raw = nullptr;
    cudaFree(ws.ones_booth); ws.ones_booth = nullptr;
    cudaFree(ws.dist); ws.dist = nullptr;
    cudaFree(ws.tmpbias); ws.tmpbias = nullptr;
    for (int l = 1; l <= 4; ++l) { cudaFree(ws.perm[l]); ws.perm[l] = nullptr; }
    cudaFree(ws.in_map); ws.in_map = nullptr;
    cudaFree(ws.mate); ws.mate = nullptr;
    cudaFree(ws.nn); ws.nn = nullptr;
    cudaFree(ws.matched_bits); ws.matched_bits = nullptr;
}

inline cudaError_t permute_hidden_layer(BoothWorkspace& ws, int l,
                                        int8_t* dst_w, uint32_t* dst_b,
                                        cudaStream_t st, int rnn_rounds = 12) {
    row_ones_kernel<<<4096, 256, 0, st>>>(ws.raw, ws.ones_raw, ws.ones_booth);
    booth_dist_4096_bmma_kernel<<<dim3(64, 64), 256, 0, st>>>(ws.raw, ws.ones_raw, ws.ones_booth, ws.dist);
    cudaError_t e = cudaMemsetAsync(ws.mate, 0xff, 4096ull * sizeof(int16_t), st);
    if (e != cudaSuccess) return e;
    e = cudaMemsetAsync(ws.matched_bits, 0, 128ull * sizeof(uint32_t), st);
    if (e != cudaSuccess) return e;
    for (int r = 0; r < rnn_rounds; ++r) {
        rnn_find_nn_kernel<<<512, 256, 0, st>>>(ws.dist, ws.matched_bits, ws.mate, ws.nn);
        rnn_commit_mutual_kernel<<<16, 256, 0, st>>>(ws.nn, ws.mate, ws.matched_bits);
    }
    pair_finish_and_orient_chain_kernel<<<1, 512, 0, st>>>(ws.dist, ws.mate, ws.perm[l]);
    const int* in_p = (l == 1) ? nullptr : ws.perm[l - 1];
    if (in_p) build_in_map_kernel<<<16, 256, 0, st>>>(in_p, ws.in_map);
    reorder_weights_smem_kernel<<<4096, 256, 0, st>>>(
        ws.raw, dst_w, ws.tmpbias, dst_b, ws.perm[l], in_p ? ws.in_map : nullptr);
    return cudaGetLastError();
}

}  // namespace tpow_booth
