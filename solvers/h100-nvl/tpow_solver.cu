// TPoW-v1 for Hopper sm_90a.
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdio>
#include <utility>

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

namespace {

using tpow::SeedWords;

// Split the rows between two independent grids. Larger clusters share
// both operands. On H100 NVL seven 16-block clusters fit at once.
// Ten two-block clusters can run on the other 20 SMs. Both grids
// cover whole row pairs, each spanning 16 output channel tiles.
constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRows = kMainTiles / 16 * 192;
constexpr int kRows = kMainRows + kSideTiles / 16 * 192;
// Amortize SHA launches over several grids. Each grid consumes an
// independent group of rows and leaves its 32-byte outputs in order.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * (kRows / 16);
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kSideBlocks % 2 == 0);

// ── kernels ──────────────────────────────────────────────────────────────────

// Encode the fixed allocations once. Tile width in K is always 128 bytes.
int make_map(CUtensorMap* map, int8_t* src, unsigned rows, unsigned tile_rows, unsigned width = 4096) {
    cuuint64_t dims[] = {width, rows};
    cuuint64_t stride[] = {width};
    cuuint32_t box[] = {128, tile_rows}, step[] = {1, 1};
    // Versioned driver entry lookup, the call the pinned CUTLASS host adapter makes on CUDA >= 12.5.
    void* fn = nullptr;
    CK(cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault));
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    if (!encode || encode(map, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, src, dims, stride, box, step,
                          CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_128B,
                          CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE)
                       != CUDA_SUCCESS) return -1;
    return 0;
}

__device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ void load_tile(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes "
                 "[%0], [%1, {%2, %3}], [%4];"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar) : "memory");
}

// Prefer eviction of streaming activations. One hidden weight matrix
// is only 16 MiB and its panels are reused across many more row groups.
__device__ __forceinline__ void load_activation(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "l"(policy) : "memory");
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    // K-major, 128 B swizzle, eight rows between core matrices. Offsets in units of 16 B.
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

template<size_t... I>
__device__ __forceinline__ void mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
    if constexpr (sizeof...(I) == 128) MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
    else MMA_64x32x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y) {
    int tid = threadIdx.x;
    // The bias pointer starts at the tile. A group of four lanes covers two rows, in byte pairs spaced eight
    // columns apart. Permute every 64 columns so each lane can store a
    // uint4. Map logical pair (4*j + lane) to physical pair (8*lane + j).
    // Weight PRG applies this same permutation to the next layer's K axis.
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
            // Lay out a whole panel of 128 channels across all rows.
            // TMA can then fetch each slab without a 4096-byte stride.
            int channel = col + g * 64;
            int panel_row = (channel / 128) * kRows + r + 8 * i;
            int8_t* dst = y + panel_row * 128 + channel % 128 + lane * 16;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

// K=64 embed. There are just two MMAs, so a single warpgroup
// cooperatively stages its inputs and weights with 16-byte copies.
__global__ void __launch_bounds__(128) embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                             const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    __shared__ __align__(1024) unsigned char storage[(64 + 256) * 64];
    unsigned base = __cvta_generic_to_shared(storage);
    int tid = threadIdx.x;
    int row = blockIdx.x / 16 * 64;
    int col = blockIdx.x % 16 * 256;
    int offset = 16 * tid;
    int swizzled = offset ^ ((offset >> 3) & 48);
    #pragma unroll
    for (int i = 0; i < 10; ++i) {
        const int8_t* src = i < 2 ? x + row * 64 + i * 2048 : w + col * 64 + (i - 2) * 2048;
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                     :: "r"(base + swizzled + i * 2048), "l"(src + offset) : "memory");
    }
    asm volatile("cp.async.commit_group; cp.async.wait_group 0; fence.proxy.async.shared::cta;" ::: "memory");
    __syncthreads();
    uint64_t a = (2ull << 62) | (32ull << 32) | (1ull << 16) | (base >> 4);
    uint64_t b = a + 4096 / 16;
    uint32_t c[128] = {};
    cute::warpgroup_arrive();
    mma(a, b, c, false, std::make_index_sequence<128>{});
    mma(a + 2, b + 2, c, true, std::make_index_sequence<128>{});
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& v : c) cute::warpgroup_fence_operand(v);
    epilogue(c, row, col, bias + col, y);
}

__device__ __forceinline__ void multicast(unsigned dst, const CUtensorMap* map, int k, int row,
                                          unsigned bar, uint16_t mask, bool weight) {
    uint64_t policy;
    if (weight) asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    else asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "h"(mask), "l"(policy) : "memory");
}

// A block consumes a stage from every producer in its cluster row
// or column. Notify each of those producers exactly once per warpgroup.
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

// Offset each partial sum to reduce high-bit changes on random data.
// The scaled bias cancels the offset exactly, even in the worst case.
constexpr uint32_t kOffset = 1376256;
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kPanelBytes = (192 + 256) * 128;
constexpr int kStageBytes = kPanelBytes * 2;
// Follow the ring and its four barriers with one 256-channel bias tile.
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kBiasBytes = 256 * sizeof(uint32_t);
constexpr int kSmem = kBiasOffset + kBiasBytes;

// Each of M x N blocks computes a 192 x 256 tile. The first
// warpgroup queues transfers one double stage ahead for all three consumers.
template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const __grid_constant__ CUtensorMap x,
       const __grid_constant__ CUtensorMap w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(M == 2 && (N == 1 || N == 8));
    constexpr int kTiles = N == 1 ? kSideTiles : kMainTiles;
    constexpr int kFirstRow = N == 1 ? kMainRows : 0;
    constexpr int kXPart = 96;
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const int tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    // Each stage receives the complete activation and weight slabs.
    // W-only sources need acknowledgements only from the column.
    // X sources also need the rest of the row.
    int consumers = blockIdx.x / M % N < 4 ? M + N - 1 : M;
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

    // The cluster rank is (tile % M, tile / M % N) since both grid sizes
    // are multiples of M*N. Ranks with common r need the same X, and
    // ranks with common c need the same W. All use the same K phase.
    // 16 K stages wrap the two-slot ring eight times, so phase parity
    // repeats on the next tile. On the first tile only, the ring starts empty.
    auto issue = [&](int tile, int t) {
        if (tid == 0 && tile < kTiles) {
            const int row = kFirstRow + (tile / (16 * M) * M + tile % M) * 192;
            const int col = (tile / M) % 16 * 256;
            int s = t % kStages;
            unsigned dst = base + s * kStageBytes;
            unsigned bar = ready + 8 * s;
            if (tile != blockIdx.x || t >= kStages) {
                wait_stage(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            }
            // On the first reuse of slot 0, all three warpgroups have
            // finished stage 0 of this tile. The preceding epilogue has
            // therefore released the shared bias array. Include its new
            // contents in the same ready barrier as the two panels.
            const bool fetch_bias = t == kStages;
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(kStageBytes + (fetch_bias ? kBiasBytes : 0)) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(unsigned(__cvta_generic_to_shared(cached))),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            // Rotate by 8 panels per row pair. Both operands use the
            // same cyclic order of all 16 consecutive panel pairs.
            int panel = (2 * t + (tile / (16 * M)) * 8) % 32;
            const int r = blockIdx.x % M, c = blockIdx.x / M % N;
            if constexpr (N == 1) {
                load_activation(dst, &x, 0, panel * kRows + row, bar);
                load_activation(dst + kPanelBytes, &x, 0, (panel + 1) * kRows + row, bar);
            } else {
                // Use 2 source blocks for each 128-byte activation panel.
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                if (c < 4) {
                    int half = c / 2, offset = c % 2 * kXPart;
                    multicast(dst + half * kPanelBytes + offset * 128, &x, 0,
                              (panel + half) * kRows + row + offset, bar, rowMask << r, false);
                }
            }
            // Each pair splits W along K. Rank r sends all 256
            // columns of panel r to both members of the pair.
            multicast(dst + r * kPanelBytes + 192 * 128, &w, 0,
                      (panel + r) * 4096 + col, bar, ((1u << M) - 1) << (M * c), true);
        }
    };
    issue(blockIdx.x, 0);

    for (int tile = blockIdx.x; tile < kTiles; tile += gridDim.x) {
        const int row = kFirstRow + (tile / (16 * M) * M + tile % M) * 192;
        const int col = (tile / M) % 16 * 256;
        uint32_t c[128];
        #pragma unroll
        for (auto& v : c) v = kOffset;
        const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
        #pragma unroll 4
        for (int t = 0; t < 16; ++t) {
            int s = t % kStages;
            unsigned addr = base + s * kStageBytes;
            issue(tile + ((t + 1) / 16) * gridDim.x, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = addr + i * kPanelBytes;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(descriptor(slab + wg * 64 * 128 + j * 32),
                        descriptor(slab + 192 * 128 + j * 32), c, true,
                        std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            release_stage<M, N>(empty + 8 * s);
        }
        epilogue(c, row, col, cached, y);
        // Order every lane's bias reads before the next asynchronous
        // overwrite. The lanes signaling the next slot-0 release wait
        // for their own warpgroup, leaving the other two free to advance.
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// The last projection has just 32 channels. Keep multiple CTAs resident
// for bandwidth and store the byte pairs directly in digest order.
constexpr int kHeadStage = (64 + 32) * 128;
constexpr int kHeadSmem = 3 * (kHeadStage + 16);
__global__ void __launch_bounds__(160, 6) head(const __grid_constant__ CUtensorMap x,
                                                const __grid_constant__ CUtensorMap w,
                                                const uint32_t* __restrict__ bias,
                                                int8_t* __restrict__ y) {
    extern __shared__ __align__(1024) unsigned char storage[];
    unsigned base = __cvta_generic_to_shared(storage);
    unsigned ready = base + 3 * kHeadStage, empty = ready + 24;
    int tid = threadIdx.x;
    int row = blockIdx.x * 64;
    if (tid == 128) {
        #pragma unroll
        for (int s = 0; s < 3; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(empty + s * 8));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    __syncthreads();
    if (tid >= 128) {
        if (tid == 128) {
            #pragma unroll 3
            for (int t = 0; t < 32; ++t) {
                unsigned bar = ready + 8 * (t % 3);
                unsigned addr = base + (t % 3) * kHeadStage;
                if (t >= 3) wait_stage(empty + 8 * (t % 3), (t / 3 - 1) & 1);
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                             :: "r"(bar), "r"(kHeadStage) : "memory");
                load_tile(addr, &x, 0, t * kRows + row, bar);
                load_tile(addr + 64 * 128, &w, t * 128, 0, bar);
            }
        }
        return;
    }
    uint32_t c[16] = {};
    #pragma unroll 3
    for (int t = 0; t < 32; ++t) {
        unsigned addr = base + (t % 3) * kHeadStage;
        wait_stage(ready + 8 * (t % 3), (t / 3) & 1);
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        cute::warpgroup_arrive();
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            mma(descriptor(addr + j * 32), descriptor(addr + 64 * 128 + j * 32),
                c, t || j, std::make_index_sequence<16>{});
        }
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& v : c) cute::warpgroup_fence_operand(v);
        if (tid == 0) {
            asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                         :: "r"(empty + 8 * (t % 3)) : "memory");
        }
    }
    int r = row + tid / 32 * 16 + (tid & 31) / 4;
    #pragma unroll
    for (int j = 0; j < 4; ++j) {
        int col = 8 * j + 2 * (tid % 4);
        uint2 b = *reinterpret_cast<const uint2*>(bias + col);
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            int p = 4 * j + i * 2;
            uint32_t v = __byte_perm(c[p] * tpow::Q_MUL + b.x, c[p+1] * tpow::Q_MUL + b.y, 0x7373);
            *reinterpret_cast<uint16_t*>(y + (r + 8 * i) * 32 + col) = uint16_t(v);
        }
    }
}


// All v1 PRG requests consist of whole, aligned 32-byte blocks.
__global__ void prg_fill_kernel(SeedWords seed, uint32_t stream, uint64_t first_block,
                                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    uint64_t counter = blk;
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        // Store each 128-column K panel contiguously, indexing PRG in logical row order.
        counter = (blk / 4 % 4096) * 128 + (blk / (4 * 4096)) * 4 + blk % 4;
    }
    tpow::prg_block(seed, stream, first_block + counter, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        // Pre-scale so the epilogue needs just one low-32-bit IMAD per byte.
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(5)) {
        // Pair two PRG blocks into the 64-column order used in epilogue().
        uint32_t packed[8];
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            packed[4*i]   = __byte_perm(w[i], w[2+i], 0x5410);
            packed[4*i+1] = __byte_perm(w[4+i], w[6+i], 0x5410);
            packed[4*i+2] = __byte_perm(w[i], w[2+i], 0x7632);
            packed[4*i+3] = __byte_perm(w[4+i], w[6+i], 0x7632);
        }
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            uint2 z = make_uint2(packed[2*i], packed[2*i+1]);
            reinterpret_cast<uint2*>(out + (off & ~uint64_t(63)))[2*i + (blk & 1)] = z;
        }
        return;
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// Nine complete blocks including padding. Consume head output as aligned
// words, with the first 16 and last 48 bytes straddling the full blocks.
__global__ void digest_kernel(SeedWords seed, uint64_t first_unit, uint32_t units,
                              const int8_t* __restrict__ y, uint8_t* __restrict__ out) {
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= units) return;
    uint64_t u = first_unit + i;
    const uint32_t* p = reinterpret_cast<const uint32_t*>(y) + i * 128;
    uint32_t state[8];
    tpow::sha256_iv(state);
    #pragma unroll 1
    for (int block = 0; block < 9; ++block) {
        uint32_t m[16];
        if (block == 0) {
            m[0] = 0x74706f77;
            m[1] = 0x2f763144;
            #pragma unroll
            for (int j = 0; j < 8; ++j) m[2+j] = seed.w[j];
            m[10] = tpow::bswap32(uint32_t(u));
            m[11] = tpow::bswap32(uint32_t(u >> 32));
            #pragma unroll
            for (int j = 0; j < 4; ++j) m[12+j] = tpow::bswap32(p[j]);
        } else if (block == 8) {
            #pragma unroll
            for (int j = 0; j < 12; ++j) m[j] = tpow::bswap32(p[116+j]);
            m[12] = 0x80000000u;
            m[13] = m[14] = 0;
            m[15] = 560 * 8;
        } else {
            #pragma unroll
            for (int j = 0; j < 16; ++j) m[j] = tpow::bswap32(p[16*block-12+j]);
        }
        tpow::sha256_compress(state, m);
    }
    reinterpret_cast<uint4*>(out)[i] = make_uint4(tpow::bswap32(state[0]), tpow::bswap32(state[1]),
                                                   tpow::bswap32(state[2]), tpow::bswap32(state[3]));
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    tpow_params_t p{};
    CUtensorMap head_x, head_w;
    CUtensorMap main_x[2], side_x[2], wmap[4];
    cudaStream_t side = nullptr;
    cudaEvent_t input_ready, side_done, launched;
    cudaStream_t stream = nullptr;
    LayerDev layers[6];
    int8_t* headOut = nullptr;
    int8_t* x0 = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    uint8_t* ddig[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

int prg_fill(const SeedWords& sw, uint32_t stream, uint64_t first_block, uint64_t n_bytes, void* out) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    prg_fill_kernel<<<grid, 256, 0, S.stream>>>(sw, stream, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int make_model(const SeedWords& sw) {
    for (unsigned l = 0; l < 6; ++l) {
        const LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b)) return -1;
    }
    return 0;
}

// Tail batches only generate and hash valid rows. Padding rows in the
// fixed GEMM grid are independent and were initialized during warm-up.
int compute_batch(const SeedWords& sw, uint64_t first_unit, int slot = 0, unsigned valid = kBatchUnits) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0)) return -1;
    for (unsigned off = 0; off < valid; off += kRows / 16) {
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(S.x0 + off * 1024, S.layers[0].w, S.layers[0].b, S.act[0]);
        CK(cudaGetLastError());
        for (int j = 0; j < 4; ++j) {
            // The two grids read the same layer and write disjoint rows.
            // Establish the input dependency explicitly. The launch event
            // only helps schedule the larger clusters first. Correctness is
            // independent of concurrency, and both grids join before reuse.
            CK(cudaEventRecord(S.input_ready, S.stream));
            CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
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
            CK(cudaLaunchKernelEx(&cfg, hidden<2, 8>, S.main_x[j & 1], S.wmap[j],
                                  S.layers[j + 1].b, S.act[1 - (j & 1)]));
            CK(cudaStreamWaitEvent(S.side, S.launched, 0));
            hidden<2, 1><<<kSideBlocks, 384, kSmem, S.side>>>(
                S.side_x[j & 1], S.wmap[j], S.layers[j + 1].b, S.act[1 - (j & 1)]);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
        }
        head<<<kRows / 64, 160, kHeadSmem, S.stream>>>(S.head_x, S.head_w, S.layers[5].b, S.headOut + off * 512);
        CK(cudaGetLastError());
    }
    // Digests go to device memory and are copied out in stream order: a kernel never writes host memory.
    digest_kernel<<<(valid + 31) / 32, 32, 0, S.stream>>>(sw, first_unit, valid, S.headOut, S.ddig[slot]);
    CK(cudaGetLastError());
    CK(cudaMemcpyAsync(S.hdig[slot], S.ddig[slot], size_t(valid) * 16, cudaMemcpyDeviceToHost, S.stream));
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    CK(cudaSetDevice(0));
    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.headOut, size_t(kBatchUnits) * 512));
    CK(cudaMalloc(&S.x0, size_t(kBatchUnits) * 1024));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaMalloc(&S.ddig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming));
    }
    CK(cudaFuncSetAttribute(head, cudaFuncAttributeMaxDynamicSharedMemorySize, kHeadSmem));
    CK(cudaFuncSetAttribute(hidden<2, 1>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaStreamCreateWithFlags(&S.side, cudaStreamNonBlocking));
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));
    // A 2 x 8 cluster requires the Hopper opt-in above the portable limit.
    CK(cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1));
    CK(cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    for (int i = 0; i < 2; ++i) {
        if (make_map(&S.main_x[i], S.act[i], kRows * 32, 96, 128)) return -1;
        if (make_map(&S.side_x[i], S.act[i], kRows * 32, 192, 128)) return -1;
    }
    for (int i = 0; i < 4; ++i) {
        if (make_map(&S.wmap[i], S.layers[i + 1].w, 4096 * 32, 256, 128)) return -1;
    }

    if (make_map(&S.head_x, S.act[0], kRows * 32, 64, 128)) return -1;
    if (make_map(&S.head_w, S.layers[5].w, 32, 32)) return -1;
    // Load kernels and initialize all rows with a disposable seed.
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    if (make_model(sw) || compute_batch(sw, 0)) return -1;
    CK(cudaStreamSynchronize(S.stream));
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit >= limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    // All model data are regenerated from this RUN's seed.
    if (make_model(sw)) return -1;

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            uint64_t remaining = n_units - b * kBatchUnits;
            unsigned valid = remaining < kBatchUnits ? unsigned(remaining) : kBatchUnits;
            if (compute_batch(sw, first_unit + b * kBatchUnits, b & 1, valid)) return -1;
            CK(cudaEventRecord(S.done[b & 1], S.stream));
        }
        if (b > 0) {
            // Emit the previous batch while the GPU works on this one.
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t k = n_units - pb * kBatchUnits;
            if (k > kBatchUnits) k = kBatchUnits;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}
