// TPoW-v1 GPU solver for H100 NVL (EDITABLE).
//
// Pipeline per batch of U units (16 U rows), all layers of a batch before the next batch:
//   * x0: SHA-256 counter-mode PRG kernel
//   * embed (e = 64): mma.sync kernel (tpow_embed.cuh) that keeps its W fragments and b * 0x9E3779B1
//     in registers and writes one 16-byte int8 store per thread and row; the fused GEMM below is its
//     fallback
//   * 4 hidden layers (and the embed fallback): CUTLASS 3 sm90 GEMM (TMA + wgmma s8,s8 -> s32,
//     warp-specialised, persistent tile scheduler) whose epilogue applies q(c + b) to the register
//     accumulators and stores int8 only. The int32 matrix C never reaches HBM. The GEMM reads a copy of
//     W whose rows are permuted inside each 16-row block, so that every thread's two accumulator rows
//     are adjacent outputs; the int8 output subtile then goes to shared memory with one transposing
//     stmatrix per 32 columns and no cross-lane shuffles (tpow_epilogue_packed.cuh).
//   * head (32 x 4096), fused into the last hidden layer: that layer's GEMM (tpow_epilogue_head.cuh, 128 x 64
//     epilogue subtiles) stages each requantised int8 subtile in shared memory as before, but instead of storing
//     it, multiplies it by the matching 128-column slice of the head weights (wgmma, see that file) and adds the
//     int32 partial sums to a head-sum buffer (red.global.add.s32, exact and order-free). head_requant_kernel then
//     applies q(c, b) to the sums, writes the head output bytes and clears the sums for the next batch. The last
//     hidden layer's int8 output never reaches global memory, and the head GEMM and its requant kernel are gone.
//     Fallback: the fused GEMM for that layer + cuBLASLt int32 head GEMM + requant kernel
//   * with the fused head, head_requant_kernel, the unit digests and their copy to the host run on a second
//     stream, as a few large blocks, one per SM that the persistent GEMM grid leaves free (4 on 132 SMs).
//     They overlap the next batch (input PRG, embed, hidden layers) instead of being serialized after the head;
//     the next batch's fused GEMM waits (stream event) until the head sums are read and cleared
//   * the input PRG and the embed of batch b + 1 also run on the second stream, as persistent kernels with one CTA
//     per free SM (prg_fill_strided_kernel, tpow_embed::embed_k64_side_kernel), while the hidden layers of batch b
//     run; their output goes to a ring of two embed buffers, and layer 1 of a batch (bound once per buffer) waits
//     for its buffer (stream event). The compute stream then runs only the 128-CTA GEMMs
//   * per-unit SHA-256 digest, one thread per unit: word-wise kernel (tpow_digest.cuh) for
//     m * h = 512 bytes per unit, byte-wise digest_kernel otherwise; async D2H, host emits batch b-1
//     while batch b computes
//
// tpow_init (untimed) checks every fused layer bit for bit against the cuBLASLt + requant
// path on dummy-seed data. A fused layer that does not agree is replaced by the
// cuBLASLt + requant path for that layer. The embed kernel is checked the same way (and is used
// only if it is also faster than the selected layer-0 path), and the word-wise digest is checked
// against digest_kernel on one batch. The fused head is then checked on one batch against the unfused head
// (head output bytes and unit digests) and used only if both agree. Last, two consecutive batches go through the
// pipelined path (input PRG and embed one batch ahead on the second stream) and through the path above; the
// pipelined path is used only if the head output bytes and digests of both batches agree.
// Device-side assert() calls inside the GEMM kernel are real function calls; ptxas then
// serialises the wgmma pipeline around them (warning C7510). Compile them out.
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cublasLt.h>
#include <cuda_runtime.h>

#include <chrono>
#include <cstdio>
#include <cstring>
#include <vector>

#include "cute/tensor.hpp"
#include "cutlass/cutlass.h"
#include "cutlass/epilogue/collective/collective_builder.hpp"
#include "cutlass/gemm/collective/collective_builder.hpp"
#include "cutlass/gemm/device/gemm_universal_adapter.h"
#include "cutlass/gemm/dispatch_policy.hpp"
#include "cutlass/gemm/kernel/gemm_universal.hpp"
#include "cutlass/util/packed_stride.hpp"
#include "tpow_epilogue_packed.cuh"
#include "tpow_epilogue_head.cuh"
#include "tpow_embed.cuh"
#include "tpow_digest.cuh"

#include "tpow_solver.h"
#include "tpow_device.cuh"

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

constexpr size_t kWorkspaceBytes = 64u << 20;

// ── kernels ──────────────────────────────────────────────────────────────────

// out[0 .. n_bytes) = PRG stream bytes starting at block `first_block`. `mid` = tpow::make_prg_midstate(seed, stream),
// made once on the host: the first eleven message words ("tpow/v1P" || seed || le32(stream)) are the same for every
// block of a stream, so each block starts at round 11.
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
        for (int j = 0; j < 32 && off + j < n_bytes; ++j) out[off + j] = uint8_t(w[j >> 2] >> (24 - 8 * (j & 3)));
    }
}

// y[r][j] = q(c[r][j], bias[j]); 4 elements per thread (out % 4 == 0).
__global__ void requant_kernel(const int32_t* __restrict__ c, const uint32_t* __restrict__ bias,
                               int8_t* __restrict__ y, uint64_t n4, uint32_t out) {
    uint64_t i = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    if (i >= n4) return;
    int4 v = reinterpret_cast<const int4*>(c)[i];
    uint32_t j = uint32_t((i * 4) % out);
    char4 r;
    r.x = tpow::q(v.x, bias[j]);
    r.y = tpow::q(v.y, bias[j + 1]);
    r.z = tpow::q(v.z, bias[j + 2]);
    r.w = tpow::q(v.w, bias[j + 3]);
    reinterpret_cast<char4*>(y)[i] = r;
}

// Head outputs from the fused head's int32 sums (layout: tpow_epilogue_head.cuh). One row per thread and step of a
// grid-stride loop: the row's 32 sums are 8 groups of 4 consecutive ints (head outputs base + 0, 2, 4, 6); it
// writes the row's 32 output bytes with two 16-byte stores and sets the sums it read back to zero for the next batch.
__global__ void head_requant_kernel(int32_t* __restrict__ acc, const uint32_t* __restrict__ bias,
                                    int8_t* __restrict__ y, uint32_t rows) {
  for (uint32_t i = blockIdx.x * blockDim.x + threadIdx.x; i < rows; i += gridDim.x * blockDim.x) {
    const uint64_t u = i >> 4;
    const uint32_t r = i & 7, v1 = (i >> 3) & 1;
    uint32_t word[8] = {0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u};
#pragma unroll
    for (int w = 0; w < 2; ++w) {
#pragma unroll
        for (int v2 = 0; v2 < 2; ++v2) {
#pragma unroll
            for (int v0 = 0; v0 < 2; ++v0) {
                int4* p = reinterpret_cast<int4*>(acc + ((u * 2 + w) * 8 + v0 + 2 * v1 + 4 * v2) * 32 + 4 * r);
                const int4 s = *p;
                *p = make_int4(0, 0, 0, 0);
                const int sv[4] = {s.x, s.y, s.z, s.w};
#pragma unroll
                for (int c = 0; c < 4; ++c) {
                    const int j = 16 * w + 8 * v2 + 2 * c + v0;
                    word[j >> 2] |= uint32_t(uint8_t(tpow::q(sv[c], __ldg(bias + j)))) << (8 * (j & 3));
                }
            }
        }
    }
    uint4* o = reinterpret_cast<uint4*>(y + uint64_t(i) * 32);
    o[0] = make_uint4(word[0], word[1], word[2], word[3]);
    o[1] = make_uint4(word[4], word[5], word[6], word[7]);
  }
}

// Grid-stride form of prg_fill_kernel for a grid of a few CTAs (second stream); same bytes, same midstate.
__global__ void prg_fill_strided_kernel(tpow::PrgMidstate mid, uint64_t first_block, uint64_t n_bytes,
                                        uint8_t* __restrict__ out) {
    const uint64_t n_blocks = (n_bytes + 31) / 32;
    for (uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x; blk < n_blocks;
         blk += uint64_t(gridDim.x) * blockDim.x) {
        const uint64_t off = blk * 32;
        uint32_t w[8];
        tpow::prg_block_mid(mid, first_block + blk, w);
        if (off + 32 <= n_bytes && (reinterpret_cast<uintptr_t>(out + off) & 15) == 0) {
            uint4 v0, v1;
            v0.x = tpow::bswap32(w[0]); v0.y = tpow::bswap32(w[1]); v0.z = tpow::bswap32(w[2]); v0.w = tpow::bswap32(w[3]);
            v1.x = tpow::bswap32(w[4]); v1.y = tpow::bswap32(w[5]); v1.z = tpow::bswap32(w[6]); v1.w = tpow::bswap32(w[7]);
            reinterpret_cast<uint4*>(out + off)[0] = v0;
            reinterpret_cast<uint4*>(out + off)[1] = v1;
        } else {
            for (int j = 0; j < 32 && off + j < n_bytes; ++j) out[off + j] = uint8_t(w[j >> 2] >> (24 - 8 * (j & 3)));
        }
    }
}

struct SeedBytes { uint8_t b[32]; };

// One thread per unit: digest over the unit's m*h head-output bytes.
__global__ void digest_kernel(SeedBytes seed, uint64_t first_unit, uint32_t n_units,
                              const int8_t* __restrict__ y, uint32_t unit_bytes,
                              uint8_t* __restrict__ out) {
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n_units) return;
    tpow::unit_digest(seed.b, first_unit + i, y + uint64_t(i) * unit_bytes, unit_bytes, out + 16ull * i);
}

// Operands of a fused layer. The fused GEMM's A operand is W with its rows permuted inside every
// 16-row block: row 16 B + 8 h + r of wp is row 16 B + 2 r + h of W (h = 0, 1; r = 0 .. 7). A wgmma
// thread holds accumulator rows r and r + 8 of a 16-row slab, which are then the adjacent outputs
// 2 r and 2 r + 1; the epilogue (tpow_epilogue_packed.cuh) writes them back in the original order.
// bkp is the bias permuted the same way and pre-multiplied by Q_MUL.
__host__ __device__ __forceinline__ uint32_t fused_row(uint32_t a) {
    return (a & ~15u) | ((a & 7u) << 1) | ((a >> 3) & 1u);
}

// One thread per 16 bytes of wp (in % 16 == 0, out % 16 == 0).
__global__ void fused_operands_kernel(const int8_t* __restrict__ w, const uint32_t* __restrict__ b,
                                      int8_t* __restrict__ wp, uint32_t* __restrict__ bkp, uint32_t out,
                                      uint32_t in) {
    const uint64_t i = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    const uint32_t chunks = in / 16;
    if (i < uint64_t(out) * chunks) {
        const uint32_t row = uint32_t(i / chunks), c = uint32_t(i % chunks);
        reinterpret_cast<uint4*>(wp + uint64_t(row) * in)[c] =
            reinterpret_cast<const uint4*>(w + uint64_t(fused_row(row)) * in)[c];
    }
    if (i < out) bkp[i] = b[fused_row(uint32_t(i))] * tpow::Q_MUL;
}

// ── fused GEMM: D = q(W X^T + b), int8 out ──────────────────────────────────

// The builder's epilogue, re-instantiated on the stmatrix int8 store dispatch policy (same parameters).
template <class E>
struct PackedEpilogue {
    using DP = typename E::DispatchPolicy;
    using type = cutlass::epilogue::collective::CollectiveEpilogue<
        cutlass::epilogue::Sm90TmaWarpSpecializedStsmI8<DP::StagesC, DP::StagesD, DP::FragmentSize, DP::ReuseSmemC,
                                                        DP::DelayTmaStore>,
        typename E::CtaTileMNK, typename E::EpilogueTile, typename E::ElementC, typename E::StrideC,
        typename E::ElementD, typename E::StrideD, typename E::FusionCallbacks, typename E::CopyOpG2S,
        typename E::SmemLayoutAtomC, typename E::CopyOpS2R, typename E::CopyOpS2G, typename E::SmemLayoutAtomD,
        typename E::CopyOpR2S, typename E::CopyAtomC, typename E::CopyOpR2R>;
};

// Epilogue node: u = acc * Q_MUL + bk (mod 2^32), where bk = bias * Q_MUL is pre-multiplied once per
// trial (fused_operands_kernel). u = (acc + bias) * Q_MUL mod 2^32, so q(acc, bias) is the top byte of
// u; the store path of tpow_epilogue_packed.cuh takes that byte while packing the output words.
template <class T>
struct RequantRawOp {
    CUTLASS_HOST_DEVICE T operator()(T const& acc, T const& bk) const {
        return T(uint32_t(acc) * tpow::Q_MUL + uint32_t(bk));
    }
};

template <class T, int N>
struct RequantRawOp<cutlass::Array<T, N>> {
    CUTLASS_HOST_DEVICE cutlass::Array<T, N> operator()(cutlass::Array<T, N> const& acc,
                                                        cutlass::Array<T, N> const& bk) const {
        cutlass::Array<T, N> r;
        CUTLASS_PRAGMA_UNROLL
        for (int i = 0; i < N; ++i) r[i] = T(uint32_t(acc[i]) * tpow::Q_MUL + uint32_t(bk[i]));
        return r;
    }
};

constexpr int kFusedLayers = 5;  // embed + 4 hidden (bounded by p.hidden_layers + 1)

// GEMM shape: M = out (A = W with permuted rows, see fused_operands_kernel; row-major out x in),
// N = rows (B = X, column-major in x rows, i.e. the row-major activation buffer), D column-major
// out x rows (again the row-major activation buffer, in the original output order). Both operands
// are K-major, as the s8 wgmma form requires. The pre-multiplied bias is a column vector over M.
template <int TM, int TN, int TK, int CM, int CN, class MainSched, class EpiSched>
struct FusedGemm {
    using Tile = cute::Shape<cute::Int<TM>, cute::Int<TN>, cute::Int<TK>>;
    using Cluster = cute::Shape<cute::Int<CM>, cute::Int<CN>, cute::_1>;
    static constexpr auto kRound = cutlass::FloatRoundStyle::round_to_nearest;

    using Evt = cutlass::epilogue::fusion::Sm90EVT<
        cutlass::epilogue::fusion::Sm90Compute<RequantRawOp, int32_t, int32_t, kRound>,
        cutlass::epilogue::fusion::Sm90AccFetch,
        cutlass::epilogue::fusion::Sm90ColBroadcast<0, Tile, int32_t, int32_t>>;

    // Epilogue subtile TM x 128: two subtiles per 128 x 256 tile, i.e. two rounds of shared-memory
    // staging, barrier and TMA store per tile instead of the builder's eight 128 x 32 subtiles.
    using EpiTile = cute::Shape<cute::Int<TM>, cute::_128>;
    using EpilogueBuilt = typename cutlass::epilogue::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        Tile, Cluster,
        EpiTile,
        int32_t, int32_t,
        void, cutlass::layout::ColumnMajor, 16,
        int8_t, cutlass::layout::ColumnMajor, 16,
        EpiSched, Evt>::CollectiveOp;
    using Epilogue = typename PackedEpilogue<EpilogueBuilt>::type;

    using Mainloop = typename cutlass::gemm::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        int8_t, cutlass::layout::RowMajor, 16,
        int8_t, cutlass::layout::ColumnMajor, 16,
        int32_t,
        Tile, Cluster,
        cutlass::gemm::collective::StageCountAutoCarveout<static_cast<int>(sizeof(typename Epilogue::SharedStorage))>,
        MainSched>::CollectiveOp;

    using Kernel = cutlass::gemm::kernel::GemmUniversal<cute::Shape<int, int, int, int>, Mainloop, Epilogue>;
    using Gemm = cutlass::gemm::device::GemmUniversalAdapter<Kernel>;

    // ops[l] for layer l < kFusedLayers; ops[kFusedLayers + s]: layer 1 reading embed ring buffer s.
    static Gemm& op(int layer) {
        static Gemm ops[kFusedLayers + 2];
        return ops[layer];
    }

    // Bind layer `layer` to its operands (host-side descriptor setup only).
    static int bind(int layer, int out, int in, int rows, const int8_t* w, const int8_t* x,
                    const uint32_t* bias, int8_t* y, int sm_count, void* workspace, size_t workspace_bytes,
                    cudaStream_t stream) {
        using StrideA = typename Kernel::StrideA;
        using StrideB = typename Kernel::StrideB;
        using StrideD = typename Kernel::StrideD;
        StrideA sa = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(out, in, 1));
        StrideB sb = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(rows, in, 1));
        StrideD sd = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(out, rows, 1));
        cutlass::KernelHardwareInfo hw;
        hw.device_id = 0;
        // Persistent grid: the largest multiple of the out / TM weight tile rows that fits on the SMs (128 CTAs on
        // 132 SMs). Each CTA then keeps the same weight tile row in every wave of the persistent tile loop, instead
        // of moving to another row with every wave when the grid is not a multiple of the tile row count.
        const int tile_rows = out / TM;
        hw.sm_count = sm_count >= tile_rows ? sm_count / tile_rows * tile_rows : sm_count;
        typename Gemm::Arguments args{
            cutlass::gemm::GemmUniversalMode::kGemm,
            {out, rows, in, 1},
            {w, sa, x, sb},
            {{}, nullptr, sd, y, sd},
            hw};
        args.epilogue.thread = {
            {},                                                 // accumulator fetch
            {reinterpret_cast<const int32_t*>(bias), 0, {}},    // pre-multiplied bias column vector
            {}};                                                // u = acc * Q_MUL + bk
        if (Gemm::get_workspace_size(args) > workspace_bytes) return -1;
        if (op(layer).can_implement(args) != cutlass::Status::kSuccess) return -1;
        if (op(layer).initialize(args, workspace, stream) != cutlass::Status::kSuccess) return -1;
        return 0;
    }

    static int run(int layer, cudaStream_t stream) {
        return op(layer).run(stream) == cutlass::Status::kSuccess ? 0 : -1;
    }
};

// The last hidden layer with the head fused into its epilogue (tpow_epilogue_head.cuh): the 128 x 256 x 128 1 x 1
// cooperative configuration of kVariants with 128 x 64 epilogue subtiles (4 per tile), which leaves room in
// shared memory for the double-buffered 4 KB head weight slice at the same 4 mainloop stages. D (the layer's int8
// output) is described to the kernel but never written.
template <class E>
struct PackedHeadEpilogue {
    using DP = typename E::DispatchPolicy;
    using type = cutlass::epilogue::collective::CollectiveEpilogue<
        cutlass::epilogue::Sm90TmaWarpSpecializedStsmI8Head<DP::StagesC, DP::StagesD, DP::FragmentSize, DP::ReuseSmemC,
                                                            DP::DelayTmaStore>,
        typename E::CtaTileMNK, typename E::EpilogueTile, typename E::ElementC, typename E::StrideC,
        typename E::ElementD, typename E::StrideD, typename E::FusionCallbacks, typename E::CopyOpG2S,
        typename E::SmemLayoutAtomC, typename E::CopyOpS2R, typename E::CopyOpS2G, typename E::SmemLayoutAtomD,
        typename E::CopyOpR2S, typename E::CopyAtomC, typename E::CopyOpR2R>;
};

struct HeadGemm {
    static constexpr int TM = 128;
    using Tile = cute::Shape<cute::Int<TM>, cute::_256, cute::_128>;
    using Cluster = cute::Shape<cute::_1, cute::_1, cute::_1>;
    static constexpr auto kRound = cutlass::FloatRoundStyle::round_to_nearest;

    using Evt = cutlass::epilogue::fusion::Sm90EVT<
        cutlass::epilogue::fusion::Sm90Compute<RequantRawOp, int32_t, int32_t, kRound>,
        cutlass::epilogue::fusion::Sm90AccFetch,
        cutlass::epilogue::fusion::Sm90ColBroadcast<0, Tile, int32_t, int32_t>>;

    using EpiTile = cute::Shape<cute::Int<TM>, cute::_64>;
    using EpilogueBuilt = typename cutlass::epilogue::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        Tile, Cluster,
        EpiTile,
        int32_t, int32_t,
        void, cutlass::layout::ColumnMajor, 16,
        int8_t, cutlass::layout::ColumnMajor, 16,
        cutlass::epilogue::TmaWarpSpecializedCooperative, Evt>::CollectiveOp;
    using Epilogue = typename PackedHeadEpilogue<EpilogueBuilt>::type;

    using Mainloop = typename cutlass::gemm::collective::CollectiveBuilder<
        cutlass::arch::Sm90, cutlass::arch::OpClassTensorOp,
        int8_t, cutlass::layout::RowMajor, 16,
        int8_t, cutlass::layout::ColumnMajor, 16,
        int32_t,
        Tile, Cluster,
        cutlass::gemm::collective::StageCountAutoCarveout<static_cast<int>(sizeof(typename Epilogue::SharedStorage))>,
        cutlass::gemm::KernelTmaWarpSpecializedCooperative>::CollectiveOp;
    static_assert(Mainloop::DispatchPolicy::Stages == 4, "fused head: same mainloop depth as the other layers");

    using Kernel = cutlass::gemm::kernel::GemmUniversal<cute::Shape<int, int, int, int>, Mainloop, Epilogue>;
    using Gemm = cutlass::gemm::device::GemmUniversalAdapter<Kernel>;

    static Gemm& op() {
        static Gemm g;
        return g;
    }

    // Layer (out x in weights w with permuted rows, pre-multiplied permuted bias) on x, head weights hw (32 x out,
    // row-major) accumulated into hacc; y is the layer's (unused) output buffer.
    static int bind(int out, int in, int rows, const int8_t* w, const int8_t* x, const uint32_t* bias, int8_t* y,
                    const int8_t* hw_ptr, int32_t* hacc, int sm_count, void* workspace, size_t workspace_bytes,
                    cudaStream_t stream) {
        using StrideA = typename Kernel::StrideA;
        using StrideB = typename Kernel::StrideB;
        using StrideD = typename Kernel::StrideD;
        StrideA sa = cutlass::make_cute_packed_stride(StrideA{}, cute::make_shape(out, in, 1));
        StrideB sb = cutlass::make_cute_packed_stride(StrideB{}, cute::make_shape(rows, in, 1));
        StrideD sd = cutlass::make_cute_packed_stride(StrideD{}, cute::make_shape(out, rows, 1));
        cutlass::KernelHardwareInfo hw;
        hw.device_id = 0;
        // Same persistent grid as FusedGemm::bind.
        const int tile_rows = out / TM;
        hw.sm_count = sm_count >= tile_rows ? sm_count / tile_rows * tile_rows : sm_count;
        typename Gemm::Arguments args{
            cutlass::gemm::GemmUniversalMode::kGemm,
            {out, rows, in, 1},
            {w, sa, x, sb},
            {{}, nullptr, sd, y, sd},
            hw};
        args.epilogue.thread = {
            {},                                                 // accumulator fetch
            {reinterpret_cast<const int32_t*>(bias), 0, {}},    // pre-multiplied bias column vector
            {}};                                                // u = acc * Q_MUL + bk
        args.epilogue.head_w = hw_ptr;
        args.epilogue.head_acc = hacc;
        args.epilogue.head_ld = out;
        if (Gemm::get_workspace_size(args) > workspace_bytes) return -1;
        if (op().can_implement(args) != cutlass::Status::kSuccess) return -1;
        if (op().initialize(args, workspace, stream) != cutlass::Status::kSuccess) return -1;
        return 0;
    }

    static int run(cudaStream_t stream) { return op().run(stream) == cutlass::Status::kSuccess ? 0 : -1; }
};

struct Variant {
    const char* name;
    int (*bind)(int, int, int, int, const int8_t*, const int8_t*, const uint32_t*, int8_t*, int, void*, size_t,
                cudaStream_t);
    int (*run)(int, cudaStream_t);
};

#define TPOW_VARIANT(TM, TN, TK, CM, CN, MS, ES)                                                  \
    Variant{#TM "x" #TN "x" #TK " c" #CM "x" #CN " " #MS,                                         \
            &FusedGemm<TM, TN, TK, CM, CN, cutlass::gemm::MS, cutlass::epilogue::ES>::bind,       \
            &FusedGemm<TM, TN, TK, CM, CN, cutlass::gemm::MS, cutlass::epilogue::ES>::run}

// One kernel configuration, chosen from full-length trials on a power-capped H100 (see
// memory/README.md): short timings inside tpow_init could not separate tile depths that differ
// by 16 % over a full trial.
const Variant kVariants[] = {
    TPOW_VARIANT(128, 256, 128, 1, 1, KernelTmaWarpSpecializedCooperative, TmaWarpSpecializedCooperative),
};
constexpr int kNumVariants = int(sizeof(kVariants) / sizeof(kVariants[0]));

// Batch sizes in units; index 0 is also the size of the all-cuBLASLt path. Set once in
// tpow_init from the SM count (pick_batch_units), before any plan or buffer depends on it.
int kBatchChoices[] = {8192};
constexpr int kNumBatchChoices = int(sizeof(kBatchChoices) / sizeof(kBatchChoices[0]));
constexpr int kMaxBatchUnits = 8448;
constexpr int kMinBatchUnits = 8192;  // 2^22 / 8192 = 512 batches per 2^22-unit trial: no ragged last batch

// A fused layer with `out` = 4,096 outputs and 16 U activation rows has (out / 128) x (16 U / 256)
// = 2 U output tiles, run by a persistent grid of one CTA per SM. When the tile count is not a
// multiple of the CTA count, the last wave of every fused layer keeps only a few SMs busy: 4,096
// units on 132 SMs is 8,192 tiles = 62.06 waves, executed as 63, so about 1.5 % of each fused layer
// is a nearly idle tail. Pick the smallest multiple of 16 units in [kMinBatchUnits, kMaxBatchUnits] with
// the smallest idle fraction in the last wave. With the persistent grid of 128 CTAs (132 SMs rounded down to a
// multiple of the 32 weight-tile rows), 8,192 units are 16,384 tiles = 128 whole waves, and 2^22 units are then
// exactly 512 batches (no partial last batch). Batches of 8,192 rows-of-16 also halve the per-batch fixed costs
// (launches, events, the head-sum clear) per unit against 4,224.
int pick_batch_units(int ctas, int out) {
    int best = kMinBatchUnits;
    double best_idle = 2.0;
    for (int u = kMinBatchUnits; u <= kMaxBatchUnits; u += 16) {
        const long tiles = long(out / 128) * long((16 * u + 255) / 256);
        const long waves = (tiles + ctas - 1) / ctas;
        const double idle = double(waves * ctas - tiles) / double(waves * ctas);
        if (idle < best_idle - 1e-9) {
            best_idle = idle;
            best = u;
        }
    }
    return best;
}
constexpr size_t kFusedWorkspaceBytes = 1u << 20;

// cnt += number of 16-byte groups where a and b differ.
__global__ void mismatch_kernel(const int8_t* __restrict__ a, const int8_t* __restrict__ b, uint64_t n16,
                                unsigned* cnt) {
    uint64_t i = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    if (i >= n16) return;
    uint4 va = reinterpret_cast<const uint4*>(a)[i];
    uint4 vb = reinterpret_cast<const uint4*>(b)[i];
    if (va.x != vb.x || va.y != vb.y || va.z != vb.z || va.w != vb.w) atomicAdd(cnt, 1u);
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LtGemm {
    cublasLtMatmulDesc_t op = nullptr;
    cublasLtMatrixLayout_t la = nullptr, lb = nullptr, lc = nullptr;
    cublasLtMatmulAlgo_t algo{};
};

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
    int8_t* wp = nullptr;     // fused layers: W with rows permuted (fused_operands_kernel)
    uint32_t* bkp = nullptr;  // fused layers: bias permuted the same way, times Q_MUL
    LtGemm lt[kNumBatchChoices];  // cuBLASLt plan per candidate batch size
};

struct State {
    tpow_params_t p{};
    int sm_count = 0;
    cudaStream_t stream = nullptr;
    cublasLtHandle_t lt = nullptr;
    void* workspace = nullptr;
    void* fused_ws = nullptr;
    std::vector<LayerDev> layers;
    int8_t* x0 = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    int8_t* ref[2] = {nullptr, nullptr};  // init-time comparison chain
    int32_t* c = nullptr;
    int32_t* hacc = nullptr;  // fused head: int32 head sums of one batch (zero between batches)
    int8_t* yh = nullptr;     // fused head on the side stream: head output bytes of one batch
    cudaStream_t side = nullptr;    // fused head: head requantisation, digests and digest copy-out
    cudaEvent_t ev_sums = nullptr;  // compute stream: head sums of the batch complete
    cudaEvent_t ev_clear = nullptr; // side stream: head sums read and cleared
    cudaEvent_t ev_side = nullptr;  // side stream: work issued so far complete
    int side_blocks = 0;            // SMs left free by the persistent GEMM grid (0: no side stream)
    int8_t* emb[2] = {nullptr, nullptr};          // pipelined path: embed outputs (ring of two batches)
    cudaEvent_t ev_emb[2] = {nullptr, nullptr};   // side stream: embed buffer s written
    cudaEvent_t ev_l1[2] = {nullptr, nullptr};    // compute stream: layer 1 finished reading embed buffer s
    cudaEvent_t ev_compute = nullptr;             // compute stream: work issued so far complete
    int emb_slot = 0;                             // buffer with the most recently issued embed
    uint64_t emb_unit = ~uint64_t(0);             // first unit of that batch
    bool pipe = false;                            // input PRG + embed one batch ahead on the side stream
    unsigned* cnt = nullptr;
    uint8_t* dig = nullptr;
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
    // selected configuration
    int bi = 0;            // index into kBatchChoices
    int units = 512;       // units per batch
    int rows = 0;          // rows per batch
    int variant = -1;      // index into kVariants, -1 = none
    bool fused[kFusedLayers] = {false, false, false, false, false};
    bool embed_k64 = false;  // layer 0 through tpow_embed.cuh instead of the fused GEMM
    bool digest512 = false;  // unit digests through tpow_digest.cuh instead of digest_kernel
    bool head_fused = false; // last hidden layer + head through HeadGemm + head_requant_kernel
} S;

int setup_layer_gemm(LayerDev& L, LtGemm& G, int rows) {
    tpow::GemmArgs g = tpow::layer_gemm_args(L.out, L.in, rows);
    CKB(cublasLtMatmulDescCreate(&G.op, CUBLAS_COMPUTE_32I, CUDA_R_32I));
    cublasOperation_t ta = g.transa ? CUBLAS_OP_T : CUBLAS_OP_N;
    cublasOperation_t tb = g.transb ? CUBLAS_OP_T : CUBLAS_OP_N;
    CKB(cublasLtMatmulDescSetAttribute(G.op, CUBLASLT_MATMUL_DESC_TRANSA, &ta, sizeof(ta)));
    CKB(cublasLtMatmulDescSetAttribute(G.op, CUBLASLT_MATMUL_DESC_TRANSB, &tb, sizeof(tb)));
    // Stored (pre-op) shapes, column-major: A is k x m (opA = T), B is k x n, C is m x n.
    CKB(cublasLtMatrixLayoutCreate(&G.la, CUDA_R_8I, g.k, g.m, g.lda));
    CKB(cublasLtMatrixLayoutCreate(&G.lb, CUDA_R_8I, g.k, g.n, g.ldb));
    CKB(cublasLtMatrixLayoutCreate(&G.lc, CUDA_R_32I, g.m, g.n, g.ldc));
    cublasLtMatmulPreference_t pref;
    CKB(cublasLtMatmulPreferenceCreate(&pref));
    size_t ws = kWorkspaceBytes;
    CKB(cublasLtMatmulPreferenceSetAttribute(pref, CUBLASLT_MATMUL_PREF_MAX_WORKSPACE_BYTES, &ws, sizeof(ws)));
    cublasLtMatmulHeuristicResult_t res[8];
    int found = 0;
    CKB(cublasLtMatmulAlgoGetHeuristic(S.lt, G.op, G.la, G.lb, G.lc, G.lc, pref, 8, res, &found));
    cublasLtMatmulPreferenceDestroy(pref);
    if (found == 0) {
        std::fprintf(stderr, "solver: no cuBLASLt int8 algorithm for m=%d n=%d k=%d\n", g.m, g.n, g.k);
        return -1;
    }
    G.algo = res[0].algo;
    return 0;
}

// y = q(W x + b) through cuBLASLt (int32 C in HBM) and the requant kernel.
int lt_layer(const LayerDev& L, int bi, const int8_t* x, int8_t* y) {
    const LtGemm& G = L.lt[bi];
    const int rows = kBatchChoices[bi] * int(S.p.m);
    const int32_t alpha = 1, beta = 0;  // int32 scale type: exact
    CKB(cublasLtMatmul(S.lt, G.op, &alpha, L.w, G.la, x, G.lb, &beta, S.c, G.lc, S.c, G.lc, &G.algo,
                       S.workspace, kWorkspaceBytes, S.stream));
    uint64_t n4 = uint64_t(rows) * L.out / 4;
    requant_kernel<<<unsigned((n4 + 255) / 256), 256, 0, S.stream>>>(S.c, L.b, y, n4, L.out);
    CK(cudaGetLastError());
    return 0;
}

int prg_fill(const SeedWords& sw, uint32_t stream, uint64_t first_block, uint64_t n_bytes, void* out) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    const tpow::PrgMidstate mid = tpow::make_prg_midstate(sw, stream);
    prg_fill_kernel<<<grid, 256, 0, S.stream>>>(mid, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

// wp / bkp of a fused layer from its w / b (same stream, after the weight fill).
int prepare_fused_operands(const LayerDev& L) {
    if (!L.wp) return 0;
    const uint64_t n = uint64_t(L.out) * uint64_t(L.in / 16);
    fused_operands_kernel<<<unsigned((n + 255) / 256), 256, 0, S.stream>>>(L.w, L.b, L.wp, L.bkp, uint32_t(L.out),
                                                                          uint32_t(L.in));
    CK(cudaGetLastError());
    return 0;
}

int fill_x0(const SeedWords& sw, uint64_t first_unit, int rows) {
    const uint64_t first_row = first_unit * S.p.m;
    return prg_fill(sw, tpow::STREAM_X, first_row * (S.p.e / 32), uint64_t(rows) * S.p.e, S.x0);
}

// Layer l reads layer_in(l) and writes act[l & 1].
const int8_t* layer_in(size_t l) { return l == 0 ? S.x0 : S.act[(l - 1) & 1]; }

// Full pipeline for one batch of S.units units starting at `first_unit`, selected configuration.
int compute_batch(const SeedWords& sw, const SeedBytes& sb, uint64_t first_unit) {
    const tpow_params_t& p = S.p;
    if (fill_x0(sw, first_unit, S.rows)) return -1;
    const size_t nl = S.layers.size();
    for (size_t l = 0; l < nl; ++l) {
        if (S.head_fused && l + 2 == nl) {
            // Last hidden layer and head (layer nl - 1) in one GEMM, then the head requantisation.
            if (S.side_blocks > 0) {
                // The previous batch's head sums are read and cleared; the requantisation and the digests of this
                // batch then run on the side stream while the compute stream goes on with the next batch.
                CK(cudaStreamWaitEvent(S.stream, S.ev_clear, 0));
                if (HeadGemm::run(S.stream)) return -1;
                CK(cudaEventRecord(S.ev_sums, S.stream));
                CK(cudaStreamWaitEvent(S.side, S.ev_sums, 0));
                head_requant_kernel<<<unsigned(S.side_blocks), 1024, 0, S.side>>>(S.hacc, S.layers[nl - 1].b, S.yh,
                                                                                uint32_t(S.rows));
                CK(cudaGetLastError());
                CK(cudaEventRecord(S.ev_clear, S.side));
                tpow_digest::launch_strided(sw, first_unit, uint32_t(S.units), S.yh, S.dig, S.side_blocks, S.side);
                CK(cudaGetLastError());
                return 0;
            }
            if (HeadGemm::run(S.stream)) return -1;
            head_requant_kernel<<<unsigned((S.rows + 255) / 256), 256, 0, S.stream>>>(S.hacc, S.layers[nl - 1].b,
                                                                                    S.act[(nl - 1) & 1],
                                                                                    uint32_t(S.rows));
            CK(cudaGetLastError());
            break;
        }
        if (l == 0 && S.embed_k64) {
            const LayerDev& L = S.layers[0];
            tpow_embed::launch(L.w, L.b, S.x0, S.act[0], S.rows, L.out, S.stream);
            CK(cudaGetLastError());
        } else if (l < size_t(kFusedLayers) && S.fused[l]) {
            if (kVariants[S.variant].run(int(l), S.stream)) return -1;
        } else {
            if (lt_layer(S.layers[l], S.bi, layer_in(l), S.act[l & 1])) return -1;
        }
    }
    // act[(nl - 1) & 1] holds rows x h head outputs, unit-major (m consecutive rows per unit).
    const int8_t* y = S.act[(nl - 1) & 1];
    if (S.digest512) {
        tpow_digest::launch(sw, first_unit, uint32_t(S.units), y, S.dig, S.stream);
    } else {
        digest_kernel<<<unsigned((S.units + 127) / 128), 128, 0, S.stream>>>(sb, first_unit, uint32_t(S.units), y,
                                                                             p.m * p.h, S.dig);
    }
    CK(cudaGetLastError());
    return 0;
}

// Stream on which the last batch's unit digests (S.dig) are complete, and the buffer with its head output bytes.
cudaStream_t out_stream() { return S.head_fused && S.side_blocks > 0 ? S.side : S.stream; }
const int8_t* head_out() { return S.head_fused && S.side_blocks > 0 ? S.yh : S.act[(S.layers.size() - 1) & 1]; }

// Pipelined path. Input PRG and embed of the batch starting at `unit` on the side stream, into the ring buffer that
// does not hold the most recently issued embed, after layer 1 has finished reading that buffer.
int side_embed(const SeedWords& sw, uint64_t unit) {
    const int t = S.emb_slot ^ 1;
    const LayerDev& L = S.layers[0];
    CK(cudaStreamWaitEvent(S.side, S.ev_l1[t], 0));
    prg_fill_strided_kernel<<<unsigned(S.side_blocks), 1024, 0, S.side>>>(
        tpow::make_prg_midstate(sw, tpow::STREAM_X), unit * S.p.m * (S.p.e / 32), uint64_t(S.rows) * S.p.e,
        reinterpret_cast<uint8_t*>(S.x0));
    CK(cudaGetLastError());
    tpow_embed::launch_side(L.w, L.b, S.x0, S.emb[t], S.rows, L.out, S.side_blocks, S.side);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.ev_emb[t], S.side));
    S.emb_slot = t;
    S.emb_unit = unit;
    return 0;
}

// First embed of a run: input PRG and embed on the full grid on the compute stream (the base path's kernels), after
// everything issued so far on both streams, into the ring buffer that does not hold the most recently issued embed.
// The side stream then waits for it: the next batch's input PRG on the side stream rewrites x0.
int prime_side(const SeedWords& sw, uint64_t unit) {
    const int t = S.emb_slot ^ 1;
    const LayerDev& L = S.layers[0];
    CK(cudaEventRecord(S.ev_side, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.ev_side, 0));
    if (fill_x0(sw, unit, S.rows)) return -1;
    tpow_embed::launch(L.w, L.b, S.x0, S.emb[t], S.rows, L.out, S.stream);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.ev_emb[t], S.stream));
    CK(cudaStreamWaitEvent(S.side, S.ev_emb[t], 0));
    S.emb_slot = t;
    S.emb_unit = unit;
    return 0;
}

// One batch of the pipelined path: the compute stream runs the hidden layers and the fused head of the batch starting
// at first_unit (its embed must be the most recently issued one); the side stream computes the embed of the batch
// starting at next_unit (if has_next), then the head requantisation and digests of this batch.
int compute_batch_pipe(const SeedWords& sw, uint64_t first_unit, bool has_next, uint64_t next_unit) {
    if (S.emb_unit != first_unit && prime_side(sw, first_unit)) return -1;
    const size_t nl = S.layers.size();
    const int s = S.emb_slot;
    CK(cudaStreamWaitEvent(S.stream, S.ev_emb[s], 0));
    if (kVariants[S.variant].run(kFusedLayers + s, S.stream)) return -1;
    CK(cudaEventRecord(S.ev_l1[s], S.stream));
    for (size_t l = 2; l + 2 < nl; ++l)
        if (kVariants[S.variant].run(int(l), S.stream)) return -1;
    if (has_next && side_embed(sw, next_unit)) return -1;
    CK(cudaStreamWaitEvent(S.stream, S.ev_clear, 0));
    if (HeadGemm::run(S.stream)) return -1;
    CK(cudaEventRecord(S.ev_sums, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.ev_sums, 0));
    // After the last batch of a run the compute stream is idle: its head requantisation and digests use every SM.
    const int blocks = has_next ? S.side_blocks : S.sm_count;
    head_requant_kernel<<<unsigned(blocks), 1024, 0, S.side>>>(S.hacc, S.layers[nl - 1].b, S.yh, uint32_t(S.rows));
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.ev_clear, S.side));
    tpow_digest::launch_strided(sw, first_unit, uint32_t(S.units), S.yh, S.dig, blocks, S.side);
    CK(cudaGetLastError());
    return 0;
}

// Compare every fused layer of variant v at batch choice bi with the cuBLASLt + requant chain on
// the same inputs. ok[l] = fused layer l is bit-identical. Returns nonzero on a CUDA error.
int check_variant(int v, int bi, const SeedWords& sw, bool ok[kFusedLayers]) {
    const int rows = kBatchChoices[bi] * int(S.p.m);
    const int nf = int(S.layers.size()) - 1 < kFusedLayers ? int(S.layers.size()) - 1 : kFusedLayers;
    for (int l = 0; l < kFusedLayers; ++l) ok[l] = false;
    if (fill_x0(sw, 0x123456789ull, rows)) return -1;
    for (int l = 0; l < nf; ++l) {
        const LayerDev& L = S.layers[l];
        const int8_t* ref_in = l == 0 ? S.x0 : S.ref[(l - 1) & 1];
        if (lt_layer(L, bi, ref_in, S.ref[l & 1])) return -1;
        // The fused layer reads the production buffer; give it the reference input so that
        // every layer is compared on identical operands.
        if (l > 0) CK(cudaMemcpyAsync(S.act[(l - 1) & 1], ref_in, size_t(rows) * L.in, cudaMemcpyDeviceToDevice, S.stream));
        CK(cudaMemsetAsync(S.act[l & 1], 0x5a, size_t(rows) * L.out, S.stream));
        bool launched = kVariants[v].bind(l, L.out, L.in, rows, L.wp, layer_in(l), L.bkp, S.act[l & 1], S.sm_count,
                                          S.fused_ws, kFusedWorkspaceBytes, S.stream) == 0 &&
                        kVariants[v].run(l, S.stream) == 0;
        if (!launched) {
            cudaGetLastError();
            continue;
        }
        CK(cudaMemsetAsync(S.cnt, 0, sizeof(unsigned), S.stream));
        uint64_t n16 = uint64_t(rows) * L.out / 16;
        mismatch_kernel<<<unsigned((n16 + 255) / 256), 256, 0, S.stream>>>(S.act[l & 1], S.ref[l & 1], n16, S.cnt);
        CK(cudaGetLastError());
        unsigned bad = 1;
        CK(cudaMemcpyAsync(&bad, S.cnt, sizeof(unsigned), cudaMemcpyDeviceToHost, S.stream));
        if (cudaStreamSynchronize(S.stream) != cudaSuccess) return -1;
        ok[l] = bad == 0;
    }
    return 0;
}

// Layer 0 through the selected configuration's path (fused GEMM or cuBLASLt + requant).
int run_layer0_selected() {
    if (S.fused[0]) return kVariants[S.variant].run(0, S.stream);
    return lt_layer(S.layers[0], S.bi, S.x0, S.act[0]);
}

// The e = 64 embed kernel (tpow_embed.cuh), for the selected batch size: compared bit for bit with
// the cuBLASLt + requant path on the init seed, then timed against the selected layer-0 path. It is
// used only if it agrees and is faster.
int select_embed(const SeedWords& sw) {
    S.embed_k64 = false;
    if (S.layers.size() < 2) return 0;
    const LayerDev& L = S.layers[0];
    if (!tpow_embed::supported(L.in, L.out, S.rows)) return 0;
    if (fill_x0(sw, 0x2468aceull, S.rows)) return -1;
    if (lt_layer(L, S.bi, S.x0, S.ref[0])) return -1;
    CK(cudaMemsetAsync(S.act[0], 0x5a, size_t(S.rows) * L.out, S.stream));
    tpow_embed::launch(L.w, L.b, S.x0, S.act[0], S.rows, L.out, S.stream);
    CK(cudaGetLastError());
    CK(cudaMemsetAsync(S.cnt, 0, sizeof(unsigned), S.stream));
    const uint64_t n16 = uint64_t(S.rows) * L.out / 16;
    mismatch_kernel<<<unsigned((n16 + 255) / 256), 256, 0, S.stream>>>(S.act[0], S.ref[0], n16, S.cnt);
    CK(cudaGetLastError());
    unsigned bad = 1;
    CK(cudaMemcpyAsync(&bad, S.cnt, sizeof(unsigned), cudaMemcpyDeviceToHost, S.stream));
    CK(cudaStreamSynchronize(S.stream));
    if (bad != 0) {
        std::fprintf(stderr, "solver: embed k64 kernel disagrees with the reference (%u groups)\n", bad);
        return 0;
    }
    cudaEvent_t e0, e1;
    CK(cudaEventCreate(&e0));
    CK(cudaEventCreate(&e1));
    float t_sel = 0.f, t_k64 = 0.f;
    const int reps = 20;
    for (int pass = 0; pass < 2; ++pass) {
        for (int k64 = 0; k64 < 2; ++k64) {
            CK(cudaEventRecord(e0, S.stream));
            for (int r = 0; r < reps; ++r) {
                if (k64) {
                    tpow_embed::launch(L.w, L.b, S.x0, S.act[0], S.rows, L.out, S.stream);
                    CK(cudaGetLastError());
                } else if (run_layer0_selected()) {
                    return -1;
                }
            }
            CK(cudaEventRecord(e1, S.stream));
            CK(cudaEventSynchronize(e1));
            float ms = 0.f;
            CK(cudaEventElapsedTime(&ms, e0, e1));
            if (pass == 1) (k64 ? t_k64 : t_sel) = ms * 1e3f / reps;
        }
    }
    cudaEventDestroy(e0);
    cudaEventDestroy(e1);
    S.embed_k64 = t_k64 < t_sel;
    std::fprintf(stderr, "solver: embed layer U=%d: k64 kernel %.1f us, selected path %.1f us -> %s\n", S.units,
                 t_k64, t_sel, S.embed_k64 ? "k64" : "selected");
    return 0;
}

// The word-wise digest kernel (tpow_digest.cuh): one batch on the init seed is digested by both kernels,
// and the word-wise one is used only if every digest agrees.
int select_digest(const SeedWords& sw, const SeedBytes& sb) {
    S.digest512 = false;
    const tpow_params_t& p = S.p;
    if (!tpow_digest::supported(p.m * p.h)) return 0;
    const uint64_t first = 0xfffffff0ull;  // unit indices cross 2^32 inside the batch
    if (compute_batch(sw, sb, first)) return -1;  // byte-wise digests -> S.dig
    const int8_t* y = S.act[(S.layers.size() - 1) & 1];
    uint8_t* dig2 = reinterpret_cast<uint8_t*>(S.ref[0]);
    tpow_digest::launch(sw, first, uint32_t(S.units), y, dig2, S.stream);
    CK(cudaGetLastError());
    CK(cudaMemsetAsync(S.cnt, 0, sizeof(unsigned), S.stream));
    const uint64_t n16 = uint64_t(S.units);
    mismatch_kernel<<<unsigned((n16 + 255) / 256), 256, 0, S.stream>>>(reinterpret_cast<const int8_t*>(S.dig),
                                                                       S.ref[0], n16, S.cnt);
    CK(cudaGetLastError());
    unsigned bad = 1;
    CK(cudaMemcpyAsync(&bad, S.cnt, sizeof(unsigned), cudaMemcpyDeviceToHost, S.stream));
    CK(cudaStreamSynchronize(S.stream));
    S.digest512 = bad == 0;
    if (!S.digest512) std::fprintf(stderr, "solver: word-wise digest disagrees (%u units)\n", bad);
    return 0;
}

// The fused head (HeadGemm + head_requant_kernel) for the selected configuration: one batch on the init seed goes
// through the unfused head (selected path for the last hidden layer, cuBLASLt head, requant_kernel) and through the
// fused head, and the fused head is used only if the head output bytes and the unit digests of both agree.
int select_head(const SeedWords& sw, const SeedBytes& sb) {
    S.head_fused = false;
    const tpow_params_t& p = S.p;
    const int nl = int(S.layers.size());
    const int hl = nl - 2;  // last hidden layer
    if (hl < 1 || hl >= kFusedLayers || !S.fused[hl] || p.h != 32 || p.m != 16 || S.rows % 256 != 0) return 0;
    if (!S.digest512) S.side_blocks = 0;  // the side stream runs the word-wise digest only
    const LayerDev& L = S.layers[hl];
    const LayerDev& H = S.layers[nl - 1];
    if (L.out % HeadGemm::TM != 0 || H.in != L.out || H.out != 32) return 0;
    if (HeadGemm::bind(L.out, L.in, S.rows, L.wp, layer_in(hl), L.bkp, S.act[hl & 1], H.w, S.hacc, S.sm_count,
                       S.fused_ws, kFusedWorkspaceBytes, S.stream)) {
        cudaGetLastError();
        std::fprintf(stderr, "solver: fused head not bound\n");
        return 0;
    }
    const uint64_t first = 0x5bd1e995ull;
    const size_t ybytes = size_t(S.rows) * p.h;
    if (compute_batch(sw, sb, first)) return -1;  // unfused head
    CK(cudaMemcpyAsync(S.ref[0], head_out(), ybytes, cudaMemcpyDeviceToDevice, S.stream));
    CK(cudaMemcpyAsync(S.ref[1], S.dig, size_t(S.units) * 16, cudaMemcpyDeviceToDevice, S.stream));
    S.head_fused = true;
    const int8_t* y = head_out();
    CK(cudaMemsetAsync(const_cast<int8_t*>(y), 0x5a, ybytes, S.stream));
    CK(cudaMemsetAsync(S.dig, 0x5a, size_t(S.units) * 16, S.stream));
    if (compute_batch(sw, sb, first)) {
        cudaGetLastError();
        S.head_fused = false;
        CK(cudaStreamSynchronize(S.side));
        CK(cudaStreamSynchronize(S.stream));
        CK(cudaMemsetAsync(S.hacc, 0, size_t(kMaxBatchUnits) * 512 * sizeof(int32_t), S.stream));
        std::fprintf(stderr, "solver: fused head failed to launch\n");
        return 0;
    }
    // Side-stream results before the comparison on the compute stream.
    CK(cudaEventRecord(S.ev_side, out_stream()));
    CK(cudaStreamWaitEvent(S.stream, S.ev_side, 0));
    CK(cudaMemsetAsync(S.cnt, 0, sizeof(unsigned), S.stream));
    const uint64_t n16y = ybytes / 16, n16d = uint64_t(S.units);
    mismatch_kernel<<<unsigned((n16y + 255) / 256), 256, 0, S.stream>>>(y, S.ref[0], n16y, S.cnt);
    CK(cudaGetLastError());
    mismatch_kernel<<<unsigned((n16d + 255) / 256), 256, 0, S.stream>>>(reinterpret_cast<const int8_t*>(S.dig),
                                                                         S.ref[1], n16d, S.cnt);
    CK(cudaGetLastError());
    unsigned bad = 1;
    CK(cudaMemcpyAsync(&bad, S.cnt, sizeof(unsigned), cudaMemcpyDeviceToHost, S.stream));
    CK(cudaStreamSynchronize(S.stream));
    S.head_fused = bad == 0;
    std::fprintf(stderr, "solver: fused head %s (%u differing 16-byte groups, %d side-stream blocks)\n",
                 S.head_fused ? "used" : "disagrees", bad, S.side_blocks);
    return 0;
}

// The pipelined path for the selected configuration: two consecutive batches go through compute_batch and through
// compute_batch_pipe (side-stream input PRG and embed, layer 1 from the ring buffers); the pipelined path is used
// only if the head output bytes and unit digests of both batches agree.
int select_pipe(const SeedWords& sw, const SeedBytes& sb) {
    S.pipe = false;
    const int nl = int(S.layers.size());
    const int hl = nl - 2;
    if (!S.head_fused || S.side_blocks <= 0 || !S.embed_k64 || hl < 2) return 0;
    for (int l = 1; l < hl; ++l)
        if (!S.fused[l]) return 0;
    const LayerDev& L0 = S.layers[0];
    const LayerDev& L1 = S.layers[1];
    if (!tpow_embed::supported(L0.in, L0.out, S.rows)) return 0;
    for (int t = 0; t < 2; ++t) {
        if (kVariants[S.variant].bind(kFusedLayers + t, L1.out, L1.in, S.rows, L1.wp, S.emb[t], L1.bkp, S.act[1],
                                      S.sm_count, S.fused_ws, kFusedWorkspaceBytes, S.stream)) {
            cudaGetLastError();
            std::fprintf(stderr, "solver: pipelined embed path not bound\n");
            return 0;
        }
    }
    const uint64_t first[2] = {0x6a09e667ull, 0x6a09e667ull + uint64_t(S.units)};
    const size_t ybytes = size_t(S.rows) * S.p.h, dbytes = size_t(S.units) * 16;
    for (int i = 0; i < 2; ++i) {  // reference
        if (compute_batch(sw, sb, first[i])) return -1;
        CK(cudaEventRecord(S.ev_side, out_stream()));
        CK(cudaStreamWaitEvent(S.stream, S.ev_side, 0));
        CK(cudaMemcpyAsync(S.ref[i], head_out(), ybytes, cudaMemcpyDeviceToDevice, S.stream));
        CK(cudaMemcpyAsync(S.ref[i] + ybytes, S.dig, dbytes, cudaMemcpyDeviceToDevice, S.stream));
    }
    CK(cudaMemsetAsync(S.cnt, 0, sizeof(unsigned), S.stream));
    if (prime_side(sw, first[0])) return -1;
    for (int i = 0; i < 2; ++i) {  // pipelined
        CK(cudaMemsetAsync(S.yh, 0x5a, ybytes, S.stream));
        CK(cudaMemsetAsync(S.dig, 0x5a, dbytes, S.stream));
        if (compute_batch_pipe(sw, first[i], i == 0, first[1])) {
            cudaGetLastError();
            CK(cudaStreamSynchronize(S.side));
            CK(cudaStreamSynchronize(S.stream));
            std::fprintf(stderr, "solver: pipelined embed path failed to launch\n");
            return 0;
        }
        CK(cudaEventRecord(S.ev_side, S.side));
        CK(cudaStreamWaitEvent(S.stream, S.ev_side, 0));
        mismatch_kernel<<<unsigned((ybytes / 16 + 255) / 256), 256, 0, S.stream>>>(S.yh, S.ref[i], ybytes / 16,
                                                                                    S.cnt);
        CK(cudaGetLastError());
        mismatch_kernel<<<unsigned((dbytes / 16 + 255) / 256), 256, 0, S.stream>>>(
            reinterpret_cast<const int8_t*>(S.dig), S.ref[i] + ybytes, dbytes / 16, S.cnt);
        CK(cudaGetLastError());
    }
    unsigned bad = 1;
    CK(cudaMemcpyAsync(&bad, S.cnt, sizeof(unsigned), cudaMemcpyDeviceToHost, S.stream));
    CK(cudaStreamSynchronize(S.stream));
    CK(cudaStreamSynchronize(S.side));
    S.pipe = bad == 0;
    std::fprintf(stderr, "solver: pipelined embed path %s (%u differing 16-byte groups over two batches)\n",
                 S.pipe ? "used" : "disagrees", bad);
    return 0;
}

// Make (v, bi, ok) the selected configuration and bind its fused layers. v < 0: cuBLASLt only.
int select_config(int v, int bi, const bool ok[kFusedLayers]) {
    S.variant = v;
    S.bi = bi;
    S.units = kBatchChoices[bi];
    S.rows = S.units * int(S.p.m);
    for (int l = 0; l < kFusedLayers; ++l) {
        S.fused[l] = v >= 0 && ok[l] && l + 1 < int(S.layers.size());
        if (!S.fused[l]) continue;
        const LayerDev& L = S.layers[l];
        if (kVariants[v].bind(l, L.out, L.in, S.rows, L.wp, layer_in(l), L.bkp, S.act[l & 1], S.sm_count, S.fused_ws,
                              kFusedWorkspaceBytes, S.stream))
            return -1;
    }
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e % 32 || p.d % 64 || p.h % 16) return -1;
    const size_t max_rows = size_t(kMaxBatchUnits) * p.m;
    CK(cudaSetDevice(0));
    CK(cudaDeviceGetAttribute(&S.sm_count, cudaDevAttrMultiProcessorCount, 0));
    {   // the fused GEMMs run a persistent grid of sm_count rounded down to a multiple of the d / 128 weight-tile rows
        // (FusedGemm::bind / HeadGemm::bind); pick the batch for that grid, not for the raw SM count
        const int tile_rows = int(p.d) / 128;
        const int grid = (tile_rows > 0 && S.sm_count >= tile_rows) ? S.sm_count / tile_rows * tile_rows : S.sm_count;
        kBatchChoices[0] = pick_batch_units(grid, int(p.d));
    }
    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.side, cudaStreamNonBlocking));
    CK(cudaEventCreateWithFlags(&S.ev_sums, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.ev_clear, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.ev_side, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.ev_compute, cudaEventDisableTiming));
    for (int i = 0; i < 2; ++i) {
        CK(cudaEventCreateWithFlags(&S.ev_emb[i], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.ev_l1[i], cudaEventDisableTiming));
    }
    {
        // SMs that the persistent GEMM grid (FusedGemm::bind, HeadGemm::bind) leaves free.
        const int tile_rows = int(p.d) / HeadGemm::TM;
        const int grid = tile_rows > 0 && S.sm_count >= tile_rows ? S.sm_count / tile_rows * tile_rows : S.sm_count;
        S.side_blocks = S.sm_count - grid;
    }
    CKB(cublasLtCreate(&S.lt));
    CK(cudaMalloc(&S.workspace, kWorkspaceBytes));
    CK(cudaMalloc(&S.fused_ws, kFusedWorkspaceBytes));
    const int nl = int(p.hidden_layers) + 2;
    S.layers.resize(nl);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        if (l < kFusedLayers && l + 1 < nl) {
            CK(cudaMalloc(&L.wp, size_t(L.out) * L.in));
            CK(cudaMalloc(&L.bkp, size_t(L.out) * 4));
        }
        for (int bi = 0; bi < kNumBatchChoices; ++bi)
            if (setup_layer_gemm(L, L.lt[bi], kBatchChoices[bi] * int(p.m))) return -1;
    }
    CK(cudaMalloc(&S.x0, max_rows * p.e));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMalloc(&S.act[i], max_rows * p.d));
        CK(cudaMalloc(&S.ref[i], max_rows * p.d));
    }
    CK(cudaMalloc(&S.c, max_rows * p.d * 4));
    CK(cudaMalloc(&S.hacc, size_t(kMaxBatchUnits) * 512 * sizeof(int32_t)));
    CK(cudaMalloc(&S.yh, size_t(kMaxBatchUnits) * 512));
    for (int i = 0; i < 2; ++i) CK(cudaMalloc(&S.emb[i], max_rows * p.d));
    CK(cudaMemsetAsync(S.hacc, 0, size_t(kMaxBatchUnits) * 512 * sizeof(int32_t), S.stream));
    CK(cudaMalloc(&S.cnt, sizeof(unsigned)));
    CK(cudaMalloc(&S.dig, size_t(kMaxBatchUnits) * 16));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kMaxBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming));
    }
    // Untimed set-up with an arbitrary seed: loads kernels, primes cuBLASLt, checks and times
    // the candidate configurations.
    uint8_t warm[32];
    for (int i = 0; i < 32; ++i) warm[i] = uint8_t(0xa5 ^ (i * 29));
    SeedWords sw = tpow::seed_words(warm);
    SeedBytes sb;
    std::memcpy(sb.b, warm, 32);
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b)) return -1;
        if (prepare_fused_operands(L)) return -1;
    }
    CK(cudaStreamSynchronize(S.stream));

    const bool none[kFusedLayers] = {false, false, false, false, false};
    int best_v = -1, best_bi = 0;
    bool best_ok[kFusedLayers] = {false, false, false, false, false};
    double best_t = 1e300;  // seconds per unit
    const bool can_fuse = nl - 1 <= kFusedLayers;
    for (int v = 0; can_fuse && v < kNumVariants; ++v) {
        for (int bi = 0; bi < kNumBatchChoices; ++bi) {
            bool ok[kFusedLayers];
            if (check_variant(v, bi, sw, ok)) return -1;
            int n_ok = 0;
            for (int l = 0; l < kFusedLayers; ++l) n_ok += ok[l];
            if (n_ok == 0) continue;
            if (select_config(v, bi, ok)) return -1;
            // One untimed batch, then time a fixed amount of work (kMaxBatchUnits units).
            if (compute_batch(sw, sb, 7)) return -1;
            CK(cudaStreamSynchronize(S.stream));
            const int reps = kMaxBatchUnits / S.units;
            auto t0 = std::chrono::steady_clock::now();
            for (int r = 0; r < reps; ++r)
                if (compute_batch(sw, sb, 7 + uint64_t(r) * S.units)) return -1;
            CK(cudaStreamSynchronize(S.stream));
            double t = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count() /
                       double(reps * S.units);
            std::fprintf(stderr, "solver: %s U=%d fused=%d/%d %.3f us/unit\n", kVariants[v].name, S.units, n_ok,
                         nl - 1, t * 1e6);
            if (t < best_t) {
                best_t = t;
                best_v = v;
                best_bi = bi;
                for (int l = 0; l < kFusedLayers; ++l) best_ok[l] = ok[l];
            }
        }
    }
    if (select_config(best_v, best_bi, best_v >= 0 ? best_ok : none)) return -1;
    if (select_embed(sw)) return -1;
    if (select_digest(sw, sb)) return -1;
    if (select_head(sw, sb)) return -1;
    if (select_pipe(sw, sb)) return -1;
    if (compute_batch(sw, sb, 0)) return -1;
    CK(cudaStreamSynchronize(S.stream));
    CK(cudaStreamSynchronize(S.side));
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    SeedWords sw = tpow::seed_words(seed);
    SeedBytes sb;
    std::memcpy(sb.b, seed, 32);
    // Seed-dependent weights and biases (inside the timed window).
    for (size_t l = 0; l < S.layers.size(); ++l) {
        LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(uint32_t(l)), 0, uint64_t(L.out) * L.in, L.w)) return -1;
        if (prg_fill(sw, tpow::stream_b(uint32_t(l)), 0, uint64_t(L.out) * 4, L.b)) return -1;
        if (prepare_fused_operands(L)) return -1;
    }
    const uint64_t U = uint64_t(S.units);
    const uint64_t n_batches = (n_units + U - 1) / U;
    if (S.pipe && n_batches > 0 && prime_side(sw, first_unit)) return -1;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            // Full batches only; units beyond n are computed and discarded.
            const uint64_t unit = first_unit + b * U;
            if (S.pipe) {
                if (compute_batch_pipe(sw, unit, b + 1 < n_batches, unit + U)) return -1;
            } else if (compute_batch(sw, sb, unit)) {
                return -1;
            }
            CK(cudaMemcpyAsync(S.hdig[b & 1], S.dig, size_t(U) * 16, cudaMemcpyDeviceToHost, out_stream()));
            CK(cudaEventRecord(S.done[b & 1], out_stream()));
        }
        if (b > 0) {
            // Emit the previous batch while the GPU works on this one.
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t k = n_units - pb * U;
            if (k > U) k = U;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}
