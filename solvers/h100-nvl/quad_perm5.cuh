#pragma once
// 5-Layer Silicon-Weighted Quad-Auction Permutation Pipeline (tpow_quad_perm5)
// Target: NVIDIA H100 NVL (sm_90a, 132 SMs, 50 MiB L2)
//
// Exploits H100 NVL silicon power measurements:
//   1. Raw 8-bit Hamming distance (d_raw8) via native inline BMMA.168256.AND.POPC (0 CALLs).
//   2. Precomputed 1-pass row popcounts (pop[4096], 8 KiB) eliminating 33x redundant reductions.
//   3. Dual-SMEM transpose for coalesced LDS.128 + STG.E.128 writes (0 STG.E.U8, 0 LDS.U8).
//   4. 2-Phase in-SMEM sparse integer quad auction + exact 12-path silicon-weighted (64:27)
//      internal quad optimization, covering all 5 layers: W_0 [4096x64] and W_1..W_4 [4096x4096].

#include <cuda_runtime.h>
#include <stdint.h>

namespace tpow_quad_perm5 {

static constexpr int    kN             = 4096;
static constexpr int    kHalfN         = 2048;
static constexpr int    kQuads         = 1024;
static constexpr int    kTopK          = 32;
static constexpr int    kTriBlocks     = 528;  // 32 * 33 / 2 lower-triangle 128x128 tiles

static constexpr size_t kPopBytes      = size_t(kN) * sizeof(uint16_t);            //   8 KiB
static constexpr size_t kDistBytes     = size_t(kN) * size_t(kN);                  //  16 MiB
static constexpr size_t kSpEdgeBytes   = size_t(kN) * size_t(kTopK) * sizeof(uint32_t); // 512 KiB

static constexpr int    kPhase1Rounds  = 36;
static constexpr int    kPhase1Stop    = 16;
static constexpr int    kPhase2Rounds  = 32;
static constexpr int    kPhase2Stop    = 8;

// Silicon-measured quad transition weights: even-odd (64) vs inner-quad seam (27) (~2.37:1).
static constexpr int    kWeightEvenOdd = 64;
static constexpr int    kWeightInner   = 27;

// ── Inline PTX & Device Helpers ──────────────────────────────────────────────

__device__ __forceinline__ void bmma_m16n8k256_and_popc(
    int* d, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t b0, uint32_t b1) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    (void)d; (void)a0; (void)a1; (void)a2; (void)a3; (void)b0; (void)b1;
#endif
}

__device__ __forceinline__ void cp_async_ca_16(void* smem_ptr, const void* gmem_ptr) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    unsigned smem_addr = static_cast<unsigned>(__cvta_generic_to_shared(smem_ptr));
    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;\n"
                 :: "r"(smem_addr), "l"(gmem_ptr) : "memory");
#else
    *reinterpret_cast<uint4*>(smem_ptr) = *reinterpret_cast<const uint4*>(gmem_ptr);
#endif
}

__device__ __forceinline__ void cp_async_commit() {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group;\n" ::: "memory");
#endif
}

template <int N>
__device__ __forceinline__ void cp_async_wait() {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.wait_group %0;\n" :: "n"(N) : "memory");
#endif
}

// Branchless exact mapping: bid in [0, 527] -> (by, bx) with 0 <= bx <= by < 32.
__device__ __forceinline__ void tri_idx_32(int bid, int& by, int& bx) {
    int lo = 0;
    if (bid >= 136) lo += 16;
    if (bid >= (((lo + 8) * (lo + 9)) >> 1)) lo += 8;
    if (bid >= (((lo + 4) * (lo + 5)) >> 1)) lo += 4;
    if (bid >= (((lo + 2) * (lo + 3)) >> 1)) lo += 2;
    if (bid >= (((lo + 1) * (lo + 2)) >> 1)) lo += 1;
    by = lo;
    bx = bid - ((lo * (lo + 1)) >> 1);
}

__device__ __forceinline__ uint8_t q8_w0(int d) {
    int q = d - 128;
    return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
}

__device__ __forceinline__ uint8_t q8_w4(int d) {
    int q = (d - 15872) >> 1;
    return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
}

// ── Kernel 1A: 1-Pass Row Popcount for W_0 [4096 x 64] ───────────────────────
// Grid: <<<64, 256>>> (4 threads per row -> 64 rows per block).
__global__ void __launch_bounds__(256)
popcount_rows_w0(const int8_t* __restrict__ raw_w0, uint16_t* __restrict__ pop_out) {
    const int gid = blockIdx.x * 256 + threadIdx.x;
    const int row = gid >> 2;
    const int lane4 = gid & 3;
    const uint4 v = reinterpret_cast<const uint4*>(raw_w0 + size_t(row) * 64u)[lane4];
    int p = __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
    p += __shfl_xor_sync(0xffffffffu, p, 1);
    p += __shfl_xor_sync(0xffffffffu, p, 2);
    if (lane4 == 0) {
        pop_out[row] = uint16_t(p);
    }
}

// ── Kernel 1B: 1-Pass Row Popcount for W_1..W_4 [4096 x 4096] ────────────────
// Grid: <<<512, 256>>> (1 warp per row -> 8 rows per block).
__global__ void __launch_bounds__(256)
popcount_rows_w4(const int8_t* __restrict__ raw_w_layer, uint16_t* __restrict__ pop_out) {
    const int warp = threadIdx.x >> 5;
    const int lane = threadIdx.x & 31;
    const int row  = blockIdx.x * 8 + warp;
    const uint4* src = reinterpret_cast<const uint4*>(raw_w_layer + size_t(row) * 4096u);
    int p = 0;
    #pragma unroll
    for (int k = 0; k < 8; ++k) {
        uint4 v = src[k * 32 + lane];
        p += __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
    }
    p += __shfl_xor_sync(0xffffffffu, p, 16);
    p += __shfl_xor_sync(0xffffffffu, p, 8);
    p += __shfl_xor_sync(0xffffffffu, p, 4);
    p += __shfl_xor_sync(0xffffffffu, p, 2);
    p += __shfl_xor_sync(0xffffffffu, p, 1);
    if (lane == 0) {
        pop_out[row] = uint16_t(p);
    }
}

// ── Kernel 2A: Native BMMA.AND.POPC Distance Matrix for W_0 [4096 x 64] ──────
// Grid: <<<528, 256>>> (compact lower-triangle 128x128 tiles, dual-SMEM transpose).
__global__ void __launch_bounds__(256)
dist_w0_raw_u8(const int8_t* __restrict__ raw_w0,
               const uint16_t* __restrict__ pop_in,
               uint8_t* __restrict__ dist_u8) {
    union W0Smem {
        struct {
            uint32_t sA[128][20];
            uint32_t sB[128][20];
        } ab;
        struct {
            uint8_t s_tile[128][128];
            uint8_t s_tile_T[128][128];
        } out;
    };
    __shared__ __align__(16) W0Smem smem;
    __shared__ uint16_t sPopA[128];
    __shared__ uint16_t sPopB[128];

    int by, bx;
    tri_idx_32(blockIdx.x, by, bx);
    const int row0 = by * 128;
    const int col0 = bx * 128;

    const int tid  = threadIdx.x;
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wy   = warp >> 1;  // 0..3 -> 32 rows/warp
    const int wx   = warp & 1;   // 0..1 -> 64 cols/warp
    const int g    = lane >> 2;  // 0..7
    const int t    = lane & 3;   // 0..3

    if (tid < 128) {
        sPopA[tid] = pop_in[row0 + tid];
        sPopB[tid] = pop_in[col0 + tid];
    }

    // Load 128x64B tiles of A and B (2 threads per row, 2 x uint4 = 32B/thread).
    const uint4* wp = reinterpret_cast<const uint4*>(raw_w0);
    {
        const int r = tid >> 1;
        const int half = tid & 1;
        reinterpret_cast<uint4*>(smem.ab.sA[r])[half * 2]     = wp[size_t(row0 + r) * 4u + half * 2];
        reinterpret_cast<uint4*>(smem.ab.sA[r])[half * 2 + 1] = wp[size_t(row0 + r) * 4u + half * 2 + 1];
        reinterpret_cast<uint4*>(smem.ab.sB[r])[half * 2]     = wp[size_t(col0 + r) * 4u + half * 2];
        reinterpret_cast<uint4*>(smem.ab.sB[r])[half * 2 + 1] = wp[size_t(col0 + r) * 4u + half * 2 + 1];
    }
    __syncthreads();

    int acc[2][8][4] = {};
    #pragma unroll
    for (int k = 0; k < 2; ++k) {
        const int kw = k * 8 + t;
        uint32_t b0[8], b1[8];
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int br = wx * 64 + nj * 8 + g;
            b0[nj] = smem.ab.sB[br][kw];
            b1[nj] = smem.ab.sB[br][kw + 4];
        }
        #pragma unroll
        for (int mi = 0; mi < 2; ++mi) {
            const int ar = wy * 32 + mi * 16 + g;
            const uint32_t a0 = smem.ab.sA[ar][kw];
            const uint32_t a1 = smem.ab.sA[ar + 8][kw];
            const uint32_t a2 = smem.ab.sA[ar][kw + 4];
            const uint32_t a3 = smem.ab.sA[ar + 8][kw + 4];
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
                bmma_m16n8k256_and_popc(acc[mi][nj], a0, a1, a2, a3, b0[nj], b1[nj]);
            }
        }
    }
    __syncthreads();  // Finish reading smem.ab before writing smem.out

    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int r0 = wy * 32 + mi * 16 + g;
        const int r1 = r0 + 8;
        const int pA0 = int(sPopA[r0]);
        const int pA1 = int(sPopA[r1]);
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int c0 = wx * 64 + nj * 8 + t * 2;
            const int c1 = c0 + 1;
            const int pB0 = int(sPopB[c0]);
            const int pB1 = int(sPopB[c1]);
            const uint8_t d00 = q8_w0(pA0 + pB0 - 2 * acc[mi][nj][0]);
            const uint8_t d01 = q8_w0(pA0 + pB1 - 2 * acc[mi][nj][1]);
            const uint8_t d10 = q8_w0(pA1 + pB0 - 2 * acc[mi][nj][2]);
            const uint8_t d11 = q8_w0(pA1 + pB1 - 2 * acc[mi][nj][3]);
            *reinterpret_cast<uint16_t*>(&smem.out.s_tile[r0][c0]) = uint16_t(d00) | (uint16_t(d01) << 8);
            *reinterpret_cast<uint16_t*>(&smem.out.s_tile[r1][c0]) = uint16_t(d10) | (uint16_t(d11) << 8);
            if (bx < by) {
                smem.out.s_tile_T[c0][r0] = d00;
                smem.out.s_tile_T[c1][r0] = d01;
                smem.out.s_tile_T[c0][r1] = d10;
                smem.out.s_tile_T[c1][r1] = d11;
            }
        }
    }
    __syncthreads();

    // Coalesced LDS.128 + STG.E.128 writes for both lower and upper triangles (0 LDS.U8, 0 STG.E.U8).
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int idx = tid + i * 256;
        const int r   = idx >> 3;
        const int c16 = idx & 7;
        reinterpret_cast<uint4*>(dist_u8 + size_t(row0 + r) * 4096u + col0)[c16] =
            reinterpret_cast<const uint4*>(smem.out.s_tile[r])[c16];
    }
    if (bx < by) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r   = idx >> 3;
            const int c16 = idx & 7;
            reinterpret_cast<uint4*>(dist_u8 + size_t(col0 + r) * 4096u + row0)[c16] =
                reinterpret_cast<const uint4*>(smem.out.s_tile_T[r])[c16];
        }
    }
}

// ── Kernel 2B: Native BMMA.AND.POPC Distance Matrix for W_1..W_4 [4096x4096] ─
// Grid: <<<528, 256, kBmmaSmem>>> (double-buffered cp.async, 0 CALL, 0 LDS.U8, 0 STG.E.U8).
union BmmaRawSmem {
    struct {
        uint32_t sA[2][128][36];
        uint32_t sB[2][128][36];
    } ab;
    struct {
        uint8_t s_tile[128][128];
        uint8_t s_tile_T[128][128];
    } out;
};
static constexpr size_t kBmmaSmem = sizeof(BmmaRawSmem);  // 73,728 bytes (72 KiB)

__global__ void __launch_bounds__(256)
bmma_dist4096_raw_u8(const int8_t* __restrict__ raw_w_layer,
                     const uint16_t* __restrict__ pop_in,
                     uint8_t* __restrict__ dist_u8) {
    extern __shared__ __align__(16) unsigned char smem_raw[];
    BmmaRawSmem& smem = *reinterpret_cast<BmmaRawSmem*>(smem_raw);
    __shared__ uint16_t sPopA[128];
    __shared__ uint16_t sPopB[128];

    int by, bx;
    tri_idx_32(blockIdx.x, by, bx);
    const int row0 = by * 128;
    const int col0 = bx * 128;

    const int tid  = threadIdx.x;
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wy   = warp >> 1;
    const int wx   = warp & 1;
    const int g    = lane >> 2;
    const int t    = lane & 3;

    if (tid < 128) {
        sPopA[tid] = pop_in[row0 + tid];
        sPopB[tid] = pop_in[col0 + tid];
    }

    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_layer);

    auto load_panel = [&](int stage, int p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r   = idx >> 3;
            const int c   = idx & 7;
            cp_async_ca_16(&reinterpret_cast<uint4*>(smem.ab.sA[stage][r])[c],
                           &wp[size_t(row0 + r) * 256u + p * 8 + c]);
            cp_async_ca_16(&reinterpret_cast<uint4*>(smem.ab.sB[stage][r])[c],
                           &wp[size_t(col0 + r) * 256u + p * 8 + c]);
        }
        cp_async_commit();
    };

    // Prologue: prefetch panel 0 into stage 0.
    load_panel(0, 0);

    int acc[2][8][4] = {};
    for (int p = 0; p < 32; ++p) {
        const int cur = p & 1;
        if (p + 1 < 32) {
            load_panel(cur ^ 1, p + 1);
            cp_async_wait<1>();
        } else {
            cp_async_wait<0>();
        }
        __syncthreads();

        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[8], b1[8];
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
                const int br = wx * 64 + nj * 8 + g;
                b0[nj] = smem.ab.sB[cur][br][kw];
                b1[nj] = smem.ab.sB[cur][br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = smem.ab.sA[cur][ar][kw];
                const uint32_t a1 = smem.ab.sA[cur][ar + 8][kw];
                const uint32_t a2 = smem.ab.sA[cur][ar][kw + 4];
                const uint32_t a3 = smem.ab.sA[cur][ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 8; ++nj) {
                    bmma_m16n8k256_and_popc(acc[mi][nj], a0, a1, a2, a3, b0[nj], b1[nj]);
                }
            }
        }
        __syncthreads();
    }

    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int r0 = wy * 32 + mi * 16 + g;
        const int r1 = r0 + 8;
        const int pA0 = int(sPopA[r0]);
        const int pA1 = int(sPopA[r1]);
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int c0 = wx * 64 + nj * 8 + t * 2;
            const int c1 = c0 + 1;
            const int pB0 = int(sPopB[c0]);
            const int pB1 = int(sPopB[c1]);
            const uint8_t d00 = q8_w4(pA0 + pB0 - 2 * acc[mi][nj][0]);
            const uint8_t d01 = q8_w4(pA0 + pB1 - 2 * acc[mi][nj][1]);
            const uint8_t d10 = q8_w4(pA1 + pB0 - 2 * acc[mi][nj][2]);
            const uint8_t d11 = q8_w4(pA1 + pB1 - 2 * acc[mi][nj][3]);
            *reinterpret_cast<uint16_t*>(&smem.out.s_tile[r0][c0]) = uint16_t(d00) | (uint16_t(d01) << 8);
            *reinterpret_cast<uint16_t*>(&smem.out.s_tile[r1][c0]) = uint16_t(d10) | (uint16_t(d11) << 8);
            if (bx < by) {
                smem.out.s_tile_T[c0][r0] = d00;
                smem.out.s_tile_T[c1][r0] = d01;
                smem.out.s_tile_T[c0][r1] = d10;
                smem.out.s_tile_T[c1][r1] = d11;
            }
        }
    }
    __syncthreads();

    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int idx = tid + i * 256;
        const int r   = idx >> 3;
        const int c16 = idx & 7;
        reinterpret_cast<uint4*>(dist_u8 + size_t(row0 + r) * 4096u + col0)[c16] =
            reinterpret_cast<const uint4*>(smem.out.s_tile[r])[c16];
    }
    if (bx < by) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r   = idx >> 3;
            const int c16 = idx & 7;
            reinterpret_cast<uint4*>(dist_u8 + size_t(col0 + r) * 4096u + row0)[c16] =
                reinterpret_cast<const uint4*>(smem.out.s_tile_T[r])[c16];
        }
    }
}

// ── Kernel 3: Exact Top-32 Sparse Neighbor Extractor (1 warp / row) ──────────
// Grid: <<<512, 256>>> -> outputs 512 KiB sp_edge[4096][32] packed as (d << 12) | col.
__global__ void __launch_bounds__(256)
extract_top32_u8(const uint8_t* __restrict__ dist_u8, uint32_t* __restrict__ sp_edge) {
    __shared__ uint32_t s_hist[8][256];
    __shared__ uint32_t s_out[8][32];

    const int warp = threadIdx.x >> 5;
    const int lane = threadIdx.x & 31;
    const int row  = blockIdx.x * 8 + warp;

    // Clear warp histogram (8 bins/lane).
    #pragma unroll
    for (int b = 0; b < 8; ++b) {
        s_hist[warp][lane + b * 32] = 0u;
    }
    __syncwarp();

    const uint4* row_u4 = reinterpret_cast<const uint4*>(dist_u8 + size_t(row) * 4096u);

    // Pass 1: exact histogram of d in [0, 254] (skip d == 255 to avoid SMEM atomic contention).
    for (int k = 0; k < 8; ++k) {
        const uint4 v = row_u4[k * 32 + lane];
        const int base_c = (k * 32 + lane) * 16;
        const uint32_t words[4] = {v.x, v.y, v.z, v.w};
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            uint32_t ww = words[w];
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                const int c = base_c + w * 4 + b;
                const uint32_t d = (ww >> (b * 8)) & 255u;
                if (c != row && d < 255u) {
                    atomicAdd(&s_hist[warp][d], 1u);
                }
            }
        }
    }
    __syncwarp();

    // Find exact cutoff threshold `thresh` in [0, 255] and `n_strict` = count(d < thresh) < 32.
    int lane_sum = 0;
    #pragma unroll
    for (int b = 0; b < 8; ++b) {
        const int bin = lane * 8 + b;
        lane_sum += (bin < 255) ? int(s_hist[warp][bin]) : 4096;
    }
    int prefix = lane_sum;
    #pragma unroll
    for (int d = 1; d < 32; d <<= 1) {
        int up = __shfl_up_sync(0xffffffffu, prefix, d);
        if (lane >= d) prefix += up;
    }
    const uint32_t mask_ge = __ballot_sync(0xffffffffu, prefix >= kTopK);
    const int win_lane = __ffs(mask_ge) - 1;

    int thresh = 255;
    int n_strict = 0;
    if (lane == win_lane) {
        int acc = prefix - lane_sum;
        #pragma unroll
        for (int b = 0; b < 8; ++b) {
            const int bin = lane * 8 + b;
            const int cnt = (bin < 255) ? int(s_hist[warp][bin]) : 4096;
            if (acc + cnt >= kTopK) {
                thresh = bin;
                n_strict = acc;
                break;
            }
            acc += cnt;
        }
    }
    thresh   = __shfl_sync(0xffffffffu, thresh, win_lane);
    n_strict = __shfl_sync(0xffffffffu, n_strict, win_lane);

    // Pass 2: collect all n_strict edges with d < thresh and first (32 - n_strict) with d == thresh.
    int pos_lt = 0;
    int pos_eq = n_strict;
    for (int k = 0; k < 8; ++k) {
        const uint4 v = row_u4[k * 32 + lane];
        const int base_c = (k * 32 + lane) * 16;
        const uint32_t words[4] = {v.x, v.y, v.z, v.w};

        int cnt_lt = 0;
        int cnt_eq = 0;
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            uint32_t ww = words[w];
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                const int c = base_c + w * 4 + b;
                const int d = int((ww >> (b * 8)) & 255u);
                if (c != row) {
                    if (d < thresh) ++cnt_lt;
                    else if (d == thresh) ++cnt_eq;
                }
            }
        }

        int scan_lt = cnt_lt;
        int scan_eq = cnt_eq;
        #pragma unroll
        for (int d = 1; d < 32; d <<= 1) {
            int up_lt = __shfl_up_sync(0xffffffffu, scan_lt, d);
            int up_eq = __shfl_up_sync(0xffffffffu, scan_eq, d);
            if (lane >= d) {
                scan_lt += up_lt;
                scan_eq += up_eq;
            }
        }
        int off_lt = scan_lt - cnt_lt;
        int off_eq = scan_eq - cnt_eq;
        const int tot_lt = __shfl_sync(0xffffffffu, scan_lt, 31);
        const int tot_eq = __shfl_sync(0xffffffffu, scan_eq, 31);

        if (cnt_lt > 0 || (pos_eq < kTopK && cnt_eq > 0)) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = words[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int c = base_c + w * 4 + b;
                    const int d = int((ww >> (b * 8)) & 255u);
                    if (c != row) {
                        if (d < thresh) {
                            s_out[warp][pos_lt + off_lt++] = (uint32_t(d) << 12) | uint32_t(c);
                        } else if (d == thresh) {
                            int dst = pos_eq + off_eq++;
                            if (dst < kTopK) {
                                s_out[warp][dst] = (uint32_t(d) << 12) | uint32_t(c);
                            }
                        }
                    }
                }
            }
        }
        pos_lt += tot_lt;
        pos_eq += tot_eq;
        if (pos_lt == n_strict && pos_eq >= kTopK) break;
    }
    __syncwarp();

    sp_edge[size_t(row) * kTopK + lane] = s_out[warp][lane];
}

// ── Kernel 4: Fast In-SMEM 2-Phase Silicon-Weighted Quad Auction ─────────────
// Grid: <<<1, 512, kQuadAucSmem>>> (64 KiB dyn SMEM <= 80 KiB).
// Phase 1: 4096 vertices -> 2048 disjoint pairs maximizing even-odd (weight 64) savings.
// Phase 2: 2048 pairs -> 1024 quads maximizing inner-quad (weight 27) seam savings.
// Phase 3: Exact 12-path internal quad check under 64*(d(0,1)+d(2,3)) + 27*d(1,2).
struct QuadAucSmem {
    int32_t  price[kN];         // 16 KiB
    union {
        uint32_t best_bid[kN];  // 16 KiB (during auction rounds)
        struct {
            uint16_t unm[kN];   //  8 KiB (during repair)
            uint16_t quads[kQuads][4]; // 8 KiB (during Phase 2/3)
        } post;
    } scratch;
    int16_t  assign[kN];        //  8 KiB
    int16_t  owner[kN];         //  8 KiB
    int16_t  mate[kN];          //  8 KiB (Phase 1 sym mate, then Phase 2 pair_of[v])
    uint16_t pairs[kHalfN][2];  //  8 KiB (Phase 1 output pairs)
    uint32_t s_red[16];         // 64 B   (warp-to-block reduction)
    int32_t  s_count;           //  4 B   (shared unmatched count)
};
static constexpr size_t kQuadAucSmem = sizeof(QuadAucSmem);  // 65,604 bytes (~64.1 KiB <= 80 KiB)

__device__ __forceinline__ int pair_dist_min(
    const uint8_t* __restrict__ dist_u8, uint16_t a, uint16_t b, uint16_t c, uint16_t d) {
    int d0 = int(dist_u8[size_t(a) * kN + c]);
    int d1 = int(dist_u8[size_t(a) * kN + d]);
    int d2 = int(dist_u8[size_t(b) * kN + c]);
    int d3 = int(dist_u8[size_t(b) * kN + d]);
    return min(min(d0, d1), min(d2, d3));
}

// Warp-level argmax of (val, key) across 32 lanes (tie-break: smaller key).
__device__ __forceinline__ void warp_argmax_val_key(int& val, int& key) {
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        int ov = __shfl_xor_sync(0xffffffffu, val, off);
        int ok = __shfl_xor_sync(0xffffffffu, key, off);
        if (ov > val || (ov == val && ok < key)) {
            val = ov;
            key = ok;
        }
    }
}

__device__ __forceinline__ int warp_max_int(int val) {
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        val = max(val, __shfl_xor_sync(0xffffffffu, val, off));
    }
    return val;
}

__global__ void __launch_bounds__(512)
smem_quad_auction(const uint8_t* __restrict__ dist_u8,
                  const uint32_t* __restrict__ sp_edge,
                  uint16_t* __restrict__ perm_out) {
    extern __shared__ __align__(16) unsigned char smem_raw[];
    QuadAucSmem& s = *reinterpret_cast<QuadAucSmem*>(smem_raw);

    const int tid  = threadIdx.x;
    const int warp = tid >> 5;   // 0..15 (16 warps)
    const int lane = tid & 31;

    // ═════════════════════════════════════════════════════════════════════════
    // PHASE 1: Global Sparse Integer Auction (4096 vertices -> 2048 pairs)
    // ═════════════════════════════════════════════════════════════════════════
    for (int i = tid; i < kN; i += 512) {
        s.price[i]  = 0;
        s.assign[i] = -1;
        s.owner[i]  = -1;
        s.mate[i]   = -1;
    }
    __syncthreads();

    for (int round = 0; round < kPhase1Rounds; ++round) {
        for (int i = tid; i < kN; i += 512) {
            s.scratch.best_bid[i] = 0u;
        }
        if (tid == 0) s.s_count = 0;
        __syncthreads();

        // 16 warps stride over all 4096 vertices; each unmatched vertex bids on its best neighbor.
        int local_unm = 0;
        for (int i = warp; i < kN; i += 16) {
            if (s.assign[i] >= 0) continue;
            if (lane == 0) ++local_unm;

            const uint32_t e = sp_edge[size_t(i) * kTopK + lane];
            const int d = int(e >> 12);
            const int j = int(e & 4095u);
            const int val = ((255 - d) << 2) - s.price[j];

            int best_v = val;
            int best_j = j;
            warp_argmax_val_key(best_v, best_j);

            const int val2_cand = (j == best_j) ? -10000000 : val;
            const int sec_v = warp_max_int(val2_cand);

            if (lane == 0 && best_j >= 0) {
                int inc = (sec_v > -9000000) ? (best_v - sec_v + 1) : 1;
                if (inc < 1) inc = 1;
                if (inc > 1024) inc = 1024;
                int new_p = s.price[best_j] + inc;
                if (new_p > 500000) new_p = 500000;
                const uint32_t packed = (uint32_t(new_p) << 12) | uint32_t(i);
                atomicMax(&s.scratch.best_bid[best_j], packed);
            }
        }
        if (lane == 0 && local_unm > 0) {
            atomicAdd(&s.s_count, local_unm);
        }
        __syncthreads();

        // Resolve bids.
        for (int j = tid; j < kN; j += 512) {
            const uint32_t bid = s.scratch.best_bid[j];
            if (bid != 0u) {
                const int win_i = int(bid & 4095u);
                const int new_p = int(bid >> 12);
                const int old_i = int(s.owner[j]);
                if (old_i >= 0) s.assign[old_i] = -1;
                s.owner[j]      = int16_t(win_i);
                s.assign[win_i] = int16_t(j);
                s.price[j]      = new_p;
            }
        }
        __syncthreads();

        if (s.s_count <= kPhase1Stop) break;
    }

    // Extract symmetric matching from `assign`: 2-cycles first (parallel), then directed edges (thread 0).
    for (int i = tid; i < kN; i += 512) {
        const int j = int(s.assign[i]);
        if (j >= 0 && j != i && int(s.assign[j]) == i) {
            s.mate[i] = int16_t(j);
        }
    }
    __syncthreads();

    if (tid == 0) {
        for (int i = 0; i < kN; ++i) {
            if (s.mate[i] >= 0) continue;
            const int j = int(s.assign[i]);
            if (j >= 0 && j != i && s.mate[j] < 0) {
                s.mate[i] = int16_t(j);
                s.mate[j] = int16_t(i);
            }
        }
        // Sparse greedy pass over remaining unmatched vertices.
        int n_unm = 0;
        for (int i = 0; i < kN; ++i) {
            if (s.mate[i] < 0) s.scratch.post.unm[n_unm++] = uint16_t(i);
        }
        for (int k = 0; k < n_unm; ++k) {
            const int u = int(s.scratch.post.unm[k]);
            if (s.mate[u] >= 0) continue;
            int best_d = 999999;
            int best_v = -1;
            const uint32_t* ep = sp_edge + size_t(u) * kTopK;
            for (int e = 0; e < kTopK; ++e) {
                const uint32_t edge = ep[e];
                const int v = int(edge & 4095u);
                const int d = int(edge >> 12);
                if (v != u && s.mate[v] < 0 && (d < best_d || (d == best_d && v < best_v))) {
                    best_d = d;
                    best_v = v;
                }
            }
            if (best_v >= 0) {
                s.mate[u]      = int16_t(best_v);
                s.mate[best_v] = int16_t(u);
            }
        }
        // Compact still-unmatched vertices for exact parallel dense fallback.
        int n_rem = 0;
        for (int k = 0; k < n_unm; ++k) {
            const uint16_t u = s.scratch.post.unm[k];
            if (s.mate[u] < 0) s.scratch.post.unm[n_rem++] = u;
        }
        s.s_count = n_rem;
    }
    __syncthreads();

    // Parallel exact dense fallback for Phase 1 (guarantees 0 unmatched vertices).
    const int n_rem1 = s.s_count;
    for (int k = 0; k < n_rem1; ++k) {
        const int u = int(s.scratch.post.unm[k]);
        if (s.mate[u] >= 0) continue;
        uint32_t best = 0xffffffffu;
        const uint8_t* row_u = dist_u8 + size_t(u) * kN;
        for (int m = k + 1 + tid; m < n_rem1; m += 512) {
            const int v = int(s.scratch.post.unm[m]);
            if (s.mate[v] < 0) {
                const uint32_t cand = (uint32_t(row_u[v]) << 12) | uint32_t(v);
                if (cand < best) best = cand;
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s.s_red[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = s.s_red[0];
            #pragma unroll
            for (int w = 1; w < 16; ++w) {
                if (s.s_red[w] < gbest) gbest = s.s_red[w];
            }
            const int v = int(gbest & 4095u);
            s.mate[u] = int16_t(v);
            s.mate[v] = int16_t(u);
        }
        __syncthreads();
    }

    // Materialize 2048 disjoint pairs into s.pairs[2048][2] and map pair_of[v] in s.mate[4096].
    if (tid == 0) {
        int np = 0;
        for (int i = 0; i < kN; ++i) {
            const int j = int(s.mate[i]);
            if (i < j) {
                s.pairs[np][0] = uint16_t(i);
                s.pairs[np][1] = uint16_t(j);
                ++np;
            }
        }
    }
    __syncthreads();

    for (int p = tid; p < kHalfN; p += 512) {
        s.mate[s.pairs[p][0]] = int16_t(p);  // pair_of[a] = p
        s.mate[s.pairs[p][1]] = int16_t(p);  // pair_of[b] = p
        s.price[p]  = 0;
        s.assign[p] = -1;
        s.owner[p]  = -1;
    }
    __syncthreads();

    // ═════════════════════════════════════════════════════════════════════════
    // PHASE 2: Global Sparse Integer Auction (2048 pairs -> 1024 quads)
    // ═════════════════════════════════════════════════════════════════════════
    for (int round = 0; round < kPhase2Rounds; ++round) {
        for (int p = tid; p < kHalfN; p += 512) {
            s.scratch.best_bid[p] = 0u;
        }
        if (tid == 0) s.s_count = 0;
        __syncthreads();

        int local_unm = 0;
        for (int p = warp; p < kHalfN; p += 16) {
            if (s.assign[p] >= 0) continue;
            if (lane == 0) ++local_unm;

            const int a = int(s.pairs[p][0]);
            const int b = int(s.pairs[p][1]);
            const uint32_t e0 = sp_edge[size_t(a) * kTopK + lane];
            const uint32_t e1 = sp_edge[size_t(b) * kTopK + lane];

            const int q0 = int(s.mate[e0 & 4095u]);
            const int q1 = int(s.mate[e1 & 4095u]);
            const int v0 = (q0 != p) ? (((255 - int(e0 >> 12)) << 2) - s.price[q0]) : -10000000;
            const int v1 = (q1 != p) ? (((255 - int(e1 >> 12)) << 2) - s.price[q1]) : -10000000;

            int best_v = v0;
            int best_q = q0;
            if (v1 > best_v || (v1 == best_v && q1 < best_q)) {
                best_v = v1;
                best_q = q1;
            }
            warp_argmax_val_key(best_v, best_q);

            int sec_cand = -10000000;
            if (q0 != p && q0 != best_q && v0 > sec_cand) sec_cand = v0;
            if (q1 != p && q1 != best_q && v1 > sec_cand) sec_cand = v1;
            const int sec_v = warp_max_int(sec_cand);

            if (lane == 0 && best_v > -9000000 && best_q >= 0) {
                int inc = (sec_v > -9000000) ? (best_v - sec_v + 1) : 1;
                if (inc < 1) inc = 1;
                if (inc > 1024) inc = 1024;
                int new_p = s.price[best_q] + inc;
                if (new_p > 500000) new_p = 500000;
                const uint32_t packed = (uint32_t(new_p) << 11) | uint32_t(p);
                atomicMax(&s.scratch.best_bid[best_q], packed);
            }
        }
        if (lane == 0 && local_unm > 0) {
            atomicAdd(&s.s_count, local_unm);
        }
        __syncthreads();

        for (int q = tid; q < kHalfN; q += 512) {
            const uint32_t bid = s.scratch.best_bid[q];
            if (bid != 0u) {
                const int win_p = int(bid & 2047u);
                const int new_p = int(bid >> 11);
                const int old_p = int(s.owner[q]);
                if (old_p >= 0) s.assign[old_p] = -1;
                s.owner[q]      = int16_t(win_p);
                s.assign[win_p] = int16_t(q);
                s.price[q]      = new_p;
            }
        }
        __syncthreads();

        if (s.s_count <= kPhase2Stop) break;
    }

    // Reuse s.owner[0..2047] as symmetric pair_mate[2048].
    for (int p = tid; p < kHalfN; p += 512) {
        const int q = int(s.assign[p]);
        s.owner[p] = (q >= 0 && q != p && int(s.assign[q]) == p) ? int16_t(q) : int16_t(-1);
    }
    __syncthreads();

    if (tid == 0) {
        for (int p = 0; p < kHalfN; ++p) {
            if (s.owner[p] >= 0) continue;
            const int q = int(s.assign[p]);
            if (q >= 0 && q != p && s.owner[q] < 0) {
                s.owner[p] = int16_t(q);
                s.owner[q] = int16_t(p);
            }
        }
        int n_unm = 0;
        for (int p = 0; p < kHalfN; ++p) {
            if (s.owner[p] < 0) s.scratch.post.unm[n_unm++] = uint16_t(p);
        }
        for (int k = 0; k < n_unm; ++k) {
            const int p = int(s.scratch.post.unm[k]);
            if (s.owner[p] >= 0) continue;
            int best_d = 999999;
            int best_q = -1;
            for (int side = 0; side < 2; ++side) {
                const int u = int(s.pairs[p][side]);
                const uint32_t* ep = sp_edge + size_t(u) * kTopK;
                for (int e = 0; e < kTopK; ++e) {
                    const uint32_t edge = ep[e];
                    const int q = int(s.mate[edge & 4095u]);
                    const int d = int(edge >> 12);
                    if (q != p && s.owner[q] < 0 && (d < best_d || (d == best_d && q < best_q))) {
                        best_d = d;
                        best_q = q;
                    }
                }
            }
            if (best_q >= 0) {
                s.owner[p]      = int16_t(best_q);
                s.owner[best_q] = int16_t(p);
            }
        }
        int n_rem = 0;
        for (int k = 0; k < n_unm; ++k) {
            const uint16_t p = s.scratch.post.unm[k];
            if (s.owner[p] < 0) s.scratch.post.unm[n_rem++] = p;
        }
        s.s_count = n_rem;
    }
    __syncthreads();

    // Parallel exact dense fallback for Phase 2 (guarantees 1024 valid quads).
    const int n_rem2 = s.s_count;
    for (int k = 0; k < n_rem2; ++k) {
        const int p = int(s.scratch.post.unm[k]);
        if (s.owner[p] >= 0) continue;
        const uint16_t a = s.pairs[p][0];
        const uint16_t b = s.pairs[p][1];
        uint32_t best = 0xffffffffu;
        for (int m = k + 1 + tid; m < n_rem2; m += 512) {
            const int q = int(s.scratch.post.unm[m]);
            if (s.owner[q] < 0) {
                const int d = pair_dist_min(dist_u8, a, b, s.pairs[q][0], s.pairs[q][1]);
                const uint32_t cand = (uint32_t(d) << 11) | uint32_t(q);
                if (cand < best) best = cand;
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s.s_red[warp] = best;
        __syncthreads();
        if (tid == 0) {
            uint32_t gbest = s.s_red[0];
            #pragma unroll
            for (int w = 1; w < 16; ++w) {
                if (s.s_red[w] < gbest) gbest = s.s_red[w];
            }
            const int q = int(gbest & 2047u);
            s.owner[p] = int16_t(q);
            s.owner[q] = int16_t(p);
        }
        __syncthreads();
    }

    // Materialize 1024 quads into s.scratch.post.quads[1024][4].
    if (tid == 0) {
        int nq = 0;
        for (int p = 0; p < kHalfN; ++p) {
            const int q = int(s.owner[p]);
            if (p < q) {
                s.scratch.post.quads[nq][0] = s.pairs[p][0];
                s.scratch.post.quads[nq][1] = s.pairs[p][1];
                s.scratch.post.quads[nq][2] = s.pairs[q][0];
                s.scratch.post.quads[nq][3] = s.pairs[q][1];
                ++nq;
            }
        }
    }
    __syncthreads();

    // ═════════════════════════════════════════════════════════════════════════
    // PHASE 3: Exact 12-Path Silicon-Weighted Internal Quad Check + Coalesced Write
    // Minimizes 64*(d(q0,q1) + d(q2,q3)) + 27*d(q1,q2) over all 12 undirected
    // orderings of each quad's 4 vertices (guarantees exact bijection!).
    // ═════════════════════════════════════════════════════════════════════════
    #pragma unroll
    for (int rep = 0; rep < 2; ++rep) {
        const int qi = tid + rep * 512;
        const uint16_t v0 = s.scratch.post.quads[qi][0];
        const uint16_t v1 = s.scratch.post.quads[qi][1];
        const uint16_t v2 = s.scratch.post.quads[qi][2];
        const uint16_t v3 = s.scratch.post.quads[qi][3];

        const int d01 = int(dist_u8[size_t(v0) * kN + v1]);
        const int d02 = int(dist_u8[size_t(v0) * kN + v2]);
        const int d03 = int(dist_u8[size_t(v0) * kN + v3]);
        const int d12 = int(dist_u8[size_t(v1) * kN + v2]);
        const int d13 = int(dist_u8[size_t(v1) * kN + v3]);
        const int d23 = int(dist_u8[size_t(v2) * kN + v3]);

        // Evaluate 3 pairings x 4 inner-seam orientations = 12 orderings in registers.
        // Pairing A: (v0, v1) and (v2, v3) [Phase-1 pairs preserved]
        int best_cost = kWeightEvenOdd * (d01 + d23) + kWeightInner * d12;
        uint16_t r0 = v0, r1 = v1, r2 = v2, r3 = v3;

        auto try_ord = [&](int cost, uint16_t a, uint16_t b, uint16_t c, uint16_t d) {
            if (cost < best_cost) {
                best_cost = cost;
                r0 = a; r1 = b; r2 = c; r3 = d;
            }
        };

        const int pA = kWeightEvenOdd * (d01 + d23);
        try_ord(pA + kWeightInner * d13, v0, v1, v3, v2);
        try_ord(pA + kWeightInner * d02, v1, v0, v2, v3);
        try_ord(pA + kWeightInner * d03, v1, v0, v3, v2);

        // Pairing B: (v0, v2) and (v1, v3)
        const int pB = kWeightEvenOdd * (d02 + d13);
        try_ord(pB + kWeightInner * d12, v0, v2, v1, v3);
        try_ord(pB + kWeightInner * d23, v0, v2, v3, v1);
        try_ord(pB + kWeightInner * d01, v2, v0, v1, v3);
        try_ord(pB + kWeightInner * d03, v2, v0, v3, v1);

        // Pairing C: (v0, v3) and (v1, v2)
        const int pC = kWeightEvenOdd * (d03 + d12);
        try_ord(pC + kWeightInner * d13, v0, v3, v1, v2);
        try_ord(pC + kWeightInner * d23, v0, v3, v2, v1);
        try_ord(pC + kWeightInner * d01, v3, v0, v1, v2);
        try_ord(pC + kWeightInner * d02, v3, v0, v2, v1);

        s.scratch.post.quads[qi][0] = r0;
        s.scratch.post.quads[qi][1] = r1;
        s.scratch.post.quads[qi][2] = r2;
        s.scratch.post.quads[qi][3] = r3;
    }
    __syncthreads();

    // Coalesced uint4 store of perm_out[4096] (512 threads x 8 uint16_t = 4096 elements).
    reinterpret_cast<uint4*>(perm_out)[tid] =
        reinterpret_cast<const uint4*>(s.scratch.post.quads)[tid];
}

// ── Kernel 5: Permute W_0 [4096 x 64] and b_0 [4096] by P_0 ──────────────────
// Grid: <<<256, 64>>> (4 threads/row -> 16 rows/block).
__global__ void __launch_bounds__(64)
repack_w0_kernel(const int8_t* __restrict__ raw_w0,
                 const uint32_t* __restrict__ raw_b0,
                 const uint16_t* __restrict__ P0,
                 int8_t* __restrict__ dst_w0,
                 uint32_t* __restrict__ dst_b0) {
    const int idx     = blockIdx.x * 64 + threadIdx.x;
    const int t       = idx >> 2;
    const int v       = idx & 3;
    const int src_row = int(P0[t]);
    reinterpret_cast<uint4*>(dst_w0 + size_t(t) * 64u)[v] =
        reinterpret_cast<const uint4*>(raw_w0 + size_t(src_row) * 64u)[v];
    if (v == 0) {
        dst_b0[t] = raw_b0[src_row];
    }
}

// ── Host Wrappers ────────────────────────────────────────────────────────────

inline cudaError_t init_quad_perm5_attrs() {
    cudaError_t err = cudaFuncSetAttribute(
        bmma_dist4096_raw_u8, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kBmmaSmem));
    if (err != cudaSuccess) return err;
    return cudaFuncSetAttribute(
        smem_quad_auction, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kQuadAucSmem));
}

inline void launch_quad_perm5_w0(const int8_t* raw_w0,
                                 uint16_t* pop_buf,
                                 uint8_t* dist_u8,
                                 uint32_t* sp_edge,
                                 uint16_t* perm_out,
                                 cudaStream_t stream = nullptr) {
    popcount_rows_w0<<<64, 256, 0, stream>>>(raw_w0, pop_buf);
    dist_w0_raw_u8<<<kTriBlocks, 256, 0, stream>>>(raw_w0, pop_buf, dist_u8);
    extract_top32_u8<<<512, 256, 0, stream>>>(dist_u8, sp_edge);
    smem_quad_auction<<<1, 512, kQuadAucSmem, stream>>>(dist_u8, sp_edge, perm_out);
}

inline void launch_quad_perm5_layer(const int8_t* raw_w_layer,
                                    uint16_t* pop_buf,
                                    uint8_t* dist_u8,
                                    uint32_t* sp_edge,
                                    uint16_t* perm_out,
                                    cudaStream_t stream = nullptr) {
    popcount_rows_w4<<<512, 256, 0, stream>>>(raw_w_layer, pop_buf);
    bmma_dist4096_raw_u8<<<kTriBlocks, 256, kBmmaSmem, stream>>>(raw_w_layer, pop_buf, dist_u8);
    extract_top32_u8<<<512, 256, 0, stream>>>(dist_u8, sp_edge);
    smem_quad_auction<<<1, 512, kQuadAucSmem, stream>>>(dist_u8, sp_edge, perm_out);
}

inline void launch_repack_w0(const int8_t* raw_w0,
                             const uint32_t* raw_b0,
                             const uint16_t* P0,
                             int8_t* dst_w0,
                             uint32_t* dst_b0,
                             cudaStream_t stream = nullptr) {
    repack_w0_kernel<<<256, 64, 0, stream>>>(raw_w0, raw_b0, P0, dst_w0, dst_b0);
}

}  // namespace tpow_quad_perm5
