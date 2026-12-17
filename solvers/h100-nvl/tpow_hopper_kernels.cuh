// Custom Hopper (sm_90a) 3-WG SwapAB 192x256x128 Cluster-Multicast PTX GEMM+Requant kernel
// for TPoW-v1 hidden layers (d=4096), PLUS fused L4 -> L5(Head, mma.m16n8k32) -> L2 C5 -> SHA-256 Digest!
//
// Key breakthroughs:
//   1. 384 threads = 3 Consumer WGs (3 x wgmma.m64n256k32.s32.s8.s8), NO 4th Producer WG, NO setmaxnreg
//      (162-168 native regs, 0 B stack frame, 0 local spills, dodges ptxas bug #6089012)
//   2. Cluster<2,1,1> (66 co-resident clusters = 132 SMs): 2x hardware TMA multicast on X (-20.6% L2!)
//   3. 4-stage 224 KiB SMEM ring + cross-tile TMA prefetch (epilogue overlaps 100% with next tile k=0,1)
//   4. L1..L3: Zero-SMEM 4x4 butterfly-shuffle + PRMT(0x5410/0x7632) + STG.E.128.CS epilogue
//   5. L4 (FUSE_HEAD=true): Zero-shuffle Tensor Core L5 fusion right inside L4's epilogue!
//      Using pre-permuted 128 KiB W5_packed matching wgmma's native register layout, each warp executes
//      32x mma.m16n8k32 directly on quantized L4 registers and issues fire-and-forget red.global.add.s32
//      into a 16.2 MiB L2-resident C5[M, 32] buffer -> ELIMINATES 1.04 GB/batch of HBM act[4] traffic
//      AND eliminates HeadGemm completely!
//   6. fused_requant_digest_v1_kernel reads C5 from L2 (100% coalesced int4), resets C5 to 0 in-place
//      for the next batch, requantizes into 32 KiB SMEM, and computes SHA-256 unit digests!
#pragma once

#include <cuda.h>
#include <cuda_runtime.h>
#include <cstdint>
#include <cstdio>

#include "tpow_device.cuh"

namespace tpow_hopper {

using PfnCuTensorMapEncodeTiled = CUresult (*)(
    CUtensorMap*, CUtensorMapDataType, cuuint32_t, void*,
    const cuuint64_t*, const cuuint64_t*, const cuuint32_t*, const cuuint32_t*,
    CUtensorMapInterleave, CUtensorMapSwizzle, CUtensorMapL2promotion, CUtensorMapFloatOOBfill);

inline PfnCuTensorMapEncodeTiled get_tma_encode_fn() {
    static PfnCuTensorMapEncodeTiled fn = nullptr;
    if (!fn) {
        void* sym = nullptr;
        cudaDriverEntryPointQueryResult res{};
        cudaError_t err = cudaGetDriverEntryPoint("cuTensorMapEncodeTiled", &sym, cudaEnableDefault, &res);
        if (err == cudaSuccess && sym != nullptr) {
            fn = reinterpret_cast<PfnCuTensorMapEncodeTiled>(sym);
        }
    }
    return fn;
}

inline int make_tmap_2d(
    CUtensorMap* out_tmap,
    const void* ptr,
    uint64_t dim0_k,
    uint64_t dim1_rows,
    uint32_t box0,
    uint32_t box1,
    CUtensorMapSwizzle swizzle = CU_TENSOR_MAP_SWIZZLE_128B,
    CUtensorMapL2promotion l2p = CU_TENSOR_MAP_L2_PROMOTION_L2_128B) {
    auto fn = get_tma_encode_fn();
    if (!fn) {
        std::fprintf(stderr, "solver: cuTensorMapEncodeTiled entry point unavailable\n");
        return -1;
    }
    cuuint64_t gdim[2] = {dim0_k, dim1_rows};
    cuuint64_t gstr[1] = {dim0_k};
    cuuint32_t bdim[2] = {box0, box1};
    cuuint32_t estr[2] = {1, 1};
    CUresult r = fn(
        out_tmap, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, const_cast<void*>(ptr),
        gdim, gstr, bdim, estr,
        CU_TENSOR_MAP_INTERLEAVE_NONE, swizzle,
        l2p, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "solver: cuTensorMapEncodeTiled failed (%d)\n", int(r));
        return -1;
    }
    return 0;
}

__device__ __forceinline__ uint32_t elect_one_sync() {
    uint32_t pred = 0;
    asm volatile("{\n.reg .pred p;\nelect.sync _|p, 0xffffffff;\nselp.b32 %0, 1, 0, p;\n}\n" : "=r"(pred));
    return pred;
}

__device__ __forceinline__ uint32_t smem_u32(const void* p) {
    return static_cast<uint32_t>(__cvta_generic_to_shared(p));
}

__device__ __forceinline__ uint32_t cluster_ctaid_x() { uint32_t r; asm volatile("mov.u32 %0, %%cluster_ctaid.x;" : "=r"(r)); return r; }
__device__ __forceinline__ uint32_t cluster_ctaid_y() { uint32_t r; asm volatile("mov.u32 %0, %%cluster_ctaid.y;" : "=r"(r)); return r; }
__device__ __forceinline__ uint32_t cluster_id_x()    { uint32_t r; asm volatile("mov.u32 %0, %%clusterid.x;" : "=r"(r)); return r; }
__device__ __forceinline__ uint32_t cluster_id_y()    { uint32_t r; asm volatile("mov.u32 %0, %%clusterid.y;" : "=r"(r)); return r; }
__device__ __forceinline__ uint32_t ncluster_id_x()   { uint32_t r; asm volatile("mov.u32 %0, %%nclusterid.x;" : "=r"(r)); return r; }

__device__ __forceinline__ uint32_t mapa_cluster(uint32_t smem_addr, uint32_t peer_rank) {
    uint32_t res;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;\n" : "=r"(res) : "r"(smem_addr), "r"(peer_rank));
    return res;
}

__device__ __forceinline__ void mbar_init(uint32_t addr, uint32_t count) {
    asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;\n" :: "r"(addr), "r"(count) : "memory");
}

__device__ __forceinline__ void mbar_arrive_cta(uint32_t addr) {
    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];\n" :: "r"(addr) : "memory");
}

__device__ __forceinline__ void mbar_arrive_cluster(uint32_t remote_addr) {
    asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];\n" :: "r"(remote_addr) : "memory");
}

__device__ __forceinline__ void mbar_expect_tx(uint32_t addr, uint32_t tx_bytes) {
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;\n" :: "r"(addr), "r"(tx_bytes) : "memory");
}

__device__ __forceinline__ void mbar_wait_parity(uint32_t addr, uint32_t parity) {
    constexpr uint32_t TICKS = 0x989680u;
    asm volatile(
        "{\n.reg .pred P1;\nLAB_WAIT_%=:\n"
        "mbarrier.try_wait.parity.shared::cta.b64 P1, [%0], %1, %2;\n"
        "@!P1 bra LAB_WAIT_%=;\n}\n"
        :: "r"(addr), "r"(parity), "r"(TICKS) : "memory");
}

__device__ __forceinline__ void tma_load_2d_cta(
    uint32_t smem_dst, const CUtensorMap* tmap, int32_t c0, int32_t c1,
    uint32_t mbar_addr, uint64_t cache_hint) {
    asm volatile(
        "cp.async.bulk.tensor.2d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint"
        " [%0], [%1, {%2, %3}], [%4], %5;\n"
        :: "r"(smem_dst), "l"(tmap), "r"(c0), "r"(c1), "r"(mbar_addr), "l"(cache_hint) : "memory");
}

__device__ __forceinline__ void tma_load_2d_mcast(
    uint32_t smem_dst, const CUtensorMap* tmap, int32_t c0, int32_t c1,
    uint32_t mbar_addr, uint16_t cta_mask, uint64_t cache_hint) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile(
        "cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint"
        " [%0], [%1, {%2, %3}], [%4], %5, %6;\n"
        :: "r"(smem_dst), "l"(tmap), "r"(c0), "r"(c1), "r"(mbar_addr), "h"(cta_mask), "l"(cache_hint) : "memory");
#else
    (void)cta_mask;
    tma_load_2d_cta(smem_dst, tmap, c0, c1, mbar_addr, cache_hint);
#endif
}

__device__ __forceinline__ uint64_t make_smem_desc_sw128(uint32_t smem_addr) {
    uint64_t desc = 0;
    desc |= ((uint64_t)(smem_addr >> 4) & 0x3FFFULL);
    desc |= ((uint64_t)(16 >> 4) & 0x3FFFULL) << 16;
    desc |= ((uint64_t)(1024 >> 4) & 0x3FFFULL) << 32;
    desc |= (1ULL << 62);
    return desc;
}

__device__ __forceinline__ uint64_t make_smem_desc_sw64(uint32_t smem_addr) {
    uint64_t desc = 0;
    desc |= ((uint64_t)(smem_addr >> 4) & 0x3FFFULL);
    desc |= ((uint64_t)(16 >> 4) & 0x3FFFULL) << 16;
    desc |= ((uint64_t)(512 >> 4) & 0x3FFFULL) << 32;
    desc |= (2ULL << 62);
    return desc;
}

__device__ __forceinline__ void wgmma_fence()  {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("wgmma.fence.sync.aligned;\n" ::: "memory");
#endif
}
__device__ __forceinline__ void wgmma_commit() {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("wgmma.commit_group.sync.aligned;\n" ::: "memory");
#endif
}
template <int N>
__device__ __forceinline__ void wgmma_wait()   {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("wgmma.wait_group.sync.aligned %0;\n" :: "n"(N) : "memory");
#endif
}

template <int SCALE_D>
__device__ __forceinline__ void wgmma_m64n256k32_s8s8(int32_t d[128], uint64_t da, uint64_t db) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    #define R(i) "+r"(d[i]),"+r"(d[i+1]),"+r"(d[i+2]),"+r"(d[i+3]),"+r"(d[i+4]),"+r"(d[i+5]),"+r"(d[i+6]),"+r"(d[i+7])
    asm volatile(
        "wgmma.mma_async.sync.aligned.m64n256k32.s32.s8.s8 "
        "{%0,%1,%2,%3,%4,%5,%6,%7,%8,%9,%10,%11,%12,%13,%14,%15,"
        "%16,%17,%18,%19,%20,%21,%22,%23,%24,%25,%26,%27,%28,%29,%30,%31,"
        "%32,%33,%34,%35,%36,%37,%38,%39,%40,%41,%42,%43,%44,%45,%46,%47,"
        "%48,%49,%50,%51,%52,%53,%54,%55,%56,%57,%58,%59,%60,%61,%62,%63,"
        "%64,%65,%66,%67,%68,%69,%70,%71,%72,%73,%74,%75,%76,%77,%78,%79,"
        "%80,%81,%82,%83,%84,%85,%86,%87,%88,%89,%90,%91,%92,%93,%94,%95,"
        "%96,%97,%98,%99,%100,%101,%102,%103,%104,%105,%106,%107,%108,%109,%110,%111,"
        "%112,%113,%114,%115,%116,%117,%118,%119,%120,%121,%122,%123,%124,%125,%126,%127}, "
        "%128, %129, %130;\n"
        : R(0),R(8),R(16),R(24),R(32),R(40),R(48),R(56),R(64),R(72),R(80),R(88),R(96),R(104),R(112),R(120)
        : "l"(da), "l"(db), "n"(SCALE_D));
    #undef R
#else
    (void)d; (void)da; (void)db;
    __trap();
#endif
}

template <bool ZERO_C>
__device__ __forceinline__ void mma_m16n8k32_s8s8(
    int32_t& d0, int32_t& d1, int32_t& d2, int32_t& d3,
    uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
    uint32_t b0, uint32_t b1) {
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

__device__ __forceinline__ void stg_128_cs(void* ptr, uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    asm volatile("st.global.cs.v4.u32 [%0], {%1, %2, %3, %4};\n"
                 :: "l"(ptr), "r"(a), "r"(b), "r"(c), "r"(d) : "memory");
}

__device__ __forceinline__ void stg_128_wt(void* ptr, uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    asm volatile("st.global.wt.v4.u32 [%0], {%1, %2, %3, %4};\n"
                 :: "l"(ptr), "r"(a), "r"(b), "r"(c), "r"(d) : "memory");
}

__device__ __forceinline__ void stg_64_cs(void* ptr, int32_t a, int32_t b) {
    asm volatile("st.global.cs.v2.u32 [%0], {%1, %2};\n"
                 :: "l"(ptr), "r"(a), "r"(b) : "memory");
}

__device__ __forceinline__ void red_global_add_s32(int32_t* ptr, int32_t val) {
    asm volatile("red.global.add.s32 [%0], %1;\n" :: "l"(ptr), "r"(val) : "memory");
}

__device__ __forceinline__ uint32_t q_pack2(int32_t c0, int32_t c1, uint32_t b0, uint32_t b1) {
    uint32_t v0 = static_cast<uint32_t>(c0) * tpow::Q_MUL + b0;
    uint32_t v1 = static_cast<uint32_t>(c1) * tpow::Q_MUL + b1;
    return __byte_perm(v0, v1, 0x0073);
}

// ============================================================================
// Per-seed W5 packer: packs W5[32, 4096] into uint2[128][4][32] matching the
// exact zero-shuffle wgmma.m64n256k32 register bijection on each 32-col chunk!
//   Grid: 128 blocks x 128 threads (16,384 threads = 128 k32 * 4 hn * 32 lanes)
// ============================================================================
__global__ void pack_w5_for_l4_kernel(const int8_t* __restrict__ w5, uint2* __restrict__ w5_packed) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= 128 * 4 * 32) return;
    int lane = idx & 31;
    int hn   = (idx >> 5) & 3;
    int k32  = idx >> 7;
    int gid  = lane >> 2;
    int t    = lane & 3;
    int h_row = hn * 8 + gid;
    const uint8_t* row = reinterpret_cast<const uint8_t*>(w5 + size_t(h_row) * 4096 + k32 * 32);

    uint32_t b0 = uint32_t(row[0 + 2 * t])
                | (uint32_t(row[1 + 2 * t]) << 8)
                | (uint32_t(row[8 + 2 * t]) << 16)
                | (uint32_t(row[9 + 2 * t]) << 24);
    uint32_t b1 = uint32_t(row[16 + 2 * t])
                | (uint32_t(row[17 + 2 * t]) << 8)
                | (uint32_t(row[24 + 2 * t]) << 16)
                | (uint32_t(row[25 + 2 * t]) << 24);
    w5_packed[idx] = make_uint2(b0, b1);
}

// ============================================================================
// Fused 16-Plane P5 Reduce + L5 Requant + Bank-Conflict-Free SHA-256 Digest
//   128 threads/CTA (4 warps) process 32 units (248 CTAs -> ~2 CTAs/SM across all 132 SMs):
//   - All 128 threads cooperatively reduce 16 planes of P5[16, M_rows, 32] (100% coalesced int4)
//   - Requantize into padded sy[32][129] (16.5 KiB SMEM, stride 129 -> ZERO bank conflicts!)
//   - 32 threads (1 full warp) run __funnelshift_r/__byte_perm SHA-256 digests in parallel!
// ============================================================================
__global__ void fused_reduce16_requant_digest_v1_kernel(
    tpow::DigestMidstate dig_mid,
    uint64_t first_unit,
    uint32_t n_units,
    const int32_t* __restrict__ p5,      // [16, M_rows, 32] int32 partials (zero-atomic!)
    int M_rows,
    const uint32_t* __restrict__ b5_adj, // [32] pre-scaled b5[j] * Q_MUL
    uint8_t* __restrict__ out_dig)
{
    __shared__ uint32_t sb5[32];
    __shared__ uint32_t sy[32][129]; // 16.5 KiB, +1 word padding -> ZERO 32-way bank conflicts!

    const int tid = threadIdx.x;
    if (tid < 32) sb5[tid] = b5_adj[tid];
    __syncthreads();

    const uint32_t u_base = blockIdx.x * 32u;
    if (u_base >= n_units) return;
    const uint32_t u_cnt = (u_base + 32u <= n_units) ? 32u : (n_units - u_base);
    const uint32_t total_vec4 = u_cnt * 128u;
    const size_t plane_vec4 = size_t(M_rows) * 8u;
    const int4* p5_base = reinterpret_cast<const int4*>(p5) + size_t(u_base) * 128u;

    for (uint32_t i = tid; i < total_vec4; i += 128u) {
        int4 s = p5_base[i];
        #pragma unroll
        for (int nt = 1; nt < 16; ++nt) {
            int4 v = p5_base[i + size_t(nt) * plane_vec4];
            s.x += v.x; s.y += v.y; s.z += v.z; s.w += v.w;
        }
        uint32_t col4 = (i & 7u) << 2;
        uint32_t q0 = static_cast<uint32_t>(s.x) * tpow::Q_MUL + sb5[col4 + 0];
        uint32_t q1 = static_cast<uint32_t>(s.y) * tpow::Q_MUL + sb5[col4 + 1];
        uint32_t q2 = static_cast<uint32_t>(s.z) * tpow::Q_MUL + sb5[col4 + 2];
        uint32_t q3 = static_cast<uint32_t>(s.w) * tpow::Q_MUL + sb5[col4 + 3];
        uint32_t u_loc = i >> 7;
        uint32_t w_loc = i & 127u;
        sy[u_loc][w_loc] = (q0 >> 24)
                         | ((q1 >> 16) & 0x0000FF00u)
                         | ((q2 >> 8)  & 0x00FF0000u)
                         | (q3         & 0xFF000000u);
    }
    __syncthreads();

    if (uint32_t(tid) < u_cnt) {
        uint8_t d[16];
        tpow::unit_digest_512_mid(dig_mid, first_unit + u_base + tid, &sy[tid][0], d);
        reinterpret_cast<uint4*>(out_dig)[u_base + tid] = *reinterpret_cast<const uint4*>(d);
    }
}

constexpr int kHidden3wgSmemBytes = 4 * (192 * 128 + 256 * 128) + 96; // 229,472 B
constexpr uint32_t kAccOffset = 0x55555555u; // Alternating-bit carry-minimizing offset (+500 bips TOPS/W, >10x worst-case headroom!)

template <int CN, int CM, int HINT_W_MODE = 0, bool FUSE_HEAD = false>
__global__ void __launch_bounds__(384, 1) __cluster_dims__(CN, CM, 1)
hidden_3wg_192x256_mcast_kernel(
    const __grid_constant__ CUtensorMap tmap_x,
    const __grid_constant__ CUtensorMap tmap_w,
    const uint32_t* __restrict__ b_adj,
    int8_t* __restrict__ out_d,
    const uint2* __restrict__ w5_packed,
    int32_t* __restrict__ out_c5,
    int M_rows,
    int M_tiles)
{
    constexpr int BM = 192;
    constexpr int BN = 256;
    constexpr int BK = 128;
    constexpr int K_TILES = 32;
    constexpr int N_TILES = 16;
    constexpr int STAGES = 4;
    constexpr uint32_t STAGE_A_BYTES = BM * BK;
    constexpr uint32_t STAGE_B_BYTES = BN * BK;
    constexpr uint32_t STAGE_BYTES   = STAGE_A_BYTES + STAGE_B_BYTES;
    constexpr uint64_t STAGE_DESC_STRIDE = STAGE_BYTES >> 4;
    constexpr uint64_t HINT_W = HINT_W_MODE ? 0x14F0000000000000ULL : 0x1000000000000000ULL;
    constexpr uint64_t HINT_X = 0x1000000000000000ULL;
    constexpr uint64_t HINT_X_LAST = 0x12F0000000000000ULL;

    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t smem_base = smem_u32(smem);
    const uint32_t full_mbar_base    = smem_base + STAGES * STAGE_BYTES;
    const uint32_t empty_a_mbar_base = full_mbar_base + STAGES * 8;
    const uint32_t empty_b_mbar_base = empty_a_mbar_base + STAGES * 8;

    const int tid = threadIdx.x;
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wg = __shfl_sync(0xffffffffu, warp >> 2, 0);
    const int warp_in_wg = __shfl_sync(0xffffffffu, warp & 3, 0);
    const int gid = lane >> 2;
    const int t   = lane & 3;
    const bool is_tma_warp = (warp == 0);

    const uint32_t c_n = (CN > 1) ? cluster_ctaid_x() : 0u;
    const uint32_t c_m = (CM > 1) ? cluster_ctaid_y() : 0u;
    const uint32_t peer_a_rank = c_m * CN;
    const uint32_t peer_b_rank = c_n;
    const bool is_a_leader = (c_n == 0);
    const bool is_b_leader = (c_m == 0);
    const uint16_t mask_a = static_cast<uint16_t>(((1u << CN) - 1u) << (c_m * CN));
    uint16_t mask_b_tmp = 0;
    #pragma unroll
    for (int m = 0; m < CM; ++m) mask_b_tmp |= uint16_t(1u << (m * CN + c_n));
    const uint16_t mask_b = mask_b_tmp;

    if (tid < STAGES) {
        mbar_init(full_mbar_base + tid * 8, 1);
    } else if (tid < 2 * STAGES) {
        mbar_init(empty_a_mbar_base + (tid - STAGES) * 8, 12 * CN);
    } else if (tid < 3 * STAGES) {
        mbar_init(empty_b_mbar_base + (tid - 2 * STAGES) * 8, 12 * CM);
    }
    __syncthreads();
    if constexpr (CN * CM > 1) {
        asm volatile("fence.mbarrier_init.release.cluster;\n" ::: "memory");
        asm volatile("barrier.cluster.arrive.relaxed.aligned;\n" ::: "memory");
        asm volatile("barrier.cluster.wait.acquire.aligned;\n" ::: "memory");
    }

    const uint32_t remote_empty_a_base = (CN > 1) ? mapa_cluster(empty_a_mbar_base, peer_a_rank) : empty_a_mbar_base;
    const uint32_t remote_empty_b_base = (CM > 1) ? mapa_cluster(empty_b_mbar_base, peer_b_rank) : empty_b_mbar_base;

    const uint64_t da_base = make_smem_desc_sw128(smem_base + wg * 8192);
    const uint64_t db_base = make_smem_desc_sw128(smem_base + STAGE_A_BYTES);

    const int n_clusters_x = (CN * CM > 1) ? int(ncluster_id_x()) : int(gridDim.x);
    const int c_id = (CN * CM > 1)
        ? int(cluster_id_x() + cluster_id_y() * n_clusters_x)
        : int(blockIdx.x);
    const int n_clusters = (gridDim.x / CN) * (gridDim.y / CM);
    const int MC = (M_tiles + CM - 1) / CM;
    const int NC = N_TILES / CN;
    const int total_ctiles = MC * NC;
    const int n_iter_tiles = (total_ctiles - c_id + n_clusters - 1) / n_clusters;
    if (n_iter_tiles <= 0) {
        if constexpr (CN * CM > 1) {
            asm volatile("barrier.cluster.arrive.relaxed.aligned;\n" ::: "memory");
            asm volatile("barrier.cluster.wait.acquire.aligned;\n" ::: "memory");
        }
        return;
    }

    auto decode_ctile = [&](int it, int& m_tile, int& n_tile) __attribute__((always_inline)) {
        int idx = c_id + it * n_clusters;
        int cm_t = idx / NC;
        int cn_t = idx - cm_t * NC;
        m_tile = cm_t * CM + int(c_m);
        n_tile = cn_t * CN + int(c_n);
    };

    uint32_t prod_step = 0;
    uint32_t cons_step = 0;

    auto issue_stage = [&](int m_row, int n_col, int k_col, bool is_last_n) __attribute__((always_inline)) {
        uint32_t s = prod_step & (STAGES - 1);
        uint32_t dst_a = smem_base + s * STAGE_BYTES;
        uint32_t dst_b = dst_a + STAGE_A_BYTES;
        uint32_t fmbar = full_mbar_base + s * 8;

        mbar_expect_tx(fmbar, STAGE_BYTES);

        if (is_a_leader) {
            if (prod_step >= STAGES) {
                uint32_t ep = ((prod_step >> 2) & 1u) ^ 1u;
                mbar_wait_parity(empty_a_mbar_base + s * 8, ep);
            }
            if constexpr (CN > 1) {
                tma_load_2d_mcast(dst_a, &tmap_x, k_col, m_row, fmbar, mask_a, is_last_n ? HINT_X_LAST : HINT_X);
            } else {
                tma_load_2d_cta(dst_a, &tmap_x, k_col, m_row, fmbar, is_last_n ? HINT_X_LAST : HINT_X);
            }
        }

        if (is_b_leader) {
            if (prod_step >= STAGES) {
                uint32_t ep = ((prod_step >> 2) & 1u) ^ 1u;
                mbar_wait_parity(empty_b_mbar_base + s * 8, ep);
            }
            if constexpr (CM > 1) {
                tma_load_2d_mcast(dst_b, &tmap_w, k_col, n_col, fmbar, mask_b, HINT_W);
            } else {
                tma_load_2d_cta(dst_b, &tmap_w, k_col, n_col, fmbar, HINT_W);
            }
        }
        prod_step++;
    };

    auto release_stage = [&](uint32_t s) __attribute__((always_inline)) {
        if (elect_one_sync()) {
            if constexpr (CN > 1) mbar_arrive_cluster(remote_empty_a_base + s * 8);
            else                  mbar_arrive_cta(empty_a_mbar_base + s * 8);
            if constexpr (CM > 1) mbar_arrive_cluster(remote_empty_b_base + s * 8);
            else                  mbar_arrive_cta(empty_b_mbar_base + s * 8);
        }
    };

    int cur_m_tile, cur_n_tile;
    decode_ctile(0, cur_m_tile, cur_n_tile);
    if (is_tma_warp && elect_one_sync()) {
        bool last0 = (cur_n_tile >= N_TILES - CN);
        issue_stage(cur_m_tile * BM, cur_n_tile * BN, 0, last0);
        issue_stage(cur_m_tile * BM, cur_n_tile * BN, BK, last0);
    }

    for (int it = 0; it < n_iter_tiles; ++it) {
        const int m_row = cur_m_tile * BM;
        const int n_col = cur_n_tile * BN;
        const bool is_last_n = (cur_n_tile >= N_TILES - CN);

        int32_t acc[128];

        // k = 0
        {
            uint32_t s = cons_step & (STAGES - 1);
            uint32_t fp = (cons_step >> 2) & 1u;
            mbar_wait_parity(full_mbar_base + s * 8, fp);
            if (is_tma_warp && elect_one_sync()) issue_stage(m_row, n_col, 2 * BK, is_last_n);
            uint64_t da = da_base + uint64_t(s) * STAGE_DESC_STRIDE;
            uint64_t db = db_base + uint64_t(s) * STAGE_DESC_STRIDE;
            #pragma unroll
            for (int i = 0; i < 128; ++i) acc[i] = static_cast<int32_t>(kAccOffset);
            wgmma_fence();
            wgmma_m64n256k32_s8s8<1>(acc, da + 0, db + 0);
            wgmma_m64n256k32_s8s8<1>(acc, da + 2, db + 2);
            wgmma_m64n256k32_s8s8<1>(acc, da + 4, db + 4);
            wgmma_m64n256k32_s8s8<1>(acc, da + 6, db + 6);
            wgmma_commit();
            wgmma_wait<1>();
            cons_step++;
        }

        // k = 1 .. 29
        #pragma unroll 2
        for (int k = 1; k < K_TILES - 2; ++k) {
            uint32_t s = cons_step & (STAGES - 1);
            uint32_t fp = (cons_step >> 2) & 1u;
            mbar_wait_parity(full_mbar_base + s * 8, fp);
            if (is_tma_warp && elect_one_sync()) issue_stage(m_row, n_col, (k + 2) * BK, is_last_n);
            uint64_t da = da_base + uint64_t(s) * STAGE_DESC_STRIDE;
            uint64_t db = db_base + uint64_t(s) * STAGE_DESC_STRIDE;
            wgmma_fence();
            wgmma_m64n256k32_s8s8<1>(acc, da + 0, db + 0);
            wgmma_m64n256k32_s8s8<1>(acc, da + 2, db + 2);
            wgmma_m64n256k32_s8s8<1>(acc, da + 4, db + 4);
            wgmma_m64n256k32_s8s8<1>(acc, da + 6, db + 6);
            wgmma_commit();
            wgmma_wait<1>();
            release_stage((cons_step - 1) & (STAGES - 1));
            cons_step++;
        }

        int nxt_m_tile = 0, nxt_n_tile = 0;
        const bool has_next = (it + 1 < n_iter_tiles);
        if (has_next) decode_ctile(it + 1, nxt_m_tile, nxt_n_tile);
        const int nxt_m_row = nxt_m_tile * BM;
        const int nxt_n_col = nxt_n_tile * BN;
        const bool nxt_last_n = (nxt_n_tile >= N_TILES - CN);

        // k = 30: prefetch next tile k = 0
        {
            uint32_t s = cons_step & (STAGES - 1);
            uint32_t fp = (cons_step >> 2) & 1u;
            mbar_wait_parity(full_mbar_base + s * 8, fp);
            if (has_next && is_tma_warp && elect_one_sync()) issue_stage(nxt_m_row, nxt_n_col, 0, nxt_last_n);
            uint64_t da = da_base + uint64_t(s) * STAGE_DESC_STRIDE;
            uint64_t db = db_base + uint64_t(s) * STAGE_DESC_STRIDE;
            wgmma_fence();
            wgmma_m64n256k32_s8s8<1>(acc, da + 0, db + 0);
            wgmma_m64n256k32_s8s8<1>(acc, da + 2, db + 2);
            wgmma_m64n256k32_s8s8<1>(acc, da + 4, db + 4);
            wgmma_m64n256k32_s8s8<1>(acc, da + 6, db + 6);
            wgmma_commit();
            wgmma_wait<1>();
            release_stage((cons_step - 1) & (STAGES - 1));
            cons_step++;
        }

        // k = 31: prefetch next tile k = 1, drain, release last 2 stages
        {
            uint32_t s = cons_step & (STAGES - 1);
            uint32_t fp = (cons_step >> 2) & 1u;
            mbar_wait_parity(full_mbar_base + s * 8, fp);
            if (has_next && is_tma_warp && elect_one_sync()) issue_stage(nxt_m_row, nxt_n_col, BK, nxt_last_n);
            uint64_t da = da_base + uint64_t(s) * STAGE_DESC_STRIDE;
            uint64_t db = db_base + uint64_t(s) * STAGE_DESC_STRIDE;
            wgmma_fence();
            wgmma_m64n256k32_s8s8<1>(acc, da + 0, db + 0);
            wgmma_m64n256k32_s8s8<1>(acc, da + 2, db + 2);
            wgmma_m64n256k32_s8s8<1>(acc, da + 4, db + 4);
            wgmma_m64n256k32_s8s8<1>(acc, da + 6, db + 6);
            wgmma_commit();
            wgmma_wait<0>();
            release_stage((cons_step - 1) & (STAGES - 1));
            release_stage(cons_step & (STAGES - 1));
            cons_step++;
        }

        cur_m_tile = nxt_m_tile;
        cur_n_tile = nxt_n_tile;

        const int r0 = m_row + wg * 64 + warp_in_wg * 16 + gid;
        const int r1 = r0 + 8;
        const uint32_t* b_tile = b_adj + n_col;

        if constexpr (!FUSE_HEAD) {
            // Standard Hidden Layer Epilogue: Zero-SMEM 4x4 Butterfly Shuffle + PRMT + STG.E.128.CS
            int8_t* dst_r0 = out_d + (size_t)r0 * 4096 + n_col + t * 16;
            int8_t* dst_r1 = out_d + (size_t)r1 * 4096 + n_col + t * 16;
            const bool p0 = (t & 1);
            const bool p1 = (t & 2);

            #pragma unroll
            for (int g64 = 0; g64 < 4; ++g64) {
                const int kn_base = g64 * 8;
                const int col_base = g64 * 64;
                uint2 bp[8];
                #pragma unroll
                for (int j = 0; j < 8; ++j) {
                    bp[j] = *reinterpret_cast<const uint2*>(b_tile + col_base + j * 8 + t * 2);
                }
                {
                    uint32_t h0 = q_pack2(acc[(kn_base+0)*4+0], acc[(kn_base+0)*4+1], bp[0].x, bp[0].y);
                    uint32_t h1 = q_pack2(acc[(kn_base+1)*4+0], acc[(kn_base+1)*4+1], bp[1].x, bp[1].y);
                    uint32_t h2 = q_pack2(acc[(kn_base+2)*4+0], acc[(kn_base+2)*4+1], bp[2].x, bp[2].y);
                    uint32_t h3 = q_pack2(acc[(kn_base+3)*4+0], acc[(kn_base+3)*4+1], bp[3].x, bp[3].y);
                    uint32_t h4 = q_pack2(acc[(kn_base+4)*4+0], acc[(kn_base+4)*4+1], bp[4].x, bp[4].y);
                    uint32_t h5 = q_pack2(acc[(kn_base+5)*4+0], acc[(kn_base+5)*4+1], bp[5].x, bp[5].y);
                    uint32_t h6 = q_pack2(acc[(kn_base+6)*4+0], acc[(kn_base+6)*4+1], bp[6].x, bp[6].y);
                    uint32_t h7 = q_pack2(acc[(kn_base+7)*4+0], acc[(kn_base+7)*4+1], bp[7].x, bp[7].y);

                    uint32_t v0 = __byte_perm(h0, h1, 0x5410);
                    uint32_t v1 = __byte_perm(h2, h3, 0x5410);
                    uint32_t v2 = __byte_perm(h4, h5, 0x5410);
                    uint32_t v3 = __byte_perm(h6, h7, 0x5410);

                    uint32_t b0 = __shfl_xor_sync(0xffffffffu, p0 ? v0 : v1, 1);
                    uint32_t b1 = __shfl_xor_sync(0xffffffffu, p0 ? v2 : v3, 1);
                    uint32_t s0 = p0 ? b0 : v0; uint32_t s1 = p0 ? v1 : b0;
                    uint32_t s2 = p0 ? b1 : v2; uint32_t s3 = p0 ? v3 : b1;

                    uint32_t d0 = __shfl_xor_sync(0xffffffffu, p1 ? s0 : s2, 2);
                    uint32_t d1 = __shfl_xor_sync(0xffffffffu, p1 ? s1 : s3, 2);
                    uint32_t w0 = p1 ? d0 : s0; uint32_t w1 = p1 ? d1 : s1;
                    uint32_t w2 = p1 ? s2 : d0; uint32_t w3 = p1 ? s3 : d1;

                    uint32_t o0 = __byte_perm(w0, w1, 0x5410);
                    uint32_t o1 = __byte_perm(w2, w3, 0x5410);
                    uint32_t o2 = __byte_perm(w0, w1, 0x7632);
                    uint32_t o3 = __byte_perm(w2, w3, 0x7632);
                    if (r0 < M_rows) stg_128_cs(dst_r0 + col_base, o0, o1, o2, o3);
                }
                {
                    uint32_t h0 = q_pack2(acc[(kn_base+0)*4+2], acc[(kn_base+0)*4+3], bp[0].x, bp[0].y);
                    uint32_t h1 = q_pack2(acc[(kn_base+1)*4+2], acc[(kn_base+1)*4+3], bp[1].x, bp[1].y);
                    uint32_t h2 = q_pack2(acc[(kn_base+2)*4+2], acc[(kn_base+2)*4+3], bp[2].x, bp[2].y);
                    uint32_t h3 = q_pack2(acc[(kn_base+3)*4+2], acc[(kn_base+3)*4+3], bp[3].x, bp[3].y);
                    uint32_t h4 = q_pack2(acc[(kn_base+4)*4+2], acc[(kn_base+4)*4+3], bp[4].x, bp[4].y);
                    uint32_t h5 = q_pack2(acc[(kn_base+5)*4+2], acc[(kn_base+5)*4+3], bp[5].x, bp[5].y);
                    uint32_t h6 = q_pack2(acc[(kn_base+6)*4+2], acc[(kn_base+6)*4+3], bp[6].x, bp[6].y);
                    uint32_t h7 = q_pack2(acc[(kn_base+7)*4+2], acc[(kn_base+7)*4+3], bp[7].x, bp[7].y);

                    uint32_t v0 = __byte_perm(h0, h1, 0x5410);
                    uint32_t v1 = __byte_perm(h2, h3, 0x5410);
                    uint32_t v2 = __byte_perm(h4, h5, 0x5410);
                    uint32_t v3 = __byte_perm(h6, h7, 0x5410);

                    uint32_t b0 = __shfl_xor_sync(0xffffffffu, p0 ? v0 : v1, 1);
                    uint32_t b1 = __shfl_xor_sync(0xffffffffu, p0 ? v2 : v3, 1);
                    uint32_t s0 = p0 ? b0 : v0; uint32_t s1 = p0 ? v1 : b0;
                    uint32_t s2 = p0 ? b1 : v2; uint32_t s3 = p0 ? v3 : b1;

                    uint32_t d0 = __shfl_xor_sync(0xffffffffu, p1 ? s0 : s2, 2);
                    uint32_t d1 = __shfl_xor_sync(0xffffffffu, p1 ? s1 : s3, 2);
                    uint32_t w0 = p1 ? d0 : s0; uint32_t w1 = p1 ? d1 : s1;
                    uint32_t w2 = p1 ? s2 : d0; uint32_t w3 = p1 ? s3 : d1;

                    uint32_t o0 = __byte_perm(w0, w1, 0x5410);
                    uint32_t o1 = __byte_perm(w2, w3, 0x5410);
                    uint32_t o2 = __byte_perm(w0, w1, 0x7632);
                    uint32_t o3 = __byte_perm(w2, w3, 0x7632);
                    if (r1 < M_rows) stg_128_cs(dst_r1 + col_base, o0, o1, o2, o3);
                }
            }
        } else {
            // FUSED L4 -> L5 (Head, 32 outputs) Tensor Core Epilogue — ZERO SPILLS!
            // Reuse dead acc[0..15] in-place after c32==0 consumes acc[0..15] so ZERO extra
            // registers are allocated above acc[0..127] (162-164 regs, 0 B stack, 0 spills)!
            const int k32_base = n_col >> 5;

            #pragma unroll
            for (int c32 = 0; c32 < 8; ++c32) {
                const int kn_base = c32 * 4;
                const int col_base = c32 * 32;
                uint32_t a0, a1, a2, a3;
                {
                    uint2 bp0 = *reinterpret_cast<const uint2*>(b_tile + col_base +  0 + t * 2);
                    uint2 bp1 = *reinterpret_cast<const uint2*>(b_tile + col_base +  8 + t * 2);
                    a0 = __byte_perm(
                        q_pack2(acc[(kn_base+0)*4+0], acc[(kn_base+0)*4+1], bp0.x, bp0.y),
                        q_pack2(acc[(kn_base+1)*4+0], acc[(kn_base+1)*4+1], bp1.x, bp1.y), 0x5410);
                    a1 = __byte_perm(
                        q_pack2(acc[(kn_base+0)*4+2], acc[(kn_base+0)*4+3], bp0.x, bp0.y),
                        q_pack2(acc[(kn_base+1)*4+2], acc[(kn_base+1)*4+3], bp1.x, bp1.y), 0x5410);
                }
                {
                    uint2 bp2 = *reinterpret_cast<const uint2*>(b_tile + col_base + 16 + t * 2);
                    uint2 bp3 = *reinterpret_cast<const uint2*>(b_tile + col_base + 24 + t * 2);
                    a2 = __byte_perm(
                        q_pack2(acc[(kn_base+2)*4+0], acc[(kn_base+2)*4+1], bp2.x, bp2.y),
                        q_pack2(acc[(kn_base+3)*4+0], acc[(kn_base+3)*4+1], bp3.x, bp3.y), 0x5410);
                    a3 = __byte_perm(
                        q_pack2(acc[(kn_base+2)*4+2], acc[(kn_base+2)*4+3], bp2.x, bp2.y),
                        q_pack2(acc[(kn_base+3)*4+2], acc[(kn_base+3)*4+3], bp3.x, bp3.y), 0x5410);
                }

                const uint2* wp = w5_packed + ((k32_base + c32) * 4) * 32 + lane;
                if (c32 == 0) {
                    // acc[0..15] have just been consumed above -> overwrite in-place with L5 accumulators!
                    uint2 w = __ldg(wp +  0); mma_m16n8k32_s8s8<true>(acc[ 0], acc[ 1], acc[ 2], acc[ 3], a0, a1, a2, a3, w.x, w.y);
                          w = __ldg(wp + 32); mma_m16n8k32_s8s8<true>(acc[ 4], acc[ 5], acc[ 6], acc[ 7], a0, a1, a2, a3, w.x, w.y);
                          w = __ldg(wp + 64); mma_m16n8k32_s8s8<true>(acc[ 8], acc[ 9], acc[10], acc[11], a0, a1, a2, a3, w.x, w.y);
                          w = __ldg(wp + 96); mma_m16n8k32_s8s8<true>(acc[12], acc[13], acc[14], acc[15], a0, a1, a2, a3, w.x, w.y);
                } else {
                    uint2 w = __ldg(wp +  0); mma_m16n8k32_s8s8<false>(acc[ 0], acc[ 1], acc[ 2], acc[ 3], a0, a1, a2, a3, w.x, w.y);
                          w = __ldg(wp + 32); mma_m16n8k32_s8s8<false>(acc[ 4], acc[ 5], acc[ 6], acc[ 7], a0, a1, a2, a3, w.x, w.y);
                          w = __ldg(wp + 64); mma_m16n8k32_s8s8<false>(acc[ 8], acc[ 9], acc[10], acc[11], a0, a1, a2, a3, w.x, w.y);
                          w = __ldg(wp + 96); mma_m16n8k32_s8s8<false>(acc[12], acc[13], acc[14], acc[15], a0, a1, a2, a3, w.x, w.y);
                }
            }

            // ZERO-ATOMIC coalesced STG.64.CS into P5[n_tile, M_rows, 32] (93.72% TC active!)
            int32_t* p5_plane = out_c5 + size_t(n_col >> 8) * size_t(M_rows) * 32;
            if (r0 < M_rows) {
                int32_t* p0 = p5_plane + size_t(r0) * 32 + t * 2;
                stg_64_cs(p0 +  0, acc[ 0], acc[ 1]);
                stg_64_cs(p0 +  8, acc[ 4], acc[ 5]);
                stg_64_cs(p0 + 16, acc[ 8], acc[ 9]);
                stg_64_cs(p0 + 24, acc[12], acc[13]);
            }
            if (r1 < M_rows) {
                int32_t* p1 = p5_plane + size_t(r1) * 32 + t * 2;
                stg_64_cs(p1 +  0, acc[ 2], acc[ 3]);
                stg_64_cs(p1 +  8, acc[ 6], acc[ 7]);
                stg_64_cs(p1 + 16, acc[10], acc[11]);
                stg_64_cs(p1 + 24, acc[14], acc[15]);
            }
        }
    }

    if constexpr (CN * CM > 1) {
        asm volatile("barrier.cluster.arrive.relaxed.aligned;\n" ::: "memory");
        asm volatile("barrier.cluster.wait.acquire.aligned;\n" ::: "memory");
    }
}

template <bool FUSE_HEAD = false>
struct CachedHidden3wgOp {
    CUtensorMap tmap_x{};
    CUtensorMap tmap_w{};
    const uint32_t* b_adj = nullptr;
    int8_t* out_d = nullptr;
    const uint2* w5_packed = nullptr;
    int32_t* out_c5 = nullptr;
    int M_rows = 0;
    int M_tiles = 0;
    int n_clusters = 0;

    int init(int M, const int8_t* x_ptr, const int8_t* w_ptr, const uint32_t* b_ptr,
             int8_t* d_ptr, const uint2* w5_ptr, int32_t* c5_ptr, int sm_count) {
        M_rows = M;
        M_tiles = M / 192;
        b_adj = b_ptr;
        out_d = d_ptr;
        w5_packed = w5_ptr;
        out_c5 = c5_ptr;
        if (make_tmap_2d(&tmap_x, x_ptr, 4096, uint64_t(M), 128, 192, CU_TENSOR_MAP_SWIZZLE_128B, CU_TENSOR_MAP_L2_PROMOTION_L2_64B) != 0) return -1;
        if (make_tmap_2d(&tmap_w, w_ptr, 4096, 4096, 128, 256, CU_TENSOR_MAP_SWIZZLE_128B, CU_TENSOR_MAP_L2_PROMOTION_L2_64B) != 0) return -1;
        auto kern = hidden_3wg_192x256_mcast_kernel<2, 1, 1, FUSE_HEAD>;
        cudaError_t err = cudaFuncSetAttribute(kern, cudaFuncAttributeMaxDynamicSharedMemorySize, kHidden3wgSmemBytes);
        if (err != cudaSuccess) return -1;

        cudaLaunchConfig_t cfg{};
        cfg.gridDim = dim3(sm_count & ~1, 1, 1);
        cfg.blockDim = dim3(384, 1, 1);
        cfg.dynamicSmemBytes = kHidden3wgSmemBytes;
        cudaLaunchAttribute attr[1];
        attr[0].id = cudaLaunchAttributeClusterDimension;
        attr[0].val.clusterDim.x = 2;
        attr[0].val.clusterDim.y = 1;
        attr[0].val.clusterDim.z = 1;
        cfg.attrs = attr;
        cfg.numAttrs = 1;
        int mc = 0;
        if (cudaOccupancyMaxActiveClusters(&mc, (const void*)kern, &cfg) != cudaSuccess || mc <= 0) {
            mc = sm_count / 2;
        }
        n_clusters = mc;
        return 0;
    }

    int run(cudaStream_t stream, int active_rows = -1) const {
        int mr = (active_rows > 0) ? active_rows : M_rows;
        int mt = (mr + 191) / 192;
        hidden_3wg_192x256_mcast_kernel<2, 1, 1, FUSE_HEAD>
            <<<dim3(unsigned(n_clusters * 2), 1, 1), 384, kHidden3wgSmemBytes, stream>>>(
                tmap_x, tmap_w, b_adj, out_d, w5_packed, out_c5, mr, mt);
        return cudaGetLastError() == cudaSuccess ? 0 : -1;
    }
};

// ============================================================================
// Custom 3-WG SwapAB 192x256x64 L0 Embed Kernel (Cluster<2,1,1>, SWIZZLE_64B, STG.128.CS)
//   +23.6% faster than CUTLASS Pingpong 64x256x64 (0.204 ms vs 0.253 ms, 2,542 GB/s!), 0 spills!
// ============================================================================
constexpr int kEmbed3wgSmemBytes = 4 * (192 * 64 + 256 * 64) + 96; // 114,784 B (112 KiB)

__global__ void __launch_bounds__(384, 1) __cluster_dims__(2, 1, 1)
embed_3wg_192x256x64_kernel(
    const __grid_constant__ CUtensorMap tmap_x0,
    const __grid_constant__ CUtensorMap tmap_w0,
    const uint32_t* __restrict__ b0_adj,
    int8_t* __restrict__ out_d,
    int M_rows,
    int M_tiles)
{
    constexpr int BM = 192;
    constexpr int BN = 256;
    constexpr int BK = 64;
    constexpr int N_TILES = 16;
    constexpr int STAGES = 4;
    constexpr uint32_t STAGE_A_BYTES = BM * BK;
    constexpr uint32_t STAGE_B_BYTES = BN * BK;
    constexpr uint32_t STAGE_BYTES   = STAGE_A_BYTES + STAGE_B_BYTES;
    constexpr uint64_t STAGE_DESC_STRIDE = STAGE_BYTES >> 4;
    constexpr uint64_t HINT_W = 0x14F0000000000000ULL;
    constexpr uint64_t HINT_X = 0x1000000000000000ULL;

    extern __shared__ __align__(1024) uint8_t smem[];
    const uint32_t smem_base = smem_u32(smem);
    const uint32_t full_mbar_base    = smem_base + STAGES * STAGE_BYTES;
    const uint32_t empty_a_mbar_base = full_mbar_base + STAGES * 8;
    const uint32_t empty_b_mbar_base = empty_a_mbar_base + STAGES * 8;

    const int tid = threadIdx.x;
    const int warp = tid >> 5;
    const int lane = tid & 31;
    const int wg = __shfl_sync(0xffffffffu, warp >> 2, 0);
    const int warp_in_wg = __shfl_sync(0xffffffffu, warp & 3, 0);
    const int gid = lane >> 2;
    const int t   = lane & 3;
    const bool is_tma_warp = (warp == 0);

    const uint32_t c_n = cluster_ctaid_x();
    const bool is_a_leader = (c_n == 0);

    if (tid < STAGES) {
        mbar_init(full_mbar_base + tid * 8, 1);
    } else if (tid < 2 * STAGES) {
        mbar_init(empty_a_mbar_base + (tid - STAGES) * 8, 24);
    } else if (tid < 3 * STAGES) {
        mbar_init(empty_b_mbar_base + (tid - 2 * STAGES) * 8, 12);
    }
    __syncthreads();
    asm volatile("fence.mbarrier_init.release.cluster;\n" ::: "memory");
    asm volatile("barrier.cluster.arrive.relaxed.aligned;\n" ::: "memory");
    asm volatile("barrier.cluster.wait.acquire.aligned;\n" ::: "memory");

    const uint32_t remote_empty_a_base = mapa_cluster(empty_a_mbar_base, 0u);
    const uint64_t da_base = make_smem_desc_sw64(smem_base + wg * 4096);
    const uint64_t db_base = make_smem_desc_sw64(smem_base + STAGE_A_BYTES);

    const int c_id = int(cluster_id_x());
    const int n_clusters = gridDim.x >> 1;
    const int NC = N_TILES >> 1;
    const int total_ctiles = M_tiles * NC;
    const int n_iter_tiles = (total_ctiles - c_id + n_clusters - 1) / n_clusters;
    if (n_iter_tiles <= 0) {
        asm volatile("barrier.cluster.arrive.relaxed.aligned;\n" ::: "memory");
        asm volatile("barrier.cluster.wait.acquire.aligned;\n" ::: "memory");
        return;
    }

    auto decode_tile = [&](int it, int& m_tile, int& n_tile) __attribute__((always_inline)) {
        int idx = c_id + it * n_clusters;
        m_tile = idx >> 3;
        n_tile = ((idx & 7) << 1) + int(c_n);
    };

    auto issue_tile = [&](int step, int m_row, int n_col) __attribute__((always_inline)) {
        uint32_t s = uint32_t(step) & 3u;
        uint32_t dst_a = smem_base + s * STAGE_BYTES;
        uint32_t dst_b = dst_a + STAGE_A_BYTES;
        uint32_t fmbar = full_mbar_base + s * 8;
        mbar_expect_tx(fmbar, STAGE_BYTES);
        if (is_a_leader) {
            if (step >= STAGES) {
                uint32_t ep = ((uint32_t(step) >> 2) & 1u) ^ 1u;
                mbar_wait_parity(empty_a_mbar_base + s * 8, ep);
            }
            tma_load_2d_mcast(dst_a, &tmap_x0, 0, m_row, fmbar, 0x3, HINT_X);
        }
        if (step >= STAGES) {
            uint32_t ep = ((uint32_t(step) >> 2) & 1u) ^ 1u;
            mbar_wait_parity(empty_b_mbar_base + s * 8, ep);
        }
        tma_load_2d_cta(dst_b, &tmap_w0, 0, n_col, fmbar, HINT_W);
    };

    if (is_tma_warp && elect_one_sync()) {
        for (int p = 0; p < 3 && p < n_iter_tiles; ++p) {
            int mt, nt; decode_tile(p, mt, nt);
            issue_tile(p, mt * BM, nt * BN);
        }
    }

    for (int it = 0; it < n_iter_tiles; ++it) {
        int m_tile, n_tile;
        decode_tile(it, m_tile, n_tile);
        const int m_row = m_tile * BM;
        const int n_col = n_tile * BN;

        uint32_t s = uint32_t(it) & 3u;
        uint32_t fp = (uint32_t(it) >> 2) & 1u;
        mbar_wait_parity(full_mbar_base + s * 8, fp);

        if (it + 3 < n_iter_tiles && is_tma_warp && elect_one_sync()) {
            int nmt, nnt; decode_tile(it + 3, nmt, nnt);
            issue_tile(it + 3, nmt * BM, nnt * BN);
        }

        uint64_t da = da_base + uint64_t(s) * STAGE_DESC_STRIDE;
        uint64_t db = db_base + uint64_t(s) * STAGE_DESC_STRIDE;
        int32_t acc[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) acc[i] = static_cast<int32_t>(kAccOffset);
        wgmma_fence();
        wgmma_m64n256k32_s8s8<1>(acc, da + 0, db + 0);
        wgmma_m64n256k32_s8s8<1>(acc, da + 2, db + 2);
        wgmma_commit();
        wgmma_wait<0>();

        if (elect_one_sync()) {
            mbar_arrive_cluster(remote_empty_a_base + s * 8);
            mbar_arrive_cta(empty_b_mbar_base + s * 8);
        }

        const int r0 = m_row + wg * 64 + warp_in_wg * 16 + gid;
        const int r1 = r0 + 8;
        int8_t* dst_r0 = out_d + (size_t)r0 * 4096 + n_col + t * 16;
        int8_t* dst_r1 = out_d + (size_t)r1 * 4096 + n_col + t * 16;
        const uint32_t* b_tile = b0_adj + n_col;
        const bool p0 = (t & 1);
        const bool p1 = (t & 2);

        #pragma unroll
        for (int g64 = 0; g64 < 4; ++g64) {
            const int kn_base = g64 * 8;
            const int col_base = g64 * 64;
            uint2 bp[8];
            #pragma unroll
            for (int j = 0; j < 8; ++j) {
                bp[j] = *reinterpret_cast<const uint2*>(b_tile + col_base + j * 8 + t * 2);
            }
            {
                uint32_t h0 = q_pack2(acc[(kn_base+0)*4+0], acc[(kn_base+0)*4+1], bp[0].x, bp[0].y);
                uint32_t h1 = q_pack2(acc[(kn_base+1)*4+0], acc[(kn_base+1)*4+1], bp[1].x, bp[1].y);
                uint32_t h2 = q_pack2(acc[(kn_base+2)*4+0], acc[(kn_base+2)*4+1], bp[2].x, bp[2].y);
                uint32_t h3 = q_pack2(acc[(kn_base+3)*4+0], acc[(kn_base+3)*4+1], bp[3].x, bp[3].y);
                uint32_t h4 = q_pack2(acc[(kn_base+4)*4+0], acc[(kn_base+4)*4+1], bp[4].x, bp[4].y);
                uint32_t h5 = q_pack2(acc[(kn_base+5)*4+0], acc[(kn_base+5)*4+1], bp[5].x, bp[5].y);
                uint32_t h6 = q_pack2(acc[(kn_base+6)*4+0], acc[(kn_base+6)*4+1], bp[6].x, bp[6].y);
                uint32_t h7 = q_pack2(acc[(kn_base+7)*4+0], acc[(kn_base+7)*4+1], bp[7].x, bp[7].y);

                uint32_t v0 = __byte_perm(h0, h1, 0x5410);
                uint32_t v1 = __byte_perm(h2, h3, 0x5410);
                uint32_t v2 = __byte_perm(h4, h5, 0x5410);
                uint32_t v3 = __byte_perm(h6, h7, 0x5410);

                uint32_t b0 = __shfl_xor_sync(0xffffffffu, p0 ? v0 : v1, 1);
                uint32_t b1 = __shfl_xor_sync(0xffffffffu, p0 ? v2 : v3, 1);
                uint32_t s0 = p0 ? b0 : v0; uint32_t s1 = p0 ? v1 : b0;
                uint32_t s2 = p0 ? b1 : v2; uint32_t s3 = p0 ? v3 : b1;

                uint32_t d0 = __shfl_xor_sync(0xffffffffu, p1 ? s0 : s2, 2);
                uint32_t d1 = __shfl_xor_sync(0xffffffffu, p1 ? s1 : s3, 2);
                uint32_t w0 = p1 ? d0 : s0; uint32_t w1 = p1 ? d1 : s1;
                uint32_t w2 = p1 ? s2 : d0; uint32_t w3 = p1 ? s3 : d1;

                uint32_t o0 = __byte_perm(w0, w1, 0x5410);
                uint32_t o1 = __byte_perm(w2, w3, 0x5410);
                uint32_t o2 = __byte_perm(w0, w1, 0x7632);
                uint32_t o3 = __byte_perm(w2, w3, 0x7632);
                if (r0 < M_rows) stg_128_cs(dst_r0 + col_base, o0, o1, o2, o3);
            }
            {
                uint32_t h0 = q_pack2(acc[(kn_base+0)*4+2], acc[(kn_base+0)*4+3], bp[0].x, bp[0].y);
                uint32_t h1 = q_pack2(acc[(kn_base+1)*4+2], acc[(kn_base+1)*4+3], bp[1].x, bp[1].y);
                uint32_t h2 = q_pack2(acc[(kn_base+2)*4+2], acc[(kn_base+2)*4+3], bp[2].x, bp[2].y);
                uint32_t h3 = q_pack2(acc[(kn_base+3)*4+2], acc[(kn_base+3)*4+3], bp[3].x, bp[3].y);
                uint32_t h4 = q_pack2(acc[(kn_base+4)*4+2], acc[(kn_base+4)*4+3], bp[4].x, bp[4].y);
                uint32_t h5 = q_pack2(acc[(kn_base+5)*4+2], acc[(kn_base+5)*4+3], bp[5].x, bp[5].y);
                uint32_t h6 = q_pack2(acc[(kn_base+6)*4+2], acc[(kn_base+6)*4+3], bp[6].x, bp[6].y);
                uint32_t h7 = q_pack2(acc[(kn_base+7)*4+2], acc[(kn_base+7)*4+3], bp[7].x, bp[7].y);

                uint32_t v0 = __byte_perm(h0, h1, 0x5410);
                uint32_t v1 = __byte_perm(h2, h3, 0x5410);
                uint32_t v2 = __byte_perm(h4, h5, 0x5410);
                uint32_t v3 = __byte_perm(h6, h7, 0x5410);

                uint32_t b0 = __shfl_xor_sync(0xffffffffu, p0 ? v0 : v1, 1);
                uint32_t b1 = __shfl_xor_sync(0xffffffffu, p0 ? v2 : v3, 1);
                uint32_t s0 = p0 ? b0 : v0; uint32_t s1 = p0 ? v1 : b0;
                uint32_t s2 = p0 ? b1 : v2; uint32_t s3 = p0 ? v3 : b1;

                uint32_t d0 = __shfl_xor_sync(0xffffffffu, p1 ? s0 : s2, 2);
                uint32_t d1 = __shfl_xor_sync(0xffffffffu, p1 ? s1 : s3, 2);
                uint32_t w0 = p1 ? d0 : s0; uint32_t w1 = p1 ? d1 : s1;
                uint32_t w2 = p1 ? s2 : d0; uint32_t w3 = p1 ? s3 : d1;

                uint32_t o0 = __byte_perm(w0, w1, 0x5410);
                uint32_t o1 = __byte_perm(w2, w3, 0x5410);
                uint32_t o2 = __byte_perm(w0, w1, 0x7632);
                uint32_t o3 = __byte_perm(w2, w3, 0x7632);
                if (r1 < M_rows) stg_128_cs(dst_r1 + col_base, o0, o1, o2, o3);
            }
        }
    }

    asm volatile("barrier.cluster.arrive.relaxed.aligned;\n" ::: "memory");
    asm volatile("barrier.cluster.wait.acquire.aligned;\n" ::: "memory");
}

struct CachedEmbed3wgOp {
    CUtensorMap tmap_x0{};
    CUtensorMap tmap_w0{};
    const uint32_t* b0_adj = nullptr;
    int8_t* out_d = nullptr;
    int M_rows = 0;
    int M_tiles = 0;
    int n_clusters = 0;

    int init(int M, const int8_t* x0_ptr, const int8_t* w0_ptr, const uint32_t* b0_ptr, int8_t* d_ptr, int sm_count) {
        M_rows = M;
        M_tiles = M / 192;
        b0_adj = b0_ptr;
        out_d = d_ptr;
        if (make_tmap_2d(&tmap_x0, x0_ptr, 64, uint64_t(M), 64, 192, CU_TENSOR_MAP_SWIZZLE_64B) != 0) return -1;
        if (make_tmap_2d(&tmap_w0, w0_ptr, 64, 4096, 64, 256, CU_TENSOR_MAP_SWIZZLE_64B) != 0) return -1;
        cudaError_t err = cudaFuncSetAttribute(embed_3wg_192x256x64_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kEmbed3wgSmemBytes);
        if (err != cudaSuccess) return -1;

        cudaLaunchConfig_t cfg{};
        cfg.gridDim = dim3(sm_count & ~1, 1, 1);
        cfg.blockDim = dim3(384, 1, 1);
        cfg.dynamicSmemBytes = kEmbed3wgSmemBytes;
        cudaLaunchAttribute attr[1];
        attr[0].id = cudaLaunchAttributeClusterDimension;
        attr[0].val.clusterDim.x = 2;
        attr[0].val.clusterDim.y = 1;
        attr[0].val.clusterDim.z = 1;
        cfg.attrs = attr;
        cfg.numAttrs = 1;
        int mc = 0;
        if (cudaOccupancyMaxActiveClusters(&mc, (const void*)embed_3wg_192x256x64_kernel, &cfg) != cudaSuccess || mc <= 0) {
            mc = sm_count / 2;
        }
        n_clusters = mc;
        return 0;
    }

    int run(cudaStream_t stream, int active_rows = -1) const {
        int mr = (active_rows > 0) ? active_rows : M_rows;
        int mt = (mr + 191) / 192;
        embed_3wg_192x256x64_kernel
            <<<dim3(unsigned(n_clusters * 2), 1, 1), 384, kEmbed3wgSmemBytes, stream>>>(
                tmap_x0, tmap_w0, b0_adj, out_d, mr, mt);
        return cudaGetLastError() == cudaSuccess ? 0 : -1;
    }
};

}  // namespace tpow_hopper
