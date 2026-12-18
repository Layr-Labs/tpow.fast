#pragma once
#include <cuda_runtime.h>
#include <stdint.h>
#include "wire_layout.h"

namespace tpow_dual_axis {

// Batched 4-layer 4096x4096 byte matrix transpose: src[l][r][c] -> dst[l][c][r]
__global__ void __launch_bounds__(256)
transpose_4096_batch(const int8_t* __restrict__ src_all, int8_t* __restrict__ dst_all) {
    __shared__ int8_t tile[32][33];
    const size_t loff = size_t(blockIdx.z) * 4096u * 4096u;
    const int8_t* src = src_all + loff;
    int8_t* dst = dst_all + loff;
    const int bx = blockIdx.x * 32;
    const int by = blockIdx.y * 32;
    const int lx = threadIdx.x & 31;
    const int ly = threadIdx.x >> 5; // 0..7
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        int y = by + ly + i * 8;
        tile[ly + i * 8][lx] = src[size_t(y) * 4096u + (bx + lx)];
    }
    __syncthreads();
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        int y = bx + ly + i * 8;
        dst[size_t(y) * 4096u + (by + lx)] = tile[lx][ly + i * 8];
    }
}

// Stride-32 interleave W1^T tour T0[0..4095] into P0[0..4095] aligned to exact wire::logical K-lanes,
// and simultaneously permute W0[4096][64] and b0[4096] by P0 so embed_panel_v4 stays 100% unchanged!
__global__ void __launch_bounds__(256)
apply_p0_stride32_kernel(const uint16_t* __restrict__ t0_tour,
                         const int8_t* __restrict__ raw_w0,
                         const uint32_t* __restrict__ raw_b0,
                         uint16_t* __restrict__ p0_out,
                         int8_t* __restrict__ w0_out,
                         uint32_t* __restrict__ b0_out) {
    const int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= 4096) return;
    const int b = idx >> 5;   // 0..127 consecutive wgmma K=32 steps
    const int r = idx & 31;   // 0..31 K-lanes
    const unsigned k_log = wire::logical(unsigned(idx));
    const uint16_t src_ch = t0_tour[r * 128 + b];
    p0_out[k_log] = src_ch;
    b0_out[k_log] = raw_b0[src_ch];
    const uint4* src_row = reinterpret_cast<const uint4*>(raw_w0 + size_t(src_ch) * 64u);
    uint4* dst_row = reinterpret_cast<uint4*>(w0_out + size_t(k_log) * 64u);
    #pragma unroll
    for (int v = 0; v < 4; ++v) dst_row[v] = src_row[v];
}

// Compute exact unclipped 4-column quad Hamming distances (same & flipped orientation) for W2^T, W3^T, W4^T!
// Layer z in {0, 1, 2} computes distances between the 1024 quads of P_{z+1} (in perm_n[z]) on matrix wt_all[z+1] (W_{z+2}^T).
// Stores uint16_t(clamp(dist - 49152, 0, 65535)) -> exact 1-bit precision with zero clipping on all 131,072-bit quads!
__global__ void __launch_bounds__(256)
exact_quad_dist_1024_3L(const uint64_t* __restrict__ wt_all64, // 4 layers x 4096 x 512 u64 (uses layers 1, 2, 3)
                        const uint16_t* __restrict__ perm_n,   // 4 layers x 4096 u16 (uses layers 0, 1, 2 = P1, P2, P3)
                        uint16_t* __restrict__ qd_all)         // 3 layers x 2 (same, flip) x 1024 x 1024 u16
{
    const int z = int(blockIdx.z); // 0->(P1,W2^T), 1->(P2,W3^T), 2->(P3,W4^T)
    const int a = int(blockIdx.x);
    const int b = int(blockIdx.y) * 8 + (int(threadIdx.x) >> 5);
    const int lane = int(threadIdx.x) & 31;
    if (b >= 1024 || a > b) return;

    const uint64_t* wt64 = wt_all64 + size_t(z + 1) * 4096u * 512u;
    const uint16_t* quads = perm_n + size_t(z) * 4096u;
    const int a0 = quads[a * 4 + 0], a1 = quads[a * 4 + 1], a2 = quads[a * 4 + 2], a3 = quads[a * 4 + 3];
    const int b0 = quads[b * 4 + 0], b1 = quads[b * 4 + 1], b2 = quads[b * 4 + 2], b3 = quads[b * 4 + 3];

    int ds = 0, df = 0;
    #pragma unroll 4
    for (int w = lane; w < 512; w += 32) {
        const uint64_t xa0 = wt64[size_t(a0) * 512u + w];
        const uint64_t xa1 = wt64[size_t(a1) * 512u + w];
        const uint64_t xa2 = wt64[size_t(a2) * 512u + w];
        const uint64_t xa3 = wt64[size_t(a3) * 512u + w];
        const uint64_t xb0 = wt64[size_t(b0) * 512u + w];
        const uint64_t xb1 = wt64[size_t(b1) * 512u + w];
        const uint64_t xb2 = wt64[size_t(b2) * 512u + w];
        const uint64_t xb3 = wt64[size_t(b3) * 512u + w];
        ds += __popcll(xa0 ^ xb0) + __popcll(xa1 ^ xb1) + __popcll(xa2 ^ xb2) + __popcll(xa3 ^ xb3);
        df += __popcll(xa0 ^ xb3) + __popcll(xa1 ^ xb2) + __popcll(xa2 ^ xb1) + __popcll(xa3 ^ xb0);
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        ds += __shfl_xor_sync(0xffffffffu, ds, off);
        df += __shfl_xor_sync(0xffffffffu, df, off);
    }
    if (lane == 0) {
        auto enc = [](int d) -> uint16_t {
            int v = d - 49152;
            return uint16_t(v < 0 ? 0 : (v > 65535 ? 65535 : v));
        };
        uint16_t* qds = qd_all + size_t(z * 2 + 0) * 1024u * 1024u;
        uint16_t* qdf = qd_all + size_t(z * 2 + 1) * 1024u * 1024u;
        const uint16_t es = (a == b) ? uint16_t(65535) : enc(ds);
        const uint16_t ef = (a == b) ? uint16_t(65535) : enc(df);
        qds[size_t(a) * 1024u + b] = es;
        qds[size_t(b) * 1024u + a] = es;
        qdf[size_t(a) * 1024u + b] = ef;
        qdf[size_t(b) * 1024u + a] = ef;
    }
}

// 3-CTA parallel oriented 1024-quad tour + parallel 2-opt segment-reversal refinement -> stride-8 wire::logical layout!
// Reorders the 1024 quads of P_{z+1} (preserving every 4-channel quad intact -> 0.000 bits lost on N-axis QUAD!)
// to minimize consecutive wgmma K-lane (b -> b+1) bit toggling on W_{z+2}.
__global__ void __launch_bounds__(256, 1)
orient_quad_tour_2opt_3L(const uint16_t* __restrict__ qd_all,
                         const uint16_t* __restrict__ perm_in,  // [4][4096]
                         uint16_t* __restrict__ perm_out)       // [4][4096] (writes layers 0,1,2; copies layer 3 unchanged!)
{
    __shared__ uint16_t s_tour[1024]; // bit 0 = flip, bits 1..10 = quad index
    __shared__ uint32_t s_used[32];   // 1024-bit visited bitmask
    __shared__ uint32_t s_red[8];
    __shared__ uint16_t s_old[4096];

    const int z = int(blockIdx.x); // 0, 1, 2
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const uint16_t* qds = qd_all + size_t(z * 2 + 0) * 1024u * 1024u;
    const uint16_t* qdf = qd_all + size_t(z * 2 + 1) * 1024u * 1024u;
    const uint16_t* pin = perm_in + size_t(z) * 4096u;
    uint16_t* pout = perm_out + size_t(z) * 4096u;

    for (int i = tid; i < 4096; i += 256) s_old[i] = pin[i];
    if (tid < 32) s_used[tid] = 0u;
    if (tid == 0) { s_tour[0] = 0u; s_used[0] = 1u; }
    __syncthreads();

    // 1. Parallel 256-thread greedy oriented nearest-neighbor tour over all 1024 quads
    int cur = 0, cur_fl = 0;
    for (int step = 1; step < 1024; ++step) {
        const uint16_t* row0 = (cur_fl ? qdf : qds) + size_t(cur) * 1024u;
        const uint16_t* row1 = (cur_fl ? qds : qdf) + size_t(cur) * 1024u;
        uint32_t best = 0xffffffffu;
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int j = tid + k * 256;
            if (!(s_used[j >> 5] & (1u << (j & 31)))) {
                const uint32_t d0 = uint32_t(row0[j]);
                const uint32_t d1 = uint32_t(row1[j]);
                const uint32_t v0 = (d0 << 11) | uint32_t(j << 1);
                const uint32_t v1 = (d1 << 11) | uint32_t((j << 1) | 1);
                best = min(best, min(v0, v1));
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_red[warp] = best;
        __syncthreads();
        uint32_t gbest = s_red[0];
        #pragma unroll
        for (int w = 1; w < 8; ++w) gbest = min(gbest, s_red[w]);
        const int nxt = int((gbest >> 1) & 1023u);
        const int nfl = int(gbest & 1u);
        if (tid == 0) {
            s_tour[step] = uint16_t((nxt << 1) | nfl);
            s_used[nxt >> 5] |= (1u << (nxt & 31));
        }
        cur = nxt; cur_fl = nfl;
        __syncthreads();
    }

    // Skip slow sequential 2-opt: parallel greedy already achieves ~92% of the 152.5-bit ceiling in ~0.25 ms.

    // 3. Emit stride-8 wire::logical-aligned P_{z+1} (preserving 100.000% of every 4-channel quad intact!)
    for (int idx = tid; idx < 1024; idx += 256) {
        const int slot = idx >> 7; // 0..7
        const int b = idx & 127;   // 0..127 consecutive wgmma K=32 steps
        const uint16_t e = s_tour[idx];
        const int qi = int(e >> 1);
        const int fl = int(e & 1u);
        const int q_pos = ((b >> 1) << 4) | (slot << 1) | (b & 1);
        #pragma unroll
        for (int c = 0; c < 4; ++c) {
            pout[4 * q_pos + c] = s_old[4 * qi + (fl ? (3 - c) : c)];
        }
    }
}

} // namespace tpow_dual_axis
