// Two independent CTAs per 192-row tile, each with eight resident W0 and bias panels.
// Double-buffer the K=64 input rows. Writes 384-row blocked SW128 layout matching hidden<M,N>.
// Uses EL=1 unconditional elect.sync and 16x LDS.128 interleaved shared bias (preloading g=0 during WGMMA).
#pragma once

#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdint>
#include <cstdio>
#include <utility>

namespace tpow_embed_v4 {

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
    asm volatile("{ .reg .pred p;\n"
#if defined(TPOW_READY_SLEEP) && !TPOW_READY_SLEEP
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
#else
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
#endif
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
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
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

__device__ __forceinline__ int interleave_bias_idx(int t) {
    const int base16 = t & ~15;
    const int r = t & 15;
    const int half8 = r >> 3;
    const int lane4 = (r >> 1) & 3;
    const int sub2  = r & 1;
    return base16 + (lane4 << 2) + (half8 << 1) + sub2;
}

} // namespace detail

template <int CN = 2>
__host__ __device__ constexpr int embed_panel_v4_smem_bytes() {
    return 2 * 192 * 64 + (16 / CN) * 256 * 64 + 256 + (16 / CN) * 1024;
}

// Independent CTAs, two per row group. Keep eight immutable W0 and LDS.128-interleaved bias panels in each CTA.
template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset, bool BIAS_V4 = true>
__global__ void __launch_bounds__(384, 1)
embed_panel_v4_kernel(
    const __grid_constant__ CUtensorMap tmap_x0,
    const __grid_constant__ CUtensorMap tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ y_panel,
    int M_rows,
    int M_tiles,
    int x0_row_base)
{
    using namespace detail;
    static_assert(CN == 2);
    (void)M_rows;
    constexpr int BM = 192, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());

    const int first = blockIdx.x / CN, col = blockIdx.x % CN;
    const int stride = gridDim.x / CN;
    if (first >= M_tiles) return;

    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t full = base + BAR, weights = full + 16;
    const int tid = threadIdx.x;
    const int wg = tid / 128, warp_in_wg = (tid / 32) & 3;
    const int gid = (tid & 31) >> 2, t = tid & 3;
    const int local_r0 = wg * 64 + warp_in_wg * 16 + gid;

    // Unconditional single elect.sync -> EL=1 in sm_90a SASS.
    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const bool is_prod = (tid < 32) && elected;

    auto issue = [&](int mt, unsigned slot) {
        unsigned bar = full + slot * 8;
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(A) : "memory");
        // cute::TMA::CacheHintSm90::EVICT_FIRST = 0x12F0000000000000ULL
        tma_load_cta(base + slot * A, &tmap_x0, 0, x0_row_base + mt * BM, bar, 0x12F0000000000000ULL);
    };
    if (is_prod) {
        #pragma unroll
        for (int j = 0; j < 3; ++j)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(full + j * 8) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        issue(first, 0);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            // cute::TMA::CacheHintSm90::EVICT_LAST = 0x14F0000000000000ULL
            tma_load_cta(base + 2 * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }

    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 384) {
        const int p = j >> 8;
        const int c_in = j & 255;
        const int dst_idx = BIAS_V4 ? (p * 256 + interleave_bias_idx(c_in)) : j;
        cached[dst_idx] = b0_adj[(p * CN + col) * BN + c_in];
    }
    __syncthreads();
    wait_parity(weights, 0);

    const uint4* s_bias4 = reinterpret_cast<const uint4*>(smem + BIAS_OFF);
    const uint32_t da_wg_off = uint32_t(wg) * 4096u;
    const uint32_t swz_r0 = uint32_t(local_r0 & 7);

    for (int mt = first, step = 0; mt < M_tiles; mt += stride, ++step) {
        unsigned slot = unsigned(step) & 1u;
        if (is_prod && mt + stride < M_tiles) issue(mt + stride, slot ^ 1u);
        wait_parity(full + slot * 8, (unsigned(step) >> 1) & 1u);
        uint64_t da = desc_sw64(base + slot * A + da_wg_off);
        const size_t blk384_base = size_t(((mt >> 1) * 32) * 384 + (mt & 1) * 192 + local_r0);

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

            const uint4* b_tile4 = s_bias4 + p * 64;
            const uint32_t* b_tile = reinterpret_cast<const uint32_t*>(b_tile4);
            uint4 b0_q[4];
            if constexpr (BIAS_V4) {
                #pragma unroll
                for (int k = 0; k < 4; ++k) b0_q[k] = b_tile4[k * 4 + t];
            }

            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);

            // Direct 384-row blocked 32-panel SW128 layout:
            // panel_row(panel, r0) = ((mt / 2) * 32 + panel) * 384 + (mt % 2) * 192 + local_r0
            int8_t* p0_r0 = y_panel + (blk384_base + size_t(nt * 2) * 384u) * 128u;
            int8_t* p1_r0 = p0_r0 + 384u * 128u;

            #pragma unroll
            for (int g = 0; g < 4; ++g) {
                uint2 bp[8];
                if constexpr (BIAS_V4) {
                    if (g == 0) {
                        #pragma unroll
                        for (int k = 0; k < 4; ++k) {
                            bp[2 * k]     = make_uint2(b0_q[k].x, b0_q[k].y);
                            bp[2 * k + 1] = make_uint2(b0_q[k].z, b0_q[k].w);
                        }
                    } else {
                        #pragma unroll
                        for (int k = 0; k < 4; ++k) {
                            uint4 qv = b_tile4[(g * 4 + k) * 4 + t];
                            bp[2 * k]     = make_uint2(qv.x, qv.y);
                            bp[2 * k + 1] = make_uint2(qv.z, qv.w);
                        }
                    }
                } else {
                    #pragma unroll
                    for (int j = 0; j < 8; ++j) {
                        bp[j] = *reinterpret_cast<const uint2*>(b_tile + g * 64 + j * 8 + t * 2);
                    }
                }
                int8_t* base_r0 = (g < 2 ? p0_r0 : p1_r0) + ((((g & 1) * 4 + t) ^ swz_r0) * 16);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    uint32_t v[16];
                    #pragma unroll
                    for (int j = 0; j < 8; ++j) {
                        int a = g * 32 + j * 4 + i * 2;
                        v[j * 2]     = c[a]     * kQMul + bp[j].x;
                        v[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
                    }
                    uint32_t o0 = pack_top(v[0],  v[1],  v[2],  v[3]);
                    uint32_t o1 = pack_top(v[4],  v[5],  v[6],  v[7]);
                    uint32_t o2 = pack_top(v[8],  v[9],  v[10], v[11]);
                    uint32_t o3 = pack_top(v[12], v[13], v[14], v[15]);
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(base_r0 + i * 1024), "r"(o0), "r"(o1), "r"(o2), "r"(o3) : "memory");
                }
            }
        }
        // Every reader retired both K groups before the old slot can be reused.
        __syncthreads();
    }
}

template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset, bool BIAS_V4 = true>
struct CachedEmbedPanelV4Op {
    static constexpr int kSmemBytes = embed_panel_v4_smem_bytes<CN>();

    CUtensorMap tmap_x0{};
    CUtensorMap tmap_w0{};
    const uint32_t* b0_adj = nullptr;
    int8_t* y_panel = nullptr;
    int M_rows = 0;
    int n_pairs = 0;

    // The X0 tensor map covers all kBundle slices.
    int init(int M_rows_per_grid, int total_x0_rows,
             const int8_t* x0_ptr, const int8_t* w0_ptr,
             const uint32_t* b0_adj_ptr, int8_t* y_panel_ptr, int sm_count) {
        M_rows = M_rows_per_grid;
        b0_adj = b0_adj_ptr;
        y_panel = y_panel_ptr;
        if (detail::make_tmap_sw64(&tmap_x0, x0_ptr, 64, uint64_t(total_x0_rows), 64, 192) != 0) return -1;
        if (detail::make_tmap_sw64(&tmap_w0, w0_ptr, 64, 4096,                    64, 256) != 0) return -1;

        auto kern = embed_panel_v4_kernel<CN, ACC_OFFSET, BIAS_V4>;
        if (cudaFuncSetAttribute(kern, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmemBytes) != cudaSuccess) {
            return -1;
        }
        if (sm_count <= 0) {
            int dev = 0;
            (void)cudaGetDevice(&dev);
            (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, dev);
            if (sm_count <= 0) sm_count = 132;
        }
        n_pairs = sm_count / CN;
        return (n_pairs > 0) ? 0 : -1;
    }

    int run(cudaStream_t stream, int x0_row_base = 0, int active_rows = -1) const {
        const int mr = (active_rows > 0) ? active_rows : M_rows;
        const int mt = (mr + 191) / 192;
        embed_panel_v4_kernel<CN, ACC_OFFSET, BIAS_V4>
            <<<dim3(unsigned(n_pairs * CN), 1u, 1u), 384, kSmemBytes, stream>>>(
                tmap_x0, tmap_w0, b0_adj, y_panel, mr, mt, x0_row_base);
        return (cudaGetLastError() == cudaSuccess) ? 0 : -1;
    }
};

} // namespace tpow_embed_v4
