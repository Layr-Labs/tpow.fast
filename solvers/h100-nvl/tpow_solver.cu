// Derived from the 84da8b30 nine-page solver by 0x471.
// Each of the main and middle four-row clusters owns the same
// weight column for every tile in a full grid. Number those
// transfers in one sequence. The first four side pairs
// finish columns 14 and 15. See the accompanying notes.
// In each column of a full 4x4 cluster the first two
// rows send weights on even slots and the last two on odd.
// Select which clusters share inputs using warm activations.
// The input product retires each 256 columns in two halves.
// Weight halves share a single 64 KiB source segment.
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
#include "amx.h"
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "weight_order.cuh"
#include "schedule.cuh"
#include "flow.cuh"

#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1
#endif
#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
#endif

#ifndef TPOW_HEAD_RED
#define TPOW_HEAD_RED 0
#endif
#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1
#endif
#ifndef TPOW_HEAD_WGMMA
#define TPOW_HEAD_WGMMA (!TPOW_HEAD_RED)
#endif
#ifndef TPOW_HEAD_UBLK_DEFER
#define TPOW_HEAD_UBLK_DEFER 1
#endif
#ifndef TPOW_KOFF_DUAL
#define TPOW_KOFF_DUAL 1
#endif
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

static_assert(!TPOW_HEAD_WGMMA || !TPOW_HEAD_RED);

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;

// 8 layer-batched sub-grids of 128 tiles/CTA (202,752 rows = 12,672 units, 24.75 MiB L2-resident S.part)
// per 101,376-unit bundle over a 9-page (K + 1) in-place activation ring.
constexpr int kBundle = 1024 / kTilesPerBlock;
static_assert(kBundle >= 1 && kBundle * kTilesPerBlock == 1024);
constexpr int kPages = kBundle + 1;
constexpr unsigned kGridUnits = kRows / 16u;               // 12,672 units/sub-grid
constexpr unsigned kBatchUnits = kBundle * kGridUnits;     // 101,376 units/bundle
constexpr int kSlots = 2;
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

[[maybe_unused]] __device__ __forceinline__ uint64_t descriptor(unsigned start) {
    // K-major, 128 B swizzle, eight rows between core matrices. Offsets in units of 16 B.
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

template<size_t... I>
__device__ __forceinline__ void mma(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x256x32_S32S8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x256x32_S32S8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

// Low-Hamming 2-bit positive hidden accumulator offset (0x00140000 = 1,310,720 = 2^20 + 2^18):
// keeps >99.9999% of intermediate L1..L4 dot products strictly positive, suppressing sign-extension bit toggles.
constexpr uint32_t kOffset = 0x00140000u;
static_assert((1u << 26) + kOffset < (1u << 31));

template<bool MemBarrier = false>
__device__ __forceinline__ void set_koff_pair(uint32_t& a, uint32_t& b) {
#if TPOW_KOFF_DUAL
    if constexpr (MemBarrier) {
        asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset) : "memory");
        asm volatile("lop3.b32 %0, 0, %1, 0, 0xcc;" : "=r"(b) : "n"(kOffset) : "memory");
    } else {
        asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset));
        asm volatile("lop3.b32 %0, 0, %1, 0, 0xcc;" : "=r"(b) : "n"(kOffset));
    }
#else
    if constexpr (MemBarrier) {
        asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset) : "memory");
        asm volatile("mov.b32 %0, %1;" : "=r"(b) : "n"(kOffset) : "memory");
    } else {
        asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset));
        asm volatile("mov.b32 %0, %1;" : "=r"(b) : "n"(kOffset));
    }
#endif
}

// Four words for lane j mod 4, with the two odd columns first
// within their respective pairs. All calls are warp-uniform.
__device__ __forceinline__ uint4 gather_hidden(const uint32_t* b, unsigned tid) {
    return *reinterpret_cast<const uint4*>(b + (tid & 3u) * 4u);
}

__device__ __forceinline__ uint2 hidden_pair(uint4 x, unsigned j) {
    return (j & 1u) ? make_uint2(x.z, x.w) : make_uint2(x.x, x.y);
}

template<bool Preload = false, bool Exchange = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         uint32_t* next = nullptr, uint32_t initial = kOffset) {
    const int tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    const int lane = tid & 3;
    int8_t* dst0 = Preload
        ? (y + size_t(act_offset_tile(unsigned(col) >> 7, unsigned(row)) + unsigned(r & ~63) * 128u)
             + wire::xvec<64>(unsigned(r & 63), unsigned(lane)))
        : nullptr;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        uint4 gathered{};
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b;
            if constexpr (!Preload) {
                b = *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            } else {
                if (!(j & 1)) gathered = gather_hidden(bias + g * 64 + j * 8, tid);
                b = hidden_pair(gathered, j);
            }
            const uint32_t b0_val = Preload ? b.y : b.x;
            const uint32_t b1_val = Preload ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2]     = c[a]     * tpow::Q_MUL + b0_val;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b1_val;
                if constexpr (Preload) {
                    // The fallback LUT 0xcc selects the constant for every input.
                    // A distinct retired value keeps these operations local to
                    // each pair of accumulator destinations during assembly.
                    #pragma unroll
                    for (int k = a; k < a + 2; ++k) {
                        if constexpr (Exchange) {
                            asm volatile("mov.b32 %0, %1;" : "=r"(next[k]) : "r"(initial));
                        } else if ((k & 3) == 0) {
                            asm volatile("lop3.b32 %0, %1, %2, 0, 0xcc;"
                                         : "=r"(next[k]) : "r"(c[k]), "n"(kOffset));
                        } else {
                            asm volatile("mov.b32 %0, %1;" : "=r"(next[k]) : "n"(kOffset));
                        }
                    }
                }
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            const uint4 z = make_uint4(pack_top(p[0],  p[1],  p[2],  p[3]),
                                       pack_top(p[4],  p[5],  p[6],  p[7]),
                                       pack_top(p[8],  p[9],  p[10], p[11]),
                                       pack_top(p[12], p[13], p[14], p[15]));
            int8_t* dst = Preload
                ? (dst0 + size_t(g >= 2 ? kActStride : 0u) + ((g & 1) ? 4096u : 0u) + unsigned(i) * 512u)
                : (y + act_offset(unsigned(col + g * 64) >> 7, unsigned(r & ~63))
                     + wire::xvec<64>(unsigned(r & 63), unsigned((g % 2) * 4 + lane)) + i * 512);
            if constexpr (Preload) {
                // Per-store volatile createpolicy paces STG.E.NA.128 issue under the 400 W NVL power cap.
                uint64_t ypol;
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol));
                asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w), "l"(ypol) : "memory");
            } else {
                asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
            }
        }
    }
}

#if !TPOW_EMBED_V4
// K=64 embed fallback.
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
        const int8_t* src = i < 2 ? x + size_t(row) * 64u + i * 2048 : w + size_t(col) * 64u + (i - 2) * 2048;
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
#endif

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<int M, int N, bool Enabled>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    if constexpr (Enabled && TPOW_HOIST_MAPA) {
        // Exactly the first warp in each warpgroup participates.
        // Only a peer lane of warp zero signals the cluster.
        const unsigned tid = threadIdx.x, rank = blockIdx.x % (M * N);
        const unsigned lane = tid & 127u;
        const unsigned peer = empty + slot * 8u, gate = 6u + slot;
        const bool same = (tid < M * N && ((tid ^ rank) % M == 0 || (tid ^ rank) < M));
        const bool leader = tid < 32u;
        const bool other = lane < 32u && tid >= 128u;
        asm volatile("{ .reg .pred a, b, x;\n"
                     " setp.ne.u32 a, %2, 0;\n"
                     " setp.ne.u32 b, %3, 0;\n"
                     " setp.ne.u32 x, %4, 0;\n"
                     " @a barrier.arrive %0, 96;\n"
                     " @b barrier.sync %0, 96;\n"
                     " @x mbarrier.arrive.shared::cluster.b64 _, [%1]; }"
                     :: "r"(gate), "r"(peer), "r"(unsigned(other)), "r"(unsigned(leader)),
                        "r"(unsigned(leader && same)) : "memory");
    } else {
        int lane = threadIdx.x % 128;
        int rank = blockIdx.x % (M * N);
        if (lane >= 32) return;
        const unsigned gate = 6 + slot;
        if (threadIdx.x >= 128) {
            asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
            return;
        }
        asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
        if (lane < M * N && (lane % M == rank % M || lane / M == rank / M)) {
            unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
        }
    }
}

constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;
constexpr int kSmem = kHeadBarOffset + 32;

#if !TPOW_HEAD_WGMMA
__device__ __forceinline__ void mma16832(uint32_t* d, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3,
                                         uint2 b) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 "
                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b.x), "r"(b.y));
#else
    (void)d; (void)a0; (void)a1; (void)a2; (void)a3; (void)b;
#endif
}

__device__ __forceinline__ void head_epilogue(uint32_t* c, int row, int col, const uint32_t* bias,
                                              const uint2* __restrict__ w5p, uint32_t* __restrict__ part,
                                              unsigned stage) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    const uint2* wp = w5p + size_t(col / 32) * 128 + lane;
    uint32_t h[16];
    #pragma unroll
    for (auto& v : h) v = 0;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const unsigned bcol = kc * 32 + jj * 8 + t * 2;
            uint2 b = make_uint2(bias[wire::hidden_bias(bcol + 1u)], bias[wire::hidden_bias(bcol)]);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        uint32_t a0 = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        uint32_t a1 = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        uint32_t a2 = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        uint32_t a3 = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
        #pragma unroll
        for (int n = 0; n < 4; ++n) mma16832(h + 4 * n, a0, a1, a2, a3, __ldg(wp + (kc * 4 + n) * 32));
    }
#if TPOW_HEAD_RED
    (void)stage;
    {
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
        #pragma unroll
        for (int n = 0; n < 4; ++n) {
            #pragma unroll
            for (int e = 0; e < 4; ++e) {
                asm volatile("red.global.add.u32 [%0], %1;" :: "l"(dst + (n * 32 + lane) * 4 + e), "r"(h[4 * n + e]) : "memory");
            }
        }
    }
    return;
#endif
    const unsigned slab = stage + warp * 2048;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    __syncwarp();
    if (lane == 0) {
        uint32_t* dst = part + size_t(unsigned(row) / 16u + unsigned(warp)) * 512u;
        uint64_t part_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 2048, %2;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab), "l"(part_policy) : "memory");
    }
    __syncwarp();
}
#endif

// Four consecutive groups of 32 lanes own a plane of
// the partial matrix. Use the same layout in both paths.
// The paired path can return the shared slot after W5 and
// before adding the output to global memory.
template<bool Direct, class Give>
__device__ __forceinline__ void head_epilogue_wg_opt(
    uint32_t* c, unsigned tile_row, const uint32_t* bias,
    uint32_t* __restrict__ part, unsigned stage,
    unsigned hbar, int parity, int wg,
    uint32_t* next, unsigned elected, Give give, bool again) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, warp = tid / 32;
    [[maybe_unused]] const unsigned bsm = stage + kXStep + 2 * 8192;
    constexpr uint64_t kBsmHigh = (1ull << 62) | (64ull << 32);
    const unsigned bsm_low = (bsm >> 4) + (1u << 16);

    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        uint4 gathered{};
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            if (!(jj & 1)) gathered = gather_hidden(bias + kc * 32 + jj * 8, tid);
            const uint2 b = hidden_pair(gathered, jj);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2]     = c[kc * 16 + jj * 4 + i * 2]     * tpow::Q_MUL + b.y;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
            }
        }
        a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) x = 0;

    if (Direct || wg != 2) wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            kBsmHigh | uint64_t(bsm_low + (kc / 4) * 256u + (kc % 4) * 2u),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    if constexpr (Direct) {
        #pragma unroll
        for (int i = 96; i < 128; i += 2)
            set_koff_pair<true>(next[i], next[i + 1]);
    }
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    if constexpr (Direct) {
        if (again) give(1u);
        uint32_t* dst = part + (size_t(tile_row) * 12u + unsigned(warp)) * 512u + unsigned(lane);
        uint64_t policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
        #pragma unroll
        for (int i = 0; i < 16; ++i) {
            asm volatile("red.relaxed.gpu.global.add.L2::cache_hint.u32 [%0], %1, %2;"
                         :: "l"(dst + i * 32u), "r"(h[i]), "l"(policy) : "memory");
            #pragma unroll
            for (int q = 0; q < 6; q += 2) {
                const int v = i * 6 + q;
                set_koff_pair<true>(next[v], next[v + 1]);
            }
        }
    } else {
        const unsigned slab = stage + warp * 2048;
        const unsigned issuer_warp = unsigned(wg) * 4u;
        #pragma unroll
        for (unsigned i = 0; i < 16; ++i) {
            asm volatile("st.shared.u32 [%0], %1;"
                         :: "r"(slab + (i * 32u + unsigned(lane)) * 4u), "r"(h[i]) : "memory");
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
        if ((tid & 127) < 32 && elected) {
            uint32_t* dst = part + (size_t(tile_row) * 12u + issuer_warp) * 512u;
            uint64_t part_policy;
            asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
            asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                         "cp.async.bulk.commit_group;"
                         :: "l"(dst), "r"(stage + issuer_warp * 2048u), "l"(part_policy) : "memory");
        }

        // Refill the next accumulators while the async reduction reads the slab.
        asm volatile("" ::: "memory");
        #pragma unroll
        for (int i = 0; i < 128; i += 2) {
            set_koff_pair<false>(next[i], next[i + 1]);
        }

        // With TPOW_HEAD_UBLK_DEFER=1, only WG0 waits here (launching iter+1 t=1 TMA at top of t=0
        // without GMMA queue stall); WG1 & WG2 enter iter+1 t=0 immediately and drain behind t=0 IGMMA.
        if (!TPOW_HEAD_UBLK_DEFER || wg == 0) {
            if ((tid & 127) < 32 && elected) {
                asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
            }
            __syncwarp();
        }
    }
}

__constant__ unsigned layer_order = kDefaultOrder;

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    static_assert((M == 4 && (N == 4 || N == 2)) || (M == 1 && N == 2));
    const unsigned bid_const = M == 4 && N == 4
        ? __shfl_sync(0xffffffffu, main_row_id(blockIdx.x, layer_order), 0)
        : blockIdx.x + ((M == 4 && N == 2 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    // Row addresses use the entire grid length. Only the last four
    // side blocks truncate their loop to complete groups of four.
    const unsigned grid_steps = Full ? kTilesPerBlock : length;
    const unsigned steps = Full ? kTilesPerBlock : block_steps<M, N>(bid_const, grid_steps);
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
#if TPOW_W5_PREFETCH
    // Full and short four-row clusters keep their column.
    constexpr bool stationary = M == 4 && TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0;
    if constexpr (HEAD && stationary) {
        const unsigned column = (bid_const >> 2) & 15u;
        if (tid < 64u) {
            const char* pf = reinterpret_cast<const char*>(w5p) + size_t(column) * 8192u + tid * 128u;
            asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
        }
    }
#endif
    // After the local gate, the column counters wait for
    // remote readers only. Each slot has a fixed sender pair.
    constexpr bool rotate = Full && M == 4 && N == 4;
    const unsigned rank = blockIdx.x & 15u;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const unsigned consumers = rotate ? credit_count(rank, unsigned(s)) : M + N - 1;
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;

    // Hoist L2 TMA cache-policy handles & CTA-constant multicast offsets outside the persistent iter loop.
    uint64_t pol_ef = 0, pol_el = 0;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;"  : "=l"(pol_el));
    const unsigned r_c = blockIdx.x % M, c_c = (blockIdx.x / M) % N;
    constexpr unsigned kRowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
    constexpr unsigned kPerPanel = N / 2; // N=8 -> 4 (6 KiB), N=4 -> 2 (12 KiB), N=2 -> 1 (24 KiB): 1 TMA X op/rank!
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;
    const unsigned x_half_c = c_c / kPerPanel;
    const unsigned x_off_c = (c_c % kPerPanel) * kXSliceBytes;
    const unsigned x_dst_off_c = x_half_c * kXStep + x_off_c;
    const size_t   x_src_off_c = size_t(x_half_c) * kActStride + x_off_c;
    const uint16_t x_mcast_c = uint16_t(kRowMask << r_c);
    const unsigned w_half = r_c >> 1u;
    const unsigned w_seg = (r_c & 1u) * 16384u;
    const unsigned w_dst_off_c = w_half * kWStep + kXBytes + w_seg;
    const uint16_t w_mcast_c = uint16_t(15u << (4 * c_c));

    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                            "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if (tx.x) {
            uint64_t activation = pol_ef;
            if constexpr (TPOW_X_HINT) {
                if (!tile.x_evict_first)
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
            }
            const int8_t* input = x + size_t(act_offset_tile(tx.panel, tile.row));
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], %5, [%2], %3, %4;"
                         :: "r"(dst + x_dst_off_c),
                            "l"(input + x_src_off_c), "r"(bar),
                            "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
        }
        if (tx.w) {
            if constexpr (M == 1) {
                const int8_t* src = w + (tx.panel * 4096u + col * 2u) * 128u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1], 65536, [%2], %3;"
                             :: "r"(dst + kXBytes), "l"(src), "r"(bar), "l"(pol_el) : "memory");
            } else {
                const int8_t* src = w + (tx.panel * 4096u + col * 2u) * 128u + r_c * 16384u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 16384, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar),
                                "h"(w_mcast_c), "l"(pol_el) : "memory");
            }
        }
    };
    constexpr bool linear = Full && M == 4 && TPOW_STATIONARY_W &&
                            TPOW_BANDED_X && TPOW_KREUSE && TPOW_SIDE_TOPO == 2 && !TPOW_X_HINT &&
                            uint64_t(kRows) * 4096u <= (1ull << 32);
    const int8_t* linear_x = x + act_offset_tile(0u, 4u * (bid_const >> 6) + r_c) + x_src_off_c;
    static_assert(!rotate || (linear && TPOW_HOIST_MAPA));
    const unsigned half_w = sender_half(rank);
    const unsigned offset_w = kXBytes + half_w * kWStep;
    const int8_t* linear_w = rotate ?
        w + (bid_const & 60u) * 16384u + half_w * kWBytes :
        w + (bid_const & 63u) * 16384u;
    uint16_t xm = 0u, wm = 0u;
    if constexpr (linear) {
        xm = uint16_t(__shfl_sync(0xffffffffu, unsigned(x_mcast_c), 0));
        wm = uint16_t(__shfl_sync(0xffffffffu, unsigned(w_mcast_c), 0));
    }
    const unsigned group = __shfl_sync(0xffffffffu, sender_slot(rank), 0);
    auto issue_linear = [&](unsigned g) {
        const auto tx = linear_request(bid_const, g);
        const unsigned slot = g & 1u, bar = ready + 8u * slot;
        const unsigned dst = base + slot * kStageBytes;
        if (g >= 2u) wait_empty(empty + slot * 8u, 1u ^ ((g >> 1) & 1u));
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
        if (g == 0u) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset), "l"(bias + ((bid_const >> 2) & 15u) * 256u),
                            "r"(bar), "n"(kBiasBytes) : "memory");
        }
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst + x_dst_off_c), "l"(linear_x + tx.x), "r"(bar),
                        "h"(xm), "l"(pol_ef), "n"(kXSliceBytes) : "memory");
        if constexpr (rotate) {
            if (tx.weights && slot == group) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst + offset_w), "l"(linear_w + tx.w), "r"(bar),
                                "h"(wm), "l"(pol_el) : "memory");
            }
        } else {
            if (tx.weights) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 16384, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(linear_w + tx.w), "r"(bar),
                                "h"(wm), "l"(pol_el) : "memory");
            }
        }
    };
    // A group zero request for stage t+1 precedes its return
    // for t. At a retained stage the previous slot orders the
    // return to both senders even though no weights move.
    auto credit = [&](unsigned slot) {
        if constexpr (!rotate) {
            release_stage<M, N, Full>(release, slot);
        } else {
            const bool notify = tid < 16u && credit_edge(rank, tid, slot);
            const unsigned gate = 6u + slot, addr = release + slot * 8u;
            const bool lead = tid < 32u;
            const bool other = (tid & 127u) < 32u && tid >= 128u;
            asm volatile("{ .reg .pred a, b, x;\n"
                         " setp.ne.u32 a, %2, 0;\n"
                         " setp.ne.u32 b, %3, 0;\n"
                         " setp.ne.u32 x, %4, 0;\n"
                         " @a barrier.arrive %0, 96;\n"
                         " @b barrier.sync %0, 96;\n"
                         " @x mbarrier.arrive.shared::cluster.b64 _, [%1]; }"
                         :: "r"(gate), "r"(addr), "r"(unsigned(other)), "r"(unsigned(lead)),
                            "r"(unsigned(notify)) : "memory");
        }
    };
    if (tid < 32u && elected && steps > 0u) {
        if constexpr (linear) issue_linear(0u);
        else issue_tile(tile_at<Full, M, N>(bid_const, 0u, grid_steps), 0u, 0u);
    }

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    // Input and weight descriptors are constant across turns.
    uint32_t axq[8], bwq[8];
    #pragma unroll
    for (unsigned h = 0; h < 8; ++h) {
        unsigned k = h & 3u;
        const unsigned p = h / 4u;
        const unsigned aa = ax + p * (kXStep / 16) + (k / 2u) * 256u + (k % 2u) * 2u;
        const unsigned bb = bw + p * (kWStep / 16) + wire::mma_step<TPOW_W_SWIZZLE>(k);
        if constexpr (Full) {
            axq[h] = __shfl_sync(0xffffffffu, aa, 0);
            bwq[h] = __shfl_sync(0xffffffffu, bb, 0);
        }
    }
    constexpr bool kHeadUblkDefer = HEAD && TPOW_HEAD_WGMMA && (TPOW_HEAD_UBLK_DEFER != 0);

    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = tile_at<Full, M, N>(bid_const, iter, grid_steps);
#if TPOW_W5_PREFETCH
        if constexpr (HEAD && !stationary) {
            if (tile.load_bias && tid < 64u) {
                const char* pf = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u + tid * 128u;
                asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
        }
#endif
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (!HEAD || TPOW_HEAD_WGMMA) ? next[i] : kOffset;
        const auto* tile_bias = cached + tile.bank * 256;
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            const bool split = !Full || (HEAD && ((t & 3u) == 3u || (t & 3u) == 0u));
            if (tid < 32u && elected) {
                if constexpr (linear) {
                    const unsigned g = iter * 16u + t + 1u;
                    if (g < 16u * kTilesPerBlock) issue_linear(g);
                } else {
                    if (t < 15u) issue_tile(tile, iter, t + 1u);
                    else if (iter + 1u < steps) issue_tile(tile_at<Full, M, N>(bid_const, iter + 1u, grid_steps), iter + 1u, 0u);
                }
            }
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned xs = (s * kStageBytes + (i ^ int(reversed)) * kXStep) / 16;
                unsigned ws = (s * kStageBytes + (i ^ int(reversed)) * kWStep) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    if constexpr (Full) {
                        const unsigned idx = 4 * (i ^ int(reversed)) + j;
                        mma(xhigh | uint64_t(axq[idx] + s * (kStageBytes / 16) + 0u),
                            high | uint64_t(bwq[idx] + s * (kStageBytes / 16) + 0u),
                            c, true, std::make_index_sequence<128>{});
                    } else {
                        mma(xhigh | uint64_t(ax + xs + (j / 2) * 256 + (j % 2) * 2),
                            high  | uint64_t(bw + ws + wire::mma_step<TPOW_W_SWIZZLE>(j)),
                            c, true, std::make_index_sequence<128>{});
                    }
                }
                if (split || i == 1) cute::warpgroup_commit_batch();
                if constexpr (kHeadUblkDefer) {
                    if (i == 0 && t == 0 && iter > 0 && wg == 1 && (tid & 127) < 32) {
                        if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                        __syncwarp();
                        asm volatile("barrier.arrive 7, 96;" ::: "memory");
                    }
                }
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if constexpr (kHeadUblkDefer) {
                if (t == 0 && iter > 0 && wg == 2 && (tid & 127) < 32) {
                    if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                    __syncwarp();
                    asm volatile("barrier.arrive 7, 96;" ::: "memory");
                }
            }
            if (wg == 2) {
                if (!(t & 1)) continue;
                if (split) cute::warpgroup_wait<2>();
                else cute::warpgroup_wait<1>();
                credit(0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                const unsigned dst5 = base + kStageBytes + kXStep + 2 * 8192;
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
#endif
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            // A mate can need the next request to order its return.
            // There is no next request and no receiver for that return
            // at the end of the grid. All groups still drain locally.
            if constexpr (rotate && !HEAD) {
                if (iter + 1u < steps || t != 15) credit(s);
            } else if (!HEAD || TPOW_HEAD_RED || t != 15) {
                credit(s);
            }
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg_opt<false>(c, tile.row, tile_bias, part, base + kStageBytes,
                                 base + kHeadBarOffset, iter & 1, wg, next, elected, credit, false);
#else
            (void)row;
            head_epilogue(c, tile.row * 192, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if constexpr (kHeadUblkDefer) {
                if (iter + 1u < steps && tid < 32u) credit(1);
            } else {
                if (!TPOW_HEAD_RED) credit(1);
            }
        } else {
            (void)row;
            epilogue<true>(c, tile.row, col, tile_bias, y, next);
        }
    }
    if constexpr (HEAD) {
        if constexpr (kHeadUblkDefer) {
            if ((tid & 127u) < 32u && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        } else {
            if (elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

#include "layer_flow.cuh"


#if !TPOW_HEAD_WGMMA
__global__ void __launch_bounds__(128)
pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint2* __restrict__ w5p) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + lane / 4) * 4096;
    uint32_t b0 = r[P4[k32 * 32 + 2 * t]] | (r[P4[k32 * 32 + 2 * t + 1]] << 8) |
                  (r[P4[k32 * 32 + 8 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 9 + 2 * t]]) << 24);
    uint32_t b1 = r[P4[k32 * 32 + 16 + 2 * t]] | (r[P4[k32 * 32 + 17 + 2 * t]] << 8) |
                  (r[P4[k32 * 32 + 24 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 25 + 2 * t]]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}
#endif

// Row-order setup. Groups stay inside one hidden weight matrix.
constexpr unsigned kOrderSize = 4096u;
constexpr unsigned kOrderBlocks = 16384u / kOrderSize;
constexpr unsigned kOrderTiles = kOrderSize / 128u;
constexpr unsigned kOrderTriangle = (kOrderTiles * (kOrderTiles + 1u)) / 2u;

// Population counts are over the exact 4096-byte rows.
__global__ void __launch_bounds__(256)
count_rows(const int8_t* __restrict__ raw, uint16_t* __restrict__ ones) {
    __shared__ unsigned sums[8];
    const unsigned tid = threadIdx.x, lane = tid & 31u;
    const uint4 a = reinterpret_cast<const uint4*>(raw)[blockIdx.x * 256u + tid];
    const unsigned local = __popc(a.x) + __popc(a.y) + __popc(a.z) + __popc(a.w);
    const unsigned v = __reduce_add_sync(0xffffffffu, local);
    if (lane == 0) sums[tid >> 5] = v;
    __syncthreads();
    if (tid < 32u) {
        const unsigned all = __reduce_add_sync(0xffffffffu, tid < 8u ? sums[tid] : 0u);
        if (tid == 0u) ones[blockIdx.x] = uint16_t(all);
    }
}

constexpr unsigned kDistanceBytes = 73728u;
constexpr unsigned kDistanceThreads = 256u;
__global__ void __launch_bounds__(kDistanceThreads)
bmma_dist_128x128_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8,
                      const uint16_t* __restrict__ ones) {
    constexpr int MR = 4, NR = 4, stride = 36, count = kDistanceThreads;
    static_assert(kDistanceBytes == 4 * 128 * stride * 4);
    static_assert(kDistanceBytes >= 128 * 132);
    extern __shared__ __align__(16) uint32_t distance_storage[];
    auto* sA = reinterpret_cast<uint32_t (*)[128][stride]>(distance_storage);
    auto* sB = sA + 2;
    const int tri = int(blockIdx.x);
    int by = 0;
    if ((((by | 16) * ((by | 16) + 1)) >> 1) <= tri) by |= 16;
    if ((((by | 8) * ((by | 8) + 1)) >> 1) <= tri) by |= 8;
    if ((((by | 4) * ((by | 4) + 1)) >> 1) <= tri) by |= 4;
    if ((((by | 2) * ((by | 2) + 1)) >> 1) <= tri) by |= 2;
    if ((((by | 1) * ((by | 1) + 1)) >> 1) <= tri) by |= 1;
    const int bx = tri - ((by * (by + 1)) >> 1);

    const int grp = int(blockIdx.y);
    const int g0 = grp * int(kOrderSize);
    const int row0 = by * 128, col0 = bx * 128;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp / 4, wx = warp % 4;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * count;
            const int r = idx / 8, c = idx % 8;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
            const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
            const uint4* srcA = wp + size_t(g0 + row0 + r) * 256u + size_t(p * 8 + c);
            const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
#else
            reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
            reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
#endif
        }
    };

    int acc[MR][NR][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

    #pragma unroll 1
    for (int p = 0; p < 32; ++p) {
        const int st = p & 1;
        if (p + 1 < 32) {
            load_stage(p + 1, st ^ 1);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.commit_group;" ::: "memory");
#endif
        }
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            // The four sets of eight lanes address the low
            // and high words in two eight-row matrix fragments.
            const int jword = k * 8 + (lane >> 4) * 4;
            uint32_t b0[NR], b1[NR];
            #pragma unroll
            for (int nj = 0; nj < NR; nj += 2) {
                const int br = wx * NR * 8 + nj * 8 + (lane & 7) + ((lane >> 4) * 8);
                const uint32_t srcb = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][br][k * 8 + ((lane >> 3) & 1) * 4]));
                asm volatile("ldmatrix.sync.aligned.m8n8.x4.shared.b16 {%0,%1,%2,%3}, [%4];"
                             : "=r"(b0[nj]), "=r"(b1[nj]), "=r"(b0[nj + 1]), "=r"(b1[nj + 1])
                             : "r"(srcb) : "memory");
            }
            #pragma unroll
            for (int mi = 0; mi < MR; ++mi) {
                const int ar = wy * MR * 16 + mi * 16 + (lane & 15);
                const uint32_t srca = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][ar][jword]));
                uint32_t a0, a1, a2, a3;
                asm volatile("ldmatrix.sync.aligned.m8n8.x4.shared.b16 {%0,%1,%2,%3}, [%4];"
                             : "=r"(a0), "=r"(a1), "=r"(a2), "=r"(a3)
                             : "r"(srca) : "memory");
                #pragma unroll
                for (int nj = 0; nj < NR; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                }
            }
        }
        if (p + 1 < 32) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.wait_group 0;" ::: "memory");
#endif
            __syncthreads();
        }
    }

// All reads of both input slots have retired. Repurpose the
    // shared allocation for the 128 by 128 clipped distance tile.
    __syncthreads();
    auto* tile = reinterpret_cast<uint8_t (*)[132]>(distance_storage);
    #pragma unroll
    for (int mi = 0; mi < MR; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < NR; ++nj) {
            const int r0 = wy * MR * 16 + mi * 16 + g;
            const int c0 = wx * NR * 8 + nj * 8 + t * 2;
            const unsigned ar = ones[g0 + row0 + r0], br = ones[g0 + row0 + r0 + 8];
            const unsigned ac = ones[g0 + col0 + c0], bc = ones[g0 + col0 + c0 + 1];
            const uint8_t v0 = weight_order::distance(ar, ac, acc[mi][nj][0]);
            const uint8_t v1 = weight_order::distance(ar, bc, acc[mi][nj][1]);
            const uint8_t v2 = weight_order::distance(br, ac, acc[mi][nj][2]);
            const uint8_t v3 = weight_order::distance(br, bc, acc[mi][nj][3]);
            *reinterpret_cast<uint16_t*>(&tile[r0][c0]) = uint16_t(v0 | (unsigned(v1) << 8));
            *reinterpret_cast<uint16_t*>(&tile[r0 + 8][c0]) = uint16_t(v2 | (unsigned(v3) << 8));
        }
    }
    __syncthreads();
    uint8_t* dst = dist_u8 + size_t(grp) * kOrderSize * kOrderSize;
    #pragma unroll 1
    for (int j = tid; j < 4096; j += count) {
        const int ry = j >> 5, cx = (j & 31) << 2;
        const uint32_t v = *reinterpret_cast<const uint32_t*>(&tile[ry][cx]);
        *reinterpret_cast<uint32_t*>(dst + (row0 + ry) * kOrderSize + col0 + cx) = v;
        if (bx != by) {
            // Eight lanes write adjacent words in each of four
            // output rows. Each set of four shares a source word.
            const int y = (j >> 3) & 127, x = ((j & 7) << 2) + ((j >> 10) << 5);
            uint32_t z = 0;
            #pragma unroll
            for (int i = 0; i < 4; ++i) z |= unsigned(tile[x + i][y]) << (8 * i);
            *reinterpret_cast<uint32_t*>(dst + (col0 + y) * kOrderSize + row0 + x) = z;
        }
    }
}

// The input projection has only 64 bytes per row.
// A row's XOR distance uses the two bit populations and
// the population of their intersection.
constexpr unsigned kSmallThreads = 256u;
__global__ void __launch_bounds__(kSmallThreads)
input_distance(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    constexpr int MR = 4, NR = 4, stride = 20, count = kSmallThreads;
    __shared__ __align__(16) uint32_t words[2][128][stride];
    __shared__ int sums[2][128];
    static_assert(sizeof(words) >= 128 * 132);
    const int tri = int(blockIdx.x);
    int by = 0;
    if ((((by | 16) * ((by | 16) + 1)) >> 1) <= tri) by |= 16;
    if ((((by | 8) * ((by | 8) + 1)) >> 1) <= tri) by |= 8;
    if ((((by | 4) * ((by | 4) + 1)) >> 1) <= tri) by |= 4;
    if ((((by | 2) * ((by | 2) + 1)) >> 1) <= tri) by |= 2;
    if ((((by | 1) * ((by | 1) + 1)) >> 1) <= tri) by |= 1;
    const int bx = tri - ((by * (by + 1)) >> 1);

    const int row0 = by * 128, col0 = bx * 128;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp / 4, wx = warp % 4;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        const int idx = tid + i * count;
        const int r = idx / 4, c = idx % 4;
        const uint4 a = wp[(row0 + r) * 4 + c];
        reinterpret_cast<uint4*>(words[0][r])[c] = a;
        int pop_a = __popc(a.x) + __popc(a.y) + __popc(a.z) + __popc(a.w);
        pop_a += __shfl_xor_sync(0xffffffffu, pop_a, 1);
        pop_a += __shfl_xor_sync(0xffffffffu, pop_a, 2);
        if (!c) sums[0][r] = pop_a;
        const uint4 b = wp[(col0 + r) * 4 + c];
        reinterpret_cast<uint4*>(words[1][r])[c] = b;
        int pop_b = __popc(b.x) + __popc(b.y) + __popc(b.z) + __popc(b.w);
        pop_b += __shfl_xor_sync(0xffffffffu, pop_b, 1);
        pop_b += __shfl_xor_sync(0xffffffffu, pop_b, 2);
        if (!c) sums[1][r] = pop_b;
    }
    int acc[MR][NR][4]{};
    __syncthreads();
    #pragma unroll
    for (int k = 0; k < 2; ++k) {
        // The four sets of eight lanes address the low
        // and high words in two eight-row matrix fragments.
        const int jword = k * 8 + (lane >> 4) * 4;
        uint32_t b0[NR], b1[NR];
        #pragma unroll
        for (int nj = 0; nj < NR; nj += 2) {
            const int br = wx * NR * 8 + nj * 8 + (lane & 7) + ((lane >> 4) * 8);
            const uint32_t srcb = static_cast<uint32_t>(__cvta_generic_to_shared(&words[1][br][k * 8 + ((lane >> 3) & 1) * 4]));
            asm volatile("ldmatrix.sync.aligned.m8n8.x4.shared.b16 {%0,%1,%2,%3}, [%4];"
                         : "=r"(b0[nj]), "=r"(b1[nj]), "=r"(b0[nj + 1]), "=r"(b1[nj + 1])
                         : "r"(srcb) : "memory");
        }
        #pragma unroll
        for (int mi = 0; mi < MR; ++mi) {
            const int ar = wy * MR * 16 + mi * 16 + (lane & 15);
            const uint32_t srca = static_cast<uint32_t>(__cvta_generic_to_shared(&words[0][ar][jword]));
            uint32_t a0, a1, a2, a3;
            asm volatile("ldmatrix.sync.aligned.m8n8.x4.shared.b16 {%0,%1,%2,%3}, [%4];"
                         : "=r"(a0), "=r"(a1), "=r"(a2), "=r"(a3)
                         : "r"(srca) : "memory");
            #pragma unroll
            for (int nj = 0; nj < NR; ++nj) {
                int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                             "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                             : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                             : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
            }
        }
    }
    // Repurpose storage for the clipped table after the final load.
    __syncthreads();
    auto* tile = reinterpret_cast<uint8_t (*)[132]>(words);
    auto encode = [](int a, int b, int ab) { return uint8_t(__viaddmin_s32_relu(a + b, -128 - 2*ab, 255)); };
    #pragma unroll
    for (int mi = 0; mi < MR; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < NR; ++nj) {
            const int r0 = wy * MR * 16 + mi * 16 + g;
            const int c0 = wx * NR * 8 + nj * 8 + t * 2;
            const uint8_t v0 = encode(sums[0][r0 + 0], sums[1][c0 + 0], acc[mi][nj][0]);
            const uint8_t v1 = encode(sums[0][r0 + 0], sums[1][c0 + 1], acc[mi][nj][1]);
            const uint8_t v2 = encode(sums[0][r0 + 8], sums[1][c0 + 0], acc[mi][nj][2]);
            const uint8_t v3 = encode(sums[0][r0 + 8], sums[1][c0 + 1], acc[mi][nj][3]);
            *reinterpret_cast<uint16_t*>(&tile[r0][c0]) = uint16_t(v0 | (unsigned(v1) << 8));
            *reinterpret_cast<uint16_t*>(&tile[r0 + 8][c0]) = uint16_t(v2 | (unsigned(v3) << 8));
        }
    }
    __syncthreads();
    uint8_t* dst = dist_u8;
    #pragma unroll 1
    for (int j = tid; j < 4096; j += count) {
        const int ry = j >> 5, cx = (j & 31) << 2;
        const uint32_t v = *reinterpret_cast<const uint32_t*>(&tile[ry][cx]);
        *reinterpret_cast<uint32_t*>(dst + (row0 + ry) * kOrderSize + col0 + cx) = v;
        if (bx != by) {
            // Eight lanes write adjacent words in each of four
            // output rows. Each set of four shares a source word.
            const int y = (j >> 3) & 127, x = ((j & 7) << 2) + ((j >> 10) << 5);
            uint32_t z = 0;
            #pragma unroll
            for (int i = 0; i < 4; ++i) z |= unsigned(tile[x + i][y]) << (8 * i);
            *reinterpret_cast<uint32_t*>(dst + (col0 + y) * kOrderSize + row0 + x) = z;
        }
    }
}

// An indivisible four-byte selection per helper. Consecutive
// calls alternate the shared locations holding the warp minima.
template<unsigned Threads>
__device__ __forceinline__ unsigned route_min(unsigned value, unsigned* shared) {
    constexpr unsigned warps = Threads / 32u;
    const unsigned lane = threadIdx.x & 31u;
    const unsigned local = __reduce_min_sync(0xffffffffu, value);
    if (!lane) shared[threadIdx.x / 32u] = local;
    __syncthreads();
    return __reduce_min_sync(0xffffffffu, lane < warps ? shared[lane] : ~0u);
}

// Four output rows define a cycle. Distances affect only the
// physical layout. Every output label is retained exactly once.
namespace grouping {
using weight_order::Quad;
using weight_order::Options;
constexpr unsigned absent = ~0u;
constexpr unsigned nodes = 4096;
constexpr unsigned buckets = 256;
constexpr unsigned rounds = 11;
__device__ __host__ constexpr unsigned join_step(unsigned c, unsigned t) {
    return 64u * (c / 2u) + (c & 1u) + 2u * t;
}

struct alignas(16) Plan {
    uint8_t taken[nodes];
    uint16_t debit[nodes];
    unsigned owner[nodes];
    uint4 near3[nodes];
    uint4 bid[nodes];
    Quad cycles[1024];
    Options extras[1024];
    unsigned free_sets[32], offers[32][32];
    unsigned count;
};

// Lock-free block scans only access taken during a read-only
// pass. Leave out the center's own 16-element bucket and take
// at most one neighbor from each other bucket.
__global__ void __launch_bounds__(buckets)
neighbors(const uint8_t* d, Plan* states) {
    const unsigned tid = threadIdx.x, x = blockIdx.x & 4095u;
    const unsigned layer = blockIdx.x / 4096u;
    Plan* u = states + layer;
    __shared__ unsigned votes[2][buckets / 32u];
    if (!tid) u->owner[x] = absent;
    if (u->taken[x]) {
        if (!tid) {
            u->near3[x] = make_uint4(absent, absent, absent, 0);
            u->debit[x] = 0x4000u;
        }
        return;
    }
    const auto* row = d + blockIdx.x * nodes;
    const uint4 vals = reinterpret_cast<const uint4*>(row)[tid];
    const uint4 used = reinterpret_cast<const uint4*>(u->taken)[tid];
    const unsigned v[] = {vals.x, vals.y, vals.z, vals.w};
    const unsigned mask[] = {used.x, used.y, used.z, used.w};
    unsigned offer = absent;
    #pragma unroll
    for (unsigned j = 0; j < 16; ++j) {
        const unsigned r = 8 * (j & 3);
        const unsigned value = (v[j >> 2] >> r) & 255u;
        if (((mask[j >> 2] >> r) & 255u) == 0)
            offer = min(offer, (value << 12) | (16u * tid + j));
    }
    if (tid == (x >> 4)) offer = absent;
    const unsigned a = route_min<buckets>(offer, votes[0]);
    if (offer == a) offer = absent;
    const unsigned b = route_min<buckets>(offer, votes[1]);
    if (offer == b) offer = absent;
    const unsigned c = route_min<buckets>(offer, votes[0]);
    if (!tid) {
        const unsigned fee = c == absent ? 255u : 255u - (((a >> 12) + (b >> 12)) >> 1);
        u->near3[x] = make_uint4(a, b, c, fee);
        u->debit[x] = uint16_t((fee << 4) + (x & 15u));
    }
}

// One 16-element bucket per thread. Encode the index within
// the bucket in the low four bits. An occupied row has a debit
// of 16384. A free row's key never exceeds 765*16 + 15.
// Even the largest occupied sum stays below 32768 per half.
__device__ __forceinline__ void scan_pairs(
        unsigned& t01, unsigned& t02, unsigned& t12,
        unsigned a, unsigned b, unsigned c, unsigned fee) {
    t01 = __viaddmin_u16x2(a + fee, b, t01);
    t02 = __viaddmin_u16x2(a + fee, c, t02);
    t12 = __viaddmin_u16x2(b + fee, c, t12);
}

__device__ __forceinline__ unsigned encode(unsigned h, unsigned pair, unsigned tid) {
    const unsigned s = min(h & 65535u, h >> 16);
    return s >= 0x4000u ? absent :
           ((s >> 4) << 14) | (pair << 12) | (tid << 4) | (s & 15u);
}

__global__ void __launch_bounds__(buckets)
propose(const uint8_t* d, Plan* states) {
    const unsigned tid = threadIdx.x, x = blockIdx.x & 4095u;
    const unsigned layer = blockIdx.x / nodes;
    Plan* u = states + layer;
    const uint4 n = u->near3[x];
    if (!tid) u->bid[x] = make_uint4(0, 0, 0, absent);
    if (n.z == absent) return;
    const unsigned i0 = n.x & 4095u, i1 = n.y & 4095u, i2 = n.z & 4095u;
    const auto at = [&](unsigned i) {
        const auto* row = d + (layer * nodes + i) * nodes;
        return reinterpret_cast<const uint4*>(row)[tid];
    };
    const uint4 v0 = at(i0), v1 = at(i1), v2 = at(i2);
    const uint4 d0 = reinterpret_cast<const uint4*>(u->debit)[2u * tid];
    const uint4 d1 = reinterpret_cast<const uint4*>(u->debit)[2u * tid + 1u];
    const unsigned a[] = {v0.x, v0.y, v0.z, v0.w};
    const unsigned b[] = {v1.x, v1.y, v1.z, v1.w};
    const unsigned c[] = {v2.x, v2.y, v2.z, v2.w};
    const unsigned f[] = {d0.x, d0.y, d0.z, d0.w, d1.x, d1.y, d1.z, d1.w};
    unsigned m01 = absent, m02 = absent, m12 = absent;
    #pragma unroll
    for (unsigned j = 0; j < 8; ++j) {
        const unsigned k = j >> 1, code = (j & 1u) ? 0x4342u : 0x4140u;
        scan_pairs(m01, m02, m12, __byte_perm(a[k], 0u, code) << 4,
                   __byte_perm(b[k], 0u, code) << 4, __byte_perm(c[k], 0u, code) << 4, f[j]);
    }
    const unsigned s0 = (n.x >> 12) + (u->debit[i0] >> 4);
    const unsigned s1 = (n.y >> 12) + (u->debit[i1] >> 4);
    const unsigned s2 = (n.z >> 12) + (u->debit[i2] >> 4);
    auto finish = [&](unsigned key, unsigned extra) {
        return key == absent ? absent : key + ((extra + n.w) << 14);
    };
    unsigned key = min(finish(encode(m01, 0u, tid), s0 + s1),
                       finish(encode(m02, 1u, tid), s0 + s2));
    key = min(key, finish(encode(m12, 2u, tid), s1 + s2));
    if (tid == x / 16u || tid == i0 / 16u || tid == i1 / 16u || tid == i2 / 16u)
        key = absent;
    __shared__ unsigned votes[buckets / 32u];
    const unsigned best = route_min<buckets>(key, votes);
    if (!tid && best != absent) {
        const unsigned pair = (best >> 12) & 3u;
        const unsigned y = (pair == 2 ? i1 : i0);
        const unsigned z = (pair == 0 ? i1 : i2);
        const unsigned t = best & 4095u;
        const unsigned id = ((best >> 14) << 12) | x;
        u->bid[x] = make_uint4(y, t, z, id);
        atomicMin(u->owner + x, id);
        atomicMin(u->owner + y, id);
        atomicMin(u->owner + t, id);
        atomicMin(u->owner + z, id);
    }
}

// An accepted proposal wins all four labels. Its four stores
// are therefore disjoint from all other accepted proposals.
// The exclusive scan assigns compact IDs in increasing center
// order. Only the next neighbors pass reads the changed flags.
__global__ void __launch_bounds__(1024)
publish(Plan* states) {
    Plan* u = states + blockIdx.x;
    const unsigned tid = threadIdx.x, w = tid >> 5, lane = tid & 31u;
    __shared__ unsigned counts[32], base;
    if (!tid) base = u->count;
    #pragma unroll 1
    for (unsigned r = 0; r < 4; ++r) {
        const unsigned x = r * 1024u + tid;
        const uint4 b = u->bid[x];
        const bool ok = b.w != absent && u->owner[x] == b.w && u->owner[b.x] == b.w
                     && u->owner[b.y] == b.w && u->owner[b.z] == b.w;
        const unsigned mask = __ballot_sync(0xffffffffu, ok);
        if (!lane) counts[w] = __popc(mask);
        __syncthreads();
        if (!w) {
            unsigned c = counts[lane];
            const unsigned v = c;
            #pragma unroll
            for (unsigned step = 1u; step < 32; step <<= 1) {
                const unsigned f = __shfl_up_sync(0xffffffffu, c, step);
                if (lane >= step) c += f;
            }
            const unsigned origin = base;
            __syncwarp();
            counts[lane] = origin + c - v;
            if (lane == 31u) base = origin + c;
        }
        __syncthreads();
        if (ok) {
            const unsigned pos = counts[w] + __popc(mask & ((1u << lane) - 1u));
            u->cycles[pos] = Quad{{uint16_t(x), uint16_t(b.x), uint16_t(b.y), uint16_t(b.z)}};
            u->taken[x] = u->taken[b.x] = u->taken[b.y] = u->taken[b.z] = 1u;
        }
        __syncthreads();
    }
    if (!tid) u->count = base;
}

// Arbitrary points and ties are valid. Every round consumes
// exactly four remaining rows, even if no parallel bid won.
__global__ void __launch_bounds__(buckets)
tail(const uint8_t* d, Plan* states) {
    const unsigned tid = threadIdx.x, layer = blockIdx.x;
    const uint8_t* table = d + size_t(layer) * nodes * nodes;
    Plan* u = states + layer;
    __shared__ unsigned votes[2][buckets / 32u];
    unsigned mask = 0;
    #pragma unroll
    for (unsigned k = 0; k < 16; ++k)
        if (!u->taken[16u * tid + k]) mask |= 1u << k;
    auto remove = [&](unsigned x) {
        if ((x >> 4) == tid) mask &= ~(1u << (x & 15u));
    };
    auto choose = [&](unsigned edge, unsigned begin, unsigned mode) {
        unsigned key = absent;
        if (mask) {
            const auto v = reinterpret_cast<const uint4*>(table + nodes * edge)[tid];
            const auto a = reinterpret_cast<const uint4*>(table + nodes * begin)[tid];
            const unsigned t[] = {v.x, v.y, v.z, v.w};
            const unsigned l[] = {a.x, a.y, a.z, a.w};
            #pragma unroll
            for (unsigned j = 0; j < 16; ++j) {
                unsigned c = (t[j >> 2] >> (8u * (j & 3u))) & 255u;
                if (mode == 3u) c = 10u * c + 7u * ((l[j >> 2] >> (8u * (j & 3u))) & 255u);
                if (mask & (1u << j)) key = min(key, (c << 12) | (tid * 16u + j));
            }
        }
        const unsigned selected = route_min<buckets>(key, votes[mode & 1u]) & 4095u;
        remove(selected);
        return selected;
    };
    for (unsigned q = u->count; q < nodes / 4; ++q) {
        const unsigned start = mask ? (16u * tid + __ffs(mask) - 1u) : absent;
        const unsigned x = route_min<buckets>(start, votes[0]);
        remove(x);
        const unsigned y = choose(x, x, 1);
        const unsigned z = choose(y, x, 2);
        const unsigned t = choose(z, x, 3);
        if (!tid) u->cycles[q] = Quad{{uint16_t(x), uint16_t(y), uint16_t(z), uint16_t(t)}};
    }
}

__global__ void __launch_bounds__(256)
prepare_chains(const uint8_t* d, Plan* states, Quad* output) {
    const unsigned j = blockIdx.x * blockDim.x + threadIdx.x;
    const unsigned q = j & 1023u, layer = j >> 10;
    const auto* table = d + size_t(layer) * nodes * nodes;
    Plan* u = states + layer;
    const Quad t = u->cycles[q];
    const Options prices_q = weight_order::prices<nodes>(table, t);
    u->extras[q] = prices_q;
    if (q < 32u) {
        const unsigned r = weight_order::choice<nodes>(table, t, t, t, prices_q, q, 0);
        output[1024u * layer + join_step(q, 0u)] = weight_order::turn(t, r & 7u);
        u->free_sets[q] = q ? absent : 0u;
    }
}

template<bool Close>
__global__ void __launch_bounds__(256)
candidates(const uint8_t* d, Plan* states, const Quad* output, unsigned t) {
    const unsigned j = blockIdx.x * blockDim.x + threadIdx.x;
    const unsigned c = (j >> 10) & 31u, layer = j >> 15;
    const unsigned q = j & 1023u, w = q >> 5;
    Plan* u = states + layer;
    const bool free = u->free_sets[w] & (1u << (q & 31u));
    const auto* out = output + 1024u * layer;
    unsigned offer = absent;
    if (free) {
        const Quad prev = out[join_step(c, t - 1u)];
        const Quad first = out[join_step(c, 0u)];
        const auto* table = d + size_t(layer) * nodes * nodes;
        offer = weight_order::choice<nodes>(table, prev, first, u->cycles[q],
                                             u->extras[q], q, Close ? 62u : 2u);
    }
    const unsigned best = __reduce_min_sync(0xffffffffu, offer);
    if (!(q & 31u)) u->offers[c][w] = best;
}

// Each lane controls one group of 32 quartets. A lane can
// also offer its first free quartet when a previous chain has
// taken its best. Real costs are strictly below the fallback.
__global__ void __launch_bounds__(32)
allocate(Plan* states, Quad* output, unsigned t) {
    const unsigned layer = blockIdx.x, lane = threadIdx.x;
    Plan* u = states + layer;
    unsigned pool = u->free_sets[lane];
    unsigned order = absent;
    #pragma unroll
    for (unsigned i = 0; i < 32; ++i) {
        const unsigned c = (i + 11u * t) & 31u;
        const unsigned p = __reduce_min_sync(0xffffffffu, u->offers[c][lane]);
        if (lane == i) order = p;
    }
    #pragma unroll 1
    for (unsigned i = 0; i < 32; ++i) {
        const unsigned first = __reduce_min_sync(0xffffffffu, order);
        const unsigned idx = __ffs(__ballot_sync(0xffffffffu, order == first)) - 1u;
        const unsigned c = (idx + 11u * t) & 31u;
        if (lane == idx) order = absent;
        const unsigned proposed = u->offers[c][lane];
        unsigned value = (pool & (1u << ((proposed >> 3) & 31u))) ? proposed : absent;
        if (pool) {
            const unsigned j = (lane << 5) + __ffs(pool) - 1u;
            value = min(value, 0x80000000u | (j << 3));
        }
        const unsigned best = __reduce_min_sync(0xffffffffu, value);
        const unsigned q = (best >> 3) & 1023u;
        if (q / 32u == lane) {
            pool &= ~(1u << (q & 31u));
            output[1024u * layer + join_step(c, t)] = weight_order::turn(u->cycles[q], best & 7u);
        }
    }
    u->free_sets[lane] = pool;
}
} // namespace grouping

// Assign the same physical output index to the 64-byte row and
// adjusted bias. The first hidden matrix uses P0 on its input.
__global__ void __launch_bounds__(256)
repack_first(const uint4* __restrict__ raw, const uint32_t* __restrict__ raw_bias,
             const uint16_t* __restrict__ order, uint4* __restrict__ out,
             uint32_t* __restrict__ out_bias) {
    const unsigned i = blockIdx.x * 256u + threadIdx.x;
    const unsigned row = i / 4u, lane = i & 3u;
    const unsigned label = order[row];
    out[i] = raw[label * 4u + lane];
    if (!lane) out_bias[row] = raw_bias[label];
}

// Batched 4-layer reverse-order (W4..W1) SMEM-staged repack into preswizzled SW32 panels + R%2 RF bank-swapped bias.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = 3 - int(blockIdx.y); // W4 -> W3 -> W2 -> W1 so W1 finishes warmest in 60 MiB L2
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer) * 4096u;
    const uint16_t* P_in  = perm_all + size_t(layer == 0 ? 4 : layer - 1) * 4096u;
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) dst_b[wire::hidden_bias(t)] = raw_b[src_row];
    __syncthreads();

    const int panel = tid >> 3;        // 0..31
    const int vec = tid & 7;           // 0..7 (16 bytes each)
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    const int base_k = (panel << 7) | (half64 << 6) | (lane4 << 1);

    uint32_t out_words[4];
    #pragma unroll
    for (int w = 0; w < 4; ++w) {
        const int u0 = w * 4;
        const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
        const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
        const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
        const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
        out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
    }
    *reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t, panel * 128 + vec * 16)) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

// Swizzled W5 slices for the RS-WGMMA head, un-permuting L4's output channels via P4.
__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n ^ 1) * 4096u + P4[k_phys]];
}

struct AllModelPrgArgs {
    PrgMidstate mw[6];
    PrgMidstate mb[6];
    uint8_t* w0;
    uint8_t* b0;
    uint8_t* raw_w_14;
    uint8_t* raw_b_14;
    uint8_t* w5;
    uint8_t* b5;
};

__global__ void __launch_bounds__(256)
prg_fill_all_model_kernel(const __grid_constant__ AllModelPrgArgs args) {
    const uint32_t blk = blockIdx.x * blockDim.x + threadIdx.x;
    if (blk >= 2112004u) return;

    PrgMidstate mid;
    uint64_t ctr = 0;
    uint8_t* dst = nullptr;
    int bias_mode = 0; // 0: weight, 1: b0/b5 * Q_MUL, 2: (b1..4 - kOffset) * Q_MUL

    if (blk < 8192u) {
        mid = args.mw[0];
        ctr = blk;
        dst = args.w0 + size_t(ctr) * 32u;
    } else if (blk < 8704u) {
        mid = args.mb[0];
        ctr = blk - 8192u;
        dst = args.b0 + size_t(ctr) * 32u;
        bias_mode = 1;
    } else if (blk < 2105856u) {
        uint32_t rel = blk - 8704u;
        uint32_t lay = rel >> 19;          // 0..3
        ctr = rel & 524287u;
        mid = args.mw[lay + 1u];
        dst = args.raw_w_14 + (size_t(lay) * 524288u + size_t(ctr)) * 32u;
    } else if (blk < 2107904u) {
        uint32_t rel = blk - 2105856u;
        uint32_t lay = rel >> 9;           // 0..3
        ctr = rel & 511u;
        mid = args.mb[lay + 1u];
        dst = args.raw_b_14 + (size_t(lay) * 512u + size_t(ctr)) * 32u;
        bias_mode = 2;
    } else if (blk < 2112000u) {
        mid = args.mw[5];
        ctr = blk - 2107904u;
        dst = args.w5 + size_t(ctr) * 32u;
    } else {
        mid = args.mb[5];
        ctr = blk - 2112000u;
        dst = args.b5 + size_t(ctr) * 32u;
        bias_mode = 1;
    }

    uint32_t w[8];
    tpow::prg_block_mid(mid, ctr, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (bias_mode != 0) {
        const uint32_t sub = (bias_mode == 2) ? kOffset : 0u;
        #pragma unroll
        for (auto& v : w) {
            v = (v - sub) * tpow::Q_MUL;
        }
    }
    reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// In-graph 512T/128U head digest + L2-no-pollute 384-idle-thread S.part zeroing kernel:
// Phase 1 reads S.part via L1::no_allocate.L2::evict_first (preserving hot W1/W4 in 60 MiB L2);
// after __syncthreads(), warps 0..3 compute L1I-resident SHA-256 digests while warps 4..15 (384 warp-aligned
// threads) zero S.part[0..dirty_units-1] in place via L1::no_allocate.L2::evict_first (0 cudaMemsetAsync in run).
struct DigestInput {
    DigestMidstate mid;
    uint64_t first_unit;
    uint32_t valid_units;
    uint32_t dirty_units;
};

struct alignas(16) BatchInput {
#if TPOW_EMBED_V4
    tpow_embed_v4::EmbedInput embed;
#endif
    DigestInput digest;
};

constexpr int kDigestThreads = 512;
constexpr int kDigestUnits = 128;
constexpr int kDigestBlocks = (kBatchUnits + kDigestUnits - 1) / kDigestUnits; // 792 = 6 * 132 exact waves
static_assert((kDigestThreads % 128) == 0 && kDigestBlocks * kDigestUnits == kBatchUnits);
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);

__global__ void __launch_bounds__(kDigestThreads)
head_digest_graph_kernel(const DigestInput* __restrict__ in,
                         uint32_t* __restrict__ part,
                         const uint32_t* __restrict__ b5,
                         uint8_t* __restrict__ out) {
    const uint32_t u0 = blockIdx.x * uint32_t(kDigestUnits);
    const uint32_t dirty = in->dirty_units;
    if (u0 >= dirty) return;

    extern __shared__ __align__(16) uint32_t sy[][132];
    const uint32_t tid = threadIdx.x;
    const uint32_t valid = in->valid_units;
    const uint32_t cnt = (u0 < valid)
        ? ((valid - u0 < uint32_t(kDigestUnits)) ? (valid - u0) : uint32_t(kDigestUnits))
        : 0u;
    const uint32_t dirty_cnt = (dirty - u0 < uint32_t(kDigestUnits)) ? (dirty - u0) : uint32_t(kDigestUnits);

    const uint32_t f = tid & 127u, ln = tid & 31u;
    const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
    const uint2 bpair = __ldg(reinterpret_cast<const uint2*>(b5 + colx));
    const uint32_t off0 = (g * 32u + colx) >> 1;
    const uint32_t off1 = ((g + 8u) * 32u + colx) >> 1;

    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));

    uint4* __restrict__ p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += uint32_t(kDigestThreads)) {
        const uint32_t* plane = part + size_t(u0) * 512u + (i & ~31u) * 4u + (i & 31u);
        uint32_t x[4];
        #pragma unroll
        for (unsigned j = 0; j < 4; ++j) {
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                         : "=r"(x[j]) : "l"(plane + j * 32u), "l"(ef_pol) : "memory");
        }
        const uint4 v = make_uint4(x[0], x[1], x[2], x[3]);
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]);
#if TPOW_HEAD_WGMMA
        // W5 is packed with adjacent output rows exchanged. Use
        // the logical biases and put the bytes back before sy.
        y[off0] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bpair.y, v.y * tpow::Q_MUL + bpair.x, 0x0037));
        y[off1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bpair.y, v.w * tpow::Q_MUL + bpair.x, 0x0037));
#else
        y[off0] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bpair.x, v.y * tpow::Q_MUL + bpair.y, 0x0073));
        y[off1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bpair.x, v.w * tpow::Q_MUL + bpair.y, 0x0073));
#endif
    }
    __syncthreads();

    if (tid < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(in->mid, in->first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    } else if (tid >= uint32_t(kDigestUnits)) {
        const uint32_t ztid = tid - uint32_t(kDigestUnits);
        constexpr uint32_t kZeroThreads = uint32_t(kDigestThreads - kDigestUnits); // 384
        const uint32_t nvec = dirty_cnt * 128u;
        const uint32_t z = 0u;
        #pragma unroll 4
        for (uint32_t i = ztid; i < nvec; i += kZeroThreads) {
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                         :: "l"(p4 + i), "r"(z), "l"(ef_pol) : "memory");
        }
    }
}

#if !TPOW_EMBED_V4
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint64_t first_block, uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, first_block + blk, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}
#endif

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    bool flow_enabled = false;
    cudaStream_t tail_stream = nullptr;
    cudaEvent_t tail_done = nullptr;
    int8_t* next_bank = nullptr;
    int8_t* exchange = nullptr;
    unsigned *flow_sync = nullptr, *retry = nullptr, *host_retry = nullptr;
    bool use_host = false;
    bool vnni_host_alloc = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr;

    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
#endif
    cudaStream_t h2d = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t prepared[kSlots] = {};
    cudaEvent_t raw_ready = nullptr, labels_ready = nullptr, packed = nullptr;
    cudaGraphExec_t repack = nullptr, input_order = nullptr;
    bool use_cluster16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kSlots]{};
#else
    int8_t* x0[kSlots] = {};
#endif
    BatchInput* h_in = nullptr;         // 4-slot pinned Copy-Engine input ring
    BatchInput* d_in[kSlots] = {};      // 2-slot device BatchInput descriptors
    bool has_bundle_graphs = false;
    cudaGraphExec_t bundle_graph[kSlots] = {};
    LayerDev layers[6];
    uint16_t* perm = nullptr;           // 5 x 4096 uint16_t (P1..P4, P0)
    uint32_t* part = nullptr;           // [kBatchUnits][512] reduced L5 int32 partials (207.6 MiB, in-graph zeroed)
    uint2* w5p = nullptr;               // packed W5 slices (128 KiB)
    int8_t* page = nullptr;             // 9-page contiguous activation ring (kPages * kRows * 4096 = 6.96 GiB)
    uint8_t* hdig[kSlots] = {};
    cudaEvent_t done[kSlots] = {};
} S;

// The last page is free through the model's repacking pass.
// X and embedding for the first bundle use the preceding pages.
struct OrderStorage {
    uint8_t raw_w[67108864], raw_b[65536], d[67108864];
    uint16_t ones[16384];
    grouping::Plan layers[4];
    // P0 and P1..4 may now be under construction at the same time.
    alignas(128) uint8_t input_d[4096 * 4096];
    grouping::Plan input_state;
    alignas(16) uint8_t raw_w0[4096 * 64], raw_b0[4096 * 4];
};
constexpr size_t kPageBytes = size_t(kRows) * 4096u;
static_assert(kPages > kBundle && kPageBytes >= sizeof(OrderStorage));
static_assert(kPageBytes % alignof(OrderStorage) == 0);
OrderStorage* order_storage() {
    return reinterpret_cast<OrderStorage*>(S.page + kBundle * kPageBytes);
}

// Shared by W0 alone and by the four square products. L is the
// number of complete, disjoint 4096 by 4096 distance tables.
template<int L>
int choose_order(cudaStream_t st, const uint8_t* d, grouping::Plan* states, weight_order::Quad* out) {
    static_assert(L == 1 || L == 4);
    constexpr unsigned threads = 256;
    for (unsigned r = 0; r < grouping::rounds; ++r) {
        grouping::neighbors<<<4096 * L, grouping::buckets, 0, st>>>(d, states);
        CK(cudaGetLastError());
        grouping::propose<<<4096 * L, grouping::buckets, 0, st>>>(d, states);
        CK(cudaGetLastError());
        grouping::publish<<<L, 1024, 0, st>>>(states);
        CK(cudaGetLastError());
    }
    grouping::tail<<<L, grouping::buckets, 0, st>>>(d, states);
    CK(cudaGetLastError());
    grouping::prepare_chains<<<1024 * L / threads, threads, 0, st>>>(d, states, out);
    CK(cudaGetLastError());
    for (unsigned t = 1; t < 32; ++t) {
        if (t == 31u) {
            grouping::candidates<true><<<32768 * L / threads, threads, 0, st>>>(d, states, out, t);
        } else {
            grouping::candidates<false><<<32768 * L / threads, threads, 0, st>>>(d, states, out, t);
        }
        CK(cudaGetLastError());
        grouping::allocate<<<L, 32, 0, st>>>(states, out, t);
        CK(cudaGetLastError());
    }

    return 0;
}

// Use private scratch for P0. W1 consumes these labels at repack.
int order_first(cudaStream_t st) {
    auto* a = order_storage();
    auto* p0 = S.perm + 4 * 4096u;
    CK(cudaMemsetAsync(&a->input_state, 0, sizeof(grouping::Plan), st));
    input_distance<<<kOrderTriangle, kSmallThreads, 0, st>>>(
        reinterpret_cast<const int8_t*>(a->raw_w0), a->input_d);
    CK(cudaGetLastError());
    if (choose_order<1>(st, a->input_d, &a->input_state,
                        reinterpret_cast<weight_order::Quad*>(p0))) return -1;
    repack_first<<<64, 256, 0, st>>>(
        reinterpret_cast<const uint4*>(a->raw_w0), reinterpret_cast<const uint32_t*>(a->raw_b0),
        p0, reinterpret_cast<uint4*>(S.layers[0].w), S.layers[0].b);
    CK(cudaGetLastError());
    return 0;
}

int pack_model(cudaStream_t st) {
    auto* a = order_storage();
    auto* raw_w_14 = a->raw_w;
    auto* raw_b_14 = a->raw_b;
    auto* d = a->d;
    auto* states = a->layers;
    auto* out = reinterpret_cast<weight_order::Quad*>(S.perm);
    CK(cudaMemsetAsync(states, 0, sizeof(a->layers), st));
    count_rows<<<16384, 256, 0, st>>>(reinterpret_cast<const int8_t*>(raw_w_14), a->ones);
    CK(cudaGetLastError());
    bmma_dist_128x128_u8<<<dim3(kOrderTriangle, kOrderBlocks), kDistanceThreads, kDistanceBytes, st>>>(
        reinterpret_cast<const int8_t*>(raw_w_14), d, a->ones);
    CK(cudaGetLastError());

    if (choose_order<4>(st, d, states, out)) return -1;

#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(
        S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(
        S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}

// This is the only kernel which needs all five permutations.
int put_square_weights(cudaStream_t st) {
    auto* a = order_storage();
    auto* raw_w_14 = a->raw_w;
    auto* raw_b_14 = a->raw_b;
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        reinterpret_cast<const int8_t*>(raw_w_14),
        reinterpret_cast<const uint32_t*>(raw_b_14),
        S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());

    return 0;
}

// All pointers in the graph are stable. Each replay starts
// with new raw weights and resets every bit of the row state.
template<bool First>
bool capture_repack() {
    cudaGraph_t graph = nullptr;
    cudaStream_t st = First ? S.stream : S.side;
    if (cudaStreamBeginCapture(st, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = (First ? order_first(st) : pack_model(st)) == 0;
    const auto end = cudaStreamEndCapture(st, &graph);
    auto& ge = First ? S.input_order : S.repack;
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, st) == cudaSuccess && cudaStreamSynchronize(st) == cudaSuccess;
}

int make_model(const SeedWords& sw) {
    cudaStream_t st = S.stream;
    uint8_t* raw_w_14 = order_storage()->raw_w;
    uint8_t* raw_b_14 = order_storage()->raw_b;
    AllModelPrgArgs args{};
    for (unsigned l = 0; l < 6; ++l) {
        args.mw[l] = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        args.mb[l] = tpow::make_prg_midstate(sw, tpow::stream_b(l));
    }
    args.w0       = order_storage()->raw_w0;
    args.b0       = order_storage()->raw_b0;
    args.raw_w_14 = raw_w_14;
    args.raw_b_14 = raw_b_14;
    args.w5       = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b5       = reinterpret_cast<uint8_t*>(S.layers[5].b);

    prg_fill_all_model_kernel<<<(2112004u + 255u) / 256u, 256, 0, st>>>(args);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.raw_ready, st));
    CK(cudaStreamWaitEvent(S.side, S.raw_ready, 0));
    if (S.input_order) {
        CK(cudaGraphLaunch(S.input_order, st));
    } else if (order_first(st)) {
        return -1;
    }
    CK(cudaEventRecord(S.labels_ready, st));
    if (S.repack) {
        CK(cudaGraphLaunch(S.repack, S.side));
    } else if (pack_model(S.side)) {
        return -1;
    }
    CK(cudaStreamWaitEvent(S.side, S.labels_ready, 0));
    if (put_square_weights(S.side)) return -1;
    CK(cudaEventRecord(S.packed, S.side));
    return 0;
}

template<bool Full>
int launch_hidden_subgrid(int j, bool head, const int8_t* x_ptr, int8_t* y_ptr,
                          uint32_t* part_ptr, unsigned steps) {
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
#endif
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
    auto mainK = S.use_cluster16
        ? (head ? hidden<Full, kMainM, kMainN, true> : hidden<Full, kMainM, kMainN, false>)
        : (head ? hidden<Full, kMidM,  kMidN,  true> : hidden<Full, kMidM,  kMidN,  false>);
    CK(cudaLaunchKernelEx(&cfg, mainK, x_ptr, S.layers[j + 1].w, S.layers[j + 1].b, y_ptr,
                          (const uint2*)S.w5p, part_ptr, steps));

#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    cudaLaunchAttribute mattr{};
    mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
    mattr.val.launchCompletionEvent.event = S.mid_launched;
    cudaLaunchConfig_t mcfg{};
    mcfg.gridDim = kMidBlocks;
    mcfg.blockDim = 384;
    mcfg.dynamicSmemBytes = kSmem;
    mcfg.stream = S.side_mid;
    mcfg.attrs = &mattr;
    mcfg.numAttrs = 1;
    auto midK = head ? hidden<Full, kMidM, kMidN, true> : hidden<Full, kMidM, kMidN, false>;
    CK(cudaLaunchKernelEx(&mcfg, midK, x_ptr, S.layers[j + 1].w, S.layers[j + 1].b, y_ptr,
                          (const uint2*)S.w5p, part_ptr, steps));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif

    auto sideK = head ? hidden<Full, kSideM, kSideN, true> : hidden<Full, kSideM, kSideN, false>;
    sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
        x_ptr, S.layers[j + 1].w, S.layers[j + 1].b, y_ptr, S.w5p, part_ptr, steps);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

static_assert(flow::pages == kBundle && flow::bytes == kPageBytes);
constexpr unsigned kFlowPairs = 2;
static_assert(kFlowPairs == 1 || kFlowPairs == 2);
static_assert(kSlots == 2 && sizeof(unsigned) == 4);
constexpr size_t kFlowWords = 2 * flow::signals;

bool may_pair(unsigned valid, bool first) {
    return S.use_cluster16 && S.flow_enabled && !first && valid == kBatchUnits;
}
template<bool Last>
bool allow_flow() {
    auto kernel = flow_kernel<kMainM, kMainN, Last>;
    if (cudaFuncSetAttribute(kernel, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(flow_kernel<kMidM, kMidN, Last>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(flow_kernel<kSideM, kSideN, Last>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess)
        return false;
    cudaLaunchAttribute a{};
    a.id = cudaLaunchAttributeClusterDimension;
    a.val.clusterDim = {16, 1, 1};
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.attrs = &a;
    cfg.numAttrs = 1;
    int clusters = 0;
    return cudaOccupancyMaxActiveClusters(&clusters, kernel, &cfg) == cudaSuccess &&
           clusters >= int(kMainBlocks / 16);
}
int prepare_flow() {
    if (!S.use_cluster16) return 0;
    bool ok = allow_flow<false>();
    if constexpr (kFlowPairs == 2) ok = ok && allow_flow<true>();
    if constexpr (kFlowPairs == 2) {
        ok = ok && S.tail_stream && S.tail_done &&
             cudaFuncSetAttribute(flow_kernel_tail, cudaFuncAttributeMaxDynamicSharedMemorySize,
                                        kSmem) == cudaSuccess;
    }
    if (!ok) {
        (void)cudaGetLastError();
        return 0;
    }
    // A separate bank keeps source and destination independent even
    // when an entire stream has to drain without its partner.
    constexpr size_t bank_bytes = kBundle * flow::bytes;
    constexpr size_t space = bank_bytes + flow::ring_bytes + (kFlowWords + kSlots) * sizeof(unsigned);
    if (cudaMalloc(&S.next_bank, space) != cudaSuccess ||
        cudaMallocHost(&S.host_retry, kSlots * sizeof(unsigned)) != cudaSuccess) {
        (void)cudaGetLastError();
        if (S.next_bank) CK(cudaFree(S.next_bank));
        S.next_bank = nullptr;
        return 0;
    }
    S.exchange = S.next_bank + bank_bytes;
    S.flow_sync = reinterpret_cast<unsigned*>(S.exchange + flow::ring_bytes);
    S.retry = S.flow_sync + kFlowWords;
    CK(cudaMemsetAsync(S.exchange, 0, flow::ring_bytes, S.stream));
    CK(cudaStreamSynchronize(S.stream));
    S.flow_enabled = true;
    return 0;
}

template<bool Last>
int launch_flow(int slot) {
    constexpr unsigned layer = Last ? 3u : 1u;
    FlowArgs args{Last ? S.next_bank : S.page, Last ? nullptr : S.next_bank,
                  S.exchange, {S.layers[layer].w, S.layers[layer+1].w},
                  {S.layers[layer].b, S.layers[layer+1].b}, S.w5p, S.part,
                  S.flow_sync, S.flow_sync + flow::signals, S.retry + slot};
    CK(cudaMemsetAsync(S.flow_sync, 0, kFlowWords * sizeof(unsigned), S.stream));
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    if constexpr (Last) CK(cudaStreamWaitEvent(S.tail_stream, S.input_ready, 0));
    cudaLaunchAttribute a{}, m{};
    a.id = m.id = cudaLaunchAttributeLaunchCompletionEvent;
    a.val.launchCompletionEvent.event = S.launched;
    m.val.launchCompletionEvent.event = S.mid_launched;
    cudaLaunchConfig_t main{};
    main.gridDim = kMainBlocks;
    main.blockDim = 384;
    main.dynamicSmemBytes = kSmem;
    main.stream = S.stream;
    main.attrs = &a;
    main.numAttrs = 1;
    cudaLaunchConfig_t mid = main;
    mid.gridDim = kMidBlocks;
    mid.stream = S.side_mid;
    mid.attrs = &m;
    CK(cudaLaunchKernelEx(&main, flow_kernel<kMainM, kMainN, Last>, args));
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    CK(cudaLaunchKernelEx(&mid, flow_kernel<kMidM, kMidN, Last>, args));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    constexpr unsigned side_count = Last ? kSideBlocks - 2u : kSideBlocks;
    flow_kernel<kSideM, kSideN, Last><<<side_count, 384, kSmem, S.side>>>(args);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    if constexpr (Last) {
        CK(cudaStreamWaitEvent(S.tail_stream, S.mid_launched, 0));
        flow_kernel_tail<<<2, 384, kSmem, S.tail_stream>>>(args);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.tail_done, S.tail_stream));
    }
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    if constexpr (Last) CK(cudaStreamWaitEvent(S.stream, S.tail_done, 0));
    return 0;
}

int do_flow_bundle(int slot) {
    CK(cudaMemsetAsync(S.retry + slot, 0, sizeof(unsigned), S.stream));
    if (launch_flow<false>(slot)) return -1;
    if constexpr (kFlowPairs == 2) {
        if (launch_flow<true>(slot)) return -1;
    } else {
        for (int layer = 2; layer < 4; ++layer) {
            for (int page = 0; page < kBundle; ++page) {
                size_t off = size_t(page) * flow::bytes;
                bool head = layer == 3;
                auto* in = (head ? S.page : S.next_bank) + off;
                auto* out = head ? nullptr : S.page + off;
                auto* part = S.part + size_t(page) * kGridUnits * 512u;
                if (launch_hidden_subgrid<true>(layer, head, in, out, part, kTilesPerBlock)) return -1;
            }
        }
    }
    return 0;
}

// Choose which four whole clusters share the first activation band.
// Compare the two sets of activation rows in the first warm page.
// Every order reads the same data with the same three launch shapes.
constexpr unsigned pack_order(unsigned mask) {
    unsigned route = 0u, left = 0u, right = 4u;
    for (unsigned i = 0; i < 7; ++i) {
        const unsigned id = (mask & (1u << i)) ? left++ : right++;
        route |= id << (3u * i);
    }
    return route;
}
static_assert(pack_order(0x47u) == kDefaultOrder);

namespace strips {
constexpr int count = 35, sweeps = 5;
constexpr unsigned probe_units = 6u * 8u * 192u / 16u;
struct Results {
    unsigned order[count]{};
    float elapsed[count][sweeps]{};
    bool prepare() {
        int n = 0;
        for (unsigned m = 1u; m < 128u; ++m) {
            unsigned bits = 0;
            for (unsigned t = m; t; t &= t - 1u) ++bits;
            if (bits == 4) order[n++] = pack_order(m);
        }
        return n == count;
    }
    unsigned select() const {
        float med[count]{};
        int prior = 0;
        for (int i = 0; i < count; ++i) {
            if (order[i] == kDefaultOrder) prior = i;
            float row[sweeps];
            for (int j = 0; j < sweeps; ++j) {
                row[j] = elapsed[i][j];
                if (!(row[j] > 0.0f && row[j] < 1000.0f)) return kDefaultOrder;
                int k = j;
                while (k && row[k] < row[k - 1]) {
                    std::swap(row[k], row[k - 1]);
                    --k;
                }
            }
            med[i] = row[sweeps / 2];
        }
        int best = prior;
        for (int i = 0; i < count; ++i)
            if (med[i] < med[best]) best = i;
        // A close result is poor evidence for changing the old layout.
        // Require a margin and a win in the majority of paired sweeps.
        int wins = 0;
        for (int r = 0; r < sweeps; ++r)
            wins += elapsed[best][r] < elapsed[prior][r];
        return med[best] < 0.98f * med[prior] && wins > sweeps / 2
             ? order[best] : kDefaultOrder;
    }
};

constexpr int test_index(int pass, int j) {
    const int pos = pass & 1 ? count - 1 - j : j;
    return (pos * 17 + 9 * pass) % count;
}

template<unsigned Width>
__global__ __launch_bounds__(384, 1) __cluster_dims__(Width, 1, 1)
void compare(const int8_t* x, unsigned order, uint32_t* scratch) {
    constexpr unsigned start = Width == 16 ? 0u : (Width == 8 ? kMainBlocks : kMainBlocks + kMidBlocks);
    const unsigned block = start + blockIdx.x;
    const unsigned logical = Width == 16 ? main_row_id(block, order) : block;
    // The main grid fetches one 12 KiB cut per block and K256.
    // Normalize the smaller grids to the same load per block.
    // The first sixteen of their blocks jointly read one band.
    const unsigned row = 4u * (logical < 64u ? 0u : 1u) + (block & 3u);
    const unsigned plane = (block >> 3u) & 1u;
    const unsigned displacement = ((block >> 2u) & 1u) * 12288u;
    const auto* src = x + act_offset_tile(plane, row) + displacement;
    static_assert(kActRows == 768 && 4u * kXBytes == kActStride);
    static_assert(384u * sizeof(uint4) * 2u == 12288u);
    uint4 sum{};
    for (unsigned j = 0; j < 5; ++j) {
        #pragma unroll 4
        for (unsigned t = 0; t < 96; ++t) {
            // Visit six adjacent pairs of bands in the same order as
            // the main product, including the two retained W steps.
            const unsigned k = (t ^ (-((t >> 4u) & 1u) & 14u)) & 15u;
            const unsigned d = ((t >> 4u) * 64u + 2u * k) * kActStride;
            const auto* p = reinterpret_cast<const uint4*>(src + d);
            #pragma unroll
            for (unsigned h = 0; h < 2; ++h) {
                uint4 v;
                asm volatile("ld.global.cg.v4.u32 {%0,%1,%2,%3},[%4];"
                             : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                             : "l"(p + threadIdx.x + 384u * h) : "memory");
                sum.x += v.x;
                sum.y ^= v.y;
                sum.z += v.z;
                sum.w ^= v.w;
            }
        }
    }
    scratch[block * 384u + threadIdx.x] = sum.x ^ sum.y ^ sum.z ^ sum.w;
}

struct Events {
    cudaEvent_t start[count]{}, stop[count]{};
    ~Events() {
        for (int i = 0; i < count; ++i) {
            if (start[i]) (void)cudaEventDestroy(start[i]);
            if (stop[i]) (void)cudaEventDestroy(stop[i]);
        }
    }
};

int choose(Results& result) {
    if (!S.use_cluster16) return 0;
    if (!result.prepare()) return -1;
    // The setup is optional. Do not schedule a partial sweep.
    Events e;
    if (cudaFuncSetAttribute(compare<16>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(compare<16>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(compare<8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(compare<2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess) {
        (void)cudaGetLastError();
        return 0;
    }
    for (int i = 0; i < count; ++i) {
        if (cudaEventCreate(&e.start[i]) != cudaSuccess || cudaEventCreate(&e.stop[i]) != cudaSuccess) {
            (void)cudaGetLastError();
            return 0;
        }
    }
    cudaLaunchAttribute a{}, m{};
    a.id = m.id = cudaLaunchAttributeLaunchCompletionEvent;
    a.val.launchCompletionEvent.event = S.launched;
    m.val.launchCompletionEvent.event = S.mid_launched;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kMainBlocks;
    cfg.blockDim = 384;
    cfg.dynamicSmemBytes = kSmem;
    cfg.stream = S.stream;
    cfg.attrs = &a;
    cfg.numAttrs = 1;
    cudaLaunchConfig_t mid = cfg;
    mid.gridDim = kMidBlocks;
    mid.stream = S.side_mid;
    mid.attrs = &m;
    // Warmup has joined all streams. Two ordinary products put
    // 792 units of real activations into the first page. The second
    // page is now free for a per-thread checksum of every read.
    static_assert(probe_units <= kGridUnits && kPages >= 2u);
    auto* out = reinterpret_cast<uint32_t*>(S.page + kPageBytes);
    static_assert(132u * 384u * sizeof(uint32_t) <= kPageBytes);
    for (int r = 0; r <= sweeps; ++r) {
        for (int j = 0; j < count; ++j) {
            const int i = test_index(r, j);
            const unsigned id = result.order[i];
            CK(cudaEventRecord(e.start[i], S.stream));
            CK(cudaStreamWaitEvent(S.side_mid, e.start[i], 0));
            CK(cudaLaunchKernelEx(&cfg, compare<16>, S.page, id, out));
            CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
            CK(cudaLaunchKernelEx(&mid, compare<8>, S.page, id, out));
            CK(cudaEventRecord(S.mid_done, S.side_mid));
            CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
            compare<2><<<kSideBlocks, 384, kSmem, S.side>>>(S.page, id, out);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
            CK(cudaEventRecord(e.stop[i], S.stream));
        }
        CK(cudaStreamSynchronize(S.stream));
        if (r != 0) for (int i = 0; i < count; ++i)
            CK(cudaEventElapsedTime(&result.elapsed[i][r - 1], e.start[i], e.stop[i]));
    }
    const unsigned selected = result.select();
    if (selected != kDefaultOrder)
        CK(cudaMemcpyToSymbol(layer_order, &selected, sizeof(selected), 0, cudaMemcpyHostToDevice));
    return 0;
}
}  // namespace strips

constexpr unsigned dirty_units_for(unsigned valid) {
    const unsigned full_g = valid / kGridUnits;
    const unsigned rem = valid % kGridUnits;
    return full_g * kGridUnits + units_for_steps(steps_for_units(rem));
}
static_assert(kGridUnits % 792u == 0u);

// Executes a full or partial bundle (1 <= valid <= kBatchUnits) on S.stream:
// 1. Single multi-page embed launch writing pages 0..P-1 into S.page[0..P-1].
// 2. Use two pairs of products on eligible full bundles, otherwise the rolling page schedule.
// 3. In-stream head_digest_graph_kernel computing digests to S.hdig[slot] and zeroing S.part[0..dirty-1].
int emit_bundle_ops(int slot, unsigned valid, bool full_graph = false, bool first = false) {
    const int P = int((valid + kGridUnits - 1u) / kGridUnits);
    const unsigned last_units = valid - unsigned(P - 1) * kGridUnits;
    const unsigned last_steps = steps_for_units(last_units);
    const int total_embed_rows = (P - 1) * int(kRows) + int(embed_rows_for(last_steps));

#if TPOW_EMBED_V4
    if (S.embed_op[slot].run(S.stream, 0, total_embed_rows, first ? 42 : 0) != 0) return -1;
#else
    embed<<<unsigned(total_embed_rows) / 64u * 16u, 128, 0, S.stream>>>(
        S.x0[slot], S.layers[0].w, S.layers[0].b, S.page);
    CK(cudaGetLastError());
#endif

    if (first) {
        CK(cudaStreamWaitEvent(S.stream, S.packed, 0));
    }
    const int ring = P + 1;
    auto page_ptr = [&](int idx) -> int8_t* {
        return S.page + size_t(idx) * kRows * 4096ull;
    };

    const bool paired = may_pair(valid, first);
    if (paired) {
        if (do_flow_bundle(slot)) return -1;
    } else {
        for (int j = 0; j < 4; ++j) {
            const bool head = (j == 3);
            for (int g = 0; g < P; ++g) {
                const int in_slot  = (g + 4 * ring - j) % ring;
                const int out_slot = (g + 4 * ring - (j + 1)) % ring;
                const int8_t* x_ptr = page_ptr(in_slot);
                int8_t* y_ptr = head ? nullptr : page_ptr(out_slot);
                uint32_t* part_ptr = S.part + size_t(g) * kGridUnits * 512ull;
                const unsigned g_units = (g + 1 < P) ? kGridUnits : last_units;
                const unsigned g_steps = steps_for_units(g_units);
                if (g_steps == kTilesPerBlock) {
                    if (launch_hidden_subgrid<true>(j, head, x_ptr, y_ptr, part_ptr, kTilesPerBlock) != 0) return -1;
                } else {
                    if (launch_hidden_subgrid<false>(j, head, x_ptr, y_ptr, part_ptr, g_steps) != 0) return -1;
                }
            }
        }
    }

    const unsigned dig_blocks = full_graph
        ? unsigned(kDigestBlocks)
        : (dirty_units_for(valid) + unsigned(kDigestUnits) - 1u) / unsigned(kDigestUnits);
    head_digest_graph_kernel<<<dig_blocks, kDigestThreads, kDigestSmem, S.stream>>>(
        &S.d_in[slot]->digest, S.part, S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    if (paired)
        CK(cudaMemcpyAsync(S.host_retry + slot, S.retry + slot, sizeof(unsigned),
                           cudaMemcpyDeviceToHost, S.stream));
    return 0;
}

#if TPOW_GRID_GRAPHS
void destroy_bundle_graphs() {
    for (auto& ge : S.bundle_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    S.has_bundle_graphs = false;
}

bool capture_bundle(int slot) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = emit_bundle_ops(slot, kBatchUnits, true) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.bundle_graph[slot];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_bundle_graphs() {
    for (int slot = 0; slot < kSlots; ++slot) {
        if (!capture_bundle(slot)) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_bundle_graphs();
            return;
        }
    }
    S.has_bundle_graphs = (cudaStreamSynchronize(S.stream) == cudaSuccess);
}
#endif

// Intel AMX device-side weight packer fallback (unused on Zen 4 VNNI where CPU workers pack directly).
__global__ void __launch_bounds__(256)
pack_amx(PrgMidstate mw, PrgMidstate mb, unsigned stripes, unsigned blocks, unsigned out,
         uint32_t* packed, uint32_t* bias) {
    const unsigned index = blockIdx.x * blockDim.x + threadIdx.x;
    uint32_t words[8];
    if (index < blocks) {
        const unsigned lane = index % 32;
        const unsigned tile = index / 32;
        const unsigned row = tile / stripes * 32 + lane;
        const unsigned counter = row * stripes + tile % stripes;
        tpow::prg_block_mid(mw, counter, words);
        const unsigned base = (tile / 2) * 512 + (lane / 16) * 256 +
                              (tile % 2) * 128 + lane % 16;
        #pragma unroll
        for (int i = 0; i < 8; ++i) packed[base + i * 16] = tpow::bswap32(words[i]);
    } else if (index - blocks < out / 8) {
        const unsigned counter = index - blocks;
        tpow::prg_block_mid(mb, counter, words);
        #pragma unroll
        for (int i = 0; i < 8; ++i) {
            uint32_t b = tpow::bswap32(words[i]);
            b *= tpow::Q_MUL;
            bias[counter * 8 + i] = b;
        }
    }
}

int prepare_host_amx(const SeedWords& sw) {
    for (int l = 0; l < 6; ++l) {
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const unsigned blocks = in * out / 32u;
        pack_amx<<<(blocks + out / 8u + 255u) / 256u, 256, 0, S.aux>>>(
            tpow::make_prg_midstate(sw, tpow::stream_w(l)),
            tpow::make_prg_midstate(sw, tpow::stream_b(l)),
            in / 32u, blocks, out,
            reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)),
            S.device_model->b + l * amx::width);
        CK(cudaGetLastError());
    }
    CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                       cudaMemcpyDeviceToHost, S.aux));
    CK(cudaEventRecord(S.host_ready, S.aux));
    return 0;
}

struct HostTail {
    bool running = false;
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        return amx::join();
    }
};

int prepare_batch(const PrgMidstate& xmid, const DigestMidstate& dmid,
                  uint64_t first, unsigned valid, int ring_slot, int slot, cudaStream_t st) {
    BatchInput& hin = S.h_in[ring_slot & 3];
#if TPOW_EMBED_V4
    hin.embed = {xmid, first * 32ull, valid * 32u};
#else
    uint64_t blocks = (uint64_t(valid) * 1024ull + 31ull) / 32ull;
    unsigned grid = unsigned((blocks + 255ull) / 256ull);
    prg_fill_kernel<<<grid, 256, 0, st>>>(
        xmid, first * 32ull, uint64_t(valid) * 1024ull, reinterpret_cast<uint8_t*>(S.x0[slot]));
    CK(cudaGetLastError());
#endif
    hin.digest = {dmid, first, valid, dirty_units_for(valid)};
    CK(cudaMemcpyAsync(S.d_in[slot], &hin, sizeof(BatchInput), cudaMemcpyHostToDevice, st));
    CK(cudaEventRecord(S.prepared[slot], st));
    return 0;
}

// Preserve the activation-read choice unless an alternative also
// wins on a complete bundle. Probe only with the initialized model
// and warm input. Each of three layouts occupies every time slot.
namespace strips {
struct Shortlist {
    unsigned route[3]{};
    float duration[3][3]{};
    bool build(const Results& all) {
        float low[2]{1000.0f,1000.0f};
        route[0] = all.select();
        int n = 0;
        for (int j = 0; j < count; ++j) {
            float t[sweeps];
            for (int i = 0; i < sweeps; ++i) {
                t[i] = all.elapsed[j][i];
                if (!(t[i] > 0.0f && t[i] < 1000.0f)) return false;
                for (int k = i; k && t[k] < t[k-1]; --k) std::swap(t[k], t[k-1]);
            }
            if (all.order[j] == route[0]) continue;
            const float m = t[sweeps/2];
            if (m < low[1]) {
                low[1] = m;
                route[2] = all.order[j];
                if (low[1] < low[0]) {
                    std::swap(low[0], low[1]);
                    std::swap(route[1], route[2]);
                }
                ++n;
            }
        }
        return n >= 2 && route[1] != route[2] && route[1] && route[2];
    }
    unsigned winner() const {
        int best = 0;
        float limit = 0.996f;
        for (int j = 0; j < 3; ++j)
            for (float v : duration[j])
                if (!(v > 0.0f && v < 1000.0f)) return route[0];
        for (int j = 1; j < 3; ++j) {
            float q[3];
            for (int i = 0; i < 3; ++i) q[i] = duration[j][i] / duration[0][i];
            if (q[0] > q[1]) std::swap(q[0],q[1]);
            if (q[1] > q[2]) std::swap(q[1],q[2]);
            if (q[0] > q[1]) std::swap(q[0],q[1]);
            if (q[2] < 1.0f && q[1] < limit) {
                best = j;
                limit = q[1];
            }
        }
        return route[best];
    }
};

int compare_bundles(const Results& all, const PrgMidstate& xmid,
                    const DigestMidstate& dmid, unsigned check_units) {
    Shortlist q;
    if (!S.flow_enabled || !q.build(all)) return 0;
    Events events;
    if (cudaEventCreate(&events.start[0]) != cudaSuccess ||
        cudaEventCreate(&events.stop[0]) != cudaSuccess) {
        (void)cudaGetLastError();
        return 0;
    }
    // Slot zero retains the earlier rolling-page digests for the
    // CPU self-test. A spare pinned word stages each constant upload.
    constexpr int slot = 1;
    auto install = [&](unsigned id) -> int {
        S.host_retry[0] = id;
        CK(cudaMemcpyToSymbolAsync(layer_order, S.host_retry, sizeof(id),
                                   0, cudaMemcpyHostToDevice, S.stream));
        return 0;
    };
    if (prepare_batch(xmid, dmid, 0, kBatchUnits, slot, slot, S.stream)) return -1;
    CK(cudaMemsetAsync(S.next_bank, 0, size_t(kBundle) * flow::bytes, S.stream));
    bool ok = true;
    for (int visit = -1; visit < 9; ++visit) {
        const int round = visit < 0 ? 0 : visit / 3;
        const int j = visit < 0 ? 0 : (visit + round) % 3;
        if (install(q.route[j])) return -1;
        CK(cudaEventRecord(events.start[0], S.stream));
        if (emit_bundle_ops(slot, kBatchUnits, true, false)) return -1;
        CK(cudaEventRecord(events.stop[0], S.stream));
        CK(cudaStreamSynchronize(S.stream));
        if (S.host_retry[slot]) {
            ok = false;
            break;
        }
        if (__builtin_memcmp(S.hdig[0], S.hdig[slot], 16u * check_units) != 0) {
            S.flow_enabled = false;
            ok = false;
            break;
        }
        if (visit >= 0)
            CK(cudaEventElapsedTime(&q.duration[j][round], events.start[0], events.stop[0]));
    }
    if (install(ok ? q.winner() : q.route[0])) return -1;
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048u, S.stream));
    CK(cudaMemsetAsync(S.retry, 0, kSlots * sizeof(unsigned), S.stream));
    CK(cudaStreamSynchronize(S.stream));
    S.host_retry[0] = S.host_retry[slot] = 0;
    return 0;
}
}  // namespace strips

int launch_bundle(int slot, unsigned valid, bool first) {
    // The model dependency belongs only to the initial bundle.
    // Replayed graphs use the normal path after the first join.
    if (first) return emit_bundle_ops(slot, valid, false, true);
#if TPOW_GRID_GRAPHS
    if (valid == kBatchUnits && S.has_bundle_graphs) {
        CK(cudaGraphLaunch(S.bundle_graph[slot], S.stream));
        return 0;
    }
#endif
    return emit_bundle_ops(slot, valid, false);
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    CK(cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync));
    CK(cudaSetDevice(0));
    int least_prio = 0, greatest_prio = 0;
    CK(cudaDeviceGetStreamPriorityRange(&least_prio, &greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side, cudaStreamNonBlocking, greatest_prio));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
#endif
    if constexpr (kFlowPairs == 2) {
        if (cudaStreamCreateWithPriority(&S.tail_stream, cudaStreamNonBlocking, greatest_prio) != cudaSuccess ||
            cudaEventCreateWithFlags(&S.tail_done, cudaEventDisableTiming) != cudaSuccess)
            (void)cudaGetLastError();
    }
    CK(cudaStreamCreateWithPriority(&S.h2d, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.perm, size_t(5) * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_graph_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
    CK(cudaMallocHost(&S.h_in, 4 * sizeof(BatchInput)));
    for (int slot = 0; slot < kSlots; ++slot) {
        CK(cudaMalloc(&S.d_in[slot], sizeof(BatchInput)));
#if !TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[slot], size_t(kBatchUnits) * 1024));
#endif
        CK(cudaEventCreateWithFlags(&S.prepared[slot], cudaEventDisableTiming));
        CK(cudaMallocHost(&S.hdig[slot], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[slot], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaMalloc(&S.part, size_t(kBatchUnits) * 2048));
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
    CK(cudaMalloc(&S.page, size_t(kPages) * kRows * p.d));

    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.raw_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.labels_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.packed, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO == 2
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
#endif
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM,  kMidN>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kMidM,  kMidN>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM,  kMidN,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kMidM,  kMidN,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA Cluster<4,4,1> support; fall back cleanly to portable 8-CTA Cluster<4,2,1>.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<true,  kMainM, kMainN>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  kMainM, kMainN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  kMainM, kMainN, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true,  kMainM, kMainN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, kMainM, kMainN>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, kMainM, kMainN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, kMainM, kMainN, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, kMainM, kMainN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, kMainM, kMainN>, &probe_cfg) == cudaSuccess &&
            num_clusters >= int(kMainBlocks / 16)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int slot = 0; slot < kSlots; ++slot) {
            if (S.embed_op[slot].init(int(kBundle * kRows), int(kBatchUnits * 16),
                                      reinterpret_cast<const int8_t*>(&S.d_in[slot]->embed),
                                      S.layers[0].w, S.layers[0].b, S.page, sm_count) != 0) return -1;
        }
    }
#endif

    // One-time initial zeroing of S.part (every subsequent full or partial bundle re-zeroes
    // its dirty prefix inside head_digest_graph_kernel on S.stream before returning).
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048u, S.stream));

    CK(cudaFuncSetAttribute(bmma_dist_128x128_u8, cudaFuncAttributeMaxDynamicSharedMemorySize, kDistanceBytes));
    if (!capture_repack<true>()) {
        (void)cudaGetLastError();
        if (S.input_order) CK(cudaGraphExecDestroy(S.input_order));
        S.input_order = nullptr;
    }
    if (!capture_repack<false>()) {
        (void)cudaGetLastError();
        if (S.repack) CK(cudaGraphExecDestroy(S.repack));
        S.repack = nullptr;
    }

    constexpr unsigned kWarmUnits = 792;
    static_assert(kWarmUnits <= kGridUnits && kWarmUnits >= strips::probe_units);
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw)) return -1;
    if (prepare_batch(xmid, dmid, 0, kWarmUnits, 0, 0, S.stream)) return -1;
    if (emit_bundle_ops(0, kWarmUnits, false, true) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        CK(cudaMemsetAsync(S.part, 0, size_t(kWarmUnits) * 2048u, S.stream));
        if (prepare_batch(xmid, dmid, 0, kWarmUnits, 0, 0, S.stream) ||
            emit_bundle_ops(0, kWarmUnits, false, true)) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }

    strips::Results warm_read;
    if (strips::choose(warm_read) || prepare_flow() ||
        strips::compare_bundles(warm_read, xmid, dmid, kWarmUnits)) return -1;

#if TPOW_GRID_GRAPHS
    try_capture_bundle_graphs();
    if (!S.has_bundle_graphs && S.flow_enabled) {
        (void)cudaGetLastError();
        S.flow_enabled = false;
        try_capture_bundle_graphs();
    }
    if (!S.has_bundle_graphs && S.use_cluster16) {
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        try_capture_bundle_graphs();
    }
#endif

    if (amx::supported()) {
        if (amx::is_vnni()) {
            S.host_model = amx::alloc_vnni_model();
            if (S.host_model) {
                S.vnni_host_alloc = true;
                S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host && S.host_model) {
                amx::free_vnni_model(S.host_model);
                S.host_model = nullptr;
                S.vnni_host_alloc = false;
            }
        } else {
            if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
                    == cudaSuccess) {
                if (prepare_host_amx(sw)) return -1;
                CK(cudaEventSynchronize(S.host_ready));
                S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host) {
                (void)cudaGetLastError();
                if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
                if (S.host_model) (void)cudaFreeHost(S.host_model);
                if (S.device_model) (void)cudaFree(S.device_model);
                S.host_ready = nullptr;
                S.host_model = nullptr;
                S.device_model = nullptr;
            }
        }
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    if (make_model(sw)) return -1;
    HostTail host;
    const bool assist = S.use_host && n_units >= 2ull * kBatchUnits;
    const bool vnni_host = assist && amx::is_vnni();
    if (assist) {
        amx::begin(seed, first_unit + n_units, n_units);
        if (vnni_host) {
            amx::launch(S.host_model);
            host.running = true;
        }
    }

    if (assist && !vnni_host && prepare_host_amx(sw)) return -1;

    struct PendingBatch { uint64_t first; unsigned valid; bool paired; };
    PendingBatch pending[kSlots]{};
    int n_pend = 0;
    uint64_t cur = 0, gpu_limit = n_units, b = 0;
    unsigned suffix = 0;

    auto pick_valid = [&](uint64_t rem) -> unsigned {
        if (!host.running) {
            return rem < kBatchUnits ? unsigned(rem) : kBatchUnits;
        }
        if (!vnni_host) {
            constexpr unsigned reserve = unsigned(amx::max_units);
            if (rem >= uint64_t(kBatchUnits) + reserve) return kBatchUnits;
            if (rem > uint64_t(kGridUnits) + reserve) {
                const uint64_t safe_grids = (rem - reserve - 1ull) / kGridUnits;
                if (safe_grids >= 1) {
                    const uint64_t safe_u = safe_grids * kGridUnits;
                    return safe_u < kBatchUnits ? unsigned(safe_u) : kBatchUnits;
                }
            }
            return 0u;
        }
        const uint64_t comp = amx::completed();
        if (rem > uint64_t(kBatchUnits) + uint64_t(amx::vnni_max_units) ||
            rem > uint64_t(kBatchUnits) + comp) {
            return kBatchUnits;
        }
        const uint64_t reserve = comp + 4096ull;
        if (rem > uint64_t(kGridUnits) + reserve) {
            uint64_t safe_grids = (rem - reserve - 1ull) / kGridUnits;
            if (safe_grids > uint64_t(kBundle)) safe_grids = uint64_t(kBundle);
            return unsigned(safe_grids * kGridUnits);
        }
        return 0u;
    };

    while (cur < gpu_limit || n_pend > 0) {
        if (n_pend == kSlots || (cur >= gpu_limit && n_pend > 0)) {
            const int rslot = int((b - unsigned(n_pend)) & 1u);
            CK(cudaEventSynchronize(S.done[rslot]));
            const PendingBatch done_b = pending[rslot];
            // The input descriptor still belongs to this slot. A
            // different bundle may already be queued on the stream,
            // so replay after that work before emitting this slot.
            if (done_b.paired && S.host_retry[rslot]) {
                S.flow_enabled = false;
                S.has_bundle_graphs = false;
                if (emit_bundle_ops(rslot, done_b.valid, false, false)) return -1;
                CK(cudaStreamSynchronize(S.stream));
            }
            --n_pend;
            if (host.running) {
                const uint64_t confirmed = (done_b.first - first_unit) + done_b.valid;
                amx::observe(n_units, confirmed, kBatchUnits, kGridUnits);
            }
            if (emit(emit_ctx, S.hdig[rslot], done_b.valid) != 0) return -1;
            if (cur >= gpu_limit && n_pend == 0) break;
        }

        if (cur < gpu_limit) {
            unsigned valid = pick_valid(gpu_limit - cur);
            if (valid == 0u && host.running) {
                const unsigned done = host.finish();
                const uint64_t rem = n_units - cur;
                suffix = done > rem ? unsigned(rem) : done;
                gpu_limit = n_units - suffix;
                if (cur >= gpu_limit) continue;
                valid = pick_valid(gpu_limit - cur);
            }

            const int slot = int(b & 1u);
            const uint64_t first = first_unit + cur;
            if (prepare_batch(xmid, dmid, first, valid, int(b & 3u), slot, S.h2d)) return -1;
            CK(cudaStreamWaitEvent(S.stream, S.prepared[slot], 0));
            if (launch_bundle(slot, valid, b == 0)) return -1;
            CK(cudaEventRecord(S.done[slot], S.stream));

            if (assist && !vnni_host && b == 0) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }

            pending[slot] = {first, valid, may_pair(valid, b == 0)};
            ++n_pend;
            cur += valid;
            ++b;
        }
    }

    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
