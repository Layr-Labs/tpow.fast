// TPoW-v1 Hopper sm_90a V7 Unified Configurable Solver (ISOLATED LAB — v7-lab/h100-nvl).
//
// Synthesizes our V6 innovations (asymmetric 128+4 dual-stream pipelined CUDA graph,
// unlimited-range per-operand TMA L2 cache hints, single-IMAD + PRMT epilogue, hardware
// lop3.b32/funnelshift SHA-256) with 400 W H100 NVL power-efficiency levers:
//   - Cooperative 128x256x128 with explicit 128x64 / 128x128 epilogue subtiles
//   - Cooperative 128x256x64 Embed (Cluster<1,1,1>, 128x128 epilogue subtile)
//   - Macro-batch scaling up to kBatchUnits = 16384 / 32768 (1-2 GiB activations)
//   - Optional bit-exact S8.U8 / U8.S8 unsigned-activation tensor-core arithmetic with
//     fused in-register __dp4a weight-PRG + bias-folding
//   - Full compile-time -D ablation support for head-to-head 400 W H100 NVL benchmarking.

#ifndef NDEBUG
#define NDEBUG
#endif

// ── V7 Tunable Configuration Knobs (overrideable via -D for sweeps) ──────────
#ifndef TPOW_BATCH_UNITS
#define TPOW_BATCH_UNITS 16384
#endif
#ifndef TPOW_SM_COUNT
#define TPOW_SM_COUNT 132
#endif
// Hidden GEMM architecture:
//   0 = 128x128x128 Pingpong    (EpilogueTileAuto = 64x64)
//   1 = 128x128x128 Pingpong    (Shape<64, 128>)
//   2 = 128x256x128 Cooperative (EpilogueTileAuto)
//   3 = 256x128x128 Cooperative (EpilogueTileAuto)
//   4 = 64x256x128  Pingpong    (EpilogueTileAuto)
//   6 = 128x256x128 Cooperative (Shape<128, 64> epilogue subtile)
//   7 = 128x256x128 Cooperative (Shape<128, 128> epilogue subtile)
#ifndef TPOW_HID_ARCH
#define TPOW_HID_ARCH 6
#endif
// 0 = ColMajor W * X^T (M=4096, N=rows), 1 = RowMajor X * W^T (M=rows, N=4096)
#ifndef TPOW_NON_TRANSPOSED
#define TPOW_NON_TRANSPOSED 0
#endif
#ifndef TPOW_HID_CLUSTER_M
#define TPOW_HID_CLUSTER_M 1
#endif
#ifndef TPOW_HID_CLUSTER_N
#define TPOW_HID_CLUSTER_N 1
#endif
// 0 = AlongM, 1 = AlongN
#ifndef TPOW_HID_RASTER_N
#define TPOW_HID_RASTER_N 0
#endif
#ifndef TPOW_HID_SWIZZLE
#define TPOW_HID_SWIZZLE 1
#endif
// Per-operand TMA L2 cache hints:
//   0 = off (standard CUTLASS TMA)
//   1 = W:EVICT_LAST + X:EVICT_NORMAL + D:EVICT_FIRST
//   2 = W:EVICT_LAST + X:EVICT_FIRST  + D:EVICT_FIRST
//   5 = W:EVICT_LAST + X:EVICT_FIRST  + D:EVICT_NORMAL
//   6 = Stock CUTLASS Mainloop + D:EVICT_FIRST TMA Store (Head:EVICT_LAST) [V7 Champion]
#ifndef TPOW_TMA_CACHE_HINTS
#define TPOW_TMA_CACHE_HINTS 6
#endif
// Embed GEMM architecture:
//   0 = 128x128x64 Pingpong,    Cluster<1,2,1>, EpilogueTileAuto
//   1 = 128x256x64 Cooperative, Cluster<1,2,1>, EpilogueTileAuto
//   3 = 128x256x64 Cooperative, Cluster<1,1,1>, Shape<128, 128>
//   4 = 128x128x64 Pingpong,    Cluster<1,1,1>, EpilogueTileAuto
#ifndef TPOW_EMB_COOP
#define TPOW_EMB_COOP 3
#endif
// 0 = S8.S8 (int8 x int8), 1 = S8.U8 Hidden & U8.S8 Head (unsigned shifted activations)
#ifndef TPOW_S8U8
#define TPOW_S8U8 1
#endif
// 1 = 4-wide __byte_perm (PRMT) epilogue packing, 0 = scalar (v >> 24)
#ifndef TPOW_PRMT_PACK
#define TPOW_PRMT_PACK 1
#endif
// 0 = off, 1 = Hopper Programmatic Dependent Launch (GDC)
#ifndef TPOW_USE_PDL
#define TPOW_USE_PDL 0
#endif
#ifndef TPOW_USE_GRAPH
#define TPOW_USE_GRAPH 1
#endif
// Pipeline mode:
//   0 = single-stream full-batch CUDA Graph (all TPOW_SM_COUNT SMs serial)
//   1 = 128+4 asymmetric dual-stream pipelined CUDA Graph (Head+Digest+D2H+prg_x0 on aux SMs)
//   3 = 128+4 aux-only pipeline (Head on main SMs; Digest+D2H+prg_x0 on aux SMs)
#ifndef TPOW_PIPE_MODE
#define TPOW_PIPE_MODE 0
#endif
#ifndef TPOW_AUX_HEAD_SMS
#define TPOW_AUX_HEAD_SMS 4
#endif
#ifndef TPOW_AUX_BLOCKS
#define TPOW_AUX_BLOCKS 4
#endif

#if TPOW_USE_PDL
#ifndef CUTLASS_ENABLE_GDC_FOR_SM90
#define CUTLASS_ENABLE_GDC_FOR_SM90
#endif
#endif

#include <cuda_runtime.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

#include "cute/tensor.hpp"
#include "cutlass/cutlass.h"
#include "cutlass/epilogue/collective/collective_builder.hpp"
#include "cutlass/epilogue/dispatch_policy.hpp"
#include "cutlass/epilogue/fusion/sm90_callbacks_tma_warpspecialized.hpp"
#include "cutlass/epilogue/fusion/sm90_visitor_compute_tma_warpspecialized.hpp"
#include "cutlass/epilogue/fusion/sm90_visitor_load_tma_warpspecialized.hpp"
#include "cutlass/epilogue/fusion/sm90_visitor_tma_warpspecialized.hpp"
#include "cutlass/gemm/collective/collective_builder.hpp"
#include "cutlass/gemm/device/gemm_universal_adapter.h"
#include "cutlass/gemm/dispatch_policy.hpp"
#include "cutlass/gemm/kernel/gemm_universal.hpp"
#include "cutlass/gemm/kernel/tile_scheduler_params.h"
#include "cutlass/kernel_hardware_info.h"
#include "cutlass/layout/matrix.h"
#include "cutlass/util/packed_stride.hpp"

#include "tpow_device.cuh"
#include "tpow_hopper_ops.cuh"
#include "tpow_solver.h"

#define CK(call)                                                                       \
    do {                                                                               \
        cudaError_t e_ = (call);                                                       \
        if (e_ != cudaSuccess) {                                                       \
            std::fprintf(stderr, "solver: %s:%d %s: %s\n", __FILE__, __LINE__, #call,  \
                         cudaGetErrorString(e_));                                      \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

#define CKC(call)                                                                      \
    do {                                                                               \
        cutlass::Status s_ = (call);                                                   \
        if (s_ != cutlass::Status::kSuccess) {                                         \
            std::fprintf(stderr, "solver: %s:%d %s: cutlass status %d\n", __FILE__,    \
                         __LINE__, #call, int(s_));                                    \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

namespace {

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

constexpr int kBatchUnits = TPOW_BATCH_UNITS;

#if TPOW_S8U8
using HidActElem = uint8_t;
#else
using HidActElem = int8_t;
#endif

// ── Custom CUTLASS Sm90 EVT Requantization Functor ───────────────────────────
// Bias input stores pre-multiplied b_mul = ((b - 128*row_sum) * Q_MUL) [^ 0x80000000u]
// so each output element compiles to a single IMAD(acc, Q_MUL, b_mul).
template <typename T>
struct TpowRequantOp;

template <int N>
struct TpowRequantOp<cutlass::Array<int32_t, N>> {
    CUTLASS_HOST_DEVICE
    cutlass::Array<int8_t, N> operator()(cutlass::Array<int32_t, N> const& acc,
                                         cutlass::Array<int32_t, N> const& bias_mul) const {
        cutlass::Array<int8_t, N> out;
#if defined(__CUDA_ARCH__) && TPOW_PRMT_PACK
        if constexpr ((N % 4) == 0) {
            CUTLASS_PRAGMA_UNROLL
            for (int i = 0; i < N; i += 4) {
                uint32_t v0 = static_cast<uint32_t>(acc[i + 0]) * tpow::Q_MUL +
                              static_cast<uint32_t>(bias_mul[i + 0]);
                uint32_t v1 = static_cast<uint32_t>(acc[i + 1]) * tpow::Q_MUL +
                              static_cast<uint32_t>(bias_mul[i + 1]);
                uint32_t v2 = static_cast<uint32_t>(acc[i + 2]) * tpow::Q_MUL +
                              static_cast<uint32_t>(bias_mul[i + 2]);
                uint32_t v3 = static_cast<uint32_t>(acc[i + 3]) * tpow::Q_MUL +
                              static_cast<uint32_t>(bias_mul[i + 3]);
                uint32_t p01 = __byte_perm(v0, v1, 0x0073u);
                uint32_t p23 = __byte_perm(v2, v3, 0x0073u);
                uint32_t pk = __byte_perm(p01, p23, 0x5410u);
                std::memcpy(out.data() + i, &pk, 4);
            }
            return out;
        } else {
            CUTLASS_PRAGMA_UNROLL
            for (int i = 0; i < N; ++i) {
                uint32_t v = static_cast<uint32_t>(acc[i]) * tpow::Q_MUL +
                             static_cast<uint32_t>(bias_mul[i]);
                out[i] = static_cast<int8_t>(static_cast<uint8_t>(v >> 24));
            }
            return out;
        }
#else
        CUTLASS_PRAGMA_UNROLL
        for (int i = 0; i < N; ++i) {
            uint32_t v = static_cast<uint32_t>(acc[i]) * tpow::Q_MUL +
                         static_cast<uint32_t>(bias_mul[i]);
            out[i] = static_cast<int8_t>(static_cast<uint8_t>(v >> 24));
        }
        return out;
#endif
    }
};

// ── 1. HiddenGemm ────────────────────────────────────────────────────────────
#if TPOW_HID_ARCH == 7
using HidTileShape = cute::Shape<cute::_128, cute::_256, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedCooperative;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecializedCooperative;
using HidEpiTile = cute::Shape<cute::_128, cute::_128>;
constexpr int kHidTileM = 128;
constexpr int kHidTileN = 256;
#elif TPOW_HID_ARCH == 6
using HidTileShape = cute::Shape<cute::_128, cute::_256, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedCooperative;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecializedCooperative;
using HidEpiTile = cute::Shape<cute::_128, cute::_64>;
constexpr int kHidTileM = 128;
constexpr int kHidTileN = 256;
#elif TPOW_HID_ARCH == 4
using HidTileShape = cute::Shape<cute::_64, cute::_256, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedPingpong;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecialized;
using HidEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kHidTileM = 64;
constexpr int kHidTileN = 256;
#elif TPOW_HID_ARCH == 3
using HidTileShape = cute::Shape<cute::_256, cute::_128, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedCooperative;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecializedCooperative;
using HidEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kHidTileM = 256;
constexpr int kHidTileN = 128;
#elif TPOW_HID_ARCH == 2
using HidTileShape = cute::Shape<cute::_128, cute::_256, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedCooperative;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecializedCooperative;
using HidEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kHidTileM = 128;
constexpr int kHidTileN = 256;
#elif TPOW_HID_ARCH == 1
using HidTileShape = cute::Shape<cute::_128, cute::_128, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedPingpong;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecialized;
using HidEpiTile = cute::Shape<cute::_64, cute::_128>;
constexpr int kHidTileM = 128;
constexpr int kHidTileN = 128;
#else
using HidTileShape = cute::Shape<cute::_128, cute::_128, cute::_128>;
using HidKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedPingpong;
using HidEpiSchedule = cutlass::epilogue::TmaWarpSpecialized;
using HidEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kHidTileM = 128;
constexpr int kHidTileN = 128;
#endif

using HidClusterShape = cute::Shape<cute::Int<TPOW_HID_CLUSTER_M>,
                                    cute::Int<TPOW_HID_CLUSTER_N>,
                                    cute::_1>;
[[maybe_unused]] constexpr int kHidClusterM = TPOW_HID_CLUSTER_M;
constexpr int kHidClusterN = TPOW_HID_CLUSTER_N;

#if TPOW_NON_TRANSPOSED
using HidElemA = HidActElem;
using HidElemB = int8_t;
using HidLayoutD = cutlass::layout::RowMajor;
using HidBiasBroadcast = cutlass::epilogue::fusion::Sm90RowBroadcast<
    0, HidTileShape, int32_t, int32_t, cute::Stride<cute::_0, cute::_1, cute::_0>>;
#else
using HidElemA = int8_t;
using HidElemB = HidActElem;
using HidLayoutD = cutlass::layout::ColumnMajor;
using HidBiasBroadcast = cutlass::epilogue::fusion::Sm90ColBroadcast<
    0, HidTileShape, int32_t, int32_t, cute::Stride<cute::_1, cute::_0, cute::_0>>;
#endif

using HidEVT = cutlass::epilogue::fusion::Sm90EVT<
    cutlass::epilogue::fusion::Sm90Compute<
        TpowRequantOp, int8_t, int32_t, cutlass::FloatRoundStyle::round_to_nearest>,
    cutlass::epilogue::fusion::Sm90AccFetch,
    HidBiasBroadcast>;

using HidCollectiveEpilogueBase = typename cutlass::epilogue::collective::CollectiveBuilder<
    cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
    HidTileShape, HidClusterShape,
    HidEpiTile,
    int32_t, int32_t,
    void, HidLayoutD, 16,
    int8_t, HidLayoutD, 16,
    HidEpiSchedule,
    HidEVT
>::CollectiveOp;

#if TPOW_TMA_CACHE_HINTS == 1 || TPOW_TMA_CACHE_HINTS == 2 || TPOW_TMA_CACHE_HINTS == 6
using HidCollectiveEpilogue =
    tpow_hopper::WithTmaStoreHint<HidCollectiveEpilogueBase, tpow_hopper::kEvictFirst>;
#else
using HidCollectiveEpilogue = HidCollectiveEpilogueBase;
#endif

using HidCollectiveMainloopBase = typename cutlass::gemm::collective::CollectiveBuilder<
    cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
    HidElemA, cutlass::layout::RowMajor, 16,
    HidElemB, cutlass::layout::ColumnMajor, 16,
    int32_t,
    HidTileShape, HidClusterShape,
    cutlass::gemm::collective::StageCountAutoCarveout<
        static_cast<int>(sizeof(typename HidCollectiveEpilogue::SharedStorage))>,
    HidKernelSchedule
>::CollectiveOp;

#if TPOW_NON_TRANSPOSED
// A = X (rows x 4096, streaming), B = W^T (4096 x 4096, L2-pinned)
#if TPOW_TMA_CACHE_HINTS == 2 || TPOW_TMA_CACHE_HINTS == 5
using HidCollectiveMainloop = tpow_hopper::TpowCachedMainloop<
    HidCollectiveMainloopBase,
    cute::TMA::CacheHintSm90::EVICT_FIRST,
    cute::TMA::CacheHintSm90::EVICT_LAST>;
#elif TPOW_TMA_CACHE_HINTS == 1
using HidCollectiveMainloop = tpow_hopper::TpowCachedMainloop<
    HidCollectiveMainloopBase,
    cute::TMA::CacheHintSm90::EVICT_NORMAL,
    cute::TMA::CacheHintSm90::EVICT_LAST>;
#else
using HidCollectiveMainloop = HidCollectiveMainloopBase;
#endif
#else
// A = W (4096 x 4096, L2-pinned), B = X^T (4096 x rows, streaming)
#if TPOW_TMA_CACHE_HINTS == 2 || TPOW_TMA_CACHE_HINTS == 5
using HidCollectiveMainloop = tpow_hopper::TpowCachedMainloop<
    HidCollectiveMainloopBase,
    cute::TMA::CacheHintSm90::EVICT_LAST,
    cute::TMA::CacheHintSm90::EVICT_FIRST>;
#elif TPOW_TMA_CACHE_HINTS == 1
using HidCollectiveMainloop = tpow_hopper::TpowCachedMainloop<
    HidCollectiveMainloopBase,
    cute::TMA::CacheHintSm90::EVICT_LAST,
    cute::TMA::CacheHintSm90::EVICT_NORMAL>;
#else
using HidCollectiveMainloop = HidCollectiveMainloopBase;
#endif
#endif

using HidGemmKernel = cutlass::gemm::kernel::GemmUniversal<
    cute::Shape<int, int, int, int>,
    HidCollectiveMainloop,
    HidCollectiveEpilogue,
    cutlass::gemm::PersistentScheduler>;

using HiddenGemm = cutlass::gemm::device::GemmUniversalAdapter<HidGemmKernel>;

// ── 2. Transposed EmbedGemm (W0 * X0^T -> X1^T, exact K=64) ──────────────────
#if TPOW_EMB_COOP == 3
using EmbTileShape = cute::Shape<cute::_128, cute::_256, cute::_64>;
using EmbClusterShape = cute::Shape<cute::_1, cute::_1, cute::_1>;
using EmbKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedCooperative;
using EmbEpiSchedule = cutlass::epilogue::TmaWarpSpecializedCooperative;
using EmbEpiTile = cute::Shape<cute::_128, cute::_128>;
constexpr int kEmbMinN = 256;
constexpr int kEmbMinM = 128;
#elif TPOW_EMB_COOP == 4
using EmbTileShape = cute::Shape<cute::_128, cute::_128, cute::_64>;
using EmbClusterShape = cute::Shape<cute::_1, cute::_1, cute::_1>;
using EmbKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedPingpong;
using EmbEpiSchedule = cutlass::epilogue::TmaWarpSpecialized;
using EmbEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kEmbMinN = 128;
constexpr int kEmbMinM = 128;
#elif TPOW_EMB_COOP == 1
using EmbTileShape = cute::Shape<cute::_128, cute::_256, cute::_64>;
using EmbClusterShape = cute::Shape<cute::_1, cute::_2, cute::_1>;
using EmbKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedCooperative;
using EmbEpiSchedule = cutlass::epilogue::TmaWarpSpecializedCooperative;
using EmbEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kEmbMinN = 512;
constexpr int kEmbMinM = 128;
#else
using EmbTileShape = cute::Shape<cute::_128, cute::_128, cute::_64>;
using EmbClusterShape = cute::Shape<cute::_1, cute::_2, cute::_1>;
using EmbKernelSchedule = cutlass::gemm::KernelTmaWarpSpecializedPingpong;
using EmbEpiSchedule = cutlass::epilogue::TmaWarpSpecialized;
using EmbEpiTile = cutlass::epilogue::collective::EpilogueTileAuto;
constexpr int kEmbMinN = 256;
constexpr int kEmbMinM = 128;
#endif

using EmbBiasBroadcast = cutlass::epilogue::fusion::Sm90ColBroadcast<
    0, EmbTileShape, int32_t, int32_t, cute::Stride<cute::_1, cute::_0, cute::_0>>;

using EmbEVT = cutlass::epilogue::fusion::Sm90EVT<
    cutlass::epilogue::fusion::Sm90Compute<
        TpowRequantOp, int8_t, int32_t, cutlass::FloatRoundStyle::round_to_nearest>,
    cutlass::epilogue::fusion::Sm90AccFetch,
    EmbBiasBroadcast>;

using EmbCollectiveEpilogueBase = typename cutlass::epilogue::collective::CollectiveBuilder<
    cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
    EmbTileShape, EmbClusterShape,
    EmbEpiTile,
    int32_t, int32_t,
    void, cutlass::layout::ColumnMajor, 16,
    int8_t, cutlass::layout::ColumnMajor, 16,
    EmbEpiSchedule,
    EmbEVT
>::CollectiveOp;

#if TPOW_TMA_CACHE_HINTS == 1 || TPOW_TMA_CACHE_HINTS == 2 || TPOW_TMA_CACHE_HINTS == 6
using EmbCollectiveEpilogue =
    tpow_hopper::WithTmaStoreHint<EmbCollectiveEpilogueBase, tpow_hopper::kEvictFirst>;
#else
using EmbCollectiveEpilogue = EmbCollectiveEpilogueBase;
#endif

using EmbCollectiveMainloopBase = typename cutlass::gemm::collective::CollectiveBuilder<
    cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
    int8_t, cutlass::layout::RowMajor, 16,
    int8_t, cutlass::layout::ColumnMajor, 16,
    int32_t,
    EmbTileShape, EmbClusterShape,
    cutlass::gemm::collective::StageCountAutoCarveout<
        static_cast<int>(sizeof(typename EmbCollectiveEpilogue::SharedStorage))>,
    EmbKernelSchedule
>::CollectiveOp;

#if TPOW_TMA_CACHE_HINTS == 1 || TPOW_TMA_CACHE_HINTS == 2 || TPOW_TMA_CACHE_HINTS == 5
using EmbCollectiveMainloop = tpow_hopper::TpowCachedMainloop<
    EmbCollectiveMainloopBase,
    cute::TMA::CacheHintSm90::EVICT_LAST,
    cute::TMA::CacheHintSm90::EVICT_LAST>;
#else
using EmbCollectiveMainloop = EmbCollectiveMainloopBase;
#endif

using EmbGemmKernel = cutlass::gemm::kernel::GemmUniversal<
    cute::Shape<int, int, int, int>,
    EmbCollectiveMainloop,
    EmbCollectiveEpilogue,
    cutlass::gemm::PersistentScheduler>;

using EmbedGemm = cutlass::gemm::device::GemmUniversalAdapter<EmbGemmKernel>;

// ── 3. Standalone Tensor Core HeadGemm (X5 * W5^T -> y_head, RowMajor) ───────
using HeadTileShape = cute::Shape<cute::_128, cute::_32, cute::_128>;
using HeadClusterShape = cute::Shape<cute::_1, cute::_1, cute::_1>;

using HeadBiasBroadcast = cutlass::epilogue::fusion::Sm90RowBroadcast<
    0, HeadTileShape, int32_t, int32_t, cute::Stride<cute::_0, cute::_1, cute::_0>>;

using HeadEVT = cutlass::epilogue::fusion::Sm90EVT<
    cutlass::epilogue::fusion::Sm90Compute<
        TpowRequantOp, int8_t, int32_t, cutlass::FloatRoundStyle::round_to_nearest>,
    cutlass::epilogue::fusion::Sm90AccFetch,
    HeadBiasBroadcast>;

using HeadCollectiveEpilogueBase = typename cutlass::epilogue::collective::CollectiveBuilder<
    cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
    HeadTileShape, HeadClusterShape,
    cutlass::epilogue::collective::EpilogueTileAuto,
    int32_t, int32_t,
    void, cutlass::layout::RowMajor, 16,
    int8_t, cutlass::layout::RowMajor, 16,
    cutlass::epilogue::TmaWarpSpecializedCooperative,
    HeadEVT
>::CollectiveOp;

#if TPOW_TMA_CACHE_HINTS > 0
using HeadCollectiveEpilogue =
    tpow_hopper::WithTmaStoreHint<HeadCollectiveEpilogueBase, tpow_hopper::kEvictLast>;
#else
using HeadCollectiveEpilogue = HeadCollectiveEpilogueBase;
#endif

using HeadCollectiveMainloopBase = typename cutlass::gemm::collective::CollectiveBuilder<
    cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
    HidActElem, cutlass::layout::RowMajor, 16,     // A = X5 (M=rows, K=4096)
    int8_t, cutlass::layout::ColumnMajor, 16,      // B = W5^T (K=4096, N=32)
    int32_t,
    HeadTileShape, HeadClusterShape,
    cutlass::gemm::collective::StageCountAutoCarveout<
        static_cast<int>(sizeof(typename HeadCollectiveEpilogue::SharedStorage))>,
    cutlass::gemm::KernelTmaWarpSpecializedCooperative
>::CollectiveOp;

#if TPOW_TMA_CACHE_HINTS == 1 || TPOW_TMA_CACHE_HINTS == 2 || TPOW_TMA_CACHE_HINTS == 5
using HeadCollectiveMainloop = tpow_hopper::TpowCachedMainloop<
    HeadCollectiveMainloopBase,
    cute::TMA::CacheHintSm90::EVICT_FIRST,
    cute::TMA::CacheHintSm90::EVICT_LAST>;
#else
using HeadCollectiveMainloop = HeadCollectiveMainloopBase;
#endif

using HeadGemmKernel = cutlass::gemm::kernel::GemmUniversal<
    cute::Shape<int, int, int, int>,
    HeadCollectiveMainloop,
    HeadCollectiveEpilogue,
    cutlass::gemm::PersistentScheduler>;

using HeadGemm = cutlass::gemm::device::GemmUniversalAdapter<HeadGemmKernel>;

struct BatchState {
    PrgMidstate x_mid;
    DigestMidstate dig_mid;
    uint64_t next_unit;
    uint64_t next_x0_unit;
    uint64_t next_dig_unit;
};

// ── Custom CUDA Kernels ──────────────────────────────────────────────────────

__global__ void prg_fill_mid_kernel(PrgMidstate mid, uint64_t first_block, uint64_t n_bytes,
                                    uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32ull;
    if (off >= n_bytes) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, first_block + blk, w);
    if (off + 32ull <= n_bytes && (reinterpret_cast<uintptr_t>(out + off) & 15u) == 0u) {
        uint4 v0, v1;
        v0.x = tpow::bswap32(w[0]); v0.y = tpow::bswap32(w[1]);
        v0.z = tpow::bswap32(w[2]); v0.w = tpow::bswap32(w[3]);
        v1.x = tpow::bswap32(w[4]); v1.y = tpow::bswap32(w[5]);
        v1.z = tpow::bswap32(w[6]); v1.w = tpow::bswap32(w[7]);
        reinterpret_cast<uint4*>(out + off)[0] = v0;
        reinterpret_cast<uint4*>(out + off)[1] = v1;
    } else {
        for (int j = 0; j < 32 && off + uint64_t(j) < n_bytes; ++j) {
            out[off + j] = uint8_t(w[j >> 2] >> (24 - 8 * (j & 3)));
        }
    }
}

__global__ void prg_fill_bias_kernel(PrgMidstate mid, uint32_t n_u32, bool premul,
                                     uint32_t xor_mask, uint32_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t base = blk * 8ull;
    if (base >= uint64_t(n_u32)) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, blk, w);
    const uint32_t mul = premul ? tpow::Q_MUL : 1u;
#pragma unroll
    for (int j = 0; j < 8; ++j) {
        if (base + uint64_t(j) < uint64_t(n_u32)) {
            out[base + j] = (tpow::bswap32(w[j]) * mul) ^ xor_mask;
        }
    }
}

#if TPOW_S8U8
// Fused PRG weight generation + in-register __dp4a row-sum bias folding for W_l (in_dim == 4096).
// Pre-condition: b[j] holds raw uint32 bias (un-premultiplied).
__global__ void prg_w4096_and_fold_bias_kernel(PrgMidstate mid_w,
                                               int8_t* __restrict__ w,
                                               uint32_t* __restrict__ b,
                                               uint32_t xor_out_mask) {
    const uint32_t j = blockIdx.x;
    const uint32_t tid = threadIdx.x;
    const uint64_t blk = uint64_t(j) * 128ull + tid;

    uint32_t rw[8];
    tpow::prg_block_mid(mid_w, blk, rw);

    uint4 v0, v1;
    v0.x = tpow::bswap32(rw[0]); v0.y = tpow::bswap32(rw[1]);
    v0.z = tpow::bswap32(rw[2]); v0.w = tpow::bswap32(rw[3]);
    v1.x = tpow::bswap32(rw[4]); v1.y = tpow::bswap32(rw[5]);
    v1.z = tpow::bswap32(rw[6]); v1.w = tpow::bswap32(rw[7]);

    uint4* out4 = reinterpret_cast<uint4*>(w + size_t(j) * 4096ull + size_t(tid) * 32ull);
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

// Generic fallback bias folder for non-4096 in_dim (still divisible by 16).
__global__ void fold_bias_s8u8_kernel(const int8_t* __restrict__ w,
                                      uint32_t* __restrict__ b,
                                      int out_dim, int in_dim,
                                      uint32_t xor_out_mask) {
    int warp_id = int((blockIdx.x * blockDim.x + threadIdx.x) >> 5);
    int lane = int(threadIdx.x & 31u);
    if (warp_id >= out_dim) return;

    const int4* w_row4 = reinterpret_cast<const int4*>(w + size_t(warp_id) * size_t(in_dim));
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
        b[warp_id] = b_adj ^ xor_out_mask;
    }
}
#endif

__global__ void digest_v1_kernel(const int8_t* __restrict__ y, DigestMidstate dig_mid,
                                 uint64_t first_unit, uint32_t n_units,
                                 uint8_t* __restrict__ dig_out) {
    uint32_t u = blockIdx.x * blockDim.x + threadIdx.x;
    if (u >= n_units) return;
    uint8_t d16[16];
    tpow::unit_digest_512_mid(dig_mid, first_unit + uint64_t(u),
                              reinterpret_cast<const uint8_t*>(y + size_t(u) * 512u), d16);
    uint4 out4;
    std::memcpy(&out4, d16, 16);
    reinterpret_cast<uint4*>(dig_out)[u] = out4;
}

#if TPOW_USE_GRAPH
__global__ void prg_x0_graph_kernel(const BatchState* __restrict__ bs, uint64_t blocks_per_unit,
                                    uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32ull;
    if (off >= n_bytes) return;
    uint64_t first_block = bs->next_unit * blocks_per_unit;
    uint32_t w[8];
    tpow::prg_block_mid(bs->x_mid, first_block + blk, w);
    uint4 v0, v1;
    v0.x = tpow::bswap32(w[0]); v0.y = tpow::bswap32(w[1]);
    v0.z = tpow::bswap32(w[2]); v0.w = tpow::bswap32(w[3]);
    v1.x = tpow::bswap32(w[4]); v1.y = tpow::bswap32(w[5]);
    v1.z = tpow::bswap32(w[6]); v1.w = tpow::bswap32(w[7]);
    reinterpret_cast<uint4*>(out + off)[0] = v0;
    reinterpret_cast<uint4*>(out + off)[1] = v1;
}

__global__ void digest_v1_graph_kernel(const int8_t* __restrict__ y,
                                       const BatchState* __restrict__ bs,
                                       uint32_t n_units,
                                       uint8_t* __restrict__ dig_out) {
    uint32_t u = blockIdx.x * blockDim.x + threadIdx.x;
    if (u >= n_units) return;
    uint8_t d16[16];
    tpow::unit_digest_512_mid(bs->dig_mid, bs->next_unit + uint64_t(u),
                              reinterpret_cast<const uint8_t*>(y + size_t(u) * 512u), d16);
    uint4 out4;
    std::memcpy(&out4, d16, 16);
    reinterpret_cast<uint4*>(dig_out)[u] = out4;
}

__global__ void bump_batch_unit_kernel(BatchState* bs, uint64_t delta_units) {
    if (threadIdx.x == 0 && blockIdx.x == 0) {
        bs->next_unit += delta_units;
    }
}

#if TPOW_PIPE_MODE > 0
__global__ void prg_x0_aux_kernel(const BatchState* __restrict__ bs, uint64_t blocks_per_unit,
                                  uint64_t n_blocks, uint8_t* __restrict__ out) {
    const uint64_t first_block = bs->next_x0_unit * blocks_per_unit;
    const PrgMidstate mid = bs->x_mid;
    const uint64_t stride = uint64_t(gridDim.x) * uint64_t(blockDim.x);
    for (uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
         blk < n_blocks; blk += stride) {
        uint64_t off = blk * 32ull;
        uint32_t w[8];
        tpow::prg_block_mid(mid, first_block + blk, w);
        uint4 v0, v1;
        v0.x = tpow::bswap32(w[0]); v0.y = tpow::bswap32(w[1]);
        v0.z = tpow::bswap32(w[2]); v0.w = tpow::bswap32(w[3]);
        v1.x = tpow::bswap32(w[4]); v1.y = tpow::bswap32(w[5]);
        v1.z = tpow::bswap32(w[6]); v1.w = tpow::bswap32(w[7]);
        reinterpret_cast<uint4*>(out + off)[0] = v0;
        reinterpret_cast<uint4*>(out + off)[1] = v1;
    }
}

__global__ void digest_v1_aux_kernel(const int8_t* __restrict__ y,
                                     const BatchState* __restrict__ bs,
                                     uint32_t n_units,
                                     uint8_t* __restrict__ dig_out) {
    const uint64_t base_unit = bs->next_dig_unit;
    const DigestMidstate dmid = bs->dig_mid;
    const uint32_t stride = gridDim.x * blockDim.x;
    for (uint32_t u = blockIdx.x * blockDim.x + threadIdx.x; u < n_units; u += stride) {
        uint8_t d16[16];
        tpow::unit_digest_512_mid(dmid, base_unit + uint64_t(u),
                                  reinterpret_cast<const uint8_t*>(y + size_t(u) * 512u), d16);
        uint4 out4;
        std::memcpy(&out4, d16, 16);
        reinterpret_cast<uint4*>(dig_out)[u] = out4;
    }
}

__global__ void bump_x0_unit_kernel(BatchState* bs, uint64_t delta_units) {
    if (threadIdx.x == 0 && blockIdx.x == 0) {
        bs->next_x0_unit += delta_units;
    }
}

__global__ void bump_dig_unit_kernel(BatchState* bs, uint64_t delta_units) {
    if (threadIdx.x == 0 && blockIdx.x == 0) {
        bs->next_dig_unit += delta_units;
    }
}
#endif
#endif

// Generic fallback kernels (only for non-v1 test shapes, e.g., tpow-tiny).
__global__ void generic_matvec_q_kernel(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                        const uint32_t* __restrict__ b, int8_t* __restrict__ y,
                                        int rows, int out, int in) {
    int idx = int(blockIdx.x * blockDim.x + threadIdx.x);
    if (idx >= rows * out) return;
    int r = idx / out;
    int j = idx % out;
    const int32_t* xp = reinterpret_cast<const int32_t*>(x + size_t(r) * in);
    const int32_t* wp = reinterpret_cast<const int32_t*>(w + size_t(j) * in);
    int32_t acc = 0;
    for (int k = 0; k < in / 4; ++k) {
        acc = __dp4a(xp[k], wp[k], acc);
    }
    y[idx] = tpow::q(acc, b[j]);
}

struct SeedBytes { uint8_t b[32]; };

__global__ void generic_digest_kernel(SeedBytes seed, uint64_t first_unit, uint32_t n_units,
                                      const int8_t* __restrict__ y, uint32_t unit_bytes,
                                      uint8_t* __restrict__ out) {
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n_units) return;
    tpow::unit_digest(seed.b, first_unit + i, y + uint64_t(i) * unit_bytes, unit_bytes,
                      out + 16ull * i);
}

// ── Solver State ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
    HiddenGemm hid_gemm;
};

struct State {
    tpow_params_t p{};
    int rows = 0;
    bool embed_use_tc = false;
    bool hidden_use_tc = false;
    bool head_use_tc = false;
    bool s8u8_active = false;
    bool pdl_enabled = (TPOW_USE_PDL != 0);
    bool graph_ready = false;
    bool pipe_ready = false;
    cudaStream_t stream = nullptr;
    cudaStream_t stream_aux = nullptr;
    void* workspace = nullptr;
    size_t workspace_bytes = 0;
    void* workspace_aux = nullptr;
    size_t workspace_aux_bytes = 0;
    std::vector<LayerDev> layers;
    EmbedGemm emb_gemm;
    HeadGemm head_gemm;
#if TPOW_PIPE_MODE > 0
    EmbedGemm emb_gemm_pipe[2];
    HiddenGemm hid4_gemm_pipe[2];
    HeadGemm head_gemm_pipe[2];
    HeadGemm head_gemm_full[2];
    int8_t* x0_pipe[2] = {nullptr, nullptr};
    int8_t* x5_pipe[2] = {nullptr, nullptr};
    int8_t* y_head_pipe[2] = {nullptr, nullptr};
    uint8_t* dig_pipe[2] = {nullptr, nullptr};
    cudaEvent_t ev_fork = nullptr;
    cudaEvent_t ev_aux_done = nullptr;
    cudaGraphExec_t pipe_graph[2] = {nullptr, nullptr};
    cutlass::KernelHardwareInfo pipe_emb_hw{};
    cutlass::KernelHardwareInfo pipe_head_hw{};
#endif
    int8_t* x0 = nullptr;
    int8_t* act_buf = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    int8_t* y_head = nullptr;
    uint8_t* dig = nullptr;
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
    BatchState* d_bstate = nullptr;
    BatchState* h_bstate = nullptr;
    cudaGraphExec_t batch_graph[2] = {nullptr, nullptr};
    cutlass::KernelHardwareInfo hid_hw{};
    cutlass::KernelHardwareInfo emb_hw{};
    cutlass::KernelHardwareInfo head_hw{};
} S;

int ensure_workspace(void*& ptr, size_t& cap, size_t needed) {
    if (needed > cap) {
        if (ptr) CK(cudaFree(ptr));
        CK(cudaMalloc(&ptr, needed));
        cap = needed;
    }
    return 0;
}

int init_embed_gemm_handle(EmbedGemm& handle, const cutlass::KernelHardwareInfo& hw,
                           LayerDev& L, const int8_t* ptr_X, int8_t* ptr_D) {
    using StrideA = typename EmbedGemm::GemmKernel::StrideA;
    using StrideB = typename EmbedGemm::GemmKernel::StrideB;
    using StrideD = typename EmbedGemm::GemmKernel::StrideD;
    const int M = L.out;
    const int N = S.rows;
    const int K = L.in;
    StrideA dA = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(M, K, 1));
    StrideB dB = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(N, K, 1));
    StrideD dD = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(M, N, 1));

    typename EmbedGemm::Arguments args{
        cutlass::gemm::GemmUniversalMode::kGemm,
        {M, N, K, 1},
        {L.w, dA, ptr_X, dB},
        {{{},
          {reinterpret_cast<const int32_t*>(L.b), 0, {cute::_1{}, cute::_0{}, cute::_0{}}},
          {}},
         nullptr, dD, ptr_D, dD},
        hw
    };
    using RO = typename EmbGemmKernel::TileScheduler::RasterOrderOptions;
    args.scheduler.max_swizzle_size = 1;
    args.scheduler.raster_order = RO::Heuristic;

    CKC(handle.can_implement(args));
    if (ensure_workspace(S.workspace, S.workspace_bytes, EmbedGemm::get_workspace_size(args))) return -1;
    CKC(handle.initialize(args, S.workspace, S.stream));
    return 0;
}

int init_hidden_gemm_handle(HiddenGemm& handle, LayerDev& L, const int8_t* ptr_X, int8_t* ptr_D) {
    using StrideA = typename HiddenGemm::GemmKernel::StrideA;
    using StrideB = typename HiddenGemm::GemmKernel::StrideB;
    using StrideD = typename HiddenGemm::GemmKernel::StrideD;
#if TPOW_NON_TRANSPOSED
    const int M = S.rows;
    const int N = L.out;
    const int K = L.in;
    StrideA dA = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(M, K, 1));
    StrideB dB = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(N, K, 1));
    StrideD dD = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(M, N, 1));

    typename HiddenGemm::Arguments args{
        cutlass::gemm::GemmUniversalMode::kGemm,
        {M, N, K, 1},
        {reinterpret_cast<const HidElemA*>(ptr_X), dA, L.w, dB},
        {{{},
          {reinterpret_cast<const int32_t*>(L.b), 0, {cute::_0{}, cute::_1{}, cute::_0{}}},
          {}},
         nullptr, dD, ptr_D, dD},
        S.hid_hw
    };
#else
    const int M = L.out;
    const int N = S.rows;
    const int K = L.in;
    StrideA dA = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(M, K, 1));
    StrideB dB = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(N, K, 1));
    StrideD dD = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(M, N, 1));

    typename HiddenGemm::Arguments args{
        cutlass::gemm::GemmUniversalMode::kGemm,
        {M, N, K, 1},
        {L.w, dA, reinterpret_cast<const HidElemB*>(ptr_X), dB},
        {{{},
          {reinterpret_cast<const int32_t*>(L.b), 0, {cute::_1{}, cute::_0{}, cute::_0{}}},
          {}},
         nullptr, dD, ptr_D, dD},
        S.hid_hw
    };
#endif
    using RO = typename HidGemmKernel::TileScheduler::RasterOrderOptions;
    args.scheduler.max_swizzle_size = TPOW_HID_SWIZZLE;
    args.scheduler.raster_order = TPOW_HID_RASTER_N ? RO::AlongN : RO::Heuristic;

    CKC(handle.can_implement(args));
    if (ensure_workspace(S.workspace, S.workspace_bytes, HiddenGemm::get_workspace_size(args))) return -1;
    CKC(handle.initialize(args, S.workspace, S.stream));
    return 0;
}

int init_head_gemm_handle(HeadGemm& handle, const cutlass::KernelHardwareInfo& hw,
                          LayerDev& L, const int8_t* ptr_X, int8_t* ptr_Y, bool aux_ws) {
    using StrideA = typename HeadGemm::GemmKernel::StrideA;
    using StrideB = typename HeadGemm::GemmKernel::StrideB;
    using StrideD = typename HeadGemm::GemmKernel::StrideD;
    const int M = S.rows;
    const int N = L.out;
    const int K = L.in;
    StrideA dA = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(M, K, 1));
    StrideB dB = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(N, K, 1));
    StrideD dD = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(M, N, 1));

    typename HeadGemm::Arguments args{
        cutlass::gemm::GemmUniversalMode::kGemm,
        {M, N, K, 1},
        {reinterpret_cast<const HidActElem*>(ptr_X), dA, L.w, dB},
        {{{},
          {reinterpret_cast<const int32_t*>(L.b), 0, {cute::_0{}, cute::_1{}, cute::_0{}}},
          {}},
         nullptr, dD, ptr_Y, dD},
        hw
    };
    using RO = typename HeadGemmKernel::TileScheduler::RasterOrderOptions;
    args.scheduler.max_swizzle_size = 1;
    args.scheduler.raster_order = RO::Heuristic;

    CKC(handle.can_implement(args));
    void*& ws = aux_ws ? S.workspace_aux : S.workspace;
    size_t& ws_cap = aux_ws ? S.workspace_aux_bytes : S.workspace_bytes;
    if (ensure_workspace(ws, ws_cap, HeadGemm::get_workspace_size(args))) return -1;
    CKC(handle.initialize(args, ws, S.stream));
    return 0;
}

int prg_fill_mid(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
                 uint64_t n_bytes, void* out) {
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    uint64_t blocks = (n_bytes + 31ull) / 32ull;
    unsigned grid = unsigned((blocks + 255ull) / 256ull);
    prg_fill_mid_kernel<<<grid, 256, 0, S.stream>>>(
        mid, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int prg_fill_bias(const SeedWords& sw, uint32_t stream_id, uint32_t n_u32,
                  bool premul, uint32_t xor_mask, uint32_t* out) {
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    uint64_t blocks = (uint64_t(n_u32) + 7ull) / 8ull;
    unsigned grid = unsigned((blocks + 255ull) / 256ull);
    prg_fill_bias_kernel<<<grid, 256, 0, S.stream>>>(mid, n_u32, premul, xor_mask, out);
    CK(cudaGetLastError());
    return 0;
}

int prepare_weights_and_biases(const SeedWords& sw) {
    const int nl = int(S.layers.size());
    const int last_hid = int(S.p.hidden_layers);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
#if TPOW_S8U8
        if (S.s8u8_active) {
            if (l == 0) {
                if (prg_fill_mid(sw, tpow::stream_w(0u), 0, uint64_t(L.out) * uint64_t(L.in), L.w))
                    return -1;
                if (prg_fill_bias(sw, tpow::stream_b(0u), uint32_t(L.out), true, 0x80000000u, L.b))
                    return -1;
            } else {
                const uint32_t xor_out = (l <= last_hid) ? 0x80000000u : 0u;
                // Generate raw biases first, then fuse weight PRG + row-sum folding in-place.
                if (prg_fill_bias(sw, tpow::stream_b(uint32_t(l)), uint32_t(L.out), false, 0u, L.b))
                    return -1;
                if (L.in == 4096) {
                    PrgMidstate mid_w = tpow::make_prg_midstate(sw, tpow::stream_w(uint32_t(l)));
                    prg_w4096_and_fold_bias_kernel<<<unsigned(L.out), 128, 0, S.stream>>>(
                        mid_w, L.w, L.b, xor_out);
                    CK(cudaGetLastError());
                } else {
                    if (prg_fill_mid(sw, tpow::stream_w(uint32_t(l)), 0,
                                     uint64_t(L.out) * uint64_t(L.in), L.w))
                        return -1;
                    unsigned grid = unsigned((L.out + 3) / 4);
                    fold_bias_s8u8_kernel<<<grid, 128, 0, S.stream>>>(
                        L.w, L.b, L.out, L.in, xor_out);
                    CK(cudaGetLastError());
                }
            }
            continue;
        }
#endif
        bool premul = (l == 0 && S.embed_use_tc) ||
                      (l >= 1 && l <= last_hid && S.hidden_use_tc) ||
                      (l == last_hid + 1 && S.head_use_tc);
        if (prg_fill_mid(sw, tpow::stream_w(uint32_t(l)), 0, uint64_t(L.out) * uint64_t(L.in), L.w))
            return -1;
        if (prg_fill_bias(sw, tpow::stream_b(uint32_t(l)), uint32_t(L.out), premul, 0u, L.b))
            return -1;
    }
    return 0;
}

int compute_batch_direct(const PrgMidstate& x_mid, const DigestMidstate& dig_mid,
                         const SeedBytes& sb, uint64_t first_unit, uint32_t valid_units) {
    const tpow_params_t& p = S.p;
    const uint64_t blocks_per_unit = uint64_t(p.m) * uint64_t(p.e / 32u);
    const uint64_t x_bytes = uint64_t(valid_units) * uint64_t(p.m) * uint64_t(p.e);

    {
        uint64_t blocks = (x_bytes + 31ull) / 32ull;
        unsigned grid = unsigned((blocks + 255ull) / 256ull);
        prg_fill_mid_kernel<<<grid, 256, 0, S.stream>>>(
            x_mid, first_unit * blocks_per_unit, x_bytes, reinterpret_cast<uint8_t*>(S.x0));
        CK(cudaGetLastError());
    }

    if (S.embed_use_tc) {
        CKC(S.emb_gemm.run(S.stream, nullptr, S.pdl_enabled));
    } else {
        const LayerDev& L0 = S.layers[0];
        int total = int(valid_units * p.m) * L0.out;
        generic_matvec_q_kernel<<<(total + 255) / 256, 256, 0, S.stream>>>(
            S.x0, L0.w, L0.b, S.act[0], int(valid_units * p.m), L0.out, L0.in);
        CK(cudaGetLastError());
    }

    int cur_in = 0;
    const int last_hid = int(p.hidden_layers);
    for (int l = 1; l <= last_hid; ++l) {
        if (S.hidden_use_tc) {
            CKC(S.layers[l].hid_gemm.run(S.stream, nullptr, S.pdl_enabled));
        } else {
            const LayerDev& L = S.layers[l];
            int total = int(valid_units * p.m) * L.out;
            generic_matvec_q_kernel<<<(total + 255) / 256, 256, 0, S.stream>>>(
                S.act[cur_in], L.w, L.b, S.act[cur_in ^ 1], int(valid_units * p.m), L.out, L.in);
            CK(cudaGetLastError());
        }
        cur_in ^= 1;
    }

    const LayerDev& Lhead = S.layers[last_hid + 1];
    const int8_t* x_last = S.act[cur_in];
    if (S.head_use_tc) {
        CKC(S.head_gemm.run(S.stream, nullptr, S.pdl_enabled));
        digest_v1_kernel<<<(valid_units + 31u) / 32u, 32, 0, S.stream>>>(
            S.y_head, dig_mid, first_unit, valid_units, S.dig);
        CK(cudaGetLastError());
    } else {
        int total = int(valid_units * p.m) * Lhead.out;
        generic_matvec_q_kernel<<<(total + 255) / 256, 256, 0, S.stream>>>(
            x_last, Lhead.w, Lhead.b, S.y_head, int(valid_units * p.m), Lhead.out, Lhead.in);
        CK(cudaGetLastError());
        generic_digest_kernel<<<(valid_units + 127u) / 128u, 128, 0, S.stream>>>(
            sb, first_unit, valid_units, S.y_head, p.m * p.h, S.dig);
        CK(cudaGetLastError());
    }
    return 0;
}

#if TPOW_USE_GRAPH
int capture_batch_graphs_impl(bool use_pdl) {
    if (!(S.embed_use_tc && S.hidden_use_tc && S.head_use_tc)) return 0;
    const tpow_params_t& p = S.p;
    const int last_hid = int(p.hidden_layers);
    const uint64_t blocks_per_unit = uint64_t(p.m) * uint64_t(p.e / 32u);
    const uint64_t x_bytes = uint64_t(kBatchUnits) * uint64_t(p.m) * uint64_t(p.e);
    const uint64_t x_blocks = (x_bytes + 31ull) / 32ull;
    const unsigned x_grid = unsigned((x_blocks + 255ull) / 256ull);

    for (int slot = 0; slot < 2; ++slot) {
        cudaGraph_t graph = nullptr;
        cudaError_t cap_err = cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeRelaxed);
        if (cap_err != cudaSuccess) {
            (void)cudaGetLastError();
            return -1;
        }

        prg_x0_graph_kernel<<<x_grid, 256, 0, S.stream>>>(
            S.d_bstate, blocks_per_unit, x_bytes, reinterpret_cast<uint8_t*>(S.x0));
        (void)S.emb_gemm.run(S.stream, nullptr, use_pdl);
        for (int l = 1; l <= last_hid; ++l) {
            (void)S.layers[l].hid_gemm.run(S.stream, nullptr, use_pdl);
        }
        (void)S.head_gemm.run(S.stream, nullptr, use_pdl);
        digest_v1_graph_kernel<<<(unsigned(kBatchUnits) + 31u) / 32u, 32, 0, S.stream>>>(
            S.y_head, S.d_bstate, uint32_t(kBatchUnits), S.dig);
        (void)cudaMemcpyAsync(S.hdig[slot], S.dig, size_t(kBatchUnits) * TPOW_DIGEST_BYTES,
                              cudaMemcpyDeviceToHost, S.stream);
        bump_batch_unit_kernel<<<1, 1, 0, S.stream>>>(S.d_bstate, uint64_t(kBatchUnits));

        cap_err = cudaStreamEndCapture(S.stream, &graph);
        if (cap_err != cudaSuccess || !graph) {
            (void)cudaGetLastError();
            for (int k = 0; k < slot; ++k) {
                if (S.batch_graph[k]) {
                    cudaGraphExecDestroy(S.batch_graph[k]);
                    S.batch_graph[k] = nullptr;
                }
            }
            return -1;
        }
        cap_err = cudaGraphInstantiate(&S.batch_graph[slot], graph, 0);
        cudaGraphDestroy(graph);
        if (cap_err != cudaSuccess) {
            (void)cudaGetLastError();
            for (int k = 0; k <= slot; ++k) {
                if (S.batch_graph[k]) {
                    cudaGraphExecDestroy(S.batch_graph[k]);
                    S.batch_graph[k] = nullptr;
                }
            }
            return -1;
        }
    }
    S.graph_ready = true;
    return 0;
}

#if TPOW_PIPE_MODE > 0
int capture_pipe_graphs_impl(bool use_pdl) {
    if (!(S.embed_use_tc && S.hidden_use_tc && S.head_use_tc)) return 0;
    const tpow_params_t& p = S.p;
    const int last_hid = int(p.hidden_layers);
    const uint64_t blocks_per_unit = uint64_t(p.m) * uint64_t(p.e / 32u);
    const uint64_t x_bytes = uint64_t(kBatchUnits) * uint64_t(p.m) * uint64_t(p.e);
    const uint64_t x_blocks = (x_bytes + 31ull) / 32ull;

    for (int slot = 0; slot < 2; ++slot) {
        const int prev = slot ^ 1;
        cudaGraph_t graph = nullptr;
        cudaError_t cap_err = cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeRelaxed);
        if (cap_err != cudaSuccess) {
            (void)cudaGetLastError();
            return -1;
        }

        (void)cudaEventRecord(S.ev_fork, S.stream);
        (void)cudaStreamWaitEvent(S.stream_aux, S.ev_fork, 0);

        (void)S.emb_gemm_pipe[slot].run(S.stream, nullptr, use_pdl);

#if TPOW_PIPE_MODE == 1
        (void)S.head_gemm_pipe[prev].run(S.stream_aux, nullptr, false);
#endif
        digest_v1_aux_kernel<<<TPOW_AUX_BLOCKS, 256, 0, S.stream_aux>>>(
            S.y_head_pipe[prev], S.d_bstate, uint32_t(kBatchUnits), S.dig_pipe[prev]);
        bump_dig_unit_kernel<<<1, 1, 0, S.stream_aux>>>(S.d_bstate, uint64_t(kBatchUnits));
        (void)cudaMemcpyAsync(S.hdig[prev], S.dig_pipe[prev],
                              size_t(kBatchUnits) * TPOW_DIGEST_BYTES,
                              cudaMemcpyDeviceToHost, S.stream_aux);
        prg_x0_aux_kernel<<<TPOW_AUX_BLOCKS, 256, 0, S.stream_aux>>>(
            S.d_bstate, blocks_per_unit, x_blocks, reinterpret_cast<uint8_t*>(S.x0_pipe[prev]));
        bump_x0_unit_kernel<<<1, 1, 0, S.stream_aux>>>(S.d_bstate, uint64_t(kBatchUnits));
        (void)cudaEventRecord(S.ev_aux_done, S.stream_aux);

        for (int l = 1; l < last_hid; ++l) {
            (void)S.layers[l].hid_gemm.run(S.stream, nullptr, use_pdl);
        }
        (void)S.hid4_gemm_pipe[slot].run(S.stream, nullptr, use_pdl);

#if TPOW_PIPE_MODE == 3
        (void)S.head_gemm_full[slot].run(S.stream, nullptr, use_pdl);
#endif

        (void)cudaStreamWaitEvent(S.stream, S.ev_aux_done, 0);

        cap_err = cudaStreamEndCapture(S.stream, &graph);
        if (cap_err != cudaSuccess || !graph) {
            (void)cudaGetLastError();
            for (int k = 0; k < slot; ++k) {
                if (S.pipe_graph[k]) {
                    cudaGraphExecDestroy(S.pipe_graph[k]);
                    S.pipe_graph[k] = nullptr;
                }
            }
            return -1;
        }
        cap_err = cudaGraphInstantiate(&S.pipe_graph[slot], graph, 0);
        cudaGraphDestroy(graph);
        if (cap_err != cudaSuccess) {
            (void)cudaGetLastError();
            for (int k = 0; k <= slot; ++k) {
                if (S.pipe_graph[k]) {
                    cudaGraphExecDestroy(S.pipe_graph[k]);
                    S.pipe_graph[k] = nullptr;
                }
            }
            return -1;
        }
    }
    S.pipe_ready = true;
    return 0;
}
#endif

int capture_batch_graphs() {
    if (capture_batch_graphs_impl(S.pdl_enabled) == 0) {
#if TPOW_PIPE_MODE > 0
        if (capture_pipe_graphs_impl(S.pdl_enabled) != 0 && S.pdl_enabled) {
            S.pdl_enabled = false;
            (void)capture_pipe_graphs_impl(false);
        }
#endif
        return 0;
    }
    if (S.pdl_enabled) {
        S.pdl_enabled = false;
        (void)capture_batch_graphs_impl(false);
#if TPOW_PIPE_MODE > 0
        (void)capture_pipe_graphs_impl(false);
#endif
    }
    return 0;
}
#endif

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e % 32 || p.d % 64 || p.h % 16) return -1;

    cudaError_t flag_err = cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    if (flag_err != cudaSuccess && flag_err != cudaErrorSetOnActiveProcess) {
        std::fprintf(stderr, "solver: cudaSetDeviceFlags failed: %s\n", cudaGetErrorString(flag_err));
        return -1;
    }
    (void)cudaGetLastError();

    CK(cudaSetDevice(0));
#if TPOW_PIPE_MODE > 0
    {
        int prio_lo = 0, prio_hi = 0;
        (void)cudaDeviceGetStreamPriorityRange(&prio_lo, &prio_hi);
        CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, prio_hi));
        CK(cudaStreamCreateWithPriority(&S.stream_aux, cudaStreamNonBlocking, prio_lo));
    }
#else
    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
#endif

    S.rows = kBatchUnits * int(p.m);
#if TPOW_NON_TRANSPOSED
    const int hid_min_m = kHidTileM * kHidClusterM;
    const int hid_min_n = kHidTileN * kHidClusterN;
    bool emb_ok = (p.e >= 64 && (p.e % 64) == 0 && (p.d % kEmbMinM) == 0 && (S.rows % kEmbMinN) == 0);
    bool hid_ok = (p.d >= hid_min_n && (p.d % hid_min_n) == 0 && (S.rows % hid_min_m) == 0);
#else
    const int hid_min_m = kHidTileM * kHidClusterM;
    const int hid_min_n = kHidTileN * kHidClusterN;
    bool emb_ok = (p.e >= 64 && (p.e % 64) == 0 && (p.d % kEmbMinM) == 0 && (S.rows % kEmbMinN) == 0);
    bool hid_ok = (p.d >= hid_min_m && (p.d % hid_min_m) == 0 && (S.rows % hid_min_n) == 0);
#endif
    bool head_ok = (p.h == 32 && p.m == 16 && (p.d % 128) == 0 && (S.rows % 128) == 0);

#if TPOW_S8U8
    // S8.U8 shifts activations across Embed -> Hidden 1..L -> Head, so engage all three together.
    const bool all_tc = emb_ok && hid_ok && head_ok && (p.hidden_layers >= 1);
    S.embed_use_tc = all_tc;
    S.hidden_use_tc = all_tc;
    S.head_use_tc = all_tc;
    S.s8u8_active = all_tc;
#else
    S.embed_use_tc = emb_ok;
    S.hidden_use_tc = hid_ok;
    S.head_use_tc = head_ok;
    S.s8u8_active = false;
#endif

    int hw_sms = cutlass::KernelHardwareInfo::query_device_multiprocessor_count(0);
    int use_sms = (TPOW_SM_COUNT > 0 && TPOW_SM_COUNT < hw_sms) ? TPOW_SM_COUNT : hw_sms;

    S.hid_hw.device_id = 0;
    S.hid_hw.sm_count = use_sms;
    S.hid_hw.max_active_clusters =
        cutlass::KernelHardwareInfo::query_device_max_active_clusters<HidGemmKernel>();

    S.emb_hw.device_id = 0;
    S.emb_hw.sm_count = use_sms;
    S.emb_hw.max_active_clusters =
        cutlass::KernelHardwareInfo::query_device_max_active_clusters<EmbGemmKernel>();

    S.head_hw.device_id = 0;
    S.head_hw.sm_count = use_sms;
    S.head_hw.max_active_clusters =
        cutlass::KernelHardwareInfo::query_device_max_active_clusters<HeadGemmKernel>();

    const int nl = int(p.hidden_layers) + 2;
    S.layers.resize(nl);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = (l == 0) ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = (l == 0) ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * size_t(L.in)));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4u));
    }

    const size_t act_one_bytes = size_t(S.rows) * size_t(p.d);
    CK(cudaMalloc(&S.x0, size_t(S.rows) * size_t(p.e)));
    CK(cudaMalloc(&S.act_buf, act_one_bytes * 2u));
    S.act[0] = S.act_buf;
    S.act[1] = S.act_buf + act_one_bytes;
    CK(cudaMalloc(&S.y_head, size_t(S.rows) * size_t(p.h)));
    CK(cudaMalloc(&S.dig, size_t(kBatchUnits) * TPOW_DIGEST_BYTES));
    CK(cudaMalloc(&S.d_bstate, sizeof(BatchState)));
    CK(cudaMallocHost(&S.h_bstate, sizeof(BatchState)));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * TPOW_DIGEST_BYTES));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventBlockingSync | cudaEventDisableTiming));
    }

    const int last_hid = int(p.hidden_layers);
    if (S.embed_use_tc) {
        if (init_embed_gemm_handle(S.emb_gemm, S.emb_hw, S.layers[0], S.x0, S.act[0])) return -1;
    }
    int cur_in = 0;
    for (int l = 1; l <= last_hid; ++l) {
        if (S.hidden_use_tc) {
            if (init_hidden_gemm_handle(S.layers[l].hid_gemm, S.layers[l], S.act[cur_in], S.act[cur_in ^ 1]))
                return -1;
        }
        cur_in ^= 1;
    }
    if (S.head_use_tc) {
        if (init_head_gemm_handle(S.head_gemm, S.head_hw, S.layers[last_hid + 1], S.act[cur_in], S.y_head, false))
            return -1;
    }

#if TPOW_PIPE_MODE > 0
    if (S.embed_use_tc && S.hidden_use_tc && S.head_use_tc && last_hid >= 1) {
        S.pipe_emb_hw = S.emb_hw;
        S.pipe_head_hw = S.head_hw;
#if TPOW_PIPE_MODE == 1
        S.pipe_head_hw.sm_count = TPOW_AUX_HEAD_SMS;
#endif
        S.x0_pipe[0] = S.x0;
        CK(cudaMalloc(&S.x0_pipe[1], size_t(S.rows) * size_t(p.e)));
        CK(cudaMalloc(&S.x5_pipe[0], act_one_bytes));
        CK(cudaMalloc(&S.x5_pipe[1], act_one_bytes));
        S.y_head_pipe[0] = S.y_head;
        CK(cudaMalloc(&S.y_head_pipe[1], size_t(S.rows) * size_t(p.h)));
        S.dig_pipe[0] = S.dig;
        CK(cudaMalloc(&S.dig_pipe[1], size_t(kBatchUnits) * TPOW_DIGEST_BYTES));
        CK(cudaEventCreateWithFlags(&S.ev_fork, cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.ev_aux_done, cudaEventDisableTiming));

        const int hid_last_in = (last_hid - 1) & 1;
        for (int slot = 0; slot < 2; ++slot) {
            if (init_embed_gemm_handle(S.emb_gemm_pipe[slot], S.pipe_emb_hw,
                                       S.layers[0], S.x0_pipe[slot], S.act[0]))
                return -1;
            if (init_hidden_gemm_handle(S.hid4_gemm_pipe[slot], S.layers[last_hid],
                                        S.act[hid_last_in], S.x5_pipe[slot]))
                return -1;
            if (init_head_gemm_handle(S.head_gemm_pipe[slot], S.pipe_head_hw,
                                      S.layers[last_hid + 1], S.x5_pipe[slot], S.y_head_pipe[slot], true))
                return -1;
            if (init_head_gemm_handle(S.head_gemm_full[slot], S.head_hw,
                                      S.layers[last_hid + 1], S.x5_pipe[slot], S.y_head_pipe[slot], false))
                return -1;
        }
    }
#endif

    // Minimal cool warm-up (1 batch) to load SASS & prime descriptors without heating the heatsink.
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    SeedBytes sb;
    std::memcpy(sb.b, warm, 32);
    if (prepare_weights_and_biases(sw)) return -1;
    PrgMidstate x_mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dig_mid = tpow::make_digest_midstate(sw);
    if (compute_batch_direct(x_mid, dig_mid, sb, 0, uint32_t(kBatchUnits))) return -1;
    CK(cudaStreamSynchronize(S.stream));

#if TPOW_USE_GRAPH
    if (capture_batch_graphs()) return -1;
    if (S.graph_ready) {
        *S.h_bstate = BatchState{x_mid, dig_mid, 0ull, 0ull, 0ull};
        CK(cudaMemcpyAsync(S.d_bstate, S.h_bstate, sizeof(BatchState), cudaMemcpyHostToDevice, S.stream));
#if TPOW_PIPE_MODE > 0
        if (S.pipe_ready) {
            CK(cudaGraphLaunch(S.pipe_graph[0], S.stream));
        } else {
            CK(cudaGraphLaunch(S.batch_graph[0], S.stream));
        }
#else
        CK(cudaGraphLaunch(S.batch_graph[0], S.stream));
#endif
        CK(cudaStreamSynchronize(S.stream));
    }
#endif
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    if (n_units == 0) return 0;

    SeedWords sw = tpow::seed_words(seed);
    SeedBytes sb;
    std::memcpy(sb.b, seed, 32);

    if (prepare_weights_and_biases(sw)) return -1;

    const PrgMidstate x_mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    const DigestMidstate dig_mid = tpow::make_digest_midstate(sw);

    const uint64_t n_batches = (n_units + uint64_t(kBatchUnits) - 1ull) / uint64_t(kBatchUnits);
    const uint64_t full_batches = n_units / uint64_t(kBatchUnits);
    const int last_hid = int(S.p.hidden_layers);

#if TPOW_USE_GRAPH && TPOW_PIPE_MODE > 0
    if (S.pipe_ready && full_batches >= 2ull) {
        const tpow_params_t& p = S.p;
        const uint64_t blocks_per_unit = uint64_t(p.m) * uint64_t(p.e / 32u);
        const uint64_t x_bytes = uint64_t(kBatchUnits) * uint64_t(p.m) * uint64_t(p.e);
        const uint64_t x_blocks = (x_bytes + 31ull) / 32ull;
        const unsigned x_grid = unsigned((x_blocks + 255ull) / 256ull);

        *S.h_bstate = BatchState{x_mid, dig_mid, first_unit,
                                 first_unit + 2ull * uint64_t(kBatchUnits), first_unit};
        CK(cudaMemcpyAsync(S.d_bstate, S.h_bstate, sizeof(BatchState), cudaMemcpyHostToDevice, S.stream));
        prg_fill_mid_kernel<<<x_grid, 256, 0, S.stream>>>(
            x_mid, first_unit * blocks_per_unit, x_bytes, reinterpret_cast<uint8_t*>(S.x0_pipe[0]));
        prg_fill_mid_kernel<<<x_grid, 256, 0, S.stream>>>(
            x_mid, (first_unit + uint64_t(kBatchUnits)) * blocks_per_unit, x_bytes,
            reinterpret_cast<uint8_t*>(S.x0_pipe[1]));
        CK(cudaGetLastError());

        CKC(S.emb_gemm_pipe[0].run(S.stream, nullptr, S.pdl_enabled));
        for (int l = 1; l < last_hid; ++l) {
            CKC(S.layers[l].hid_gemm.run(S.stream, nullptr, S.pdl_enabled));
        }
        CKC(S.hid4_gemm_pipe[0].run(S.stream, nullptr, S.pdl_enabled));
#if TPOW_PIPE_MODE == 3
        CKC(S.head_gemm_full[0].run(S.stream, nullptr, S.pdl_enabled));
#endif

        for (uint64_t b = 1; b < full_batches; ++b) {
            const int slot = int(b & 1ull);
            const int prev = slot ^ 1;
            CK(cudaGraphLaunch(S.pipe_graph[slot], S.stream));
            CK(cudaEventRecord(S.done[slot], S.stream));
            if (b >= 2ull) {
                CK(cudaEventSynchronize(S.done[prev]));
                if (emit(emit_ctx, S.hdig[slot], uint64_t(kBatchUnits)) != 0) return -1;
            }
        }

        const uint64_t last_b = full_batches - 1ull;
        const int last_slot = int(last_b & 1ull);
        const int last_prev = last_slot ^ 1;
        CK(cudaEventSynchronize(S.done[last_slot]));
        if (emit(emit_ctx, S.hdig[last_prev], uint64_t(kBatchUnits)) != 0) return -1;

#if TPOW_PIPE_MODE == 1
        CKC(S.head_gemm_full[last_slot].run(S.stream, nullptr, S.pdl_enabled));
#endif
        digest_v1_kernel<<<(unsigned(kBatchUnits) + 31u) / 32u, 32, 0, S.stream>>>(
            S.y_head_pipe[last_slot], dig_mid, first_unit + last_b * uint64_t(kBatchUnits),
            uint32_t(kBatchUnits), S.dig_pipe[last_slot]);
        CK(cudaGetLastError());
        CK(cudaMemcpyAsync(S.hdig[last_slot], S.dig_pipe[last_slot],
                           size_t(kBatchUnits) * TPOW_DIGEST_BYTES,
                           cudaMemcpyDeviceToHost, S.stream));
        CK(cudaStreamSynchronize(S.stream));
        if (emit(emit_ctx, S.hdig[last_slot], uint64_t(kBatchUnits)) != 0) return -1;

        const uint64_t rem = n_units - full_batches * uint64_t(kBatchUnits);
        if (rem > 0ull) {
            if (compute_batch_direct(x_mid, dig_mid, sb,
                                     first_unit + full_batches * uint64_t(kBatchUnits),
                                     uint32_t(rem)))
                return -1;
            CK(cudaMemcpyAsync(S.hdig[0], S.dig, size_t(rem) * TPOW_DIGEST_BYTES,
                               cudaMemcpyDeviceToHost, S.stream));
            CK(cudaStreamSynchronize(S.stream));
            if (emit(emit_ctx, S.hdig[0], rem) != 0) return -1;
        }
        return 0;
    }
#endif

    if (S.graph_ready && full_batches > 0) {
        *S.h_bstate = BatchState{x_mid, dig_mid, first_unit, first_unit, first_unit};
        CK(cudaMemcpyAsync(S.d_bstate, S.h_bstate, sizeof(BatchState), cudaMemcpyHostToDevice, S.stream));
    }

    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            uint64_t rem = n_units - b * uint64_t(kBatchUnits);
            uint32_t valid = rem > uint64_t(kBatchUnits) ? uint32_t(kBatchUnits) : uint32_t(rem);
            if (S.graph_ready && valid == uint32_t(kBatchUnits)) {
                CK(cudaGraphLaunch(S.batch_graph[b & 1], S.stream));
            } else {
                if (compute_batch_direct(x_mid, dig_mid, sb, first_unit + b * uint64_t(kBatchUnits),
                                         valid))
                    return -1;
                CK(cudaMemcpyAsync(S.hdig[b & 1], S.dig, size_t(valid) * TPOW_DIGEST_BYTES,
                                   cudaMemcpyDeviceToHost, S.stream));
            }
            CK(cudaEventRecord(S.done[b & 1], S.stream));
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t rem = n_units - pb * uint64_t(kBatchUnits);
            uint64_t k = rem > uint64_t(kBatchUnits) ? uint64_t(kBatchUnits) : rem;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}
