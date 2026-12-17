// CUTLASS 3.9.2 Hopper (sm_90a) TMA + wgmma INT8 GEMM with fused TPoW-v1 q(c, b) EVT epilogue.
// Phase 1 Shot 1 optimizations:
//   * FusedGemmRowMajor (128x256x128, AlongN, 128x64 epilogue) on Hidden layers L1..L4 with
//     __byte_perm (PRMT) pair-packing TpowRequantPrmtOp: eliminates 128 epilogue SHF.R.U32.HI
//     instructions per thread and halves shared-memory stores (128 STS.U8 -> 64 STS.U16), cutting
//     epilogue SASS instructions by -25.4% (-842B insns/trial) at 0 spills and 168 registers.
//   * Explicit Hopper TMA L2 cache policies: EVICT_LAST on 16 MiB weight loads (W_l) and
//     EVICT_FIRST on 1 GiB write-only activation stores (X_1..X_5) so activation stores never
//     pollute L2 and thrash W_l / active X_l; L5 Head keeps normal L2 allocate for digest_v1.
//   * Pure exact S8.S8 (IGMMA.64x256x32.S8.S8) with single-IMAD distributive bias b'[j] = b[j]*Q_MUL.
//   * Hopper Programmatic Dependent Launch (CUTLASS_ENABLE_GDC_FOR_SM90) across L0..L5 in CUDA Graph.
#pragma once

#ifndef NDEBUG
#define NDEBUG
#endif
#ifndef CUTLASS_ENABLE_GDC_FOR_SM90
#define CUTLASS_ENABLE_GDC_FOR_SM90
#endif

#include <cuda_runtime.h>
#include <cstdint>
#include <cstdio>

#include "cutlass/cutlass.h"
#include "cutlass/array.h"
#include "cutlass/numeric_types.h"
#include "cutlass/numeric_conversion.h"
#include "cutlass/util/packed_stride.hpp"
#include "cutlass/kernel_hardware_info.hpp"
#include "cutlass/gemm/dispatch_policy.hpp"
#include "cutlass/gemm/collective/collective_builder.hpp"
#include "cutlass/gemm/kernel/gemm_universal.hpp"
#include "cutlass/gemm/kernel/tile_scheduler_params.h"
#include "cutlass/gemm/device/gemm_universal_adapter.h"
#include "cutlass/epilogue/dispatch_policy.hpp"
#include "cutlass/epilogue/collective/collective_builder.hpp"
#include "cutlass/epilogue/fusion/sm90_visitor_tma_warpspecialized.hpp"
#include "cutlass/epilogue/fusion/sm90_visitor_load_tma_warpspecialized.hpp"
#include "cutlass/epilogue/fusion/sm90_visitor_compute_tma_warpspecialized.hpp"
#include "cute/tensor.hpp"

#include "tpow_device.cuh"

// Hopper TMA store CopyOp with hardware L2::cache_hint = EVICT_FIRST (streaming bypass).
namespace cute {

struct SM90_TMA_STORE_3D_EVICT_FIRST {
    CUTE_HOST_DEVICE static void
    copy(void const* desc_ptr,
         void const* smem_ptr,
         int32_t const& crd0, int32_t const& crd1, int32_t const& crd2) {
#if defined(CUTE_ARCH_TMA_SM90_ENABLED)
        uint64_t gmem_int_desc = reinterpret_cast<uint64_t>(desc_ptr);
        uint32_t smem_int_ptr  = cast_smem_ptr_to_uint(smem_ptr);
        constexpr uint64_t cache_hint = static_cast<uint64_t>(TMA::CacheHintSm90::EVICT_FIRST);
        cutlass::arch::synclog_emit_tma_store(__LINE__, gmem_int_desc, smem_int_ptr);
        asm volatile(
            "cp.async.bulk.tensor.3d.global.shared::cta.bulk_group.L2::cache_hint [%0, {%2, %3, %4}], [%1], %5;"
            :
            : "l"(gmem_int_desc), "r"(smem_int_ptr),
              "r"(crd0), "r"(crd1), "r"(crd2), "l"(cache_hint)
            : "memory");
#else
        CUTE_INVALID_CONTROL_PATH("Trying to use tma without CUTE_ARCH_TMA_SM90_ENABLED.");
#endif
    }
};

struct SM90_TMA_STORE_EVICT_FIRST {
    template <class... Args>
    CUTE_HOST_DEVICE static void copy(Args const&... args) {
        if constexpr (sizeof...(Args) == 5) {
            SM90_TMA_STORE_3D_EVICT_FIRST::copy(args...);
        } else {
            SM90_TMA_STORE::copy(args...);
        }
    }
};

template <class NumBitsPerTMA, class AuxParams_>
struct Copy_Traits<SM90_TMA_STORE_EVICT_FIRST, NumBitsPerTMA, AuxParams_>
    : Copy_Traits<SM90_TMA_STORE, NumBitsPerTMA, AuxParams_> {
    using Base = Copy_Traits<SM90_TMA_STORE, NumBitsPerTMA, AuxParams_>;
    using Base::tma_desc_;
    using Base::aux_params_;

    template <class TS, class SLayout, class TD, class DLayout>
    CUTE_HOST_DEVICE friend constexpr void
    copy_unpack(Copy_Traits const& traits,
                Tensor<TS, SLayout> const& src,
                Tensor<TD, DLayout>& dst) {
        static_assert(is_smem<TS>::value, "Expected smem src for SM90_TMA_STORE_EVICT_FIRST");
        void const* const desc_ptr = &(traits.tma_desc_);
        void const* const src_ptr  = cute::raw_pointer_cast(src.data());
        auto dst_coord = dst.data().coord_;
        return detail::explode_tuple(detail::CallCOPY<SM90_TMA_STORE_EVICT_FIRST>{},
                                     make_tuple(desc_ptr, src_ptr), seq<0, 1>{},
                                     dst_coord, tuple_seq<decltype(dst_coord)>{});
    }
};

}  // namespace cute

namespace tpow_cutlass {

// Thin mainloop subclass passing explicit Hopper L2 TMA cache hints for A and B loads.
template <
    class BaseMainloop,
    cute::TMA::CacheHintSm90 HintA,
    cute::TMA::CacheHintSm90 HintB
>
struct CacheHintMainloop : BaseMainloop {
    using Base = BaseMainloop;
    using typename Base::MainloopPipeline;
    using typename Base::PipelineState;
    using typename Base::TensorStorage;
    using typename Base::Params;
    using typename Base::SmemLayoutA;
    using typename Base::SmemLayoutB;

    template <class TensorA, class TensorB, class KTileIterator, class BlockCoord>
    CUTLASS_DEVICE void
    load(Params const& mainloop_params,
         MainloopPipeline pipeline,
         PipelineState smem_pipe_write,
         cute::tuple<TensorA, TensorB> const& load_inputs,
         BlockCoord const& blk_coord,
         KTileIterator k_tile_iter, int k_tile_count,
         int thread_idx,
         uint32_t block_rank_in_cluster,
         TensorStorage& shared_tensors) {
        using namespace cute;
        int lane_predicate = cute::elect_one_sync();
        if (lane_predicate) {
            Tensor sA = make_tensor(make_smem_ptr(shared_tensors.smem_A.data()), SmemLayoutA{});
            Tensor sB = make_tensor(make_smem_ptr(shared_tensors.smem_B.data()), SmemLayoutB{});
            auto [gA_mkl, gB_nkl] = load_inputs;
            auto block_tma_a = mainloop_params.tma_load_a.get_slice(0);
            auto block_tma_b = mainloop_params.tma_load_b.get_slice(0);
            auto [m_coord, n_coord, k_coord, l_coord] = blk_coord;
            Tensor gA = gA_mkl(_, _, m_coord, _, l_coord);
            Tensor gB = gB_nkl(_, _, n_coord, _, l_coord);
            Tensor tAgA = block_tma_a.partition_S(gA);
            Tensor tAsA = block_tma_a.partition_D(sA);
            Tensor tBgB = block_tma_b.partition_S(gB);
            Tensor tBsB = block_tma_b.partition_D(sB);

            CUTLASS_PRAGMA_NO_UNROLL
            for (; k_tile_count > 0; --k_tile_count) {
                pipeline.producer_acquire(smem_pipe_write);
                using BarrierType = typename MainloopPipeline::ProducerBarrierType;
                BarrierType* tma_barrier = pipeline.producer_get_barrier(smem_pipe_write);
                int write_stage = smem_pipe_write.index();
                copy(mainloop_params.tma_load_a.with(*tma_barrier, uint16_t(0), HintA),
                     tAgA(_, _, _, *k_tile_iter), tAsA(_, _, _, write_stage));
                copy(mainloop_params.tma_load_b.with(*tma_barrier, uint16_t(0), HintB),
                     tBgB(_, _, _, *k_tile_iter), tBsB(_, _, _, write_stage));
                ++k_tile_iter;
                ++smem_pipe_write;
            }
        }
    }
};

// Swaps CopyOpS2G on a CollectiveBuilder-constructed SM90 CollectiveEpilogue.
template <class Epilogue, class NewCopyOpS2G>
struct SwapStoreOp;

template <
    class DispatchPolicy, class CtaTileMNK, class EpilogueTile,
    class ElementC, class StrideC, class ElementD, class StrideD,
    class FusionCallbacks, class CopyOpG2S, class SmemLayoutAtomC, class CopyOpS2R,
    class OldCopyOpS2G, class SmemLayoutAtomD, class CopyOpR2S, class CopyAtomC, class Enable,
    class NewCopyOpS2G
>
struct SwapStoreOp<
    cutlass::epilogue::collective::CollectiveEpilogue<
        DispatchPolicy, CtaTileMNK, EpilogueTile,
        ElementC, StrideC, ElementD, StrideD,
        FusionCallbacks, CopyOpG2S, SmemLayoutAtomC, CopyOpS2R,
        OldCopyOpS2G, SmemLayoutAtomD, CopyOpR2S, CopyAtomC, Enable>,
    NewCopyOpS2G> {
    using type = cutlass::epilogue::collective::CollectiveEpilogue<
        DispatchPolicy, CtaTileMNK, EpilogueTile,
        ElementC, StrideC, ElementD, StrideD,
        FusionCallbacks, CopyOpG2S, SmemLayoutAtomC, CopyOpS2R,
        NewCopyOpS2G, SmemLayoutAtomD, CopyOpR2S, CopyAtomC, Enable>;
};

// Scalar-output requantization functor (optimal for ColMajor where M is contiguous -> STS.U8).
// Expects pre-multiplied bias b'[j] = b[j] * Q_MUL mod 2^32.
template <class T>
struct TpowRequantOp;

template <int N>
struct TpowRequantOp<cutlass::Array<int32_t, N>> {
    CUTLASS_HOST_DEVICE
    cutlass::Array<int8_t, N> operator()(
        cutlass::Array<int32_t, N> const& acc,
        cutlass::Array<int32_t, N> const& bias) const {
        cutlass::Array<int8_t, N> out;
        CUTLASS_PRAGMA_UNROLL
        for (int i = 0; i < N; ++i) {
            uint32_t v = static_cast<uint32_t>(acc[i]) * tpow::Q_MUL + static_cast<uint32_t>(bias[i]);
            out[i] = static_cast<int8_t>(static_cast<uint8_t>(v >> 24));
        }
        return out;
    }
};

// PRMT pair-packing requantization functor (optimal for RowMajor where N pairs are contiguous).
// Emits 2x IMAD + 1x PRMT (0x0073) per output pair -> direct STS.U16 with zero SHF/LOP3/LEA!
template <class T>
struct TpowRequantPrmtOp;

template <int N>
struct TpowRequantPrmtOp<cutlass::Array<int32_t, N>> {
    CUTLASS_HOST_DEVICE
    cutlass::Array<int8_t, N> operator()(
        cutlass::Array<int32_t, N> const& acc,
        cutlass::Array<int32_t, N> const& bias) const {
        cutlass::Array<int8_t, N> out;
#if defined(__CUDA_ARCH__)
        if constexpr (N % 2 == 0) {
            uint16_t* out16 = reinterpret_cast<uint16_t*>(out.data());
            CUTLASS_PRAGMA_UNROLL
            for (int i = 0; i < N; i += 2) {
                uint32_t v0 = static_cast<uint32_t>(acc[i + 0]) * tpow::Q_MUL + static_cast<uint32_t>(bias[i + 0]);
                uint32_t v1 = static_cast<uint32_t>(acc[i + 1]) * tpow::Q_MUL + static_cast<uint32_t>(bias[i + 1]);
                out16[i >> 1] = static_cast<uint16_t>(__byte_perm(v0, v1, 0x0073u));
            }
        } else {
            CUTLASS_PRAGMA_UNROLL
            for (int i = 0; i < N; ++i) {
                uint32_t v = static_cast<uint32_t>(acc[i]) * tpow::Q_MUL + static_cast<uint32_t>(bias[i]);
                out[i] = static_cast<int8_t>(static_cast<uint8_t>(v >> 24));
            }
        }
#else
        CUTLASS_PRAGMA_UNROLL
        for (int i = 0; i < N; ++i) {
            uint32_t v = static_cast<uint32_t>(acc[i]) * tpow::Q_MUL + static_cast<uint32_t>(bias[i]);
            out[i] = static_cast<int8_t>(static_cast<uint8_t>(v >> 24));
        }
#endif
        return out;
    }
};

// Column-major D orientation (used for Layer 0 Embed 4096x64):
//   D^T (M=out x N=rows, ColMajor) = W (M=out x K=in, RowMajor) * X^T (K=in x N=rows, ColMajor)
template <
    class TileShape,
    class ClusterShape,
    class MainloopSchedule,
    class EpilogueSchedule,
    class TileScheduler = cutlass::gemm::PersistentScheduler,
    class ElemB = int8_t,
    class EpilogueTileType = cutlass::epilogue::collective::EpilogueTileAuto,
    class StoreCopyOp = cute::SM90_TMA_STORE_EVICT_FIRST,
    cute::TMA::CacheHintSm90 HintA = cute::TMA::CacheHintSm90::EVICT_LAST,
    cute::TMA::CacheHintSm90 HintB = cute::TMA::CacheHintSm90::EVICT_NORMAL
>
struct FusedGemmColMajor {
    using ElementA = int8_t;
    using LayoutA  = cutlass::layout::RowMajor;
    static constexpr int AlignmentA = 16;

    using ElementB = ElemB;
    using LayoutB  = cutlass::layout::ColumnMajor;
    static constexpr int AlignmentB = 16;

    using ElementAccumulator = int32_t;
    using ElementCompute     = int32_t;
    using ElementC           = void;
    using LayoutC            = cutlass::layout::ColumnMajor;
    static constexpr int AlignmentC = 16;

    using ElementD = int8_t;
    using LayoutD  = cutlass::layout::ColumnMajor;
    static constexpr int AlignmentD = 16;

    using BiasBroadcast = cutlass::epilogue::fusion::Sm90ColBroadcast<
        0,
        TileShape,
        int32_t,
        int32_t,
        cute::Stride<cute::_1, cute::_0, cute::_0>
    >;

    using FusionEvt = cutlass::epilogue::fusion::Sm90EVT<
        cutlass::epilogue::fusion::Sm90Compute<
            TpowRequantOp,
            ElementD,
            ElementCompute,
            cutlass::FloatRoundStyle::round_to_nearest
        >,
        cutlass::epilogue::fusion::Sm90AccFetch,
        BiasBroadcast
    >;

    using BaseEpilogue = typename cutlass::epilogue::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        TileShape, ClusterShape,
        EpilogueTileType,
        ElementAccumulator, ElementCompute,
        ElementC, LayoutC, AlignmentC,
        ElementD, LayoutD, AlignmentD,
        EpilogueSchedule,
        FusionEvt
    >::CollectiveOp;

    using CollectiveEpilogue = typename SwapStoreOp<BaseEpilogue, StoreCopyOp>::type;

    using BaseMainloop = typename cutlass::gemm::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        ElementA, LayoutA, AlignmentA,
        ElementB, LayoutB, AlignmentB,
        ElementAccumulator,
        TileShape, ClusterShape,
        cutlass::gemm::collective::StageCountAutoCarveout<
            static_cast<int>(sizeof(typename CollectiveEpilogue::SharedStorage))>,
        MainloopSchedule
    >::CollectiveOp;

    using CollectiveMainloop = CacheHintMainloop<BaseMainloop, HintA, HintB>;

    using GemmKernel = cutlass::gemm::kernel::GemmUniversal<
        cute::Shape<int, int, int, int>,
        CollectiveMainloop,
        CollectiveEpilogue,
        TileScheduler
    >;

    using Gemm = cutlass::gemm::device::GemmUniversalAdapter<GemmKernel>;
    using StrideA = typename Gemm::GemmKernel::StrideA;
    using StrideB = typename Gemm::GemmKernel::StrideB;
    using StrideC = typename Gemm::GemmKernel::StrideC;
    using StrideD = typename Gemm::GemmKernel::StrideD;
    using RasterOrderOptions = typename cutlass::gemm::kernel::detail::PersistentTileSchedulerSm90Params::RasterOrderOptions;

    static typename Gemm::Arguments make_args(
        int out_dim, int rows, int in_dim,
        const int8_t* w, const int8_t* x, const uint32_t* bias, int8_t* d,
        const cutlass::KernelHardwareInfo& hw_info,
        int max_swizzle = 1,
        RasterOrderOptions raster = RasterOrderOptions::Heuristic) {

        auto stride_A = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(out_dim, in_dim, 1));
        auto stride_B = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(rows, in_dim, 1));
        auto stride_C = cutlass::make_cute_packed_stride(StrideC{}, cute::make_shape(out_dim, rows, 1));
        auto stride_D = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(out_dim, rows, 1));

        typename FusionEvt::Arguments evt_args{
            {},  // Sm90AccFetch
            { reinterpret_cast<const int32_t*>(bias), int32_t(0), {cute::_1{}, cute::_0{}, cute::_0{}} },
            {}   // Sm90Compute
        };

        typename Gemm::Arguments args{
            cutlass::gemm::GemmUniversalMode::kGemm,
            {out_dim, rows, in_dim, 1},
            { w, stride_A, reinterpret_cast<const ElementB*>(x), stride_B },
            { evt_args, nullptr, stride_C, d, stride_D },
            hw_info
        };
        args.scheduler.max_swizzle_size = max_swizzle;
        args.scheduler.raster_order = raster;
        return args;
    }

    struct CachedOp {
        Gemm op{};
        bool ready = false;
        bool needs_reinit = false;
        typename Gemm::Arguments args{};
        void* workspace = nullptr;

        int init(int out_dim, int rows, int in_dim,
                 const int8_t* w, const int8_t* x, const uint32_t* bias, int8_t* d,
                 void* ws, const cutlass::KernelHardwareInfo& hw_info,
                 cudaStream_t stream,
                 int max_swizzle = 1,
                 RasterOrderOptions raster = RasterOrderOptions::Heuristic) {
            args = make_args(out_dim, rows, in_dim, w, x, bias, d, hw_info, max_swizzle, raster);
            workspace = ws;
            needs_reinit = (Gemm::get_workspace_size(args) > 0);
            cutlass::Status st = op.can_implement(args);
            if (st != cutlass::Status::kSuccess) {
                std::fprintf(stderr, "cutlass can_implement failed: %d\n", int(st));
                return -1;
            }
            st = op.initialize(args, ws, stream);
            if (st != cutlass::Status::kSuccess) {
                std::fprintf(stderr, "cutlass initialize failed: %d\n", int(st));
                return -1;
            }
            ready = true;
            return 0;
        }

        int run(cudaStream_t stream, bool launch_with_pdl = false) {
            if (needs_reinit) {
                cutlass::Status st = op.initialize(args, workspace, stream);
                if (st != cutlass::Status::kSuccess) return -1;
            }
            cutlass::Status st = op.run(stream, nullptr, launch_with_pdl);
            if (st != cutlass::Status::kSuccess) {
                std::fprintf(stderr, "cutlass run failed: %d\n", int(st));
                return -1;
            }
            return 0;
        }
    };
};

// Row-major D orientation (used for Hidden L1..L4 and Head L5):
//   D (M=rows x N=out, RowMajor) = X (M=rows x K=in, RowMajor) * W^T (K=in x N=out, ColMajor)
//   Aligns contiguous N (out_dim) with wgmma output register pairs -> PRMT pair-packing + STS.U16!
template <
    class TileShape,
    class ClusterShape,
    class MainloopSchedule,
    class EpilogueSchedule,
    class TileScheduler = cutlass::gemm::PersistentScheduler,
    class ElemA = int8_t,
    class EpilogueTileType = cutlass::epilogue::collective::EpilogueTileAuto,
    class StoreCopyOp = cute::SM90_TMA_STORE_EVICT_FIRST,
    cute::TMA::CacheHintSm90 HintA = cute::TMA::CacheHintSm90::EVICT_NORMAL,
    cute::TMA::CacheHintSm90 HintB = cute::TMA::CacheHintSm90::EVICT_LAST
>
struct FusedGemmRowMajor {
    using ElementA = ElemA;
    using LayoutA  = cutlass::layout::RowMajor;
    static constexpr int AlignmentA = 16;

    using ElementB = int8_t;
    using LayoutB  = cutlass::layout::ColumnMajor;
    static constexpr int AlignmentB = 16;

    using ElementAccumulator = int32_t;
    using ElementCompute     = int32_t;
    using ElementC           = void;
    using LayoutC            = cutlass::layout::RowMajor;
    static constexpr int AlignmentC = 16;

    using ElementD = int8_t;
    using LayoutD  = cutlass::layout::RowMajor;
    static constexpr int AlignmentD = 16;

    using BiasBroadcast = cutlass::epilogue::fusion::Sm90RowBroadcast<
        0,
        TileShape,
        int32_t,
        int32_t,
        cute::Stride<cute::_0, cute::_1, cute::_0>
    >;

    using FusionEvt = cutlass::epilogue::fusion::Sm90EVT<
        cutlass::epilogue::fusion::Sm90Compute<
            TpowRequantPrmtOp,
            ElementD,
            ElementCompute,
            cutlass::FloatRoundStyle::round_to_nearest
        >,
        cutlass::epilogue::fusion::Sm90AccFetch,
        BiasBroadcast
    >;

    using BaseEpilogue = typename cutlass::epilogue::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        TileShape, ClusterShape,
        EpilogueTileType,
        ElementAccumulator, ElementCompute,
        ElementC, LayoutC, AlignmentC,
        ElementD, LayoutD, AlignmentD,
        EpilogueSchedule,
        FusionEvt
    >::CollectiveOp;

    using CollectiveEpilogue = typename SwapStoreOp<BaseEpilogue, StoreCopyOp>::type;

    using BaseMainloop = typename cutlass::gemm::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        ElementA, LayoutA, AlignmentA,
        ElementB, LayoutB, AlignmentB,
        ElementAccumulator,
        TileShape, ClusterShape,
        cutlass::gemm::collective::StageCountAutoCarveout<
            static_cast<int>(sizeof(typename CollectiveEpilogue::SharedStorage))>,
        MainloopSchedule
    >::CollectiveOp;

    using CollectiveMainloop = CacheHintMainloop<BaseMainloop, HintA, HintB>;

    using GemmKernel = cutlass::gemm::kernel::GemmUniversal<
        cute::Shape<int, int, int, int>,
        CollectiveMainloop,
        CollectiveEpilogue,
        TileScheduler
    >;

    using Gemm = cutlass::gemm::device::GemmUniversalAdapter<GemmKernel>;
    using StrideA = typename Gemm::GemmKernel::StrideA;
    using StrideB = typename Gemm::GemmKernel::StrideB;
    using StrideC = typename Gemm::GemmKernel::StrideC;
    using StrideD = typename Gemm::GemmKernel::StrideD;
    using RasterOrderOptions = typename cutlass::gemm::kernel::detail::PersistentTileSchedulerSm90Params::RasterOrderOptions;

    static typename Gemm::Arguments make_args(
        int rows, int out_dim, int in_dim,
        const int8_t* x, const int8_t* w, const uint32_t* bias, int8_t* d,
        const cutlass::KernelHardwareInfo& hw_info,
        int max_swizzle = 1,
        RasterOrderOptions raster = RasterOrderOptions::AlongN) {

        auto stride_A = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(rows, in_dim, 1));
        auto stride_B = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(out_dim, in_dim, 1));
        auto stride_C = cutlass::make_cute_packed_stride(StrideC{}, cute::make_shape(rows, out_dim, 1));
        auto stride_D = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(rows, out_dim, 1));

        typename FusionEvt::Arguments evt_args{
            {},
            { reinterpret_cast<const int32_t*>(bias), int32_t(0), {cute::_0{}, cute::_1{}, cute::_0{}} },
            {}
        };

        typename Gemm::Arguments args{
            cutlass::gemm::GemmUniversalMode::kGemm,
            {rows, out_dim, in_dim, 1},
            { reinterpret_cast<const ElementA*>(x), stride_A, w, stride_B },
            { evt_args, nullptr, stride_C, d, stride_D },
            hw_info
        };
        args.scheduler.max_swizzle_size = max_swizzle;
        args.scheduler.raster_order = raster;
        return args;
    }

    struct CachedOp {
        Gemm op{};
        bool ready = false;
        bool needs_reinit = false;
        typename Gemm::Arguments args{};
        void* workspace = nullptr;

        int init(int rows, int out_dim, int in_dim,
                 const int8_t* x, const int8_t* w, const uint32_t* bias, int8_t* d,
                 void* ws, const cutlass::KernelHardwareInfo& hw_info,
                 cudaStream_t stream,
                 int max_swizzle = 1,
                 RasterOrderOptions raster = RasterOrderOptions::AlongN) {
            args = make_args(rows, out_dim, in_dim, x, w, bias, d, hw_info, max_swizzle, raster);
            workspace = ws;
            needs_reinit = (Gemm::get_workspace_size(args) > 0);
            cutlass::Status st = op.can_implement(args);
            if (st != cutlass::Status::kSuccess) {
                std::fprintf(stderr, "cutlass RM can_implement failed: %d\n", int(st));
                return -1;
            }
            st = op.initialize(args, ws, stream);
            if (st != cutlass::Status::kSuccess) {
                std::fprintf(stderr, "cutlass RM initialize failed: %d\n", int(st));
                return -1;
            }
            ready = true;
            return 0;
        }

        int run(cudaStream_t stream, bool launch_with_pdl = false) {
            if (needs_reinit) {
                cutlass::Status st = op.initialize(args, workspace, stream);
                if (st != cutlass::Status::kSuccess) return -1;
            }
            cutlass::Status st = op.run(stream, nullptr, launch_with_pdl);
            if (st != cutlass::Status::kSuccess) {
                std::fprintf(stderr, "cutlass RM run failed: %d\n", int(st));
                return -1;
            }
            return 0;
        }
    };
};

}  // namespace tpow_cutlass
