// Self-contained Hopper sm_90a layer-by-layer 1x4096 SpAuc-P4 permutation kernels.
// Silicon-matched to H100 NVL 4-column quad transition weights (f0fbf0c3 + b6bd0068 + 7e634061):
//   0->1 (~1.0), 1->2 (~0.9-1.0), 2->3 (~1.0), 3->4 (~0.0-0.1).
//
// Pipeline per hidden layer (reuses one 16 MiB dist_u8 + 512 KiB sp_edge buffer -> 32 MiB L2-hot):
//   1. bmma_dist4096_128x128_u8<<<528, 256, kBmmaSmem>>>  (native BMMA.AND.POPC, 0 CALLs, STG.E.128 epilogue)
//   2. extract_top32_u8<<<512, 256>>>                     (1 warp/row, 2-pass hist + exact ballot top-32)
//   3. smem_spauc_p4<<<1, 512, kSpAucP4Smem>>>            (3-phase in-SMEM sparse auction: M1 -> M_quad -> M_wing)
#pragma once

#include <cuda_runtime.h>
#include <stdint.h>

namespace tpow_spauc_p4 {

constexpr int kN = 4096;
constexpr int kHalfN = 2048;
constexpr int kQuads = 1024;
constexpr int kTopK = 32;
constexpr uint32_t kAuctionEps = 1u;
constexpr int kM1MaxRounds = 70;
constexpr int kM1EarlyStop = 12;
constexpr int kMQuadMaxRounds = 70;
constexpr int kMQuadEarlyStop = 8;
constexpr int kMWingMaxRounds = 60;
constexpr int kMWingEarlyStop = 8;

// Kernel 1 dynamic SMEM: 2 stages x (sA[128][36] + sB[128][36]) uint32_t = 73,728 B (72 KiB)
// Reused in epilogue for s_pop[256] (1 KiB) + s_tile[128][144] (18 KiB) = 19 KiB << 72 KiB.
constexpr size_t kBmmaSmem = size_t(2) * 2 * 128 * 36 * sizeof(uint32_t);
static_assert(kBmmaSmem >= 1024u + 128u * 128u + 128u * 144u, "kBmmaSmem too small for dual-buffer coalesced epilogue");

// Kernel 3 dynamic SMEM (~76.2 KiB <= 80 KiB)
struct SpAucP4Smem {
    uint32_t price[kN];         // 16 KiB (Phase 3D: aliased as uint16_t qcyc[1024], qtmp[1024], qoff[1024], qlen[1024])
    uint32_t best_bid[kN];      // 16 KiB (Phase 2 mat: temp quads[1024][4] = 8 KiB)
    int16_t  col_of[kN];        //  8 KiB (Phase 2/3 uses [0..2047] for col_of, [2048..4095] for mate_out!)
    int16_t  row_of[kN];        //  8 KiB
    uint16_t queue[kN];         //  8 KiB (reused as path[] / rem[])
    int16_t  m1[kN];            //  8 KiB (Phase 1: vertex mate; Phase 2: pair_of[4096]; Phase 3: wing_id[4096])
    uint16_t quads[kQuads][4];  //  8 KiB (Phase 1->2: aliased as uint16_t pairs[2048][2]; Phase 2->3: quads[1024][4])
    uint8_t  vis[kN];           //  4 KiB (visited flags + Phase 3D quad edge_d[1024])
    int32_t  scalar[16];        // 64 B
    uint64_t red_best[16];      // 128 B
};
constexpr size_t kSpAucP4Smem = sizeof(SpAucP4Smem);
static_assert(kSpAucP4Smem <= 96u * 1024u, "SpAucP4Smem exceeds 96 KiB");

// ── Kernel 1: 128x128 Double-Buffered Native BMMA.AND.POPC + Coalesced STG.E.128 Epilogue ──

__device__ __forceinline__ uint8_t q8_shift1(int v) {
    int q = (v - 15872) >> 1;
    return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
}

__device__ __forceinline__ void cp_async_cg_16(uint32_t smem_addr, const void* gmem_ptr) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.cg.shared.global [%0], [%1], 16;\n"
                 :: "r"(smem_addr), "l"(gmem_ptr) : "memory");
#else
    (void)smem_addr; (void)gmem_ptr;
#endif
}

__global__ void __launch_bounds__(256, 2)
bmma_dist4096_128x128_u8(const int8_t* __restrict__ raw_w_layer, uint8_t* __restrict__ dist_u8) {
    const size_t layer_off = size_t(blockIdx.y) * 4096u * 4096u;
    raw_w_layer += layer_off;
    dist_u8 += layer_off;
    extern __shared__ __align__(16) uint32_t smem_raw[];
    constexpr int kStrideW = 36;
    constexpr int kMatWords = 128 * kStrideW;       // 4,608 uint32 = 18,432 B
    constexpr int kStageWords = 2 * kMatWords;      // 9,216 uint32 = 36,864 B

    // 5-step branchless integer binary search: bid in [0..527] -> 0 <= bx <= by < 32 (0 CALLs)
    const int bid = int(blockIdx.x);
    int by = 0;
    #pragma unroll
    for (int bit = 16; bit > 0; bit >>= 1) {
        const int cand = by | bit;
        if (cand * (cand + 1) / 2 <= bid) by = cand;
    }
    const int bx = bid - by * (by + 1) / 2;

    const int row0 = by * 128;
    const int col0 = bx * 128;
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;   // 0..7
    const int lane = tid & 31;
    const int wy = warp >> 2;    // 0..1 (64 rows each)
    const int wx = warp & 3;     // 0..3 (32 cols each)
    const int g = lane >> 2;     // 0..7
    const int t = lane & 3;      // 0..3

    const uint4* wp = reinterpret_cast<const uint4*>(raw_w_layer);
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

        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const uint4 pv0 = pop_row_v4[k * 2 + 0];
            const uint4 pv1 = pop_row_v4[k * 2 + 1];
            my_pop += __popc(pv0.x) + __popc(pv0.y) + __popc(pv0.z) + __popc(pv0.w)
                    + __popc(pv1.x) + __popc(pv1.y) + __popc(pv1.z) + __popc(pv1.w);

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
        }
        if (p + 1 < 32) __syncthreads();
    }

    // Share per-row popcounts in smem_raw[0..255], stage 128x128 quantized bytes in smem_raw + 256
    // (padded stride 144 B = 16 B aligned, 36 words -> bank-conflict-free direct & transposed reads!)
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
        // Off-diagonal tile (496/528 CTAs = 94%): branchless staging into s_tile[128][128] + s_tile_T[128][144]!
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
                const uint8_t q00 = q8_shift1(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = q8_shift1(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = q8_shift1(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = q8_shift1(pA8 + pB1 - 2 * acc[mi][nj][3]);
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
        uint8_t* const pN = dist_u8 + size_t(row0 + r0) * kN + col0 + c16;
        uint8_t* const pT = dist_u8 + size_t(col0 + r0) * kN + row0 + c16;
        const uint8_t* const sN = s_tile + r0 * 128 + c16;
        const uint8_t* const sT = s_tile_T + r0 * kTStride + c16;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const uint4 vN = *reinterpret_cast<const uint4*>(sN + i * (32 * 128));
            const uint4 vT = *reinterpret_cast<const uint4*>(sT + i * (32 * kTStride));
            *reinterpret_cast<uint4*>(pN + i * (32 * kN)) = vN;
            *reinterpret_cast<uint4*>(pT + i * (32 * kN)) = vT;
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
                const uint8_t q00 = (r_loc == c_loc)         ? 255u : q8_shift1(pA0 + pB0 - 2 * acc[mi][nj][0]);
                const uint8_t q01 = (r_loc == c_loc + 1)     ? 255u : q8_shift1(pA0 + pB1 - 2 * acc[mi][nj][1]);
                const uint8_t q10 = (r_loc + 8 == c_loc)     ? 255u : q8_shift1(pA8 + pB0 - 2 * acc[mi][nj][2]);
                const uint8_t q11 = (r_loc + 8 == c_loc + 1) ? 255u : q8_shift1(pA8 + pB1 - 2 * acc[mi][nj][3]);
                *reinterpret_cast<uint16_t*>(s_tile + r_loc * 128 + c_loc)       = uint16_t(q00) | (uint16_t(q01) << 8);
                *reinterpret_cast<uint16_t*>(s_tile + (r_loc + 8) * 128 + c_loc) = uint16_t(q10) | (uint16_t(q11) << 8);
            }
        }
        __syncthreads();
        const int r0 = tid >> 3;
        const int c16 = (tid & 7) << 4;
        uint8_t* const pN = dist_u8 + size_t(row0 + r0) * kN + col0 + c16;
        const uint8_t* const sN = s_tile + r0 * 128 + c16;
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            *reinterpret_cast<uint4*>(pN + i * (32 * kN)) = *reinterpret_cast<const uint4*>(sN + i * (32 * 128));
        }
    }
}

// ── Kernel 2: Exact Top-32 Extraction via 2-Pass Histogram + Warp Ballot ──────

__device__ __forceinline__ uint32_t warp_scan_inclusive_u32(uint32_t v, int lane) {
    #pragma unroll
    for (int off = 1; off < 32; off <<= 1) {
        uint32_t x = __shfl_up_sync(0xFFFFFFFFu, v, off);
        if (lane >= off) v += x;
    }
    return v;
}

__global__ void __launch_bounds__(256, 4)
extract_top32_u8(const uint8_t* __restrict__ dist_u8, uint32_t* __restrict__ sp_edge) {
    const size_t layer = size_t(blockIdx.y);
    dist_u8 += layer * 4096u * 4096u;
    sp_edge += layer * size_t(kN) * kTopK;
    __shared__ uint32_t s_hist[8][256];
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int row = int(blockIdx.x) * 8 + warp;
    if (row >= kN) return;

    uint32_t* hist = s_hist[warp];
    #pragma unroll
    for (int b = 0; b < 8; ++b) hist[b * 32 + lane] = 0u;
    __syncwarp();

    const uint4* row_v4 = reinterpret_cast<const uint4*>(dist_u8 + size_t(row) * kN);

    uint32_t lt192_cnt = 0u;
    #pragma unroll 1
    for (int vec = 0; vec < 8; ++vec) {
        const int base_col = (vec * 32 + lane) * 16;
        const uint4 v = row_v4[vec * 32 + lane];
        const uint32_t w[4] = {v.x, v.y, v.z, v.w};
        #pragma unroll
        for (int wi = 0; wi < 4; ++wi) {
            uint32_t ww = w[wi];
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
        for (int vec = 0; vec < 8; ++vec) {
            const int base_col = (vec * 32 + lane) * 16;
            const uint4 v = row_v4[vec * 32 + lane];
            const uint32_t w[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll 1
            for (int wi = 0; wi < 4; ++wi) {
                uint32_t ww = w[wi];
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
    for (int vec = 0; vec < 8; ++vec) {
        const int base_col = (vec * 32 + lane) * 16;
        const uint4 v = row_v4[vec * 32 + lane];
        const uint32_t w[4] = {v.x, v.y, v.z, v.w};
        #pragma unroll
        for (int wi = 0; wi < 4; ++wi) {
            uint32_t ww = w[wi];
            #pragma unroll
            for (int bi = 0; bi < 4; ++bi) {
                const int col = base_col + wi * 4 + bi;
                const uint32_t d = (ww >> (bi * 8)) & 255u;
                const bool valid = (col != row);

                const bool is_lt = valid && (d < cutoff_T);
                const uint32_t m_lt = __ballot_sync(0xFFFFFFFFu, is_lt);
                if (is_lt) out_s[pos_lt + uint32_t(__popc(m_lt & lane_mask_lt))] = (d << 12) | uint32_t(col);
                pos_lt += uint32_t(__popc(m_lt));

                if (pos_eq < uint32_t(kTopK)) {
                    const bool is_eq = valid && (d == cutoff_T);
                    const uint32_t m_eq = __ballot_sync(0xFFFFFFFFu, is_eq);
                    const uint32_t slot = pos_eq + uint32_t(__popc(m_eq & lane_mask_lt));
                    if (is_eq && slot < uint32_t(kTopK)) out_s[slot] = (d << 12) | uint32_t(col);
                    pos_eq += uint32_t(__popc(m_eq));
                }
            }
        }
    }
    __syncwarp();
    sp_edge[size_t(row) * kTopK + lane] = out_s[lane];
}

// ── Kernel 3: Compact Single-CTA 3-Phase In-SMEM Sparse Auction P4 (M1 -> M_quad -> M_wing) ──

__device__ __forceinline__ int p4_dist_dispatch(
    const SpAucP4Smem& s,
    const uint8_t* __restrict__ dist_u8,
    int phase, int u, int v)
{
    if (phase == 0) {
        return int(dist_u8[size_t(u) * kN + v]);
    } else if (phase == 1) {
        const uint16_t (*pairs)[2] = reinterpret_cast<const uint16_t (*)[2]>(s.quads);
        const int a = int(pairs[u][0]), b = int(pairs[u][1]);
        const int c = int(pairs[v][0]), d = int(pairs[v][1]);
        int bd = int(dist_u8[size_t(b) * kN + c]);
        int t1 = int(dist_u8[size_t(b) * kN + d]); if (t1 < bd) bd = t1;
        int t2 = int(dist_u8[size_t(a) * kN + c]); if (t2 < bd) bd = t2;
        int t3 = int(dist_u8[size_t(a) * kN + d]); if (t3 < bd) bd = t3;
        return bd;
    } else {
        const int nu = int(s.quads[u >> 1][(u & 1) ? 3 : 0]);
        const int nv = int(s.quads[v >> 1][(v & 1) ? 3 : 0]);
        return int(dist_u8[size_t(nu) * kN + nv]);
    }
}

// Single shared extractor + leftover repair across all 3 phases (keeps I-cache footprint tiny!)
// Guarantees a valid fixed-point-free involution mate_out[0..msize-1] (disjoint from i^1 when phase==2).
__device__ __noinline__ void extract_and_repair_p4(
    SpAucP4Smem& s,
    const uint8_t* __restrict__ dist_u8,
    int16_t* __restrict__ mate_out,
    int msize,
    int phase)
{
    const int tid = int(threadIdx.x);
    const bool forbid_xor1 = (phase == 2);
    auto D = [&](int u, int v) -> int { return p4_dist_dispatch(s, dist_u8, phase, u, v); };

    // Parallel lock-in of mutual 2-cycles
    #pragma unroll 1
    for (int i = tid; i < msize; i += 512) {
        const int j = int(s.col_of[i]);
        if (j > i && int(s.col_of[j]) == i && (!forbid_xor1 || j != (i ^ 1))) {
            mate_out[i] = int16_t(j);
            mate_out[j] = int16_t(i);
            s.vis[i] = 1u;
            s.vis[j] = 1u;
        }
    }
    __syncthreads();

    if (tid == 0) {
        uint16_t* path = s.queue;
        // Open paths from sources (row_of[st] < 0)
        #pragma unroll 1
        for (int st = 0; st < msize; ++st) {
            if (s.vis[st] || s.row_of[st] >= 0) continue;
            int m = 0, cur = st;
            #pragma unroll 1
            while (cur >= 0 && !s.vis[cur]) {
                s.vis[cur] = 1u;
                path[m++] = uint16_t(cur);
                cur = int(s.col_of[cur]);
            }
            if (m >= 2) {
                int sk = 0;
                if (m & 1) {
                    int c0 = 0, c1 = 0;
                    #pragma unroll 1
                    for (int k = 0; k + 1 < m; k += 2) c0 += D(path[k], path[k + 1]);
                    #pragma unroll 1
                    for (int k = 1; k + 1 < m; k += 2) c1 += D(path[k], path[k + 1]);
                    sk = (c1 < c0) ? 1 : 0;
                }
                #pragma unroll 1
                for (int k = sk; k + 1 < m; k += 2) {
                    const int u = int(path[k]), v = int(path[k + 1]);
                    if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                        mate_out[u] = int16_t(v);
                        mate_out[v] = int16_t(u);
                    }
                }
            }
        }
        // Pure cycles (length >= 3), exact O(m) best vertex drop for odd cycles
        #pragma unroll 1
        for (int st = 0; st < msize; ++st) {
            if (s.vis[st] || s.col_of[st] < 0) continue;
            int m = 0, cur = st;
            #pragma unroll 1
            while (cur >= 0 && !s.vis[cur]) {
                s.vis[cur] = 1u;
                path[m++] = uint16_t(cur);
                cur = int(s.col_of[cur]);
            }
            if (m >= 2) {
                if ((m & 1) == 0) {
                    int c0 = 0, c1 = 0;
                    #pragma unroll 1
                    for (int k = 0; k < m; k += 2) {
                        c0 += D(path[k], path[k + 1]);
                        c1 += D(path[k + 1], path[(k + 2 == m) ? 0 : (k + 2)]);
                    }
                    const int oc = (c1 < c0) ? 1 : 0;
                    #pragma unroll 1
                    for (int k = 0; k < m; k += 2) {
                        const int i0 = k + oc, i1 = (i0 + 1 == m) ? 0 : (i0 + 1);
                        const int u = int(path[i0]), v = int(path[i1]);
                        if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                            mate_out[u] = int16_t(v);
                            mate_out[v] = int16_t(u);
                        }
                    }
                } else {
                    int cur_s = 0;
                    #pragma unroll 1
                    for (int k = 1; k < m; k += 2) cur_s += D(path[k], path[k + 1]);
                    int best_s = cur_s, best_d = 0, d = 0;
                    #pragma unroll 1
                    for (int step = 1; step < m; ++step) {
                        const int d1 = (d + 1 == m) ? 0 : (d + 1);
                        const int d2 = (d1 + 1 == m) ? 0 : (d1 + 1);
                        cur_s += D(path[d], path[d1]) - D(path[d1], path[d2]);
                        d = d2;
                        if (cur_s < best_s) { best_s = cur_s; best_d = d; }
                    }
                    #pragma unroll 1
                    for (int k = 1; k < m; k += 2) {
                        int i0 = best_d + k; if (i0 >= m) i0 -= m;
                        int i1 = i0 + 1;     if (i1 >= m) i1 = 0;
                        const int u = int(path[i0]), v = int(path[i1]);
                        if (mate_out[u] < 0 && mate_out[v] < 0 && (!forbid_xor1 || v != (u ^ 1))) {
                            mate_out[u] = int16_t(v);
                            mate_out[v] = int16_t(u);
                        }
                    }
                }
            }
        }

        int n_rem = 0;
        #pragma unroll 1
        for (int i = 0; i < msize; ++i) if (mate_out[i] < 0) s.queue[n_rem++] = uint16_t(i);
        s.scalar[6] = n_rem;
    }
    __syncthreads();

    const int n_rem = s.scalar[6];
    if (n_rem >= 2 && n_rem <= 64) {
        // Parallel prefetch n_rem x n_rem distances into dead s.price[] (<= 4 KiB) across all 512 threads.
        uint8_t* rem_d = reinterpret_cast<uint8_t*>(s.price);
        const int tot = n_rem * n_rem;
        #pragma unroll 1
        for (int idx = tid; idx < tot; idx += 512) {
            const int a = idx / n_rem, b = idx - a * n_rem;
            if (b > a) {
                const int u = int(s.queue[a]), v = int(s.queue[b]);
                rem_d[a * 64 + b] = (forbid_xor1 && v == (u ^ 1)) ? 255u : uint8_t(D(u, v));
            }
        }
        __syncthreads();
        if (tid == 0) {
            #pragma unroll 1
            for (int a = 0; a < n_rem; ++a) s.vis[a] = 0u;
            int left = n_rem;
            #pragma unroll 1
            while (left >= 2) {
                int ba = -1, bb = -1, bd = 1000000;
                #pragma unroll 1
                for (int a = 0; a < n_rem; ++a) {
                    if (s.vis[a]) continue;
                    const int u = int(s.queue[a]);
                    #pragma unroll 1
                    for (int b = a + 1; b < n_rem; ++b) {
                        if (s.vis[b]) continue;
                        const int v = int(s.queue[b]);
                        if (forbid_xor1 && v == (u ^ 1)) continue;
                        const int dv = int(rem_d[a * 64 + b]);
                        if (dv < bd) { bd = dv; ba = a; bb = b; }
                    }
                }
                if (ba >= 0) {
                    const int u = int(s.queue[ba]), v = int(s.queue[bb]);
                    mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    s.vis[ba] = 1u; s.vis[bb] = 1u; left -= 2;
                } else break;
            }
            if (left == 2) {
                int u = -1, v = -1;
                #pragma unroll 1
                for (int a = 0; a < n_rem; ++a) if (!s.vis[a]) { if (u < 0) u = int(s.queue[a]); else v = int(s.queue[a]); }
                int bx = -1, by = -1, bc = 1000000;
                #pragma unroll 1
                for (int x = 0; x < msize; ++x) {
                    const int y = int(mate_out[x]);
                    if (y < 0 || x == u || x == v || y == u || y == v) continue;
                    if (!forbid_xor1 || (x != (u ^ 1) && y != (v ^ 1))) {
                        const int delta = D(u, x) + D(v, y) - D(x, y);
                        if (delta < bc) { bc = delta; bx = x; by = y; }
                    }
                }
                mate_out[u] = int16_t(bx); mate_out[bx] = int16_t(u);
                mate_out[v] = int16_t(by); mate_out[by] = int16_t(v);
            }
        }
    } else if (n_rem > 64) {
        if (tid == 0) {
            #pragma unroll 1
            for (int a = 0; a < n_rem; ++a) s.vis[a] = 0u;
            int left = n_rem;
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
            if (left == 2) {
                int u = -1, v = -1;
                #pragma unroll 1
                for (int a = 0; a < n_rem; ++a) if (!s.vis[a]) { if (u < 0) u = int(s.queue[a]); else v = int(s.queue[a]); }
                int bx = -1, by = -1, bc = 1000000;
                #pragma unroll 1
                for (int x = 0; x < msize; ++x) {
                    const int y = int(mate_out[x]);
                    if (y < 0 || x == u || x == v || y == u || y == v) continue;
                    if (!forbid_xor1 || (x != (u ^ 1) && y != (v ^ 1))) {
                        const int delta = D(u, x) + D(v, y) - D(x, y);
                        if (delta < bc) { bc = delta; bx = x; by = y; }
                    }
                }
                mate_out[u] = int16_t(bx); mate_out[bx] = int16_t(u);
                mate_out[v] = int16_t(by); mate_out[by] = int16_t(v);
            }
        }
    }
    __syncthreads();
}

// Single unified auction loop across all 3 phases (0=M1, 1=M_quad, 2=M_wing) -> compact SASS!
__device__ __noinline__ void run_auction_phase_p4(
    SpAucP4Smem& s,
    const uint32_t* __restrict__ sp_edge,
    int msize, int max_rounds, int early_stop, int phase)
{
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const uint32_t lane_mask_lt = (1u << lane) - 1u;
    const uint16_t (*pairs)[2] = reinterpret_cast<const uint16_t (*)[2]>(s.quads);

    #pragma unroll 1
    for (int i = tid; i < msize; i += 512) {
        s.price[i] = 0u;
        s.col_of[i] = -1;
        s.row_of[i] = -1;
        s.vis[i] = 0u;
    }
    if (tid == 0) s.scalar[0] = msize;
    __syncthreads();

    #pragma unroll 1
    for (int r = 0; r < max_rounds; ++r) {
        if (s.scalar[0] <= early_stop) break;
        if (tid == 0) s.scalar[1] = 0;
        __syncthreads();

        #pragma unroll 1
        for (int i = tid; i < msize; i += 512) {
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
        for (int q = warp; q < qlen; q += 16) {
            const int i = int(s.queue[q]);
            if (phase == 1) {
                // Phase 2 (M_quad): 64 edges from sp_edge[u] U sp_edge[v], Pass 2 excludes all win_q!
                const int u = int(pairs[i][0]), v = int(pairs[i][1]);
                const uint32_t e0 = sp_edge[size_t(u) * kTopK + lane];
                const uint32_t e1 = sp_edge[size_t(v) * kTopK + lane];
                const int q0 = int(s.m1[e0 & 4095u]);
                const int q1 = int(s.m1[e1 & 4095u]);
                const uint32_t val0 = (q0 == i) ? 0x7FFFFFFFu : ((e0 >> 12) + s.price[q0]);
                const uint32_t val1 = (q1 == i) ? 0x7FFFFFFFu : ((e1 >> 12) + s.price[q1]);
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
                    if (np > 0xFFFFFu) np = 0xFFFFFu;
                    atomicMax(&s.best_bid[m1_q], (np << 12) | uint32_t((msize - 1) - i));
                }
            } else {
                // Phase 1 (M1, 4096) or Phase 3 (M_wing, 2048 forbidding i^1): 32 edges from sp_edge[u]
                const int u = (phase == 0) ? i : int(s.quads[i >> 1][(i & 1) ? 3 : 0]);
                const uint32_t e = sp_edge[size_t(u) * kTopK + lane];
                const int j = (phase == 0) ? int(e & 4095u) : int(s.m1[e & 4095u]);
                const uint32_t val = (phase == 2 && (j < 0 || j == i || j == (i ^ 1)))
                                   ? 0x7FFFFFFFu : ((e >> 12) + s.price[j]);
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
                    if (np > 0xFFFFFu) np = 0xFFFFFu;
                    atomicMax(&s.best_bid[j1], (np << 12) | uint32_t((msize - 1) - i));
                }
            }
        }
        __syncthreads();

        int local_delta = 0;
        #pragma unroll 1
        for (int j = tid; j < msize; j += 512) {
            const uint32_t pk = s.best_bid[j];
            if (pk != 0u) {
                const int i = (msize - 1) - int(pk & 4095u);
                const uint32_t np = pk >> 12;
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

__global__ void __launch_bounds__(512, 1)
smem_spauc_p4(const uint8_t* __restrict__ dist_u8,
              const uint32_t* __restrict__ sp_edge,
              uint16_t* __restrict__ perm_out)
{
    const size_t layer = size_t(blockIdx.x);
    dist_u8 += layer * 4096u * 4096u;
    sp_edge += layer * size_t(kN) * kTopK;
    perm_out += layer * size_t(kN);
    extern __shared__ __align__(16) uint8_t smem_bytes[];
    SpAucP4Smem& s = *reinterpret_cast<SpAucP4Smem*>(smem_bytes);
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;
    const int lane = tid & 31;

    auto D_vtx = [&](int u, int v) -> int { return int(dist_u8[size_t(u) * kN + v]); };

    // ── PHASE 1: M1 Global Perfect Matching (4096 vertices -> 2048 pairs) ──
    #pragma unroll 1
    for (int i = tid; i < kN; i += 512) s.m1[i] = -1;
    run_auction_phase_p4(s, sp_edge, kN, kM1MaxRounds, kM1EarlyStop, 0);
    extract_and_repair_p4(s, dist_u8, s.m1, kN, 0);

    uint16_t (*pairs)[2] = reinterpret_cast<uint16_t (*)[2]>(s.quads);
    if (tid == 0) {
        int np = 0;
        #pragma unroll 1
        for (int i = 0; i < kN; ++i) {
            const int j = int(s.m1[i]);
            if (i < j) { pairs[np][0] = uint16_t(i); pairs[np][1] = uint16_t(j); ++np; }
        }
    }
    __syncthreads();
    #pragma unroll 1
    for (int p = tid; p < kHalfN; p += 512) {
        s.m1[pairs[p][0]] = int16_t(p);
        s.m1[pairs[p][1]] = int16_t(p);
    }
    __syncthreads();

    // ── PHASE 2: M_quad Pair-of-Pairs Matching (2048 pairs -> 1024 quads) ──
    int16_t* pair_mate = s.col_of + kHalfN;
    #pragma unroll 1
    for (int p = tid; p < kHalfN; p += 512) pair_mate[p] = -1;
    run_auction_phase_p4(s, sp_edge, kHalfN, kMQuadMaxRounds, kMQuadEarlyStop, 1);
    extract_and_repair_p4(s, dist_u8, pair_mate, kHalfN, 1);

    // Materialize 1024 oriented quads into temp buffer (s.best_bid = 16 KiB dead), then parallel 12-path reorder -> s.quads
    uint16_t (*qtmp)[4] = reinterpret_cast<uint16_t (*)[4]>(s.best_bid);
    if (tid == 0) {
        int nq = 0;
        #pragma unroll 1
        for (int p = 0; p < kHalfN; ++p) {
            const int q = int(pair_mate[p]);
            if (p < q) {
                qtmp[nq][0] = pairs[p][0]; qtmp[nq][1] = pairs[p][1];
                qtmp[nq][2] = pairs[q][0]; qtmp[nq][3] = pairs[q][1];
                ++nq;
            }
        }
    }
    __syncthreads();

    // Register-only exact 12-path internal quad reorder (0 bytes gmem, 0 bytes stack!)
    #pragma unroll 1
    for (int q = tid; q < kQuads; q += 512) {
        const uint16_t v0 = qtmp[q][0], v1 = qtmp[q][1], v2 = qtmp[q][2], v3 = qtmp[q][3];
        const int d01 = D_vtx(v0, v1), d02 = D_vtx(v0, v2), d03 = D_vtx(v0, v3);
        const int d12 = D_vtx(v1, v2), d13 = D_vtx(v1, v3), d23 = D_vtx(v2, v3);
        uint16_t r0 = v0, r1 = v1, r2 = v2, r3 = v3;
        int bc = d01 + d12 + d23;
        auto try4 = [&](int cost, uint16_t x0, uint16_t x1, uint16_t x2, uint16_t x3) {
            if (cost < bc) { bc = cost; r0 = x0; r1 = x1; r2 = x2; r3 = x3; }
        };
        try4(d01 + d13 + d23, v0, v1, v3, v2);
        try4(d02 + d12 + d13, v0, v2, v1, v3);
        try4(d02 + d23 + d13, v0, v2, v3, v1);
        try4(d03 + d13 + d12, v0, v3, v1, v2);
        try4(d03 + d23 + d12, v0, v3, v2, v1);
        try4(d01 + d02 + d23, v1, v0, v2, v3);
        try4(d01 + d03 + d23, v1, v0, v3, v2);
        try4(d12 + d02 + d03, v1, v2, v0, v3);
        try4(d13 + d03 + d02, v1, v3, v0, v2);
        try4(d02 + d01 + d13, v2, v0, v1, v3);
        try4(d12 + d01 + d03, v2, v1, v0, v3);
        s.quads[q][0] = r0; s.quads[q][1] = r1; s.quads[q][2] = r2; s.quads[q][3] = r3;
    }
    __syncthreads();

    // ── PHASE 3: M_wing Wing-Auction Quad Chaining (2048 outer wings -> quad cycles) ──
    #pragma unroll 1
    for (int i = tid; i < kN; i += 512) s.m1[i] = -1;
    __syncthreads();
    #pragma unroll 1
    for (int q = tid; q < kQuads; q += 512) {
        s.m1[s.quads[q][0]] = int16_t(2 * q);
        s.m1[s.quads[q][3]] = int16_t(2 * q + 1);
    }
    int16_t* wing_mate = s.col_of + kHalfN;
    #pragma unroll 1
    for (int w = tid; w < kHalfN; w += 512) wing_mate[w] = -1;
    __syncthreads();

    run_auction_phase_p4(s, sp_edge, kHalfN, kMWingMaxRounds, kMWingEarlyStop, 2);
    extract_and_repair_p4(s, dist_u8, wing_mate, kHalfN, 2);

    // ── PHASE 3D: Trace Oriented Quad Cycles -> Splice -> 64-Shift Mod-256 Rotation ──
    // Reuse s.price (16 KiB) for quad cycles: qcyc[1024] + qtmp[1024] + qoff[1024] + qlen[1024] = 8 KiB!
    // Each entry packs (q << 1) | flip (flip=0: [0,1,2,3], flip=1: [3,2,1,0]).
    uint16_t* qcyc = reinterpret_cast<uint16_t*>(s.price);
    uint16_t* qtmp_c = qcyc + kQuads;
    uint16_t* qoff = qtmp_c + kQuads;
    uint16_t* qlen = qoff + kQuads;

    #pragma unroll 1
    for (int q = tid; q < kQuads; q += 512) s.vis[q] = 0u;
    __syncthreads();

    if (tid == 0) {
        int n_qcyc = 0, pos = 0;
        #pragma unroll 1
        for (int sq = 0; sq < kQuads; ++sq) {
            if (s.vis[sq]) continue;
            qoff[n_qcyc] = uint16_t(pos);
            int len = 0;
            int w_in = 2 * sq;
            #pragma unroll 1
            while (!s.vis[w_in >> 1]) {
                const int q = w_in >> 1;
                s.vis[q] = 1u;
                qcyc[pos++] = uint16_t((q << 1) | (w_in & 1));
                ++len;
                w_in = int(wing_mate[w_in ^ 1]);
            }
            qlen[n_qcyc] = uint16_t(len);
            ++n_qcyc;
        }
        s.scalar[2] = n_qcyc;
    }
    __syncthreads();

    auto q_head = [&](uint16_t e) -> int { return int(s.quads[e >> 1][(e & 1) ? 3 : 0]); };
    auto q_tail = [&](uint16_t e) -> int { return int(s.quads[e >> 1][(e & 1) ? 0 : 3]); };

    int n_qcyc = s.scalar[2];
    if (n_qcyc > 32) {
        // O(kQuads) degenerate splice fallback
        if (tid == 0) {
            int out_p = 0;
            const int o0 = int(qoff[0]), l0 = int(qlen[0]);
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
        #pragma unroll 1
        for (int q = tid; q < kQuads; q += 512) qcyc[q] = qtmp_c[q];
        __syncthreads();
    } else {
        #pragma unroll 1
        while (n_qcyc > 1) {
            int c2 = 0, min_l = int(qlen[0]);
            #pragma unroll 1
            for (int c = 1; c < n_qcyc; ++c) if (int(qlen[c]) < min_l) { min_l = int(qlen[c]); c2 = c; }
            const int offB = int(qoff[c2]), nb = int(qlen[c2]);
            const int stepB = (nb > 32) ? (nb / 32) : 1;
            const int cntB = (nb + stepB - 1) / stepB;

            uint64_t best_key = ~0ULL;
            #pragma unroll 1
            for (int c1 = 0; c1 < n_qcyc; ++c1) {
                if (c1 == c2) continue;
                const int offA = int(qoff[c1]), na = int(qlen[c1]);
                const int stepA = (na > 32) ? (na / 32) : 1;
                const int cntA = (na + stepA - 1) / stepA;
                const int tot = cntA * cntB;
                #pragma unroll 1
                for (int idx = tid; idx < tot; idx += 512) {
                    const int ia = idx / cntB;
                    const int ib = idx - ia * cntB;
                    const int i = ia * stepA;
                    const int j = ib * stepB;
                    const int i1 = (i + 1 == na) ? 0 : (i + 1);
                    const int j1 = (j + 1 == nb) ? 0 : (j + 1);
                    const int a0 = q_tail(qcyc[offA + i]);
                    const int a1 = q_head(qcyc[offA + i1]);
                    const int b0 = q_tail(qcyc[offB + j]);
                    const int b1 = q_head(qcyc[offB + j1]);
                    const int base = D_vtx(a0, a1) + D_vtx(b0, b1);
                    const int d0 = D_vtx(a0, b1) + D_vtx(b0, a1) - base;
                    const int d1 = D_vtx(a0, b0) + D_vtx(b1, a1) - base;
                    const uint64_t k0 = (uint64_t(d0 + 1024) << 36) | (uint64_t(c1) << 25) | (uint64_t(i) << 13) | (uint64_t(j) << 1) | 0ULL;
                    const uint64_t k1 = (uint64_t(d1 + 1024) << 36) | (uint64_t(c1) << 25) | (uint64_t(i) << 13) | (uint64_t(j) << 1) | 1ULL;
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
                for (int w = 1; w < 16; ++w) if (s.red_best[w] < win) win = s.red_best[w];
                const int bc1 = int((win >> 25) & 0x7FFu);
                const int bi  = int((win >> 13) & 0xFFFu);
                const int bj  = int((win >> 1)  & 0xFFFu);
                const int rev = int(win & 1u);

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
                                qtmp_c[out_p++] = qcyc[offB + idx] ^ 1u; // reverse quad orientation!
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
                for (int c = 0; c < new_nc; ++c) {
                    qoff[c] = s.queue[c];
                    qlen[c] = uint16_t(s.row_of[c]);
                }
                s.scalar[2] = new_nc;
            }
            __syncthreads();
            #pragma unroll 1
            for (int q = tid; q < kQuads; q += 512) qcyc[q] = qtmp_c[q];
            __syncthreads();
            n_qcyc = s.scalar[2];
        }
    }

    // 64-shift mod-256 quad rotation (puts worst 3->4 edges on the 16 dead 255->256 CTA boundaries!)
    #pragma unroll 1
    for (int q = tid; q < kQuads; q += 512) {
        s.vis[q] = uint8_t(D_vtx(q_tail(qcyc[q]), q_head(qcyc[(q + 1) & (kQuads - 1)])));
    }
    __syncthreads();

    uint32_t rot_key = 0u;
    if (tid < 64) {
        int b256 = 0;
        #pragma unroll
        for (int t = 0; t < 16; ++t) b256 += int(s.vis[(t * 64 + 63 + tid) & (kQuads - 1)]);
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
        const uint32_t win = (w0 >= w1) ? w0 : w1;
        s.scalar[5] = 63 - int(win & 255u);
    }
    __syncthreads();

    const int best_sh = s.scalar[5];
    // Write final 4096-element permutation (512 threads, 2 quads = 8 elements/thread -> uint2 coalesced!)
    #pragma unroll 1
    for (int q = tid; q < kQuads; q += 512) {
        const uint16_t e = qcyc[(q + best_sh) & (kQuads - 1)];
        const int qi = int(e >> 1);
        const int fl = int(e & 1u);
        uint16_t* dst = perm_out + q * 4;
        if (!fl) {
            dst[0] = s.quads[qi][0]; dst[1] = s.quads[qi][1];
            dst[2] = s.quads[qi][2]; dst[3] = s.quads[qi][3];
        } else {
            dst[0] = s.quads[qi][3]; dst[1] = s.quads[qi][2];
            dst[2] = s.quads[qi][1]; dst[3] = s.quads[qi][0];
        }
    }
}

// ── Host Configuration & Layer Launch Wrappers ──────────────────────────────

inline cudaError_t init_spauc_p4_attrs() {
    cudaError_t e = cudaFuncSetAttribute(
        bmma_dist4096_128x128_u8, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kBmmaSmem));
    if (e != cudaSuccess) return e;
    return cudaFuncSetAttribute(
        smem_spauc_p4, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kSpAucP4Smem));
}

inline cudaError_t launch_spauc_p4_layer(
    const int8_t* raw_w_layer,
    uint8_t* dist_buf,
    uint32_t* sp_edge,
    uint16_t* perm_out,
    cudaStream_t stream)
{
    bmma_dist4096_128x128_u8<<<528, 256, kBmmaSmem, stream>>>(raw_w_layer, dist_buf);
    cudaError_t e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    extract_top32_u8<<<512, 256, 0, stream>>>(dist_buf, sp_edge);
    e = cudaGetLastError();
    if (e != cudaSuccess) return e;

    smem_spauc_p4<<<1, 512, kSpAucP4Smem, stream>>>(dist_buf, sp_edge, perm_out);
    return cudaGetLastError();
}

inline cudaError_t launch_spauc_p4_all4(
    const int8_t* raw_w_all,
    uint8_t* dist_all,
    uint32_t* sp_all,
    uint16_t* perm_all,
    cudaStream_t stream,
    cudaEvent_t spauc_admitted = nullptr)
{
    // Keep each 16 MiB layer L2-resident between BMMA (4 exact waves on 132 SMs) and top-32 extract,
    // then run all 4 independent SMEM auctions concurrently in one 4-CTA launch.
    for (int l = 0; l < 4; ++l) {
        const int8_t* w_l = raw_w_all + size_t(l) * 4096u * 4096u;
        uint8_t* d_l = dist_all + size_t(l) * 4096u * 4096u;
        uint32_t* sp_l = sp_all + size_t(l) * size_t(kN) * kTopK;
        bmma_dist4096_128x128_u8<<<528, 256, kBmmaSmem, stream>>>(w_l, d_l);
        cudaError_t e = cudaGetLastError();
        if (e != cudaSuccess) return e;
        extract_top32_u8<<<512, 256, 0, stream>>>(d_l, sp_l);
        e = cudaGetLastError();
        if (e != cudaSuccess) return e;
    }
    if (spauc_admitted) {
        cudaLaunchAttribute attr{};
        attr.id = cudaLaunchAttributeLaunchCompletionEvent;
        attr.val.launchCompletionEvent.event = spauc_admitted;
        cudaLaunchConfig_t cfg{};
        cfg.gridDim = 4;
        cfg.blockDim = 512;
        cfg.dynamicSmemBytes = kSpAucP4Smem;
        cfg.stream = stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;
        return cudaLaunchKernelEx(&cfg, smem_spauc_p4, dist_all, sp_all, perm_all);
    }
    smem_spauc_p4<<<4, 512, kSpAucP4Smem, stream>>>(dist_all, sp_all, perm_all);
    return cudaGetLastError();
}


inline cudaError_t launch_spauc_p4_5layers(
    const int8_t* raw_w4,
    const int8_t* raw_w1t,
    uint8_t* dist5,
    uint32_t* sp5,
    uint16_t* perm5,
    cudaStream_t stream)
{
    for (int l = 0; l < 5; ++l) {
        const int8_t* w_l = (l < 4) ? (raw_w4 + size_t(l) * 4096u * 4096u) : raw_w1t;
        uint8_t* d_l = dist5 + size_t(l) * 4096u * 4096u;
        uint32_t* sp_l = sp5 + size_t(l) * size_t(kN) * kTopK;
        bmma_dist4096_128x128_u8<<<528, 256, kBmmaSmem, stream>>>(w_l, d_l);
        cudaError_t e = cudaGetLastError();
        if (e != cudaSuccess) return e;
        extract_top32_u8<<<512, 256, 0, stream>>>(d_l, sp_l);
        e = cudaGetLastError();
        if (e != cudaSuccess) return e;
    }
    smem_spauc_p4<<<5, 512, kSpAucP4Smem, stream>>>(dist5, sp5, perm5);
    return cudaGetLastError();
}

} // namespace tpow_spauc_p4
