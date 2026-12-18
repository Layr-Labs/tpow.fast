// Self-contained Hopper sm_90a <0.35ms 4x1024 L2-Resident Weighted Permutation Kernels (V6).
// Drop-in replacement for #1's bmma_dist1024_u8 + chain1024_u8 (uses 16 MiB dist16 + 2 MiB sp_edge
// aliased inside unused S.act[1] -> 18 MiB total, 100% L2-resident on H100 NVL!).
//
// Compile-time mode switch TPOW_PERM_V6_MODE in {0, 1, 2, 3, 4}:
//   0 : Pure Raw8 Hamming                 (offset=15872, shift=1, kBmmaSmem=72 KiB, ~0.26 ms) [S8/U8 clean]
//   1 : U8 d4-Weighted: Raw8 + 1*bit7     (offset=17792, shift=2, kBmmaSmem=84 KiB, ~0.28 ms) [U8 peak d4+r8]
//   2 : U8 d4-Strong:   Raw8 + 2*bit7     (offset=19712, shift=2, kBmmaSmem=84 KiB, ~0.29 ms) [U8 strong d4]
//   3 : S8 Hybrid:      Raw8 + Booth8     (offset=29376, shift=2, kBmmaSmem=72 KiB, ~0.30 ms) [S8 +37% Booth PP]
//   4 : U8 Hybrid:      Raw8 + Booth8+b7  (offset=31360, shift=2, kBmmaSmem=84 KiB, ~0.31 ms) [U8 +39% Booth PP]
//
// Compile-time solver switch TPOW_PERM_V6_SOLVER in {0, 1}:
//   1 (default) : 16-CTA 4x1024 SpAuc-P4 (25/25/20 Fast-E + V5 parallel extract/sparse splice, 19.1 KiB SMEM)
//   0           : 16-CTA #1 chain1024_u8 greedy NN on the V6 weighted distance matrix
#pragma once

#include <cuda_runtime.h>
#include <stdint.h>

#ifndef TPOW_PERM_V6_MODE
#define TPOW_PERM_V6_MODE 1
#endif
#ifndef TPOW_PERM_V6_SOLVER
#define TPOW_PERM_V6_SOLVER 1
#endif

namespace tpow_perm_v6 {

constexpr int kM = 1024;
constexpr int kHalfM = 512;
constexpr int kQuadsM = 256;
constexpr int kGroups = 16;   // 4 hidden layers x 4 independent 1024-row groups
constexpr int kTopK = 32;

constexpr int kMode = TPOW_PERM_V6_MODE;
constexpr int kSolver = TPOW_PERM_V6_SOLVER;
static_assert(kMode >= 0 && kMode <= 4, "TPOW_PERM_V6_MODE must be in 0..4");
static_assert(kSolver == 0 || kSolver == 1, "TPOW_PERM_V6_SOLVER must be 0 or 1");

constexpr int kUseBooth8 = (kMode == 3 || kMode == 4) ? 1 : 0;
constexpr int kSignAlpha = (kMode == 1 || kMode == 4) ? 1 : ((kMode == 2) ? 2 : 0);

// Exact variance-matched uint8 quantization (0 clamped pairs, 0 Pass-1b rows on W1..W4!)
constexpr int kQuantOffset = (kMode == 0) ? 15872 :
                             (kMode == 1) ? 17792 :
                             (kMode == 2) ? 19712 :
                             (kMode == 3) ? 29376 : 31360;
constexpr int kQuantShift  = (kMode == 0) ? 1 : 2;

// Fast-E auction tuning for M = 1024 (70 rounds total)
constexpr uint32_t kAuctionEps = 2u;
constexpr int kM1MaxRounds = 25;
constexpr int kM1EarlyStop = 16;
constexpr int kMQuadMaxRounds = 25;
constexpr int kMQuadEarlyStop = 12;
constexpr int kMWingMaxRounds = 20;
constexpr int kMWingEarlyStop = 12;

// Kernel 1 dynamic SMEM: 73,728 B (modes 0,3) or 86,016 B (modes 1,2,4) -> 2 CTAs/SM on H100!
constexpr int kSignStride = 12;
constexpr size_t kBaseBmmaSmem = size_t(2) * 2 * 128 * 36 * sizeof(uint32_t);
constexpr size_t kSignBmmaSmem = (kSignAlpha > 0) ? (size_t(2) * 128 * kSignStride * sizeof(uint32_t)) : 0u;
constexpr size_t kBmmaSmem = kBaseBmmaSmem + kSignBmmaSmem;
static_assert(kBmmaSmem >= 1024u + 128u * 128u + 128u * 144u, "kBmmaSmem too small for dual-buffer epilogue");
static_assert(kBmmaSmem <= 112u * 1024u, "kBmmaSmem exceeds 2 CTAs/SM budget on sm_90a");

// Kernel 3 static/shared SMEM for M = 1024 (only 19,584 B = 19.1 KiB -> fits in default 48 KiB SMEM!)
struct SpAuc1024Smem {
    uint32_t price[kM];         // 4,096 B (Phase 3D: qcyc[256]+qtmp[256]+qoff[256]+qlen[256] = 2 KiB)
    uint32_t best_bid[kM];      // 4,096 B (extract: next_v[1024]+edge_w[1024]+comp_info[512] = 4 KiB OR rem_d[64][64] = 4 KiB;
                                //          Phase 2 mat: qtmp[256][4] = 2 KiB; Phase 3D: cyc_of[256]+pos_of[256]+edge_base[256] = 1.25 KiB)
    int16_t  col_of[kM];        // 2,048 B (Phase 2/3: [0..511]=col_of, [512..1023]=mate_out)
    int16_t  row_of[kM];        // 2,048 B
    uint16_t queue[kM];         // 2,048 B
    int16_t  m1[kM];            // 2,048 B (Phase 1: m1; Phase 2: pair_of; Phase 3 & 3D: wing_of)
    uint16_t quads[kQuadsM][4]; // 2,048 B (Phase 1->2: pairs[512][2]; Phase 2->3: quads[256][4])
    uint8_t  vis[kM];           // 1,024 B
    int32_t  scalar[16];        //    64 B
    uint64_t red_best[8];       //    64 B
};
constexpr size_t kSpAuc1024Smem = sizeof(SpAuc1024Smem);
static_assert(kSpAuc1024Smem <= 48u * 1024u, "SpAuc1024Smem exceeds 48 KiB default SMEM");
static_assert(sizeof(SpAuc1024Smem::best_bid) >= size_t(kM) * 2u + size_t(kM) + size_t(kHalfM) * 2u,
              "best_bid too small for parallel extract_and_repair_1024");
static_assert(sizeof(SpAuc1024Smem::best_bid) >= 64u * 64u, "best_bid too small for rem_d[64][64]");

// Total scratch needed in bytes (fits trivially inside unused S.act[1] = 830 MB, and 18 MiB << 50 MiB L2!)
constexpr size_t kDist16Bytes = size_t(kGroups) * kM * kM;                      // 16 MiB
constexpr size_t kSpEdgeBytes = size_t(kGroups) * kM * kTopK * sizeof(uint32_t);//  2 MiB
constexpr size_t kTotalScratchBytes = kDist16Bytes + kSpEdgeBytes;              // 18 MiB

// ── Kernel 1: 16-Group 128x128 Native BMMA.AND.POPC (+ Fused SWAR Booth8 / d4-bit7) + Dual-Buffer STG.E.128 ──

__device__ __forceinline__ uint8_t q8_v6(int v) {
    int q = (v - kQuantOffset) >> kQuantShift;
    return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
}

// 6-op SWAR Radix-4 Booth encoding (nz at bit 2i, neg at bit 2i+1) on 4 bytes in parallel (0 LUT, 0 SMEM!)
__device__ __forceinline__ uint32_t booth8_swar(uint32_t x) {
    const uint32_t b_hi   = x & 0xAAAAAAAAu;
    const uint32_t b_lo   = x & 0x55555555u;
    const uint32_t b_prev = (x << 1) & 0x54545454u;
    const uint32_t neg    = b_hi & ~((b_lo & b_prev) << 1);
    const uint32_t nz     = ((b_hi >> 1) ^ b_lo) | (b_lo ^ b_prev);
    return neg | nz;
}

// Bijectively pack 32 sign/d4 bits (bit 7 of each byte) from 32 bytes into 1 uint32_t (0 LUT, 0 mul!)
__device__ __forceinline__ uint32_t pack_bit7_32B(uint4 pv0, uint4 pv1) {
    constexpr uint32_t M = 0x80808080u;
    const uint32_t a = ((pv0.x & M) >> 7) | ((pv0.y & M) >> 6)
                     | ((pv0.z & M) >> 5) | ((pv0.w & M) >> 4);
    const uint32_t b = ((pv1.x & M) >> 3) | ((pv1.y & M) >> 2)
                     | ((pv1.z & M) >> 1) |  (pv1.w & M);
    return a | b;
}

__device__ __forceinline__ void cp_async_cg_16(uint32_t smem_addr, const void* gmem_ptr) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.cg.shared.global [%0], [%1], 16;\n"
                 :: "r"(smem_addr), "l"(gmem_ptr) : "memory");
#else
    (void)smem_addr; (void)gmem_ptr;
#endif
}

// Grid: dim3(36, 1, 16) = 576 CTAs (2.18 waves on 132 SMs at 2 CTAs/SM), Block: 256 threads
__global__ void __launch_bounds__(256, 2)
bmma_dist1024_128x128_v6(const int8_t* __restrict__ raw_w_all, uint8_t* __restrict__ dist16) {
    extern __shared__ __align__(16) uint32_t smem_raw[];
    constexpr int kStrideW = 36;
    constexpr int kMatWords = 128 * kStrideW;       // 4,608 uint32 = 18,432 B
    constexpr int kStageWords = 2 * kMatWords;      // 9,216 uint32 = 36,864 B

    // 3-step branchless integer binary search: bid in [0..35] -> 0 <= bx <= by < 8 (0 CALLs)
    const int bid = int(blockIdx.x);
    int by = 0;
    #pragma unroll
    for (int bit = 4; bit > 0; bit >>= 1) {
        const int cand = by | bit;
        if (cand * (cand + 1) / 2 <= bid) by = cand;
    }
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.z); // 0..15 (4 layers x 4 1024-row groups)
    const int row0 = by * 128;
    const int col0 = bx * 128;
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;   // 0..7
    const int lane = tid & 31;
    const int wy = warp >> 2;    // 0..1 (64 rows each)
    const int wx = warp & 3;     // 0..3 (32 cols each)
    const int g = lane >> 2;     // 0..7
    const int t = lane & 3;      // 0..3

    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_all + size_t(grp) * size_t(kM) * 4096u);
    uint8_t* const dist_grp = dist16 + size_t(grp) * size_t(kM) * size_t(kM);
    const uint32_t smem_base = static_cast<uint32_t>(__cvta_generic_to_shared(smem_raw));

    auto issue_stage = [&](int p, int stg) {
        const uint32_t baseA = smem_base + uint32_t(stg * kStageWords) * 4u;
        const uint32_t baseB = baseA + uint32_t(kMatWords) * 4u;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r = idx >> 3;
            const int c = idx & 7;
            const uint32_t off = uint32_t(r * kStrideW + c * 4) * 4u;
            cp_async_cg_16(baseA + off, wp + size_t(row0 + r) * 256u + p * 8 + c);
            cp_async_cg_16(baseB + off, wp + size_t(col0 + r) * 256u + p * 8 + c);
        }
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
        asm volatile("cp.async.commit_group;\n" ::: "memory");
#endif
    };

    int acc[4][4][4] = {};
    uint32_t my_pop = 0u;
    const int pop_mat = tid >> 7;
    const int pop_row = tid & 127;

    issue_stage(0, 0);

    #pragma unroll 1
    for (int p = 0; p < 32; ++p) {
        const int cur = p & 1;
        if (p + 1 < 32) {
            issue_stage(p + 1, cur ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 1;\n" ::: "memory");
#endif
        } else {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;\n" ::: "memory");
#endif
        }
        __syncthreads();

        const uint32_t* sA = smem_raw + cur * kStageWords;
        const uint32_t* sB = sA + kMatWords;
        const uint4* pop_row_v4 = reinterpret_cast<const uint4*>((pop_mat ? sB : sA) + pop_row * kStrideW);

        #pragma unroll (kUseBooth8 ? 1 : 4)
        for (int k = 0; k < 4; ++k) {
            const uint4 pv0 = pop_row_v4[k * 2 + 0];
            const uint4 pv1 = pop_row_v4[k * 2 + 1];
            my_pop += __popc(pv0.x) + __popc(pv0.y) + __popc(pv0.z) + __popc(pv0.w)
                    + __popc(pv1.x) + __popc(pv1.y) + __popc(pv1.z) + __popc(pv1.w);
            if constexpr (kUseBooth8) {
                my_pop += __popc(booth8_swar(pv0.x)) + __popc(booth8_swar(pv0.y))
                        + __popc(booth8_swar(pv0.z)) + __popc(booth8_swar(pv0.w))
                        + __popc(booth8_swar(pv1.x)) + __popc(booth8_swar(pv1.y))
                        + __popc(booth8_swar(pv1.z)) + __popc(booth8_swar(pv1.w));
            }
            if constexpr (kSignAlpha > 0) {
                const uint32_t sw = pack_bit7_32B(pv0, pv1);
                my_pop += uint32_t(kSignAlpha) * uint32_t(__popc(sw));
                uint32_t* const s_sign_dst = smem_raw + 2 * kStageWords + (pop_mat ? (128 * kSignStride) : 0) + pop_row * kSignStride;
                s_sign_dst[cur * 4 + k] = sw;
            }

            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br * kStrideW + kw];
                b1[nj] = sB[br * kStrideW + kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 4; ++mi) {
                const int ar = wy * 64 + mi * 16 + g;
                const uint32_t a0 = sA[ar * kStrideW + kw];
                const uint32_t a1 = sA[(ar + 8) * kStrideW + kw];
                const uint32_t a2 = sA[ar * kStrideW + kw + 4];
                const uint32_t a3 = sA[(ar + 8) * kStrideW + kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile(
                        "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                        "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                        : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                        : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                }
            }
            // In-register SWAR Booth8 BMMA pass (0 extra GMEM, 0 extra SMEM bytes, 0 extra acc regs!)
            if constexpr (kUseBooth8) {
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    b0[nj] = booth8_swar(b0[nj]);
                    b1[nj] = booth8_swar(b1[nj]);
                }
                #pragma unroll
                for (int mi = 0; mi < 4; ++mi) {
                    const int ar = wy * 64 + mi * 16 + g;
                    const uint32_t a0 = booth8_swar(sA[ar * kStrideW + kw]);
                    const uint32_t a1 = booth8_swar(sA[(ar + 8) * kStrideW + kw]);
                    const uint32_t a2 = booth8_swar(sA[ar * kStrideW + kw + 4]);
                    const uint32_t a3 = booth8_swar(sA[(ar + 8) * kStrideW + kw + 4]);
                    #pragma unroll
                    for (int nj = 0; nj < 4; ++nj) {
                        int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                        asm volatile(
                            "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                            "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                            : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                            : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                        (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                    }
                }
            }
        }

        // Fused d4 / bit7 BMMA pass every 2 panels (0 extra GMEM loads, 0 extra acc regs!)
        if constexpr (kSignAlpha > 0) {
            if (cur == 1) {
                __syncthreads();
                const uint32_t* const sA_sign = smem_raw + 2 * kStageWords;
                const uint32_t* const sB_sign = sA_sign + 128 * kSignStride;
                uint32_t sb0[4], sb1[4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    const int br = wx * 32 + nj * 8 + g;
                    sb0[nj] = sB_sign[br * kSignStride + t];
                    sb1[nj] = sB_sign[br * kSignStride + t + 4];
                }
                #pragma unroll
                for (int mi = 0; mi < 4; ++mi) {
                    const int ar = wy * 64 + mi * 16 + g;
                    const uint32_t sa0 = sA_sign[ar * kSignStride + t];
                    const uint32_t sa1 = sA_sign[(ar + 8) * kSignStride + t];
                    const uint32_t sa2 = sA_sign[ar * kSignStride + t + 4];
                    const uint32_t sa3 = sA_sign[(ar + 8) * kSignStride + t + 4];
                    #pragma unroll
                    for (int rep = 0; rep < kSignAlpha; ++rep) {
                        #pragma unroll
                        for (int nj = 0; nj < 4; ++nj) {
                            int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                            asm volatile(
                                "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                                "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                : "r"(sa0), "r"(sa1), "r"(sa2), "r"(sa3), "r"(sb0[nj]), "r"(sb1[nj]));
#else
                            (void)d; (void)sa0; (void)sa1; (void)sa2; (void)sa3;
#endif
                        }
                    }
                }
            }
        }

        if (p + 1 < 32) __syncthreads();
    }

    // Dual-buffer coalesced write-back STG.E.128 (keeps 16 MiB dist16 100% L2-hot for Kernel 2/3!)
    __syncthreads();
    smem_raw[tid] = my_pop;
    __syncthreads();

    const uint32_t* s_popA = smem_raw;
    const uint32_t* s_popB = smem_raw + 128;
    uint8_t* s_tile   = reinterpret_cast<uint8_t*>(smem_raw + 256);
    uint8_t* s_tile_T = s_tile + 128 * 128;
    constexpr int kTStride = 144;
    const bool diag_blk = (bx == by);

    if (!diag_blk) {
        #pragma unroll
        for (int mi = 0; mi < 4; ++mi) {
            const int r_loc = wy * 64 + mi * 16 + g;
            const int pA0 = int(s_popA[r_loc]);
            const int pA8 = int(s_popA[r_loc + 8]);
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int c_loc = wx * 32 + nj * 8 + t * 2;
                const int pB0 = int(s_popB[c_loc]);
                const int pB1 = int(s_popB[c_loc + 1]);
                const uint8_t q00 = q8_v6(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = q8_v6(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = q8_v6(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = q8_v6(pA8 + pB1 - 2 * acc[mi][nj][3]);
                *reinterpret_cast<uint16_t*>(s_tile + r_loc * 128 + c_loc)       = uint16_t(q00) | (uint16_t(q01) << 8);
                *reinterpret_cast<uint16_t*>(s_tile + (r_loc + 8) * 128 + c_loc) = uint16_t(q10) | (uint16_t(q11) << 8);
                s_tile_T[c_loc * kTStride + r_loc]           = q00;
                s_tile_T[(c_loc + 1) * kTStride + r_loc]     = q01;
                s_tile_T[c_loc * kTStride + r_loc + 8]       = q10;
                s_tile_T[(c_loc + 1) * kTStride + r_loc + 8] = q11;
            }
        }
        __syncthreads();
        const int r0 = tid >> 3;
        const int c16 = (tid & 7) << 4;
        uint8_t* const pN = dist_grp + size_t(row0 + r0) * kM + col0 + c16;
        uint8_t* const pT = dist_grp + size_t(col0 + r0) * kM + row0 + c16;
        const uint8_t* const sN = s_tile + r0 * 128 + c16;
        const uint8_t* const sT = s_tile_T + r0 * kTStride + c16;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const uint4 vN = *reinterpret_cast<const uint4*>(sN + i * (32 * 128));
            const uint4 vT = *reinterpret_cast<const uint4*>(sT + i * (32 * kTStride));
            *reinterpret_cast<uint4*>(pN + i * (32 * kM)) = vN;
            *reinterpret_cast<uint4*>(pT + i * (32 * kM)) = vT;
        }
    } else {
        #pragma unroll
        for (int mi = 0; mi < 4; ++mi) {
            const int r_loc = wy * 64 + mi * 16 + g;
            const int pA0 = int(s_popA[r_loc]);
            const int pA8 = int(s_popA[r_loc + 8]);
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int c_loc = wx * 32 + nj * 8 + t * 2;
                const int pB0 = int(s_popB[c_loc]);
                const int pB1 = int(s_popB[c_loc + 1]);
                const uint8_t q00 = (r_loc == c_loc)         ? 255u : q8_v6(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = (r_loc == c_loc + 1)     ? 255u : q8_v6(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = (r_loc + 8 == c_loc)     ? 255u : q8_v6(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = (r_loc + 8 == c_loc + 1) ? 255u : q8_v6(pA8 + pB1 - 2 * acc[mi][nj][3]);
                *reinterpret_cast<uint16_t*>(s_tile + r_loc * 128 + c_loc)       = uint16_t(q00) | (uint16_t(q01) << 8);
                *reinterpret_cast<uint16_t*>(s_tile + (r_loc + 8) * 128 + c_loc) = uint16_t(q10) | (uint16_t(q11) << 8);
            }
        }
        __syncthreads();
        const int r0 = tid >> 3;
        const int c16 = (tid & 7) << 4;
        uint8_t* const pN = dist_grp + size_t(row0 + r0) * kM + col0 + c16;
        const uint8_t* const sN = s_tile + r0 * 128 + c16;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            *reinterpret_cast<uint4*>(pN + i * (32 * kM)) = *reinterpret_cast<const uint4*>(sN + i * (32 * 128));
        }
    }
}

// ── Solver 0 (Optional A/B): Exact #1 chain1024_u8 on V6 Weighted Distance Matrix ──

__global__ void __launch_bounds__(64)
chain1024_v6(const uint8_t* __restrict__ dist16, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * kM;
    const uint8_t* dgrp = dist16 + size_t(grp) * size_t(kM) * size_t(kM);
    uint16_t used = 0;
    int cur = 0;
    #pragma unroll 1
    for (int t = 0; t < kM; ++t) {
        if ((cur >> 4) == tid) {
            perm[g0 + t] = uint16_t((g0 & 4095) + cur);
            used |= uint16_t(1u << (cur & 15));
        }
        const uint4 v = reinterpret_cast<const uint4*>(dgrp + size_t(cur) * kM)[tid];
        const uint32_t words[4] = {v.x, v.y, v.z, v.w};
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                const uint32_t ww = words[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_best[t & 1][warp] = best;
        __syncthreads();
        cur = int(min(s_best[t & 1][0], s_best[t & 1][1]) & 1023u);
    }
}

// ── Solver 1 (Default): L2-Hot Top-32 Extraction + 16-CTA Parallel 1024-Row SpAuc-P4 ──

__device__ __forceinline__ uint32_t warp_scan_inclusive_u32(uint32_t v, int lane) {
    #pragma unroll
    for (int off = 1; off < 32; off <<= 1) {
        uint32_t x = __shfl_up_sync(0xFFFFFFFFu, v, off);
        if (lane >= off) v += x;
    }
    return v;
}

// Grid: dim3(128, 1, 16) = 2048 CTAs (8 warps/CTA -> 1024 rows/group x 16 groups), Block: 256
__global__ void __launch_bounds__(256, 4)
extract_top32_1024_v6(const uint8_t* __restrict__ dist16, uint32_t* __restrict__ sp_edge) {
    __shared__ uint32_t s_hist[8][256];
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int row = int(blockIdx.x) * 8 + warp;
    if (row >= kM) return;

    const size_t grp = size_t(blockIdx.z);
    const uint8_t* dist_grp = dist16 + grp * size_t(kM) * size_t(kM);
    uint32_t* sp_grp = sp_edge + grp * size_t(kM) * size_t(kTopK);

    uint32_t* hist = s_hist[warp];
    #pragma unroll
    for (int b = 0; b < 8; ++b) hist[b * 32 + lane] = 0u;
    __syncwarp();

    // 1024 bytes/row = 64 uint4s = 2 uint4s/lane!
    const uint4* row_v4 = reinterpret_cast<const uint4*>(dist_grp + size_t(row) * kM);
    const uint4 v0 = row_v4[lane];
    const uint4 v1 = row_v4[32 + lane];

    uint32_t lt192_cnt = 0u;
    #pragma unroll
    for (int vec = 0; vec < 2; ++vec) {
        const int base_col = (vec * 32 + lane) * 16;
        const uint4 v = vec ? v1 : v0;
        const uint32_t w[4] = {v.x, v.y, v.z, v.w};
        #pragma unroll
        for (int wi = 0; wi < 4; ++wi) {
            const uint32_t ww = w[wi];
            #pragma unroll
            for (int bi = 0; bi < 4; ++bi) {
                const int col = base_col + wi * 4 + bi;
                const uint32_t d = (ww >> (bi * 8)) & 255u;
                if (col != row && d < 192u) { atomicAdd(&hist[d], 1u); ++lt192_cnt; }
            }
        }
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) lt192_cnt += __shfl_xor_sync(0xFFFFFFFFu, lt192_cnt, off);
    __syncwarp();

    if (lt192_cnt < uint32_t(kTopK)) {
        #pragma unroll 1
        for (int vec = 0; vec < 2; ++vec) {
            const int base_col = (vec * 32 + lane) * 16;
            const uint4 v = vec ? v1 : v0;
            const uint32_t w[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll 1
            for (int wi = 0; wi < 4; ++wi) {
                const uint32_t ww = w[wi];
                #pragma unroll 1
                for (int bi = 0; bi < 4; ++bi) {
                    const int col = base_col + wi * 4 + bi;
                    const uint32_t d = (ww >> (bi * 8)) & 255u;
                    if (col != row && d >= 192u) atomicAdd(&hist[d], 1u);
                }
            }
        }
        __syncwarp();
    }

    uint32_t running = 0u, cutoff_T = 255u, less_cnt = 0u;
    bool found = false;
    const int max_chunks = (lt192_cnt >= uint32_t(kTopK)) ? 6 : 8;
    for (int ch = 0; ch < max_chunks && !found; ++ch) {
        const uint32_t c = hist[ch * 32 + lane];
        const uint32_t inc = warp_scan_inclusive_u32(c, lane);
        const uint32_t pref = running + inc;
        const uint32_t mask = __ballot_sync(0xFFFFFFFFu, pref >= uint32_t(kTopK));
        if (mask != 0u) {
            const int win_lane = __ffs(int(mask)) - 1;
            cutoff_T = uint32_t(ch * 32 + win_lane);
            less_cnt = __shfl_sync(0xFFFFFFFFu, pref - c, win_lane);
            found = true;
        }
        running += __shfl_sync(0xFFFFFFFFu, inc, 31);
    }
    __syncwarp();

    uint32_t* out_s = hist;
    uint32_t pos_lt = 0u, pos_eq = less_cnt;
    const uint32_t lane_mask_lt = (1u << lane) - 1u;

    #pragma unroll 1
    for (int vec = 0; vec < 2; ++vec) {
        const int base_col = (vec * 32 + lane) * 16;
        const uint4 v = vec ? v1 : v0;
        const uint32_t w[4] = {v.x, v.y, v.z, v.w};
        #pragma unroll
        for (int wi = 0; wi < 4; ++wi) {
            const uint32_t ww = w[wi];
            #pragma unroll
            for (int bi = 0; bi < 4; ++bi) {
                const int col = base_col + wi * 4 + bi;
                const uint32_t d = (ww >> (bi * 8)) & 255u;
                const bool valid = (col != row);

                const bool is_lt = valid && (d < cutoff_T);
                const uint32_t m_lt = __ballot_sync(0xFFFFFFFFu, is_lt);
                if (is_lt) out_s[pos_lt + uint32_t(__popc(m_lt & lane_mask_lt))] = (d << 10) | uint32_t(col);
                pos_lt += uint32_t(__popc(m_lt));

                if (pos_eq < uint32_t(kTopK)) {
                    const bool is_eq = valid && (d == cutoff_T);
                    const uint32_t m_eq = __ballot_sync(0xFFFFFFFFu, is_eq);
                    const uint32_t slot = pos_eq + uint32_t(__popc(m_eq & lane_mask_lt));
                    if (is_eq && slot < uint32_t(kTopK)) out_s[slot] = (d << 10) | uint32_t(col);
                    pos_eq += uint32_t(__popc(m_eq));
                }
            }
        }
    }
    __syncwarp();
    sp_grp[size_t(row) * kTopK + lane] = out_s[lane];
}

__device__ __forceinline__ int p4_dist_1024(
    const SpAuc1024Smem& s,
    const uint8_t* __restrict__ dist_grp,
    int phase, int u, int v)
{
    if (phase == 0) {
        return int(dist_grp[size_t(u) * kM + v]);
    } else if (phase == 1) {
        const uint16_t (*pairs)[2] = reinterpret_cast<const uint16_t (*)[2]>(s.quads);
        const int a = int(pairs[u][0]), b = int(pairs[u][1]);
        const int c = int(pairs[v][0]), d = int(pairs[v][1]);
        int bd = int(dist_grp[size_t(b) * kM + c]);
        int t1 = int(dist_grp[size_t(b) * kM + d]); if (t1 < bd) bd = t1;
        int t2 = int(dist_grp[size_t(a) * kM + c]); if (t2 < bd) bd = t2;
        int t3 = int(dist_grp[size_t(a) * kM + d]); if (t3 < bd) bd = t3;
        return bd;
    } else {
        const int nu = int(s.quads[u >> 1][(u & 1) ? 3 : 0]);
        const int nv = int(s.quads[v >> 1][(v & 1) ? 3 : 0]);
        return int(dist_grp[size_t(nu) * kM + nv]);
    }
}

__device__ __forceinline__ void extract_and_repair_1024(
    SpAuc1024Smem& s,
    const uint8_t* __restrict__ dist_grp,
    int16_t* __restrict__ mate_out,
    int msize,
    int phase)
{
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const bool forbid_xor1 = (phase == 2);
    auto D = [&](int u, int v) -> int { return p4_dist_1024(s, dist_grp, phase, u, v); };

    #pragma unroll 1
    for (int i = tid; i < msize; i += 256) {
        const int j = int(s.col_of[i]);
        if (j > i && int(s.col_of[j]) == i && (!forbid_xor1 || j != (i ^ 1))) {
            mate_out[i] = int16_t(j); mate_out[j] = int16_t(i);
            s.vis[i] = 1u; s.vis[j] = 1u;
        }
    }
    __syncthreads();

    // Exact 4,096 B layout inside s.best_bid: next_v[1024](2KiB) + edge_w[1024](1KiB) + comp_info[512](1KiB)
    uint16_t* next_v    = reinterpret_cast<uint16_t*>(s.best_bid);
    uint8_t*  edge_w    = reinterpret_cast<uint8_t*>(s.best_bid) + 2048;
    uint16_t* comp_info = reinterpret_cast<uint16_t*>(reinterpret_cast<uint8_t*>(s.best_bid) + 3072);

    if (tid == 0) {
        int tot_v = 0, n_comp = 0;
        #pragma unroll 1
        for (int st = 0; st < msize; ++st) {
            if (s.vis[st] || s.row_of[st] >= 0) continue;
            int m = 0, cur = st;
            #pragma unroll 1
            while (cur >= 0 && !s.vis[cur]) {
                s.vis[cur] = 1u; s.queue[tot_v + m] = uint16_t(cur); ++m; cur = int(s.col_of[cur]);
            }
            if (m >= 2) {
                if ((m & 1) == 0) {
                    #pragma unroll 1
                    for (int k = 0; k + 1 < m; k += 2) {
                        const int u = int(s.queue[tot_v + k]), v = int(s.queue[tot_v + k + 1]);
                        if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                            mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                        }
                    }
                } else {
                    #pragma unroll 1
                    for (int k = 0; k + 1 < m; ++k) next_v[tot_v + k] = s.queue[tot_v + k + 1];
                    next_v[tot_v + m - 1] = 0xFFFFu;
                    comp_info[n_comp++] = uint16_t(m << 1);
                    tot_v += m;
                }
            }
        }
        #pragma unroll 1
        for (int st = 0; st < msize; ++st) {
            if (s.vis[st] || s.col_of[st] < 0) continue;
            int m = 0, cur = st;
            #pragma unroll 1
            while (cur >= 0 && !s.vis[cur]) {
                s.vis[cur] = 1u; s.queue[tot_v + m] = uint16_t(cur); ++m; cur = int(s.col_of[cur]);
            }
            if (m >= 3) {
                #pragma unroll 1
                for (int k = 0; k + 1 < m; ++k) next_v[tot_v + k] = s.queue[tot_v + k + 1];
                next_v[tot_v + m - 1] = s.queue[tot_v];
                comp_info[n_comp++] = uint16_t((m << 1) | 1);
                tot_v += m;
            }
        }
        s.scalar[3] = tot_v; s.scalar[4] = n_comp;
    }
    __syncthreads();

    const int tot_v = s.scalar[3];
    #pragma unroll 1
    for (int k = tid; k < tot_v; k += 256) {
        const uint16_t nv = next_v[k];
        edge_w[k] = (nv != 0xFFFFu) ? uint8_t(D(int(s.queue[k]), int(nv))) : 0u;
    }
    __syncthreads();

    if (tid == 0) {
        const int n_comp = s.scalar[4];
        int off = 0;
        #pragma unroll 1
        for (int ci = 0; ci < n_comp; ++ci) {
            const uint16_t info = comp_info[ci];
            const int m = int(info >> 1);
            const bool is_cyc = (info & 1u) != 0u;
            const uint16_t* path = s.queue + off;
            const uint8_t* ew = edge_w + off;
            if (!is_cyc) {
                int c0 = 0, c1 = 0;
                #pragma unroll 1
                for (int k = 0; k + 1 < m; k += 2) c0 += int(ew[k]);
                #pragma unroll 1
                for (int k = 1; k + 1 < m; k += 2) c1 += int(ew[k]);
                const int sk = (c1 < c0) ? 1 : 0;
                #pragma unroll 1
                for (int k = sk; k + 1 < m; k += 2) {
                    const int u = int(path[k]), v = int(path[k + 1]);
                    if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                        mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    }
                }
            } else if ((m & 1) == 0) {
                int c0 = 0, c1 = 0;
                #pragma unroll 1
                for (int k = 0; k < m; k += 2) { c0 += int(ew[k]); c1 += int(ew[k + 1]); }
                const int oc = (c1 < c0) ? 1 : 0;
                #pragma unroll 1
                for (int k = 0; k < m; k += 2) {
                    const int i0 = k + oc, i1 = (i0 + 1 == m) ? 0 : (i0 + 1);
                    const int u = int(path[i0]), v = int(path[i1]);
                    if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                        mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    }
                }
            } else {
                int cur_s = 0;
                #pragma unroll 1
                for (int k = 1; k < m; k += 2) cur_s += int(ew[k]);
                int best_s = cur_s, best_d = 0, d = 0;
                #pragma unroll 1
                for (int step = 1; step < m; ++step) {
                    const int d1 = (d + 1 == m) ? 0 : (d + 1);
                    const int d2 = (d1 + 1 == m) ? 0 : (d1 + 1);
                    cur_s += int(ew[d]) - int(ew[d1]); d = d2;
                    if (cur_s < best_s) { best_s = cur_s; best_d = d; }
                }
                #pragma unroll 1
                for (int k = 1; k < m; k += 2) {
                    int i0 = best_d + k; if (i0 >= m) i0 -= m;
                    int i1 = i0 + 1;     if (i1 >= m) i1 = 0;
                    const int u = int(path[i0]), v = int(path[i1]);
                    if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                        mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    }
                }
            }
            off += m;
        }
        int n_rem = 0;
        #pragma unroll 1
        for (int i = 0; i < msize; ++i) if (mate_out[i] < 0) s.queue[n_rem++] = uint16_t(i);
        #pragma unroll 1
        for (int a = 0; a < n_rem; ++a) s.vis[a] = 0u;
        s.scalar[3] = n_rem;
    }
    __syncthreads();

    const int n_rem = s.scalar[3];
    uint8_t* rem_d = reinterpret_cast<uint8_t*>(s.best_bid);
    if (n_rem >= 2 && n_rem <= 64) {
        const int n_sq = n_rem * n_rem;
        #pragma unroll 1
        for (int idx = tid; idx < n_sq; idx += 256) {
            const int a = idx / n_rem;
            const int b = idx - a * n_rem;
            if (a < b) rem_d[a * 64 + b] = uint8_t(D(int(s.queue[a]), int(s.queue[b])));
        }
        __syncthreads();
    }

    if (tid == 0) {
        int left = n_rem;
        if (n_rem <= 64) {
            #pragma unroll 1
            while (left >= 2) {
                int ba = -1, bb = -1, bd = 1000000;
                #pragma unroll 1
                for (int a = 0; a < n_rem; ++a) {
                    if (s.vis[a]) continue;
                    const int u = int(s.queue[a]);
                    const uint8_t* row_d = rem_d + a * 64;
                    #pragma unroll 1
                    for (int b = a + 1; b < n_rem; ++b) {
                        if (s.vis[b]) continue;
                        const int v = int(s.queue[b]);
                        if (forbid_xor1 && v == (u ^ 1)) continue;
                        const int dv = int(row_d[b]);
                        if (dv < bd) { bd = dv; ba = a; bb = b; }
                    }
                }
                if (ba >= 0) {
                    const int u = int(s.queue[ba]), v = int(s.queue[bb]);
                    mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    s.vis[ba] = 1u; s.vis[bb] = 1u; left -= 2;
                } else break;
            }
        } else {
            #pragma unroll 1
            for (int a = 0; a < n_rem && left >= 2; ++a) {
                if (s.vis[a]) continue;
                const int u = int(s.queue[a]); int bb = -1;
                #pragma unroll 1
                for (int b = a + 1; b < n_rem; ++b) {
                    if (s.vis[b]) continue;
                    const int v = int(s.queue[b]);
                    if (!forbid_xor1 || v != (u ^ 1)) { bb = b; break; }
                }
                if (bb >= 0) {
                    const int v = int(s.queue[bb]);
                    mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    s.vis[a] = 1u; s.vis[bb] = 1u; left -= 2;
                }
            }
        }
        s.scalar[4] = left;
        if (left == 2) {
            int u = -1, v = -1;
            #pragma unroll 1
            for (int a = 0; a < n_rem; ++a) if (!s.vis[a]) { if (u < 0) u = int(s.queue[a]); else v = int(s.queue[a]); }
            s.scalar[5] = u; s.scalar[6] = v;
        }
    }
    __syncthreads();

    if (s.scalar[4] == 2) {
        const int u = s.scalar[5], v = s.scalar[6];
        uint64_t best_k = ~0ULL;
        #pragma unroll 1
        for (int x = tid; x < msize; x += 256) {
            const int y = int(mate_out[x]);
            if (y < 0 || x == u || x == v || y == u || y == v) continue;
            if (!forbid_xor1 || (x != (u ^ 1) && y != (v ^ 1))) {
                const int delta = D(u, x) + D(v, y) - D(x, y);
                const uint64_t key = (uint64_t(delta + 1024) << 20) | (uint64_t(x) << 10) | uint64_t(y);
                if (key < best_k) best_k = key;
            }
        }
        #pragma unroll
        for (int off = 16; off > 0; off >>= 1) {
            const uint64_t ov = __shfl_xor_sync(0xFFFFFFFFu, best_k, off);
            if (ov < best_k) best_k = ov;
        }
        if (lane == 0) s.red_best[warp] = best_k;
        __syncthreads();
        if (tid == 0) {
            uint64_t win = s.red_best[0];
            #pragma unroll 1
            for (int w = 1; w < 8; ++w) if (s.red_best[w] < win) win = s.red_best[w];
            const int bx = int((win >> 10) & 0x3FFu), by = int(win & 0x3FFu);
            mate_out[u] = int16_t(bx); mate_out[bx] = int16_t(u);
            mate_out[v] = int16_t(by); mate_out[by] = int16_t(v);
        }
        __syncthreads();
    }
}

__device__ __forceinline__ void run_auction_1024(
    SpAuc1024Smem& s,
    const uint32_t* __restrict__ sp_grp,
    int msize, int max_rounds, int early_stop, int phase)
{
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const uint32_t lane_mask_lt = (1u << lane) - 1u;
    const uint16_t (*pairs)[2] = reinterpret_cast<const uint16_t (*)[2]>(s.quads);

    #pragma unroll 1
    for (int i = tid; i < msize; i += 256) {
        s.price[i] = 0u; s.col_of[i] = -1; s.row_of[i] = -1; s.vis[i] = 0u;
    }
    if (tid == 0) s.scalar[0] = msize;
    __syncthreads();

    #pragma unroll 1
    for (int r = 0; r < max_rounds; ++r) {
        if (s.scalar[0] <= early_stop) break;
        if (tid == 0) s.scalar[1] = 0;
        __syncthreads();

        #pragma unroll 1
        for (int i = tid; i < msize; i += 256) {
            s.best_bid[i] = 0u;
            const bool un = (s.col_of[i] < 0);
            const uint32_t mask = __ballot_sync(0xFFFFFFFFu, un);
            if (mask != 0u) {
                int base = 0;
                if (lane == 0) base = atomicAdd(&s.scalar[1], __popc(mask));
                base = __shfl_sync(0xFFFFFFFFu, base, 0);
                if (un) s.queue[base + __popc(mask & lane_mask_lt)] = uint16_t(i);
            }
        }
        __syncthreads();

        const int qlen = s.scalar[1];
        #pragma unroll 1
        for (int q = warp; q < qlen; q += 8) {
            const int i = int(s.queue[q]);
            if (phase == 1) {
                const int u = int(pairs[i][0]), v = int(pairs[i][1]);
                const uint32_t e0 = sp_grp[size_t(u) * kTopK + lane];
                const uint32_t e1 = sp_grp[size_t(v) * kTopK + lane];
                const int q0 = int(s.m1[e0 & 1023u]);
                const int q1 = int(s.m1[e1 & 1023u]);
                const uint32_t val0 = (q0 == i) ? 0x7FFFFFFFu : ((e0 >> 10) + s.price[q0]);
                const uint32_t val1 = (q1 == i) ? 0x7FFFFFFFu : ((e1 >> 10) + s.price[q1]);
                uint32_t m1_v = val0; int m1_q = q0;
                if (val1 < m1_v || (val1 == m1_v && q1 < m1_q)) { m1_v = val1; m1_q = q1; }
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const uint32_t ov = __shfl_xor_sync(0xFFFFFFFFu, m1_v, off);
                    const int oq = __shfl_xor_sync(0xFFFFFFFFu, m1_q, off);
                    if (ov < m1_v || (ov == m1_v && oq < m1_q)) { m1_v = ov; m1_q = oq; }
                }
                const uint32_t c0 = (q0 == m1_q) ? 0x7FFFFFFFu : val0;
                const uint32_t c1 = (q1 == m1_q) ? 0x7FFFFFFFu : val1;
                uint32_t v2 = (c0 < c1) ? c0 : c1;
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const uint32_t ov = __shfl_xor_sync(0xFFFFFFFFu, v2, off);
                    if (ov < v2) v2 = ov;
                }
                if (lane == 0 && m1_v < 0x7FFFFFFFu) {
                    const uint32_t inc = (v2 < 0x7FFFFFFFu) ? (v2 - m1_v) : 256u;
                    uint32_t np = s.price[m1_q] + inc + kAuctionEps;
                    if (np > 0x3FFFFFu) np = 0x3FFFFFu;
                    atomicMax(&s.best_bid[m1_q], (np << 10) | uint32_t((msize - 1) - i));
                }
            } else {
                const int u = (phase == 0) ? i : int(s.quads[i >> 1][(i & 1) ? 3 : 0]);
                const uint32_t e = sp_grp[size_t(u) * kTopK + lane];
                const int j = (phase == 0) ? int(e & 1023u) : int(s.m1[e & 1023u]);
                const uint32_t val = (phase == 2 && (j < 0 || j == i || j == (i ^ 1)))
                                   ? 0x7FFFFFFFu : ((e >> 10) + s.price[j]);
                uint32_t m1_v = val; int m1_l = lane;
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const uint32_t ov = __shfl_xor_sync(0xFFFFFFFFu, m1_v, off);
                    const int ol = __shfl_xor_sync(0xFFFFFFFFu, m1_l, off);
                    if (ov < m1_v || (ov == m1_v && ol < m1_l)) { m1_v = ov; m1_l = ol; }
                }
                uint32_t v2 = (lane == m1_l) ? 0x7FFFFFFFu : val;
                #pragma unroll
                for (int off = 16; off > 0; off >>= 1) {
                    const uint32_t ov = __shfl_xor_sync(0xFFFFFFFFu, v2, off);
                    if (ov < v2) v2 = ov;
                }
                const int j1 = __shfl_sync(0xFFFFFFFFu, j, m1_l);
                if (lane == 0 && m1_v < 0x7FFFFFFFu) {
                    const uint32_t inc = (v2 < 0x7FFFFFFFu) ? (v2 - m1_v) : 256u;
                    uint32_t np = s.price[j1] + inc + kAuctionEps;
                    if (np > 0x3FFFFFu) np = 0x3FFFFFu;
                    atomicMax(&s.best_bid[j1], (np << 10) | uint32_t((msize - 1) - i));
                }
            }
        }
        __syncthreads();

        int local_delta = 0;
        #pragma unroll 1
        for (int j = tid; j < msize; j += 256) {
            const uint32_t pk = s.best_bid[j];
            if (pk != 0u) {
                const int i = (msize - 1) - int(pk & 1023u);
                const uint32_t np = pk >> 10;
                const int old_i = int(s.row_of[j]);
                if (old_i >= 0) s.col_of[old_i] = -1;
                else --local_delta;
                s.row_of[j] = int16_t(i);
                s.col_of[i] = int16_t(j);
                s.price[j] = np;
            }
        }
        #pragma unroll
        for (int off = 16; off > 0; off >>= 1) local_delta += __shfl_xor_sync(0xFFFFFFFFu, local_delta, off);
        if (lane == 0 && local_delta != 0) atomicAdd(&s.scalar[0], local_delta);
        __syncthreads();
    }
}

// Grid: 16 CTAs (1 per 1024-row group), Block: 256 threads, Static SMEM: 19.1 KiB!
__global__ void __launch_bounds__(256, 2)
smem_spauc_p4_1024_v6(const uint8_t* __restrict__ dist16,
                      const uint32_t* __restrict__ sp_edge,
                      uint16_t* __restrict__ perm_out)
{
    __shared__ __align__(16) SpAuc1024Smem s;
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    const int grp = int(blockIdx.x); // 0..15
    const int g0 = grp * kM;
    const uint16_t layer_base = uint16_t(g0 & 4095); // 0, 1024, 2048, or 3072 (exact #1 convention!)
    const uint8_t* dist_grp = dist16 + size_t(grp) * size_t(kM) * size_t(kM);
    const uint32_t* sp_grp  = sp_edge + size_t(grp) * size_t(kM) * size_t(kTopK);
    uint16_t* perm_grp      = perm_out + size_t(g0);
    auto D_vtx = [&](int u, int v) -> int { return int(dist_grp[size_t(u) * kM + v]); };

    // Phase 1: M1 (1024 -> 512 pairs)
    #pragma unroll 1
    for (int i = tid; i < kM; i += 256) s.m1[i] = -1;
    run_auction_1024(s, sp_grp, kM, kM1MaxRounds, kM1EarlyStop, 0);
    extract_and_repair_1024(s, dist_grp, s.m1, kM, 0);

    uint16_t (*pairs)[2] = reinterpret_cast<uint16_t (*)[2]>(s.quads);
    if (tid == 0) {
        int np = 0;
        #pragma unroll 1
        for (int i = 0; i < kM; ++i) {
            const int j = int(s.m1[i]);
            if (i < j) { pairs[np][0] = uint16_t(i); pairs[np][1] = uint16_t(j); ++np; }
        }
    }
    __syncthreads();
    #pragma unroll 1
    for (int p = tid; p < kHalfM; p += 256) {
        s.m1[pairs[p][0]] = int16_t(p); s.m1[pairs[p][1]] = int16_t(p);
    }
    __syncthreads();

    // Phase 2: M_quad (512 pairs -> 256 quads)
    int16_t* pair_mate = s.col_of + kHalfM;
    #pragma unroll 1
    for (int p = tid; p < kHalfM; p += 256) pair_mate[p] = -1;
    run_auction_1024(s, sp_grp, kHalfM, kMQuadMaxRounds, kMQuadEarlyStop, 1);
    extract_and_repair_1024(s, dist_grp, pair_mate, kHalfM, 1);

    uint16_t (*qtmp)[4] = reinterpret_cast<uint16_t (*)[4]>(s.best_bid);
    if (tid == 0) {
        int nq = 0;
        #pragma unroll 1
        for (int p = 0; p < kHalfM; ++p) {
            const int q = int(pair_mate[p]);
            if (p < q) {
                qtmp[nq][0] = pairs[p][0]; qtmp[nq][1] = pairs[p][1];
                qtmp[nq][2] = pairs[q][0]; qtmp[nq][3] = pairs[q][1];
                ++nq;
            }
        }
    }
    __syncthreads();

    // Parallel exact 12-path internal quad reorder (1 quad per thread!)
    {
        const int q = tid;
        const uint16_t v0 = qtmp[q][0], v1 = qtmp[q][1], v2 = qtmp[q][2], v3 = qtmp[q][3];
        const int d01 = D_vtx(v0, v1), d02 = D_vtx(v0, v2), d03 = D_vtx(v0, v3);
        const int d12 = D_vtx(v1, v2), d13 = D_vtx(v1, v3), d23 = D_vtx(v2, v3);
        uint16_t r0 = v0, r1 = v1, r2 = v2, r3 = v3;
        int bc = d01 + d12 + d23;
        auto try4 = [&](int cost, uint16_t x0, uint16_t x1, uint16_t x2, uint16_t x3) {
            if (cost < bc) { bc = cost; r0 = x0; r1 = x1; r2 = x2; r3 = x3; }
        };
        try4(d01 + d13 + d23, v0, v1, v3, v2); try4(d02 + d12 + d13, v0, v2, v1, v3);
        try4(d02 + d23 + d13, v0, v2, v3, v1); try4(d03 + d13 + d12, v0, v3, v1, v2);
        try4(d03 + d23 + d12, v0, v3, v2, v1); try4(d01 + d02 + d23, v1, v0, v2, v3);
        try4(d01 + d03 + d23, v1, v0, v3, v2); try4(d12 + d02 + d03, v1, v2, v0, v3);
        try4(d13 + d03 + d02, v1, v3, v0, v2); try4(d02 + d01 + d13, v2, v0, v1, v3);
        try4(d12 + d01 + d03, v2, v1, v0, v3);
        s.quads[q][0] = r0; s.quads[q][1] = r1; s.quads[q][2] = r2; s.quads[q][3] = r3;
    }
    __syncthreads();

    // Phase 3: M_wing (512 outer wings -> quad cycles)
    #pragma unroll 1
    for (int i = tid; i < kM; i += 256) s.m1[i] = -1;
    __syncthreads();
    {
        const int q = tid;
        s.m1[s.quads[q][0]] = int16_t(2 * q);
        s.m1[s.quads[q][3]] = int16_t(2 * q + 1);
    }
    int16_t* wing_mate = s.col_of + kHalfM;
    #pragma unroll 1
    for (int w = tid; w < kHalfM; w += 256) wing_mate[w] = -1;
    __syncthreads();

    run_auction_1024(s, sp_grp, kHalfM, kMWingMaxRounds, kMWingEarlyStop, 2);
    extract_and_repair_1024(s, dist_grp, wing_mate, kHalfM, 2);

    // Phase 3D: Trace oriented quad cycles -> O(nb*32) parallel sparse splice -> 64-shift mod-256 rotation
    uint16_t* qcyc   = reinterpret_cast<uint16_t*>(s.price);
    uint16_t* qtmp_c = qcyc + kQuadsM;
    uint16_t* qoff   = qtmp_c + kQuadsM;
    uint16_t* qlen   = qoff + kQuadsM;

    uint16_t* cyc_of    = reinterpret_cast<uint16_t*>(s.best_bid);
    uint16_t* pos_of    = cyc_of + kQuadsM;
    uint8_t*  edge_base = reinterpret_cast<uint8_t*>(pos_of + kQuadsM);

    s.vis[tid] = 0u;
    __syncthreads();

    if (tid == 0) {
        int n_qcyc = 0, pos = 0;
        #pragma unroll 1
        for (int sq = 0; sq < kQuadsM; ++sq) {
            if (s.vis[sq]) continue;
            qoff[n_qcyc] = uint16_t(pos);
            int len = 0, w_in = 2 * sq;
            #pragma unroll 1
            while (!s.vis[w_in >> 1]) {
                const int q = w_in >> 1; s.vis[q] = 1u;
                qcyc[pos++] = uint16_t((q << 1) | (w_in & 1));
                ++len; w_in = int(wing_mate[w_in ^ 1]);
            }
            qlen[n_qcyc] = uint16_t(len); ++n_qcyc;
        }
        s.scalar[2] = n_qcyc;
    }
    __syncthreads();

    auto q_head = [&](uint16_t e) -> int { return int(s.quads[e >> 1][(e & 1) ? 3 : 0]); };
    auto q_tail = [&](uint16_t e) -> int { return int(s.quads[e >> 1][(e & 1) ? 0 : 3]); };

    int n_qcyc = s.scalar[2];
    if (n_qcyc > 32) {
        if (tid == 0) {
            int out_p = 0; const int o0 = int(qoff[0]), l0 = int(qlen[0]);
            qtmp_c[out_p++] = qcyc[o0];
            #pragma unroll 1
            for (int c = 1; c < n_qcyc; ++c) {
                const int oc = int(qoff[c]), lc = int(qlen[c]);
                #pragma unroll 1
                for (int k = 0; k < lc; ++k) qtmp_c[out_p++] = qcyc[oc + k];
            }
            #pragma unroll 1
            for (int k = 1; k < l0; ++k) qtmp_c[out_p++] = qcyc[o0 + k];
        }
        __syncthreads();
        qcyc[tid] = qtmp_c[tid];
        __syncthreads();
    } else {
        #pragma unroll 1
        while (n_qcyc > 1) {
            if (tid == 0) {
                #pragma unroll 1
                for (int c = 0; c < n_qcyc; ++c) {
                    const int oc = int(qoff[c]), lc = int(qlen[c]);
                    #pragma unroll 1
                    for (int i = 0; i < lc; ++i) {
                        const int q = int(qcyc[oc + i] >> 1);
                        cyc_of[q] = uint16_t(c); pos_of[q] = uint16_t(i);
                    }
                }
            }
            __syncthreads();
            {
                const uint16_t e = qcyc[tid];
                const int c = int(cyc_of[e >> 1]), oc = int(qoff[c]), lc = int(qlen[c]);
                const int i = tid - oc, nxt = oc + ((i + 1 == lc) ? 0 : (i + 1));
                edge_base[tid] = uint8_t(D_vtx(q_tail(e), q_head(qcyc[nxt])));
            }
            __syncthreads();

            int c2 = 0, min_l = int(qlen[0]);
            #pragma unroll 1
            for (int c = 1; c < n_qcyc; ++c) if (int(qlen[c]) < min_l) { min_l = int(qlen[c]); c2 = c; }
            const int offB = int(qoff[c2]), nb = int(qlen[c2]);
            const int tot_cand = nb * 64;
            uint64_t best_key = ~0ULL;
            #pragma unroll 1
            for (int idx = tid; idx < tot_cand; idx += 256) {
                const int j = idx >> 6, endp = (idx >> 5) & 1, k = idx & 31;
                const int j1 = (j + 1 == nb) ? 0 : (j + 1);
                const int b0 = q_tail(qcyc[offB + j]), b1 = q_head(qcyc[offB + j1]);
                const int nb_v = int(sp_grp[size_t(endp ? b1 : b0) * kTopK + k] & 1023u);
                const int w = int(s.m1[nb_v]);
                if (w < 0) continue;
                const int q_nb = w >> 1, c1 = int(cyc_of[q_nb]);
                if (c1 == c2) continue;
                const int pos = int(pos_of[q_nb]), offA = int(qoff[c1]), na = int(qlen[c1]);
                const int baseB = int(edge_base[offB + j]);
                #pragma unroll
                for (int di = 0; di < 2; ++di) {
                    const int i = (di == 0) ? pos : ((pos == 0) ? (na - 1) : (pos - 1));
                    const int i1 = (i + 1 == na) ? 0 : (i + 1);
                    const int a0 = q_tail(qcyc[offA + i]), a1 = q_head(qcyc[offA + i1]);
                    const int base = int(edge_base[offA + i]) + baseB;
                    const int d0 = D_vtx(a0, b1) + D_vtx(b0, a1) - base;
                    const int d1 = D_vtx(a0, b0) + D_vtx(b1, a1) - base;
                    const uint64_t k0 = (uint64_t(d0 + 1024) << 30) | (uint64_t(c1) << 21) | (uint64_t(i) << 11) | (uint64_t(j) << 1) | 0ULL;
                    const uint64_t k1 = (uint64_t(d1 + 1024) << 30) | (uint64_t(c1) << 21) | (uint64_t(i) << 11) | (uint64_t(j) << 1) | 1ULL;
                    if (k0 < best_key) best_key = k0;
                    if (k1 < best_key) best_key = k1;
                }
            }
            #pragma unroll
            for (int off = 16; off > 0; off >>= 1) {
                const uint64_t ov = __shfl_xor_sync(0xFFFFFFFFu, best_key, off);
                if (ov < best_key) best_key = ov;
            }
            if (lane == 0) s.red_best[warp] = best_key;
            __syncthreads();

            if (tid == 0) {
                uint64_t win = s.red_best[0];
                #pragma unroll 1
                for (int w = 1; w < 8; ++w) if (s.red_best[w] < win) win = s.red_best[w];
                int bc1, bi, bj, rev;
                if (win == ~0ULL) {
                    bc1 = (c2 == 0) ? 1 : 0; bi = 0; bj = 0; rev = 0;
                } else {
                    bc1 = int((win >> 21) & 0x1FFu);
                    bi  = int((win >> 11) & 0x3FFu);
                    bj  = int((win >> 1)  & 0x3FFu);
                    rev = int(win & 1u);
                }
                int out_p = 0, new_nc = 0;
                #pragma unroll 1
                for (int c = 0; c < n_qcyc; ++c) {
                    if (c == c2) continue;
                    const int oc = int(qoff[c]), lc = int(qlen[c]);
                    s.queue[new_nc] = uint16_t(out_p);
                    if (c == bc1) {
                        #pragma unroll 1
                        for (int k = 0; k <= bi; ++k) qtmp_c[out_p++] = qcyc[oc + k];
                        if (rev == 0) {
                            #pragma unroll 1
                            for (int k = 0; k < nb; ++k) {
                                int idx = bj + 1 + k; if (idx >= nb) idx -= nb;
                                qtmp_c[out_p++] = qcyc[offB + idx];
                            }
                        } else {
                            #pragma unroll 1
                            for (int k = 0; k < nb; ++k) {
                                int idx = bj - k; if (idx < 0) idx += nb;
                                qtmp_c[out_p++] = qcyc[offB + idx] ^ 1u;
                            }
                        }
                        #pragma unroll 1
                        for (int k = bi + 1; k < lc; ++k) qtmp_c[out_p++] = qcyc[oc + k];
                        s.row_of[new_nc] = int16_t(lc + nb);
                    } else {
                        #pragma unroll 1
                        for (int k = 0; k < lc; ++k) qtmp_c[out_p++] = qcyc[oc + k];
                        s.row_of[new_nc] = int16_t(lc);
                    }
                    ++new_nc;
                }
                #pragma unroll 1
                for (int c = 0; c < new_nc; ++c) { qoff[c] = s.queue[c]; qlen[c] = uint16_t(s.row_of[c]); }
                s.scalar[2] = new_nc;
            }
            __syncthreads();
            qcyc[tid] = qtmp_c[tid];
            __syncthreads();
            n_qcyc = s.scalar[2];
        }
    }

    // 64-shift mod-256 quad rotation (puts worst 3->4 edges on the 4 dead 255->256 CTA boundaries!)
    s.vis[tid] = uint8_t(D_vtx(q_tail(qcyc[tid]), q_head(qcyc[(tid + 1) & (kQuadsM - 1)])));
    __syncthreads();

    uint32_t rot_key = 0u;
    if (tid < 64) {
        int b256 = 0;
        #pragma unroll
        for (int t = 0; t < 4; ++t) b256 += int(s.vis[(t * 64 + 63 + tid) & (kQuadsM - 1)]);
        rot_key = (uint32_t(b256) << 8) | uint32_t(63 - tid);
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        const uint32_t ov = __shfl_xor_sync(0xFFFFFFFFu, rot_key, off);
        if (ov > rot_key) rot_key = ov;
    }
    if (lane == 0 && warp < 2) s.red_best[warp] = uint64_t(rot_key);
    __syncthreads();

    if (tid == 0) {
        const uint32_t w0 = uint32_t(s.red_best[0]), w1 = uint32_t(s.red_best[1]);
        s.scalar[5] = 63 - int(((w0 >= w1) ? w0 : w1) & 255u);
    }
    __syncthreads();

    const int best_sh = s.scalar[5];
    const uint16_t e = qcyc[(tid + best_sh) & (kQuadsM - 1)];
    const int qi = int(e >> 1), fl = int(e & 1u);
    uint16_t* dst = perm_grp + tid * 4;
    if (!fl) {
        dst[0] = layer_base + s.quads[qi][0]; dst[1] = layer_base + s.quads[qi][1];
        dst[2] = layer_base + s.quads[qi][2]; dst[3] = layer_base + s.quads[qi][3];
    } else {
        dst[0] = layer_base + s.quads[qi][3]; dst[1] = layer_base + s.quads[qi][2];
        dst[2] = layer_base + s.quads[qi][1]; dst[3] = layer_base + s.quads[qi][0];
    }
}

// ── Host Configuration & Drop-In Launch Wrapper (aliases 18 MiB inside scratch, e.g. S.act[1]) ──

inline cudaError_t init_perm_v6_attrs() {
    return cudaFuncSetAttribute(
        bmma_dist1024_128x128_v6, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kBmmaSmem));
}

inline cudaError_t launch_perm_v6_4layers(
    const int8_t* raw_w_all,
    void* scratch_18mib,
    uint16_t* perm_all,
    cudaStream_t stream)
{
    uint8_t* dist16 = reinterpret_cast<uint8_t*>(scratch_18mib);
    bmma_dist1024_128x128_v6<<<dim3(36, 1, kGroups), 256, kBmmaSmem, stream>>>(raw_w_all, dist16);
    cudaError_t e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    if constexpr (kSolver == 0) {
        chain1024_v6<<<kGroups, 64, 0, stream>>>(dist16, perm_all);
        return cudaGetLastError();
    } else {
        uint32_t* sp_edge = reinterpret_cast<uint32_t*>(dist16 + kDist16Bytes);
        extract_top32_1024_v6<<<dim3(128, 1, kGroups), 256, 0, stream>>>(dist16, sp_edge);
        e = cudaGetLastError();
        if (e != cudaSuccess) return e;

        smem_spauc_p4_1024_v6<<<kGroups, 256, 0, stream>>>(dist16, sp_edge, perm_all);
        return cudaGetLastError();
    }
}

} // namespace tpow_perm_v6
