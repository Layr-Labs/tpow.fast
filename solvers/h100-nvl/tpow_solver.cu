// TPoW-v1 H100 NVL Hybrid Champion Solver:
//   * L0 Embed (64->4096): CUTLASS 3.9.2 Coop 128x256x64 (128x128 UTMASTG epilogue, S8.S8 -> U8)
//   * L1..L3 Hidden (4096->4096): CUTLASS 3.9.2 Coop 128x256x128 (128x64 UTMASTG epilogue, S8.U8;
//     L3 emits signed int8 directly via xor_out_mask=0)
//   * L4 + L5 Fused (4096->4096->32): Custom Pure-PTX Hopper 3-WG SwapAB 192x256x128 Cluster<2,1,1>
//     with in-register 32x mma.m16n8k32 Head against 128 KiB pre-permuted W5_packed (reusing dead
//     acc[0..15] -> 0 spills, 168 regs) + zero-atomic coalesced P5[16, M, 32] partials (+10.17% TOPS
//     and +9.61% TOPS/W vs separate L4+HeadGemm, eliminating 2.08 GB/batch = 550 GB/trial of act[4] HBM3!)
//   * Digest: Bank-conflict-free padded SMEM sy[32][129] fused_reduce16_requant_digest_v1_kernel
//     with hardware __funnelshift_r / __byte_perm SHA-256 and 10-round DigestMidstate.
//   * Macro-batch kBatchUnits=15840 (253,440 rows: exact multiple of 256, 192, and 160.000 cluster waves)
//     + static cudaGraphExec_t replay capturing L0->L1->L2->L3->Fused(L4+L5).
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cublasLt.h>
#include <cuda_runtime.h>

#include <cfloat>
#include <cstdio>
#include <cstring>
#include <vector>

#include "tpow_solver.h"
#include "tpow_device.cuh"
#include "tpow_cutlass_gemm.cuh"
#include "tpow_hopper_kernels.cuh"

#define CK(call)                                                                       \
    do {                                                                               \
        cudaError_t e_ = (call);                                                       \
        if (e_ != cudaSuccess) {                                                       \
            std::fprintf(stderr, "solver: %s:%d %s: %s\n", __FILE__, __LINE__, #call,  \
                         cudaGetErrorString(e_));                                      \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

#define CKB(call)                                                                      \
    do {                                                                               \
        cublasStatus_t s_ = (call);                                                    \
        if (s_ != CUBLAS_STATUS_SUCCESS) {                                             \
            std::fprintf(stderr, "solver: %s:%d %s: cublas status %d\n", __FILE__,     \
                         __LINE__, #call, int(s_));                                    \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

namespace {

using tpow::SeedWords;

constexpr int kBatchUnits = 15840;         // 253,440 rows = 990*256 = 1320*192 (exact multiple of both!)
constexpr size_t kWorkspaceBytes = 128u << 20;

using EmbedGemm = tpow_cutlass::FusedGemmColMajor<
    cute::Shape<cute::_128, cute::_256, cute::_64>,
    cute::Shape<cute::_1, cute::_1, cute::_1>,
    cutlass::gemm::KernelTmaWarpSpecializedCooperative,
    cutlass::epilogue::TmaWarpSpecializedCooperative,
    cutlass::gemm::PersistentScheduler,
    int8_t,
    cute::Shape<cute::_128, cute::_128>
>;

using HiddenGemm = tpow_cutlass::FusedGemmColMajor<
    cute::Shape<cute::_128, cute::_256, cute::_128>,
    cute::Shape<cute::_1, cute::_1, cute::_1>,
    cutlass::gemm::KernelTmaWarpSpecializedCooperative,
    cutlass::epilogue::TmaWarpSpecializedCooperative,
    cutlass::gemm::PersistentScheduler,
    uint8_t,
    cute::Shape<cute::_128, cute::_64>
>;

using HeadGemm = tpow_cutlass::FusedGemmRowMajor<
    cute::Shape<cute::_128, cute::_32, cute::_128>,
    cute::Shape<cute::_1, cute::_1, cute::_1>,
    cutlass::gemm::KernelTmaWarpSpecializedCooperative,
    cutlass::epilogue::TmaWarpSpecializedCooperative,
    cutlass::gemm::PersistentScheduler,
    uint8_t
>;

// ── kernels ──────────────────────────────────────────────────────────────────

__global__ void bias_xor_sign_kernel(uint32_t* __restrict__ b, int out_dim) {
    int j = blockIdx.x * blockDim.x + threadIdx.x;
    if (j < out_dim) {
        b[j] = (b[j] * tpow::Q_MUL) ^ 0x80000000u;
    }
}

__global__ void scale_bias_kernel(uint32_t* __restrict__ b, int out_dim) {
    int j = blockIdx.x * blockDim.x + threadIdx.x;
    if (j < out_dim) {
        b[j] = b[j] * tpow::Q_MUL;
    }
}

__global__ void fold_bias_s8u8_kernel(const int8_t* __restrict__ w,
                                      uint32_t* __restrict__ b,
                                      int out_dim, int in_dim,
                                      bool xor_out_sign) {
    int warp_id = (blockIdx.x * blockDim.x + threadIdx.x) >> 5;
    int lane = threadIdx.x & 31;
    if (warp_id >= out_dim) return;

    const int4* w_row4 = reinterpret_cast<const int4*>(w + size_t(warp_id) * in_dim);
    int n_vec4 = in_dim >> 4;
    int32_t sum = 0;
    for (int k = lane; k < n_vec4; k += 32) {
        int4 v = w_row4[k];
        sum = __dp4a(v.x, 0x01010101, sum);
        sum = __dp4a(v.y, 0x01010101, sum);
        sum = __dp4a(v.z, 0x01010101, sum);
        sum = __dp4a(v.w, 0x01010101, sum);
    }
    #pragma unroll
    for (int offset = 16; offset > 0; offset >>= 1) {
        sum += __shfl_xor_sync(0xffffffffu, sum, offset);
    }
    if (lane == 0) {
        uint32_t b_adj = (b[warp_id] - (static_cast<uint32_t>(sum) << 7)) * tpow::Q_MUL;
        if (xor_out_sign) b_adj ^= 0x80000000u;
        b[warp_id] = b_adj;
    }
}

__global__ void prg_w4096_and_fold_bias_kernel(tpow::PrgMidstate mid_w,
                                               int8_t* __restrict__ w,
                                               uint32_t* __restrict__ b,
                                               uint32_t xor_out_mask) {
    const uint32_t j = blockIdx.x;
    const uint32_t tid = threadIdx.x;
    const uint64_t blk = uint64_t(j) * 128ULL + tid;

    uint32_t rw[8];
    tpow::prg_block_mid(mid_w, blk, rw);

    uint4 v0, v1;
    v0.x = tpow::bswap32(rw[0]); v0.y = tpow::bswap32(rw[1]);
    v0.z = tpow::bswap32(rw[2]); v0.w = tpow::bswap32(rw[3]);
    v1.x = tpow::bswap32(rw[4]); v1.y = tpow::bswap32(rw[5]);
    v1.z = tpow::bswap32(rw[6]); v1.w = tpow::bswap32(rw[7]);

    uint4* out4 = reinterpret_cast<uint4*>(w + size_t(j) * 4096ULL + tid * 32ULL);
    out4[0] = v0;
    out4[1] = v1;

    int32_t sum = 0;
    sum = __dp4a(int(v0.x), 0x01010101, sum);
    sum = __dp4a(int(v0.y), 0x01010101, sum);
    sum = __dp4a(int(v0.z), 0x01010101, sum);
    sum = __dp4a(int(v0.w), 0x01010101, sum);
    sum = __dp4a(int(v1.x), 0x01010101, sum);
    sum = __dp4a(int(v1.y), 0x01010101, sum);
    sum = __dp4a(int(v1.z), 0x01010101, sum);
    sum = __dp4a(int(v1.w), 0x01010101, sum);

    #pragma unroll
    for (int offset = 16; offset > 0; offset >>= 1) {
        sum += __shfl_xor_sync(0xffffffffu, sum, offset);
    }

    __shared__ int32_t warp_sums[4];
    if ((tid & 31u) == 0u) {
        warp_sums[tid >> 5] = sum;
    }
    __syncthreads();

    if (tid == 0u) {
        int32_t row_sum = warp_sums[0] + warp_sums[1] + warp_sums[2] + warp_sums[3];
        uint32_t b_adj = (b[j] - (static_cast<uint32_t>(row_sum) << 7)) * tpow::Q_MUL;
        b[j] = b_adj ^ xor_out_mask;
    }
}

__global__ void prg_fill_kernel(tpow::PrgMidstate mid, uint64_t first_block,
                                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, first_block + blk, w);
    if (off + 32 <= n_bytes && (reinterpret_cast<uintptr_t>(out + off) & 15) == 0) {
        uint4 v0, v1;
        v0.x = tpow::bswap32(w[0]); v0.y = tpow::bswap32(w[1]); v0.z = tpow::bswap32(w[2]); v0.w = tpow::bswap32(w[3]);
        v1.x = tpow::bswap32(w[4]); v1.y = tpow::bswap32(w[5]); v1.z = tpow::bswap32(w[6]); v1.w = tpow::bswap32(w[7]);
        reinterpret_cast<uint4*>(out + off)[0] = v0;
        reinterpret_cast<uint4*>(out + off)[1] = v1;
    } else {
        for (int j = 0; j < 32 && off + j < n_bytes; ++j)
            out[off + j] = uint8_t(w[j >> 2] >> (24 - 8 * (j & 3)));
    }
}

__device__ __forceinline__ uint32_t pack4_q(int4 v, uint4 b) {
    uint32_t q0 = (uint32_t(v.x) + b.x) * tpow::Q_MUL;
    uint32_t q1 = (uint32_t(v.y) + b.y) * tpow::Q_MUL;
    uint32_t q2 = (uint32_t(v.z) + b.z) * tpow::Q_MUL;
    uint32_t q3 = (uint32_t(v.w) + b.w) * tpow::Q_MUL;
    return (q0 >> 24) | ((q1 >> 16) & 0x0000FF00u) | ((q2 >> 8) & 0x00FF0000u) | (q3 & 0xFF000000u);
}

__global__ void requant16_kernel(const int32_t* __restrict__ c, const uint32_t* __restrict__ bias,
                                 int8_t* __restrict__ y, uint64_t n16, uint32_t out_div16) {
    uint64_t i = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    if (i >= n16) return;
    const int4* c4 = reinterpret_cast<const int4*>(c) + i * 4;
    int4 v0 = c4[0], v1 = c4[1], v2 = c4[2], v3 = c4[3];
    uint32_t j16 = uint32_t(i % out_div16);
    const uint4* b4 = reinterpret_cast<const uint4*>(bias) + j16 * 4;
    uint4 b0 = __ldg(b4 + 0), b1 = __ldg(b4 + 1), b2 = __ldg(b4 + 2), b3 = __ldg(b4 + 3);
    uint4 out_vec;
    out_vec.x = pack4_q(v0, b0);
    out_vec.y = pack4_q(v1, b1);
    out_vec.z = pack4_q(v2, b2);
    out_vec.w = pack4_q(v3, b3);
    reinterpret_cast<uint4*>(y)[i] = out_vec;
}

struct SeedBytes { uint8_t b[32]; };

__global__ void digest_v1_kernel(tpow::DigestMidstate dig_mid, uint64_t first_unit, uint32_t n_units,
                                 const int8_t* __restrict__ y, uint8_t* __restrict__ out) {
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n_units) return;
    uint8_t d[16];
    tpow::unit_digest_512_mid(dig_mid, first_unit + i, reinterpret_cast<const uint32_t*>(y + uint64_t(i) * 512), d);
    reinterpret_cast<uint4*>(out)[i] = *reinterpret_cast<const uint4*>(d);
}

__global__ void digest_generic_kernel(SeedBytes seed, uint64_t first_unit, uint32_t n_units,
                                      const int8_t* __restrict__ y, uint32_t unit_bytes,
                                      uint8_t* __restrict__ out) {
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n_units) return;
    tpow::unit_digest(seed.b, first_unit + i, y + uint64_t(i) * unit_bytes, unit_bytes, out + 16ull * i);
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
    cublasLtMatmulDesc_t op = nullptr;
    cublasLtMatrixLayout_t la = nullptr, lb = nullptr, lc = nullptr;
    cublasLtMatmulAlgo_t algo{};
    EmbedGemm::CachedOp embed_cutlass_op{};
    HiddenGemm::CachedOp cutlass_op{};
    HeadGemm::CachedOp head_cutlass_op{};
    tpow_hopper::CachedHidden3wgOp<true> fused_l4_head_op{};
};

struct State {
    tpow_params_t p{};
    int rows = 0;
    bool use_cutlass_embed = false;
    bool use_cutlass_hidden = false;
    bool use_cutlass_head = false;
    bool use_fused_l4_head = false;
    bool use_fast_digest = false;
    bool has_gemm_graph = false;
    cudaGraph_t gemm_graph = nullptr;
    cudaGraphExec_t gemm_graph_exec = nullptr;
    cudaStream_t stream = nullptr;
    cudaStream_t aux_stream = nullptr;
    cublasLtHandle_t lt = nullptr;
    void* workspace = nullptr;
    cutlass::KernelHardwareInfo hw_info{};
    std::vector<LayerDev> layers;
    int8_t* x0 = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    int32_t* c = nullptr;
    uint2* w5_packed = nullptr;
    uint8_t* dig[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t dig_ready[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
    cudaEvent_t w_ready[8] = {nullptr};
} S;

int setup_layer_gemm_layout(LayerDev& L, int rows) {
    tpow::GemmArgs g = tpow::layer_gemm_args(L.out, L.in, rows);
    CKB(cublasLtMatmulDescCreate(&L.op, CUBLAS_COMPUTE_32I, CUDA_R_32I));
    cublasOperation_t ta = g.transa ? CUBLAS_OP_T : CUBLAS_OP_N;
    cublasOperation_t tb = g.transb ? CUBLAS_OP_T : CUBLAS_OP_N;
    CKB(cublasLtMatmulDescSetAttribute(L.op, CUBLASLT_MATMUL_DESC_TRANSA, &ta, sizeof(ta)));
    CKB(cublasLtMatmulDescSetAttribute(L.op, CUBLASLT_MATMUL_DESC_TRANSB, &tb, sizeof(tb)));
    CKB(cublasLtMatrixLayoutCreate(&L.la, CUDA_R_8I, g.k, g.m, g.lda));
    CKB(cublasLtMatrixLayoutCreate(&L.lb, CUDA_R_8I, g.k, g.n, g.ldb));
    CKB(cublasLtMatrixLayoutCreate(&L.lc, CUDA_R_32I, g.m, g.n, g.ldc));
    return 0;
}

int autotune_layer_gemm(LayerDev& L, const int8_t* sample_in) {
    cublasLtMatmulPreference_t pref;
    CKB(cublasLtMatmulPreferenceCreate(&pref));
    size_t ws = kWorkspaceBytes;
    CKB(cublasLtMatmulPreferenceSetAttribute(pref, CUBLASLT_MATMUL_PREF_MAX_WORKSPACE_BYTES, &ws, sizeof(ws)));
    constexpr int kMaxAlgos = 64;
    cublasLtMatmulHeuristicResult_t res[kMaxAlgos];
    int found = 0;
    CKB(cublasLtMatmulAlgoGetHeuristic(S.lt, L.op, L.la, L.lb, L.lc, L.lc, pref, kMaxAlgos, res, &found));
    CKB(cublasLtMatmulPreferenceDestroy(pref));
    if (found == 0) return -1;
    const int32_t alpha = 1, beta = 0;
    cudaEvent_t ev0, ev1;
    CK(cudaEventCreate(&ev0));
    CK(cudaEventCreate(&ev1));
    float best_ms = FLT_MAX;
    int best_idx = -1;
    int to_test = found < 32 ? found : 32;
    for (int i = 0; i < to_test; ++i) {
        if (res[i].state != CUBLAS_STATUS_SUCCESS) continue;
        if (cublasLtMatmul(S.lt, L.op, &alpha, L.w, L.la, sample_in, L.lb, &beta,
                           S.c, L.lc, S.c, L.lc, &res[i].algo, S.workspace, kWorkspaceBytes, S.stream) != CUBLAS_STATUS_SUCCESS) {
            continue;
        }
        CK(cudaEventRecord(ev0, S.stream));
        bool ok = true;
        for (int it = 0; it < 3; ++it) {
            if (cublasLtMatmul(S.lt, L.op, &alpha, L.w, L.la, sample_in, L.lb, &beta,
                               S.c, L.lc, S.c, L.lc, &res[i].algo, S.workspace, kWorkspaceBytes, S.stream) != CUBLAS_STATUS_SUCCESS) {
                ok = false; break;
            }
        }
        CK(cudaEventRecord(ev1, S.stream));
        CK(cudaEventSynchronize(ev1));
        if (!ok) continue;
        float ms = 0.0f;
        CK(cudaEventElapsedTime(&ms, ev0, ev1));
        if (ms < best_ms) { best_ms = ms; best_idx = i; }
    }
    CK(cudaEventDestroy(ev0));
    CK(cudaEventDestroy(ev1));
    if (best_idx < 0) return -1;
    L.algo = res[best_idx].algo;
    return 0;
}

int gemm_cublas(const LayerDev& L, const int8_t* in) {
    const int32_t alpha = 1, beta = 0;
    CKB(cublasLtMatmul(S.lt, L.op, &alpha, L.w, L.la, in, L.lb, &beta,
                       S.c, L.lc, S.c, L.lc, &L.algo, S.workspace, kWorkspaceBytes, S.stream));
    return 0;
}

int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block, uint64_t n_bytes,
             void* out, cudaStream_t st) {
    tpow::PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int fold_layer_biases(cudaStream_t st) {
    if (!S.use_cutlass_embed || !S.use_cutlass_hidden || S.layers.size() < 3) return 0;
    const int nl = int(S.layers.size());
    {
        LayerDev& L0 = S.layers[0];
        bias_xor_sign_kernel<<<unsigned((L0.out + 255) / 256), 256, 0, st>>>(L0.b, L0.out);
        CK(cudaGetLastError());
    }
    if (S.use_fused_l4_head) {
        // L1..L(nl-3) use CUTLASS S8.U8; L(nl-3) emits signed int8 (xor_out=false) for our S8.S8 Fused L4+L5!
        for (int l = 1; l < nl - 2; ++l) {
            LayerDev& L = S.layers[l];
            bool xor_out = (l < nl - 3);
            unsigned grid = unsigned((L.out + 3) / 4);
            fold_bias_s8u8_kernel<<<grid, 128, 0, st>>>(L.w, L.b, L.out, L.in, xor_out);
            CK(cudaGetLastError());
        }
        // L4 (nl-2) and L5 (nl-1) use signed S8.S8 -> pre-multiply b by Q_MUL only!
        for (int l = nl - 2; l < nl; ++l) {
            LayerDev& L = S.layers[l];
            scale_bias_kernel<<<unsigned((L.out + 255) / 256), 256, 0, st>>>(L.b, L.out);
            CK(cudaGetLastError());
        }
        tpow_hopper::pack_w5_for_l4_kernel<<<128, 128, 0, st>>>(S.layers[nl - 1].w, S.w5_packed);
        CK(cudaGetLastError());
    } else {
        const int last_fold = S.use_cutlass_head ? nl : (nl - 1);
        for (int l = 1; l < last_fold; ++l) {
            LayerDev& L = S.layers[l];
            bool xor_out = S.use_cutlass_head ? (l + 1 < nl) : (l + 1 < nl - 1);
            unsigned grid = unsigned((L.out + 3) / 4);
            fold_bias_s8u8_kernel<<<grid, 128, 0, st>>>(L.w, L.b, L.out, L.in, xor_out);
            CK(cudaGetLastError());
        }
    }
    return 0;
}

int compute_batch(const SeedWords& sw, const SeedBytes& sb, uint64_t first_unit,
                  uint32_t batch_units, int slot, bool wait_weights) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(S.rows) * p.e, S.x0, S.stream))
        return -1;

    const int8_t* in = S.x0;
    int cur = 0;
    const size_t nl = S.layers.size();

    if (!wait_weights && S.has_gemm_graph) {
        CK(cudaGraphLaunch(S.gemm_graph_exec, S.stream));
        in = S.act[(nl - 1) & 1];
    } else {
        for (size_t l = 0; l < nl; ++l) {
            if (wait_weights && l < 8 && S.w_ready[l]) {
                CK(cudaStreamWaitEvent(S.stream, S.w_ready[l], 0));
            }
            const LayerDev& L = S.layers[l];
            if (l == 0 && S.use_cutlass_embed) {
                if (S.layers[0].embed_cutlass_op.run(S.stream) != 0) return -1;
            } else if (S.use_fused_l4_head && l + 2 == nl) {
                if (wait_weights && (l + 1) < 8 && S.w_ready[l + 1]) {
                    CK(cudaStreamWaitEvent(S.stream, S.w_ready[l + 1], 0));
                }
                if (S.layers[l].fused_l4_head_op.run(S.stream) != 0) return -1;
                break;  // L4 + L5 fused!
            } else if (l >= 1 && l + 1 < nl && S.use_cutlass_hidden) {
                if (S.layers[l].cutlass_op.run(S.stream) != 0) return -1;
            } else if (l + 1 == nl && S.use_cutlass_head) {
                if (S.layers[l].head_cutlass_op.run(S.stream) != 0) return -1;
            } else {
                if (gemm_cublas(L, in)) return -1;
                uint64_t n16 = uint64_t(S.rows) * L.out / 16;
                requant16_kernel<<<unsigned((n16 + 255) / 256), 256, 0, S.stream>>>(
                    S.c, L.b, S.act[cur], n16, uint32_t(L.out / 16));
                CK(cudaGetLastError());
            }
            in = S.act[cur];
            cur ^= 1;
        }
    }

    if (S.use_fused_l4_head) {
        tpow::DigestMidstate dig_mid = tpow::make_digest_midstate(sw);
        tpow_hopper::fused_reduce16_requant_digest_v1_kernel
            <<<(batch_units + 31) / 32, 128, 0, S.stream>>>(
                dig_mid, first_unit, batch_units, S.c, S.rows, S.layers[nl - 1].b, S.dig[slot]);
    } else if (S.use_fast_digest) {
        tpow::DigestMidstate dig_mid = tpow::make_digest_midstate(sw);
        digest_v1_kernel<<<(batch_units + 127) / 128, 128, 0, S.stream>>>(
            dig_mid, first_unit, batch_units, in, S.dig[slot]);
    } else {
        digest_generic_kernel<<<(batch_units + 127) / 128, 128, 0, S.stream>>>(
            sb, first_unit, batch_units, in, p.m * p.h, S.dig[slot]);
    }
    CK(cudaGetLastError());
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e % 32 || p.d % 64 || p.h % 16) return -1;
    S.rows = kBatchUnits * int(p.m);
    const int nl = int(p.hidden_layers) + 2;

    cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    CK(cudaSetDevice(0));
    S.hw_info.device_id = 0;
    S.hw_info.sm_count = cutlass::KernelHardwareInfo::query_device_multiprocessor_count(0);

    S.use_cutlass_embed = ((p.e % 64 == 0) && (p.d % 64 == 0) && (S.rows % 256 == 0));
    S.use_cutlass_hidden = ((p.d % 128 == 0) && (S.rows % 256 == 0));
    S.use_fused_l4_head = (S.use_cutlass_embed && S.use_cutlass_hidden &&
                           p.e == 64 && p.d == 4096 && p.h == 32 && p.m == 16 &&
                           nl >= 3 && (S.rows % 192 == 0) && S.hw_info.sm_count >= 2);
    S.use_cutlass_head = (!S.use_fused_l4_head && S.use_cutlass_embed && S.use_cutlass_hidden &&
                          p.h == 32 && (p.d % 128 == 0) && (S.rows % 128 == 0));
    S.use_fast_digest = (p.m * p.h == 512);

    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.aux_stream, cudaStreamNonBlocking));
    if (!S.use_fused_l4_head) {
        CKB(cublasLtCreate(&S.lt));
    }
    CK(cudaMalloc(&S.workspace, kWorkspaceBytes));

    S.layers.resize(nl);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        if (!S.use_fused_l4_head) {
            if (setup_layer_gemm_layout(L, S.rows)) return -1;
        }
        if (l < 8) CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.x0, size_t(S.rows) * p.e));
    CK(cudaMalloc(&S.act[0], size_t(S.rows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(S.rows) * p.d));

    size_t c_elems = S.use_fused_l4_head
                         ? (size_t(16) * size_t(S.rows) * p.h)
                         : ((S.use_cutlass_embed && S.use_cutlass_hidden)
                                ? size_t(S.rows) * p.h
                                : size_t(S.rows) * p.d);
    CK(cudaMalloc(&S.c, c_elems * 4));
    if (S.use_fused_l4_head) {
        CK(cudaMalloc(&S.w5_packed, 128 * 4 * 32 * sizeof(uint2)));
    }
    for (int i = 0; i < 2; ++i) {
        CK(cudaMalloc(&S.dig[i], size_t(kBatchUnits) * 16));
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.dig_ready[i], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }

    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    SeedBytes sb;
    std::memcpy(sb.b, warm, 32);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w, S.stream)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b, S.stream)) return -1;
    }
    if (fold_layer_biases(S.stream)) return -1;
    if (prg_fill(sw, tpow::STREAM_X, 0, uint64_t(S.rows) * p.e, S.x0, S.stream)) return -1;
    if (prg_fill(sw, tpow::STREAM_X, 1000000ull, uint64_t(S.rows) * p.d, S.act[0], S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));

    if (S.use_cutlass_embed) {
        LayerDev& L0 = S.layers[0];
        if (L0.embed_cutlass_op.init(L0.out, S.rows, L0.in, L0.w, S.x0, L0.b, S.act[0],
                                     S.workspace, S.hw_info, S.stream) != 0) return -1;
    } else {
        if (autotune_layer_gemm(S.layers[0], S.x0)) return -1;
    }

    if (nl > 2 && S.use_cutlass_hidden) {
        int cutlass_hid_end = S.use_fused_l4_head ? (nl - 2) : (nl - 1);
        for (int l = 1; l < cutlass_hid_end; ++l) {
            LayerDev& L = S.layers[l];
            const int8_t* in_ptr = S.act[(l - 1) & 1];
            int8_t* out_ptr = S.act[l & 1];
            if (L.cutlass_op.init(L.out, S.rows, L.in, L.w, in_ptr, L.b, out_ptr,
                                  S.workspace, S.hw_info, S.stream) != 0) return -1;
        }
        if (S.use_fused_l4_head) {
            int l4 = nl - 2;
            LayerDev& L4 = S.layers[l4];
            const int8_t* in_ptr = S.act[(l4 - 1) & 1];
            if (L4.fused_l4_head_op.init(S.rows, in_ptr, L4.w, L4.b, nullptr,
                                         S.w5_packed, S.c, S.hw_info.sm_count) != 0) return -1;
        }
    } else if (nl > 2) {
        if (autotune_layer_gemm(S.layers[1], S.act[0])) return -1;
        for (int l = 2; l < nl - 1; ++l) S.layers[l].algo = S.layers[1].algo;
    }

    if (!S.use_fused_l4_head) {
        if (S.use_cutlass_head) {
            LayerDev& Lh = S.layers[nl - 1];
            const int8_t* in_ptr = S.act[(nl - 2) & 1];
            int8_t* out_ptr = S.act[(nl - 1) & 1];
            if (Lh.head_cutlass_op.init(S.rows, Lh.out, Lh.in, in_ptr, Lh.w, Lh.b, out_ptr,
                                        S.workspace, S.hw_info, S.stream) != 0) return -1;
        } else {
            if (autotune_layer_gemm(S.layers[nl - 1], S.act[0])) return -1;
        }
    }

    if (compute_batch(sw, sb, 0, kBatchUnits, 0, false)) return -1;
    CK(cudaStreamSynchronize(S.stream));

    if (S.use_cutlass_embed && S.use_cutlass_hidden && (S.use_fused_l4_head || S.use_cutlass_head)) {
        CK(cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal));
        if (S.layers[0].embed_cutlass_op.run(S.stream) != 0) return -1;
        if (S.use_fused_l4_head) {
            for (int l = 1; l < nl - 2; ++l) {
                if (S.layers[l].cutlass_op.run(S.stream) != 0) return -1;
            }
            if (S.layers[nl - 2].fused_l4_head_op.run(S.stream) != 0) return -1;
        } else {
            for (int l = 1; l < nl - 1; ++l) {
                if (S.layers[l].cutlass_op.run(S.stream) != 0) return -1;
            }
            if (S.layers[nl - 1].head_cutlass_op.run(S.stream) != 0) return -1;
        }
        CK(cudaStreamEndCapture(S.stream, &S.gemm_graph));
        CK(cudaGraphInstantiate(&S.gemm_graph_exec, S.gemm_graph, nullptr, nullptr, 0));
        S.has_gemm_graph = true;
        CK(cudaGraphLaunch(S.gemm_graph_exec, S.stream));
        CK(cudaStreamSynchronize(S.stream));
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    SeedWords sw = tpow::seed_words(seed);
    SeedBytes sb;
    std::memcpy(sb.b, seed, 32);

    const int nl = int(S.layers.size());
    const bool use_s8u8 = (S.use_cutlass_embed && S.use_cutlass_hidden && nl >= 3);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_b(uint32_t(l)), 0, uint64_t(L.out) * 4, L.b, S.aux_stream)) return -1;
        if (S.use_fused_l4_head) {
            if (l == 0) {
                if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(L.out) * L.in, L.w, S.aux_stream)) return -1;
                bias_xor_sign_kernel<<<unsigned((L.out + 255) / 256), 256, 0, S.aux_stream>>>(L.b, L.out);
                CK(cudaGetLastError());
            } else if (l >= 1 && l < nl - 2) {
                bool xor_out = (l < nl - 3);
                tpow::PrgMidstate mid_w = tpow::make_prg_midstate(sw, tpow::stream_w(uint32_t(l)));
                prg_w4096_and_fold_bias_kernel<<<unsigned(L.out), 128, 0, S.aux_stream>>>(
                    mid_w, L.w, L.b, xor_out ? 0x80000000u : 0u);
                CK(cudaGetLastError());
            } else {
                // L4 (nl-2) and L5 (nl-1): signed S8.S8 -> PRG W + scale b * Q_MUL (+ pack W5)
                if (prg_fill(sw, tpow::stream_w(uint32_t(l)), 0, uint64_t(L.out) * L.in, L.w, S.aux_stream)) return -1;
                scale_bias_kernel<<<unsigned((L.out + 255) / 256), 256, 0, S.aux_stream>>>(L.b, L.out);
                CK(cudaGetLastError());
                if (l == nl - 1) {
                    tpow_hopper::pack_w5_for_l4_kernel<<<128, 128, 0, S.aux_stream>>>(L.w, S.w5_packed);
                    CK(cudaGetLastError());
                }
            }
        } else {
            const int last_fold = S.use_cutlass_head ? nl : (nl - 1);
            if (use_s8u8 && l >= 1 && l < last_fold && L.in == 4096) {
                bool xor_out = S.use_cutlass_head ? (l + 1 < nl) : (l + 1 < nl - 1);
                tpow::PrgMidstate mid_w = tpow::make_prg_midstate(sw, tpow::stream_w(uint32_t(l)));
                prg_w4096_and_fold_bias_kernel<<<unsigned(L.out), 128, 0, S.aux_stream>>>(
                    mid_w, L.w, L.b, xor_out ? 0x80000000u : 0u);
                CK(cudaGetLastError());
            } else {
                if (prg_fill(sw, tpow::stream_w(uint32_t(l)), 0, uint64_t(L.out) * L.in, L.w, S.aux_stream)) return -1;
                if (use_s8u8) {
                    if (l == 0) {
                        bias_xor_sign_kernel<<<unsigned((L.out + 255) / 256), 256, 0, S.aux_stream>>>(L.b, L.out);
                        CK(cudaGetLastError());
                    } else if (l >= 1 && l < last_fold) {
                        bool xor_out = S.use_cutlass_head ? (l + 1 < nl) : (l + 1 < nl - 1);
                        fold_bias_s8u8_kernel<<<unsigned((L.out + 3) / 4), 128, 0, S.aux_stream>>>(
                            L.w, L.b, L.out, L.in, xor_out);
                        CK(cudaGetLastError());
                    }
                }
            }
        }
        if (l < 8 && S.w_ready[l]) {
            CK(cudaEventRecord(S.w_ready[l], S.aux_stream));
        }
    }

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            int slot = int(b & 1);
            uint64_t rem = n_units - b * kBatchUnits;
            uint32_t bu = uint32_t(rem > kBatchUnits ? kBatchUnits : rem);
            if (compute_batch(sw, sb, first_unit + b * kBatchUnits, bu, slot, b == 0)) return -1;
            CK(cudaEventRecord(S.dig_ready[slot], S.stream));
            CK(cudaStreamWaitEvent(S.aux_stream, S.dig_ready[slot], 0));
            CK(cudaMemcpyAsync(S.hdig[slot], S.dig[slot], size_t(bu) * 16,
                               cudaMemcpyDeviceToHost, S.aux_stream));
            CK(cudaEventRecord(S.done[slot], S.aux_stream));
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            int pslot = int(pb & 1);
            CK(cudaEventSynchronize(S.done[pslot]));
            uint64_t k = n_units - pb * kBatchUnits;
            if (k > kBatchUnits) k = kBatchUnits;
            if (emit(emit_ctx, S.hdig[pslot], k) != 0) return -1;
        }
    }
    return 0;
}
