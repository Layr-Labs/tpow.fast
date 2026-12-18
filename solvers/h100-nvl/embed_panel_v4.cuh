// Two 64-row consumers per CTA. A third warpgroup expands X during the previous tile.
// Double-buffer the K=64 input rows. The output uses the same permutation
// and SW128 vector addresses as the hidden layers. ACC_OFFSET must match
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

namespace tpow_embed_v4 {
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

__device__ __forceinline__ uint64_t desc_sw64_lo(uint32_t lo16) {
    return (2ull << 62) | (32ull << 32) | (1ull << 16) | uint64_t(lo16);
}

template <size_t... I>
__device__ __forceinline__ void mma_64x128x32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x128x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x128x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

template <uint32_t ACC_OFFSET>
__device__ __forceinline__ void issue_64x128(uint32_t da_lo, uint32_t db_lo, uint32_t* c) {
    if constexpr (ACC_OFFSET != 0u) {
        #pragma unroll
        for (int k = 0; k < 64; ++k) c[k] = ACC_OFFSET;
    }
    #pragma unroll
    for (int k = 0; k < 64; ++k) cute::warpgroup_fence_operand(c[k]);
    const uint64_t da0 = desc_sw64_lo(da_lo);
    const uint64_t db0 = desc_sw64_lo(db_lo);
    cute::warpgroup_arrive();
    mma_64x128x32(da0,      db0,      c, ACC_OFFSET != 0u, std::make_index_sequence<64>{});
    mma_64x128x32(da0 + 2u, db0 + 2u, c, true,             std::make_index_sequence<64>{});
    cute::warpgroup_commit_batch();
}

// Streaming 64x128 epilogue: direct 32-bit shared bias loads (b_sh includes t*16)
// and pre-swizzled g=0 output ptr p_g0 (since wire::xvec<64>(r, 4+t) == wire::xvec<64>(r, t) + 4096).
__device__ __forceinline__ void epilogue_64x128(uint32_t* c, uint32_t b_sh, int8_t* p_g0) {
    #pragma unroll
    for (int k = 0; k < 64; ++k) cute::warpgroup_fence_operand(c[k]);
    #pragma unroll
    for (int g = 0; g < 2; ++g) {
        uint32_t o0[4], o1[4];
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            uint32_t bx, by, bz, bw;
            asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                         : "=r"(bx), "=r"(by), "=r"(bz), "=r"(bw)
                         : "r"(b_sh + unsigned(g * 256 + m * 64)));
            const int a0 = g * 32 + (2 * m) * 4;
            const int a1 = a0 + 4;
            o0[m] = pack_top(c[a0 + 0] * kQMul + bx, c[a0 + 1] * kQMul + by,
                             c[a1 + 0] * kQMul + bz, c[a1 + 1] * kQMul + bw);
            o1[m] = pack_top(c[a0 + 2] * kQMul + bx, c[a0 + 3] * kQMul + by,
                             c[a1 + 2] * kQMul + bz, c[a1 + 3] * kQMul + bw);
        }
        int8_t* dst = p_g0 + g * 4096;
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dst),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]) : "memory");
        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "l"(dst + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]) : "memory");
    }
}

} // namespace detail

template <int CN = 2>
constexpr int embed_panel_v4_smem_bytes() {
    return 2 * 128 * 64 + (16 / CN) * 256 * 64 + 256 + (16 / CN) * 1024;
}

// Keep eight W0 panels in each CTA. Stage X0 in two 8192-byte slots.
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
    constexpr int BM = 128, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const int first = blockIdx.x / CN, col = blockIdx.x % CN;
    const int stride = gridDim.x / CN;
    if (first >= M_tiles) return;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + 16;
    const int tid = threadIdx.x, wg = tid / 128, warp_in_wg = tid / 32 % 4;
    const int gid = tid % 32 / 4, t = tid % 4;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
    }
    if (tid < 32) {
        unsigned el;
        asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(el));
        if (el) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(weights), "r"(NC * B) : "memory");
            #pragma unroll
            for (int p = 0; p < NC; ++p)
                tma_load_cta(base + 2 * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
        }
    }
    // Both remote shared arrays must exist before either warpgroup writes.
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    // Preserve strided mt += stride (lockstep HBM3/uTLB coalescing across all active pairs)
    // with role-split producer/consumer loops and zero-spill K_PIPE=8 MMA_64x128x32 ping-pong.
    const int n_steps = (M_tiles - 1 - first) / stride + 1;
    if (wg == 2) {
        const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
        const unsigned off = q * 32u;
        const unsigned swz = off ^ ((off >> 3) & 48u);
        for (int step = -1, mt_next = first; step < n_steps; ++step, mt_next += stride) {
            if (mt_next < M_tiles) {
                const unsigned local = unsigned(x0_row_base + mt_next * BM) * 2u + q;
                uint32_t w[8]{};
                if (local < input->blocks) {
                    tpow::prg_block_mid(input->mid, input->first + local, w);
                    #pragma unroll
                    for (auto& word : w) word = tpow::bswap32(word);
                }
                const unsigned dst = ((unsigned(step) ^ 1u) & 1u) * A + swz;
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
        // Step -1 peeled: wait for resident W0 TMA, then sync with producer slot 0.
        wait_parity(weights, 0);
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

        const unsigned row_in_wg = unsigned(warp_in_wg * 16 + gid);
        const unsigned sub0 = unsigned(first) % 3u;
        int8_t* y_mt = y_panel
            + tpow_schedule::act_offset(unsigned(col * 2), unsigned(first * BM + wg * 64))
            + wire::xvec<64>(row_in_wg, unsigned(t));
        constexpr uint32_t kPanelStep = uint32_t(CN * 2) * tpow_schedule::kActStride;
        const uint32_t d_strip = uint32_t(stride) / 3u;
        const uint32_t d_sub   = uint32_t(stride) % 3u;
        const uint32_t step_nowrap = TPOW_BLOCK384
            ? (d_strip * (32u * tpow_schedule::kActStride) + d_sub * (128u * 128u))
            : (uint32_t(stride) * (BM * 128u));
        const uint32_t step_wrap = (d_strip + 1u) * (32u * tpow_schedule::kActStride)
                                 - (3u - d_sub) * (128u * 128u);
        // Pack (sub[29:28] | slot[24] | rem[23:0]) into 1 live register (0 spills at 168R).
        uint32_t state = (sub0 << 28) | uint32_t(n_steps);
        while ((state & 0x00FFFFFFu) != 0u) {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            const uint32_t slot = (state >> 24) & 1u;
            const uint32_t da_lo = (base + slot * A + (uint32_t(threadIdx.x) >> 7) * 4096u) >> 4;
            // 2 chunks x 4 panels (8 x 64x128 ping-pong, draining at back-edge -> 0 C7514, 14/16 DEPBAR<1>).
            #pragma unroll 1
            for (uint32_t ch = 0u; ch < 2u; ++ch, y_mt += 4u * kPanelStep) {
                uint32_t db_lo = ((base + 2u * A) >> 4) + ch * 4096u;
                asm volatile("" : "+r"(db_lo));
                const uint32_t b_sh = base + BIAS_OFF + ch * 4096u + (uint32_t(threadIdx.x) & 3u) * 16u;
                uint32_t c0[64], c1[64];
                issue_64x128<ACC_OFFSET>(da_lo, db_lo +    0u, c0);
                issue_64x128<ACC_OFFSET>(da_lo, db_lo +  512u, c1); cute::warpgroup_wait<1>(); epilogue_64x128(c0, b_sh +    0u, y_mt + (0u * kPanelStep));
                issue_64x128<ACC_OFFSET>(da_lo, db_lo + 1024u, c0); cute::warpgroup_wait<1>(); epilogue_64x128(c1, b_sh +  512u, y_mt + (0u * kPanelStep + tpow_schedule::kActStride));
                issue_64x128<ACC_OFFSET>(da_lo, db_lo + 1536u, c1); cute::warpgroup_wait<1>(); epilogue_64x128(c0, b_sh + 1024u, y_mt + (1u * kPanelStep));
                issue_64x128<ACC_OFFSET>(da_lo, db_lo + 2048u, c0); cute::warpgroup_wait<1>(); epilogue_64x128(c1, b_sh + 1536u, y_mt + (1u * kPanelStep + tpow_schedule::kActStride));
                issue_64x128<ACC_OFFSET>(da_lo, db_lo + 2560u, c1); cute::warpgroup_wait<1>(); epilogue_64x128(c0, b_sh + 2048u, y_mt + (2u * kPanelStep));
                issue_64x128<ACC_OFFSET>(da_lo, db_lo + 3072u, c0); cute::warpgroup_wait<1>(); epilogue_64x128(c1, b_sh + 2560u, y_mt + (2u * kPanelStep + tpow_schedule::kActStride));
                issue_64x128<ACC_OFFSET>(da_lo, db_lo + 3584u, c1); cute::warpgroup_wait<1>(); epilogue_64x128(c0, b_sh + 3072u, y_mt + (3u * kPanelStep));
                cute::warpgroup_wait<0>();                                                     epilogue_64x128(c1, b_sh + 3584u, y_mt + (3u * kPanelStep + tpow_schedule::kActStride));
            }
            y_mt -= 8u * kPanelStep;
            uint32_t sub = (state >> 28) + d_sub;
            if constexpr (TPOW_BLOCK384) {
                if (sub >= 3u) { sub -= 3u; y_mt += step_wrap; }
                else           { y_mt += step_nowrap; }
            } else {
                y_mt += step_nowrap;
            }
            state = (sub << 28) | (((state ^ (1u << 24)) & 0x0FFFFFFFu) - 1u);
            asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        }
    }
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
        M_rows = M_rows_per_grid;
        b0_adj = b0_adj_ptr;
        y_panel = y_panel_ptr;
        input = reinterpret_cast<const EmbedInput*>(x0_ptr);
        if (detail::make_tmap_sw64(&tmap_w0, w0_ptr, 64, 4096,                    64, 256) != 0) return -1;

        auto kern = embed_panel_v4_kernel<CN, ACC_OFFSET>;
        if (cudaFuncSetAttribute(kern, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmemBytes) != cudaSuccess) {
            return -1;
        }
        n_pairs = sm_count / CN;
        return (n_pairs > 0) ? 0 : -1;
    }

    int run(cudaStream_t stream, int x0_row_base = 0, int active_rows = -1) const {
        const int mr = (active_rows > 0) ? active_rows : M_rows;
        if (mr % 128) return -1;
        const int mt = mr / 128;
        embed_panel_v4_kernel<CN, ACC_OFFSET>
            <<<dim3(unsigned(n_pairs * CN), 1u, 1u), 384, kSmemBytes, stream>>>(
                input, tmap_w0, b0_adj, y_panel, mr, mt, x0_row_base);
        return (cudaGetLastError() == cudaSuccess) ? 0 : -1;
    }
};

} // namespace tpow_embed_v4
