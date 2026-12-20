// TPoW-v1 Hopper sm_90a + Zen 4 AVX-512 VNNI / AMX solver:
// - 4-strip intra-TPC stationary-W topology: 112 Cluster<2,8,1> Main + 8 Cluster<2,4,1> Mid +
//   12 Cluster<1,2,1> Side (kTilesPerBlock = 128, kBundle = 8, kRows = 202,752, 24.75 MiB/subgrid S.part).
// - Zero-idle K=8 layer-batched execution over a 9-page activation ring with single-launch multi-page embed,
//   reverse W4..W1 weight repack, paced per-store L1::no_allocate.L2::evict_first Y stores, and L2::evict_first UBLKRED.
// - Zero-conflict R%2 register-file bank swap (0/128 IMAD conflicts), dual-pipe MOV+LOP3 kOffset = 0x00140000u refill,
//   lockstep K32 SMEM B-broadcast coalescing across all 3 consumer warpgroups,
//   and 1x8 RS-WGMMA head with hybrid WG1/WG2 deferred UBLKRED drain behind iter+1 t=0 IGMMA.
// - In-graph 512T/128U head_digest_graph_kernel with L1::no_allocate.L2::evict_first read + 384-idle-thread S.part zeroing.
// - 2-stage cp.async.cg BMMA.168256.XOR.POPC distances + hot-pair-guarded 128T quad_fast_u8 + stride-8 D4 quad chaining.
// - Pure-CPU 2-worker zero-spill 16-way AVX-512 VNNI packer + B-streamed 6x64 VNNI suffix with pre-final safe split.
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
#ifndef TPOW_PARC4_4096
#define TPOW_PARC4_4096 1
#endif
#ifndef TPOW_W0_PERM
#define TPOW_W0_PERM (TPOW_PARC4_4096 != 0)
#endif
#ifndef TPOW_EMB_U8S8
#define TPOW_EMB_U8S8 ((TPOW_EMBED_V4 != 0) && (TPOW_PARC4_4096 != 0) && (TPOW_W0_PERM != 0))
#endif
#if TPOW_EMBED_V4 && !(TPOW_PARC4_4096 && TPOW_W0_PERM)
#undef TPOW_EMB_U8S8
#define TPOW_EMB_U8S8 0
#endif
#if TPOW_EMBED_V4
#include "embed_panel_v4.cuh"
static_assert(tpow_embed_v4::kUseU8S8 == (TPOW_EMB_U8S8 != 0));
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
#ifndef TPOW_K32_STAGGER
#define TPOW_K32_STAGGER 0
#endif
#ifndef TPOW_HEAD_UBLK_DEFER
#define TPOW_HEAD_UBLK_DEFER 1
#endif
#ifndef TPOW_KOFF_DUAL
#define TPOW_KOFF_DUAL 1
#endif
#ifndef TPOW_WGMMA_BATCH8
#define TPOW_WGMMA_BATCH8 2
#endif
#ifndef TPOW_ASYM_REL
#define TPOW_ASYM_REL 1
#endif
#ifndef TPOW_ALT_W
#define TPOW_ALT_W 0
#endif
#ifndef TPOW_MID16
#define TPOW_MID16 0
#endif
#ifndef TPOW_GPR_KOFF
#define TPOW_GPR_KOFF 1
#endif
#ifndef TPOW_MM_OVERLAP
#define TPOW_MM_OVERLAP ((TPOW_EMBED_V4 != 0) && (TPOW_PARC4_4096 != 0) && (TPOW_W0_PERM != 0))
#endif
#ifndef TPOW_FINE_TAIL
#define TPOW_FINE_TAIL 1
#endif
#ifndef TPOW_LATE_JOIN
#define TPOW_LATE_JOIN 1
#endif
#ifndef TPOW_UGPU_LOCAL
#define TPOW_UGPU_LOCAL (TPOW_MAIN_4X4 != 0 && TPOW_SIDE_TOPO == 2)
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif
#if TPOW_PARC4_4096
#include "parc4_perm.cuh"
#endif
#if TPOW_UGPU_LOCAL
#include "ugpu_locality.cuh"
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

// Full 24-bit alternating carry-firewall hidden accumulator offset (0x00555555 = 5,592,405):
// arrests both positive carries (01+1->10) and negative borrows (01-1->00) within 2 bits across bits [23:0]
// and sits >16 sigma above zero (eliminating the 19-bit borrow cascade of 0x00140000 on negative K32 steps).
constexpr uint32_t kOffset = 0x00555555u;
static_assert((1u << 26) + kOffset < (1u << 31));

template<bool MemBarrier = false, bool UseGpr = false>
__device__ __forceinline__ void set_koff_pair(uint32_t& a, uint32_t& b, uint32_t rkoff = kOffset) {
    if constexpr (UseGpr) {
        if constexpr (MemBarrier) {
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff) : "memory");
            asm volatile("mov.b32 %0, %1;" : "=r"(b) : "r"(rkoff) : "memory");
        } else {
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff));
            asm volatile("mov.b32 %0, %1;" : "=r"(b) : "r"(rkoff));
        }
        return;
    }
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

template<bool Preload = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y,
                                         const uint4* prefetched = nullptr, uint32_t* next = nullptr,
                                         uint32_t rkoff = kOffset) {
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
        if constexpr (Preload) {
            // repack_hidden_sw128_4_kernel packs consecutive j=(2*q, 2*q+1) bias pairs into 16B-aligned uint4s
            // with R%2 parity swap ((t & ~15) | ((t & 6) << 1) | ((t & 8) >> 2) | ((t & 1) ^ 1)), collapsing
            // 32 x LDS.64 into 16 x LDS.128 per tile while keeping 0/128 IMAD register-file bank conflicts.
            #pragma unroll
            for (int q = 0; q < 4; ++q) {
                const uint4 b4 = (g == 0 && q < 2)
                    ? prefetched[q]
                    : *reinterpret_cast<const uint4*>(bias + g * 64 + q * 16 + lane * 4);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const int a0 = g * 32 + q * 8 + i * 2;
                    v[i][q * 4 + 0] = c[a0 + 0] * tpow::Q_MUL + b4.y;
                    v[i][q * 4 + 1] = c[a0 + 1] * tpow::Q_MUL + b4.x;
                    set_koff_pair<false, (TPOW_GPR_KOFF != 0)>(next[a0], next[a0 + 1], rkoff);
                    v[i][q * 4 + 2] = c[a0 + 4] * tpow::Q_MUL + b4.w;
                    v[i][q * 4 + 3] = c[a0 + 5] * tpow::Q_MUL + b4.z;
                    set_koff_pair<false, (TPOW_GPR_KOFF != 0)>(next[a0 + 4], next[a0 + 5], rkoff);
                }
            }
        } else {
            #pragma unroll
            for (int j = 0; j < 8; ++j) {
                const uint2 b = *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
                #pragma unroll
                for (int i = 0; i < 2; ++i) {
                    const int a = g * 32 + j * 4 + i * 2;
                    v[i][j * 2]     = c[a]     * tpow::Q_MUL + b.x;
                    v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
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

__device__ __forceinline__ void release_stage_pred(unsigned empty, unsigned slot, bool do_arrive) {
    if ((threadIdx.x & 127u) >= 32u) return;
    const unsigned gate = 6u + slot;
    if (threadIdx.x >= 128u) {
        asm volatile("bar.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("bar.sync %0, 96;" :: "r"(gate) : "memory");
    if (do_arrive) {
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8u : map_peer(empty + slot * 8u, threadIdx.x & 31u);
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
    for (auto& v : h) v = 0;
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int p = 0; p < 2; ++p) {
            const uint4 b4 = *reinterpret_cast<const uint4*>(bias + kc * 32 + p * 16 + t * 4);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int a0 = kc * 16 + p * 8 + i * 2;
                v[i][p * 4 + 0] = c[a0 + 0] * tpow::Q_MUL + b4.y;
                v[i][p * 4 + 1] = c[a0 + 1] * tpow::Q_MUL + b4.x;
                v[i][p * 4 + 2] = c[a0 + 4] * tpow::Q_MUL + b4.w;
                v[i][p * 4 + 3] = c[a0 + 5] * tpow::Q_MUL + b4.z;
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
    const unsigned slab = __shfl_sync(0xffffffffu, stage + unsigned(warp) * 2048u, 0);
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

// Cool 0-REDG 2-batch overlapped 1x8 RS-WGMMA head epilogue with hybrid WG1/WG2 deferred UBLKRED drain:
// - Splits kc=0..7 into two 4-step RS-WGMMA batches (a0[4][4] & a1[4][4]), overlapping kc=4..7 quantization
//   with Batch 0 RS-WGMMA and hiding 64 next[64..127]=kOffset refills behind Batch 1 RS-WGMMA after wait<1>(),
// - ScaleOut::Zero on kc == 0, early 8 KiB L2::evict_first UBLKRED with remaining next[0..63]=kOffset hidden
//   underneath, and deferred WG1/WG2 wait_group.read 0 + gate-7 arrive behind iter+1 t=0 IGMMA.
__device__ __forceinline__ void head_epilogue_wg_opt(
    uint32_t* c, unsigned tile_row, const uint32_t* bias,
    uint32_t* __restrict__ part, unsigned stage,
    unsigned hbar, int parity, int wg,
    const uint4* prefetched, uint32_t* next, unsigned elected,
    uint32_t rkoff = kOffset) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    [[maybe_unused]] const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    [[maybe_unused]] const uint32_t bsm_lo = __shfl_sync(0xffffffffu, (bsm >> 4) + (1u << 16), 0);
    [[maybe_unused]] constexpr uint64_t bsm_hi = (1ull << 62) | (64ull << 32);

    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int p = 0; p < 2; ++p) {
            const uint4 b4 = (kc == 0)
                ? prefetched[p]
                : *reinterpret_cast<const uint4*>(bias + kc * 32 + p * 16 + t * 4);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int idx = kc * 16 + p * 8 + i * 2;
                v[i][p * 4 + 0] = c[idx + 0] * tpow::Q_MUL + b4.y;
                v[i][p * 4 + 1] = c[idx + 1] * tpow::Q_MUL + b4.x;
                v[i][p * 4 + 2] = c[idx + 4] * tpow::Q_MUL + b4.w;
                v[i][p * 4 + 3] = c[idx + 5] * tpow::Q_MUL + b4.z;
            }
        }
        a0[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a0[kc][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a0[kc][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a0[kc][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    uint32_t h[16];
    #pragma unroll
    for (auto& x : h) x = 0;

    if (wg != 2) wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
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
            bsm_hi | uint64_t(bsm_lo + unsigned(kc * 2)),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 4; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int p = 0; p < 2; ++p) {
            const uint4 b4 = *reinterpret_cast<const uint4*>(bias + kc * 32 + p * 16 + t * 4);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int idx = kc * 16 + p * 8 + i * 2;
                v[i][p * 4 + 0] = c[idx + 0] * tpow::Q_MUL + b4.y;
                v[i][p * 4 + 1] = c[idx + 1] * tpow::Q_MUL + b4.x;
                v[i][p * 4 + 2] = c[idx + 4] * tpow::Q_MUL + b4.w;
                v[i][p * 4 + 3] = c[idx + 5] * tpow::Q_MUL + b4.z;
            }
        }
        a1[kc - 4][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        a1[kc - 4][1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        a1[kc - 4][2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        a1[kc - 4][3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    }

    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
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
            bsm_hi | uint64_t(bsm_lo + 256u + unsigned(kc * 2)),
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

    // Refill next[64..127] = kOffset behind Batch 1 RS-WGMMA execution (zero URF read-port collisions).
    asm volatile("" ::: "memory");
    #pragma unroll
    for (int i = 64; i < 128; i += 2) {
        set_koff_pair<false, (TPOW_GPR_KOFF != 0)>(next[i], next[i + 1], rkoff);
    }

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    const unsigned slab = __shfl_sync(0xffffffffu, stage + unsigned(warp) * 2048u, 0);
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if ((tid & 127) < 32 && elected) {
        uint32_t* dst = part + (size_t(tile_row) * 12u + unsigned(warp)) * 512u;
        uint64_t part_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(part_policy) : "memory");
    }

    // Refill remaining next[0..63] = kOffset via hoisted GPR rkoff while UBLKRED drains slab.
    asm volatile("" ::: "memory");
    #pragma unroll
    for (int i = 0; i < 64; i += 2) {
        set_koff_pair<false, (TPOW_GPR_KOFF != 0)>(next[i], next[i + 1], rkoff);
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

// Identity-initialized Main<4,4> physical->logical cluster map (ULDC constant read, 0 extra GPRs).
__constant__ uint32_t c_ugpu_main_lcid[8] = {0u, 1u, 2u, 3u, 4u, 5u, 6u, 7u};

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false, bool PortableMain = false, bool TailOnly = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    static_assert((M == 4 && (N == 4 || N == 2)) || (M == 2 && (N == 8 || N == 4)) || (M == 1 && N == 2));
    const unsigned bid_const = (TPOW_UGPU_LOCAL && M == 4 && N == 4)
        ? ((c_ugpu_main_lcid[blockIdx.x >> 4] << 4) | (blockIdx.x & 15u))
        : ((!PortableMain && M == kMidM && N == kMidN)
               ? (kMainBlocks + (blockIdx.x & (TPOW_MAIN_4X4 ? 15u : 7u)))
               : blockIdx.x);
    const unsigned steps = Full ? kTilesPerBlock : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr bool kAltW   = (TPOW_ALT_W != 0) && Full && (M == 4);
    constexpr bool kAsymM4 = !kAltW && (TPOW_ASYM_REL != 0) && (M == 4);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const int consumers = kAltW
                ? ((((blockIdx.x >> 1) & 1u) == unsigned(s)) ? (M + N - 1) : (N + 1))
                : ((kAsymM4 && (blockIdx.x & 2u) != 0u) ? N : (M + N - 1));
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
    const unsigned x_dst_off_c = x_half_c * kPanelBytes + x_off_c;
    const size_t   x_src_off_c = size_t(x_half_c) * kActStride + x_off_c;
    const unsigned w_dst_off_c = (r_c & 1u) * kPanelBytes + kXBytes;
    const uint16_t x_mcast_c = static_cast<uint16_t>(__shfl_sync(0xffffffffu, uint32_t(kRowMask) << r_c, 0));
    const uint16_t w_mcast_c = static_cast<uint16_t>(__shfl_sync(0xffffffffu, ((1u << M) - 1u) << (M * c_c), 0));
    const unsigned x_dst0_c  = __shfl_sync(0xffffffffu, base + x_dst_off_c, 0);
    const unsigned w_dst0_c  = __shfl_sync(0xffffffffu, base + w_dst_off_c, 0);
    const int lane_rel = int(tid & 127u), rank_rel = int(blockIdx.x % unsigned(M * N));
    const bool rel_s0 = (lane_rel < M * N) && (kAltW
        ? (lane_rel % M == rank_rel % M || (lane_rel / M == rank_rel / M && (((lane_rel >> 1) & 1) == 0 || lane_rel == (rank_rel ^ 1))))
        : (lane_rel % M == rank_rel % M || (lane_rel / M == rank_rel / M && (!kAsymM4 || (lane_rel & 2) == 0))));
    const bool rel_s1 = kAltW
        ? ((lane_rel < M * N) && (lane_rel % M == rank_rel % M || (lane_rel / M == rank_rel / M && (((lane_rel >> 1) & 1) == 1 || lane_rel == (rank_rel ^ 1)))))
        : rel_s0;
    const bool send_w0 = kAltW ? ((r_c >> 1) == 0u) : (M == 2 || r_c < 2u);
    const bool send_w1 = kAltW ? ((r_c >> 1) == 1u) : send_w0;

    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned s_off = s * kStageBytes;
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
                         :: "r"(x_dst0_c + s_off),
                            "l"(input + x_src_off_c), "r"(bar),
                            "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
        }
        if (tx.w) {
            if constexpr (M == 1) {
                const unsigned dst = base + s_off;
                #pragma unroll
                for (unsigned p = 0; p < 2; ++p) {
                    const int8_t* src = w + ((tx.panel + p) * 4096u + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes + kXBytes), "l"(src), "r"(bar), "l"(pol_el) : "memory");
                }
            } else {
                if ((s == 0u) ? send_w0 : send_w1) {
                    const unsigned w_row_half = kAltW ? (r_c & 1u) : r_c;
                    const int8_t* src = w + ((tx.panel + w_row_half) * 4096u + col) * 128u;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(w_dst0_c + s_off), "l"(src), "r"(bar),
                                    "h"(w_mcast_c), "l"(pol_el) : "memory");
                }
            }
        }
    };
    const unsigned my_steps =
        (TPOW_FINE_TAIL && !Full && M == 1 && (TailOnly || bid_const >= kSideBlocks - 4u)) ? (steps & ~3u) : steps;
    if (tid < 32u && elected && my_steps > 0u) {
        issue_tile(tile_at<Full, M, N, TailOnly>(bid_const, 0u, steps), 0u, 0u);
    }

    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax_u = Full ? __shfl_sync(0xffffffffu, low + unsigned(wg) * (64u * 8u), 0)
                               : (low + unsigned(wg) * (64u * 8u));
    const uint32_t bw_u = Full ? __shfl_sync(0xffffffffu, low + 192u * 8u, 0)
                               : (low + 192u * 8u);
    // Single warp-uniform descriptor bases eliminate all 24 inner-loop R2URs across H0 & H1 (including M==4 && HEAD)
    // while keeping lockstep 0,1,2,3 K32 issue order (TPOW_K32_STAGGER=0) for SMEM B-broadcast coalescing.
    constexpr uint64_t xhigh = (2ull << 62) | (32ull << 32);
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    constexpr bool kHeadUblkDefer = HEAD && TPOW_HEAD_WGMMA && (TPOW_HEAD_UBLK_DEFER != 0);
    uint32_t rkoff = kOffset;
    if constexpr (TPOW_GPR_KOFF != 0) {
        asm volatile("" : "+r"(rkoff));
    }

    #pragma unroll 1
    for (unsigned iter = 0; iter < my_steps; ++iter) {
        const auto tile = tile_at<Full, M, N, TailOnly>(bid_const, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (!HEAD || TPOW_HEAD_WGMMA) ? next[i] : kOffset;
        const auto* tile_bias = cached + tile.bank * 256;
        uint4 first_bias[2];
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            if (tid < 32u && elected) {
                if (t < 15u) issue_tile(tile, iter, t + 1u);
                else if (iter + 1u < my_steps) issue_tile(tile_at<Full, M, N, TailOnly>(bid_const, iter + 1u, steps), iter + 1u, 0u);
            }
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("bar.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            constexpr bool kBatch8 = (TPOW_WGMMA_BATCH8 != 0) && Full;
            const bool split_t = !kBatch8 || (HEAD && (((TPOW_WGMMA_BATCH8 >= 2) && ((t & 3u) == 0u)) || ((t & 3u) == 3u)));
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const uint32_t a = ax_u + slab + (unsigned(j) / 2u) * 256u + (unsigned(j) % 2u) * 2u;
                    const uint32_t b = bw_u + slab + wire::mma_step<TPOW_W_SWIZZLE>(unsigned(j));
                    mma(xhigh | uint64_t(a), high | uint64_t(b),
                        c, true, std::make_index_sequence<128>{});
                }
                if (i == 1 || split_t) cute::warpgroup_commit_batch();
                if constexpr (kHeadUblkDefer) {
                    if (i == 0 && t == 0 && iter > 0 && wg == 1 && (tid & 127) < 32) {
                        if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                        __syncwarp();
                        asm volatile("bar.arrive 7, 96;" ::: "memory");
                    }
                }
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("bar.arrive 4, 256;" ::: "memory");
            if constexpr (kHeadUblkDefer) {
                if (t == 0 && iter > 0 && wg == 2 && (tid & 127) < 32) {
                    if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
                    __syncwarp();
                    asm volatile("bar.arrive 7, 96;" ::: "memory");
                }
            }
            if (wg == 2) {
                if (!(t & 1)) continue;
                if (split_t) cute::warpgroup_wait<2>();
                else         cute::warpgroup_wait<1>();
                release_stage_pred(release, 0u, rel_s0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("bar.sync 3, 128;" ::: "memory");
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
                #pragma unroll
                for (int n = 0; n < 4; ++n) {
                    const unsigned off = n * 2048 + (tid & 127) * 16;
                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;"
                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory");
                }
                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("bar.sync 3, 128;" ::: "memory");
                if (tid == 256)
                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                                 :: "r"(base + kHeadBarOffset) : "memory");
            }
#endif
            if ((!HEAD || TPOW_HEAD_WGMMA) && t == 15) {
                #pragma unroll
                for (int q = 0; q < 2; ++q) {
                    const unsigned src = __cvta_generic_to_shared(tile_bias + q * 16 + (tid & 3) * 4);
                    asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                 : "=r"(first_bias[q].x), "=r"(first_bias[q].y),
                                   "=r"(first_bias[q].z), "=r"(first_bias[q].w)
                                 : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            if ((!HEAD || TPOW_HEAD_RED || t != 15) && (!kAltW || t != 15 || iter + 1u < my_steps))
                release_stage_pred(release, unsigned(s), (s == 0) ? rel_s0 : rel_s1);
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
#if TPOW_HEAD_WGMMA
            head_epilogue_wg_opt(c, tile.row, tile_bias, part, base + kStageBytes,
                                 base + kHeadBarOffset, iter & 1, wg, first_bias, next, elected, rkoff);
#else
            (void)row;
            head_epilogue(c, tile.row * 192, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            if constexpr (kHeadUblkDefer) {
                if (iter + 1u < my_steps && tid < 32u) release_stage_pred(release, 1u, rel_s1);
            } else {
                if (!TPOW_HEAD_RED && (!kAltW || iter + 1u < my_steps)) release_stage_pred(release, 1u, rel_s1);
            }
        } else {
            (void)row;
            epilogue<true>(c, tile.row, col, tile_bias, y, first_bias, next, rkoff);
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

#if !TPOW_PARC4_4096
// Zero-CALL 2-stage cp.async.cg upper-triangular BMMA.168256.XOR.POPC distance kernel across 16 x 1024-channel quarters.
__global__ void __launch_bounds__(128)
bmma_dist_64x64_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    __shared__ __align__(16) uint32_t sA[2][64][36];
    __shared__ __align__(16) uint32_t sB[2][64][36];

    const int tri = int(blockIdx.x); // 0..135 -> 0 <= bx <= by < 16 (zero float ops)
    int by = 0;
    if ((((by | 8) * ((by | 8) + 1)) >> 1) <= tri) by |= 8;
    if ((((by | 4) * ((by | 4) + 1)) >> 1) <= tri) by |= 4;
    if ((((by | 2) * ((by | 2) + 1)) >> 1) <= tri) by |= 2;
    if ((((by | 1) * ((by | 1) + 1)) >> 1) <= tri) by |= 1;
    const int bx = tri - ((by * (by + 1)) >> 1);

    const int grp = int(blockIdx.y);
    const int g0 = grp * 1024;
    const int row0 = by * 64, col0 = bx * 64;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 128;
            const int r = idx >> 3, c = idx & 7;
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

    int acc[2][4][4] = {};
    load_stage(0, 0);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory");
#endif
    __syncthreads();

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
            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[st][br][kw];
                b1[nj] = sB[st][br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[st][ar][kw], a1 = sA[st][ar + 8][kw];
                const uint32_t a2 = sA[st][ar][kw + 4], a3 = sA[st][ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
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

    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * 1024u * 1024u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int r0 = row0 + wy * 32 + mi * 16 + g;
            const int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            const uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            const uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
            if (r0 >= c0)         { dst[size_t(r0) * 1024u + c0]         = v0; dst[size_t(c0) * 1024u + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * 1024u + c0 + 1]     = v1; dst[size_t(c0 + 1) * 1024u + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * 1024u + c0]     = v2; dst[size_t(c0) * 1024u + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * 1024u + c0 + 1] = v3; dst[size_t(c0 + 1) * 1024u + r0 + 8] = v3; }
        }
    }
}

// High-parallelism 128-thread (uint2, 8-bytes/thread) 4-cycle quad builder with 4:1 hot-pair priority on (c, d):
// Strongly prioritizes Hopper's dominant (-65 W) r^1 hardware pair (2, 3) while closing each 4-cycle (a, b, c, d).
__global__ void __launch_bounds__(128)
quad_fast_1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][4];
    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint8_t used = 0u;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 4) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int q = 0; q < 256; ++q) {
        const uint32_t cand = (used != 0xffu)
            ? uint32_t(tid * 8 + (__ffs(int(~uint32_t(used))) - 1))
            : 0xffffffffu;
        const int a = int(block_min(cand, 0) & 1023u);
        if ((a >> 3) == tid) {
            perm[g0 + 4 * q + 0] = uint16_t((g0 & 4095) + a);
            used |= uint8_t(1u << (a & 7));
        }

        const uint2 va = reinterpret_cast<const uint2*>(dgrp + size_t(a) * 1024u)[tid];
        uint32_t best = 0xffffffffu;
        if (used != 0xffu) {
            const uint32_t col_base = uint32_t(tid * 8);
            const uint32_t wa[2] = {va.x, va.y};
            #pragma unroll
            for (int w = 0; w < 2; ++w) {
                const uint32_t ww = wa[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << 10) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int b_idx = int(block_min(best, 1) & 1023u);
        if ((b_idx >> 3) == tid) {
            perm[g0 + 4 * q + 1] = uint16_t((g0 & 4095) + b_idx);
            used |= uint8_t(1u << (b_idx & 7));
        }

        const uint2 vb = reinterpret_cast<const uint2*>(dgrp + size_t(b_idx) * 1024u)[tid];
        best = 0xffffffffu;
        if (used != 0xffu) {
            const uint32_t col_base = uint32_t(tid * 8);
            const uint32_t wb[2] = {vb.x, vb.y};
            #pragma unroll
            for (int w = 0; w < 2; ++w) {
                const uint32_t ww = wb[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << 10) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int c_idx = int(block_min(best, 0) & 1023u);
        if ((c_idx >> 3) == tid) {
            perm[g0 + 4 * q + 2] = uint16_t((g0 & 4095) + c_idx);
            used |= uint8_t(1u << (c_idx & 7));
        }

        const uint2 vc = reinterpret_cast<const uint2*>(dgrp + size_t(c_idx) * 1024u)[tid];
        best = 0xffffffffu;
        if (used != 0xffu) {
            const uint32_t col_base = uint32_t(tid * 8);
            const uint32_t wc[2] = {vc.x, vc.y};
            const uint32_t wa[2] = {va.x, va.y};
            #pragma unroll
            for (int w = 0; w < 2; ++w) {
                const uint32_t wwc = wc[w], wwa = wa[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    const int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        const uint32_t d = 4u * ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
                        best = min(best, (d << 10) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int d_idx = int(block_min(best, 1) & 1023u);
        if ((d_idx >> 3) == tid) {
            perm[g0 + 4 * q + 3] = uint16_t((g0 & 4095) + d_idx);
            used |= uint8_t(1u << (d_idx & 7));
        }
    }
}

// Hot-pair-guarded Dihedral D4 Stride-8 Quad Chaining with 256-row tile cycle closure:
// Reorders the 256 quads along Hopper wgmma.m64n256k32's stride-8 (r -> r+8) transitions across all
// hot-pair-optimal D4 orientations (strictly forbidding any rotation that increases r^1 hot-pair switching).
__global__ void __launch_bounds__(128)
d4_quad_chain_1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint16_t sq[256][4];
    __shared__ uint32_t s_best[2][4];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * 1024;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;

    for (int i = tid; i < 1024; i += 128) {
        sq[i >> 2][i & 3] = uint16_t(perm[g0 + i] - base_row);
    }
    __syncthreads();

    // Hot-pair guard: orientations {0,2,5,7} keep {(a0,a1),(a2,a3)} on r^1 hot pairs; {1,3,4,6} use {(a1,a2),(a3,a0)}.
    // Assign penalty 16384 (> max stride-8 cost 12240) to the strictly hotter pair set so r^1 never degrades.
    uint16_t pe0 = 0u, pe1 = 0u, po0 = 0u, po1 = 0u;
    #pragma unroll
    for (int m = 0; m < 2; ++m) {
        const int qi = tid * 2 + m;
        const uint16_t a0 = sq[qi][0], a1 = sq[qi][1], a2 = sq[qi][2], a3 = sq[qi][3];
        const uint32_t s_even = uint32_t(dgrp[size_t(a0) * 1024u + a1])
                              + uint32_t(dgrp[size_t(a2) * 1024u + a3]);
        const uint32_t s_odd  = uint32_t(dgrp[size_t(a1) * 1024u + a2])
                              + uint32_t(dgrp[size_t(a3) * 1024u + a0]);
        const uint16_t pe_m = uint16_t(s_even > s_odd ? 16384u : 0u);
        const uint16_t po_m = uint16_t(s_odd > s_even ? 16384u : 0u);
        if (m == 0) { pe0 = pe_m; po0 = po_m; } else { pe1 = pe_m; po1 = po_m; }
    }

    uint8_t used = 0u;
    uint64_t prev0 = 0ull, prev1 = 0ull, first0 = 0ull, first1 = 0ull;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < 4) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    // Packed 8x4 D4 permutation table (8 bits per orientation, 2 bits per element):
    // 0:{0,1,2,3} 1:{1,2,3,0} 2:{2,3,0,1} 3:{3,0,1,2} 4:{0,3,2,1} 5:{1,0,3,2} 6:{2,1,0,3} 7:{3,2,1,0}
    constexpr uint64_t kD4Packed = 0x1BC6B16C934E39E4ull;

    for (int slot = 0; slot < 256; ++slot) {
        const int par = slot & 1;
        const int tpos = slot & 63;
        int wq, wori = 0;
        if (tpos < 2) {
            uint32_t cand = 0xffffffffu;
            if (used != 3u) {
                const int m = (used & 1u) ? 1 : 0;
                const uint16_t pem = m ? pe1 : pe0;
                const uint32_t qi = uint32_t(tid * 2 + m);
                cand = (qi << 1) | (pem > 0u ? 1u : 0u);
            }
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 1) & 255u);
            wori = int(win & 1u);
        } else {
            const bool close = (tpos >= 62);
            const uint64_t pv = par ? prev1 : prev0;
            const uint64_t fv = par ? first1 : first0;
            const uint8_t* r0 = dgrp + size_t((pv >>  0) & 1023ull) * 1024u;
            const uint8_t* r1 = dgrp + size_t((pv >> 16) & 1023ull) * 1024u;
            const uint8_t* r2 = dgrp + size_t((pv >> 32) & 1023ull) * 1024u;
            const uint8_t* r3 = dgrp + size_t((pv >> 48) & 1023ull) * 1024u;
            const uint8_t* f0 = close ? (dgrp + size_t((fv >>  0) & 1023ull) * 1024u) : nullptr;
            const uint8_t* f1 = close ? (dgrp + size_t((fv >> 16) & 1023ull) * 1024u) : nullptr;
            const uint8_t* f2 = close ? (dgrp + size_t((fv >> 32) & 1023ull) * 1024u) : nullptr;
            const uint8_t* f3 = close ? (dgrp + size_t((fv >> 48) & 1023ull) * 1024u) : nullptr;

            uint32_t best = 0xffffffffu;
            if (used != 3u) {
                #pragma unroll
                for (int m = 0; m < 2; ++m) {
                    if (used & (1u << m)) continue;
                    const int qi = tid * 2 + m;
                    const uint16_t a0 = sq[qi][0], a1 = sq[qi][1], a2 = sq[qi][2], a3 = sq[qi][3];
                    const uint32_t d00 = r0[a0] + (close ? f0[a0] : 0u);
                    const uint32_t d01 = r0[a1] + (close ? f0[a1] : 0u);
                    const uint32_t d02 = r0[a2] + (close ? f0[a2] : 0u);
                    const uint32_t d03 = r0[a3] + (close ? f0[a3] : 0u);
                    const uint32_t d10 = r1[a0] + (close ? f1[a0] : 0u);
                    const uint32_t d11 = r1[a1] + (close ? f1[a1] : 0u);
                    const uint32_t d12 = r1[a2] + (close ? f1[a2] : 0u);
                    const uint32_t d13 = r1[a3] + (close ? f1[a3] : 0u);
                    const uint32_t d20 = r2[a0] + (close ? f2[a0] : 0u);
                    const uint32_t d21 = r2[a1] + (close ? f2[a1] : 0u);
                    const uint32_t d22 = r2[a2] + (close ? f2[a2] : 0u);
                    const uint32_t d23 = r2[a3] + (close ? f2[a3] : 0u);
                    const uint32_t d30 = r3[a0] + (close ? f3[a0] : 0u);
                    const uint32_t d31 = r3[a1] + (close ? f3[a1] : 0u);
                    const uint32_t d32 = r3[a2] + (close ? f3[a2] : 0u);
                    const uint32_t d33 = r3[a3] + (close ? f3[a3] : 0u);

                    const uint32_t p_e = (m == 0) ? pe0 : pe1;
                    const uint32_t p_o = (m == 0) ? po0 : po1;
                    const uint32_t c0 = (d00 + d11 + d22 + d33) * 6u + p_e;
                    const uint32_t c1 = (d01 + d12 + d23 + d30) * 6u + p_o;
                    const uint32_t c2 = (d02 + d13 + d20 + d31) * 6u + p_e;
                    const uint32_t c3 = (d03 + d10 + d21 + d32) * 6u + p_o;
                    const uint32_t c4 = (d00 + d13 + d22 + d31) * 6u + p_o;
                    const uint32_t c5 = (d01 + d10 + d23 + d32) * 6u + p_e;
                    const uint32_t c6 = (d02 + d11 + d20 + d33) * 6u + p_o;
                    const uint32_t c7 = (d03 + d12 + d21 + d30) * 6u + p_e;

                    uint32_t bval = (c0 << 3) | 0u;
                    bval = min(bval, (c1 << 3) | 1u);
                    bval = min(bval, (c2 << 3) | 2u);
                    bval = min(bval, (c3 << 3) | 3u);
                    bval = min(bval, (c4 << 3) | 4u);
                    bval = min(bval, (c5 << 3) | 5u);
                    bval = min(bval, (c6 << 3) | 6u);
                    bval = min(bval, (c7 << 3) | 7u);
                    const uint32_t cost = bval >> 3, ori = bval & 7u;
                    best = min(best, (cost << 11) | (uint32_t(qi) << 3) | ori);
                }
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & 255u);
            wori = int(win & 7u);
        }
        const uint32_t d4_byte = uint32_t((kD4Packed >> (wori * 8)) & 0xffull);
        const uint16_t q0 = sq[wq][(d4_byte >> 0) & 3u], q1 = sq[wq][(d4_byte >> 2) & 3u];
        const uint16_t q2 = sq[wq][(d4_byte >> 4) & 3u], q3 = sq[wq][(d4_byte >> 6) & 3u];
        if ((wq >> 1) == tid) {
            used |= uint8_t(1u << (wq & 1));
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
        const uint64_t qpack = uint64_t(q0) | (uint64_t(q1) << 16) | (uint64_t(q2) << 32) | (uint64_t(q3) << 48);
        if (par) prev1 = qpack; else prev0 = qpack;
        if (tpos < 2) {
            if (par) first1 = qpack; else first0 = qpack;
        }
    }
}
#endif

#if TPOW_PARC4_4096 && TPOW_W0_PERM
// Permute canonical W0 [4096 x 64] (256 KiB) and b0 [4096] (16 KiB) by P0 (~4 us, leaves W0/b0 warm in L2).
__global__ void __launch_bounds__(256)
permute_w0_b0_kernel(const int8_t* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                     const uint16_t* __restrict__ P0,
                     int8_t* __restrict__ dst_w0, uint32_t* __restrict__ dst_b0) {
    const int idx = int(blockIdx.x) * 256 + int(threadIdx.x);
    const int u = idx >> 2, c = idx & 3;
    const uint16_t src = P0[u];
    const uint4 v = reinterpret_cast<const uint4*>(raw_w0)[size_t(src) * 4u + size_t(c)];
    reinterpret_cast<uint4*>(dst_w0)[idx] = v;
#if TPOW_EMB_U8S8
    int s = __dp4a(int(v.x), 0x01010101, 0);
    s = __dp4a(int(v.y), 0x01010101, s);
    s = __dp4a(int(v.z), 0x01010101, s);
    s = __dp4a(int(v.w), 0x01010101, s);
    s += __shfl_down_sync(0xffffffffu, s, 2);
    s += __shfl_down_sync(0xffffffffu, s, 1);
    if (c == 0) dst_b0[u] = raw_b0[src] - uint32_t(int32_t(s) * 128) * tpow::Q_MUL;
#else
    if (c == 0) dst_b0[u] = raw_b0[src];
#endif
}
#endif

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
#if TPOW_PARC4_4096 && TPOW_W0_PERM
    const uint16_t* P_in  = (layer == 0) ? (perm_all + 4 * 4096u) : (perm_all + size_t(layer - 1) * 4096u);
#else
    const uint16_t* P_in  = (layer == 0) ? nullptr : (perm_all + size_t(layer - 1) * 4096u);
#endif
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    reinterpret_cast<uint4*>(s_row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
    if (tid == 0) {
        const int b_dst = (t & ~15) | ((t & 6) << 1) | ((t & 8) >> 2) | ((t & 1) ^ 1);
        dst_b[b_dst] = raw_b[src_row];
    }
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
prg_fill_all_model_kernel(const __grid_constant__ AllModelPrgArgs args, uint32_t first_blk = 0u, uint32_t n_blks = 2112004u) {
    const uint32_t local = blockIdx.x * blockDim.x + threadIdx.x;
    if (local >= n_blks) return;
    const uint32_t blk = first_blk + local;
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
constexpr int kDigestSmem = (kDigestUnits * 132 + 32) * sizeof(uint32_t);
// Pad dynamic SMEM launch allocation to 76 KiB so sm_90a (228 KiB physical SMEM/SM, 1 KiB driver-reserved/CTA)
// fits 2 CTAs/SM (2 * 77 KiB = 154 KiB <= 227 KiB) while strictly preventing 3-CTA/SM L2 zeroing contention
// (3 * 77 KiB = 231 KiB > 228 KiB) even when `#pragma unroll 1` drops digest register pressure to ~40 regs.
constexpr int kDigestLaunchSmem = 76 * 1024;
static_assert(kDigestLaunchSmem >= kDigestSmem &&
              2 * (kDigestLaunchSmem + 1024) <= 227 * 1024 &&
              3 * (kDigestLaunchSmem + 1024) > 228 * 1024);

__global__ void __launch_bounds__(kDigestThreads, 2)
head_digest_graph_kernel(const DigestInput* __restrict__ in,
                         uint32_t* __restrict__ part,
                         const uint32_t* __restrict__ b5,
                         uint8_t* __restrict__ out) {
    const uint32_t u0 = blockIdx.x * uint32_t(kDigestUnits);
    const uint32_t dirty = in->dirty_units;
    if (u0 >= dirty) return;

    extern __shared__ __align__(16) uint32_t sy[][132];
    uint32_t* const sb = &sy[kDigestUnits][0]; // inside 76 KiB dynamic SMEM (67,584 + 128 <= 77,824 B, 0 static SMEM)
    const uint32_t tid = threadIdx.x;
    if (tid < 32u) {
        sb[tid ^ 1u] = b5[tid];
    }
    __syncthreads();
    const uint32_t valid = in->valid_units;
    const uint32_t cnt = (u0 < valid)
        ? ((valid - u0 < uint32_t(kDigestUnits)) ? (valid - u0) : uint32_t(kDigestUnits))
        : 0u;
    const uint32_t dirty_cnt = (dirty - u0 < uint32_t(kDigestUnits)) ? (dirty - u0) : uint32_t(kDigestUnits);

    const uint32_t f = tid & 127u, ln = tid & 31u;
    const uint32_t colx = (f >> 5) * 8u + (ln & 3u) * 2u, g = ln >> 2;
    const uint2 bpair = *reinterpret_cast<const uint2*>(sb + colx); // bpair.x = b5[colx+1] (even reg), bpair.y = b5[colx] (odd reg)
    const uint32_t off0_be = ((g * 32u + colx) >> 1) ^ 1u;
    const uint32_t off1_be = off0_be + 128u;

    {
        uint64_t ef_pol;
        asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
        uint4* __restrict__ p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
        #pragma unroll 2
        for (uint32_t i = tid; i < cnt * 128u; i += uint32_t(kDigestThreads)) {
            uint4 v;
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p4 + i), "l"(ef_pol) : "memory");
            uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]);
            y[off0_be] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bpair.y, v.y * tpow::Q_MUL + bpair.x, 0x0037));
            y[off1_be] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bpair.y, v.w * tpow::Q_MUL + bpair.x, 0x0037));
        }
    }
    __syncthreads();

    if (tid < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_be128_mid(in->mid, in->first_unit + u0 + tid, &sy[tid][0], dig);
        const uint4 d4 = *reinterpret_cast<const uint4*>(dig);
        uint64_t ef_pol_out;
        asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol_out));
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(reinterpret_cast<uint4*>(out) + u0 + tid),
                        "r"(d4.x), "r"(d4.y), "r"(d4.z), "r"(d4.w), "l"(ef_pol_out) : "memory");
    } else if (tid >= uint32_t(kDigestUnits)) {
        uint64_t ef_pol_z;
        asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol_z));
        uint4* __restrict__ p4 = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
        const uint32_t ztid = tid - uint32_t(kDigestUnits);
        constexpr uint32_t kZeroThreads = uint32_t(kDigestThreads - kDigestUnits); // 384
        const uint32_t nvec = dirty_cnt * 128u;
        const uint32_t z = 0u;
        #pragma unroll 4
        for (uint32_t i = ztid; i < nvec; i += kZeroThreads) {
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                         :: "l"(p4 + i), "r"(z), "l"(ef_pol_z) : "memory");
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
    cudaStream_t model_st = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t raw_model_ready = nullptr, w0_perm_ready = nullptr, hidden_model_ready = nullptr;
    cudaEvent_t pre_tail_l4[kSlots] = {};
    cudaEvent_t prepared[kSlots] = {};
    bool use_cluster16 = false;
    bool use_mid16 = false;
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kSlots]{};
#else
    int8_t* x0[kSlots] = {};
#endif
    BatchInput* h_in = nullptr;         // 4-slot pinned Copy-Engine input ring
    BatchInput* d_in[kSlots] = {};      // 2-slot device BatchInput descriptors
    bool has_bundle_graphs = false;
    cudaGraphExec_t bundle_graph[kSlots] = {};
    bool has_bundle0_hidden_graph = false;
    cudaGraphExec_t bundle0_hidden_graph = nullptr;
    bool has_perm_graph = false;
    cudaGraphExec_t perm_graph = nullptr;
    bool has_split_perm_graphs = false;
    cudaGraphExec_t perm_w0_graph = nullptr;
    cudaGraphExec_t perm_hidden_graph = nullptr;
    LayerDev layers[6];
    uint16_t* perm = nullptr;           // 5 x 4096 uint16_t (P1..P4, P0)
    uint32_t* part = nullptr;           // [kBatchUnits][512] reduced L5 int32 partials (207.6 MiB, in-graph zeroed)
    uint2* w5p = nullptr;               // packed W5 slices (128 KiB)
    int8_t* page = nullptr;             // 9-page contiguous activation ring (kPages * kRows * 4096 = 6.96 GiB)
    uint8_t* hdig[kSlots] = {};
    cudaEvent_t done[kSlots] = {};
} S;

constexpr size_t kPageBytes   = size_t(kRows) * 4096ull; // 830,472,192 B (792.00 MiB) per page
constexpr size_t kRawW14Bytes = 67108864u;
constexpr size_t kRawB14Bytes = 65536u;
constexpr size_t kRawW0Bytes  = 262144u;
constexpr size_t kRawB0Bytes  = 16384u;
static_assert((kPageBytes % 256u) == 0u && (kRawW14Bytes % 256u) == 0u &&
              (kRawB14Bytes % 256u) == 0u && (kRawW0Bytes % 256u) == 0u && (kRawB0Bytes % 256u) == 0u);
#if TPOW_PARC4_4096
constexpr size_t kW0PermScratchBytes     = tpow_parc4::WorkspaceT<1>::byte_size();
constexpr size_t kHiddenPermScratchBytes = tpow_parc4::WorkspaceT<4>::byte_size();
static_assert((kW0PermScratchBytes % 256u) == 0u && (kHiddenPermScratchBytes % 256u) == 0u);
static_assert(kRawW14Bytes + kRawB14Bytes + kRawW0Bytes + kRawB0Bytes +
              kW0PermScratchBytes + kHiddenPermScratchBytes <= kPageBytes,
              "Disjoint make_model buffers must fit strictly inside Page 8 (untouched by embed_panel_v4)");
#endif

struct ModelScratchPtrs {
    uint8_t* raw_w_14;
    uint8_t* raw_b_14;
    uint8_t* raw_w0;
    uint8_t* raw_b0;
    uint8_t* w0_scratch;
    uint8_t* hidden_scratch;
};

inline ModelScratchPtrs get_model_scratch_ptrs() {
    // Place all temporary canonical weights/biases and disjoint W0 + W1..W4 Dual-ParC4 workspaces inside
    // Page 8 (S.page + kBundle * kPageBytes, 792 MiB capacity vs 224.86 MiB used), which is 100% untouched
    // while Bundle 0's embed_panel_v4 writes Pages 0..7!
    uint8_t* base = reinterpret_cast<uint8_t*>(S.page) + size_t(kBundle) * kPageBytes;
    ModelScratchPtrs m{};
    m.raw_w_14 = base;
    m.raw_b_14 = m.raw_w_14 + kRawW14Bytes;
    m.raw_w0   = m.raw_b_14 + kRawB14Bytes;
    m.raw_b0   = m.raw_w0   + kRawW0Bytes;
    m.w0_scratch = m.raw_b0 + kRawB0Bytes;
#if TPOW_PARC4_4096
    m.hidden_scratch = m.w0_scratch + kW0PermScratchBytes;
#else
    m.hidden_scratch = m.w0_scratch;
#endif
    return m;
}

int make_model(const SeedWords& sw, cudaStream_t st, bool overlap_hidden = false) {
    const ModelScratchPtrs m = get_model_scratch_ptrs();

    AllModelPrgArgs args{};
    for (unsigned l = 0; l < 6; ++l) {
        args.mw[l] = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        args.mb[l] = tpow::make_prg_midstate(sw, tpow::stream_b(l));
    }
#if TPOW_PARC4_4096 && TPOW_W0_PERM
    args.w0       = m.raw_w0;
    args.b0       = m.raw_b0;
#else
    args.w0       = reinterpret_cast<uint8_t*>(S.layers[0].w);
    args.b0       = reinterpret_cast<uint8_t*>(S.layers[0].b);
#endif
    args.raw_w_14 = m.raw_w_14;
    args.raw_b_14 = m.raw_b_14;
    args.w5       = reinterpret_cast<uint8_t*>(S.layers[5].w);
    args.b5       = reinterpret_cast<uint8_t*>(S.layers[5].b);

#if TPOW_MM_OVERLAP && TPOW_PARC4_4096 && TPOW_W0_PERM
    if (overlap_hidden && st == S.stream && S.model_st != nullptr) {
        // Order S.model_st after any prior S.stream activity, then generate ONLY W0+b0 (34 CTAs = 272 KiB, ~6 us)
        // on critical-path S.stream while generating W1..W5+b1..b5 (8,217 CTAs = 64.1 MiB) concurrently on S.model_st.
        CK(cudaEventRecord(S.raw_model_ready, S.stream));
        CK(cudaStreamWaitEvent(S.model_st, S.raw_model_ready, 0));

        prg_fill_all_model_kernel<<<34, 256, 0, S.stream>>>(args, 0u, 8704u);
        CK(cudaGetLastError());
        if (S.has_split_perm_graphs) {
            CK(cudaGraphLaunch(S.perm_w0_graph, S.stream));
        } else {
            CK(tpow_parc4::build_perm_w0_4096(
                reinterpret_cast<const int8_t*>(m.raw_w0), m.w0_scratch, S.perm + 4 * 4096u, S.stream));
            permute_w0_b0_kernel<<<64, 256, 0, S.stream>>>(
                reinterpret_cast<const int8_t*>(m.raw_w0),
                reinterpret_cast<const uint32_t*>(m.raw_b0),
                S.perm + 4 * 4096u,
                S.layers[0].w, S.layers[0].b);
            CK(cudaGetLastError());
        }
        CK(cudaEventRecord(S.w0_perm_ready, S.stream));

        prg_fill_all_model_kernel<<<(2103300u + 255u) / 256u, 256, 0, S.model_st>>>(args, 8704u, 2103300u);
        CK(cudaGetLastError());
        if (S.has_split_perm_graphs) {
            CK(cudaGraphLaunch(S.perm_hidden_graph, S.model_st));
        } else {
            CK(tpow_parc4::build_perm_hidden_4096(
                reinterpret_cast<const int8_t*>(m.raw_w_14), m.hidden_scratch, S.perm, S.model_st));
        }
        // Wait for P0 (S.perm + 4*4096) before repack_hidden_sw128_4_kernel permutes W1's input columns by P0.
        CK(cudaStreamWaitEvent(S.model_st, S.w0_perm_ready, 0));
        repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, S.model_st>>>(
            reinterpret_cast<const int8_t*>(m.raw_w_14),
            reinterpret_cast<const uint32_t*>(m.raw_b_14),
            S.perm,
            S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
            S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
        CK(cudaGetLastError());
#if TPOW_HEAD_WGMMA
        pack_w5s_perm_kernel<<<512, 256, 0, S.model_st>>>(
            S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
        pack_w5_kernel<<<128, 128, 0, S.model_st>>>(
            S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
#endif
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.hidden_model_ready, S.model_st));
        return 0;
    }
#else
    (void)overlap_hidden;
#endif

    prg_fill_all_model_kernel<<<(2112004u + 255u) / 256u, 256, 0, st>>>(args, 0u, 2112004u);
    CK(cudaGetLastError());

#if TPOW_PARC4_4096
    if (S.has_perm_graph && st == S.stream) {
        CK(cudaGraphLaunch(S.perm_graph, st));
    } else {
        CK(tpow_parc4::build_perm_4096(
            reinterpret_cast<const int8_t*>(m.raw_w_14),
            TPOW_W0_PERM ? reinterpret_cast<const int8_t*>(m.raw_w0) : nullptr,
            m.w0_scratch, S.perm, st));
    }
#if TPOW_W0_PERM
    permute_w0_b0_kernel<<<64, 256, 0, st>>>(
        reinterpret_cast<const int8_t*>(m.raw_w0),
        reinterpret_cast<const uint32_t*>(m.raw_b0),
        S.perm + 4 * 4096u,
        S.layers[0].w, S.layers[0].b);
    CK(cudaGetLastError());
#endif
#else
    bmma_dist_64x64_u8<<<dim3(136, 16), 128, 0, st>>>(reinterpret_cast<const int8_t*>(m.raw_w_14), m.w0_scratch);
    CK(cudaGetLastError());
    quad_fast_1024_u8<<<16, 128, 0, st>>>(m.w0_scratch, S.perm);
    CK(cudaGetLastError());
    d4_quad_chain_1024_u8<<<16, 128, 0, st>>>(m.w0_scratch, S.perm);
    CK(cudaGetLastError());
#endif

    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        reinterpret_cast<const int8_t*>(m.raw_w_14),
        reinterpret_cast<const uint32_t*>(m.raw_b_14),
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
        ? (head ? hidden<Full, kMainM, kMainN, true,  false> : hidden<Full, kMainM, kMainN, false, false>)
        : (head ? hidden<Full, kMidM,  kMidN,  true,  true>  : hidden<Full, kMidM,  kMidN,  false, true>);
    CK(cudaLaunchKernelEx(&cfg, mainK, x_ptr, S.layers[j + 1].w, S.layers[j + 1].b, y_ptr,
                          (const uint2*)S.w5p, part_ptr, steps));

    const unsigned mid_blocks  = S.use_mid16 ? kMidBlocks16  : kMidBlocks;
    const unsigned side_blocks = S.use_mid16 ? kSideBlocks16 : kSideBlocks;
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
    cudaLaunchAttribute mattr{};
    mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
    mattr.val.launchCompletionEvent.event = S.mid_launched;
    cudaLaunchConfig_t mcfg{};
    mcfg.gridDim = mid_blocks;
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
    (void)mid_blocks;
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif

    auto sideK = S.use_mid16
        ? (head ? hidden<Full, kSideM, kSideN, true,  false, true>  : hidden<Full, kSideM, kSideN, false, false, true>)
        : (head ? hidden<Full, kSideM, kSideN, true,  false, false> : hidden<Full, kSideM, kSideN, false, false, false>);
    sideK<<<side_blocks, 384, kSmem, S.side>>>(
        x_ptr, S.layers[j + 1].w, S.layers[j + 1].b, y_ptr, S.w5p, part_ptr, steps);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

constexpr unsigned grid_steps_for(unsigned units) {
#if TPOW_FINE_TAIL
    return tpow_schedule::steps_for_units(units);
#else
    return 8u * ((units + 791u) / 792u);
#endif
}

constexpr unsigned dirty_units_for(unsigned valid) {
    const unsigned full_g = valid / kGridUnits;
    const unsigned rem = valid % kGridUnits;
#if TPOW_FINE_TAIL
    return full_g * kGridUnits + (rem ? tpow_schedule::units_for_steps(tpow_schedule::steps_for_units(rem)) : 0u);
#else
    return full_g * kGridUnits + ((rem + 791u) / 792u) * 792u;
#endif
}
static_assert(kGridUnits % 792u == 0u);

int emit_embed_op(int slot, unsigned valid, bool full_graph = false, bool wait_hidden_model = false) {
    const int P = int((valid + kGridUnits - 1u) / kGridUnits);
    const unsigned last_units = valid - unsigned(P - 1) * kGridUnits;
    const unsigned last_steps = grid_steps_for(last_units);
#if TPOW_FINE_TAIL
    const unsigned last_rows_raw = tpow_schedule::row_tiles_for_steps(last_steps) * 192u;
    const unsigned last_embed_rows = ((last_rows_raw + 383u) / 384u) * 384u;
    const int total_embed_rows = (P - 1) * int(kRows) + int(last_embed_rows);
#else
    const int total_embed_rows = (P - 1) * int(kRows) + int(last_steps * 1584u);
#endif

#if TPOW_EMBED_V4
    // On Bundle 0 (wait_hidden_model == true), split into exact-wave 7 + 1 page phases when running a full 12,672-tile bundle on 66 pairs:
    // - Phase A (11,088 tiles = 252 * 44 exact waves = 7 * kRows = 1,419,264 rows, ~2.73 ms): 44 pairs (88 SMs), leaving 44 open SMs
    //   so least_prio S.model_st hides W1..W5 PRG + 8-round Raw8 Dual-ParC4 + Par32-D4 + W4..W1 repack (~1.95 ms << 2.73 ms, 0.00 ms wait stall!).
    // - cudaStreamWaitEvent(S.stream, S.hidden_model_ready): zero-stall ordering once S.model_st has left W1 warm in 60 MiB L2.
    // - Phase B (1,584 tiles = 24 * 66 exact waves = 1 * kRows = 202,752 rows, ~0.26 ms): all 66 pairs (132 SMs = 100% utilization),
    //   recovering Page-7 idle SMs and snapping Hopper's CWD cursor to the exact embed66 fixed point right before L1(0)!
    if (wait_hidden_model && !full_graph && S.embed_op[slot].n_pairs == 66 && total_embed_rows == int(kBundle * kRows)) {
        constexpr int kPhaseARows = 7 * int(kRows); // 11,088 * 128 = 1,419,264 (exact 252x44 & 24x66 waves, exact 7+1 pages)
        static_assert((kPhaseARows % int(kRows)) == 0 && (kPhaseARows % int(kActRows)) == 0 && kPhaseARows < int(kBundle * kRows));
        if (S.embed_op[slot].run(S.stream, 0, kPhaseARows, 44, S.page) != 0) return -1;
        CK(cudaStreamWaitEvent(S.stream, S.hidden_model_ready, 0));
        if (S.embed_op[slot].run(S.stream, kPhaseARows, total_embed_rows - kPhaseARows, 66,
                                 S.page + size_t(kPhaseARows) * 4096ull) != 0) return -1;
        return 0;
    }
    const int ovr_pairs = (wait_hidden_model && !full_graph && S.embed_op[slot].n_pairs > 12)
        ? ((S.embed_op[slot].n_pairs >= 64) ? 44 : ((S.embed_op[slot].n_pairs * 2) / 3))
        : -1;
    if (S.embed_op[slot].run(S.stream, 0, total_embed_rows, ovr_pairs) != 0) return -1;
    if (wait_hidden_model && !full_graph) {
        CK(cudaStreamWaitEvent(S.stream, S.hidden_model_ready, 0));
    }
#else
    (void)full_graph;
    embed<<<unsigned(total_embed_rows) / 64u * 16u, 128, 0, S.stream>>>(
        S.x0[slot], S.layers[0].w, S.layers[0].b, S.page);
    CK(cudaGetLastError());
    if (wait_hidden_model && !full_graph) {
        CK(cudaStreamWaitEvent(S.stream, S.hidden_model_ready, 0));
    }
#endif
    return 0;
}

int emit_hidden_digest_ops(int slot, unsigned valid, bool full_graph = false, bool record_pre_tail_l4 = false) {
    const int P = int((valid + kGridUnits - 1u) / kGridUnits);
    const unsigned last_units = valid - unsigned(P - 1) * kGridUnits;
    const int ring = P + 1;
    auto page_ptr = [&](int idx) -> int8_t* {
        return S.page + size_t(idx) * kRows * 4096ull;
    };

    for (int j = 0; j < 4; ++j) {
        const bool head = (j == 3);
#if TPOW_LATE_JOIN
        if (head && record_pre_tail_l4 && !full_graph) {
            CK(cudaEventRecord(S.pre_tail_l4[slot], S.stream));
        }
#else
        (void)record_pre_tail_l4;
#endif
        for (int g = 0; g < P; ++g) {
            const int in_slot  = (g + 4 * ring - j) % ring;
            const int out_slot = (g + 4 * ring - (j + 1)) % ring;
            const int8_t* x_ptr = page_ptr(in_slot);
            int8_t* y_ptr = head ? nullptr : page_ptr(out_slot);
            uint32_t* part_ptr = S.part + size_t(g) * kGridUnits * 512ull;
            const unsigned g_units = (g + 1 < P) ? kGridUnits : last_units;
            const unsigned g_steps = grid_steps_for(g_units);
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
    head_digest_graph_kernel<<<dig_blocks, kDigestThreads, kDigestLaunchSmem, S.stream>>>(
        &S.d_in[slot]->digest, S.part, S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    return 0;
}

// Executes a full or partial bundle (1 <= valid <= kBatchUnits) on S.stream:
// 1. Single multi-page embed launch writing pages 0..P-1 into S.page[0..P-1].
// 2. Layer-batched j = 0..3 sweeping g = 0..P-1 over the (P + 1)-page in-place activation ring.
// 3. In-stream head_digest_graph_kernel computing digests to S.hdig[slot] and zeroing S.part[0..dirty-1].
int emit_bundle_ops(int slot, unsigned valid, bool full_graph = false, bool record_pre_tail_l4 = false,
                    bool wait_hidden_model = false) {
    if (emit_embed_op(slot, valid, full_graph, wait_hidden_model) != 0) return -1;
    return emit_hidden_digest_ops(slot, valid, full_graph, record_pre_tail_l4);
}

#if TPOW_GRID_GRAPHS
void destroy_bundle_graphs() {
    for (auto& ge : S.bundle_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
    S.has_bundle_graphs = false;
    if (S.bundle0_hidden_graph) {
        cudaGraphExecDestroy(S.bundle0_hidden_graph);
        S.bundle0_hidden_graph = nullptr;
    }
    S.has_bundle0_hidden_graph = false;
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

bool capture_bundle0_hidden() {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = emit_hidden_digest_ops(0, kBatchUnits, true, false) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&S.bundle0_hidden_graph, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(S.bundle0_hidden_graph, S.stream) == cudaSuccess;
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
    if (capture_bundle0_hidden()) {
        S.has_bundle0_hidden_graph = true;
    } else {
        (void)cudaGetLastError();
        if (S.bundle0_hidden_graph) cudaGraphExecDestroy(S.bundle0_hidden_graph);
        S.bundle0_hidden_graph = nullptr;
        S.has_bundle0_hidden_graph = false;
    }
    if (cudaStreamSynchronize(S.stream) == cudaSuccess) {
        S.has_bundle_graphs = true;
    } else {
        (void)cudaGetLastError();
        destroy_bundle_graphs();
    }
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

#if TPOW_PARC4_4096
void try_capture_perm_graph() {
    const ModelScratchPtrs m = get_model_scratch_ptrs();
    const int8_t* raw_w_14 = reinterpret_cast<const int8_t*>(m.raw_w_14);
    const int8_t* raw_w0 = TPOW_W0_PERM ? reinterpret_cast<const int8_t*>(m.raw_w0) : nullptr;
#if TPOW_MM_OVERLAP && TPOW_W0_PERM
    if (S.model_st != nullptr) {
        cudaGraph_t gw0 = nullptr, gh = nullptr;
        bool ok_w0 = false, ok_h = false;
        if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) == cudaSuccess) {
            ok_w0 = (tpow_parc4::build_perm_w0_4096(raw_w0, m.w0_scratch, S.perm + 4 * 4096u, S.stream) == cudaSuccess);
            permute_w0_b0_kernel<<<64, 256, 0, S.stream>>>(
                raw_w0, reinterpret_cast<const uint32_t*>(m.raw_b0),
                S.perm + 4 * 4096u, S.layers[0].w, S.layers[0].b);
            ok_w0 = ok_w0 && (cudaGetLastError() == cudaSuccess);
            cudaError_t end0 = cudaStreamEndCapture(S.stream, &gw0);
            ok_w0 = ok_w0 && end0 == cudaSuccess && gw0 &&
                    cudaGraphInstantiate(&S.perm_w0_graph, gw0, nullptr, nullptr, 0) == cudaSuccess;
            if (gw0) cudaGraphDestroy(gw0);
            ok_w0 = ok_w0 && cudaGraphUpload(S.perm_w0_graph, S.stream) == cudaSuccess &&
                    cudaStreamSynchronize(S.stream) == cudaSuccess;
        }
        if (ok_w0 && cudaStreamBeginCapture(S.model_st, cudaStreamCaptureModeThreadLocal) == cudaSuccess) {
            ok_h = (tpow_parc4::build_perm_hidden_4096(raw_w_14, m.hidden_scratch, S.perm, S.model_st) == cudaSuccess);
            cudaError_t endh = cudaStreamEndCapture(S.model_st, &gh);
            ok_h = ok_h && endh == cudaSuccess && gh &&
                   cudaGraphInstantiate(&S.perm_hidden_graph, gh, nullptr, nullptr, 0) == cudaSuccess;
            if (gh) cudaGraphDestroy(gh);
            ok_h = ok_h && cudaGraphUpload(S.perm_hidden_graph, S.model_st) == cudaSuccess &&
                   cudaStreamSynchronize(S.model_st) == cudaSuccess;
        }
        if (ok_w0 && ok_h) {
            S.has_split_perm_graphs = true;
            return;
        } else {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaStreamSynchronize(S.model_st);
            (void)cudaGetLastError();
            if (S.perm_w0_graph) cudaGraphExecDestroy(S.perm_w0_graph);
            if (S.perm_hidden_graph) cudaGraphExecDestroy(S.perm_hidden_graph);
            S.perm_w0_graph = nullptr;
            S.perm_hidden_graph = nullptr;
            S.has_split_perm_graphs = false;
        }
    }
#endif
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) == cudaSuccess) {
        bool ok = (tpow_parc4::build_perm_4096(raw_w_14, raw_w0, m.w0_scratch, S.perm, S.stream) == cudaSuccess);
        cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
        ok = ok && end == cudaSuccess && graph &&
             cudaGraphInstantiate(&S.perm_graph, graph, nullptr, nullptr, 0) == cudaSuccess;
        if (graph) cudaGraphDestroy(graph);
        if (ok && cudaGraphUpload(S.perm_graph, S.stream) == cudaSuccess &&
            cudaStreamSynchronize(S.stream) == cudaSuccess) {
            S.has_perm_graph = true;
        } else {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            if (S.perm_graph) cudaGraphExecDestroy(S.perm_graph);
            S.perm_graph = nullptr;
            S.has_perm_graph = false;
        }
    }
}
#endif

#if TPOW_UGPU_LOCAL
void discover_ugpu_cluster_map() {
    S.use_mid16 = false;
    if (!S.use_cluster16) return;
    int sm_count = 0;
    if (cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0) != cudaSuccess || sm_count != 132) {
        (void)cudaGetLastError();
        return;
    }
    if (cudaFuncSetAttribute(tpow_ugpu::ugpu_record_smid_kernel<16>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(tpow_ugpu::ugpu_record_smid_kernel<16>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(tpow_ugpu::ugpu_record_smid_kernel<8>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(tpow_ugpu::ugpu_record_smid_kernel<2>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(tpow_ugpu::ugpu_warm_tlb_132_kernel,    cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_ugpu::kUgpuChaseSmem) != cudaSuccess ||
        cudaFuncSetAttribute(tpow_ugpu::ugpu_chase_mid_132_kernel,   cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_ugpu::kUgpuChaseSmem) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }

    uint8_t* base = reinterpret_cast<uint8_t*>(S.page);
    uint4* d_flush4  = reinterpret_cast<uint4*>(base);                              // [0 .. 192 MiB)
    uint32_t* d_ring = reinterpret_cast<uint32_t*>(base + (256ull << 20));          // [256 .. 264 MiB)
    auto* d_st       = reinterpret_cast<tpow_ugpu::UgpuProbeState*>(base + (272ull << 20));

    auto run_smid_wave = [&](unsigned mid_blks, unsigned side_blks, tpow_ugpu::UgpuProbeState& out_st) -> bool {
        // 1. Drain asymmetric 1056-CTA probe init (which already zeroed bar0..timed_out) completely before CWD prime.
        tpow_ugpu::ugpu_init_probe_kernel<<<1056, 256, 0, S.stream>>>(d_ring, d_flush4, d_st);
        if (cudaStreamSynchronize(S.stream) != cudaSuccess) return false;
#if TPOW_EMBED_V4
        // 2. Prime Hopper's CWD cursor with an exact 66-pair (1 tile/pair) embed_panel_v4 launch + 16 B inline WFI memset
        //    (draining straggler 1-tile embed GPCs with 0 SM CTAs dispatched so CWD stays at the exact post-embed66 cursor!).
        if (S.embed_op[0].n_pairs == 66) {
            (void)S.embed_op[0].run(S.stream, 0, 66 * 128);
        }
#endif
        if (cudaMemsetAsync(d_st, 0, 4u * sizeof(uint32_t), S.stream) != cudaSuccess) return false;
        if (cudaEventRecord(S.input_ready, S.stream) != cudaSuccess ||
            cudaStreamWaitEvent(S.side_mid, S.input_ready, 0) != cudaSuccess ||
            cudaStreamWaitEvent(S.side, S.input_ready, 0) != cudaSuccess) {
            (void)cudaStreamSynchronize(S.stream);
            return false;
        }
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
        if (cudaLaunchKernelEx(&cfg, tpow_ugpu::ugpu_record_smid_kernel<16>, d_st, 0u) != cudaSuccess) {
            (void)cudaStreamSynchronize(S.stream);
            return false;
        }
        (void)cudaStreamWaitEvent(S.side_mid, S.launched, 0);
        cudaLaunchAttribute mattr{};
        mattr.id = cudaLaunchAttributeLaunchCompletionEvent;
        mattr.val.launchCompletionEvent.event = S.mid_launched;
        cudaLaunchConfig_t mcfg{};
        mcfg.gridDim = mid_blks;
        mcfg.blockDim = 384;
        mcfg.dynamicSmemBytes = kSmem;
        mcfg.stream = S.side_mid;
        mcfg.attrs = &mattr;
        mcfg.numAttrs = 1;
        if (cudaLaunchKernelEx(&mcfg, tpow_ugpu::ugpu_record_smid_kernel<8>, d_st, 1u) != cudaSuccess) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaStreamSynchronize(S.side_mid);
            return false;
        }
        (void)cudaEventRecord(S.mid_done, S.side_mid);
        (void)cudaStreamWaitEvent(S.side, S.mid_launched, 0);
        tpow_ugpu::ugpu_record_smid_kernel<2><<<side_blks, 384, kSmem, S.side>>>(d_st, 2u);
        (void)cudaEventRecord(S.side_done, S.side);
        (void)cudaStreamWaitEvent(S.stream, S.mid_done, 0);
        (void)cudaStreamWaitEvent(S.stream, S.side_done, 0);
        if (cudaMemcpyAsync(&out_st, d_st, sizeof(out_st), cudaMemcpyDeviceToHost, S.stream) != cudaSuccess ||
            cudaStreamSynchronize(S.stream) != cudaSuccess) {
            (void)cudaStreamSynchronize(S.stream);
            return false;
        }
        return tpow_ugpu::verify_ugpu_smid_groups(out_st, mid_blks);
    };

    tpow_ugpu::UgpuProbeState h_st{};
    unsigned active_mid_blks = kMidBlocks;
#if TPOW_MID16
    if (kMidBlocks16 == 16u && run_smid_wave(kMidBlocks16, kSideBlocks16, h_st)) {
        S.use_mid16 = true;
        active_mid_blks = kMidBlocks16;
    } else
#endif
    {
        (void)cudaGetLastError();
        if (!run_smid_wave(kMidBlocks, kSideBlocks, h_st)) {
            (void)cudaGetLastError();
            return;
        }
    }

    tpow_ugpu::ugpu_pick_reps_kernel<<<1, 32, 0, S.stream>>>(d_st);
    tpow_ugpu::ugpu_warm_tlb_132_kernel<<<132, 256, tpow_ugpu::kUgpuChaseSmem, S.stream>>>(d_ring, d_st);
    for (uint32_t pass = 0; pass < 3u; ++pass) {
        if (cudaMemsetAsync(d_st, 0, 4u * sizeof(uint32_t), S.stream) != cudaSuccess) {
            (void)cudaGetLastError();
            return;
        }
        tpow_ugpu::ugpu_flush_l2_kernel<<<3168, 256, 0, S.stream>>>(d_flush4, d_st);
        tpow_ugpu::ugpu_chase_mid_132_kernel<<<132, 384, tpow_ugpu::kUgpuChaseSmem, S.stream>>>(d_ring, d_st, pass);
    }

    uint32_t lcid_cand[8] = {0u, 1u, 2u, 3u, 4u, 5u, 6u, 7u};
    if (cudaMemcpyAsync(&h_st, d_st, sizeof(h_st), cudaMemcpyDeviceToHost, S.stream) == cudaSuccess &&
        cudaStreamSynchronize(S.stream) == cudaSuccess &&
        tpow_ugpu::solve_ugpu_lcid_from_probe(h_st, lcid_cand, tpow_ugpu::kUgpuChaseSteps, active_mid_blks)) {
        (void)cudaMemcpyToSymbol(c_ugpu_main_lcid, lcid_cand, sizeof(lcid_cand));
    }
    (void)cudaStreamSynchronize(S.stream);
    (void)cudaGetLastError();
}
#endif

int launch_bundle(int slot, unsigned valid, bool record_pre_tail_l4 = false, bool wait_hidden_model = false) {
#if TPOW_GRID_GRAPHS
    if (!record_pre_tail_l4 && valid == kBatchUnits) {
        if (!wait_hidden_model && S.has_bundle_graphs) {
            CK(cudaGraphLaunch(S.bundle_graph[slot], S.stream));
            return 0;
        }
        if (wait_hidden_model && slot == 0 && S.has_bundle0_hidden_graph) {
            if (emit_embed_op(0, kBatchUnits, false, true) != 0) return -1;
            CK(cudaGraphLaunch(S.bundle0_hidden_graph, S.stream));
            return 0;
        }
    }
#endif
    return emit_bundle_ops(slot, valid, false, record_pre_tail_l4, wait_hidden_model);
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
    CK(cudaStreamCreateWithPriority(&S.h2d, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.model_st, cudaStreamNonBlocking, least_prio));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    constexpr size_t kPermLayers = (TPOW_PARC4_4096 && TPOW_W0_PERM) ? 5u : 4u;
    CK(cudaMalloc(&S.perm, kPermLayers * 4096u * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_graph_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestLaunchSmem));
    CK(cudaMallocHost(&S.h_in, 4 * sizeof(BatchInput)));
    for (int slot = 0; slot < kSlots; ++slot) {
        CK(cudaMalloc(&S.d_in[slot], sizeof(BatchInput)));
#if !TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[slot], size_t(kBatchUnits) * 1024));
#endif
        CK(cudaEventCreateWithFlags(&S.prepared[slot], cudaEventDisableTiming));
        CK(cudaMallocHost(&S.hdig[slot], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[slot], cudaEventDisableTiming | cudaEventBlockingSync));
        CK(cudaEventCreateWithFlags(&S.pre_tail_l4[slot], cudaEventDisableTiming | cudaEventBlockingSync));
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
    CK(cudaEventCreateWithFlags(&S.raw_model_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.w0_perm_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.hidden_model_ready, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM,  kMidN>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kMidM,  kMidN>,  cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, false, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, false, false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true,  false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kSideM, kSideN, true,  false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM,  kMidN,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kMidM,  kMidN,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM,  kMidN,  false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kMidM,  kMidN,  false, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM,  kMidN,  true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true,  kMidM,  kMidN,  true,  true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA Cluster<2,8,1> support; fall back cleanly to portable 8-CTA Cluster<2,4,1>.
    S.use_cluster16 = false;
    S.use_mid16 = false;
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

    // Prepare warm model + BatchInput first so discover_ugpu_cluster_map() can prime CWD with an exact
    // 66-pair embed_panel_v4 launch and hardware-verify c_ugpu_main_lcid on actual L1 subgrids, and then
    // the 396u 6-layer warmup + amx::check(68u) bit-exactly validates the installed c_ugpu_main_lcid map!
    constexpr unsigned kWarmUnits = TPOW_FINE_TAIL ? 396u : 792u;
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    if (prepare_batch(xmid, dmid, 0, kWarmUnits, 0, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_UGPU_LOCAL
    discover_ugpu_cluster_map();
#endif
    CK(cudaMemsetAsync(S.part, 0, size_t(kBatchUnits) * 2048u, S.stream));
    if (emit_bundle_ops(0, kWarmUnits, false) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        S.use_mid16 = false;
        CK(cudaMemsetAsync(S.part, 0, size_t(kWarmUnits) * 2048u, S.stream));
        if (prepare_batch(xmid, dmid, 0, kWarmUnits, 0, 0, S.stream) ||
            emit_bundle_ops(0, kWarmUnits, false)) return -1;
        CK(cudaStreamSynchronize(S.stream));
    }

#if TPOW_GRID_GRAPHS
    try_capture_bundle_graphs();
    if (!S.has_bundle_graphs && S.use_cluster16) {
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        S.use_mid16 = false;
        try_capture_bundle_graphs();
    }
#endif
#if TPOW_PARC4_4096
    try_capture_perm_graph();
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

    HostTail host;
    const bool assist = S.use_host && n_units >= 2ull * kBatchUnits;
    const bool vnni_host = assist && amx::is_vnni();
    const bool overlap_mm = (TPOW_MM_OVERLAP != 0) && (n_units >= kGridUnits);

    // Enqueue GPU make_model asynchronously first so the GPU begins executing immediately (~0 us idle gap)
    // while the CPU wakes VNNI worker threads and prepares Bundle 0; when overlap_mm is enabled, W1..W4
    // Dual-ParC4 + Par32-D4 + repack_hidden_sw128_4 + pack_w5s_perm run on S.model_st in Page 8 behind Bundle 0 embed.
    if (make_model(sw, S.stream, overlap_mm)) return -1;
    bool hidden_wait_pending = overlap_mm;
    if (assist && !vnni_host && prepare_host_amx(sw)) return -1;
    if (assist) {
        amx::begin(seed, first_unit + n_units, n_units);
        if (vnni_host) {
            amx::launch(S.host_model);
            host.running = true;
        }
    }

    struct PendingBatch { uint64_t first; unsigned valid; bool has_pre_tail_l4; };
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
#if TPOW_LATE_JOIN
                if (n_pend == 1) {
                    const int inflight_slot = int((b - 1u) & 1u);
                    if (pending[inflight_slot].has_pre_tail_l4) {
                        CK(cudaEventSynchronize(S.pre_tail_l4[inflight_slot]));
                        pending[inflight_slot].has_pre_tail_l4 = false;
                    }
                }
#endif
                const unsigned done = host.finish();
                const uint64_t rem = n_units - cur;
                suffix = done > rem ? unsigned(rem) : done;
                gpu_limit = n_units - suffix;
                if (cur >= gpu_limit) continue;
                valid = pick_valid(gpu_limit - cur);
            }

            const int slot = int(b & 1u);
            const uint64_t first = first_unit + cur;
            const bool rec_l4 = (TPOW_LATE_JOIN != 0) && host.running && vnni_host && (valid < kBatchUnits);
            if (prepare_batch(xmid, dmid, first, valid, int(b & 3u), slot, S.h2d)) return -1;
            CK(cudaStreamWaitEvent(S.stream, S.prepared[slot], 0));
            if (launch_bundle(slot, valid, rec_l4, hidden_wait_pending)) return -1;
            hidden_wait_pending = false;
            CK(cudaEventRecord(S.done[slot], S.stream));

            if (assist && !vnni_host && b == 0) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }

            pending[slot] = {first, valid, rec_l4};
            ++n_pend;
            cur += valid;
            ++b;
        }
    }

    if (hidden_wait_pending) {
        CK(cudaEventSynchronize(S.hidden_model_ready));
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
