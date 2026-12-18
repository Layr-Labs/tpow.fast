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

#ifndef TPOW_EMBED_V4_OPT
#define TPOW_EMBED_V4_OPT 3
#endif
#ifndef TPOW_EMBED_SETMAXNREG
#define TPOW_EMBED_SETMAXNREG 1
#endif
#ifndef TPOW_EMBED_PINGPONG
#define TPOW_EMBED_PINGPONG 1
#endif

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

template <size_t... I>
__device__ __forceinline__ void mma_64x256x32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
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
#if TPOW_EMBED_V4_OPT == 0
    if (tid < 32) {
        unsigned elected;
        asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
        if (elected) {
            #pragma unroll
            for (int j = 0; j < 3; ++j)
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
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
    // Step -1 generates the first slot while the weight panels arrive.
    for (int mt = first - stride, step = -1; mt < M_tiles; mt += stride, ++step) {
        const unsigned slot = unsigned(step) & 1u;
        if (wg == 2) {
            if (mt + stride < M_tiles) {
                // Each of the two CTAs produces one half and delivers it
                // to both consumers. The leader is independent of the current WGMMA.
                const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
                const unsigned local = unsigned(x0_row_base + (mt + stride) * BM) * 2u + q;
                uint32_t w[8]{};
                if (local < input->blocks) {
                    tpow::prg_block_mid(input->mid, input->first + local, w);
                    #pragma unroll
                    for (auto& word : w) word = tpow::bswap32(word);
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
        } else if (step < 0) {
            wait_parity(weights, 0);
        } else {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        uint64_t da = desc_sw64(base + slot * A + wg * 4096);
        #pragma unroll 1
        for (int p = 0; p < NC; ++p) {
            uint64_t db = desc_sw64(base + 2 * A + p * B);
            int nt = p * CN + col;
            uint32_t c[128];
            if constexpr (ACC_OFFSET != 0u) {
                #pragma unroll
                for (auto& v : c) v = ACC_OFFSET;
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);
            }
            cute::warpgroup_arrive();
            mma_64x256x32(da + 0, db + 0, c, ACC_OFFSET != 0u, std::make_index_sequence<128>{});
            mma_64x256x32(da + 2, db + 2, c, true,             std::make_index_sequence<128>{});
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);

            const int r0 = mt * BM + wg * 64 + warp_in_wg * 16 + gid;
            const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF) + (nt / CN) * 256;

            // Keep the public parent's adjacent 128-channel panels within each strip.
            int8_t* p0_r0 = y_panel + tpow_schedule::act_offset(nt * 2, r0&~63);
            int8_t* p1_r0 = p0_r0 + tpow_schedule::kActStride;

            #pragma unroll
            for (int g = 0; g < 4; ++g) {
                uint2 bp[8];
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    uint4 z = reinterpret_cast<const uint4*>(b_tile + g * 64)[j * 4 + t];
                    bp[2*j] = make_uint2(z.x, z.y);
                    bp[2*j+1] = make_uint2(z.z, z.w);
                }
                int8_t* base_r0 = (g < 2 ? p0_r0 : p1_r0) + wire::xvec<TPOW_X_SWIZZLE>(r0&63,(g%2)*4+t);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    uint32_t p[16];
                    #pragma unroll
                    for (int j = 0; j < 8; ++j) {
                        int a = g * 32 + j * 4 + i * 2;
                        p[j * 2]     = c[a]     * kQMul + bp[j].x;
                        p[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
                    }
                    uint32_t o0 = pack_top(p[0],  p[1],  p[2],  p[3]);
                    uint32_t o1 = pack_top(p[4],  p[5],  p[6],  p[7]);
                    uint32_t o2 = pack_top(p[8],  p[9],  p[10], p[11]);
                    uint32_t o3 = pack_top(p[12], p[13], p[14], p[15]);
                    {
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(base_r0 + i * (8 * TPOW_X_SWIZZLE)), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                    }
                }
            }
        }
        }
        // Consumers finish the old slot and the producer publishes the other.
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
#else
    // V2 Optimized Embed:
    static_assert(ACC_OFFSET == 0u, "TPOW_EMBED_V4_OPT requires ACC_OFFSET == 0");
    // - 2-slot decoupled mbarrier (ready[2] count=256, empty[2] count=2): 0 barrier.cluster/CCTL.IVALL in loop!
    // - Hoisted EmbedInput in wg==2 (-506 LDGs)
    // - Division-free (strip, sub) stepping + 1-pointer constant-displacement STG (SW32/SW64)
    // - OPT==1: MMA_64x256x32 + g=0 bias prefetch before warpgroup_wait<0>()
    // - OPT==2: 2x MMA_64x128x32 ping-pong (c0[64]/c1[64]) overlapping WGMMA & epilogue STG 100%!
    const uint32_t empty_bar = full + 24; // full+0, full+8 = ready[0..1]; full+16 = weights; full+24, full+32 = empty[0..1]
    if (tid < 32) {
        unsigned elected;
        asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
        if (elected) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 256;" :: "r"(full + 0) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 256;" :: "r"(full + 8) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;"   :: "r"(weights) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;"   :: "r"(empty_bar + 0) : "memory");
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 2;"   :: "r"(empty_bar + 8) : "memory");
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(weights), "r"(NC * B) : "memory");
            #pragma unroll
            for (int p = 0; p < NC; ++p)
                tma_load_cta(base + 2 * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
        }
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    const int peer_rank = col ^ 1;
    const int n_steps = (M_tiles - 1 - first) / stride + 1;

    if (wg == 2) {
#if TPOW_EMBED_SETMAXNREG && (TPOW_EMBED_V4_OPT != 3) && defined(__CUDA_ARCH_FEAT_SM90_ALL)
        asm volatile("setmaxnreg.dec.sync.aligned.u32 40;" ::: "memory");
#endif
        const EmbedInput in = *input;
        const unsigned q = unsigned(tid - 256) + unsigned(col) * 128u;
        const unsigned off = q * 32u;
        const unsigned swz = off ^ ((off >> 3) & 48u);
        uint32_t rem_smem0, rem_smem1, rem_rdy0, rem_rdy1;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_smem0) : "r"(base + swz), "r"(peer_rank));
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_smem1) : "r"(base + A + swz), "r"(peer_rank));
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_rdy0)  : "r"(full + 0), "r"(peer_rank));
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_rdy1)  : "r"(full + 8), "r"(peer_rank));

        unsigned local = unsigned(x0_row_base + first * BM) * 2u + q;
        const unsigned local_step = unsigned(stride * BM) * 2u;

        #pragma unroll 1
        for (int step = 0; step < n_steps; ++step, local += local_step) {
            const unsigned slot = unsigned(step) & 1u;
            if (step >= 2) {
                const unsigned ebar = empty_bar + slot * 8u;
                const unsigned epar = ((unsigned(step) >> 1) ^ 1u) & 1u;
                asm volatile("{ .reg .pred p;\n"
                             "again_e: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                             "@!p bra again_e; }" :: "r"(ebar), "r"(epar) : "memory");
            }
            uint32_t w[8]{};
            if (local < in.blocks) {
                tpow::prg_block_mid(in.mid, in.first + local, w);
                #pragma unroll
                for (auto& word : w) word = tpow::bswap32(word);
            }
            const unsigned dst = slot * A + swz;
            *reinterpret_cast<uint4*>(smem + dst) = make_uint4(w[0], w[1], w[2], w[3]);
            *reinterpret_cast<uint4*>(smem + (dst ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
            const uint32_t remote = slot ? rem_smem1 : rem_smem0;
            asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "r"(remote), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]) : "memory");
            asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "r"(remote ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]) : "memory");
            asm volatile("mbarrier.arrive.release.cta.shared::cta.b64 _, [%0];"
                         :: "r"(full + slot * 8u) : "memory");
            asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                         :: "r"(slot ? rem_rdy1 : rem_rdy0) : "memory");
        }
    } else {
#if TPOW_EMBED_SETMAXNREG && (TPOW_EMBED_V4_OPT != 3) && defined(__CUDA_ARCH_FEAT_SM90_ALL)
        asm volatile("setmaxnreg.inc.sync.aligned.u32 232;" ::: "memory");
#endif
        wait_parity(weights, 0);
        uint32_t rem_emp0 = 0, rem_emp1 = 0;
        if (tid == 0) {
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_emp0) : "r"(empty_bar + 0), "r"(peer_rank));
            asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem_emp1) : "r"(empty_bar + 8), "r"(peer_rank));
        }

        // Division-free strip/sub tracking: 128-row tile = 1/3 of a 384-row strip!
        // Hoist thread-local xvec offset once outside all loops!
        const int r_in64 = warp_in_wg * 16 + gid;
        constexpr unsigned kXvecG1Delta = (TPOW_X_SWIZZLE == 32 || TPOW_X_SWIZZLE == 64) ? 4096u : 0u;
        static_assert(TPOW_X_SWIZZLE == 32 || TPOW_X_SWIZZLE == 64, "1-ptr embed requires SW32 or SW64");
        int8_t* const y_thr = y_panel + wire::xvec<TPOW_X_SWIZZLE>(r_in64, t);
        int strip = first / 3;
        int sub = first % 3;
        const int strip_inc = stride / 3;
        const int sub_inc = stride % 3;

        const uint64_t da0 = desc_sw64(base + 0 * A + wg * 4096);
        const uint64_t da1 = desc_sw64(base + 1 * A + wg * 4096);

        #pragma unroll 1
        for (int step = 0; step < n_steps; ++step) {
            const unsigned slot = unsigned(step) & 1u;
            const unsigned parity = (unsigned(step) >> 1) & 1u;
            wait_parity(full + slot * 8u, parity);
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

            const uint64_t da = slot ? da1 : da0;
            // Base row offset inside the 384-row strip: (sub * 128 + wg * 64) * 128 bytes
            const unsigned strip_base = unsigned(strip) * (32u * tpow_schedule::kActStride)
                                      + unsigned(sub * 128 + wg * 64) * 128u;
            int8_t* p_base = y_thr + strip_base + unsigned(col * 2) * tpow_schedule::kActStride;
            const uint32_t* b_ptr = reinterpret_cast<const uint32_t*>(smem + BIAS_OFF);

#if TPOW_EMBED_V4_OPT == 1
            // Clean 64x256x32 with g=0 bias prefetch before warpgroup_wait<0>() & 1-ptr STG.
            // Optional 2-WG ping-pong stagger: wg==0 runs WGMMA(p) while wg==1 runs epilogue+STG(p-1)!
            #pragma unroll 1
            for (int p = 0; p < NC; ++p) {
#if TPOW_EMBED_PINGPONG
                if (wg == 1) asm volatile("barrier.sync.aligned 2, 256;" ::: "memory");
                if (wg == 0 && p > 0) asm volatile("barrier.sync.aligned 3, 256;" ::: "memory");
#endif
                uint64_t db = desc_sw64(base + 2 * A + p * B);
                uint32_t c[128];
                cute::warpgroup_arrive();
                mma_64x256x32(da + 0, db + 0, c, false, std::make_index_sequence<128>{});
                mma_64x256x32(da + 2, db + 2, c, true,  std::make_index_sequence<128>{});
                cute::warpgroup_commit_batch();
#if TPOW_EMBED_PINGPONG
                if (wg == 0) asm volatile("barrier.arrive.aligned 2, 256;" ::: "memory");
                if (wg == 1 && p + 1 < NC) asm volatile("barrier.arrive.aligned 3, 256;" ::: "memory");
#endif
                // Prefetch g=0 biases while WGMMA executes!
                uint4 bz0[4];
                #pragma unroll
                for (int j = 0; j < 4; ++j)
                    bz0[j] = reinterpret_cast<const uint4*>(b_ptr + p * 256)[j * 4 + t];
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                int8_t* p0 = p_base + unsigned(p * 4) * tpow_schedule::kActStride;
                #pragma unroll
                for (int g = 0; g < 4; ++g) {
                    uint2 bp[8];
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        uint4 z = (g == 0) ? bz0[j] : reinterpret_cast<const uint4*>(b_ptr + p * 256 + g * 64)[j * 4 + t];
                        bp[2*j] = make_uint2(z.x, z.y);
                        bp[2*j+1] = make_uint2(z.z, z.w);
                    }
                    const unsigned disp = (g >= 2 ? tpow_schedule::kActStride : 0u) + (g & 1 ? kXvecG1Delta : 0u);
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        uint32_t qv[16];
                        #pragma unroll
                        for (int j = 0; j < 8; ++j) {
                            int a = g * 32 + j * 4 + i * 2;
                            qv[j * 2]     = c[a]     * kQMul + bp[j].x;
                            qv[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
                        }
                        uint32_t o0 = pack_top(qv[0],  qv[1],  qv[2],  qv[3]);
                        uint32_t o1 = pack_top(qv[4],  qv[5],  qv[6],  qv[7]);
                        uint32_t o2 = pack_top(qv[8],  qv[9],  qv[10], qv[11]);
                        uint32_t o3 = pack_top(qv[12], qv[13], qv[14], qv[15]);
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(p0 + disp + i * (8 * TPOW_X_SWIZZLE)), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                    }
                }
            }
#elif TPOW_EMBED_V4_OPT == 3
            // V3 Co-Resident Mode: Single-buffer MMA_64x128x32 (c[64]) + 2-WG ping-pong + g=0 bias prefetch.
            // Uses ONLY 104 static regs/thread (384*104 = 39,936 regs/CTA -> 25,600 regs FREE/SM) + 98.8 KiB SMEM
            // (131.5 KiB FREE/SM) -> TRUE 132-SM co-residency with head_digest_kernel (15,360 regs, 50.7-99 KiB SMEM)!
            #pragma unroll 1
            for (int k = 0; k < 2 * NC; ++k) {
#if TPOW_EMBED_PINGPONG
                if (wg == 1) asm volatile("barrier.sync.aligned 2, 256;" ::: "memory");
                if (wg == 0 && k > 0) asm volatile("barrier.sync.aligned 3, 256;" ::: "memory");
#endif
                uint64_t db = desc_sw64(base + 2 * A + k * 8192);
                uint32_t c[64];
                cute::warpgroup_arrive();
                mma_64x128x32(da + 0, db + 0, c, false, std::make_index_sequence<64>{});
                mma_64x128x32(da + 2, db + 2, c, true,  std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
#if TPOW_EMBED_PINGPONG
                if (wg == 0) asm volatile("barrier.arrive.aligned 2, 256;" ::: "memory");
                if (wg == 1 && k + 1 < 2 * NC) asm volatile("barrier.arrive.aligned 3, 256;" ::: "memory");
#endif
                uint4 bz0[4];
                #pragma unroll
                for (int j = 0; j < 4; ++j)
                    bz0[j] = reinterpret_cast<const uint4*>(b_ptr + k * 128)[j * 4 + t];
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c) cute::warpgroup_fence_operand(v);

                const int p = k >> 1, h = k & 1;
                int8_t* p0 = p_base + unsigned(p * 4 + h) * tpow_schedule::kActStride;
                #pragma unroll
                for (int g = 0; g < 2; ++g) {
                    uint2 bp[8];
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        uint4 z = (g == 0) ? bz0[j] : reinterpret_cast<const uint4*>(b_ptr + k * 128 + 64)[j * 4 + t];
                        bp[2*j] = make_uint2(z.x, z.y);
                        bp[2*j+1] = make_uint2(z.z, z.w);
                    }
                    const unsigned disp = g ? kXvecG1Delta : 0u;
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        uint32_t qv[16];
                        #pragma unroll
                        for (int j = 0; j < 8; ++j) {
                            int a = g * 32 + j * 4 + i * 2;
                            qv[j * 2]     = c[a]     * kQMul + bp[j].x;
                            qv[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
                        }
                        uint32_t o0 = pack_top(qv[0],  qv[1],  qv[2],  qv[3]);
                        uint32_t o1 = pack_top(qv[4],  qv[5],  qv[6],  qv[7]);
                        uint32_t o2 = pack_top(qv[8],  qv[9],  qv[10], qv[11]);
                        uint32_t o3 = pack_top(qv[12], qv[13], qv[14], qv[15]);
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(p0 + disp + i * (8 * TPOW_X_SWIZZLE)), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                    }
                }
            }
#else
            // OPT == 2: Double-buffered 2x MMA_64x128x32 ping-pong (c0[64] / c1[64])
            // Overlaps epilogue requant + STG.E.EF.128 100% with next half-panel WGMMA!
            uint32_t c0[64], c1[64];
            auto emit_half = [&](uint32_t* c, int k) {
                const uint32_t* bh = b_ptr + k * 128;
                const int p = k >> 1;
                const int h = k & 1;
                int8_t* p0 = p_base + unsigned(p * 4 + h) * tpow_schedule::kActStride;
                #pragma unroll
                for (int g = 0; g < 2; ++g) {
                    uint2 bp[8];
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        uint4 z = reinterpret_cast<const uint4*>(bh + g * 64)[j * 4 + t];
                        bp[2*j] = make_uint2(z.x, z.y);
                        bp[2*j+1] = make_uint2(z.z, z.w);
                    }
                    const unsigned disp = g ? kXvecG1Delta : 0u;
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        uint32_t qv[16];
                        #pragma unroll
                        for (int j = 0; j < 8; ++j) {
                            int a = g * 32 + j * 4 + i * 2;
                            qv[j * 2]     = c[a]     * kQMul + bp[j].x;
                            qv[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
                        }
                        uint32_t o0 = pack_top(qv[0],  qv[1],  qv[2],  qv[3]);
                        uint32_t o1 = pack_top(qv[4],  qv[5],  qv[6],  qv[7]);
                        uint32_t o2 = pack_top(qv[8],  qv[9],  qv[10], qv[11]);
                        uint32_t o3 = pack_top(qv[12], qv[13], qv[14], qv[15]);
                        asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                     :: "l"(p0 + disp + i * (8 * TPOW_X_SWIZZLE)), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                    }
                }
            };
            // Prologue: launch p=0, h=0 into c0
            {
                uint64_t db0 = desc_sw64(base + 2 * A);
                cute::warpgroup_arrive();
                mma_64x128x32(da + 0, db0 + 0, c0, false, std::make_index_sequence<64>{});
                mma_64x128x32(da + 2, db0 + 2, c0, true,  std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
            }
            // Branchless steady-state ping-pong: p = 0 .. NC - 2 (each step runs h=1 -> emit h=0, then next h=0 -> emit h=1)
            #pragma unroll 1
            for (int p = 0; p < NC - 1; ++p) {
                uint64_t db1 = desc_sw64(base + 2 * A + (2 * p + 1) * 8192);
                cute::warpgroup_arrive();
                mma_64x128x32(da + 0, db1 + 0, c1, false, std::make_index_sequence<64>{});
                mma_64x128x32(da + 2, db1 + 2, c1, true,  std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<1>();
                #pragma unroll
                for (auto& v : c0) cute::warpgroup_fence_operand(v);
                emit_half(c0, 2 * p);

                uint64_t db2 = desc_sw64(base + 2 * A + (2 * p + 2) * 8192);
                cute::warpgroup_arrive();
                mma_64x128x32(da + 0, db2 + 0, c0, false, std::make_index_sequence<64>{});
                mma_64x128x32(da + 2, db2 + 2, c0, true,  std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<1>();
                #pragma unroll
                for (auto& v : c1) cute::warpgroup_fence_operand(v);
                emit_half(c1, 2 * p + 1);
            }
            // Tail: launch p = NC - 1, h = 1 into c1, retire & emit c0 (2*NC-2), drain & emit c1 (2*NC-1)
            {
                uint64_t db_last = desc_sw64(base + 2 * A + (2 * NC - 1) * 8192);
                cute::warpgroup_arrive();
                mma_64x128x32(da + 0, db_last + 0, c1, false, std::make_index_sequence<64>{});
                mma_64x128x32(da + 2, db_last + 2, c1, true,  std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<1>();
                #pragma unroll
                for (auto& v : c0) cute::warpgroup_fence_operand(v);
                emit_half(c0, 2 * NC - 2);
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& v : c1) cute::warpgroup_fence_operand(v);
                emit_half(c1, 2 * NC - 1);
            }
#endif
            // Release slot to both local and remote wg==2 producers
            asm volatile("barrier.sync.aligned 1, 256;" ::: "memory");
            if (tid == 0) {
                asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                             :: "r"(empty_bar + slot * 8u) : "memory");
                asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                             :: "r"(slot ? rem_emp1 : rem_emp0) : "memory");
            }
            strip += strip_inc;
            sub += sub_inc;
            if (sub >= 3) { sub -= 3; ++strip; }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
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
