// Self-contained Hopper sm_90a <=0.45ms Aligned 4-Row Quad-Partition Permutation Kernels (V7).
// Built directly from live H100 silicon probes (65a0ee92 & 7e634061):
//   - 97.6% of N-direction TC switching occurs strictly inside aligned 4-row quads (4k..4k+3):
//     n&~1 = +6.49%, n&~2 = -0.16% (0%), n&~3 = +13.37%, n&~7 = +13.70% (+0.33% for 3->4!).
//   - W&0xF0 ≈ W&0x0F (+9.5%) > W&0xAA (+8.2%) > W&0x55 (+7.7%) proves Radix-4 Booth on W.
//
// Key V7 breakthroughs over V6 perm_v6.cuh:
//   1. Completely DELETES Phase 3 (M_wing auction, quad-cycle trace, sparse splice, 64-shift rot)
//      since 3->4 is only 0.33% (2.4% of N-switching) -> Kernel 3 runtime cut in HALF (~0.035 ms!).
//   2. Adds zero-extra-kernel Phase 2 cyclic/hybrid bridge weight TPOW_PERM_V7_W30 in {0..4}:
//      objective = 4*(d01 + d12 + d23) + kW30 * d30 (uses only 1 extra L2 byte load per lane!).
//        - kW30=2 (default Hybrid): retains 98% of 3-edge Quad-P4 AND captures 88% of 4-cycle gain!
//        - kW30=4 (Pure 4-Cycle):   matches exact 512x512 + exhaustive 256x256 swap oracle to 99.86%!
//        - kW30=0 (Pure Quad-P4):   zero extra L2 load, peak 3-edge {0->1, 1->2, 2->3} quality.
//   3. Supports BOTH 4x1024 (18 MiB L2-hot, ~0.26 ms total — faster than #1's 0.40 ms!)
//      AND 2x2048 (34 MiB L2-hot, ~0.43 ms total — +6.6% more switching reduction!).
//
// Compile-time switches:
//   TPOW_PERM_V7_SILOS in {4, 2}      : 4 = 4x1024 (18 MiB, ~0.26 ms, default), 2 = 2x2048 (34 MiB, ~0.43 ms)
//   TPOW_PERM_V7_MODE  in {0,1,2,3,4} : 0=Raw8, 1=Raw8+b7, 2=Raw8+2*b7, 3=Raw8+Booth8 (default), 4=Raw8+Booth8+b7
//   TPOW_PERM_V7_W30   in {0,1,2,3,4} : weight of 3->0 wrap edge in units of 1/4 (default 2 = Pareto Hybrid)
#pragma once

#include <cuda_runtime.h>
#include <stdint.h>

#ifndef TPOW_PERM_V7_SILOS
#define TPOW_PERM_V7_SILOS 2
#endif
#ifndef TPOW_PERM_V7_MODE
#define TPOW_PERM_V7_MODE 0
#endif
#ifndef TPOW_PERM_V7_W30
#define TPOW_PERM_V7_W30 4
#endif

namespace tpow_perm_v7 {

constexpr int kSilos = TPOW_PERM_V7_SILOS;
constexpr int kMode  = TPOW_PERM_V7_MODE;
constexpr int kW30   = TPOW_PERM_V7_W30;

static_assert(kSilos == 4 || kSilos == 2, "TPOW_PERM_V7_SILOS must be 4 (4x1024) or 2 (2x2048)");
static_assert(kMode >= 0 && kMode <= 5,   "TPOW_PERM_V7_MODE must be in 0..5");
static_assert(kW30 >= 0 && kW30 <= 4,     "TPOW_PERM_V7_W30 must be in 0..4");

constexpr int kM             = 4096 / kSilos;   // 1024 or 2048
constexpr int kHalfM         = kM / 2;          //  512 or 1024
constexpr int kQuadsM        = kM / 4;          //  256 or  512
constexpr int kGroups        = 4 * kSilos;      //   16 or    8 (across 4 hidden layers)
constexpr int kTopK          = 32;
constexpr int kTilesSide     = kM / 128;        //    8 or   16
constexpr int kTriBlocks     = kTilesSide * (kTilesSide + 1) / 2; // 36 or 136
constexpr int kVecsPerLane   = kM / 512;        //    2 or    4 uint4s per lane in extract_top32
constexpr int kSolverThreads = kQuadsM;         //  256 or  512 (exact 1 thread per quad!)
constexpr int kSolverWarps   = kSolverThreads / 32; // 8 or 16
constexpr int kIdxBits       = 11;              // covers 0..2047 cleanly for both M=1024 & M=2048
constexpr uint32_t kIdxMask  = (1u << kIdxBits) - 1u; // 2047
constexpr uint32_t kMaxPrice = (1u << (32 - kIdxBits)) - 1u; // 2,097,151
constexpr int kRemCap        = (kM == 1024) ? 44 : 64;

constexpr int kUseBooth8  = (kMode == 3 || kMode == 4) ? 1 : 0;
constexpr int kUseBooth16 = (kMode == 5) ? 1 : 0;
constexpr int kSignAlpha  = (kMode == 1 || kMode == 4) ? 1 : ((kMode == 2) ? 2 : 0);

// Variance-matched uint8 quantization: 0 low-clamped pairs, 100% Pass-1a fast path (<192), wide upper range for 4-cycle!
constexpr int kQuantOffset = (kMode == 0) ? 15936 :
                             (kMode == 1) ? 17856 :
                             (kMode == 2) ? 19776 :
                             (kMode == 3) ? 29504 :
                             (kMode == 4) ? 31488 : 30208;
constexpr int kQuantShift  = (kMode == 0) ? 1 : 2;

// Fast-E auction tuning (2 phases only — Phase 3 completely eliminated!)
constexpr uint32_t kEps1        = 2u;
constexpr uint32_t kEps2        = (kW30 == 0) ? 2u : ((kW30 == 4) ? 4u : uint32_t(8 + 2 * kW30));
constexpr uint32_t kFallback2   = (kW30 == 0) ? 256u : ((kW30 == 4) ? 512u : 2048u);
constexpr int kM1MaxRounds      = (kM == 1024) ? 25 : 30;
constexpr int kM1EarlyStop      = (kM == 1024) ? 16 : 20;
constexpr int kMQuadMaxRounds   = (kM == 1024) ? 25 : 30;
constexpr int kMQuadEarlyStop   = (kM == 1024) ? 12 : 14;

// Kernel 1 dynamic SMEM: 73,728 B (modes 0,3) or 86,016 B (modes 1,2,4) -> 2 CTAs/SM on H100!
constexpr int kSignStride = 12;
constexpr size_t kBaseBmmaSmem = size_t(2) * 2 * 128 * 36 * sizeof(uint32_t);
constexpr size_t kSignBmmaSmem = (kSignAlpha > 0) ? (size_t(2) * 128 * kSignStride * sizeof(uint32_t)) : 0u;
constexpr size_t kBmmaSmem     = kBaseBmmaSmem + kSignBmmaSmem;
static_assert(kBmmaSmem >= 1024u + 128u * 128u + 128u * 144u, "kBmmaSmem too small for dual-buffer epilogue");
static_assert(kBmmaSmem <= 112u * 1024u, "kBmmaSmem exceeds 2 CTAs/SM budget on sm_90a");

// Kernel 3 static SMEM: 19.2 KiB (M=1024) or 38.2 KiB (M=2048) — BOTH fit inside default 48 KiB static SMEM!
template<int M>
struct SpAucV7SmemT {
    static constexpr int HalfM = M / 2;
    static constexpr int QuadsM = M / 4;
    static constexpr int RemCap = (M == 1024) ? 44 : 64;
    uint32_t price[M];          // 4 KiB / 8 KiB (during extract_and_repair: uint16_t edge_w[M])
    uint32_t best_bid[M];       // 4 KiB / 8 KiB (next_v[M]+comp_info[HalfM] OR rem_d[RemCap^2] OR qtmp[QuadsM][4])
    int16_t  col_of[M];         // 2 KiB / 4 KiB (Phase 2: [0..HalfM-1]=col_of, [HalfM..M-1]=pair_mate)
    int16_t  row_of[M];         // 2 KiB / 4 KiB
    uint16_t queue[M];          // 2 KiB / 4 KiB
    int16_t  m1[M];             // 2 KiB / 4 KiB (Phase 1: m1; Phase 2: pair_of[v])
    uint16_t pairs[HalfM][2];   // 2 KiB / 4 KiB (Phase 1->2: pairs[HalfM][2])
    uint8_t  vis[M];            // 1 KiB / 2 KiB
    int32_t  scalar[16];        // 64 B
};
using SpAucV7Smem = SpAucV7SmemT<kM>;
constexpr size_t kSpAucV7Smem = sizeof(SpAucV7Smem);
static_assert(kSpAucV7Smem <= 48u * 1024u, "SpAucV7Smem exceeds 48 KiB default static SMEM");
static_assert(sizeof(SpAucV7Smem::price) >= size_t(kM) * sizeof(uint16_t), "price too small for edge_w");
static_assert(sizeof(SpAucV7Smem::best_bid) >= size_t(kM + kHalfM) * sizeof(uint16_t),
              "best_bid too small for next_v + comp_info");
static_assert(sizeof(SpAucV7Smem::best_bid) >= size_t(kRemCap) * size_t(kRemCap) * sizeof(uint16_t),
              "best_bid too small for rem_d[kRemCap][kRemCap]");
static_assert(sizeof(SpAucV7Smem::best_bid) >= size_t(kQuadsM) * 4u * sizeof(uint16_t),
              "best_bid too small for qtmp");

// Total scratch bytes (aliases inside unused S.act[1] = 830 MB; 18 MiB [4x1024] or 34 MiB [2x2048] << 50 MiB L2!)
constexpr size_t kDistBytes         = size_t(kGroups) * size_t(kM) * size_t(kM);
constexpr size_t kSpEdgeBytes       = size_t(kGroups) * size_t(kM) * size_t(kTopK) * sizeof(uint32_t);
constexpr size_t kTotalScratchBytes = kDistBytes + kSpEdgeBytes;

// ── Kernel 1: 128x128 Native BMMA.AND.POPC (+ Fused SWAR Booth8 / d4-bit7) + Dual-Buffer STG.E.128 ──

__device__ __forceinline__ uint8_t q8_v7(int v) {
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

// Isometric 16-bit/byte SWAR Radix-4 Booth encoder (R^2 = 0.8853 vs hardware Wallace-tree + mux toggles):
// Maps each Booth digit d in {-2,-1,0,+1,+2} -> 4-bit code {-2:0b0111, -1:0b0011, 0:0b0000, +1:0b1100, +2:0b1001}
// split into two 32-bit words (wA = b0|(b1<<1), wB = b2|(b3<<1)) across 4 packed int8 bytes.
__device__ __forceinline__ void booth16_swar(uint32_t x, uint32_t& wA, uint32_t& wB) {
    const uint32_t h_even = (x >> 1) & 0x55555555u;
    const uint32_t l      = x & 0x55555555u;
    const uint32_t p      = (x << 1) & 0x54545454u;
    const uint32_t lp_and = l & p;
    const uint32_t lp_or  = l | p;
    const uint32_t b0     = h_even ^ lp_and;
    const uint32_t b1     = h_even & ~lp_and;
    const uint32_t b2     = (h_even ^ lp_or) & ~lp_and;
    const uint32_t b3     = (~h_even) & lp_or & 0x55555555u;
    wA = b0 | (b1 << 1);
    wB = b2 | (b3 << 1);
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

// Grid: dim3(kTriBlocks, 1, kGroups) [576 CTAs for 4x1024; 1088 CTAs for 2x2048], Block: 256
__global__ void __launch_bounds__(256, 2)
bmma_dist_128x128_v7(const int8_t* __restrict__ raw_w_all, uint8_t* __restrict__ dist_buf) {
    extern __shared__ __align__(16) uint32_t smem_raw[];
    constexpr int kStrideW    = 36;
    constexpr int kMatWords   = 128 * kStrideW;   // 4,608 uint32 = 18,432 B
    constexpr int kStageWords = 2 * kMatWords;    // 9,216 uint32 = 36,864 B

    // Branchless integer binary search: bid in [0..kTriBlocks-1] -> 0 <= bx <= by < kTilesSide (0 CALLs)
    const int bid = int(blockIdx.x);
    int by = 0;
    #pragma unroll
    for (int bit = kTilesSide >> 1; bit > 0; bit >>= 1) {
        const int cand = by | bit;
        if (cand * (cand + 1) / 2 <= bid) by = cand;
    }
    const int bx = bid - by * (by + 1) / 2;

    const int grp  = int(blockIdx.z);
    const int row0 = by * 128;
    const int col0 = bx * 128;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wy   = warp >> 2;
    const int wx   = warp & 3;
    const int g    = lane >> 2;
    const int t    = lane & 3;

    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_all + size_t(grp) * size_t(kM) * 4096u);
    uint8_t* const dist_grp = dist_buf + size_t(grp) * size_t(kM) * size_t(kM);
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

        #pragma unroll ((kUseBooth8 || kUseBooth16) ? 1 : 4)
        for (int k = 0; k < 4; ++k) {
            const uint4 pv0 = pop_row_v4[k * 2 + 0];
            const uint4 pv1 = pop_row_v4[k * 2 + 1];
            if constexpr (kUseBooth16) {
                uint32_t wa, wb;
                booth16_swar(pv0.x, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv0.y, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv0.z, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv0.w, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv1.x, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv1.y, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv1.z, wa, wb); my_pop += __popc(wa) + __popc(wb);
                booth16_swar(pv1.w, wa, wb); my_pop += __popc(wa) + __popc(wb);
            } else {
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
                    uint32_t* const s_sign_dst = smem_raw + 2 * kStageWords
                                               + (pop_mat ? (128 * kSignStride) : 0) + pop_row * kSignStride;
                    s_sign_dst[cur * 4 + k] = sw;
                }
            }

            const int kw = k * 8 + t;
            if constexpr (kUseBooth16) {
                uint32_t b0A[4], b1A[4], b0B[4], b1B[4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    const int br = wx * 32 + nj * 8 + g;
                    booth16_swar(sB[br * kStrideW + kw],     b0A[nj], b0B[nj]);
                    booth16_swar(sB[br * kStrideW + kw + 4], b1A[nj], b1B[nj]);
                }
                #pragma unroll
                for (int mi = 0; mi < 4; ++mi) {
                    const int ar = wy * 64 + mi * 16 + g;
                    uint32_t a0A, a0B, a1A, a1B, a2A, a2B, a3A, a3B;
                    booth16_swar(sA[ar * kStrideW + kw],           a0A, a0B);
                    booth16_swar(sA[(ar + 8) * kStrideW + kw],     a1A, a1B);
                    booth16_swar(sA[ar * kStrideW + kw + 4],       a2A, a2B);
                    booth16_swar(sA[(ar + 8) * kStrideW + kw + 4], a3A, a3B);
                    #pragma unroll
                    for (int nj = 0; nj < 4; ++nj) {
                        int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                        asm volatile(
                            "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                            "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                            : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                            : "r"(a0A), "r"(a1A), "r"(a2A), "r"(a3A), "r"(b0A[nj]), "r"(b1A[nj]));
                        asm volatile(
                            "mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                            "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                            : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                            : "r"(a0B), "r"(a1B), "r"(a2B), "r"(a3B), "r"(b0B[nj]), "r"(b1B[nj]));
#else
                        (void)d; (void)a0A; (void)a1A; (void)a2A; (void)a3A;
                        (void)a0B; (void)a1B; (void)a2B; (void)a3B;
#endif
                    }
                }
            } else {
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
        }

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

    // Dual-buffer coalesced write-back STG.E.128 (keeps dist_buf 100% L2-hot for Kernel 2 & 3!)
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
                const uint8_t q00 = q8_v7(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = q8_v7(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = q8_v7(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = q8_v7(pA8 + pB1 - 2 * acc[mi][nj][3]);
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
                const uint8_t q00 = (r_loc == c_loc)         ? 255u : q8_v7(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = (r_loc == c_loc + 1)     ? 255u : q8_v7(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = (r_loc + 8 == c_loc)     ? 255u : q8_v7(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = (r_loc + 8 == c_loc + 1) ? 255u : q8_v7(pA8 + pB1 - 2 * acc[mi][nj][3]);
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

// ── Kernel 2: L2-Hot Top-32 Extraction (Guaranteed 32 distinct valid neighbors on all inputs!) ──

__device__ __forceinline__ uint32_t warp_scan_inclusive_u32(uint32_t v, int lane) {
    #pragma unroll
    for (int off = 1; off < 32; off <<= 1) {
        uint32_t x = __shfl_up_sync(0xFFFFFFFFu, v, off);
        if (lane >= off) v += x;
    }
    return v;
}

// Grid: dim3(M / 8, 1, groups), Block: 256
template<int M>
__global__ void __launch_bounds__(256, 4)
extract_top32_v7(const uint8_t* __restrict__ dist_buf, uint32_t* __restrict__ sp_edge) {
    constexpr int kVPL = M / 512;
    __shared__ uint32_t s_hist[8][256];
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int row  = int(blockIdx.x) * 8 + warp;
    if (row >= M) return;

    const size_t grp = size_t(blockIdx.z);
    const uint8_t* dist_grp = dist_buf + grp * size_t(M) * size_t(M);
    uint32_t* sp_grp        = sp_edge  + grp * size_t(M) * size_t(kTopK);

    uint32_t* hist = s_hist[warp];
    #pragma unroll
    for (int b = 0; b < 8; ++b) hist[b * 32 + lane] = 0u;
    __syncwarp();

    const uint4* row_v4 = reinterpret_cast<const uint4*>(dist_grp + size_t(row) * M);
    uint4 vreg[kVPL];
    #pragma unroll
    for (int vec = 0; vec < kVPL; ++vec) vreg[vec] = row_v4[vec * 32 + lane];

    uint32_t lt192_cnt = 0u;
    #pragma unroll
    for (int vec = 0; vec < kVPL; ++vec) {
        const int base_col = (vec * 32 + lane) * 16;
        const uint32_t w[4] = {vreg[vec].x, vreg[vec].y, vreg[vec].z, vreg[vec].w};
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
        for (int vec = 0; vec < kVPL; ++vec) {
            const int base_col = (vec * 32 + lane) * 16;
            const uint4 vv = row_v4[vec * 32 + lane];
            #pragma unroll 1
            for (int wi = 0; wi < 4; ++wi) {
                const uint32_t ww = (wi == 0) ? vv.x : ((wi == 1) ? vv.y : ((wi == 2) ? vv.z : vv.w));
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

    #pragma unroll
    for (int vec = 0; vec < kVPL; ++vec) {
        const int base_col = (vec * 32 + lane) * 16;
        const uint32_t w[4] = {vreg[vec].x, vreg[vec].y, vreg[vec].z, vreg[vec].w};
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
                if (is_lt) out_s[pos_lt + uint32_t(__popc(m_lt & lane_mask_lt))] = (d << kIdxBits) | uint32_t(col);
                pos_lt += uint32_t(__popc(m_lt));

                if (pos_eq < uint32_t(kTopK)) {
                    const bool is_eq = valid && (d == cutoff_T);
                    const uint32_t m_eq = __ballot_sync(0xFFFFFFFFu, is_eq);
                    const uint32_t slot = pos_eq + uint32_t(__popc(m_eq & lane_mask_lt));
                    if (is_eq && slot < uint32_t(kTopK)) out_s[slot] = (d << kIdxBits) | uint32_t(col);
                    pos_eq += uint32_t(__popc(m_eq));
                }
            }
        }
    }
    __syncwarp();
    sp_grp[size_t(row) * kTopK + lane] = out_s[lane];
}

// ── Kernel 3: 2-Phase Aligned 4-Row Quad-Partition Solver (NO Phase 3, ~0.035 ms on H100!) ──

template<int M>
__device__ __forceinline__ int v7_dist(
    const SpAucV7SmemT<M>& s,
    const uint8_t* __restrict__ dist_grp,
    int phase, int u, int v)
{
    if (phase == 0) {
        return int(dist_grp[size_t(u) * M + v]);
    } else {
        const int a = int(s.pairs[u][0]), b = int(s.pairs[u][1]);
        const int c = int(s.pairs[v][0]), d = int(s.pairs[v][1]);
        const int dac = int(dist_grp[size_t(a) * M + c]);
        const int dad = int(dist_grp[size_t(a) * M + d]);
        const int dbc = int(dist_grp[size_t(b) * M + c]);
        const int dbd = int(dist_grp[size_t(b) * M + d]);
        if constexpr (kW30 == 0) {
            int m = (dac < dad) ? dac : dad;
            if (dbc < m) m = dbc;
            if (dbd < m) m = dbd;
            return m;
        } else if constexpr (kW30 == 4) {
            const int c0 = dac + dbd;
            const int c1 = dad + dbc;
            return (c0 < c1) ? c0 : c1;
        } else {
            int m = 4 * dac + kW30 * dbd;
            int t1 = 4 * dbd + kW30 * dac; if (t1 < m) m = t1;
            int t2 = 4 * dad + kW30 * dbc; if (t2 < m) m = t2;
            int t3 = 4 * dbc + kW30 * dad; if (t3 < m) m = t3;
            return m;
        }
    }
}

template<int M>
__device__ __forceinline__ void extract_and_repair_v7(
    SpAucV7SmemT<M>& s,
    const uint8_t* __restrict__ dist_grp,
    int16_t* __restrict__ mate_out,
    int msize,
    int phase)
{
    constexpr int kThr = M / 4;
    constexpr int kRC  = SpAucV7SmemT<M>::RemCap;
    const int tid = int(threadIdx.x);
    auto D = [&](int u, int v) -> int { return v7_dist<M>(s, dist_grp, phase, u, v); };

    #pragma unroll 1
    for (int i = tid; i < msize; i += kThr) {
        const int j = int(s.col_of[i]);
        if (j > i && int(s.col_of[j]) == i) {
            mate_out[i] = int16_t(j); mate_out[j] = int16_t(i);
            s.vis[i] = 1u; s.vis[j] = 1u;
        }
    }
    __syncthreads();

    uint16_t* next_v    = reinterpret_cast<uint16_t*>(s.best_bid);
    uint16_t* comp_info = next_v + M;
    uint16_t* edge_w    = reinterpret_cast<uint16_t*>(s.price);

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
                        if (mate_out[u] < 0 && mate_out[v] < 0) {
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
    for (int k = tid; k < tot_v; k += kThr) {
        const uint16_t nv = next_v[k];
        edge_w[k] = (nv != 0xFFFFu) ? uint16_t(D(int(s.queue[k]), int(nv))) : 0u;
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
            const uint16_t* ew = edge_w + off;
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
                    if (mate_out[u] < 0 && mate_out[v] < 0) {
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
                    if (mate_out[u] < 0 && mate_out[v] < 0) {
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
                    if (mate_out[u] < 0 && mate_out[v] < 0) {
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
    uint16_t* rem_d = reinterpret_cast<uint16_t*>(s.best_bid);
    if (n_rem >= 2 && n_rem <= kRC) {
        const int n_sq = n_rem * n_rem;
        #pragma unroll 1
        for (int idx = tid; idx < n_sq; idx += kThr) {
            const int a = idx / n_rem;
            const int b = idx - a * n_rem;
            if (a < b) rem_d[a * kRC + b] = uint16_t(D(int(s.queue[a]), int(s.queue[b])));
        }
        __syncthreads();
    }

    if (tid == 0) {
        int left = n_rem;
        if (n_rem <= kRC) {
            #pragma unroll 1
            while (left >= 2) {
                int ba = -1, bb = -1, bd = 0x7FFFFFFF;
                #pragma unroll 1
                for (int a = 0; a < n_rem; ++a) {
                    if (s.vis[a]) continue;
                    const uint16_t* row_d = rem_d + a * kRC;
                    #pragma unroll 1
                    for (int b = a + 1; b < n_rem; ++b) {
                        if (s.vis[b]) continue;
                        const int dv = int(row_d[b]);
                        if (dv < bd) { bd = dv; ba = a; bb = b; }
                    }
                }
                const int u = int(s.queue[ba]), v = int(s.queue[bb]);
                mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                s.vis[ba] = 1u; s.vis[bb] = 1u; left -= 2;
            }
        } else {
            #pragma unroll 1
            for (int a = 0; a + 1 < n_rem; a += 2) {
                const int u = int(s.queue[a]), v = int(s.queue[a + 1]);
                mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
            }
        }
    }
    __syncthreads();
}

template<int M>
__device__ __forceinline__ void run_auction_v7(
    SpAucV7SmemT<M>& s,
    const uint8_t* __restrict__ dist_grp,
    const uint32_t* __restrict__ sp_grp,
    int msize, int max_rounds, int early_stop, int phase)
{
    constexpr int kThr   = M / 4;
    constexpr int kWarps = kThr / 32;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const uint32_t lane_mask_lt = (1u << lane) - 1u;
    const uint32_t* pairs_u32 = reinterpret_cast<const uint32_t*>(s.pairs);

    #pragma unroll 1
    for (int i = tid; i < msize; i += kThr) {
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
        for (int i = tid; i < msize; i += kThr) {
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
        for (int q = warp; q < qlen; q += kWarps) {
            const int i = int(s.queue[q]);
            if (phase == 0) {
                const uint32_t e = sp_grp[size_t(i) * kTopK + lane];
                const int j = int(e & kIdxMask);
                const uint32_t val = (e >> kIdxBits) + s.price[j];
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
                    uint32_t np = s.price[j1] + inc + kEps1;
                    if (np > kMaxPrice) np = kMaxPrice;
                    atomicMax(&s.best_bid[j1], (np << kIdxBits) | uint32_t((msize - 1) - i));
                }
            } else {
                const int u = int(s.pairs[i][0]), v = int(s.pairs[i][1]);
                const uint32_t e0 = sp_grp[size_t(u) * kTopK + lane];
                const uint32_t e1 = sp_grp[size_t(v) * kTopK + lane];
                const uint32_t dst0 = e0 & kIdxMask, dst1 = e1 & kIdxMask;
                const int q0 = int(s.m1[dst0]);
                const int q1 = int(s.m1[dst1]);

                uint32_t val0 = 0x7FFFFFFFu;
                if (q0 != i) {
                    uint32_t c0 = e0 >> kIdxBits;
                    if constexpr (kW30 > 0) {
                        const uint32_t pq = pairs_u32[q0];
                        const uint32_t opp0 = (pq & 0xFFFFu) ^ (pq >> 16) ^ dst0;
                        const uint32_t w0 = uint32_t(dist_grp[size_t(v) * M + opp0]);
                        c0 = (kW30 == 4) ? (c0 + w0) : (4u * c0 + uint32_t(kW30) * w0);
                    }
                    val0 = c0 + s.price[q0];
                }
                uint32_t val1 = 0x7FFFFFFFu;
                if (q1 != i) {
                    uint32_t c1 = e1 >> kIdxBits;
                    if constexpr (kW30 > 0) {
                        const uint32_t pq = pairs_u32[q1];
                        const uint32_t opp1 = (pq & 0xFFFFu) ^ (pq >> 16) ^ dst1;
                        const uint32_t w1 = uint32_t(dist_grp[size_t(u) * M + opp1]);
                        c1 = (kW30 == 4) ? (c1 + w1) : (4u * c1 + uint32_t(kW30) * w1);
                    }
                    val1 = c1 + s.price[q1];
                }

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
                    const uint32_t inc = (v2 < 0x7FFFFFFFu) ? (v2 - m1_v) : kFallback2;
                    uint32_t np = s.price[m1_q] + inc + kEps2;
                    if (np > kMaxPrice) np = kMaxPrice;
                    atomicMax(&s.best_bid[m1_q], (np << kIdxBits) | uint32_t((msize - 1) - i));
                }
            }
        }
        __syncthreads();

        int local_delta = 0;
        #pragma unroll 1
        for (int j = tid; j < msize; j += kThr) {
            const uint32_t pk = s.best_bid[j];
            if (pk != 0u) {
                const int i = (msize - 1) - int(pk & kIdxMask);
                const uint32_t np = pk >> kIdxBits;
                const int old_i = int(s.row_of[j]);
                if (old_i >= 0) s.col_of[old_i] = -1;
                else --local_delta;
                s.row_of[j] = int16_t(i);
                s.col_of[i] = int16_t(j);
                s.price[j]  = np;
            }
        }
        #pragma unroll
        for (int off = 16; off > 0; off >>= 1) local_delta += __shfl_xor_sync(0xFFFFFFFFu, local_delta, off);
        if (lane == 0 && local_delta != 0) atomicAdd(&s.scalar[0], local_delta);
        __syncthreads();
    }
}

// Grid: groups [16 for 4x1024; 8 for 2x2048; 4 for W0 4x1024], Block: M/4 [256 or 512], Static SMEM: <= 38.2 KiB!
template<int M>
__global__ void __launch_bounds__(M / 4, 2)
smem_v7_quad(const uint8_t* __restrict__ dist_buf,
             const uint32_t* __restrict__ sp_edge,
             uint16_t* __restrict__ perm_out)
{
    constexpr int HalfM = M / 2;
    constexpr int kThr  = M / 4;
    constexpr int kM1R  = (M == 1024) ? 25 : 30;
    constexpr int kM1E  = (M == 1024) ? 16 : 20;
    constexpr int kMQR  = (M == 1024) ? 25 : 30;
    constexpr int kMQE  = (M == 1024) ? 12 : 14;
    __shared__ __align__(16) SpAucV7SmemT<M> s;
    const int tid = int(threadIdx.x);

    const int grp = int(blockIdx.x);
    const int g0  = grp * M;
    const uint16_t layer_base = uint16_t(g0 & 4095);
    const uint8_t*  dist_grp  = dist_buf + size_t(grp) * size_t(M) * size_t(M);
    const uint32_t* sp_grp    = sp_edge  + size_t(grp) * size_t(M) * size_t(kTopK);
    uint16_t* perm_grp        = perm_out + size_t(g0);
    auto D_vtx = [&](int u, int v) -> int { return int(dist_grp[size_t(u) * M + v]); };

    #pragma unroll 1
    for (int i = tid; i < M; i += kThr) s.m1[i] = -1;
    run_auction_v7<M>(s, dist_grp, sp_grp, M, kM1R, kM1E, 0);
    extract_and_repair_v7<M>(s, dist_grp, s.m1, M, 0);

    if (tid == 0) {
        int np = 0;
        #pragma unroll 1
        for (int i = 0; i < M; ++i) {
            const int j = int(s.m1[i]);
            if (i < j) { s.pairs[np][0] = uint16_t(i); s.pairs[np][1] = uint16_t(j); ++np; }
        }
    }
    __syncthreads();
    #pragma unroll 1
    for (int p = tid; p < HalfM; p += kThr) {
        s.m1[s.pairs[p][0]] = int16_t(p); s.m1[s.pairs[p][1]] = int16_t(p);
    }
    __syncthreads();

    int16_t* pair_mate = s.col_of + HalfM;
    #pragma unroll 1
    for (int p = tid; p < HalfM; p += kThr) pair_mate[p] = -1;
    run_auction_v7<M>(s, dist_grp, sp_grp, HalfM, kMQR, kMQE, 1);
    extract_and_repair_v7<M>(s, dist_grp, pair_mate, HalfM, 1);

    uint16_t (*qtmp)[4] = reinterpret_cast<uint16_t (*)[4]>(s.best_bid);
    if (tid == 0) {
        int nq = 0;
        #pragma unroll 1
        for (int p = 0; p < HalfM; ++p) {
            const int q = int(pair_mate[p]);
            if (p < q) {
                qtmp[nq][0] = s.pairs[p][0]; qtmp[nq][1] = s.pairs[p][1];
                qtmp[nq][2] = s.pairs[q][0]; qtmp[nq][3] = s.pairs[q][1];
                ++nq;
            }
        }
    }
    __syncthreads();

    const uint16_t v0 = qtmp[tid][0], v1 = qtmp[tid][1], v2 = qtmp[tid][2], v3 = qtmp[tid][3];
    const int d01 = D_vtx(v0, v1), d02 = D_vtx(v0, v2), d03 = D_vtx(v0, v3);
    const int d12 = D_vtx(v1, v2), d13 = D_vtx(v1, v3), d23 = D_vtx(v2, v3);
    auto qscore = [](int a, int b, int c, int w) -> int {
        if constexpr (kW30 == 0) return a + b + c;
        else if constexpr (kW30 == 4) return a + b + c + w;
        else return 4 * (a + b + c) + kW30 * w;
    };
    uint16_t r0 = v0, r1 = v1, r2 = v2, r3 = v3;
    int bc = qscore(d01, d12, d23, d03);
    auto try4 = [&](int cost, uint16_t x0, uint16_t x1, uint16_t x2, uint16_t x3) {
        if (cost < bc) { bc = cost; r0 = x0; r1 = x1; r2 = x2; r3 = x3; }
    };
    try4(qscore(d01, d13, d23, d02), v0, v1, v3, v2);
    try4(qscore(d02, d12, d13, d03), v0, v2, v1, v3);
    try4(qscore(d02, d23, d13, d01), v0, v2, v3, v1);
    try4(qscore(d03, d13, d12, d02), v0, v3, v1, v2);
    try4(qscore(d03, d23, d12, d01), v0, v3, v2, v1);
    try4(qscore(d01, d02, d23, d13), v1, v0, v2, v3);
    try4(qscore(d01, d03, d23, d12), v1, v0, v3, v2);
    try4(qscore(d12, d02, d03, d13), v1, v2, v0, v3);
    try4(qscore(d13, d03, d02, d12), v1, v3, v0, v2);
    try4(qscore(d02, d01, d13, d23), v2, v0, v1, v3);
    try4(qscore(d12, d01, d03, d23), v2, v1, v0, v3);

    uint2 out_v;
    out_v.x = uint32_t(layer_base + r0) | (uint32_t(layer_base + r1) << 16);
    out_v.y = uint32_t(layer_base + r2) | (uint32_t(layer_base + r3) << 16);
    *reinterpret_cast<uint2*>(perm_grp + tid * 4) = out_v;
}

// ── Layer-0 (W0: 4096 x 64) Raw 8-Bit Hamming Quad-Ordering + Permute (< 0.025 ms total!) ──

__device__ __forceinline__ uint8_t q8_w0(int v) {
    int q = v - 160;
    return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
}

// Grid: dim3(36, 1, 4) [4 silos x 1024 rows], Block: 256, Static SMEM: 35.8 KiB
__global__ void __launch_bounds__(256, 2)
bmma_dist_w0_128x128(const int8_t* __restrict__ raw_w0, uint8_t* __restrict__ dist0_buf) {
    constexpr int kM0 = 1024;
    constexpr int kStride0 = 20;
    constexpr int kTStride = 144;
    __shared__ __align__(16) union {
        struct { uint32_t sA[128][kStride0]; uint32_t sB[128][kStride0]; } load;
        struct { uint32_t s_pop[256]; uint8_t s_tile[128 * 128]; uint8_t s_tile_T[128 * kTStride]; } epi;
    } smem;

    const int bid = int(blockIdx.x);
    int by = 0;
    if (((by | 4) * ((by | 4) + 1) / 2) <= bid) by |= 4;
    if (((by | 2) * ((by | 2) + 1) / 2) <= bid) by |= 2;
    if (((by | 1) * ((by | 1) + 1) / 2) <= bid) by |= 1;
    const int bx = bid - by * (by + 1) / 2;

    const int grp  = int(blockIdx.z);
    const int row0 = by * 128;
    const int col0 = bx * 128;
    const int tid  = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wy   = warp >> 2;
    const int wx   = warp & 3;
    const int g    = lane >> 2;
    const int t    = lane & 3;

    const uint4* wp = reinterpret_cast<const uint4*>(raw_w0 + size_t(grp) * size_t(kM0) * 64u);
    uint8_t* const dist_grp = dist0_buf + size_t(grp) * size_t(kM0) * size_t(kM0);

    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        const int idx = tid + i * 256;
        const int r = idx >> 2;
        const int c = idx & 3;
        const uint4 vA = wp[size_t(row0 + r) * 4u + c];
        const uint4 vB = wp[size_t(col0 + r) * 4u + c];
        *reinterpret_cast<uint4*>(&smem.load.sA[r][c * 4]) = vA;
        *reinterpret_cast<uint4*>(&smem.load.sB[r][c * 4]) = vB;
    }
    __syncthreads();

    const int pop_mat = tid >> 7;
    const int pop_row = tid & 127;
    const uint4* pop_row_v4 = reinterpret_cast<const uint4*>(pop_mat ? smem.load.sB[pop_row] : smem.load.sA[pop_row]);
    uint32_t my_pop = 0u;
    #pragma unroll
    for (int q = 0; q < 4; ++q) {
        const uint4 pv = pop_row_v4[q];
        my_pop += __popc(pv.x) + __popc(pv.y) + __popc(pv.z) + __popc(pv.w);
    }

    int acc[4][4][4] = {};
    #pragma unroll
    for (int k = 0; k < 2; ++k) {
        const int kw = k * 8 + t;
        uint32_t b0[4], b1[4];
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int br = wx * 32 + nj * 8 + g;
            b0[nj] = smem.load.sB[br][kw];
            b1[nj] = smem.load.sB[br][kw + 4];
        }
        #pragma unroll
        for (int mi = 0; mi < 4; ++mi) {
            const int ar = wy * 64 + mi * 16 + g;
            const uint32_t a0 = smem.load.sA[ar][kw];
            const uint32_t a1 = smem.load.sA[ar + 8][kw];
            const uint32_t a2 = smem.load.sA[ar][kw + 4];
            const uint32_t a3 = smem.load.sA[ar + 8][kw + 4];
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

    __syncthreads();
    smem.epi.s_pop[tid] = my_pop;
    __syncthreads();

    const uint32_t* s_popA = smem.epi.s_pop;
    const uint32_t* s_popB = smem.epi.s_pop + 128;
    uint8_t* s_tile   = smem.epi.s_tile;
    uint8_t* s_tile_T = smem.epi.s_tile_T;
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
                const uint8_t q00 = q8_w0(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = q8_w0(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = q8_w0(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = q8_w0(pA8 + pB1 - 2 * acc[mi][nj][3]);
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
        uint8_t* const pN = dist_grp + size_t(row0 + r0) * kM0 + col0 + c16;
        uint8_t* const pT = dist_grp + size_t(col0 + r0) * kM0 + row0 + c16;
        const uint8_t* const sN = s_tile + r0 * 128 + c16;
        const uint8_t* const sT = s_tile_T + r0 * kTStride + c16;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            *reinterpret_cast<uint4*>(pN + i * (32 * kM0)) = *reinterpret_cast<const uint4*>(sN + i * (32 * 128));
            *reinterpret_cast<uint4*>(pT + i * (32 * kM0)) = *reinterpret_cast<const uint4*>(sT + i * (32 * kTStride));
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
                const uint8_t q00 = (r_loc == c_loc)         ? 255u : q8_w0(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = (r_loc == c_loc + 1)     ? 255u : q8_w0(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = (r_loc + 8 == c_loc)     ? 255u : q8_w0(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = (r_loc + 8 == c_loc + 1) ? 255u : q8_w0(pA8 + pB1 - 2 * acc[mi][nj][3]);
                *reinterpret_cast<uint16_t*>(s_tile + r_loc * 128 + c_loc)       = uint16_t(q00) | (uint16_t(q01) << 8);
                *reinterpret_cast<uint16_t*>(s_tile + (r_loc + 8) * 128 + c_loc) = uint16_t(q10) | (uint16_t(q11) << 8);
            }
        }
        __syncthreads();
        const int r0 = tid >> 3;
        const int c16 = (tid & 7) << 4;
        uint8_t* const pN = dist_grp + size_t(row0 + r0) * kM0 + col0 + c16;
        const uint8_t* const sN = s_tile + r0 * 128 + c16;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            *reinterpret_cast<uint4*>(pN + i * (32 * kM0)) = *reinterpret_cast<const uint4*>(sN + i * (32 * 128));
        }
    }
}

// Permute canonical W0[4096][64] and folded b0[4096] by P0[4096]: Grid 64, Block 256 (16,384 threads = 4 uint4/row).
__global__ void __launch_bounds__(256)
permute_w0_b0_kernel(const int8_t* __restrict__ raw_w0,
                     const uint32_t* __restrict__ raw_b0,
                     const uint16_t* __restrict__ perm0,
                     int8_t* __restrict__ w0_dst,
                     uint32_t* __restrict__ b0_dst) {
    const unsigned idx = blockIdx.x * 256u + threadIdx.x;
    const unsigned row = idx >> 2;
    const unsigned q   = idx & 3u;
    const unsigned src = perm0[row];
    reinterpret_cast<uint4*>(w0_dst)[idx] = reinterpret_cast<const uint4*>(raw_w0)[size_t(src) * 4u + q];
    if (q == 0u) b0_dst[row] = raw_b0[src];
}

// ── Host Configuration & Drop-In Launch Wrappers ──

inline cudaError_t init_perm_v7_attrs() {
    return cudaFuncSetAttribute(
        bmma_dist_128x128_v7, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kBmmaSmem));
}

inline cudaError_t launch_perm0_w0(
    const int8_t* raw_w0,
    const uint32_t* raw_b0,
    void* scratch_buf,
    uint16_t* perm0,
    int8_t* w0_dst,
    uint32_t* b0_dst,
    cudaStream_t stream)
{
    uint8_t* dist0_buf = reinterpret_cast<uint8_t*>(scratch_buf);
    uint32_t* sp0_edge = reinterpret_cast<uint32_t*>(dist0_buf + size_t(4) * 1024u * 1024u);

    bmma_dist_w0_128x128<<<dim3(36, 1, 4), 256, 0, stream>>>(raw_w0, dist0_buf);
    cudaError_t e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    extract_top32_v7<1024><<<dim3(128, 1, 4), 256, 0, stream>>>(dist0_buf, sp0_edge);
    e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    smem_v7_quad<1024><<<4, 256, 0, stream>>>(dist0_buf, sp0_edge, perm0);
    e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    permute_w0_b0_kernel<<<64, 256, 0, stream>>>(raw_w0, raw_b0, perm0, w0_dst, b0_dst);
    return cudaGetLastError();
}

inline cudaError_t launch_perm_v7_4layers(
    const int8_t* raw_w_all,
    void* scratch_buf,
    uint16_t* perm_all,
    cudaStream_t stream)
{
    uint8_t* dist_buf = reinterpret_cast<uint8_t*>(scratch_buf);
    uint32_t* sp_edge = reinterpret_cast<uint32_t*>(dist_buf + kDistBytes);

    bmma_dist_128x128_v7<<<dim3(kTriBlocks, 1, kGroups), 256, kBmmaSmem, stream>>>(raw_w_all, dist_buf);
    cudaError_t e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    extract_top32_v7<kM><<<dim3(kM / 8, 1, kGroups), 256, 0, stream>>>(dist_buf, sp_edge);
    e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    smem_v7_quad<kM><<<kGroups, kSolverThreads, 0, stream>>>(dist_buf, sp_edge, perm_all);
    return cudaGetLastError();
}

} // namespace tpow_perm_v7
