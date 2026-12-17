// TPoW-v1 H100 NVL 100% Pure Custom PTX Hopper Solver (ZERO CUTLASS headers, ZERO -lcuda!):
//   * L0 Embed (64->4096): embed_3wg_192x256x64_kernel (3-WG SwapAB 192x256x64, Cluster<2,1,1>, SWIZZLE_64B, 0 spills)
//   * L1..L3 Hidden (4096->4096): hidden_3wg_192x256_mcast_kernel<2,1,0,false> (3-WG SwapAB 192x256x128,
//     Cluster<2,1,1> 2x TMA multicast on X, 4-stage 224 KiB ring, zero-SMEM 4x4 butterfly + STG.128.WT, L2_64B, 0 spills)
//   * L4 + L5 Fused (4096->4096->32): hidden_3wg_192x256_mcast_kernel<2,1,0,true> (in-register 32x mma.m16n8k32
//     against 128 KiB pre-permuted W5_packed reusing dead acc[0..15] -> 168 regs, 0 spills + zero-atomic P5[16,M,32])
//   * Digest: fused_reduce16_requant_digest_v1_kernel (bank-conflict-free sy[32][129] + hardware SHA-256)
//   * Macro-batch kBatchUnits=15840 (253,440 rows = 160.000 exact cluster waves) + static cudaGraphExec_t
//   * Clean cuBLASLt + requant16_kernel fallback for tpow-tiny / arbitrary non-v1 shapes.
#include <cublasLt.h>
#include <cuda_runtime.h>

#include <cfloat>
#include <cstdio>
#include <cstring>
#include <vector>

#include "tpow_solver.h"
#include "tpow_device.cuh"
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

constexpr int kBatchUnits = 15840;         // 253,440 rows = 1,320 * 192 (160.000 exact waves on 66 clusters!)
constexpr size_t kWorkspaceBytes = 128u << 20;

// ── kernels ──────────────────────────────────────────────────────────────────

__global__ void scale_bias_kernel(uint32_t* __restrict__ b, int out_dim, uint32_t acc_offset) {
    int j = blockIdx.x * blockDim.x + threadIdx.x;
    if (j < out_dim) {
        b[j] = (b[j] - acc_offset) * tpow::Q_MUL;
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
    bool fused_prescaled_b = false;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
    cublasLtMatmulDesc_t op = nullptr;
    cublasLtMatrixLayout_t la = nullptr, lb = nullptr, lc = nullptr;
    cublasLtMatmulAlgo_t algo{};
    tpow_hopper::CachedEmbed3wgOp custom_embed_op{};
    tpow_hopper::CachedHidden3wgOp<false> custom_3wg_op{};
    tpow_hopper::CachedHidden3wgOp<true>  custom_3wg_fused_head_op{};
};

struct State {
    tpow_params_t p{};
    int rows = 0;
    int sm_count = 0;
    bool use_fast_v1 = false;
    bool use_fast_digest = false;
    bool has_layers_graph = false;
    cudaGraphExec_t layers_graph = nullptr;
    cudaStream_t stream = nullptr;
    cudaStream_t aux_stream = nullptr;
    cublasLtHandle_t lt = nullptr;
    void* workspace = nullptr;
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
                           S.c, L.lc, S.c, L.lc, &res[i].algo, S.workspace, kWorkspaceBytes, S.stream) != CUBLAS_STATUS_SUCCESS)
            continue;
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

int compute_batch(const SeedWords& sw, const SeedBytes& sb, uint64_t first_unit,
                  uint32_t batch_units, int slot, bool wait_weights) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    const size_t nl = S.layers.size();

    if (S.use_fast_v1) {
        const bool is_full = (int(batch_units) == kBatchUnits);
        const int active_rows = int(batch_units) * int(p.m);
        if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(active_rows) * p.e, S.x0, S.stream))
            return -1;
        if (!wait_weights && is_full && S.has_layers_graph) {
            CK(cudaGraphLaunch(S.layers_graph, S.stream));
        } else {
            if (wait_weights && S.w_ready[0]) CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
            if (S.layers[0].custom_embed_op.run(S.stream, active_rows) != 0) return -1;
            for (size_t l = 1; l + 2 < nl; ++l) {
                if (wait_weights && l < 8 && S.w_ready[l]) CK(cudaStreamWaitEvent(S.stream, S.w_ready[l], 0));
                if (S.layers[l].custom_3wg_op.run(S.stream, active_rows) != 0) return -1;
            }
            if (wait_weights) {
                if (nl - 2 < 8 && S.w_ready[nl - 2]) CK(cudaStreamWaitEvent(S.stream, S.w_ready[nl - 2], 0));
                if (nl - 1 < 8 && S.w_ready[nl - 1]) CK(cudaStreamWaitEvent(S.stream, S.w_ready[nl - 1], 0));
            }
            if (S.layers[nl - 2].custom_3wg_fused_head_op.run(S.stream, active_rows) != 0) return -1;
        }
        tpow::DigestMidstate dig_mid = tpow::make_digest_midstate(sw);
        tpow_hopper::fused_reduce16_requant_digest_v1_kernel
            <<<(batch_units + 31) / 32, 128, 0, S.stream>>>(
                dig_mid, first_unit, batch_units, S.c, active_rows, S.layers[nl - 1].b, S.dig[slot]);
        CK(cudaGetLastError());
        return 0;
    }

    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(S.rows) * p.e, S.x0, S.stream))
        return -1;
    const int8_t* in = S.x0;
    int cur = 0;
    for (size_t l = 0; l < nl; ++l) {
        if (wait_weights && l < 8 && S.w_ready[l]) CK(cudaStreamWaitEvent(S.stream, S.w_ready[l], 0));
        const LayerDev& L = S.layers[l];
        if (gemm_cublas(L, in)) return -1;
        uint64_t n16 = uint64_t(S.rows) * L.out / 16;
        requant16_kernel<<<unsigned((n16 + 255) / 256), 256, 0, S.stream>>>(
            S.c, L.b, S.act[cur], n16, uint32_t(L.out / 16));
        CK(cudaGetLastError());
        in = S.act[cur];
        cur ^= 1;
    }
    if (S.use_fast_digest) {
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

    cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    CK(cudaSetDevice(0));
    CK(cudaDeviceGetAttribute(&S.sm_count, cudaDevAttrMultiProcessorCount, 0));

    const int nl = int(p.hidden_layers) + 2;
    S.use_fast_digest = (p.m * p.h == 512);
    S.use_fast_v1 = (p.e == 64 && p.d == 4096 && p.h == 32 && p.m == 16 &&
                     nl >= 3 && (S.rows % 192 == 0) && S.sm_count >= 2);

    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.aux_stream, cudaStreamNonBlocking));

    S.layers.resize(nl);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        L.fused_prescaled_b = S.use_fast_v1;
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        if (l < 8) CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }

    if (!S.use_fast_v1) {
        CKB(cublasLtCreate(&S.lt));
        CK(cudaMalloc(&S.workspace, kWorkspaceBytes));
        for (int l = 0; l < nl; ++l) {
            if (setup_layer_gemm_layout(S.layers[l], S.rows)) return -1;
        }
    }

    CK(cudaMalloc(&S.x0, size_t(S.rows) * p.e));
    CK(cudaMalloc(&S.act[0], size_t(S.rows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(S.rows) * p.d));
    size_t c_elems = S.use_fast_v1 ? (size_t(16) * size_t(S.rows) * p.h) : (size_t(S.rows) * p.d);
    CK(cudaMalloc(&S.c, c_elems * 4));
    if (!S.use_fast_v1) CK(cudaMemset(S.c, 0, c_elems * 4));
    if (S.use_fast_v1) {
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
        if (L.fused_prescaled_b) {
            uint32_t off = (l < nl - 1) ? tpow_hopper::kAccOffset : 0u;
            scale_bias_kernel<<<unsigned((L.out + 255) / 256), 256, 0, S.stream>>>(L.b, L.out, off);
            CK(cudaGetLastError());
        }
    }
    if (S.use_fast_v1) {
        tpow_hopper::pack_w5_for_l4_kernel<<<128, 128, 0, S.stream>>>(S.layers[nl - 1].w, S.w5_packed);
        CK(cudaGetLastError());
    }
    if (prg_fill(sw, tpow::STREAM_X, 0, uint64_t(S.rows) * p.e, S.x0, S.stream)) return -1;
    if (prg_fill(sw, tpow::STREAM_X, 1000000ull, uint64_t(S.rows) * p.d, S.act[0], S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));

    if (S.use_fast_v1) {
        // Reserve 16 MiB persisting L2 cache window for 16 MiB W_l weight matrices (best-effort)
        cudaDeviceSetLimit(cudaLimitPersistingL2CacheSize, 16u << 20);
        LayerDev& L0 = S.layers[0];
        if (L0.custom_embed_op.init(S.rows, S.x0, L0.w, L0.b, S.act[0], S.sm_count) != 0) return -1;
        for (int l = 1; l < nl - 1; ++l) {
            LayerDev& L = S.layers[l];
            const int8_t* in_ptr = S.act[(l - 1) & 1];
            int8_t* out_ptr = S.act[l & 1];
            if (l == nl - 2) {
                if (L.custom_3wg_fused_head_op.init(S.rows, in_ptr, L.w, L.b, nullptr,
                                                    S.w5_packed, S.c, S.sm_count) != 0) return -1;
            } else {
                if (L.custom_3wg_op.init(S.rows, in_ptr, L.w, L.b, out_ptr,
                                         nullptr, nullptr, S.sm_count) != 0) return -1;
            }
        }
        auto set_w_persist = [](cudaStream_t st, const void* w_ptr, size_t bytes) {
            cudaStreamAttrValue attr{};
            attr.accessPolicyWindow.base_ptr = const_cast<void*>(w_ptr);
            attr.accessPolicyWindow.num_bytes = bytes;
            attr.accessPolicyWindow.hitRatio = 1.0f;
            attr.accessPolicyWindow.hitProp = cudaAccessPropertyPersisting;
            attr.accessPolicyWindow.missProp = cudaAccessPropertyNormal;
            cudaStreamSetAttribute(st, cudaStreamAttributeAccessPolicyWindow, &attr);
        };
        auto clear_w_persist = [](cudaStream_t st) {
            cudaStreamAttrValue attr{};
            attr.accessPolicyWindow.num_bytes = 0;
            cudaStreamSetAttribute(st, cudaStreamAttributeAccessPolicyWindow, &attr);
        };
        cudaGraph_t g = nullptr;
        if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) == cudaSuccess) {
            bool ok = (S.layers[0].custom_embed_op.run(S.stream) == 0);
            for (int l = 1; ok && l + 2 < nl; ++l) {
                set_w_persist(S.stream, S.layers[l].w, size_t(S.layers[l].out) * S.layers[l].in);
                ok = (S.layers[l].custom_3wg_op.run(S.stream) == 0);
            }
            if (ok) {
                set_w_persist(S.stream, S.layers[nl - 2].w, size_t(S.layers[nl - 2].out) * S.layers[nl - 2].in);
                ok = (S.layers[nl - 2].custom_3wg_fused_head_op.run(S.stream) == 0);
                clear_w_persist(S.stream);
            }
            if (cudaStreamEndCapture(S.stream, &g) == cudaSuccess && ok && g != nullptr) {
                if (cudaGraphInstantiate(&S.layers_graph, g, 0) == cudaSuccess) {
                    S.has_layers_graph = true;
                }
                cudaGraphDestroy(g);
            }
        }
    } else {
        if (autotune_layer_gemm(S.layers[0], S.x0)) return -1;
        if (nl > 2) {
            if (autotune_layer_gemm(S.layers[1], S.act[0])) return -1;
            for (int l = 2; l < nl - 1; ++l) S.layers[l].algo = S.layers[1].algo;
        }
        if (autotune_layer_gemm(S.layers[nl - 1], S.act[0])) return -1;
    }

    if (compute_batch(sw, sb, 0, kBatchUnits, 0, false)) return -1;
    CK(cudaStreamSynchronize(S.stream));
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    SeedWords sw = tpow::seed_words(seed);
    SeedBytes sb;
    std::memcpy(sb.b, seed, 32);

    const int nl = int(S.layers.size());
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(uint32_t(l)), 0, uint64_t(L.out) * L.in, L.w, S.aux_stream)) return -1;
        if (prg_fill(sw, tpow::stream_b(uint32_t(l)), 0, uint64_t(L.out) * 4, L.b, S.aux_stream)) return -1;
        if (L.fused_prescaled_b) {
            uint32_t off = (l < nl - 1) ? tpow_hopper::kAccOffset : 0u;
            scale_bias_kernel<<<unsigned((L.out + 255) / 256), 256, 0, S.aux_stream>>>(L.b, L.out, off);
            CK(cudaGetLastError());
        }
        if (S.use_fast_v1 && l == nl - 1) {
            tpow_hopper::pack_w5_for_l4_kernel<<<128, 128, 0, S.aux_stream>>>(L.w, S.w5_packed);
            CK(cudaGetLastError());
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
