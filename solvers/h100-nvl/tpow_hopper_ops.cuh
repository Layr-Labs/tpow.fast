// Hopper sm_90a CUTLASS 3.9.2 custom TMA L2 cache-hint extensions for TPoW-v1 V7.
//
// Contains:
//   1. SM90_TMA_STORE_HINTED<CacheHint>: PTX 8.0+ TMA store with .L2::cache_hint
//      (EVICT_FIRST eliminates activation write pollution of L2 beyond the 128 MiB
//      cudaStreamAttributeAccessPolicyWindow cap — essential at 1 GiB / 16k batch).
//   2. ReplaceTmaStoreOp<Epi, NewCopyOpS2G> / WithTmaStoreHint: zero-duplication
//      CollectiveEpilogue adapter swapping only the TMA store atom.
//   3. TpowCachedMainloop<BaseMainloop, CacheHintA, CacheHintB>: per-operand
//      TMA load L2 cache hint wrapper (EVICT_LAST on W_l, configurable on X_l).
#pragma once

#include <cstdint>

#include "cute/arch/copy_sm90_desc.hpp"
#include "cute/arch/copy_sm90_tma.hpp"
#include "cute/atom/copy_traits_sm90_tma.hpp"
#include "cute/tensor.hpp"
#include "cutlass/cutlass.h"
#include "cutlass/epilogue/collective/sm90_epilogue_tma_warpspecialized.hpp"

namespace tpow_hopper {

constexpr uint64_t kEvictNormal = static_cast<uint64_t>(cute::TMA::CacheHintSm90::EVICT_NORMAL);
constexpr uint64_t kEvictFirst  = static_cast<uint64_t>(cute::TMA::CacheHintSm90::EVICT_FIRST);
constexpr uint64_t kEvictLast   = static_cast<uint64_t>(cute::TMA::CacheHintSm90::EVICT_LAST);

// ── 1. Hinted SM90 TMA Store (cp.async.bulk.tensor.*.global.shared::cta.bulk_group.L2::cache_hint)
template <uint64_t CacheHint>
struct SM90_TMA_STORE_HINTED : cute::SM90_TMA_STORE {
    CUTE_HOST_DEVICE static void copy(void const* desc_ptr, void const* smem_ptr,
                                      int32_t const& crd0) {
#if defined(CUTE_ARCH_TMA_SM90_ENABLED)
        uint64_t gmem_int_desc = reinterpret_cast<uint64_t>(desc_ptr);
        uint32_t smem_int_ptr  = cute::cast_smem_ptr_to_uint(smem_ptr);
        uint64_t hint          = CacheHint;
        asm volatile(
            "cp.async.bulk.tensor.1d.global.shared::cta.bulk_group.L2::cache_hint "
            "[%0, {%2}], [%1], %3;"
            :
            : "l"(gmem_int_desc), "r"(smem_int_ptr), "r"(crd0), "l"(hint)
            : "memory");
#else
        (void)desc_ptr; (void)smem_ptr; (void)crd0;
#endif
    }

    CUTE_HOST_DEVICE static void copy(void const* desc_ptr, void const* smem_ptr,
                                      int32_t const& crd0, int32_t const& crd1) {
#if defined(CUTE_ARCH_TMA_SM90_ENABLED)
        uint64_t gmem_int_desc = reinterpret_cast<uint64_t>(desc_ptr);
        uint32_t smem_int_ptr  = cute::cast_smem_ptr_to_uint(smem_ptr);
        uint64_t hint          = CacheHint;
        asm volatile(
            "cp.async.bulk.tensor.2d.global.shared::cta.bulk_group.L2::cache_hint "
            "[%0, {%2, %3}], [%1], %4;"
            :
            : "l"(gmem_int_desc), "r"(smem_int_ptr), "r"(crd0), "r"(crd1), "l"(hint)
            : "memory");
#else
        (void)desc_ptr; (void)smem_ptr; (void)crd0; (void)crd1;
#endif
    }

    CUTE_HOST_DEVICE static void copy(void const* desc_ptr, void const* smem_ptr,
                                      int32_t const& crd0, int32_t const& crd1,
                                      int32_t const& crd2) {
#if defined(CUTE_ARCH_TMA_SM90_ENABLED)
        uint64_t gmem_int_desc = reinterpret_cast<uint64_t>(desc_ptr);
        uint32_t smem_int_ptr  = cute::cast_smem_ptr_to_uint(smem_ptr);
        uint64_t hint          = CacheHint;
        asm volatile(
            "cp.async.bulk.tensor.3d.global.shared::cta.bulk_group.L2::cache_hint "
            "[%0, {%2, %3, %4}], [%1], %5;"
            :
            : "l"(gmem_int_desc), "r"(smem_int_ptr), "r"(crd0), "r"(crd1), "r"(crd2), "l"(hint)
            : "memory");
#else
        (void)desc_ptr; (void)smem_ptr; (void)crd0; (void)crd1; (void)crd2;
#endif
    }

    CUTE_HOST_DEVICE static void copy(void const* desc_ptr, void const* smem_ptr,
                                      int32_t const& crd0, int32_t const& crd1,
                                      int32_t const& crd2, int32_t const& crd3) {
#if defined(CUTE_ARCH_TMA_SM90_ENABLED)
        uint64_t gmem_int_desc = reinterpret_cast<uint64_t>(desc_ptr);
        uint32_t smem_int_ptr  = cute::cast_smem_ptr_to_uint(smem_ptr);
        uint64_t hint          = CacheHint;
        asm volatile(
            "cp.async.bulk.tensor.4d.global.shared::cta.bulk_group.L2::cache_hint "
            "[%0, {%2, %3, %4, %5}], [%1], %6;"
            :
            : "l"(gmem_int_desc), "r"(smem_int_ptr),
              "r"(crd0), "r"(crd1), "r"(crd2), "r"(crd3), "l"(hint)
            : "memory");
#else
        (void)desc_ptr; (void)smem_ptr; (void)crd0; (void)crd1; (void)crd2; (void)crd3;
#endif
    }

    CUTE_HOST_DEVICE static void copy(void const* desc_ptr, void const* smem_ptr,
                                      int32_t const& crd0, int32_t const& crd1,
                                      int32_t const& crd2, int32_t const& crd3,
                                      int32_t const& crd4) {
#if defined(CUTE_ARCH_TMA_SM90_ENABLED)
        uint64_t gmem_int_desc = reinterpret_cast<uint64_t>(desc_ptr);
        uint32_t smem_int_ptr  = cute::cast_smem_ptr_to_uint(smem_ptr);
        uint64_t hint          = CacheHint;
        asm volatile(
            "cp.async.bulk.tensor.5d.global.shared::cta.bulk_group.L2::cache_hint "
            "[%0, {%2, %3, %4, %5, %6}], [%1], %7;"
            :
            : "l"(gmem_int_desc), "r"(smem_int_ptr),
              "r"(crd0), "r"(crd1), "r"(crd2), "r"(crd3), "r"(crd4), "l"(hint)
            : "memory");
#else
        (void)desc_ptr; (void)smem_ptr; (void)crd0; (void)crd1; (void)crd2; (void)crd3; (void)crd4;
#endif
    }
};

}  // namespace tpow_hopper

namespace cute {

template <uint64_t CacheHint, class NumBitsPerTMA, class AuxParams_>
struct Copy_Traits<tpow_hopper::SM90_TMA_STORE_HINTED<CacheHint>, NumBitsPerTMA, AuxParams_> {
    using ThrID     = Layout<_1>;
    using SrcLayout = Layout<Shape<_1, NumBitsPerTMA>>;
    using DstLayout = Layout<Shape<_1, NumBitsPerTMA>>;
    using RefLayout = SrcLayout;

    TmaDescriptor tma_desc_;
    using AuxParams = AuxParams_;
    AuxParams aux_params_;

    CUTE_HOST_DEVICE constexpr TmaDescriptor const* get_tma_descriptor() const {
        return &tma_desc_;
    }

    template <class GShape>
    CUTE_HOST_DEVICE constexpr auto get_tma_tensor(GShape const& g_shape) const {
        static_assert(is_congruent<decltype(g_shape), decltype(aux_params_.g_stride_)>::value);
        return make_counting_tensor(make_layout(g_shape, aux_params_.g_stride_));
    }

    template <class Coord, int... Is>
    CUTE_HOST_DEVICE constexpr void copy_unpack_(void const* const src_ptr,
                                                 Coord const& dst_coord, seq<Is...>) const {
        tpow_hopper::SM90_TMA_STORE_HINTED<CacheHint>::copy(
            &tma_desc_, src_ptr, get<Is>(dst_coord)...);
    }

    template <class TS, class SLayout, class TD, class DLayout>
    CUTE_HOST_DEVICE friend constexpr void copy_unpack(Copy_Traits const& traits,
                                                       Tensor<TS, SLayout> const& src,
                                                       Tensor<TD, DLayout>& dst) {
        static_assert(is_smem<TS>::value, "Expected smem src for SM90_TMA_STORE_HINTED");
        traits.copy_unpack_(cute::raw_pointer_cast(src.data()), dst.data().coord_,
                            tuple_seq<decltype(dst.data().coord_)>{});
    }
};

}  // namespace cute

namespace tpow_hopper {

// ── 2. Zero-duplication adapter swapping CollectiveEpilogue's CopyOpS2G ───────
template <class Epilogue, class NewCopyOpS2G>
struct ReplaceTmaStoreOp;

template <
    int StagesC_, int StagesD_, int FragmentSize_, bool ReuseSmemC_, bool DelayTmaStore_,
    class CtaTileMNK_, class EpilogueTile_,
    class ElementC_, class StrideC_, class ElementD_, class StrideD_,
    class FusionCallbacks_,
    class CopyOpG2S_, class SmemLayoutAtomC_, class CopyOpS2R_,
    class CopyOpS2G_, class SmemLayoutAtomD_, class CopyOpR2S_,
    class CopyAtomC_, class CopyAtomR2R_,
    class NewCopyOpS2G>
struct ReplaceTmaStoreOp<
    cutlass::epilogue::collective::CollectiveEpilogue<
        cutlass::epilogue::Sm90TmaWarpSpecialized<
            StagesC_, StagesD_, FragmentSize_, ReuseSmemC_, DelayTmaStore_>,
        CtaTileMNK_, EpilogueTile_,
        ElementC_, StrideC_, ElementD_, StrideD_,
        FusionCallbacks_,
        CopyOpG2S_, SmemLayoutAtomC_, CopyOpS2R_,
        CopyOpS2G_, SmemLayoutAtomD_, CopyOpR2S_,
        CopyAtomC_, CopyAtomR2R_>,
    NewCopyOpS2G> {
    using type = cutlass::epilogue::collective::CollectiveEpilogue<
        cutlass::epilogue::Sm90TmaWarpSpecialized<
            StagesC_, StagesD_, FragmentSize_, ReuseSmemC_, DelayTmaStore_>,
        CtaTileMNK_, EpilogueTile_,
        ElementC_, StrideC_, ElementD_, StrideD_,
        FusionCallbacks_,
        CopyOpG2S_, SmemLayoutAtomC_, CopyOpS2R_,
        NewCopyOpS2G, SmemLayoutAtomD_, CopyOpR2S_,
        CopyAtomC_, CopyAtomR2R_>;
};

template <class Epilogue, uint64_t CacheHint>
using WithTmaStoreHint = typename ReplaceTmaStoreOp<Epilogue, SM90_TMA_STORE_HINTED<CacheHint>>::type;

// ── 3. Per-operand TMA Load L2 Cache Hint Mainloop Wrapper ────────────────────
template <class BaseMainloop,
          cute::TMA::CacheHintSm90 CacheHintA,
          cute::TMA::CacheHintSm90 CacheHintB>
struct TpowCachedMainloop : public BaseMainloop {
    using Base = BaseMainloop;
    using typename Base::DispatchPolicy;
    using typename Base::TileShape;
    using typename Base::ElementA;
    using typename Base::StrideA;
    using typename Base::ElementB;
    using typename Base::StrideB;
    using typename Base::TiledMma;
    using typename Base::ElementAccumulator;
    using typename Base::GmemTiledCopyA;
    using typename Base::GmemTiledCopyB;
    using typename Base::SmemLayoutA;
    using typename Base::SmemLayoutB;
    using typename Base::TransformA;
    using typename Base::TransformB;
    using typename Base::ArchTag;
    using typename Base::MainloopPipeline;
    using typename Base::PipelineState;
    using typename Base::SharedStorage;
    using typename Base::TensorStorage;
    using typename Base::PipelineStorage;
    using typename Base::Arguments;
    using typename Base::Params;

    template <class TensorA, class TensorB, class KTileIterator, class BlockCoord>
    CUTLASS_DEVICE void load(Params const& mainloop_params,
                             MainloopPipeline pipeline,
                             PipelineState smem_pipe_write,
                             cute::tuple<TensorA, TensorB> const& load_inputs,
                             BlockCoord const& blk_coord,
                             KTileIterator k_tile_iter, int k_tile_count,
                             int thread_idx,
                             uint32_t block_rank_in_cluster,
                             TensorStorage& shared_tensors) {
        using namespace cute;
        (void)thread_idx;
        int lane_predicate = cute::elect_one_sync();
        if (lane_predicate) {
            Tensor sA = make_tensor(make_smem_ptr(shared_tensors.smem_A.data()), SmemLayoutA{});
            Tensor sB = make_tensor(make_smem_ptr(shared_tensors.smem_B.data()), SmemLayoutB{});

            constexpr uint32_t cluster_shape_x = get<0>(typename DispatchPolicy::ClusterShape());
            uint2 cluster_local_block_id = {block_rank_in_cluster % cluster_shape_x,
                                            block_rank_in_cluster / cluster_shape_x};

            Tensor gA_mkl = get<0>(load_inputs);
            Tensor gB_nkl = get<1>(load_inputs);

            auto block_tma_a = mainloop_params.tma_load_a.get_slice(cluster_local_block_id.y);
            auto block_tma_b = mainloop_params.tma_load_b.get_slice(cluster_local_block_id.x);

            auto [m_coord, n_coord, k_coord, l_coord] = blk_coord;
            Tensor gA = gA_mkl(_, _, m_coord, _, l_coord);
            Tensor gB = gB_nkl(_, _, n_coord, _, l_coord);

            Tensor tAgA = block_tma_a.partition_S(gA);
            Tensor tAsA = block_tma_a.partition_D(sA);
            Tensor tBgB = block_tma_b.partition_S(gB);
            Tensor tBsB = block_tma_b.partition_D(sB);

            uint16_t mcast_mask_a = 0;
            uint16_t mcast_mask_b = 0;

            if constexpr (cute::is_same_v<GmemTiledCopyA, SM90_TMA_LOAD_MULTICAST>) {
                auto block_layout = Layout<typename DispatchPolicy::ClusterShape>{};
                for (int n = 0; n < size<1>(block_layout); ++n) {
                    mcast_mask_a |= (uint16_t(1) << block_layout(cluster_local_block_id.x, n, Int<0>{}));
                }
            }
            if constexpr (cute::is_same_v<GmemTiledCopyB, SM90_TMA_LOAD_MULTICAST>) {
                auto block_layout = Layout<typename DispatchPolicy::ClusterShape>{};
                for (int m = 0; m < size<0>(block_layout); ++m) {
                    mcast_mask_b |= (uint16_t(1) << block_layout(m, cluster_local_block_id.y, Int<0>{}));
                }
            }

            CUTLASS_PRAGMA_NO_UNROLL
            for (; k_tile_count > 0; --k_tile_count) {
                pipeline.producer_acquire(smem_pipe_write);
                using BarrierType = typename MainloopPipeline::ProducerBarrierType;
                BarrierType* tma_barrier = pipeline.producer_get_barrier(smem_pipe_write);
                int write_stage = smem_pipe_write.index();
                copy(mainloop_params.tma_load_a.with(*tma_barrier, mcast_mask_a, CacheHintA),
                     tAgA(_, _, _, *k_tile_iter), tAsA(_, _, _, write_stage));
                copy(mainloop_params.tma_load_b.with(*tma_barrier, mcast_mask_b, CacheHintB),
                     tBgB(_, _, _, *k_tile_iter), tBsB(_, _, _, write_stage));
                ++k_tile_iter;
                ++smem_pipe_write;
            }
        }
    }
};

}  // namespace tpow_hopper
