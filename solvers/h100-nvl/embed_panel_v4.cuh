// Crownbeam: 384-row stripes; one 128-thread producer group per rank
// and three two-slice consumers, with bounded N64 retirement.
#include "crownbeam.h"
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

// Expand every register fence explicitly: a runtime loop here forces
// nvcc to write the accumulator to local memory before commit.
template <size_t... I>
__device__ __forceinline__ void pin(uint32_t *c, std::index_sequence<I...>) {
    (cute::warpgroup_fence_operand(c[I]), ...);
}

template <size_t... I>
__device__ __forceinline__ void mma_64x64x32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x64x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x64x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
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
    return 2 * crown::xbytes + (16 / CN) * 256 * 64 + 256 + (16 / CN) * 1024;
}

// Both ranks publish a disjoint half of each stripe into both shared memories.
template <int CN = 2, uint32_t ACC_OFFSET = kDefaultAccOffset>
__global__ void __launch_bounds__(512, 1) __cluster_dims__(2, 1, 1)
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
    constexpr int BM = crown::rows, BN = 256, NC = 16 / CN;
    constexpr uint32_t A = BM * 64, B = BN * 64;
    constexpr uint32_t BAR = 2 * A + NC * B, BIAS_OFF = BAR + 256;
    static_assert(BIAS_OFF + NC * 1024 == embed_panel_v4_smem_bytes<CN>());
    const int first = blockIdx.x / CN, col = blockIdx.x % CN;
    const int stride = gridDim.x / CN;
    if (first >= M_tiles) return;
    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t base = static_cast<uint32_t>(__cvta_generic_to_shared(smem));
    const uint32_t weights = base + BAR;
    const unsigned tid = threadIdx.x, wg = tid / 128;
    auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
    for (int j = tid; j < NC * BN; j += 512) {
        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
    }
    if (tid == 0) {
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(weights) : "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(weights), "r"(NC * B) : "memory");
        #pragma unroll
        for (int p = 0; p < NC; ++p)
            tma_load_cta(base + 2 * A + p * B, &tmap_w0, 0, (p * CN + col) * BN, weights, 0x14F0000000000000ULL);
    }
    asm volatile("fence.mbarrier_init.release.cluster; barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    // Four groups: 80 producer registers + three times 144 consumers.
    const unsigned group=__shfl_sync(0xffffffff, wg, 0);
    if (group == 3) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
        asm volatile("setmaxnreg.dec.sync.aligned.u32 80;" ::: "memory");
#endif
        // Including a final release-only rendezvous, never synthesize a
        // dummy tile beyond the frame, even on a single-stripe cluster.
        for(int e=0;;++e){
            const int mt=first+e*stride;
            if(mt<M_tiles) {
                #pragma unroll 1
                for(unsigned j=0;j<3;++j){
                    unsigned q=crown::q(j,col,tid&127);
                    unsigned local=unsigned(x0_row_base+mt*BM)*2u+q;
                    uint32_t w[8]{};
                    if(local<input->blocks) {
                        tpow::prg_block_mid(input->mid,input->first+local,w);
                        #pragma unroll
                        for(auto& word:w) word=tpow::bswap32(word);
                    }
                    const unsigned dst=(e&1)*A+crown::xaddr(q);
                    *reinterpret_cast<uint4*>(smem+dst)=make_uint4(w[0],w[1],w[2],w[3]);
                    *reinterpret_cast<uint4*>(smem+(dst^16u))=make_uint4(w[4],w[5],w[6],w[7]);
                    uint32_t remote;
                    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(base+dst),"r"(col^1));
                    asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(remote),"r"(w[0]),"r"(w[1]),"r"(w[2]),"r"(w[3]):"memory");
                    asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(remote^16u),"r"(w[4]),"r"(w[5]),"r"(w[6]),"r"(w[7]):"memory");
                }
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            }
            asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
            if(mt>=M_tiles) break;
        }
    } else {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
        asm volatile("setmaxnreg.inc.sync.aligned.u32 144;" ::: "memory");
#endif
        static_assert(ACC_OFFSET==0);
        wait_parity(weights,0);
        const unsigned r=(tid/32%4)*16+(tid%32)/4, lane=tid&3;
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        for(int mt=first,e=0;mt<M_tiles;mt+=stride,++e) {
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            const uint64_t da=desc_sw64(base+(e&1)*A+group*8192);
            int8_t* stripe=y_panel+size_t(mt)*crown::stripe_bytes;
            // Three fragments for a stream of 64 two-instruction products.
            // Pin exactly the fragment being handed off. Never refill a
            // fragment before its last async writer has retired.
            uint32_t c[3][32]{};
            auto submit=[&](int bank,unsigned k){
                uint64_t a=da+(k&1)*256;
                uint64_t b=desc_sw64(base+2*A+(k>>1)*4096);
                pin(c[bank],std::make_index_sequence<32>{});
                cute::warpgroup_arrive();
                mma_64x64x32(a,b,c[bank],false,std::make_index_sequence<32>{});
                mma_64x64x32(a+2,b+2,c[bank],true,std::make_index_sequence<32>{});
                cute::warpgroup_commit_batch();
            };
            auto drain=[&](int bank,unsigned k){
                pin(c[bank],std::make_index_sequence<32>{});
                const unsigned n=k>>1;
                int8_t* dst=stripe+crown::output(col,n,2*group+(k&1),r,lane);
                uint32_t p[2][16];
                #pragma unroll
                for(unsigned u=0;u<4;++u){
                    const uint4 z=reinterpret_cast<const uint4*>(cached+n*64)[u*4+lane];
                    #pragma unroll
                    for(int i=0;i<2;++i){
                        const unsigned j=u*8+i*2;
                        p[i][4*u]=c[bank][j]*kQMul+z.x;
                        p[i][4*u+1]=c[bank][j+1]*kQMul+z.y;
                        p[i][4*u+2]=c[bank][j+4]*kQMul+z.z;
                        p[i][4*u+3]=c[bank][j+5]*kQMul+z.w;
                    }
                }
                #pragma unroll
                for(int i=0;i<2;++i){
                    uint32_t* v=p[i];
                    uint32_t x=pack_top(v[0],v[1],v[2],v[3]);
                    uint32_t y=pack_top(v[4],v[5],v[6],v[7]);
                    uint32_t z=pack_top(v[8],v[9],v[10],v[11]);
                    uint32_t w=pack_top(v[12],v[13],v[14],v[15]);
                    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                :: "l"(dst+i*512),"r"(x),"r"(y),"r"(z),"r"(w):"memory");
                }
            };
            // Do not reuse a bank until the previous three-commit
            // window is closed: ptxas serializes rolling live windows.
            #pragma unroll 1
            for(unsigned k=0;k<63;k+=3){
                submit(0,k); submit(1,k+1); submit(2,k+2);
                cute::warpgroup_wait<2>(); drain(0,k);
                cute::warpgroup_wait<1>(); drain(1,k+1);
                cute::warpgroup_wait<0>(); drain(2,k+2);
            }
            submit(0,63); cute::warpgroup_wait<0>(); drain(0,63);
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
        if (mr % crown::rows) return -1;
        const int mt = mr / crown::rows;
        embed_panel_v4_kernel<CN, ACC_OFFSET>
            <<<dim3(unsigned(n_pairs * CN), 1u, 1u), 512, kSmemBytes, stream>>>(
                input, tmap_w0, b0_adj, y_panel, mr, mt, x0_row_base);
        return (cudaGetLastError() == cudaSuccess) ? 0 : -1;
    }
};

} // namespace tpow_embed_v4
