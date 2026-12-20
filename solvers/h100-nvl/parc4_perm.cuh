#pragma once

#include <cuda_runtime.h>
#include <cstdint>

#ifndef TPOW_W0_PERM
#define TPOW_W0_PERM 1
#endif

namespace tpow_parc4 {

static constexpr int kN = 4096;
static constexpr int kQuads = kN / 4; // 1024
static constexpr int kHiddenLayers = 4;
static constexpr int kLayers = TPOW_W0_PERM ? 5 : 4;

struct Prop4 {
    uint16_t a, b, c, d;
    uint32_t tag;
};

// Scratch layout inside S.page (starting right after raw_w_14 [64 MiB] + raw_b_14 [64 KiB]):
//   dist_u8  : 4 * 4096 * 4096 B = 67,108,864 B (64 MiB)
//   qdist    : 4 * 4096 * 1024 * 4 B = 67,108,864 B (64 MiB, coalesced uchar4 table for Par32-D4)
//   row_popc : 4 * 4096 * 4 B = 65,536 B
//   u_pot    : 2 * 4 * 4096 * 2 B = 65,536 B (ping-pong int16 dual potentials)
//   free_v   : 4 * 4096 B = 16,384 B
//   claim    : 4 * 4096 * 4 B = 65,536 B
//   props    : 4 * 4096 * sizeof(Prop4) = 196,608 B
//   sq       : 4 * 1024 * 4 * 2 B = 32,768 B
//   n_quads  : 4 * 4 B = 16 B
// Total scratch after raw_b_14: ~134.6 MiB (<< 6.96 GiB S.page, 100% overwritten later by embed).
template <int NLayers>
struct WorkspaceT {
    uint8_t*  dist_u8;
    uint32_t* qdist;
    uint32_t* row_popc;
    int16_t*  u0;
    int16_t*  u1;
    uint8_t*  free_v;
    uint32_t* claim;
    Prop4*    props;
    uint16_t* sq;
    uint32_t* n_quads;

    static constexpr size_t align256_sz(size_t bytes) {
        return (bytes + 255ull) & ~255ull;
    }

    static constexpr size_t byte_size() {
        return align256_sz(size_t(NLayers) * kN * kN) +
               align256_sz(size_t(NLayers) * kN * kQuads * sizeof(uint32_t)) +
               align256_sz(size_t(NLayers) * kN * sizeof(uint32_t)) +
               align256_sz(size_t(NLayers) * kN * sizeof(int16_t)) +
               align256_sz(size_t(NLayers) * kN * sizeof(int16_t)) +
               align256_sz(size_t(NLayers) * kN) +
               align256_sz(size_t(NLayers) * kN * sizeof(uint32_t)) +
               align256_sz(size_t(NLayers) * kN * sizeof(Prop4)) +
               align256_sz(size_t(NLayers) * kQuads * 4 * sizeof(uint16_t)) +
               align256_sz(size_t(NLayers) * sizeof(uint32_t));
    }

    static WorkspaceT from_base(uint8_t* p) {
        auto align256 = [](uint8_t*& cur, size_t bytes) -> uint8_t* {
            uint8_t* r = cur;
            cur += align256_sz(bytes);
            return r;
        };
        WorkspaceT w{};
        w.dist_u8  = align256(p, size_t(NLayers) * kN * kN);
        w.qdist    = reinterpret_cast<uint32_t*>(align256(p, size_t(NLayers) * kN * kQuads * sizeof(uint32_t)));
        w.row_popc = reinterpret_cast<uint32_t*>(align256(p, size_t(NLayers) * kN * sizeof(uint32_t)));
        w.u0       = reinterpret_cast<int16_t*>(align256(p, size_t(NLayers) * kN * sizeof(int16_t)));
        w.u1       = reinterpret_cast<int16_t*>(align256(p, size_t(NLayers) * kN * sizeof(int16_t)));
        w.free_v   = align256(p, size_t(NLayers) * kN);
        w.claim    = reinterpret_cast<uint32_t*>(align256(p, size_t(NLayers) * kN * sizeof(uint32_t)));
        w.props    = reinterpret_cast<Prop4*>(align256(p, size_t(NLayers) * kN * sizeof(Prop4)));
        w.sq       = reinterpret_cast<uint16_t*>(align256(p, size_t(NLayers) * kQuads * 4 * sizeof(uint16_t)));
        w.n_quads  = reinterpret_cast<uint32_t*>(align256(p, size_t(NLayers) * sizeof(uint32_t)));
        return w;
    }
};

using Workspace = WorkspaceT<kLayers>;

// Exact 4-byte SWAR Radix-4 Booth active-negation + signed/positive CSA feature byte (0 cross-byte bleed):
//   bits {6,4,2}: an_3 = b7 & ~(b6 & b5), an_2 = b5 & ~(b4 & b3), an_1 = b3 & ~(b2 & b1)
//   bits {7,3,1}: b7, b3, b1
//   bit  {5}    : an_0 = b1
//   bit  {0}    : pos  = (~b7) & (byte != 0)
__device__ __host__ __forceinline__ uint32_t booth8c_swar(uint32_t x) {
    const uint32_t an321 = ((x >> 1) & ~(x & (x << 1))) & 0x54545454u;
    const uint32_t b731  = x & 0x8a8a8a8au;
    const uint32_t an0   = (x << 4) & 0x20202020u;
    const uint32_t pos   = (((~x) & ((x & 0x7f7f7f7fu) + 0x7f7f7f7fu)) >> 7) & 0x01010101u;
    return an321 | b731 | an0 | pos;
}

__global__ void __launch_bounds__(256)
init_popc_w0_only_kernel(int16_t* __restrict__ u0,
                         uint8_t* __restrict__ free_v,
                         uint32_t* __restrict__ n_quads) {
    const int row = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (row < kN) {
        u0[row] = 0;
        free_v[row] = 1u;
        if (row == 0) n_quads[0] = 0u;
    }
}

// 1. Zero-DRAM Dual-ParC4 state initialization across kLayers x 4096 rows (16 CTAs x 256 threads/layer).
__global__ void __launch_bounds__(256)
init_popc_and_state_kernel(int16_t* __restrict__ u0,
                           uint8_t* __restrict__ free_v,
                           uint32_t* __restrict__ n_quads) {
    const int layer = int(blockIdx.y);
    const int row = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (row < kN) {
        const size_t idx = size_t(layer) * kN + size_t(row);
        u0[idx] = 0;
        free_v[idx] = 1u;
        if (row == 0) n_quads[layer] = 0u;
    }
}

// 2. Native SM90 BMMA.168256.XOR.POPC 128x128 upper-triangular 4096x4096 Raw8 + Booth8C distance matrix builder.
// Grid: dim3(528, 4) = 2,112 CTAs = 16.000 exact waves on 132 SMs; Block: 512 (16 warps = 4x4 warps of 32x32).
// Static SMEM: 40,960 B <= 48 KiB limit, 0 software CALLs, 0 spills, 0 extra global/SMEM traffic for Booth8C.
__global__ void __launch_bounds__(512)
bmma_dist_128x128_and_4096(const int8_t* __restrict__ raw_w_all,
                           uint8_t* __restrict__ dist_all) {
    __shared__ __align__(16) uint32_t sA[2][128][20];
    __shared__ __align__(16) uint32_t sB[2][128][20];
    static_assert((sizeof(sA[0][0]) % 16u) == 0u && sizeof(sA) + sizeof(sB) <= 49152u);

    const int tri = int(blockIdx.x); // 0..527 -> 0 <= bx <= by < 32
    int by = 0;
    if ((((by | 16) * ((by | 16) + 1)) >> 1) <= tri) by |= 16;
    if ((((by |  8) * ((by |  8) + 1)) >> 1) <= tri) by |=  8;
    if ((((by |  4) * ((by |  4) + 1)) >> 1) <= tri) by |=  4;
    if ((((by |  2) * ((by |  2) + 1)) >> 1) <= tri) by |=  2;
    if ((((by |  1) * ((by |  1) + 1)) >> 1) <= tri) by |=  1;
    const int bx = tri - ((by * (by + 1)) >> 1);

    const int layer = int(blockIdx.y);
    const int row0 = by * 128, col0 = bx * 128;
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 2, wx = warp & 3;
    const int g = lane >> 2, t = lane & 3;

    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_all + size_t(layer) * kN * kN);
    auto load_stage = [&](int p, int st) {
        const int r = tid >> 2, c = tid & 3; // 128 rows x 4 uint4 (64 B = 512 bits)
        const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
        const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
        const uint4* srcA = wp + size_t(row0 + r) * 256u + size_t(p * 4 + c);
        const uint4* srcB = wp + size_t(col0 + r) * 256u + size_t(p * 4 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
#else
        reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
        reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
#endif
    };

    int acc[2][4][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

    for (int p = 0; p < 64; ++p) {
        const int st = p & 1;
        if (p + 1 < 64) {
            load_stage(p + 1, st ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.commit_group;" ::: "memory");
#endif
        }
        #pragma unroll
        for (int k = 0; k < 2; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4], bb0[4], bb1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                const uint32_t v0 = sB[st][br][kw], v1 = sB[st][br][kw + 4];
                b0[nj]  = v0;
                b1[nj]  = v1;
                bb0[nj] = booth8c_swar(v0);
                bb1[nj] = booth8c_swar(v1);
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[st][ar][kw],     a1 = sA[st][ar + 8][kw];
                const uint32_t a2 = sA[st][ar][kw + 4], a3 = sA[st][ar + 8][kw + 4];
                const uint32_t ba0 = booth8c_swar(a0),  ba1 = booth8c_swar(a1);
                const uint32_t ba2 = booth8c_swar(a2),  ba3 = booth8c_swar(a3);
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};\n\t"
                                 "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%10,%11,%12,%13}, {%14,%15}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]),
                                   "r"(ba0), "r"(ba1), "r"(ba2), "r"(ba3), "r"(bb0[nj]), "r"(bb1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
                    (void)ba0; (void)ba1; (void)ba2; (void)ba3;
#endif
                }
            }
        }
        if (p + 1 < 64) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

    auto q8 = [](int xor_v, bool diag) -> uint8_t {
        if (diag) return 255u;
        int q = (xor_v - 31328) >> 3;
        return uint8_t(q < 0 ? 0 : (q > 254 ? 254 : q));
    };

    uint8_t* dst = dist_all + size_t(layer) * kN * kN;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int lr0 = wy * 32 + mi * 16 + g;
        const int r0 = row0 + lr0, r1 = r0 + 8;
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int lc0 = wx * 32 + nj * 8 + t * 2;
            const int c0 = col0 + lc0, c1 = c0 + 1;
            const uint8_t v0 = q8(acc[mi][nj][0], r0 == c0);
            const uint8_t v1 = q8(acc[mi][nj][1], r0 == c1);
            const uint8_t v2 = q8(acc[mi][nj][2], r1 == c0);
            const uint8_t v3 = q8(acc[mi][nj][3], r1 == c1);
            if (r0 >= c0) { dst[size_t(r0) * kN + c0] = v0; dst[size_t(c0) * kN + r0] = v0; }
            if (r0 >= c1) { dst[size_t(r0) * kN + c1] = v1; dst[size_t(c1) * kN + r0] = v1; }
            if (r1 >= c0) { dst[size_t(r1) * kN + c0] = v2; dst[size_t(c0) * kN + r1] = v2; }
            if (r1 >= c1) { dst[size_t(r1) * kN + c1] = v3; dst[size_t(c1) * kN + r1] = v3; }
        }
    }
}

#if TPOW_W0_PERM
// 2b. Single-stage (512-bit = 64 B/row) SM90 BMMA.168256.XOR.POPC 128x128 Raw8 + Booth8C W0 distance builder (~15 us).
// Grid: 528 = 4.000 exact waves on 132 SMs; Block: 512 (20 KiB static SMEM -> 2 CTAs/SM, 0 spills).
__global__ void __launch_bounds__(512)
bmma_dist_w0_128x128_and_4096(const int8_t* __restrict__ raw_w0,
                              uint8_t* __restrict__ dist_w0) {
    __shared__ __align__(16) uint32_t sA[128][20];
    __shared__ __align__(16) uint32_t sB[128][20];
    static_assert((sizeof(sA[0]) % 16u) == 0u && sizeof(sA) + sizeof(sB) <= 49152u);

    const int tri = int(blockIdx.x); // 0..527 -> 0 <= bx <= by < 32
    int by = 0;
    if ((((by | 16) * ((by | 16) + 1)) >> 1) <= tri) by |= 16;
    if ((((by |  8) * ((by |  8) + 1)) >> 1) <= tri) by |=  8;
    if ((((by |  4) * ((by |  4) + 1)) >> 1) <= tri) by |=  4;
    if ((((by |  2) * ((by |  2) + 1)) >> 1) <= tri) by |=  2;
    if ((((by |  1) * ((by |  1) + 1)) >> 1) <= tri) by |=  1;
    const int bx = tri - ((by * (by + 1)) >> 1);

    const int row0 = by * 128, col0 = bx * 128;
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 2, wx = warp & 3;
    const int g = lane >> 2, t = lane & 3;

    {
        const uint4* wp = reinterpret_cast<const uint4*>(raw_w0);
        const int r = tid >> 2, c = tid & 3; // 128 rows x 4 uint4 (64 B = 512 bits)
        const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[r][c * 4]));
        const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[r][c * 4]));
        const uint4* srcA = wp + size_t(row0 + r) * 4u + size_t(c);
        const uint4* srcB = wp + size_t(col0 + r) * 4u + size_t(c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
        asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#else
        reinterpret_cast<uint4*>(sA[r])[c] = *srcA;
        reinterpret_cast<uint4*>(sB[r])[c] = *srcB;
#endif
    }
    __syncthreads();

    int acc[2][4][4] = {};
    #pragma unroll
    for (int k = 0; k < 2; ++k) {
        const int kw = k * 8 + t;
        uint32_t b0[4], b1[4], bb0[4], bb1[4];
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int br = wx * 32 + nj * 8 + g;
            const uint32_t v0 = sB[br][kw], v1 = sB[br][kw + 4];
            b0[nj]  = v0;
            b1[nj]  = v1;
            bb0[nj] = booth8c_swar(v0);
            bb1[nj] = booth8c_swar(v1);
        }
        #pragma unroll
        for (int mi = 0; mi < 2; ++mi) {
            const int ar = wy * 32 + mi * 16 + g;
            const uint32_t a0 = sA[ar][kw],     a1 = sA[ar + 8][kw];
            const uint32_t a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
            const uint32_t ba0 = booth8c_swar(a0), ba1 = booth8c_swar(a1);
            const uint32_t ba2 = booth8c_swar(a2), ba3 = booth8c_swar(a3);
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                             "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};\n\t"
                             "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                             "{%0,%1,%2,%3}, {%10,%11,%12,%13}, {%14,%15}, {%0,%1,%2,%3};"
                             : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                             : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]),
                               "r"(ba0), "r"(ba1), "r"(ba2), "r"(ba3), "r"(bb0[nj]), "r"(bb1[nj]));
#else
                (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
                (void)ba0; (void)ba1; (void)ba2; (void)ba3;
#endif
            }
        }
    }

    auto q8 = [](int xor_v, bool diag) -> uint8_t {
        if (diag) return 255u;
        int q = (xor_v - 256) >> 1;
        return uint8_t(q < 0 ? 0 : (q > 254 ? 254 : q));
    };

    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int lr0 = wy * 32 + mi * 16 + g;
        const int r0 = row0 + lr0, r1 = r0 + 8;
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int lc0 = wx * 32 + nj * 8 + t * 2;
            const int c0 = col0 + lc0, c1 = c0 + 1;
            const uint8_t v0 = q8(acc[mi][nj][0], r0 == c0);
            const uint8_t v1 = q8(acc[mi][nj][1], r0 == c1);
            const uint8_t v2 = q8(acc[mi][nj][2], r1 == c0);
            const uint8_t v3 = q8(acc[mi][nj][3], r1 == c1);
            if (r0 >= c0) { dist_w0[size_t(r0) * kN + c0] = v0; dist_w0[size_t(c0) * kN + r0] = v0; }
            if (r0 >= c1) { dist_w0[size_t(r0) * kN + c1] = v1; dist_w0[size_t(c1) * kN + r0] = v1; }
            if (r1 >= c0) { dist_w0[size_t(r1) * kN + c0] = v2; dist_w0[size_t(c0) * kN + r1] = v2; }
            if (r1 >= c1) { dist_w0[size_t(r1) * kN + c1] = v3; dist_w0[size_t(c1) * kN + r1] = v3; }
        }
    }
}
#endif

// 3. LP Dual-Potential Relaxation Pass: u_out[i] = (min1 + min2) / 4 over free vertices j != i.
// Grid: dim3(512, 4), Block: 256 (8 warps/CTA -> 8 rows/CTA, 1 warp/row; 12 KiB SMEM cache for u_in & free_v).
__global__ void __launch_bounds__(256)
dual_pot_4096_kernel(const uint8_t* __restrict__ dist_all,
                     const uint8_t* __restrict__ free_all,
                     const int16_t* __restrict__ u_in_all,
                     int16_t* __restrict__ u_out_all,
                     bool zero_init) {
    __shared__ __align__(16) int16_t s_u[kN];
    __shared__ __align__(16) uint8_t s_free[kN];

    const int layer = int(blockIdx.y);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const size_t lbase = size_t(layer) * kN;
    const uint8_t* lfree = free_all + lbase;
    const int16_t* lu_in = u_in_all + lbase;

    for (int idx = tid * 16; idx < kN; idx += 256 * 16) {
        *reinterpret_cast<uint4*>(&s_free[idx]) = *reinterpret_cast<const uint4*>(&lfree[idx]);
        if (zero_init) {
            *reinterpret_cast<uint4*>(&s_u[idx])     = make_uint4(0, 0, 0, 0);
            *reinterpret_cast<uint4*>(&s_u[idx + 8]) = make_uint4(0, 0, 0, 0);
        } else {
            *reinterpret_cast<uint4*>(&s_u[idx])     = *reinterpret_cast<const uint4*>(&lu_in[idx]);
            *reinterpret_cast<uint4*>(&s_u[idx + 8]) = *reinterpret_cast<const uint4*>(&lu_in[idx + 8]);
        }
    }
    __syncthreads();

    const int row = int(blockIdx.x) * 8 + warp;
    if (!s_free[row]) {
        if (lane == 0) u_out_all[lbase + row] = 0;
        return;
    }

    const uint4* drow4 = reinterpret_cast<const uint4*>(dist_all + (lbase + size_t(row)) * kN);
    uint32_t m1 = 0xffffffffu, m2 = 0xffffffffu;
    #pragma unroll 4
    for (int k = 0; k < 8; ++k) {
        const int vec = k * 32 + lane;
        const int j0 = vec * 16;
        const uint4 dv = drow4[vec];
        const uint4 fv = reinterpret_cast<const uint4*>(s_free)[vec];
        const uint8_t db[16] = {
            uint8_t(dv.x), uint8_t(dv.x >> 8), uint8_t(dv.x >> 16), uint8_t(dv.x >> 24),
            uint8_t(dv.y), uint8_t(dv.y >> 8), uint8_t(dv.y >> 16), uint8_t(dv.y >> 24),
            uint8_t(dv.z), uint8_t(dv.z >> 8), uint8_t(dv.z >> 16), uint8_t(dv.z >> 24),
            uint8_t(dv.w), uint8_t(dv.w >> 8), uint8_t(dv.w >> 16), uint8_t(dv.w >> 24)
        };
        const uint8_t fb[16] = {
            uint8_t(fv.x), uint8_t(fv.x >> 8), uint8_t(fv.x >> 16), uint8_t(fv.x >> 24),
            uint8_t(fv.y), uint8_t(fv.y >> 8), uint8_t(fv.y >> 16), uint8_t(fv.y >> 24),
            uint8_t(fv.z), uint8_t(fv.z >> 8), uint8_t(fv.z >> 16), uint8_t(fv.z >> 24),
            uint8_t(fv.w), uint8_t(fv.w >> 8), uint8_t(fv.w >> 16), uint8_t(fv.w >> 24)
        };
        #pragma unroll
        for (int b = 0; b < 16; ++b) {
            const int j = j0 + b;
            if (fb[b] && j != row) {
                const int v = 2 * int(db[b]) - int(s_u[j]);
                const uint32_t packed = (uint32_t(v + 4096) << 12) | uint32_t(j);
                if (packed < m1) { m2 = m1; m1 = packed; }
                else if (packed < m2) { m2 = packed; }
            }
        }
    }
    const uint32_t w1 = __reduce_min_sync(0xffffffffu, m1);
    if (m1 == w1) m1 = m2;
    const uint32_t w2 = __reduce_min_sync(0xffffffffu, m1);
    if (lane == 0) {
        int16_t out_v = 0;
        if (w2 != 0xffffffffu) {
            const int v1 = int(w1 >> 12) - 4096;
            const int v2 = int(w2 >> 12) - 4096;
            out_v = int16_t((v1 + v2) / 4);
        }
        u_out_all[lbase + row] = out_v;
    }
}

// Reset claim[] and props[] before each proposal round.
template <int NLayers = kLayers>
__global__ void __launch_bounds__(256)
parc4_reset_claims_kernel(uint32_t* __restrict__ claim_all, Prop4* __restrict__ props_all) {
    const int idx = int(blockIdx.x) * 256 + int(threadIdx.x);
    if (idx < NLayers * kN) {
        claim_all[idx] = 0xffffffffu;
        props_all[idx] = {0, 0, 0, 0, 0xffffffffu};
    }
}

// 4. Parallel 10:9:10:7 4-Cycle Proposal Kernel over Dual-Adjusted Reduced Costs.
// Grid: dim3(512, 4), Block: 256 (8 warps/CTA -> 8 vertices/CTA, 1 warp/vertex `a`).
__global__ void __launch_bounds__(256)
parc4_propose_kernel(const uint8_t* __restrict__ dist_all,
                     const uint8_t* __restrict__ free_all,
                     const int16_t* __restrict__ u_all,
                     Prop4* __restrict__ props_all,
                     uint32_t* __restrict__ claim_all) {
    __shared__ __align__(16) int16_t s_u[kN];
    __shared__ __align__(16) uint8_t s_free[kN];
    __shared__ uint32_t s_any_free;

    const int layer = int(blockIdx.y);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const size_t lbase = size_t(layer) * kN;
    const uint8_t* lfree = free_all + lbase;
    const int16_t* lu = u_all + lbase;
    const int a0 = int(blockIdx.x) * 8;

    if (tid == 0) {
        uint32_t any = 0u;
        #pragma unroll
        for (int w = 0; w < 8; ++w) any |= uint32_t(lfree[a0 + w]);
        s_any_free = any;
    }
    __syncthreads();
    if (!s_any_free) return;

    for (int idx = tid * 16; idx < kN; idx += 256 * 16) {
        *reinterpret_cast<uint4*>(&s_free[idx]) = *reinterpret_cast<const uint4*>(&lfree[idx]);
        *reinterpret_cast<uint4*>(&s_u[idx])     = *reinterpret_cast<const uint4*>(&lu[idx]);
        *reinterpret_cast<uint4*>(&s_u[idx + 8]) = *reinterpret_cast<const uint4*>(&lu[idx + 8]);
    }
    __syncthreads();

    const int a = a0 + warp;
    if (!s_free[a]) return;

    const uint8_t* ldist = dist_all + lbase * kN;
    const uint4* da4 = reinterpret_cast<const uint4*>(ldist + size_t(a) * kN);
    const int ua = int(s_u[a]);

    uint32_t m1 = 0xffffffffu, m2 = 0xffffffffu, m3 = 0xffffffffu;
    #pragma unroll 4
    for (int k = 0; k < 8; ++k) {
        const int vec = k * 32 + lane;
        const int j0 = vec * 16;
        const uint4 dv = da4[vec];
        const uint4 fv = reinterpret_cast<const uint4*>(s_free)[vec];
        const uint8_t db[16] = {
            uint8_t(dv.x), uint8_t(dv.x >> 8), uint8_t(dv.x >> 16), uint8_t(dv.x >> 24),
            uint8_t(dv.y), uint8_t(dv.y >> 8), uint8_t(dv.y >> 16), uint8_t(dv.y >> 24),
            uint8_t(dv.z), uint8_t(dv.z >> 8), uint8_t(dv.z >> 16), uint8_t(dv.z >> 24),
            uint8_t(dv.w), uint8_t(dv.w >> 8), uint8_t(dv.w >> 16), uint8_t(dv.w >> 24)
        };
        const uint8_t fb[16] = {
            uint8_t(fv.x), uint8_t(fv.x >> 8), uint8_t(fv.x >> 16), uint8_t(fv.x >> 24),
            uint8_t(fv.y), uint8_t(fv.y >> 8), uint8_t(fv.y >> 16), uint8_t(fv.y >> 24),
            uint8_t(fv.z), uint8_t(fv.z >> 8), uint8_t(fv.z >> 16), uint8_t(fv.z >> 24),
            uint8_t(fv.w), uint8_t(fv.w >> 8), uint8_t(fv.w >> 16), uint8_t(fv.w >> 24)
        };
        #pragma unroll
        for (int b = 0; b < 16; ++b) {
            const int j = j0 + b;
            if (fb[b] && j != a) {
                const int cred = 2 * int(db[b]) - ua - int(s_u[j]);
                const uint32_t pk = (uint32_t(cred + 4096) << 12) | uint32_t(j);
                if (pk < m1) { m3 = m2; m2 = m1; m1 = pk; }
                else if (pk < m2) { m3 = m2; m2 = pk; }
                else if (pk < m3) { m3 = pk; }
            }
        }
    }
    const uint32_t w1 = __reduce_min_sync(0xffffffffu, m1);
    if (m1 == w1) { m1 = m2; m2 = m3; }
    const uint32_t w2 = __reduce_min_sync(0xffffffffu, m1);
    if (w2 == 0xffffffffu) return;
    if (m1 == w2) { m1 = m2; }
    const uint32_t w3 = __reduce_min_sync(0xffffffffu, m1);

    const int b1 = int(w1 & 4095u), c_ab1 = int(w1 >> 12) - 4096;
    const int b2 = int(w2 & 4095u), c_ab2 = int(w2 >> 12) - 4096;
    const bool has3 = (w3 != 0xffffffffu);
    const int b3 = has3 ? int(w3 & 4095u) : b2;
    const int c_ab3 = has3 ? (int(w3 >> 12) - 4096) : c_ab2;

    const uint4* db1_4 = reinterpret_cast<const uint4*>(ldist + size_t(b1) * kN);
    const uint4* db2_4 = reinterpret_cast<const uint4*>(ldist + size_t(b2) * kN);
    const uint4* db3_4 = reinterpret_cast<const uint4*>(ldist + size_t(b3) * kN);
    const int ub1 = int(s_u[b1]), ub2 = int(s_u[b2]), ub3 = int(s_u[b3]);

    // Precompute base 10*Cred(a,bb) + 7*Cred(dd,a) for all 6 directed (bb, dd) pairs:
    // 0:(b1,b2), 1:(b2,b1), 2:(b1,b3), 3:(b3,b1), 4:(b2,b3), 5:(b3,b2)
    const int base0 = 10 * c_ab1 + 7 * c_ab2;
    const int base1 = 10 * c_ab2 + 7 * c_ab1;
    const int base2 = 10 * c_ab1 + 7 * c_ab3;
    const int base3 = 10 * c_ab3 + 7 * c_ab1;
    const int base4 = 10 * c_ab2 + 7 * c_ab3;
    const int base5 = 10 * c_ab3 + 7 * c_ab2;

    uint32_t best_pk = 0xffffffffu;
    #pragma unroll 2
    for (int k = 0; k < 8; ++k) {
        const int vec = k * 32 + lane;
        const int j0 = vec * 16;
        const uint4 fv = reinterpret_cast<const uint4*>(s_free)[vec];
        const uint4 v1 = db1_4[vec], v2 = db2_4[vec], v3 = db3_4[vec];
        const uint8_t fb[16] = {
            uint8_t(fv.x), uint8_t(fv.x >> 8), uint8_t(fv.x >> 16), uint8_t(fv.x >> 24),
            uint8_t(fv.y), uint8_t(fv.y >> 8), uint8_t(fv.y >> 16), uint8_t(fv.y >> 24),
            uint8_t(fv.z), uint8_t(fv.z >> 8), uint8_t(fv.z >> 16), uint8_t(fv.z >> 24),
            uint8_t(fv.w), uint8_t(fv.w >> 8), uint8_t(fv.w >> 16), uint8_t(fv.w >> 24)
        };
        const uint8_t d1b[16] = {
            uint8_t(v1.x), uint8_t(v1.x >> 8), uint8_t(v1.x >> 16), uint8_t(v1.x >> 24),
            uint8_t(v1.y), uint8_t(v1.y >> 8), uint8_t(v1.y >> 16), uint8_t(v1.y >> 24),
            uint8_t(v1.z), uint8_t(v1.z >> 8), uint8_t(v1.z >> 16), uint8_t(v1.z >> 24),
            uint8_t(v1.w), uint8_t(v1.w >> 8), uint8_t(v1.w >> 16), uint8_t(v1.w >> 24)
        };
        const uint8_t d2b[16] = {
            uint8_t(v2.x), uint8_t(v2.x >> 8), uint8_t(v2.x >> 16), uint8_t(v2.x >> 24),
            uint8_t(v2.y), uint8_t(v2.y >> 8), uint8_t(v2.y >> 16), uint8_t(v2.y >> 24),
            uint8_t(v2.z), uint8_t(v2.z >> 8), uint8_t(v2.z >> 16), uint8_t(v2.z >> 24),
            uint8_t(v2.w), uint8_t(v2.w >> 8), uint8_t(v2.w >> 16), uint8_t(v2.w >> 24)
        };
        const uint8_t d3b[16] = {
            uint8_t(v3.x), uint8_t(v3.x >> 8), uint8_t(v3.x >> 16), uint8_t(v3.x >> 24),
            uint8_t(v3.y), uint8_t(v3.y >> 8), uint8_t(v3.y >> 16), uint8_t(v3.y >> 24),
            uint8_t(v3.z), uint8_t(v3.z >> 8), uint8_t(v3.z >> 16), uint8_t(v3.z >> 24),
            uint8_t(v3.w), uint8_t(v3.w >> 8), uint8_t(v3.w >> 16), uint8_t(v3.w >> 24)
        };
        #pragma unroll
        for (int b = 0; b < 16; ++b) {
            const int j = j0 + b;
            if (!fb[b] || j == a) continue;
            const int uj = int(s_u[j]);
            const int c1j = 2 * int(d1b[b]) - ub1 - uj;
            const int c2j = 2 * int(d2b[b]) - ub2 - uj;
            const int c3j = 2 * int(d3b[b]) - ub3 - uj;
            if (j != b1 && j != b2) {
                const uint32_t pk0 = (uint32_t(base0 + 9 * c1j + 10 * c2j + 65536) << 15) | (0u << 12) | uint32_t(j);
                const uint32_t pk1 = (uint32_t(base1 + 9 * c2j + 10 * c1j + 65536) << 15) | (1u << 12) | uint32_t(j);
                best_pk = min(best_pk, min(pk0, pk1));
            }
            if (has3 && j != b1 && j != b3) {
                const uint32_t pk2 = (uint32_t(base2 + 9 * c1j + 10 * c3j + 65536) << 15) | (2u << 12) | uint32_t(j);
                const uint32_t pk3 = (uint32_t(base3 + 9 * c3j + 10 * c1j + 65536) << 15) | (3u << 12) | uint32_t(j);
                best_pk = min(best_pk, min(pk2, pk3));
            }
            if (has3 && j != b2 && j != b3) {
                const uint32_t pk4 = (uint32_t(base4 + 9 * c2j + 10 * c3j + 65536) << 15) | (4u << 12) | uint32_t(j);
                const uint32_t pk5 = (uint32_t(base5 + 9 * c3j + 10 * c2j + 65536) << 15) | (5u << 12) | uint32_t(j);
                best_pk = min(best_pk, min(pk4, pk5));
            }
        }
    }

    const uint32_t win = __reduce_min_sync(0xffffffffu, best_pk);
    if (win == 0xffffffffu || lane != 0) return;

    const uint32_t uscore = win >> 15;
    const uint32_t pdir = (win >> 12) & 7u;
    const uint16_t best_c = uint16_t(win & 4095u);
    int bb_v = b1, dd_v = b2;
    if      (pdir == 1u) { bb_v = b2; dd_v = b1; }
    else if (pdir == 2u) { bb_v = b1; dd_v = b3; }
    else if (pdir == 3u) { bb_v = b3; dd_v = b1; }
    else if (pdir == 4u) { bb_v = b2; dd_v = b3; }
    else if (pdir == 5u) { bb_v = b3; dd_v = b2; }
    const uint16_t best_b = uint16_t(bb_v);
    const uint16_t best_d = uint16_t(dd_v);
    const uint32_t tag = (uscore << 12) | uint32_t(a);

    props_all[lbase + a] = {uint16_t(a), best_b, best_c, best_d, tag};
    uint32_t* lclaim = claim_all + lbase;
    atomicMin(&lclaim[a],      tag);
    atomicMin(&lclaim[best_b], tag);
    atomicMin(&lclaim[best_c], tag);
    atomicMin(&lclaim[best_d], tag);
}

// 5. Deterministic Conflict-Free 4-Cycle Commit Kernel (1 CTA/layer, 1024 threads).
__global__ void __launch_bounds__(1024)
parc4_commit_kernel(const Prop4* __restrict__ props_all,
                    const uint32_t* __restrict__ claim_all,
                    uint8_t* __restrict__ free_all,
                    uint16_t* __restrict__ sq_all,
                    uint32_t* __restrict__ n_quads) {
    __shared__ __align__(16) uint32_t s_warp_cnt[32];
    __shared__ uint32_t s_base_q;

    const int layer = int(blockIdx.x);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const size_t lbase = size_t(layer) * kN;
    const Prop4* lprops = props_all + lbase;
    const uint32_t* lclaim = claim_all + lbase;
    uint8_t* lfree = free_all + lbase;
    uint16_t* lsq = sq_all + size_t(layer) * kQuads * 4;

    if (tid == 0) s_base_q = n_quads[layer];
    __syncthreads();

    for (int chunk = 0; chunk < 4; ++chunk) {
        const int a = chunk * 1024 + tid;
        const Prop4 pr = lprops[a];
        bool ok = (pr.tag != 0xffffffffu);
        if (ok) {
            ok = (lclaim[pr.a] == pr.tag) && (lclaim[pr.b] == pr.tag) &&
                 (lclaim[pr.c] == pr.tag) && (lclaim[pr.d] == pr.tag);
        }
        const uint32_t mask = __ballot_sync(0xffffffffu, ok);
        if (lane == 0) s_warp_cnt[warp] = uint32_t(__popc(mask));
        const uint32_t base_q = s_base_q;
        __syncthreads();

        if (warp == 0) {
            uint32_t v = s_warp_cnt[lane];
            #pragma unroll
            for (int d = 1; d < 32; d <<= 1) {
                const uint32_t up = __shfl_up_sync(0xffffffffu, v, d);
                if (lane >= d) v += up;
            }
            s_warp_cnt[lane] = v - s_warp_cnt[lane];
            if (lane == 31) s_base_q = base_q + v;
        }
        __syncthreads();

        if (ok) {
            const uint32_t qidx = base_q + s_warp_cnt[warp] + uint32_t(__popc(mask & ((1u << lane) - 1u)));
            lfree[pr.a] = 0u; lfree[pr.b] = 0u; lfree[pr.c] = 0u; lfree[pr.d] = 0u;
            lsq[4 * qidx + 0] = pr.a;
            lsq[4 * qidx + 1] = pr.b;
            lsq[4 * qidx + 2] = pr.c;
            lsq[4 * qidx + 3] = pr.d;
        }
        __syncthreads();
    }
    if (tid == 0) n_quads[layer] = s_base_q;
}

// 6. Fast Single-CTA Remainder Cleanup (< 120 vertices -> remaining ~30 quads in < 10 us).
__global__ void __launch_bounds__(256)
parc4_cleanup_kernel(const uint8_t* __restrict__ dist_all,
                     const int16_t* __restrict__ u_all,
                     uint8_t* __restrict__ free_all,
                     uint16_t* __restrict__ sq_all,
                     uint32_t* __restrict__ n_quads) {
    __shared__ __align__(16) int16_t  s_u[kN];
    __shared__ __align__(16) uint8_t  s_free[kN];
    __shared__ __align__(16) uint32_t s_best[8];
    __shared__ uint32_t s_qidx;

    const int layer = int(blockIdx.x);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const size_t lbase = size_t(layer) * kN;
    const uint8_t* ldist = dist_all + lbase * kN;
    uint16_t* lsq = sq_all + size_t(layer) * kQuads * 4;

    for (int i = tid; i < kN; i += 256) {
        s_u[i] = u_all[lbase + i];
        s_free[i] = free_all[lbase + i];
    }
    if (tid == 0) s_qidx = n_quads[layer];
    __syncthreads();

    auto block_min = [&](uint32_t v) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 8) ? s_best[lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    while (s_qidx < uint32_t(kQuads)) {
        uint32_t cand_a = 0xffffffffu;
        for (int j = tid; j < kN; j += 256) {
            if (s_free[j]) { cand_a = uint32_t(j); break; }
        }
        const int a = int(block_min(cand_a));
        if (tid == 0) s_free[a] = 0u;
        __syncthreads();

        const uint8_t* da = ldist + size_t(a) * kN;
        const int ua = int(s_u[a]);
        uint32_t cb = 0xffffffffu;
        for (int j = tid; j < kN; j += 256) {
            if (s_free[j]) {
                const int v = 2 * int(da[j]) - ua - int(s_u[j]);
                cb = min(cb, (uint32_t(v + 4096) << 12) | uint32_t(j));
            }
        }
        const int b = int(block_min(cb) & 4095u);
        if (tid == 0) s_free[b] = 0u;
        __syncthreads();

        const uint8_t* db = ldist + size_t(b) * kN;
        const int ub = int(s_u[b]);
        uint32_t cc = 0xffffffffu;
        for (int j = tid; j < kN; j += 256) {
            if (s_free[j]) {
                const int v = 2 * int(db[j]) - ub - int(s_u[j]);
                cc = min(cc, (uint32_t(v + 4096) << 12) | uint32_t(j));
            }
        }
        const int c = int(block_min(cc) & 4095u);
        if (tid == 0) s_free[c] = 0u;
        __syncthreads();

        const uint8_t* dc = ldist + size_t(c) * kN;
        const int uc = int(s_u[c]);
        uint32_t cd = 0xffffffffu;
        for (int j = tid; j < kN; j += 256) {
            if (s_free[j]) {
                const int uj = int(s_u[j]);
                const int v = 10 * (2 * int(dc[j]) - uc - uj) + 7 * (2 * int(da[j]) - ua - uj);
                cd = min(cd, (uint32_t(v + 65536) << 12) | uint32_t(j));
            }
        }
        const int d = int(block_min(cd) & 4095u);
        if (tid == 0) {
            s_free[d] = 0u;
            const uint32_t qi = s_qidx;
            lsq[4 * qi + 0] = uint16_t(a);
            lsq[4 * qi + 1] = uint16_t(b);
            lsq[4 * qi + 2] = uint16_t(c);
            lsq[4 * qi + 3] = uint16_t(d);
            s_qidx = qi + 1u;
        }
        __syncthreads();
    }
}

// 7. Pack 100%-coalesced uchar4 quad-distance table qdist[layer][v][qi] (64 MiB total, ~25 us).
// Grid: dim3(256, 4), Block: 256 (16 rows `v` per CTA, 16 threads per row -> 64 quads/thread).
__global__ void __launch_bounds__(256)
pack_qdist_kernel(const uint8_t* __restrict__ dist_all,
                  const uint16_t* __restrict__ sq_all,
                  uint32_t* __restrict__ qdist_all) {
    __shared__ __align__(16) uint16_t s_sq[kQuads][4];

    const int layer = int(blockIdx.y);
    const int tid = int(threadIdx.x);
    const uint16_t* lsq = sq_all + size_t(layer) * kQuads * 4;
    for (int i = tid; i < kQuads * 2; i += 256) {
        reinterpret_cast<uint32_t*>(&s_sq[0][0])[i] = reinterpret_cast<const uint32_t*>(lsq)[i];
    }
    __syncthreads();

    const int v = int(blockIdx.x) * 16 + (tid >> 4);
    const int sub = tid & 15;
    const uint8_t* drow = dist_all + (size_t(layer) * kN + size_t(v)) * kN;
    uint4* qout4 = reinterpret_cast<uint4*>(qdist_all + (size_t(layer) * kN + size_t(v)) * kQuads);

    #pragma unroll 4
    for (int k = sub; k < 256; k += 16) {
        uint32_t w[4];
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            const int qi = k * 4 + m;
            const uint32_t b0 = drow[s_sq[qi][0]];
            const uint32_t b1 = drow[s_sq[qi][1]];
            const uint32_t b2 = drow[s_sq[qi][2]];
            const uint32_t b3 = drow[s_sq[qi][3]];
            w[m] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
        qout4[k] = make_uint4(w[0], w[1], w[2], w[3]);
    }
}

// 8. Vectorized Coalesced Par32-D4 Chainer with Silicon 10:9:10:7 + 30:7 ROT1+ID, Exact 32x32 Closure,
//    and 2-Sweep Checkerboard Even/Odd 32x32 Cross-Chain + Bidirectional D4 Polish!
// Grid: NLayers (1 CTA/layer), Block: 1024 (32 warps = 32 parallel chains, 0 spills, 39.25 KiB <= 48 KiB static SMEM).
template <bool ForceW0 = false>
__global__ void __launch_bounds__(1024)
par32_d4_chain_kernel(const uint8_t* __restrict__ dist_all,
                      const uint16_t* __restrict__ sq_all,
                      const uint32_t* __restrict__ qdist_all,
                      uint16_t* __restrict__ perm_all) {
    __shared__ __align__(16) uint16_t s_sq[kQuads][4];
    __shared__ __align__(16) uint16_t s_exc[kQuads][8];
    __shared__ __align__(16) uint8_t  s_qused[kQuads];
    __shared__ __align__(16) uint16_t s_cqi[32][32];
    __shared__ __align__(16) uint16_t s_cv[32][32][4];
    __shared__ __align__(16) uint32_t s_cmat[32][32];
    __shared__ __align__(16) int      s_rem_q[32];
    __shared__ __align__(16) int      s_assign[32];
    static_assert(sizeof(s_sq) + sizeof(s_exc) + sizeof(s_qused) + sizeof(s_cqi) +
                  sizeof(s_cv) + sizeof(s_cmat) + sizeof(s_rem_q) + sizeof(s_assign) <= 49152u);

    const int layer = int(blockIdx.x);
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const uint8_t* ldist = dist_all + size_t(layer) * kN * kN;
    const uint16_t* lsq = sq_all + size_t(layer) * kQuads * 4;
    const uint32_t* lqdist = qdist_all + size_t(layer) * kN * kQuads;
    uint16_t* lperm = perm_all + size_t(layer) * kN;

    constexpr uint64_t kD4 = 0x1BC6B16C934E39E4ull;

    // 1 thread per quad `qi = tid` loads s_sq and precomputes all 8 D4 intra-quad excesses.
    {
        const uint16_t a0 = lsq[4 * tid + 0], a1 = lsq[4 * tid + 1];
        const uint16_t a2 = lsq[4 * tid + 2], a3 = lsq[4 * tid + 3];
        s_sq[tid][0] = a0; s_sq[tid][1] = a1; s_sq[tid][2] = a2; s_sq[tid][3] = a3;
        const uint16_t a[4] = {a0, a1, a2, a3};
        const bool is_hidden = !ForceW0 && (layer < kHiddenLayers);
        const uint32_t w01 = is_hidden ? 17u : 16u;
        const uint32_t w12 = is_hidden ?  7u :  0u;
        const uint32_t w23 = is_hidden ? 14u : 16u;
        #pragma unroll
        for (int ori = 0; ori < 8; ++ori) {
            const uint32_t b = uint32_t((kD4 >> (ori * 8)) & 0xffull);
            const uint16_t u0 = a[b & 3u], u1 = a[(b >> 2) & 3u];
            const uint16_t u2 = a[(b >> 4) & 3u], u3 = a[(b >> 6) & 3u];
            s_exc[tid][ori] = uint16_t(w01 * ldist[size_t(u0) * kN + u1] +
                                       w12 * ldist[size_t(u1) * kN + u2] +
                                       w23 * ldist[size_t(u2) * kN + u3]);
        }
        s_qused[tid] = ((tid & 31) == 0) ? 1u : 0u;
    }
    __syncthreads();

    auto set_slot_smem = [&](int chain, int step, int qi, int ori) {
        s_cqi[chain][step] = uint16_t(qi);
        const uint32_t b = uint32_t((kD4 >> (ori * 8)) & 0xffull);
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            s_cv[chain][step][k] = s_sq[qi][(b >> (2 * k)) & 3u];
        }
    };

    // Step s = 0: seed chains 0..31 with strided quads 0, 32, ..., 992 spanning all Dual-ParC4 rounds.
    if (tid < 32) {
        const int seed_q = tid * 32;
        int wori = 0;
        uint32_t be = 0xffffffffu;
        #pragma unroll
        for (int ori = 0; ori < 8; ++ori) {
            if (s_exc[seed_q][ori] < be) { be = s_exc[seed_q][ori]; wori = ori; }
        }
        set_slot_smem(tid, 0, seed_q, wori);
    }
    __syncthreads();

    auto eval_quad_coalesced = [&](int qi, uint32_t d0, uint32_t d1, uint32_t d2, uint32_t d3,
                                   bool close_step, uint32_t f0, uint32_t f1, uint32_t f2, uint32_t f3) -> uint32_t {
        const uint8_t p0[4] = {uint8_t(d0), uint8_t(d0 >> 8), uint8_t(d0 >> 16), uint8_t(d0 >> 24)};
        const uint8_t p1[4] = {uint8_t(d1), uint8_t(d1 >> 8), uint8_t(d1 >> 16), uint8_t(d1 >> 24)};
        const uint8_t p2[4] = {uint8_t(d2), uint8_t(d2 >> 8), uint8_t(d2 >> 16), uint8_t(d2 >> 24)};
        const uint8_t p3[4] = {uint8_t(d3), uint8_t(d3 >> 8), uint8_t(d3 >> 16), uint8_t(d3 >> 24)};
        const uint8_t q0[4] = {uint8_t(f0), uint8_t(f0 >> 8), uint8_t(f0 >> 16), uint8_t(f0 >> 24)};
        const uint8_t q1[4] = {uint8_t(f1), uint8_t(f1 >> 8), uint8_t(f1 >> 16), uint8_t(f1 >> 24)};
        const uint8_t q2[4] = {uint8_t(f2), uint8_t(f2 >> 8), uint8_t(f2 >> 16), uint8_t(f2 >> 24)};
        const uint8_t q3[4] = {uint8_t(f3), uint8_t(f3 >> 8), uint8_t(f3 >> 16), uint8_t(f3 >> 24)};

        uint32_t best = 0xffffffffu;
        #pragma unroll
        for (int ori = 0; ori < 8; ++ori) {
            const uint32_t b = uint32_t((kD4 >> (ori * 8)) & 0xffull);
            const int i0 = int(b & 3u), i1 = int((b >> 2) & 3u);
            const int i2 = int((b >> 4) & 3u), i3 = int((b >> 6) & 3u);
            uint32_t rot1 = uint32_t(p0[i1]) + uint32_t(p1[i2]) + uint32_t(p2[i3]) + uint32_t(p3[i0]);
            uint32_t id   = uint32_t(p0[i0]) + uint32_t(p1[i1]) + uint32_t(p2[i2]) + uint32_t(p3[i3]);
            if (close_step) {
                rot1 += uint32_t(q1[i0]) + uint32_t(q2[i1]) + uint32_t(q3[i2]) + uint32_t(q0[i3]);
                id   += uint32_t(q0[i0]) + uint32_t(q1[i1]) + uint32_t(q2[i2]) + uint32_t(q3[i3]);
            }
            const uint32_t cost = uint32_t(s_exc[qi][ori]) + 30u * rot1 + 7u * id;
            best = min(best, (cost << 13) | (uint32_t(qi) << 3) | uint32_t(ori));
        }
        return best;
    };

    // Steps s = 1..30: 32 warps scan qdist in 100%-coalesced uint4 (128 B) bursts & resolve via lane top-2!
    for (int s = 1; s < 31; ++s) {
        const uint4* r0 = reinterpret_cast<const uint4*>(lqdist + size_t(s_cv[warp][s - 1][0]) * kQuads);
        const uint4* r1 = reinterpret_cast<const uint4*>(lqdist + size_t(s_cv[warp][s - 1][1]) * kQuads);
        const uint4* r2 = reinterpret_cast<const uint4*>(lqdist + size_t(s_cv[warp][s - 1][2]) * kQuads);
        const uint4* r3 = reinterpret_cast<const uint4*>(lqdist + size_t(s_cv[warp][s - 1][3]) * kQuads);

        uint32_t m1 = 0xffffffffu, m2 = 0xffffffffu;
        #pragma unroll 2
        for (int k = 0; k < 8; ++k) {
            const int vec = k * 32 + lane;
            const int qi0 = vec * 4;
            const uint32_t u4 = *reinterpret_cast<const uint32_t*>(&s_qused[qi0]);
            if (u4 == 0x01010101u) continue;
            const uint4 d0 = r0[vec], d1 = r1[vec], d2 = r2[vec], d3 = r3[vec];
            const uint32_t d0w[4] = {d0.x, d0.y, d0.z, d0.w};
            const uint32_t d1w[4] = {d1.x, d1.y, d1.z, d1.w};
            const uint32_t d2w[4] = {d2.x, d2.y, d2.z, d2.w};
            const uint32_t d3w[4] = {d3.x, d3.y, d3.z, d3.w};
            #pragma unroll
            for (int m = 0; m < 4; ++m) {
                if (!((u4 >> (m * 8)) & 0xffu)) {
                    const uint32_t pk = eval_quad_coalesced(
                        qi0 + m, d0w[m], d1w[m], d2w[m], d3w[m], false, 0, 0, 0, 0);
                    if (pk < m1) { m2 = m1; m1 = pk; }
                    else if (pk < m2) { m2 = pk; }
                }
            }
        }
        __syncthreads();

        for (int ci = 0; ci < 32; ++ci) {
            const int c = (ci + s * 7) & 31;
            if (warp == c) {
                uint32_t cand = (m1 != 0xffffffffu && !s_qused[(m1 >> 3) & 1023u]) ? m1
                              : ((m2 != 0xffffffffu && !s_qused[(m2 >> 3) & 1023u]) ? m2 : 0xffffffffu);
                uint32_t win = __reduce_min_sync(0xffffffffu, cand);
                if (win == 0xffffffffu) {
                    uint32_t fb = 0xffffffffu;
                    for (int qi = lane; qi < kQuads; qi += 32) {
                        if (!s_qused[qi]) {
                            fb = min(fb, eval_quad_coalesced(
                                qi,
                                lqdist[size_t(s_cv[c][s - 1][0]) * kQuads + qi],
                                lqdist[size_t(s_cv[c][s - 1][1]) * kQuads + qi],
                                lqdist[size_t(s_cv[c][s - 1][2]) * kQuads + qi],
                                lqdist[size_t(s_cv[c][s - 1][3]) * kQuads + qi],
                                false, 0, 0, 0, 0));
                        }
                    }
                    win = __reduce_min_sync(0xffffffffu, fb);
                }
                if (lane == 0) {
                    const int wq = int((win >> 3) & 1023u), wori = int(win & 7u);
                    s_qused[wq] = 1u;
                    set_slot_smem(c, s, wq, wori);
                }
            }
            __syncthreads();
        }
    }

    // Step s = 31: Exact 32 x 32 closure + 2-opt swap across the 32 remaining quads!
    if (tid == 0) {
        int nr = 0;
        for (int qi = 0; qi < kQuads; ++qi) if (!s_qused[qi]) s_rem_q[nr++] = qi;
    }
    __syncthreads();

    {
        const int qi = s_rem_q[lane];
        s_cmat[warp][lane] = eval_quad_coalesced(
            qi,
            lqdist[size_t(s_cv[warp][30][0]) * kQuads + qi],
            lqdist[size_t(s_cv[warp][30][1]) * kQuads + qi],
            lqdist[size_t(s_cv[warp][30][2]) * kQuads + qi],
            lqdist[size_t(s_cv[warp][30][3]) * kQuads + qi],
            true,
            lqdist[size_t(s_cv[warp][0][0]) * kQuads + qi],
            lqdist[size_t(s_cv[warp][0][1]) * kQuads + qi],
            lqdist[size_t(s_cv[warp][0][2]) * kQuads + qi],
            lqdist[size_t(s_cv[warp][0][3]) * kQuads + qi]);
    }
    __syncthreads();

    if (warp == 0) {
        s_assign[lane] = -1;
        uint32_t r_mask = 0u;
        for (int step = 0; step < 32; ++step) {
            uint32_t my_best = 0xffffffffu;
            int my_r = -1;
            if (s_assign[lane] < 0) {
                for (int r = 0; r < 32; ++r) {
                    if (!(r_mask & (1u << r)) && s_cmat[lane][r] < my_best) {
                        my_best = s_cmat[lane][r];
                        my_r = r;
                    }
                }
            }
            const uint32_t pack_c = (my_best & ~31u) | uint32_t(lane);
            const uint32_t win_c = __reduce_min_sync(0xffffffffu, (my_r >= 0) ? pack_c : 0xffffffffu);
            const int bc = int(win_c & 31u);
            const int br = __shfl_sync(0xffffffffu, my_r, bc);
            if (lane == bc) s_assign[bc] = br;
            r_mask |= (1u << br);
        }
        __syncwarp();
        for (int it = 0; it < 3; ++it) {
            for (int mask = 1; mask < 32; ++mask) {
                const int c1 = lane, c2 = lane ^ mask;
                if (c1 < c2) {
                    const int r1 = s_assign[c1], r2 = s_assign[c2];
                    const uint32_t cur = (s_cmat[c1][r1] >> 13) + (s_cmat[c2][r2] >> 13);
                    const uint32_t swp = (s_cmat[c1][r2] >> 13) + (s_cmat[c2][r1] >> 13);
                    if (swp < cur) { s_assign[c1] = r2; s_assign[c2] = r1; }
                }
                __syncwarp();
            }
        }
    }
    __syncthreads();

    if (tid < 32) {
        const uint32_t win = s_cmat[tid][s_assign[tid]];
        set_slot_smem(tid, 31, int((win >> 3) & 1023u), int(win & 7u));
    }
    __syncthreads();

    // 2-Sweep Checkerboard Even/Odd 32x32 Cross-Chain Bipartite Swap + Exact Bidirectional D4 Re-Orientation:
    // Fixes blind s=0 seed orientation and forward-blind s=1..30 greedy orientations while trading quads across all 32 chains!
    for (int sweep = 0; sweep < 2; ++sweep) {
        for (int par = 0; par < 2; ++par) {
            for (int s = par; s < 32; s += 2) {
                const int sp = (s + 31) & 31, sn = (s + 1) & 31;
                const int qi = int(s_cqi[lane][s]);
                s_cmat[warp][lane] = eval_quad_coalesced(
                    qi,
                    lqdist[size_t(s_cv[warp][sp][0]) * kQuads + qi],
                    lqdist[size_t(s_cv[warp][sp][1]) * kQuads + qi],
                    lqdist[size_t(s_cv[warp][sp][2]) * kQuads + qi],
                    lqdist[size_t(s_cv[warp][sp][3]) * kQuads + qi],
                    true,
                    lqdist[size_t(s_cv[warp][sn][0]) * kQuads + qi],
                    lqdist[size_t(s_cv[warp][sn][1]) * kQuads + qi],
                    lqdist[size_t(s_cv[warp][sn][2]) * kQuads + qi],
                    lqdist[size_t(s_cv[warp][sn][3]) * kQuads + qi]);
                __syncthreads();

                if (warp == 0) {
                    s_assign[lane] = lane;
                    __syncwarp();
                    for (int it = 0; it < 3; ++it) {
                        for (int mask = 1; mask < 32; ++mask) {
                            const int c1 = lane, c2 = lane ^ mask;
                            if (c1 < c2) {
                                const int r1 = s_assign[c1], r2 = s_assign[c2];
                                const uint32_t cur = (s_cmat[c1][r1] >> 13) + (s_cmat[c2][r2] >> 13);
                                const uint32_t swp = (s_cmat[c1][r2] >> 13) + (s_cmat[c2][r1] >> 13);
                                if (swp < cur) { s_assign[c1] = r2; s_assign[c2] = r1; }
                            }
                            __syncwarp();
                        }
                    }
                }
                __syncthreads();

                if (tid < 32) {
                    const uint32_t win = s_cmat[tid][s_assign[tid]];
                    set_slot_smem(tid, s, int((win >> 3) & 1023u), int(win & 7u));
                }
                __syncthreads();
            }
        }
    }

    // Single coalesced global commit of all 1,024 oriented quads (4,096 uint16_t entries).
    {
        const int chain = warp, step = lane;
        const int slot = (chain >> 1) * 64 + 2 * step + (chain & 1);
        reinterpret_cast<uint2*>(lperm)[slot] = *reinterpret_cast<const uint2*>(&s_cv[chain][step][0]);
    }
}

template <int NLayers, bool ForceW0, int Rounds = 12>
inline void run_parc4_core_4096(const WorkspaceT<NLayers>& ws, uint16_t* perm_out, cudaStream_t st) {
    static_assert(Rounds >= 4 && Rounds <= 16);
    // R = 3 initial LP dual-potential iterations
    dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u0, ws.u1, true);
    dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u1, ws.u0, false);
    dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u0, ws.u1, false);
    int16_t* u_cur = ws.u1;

    // Parallel 10:9:10:7 4-cycle packing rounds with periodic LP dual refresh
    constexpr int kResetBlocks = (NLayers * kN + 255) / 256;
    for (int rnd = 0; rnd < Rounds; ++rnd) {
        const bool refresh = (Rounds <= 8) ? (rnd == (Rounds / 2)) : (rnd == 4 || rnd == 8);
        if (refresh) {
            dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u0, ws.u1, true);
            dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u1, ws.u0, false);
            u_cur = ws.u0;
        }
        parc4_reset_claims_kernel<NLayers><<<kResetBlocks, 256, 0, st>>>(ws.claim, ws.props);
        parc4_propose_kernel<<<dim3(512, NLayers), 256, 0, st>>>(
            ws.dist_u8, ws.free_v, u_cur, ws.props, ws.claim);
        parc4_commit_kernel<<<NLayers, 1024, 0, st>>>(
            ws.props, ws.claim, ws.free_v, ws.sq, ws.n_quads);
    }

    // Refresh dual potentials on small remainder & pack remaining quads/layer
    dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u0, ws.u1, true);
    dual_pot_4096_kernel<<<dim3(512, NLayers), 256, 0, st>>>(ws.dist_u8, ws.free_v, ws.u1, ws.u0, false);
    parc4_cleanup_kernel<<<NLayers, 256, 0, st>>>(
        ws.dist_u8, ws.u0, ws.free_v, ws.sq, ws.n_quads);

    // Pack coalesced uchar4 table & run 32-chain parallel D4 chainer + exact 32x32 closure
    pack_qdist_kernel<<<dim3(256, NLayers), 256, 0, st>>>(ws.dist_u8, ws.sq, ws.qdist);
    par32_d4_chain_kernel<ForceW0><<<NLayers, 1024, 0, st>>>(ws.dist_u8, ws.sq, ws.qdist, perm_out);
}

#if TPOW_W0_PERM
inline cudaError_t build_perm_w0_4096(const int8_t* raw_w0, uint8_t* scratch_w0,
                                      uint16_t* perm_w0, cudaStream_t st) {
    WorkspaceT<1> ws = WorkspaceT<1>::from_base(scratch_w0);
    init_popc_w0_only_kernel<<<16, 256, 0, st>>>(
        ws.u0, ws.free_v, ws.n_quads);
    bmma_dist_w0_128x128_and_4096<<<528, 512, 0, st>>>(
        raw_w0, ws.dist_u8);
    run_parc4_core_4096<1, true, 8>(ws, perm_w0, st);
    return cudaGetLastError();
}
#endif

inline cudaError_t build_perm_hidden_4096(const int8_t* raw_w_14, uint8_t* scratch_14,
                                          uint16_t* perm_14, cudaStream_t st) {
    WorkspaceT<4> ws = WorkspaceT<4>::from_base(scratch_14);
    init_popc_and_state_kernel<<<dim3(16, 4), 256, 0, st>>>(
        ws.u0, ws.free_v, ws.n_quads);
    bmma_dist_128x128_and_4096<<<dim3(528, 4), 512, 0, st>>>(
        raw_w_14, ws.dist_u8);
    run_parc4_core_4096<4, false>(ws, perm_14, st);
    return cudaGetLastError();
}

inline cudaError_t build_perm_4096(const int8_t* raw_w_14, const int8_t* raw_w0,
                                   uint8_t* scratch_base, uint16_t* perm_out, cudaStream_t st) {
    Workspace ws = Workspace::from_base(scratch_base);

    init_popc_and_state_kernel<<<dim3(16, kLayers), 256, 0, st>>>(
        ws.u0, ws.free_v, ws.n_quads);
    bmma_dist_128x128_and_4096<<<dim3(528, kHiddenLayers), 512, 0, st>>>(
        raw_w_14, ws.dist_u8);
#if TPOW_W0_PERM
    bmma_dist_w0_128x128_and_4096<<<528, 512, 0, st>>>(
        raw_w0, ws.dist_u8 + size_t(kHiddenLayers) * kN * kN);
#endif
    run_parc4_core_4096<kLayers, false>(ws, perm_out, st);
    return cudaGetLastError();
}

} // namespace tpow_parc4
