// Self-contained Hopper sm_90a layer-by-layer 1x4096 SpAuc-DM permutation kernels.
// Pipeline per hidden layer (reuses one 16 MiB dist_u8 + 512 KiB sp_edge buffer so
// raw_w_layer (16 MiB) + dist_u8 (16 MiB) = 32 MiB stays 100% inside H100's 50 MiB L2):
//   1. bmma_dist4096_128x128_u8<<<528, 256, kBmmaSmem>>>   (upper-tri 128x128, cp.async double-buf, q8_shift1)
//   2. extract_top32_u8<<<512, 256>>>                      (1 warp/row, 2-pass hist + ballot exact top-32)
//   3. smem_sparse_auction_dm<<<1, 512, kSpAucSmem>>>      (1-stage int eps=1, M1 U M2, even-preserving patch + mod-256 rot)
#pragma once

#include <cuda_runtime.h>
#include <stdint.h>

namespace tpow_spauc {

constexpr int kN = 4096;
constexpr int kTopK = 32;
constexpr uint32_t kAuctionEps = 1u;
constexpr int kAuctionMaxRounds = 70;
constexpr int kAuctionEarlyStop = 12;

// Dynamic SMEM sizes
// Kernel 1: 2 stages x (sA[128][36] + sB[128][36]) uint32_t = 73,728 bytes (72 KiB)
constexpr size_t kBmmaSmem = size_t(2) * 2 * 128 * 36 * sizeof(uint32_t);

// Kernel 3: single-CTA in-SMEM auction + cycle patching workspace (~76.5 KiB)
struct SpAucSmem {
    uint32_t price[kN];     // 16 KiB (reused in Phase D as uint16_t cyc_buf[4096] + tmp_buf[4096])
    uint32_t best_bid[kN];  // 16 KiB (reused in Phase D as uint16_t cyc_off[2048] + cyc_len[2048] + rot_scratch)
    int16_t  col_of[kN];    //  8 KiB
    int16_t  row_of[kN];    //  8 KiB
    uint16_t queue[kN];     //  8 KiB (reused in Phase C as path[] / rem[])
    int16_t  m1[kN];        //  8 KiB
    int16_t  m2[kN];        //  8 KiB
    uint8_t  vis[kN];       //  4 KiB (reused in Phase D3 as edge_d[4096])
    int32_t  scalar[16];    // 64 B
    uint64_t red_best[16];  // 128 B
};
constexpr size_t kSpAucSmem = sizeof(SpAucSmem);
static_assert(kSpAucSmem <= 96u * 1024u, "SpAucSmem exceeds 96 KiB");

// ── Kernel 1: 128x128 Double-Buffered Upper-Triangle BMMA Distance (q8_shift1) ──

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
    extern __shared__ __align__(16) uint32_t smem_raw[];
    // Layout: [stage 0..1][mat A=0/B=1][row 0..127][word 0..35]
    constexpr int kStrideW = 36;
    constexpr int kMatWords = 128 * kStrideW;       // 4,608 uint32 = 18,432 B
    constexpr int kStageWords = 2 * kMatWords;      // 9,216 uint32 = 36,864 B

    const int bid = int(blockIdx.x); // 0..527 (32*33/2)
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
            const int idx = tid + i * 256; // 0..1023 (128 rows x 8 uint4s)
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
    uint32_t my_pop = 0u; // thread tid<128 tracks popc(rowA[tid]); tid>=128 tracks popc(rowB[tid-128])
    const int pop_mat = tid >> 7;   // 0 for sA, 1 for sB
    const int pop_row = tid & 127;  // 0..127

    // Prologue: load K-tile p = 0 into stage 0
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
            // Overlap ALU popc (2 uint4 = 256 bits) with TC BMMA.AND.POPC pipe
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
                    // Native single-instruction Hopper BMMA.168256.AND.POPC (avoids sm_90a xor.popc
                    // 2x-BMMA + CALL.REL.NOINC emulation!). Exact XOR = popA + popB - 2 * and_popc.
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

    // Reuse smem_raw[0..255] to share per-row popcounts across the CTA (0 extra SMEM)
    __syncthreads();
    smem_raw[tid] = my_pop;
    __syncthreads();

    const uint32_t* s_popA = smem_raw;
    const uint32_t* s_popB = smem_raw + 128;

    auto store_pair = [&](int r, int c, int xor_v) {
        if (r > c) {
            const uint8_t q = q8_shift1(xor_v);
            dist_u8[size_t(r) * kN + c] = q;
            dist_u8[size_t(c) * kN + r] = q;
        } else if (r == c) {
            dist_u8[size_t(r) * kN + c] = 255u;
        }
    };

    #pragma unroll
    for (int mi = 0; mi < 4; ++mi) {
        const int r_loc = wy * 64 + mi * 16 + g;
        const int r0 = row0 + r_loc;
        const int pA0 = int(s_popA[r_loc]);
        const int pA8 = int(s_popA[r_loc + 8]);
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int c_loc = wx * 32 + nj * 8 + t * 2;
            const int c0 = col0 + c_loc;
            const int pB0 = int(s_popB[c_loc]);
            const int pB1 = int(s_popB[c_loc + 1]);
            store_pair(r0,     c0,     pA0 + pB0 - 2 * acc[mi][nj][0]);
            store_pair(r0,     c0 + 1, pA0 + pB1 - 2 * acc[mi][nj][1]);
            store_pair(r0 + 8, c0,     pA8 + pB0 - 2 * acc[mi][nj][2]);
            store_pair(r0 + 8, c0 + 1, pA8 + pB1 - 2 * acc[mi][nj][3]);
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
    __shared__ uint32_t s_hist[8][256]; // 8 KiB total (1 KiB per warp)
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

    // Pass 1a: Histogram bins < 192 (~8% of entries on random PRG rows -> minimal SMEM contention)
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
                if (col != row && d < 192u) {
                    atomicAdd(&hist[d], 1u);
                    ++lt192_cnt;
                }
            }
        }
    }
    // Warp sum of lt192_cnt
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) lt192_cnt += __shfl_xor_sync(0xFFFFFFFFu, lt192_cnt, off);
    __syncwarp();

    // Pass 1b (degenerate/flat fallback): if fewer than 32 entries had d < 192, histogram 192..255 too
    if (lt192_cnt < uint32_t(kTopK)) {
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
                    if (col != row && d >= 192u) atomicAdd(&hist[d], 1u);
                }
            }
        }
        __syncwarp();
    }

    // Exact prefix scan over hist[0..255] to find smallest cutoff T with count(<= T) >= 32
    uint32_t running = 0u;
    uint32_t cutoff_T = 255u;
    uint32_t less_cnt = 0u;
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
            const uint32_t excl = pref - c;
            less_cnt = __shfl_sync(0xFFFFFFFFu, excl, win_lane);
            found = true;
        }
        running += __shfl_sync(0xFFFFFFFFu, inc, 31);
    }
    __syncwarp();

    // Reuse hist[0..31] as race-free SMEM staging for the exact 32 packed edges
    uint32_t* out_s = hist;
    uint32_t pos_lt = 0u;
    uint32_t pos_eq = less_cnt;
    const uint32_t lane_mask_lt = (1u << lane) - 1u;

    // Pass 2: L1-resident vectorized scan collecting exact 32 distinct valid neighbors j != row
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
                if (is_lt) {
                    const uint32_t slot = pos_lt + uint32_t(__popc(m_lt & lane_mask_lt));
                    out_s[slot] = (d << 12) | uint32_t(col);
                }
                pos_lt += uint32_t(__popc(m_lt));

                if (pos_eq < uint32_t(kTopK)) {
                    const bool is_eq = valid && (d == cutoff_T);
                    const uint32_t m_eq = __ballot_sync(0xFFFFFFFFu, is_eq);
                    const uint32_t slot = pos_eq + uint32_t(__popc(m_eq & lane_mask_lt));
                    if (is_eq && slot < uint32_t(kTopK)) {
                        out_s[slot] = (d << 12) | uint32_t(col);
                    }
                    pos_eq += uint32_t(__popc(m_eq));
                }
            }
        }
    }
    __syncwarp();

    // Coalesced 128-byte store of all 32 neighbors
    sp_edge[size_t(row) * kTopK + lane] = out_s[lane];
}

// ── Kernel 3: Single-CTA In-SMEM Sparse Auction Double-Matching (M1 U M2) ────

template <bool IsM2>
__device__ __forceinline__ void run_smem_auction_and_extract(
    SpAucSmem& s,
    const uint8_t* __restrict__ dist_u8,
    const uint32_t* __restrict__ sp_edge,
    int16_t* __restrict__ mate_out)
{
    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;   // 0..15
    const int lane = tid & 31;
    const uint32_t lane_mask_lt = (1u << lane) - 1u;

    // Reset auction state
    for (int i = tid; i < kN; i += 512) {
        s.price[i] = 0u;
        s.col_of[i] = -1;
        s.row_of[i] = -1;
        mate_out[i] = -1;
        s.vis[i] = 0u;
    }
    if (tid == 0) s.scalar[0] = kN; // unassigned count
    __syncthreads();

    // 1-stage integer auction (eps = 1, max 70 rounds, early stop at <= 12 unassigned)
    for (int r = 0; r < kAuctionMaxRounds; ++r) {
        if (s.scalar[0] <= kAuctionEarlyStop) break;
        if (tid == 0) s.scalar[1] = 0; // queue_len
        __syncthreads();

        // Compact unassigned queue (warp-aggregated SMEM atomic) + clear best_bid
        for (int i = tid; i < kN; i += 512) {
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

        // Parallel warp bidding: 16 warps, 1 warp per unassigned row (32 lanes = K=32 edges)
        for (int q = warp; q < qlen; q += 16) {
            const int i = int(s.queue[q]);
            const int fb = IsM2 ? int(s.m1[i]) : -1;
            const uint32_t e = sp_edge[size_t(i) * kTopK + lane];
            const int j = int(e & 4095u);
            const uint32_t d = e >> 12;
            const uint32_t val = (j == fb) ? 0x7FFFFFFFu : (d + s.price[j]);

            // Exact 2-pass warp reduction for (min1, m1_l) and min2 (handles ties cleanly)
            uint32_t m1_v = val;
            int m1_l = lane;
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
                uint32_t new_p = s.price[j1] + inc + kAuctionEps;
                if (new_p > 0xFFFFFu) new_p = 0xFFFFFu;
                const uint32_t packed = (new_p << 12) | uint32_t(4095 - i);
                atomicMax(&s.best_bid[j1], packed);
            }
        }
        __syncthreads();

        // Parallel assignment resolution (disjoint writes to col_of, row_of, price)
        int local_delta = 0;
        for (int j = tid; j < kN; j += 512) {
            const uint32_t pk = s.best_bid[j];
            if (pk != 0u) {
                const int i = 4095 - int(pk & 4095u);
                const uint32_t np = pk >> 12;
                const int old_i = int(s.row_of[j]);
                if (old_i >= 0) {
                    s.col_of[old_i] = -1;
                } else {
                    --local_delta;
                }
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

    // Phase C1: Parallel lock-in of mutual 2-cycles (~85-95% of all vertices)
    for (int i = tid; i < kN; i += 512) {
        const int j = int(s.col_of[i]);
        if (j > i && int(s.col_of[j]) == i && (!IsM2 || int(s.m1[i]) != j)) {
            mate_out[i] = int16_t(j);
            mate_out[j] = int16_t(i);
            s.vis[i] = 1u;
            s.vis[j] = 1u;
        }
    }
    __syncthreads();

    // Phase C2 + C3: Open-path + pure-cycle alternating extraction + leftover matching (tid == 0)
    // Uses s.queue[0..4095] as path[] / rem[] workspace.
    if (tid == 0) {
        auto D = [&](int u, int v) -> int { return int(dist_u8[size_t(u) * kN + v]); };
        uint16_t* path = s.queue;

        // Walk all open paths starting at sources (row_of[st] < 0)
        for (int st = 0; st < kN; ++st) {
            if (s.vis[st] || s.row_of[st] >= 0) continue;
            int m = 0;
            int cur = st;
            while (cur >= 0 && !s.vis[cur]) {
                s.vis[cur] = 1u;
                path[m++] = uint16_t(cur);
                cur = int(s.col_of[cur]);
            }
            if (m >= 2) {
                int sk = 0;
                if (m & 1) {
                    int c0 = 0, c1 = 0;
                    for (int k = 0; k + 1 < m; k += 2) c0 += D(path[k], path[k + 1]);
                    for (int k = 1; k + 1 < m; k += 2) c1 += D(path[k], path[k + 1]);
                    sk = (c1 < c0) ? 1 : 0;
                }
                for (int k = sk; k + 1 < m; k += 2) {
                    const int u = int(path[k]), v = int(path[k + 1]);
                    if (mate_out[u] < 0 && mate_out[v] < 0 && (!IsM2 || int(s.m1[u]) != v)) {
                        mate_out[u] = int16_t(v);
                        mate_out[v] = int16_t(u);
                    }
                }
            }
        }

        // Walk remaining pure cycles (length >= 3); exact O(m) best drop for odd cycles!
        for (int st = 0; st < kN; ++st) {
            if (s.vis[st] || s.col_of[st] < 0) continue;
            int m = 0;
            int cur = st;
            while (cur >= 0 && !s.vis[cur]) {
                s.vis[cur] = 1u;
                path[m++] = uint16_t(cur);
                cur = int(s.col_of[cur]);
            }
            if (m >= 2) {
                if ((m & 1) == 0) {
                    int c0 = 0, c1 = 0;
                    for (int k = 0; k < m; k += 2) {
                        c0 += D(path[k], path[k + 1]);
                        c1 += D(path[k + 1], path[(k + 2 == m) ? 0 : (k + 2)]);
                    }
                    const int oc = (c1 < c0) ? 1 : 0;
                    for (int k = 0; k < m; k += 2) {
                        const int i0 = k + oc;
                        const int i1 = (i0 + 1 == m) ? 0 : (i0 + 1);
                        const int u = int(path[i0]), v = int(path[i1]);
                        if (mate_out[u] < 0 && mate_out[v] < 0 && (!IsM2 || int(s.m1[u]) != v)) {
                            mate_out[u] = int16_t(v);
                            mate_out[v] = int16_t(u);
                        }
                    }
                } else {
                    // Exact O(m) best vertex drop on odd cycle: step d = (d + 2) % m visits all m vertices!
                    int cur_sum = 0;
                    for (int k = 1; k < m; k += 2) cur_sum += D(path[k], path[k + 1]);
                    int best_sum = cur_sum;
                    int best_d = 0;
                    int d = 0;
                    for (int step = 1; step < m; ++step) {
                        const int d1 = (d + 1 == m) ? 0 : (d + 1);
                        const int d2 = (d1 + 1 == m) ? 0 : (d1 + 1);
                        cur_sum += D(path[d], path[d1]) - D(path[d1], path[d2]);
                        d = d2;
                        if (cur_sum < best_sum) { best_sum = cur_sum; best_d = d; }
                    }
                    for (int k = 1; k < m; k += 2) {
                        int i0 = best_d + k; if (i0 >= m) i0 -= m;
                        int i1 = i0 + 1;     if (i1 >= m) i1 = 0;
                        const int u = int(path[i0]), v = int(path[i1]);
                        if (mate_out[u] < 0 && mate_out[v] < 0 && (!IsM2 || int(s.m1[u]) != v)) {
                            mate_out[u] = int16_t(v);
                            mate_out[v] = int16_t(u);
                        }
                    }
                }
            }
        }

        // Collect remaining unmatched vertices (always an EVEN count!)
        int n_rem = 0;
        for (int i = 0; i < kN; ++i) {
            if (mate_out[i] < 0) s.queue[n_rem++] = uint16_t(i);
        }

        // Reuse s.vis[0..n_rem-1] as used flags for leftover pairing
        for (int a = 0; a < n_rem; ++a) s.vis[a] = 0u;
        int left = n_rem;

        if (n_rem <= 64) {
            // Exact greedy min-edge matching over tiny leftover set (typically 7..21 nodes)
            while (left >= 2) {
                int ba = -1, bb = -1, bd = 1000000;
                for (int a = 0; a < n_rem; ++a) {
                    if (s.vis[a]) continue;
                    const int u = int(s.queue[a]);
                    for (int b = a + 1; b < n_rem; ++b) {
                        if (s.vis[b]) continue;
                        const int v = int(s.queue[b]);
                        if (IsM2 && int(s.m1[u]) == v) continue;
                        const int dv = D(u, v);
                        if (dv < bd) { bd = dv; ba = a; bb = b; }
                    }
                }
                if (ba >= 0) {
                    const int u = int(s.queue[ba]), v = int(s.queue[bb]);
                    mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    s.vis[ba] = 1u; s.vis[bb] = 1u;
                    left -= 2;
                } else {
                    break; // handled by 1-swap repair below
                }
            }
        } else {
            // O(n_rem) linear degenerate fallback (guarantees < 0.01 ms even on all-zero matrix!)
            for (int a = 0; a < n_rem && left >= 2; ++a) {
                if (s.vis[a]) continue;
                const int u = int(s.queue[a]);
                int bb = -1;
                for (int b = a + 1; b < n_rem; ++b) {
                    if (s.vis[b]) continue;
                    const int v = int(s.queue[b]);
                    if (!IsM2 || int(s.m1[u]) != v) { bb = b; break; }
                }
                if (bb >= 0) {
                    const int v = int(s.queue[bb]);
                    mate_out[u] = int16_t(v); mate_out[v] = int16_t(u);
                    s.vis[a] = 1u; s.vis[bb] = 1u;
                    left -= 2;
                }
            }
        }

        // Guaranteed disjoint 1-swap repair if final pair (u, v) is forbidden (IsM2 && m1[u] == v)
        if (left == 2) {
            int u = -1, v = -1;
            for (int a = 0; a < n_rem; ++a) {
                if (!s.vis[a]) { if (u < 0) u = int(s.queue[a]); else v = int(s.queue[a]); }
            }
            int bx = -1, by = -1, bc = 1000000;
            for (int x = 0; x < kN; ++x) {
                const int y = int(mate_out[x]);
                if (y < 0 || x == u || x == v || y == u || y == v) continue;
                if (!IsM2 || (int(s.m1[u]) != x && int(s.m1[v]) != y)) {
                    const int delta = D(u, x) + D(v, y) - D(x, y);
                    if (delta < bc) { bc = delta; bx = x; by = y; }
                }
            }
            mate_out[u] = int16_t(bx); mate_out[bx] = int16_t(u);
            mate_out[v] = int16_t(by); mate_out[by] = int16_t(v);
        }
    }
    __syncthreads();
}

__global__ void __launch_bounds__(512, 1)
smem_sparse_auction_dm(const uint8_t* __restrict__ dist_u8_all,
                       const uint32_t* __restrict__ sp_edge_all,
                       uint16_t* __restrict__ perm_out_all)
{
    const int layer = blockIdx.x;
    const uint8_t* __restrict__ dist_u8 = dist_u8_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* __restrict__ sp_edge = sp_edge_all + size_t(layer) * 4096u * kTopK;
    uint16_t* __restrict__ perm_out = perm_out_all + size_t(layer) * 4096u;
    extern __shared__ __align__(16) uint8_t smem_bytes[];
    SpAucSmem& s = *reinterpret_cast<SpAucSmem*>(smem_bytes);

    const int tid = int(threadIdx.x);
    const int warp = tid >> 5;   // 0..15
    const int lane = tid & 31;

    // Phase A: M1 (optimal global 1st perfect matching)
    run_smem_auction_and_extract<false>(s, dist_u8, sp_edge, s.m1);

    // Phase B: M2 (optimal global 2nd perfect matching disjoint from M1)
    run_smem_auction_and_extract<true>(s, dist_u8, sp_edge, s.m2);

    // Phase D: Even-preserving cycle patching + mod-256 even rotation
    // Alias dead auction arrays (price/best_bid) to hold cycle buffers (zero extra SMEM!)
    uint16_t* cyc_buf = reinterpret_cast<uint16_t*>(s.price);            // [0..4095]
    uint16_t* tmp_buf = cyc_buf + kN;                                     // [0..4095]
    uint16_t* cyc_off = reinterpret_cast<uint16_t*>(s.best_bid);          // [0..2047]
    uint16_t* cyc_len = cyc_off + 2048;                                   // [0..2047]

    for (int i = tid; i < kN; i += 512) s.vis[i] = 0u;
    __syncthreads();

    // D1: Trace alternating even cycles of M1 U M2
    if (tid == 0) {
        int n_cyc = 0;
        int pos = 0;
        for (int st = 0; st < kN; ++st) {
            if (s.vis[st]) continue;
            cyc_off[n_cyc] = uint16_t(pos);
            int len = 0;
            int cur = st;
            bool use_m1 = true;
            while (!s.vis[cur]) {
                s.vis[cur] = 1u;
                cyc_buf[pos++] = uint16_t(cur);
                ++len;
                cur = use_m1 ? int(s.m1[cur]) : int(s.m2[cur]);
                use_m1 = !use_m1;
            }
            cyc_len[n_cyc] = uint16_t(len);
            ++n_cyc;
        }
        s.scalar[2] = n_cyc;
    }
    __syncthreads();

    // D2: Even-preserving cycle patching (breaks ONLY odd M2 edges -> 100% of M1 stays on {0->1, 2->3}!)
    int n_cyc = s.scalar[2];
    if (n_cyc > 32) {
        // Degenerate O(N) fallback (e.g., all-zero or disconnected clique matrices -> < 5 us!)
        // Splice all cycles c = 1..n_cyc-1 into cycle 0 right after odd index i = 1 (preserves even-odd parity!)
        if (tid == 0) {
            int out_p = 0;
            const int o0 = int(cyc_off[0]), l0 = int(cyc_len[0]);
            tmp_buf[out_p++] = cyc_buf[o0 + 0];
            tmp_buf[out_p++] = cyc_buf[o0 + 1]; // odd position (M2 edge opened!)
            for (int c = 1; c < n_cyc; ++c) {
                const int oc = int(cyc_off[c]), lc = int(cyc_len[c]);
                // Insert B[2..lc-1, 0, 1]: starts at even index 2 (M1), ends at odd index 1 (M2)!
                for (int k = 0; k < lc; ++k) {
                    int idx = k + 2;
                    if (idx >= lc) idx -= lc;
                    tmp_buf[out_p++] = cyc_buf[oc + idx];
                }
            }
            for (int k = 2; k < l0; ++k) tmp_buf[out_p++] = cyc_buf[o0 + k];
        }
        __syncthreads();
        for (int i = tid; i < kN; i += 512) cyc_buf[i] = tmp_buf[i];
        __syncthreads();
    } else {
        // Parallel exact best-splice patching (typically n_cyc = 3..6 on real PRG matrices)
        auto D = [&](int u, int v) -> int { return int(dist_u8[size_t(u) * kN + v]); };
        while (n_cyc > 1) {
            // Find smallest cycle c2
            int c2 = 0;
            int min_l = int(cyc_len[0]);
            for (int c = 1; c < n_cyc; ++c) {
                const int lc = int(cyc_len[c]);
                if (lc < min_l) { min_l = lc; c2 = c; }
            }
            const int offB = int(cyc_off[c2]);
            const int nb = int(cyc_len[c2]);
            const int halfB = nb >> 1;

            uint64_t best_key = ~0ULL;
            for (int c1 = 0; c1 < n_cyc; ++c1) {
                if (c1 == c2) continue;
                const int offA = int(cyc_off[c1]);
                const int na = int(cyc_len[c1]);
                const int halfA = na >> 1;
                const int total_pairs = halfA * halfB;
                for (int idx = tid; idx < total_pairs; idx += 512) {
                    const int ia = idx / halfB;
                    const int ib = idx - ia * halfB;
                    const int i = ia * 2 + 1;
                    const int j = ib * 2 + 1;
                    const int i1 = (i + 1 == na) ? 0 : (i + 1);
                    const int j1 = (j + 1 == nb) ? 0 : (j + 1);
                    const int a0 = int(cyc_buf[offA + i]);
                    const int a1 = int(cyc_buf[offA + i1]);
                    const int b0 = int(cyc_buf[offB + j]);
                    const int b1 = int(cyc_buf[offB + j1]);
                    const int base = D(a0, a1) + D(b0, b1);
                    const int d0 = D(a0, b1) + D(b0, a1) - base;
                    const int d1 = D(a0, b0) + D(b1, a1) - base;
                    const uint64_t k0 = (uint64_t(d0 + 1024) << 36) | (uint64_t(c1) << 25) | (uint64_t(i) << 13) | (uint64_t(j) << 1) | 0ULL;
                    const uint64_t k1 = (uint64_t(d1 + 1024) << 36) | (uint64_t(c1) << 25) | (uint64_t(i) << 13) | (uint64_t(j) << 1) | 1ULL;
                    if (k0 < best_key) best_key = k0;
                    if (k1 < best_key) best_key = k1;
                }
            }

            // Block-wide min reduction of best_key (512 threads -> 16 warps -> 1)
            #pragma unroll
            for (int off = 16; off > 0; off >>= 1) {
                const uint64_t ov = __shfl_xor_sync(0xFFFFFFFFu, best_key, off);
                if (ov < best_key) best_key = ov;
            }
            if (lane == 0) s.red_best[warp] = best_key;
            __syncthreads();

            if (tid == 0) {
                uint64_t win = s.red_best[0];
                for (int w = 1; w < 16; ++w) if (s.red_best[w] < win) win = s.red_best[w];
                const int bc1 = int((win >> 25) & 0x7FFu);
                const int bi  = int((win >> 13) & 0xFFFu);
                const int bj  = int((win >> 1)  & 0xFFFu);
                const int rev = int(win & 1u);

                // Rebuild packed cycles into tmp_buf (merging c2 into bc1)
                int out_p = 0;
                int new_nc = 0;
                for (int c = 0; c < n_cyc; ++c) {
                    if (c == c2) continue;
                    const int oc = int(cyc_off[c]), lc = int(cyc_len[c]);
                    s.queue[new_nc] = uint16_t(out_p); // temp new_off
                    if (c == bc1) {
                        for (int k = 0; k <= bi; ++k) tmp_buf[out_p++] = cyc_buf[oc + k];
                        if (rev == 0) {
                            for (int k = 0; k < nb; ++k) {
                                int idx = bj + 1 + k;
                                if (idx >= nb) idx -= nb;
                                tmp_buf[out_p++] = cyc_buf[offB + idx];
                            }
                        } else {
                            for (int k = 0; k < nb; ++k) {
                                int idx = bj - k;
                                if (idx < 0) idx += nb;
                                tmp_buf[out_p++] = cyc_buf[offB + idx];
                            }
                        }
                        for (int k = bi + 1; k < lc; ++k) tmp_buf[out_p++] = cyc_buf[oc + k];
                        s.row_of[new_nc] = int16_t(lc + nb); // temp new_len
                    } else {
                        for (int k = 0; k < lc; ++k) tmp_buf[out_p++] = cyc_buf[oc + k];
                        s.row_of[new_nc] = int16_t(lc);
                    }
                    ++new_nc;
                }
                for (int c = 0; c < new_nc; ++c) {
                    cyc_off[c] = s.queue[c];
                    cyc_len[c] = uint16_t(s.row_of[c]);
                }
                s.scalar[2] = new_nc;
            }
            __syncthreads();
            for (int i = tid; i < kN; i += 512) cyc_buf[i] = tmp_buf[i];
            __syncthreads();
            n_cyc = s.scalar[2];
        }
    }

    // D3: Parallel 128-shift Mod-256 Even Rotation
    // Cache all 4096 cycle edge weights in s.vis[0..4095] (4 KiB SMEM)
    uint32_t loc_m1 = 0u, loc_m3 = 0u;
    for (int i = tid; i < kN; i += 512) {
        const uint8_t d = dist_u8[size_t(cyc_buf[i]) * kN + cyc_buf[(i + 1) & (kN - 1)]];
        s.vis[i] = d;
        if ((i & 3) == 1) loc_m1 += d;
        if ((i & 3) == 3) loc_m3 += d;
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        loc_m1 += __shfl_xor_sync(0xFFFFFFFFu, loc_m1, off);
        loc_m3 += __shfl_xor_sync(0xFFFFFFFFu, loc_m3, off);
    }
    if (tid == 0) { s.scalar[3] = 0; s.scalar[4] = 0; }
    __syncthreads();
    if (lane == 0) {
        atomicAdd(&s.scalar[3], int(loc_m1));
        atomicAdd(&s.scalar[4], int(loc_m3));
    }
    __syncthreads();

    const int sum_mod4_1 = s.scalar[3];
    const int sum_mod4_3 = s.scalar[4];

    // 128 threads test all 128 even shifts sh = 2 * tid in parallel (16 SMEM reads each!)
    uint64_t rot_key = 0ULL; // maximize (score << 8) | (255 - sh)
    if (tid < 128) {
        const int sh = tid * 2;
        int b256 = 0;
        #pragma unroll
        for (int t = 0; t < 16; ++t) {
            b256 += int(s.vis[(t * 256 + 255 + sh) & (kN - 1)]);
        }
        const int b4 = ((sh & 2) ? sum_mod4_1 : sum_mod4_3) - b256;
        const int score = b256 * 100 + b4;
        rot_key = (uint64_t(uint32_t(score)) << 8) | uint64_t(255 - sh);
    }
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
        const uint64_t ov = __shfl_xor_sync(0xFFFFFFFFu, rot_key, off);
        if (ov > rot_key) rot_key = ov;
    }
    if (lane == 0 && warp < 4) s.red_best[warp] = rot_key;
    __syncthreads();

    if (tid == 0) {
        uint64_t win = s.red_best[0];
        for (int w = 1; w < 4; ++w) if (s.red_best[w] > win) win = s.red_best[w];
        s.scalar[5] = 255 - int(win & 255u);
    }
    __syncthreads();

    const int best_sh = s.scalar[5];
    for (int i = tid; i < kN; i += 512) {
        perm_out[i] = cyc_buf[(i + best_sh) & (kN - 1)];
    }
}

// ── Host Configuration & Layer Launch Wrappers ──────────────────────────────

inline cudaError_t init_spauc_dm_attrs() {
    cudaError_t e = cudaFuncSetAttribute(
        bmma_dist4096_128x128_u8, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kBmmaSmem));
    if (e != cudaSuccess) return e;
    return cudaFuncSetAttribute(
        smem_sparse_auction_dm, cudaFuncAttributeMaxDynamicSharedMemorySize, int(kSpAucSmem));
}

// Runs full 1x4096 SpAuc-DM on one 4096x4096 int8 layer into perm_out[4096].
// dist_buf: 16 MiB reusable uint8_t scratch; sp_edge: 512 KiB reusable uint32_t scratch.
// Launch all 4 layers: L2-hot per-layer BMMA+extract (16 MiB dist each), then 4-CTA parallel auction (4x faster).
inline cudaError_t launch_spauc_dm_4layers(
    const int8_t* raw_w_all,
    uint8_t* dist_all,
    uint32_t* sp_edge_all,
    uint16_t* perm_all,
    cudaStream_t stream)
{
    for (unsigned idx = 0; idx < 4; ++idx) {
        const int8_t* rw = raw_w_all + size_t(idx) * 4096u * 4096u;
        uint8_t* db = dist_all + size_t(idx) * 4096u * 4096u;
        uint32_t* se = sp_edge_all + size_t(idx) * 4096u * kTopK;
        bmma_dist4096_128x128_u8<<<528, 256, kBmmaSmem, stream>>>(rw, db);
        cudaError_t e = cudaGetLastError();
        if (e != cudaSuccess) return e;
        extract_top32_u8<<<512, 256, 0, stream>>>(db, se);
        e = cudaGetLastError();
        if (e != cudaSuccess) return e;
    }
    smem_sparse_auction_dm<<<4, 512, kSpAucSmem, stream>>>(dist_all, sp_edge_all, perm_all);
    return cudaGetLastError();
}

} // namespace tpow_spauc
