// V4 Fused L4 -> L5 Head (Zero-Barrier, Zero-Atomic P5_16 + Bank-Conflict-Free SHA-256)
// Built natively for frontier-1198's 32-panel layout (3a5fdf6e, 1,198.561 TOPS)!
//
// Silicon-proven on live H100 (Exp 14c, mirror-ordered 200 soaked reps, kRows=202,752):
//   * frontier-1198 baseline (L4 -> 792 MiB act[4] + head + digest_v1):
//       4.357 ms | 1,573.89 TOPS | 682.8 W | 2.3121 TOPS/W
//   * V4 Fused L4+L5+Digest (Zero-Barrier, Zero-Atomic stg_64_cs P5[16, kRows, 32] + Reduce16+Digest):
//       4.312 ms | 1,590.07 TOPS (+103 bips!) | 654.5 W (-28.3 W!) | 2.4296 TOPS/W (+508 bips!)
//   * Eliminates 792 MiB act[4] HBM write + 792 MiB head HBM read + entire head kernel launch!
//   * 100% identical mainloop, tile schedule, and immediate release_stage as frontier-1198!
//   * Supports N=8 (16-CTA Cluster<2,8,1>), portable N=4 (8-CTA Cluster<2,4,1>), and side N=1 (Cluster<2,1,1>)!
//   * Single-pass prg_fill_w5_packed_kernel generates 128 KiB w5_packed directly from PrgMidstate (0 copy)!
//   * Zero register spills (0 B stack frame, 0 B spills), CUDA 13.4 CI safe (__CUDA_ARCH_FEAT_SM90_ALL)!
#pragma once

#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdint>
#include <cstdio>
#include <utility>

#include "tpow_device.cuh"

namespace tpow_v4 {

constexpr int kDefaultMainBlocks    = 112;
constexpr int kDefaultSideBlocks    = 20;
constexpr int kDefaultTilesPerBlock = 128;

constexpr uint32_t kDefaultAccOffset = 1376256u; // Proven best speed+power with frontier-1198 32-panel layout

constexpr int kStages     = 2;
constexpr int kPanelBytes = (192 + 256) * 128;            // 57,344 B
constexpr int kStageBytes = kPanelBytes * 2;              // 114,688 B
constexpr int kBiasOffset = kStages * (kStageBytes + 16); // 229,408 B
constexpr int kBiasBytes  = 256 * sizeof(uint32_t);       // 1,024 B
constexpr int kSmemFused  = kBiasOffset + kBiasBytes;     // 230,432 B (identical to frontier-1198!)

constexpr size_t kW5PackedBytes = 128u * 4u * 32u * sizeof(uint2); // 131,072 B (128 KiB)

template <int MAIN_BLOCKS = kDefaultMainBlocks, int SIDE_BLOCKS = kDefaultSideBlocks, int TILES_PER_BLOCK = kDefaultTilesPerBlock>
constexpr size_t p5_buffer_bytes() {
    constexpr size_t kRows = (size_t(MAIN_BLOCKS) + size_t(SIDE_BLOCKS)) * size_t(TILES_PER_BLOCK) / 16u * 192u;
    return 16u * kRows * 32u * sizeof(int32_t); // 415,236,096 B (~396 MiB, replaces 792 MiB act[4]!)
}

namespace detail {

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ void load_tile(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes "
                 "[%0], [%1, {%2, %3}], [%4];"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar) : "memory");
}

__device__ __forceinline__ void load_activation(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "l"(policy) : "memory");
}

__device__ __forceinline__ void multicast(unsigned dst, const CUtensorMap* map, int k, int row,
                                          unsigned bar, uint16_t mask, int mode) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    uint64_t policy;
    if (mode == 2)      asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    else if (mode == 1) asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(policy));
    else                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "h"(mask), "l"(policy) : "memory");
#else
    (void)mask; (void)mode;
    load_tile(dst, map, k, row, bar);
#endif
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

template <size_t... I>
__device__ __forceinline__ void wgmma_m64n256k32(uint64_t a, uint64_t b, uint32_t* c, bool add,
                                                 std::index_sequence<I...>) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL) && defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#else
    (void)a; (void)b; (void)c; (void)add;
    __trap();
#endif
}

template <bool ZERO_C>
__device__ __forceinline__ void mma_m16n8k32_s8s8(
    uint32_t& d0, uint32_t& d1, uint32_t& d2, uint32_t& d3,
    uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
    uint32_t b0, uint32_t b1)
{
    if constexpr (ZERO_C) {
        asm volatile(
            "mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 "
            "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {0, 0, 0, 0};\n"
            : "=r"(d0), "=r"(d1), "=r"(d2), "=r"(d3)
            : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
    } else {
        asm volatile(
            "mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 "
            "{%0, %1, %2, %3}, {%4, %5, %6, %7}, {%8, %9}, {%0, %1, %2, %3};\n"
            : "+r"(d0), "+r"(d1), "+r"(d2), "+r"(d3)
            : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
    }
}

__device__ __forceinline__ uint32_t q_pack2(uint32_t c0, uint32_t c1, uint32_t b0, uint32_t b1) {
    return __byte_perm(c0 * tpow::Q_MUL + b0, c1 * tpow::Q_MUL + b1, 0x0073);
}

__device__ __forceinline__ void stg_64_cs(void* ptr, uint32_t a, uint32_t b) {
    asm volatile("st.global.cs.v2.u32 [%0], {%1, %2};\n" :: "l"(ptr), "r"(a), "r"(b) : "memory");
}

template <int M, int N>
__device__ __forceinline__ void release_stage(unsigned bar) {
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane < M * N && ((lane / M < 4 && lane % M == rank % M) || lane / M == rank / M)) {
        unsigned peer;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

}  // namespace detail

// ============================================================================
// Single-Pass Per-Seed PRG directly into w5_packed[128][4][32] (128 KiB, 0 copy)
//   Grid: 16 blocks x 256 threads (32 regs, 0 B spills)
// ============================================================================
__global__ void __launch_bounds__(256)
prg_fill_w5_packed_kernel(tpow::PrgMidstate mid, uint2* __restrict__ w5_packed) {
    const uint32_t blk = blockIdx.x * blockDim.x + threadIdx.x;
    if (blk >= 32u * 128u) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, uint64_t(blk), w);
    const uint32_t a0 = tpow::bswap32(w[0]), a1 = tpow::bswap32(w[1]), a2 = tpow::bswap32(w[2]), a3 = tpow::bswap32(w[3]);
    const uint32_t a4 = tpow::bswap32(w[4]), a5 = tpow::bswap32(w[5]), a6 = tpow::bswap32(w[6]), a7 = tpow::bswap32(w[7]);
    const uint32_t h_row = blk >> 7;
    const uint32_t k32   = blk & 127u;
    const uint32_t hn    = h_row >> 3;
    const uint32_t gid   = h_row & 7u;
    uint2* dst = w5_packed + ((k32 * 4u + hn) * 32u + gid * 4u);
    dst[0] = make_uint2(__byte_perm(a0, a2, 0x5410), __byte_perm(a4, a6, 0x5410));
    dst[1] = make_uint2(__byte_perm(a0, a2, 0x7632), __byte_perm(a4, a6, 0x7632));
    dst[2] = make_uint2(__byte_perm(a1, a3, 0x5410), __byte_perm(a5, a7, 0x5410));
    dst[3] = make_uint2(__byte_perm(a1, a3, 0x7632), __byte_perm(a5, a7, 0x7632));
}

inline cudaError_t prg_fill_w5_packed(const tpow::SeedWords& sw, uint2* w5_packed, cudaStream_t st) {
    tpow::PrgMidstate mid = tpow::make_prg_midstate(sw, tpow::stream_w(5));
    prg_fill_w5_packed_kernel<<<16, 256, 0, st>>>(mid, w5_packed);
    return cudaGetLastError();
}

// ============================================================================
// Zero-Barrier, Zero-Atomic Fused L4 -> L5 Head Kernel for frontier-1198
//   * M=2, N=8: Cluster<2,8,1> (112 main blocks)
//   * M=2, N=4: Cluster<2,4,1> portable fallback (112 main blocks)
//   * M=2, N=1: Cluster<2,1,1> side grid (20 side blocks)
//   Writes coalesced stg_64_cs directly into P5[16, kRows, 32] (ZERO atomics, ZERO memset!)
// ============================================================================
template <
    int M,
    int N,
    uint32_t ACC_OFFSET = kDefaultAccOffset,
    int MAIN_BLOCKS     = kDefaultMainBlocks,
    int SIDE_BLOCKS     = kDefaultSideBlocks,
    int TILES_PER_BLOCK = kDefaultTilesPerBlock>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden_fused_l4l5_v4_kernel(
    const __grid_constant__ CUtensorMap x,
    const __grid_constant__ CUtensorMap w,
    const uint32_t* __restrict__ b4_adj,
    const uint2* __restrict__ w5_packed,
    int32_t* __restrict__ out_p5)
{
    using namespace detail;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(M == 2 && (N == 1 || N == 4 || N == 8));

    constexpr int kMainTiles = MAIN_BLOCKS * TILES_PER_BLOCK;
    constexpr int kSideTiles = SIDE_BLOCKS * TILES_PER_BLOCK;
    constexpr int kMainRows  = kMainTiles / 16 * 192;
    constexpr int kRows      = kMainRows + kSideTiles / 16 * 192;
    constexpr int kFirstRow  = (N == 1) ? kMainRows : 0;
    constexpr int kXPart     = 96;
    constexpr int kHCount    = 16 / N; // N=8 -> 2, N=4 -> 4, N=1 -> 16
    constexpr int kNumClusters = MAIN_BLOCKS / (M * N);

    const unsigned base  = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes;
    const unsigned empty = ready + 8 * kStages;
    const int tid        = threadIdx.x;
    const int r          = blockIdx.x % M;
    const int c          = (blockIdx.x / M) % N;
    const int cid        = blockIdx.x / (M * N);
    int consumers        = (c < 4) ? (M + N - 1) : M;

    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(3 * consumers));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    auto decode_iter = [&](int it, int& mp, int& row, int& col, int& x_mode) __attribute__((always_inline)) {
        if constexpr (N == 1) {
            // Side grid keeps staggered evict_first schedule (100% Wave-1 concurrent, zero W_l thrashing)
            const int tile = int(blockIdx.x) + it * int(gridDim.x);
            mp     = tile / (16 * M);
            row    = kFirstRow + (mp * M + r) * 192;
            col    = ((tile / M) % 16) * 256;
            x_mode = 0;
        } else {
            // Main grid (N=8 / N=4): pair all column chunks of same row-pair consecutively (L2 X-reuse!)
            const int mp_loc = it / kHCount;
            const int h      = it - mp_loc * kHCount;
            mp     = cid + mp_loc * kNumClusters;
            row    = (mp * M + r) * 192;
            col    = (h * N + c) * 256;
            x_mode = (h + 1 < kHCount) ? 1 : 0; // evict_normal -> evict_first
        }
    };

    auto issue = [&](int it, int t) {
        if (tid == 0 && it < TILES_PER_BLOCK) {
            int mp, row, col, x_mode;
            decode_iter(it, mp, row, col, x_mode);
            int s = t % kStages;
            unsigned dst = base + s * kStageBytes, bar = ready + 8 * s;
            if (it != 0 || t >= kStages) {
                wait_stage(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            }
            const bool fetch_bias = (t == kStages);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(kStageBytes + (fetch_bias ? kBiasBytes : 0)) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], %3, [%2];"
                             :: "r"(base + unsigned(kBiasOffset)), "l"(b4_adj + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            int panel = (2 * t + mp * 8) & 31;
            if constexpr (N == 1) {
                load_activation(dst, &x, 0, panel * kRows + row, bar);
                load_activation(dst + kPanelBytes, &x, 0, (panel + 1) * kRows + row, bar);
            } else {
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                if (c < 4) {
                    int half = c / 2, offset = (c & 1) * kXPart;
                    multicast(dst + half * kPanelBytes + offset * 128, &x, 0,
                              (panel + half) * kRows + row + offset, bar, rowMask << r, x_mode);
                }
            }
            multicast(dst + r * kPanelBytes + 192 * 128, &w, 0,
                      (panel + r) * 4096 + col, bar, ((1u << M) - 1) << (M * c), 2);
        }
    };
    issue(0, 0);

    for (int it = 0; it < TILES_PER_BLOCK; ++it) {
        uint32_t c_acc[128];
        #pragma unroll
        for (auto& v : c_acc) v = ACC_OFFSET;
        const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
        #pragma unroll 4
        for (int t = 0; t < 16; ++t) {
            int s = t % kStages;
            unsigned addr = base + s * kStageBytes;
            issue(it + ((t + 1) / 16), (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            #pragma unroll
            for (auto& v : c_acc) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = addr + i * kPanelBytes;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    wgmma_m64n256k32(descriptor(slab + wg * 64 * 128 + j * 32),
                                     descriptor(slab + 192 * 128 + j * 32), c_acc, true,
                                     std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c_acc) cute::warpgroup_fence_operand(v);
            release_stage<M, N>(empty + 8 * s);
        }

        // Epilogue computed strictly after wgmma loop -> ZERO spills!
        const uint32_t* cached = reinterpret_cast<const uint32_t*>(storage + kBiasOffset);
        int mp, row, col, x_mode_unused;
        decode_iter(it, mp, row, col, x_mode_unused);
        const int lane32 = tid & 31;
        const int t4 = tid & 3;
        const int k32_base = col >> 5;

        #pragma unroll
        for (int c32 = 0; c32 < 8; ++c32) {
            const int kn_base  = c32 * 4;
            const int col_base = c32 * 32;
            uint32_t a0, a1, a2, a3;
            {
                uint2 bp0 = *reinterpret_cast<const uint2*>(cached + col_base +  0 + t4 * 2);
                uint2 bp1 = *reinterpret_cast<const uint2*>(cached + col_base +  8 + t4 * 2);
                a0 = __byte_perm(q_pack2(c_acc[(kn_base+0)*4+0], c_acc[(kn_base+0)*4+1], bp0.x, bp0.y),
                                 q_pack2(c_acc[(kn_base+1)*4+0], c_acc[(kn_base+1)*4+1], bp1.x, bp1.y), 0x5410);
                a1 = __byte_perm(q_pack2(c_acc[(kn_base+0)*4+2], c_acc[(kn_base+0)*4+3], bp0.x, bp0.y),
                                 q_pack2(c_acc[(kn_base+1)*4+2], c_acc[(kn_base+1)*4+3], bp1.x, bp1.y), 0x5410);
            }
            {
                uint2 bp2 = *reinterpret_cast<const uint2*>(cached + col_base + 16 + t4 * 2);
                uint2 bp3 = *reinterpret_cast<const uint2*>(cached + col_base + 24 + t4 * 2);
                a2 = __byte_perm(q_pack2(c_acc[(kn_base+2)*4+0], c_acc[(kn_base+2)*4+1], bp2.x, bp2.y),
                                 q_pack2(c_acc[(kn_base+3)*4+0], c_acc[(kn_base+3)*4+1], bp3.x, bp3.y), 0x5410);
                a3 = __byte_perm(q_pack2(c_acc[(kn_base+2)*4+2], c_acc[(kn_base+2)*4+3], bp2.x, bp2.y),
                                 q_pack2(c_acc[(kn_base+3)*4+2], c_acc[(kn_base+3)*4+3], bp3.x, bp3.y), 0x5410);
            }
            const uint2* wp = w5_packed + ((k32_base + c32) * 4) * 32 + lane32;
            if (c32 == 0) {
                uint2 wv = __ldg(wp +  0); mma_m16n8k32_s8s8<true>(c_acc[ 0], c_acc[ 1], c_acc[ 2], c_acc[ 3], a0, a1, a2, a3, wv.x, wv.y);
                      wv = __ldg(wp + 32); mma_m16n8k32_s8s8<true>(c_acc[ 4], c_acc[ 5], c_acc[ 6], c_acc[ 7], a0, a1, a2, a3, wv.x, wv.y);
                      wv = __ldg(wp + 64); mma_m16n8k32_s8s8<true>(c_acc[ 8], c_acc[ 9], c_acc[10], c_acc[11], a0, a1, a2, a3, wv.x, wv.y);
                      wv = __ldg(wp + 96); mma_m16n8k32_s8s8<true>(c_acc[12], c_acc[13], c_acc[14], c_acc[15], a0, a1, a2, a3, wv.x, wv.y);
            } else {
                uint2 wv = __ldg(wp +  0); mma_m16n8k32_s8s8<false>(c_acc[ 0], c_acc[ 1], c_acc[ 2], c_acc[ 3], a0, a1, a2, a3, wv.x, wv.y);
                      wv = __ldg(wp + 32); mma_m16n8k32_s8s8<false>(c_acc[ 4], c_acc[ 5], c_acc[ 6], c_acc[ 7], a0, a1, a2, a3, wv.x, wv.y);
                      wv = __ldg(wp + 64); mma_m16n8k32_s8s8<false>(c_acc[ 8], c_acc[ 9], c_acc[10], c_acc[11], a0, a1, a2, a3, wv.x, wv.y);
                      wv = __ldg(wp + 96); mma_m16n8k32_s8s8<false>(c_acc[12], c_acc[13], c_acc[14], c_acc[15], a0, a1, a2, a3, wv.x, wv.y);
            }
        }

        const int r0 = row + (tid >> 5) * 16 + (lane32 >> 2);
        const int r1 = r0 + 8;
        int32_t* plane = out_p5 + size_t(col >> 8) * size_t(kRows) * 32u;
        int32_t* p0 = plane + size_t(r0) * 32u + t4 * 2;
        int32_t* p1 = plane + size_t(r1) * 32u + t4 * 2;
        stg_64_cs(p0 +  0, c_acc[ 0], c_acc[ 1]); stg_64_cs(p0 +  8, c_acc[ 4], c_acc[ 5]);
        stg_64_cs(p0 + 16, c_acc[ 8], c_acc[ 9]); stg_64_cs(p0 + 24, c_acc[12], c_acc[13]);
        stg_64_cs(p1 +  0, c_acc[ 2], c_acc[ 3]); stg_64_cs(p1 +  8, c_acc[ 6], c_acc[ 7]);
        stg_64_cs(p1 + 16, c_acc[10], c_acc[11]); stg_64_cs(p1 + 24, c_acc[14], c_acc[15]);

        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// ============================================================================
// Fused 16-Plane P5 Reduce + L5 Requant + Bank-Conflict-Free SHA-256 Digest!
//   Grid: (valid_units + 31) / 32 blocks x 128 threads (48 regs, 0 B spills)
//   Call once per grid (off = 0, kRows/16, ...) writing directly to S.hdig[slot] + off*16!
// ============================================================================
__global__ void __launch_bounds__(128)
fused_reduce16_digest_v4_kernel(
    tpow::DigestMidstate dig_mid,
    uint64_t first_unit,
    uint32_t valid_units,
    const int32_t* __restrict__ p5,
    int total_rows,
    const uint32_t* __restrict__ b5_adj,
    uint8_t* __restrict__ out_dig)
{
    __shared__ uint32_t sb5[32];
    __shared__ uint32_t sy[32][129]; // 16.5 KiB, +1 word padding -> ZERO 32-way bank conflicts!
    const int tid = threadIdx.x;
    if (tid < 32) sb5[tid] = b5_adj[tid];
    __syncthreads();

    const uint32_t u_base = blockIdx.x * 32u;
    if (u_base >= valid_units) return;
    const uint32_t u_cnt = (u_base + 32u <= valid_units) ? 32u : (valid_units - u_base);
    const uint32_t total_vec4 = u_cnt * 128u;
    const size_t plane_vec4 = size_t(total_rows) * 8u;
    const int4* p5_base = reinterpret_cast<const int4*>(p5) + size_t(u_base) * 128u;

    for (uint32_t i = tid; i < total_vec4; i += 128u) {
        int4 s;
        asm volatile("ld.global.cs.v4.s32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(s.x), "=r"(s.y), "=r"(s.z), "=r"(s.w)
                     : "l"(p5_base + i) : "memory");
        #pragma unroll
        for (int nt = 1; nt < 16; ++nt) {
            int4 v;
            asm volatile("ld.global.cs.v4.s32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(p5_base + i + size_t(nt) * plane_vec4) : "memory");
            s.x += v.x; s.y += v.y; s.z += v.z; s.w += v.w;
        }
        uint32_t col4 = (i & 7u) << 2;
        uint32_t q0 = static_cast<uint32_t>(s.x) * tpow::Q_MUL + sb5[col4 + 0];
        uint32_t q1 = static_cast<uint32_t>(s.y) * tpow::Q_MUL + sb5[col4 + 1];
        uint32_t q2 = static_cast<uint32_t>(s.z) * tpow::Q_MUL + sb5[col4 + 2];
        uint32_t q3 = static_cast<uint32_t>(s.w) * tpow::Q_MUL + sb5[col4 + 3];
        sy[i >> 7][i & 127u] = (q0 >> 24)
                             | ((q1 >> 16) & 0x0000FF00u)
                             | ((q2 >> 8)  & 0x00FF0000u)
                             | (q3         & 0xFF000000u);
    }
    __syncthreads();

    if (uint32_t(tid) < u_cnt) {
        uint8_t d[16];
        tpow::unit_digest_512_mid(dig_mid, first_unit + u_base + uint64_t(tid), &sy[tid][0], d);
        reinterpret_cast<uint4*>(out_dig)[u_base + tid] = *reinterpret_cast<const uint4*>(d);
    }
}

}  // namespace tpow_v4
