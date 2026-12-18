#pragma once
// H-P Step 2: JIT L0(it+2) 17th-Stage inside L1 + 4-Slot 24 MiB (+ tail) .wb L2 Ring
// + Combined Inter-Batch digest(b-1) + X_raw(b+1) Kernel.
//
// SMEM layout inside Stage 1 (kStageBytes = 114,688 B; total kSmem = 231,488 B <= 232,448 B):
//   Stage 1 X_0 [0,      24,576): L0 X_raw (192x64 SW64 = 12,288 B at +0)
//                                 L0 b_0   (256x4       =  1,024 B at +16,384)
//   Stage 1 W_0 [24,576, 57,344): UNTOUCHED (L1 t=1 W KREUSE preserved!)
//   Stage 1 X_1 [57,344, 81,920): L0 W_0   (256x64 SW64 = 16,384 B at +57,344)
//   Stage 1 W_1 [81,920,114,688): UNTOUCHED (L1 t=1 W KREUSE preserved!)
//
// Cache policy invariants:
//   - L0 writes to x_ring use st.global.wb.v4.u32 (NO .cs, NO evict_first).
//   - L1 reads from x_ring use L2::evict_last or L2::evict_normal (NO evict_first).
//   - Optional TPOW_L0_DISCARD=1 invalidates each row-tile with discard.global.L2
//     strictly after the 16th reader, gated by discard_done before L0 overwrite.

#include <cuda.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdint>
#include <utility>

#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"

#ifndef TPOW_JIT_L0L1
#define TPOW_JIT_L0L1 1
#endif
#ifndef TPOW_L0_DISCARD
#define TPOW_L0_DISCARD 0
#endif
#ifndef TPOW_L0_USE_EVICT_LAST
#define TPOW_L0_USE_EVICT_LAST 1
#endif
#ifndef TPOW_L0_MAX_WAIT_ITERS
#define TPOW_L0_MAX_WAIT_ITERS (1u << 23)
#endif
#ifndef TPOW_INTERBATCH_ZERO
#define TPOW_INTERBATCH_ZERO 1
#endif
#ifndef TPOW_XRAW_BLKS_PER_THR
#define TPOW_XRAW_BLKS_PER_THR 8
#endif

namespace tpow_l0_ring {

using namespace tpow_schedule;

// 128-byte (32 x uint32_t) padded sync_buf offsets to avoid L2 atomic false sharing.
constexpr unsigned kSyncStride         = 32u;
constexpr unsigned kReadyL0Off         = 0u;
constexpr unsigned kConsumedOff        = kReadyL0Off + kMainRingRows * kSyncStride;
constexpr unsigned kTailReadyL0Off     = kConsumedOff + kMainRingRows * kSyncStride;
constexpr unsigned kTailConsumedOff    = kTailReadyL0Off + kTailRingRowsMax * kSyncStride;
constexpr unsigned kDiscardDoneOff     = kTailConsumedOff + unsigned(TPOW_TAIL_SLOTS) * kSyncStride;
constexpr unsigned kTailDiscardDoneOff = kDiscardDoneOff + kMainRingRows * kSyncStride;
constexpr unsigned kAliveStateOff      = kTailDiscardDoneOff + unsigned(TPOW_TAIL_SLOTS) * kSyncStride;
constexpr unsigned kAbortOff           = kAliveStateOff + kSyncStride;
constexpr unsigned kSyncGridWords      = kAbortOff + kSyncStride;
constexpr unsigned kStickyAbortOff     = kSyncGridWords;
constexpr unsigned kSyncTotalWords     = kStickyAbortOff + kSyncStride;
constexpr uint32_t kAbortBit           = 0x80000000u;

// Stage 1 sub-offsets for the 17th (L0) stage. Strictly disjoint from Stage 1's W_0/W_1.
constexpr unsigned kL0XOff = 0u;
constexpr unsigned kL0BOff = 16384u;
constexpr unsigned kL0WOff = kPanelBytes; // 57,344 (Stage 1 X_1)
constexpr unsigned kL0XBytes = 192u * 64u;
constexpr unsigned kL0WBytes = 256u * 64u;
constexpr unsigned kL0BBytes = 256u * 4u;
constexpr unsigned kL0TxBytes = kL0XBytes + kL0WBytes + kL0BBytes; // 29,696 B
static_assert(kL0XOff + kL0XBytes <= kL0BOff);
static_assert(kL0BOff + kL0BBytes <= kXBytes);
static_assert(kL0WOff + kL0WBytes <= kPanelBytes + kXBytes);
static_assert((kL0XOff & 1023u) == 0u && (kL0BOff & 1023u) == 0u && (kL0WOff & 1023u) == 0u);

// Single __grid_constant__ argument struct: zero extra GPRs kept live across L1's k-loop.
struct L0L1Args {
    const int8_t*   x_raw;
    const int8_t*   w0_sw64;
    const uint32_t* b0;
    int8_t*         x_ring;
    const int8_t*   w1;
    const uint32_t* b1;
    int8_t*         y1;
    uint32_t*       sync_buf;
    unsigned        steps;
    unsigned        max_wait_iters;
};

__device__ __forceinline__ uint64_t desc_sw64(unsigned smem_addr) {
    return (2ull << 62) | (32ull << 32) | (1ull << 16) | (uint64_t(smem_addr) >> 4);
}

template<size_t... I>
__device__ __forceinline__ void mma_l0_dispatch(uint64_t a, uint64_t b, uint32_t* c, bool add,
                                                std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ void mma_l0_s8s8(uint64_t a, uint64_t b, uint32_t* c, bool add) {
    mma_l0_dispatch(a, b, c, add, std::make_index_sequence<128>{});
}

// Bounded acquire wait on a monotonic L2 sync counter.
// Returns true on success; on post-admission timeout/abort, latches kAbortOff & kStickyAbortOff
// and returns false WITHOUT calling trap; (so the CUDA context is never poisoned).
__device__ __forceinline__ bool wait_sync_ge(const uint32_t* ptr, uint32_t target,
                                             uint32_t* sync_buf, unsigned max_wait_iters) {
    uint32_t v;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(ptr) : "memory");
    if (v >= target) return true;
    unsigned spins = 0u;
    do {
        if ((spins & 1023u) == 0u) {
            uint32_t ab;
            asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(ab) : "l"(sync_buf + kAbortOff) : "memory");
            if (ab) return false;
        }
        if (++spins >= max_wait_iters) {
            asm volatile("st.relaxed.gpu.global.u32 [%0], 1;" :: "l"(sync_buf + kAbortOff) : "memory");
            asm volatile("st.relaxed.gpu.global.u32 [%0], 1;" :: "l"(sync_buf + kStickyAbortOff) : "memory");
            return false;
        }
        asm volatile("nanosleep.u32 64;" ::: "memory");
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(ptr) : "memory");
    } while (v < target);
    return true;
}

__device__ __forceinline__ void discard_row_tile_l2(int8_t* x_ring, unsigned ring_row, unsigned tid) {
    // 32 panels x 192 lines of 128 B = 6,144 lines = 768 KiB (16 lines/thread for 384 threads).
    #pragma unroll 4
    for (unsigned idx = tid; idx < 32u * 192u; idx += 384u) {
        const unsigned panel = idx / 192u;
        const unsigned line  = idx % 192u;
        int8_t* ptr = x_ring + act_offset_tile(panel, ring_row) + line * 128u;
        asm volatile("discard.global.L2 [%0], 128;" :: "l"(ptr) : "memory");
    }
}

// 1-CTA grid-start reset of per-grid L0/L1 sync counters (~10 KiB) + optional persist_done/meta (~4.2 KiB).
__global__ void __launch_bounds__(128)
begin_l0l1_grid_kernel(uint32_t* __restrict__ sync_buf,
                       uint32_t* __restrict__ persist_done,
                       uint32_t* __restrict__ persist_meta,
                       unsigned n_persist_rows) {
    const unsigned tid = threadIdx.x;
    if (sync_buf) {
        for (unsigned i = tid; i < kSyncGridWords; i += 128u) sync_buf[i] = 0u;
    }
    if (persist_done) {
        for (unsigned i = tid; i < n_persist_rows; i += 128u) persist_done[i] = 0u;
    }
    // Reset only per-grid words [0..1] (pad, aliveState); NEVER wipe sticky_abort persist_meta[2]!
    if (persist_meta && tid < 2u) persist_meta[tid] = 0u;
}

// Pre-swizzle linear W0[4096][64] into 16 col-tiles of 256x64 SW64 (256 KiB total, once per seed).
__global__ void __launch_bounds__(256)
swizzle_w0_kernel(const int8_t* __restrict__ w0_lin, int8_t* __restrict__ w0_sw64) {
    const unsigned col_tile = blockIdx.x;
    const unsigned tid = threadIdx.x;
    const int8_t* src = w0_lin  + size_t(col_tile) * kL0WBytes;
    int8_t*       dst = w0_sw64 + size_t(col_tile) * kL0WBytes;
    #pragma unroll
    for (unsigned k = 0; k < 4u; ++k) {
        const unsigned off = (k * 256u + tid) * 16u;
        const unsigned sw  = off ^ ((off >> 3) & 48u);
        *reinterpret_cast<uint4*>(dst + sw) = *reinterpret_cast<const uint4*>(src + off);
    }
}

// Combined inter-batch kernel:
//   CTAs [0, n_dig_ctas): digest(b-1) from part_prev -> out_prev (+ optional fused zero of part_prev).
//   CTAs [n_dig_ctas, n_dig_ctas + n_xraw_ctas): generate X_raw(b+1) in SW64 order into xraw_next,
//     zeroing padding blocks [valid_next*32, dirty_next*32) without generating PRG past 2^59.
//
// Runs strictly between batches on S.stream (or event-gated on S.aux) so S.aux never starves
// behind persistent clusters, and consumer warps carry 0 SHA-256 registers.
template<int DigestThreads, int DigestUnits, bool ZeroPart = (TPOW_INTERBATCH_ZERO != 0)>
__global__ void __launch_bounds__(DigestThreads)
digest_and_xraw_kernel(tpow::DigestMidstate dmid,
                       uint64_t first_prev, uint32_t valid_prev, uint32_t dirty_prev,
                       uint32_t* __restrict__ part_prev,
                       const uint32_t* __restrict__ b5,
                       uint8_t* __restrict__ out_prev,
                       tpow::PrgMidstate xmid,
                       uint64_t first_next, uint32_t valid_next, uint32_t dirty_next,
                       uint8_t* __restrict__ xraw_next,
                       uint32_t n_dig_ctas) {
    static_assert(DigestThreads % 128 == 0 && DigestUnits <= DigestThreads);
    const uint32_t tid = threadIdx.x;
    if (blockIdx.x < n_dig_ctas) {
        extern __shared__ __align__(16) uint32_t sy[][132];
        __shared__ uint32_t sb[32];
        if (tid < 32u) sb[tid] = b5[tid];
        __syncthreads();
        const uint32_t u0 = blockIdx.x * uint32_t(DigestUnits);
        const uint32_t cnt  = u0 < valid_prev ? (valid_prev - u0 < uint32_t(DigestUnits) ? valid_prev - u0 : uint32_t(DigestUnits)) : 0u;
        const uint32_t zcnt = u0 < dirty_prev ? (dirty_prev - u0 < uint32_t(DigestUnits) ? dirty_prev - u0 : uint32_t(DigestUnits)) : 0u;
        uint4* src = reinterpret_cast<uint4*>(part_prev) + size_t(u0) * 128u;
        const uint32_t f = tid & 127u, ln = f & 31u;
        const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
        const uint2 bv = *reinterpret_cast<const uint2*>(&sb[colx]);
        const uint32_t y_off = (g * 32u + colx) / 2u;
        #pragma unroll 8
        for (uint32_t i = tid; i < cnt * 128u; i += uint32_t(DigestThreads)) {
            uint4 v;
            asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i));
            if constexpr (ZeroPart) {
                asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};"
                             :: "l"(src + i), "r"(0u) : "memory");
            }
            const uint32_t u = i >> 7;
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
            y[y_off]        = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bv.x, v.y * tpow::Q_MUL + bv.y, 0x0073));
            y[y_off + 128u] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bv.x, v.w * tpow::Q_MUL + bv.y, 0x0073));
        }
        if constexpr (ZeroPart) {
            if (zcnt > cnt) {
                for (uint32_t i = cnt * 128u + tid; i < zcnt * 128u; i += uint32_t(DigestThreads)) {
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};"
                                 :: "l"(src + i), "r"(0u) : "memory");
                }
            }
        }
        __syncthreads();
        if (tid < cnt) {
            alignas(16) uint8_t dig[16];
            tpow::unit_digest_512_mid(dmid, first_prev + uint64_t(u0 + tid), &sy[tid][0], dig);
            reinterpret_cast<uint4*>(out_prev)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
        }
    } else {
        const uint32_t xcta = blockIdx.x - n_dig_ctas;
        const uint32_t valid_blks = valid_next * 32u;
        const uint32_t dirty_blks = dirty_next * 32u;
        const uint64_t first_blk  = first_next * 32ull;
        const uint32_t base_blk   = xcta * uint32_t(DigestThreads) * uint32_t(TPOW_XRAW_BLKS_PER_THR) + tid;
        #pragma unroll 1
        for (uint32_t s = 0; s < uint32_t(TPOW_XRAW_BLKS_PER_THR); ++s) {
            const uint32_t blk = base_blk + s * uint32_t(DigestThreads);
            if (blk >= dirty_blks) break;
            uint32_t w[8]{};
            if (blk < valid_blks) {
                tpow::prg_block_mid(xmid, first_blk + uint64_t(blk), w);
                #pragma unroll
                for (auto& v : w) v = tpow::bswap32(v);
            }
            // Write directly in SW64 byte order: 64-byte row, 256-byte (4-row) invariant XOR.
            const uint32_t off = blk * 32u;
            const uint32_t sw0 = off ^ ((off >> 3) & 48u);
            *reinterpret_cast<uint4*>(xraw_next + sw0)         = make_uint4(w[0], w[1], w[2], w[3]);
            *reinterpret_cast<uint4*>(xraw_next + (sw0 ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
        }
    }
}

} // namespace tpow_l0_ring
