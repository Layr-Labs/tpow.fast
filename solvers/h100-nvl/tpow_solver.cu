// TPoW-v1 Hopper sm_90a + Zen 4 AVX-512 VNNI / AMX solver:
// - 4-strip intra-TPC stationary-W topology: 112 Cluster<2,8,1> Main + 8 Cluster<2,4,1> Mid +
//   12 Cluster<1,2,1> Side (kTilesPerBlock = 128, kBundle = 8, kRows = 202,752, 24.75 MiB/subgrid S.part).
// - Zero-idle K=8 layer-batched execution over a 9-page activation ring with single-launch multi-page embed,
//   reverse W4..W1 weight repack, explicit L1::no_allocate.L2::evict_first Y stores, and L2::evict_first UBLKRED.
// - Zero-conflict R%2 register-file bank swap (0/128 IMAD conflicts), 2-bit kOffset = 0x00140000u hidden origin,
//   1-bit kHeadOffset = 0x00400000u positive-domain L5 projection, and overlapped 2-batch RS-WGMMA head.
// - In-graph 512T/128U head_digest_graph_kernel with 384-idle-thread .cs S.part zeroing (0 cudaMemsetAsync in run).
// - Zero-CALL upper-triangular BMMA.168256.AND.POPC Raw8 distances + asymmetric 7:6 hot-pair stride-8 D4 ordering.
// - Pure-CPU 2-worker 16-way AVX-512 VNNI packer + zero-spill 6x64 inline-ASM VNNI suffix with pre-final safe split.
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
#include "schedule.cuh"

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

// Low-Hamming 2-bit positive hidden accumulator offset (0x00140000 = 1,310,720 = 2^20 + 2^18)
// and 1-bit strictly-positive head projection origin (0x00400000 = 4,194,304 > 256 * 16,256):
// eliminates sign-bit zero-crossing carries across hidden accumulators, head RS-WGMMA, SMEM, and L2 UBLKRED.
constexpr uint32_t kOffset = 0x00140000u;
constexpr uint32_t kHeadOffset = 0x00400000u;
static_assert((1u << 26) + kOffset < (1u << 31));
static_assert(kHeadOffset > 256u * 16256u && 16ull * kHeadOffset < (1ull << 28));

template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint2* prefetched = nullptr, uint32_t* next = nullptr) {
    const int tid = threadIdx.x;
    const int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    const int lane = tid & 3;
    int8_t* dst0 = y + (Preload ? size_t(act_offset_tile(unsigned(col) >> 7, unsigned(row)) + unsigned(r & ~63) * 128u)
                                : act_offset(unsigned(col) >> 7, unsigned(r & ~63)))
                     + wire::xvec<64>(unsigned(r & 63), unsigned(lane));
    uint64_t y_policy = 0;
    if constexpr (Preload) {
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(y_policy));
    }
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t z0[4], z1[4];
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            const uint2 b0 = (Preload && g == 0 && q < 2) ? prefetched[2 * q + 0] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * q + 0) * 8 + lane * 2);
            const uint2 b1 = (Preload && g == 0 && q < 2) ? prefetched[2 * q + 1] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + (2 * q + 1) * 8 + lane * 2);
            // When Preload == true (L1..L3 hidden), repack_hidden_sw128_4_kernel swaps even/odd bias
            // pairs (dst_b[t ^ 1]) so b.y (odd reg) pairs with c[even] (even reg) and b.x (even reg)
            // pairs with c[odd] (odd reg), eliminating 128/128 R%2 register-file bank conflicts.
            const uint32_t b0_ev = Preload ? b0.y : b0.x, b0_od = Preload ? b0.x : b0.y;
            const uint32_t b1_ev = Preload ? b1.y : b1.x, b1_od = Preload ? b1.x : b1.y;
            const int a0 = g * 32 + q * 8;
            const uint32_t v00 = c[a0 + 0] * tpow::Q_MUL + b0_ev;
            const uint32_t v01 = c[a0 + 1] * tpow::Q_MUL + b0_od;
            const uint32_t v10 = c[a0 + 2] * tpow::Q_MUL + b0_ev;
            const uint32_t v11 = c[a0 + 3] * tpow::Q_MUL + b0_od;
            const uint32_t v02 = c[a0 + 4] * tpow::Q_MUL + b1_ev;
            const uint32_t v03 = c[a0 + 5] * tpow::Q_MUL + b1_od;
            const uint32_t v12 = c[a0 + 6] * tpow::Q_MUL + b1_ev;
            const uint32_t v13 = c[a0 + 7] * tpow::Q_MUL + b1_od;
            if constexpr (Preload) {
                #pragma unroll
                for (int k = 0; k < 8; ++k) {
                    asm volatile("mov.b32 %0, %1;" : "=r"(next[a0 + k]) : "n"(kOffset));
                }
            }
            z0[q] = pack_top(v00, v01, v02, v03);
            z1[q] = pack_top(v10, v11, v12, v13);
        }
        int8_t* dst_g = dst0 + size_t(g >> 1) * kActStride + (g & 1) * 4096;
        if constexpr (Preload) {
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]), "l"(y_policy) : "memory");
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]), "l"(y_policy) : "memory");
        } else {
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst_g), "r"(z0[0]), "r"(z0[1]), "r"(z0[2]), "r"(z0[3]) : "memory");
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst_g + 512), "r"(z1[0]), "r"(z1[1]), "r"(z1[2]), "r"(z1[3]) : "memory");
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

template<int M, int N>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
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
    for (auto& v : h) v = kHeadOffset;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.y;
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
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 2048;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}
#endif

// Overlapped 2-batch positive-domain RS-WGMMA head epilogue:
// - Bank-swapped b0.y / b0.x (0/128 R%2 RF bank conflicts), skip wg == 2 hbar self-wait,
//   positive-domain h[0..15] = kHeadOffset (0x00400000u), and L2::evict_first 8 KiB UBLKRED.
__device__ __forceinline__ void head_epilogue_wg_opt(
    uint32_t* c, int row, int col, const uint32_t* bias,
    uint32_t* __restrict__ part, unsigned stage,
    unsigned hbar, int parity, int wg, unsigned elected,
    const uint2* prefetched, uint32_t* next) {
    (void)col;
    const unsigned tid = threadIdx.x;
    const unsigned lane = tid & 31u, t = lane & 3u, warp = tid >> 5;

    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            const uint2 b0 = (kc == 0) ? prefetched[2 * q + 0]
                : *reinterpret_cast<const uint2*>(bias + kc * 32 + (2 * q + 0) * 8 + t * 2);
            const uint2 b1 = (kc == 0) ? prefetched[2 * q + 1]
                : *reinterpret_cast<const uint2*>(bias + kc * 32 + (2 * q + 1) * 8 + t * 2);
            const int base_c = kc * 16 + q * 8;
            const uint32_t v00 = c[base_c + 0] * tpow::Q_MUL + b0.y;
            const uint32_t v01 = c[base_c + 1] * tpow::Q_MUL + b0.x;
            const uint32_t v10 = c[base_c + 2] * tpow::Q_MUL + b0.y;
            const uint32_t v11 = c[base_c + 3] * tpow::Q_MUL + b0.x;
            const uint32_t v02 = c[base_c + 4] * tpow::Q_MUL + b1.y;
            const uint32_t v03 = c[base_c + 5] * tpow::Q_MUL + b1.x;
            const uint32_t v12 = c[base_c + 6] * tpow::Q_MUL + b1.y;
            const uint32_t v13 = c[base_c + 7] * tpow::Q_MUL + b1.x;
            a0[kc][2 * q + 0] = pack_top(v00, v01, v02, v03);
            a0[kc][2 * q + 1] = pack_top(v10, v11, v12, v13);
        }
    }

    if (wg == 2) {
        asm volatile("cp.async.wait_group 0;" ::: "memory");
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("barrier.sync 3, 128;" ::: "memory");
        if (tid == 256u)
            asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(hbar) : "memory");
    } else {
        wait_stage(hbar, parity);
    }

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) x = kHeadOffset;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    const uint32_t bsm16 = (bsm >> 4) + (1u << 16);
    constexpr uint64_t bhigh = (1ull << 62) | (64ull << 32);

    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a0[kc][0], a0[kc][1], a0[kc][2], a0[kc][3],
            bhigh | uint64_t(bsm16 + kc * 2u),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
    }
#else
    (void)bsm16; (void)bhigh;
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        const int kc_full = kc + 4;
        #pragma unroll
        for (int q = 0; q < 2; ++q) {
            const uint2 b0 = *reinterpret_cast<const uint2*>(bias + kc_full * 32 + (2 * q + 0) * 8 + t * 2);
            const uint2 b1 = *reinterpret_cast<const uint2*>(bias + kc_full * 32 + (2 * q + 1) * 8 + t * 2);
            const int base_c = kc_full * 16 + q * 8;
            const uint32_t v00 = c[base_c + 0] * tpow::Q_MUL + b0.y;
            const uint32_t v01 = c[base_c + 1] * tpow::Q_MUL + b0.x;
            const uint32_t v10 = c[base_c + 2] * tpow::Q_MUL + b0.y;
            const uint32_t v11 = c[base_c + 3] * tpow::Q_MUL + b0.x;
            const uint32_t v02 = c[base_c + 4] * tpow::Q_MUL + b1.y;
            const uint32_t v03 = c[base_c + 5] * tpow::Q_MUL + b1.x;
            const uint32_t v12 = c[base_c + 6] * tpow::Q_MUL + b1.y;
            const uint32_t v13 = c[base_c + 7] * tpow::Q_MUL + b1.x;
            a1[kc][2 * q + 0] = pack_top(v00, v01, v02, v03);
            a1[kc][2 * q + 1] = pack_top(v10, v11, v12, v13);
        }
    }

    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a1[kc][0], a1[kc][1], a1[kc][2], a1[kc][3],
            bhigh | uint64_t(bsm16 + 256u + kc * 2u),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    cute::warpgroup_wait<1>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    #pragma unroll
    for (int i = 64; i < 128; ++i)
        asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset) : "memory");

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    const unsigned slab = stage + warp * 2048u;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32u + lane) * 16u), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127u) < 32u && elected) {
        uint64_t p_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(p_policy));
        uint32_t* dst = part + size_t(unsigned(row) / 16u + unsigned(wg) * 4u) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(stage + unsigned(wg) * 8192u), "l"(p_policy) : "memory");
    }
    #pragma unroll
    for (int i = 0; i < 64; ++i)
        asm volatile("mov.b32 %0, %1;" : "=r"(next[i]) : "n"(kOffset));
    if ((tid & 127u) < 32u && elected) {
        asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
    }
    __syncwarp();
}

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    static_assert((M == 2 && (N == 8 || N == 4)) || (M == 1 && N == 2));
    const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    const unsigned steps = Full ? kTilesPerBlock : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr int consumers = M + N - 1;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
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
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32u && elected && it < steps) {
            const auto tile = tile_at<Full, M, N>(bid, it, steps);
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
            const unsigned r = blockIdx.x % M, c = (blockIdx.x / M) % N;
            if (tx.x) {
                uint64_t activation;
                if constexpr (TPOW_X_HINT) {
                    if (tile.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                    else
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                } else {
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(activation));
                }
                const int8_t* input = x + size_t(act_offset_tile(tx.panel, tile.row));
                constexpr unsigned rowMask = ((1u << (M * N)) - 1u) / ((1u << M) - 1u);
                constexpr unsigned perPanel = N / 2;
                constexpr unsigned bytes = kXBytes / perPanel;
                const unsigned half = c / perPanel, offset = (c % perPanel) * bytes;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + half * kPanelBytes + offset),
                                "l"(input + size_t(half) * kActStride + offset), "r"(bar),
                                "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
            }
            if (tx.w) {
                uint64_t policy;
                asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2; ++p) {
                        const int8_t* src = w + ((tx.panel + p) * 4096u + col) * 128u;
                        unsigned b = dst + p * kPanelBytes + kXBytes;
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                    }
                } else {
                    const int8_t* src = w + ((tx.panel + r) * 4096u + col) * 128u;
                    const unsigned b = dst + r * kPanelBytes + kXBytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar),
                                    "h"(uint16_t(3u << (2 * c))), "l"(policy) : "memory");
                }
            }
        }
    };
    issue(0, 0);

    uint32_t next[128];
    if constexpr (!HEAD || TPOW_HEAD_WGMMA) {
        #pragma unroll
        for (auto& v : next) v = kOffset;
    }
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = tile_at<Full, M, N>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (!HEAD || TPOW_HEAD_WGMMA) ? next[i] : kOffset;
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma(xhigh | uint64_t(ax + slab + (j / 2) * 256 + (j % 2) * 2),
                        high  | uint64_t(bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)),
                        c, true, std::make_index_sequence<128>{});
                }
                cute::warpgroup_commit_batch();
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<2>();
                release_stage<M, N>(release, 0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(col / 256) * 8192;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                asm volatile("cp.async.commit_group;" ::: "memory");
            }
#endif
            if ((!HEAD || TPOW_HEAD_WGMMA) && t == 15) {
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage<M, N>(release, s);
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p + size_t(col / 32) * 128) + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg_opt(c, row, col, tile_bias, part, base + kStageBytes,
                                 base + kHeadBarOffset, iter & 1, wg, elected, first_bias, next);
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if (!TPOW_HEAD_RED) release_stage<M, N>(release, 1);
        } else {
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next);
        }
    }
    if constexpr (HEAD) {
        if (elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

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

// Zero-CALL upper-triangular native BMMA.168256.AND.POPC Raw8 distance kernel across 16 x 1024-channel quarters.
__global__ void __launch_bounds__(128, 5)
bmma_dist1024_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    __shared__ int s_popA[64];
    __shared__ int s_popB[64];

    const int tri = int(blockIdx.x); // 0..135 -> 0 <= bx <= by < 16
    int by = 0;
    if ((((by | 8) * ((by | 8) + 1)) >> 1) <= tri) by |= 8;
    if ((((by | 4) * ((by | 4) + 1)) >> 1) <= tri) by |= 4;
    if ((((by | 2) * ((by | 2) + 1)) >> 1) <= tri) by |= 2;
    if ((((by | 1) * ((by | 1) + 1)) >> 1) <= tri) by |= 1;
    const int bx = tri - ((by * (by + 1)) >> 1);

    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = int(blockIdx.y);
    const int g0 = grp * 1024;
    const int row0 = by * 64, col0 = bx * 64;
    int acc[2][4][4] = {};
    int my_pop = 0;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 128;
            const int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(g0 + row0 + r) * 256u + p * 8 + c];
            reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(g0 + col0 + r) * 256u + p * 8 + c];
        }
        __syncthreads();

        if (tid < 64) {
            #pragma unroll
            for (int w = 0; w < 32; ++w) my_pop += __popc(sA[tid][w]);
        } else {
            #pragma unroll
            for (int w = 0; w < 32; ++w) my_pop += __popc(sB[tid - 64][w]);
        }

        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br][kw];
                b1[nj] = sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw];
                const uint32_t a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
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
        __syncthreads();
    }

    if (tid < 64) s_popA[tid] = my_pop;
    else          s_popB[tid - 64] = my_pop;
    __syncthreads();

    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * 1024u * 1024u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int ar = wy * 32 + mi * 16 + g;
            const int bc = wx * 32 + nj * 8 + t * 2;
            const int r0 = row0 + ar;
            const int c0 = col0 + bc;
            const int pA0 = s_popA[ar], pA1 = s_popA[ar + 8];
            const int pB0 = s_popB[bc], pB1 = s_popB[bc + 1];
            const uint8_t v0 = q8(pA0 + pB0 - 2 * acc[mi][nj][0]);
            const uint8_t v1 = q8(pA0 + pB1 - 2 * acc[mi][nj][1]);
            const uint8_t v2 = q8(pA1 + pB0 - 2 * acc[mi][nj][2]);
            const uint8_t v3 = q8(pA1 + pB1 - 2 * acc[mi][nj][3]);
            if (r0 >= c0)         { dst[size_t(r0) * 1024u + c0]         = v0; dst[size_t(c0) * 1024u + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * 1024u + c0 + 1]     = v1; dst[size_t(c0 + 1) * 1024u + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * 1024u + c0]     = v2; dst[size_t(c0) * 1024u + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * 1024u + c0 + 1] = v3; dst[size_t(c0 + 1) * 1024u + r0 + 8] = v3; }
        }
    }
}

// Asymmetric 7:6 hot-pair 4-cycle + stride-8 dihedral D4 orientation ordering across 16 x 1024-channel quarters:
// 1. Elects 4-row quads minimizing Hopper's 4-cycle Raw8 switching cost, weighting intra-pair edges (0-1, 2-3) 7:6.
// 2. Evaluates all 8 pair-preserving orientations in parallel across lanes 0..7 against quad[q - 2] (stride-8 B wire).
__global__ void __launch_bounds__(64)
cycle4_1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    __shared__ uint16_t s_prev[2][4];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint16_t base_ch = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0;
    int step = 0;

    auto reduce_pick = [&](uint32_t cand) -> int {
        cand = __reduce_min_sync(0xffffffffu, cand);
        const int slot = step & 1;
        if (lane == 0) s_best[slot][warp] = cand;
        __syncthreads();
        const int pick = int(min(s_best[slot][0], s_best[slot][1]) & 1023u);
        if ((pick >> 4) == tid) used |= uint16_t(1u << (pick & 15));
        ++step;
        return pick;
    };

    for (int q = 0; q < 256; ++q) {
        uint32_t best0 = 0xffffffffu;
        if (used != 0xffffu) {
            const int first_free = __ffs((~uint32_t(used)) & 0xffffu) - 1;
            best0 = uint32_t(tid * 16 + first_free);
        }
        const int c0 = reduce_pick(best0);

        const uint4 r0 = reinterpret_cast<const uint4*>(dgrp + size_t(c0) * 1024u)[tid];
        const uint32_t w0[4] = {r0.x, r0.y, r0.z, r0.w};

        uint32_t best1 = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d0 = (w0[w] >> (b * 8)) & 255u;
                        best1 = min(best1, (d0 << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        const int c1 = reduce_pick(best1);

        const uint4 r1 = reinterpret_cast<const uint4*>(dgrp + size_t(c1) * 1024u)[tid];
        const uint32_t w1[4] = {r1.x, r1.y, r1.z, r1.w};
        uint32_t best2 = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d1 = (w1[w] >> (b * 8)) & 255u;
                        best2 = min(best2, (d1 << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        const int c2 = reduce_pick(best2);

        const uint4 r2 = reinterpret_cast<const uint4*>(dgrp + size_t(c2) * 1024u)[tid];
        const uint32_t w2[4] = {r2.x, r2.y, r2.z, r2.w};
        uint32_t best3 = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d2 = (w2[w] >> (b * 8)) & 255u;
                        const uint32_t d0 = (w0[w] >> (b * 8)) & 255u;
                        best3 = min(best3, ((6u * d2 + 6u * d0) << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        const int c3 = reduce_pick(best3);

        if (warp == 0) {
            uint32_t cand_o = 0xffffffffu;
            int q0 = c0, q1 = c1, q2 = c2, q3 = c3;
            if (lane < 8) {
                const int d01 = dgrp[size_t(c0) * 1024u + c1];
                const int d02 = dgrp[size_t(c0) * 1024u + c2];
                const int d03 = dgrp[size_t(c0) * 1024u + c3];
                const int d12 = dgrp[size_t(c1) * 1024u + c2];
                const int d13 = dgrp[size_t(c1) * 1024u + c3];
                const int d23 = dgrp[size_t(c2) * 1024u + c3];
                const int costM0 = 7 * (d01 + d23) + 6 * (d12 + d03); // hot: (0,1)+(2,3)
                const int costM1 = 7 * (d02 + d13) + 6 * (d12 + d03); // hot: (0,2)+(1,3)
                const int costM2 = 7 * (d03 + d12) + 6 * (d13 + d02); // hot: (0,3)+(1,2)
                int a = c0, b = c1, c = c2, d = c3;
                if (costM1 < costM0 && costM1 <= costM2)     { a = c0; b = c2; c = c1; d = c3; }
                else if (costM2 < costM0 && costM2 < costM1) { a = c0; b = c3; c = c1; d = c2; }

                int p0a = (lane & 4) ? c : a, p0b = (lane & 4) ? d : b;
                int p1a = (lane & 4) ? a : c, p1b = (lane & 4) ? b : d;
                q0 = (lane & 1) ? p0b : p0a;
                q1 = (lane & 1) ? p0a : p0b;
                q2 = (lane & 2) ? p1b : p1a;
                q3 = (lane & 2) ? p1a : p1b;

                int score = 7 * (int(dgrp[size_t(q0) * 1024u + q1]) + int(dgrp[size_t(q2) * 1024u + q3]))
                          + 6 * (int(dgrp[size_t(q1) * 1024u + q2]) + int(dgrp[size_t(q3) * 1024u + q0]));
                if (q >= 2) {
                    const uint16_t pr0 = s_prev[q & 1][0], pr1 = s_prev[q & 1][1];
                    const uint16_t pr2 = s_prev[q & 1][2], pr3 = s_prev[q & 1][3];
                    score += 6 * (int(dgrp[size_t(pr0) * 1024u + q0]) + int(dgrp[size_t(pr1) * 1024u + q1]) +
                                  int(dgrp[size_t(pr2) * 1024u + q2]) + int(dgrp[size_t(pr3) * 1024u + q3]));
                }
                cand_o = (uint32_t(score) << 4) | uint32_t(lane);
            }
            const uint32_t win = __reduce_min_sync(0xffffffffu, cand_o) & 7u;
            if (uint32_t(lane) == win) {
                s_prev[q & 1][0] = uint16_t(q0);
                s_prev[q & 1][1] = uint16_t(q1);
                s_prev[q & 1][2] = uint16_t(q2);
                s_prev[q & 1][3] = uint16_t(q3);
                *reinterpret_cast<uint64_t*>(perm + g0 + 4 * q) =
                    uint64_t(base_ch + q0) | (uint64_t(base_ch + q1) << 16) |
                    (uint64_t(base_ch + q2) << 32) | (uint64_t(base_ch + q3) << 48);
            }
        }
    }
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
    const uint16_t* P_in  = (layer == 0) ? nullptr : (perm_all + size_t(layer - 1) * 4096u);
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) dst_b[t ^ 1] = raw_b[src_row];
    __syncthreads();

    const int panel = tid >> 3;        // 0..31
    const int vec = tid & 7;           // 0..7 (16 bytes each)
    const int half64 = vec >> 2;
    const int lane4 = vec & 3;
    const int base_k = (panel << 7) | (half64 << 6) | (lane4 << 1);

    uint32_t out_words[4];
    if (P_in == nullptr) {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)];
            const uint32_t b1 = s_row[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)];
            const uint32_t b2 = s_row[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)];
            const uint32_t b3 = s_row[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    } else {
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const int u0 = w * 4;
            const uint32_t b0 = s_row[P_in[base_k | (((u0 + 0) >> 1) << 3) | ((u0 + 0) & 1)]];
            const uint32_t b1 = s_row[P_in[base_k | (((u0 + 1) >> 1) << 3) | ((u0 + 1) & 1)]];
            const uint32_t b2 = s_row[P_in[base_k | (((u0 + 2) >> 1) << 3) | ((u0 + 2) & 1)]];
            const uint32_t b3 = s_row[P_in[base_k | (((u0 + 3) >> 1) << 3) | ((u0 + 3) & 1)]];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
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
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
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
    int bias_mode = 0; // 0: weight, 1: b0 * Q_MUL, 2: (b1..4 - kOffset) * Q_MUL, 3: (b5 - 16*kHeadOffset) * Q_MUL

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
        bias_mode = 3;
    }

    uint32_t w[8];
    tpow::prg_block_mid(mid, ctr, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (bias_mode != 0) {
        const uint32_t sub = (bias_mode == 2) ? kOffset : ((bias_mode == 3) ? (16u * kHeadOffset) : 0u);
        #pragma unroll
        for (auto& v : w) {
            v = (v - sub) * tpow::Q_MUL;
        }
    }
    reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// In-graph 512T/128U head digest + 384-idle-thread .cs S.part zeroing kernel:
// Phase 1 reads S.part via ld.global.cs.v4.u32 into SMEM; after __syncthreads(), warps 0..3 compute
// L1I-resident SHA-256 digests while warps 4..15 (384 idle threads) zero S.part[0..dirty_units-1] in place.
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

    uint4* __restrict__ p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += uint32_t(kDigestThreads)) {
        uint4 v;
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p4 + i));
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]);
        y[off0] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bpair.x, v.y * tpow::Q_MUL + bpair.y, 0x0073));
        y[off1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bpair.x, v.w * tpow::Q_MUL + bpair.y, 0x0073));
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
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};" :: "l"(p4 + i), "r"(z) : "memory");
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
    uint16_t* perm = nullptr;           // 4 x 4096 uint16_t (P1..P4)
    uint32_t* part = nullptr;           // [kBatchUnits][512] reduced L5 int32 partials (207.6 MiB, in-graph zeroed)
    uint2* w5p = nullptr;               // packed W5 slices (128 KiB)
    int8_t* page = nullptr;             // 9-page contiguous activation ring (kPages * kRows * 4096 = 6.96 GiB)
    uint8_t* hdig[kSlots] = {};
    cudaEvent_t done[kSlots] = {};
} S;

int make_model(const SeedWords& sw, cudaStream_t st) {
    // Alias temporary canonical W1..W4 (64 MiB), folded b1..b4 (64 KiB), and 16x1024^2 dist (16 MiB)
    // inside S.page (~80.06 MiB total scratch << 6.96 GiB, strictly before embed executes on S.stream).
    uint8_t* base     = reinterpret_cast<uint8_t*>(S.page);
    uint8_t* raw_w_14 = base;                                // 64 MiB
    uint8_t* raw_b_14 = raw_w_14 + 67108864u;                // 64 KiB
    uint8_t* dist_u8  = raw_b_14 + 65536u;                   // 16 MiB

    AllModelPrgArgs args{};
    for (unsigned l = 0; l < 6; ++l) {
        args.mw[l] = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        args.mb[l] = tpow::make_prg_midstate(sw, tpow::stream_b(l));
    }
    args.w0       = reinterpret_cast<uint8_t*>(S.layers[0].w);
    args.b0       = reinterpret_cast<uint8_t*>(S.layers[0].b);
    args.raw_w_14 = raw_w_14;
    args.raw_b_14 = raw_b_14;
    args.w5       = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b5       = reinterpret_cast<uint8_t*>(S.layers[5].b);

    prg_fill_all_model_kernel<<<(2112004u + 255u) / 256u, 256, 0, st>>>(args);
    CK(cudaGetLastError());

    bmma_dist1024_u8<<<dim3(136, 16), 128, 0, st>>>(reinterpret_cast<const int8_t*>(raw_w_14), dist_u8);
    CK(cudaGetLastError());
    cycle4_1024_u8<<<16, 64, 0, st>>>(dist_u8, S.perm);
    CK(cudaGetLastError());

    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        reinterpret_cast<const int8_t*>(raw_w_14),
        reinterpret_cast<const uint32_t*>(raw_b_14),
        S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());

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

constexpr unsigned dirty_units_for(unsigned valid) {
    const unsigned full_g = valid / kGridUnits;
    const unsigned rem = valid % kGridUnits;
    return full_g * kGridUnits + ((rem + 791u) / 792u) * 792u;
}
static_assert(kGridUnits % 792u == 0u);

// Executes a full or partial bundle (1 <= valid <= kBatchUnits) on S.stream:
// 1. Single multi-page embed launch writing pages 0..P-1 into S.page[0..P-1].
// 2. Layer-batched j = 0..3 sweeping g = 0..P-1 over the (P + 1)-page in-place activation ring.
// 3. In-stream head_digest_graph_kernel computing digests to S.hdig[slot] and zeroing S.part[0..dirty-1].
int emit_bundle_ops(int slot, unsigned valid, bool full_graph = false) {
    const int P = int((valid + kGridUnits - 1u) / kGridUnits);
    const unsigned last_units = valid - unsigned(P - 1) * kGridUnits;
    const unsigned last_steps = 8u * ((last_units + 791u) / 792u);
    const int total_embed_rows = (P - 1) * int(kRows) + int(last_steps * 1584u);

#if TPOW_EMBED_V4
    if (S.embed_op[slot].run(S.stream, 0, total_embed_rows) != 0) return -1;
#else
    embed<<<unsigned(total_embed_rows) / 64u * 16u, 128, 0, S.stream>>>(
        S.x0[slot], S.layers[0].w, S.layers[0].b, S.page);
    CK(cudaGetLastError());
#endif

    const int ring = P + 1;
    auto page_ptr = [&](int idx) -> int8_t* {
        return S.page + size_t(idx) * kRows * 4096ull;
    };

    for (int j = 0; j < 4; ++j) {
        const bool head = (j == 3);
        for (int g = 0; g < P; ++g) {
            const int in_slot  = (g + 4 * ring - j) % ring;
            const int out_slot = (g + 4 * ring - (j + 1)) % ring;
            const int8_t* x_ptr = page_ptr(in_slot);
            int8_t* y_ptr = head ? nullptr : page_ptr(out_slot);
            uint32_t* part_ptr = S.part + size_t(g) * kGridUnits * 512ull;
            const unsigned g_units = (g + 1 < P) ? kGridUnits : last_units;
            const unsigned g_steps = 8u * ((g_units + 791u) / 792u);
            if (g_steps == kTilesPerBlock) {
                if (launch_hidden_subgrid<true>(j, head, x_ptr, y_ptr, part_ptr, kTilesPerBlock) != 0) return -1;
            } else {
                if (launch_hidden_subgrid<false>(j, head, x_ptr, y_ptr, part_ptr, g_steps) != 0) return -1;
            }
        }
    }

    const unsigned dig_blocks = full_graph
        ? unsigned(kDigestBlocks)
        : (dirty_units_for(valid) + unsigned(kDigestUnits) - 1u) / unsigned(kDigestUnits);
    head_digest_graph_kernel<<<dig_blocks, kDigestThreads, kDigestSmem, S.stream>>>(
        &S.d_in[slot]->digest, S.part, S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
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

int prepare_batch(const SeedWords& sw, const DigestMidstate& dmid,
                  uint64_t first, unsigned valid, int ring_slot, int slot, cudaStream_t st) {
    BatchInput& hin = S.h_in[ring_slot & 3];
#if TPOW_EMBED_V4
    hin.embed = {tpow::make_prg_midstate(sw, tpow::STREAM_X), first * 32ull, valid * 32u};
#else
    uint64_t blocks = (uint64_t(valid) * 1024ull + 31ull) / 32ull;
    unsigned grid = unsigned((blocks + 255ull) / 256ull);
    prg_fill_kernel<<<grid, 256, 0, st>>>(
        tpow::make_prg_midstate(sw, tpow::STREAM_X),
        first * 32ull, uint64_t(valid) * 1024ull, reinterpret_cast<uint8_t*>(S.x0[slot]));
    CK(cudaGetLastError());
#endif
    hin.digest = {dmid, first, valid, dirty_units_for(valid)};
    CK(cudaMemcpyAsync(S.d_in[slot], &hin, sizeof(BatchInput), cudaMemcpyHostToDevice, st));
    CK(cudaEventRecord(S.prepared[slot], st));
    return 0;
}

int launch_bundle(int slot, unsigned valid) {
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
    CK(cudaStreamCreateWithPriority(&S.h2d, cudaStreamNonBlocking, least_prio));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.perm, size_t(4) * 4096 * sizeof(uint16_t)));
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

    // Probe non-portable 16-CTA Cluster<2,8,1> support; fall back cleanly to portable 8-CTA Cluster<2,4,1>.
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

    constexpr unsigned kWarmUnits = 792;
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    if (prepare_batch(sw, dmid, 0, kWarmUnits, 0, 0, S.stream)) return -1;
    if (emit_bundle_ops(0, kWarmUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        CK(cudaMemsetAsync(S.part, 0, size_t(kWarmUnits) * 2048u, S.stream));
        if (prepare_batch(sw, dmid, 0, kWarmUnits, 0, 0, S.stream) ||
            emit_bundle_ops(0, kWarmUnits, false)) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }

#if TPOW_GRID_GRAPHS
    try_capture_bundle_graphs();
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
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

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

    if (make_model(sw, S.stream)) return -1;
    if (assist && !vnni_host && prepare_host_amx(sw)) return -1;

    struct PendingBatch { uint64_t first; unsigned valid; };
    PendingBatch pending[kSlots]{};
    int n_pend = 0;
    uint64_t cur = 0, gpu_limit = n_units, b = 0;
    unsigned suffix = 0;

    auto pick_valid = [&](uint64_t rem) -> unsigned {
        if (!host.running) {
            return rem < kBatchUnits ? unsigned(rem) : kBatchUnits;
        }
        const unsigned reserve = vnni_host ? unsigned(amx::vnni_max_units) : unsigned(amx::max_units);
        if (rem >= uint64_t(kBatchUnits) + reserve) return kBatchUnits;
        if (rem > uint64_t(kGridUnits) + reserve) {
            const uint64_t safe_grids = (rem - reserve) / kGridUnits;
            if (safe_grids >= 1) {
                const uint64_t safe_u = safe_grids * kGridUnits;
                return safe_u < kBatchUnits ? unsigned(safe_u) : kBatchUnits;
            }
        }
        return 0u;
    };

    while (cur < gpu_limit || n_pend > 0) {
        if (n_pend == kSlots || (cur >= gpu_limit && n_pend > 0)) {
            const int rslot = int((b - unsigned(n_pend)) & 1u);
            CK(cudaEventSynchronize(S.done[rslot]));
            const PendingBatch done_b = pending[rslot];
            --n_pend;
            if (host.running) {
                const uint64_t confirmed = (done_b.first - first_unit) + done_b.valid;
                amx::observe(n_units, confirmed, 50688u, kGridUnits);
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
            if (prepare_batch(sw, dmid, first, valid, int(b & 3u), slot, S.h2d)) return -1;
            CK(cudaStreamWaitEvent(S.stream, S.prepared[slot], 0));
            if (launch_bundle(slot, valid)) return -1;
            CK(cudaEventRecord(S.done[slot], S.stream));

            if (assist && !vnni_host && b == 0) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }

            pending[slot] = {first, valid};
            ++n_pend;
            cur += valid;
            ++b;
        }
    }

    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
