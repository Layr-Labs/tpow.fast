// TPoW-v1 Hopper sm_90a solver (built on promoted frontier 3a5fdf6e, 1,198.561 TOPS):
// - Layer 0 Embed Panel V4: 3-WG 192x256x64 Cluster<8,1,1> SWIZZLE_64B TMA multicast -> 32-panel layout (+9.1% speed, +801 bips TOPS/W)
// - Layers 1..3 Hidden: 3-WG 192x256x256 Cluster<2,8,1> + Cluster<2,1,1> persistent WGMMA (portable Cluster<2,4,1> fallback), kOffset=1376256
// - Layer 4 -> Layer 5 Zero-Barrier, Zero-Atomic Fused Head + Bank-Conflict-Free SHA-256 Digest (fused_l4l5_v4.cuh):
//   eliminates 792 MiB/grid act[4] HBM write + 792 MiB/grid head HBM read + entire head kernel; aliases P5 onto dead act[0] (0 extra VRAM)
//   (+103..151 bips TOPS & +508 bips TOPS/W on L4+head+digest across two independent H100s)
// - Captured per-grid CUDA Graphs with cudaLaunchAttributeLaunchCompletionEvent + BlockingSync (<= 0.02 CPU cores)
// - CUDA 12.x & CUDA 13.4 safe: __CUDA_ARCH_FEAT_SM90_ALL / CUTE_ARCH_MMA_SM90A_ENABLED guards +
//   cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", ..., 12000, ...)
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdio>
#include <utility>

#include "tpow_solver.h"
#include "tpow_device.cuh"
#include "embed_panel_v4.cuh"
#include "fused_l4l5_v4.cuh"

#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif

#define CK(call)                                                                       \
    do {                                                                               \
        cudaError_t e_ = (call);                                                       \
        if (e_ != cudaSuccess) {                                                       \
            std::fprintf(stderr, "solver: %s:%d %s: %s\n", __FILE__, __LINE__, #call,  \
                         cudaGetErrorString(e_));                                      \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

namespace {

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRows = kMainTiles / 16 * 192;
constexpr int kRows = kMainRows + kSideTiles / 16 * 192; // 202,752 rows = 12,672 units
constexpr int kGridUnits = kRows / 16;
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * kGridUnits;        // 50,688 units
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kMainBlocks % 8 == 0 && kSideBlocks % 2 == 0);
static_assert(size_t(kRows) * 4096u >= tpow_v4::p5_buffer_bytes<>());

// ── TMA & WGMMA helpers (CUDA 12.x & CUDA 13.4 safe) ─────────────────────────

int make_map(CUtensorMap* map, int8_t* src, unsigned rows, unsigned tile_rows, unsigned width = 4096) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    CK(cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status));
    if (!fn || status != cudaDriverEntryPointSuccess) return -1;
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t dims[] = {width, rows};
    cuuint64_t stride[] = {width};
    cuuint32_t box[] = {128, tile_rows}, step[] = {1, 1};
    if (encode(map, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, src, dims, stride, box, step,
               CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_128B,
               CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) != CUDA_SUCCESS) {
        return -1;
    }
    return 0;
}

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

#if !defined(__CUDA_ARCH_FEAT_SM90_ALL)
__device__ __forceinline__ void load_tile(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes "
                 "[%0], [%1, {%2, %3}], [%4];"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar) : "memory");
}
#endif

__device__ __forceinline__ void load_activation(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "l"(policy) : "memory");
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

template<size_t... I>
__device__ __forceinline__ void mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL) && defined(CUTE_ARCH_MMA_SM90A_ENABLED)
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

__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y) {
    int tid = threadIdx.x;
    int r = row + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            int channel = col + g * 64;
            size_t panel_row = size_t(channel / 128) * size_t(kRows) + size_t(r + 8 * i);
            int8_t* dst = y + panel_row * 128u + (channel % 128) + lane * 16;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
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

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned bar) {
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    if (lane < M * N && ((lane / M < 4 && lane % M == rank % M) || lane / M == rank / M)) {
        unsigned peer;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

constexpr uint32_t kOffset = 1376256u;
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kPanelBytes = (192 + 256) * 128;
constexpr int kStageBytes = kPanelBytes * 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kBiasBytes = 256 * sizeof(uint32_t);
constexpr int kSmem = kBiasOffset + kBiasBytes;

template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const __grid_constant__ CUtensorMap x,
       const __grid_constant__ CUtensorMap w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(M == 2 && (N == 1 || N == 4 || N == 8));
    constexpr int kFirstRow = N == 1 ? kMainRows : 0;
    constexpr int kXPart = 96;
    constexpr int kHCount = 16 / N; // N=8 -> 2, N=4 -> 4, N=1 -> 16
    constexpr int kNumClusters = kMainBlocks / (M * N);
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const int tid = threadIdx.x;
    const int r = blockIdx.x % M;
    const int c = (blockIdx.x / M) % N;
    const int cid = blockIdx.x / (M * N);
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    int consumers = c < 4 ? M + N - 1 : M;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(3 * consumers));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    auto decode_iter = [&](int it, int& mp, int& row, int& col, int& x_mode) __attribute__((always_inline)) {
        if constexpr (N == 1) {
            // Side grid keeps frontier's staggered evict_first schedule (100% Wave-1 concurrent)
            const int tile = int(blockIdx.x) + it * int(gridDim.x);
            mp = tile / (16 * M);
            row = kFirstRow + (mp * M + r) * 192;
            col = ((tile / M) % 16) * 256;
            x_mode = 0;
        } else {
            // Main grid (N=8 / N=4): pair all column chunks of same row-pair consecutively (L2 X-reuse!)
            const int mp_loc = it / kHCount;
            const int h = it - mp_loc * kHCount;
            mp = cid + mp_loc * kNumClusters;
            row = (mp * M + r) * 192;
            col = (h * N + c) * 256;
            x_mode = (h + 1 < kHCount) ? 1 : 0; // evict_normal -> evict_first
        }
    };

    auto issue = [&](int it, int t) {
        if (tid == 0 && it < kTilesPerBlock) {
            int mp, row, col, x_mode;
            decode_iter(it, mp, row, col, x_mode);
            int s = t % kStages;
            unsigned dst = base + s * kStageBytes;
            unsigned bar = ready + 8 * s;
            if (it != 0 || t >= kStages) {
                wait_stage(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            }
            const bool fetch_bias = t == kStages;
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(kStageBytes + (fetch_bias ? kBiasBytes : 0)) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(unsigned(__cvta_generic_to_shared(cached))),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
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

    for (int it = 0; it < kTilesPerBlock; ++it) {
        int mp, row, col, x_mode_unused;
        decode_iter(it, mp, row, col, x_mode_unused);
        uint32_t c_acc[128];
        #pragma unroll
        for (auto& v : c_acc) v = kOffset;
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
                    mma(descriptor(slab + wg * 64 * 128 + j * 32),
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
        epilogue(c_acc, row, col, cached, y);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    uint64_t counter = blk;
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        counter = (blk / 4 % 4096) * 128 + (blk / (4 * 4096)) * 4 + blk % 4;
    }
    tpow::prg_block_mid(mid, first_block + counter, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        uint32_t packed[8];
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            packed[4 * i]     = __byte_perm(w[i],     w[2 + i], 0x5410);
            packed[4 * i + 1] = __byte_perm(w[4 + i], w[6 + i], 0x5410);
            packed[4 * i + 2] = __byte_perm(w[i],     w[2 + i], 0x7632);
            packed[4 * i + 3] = __byte_perm(w[4 + i], w[6 + i], 0x7632);
        }
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            uint2 z = make_uint2(packed[2 * i], packed[2 * i + 1]);
            reinterpret_cast<uint2*>(out + (off & ~uint64_t(63)))[2 * i + (blk & 1)] = z;
        }
        return;
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    tpow_params_t p{};
    CUtensorMap main_x[2], side_x[2], wmap[4];
    tpow_embed_v4::CachedEmbedPanelV4Op<8, 0u> embed_op{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t w_ready[6] = {};
    bool use_cluster16 = false;
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBundle] = {};
    LayerDev layers[6];
    uint2* w5_packed = nullptr;
    int8_t* x0 = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
    for (unsigned l = 0; l < 6; ++l) {
        const LayerDev& L = S.layers[l];
        if (l < 5) {
            if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w, st)) return -1;
        } else {
            CK(tpow_v4::prg_fill_w5_packed(sw, S.w5_packed, st));
        }
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b, st)) return -1;
        if (record_events) {
            CK(cudaEventRecord(S.w_ready[l], st));
        }
    }
    return 0;
}

void set_l2_persist_stream(cudaStream_t st, void* ptr, size_t bytes) {
    cudaStreamAttrValue attr{};
    attr.accessPolicyWindow.base_ptr = ptr;
    attr.accessPolicyWindow.num_bytes = bytes;
    attr.accessPolicyWindow.hitRatio = bytes ? 1.0f : 0.0f;
    attr.accessPolicyWindow.hitProp = cudaAccessPropertyPersisting;
    attr.accessPolicyWindow.missProp = cudaAccessPropertyNormal;
    (void)cudaStreamSetAttribute(st, cudaStreamAttributeAccessPolicyWindow, &attr);
}

int run_one_grid_compute(int g, bool wait_weights) {
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
    }
    if (S.embed_op.run(S.stream, g * kRows) != 0) return -1;

    // Layers 1..3: standard 3-WG 192x256x256 hidden<2,8/4> (L2 X-reuse) + hidden<2,1>
    for (int j = 0; j < 3; ++j) {
        if (wait_weights && g == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
        }
        CK(cudaEventRecord(S.input_ready, S.stream));
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
        set_l2_persist_stream(S.stream, S.layers[j + 1].w, size_t(4096) * 4096u);
        set_l2_persist_stream(S.side,   S.layers[j + 1].w, size_t(4096) * 4096u);

        cudaLaunchAttribute attr{};
        attr.id = cudaLaunchAttributeLaunchCompletionEvent;
        attr.val.launchCompletionEvent.event = S.launched;
        cudaLaunchConfig_t cfg{};
        cfg.gridDim = kMainBlocks;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = kSmem;
        cfg.stream = S.stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;
        if (S.use_cluster16) {
            CK(cudaLaunchKernelEx(&cfg, hidden<2, 8>, S.main_x[j & 1], S.wmap[j],
                                  S.layers[j + 1].b, S.act[1 - (j & 1)]));
        } else {
            CK(cudaLaunchKernelEx(&cfg, hidden<2, 4>, S.main_x[j & 1], S.wmap[j],
                                  S.layers[j + 1].b, S.act[1 - (j & 1)]));
        }
        CK(cudaStreamWaitEvent(S.side, S.launched, 0));
        hidden<2, 1><<<kSideBlocks, 384, kSmem, S.side>>>(
            S.side_x[j & 1], S.wmap[j], S.layers[j + 1].b, S.act[1 - (j & 1)]);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }

    // Layer 4 -> Layer 5 Fused Head (j == 3, act[1] -> P5 aliased on dead act[0]!)
    if (wait_weights && g == 0) {
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[4], 0));
        CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
    }
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    set_l2_persist_stream(S.stream, S.layers[4].w, size_t(4096) * 4096u);
    set_l2_persist_stream(S.side,   S.layers[4].w, size_t(4096) * 4096u);

    int32_t* p5 = reinterpret_cast<int32_t*>(S.act[0]);
    {
        cudaLaunchAttribute attr{};
        attr.id = cudaLaunchAttributeLaunchCompletionEvent;
        attr.val.launchCompletionEvent.event = S.launched;
        cudaLaunchConfig_t cfg{};
        cfg.gridDim = kMainBlocks;
        cfg.blockDim = 384;
        cfg.dynamicSmemBytes = tpow_v4::kSmemFused;
        cfg.stream = S.stream;
        cfg.attrs = &attr;
        cfg.numAttrs = 1;
        if (S.use_cluster16) {
            CK(cudaLaunchKernelEx(&cfg, tpow_v4::hidden_fused_l4l5_v4_kernel<2, 8>,
                                  S.main_x[1], S.wmap[3], S.layers[4].b, S.w5_packed, p5));
        } else {
            CK(cudaLaunchKernelEx(&cfg, tpow_v4::hidden_fused_l4l5_v4_kernel<2, 4>,
                                  S.main_x[1], S.wmap[3], S.layers[4].b, S.w5_packed, p5));
        }
    }
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
    tpow_v4::hidden_fused_l4l5_v4_kernel<2, 1><<<kSideBlocks, 384, tpow_v4::kSmemFused, S.side>>>(
        S.side_x[1], S.wmap[3], S.layers[4].b, S.w5_packed, p5);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    set_l2_persist_stream(S.stream, nullptr, 0);
    return 0;
}

void destroy_grid_graphs() {
    for (int g = 0; g < kBundle; ++g) {
        if (S.grid_graph[g]) {
            cudaGraphExecDestroy(S.grid_graph[g]);
            S.grid_graph[g] = nullptr;
        }
    }
    S.has_grid_graphs = false;
}

void try_capture_grid_graphs() {
    destroy_grid_graphs();
    for (int g = 0; g < kBundle; ++g) {
        cudaGraph_t graph = nullptr;
        if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        bool ok = (run_one_grid_compute(g, false) == 0);
        cudaError_t end_err = cudaStreamEndCapture(S.stream, &graph);
        if (!ok || end_err != cudaSuccess || !graph) {
            if (graph) cudaGraphDestroy(graph);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        if (cudaGraphInstantiate(&S.grid_graph[g], graph, nullptr, nullptr, 0) != cudaSuccess) {
            cudaGraphDestroy(graph);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
        cudaGraphDestroy(graph);
    }
    S.has_grid_graphs = true;
}

int compute_batch(const SeedWords& sw, const DigestMidstate& dmid,
                  uint64_t first_unit, int slot, unsigned valid, bool wait_weights) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    const int32_t* p5 = reinterpret_cast<const int32_t*>(S.act[0]);
    for (unsigned off = 0, g = 0; off < valid; off += kGridUnits, ++g) {
        if (!wait_weights && S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[g], S.stream));
        } else {
            if (run_one_grid_compute(int(g), wait_weights) != 0) return -1;
        }
        unsigned grid_units = (valid - off) < kGridUnits ? (valid - off) : kGridUnits;
        tpow_v4::fused_reduce16_digest_v4_kernel<<<(grid_units + 31u) / 32u, 128, 0, S.stream>>>(
            dmid, first_unit + off, grid_units, p5, kRows,
            S.layers[5].b, S.hdig[slot] + size_t(off) * 16u);
        CK(cudaGetLastError());
    }
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    (void)cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    (void)cudaGetLastError();
    CK(cudaSetDevice(0));
    (void)cudaDeviceSetLimit(cudaLimitPersistingL2CacheSize, size_t(20) * 1024u * 1024u);
    (void)cudaGetLastError();
    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.side, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.aux, cudaStreamNonBlocking));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        if (l < 5) {
            CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        }
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.w5_packed, tpow_v4::kW5PackedBytes));
    CK(cudaMalloc(&S.x0, size_t(kBatchUnits) * 1024));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<2, 1>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(tpow_v4::hidden_fused_l4l5_v4_kernel<2, 1>,
                            cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_v4::kSmemFused));
    CK(cudaFuncSetAttribute(tpow_v4::hidden_fused_l4l5_v4_kernel<2, 4>,
                            cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_v4::kSmemFused));

    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(tpow_v4::hidden_fused_l4l5_v4_kernel<2, 8>,
                             cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(tpow_v4::hidden_fused_l4l5_v4_kernel<2, 8>,
                             cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_v4::kSmemFused) == cudaSuccess) {
        cudaLaunchConfig_t probe_cfg{};
        probe_cfg.gridDim = kMainBlocks;
        probe_cfg.blockDim = 384;
        probe_cfg.dynamicSmemBytes = kSmem;
        cudaLaunchAttribute probe_attr{};
        probe_attr.id = cudaLaunchAttributeClusterDimension;
        probe_attr.val.clusterDim = {16, 1, 1};
        probe_cfg.attrs = &probe_attr;
        probe_cfg.numAttrs = 1;
        int num_clusters = 0;
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8>, &probe_cfg) == cudaSuccess &&
            num_clusters >= 7) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    for (int i = 0; i < 2; ++i) {
        if (make_map(&S.main_x[i], S.act[i], kRows * 32, 96, 128)) return -1;
        if (make_map(&S.side_x[i], S.act[i], kRows * 32, 192, 128)) return -1;
    }
    for (int i = 0; i < 4; ++i) {
        if (make_map(&S.wmap[i], S.layers[i + 1].w, 4096 * 32, 256, 128)) return -1;
    }

    int sm_count = 132;
    (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
    if (S.embed_op.init(kRows, kBatchUnits * 16, S.x0, S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0) {
        return -1;
    }

    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }

    try_capture_grid_graphs();
    if (S.has_grid_graphs) {
        if (cudaGraphLaunch(S.grid_graph[0], S.stream) != cudaSuccess ||
            cudaStreamSynchronize(S.stream) != cudaSuccess) {
            (void)cudaGetLastError();
            destroy_grid_graphs();
        }
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit >= limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    if (make_model(sw, S.aux, true)) return -1;

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            uint64_t remaining = n_units - b * kBatchUnits;
            unsigned valid = remaining < kBatchUnits ? unsigned(remaining) : kBatchUnits;
            if (compute_batch(sw, dmid, first_unit + b * kBatchUnits, int(b & 1), valid, b == 0)) return -1;
            CK(cudaEventRecord(S.done[b & 1], S.stream));
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t k = n_units - pb * kBatchUnits;
            if (k > kBatchUnits) k = kBatchUnits;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}
