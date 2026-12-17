// Embed layer for e = 64 (EDITABLE): y[r][j] = q(sum_k w[j][k] x[r][k] + b[j]), int8 out.
//
// x is rows x 64 (row-major), w is out x 64 (row-major), y is rows x out (row-major).
// The layer has only 64 MACs per output, so a GEMM tile spends most of its time in the
// epilogue (requant + int8 store); this kernel is built around the store instead:
//   * mma.sync m16n8k32 s8 (16 rows x 8 outputs x 32 k per instruction), int32 accumulators;
//   * each warp owns 64 consecutive outputs j0 .. j0 + 63 and keeps their W fragments
//     (8 x 16 bytes per lane) and b[j] * 0x9E3779B1 (16 values per lane) in registers;
//   * the MMA's N index is mapped to outputs so that every lane ends up holding 16 consecutive
//     outputs of one row: lane (g = lane / 4, t4 = lane % 4) holds, for rows g and g + 8 of the
//     16-row step, outputs j0 + 16 t4 + (0 .. 15). Each row is then one 16-byte global store,
//     with no shared memory and no shuffles;
//   * the MMA's K index is mapped so that each lane's A fragments for one row are the 16
//     consecutive bytes x[r][16 t4 .. 16 t4 + 15]: one 16-byte load per row;
//   * q(c, b) = byte 3 of (c * 0x9E3779B1 + b * 0x9E3779B1) mod 2^32: one IMAD per output, and
//     the bytes are gathered with PRMT;
//   * the output is written with st.global.cs (streaming: the 277 MB a 4,224-unit batch writes does not
//     fit in L2, and the next layer reads it from HBM either way).
// embed_k64_side_kernel is the same per-step code in a persistent form for a grid of a few CTAs (one per SM
// that the persistent GEMM grid leaves free): each warp keeps one 64-output group for all rows of the batch.
//
// Index maps (fragment layouts of mma.m16n8k32 .s8, PTX ISA):
//   A (16 x 32): reg 0 = (row g, k 4 t4 + i), reg 1 = (g + 8, same), reg 2 = (g, 16 + 4 t4 + i), reg 3 = (g + 8, ...)
//   B (32 x 8):  reg 0 = (k 4 t4 + i, n g), reg 1 = (k 16 + 4 t4 + i, n g)
//   C (16 x 8):  c0 = (g, 2 t4), c1 = (g, 2 t4 + 1), c2 = (g + 8, 2 t4), c3 = (g + 8, 2 t4 + 1)
//   K: MMA step s (0, 1), fragment k index 4 t4 + i (+ 16 h) -> input k = 16 t4 + 8 s + 4 h + i.
//   N: n-tile n (0 .. 7), column c = 2 t + e -> output j = j0 + 16 t + 2 n + e.
#pragma once
#include <stdint.h>
#include "tpow_device.cuh"

namespace tpow_embed {

constexpr int kK = 64;              // input width handled by this kernel
constexpr int kWarps = 8;           // warps per CTA, 64 outputs each
constexpr int kOutPerCta = 64 * kWarps;
constexpr int kRowsPerCta = 256;    // 16 steps of 16 rows

__device__ __forceinline__ void mma_s8(int (&c)[4], uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                                       uint32_t b0, uint32_t b1) {
    asm("mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 {%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, "
        "{%0,%1,%2,%3};\n"
        : "+r"(c[0]), "+r"(c[1]), "+r"(c[2]), "+r"(c[3])
        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
}

__device__ __forceinline__ void store_cs(int8_t* p, uint4 v) {
    asm volatile("st.global.cs.v4.u32 [%0], {%1, %2, %3, %4};\n" ::"l"(p), "r"(v.x), "r"(v.y), "r"(v.z), "r"(v.w)
                 : "memory");
}

// Byte 3 of each of v0..v3, packed little-endian.
__device__ __forceinline__ uint32_t pack_hi(uint32_t v0, uint32_t v1, uint32_t v2, uint32_t v3) {
    const uint32_t lo = __byte_perm(v0, v1, 0x0073);
    const uint32_t hi = __byte_perm(v2, v3, 0x0073);
    return __byte_perm(lo, hi, 0x5410);
}

// grid = (out / kOutPerCta, ceil(rows / kRowsPerCta)), block = 32 * kWarps. rows % 16 == 0.
__global__ void __launch_bounds__(32 * kWarps, 2)
embed_k64_kernel(const int8_t* __restrict__ w, const uint32_t* __restrict__ bias, const int8_t* __restrict__ x,
                 int8_t* __restrict__ y, int rows, int out) {
    const int lane = threadIdx.x & 31;
    const int g = lane >> 2, t4 = lane & 3;
    const int j0 = (blockIdx.x * kWarps + (threadIdx.x >> 5)) * 64;

    // B fragments: n-tile n, column g -> output j0 + 16 (g >> 1) + 2 n + (g & 1).
    uint4 wf[8];
#pragma unroll
    for (int n = 0; n < 8; ++n)
        wf[n] = __ldg(reinterpret_cast<const uint4*>(w + size_t(j0 + 16 * (g >> 1) + 2 * n + (g & 1)) * kK +
                                                     16 * t4));
    // b[j] * Q_MUL for this lane's outputs j0 + 16 t4 + (0 .. 15).
    uint32_t bk[16];
#pragma unroll
    for (int i = 0; i < 4; ++i) {
        const uint4 b4 = __ldg(reinterpret_cast<const uint4*>(bias + j0 + 16 * t4 + 4 * i));
        bk[4 * i + 0] = b4.x * tpow::Q_MUL;
        bk[4 * i + 1] = b4.y * tpow::Q_MUL;
        bk[4 * i + 2] = b4.z * tpow::Q_MUL;
        bk[4 * i + 3] = b4.w * tpow::Q_MUL;
    }

    const int r_begin = blockIdx.y * kRowsPerCta;
    const int r_end = min(r_begin + kRowsPerCta, rows);
    if (r_begin >= r_end) return;
    const int8_t* xp = x + size_t(r_begin + g) * kK + 16 * t4;
    int8_t* yp = y + size_t(r_begin + g) * out + j0 + 16 * t4;
    uint4 xg = __ldg(reinterpret_cast<const uint4*>(xp));
    uint4 xh = __ldg(reinterpret_cast<const uint4*>(xp + 8 * kK));
    for (int r0 = r_begin; r0 < r_end; r0 += 16) {
        // Prefetch the next step's rows (clamped to the last step: a harmless reload).
        const int8_t* xn = r0 + 16 < r_end ? xp + 16 * kK : xp;
        const uint4 ng = __ldg(reinterpret_cast<const uint4*>(xn));
        const uint4 nh = __ldg(reinterpret_cast<const uint4*>(xn + 8 * kK));

        int acc[8][4];
#pragma unroll
        for (int n = 0; n < 8; ++n) {
            acc[n][0] = 0; acc[n][1] = 0; acc[n][2] = 0; acc[n][3] = 0;
            mma_s8(acc[n], xg.x, xh.x, xg.y, xh.y, wf[n].x, wf[n].y);
            mma_s8(acc[n], xg.z, xh.z, xg.w, xh.w, wf[n].z, wf[n].w);
        }
        // Row g: output byte 2 n + e <- acc[n][e]; row g + 8: acc[n][2 + e].
        uint32_t vg[16], vh[16];
#pragma unroll
        for (int n = 0; n < 8; ++n) {
#pragma unroll
            for (int e = 0; e < 2; ++e) {
                vg[2 * n + e] = uint32_t(acc[n][e]) * tpow::Q_MUL + bk[2 * n + e];
                vh[2 * n + e] = uint32_t(acc[n][2 + e]) * tpow::Q_MUL + bk[2 * n + e];
            }
        }
        uint4 og, oh;
        og.x = pack_hi(vg[0], vg[1], vg[2], vg[3]);
        og.y = pack_hi(vg[4], vg[5], vg[6], vg[7]);
        og.z = pack_hi(vg[8], vg[9], vg[10], vg[11]);
        og.w = pack_hi(vg[12], vg[13], vg[14], vg[15]);
        oh.x = pack_hi(vh[0], vh[1], vh[2], vh[3]);
        oh.y = pack_hi(vh[4], vh[5], vh[6], vh[7]);
        oh.z = pack_hi(vh[8], vh[9], vh[10], vh[11]);
        oh.w = pack_hi(vh[12], vh[13], vh[14], vh[15]);
        store_cs(yp, og);
        store_cs(yp + size_t(8) * out, oh);

        xp += 16 * kK;
        yp += size_t(16) * out;
        xg = ng;
        xh = nh;
    }
}

// Persistent form: kSideWarps warps per CTA; warp v of the grid computes the 64-output groups v,
// v + gridDim.x * kSideWarps, ... for all rows, each with the per-step code of embed_k64_kernel (same outputs).
constexpr int kSideWarps = 16;

__global__ void __launch_bounds__(32 * kSideWarps, 1)
embed_k64_side_kernel(const int8_t* __restrict__ w, const uint32_t* __restrict__ bias, const int8_t* __restrict__ x,
                      int8_t* __restrict__ y, int rows, int out) {
    const int lane = threadIdx.x & 31;
    const int g = lane >> 2, t4 = lane & 3;
    const int groups = out / 64;
    for (int grp = blockIdx.x * kSideWarps + (threadIdx.x >> 5); grp < groups; grp += gridDim.x * kSideWarps) {
        const int j0 = grp * 64;
        uint4 wf[8];
#pragma unroll
        for (int n = 0; n < 8; ++n)
            wf[n] = __ldg(reinterpret_cast<const uint4*>(w + size_t(j0 + 16 * (g >> 1) + 2 * n + (g & 1)) * kK +
                                                         16 * t4));
        uint32_t bk[16];
#pragma unroll
        for (int i = 0; i < 4; ++i) {
            const uint4 b4 = __ldg(reinterpret_cast<const uint4*>(bias + j0 + 16 * t4 + 4 * i));
            bk[4 * i + 0] = b4.x * tpow::Q_MUL;
            bk[4 * i + 1] = b4.y * tpow::Q_MUL;
            bk[4 * i + 2] = b4.z * tpow::Q_MUL;
            bk[4 * i + 3] = b4.w * tpow::Q_MUL;
        }
        const int8_t* xp = x + size_t(g) * kK + 16 * t4;
        int8_t* yp = y + size_t(g) * out + j0 + 16 * t4;
        uint4 xg = __ldg(reinterpret_cast<const uint4*>(xp));
        uint4 xh = __ldg(reinterpret_cast<const uint4*>(xp + 8 * kK));
        for (int r0 = 0; r0 < rows; r0 += 16) {
            const int8_t* xn = r0 + 16 < rows ? xp + 16 * kK : xp;
            const uint4 ng = __ldg(reinterpret_cast<const uint4*>(xn));
            const uint4 nh = __ldg(reinterpret_cast<const uint4*>(xn + 8 * kK));

            int acc[8][4];
#pragma unroll
            for (int n = 0; n < 8; ++n) {
                acc[n][0] = 0; acc[n][1] = 0; acc[n][2] = 0; acc[n][3] = 0;
                mma_s8(acc[n], xg.x, xh.x, xg.y, xh.y, wf[n].x, wf[n].y);
                mma_s8(acc[n], xg.z, xh.z, xg.w, xh.w, wf[n].z, wf[n].w);
            }
            uint32_t vg[16], vh[16];
#pragma unroll
            for (int n = 0; n < 8; ++n) {
#pragma unroll
                for (int e = 0; e < 2; ++e) {
                    vg[2 * n + e] = uint32_t(acc[n][e]) * tpow::Q_MUL + bk[2 * n + e];
                    vh[2 * n + e] = uint32_t(acc[n][2 + e]) * tpow::Q_MUL + bk[2 * n + e];
                }
            }
            uint4 og, oh;
            og.x = pack_hi(vg[0], vg[1], vg[2], vg[3]);
            og.y = pack_hi(vg[4], vg[5], vg[6], vg[7]);
            og.z = pack_hi(vg[8], vg[9], vg[10], vg[11]);
            og.w = pack_hi(vg[12], vg[13], vg[14], vg[15]);
            oh.x = pack_hi(vh[0], vh[1], vh[2], vh[3]);
            oh.y = pack_hi(vh[4], vh[5], vh[6], vh[7]);
            oh.z = pack_hi(vh[8], vh[9], vh[10], vh[11]);
            oh.w = pack_hi(vh[12], vh[13], vh[14], vh[15]);
            store_cs(yp, og);
            store_cs(yp + size_t(8) * out, oh);

            xp += 16 * kK;
            yp += size_t(16) * out;
            xg = ng;
            xh = nh;
        }
    }
}

// Shapes this kernel handles.
inline bool supported(int in, int out, int rows) {
    return in == kK && out % kOutPerCta == 0 && rows % 16 == 0 && rows > 0;
}

inline void launch(const int8_t* w, const uint32_t* bias, const int8_t* x, int8_t* y, int rows, int out,
                   cudaStream_t stream) {
    dim3 grid(unsigned(out / kOutPerCta), unsigned((rows + kRowsPerCta - 1) / kRowsPerCta));
    embed_k64_kernel<<<grid, 32 * kWarps, 0, stream>>>(w, bias, x, y, rows, out);
}

inline void launch_side(const int8_t* w, const uint32_t* bias, const int8_t* x, int8_t* y, int rows, int out, int ctas,
                        cudaStream_t stream) {
    embed_k64_side_kernel<<<ctas, 32 * kSideWarps, 0, stream>>>(w, bias, x, y, rows, out);
}

}  // namespace tpow_embed
