// Two 64-row consumers per CTA. A third warpgroup expands X during the previous tile.
// Double-buffer the K=64 input rows. The output uses the same permutation
// and SW64 vector addresses as the hidden layers. ACC_OFFSET must match
// the input-layer bias adjustment in the solver (currently zero).
#pragma once

#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdint>
#include <cstdio>
#include <utility>
#include "schedule.cuh"

#ifndef TPOW_EMB_RING
#define TPOW_EMB_RING 4
#endif
#ifndef TPOW_EMB_U8S8
#define TPOW_EMB_U8S8 0
#endif
#ifndef TPOW_EMB_NA
#define TPOW_EMB_NA 1
#endif

namespace tpow_embed_v4 {
constexpr bool kUseU8S8 = (TPOW_EMB_U8S8 != 0);
// A fixed input descriptor keeps captured launch arguments valid for every batch.
struct EmbedInput {
    tpow::PrgMidstate mid;
    uint64_t first;
    uint32_t blocks;
};
__global__ void init_input(EmbedInput* out, tpow::PrgMidstate mid, uint64_t first, uint32_t blocks) {
    *out = {mid, first, blocks};
}

constexpr uint32_t kQMul             = 0x9E3779B1u;
constexpr uint32_t kDefaultAccOffset = 0x00555555u;

namespace detail {

inline int make_tmap_sw64(CUtensorMap* out_tmap, const void* ptr,
                          uint64_t dim0_k, uint64_t dim1_rows,
                          uint32_t box0, uint32_t box1,
                          CUtensorMapL2promotion l2p = CU_TENSOR_MAP_L2_PROMOTION_L2_128B) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    cudaError_t err = cudaGetDriverEntryPointByVersion(
        "cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status);
    if (err != cudaSuccess || !fn || status != cudaDriverEntryPointSuccess) {
        std::fprintf(stderr, "embed_panel_v4: cuTensorMapEncodeTiled v12000 unavailable (%s)\n",
                     cudaGetErrorString(err));
        return -1;
    }
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t gdim[2] = {dim0_k, dim1_rows};
    cuuint64_t gstr[1] = {dim0_k};
    cuuint32_t bdim[2] = {box0, box1};
    cuuint32_t estr[2] = {1, 1};
    CUresult r = encode(
        out_tmap, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, const_cast<void*>(ptr),
        gdim, gstr, bdim, estr,
        CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_64B,
        l2p, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "embed_panel_v4: cuTensorMapEncodeTiled failed (%d)\n", int(r));
        return -1;
    }
    return 0;
}

__device__ __forceinline__ void wait_parity(uint32_t bar, uint32_t parity) {
    tpow_schedule::wait_stage(bar, parity);
}
__device__ __forceinline__ void wait_parity_short(uint32_t bar, uint32_t parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}
__device__ __forceinline__ uint32_t map_peer(uint32_t addr, uint32_t rank) {
    uint32_t r;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r) : "r"(addr), "r"(rank));
    return r;
}
__device__ __forceinline__ void tma_load_cta(
    uint32_t dst, const CUtensorMap* map, int32_t c0, int32_t c1, uint32_t bar, uint64_t hint) {
    asm volatile(
        "cp.async.bulk.tensor.2d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
        "[%0], [%1, {%2, %3}], [%4], %5;"
        :: "r"(dst), "l"(map), "r"(c0), "r"(c1), "r"(bar), "l"(hint) : "memory");
}
__device__ __forceinline__ uint64_t desc_sw64(uint32_t smem_addr) {
    return (2ull << 62) | (32ull << 32) | (1ull << 16) | (uint64_t(smem_addr) >> 4);
}

template <size_t... I>
__device__ __forceinline__ void mma_64x256x32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_EMB_U8S8
#if TPOW_USE_SAT
    MMA_64x256x32_S32U8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32U8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__host__ __device__ __forceinline__ void prg_x0_fast_hi(
    const tpow::PrgMidstate& mid, uint32_t lo32,
    uint32_t w3_0, uint32_t w5_0, uint32_t w7_0,
    uint32_t c25_0, uint32_t c26_0, uint32_t c27_0, uint32_t c28_0, uint32_t c30_0,
    uint32_t wk12_0, uint32_t wk16_0, uint32_t wk17_0,
    uint32_t wk19_0, uint32_t wk21_0, uint32_t wk23_0,
    uint32_t out[8]) {
    uint32_t sw[16];
    const uint32_t w11 = tpow::bswap32(lo32);
    uint32_t a = mid.act[0], b = mid.act[1], c = mid.act[2], d = mid.act[3];
    uint32_t e = mid.act[4], f = mid.act[5], g = mid.act[6], h = mid.act[7];

    auto step_wk = [&](uint32_t wk) {
        const uint32_t S1 = tpow::rotr(e, 6) ^ tpow::rotr(e, 11) ^ tpow::rotr(e, 25);
        const uint32_t ch = (e & f) ^ (~e & g);
        const uint32_t t1 = (h + wk) + S1 + ch;
        const uint32_t S0 = tpow::rotr(a, 2) ^ tpow::rotr(a, 13) ^ tpow::rotr(a, 22);
        const uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + S0 + mj;
    };

    step_wk(tpow::sha_k(11) + w11);
    step_wk(wk12_0);
    step_wk(tpow::sha_k(13) + 0x80000000u);
    step_wk(tpow::sha_k(14));
    step_wk(tpow::sha_k(15) + 416u);
    sw[0] = mid.w16; step_wk(wk16_0);
    sw[1] = mid.w17; step_wk(wk17_0);
    sw[2] = mid.c18 + w11; step_wk(tpow::sha_k(18) + sw[2]);
    sw[3] = w3_0;          step_wk(wk19_0);
    sw[4] = mid.c20 + tpow::sha_s1(sw[2]); step_wk(tpow::sha_k(20) + sw[4]);
    sw[5] = w5_0;          step_wk(wk21_0);
    sw[6] = mid.c22 + tpow::sha_s1(sw[4]); step_wk(tpow::sha_k(22) + sw[6]);
    sw[7] = w7_0;          step_wk(wk23_0);
    sw[8] = mid.c24 + tpow::sha_s1(sw[6]); step_wk(tpow::sha_k(24) + sw[8]);
    sw[9]  = c25_0 + sw[2];                                    step_wk(tpow::sha_k(25) + sw[9]);
    sw[10] = c26_0 + tpow::sha_s0(w11) + tpow::sha_s1(sw[8]);  step_wk(tpow::sha_k(26) + sw[10]);
    sw[11] = c27_0 + w11 + sw[4] + tpow::sha_s1(sw[9]);        step_wk(tpow::sha_k(27) + sw[11]);
    sw[12] = c28_0 + tpow::sha_s1(sw[10]);                     step_wk(tpow::sha_k(28) + sw[12]);
    sw[13] = 0x80000000u + sw[6] + tpow::sha_s1(sw[11]);       step_wk(tpow::sha_k(29) + sw[13]);
    sw[14] = c30_0 + tpow::sha_s1(sw[12]);                     step_wk(tpow::sha_k(30) + sw[14]);
    sw[15] = mid.c31 + sw[8] + tpow::sha_s1(sw[13]);           step_wk(tpow::sha_k(31) + sw[15]);
    sw[0]  = mid.c32 + sw[9] + tpow::sha_s1(sw[14]);           step_wk(tpow::sha_k(32) + sw[0]);

    #pragma unroll
    for (int i = 33; i < 64; ++i) {
        const uint32_t wi = sw[i & 15] + tpow::sha_s0(sw[(i - 15) & 15]) +
                            sw[(i - 7) & 15] + tpow::sha_s1(sw[(i - 2) & 15]);
        sw[i & 15] = wi;
        step_wk(tpow::sha_k(i) + wi);
    }
    out[0] = 0x6a09e667u + a; out[1] = 0xbb67ae85u + b;
    out[2] = 0x3c6ef372u + c; out[3] = 0xa54ff53au + d;
    out[4] = 0x510e527fu + e; out[5] = 0x9b05688cu + f;
    out[6] = 0x1f83d9abu + g; out[7] = 0x5be0cd19u + h;
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

} // namespace detail

template <int CN = 2>
constexpr int embed_panel_v4_smem_bytes() {
    constexpr int kSlots = (TPOW_EMB_RING == 4) ? 4 : 2;
    return kSlots * 128 * 64 + (16 / CN) * 256 * 64 + 256 + (16 / CN) * 1024;
}

// Keep eight W0 panels in each CTA. Stage X0 in a 4-slot cluster async ring (or 2-slot fallback).
template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
embed_panel_v4_kernel(
    const EmbedInput* __restrict__ input,
    const __grid_constant__ CUtensorMap tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ y_panel,
    int M_rows,
    int M_tiles,
    int x0_row_base)
{
    using namespace detail;
    static_assert(CN == 2);
    static_assert(TPOW_EMB_RING == 4 || TPOW_EMB_RING == 2);
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t kRing = (TPOW_EMB_RING == 4) ? 4u : 2u;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = kRing * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const int first = int(blockIdx.x / unsigned(CN));
    const unsigned col = blockIdx.x % unsigned(CN);
    const int stride = int(gridDim.x / unsigned(CN));
    if (first >= M_tiles) return;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
#if TPOW_EMB_RING == 4
    const uint32_t full = base + BAR, empty = full + 32u, weights = full + 64u;
#else
    const uint32_t full = base + BAR, weights = full + 16;
#endif
    const uint32_t tid = threadIdx.x;
    const uint32_t wg = __shfl_sync(0xffffffffu, tid >> 7, 0);
    const uint32_t warp_in_wg = (tid >> 5) & 3u;
    const uint32_t gid = (tid & 31u) >> 2;
    const uint32_t t = tid & 3u;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (uint32_t j = tid; j < uint32_t(NC * BN); j += 384u) {
        cached[j ^ 1u] = b0_adj[((j / uint32_t(BN)) * uint32_t(CN) + col) * uint32_t(BN) +
                                ((j & 240u) | ((j & 12u) >> 1) | ((j & 2u) << 2) | (j & 1u))];
    }
    if (tid == 0) {
#if TPOW_EMB_RING == 4
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 4;" :: "r"(empty + j * 8) : "memory");
        }
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
        asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
#else
        #pragma unroll
        for (int j = 0; j < 3; ++j)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
#endif
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + kRing * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }

    // Both remote shared arrays and mbarriers must exist before either warpgroup writes.
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

#if TPOW_EMB_RING == 4
    // 4-slot Hopper native st.async.shared::cluster.mbarrier::complete_tx::bytes X0 ring:
    // eliminates all per-step barrier.cluster stalls while keeping producer & consumers in disjoint register ranges.
    if (wg == 2) {
        const tpow::PrgMidstate x_mid = input->mid;
        const uint64_t x_first = input->first;
        const uint32_t x_blocks = input->blocks;
        const uint32_t hi0    = static_cast<uint32_t>(x_first >> 32);
        const uint32_t lo0    = static_cast<uint32_t>(x_first);
        const bool no_carry   = ((x_first + uint64_t(x_blocks)) >> 32) == uint64_t(hi0);
        const uint32_t w12_0  = tpow::bswap32(hi0);
        const uint32_t w3_0   = x_mid.c19 + w12_0;
        const uint32_t w5_0   = x_mid.c21 + tpow::sha_s1(w3_0);
        const uint32_t w7_0   = x_mid.c23 + tpow::sha_s1(w5_0);
        const uint32_t c25_0  = x_mid.c25 + tpow::sha_s1(w7_0);
        const uint32_t c26_0  = x_mid.w[10] + w3_0;
        const uint32_t c27_0  = tpow::sha_s0(w12_0);
        const uint32_t c28_0  = w12_0 + 0x11002000u + w5_0;
        const uint32_t c30_0  = 0x40680037u + w7_0;
        const uint32_t wk12_0 = tpow::sha_k(12) + w12_0;
        const uint32_t wk16_0 = tpow::sha_k(16) + x_mid.w16;
        const uint32_t wk17_0 = tpow::sha_k(17) + x_mid.w17;
        const uint32_t wk19_0 = tpow::sha_k(19) + w3_0;
        const uint32_t wk21_0 = tpow::sha_k(21) + w5_0;
        const uint32_t wk23_0 = tpow::sha_k(23) + w7_0;

        const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
        const unsigned off = q * 32u;
        const unsigned swz = off ^ ((off >> 3) & 48u);
        const uint32_t peer = unsigned(col ^ 1);
        const uint32_t rem_base = map_peer(base, peer);
        const uint32_t rem_full = map_peer(full, peer);
        for (int mt = first, step = 0; mt < M_tiles; mt += stride, ++step) {
            const unsigned slot = unsigned(step) & 3u;
            const unsigned local = unsigned(x0_row_base + mt * BM) * 2u + q;
            constexpr uint32_t kXor = TPOW_EMB_U8S8 ? 0x80808080u : 0u;
            uint32_t w[8] = {kXor, kXor, kXor, kXor, kXor, kXor, kXor, kXor};
            if (local < x_blocks) {
                uint32_t cur_w3 = w3_0, cur_w5 = w5_0, cur_w7 = w7_0;
                uint32_t cur_c25 = c25_0, cur_c26 = c26_0, cur_c27 = c27_0, cur_c28 = c28_0, cur_c30 = c30_0;
                uint32_t cur_wk12 = wk12_0, cur_wk19 = wk19_0, cur_wk21 = wk21_0, cur_wk23 = wk23_0;
                if (!no_carry) {
                    const uint32_t hi = static_cast<uint32_t>((x_first + local) >> 32);
                    if (hi != hi0) {
                        const uint32_t w12 = tpow::bswap32(hi);
                        cur_w3   = x_mid.c19 + w12;
                        cur_w5   = x_mid.c21 + tpow::sha_s1(cur_w3);
                        cur_w7   = x_mid.c23 + tpow::sha_s1(cur_w5);
                        cur_c25  = x_mid.c25 + tpow::sha_s1(cur_w7);
                        cur_c26  = x_mid.w[10] + cur_w3;
                        cur_c27  = tpow::sha_s0(w12);
                        cur_c28  = w12 + 0x11002000u + cur_w5;
                        cur_c30  = 0x40680037u + cur_w7;
                        cur_wk12 = tpow::sha_k(12) + w12;
                        cur_wk19 = tpow::sha_k(19) + cur_w3;
                        cur_wk21 = tpow::sha_k(21) + cur_w5;
                        cur_wk23 = tpow::sha_k(23) + cur_w7;
                    }
                }
                prg_x0_fast_hi(x_mid, lo0 + local,
                               cur_w3, cur_w5, cur_w7, cur_c25, cur_c26, cur_c27, cur_c28, cur_c30,
                               cur_wk12, wk16_0, wk17_0, cur_wk19, cur_wk21, cur_wk23, w);
                #pragma unroll
                for (auto& word : w) word = tpow::bswap32(word) ^ kXor;
            }
            if (step >= 4) {
                wait_parity_short(empty + slot * 8u, unsigned((step - 4) >> 2) & 1u);
            }
            const unsigned dst = slot * A + swz;
            *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
            *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
            const uint32_t rem_bar = rem_full + slot * 8u;
            asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(rem_base + dst), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(rem_bar) : "memory");
            asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                         :: "r"(rem_base + (dst ^ 16u)), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "r"(rem_bar) : "memory");
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("bar.sync 3, 128;" ::: "memory");
            if (tid == 256) {
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                             :: "r"(full + slot * 8u), "n"(A / 2) : "memory");
            }
        }
    } else {
        wait_parity(weights, 0);
        constexpr uint64_t kDescHi = (2ull << 62) | (32ull << 32);
        const uint32_t da_base = __shfl_sync(0xffffffffu, (base >> 4) + (1u << 16) + wg * 256u, 0);
        const uint32_t db_base = __shfl_sync(0xffffffffu, ((base + kRing * A) >> 4) + (1u << 16), 0);
        const unsigned xvec0 = wire::xvec<64>(warp_in_wg * 16u + gid, t);
        for (int mt = first, step = 0; mt < M_tiles; mt += stride, ++step) {
            const unsigned slot = unsigned(step) & 3u;
            wait_parity(full + slot * 8u, unsigned(step >> 2) & 1u);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            const uint32_t da_lo = __shfl_sync(0xffffffffu, da_base + slot * (A >> 4), 0);
            const unsigned r_blk = unsigned(mt * BM) + wg * 64u;
            #pragma unroll 1
            for (int p = 0; p < NC; ++p) {
                const uint32_t db_lo = __shfl_sync(0xffffffffu, db_base + uint32_t(p) * (B >> 4), 0);
                const unsigned nt = unsigned(p * CN) + col;
                uint32_t c[128]{};
                if constexpr (ACC_OFFSET != 0u) {
                    #pragma unroll
                    for (auto& v : c) v = ACC_OFFSET;
                }
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                cute::warpgroup_arrive();
                mma_64x256x32(kDescHi | uint64_t(da_lo),      kDescHi | uint64_t(db_lo),      c, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
                mma_64x256x32(kDescHi | uint64_t(da_lo + 2u), kDescHi | uint64_t(db_lo + 2u), c, true,             std::make_index_sequence<128>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF) + p * 256;
                int8_t* dst0 = y_panel + size_t(tpow_schedule::act_offset(nt * 2u, r_blk)) + xvec0;

                #pragma unroll
                for (int g = 0; g < 4; ++g) {
                    uint32_t z0[4], z1[4];
                    #pragma unroll
                    for (int q = 0; q < 4; ++q) {
                        uint4 bz = reinterpret_cast<const uint4*>(b_tile + g * 64)[q * 4 + t];
                        int a0 = g * 32 + q * 8;
                        uint32_t r00 = c[a0 + 0] * kQMul + bz.y;
                        uint32_t r01 = c[a0 + 1] * kQMul + bz.x;
                        uint32_t r10 = c[a0 + 2] * kQMul + bz.y;
                        uint32_t r11 = c[a0 + 3] * kQMul + bz.x;
                        uint32_t r02 = c[a0 + 4] * kQMul + bz.w;
                        uint32_t r03 = c[a0 + 5] * kQMul + bz.z;
                        uint32_t r12 = c[a0 + 6] * kQMul + bz.w;
                        uint32_t r13 = c[a0 + 7] * kQMul + bz.z;
                        z0[q] = pack_top(r00, r01, r02, r03);
                        z1[q] = pack_top(r10, r11, r12, r13);
                    }
                    int8_t* dst_g = dst0 + (g >> 1) * tpow_schedule::kActStride + (g & 1) * 4096;
#if TPOW_EMB_NA
                    uint64_t ypol0, ypol1;
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol0));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]), "l"(ypol0) : "memory");
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol1));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]), "l"(ypol1) : "memory");
#else
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
#endif
                }
            }
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
            if ((tid & 127) == 0) {
                const uint32_t ebar = empty + slot * 8u;
                const uint32_t pebar = map_peer(ebar, unsigned(col ^ 1));
                asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(ebar) : "memory");
                asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(pebar) : "memory");
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
#else
    // Split producer (wg == 2) and consumer (wg < 2) loops so ptxas allocates disjoint
    // register live ranges (eliminating 26 LDG/tile in wg == 2 with 0 spills in wg < 2).
    if (wg == 2) {
        const tpow::PrgMidstate x_mid = input->mid;
        const uint64_t x_first = input->first;
        const uint32_t x_blocks = input->blocks;
        for (int mt = first - stride, step = -1; mt < M_tiles; mt += stride, ++step) {
            const unsigned slot = unsigned(step) & 1u;
            if (mt + stride < M_tiles) {
                const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
                const unsigned local = unsigned(x0_row_base + (mt + stride) * BM) * 2u + q;
                constexpr uint32_t kXor = TPOW_EMB_U8S8 ? 0x80808080u : 0u;
                uint32_t w[8] = {kXor, kXor, kXor, kXor, kXor, kXor, kXor, kXor};
                if (local < x_blocks) {
                    tpow::prg_block_mid(x_mid, x_first + local, w);
                    #pragma unroll
                    for (auto& word : w) word = tpow::bswap32(word) ^ kXor;
                }
                const unsigned off = q * 32u;
                const unsigned dst = (slot ^ 1u) * A + (off ^ ((off >> 3) & 48u));
                *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
                *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
                uint32_t remote;
                asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(base + dst), "r"(col ^ 1));
                asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]) : "memory");
                asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]) : "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            }
            asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        }
    } else {
        for (int mt = first - stride, step = -1; mt < M_tiles; mt += stride, ++step) {
            const unsigned slot = unsigned(step) & 1u;
            if (step < 0) {
                wait_parity(weights, 0);
            } else {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                uint64_t da = desc_sw64(base + slot * A + wg * 4096);
                const int r0 = mt * BM + wg * 64 + warp_in_wg * 16 + gid;
                const unsigned xvec0 = wire::xvec<64>(r0 & 63, t);
                #pragma unroll 1
                for (int p = 0; p < NC; ++p) {
                    uint64_t db = desc_sw64(base + 2 * A + p * B);
                    int nt = p * CN + col;
                    uint32_t c[128]{};
                    if constexpr (ACC_OFFSET != 0u) {
                        #pragma unroll
                        for (auto& v : c) v = ACC_OFFSET;
                    }
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);
                    cute::warpgroup_arrive();
                    mma_64x256x32(da + 0, db + 0, c, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
                    mma_64x256x32(da + 2, db + 2, c, true,             std::make_index_sequence<128>{});
                    cute::warpgroup_commit_batch();
                    cute::warpgroup_wait<0>();
                    #pragma unroll
                    for (auto& v : c) cute::warpgroup_fence_operand(v);

                    const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF) + (nt / CN) * 256;
                    int8_t* dst0 = y_panel + size_t(tpow_schedule::act_offset(unsigned(nt * 2), unsigned(r0 & ~63))) + xvec0;

                    #pragma unroll
                    for (int g = 0; g < 4; ++g) {
                        uint32_t z0[4], z1[4];
                        #pragma unroll
                        for (int q = 0; q < 4; ++q) {
                            uint4 bz = reinterpret_cast<const uint4*>(b_tile + g * 64)[q * 4 + t];
                            int a0 = g * 32 + q * 8;
                            uint32_t r00 = c[a0 + 0] * kQMul + bz.y;
                            uint32_t r01 = c[a0 + 1] * kQMul + bz.x;
                            uint32_t r10 = c[a0 + 2] * kQMul + bz.y;
                            uint32_t r11 = c[a0 + 3] * kQMul + bz.x;
                            uint32_t r02 = c[a0 + 4] * kQMul + bz.w;
                            uint32_t r03 = c[a0 + 5] * kQMul + bz.z;
                            uint32_t r12 = c[a0 + 6] * kQMul + bz.w;
                            uint32_t r13 = c[a0 + 7] * kQMul + bz.z;
                            z0[q] = pack_top(r00, r01, r02, r03);
                            z1[q] = pack_top(r10, r11, r12, r13);
                        }
                        int8_t* dst_g = dst0 + (g >> 1) * tpow_schedule::kActStride + (g & 1) * 4096;
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
                    }
                }
            }
            asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        }
    }
#endif
}

template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset>
struct CachedEmbedPanelV4Op {
    static constexpr int kSmemBytes = embed_panel_v4_smem_bytes<CN>();

    const EmbedInput* input = nullptr;
    CUtensorMap tmap_w0{};
    const uint32_t* b0_adj = nullptr;
    int8_t* y_panel = nullptr;
    int M_rows = 0;
    int n_pairs = 0;

    // The X0 descriptor covers all kBundle slices.
    int init(int M_rows_per_grid, int total_x0_rows,
             const int8_t* x0_ptr, const int8_t* w0_ptr,
             const uint32_t* b0_adj_ptr, int8_t* y_panel_ptr, int sm_count) {
        (void)total_x0_rows;
        M_rows = M_rows_per_grid;
        b0_adj = b0_adj_ptr;
        y_panel = y_panel_ptr;
        input = reinterpret_cast<const EmbedInput*>(x0_ptr);
        if (detail::make_tmap_sw64(&tmap_w0, w0_ptr, 64, 4096, 64, 256) != 0) return -1;

        auto kern = embed_panel_v4_kernel<CN, ACC_OFFSET>;
        if (cudaFuncSetAttribute(kern, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmemBytes) != cudaSuccess) {
            return -1;
        }
        n_pairs = sm_count / CN;
        return (n_pairs > 0) ? 0 : -1;
    }

    int run(cudaStream_t stream, int x0_row_base = 0, int active_rows = -1, int override_pairs = -1,
            int8_t* override_y = nullptr) const {
        const int mr = (active_rows > 0) ? active_rows : M_rows;
        if (mr % 128) return -1;
        const int mt = mr / 128;
        const int pairs = (override_pairs > 0 && override_pairs <= n_pairs) ? override_pairs : n_pairs;
        int8_t* yp = (override_y != nullptr) ? override_y : y_panel;
        embed_panel_v4_kernel<CN, ACC_OFFSET>
            <<<dim3(unsigned(pairs * CN), 1u, 1u), 384, kSmemBytes, stream>>>(
                input, tmap_w0, b0_adj, yp, mr, mt, x0_row_base);
        return (cudaGetLastError() == cudaSuccess) ? 0 : -1;
    }
};

} // namespace tpow_embed_v4
