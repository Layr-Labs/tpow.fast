// Derived from akki-rock05 b0c27db4 and 40c1092c, dadon dadd2447,
// newjordan 29e99a41 and 0x471 754938a1. See memory/dependencies.json.
// TPoW-v1 Hopper sm_90a solver:
// - Three warpgroups per CTA. Four stationary-W strips span the main, mid and side grids.
// - Preswizzled 128-byte panels for linear TMA multicast, direct STG.E.128.CS epilogue
// - Shared W5 fragment and one 8 KiB reduction per group in the fused projection
// - Precomputed 11-round PrgMidstate & 10-round DigestMidstate + overlapped AMX model transfer
// - BlockingSync (<= 0.02 CPU cores) + CUDA 12.x/13.x versioned driver entry point (cuTensorMapEncodeTiled v12000)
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
#include "dual_model.cuh"
#include "wire_layout.h"
#include "schedule.cuh"

#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1    // 1: per-grid CUDA graphs (embed + L1..L4/head), direct-launch fallback (from e0cda4e7)
#endif
#include "embed_panel_v4.cuh"

#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1    // 1: prefetch the tile's 8 KiB W5 fragment slice into L1 during the mainloop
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

using tpow::mma_64x256x32;
using tpow::pack_top;
using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * kGridUnits;
constexpr int kBuffers = 2;
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    // K-major, 128 B swizzle, eight rows between core matrices. Offsets in units of 16 B.
    return wire::descriptor_high<128>() | (1ull << 16) | (start >> 4);
}

// Fold -kOffset into the bias before multiplying by Q_MUL. This keeps most
// intermediate dot products positive without changing any output bit.
constexpr uint32_t kOffset = amx::kHiddenOffset;
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched, uint32_t* next) {
    int tid = threadIdx.x;
    int r = tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (g == 0 && j < 4) ? prefetched[j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            int channel = col + g * 64;
            int8_t* dst = y + act_offset_tile(unsigned(channel) >> 7, row) + (r & ~63) * 128u
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
            tpow::store_top16(dst, v[i]);
        }
    }
}

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

template<int M, int N, int Senders>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    int lane = threadIdx.x % 128;
    const unsigned rank = blockIdx.x % (M * N);
    if (lane >= 32) return;
    // A group can finish slot 1 while another still reads slot 0.
    // Count their first warps independently per slot, then signal peers once.
    const unsigned gate = 6 + slot;
    if (threadIdx.x >= 128) {
        asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
        return;
    }
    asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
    if (Multicast<M, N, Senders>::release_to(rank, lane, slot)) {
        unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
        asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
    }
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;   // Shared W5 slice arrival
constexpr int kSmem = kHeadBarOffset + 32;

// Project the last hidden tile in registers, then add one 8 KiB slab per warpgroup.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, const uint32_t* bias,
                                                 uint32_t* __restrict__ part, unsigned stage,
                                                 unsigned hbar, int parity, int wg) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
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
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3], descriptor(bsm + (kc / 4) * 4096 + (kc % 4) * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    const unsigned slab = stage + warp * 2048;
    #pragma unroll
    for (int n = 0; n < 4; ++n) {
        asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(slab + (n * 32 + lane) * 16), "r"(h[4 * n]), "r"(h[4 * n + 1]),
                        "r"(h[4 * n + 2]), "r"(h[4 * n + 3]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
    if (tid % 128 == 0) {
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
    }
    __syncwarp();
}

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false, int Senders = N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint8_t* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    const unsigned steps=Full ? kTilesPerBlock : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    using Routes = Multicast<M, N, Senders>;
    const unsigned rank = blockIdx.x % (M * N);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(Routes::readers(rank, s)));
        }
        if constexpr (HEAD)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    // Only lanes 0..M*N-1 of warp zero send remote releases. Never map
    // an out-of-cluster rank, even on the other lanes.
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, tid % (M * N)) : empty;
    const unsigned bid = blockIdx.x + ((M == 2 && N == 4 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
    const bool producer = tid < 32 && elected;
    // Both cache policies are independent of the tile and K panel.
    uint64_t x_policy = 0, w_policy = 0;
    if (producer) {
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(x_policy));
        asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w_policy));
    }
    auto issue = [&](unsigned it, unsigned t, const Tile& active) {
        if (producer && it < steps) {
            const auto tile = issue_tile<M, N>(active, bid, it, t, steps);
            const auto tx = transfer<HEAD>(tile, it, t);
            const unsigned col = tile.col * 256;
            const unsigned s = t % kStages;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            // Never skip the wait on retained operands. For a skipped peer copy,
            // preissuing t+1 waits for that peer's release of t-1, which follows
            // its own issue of t. This orders the next empty-barrier phase.
            if (it != 0 || t >= kStages) wait_empty(empty + 8 * s, 1 ^ ((t / kStages) & 1));
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const unsigned r = rank % M, c = rank / M;
            if (tx.x && Routes::sends_x(rank, s)) {
                uint64_t activation = x_policy;
                if constexpr (TPOW_X_HINT) {
                    if (!tile.x_evict_first)
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
                }
                const int8_t* input = x + act_offset_tile(tx.panel, tile.row);
                const unsigned panel = Routes::panel(rank), off = Routes::offset(rank);
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + panel * kPanelBytes + off), "l"(input + panel * kActStride + off),
                                "r"(bar), "h"(uint16_t(Routes::x_mask(rank))),
                                "l"(activation), "n"(Routes::bytes) : "memory");
            }
            if (tx.w) {
                #pragma unroll
                for (unsigned p = r; p < 2; p += M) {
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                    unsigned b = dst + p * kPanelBytes + kXBytes;
                    if constexpr (M == 1) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(b), "l"(src), "r"(bar), "l"(w_policy) : "memory");
                    } else {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3, %4;"
                                     :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(3u << (2 * c))), "l"(w_policy) : "memory");
                    }
                }
            }
        }
    };
    issue(0, 0, {});

    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t x_high = wire::descriptor_high<64>();
    constexpr uint64_t w_high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const auto tile = tile_at<M, N>(bid, iter, steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = HEAD ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
        uint2 first_bias[4]{};
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
            issue(iter + (t + 1) / 16, (t + 1) % 16, tile);
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                unsigned slab = (s * kStageBytes + (i ^ int(HEAD)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    mma_64x256x32(x_high | (ax + slab + wire::mma_step<64, 64>(j)),
                                  w_high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)),
                                  c, true, std::make_index_sequence<128>{});
                }
                // The projection needs separate K128 commits for its scratch handoff.
                if constexpr (kGroupsPerStage<HEAD> == 2) cute::warpgroup_commit_batch();
            }
            if constexpr (kGroupsPerStage<HEAD> == 1) cute::warpgroup_commit_batch();
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            // WG2 submits an even/odd pair together. Leave only the odd
            // stage pending before returning the even slot to the producer.
            if (wg == 2) {
                if (!(t & 1)) continue;
                cute::warpgroup_wait<kGroupsPerStage<HEAD>>();
                release_stage<M, N, Senders>(release, 0);
            }
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                // Use the L1-prefetched projection and distribute exactly 8 KiB
                // over the 128 lanes that retired this A slab.
                const auto* src5 = w5p + size_t(col) * 32;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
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
            if (!HEAD && t == 15) {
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
            // HEAD: keep the last stage (s == 1) owned through the epilogue; its A rows stage the partials.
            if (!HEAD || t != 15) release_stage<M, N, Senders>(release, s);
#if TPOW_W5_PREFETCH
            if (HEAD && t == 12 && tile.load_bias) {
                const auto* pf = w5p + size_t(col) * 32 + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
            head_epilogue_wg(c, row, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
            // Only the first warp releases the stage. Its leader waited for the bulk read.
            release_stage<M, N, Senders>(release, 1);
        } else {
            epilogue(c, tile.row, col, tile_bias, y, first_bias, next);
        }
    }
    if constexpr (HEAD) {
        if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// The following permutation, repacking kernels and model preprocessing come from
// 0x471 754938a1-adc3-40a6-beee-67c9b91812ac, with canonical GPU model storage.
// Ordering from dadon dadd2447-6a39-4f0b-a4e6-25a09dc3a398.
// Batch all 16 independent groups. Read canonical PRG rows directly.
// Applying a common K permutation to both operands leaves Hamming invariant.
__global__ void __launch_bounds__(128)
bmma_dist1024_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    const auto tile = wire::distance_tile(blockIdx.x, blockIdx.y);
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // 4 layers x 4 independent groups
    const int g0 = grp * 1024;
    const int row0 = tile.row * 64, col0 = tile.col * 64;
    int acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            int idx = tid + i * 128;
            int r = idx >> 3, c = idx & 7;
            const uint4 a = wp[size_t(g0+row0+r)*256u+p*8+c];
            reinterpret_cast<uint4*>(sA[r])[c] = a;
            reinterpret_cast<uint4*>(sB[r])[c] = row0 == col0 ? a : wp[size_t(g0+col0+r)*256u+p*8+c];
        }
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < 4; ++k) {
            int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br][kw];
                b1[nj] = sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                int ar = wy * 32 + mi * 16 + g;
                uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw], a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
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
        __syncthreads();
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
            int r0 = row0 + wy * 32 + mi * 16 + g;
            int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            // A diagonal tile already computes both orientations.
            #pragma unroll
            for (int i = 0; i < 4; ++i) {
                const int r = r0 + (i / 2) * 8, c = c0 + i % 2;
                const uint8_t value = q8(acc[mi][nj][i]);
                dst[r * 1024 + c] = value;
                if (row0 != col0) dst[c * 1024 + r] = value;
            }
        }
    }
}

__global__ void __launch_bounds__(64)
chain1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0;
    int cur = 0;
    for (int t = 0; t < 1024; ++t) {
        if ((cur >> 4) == tid) {
            perm[g0 + t] = uint16_t((g0 & 4095) + cur);
            used |= uint16_t(1u << (cur & 15));
        }
        if (t == 1023) break;
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
            uint4 v = reinterpret_cast<const uint4*>(dgrp + size_t(cur) * 1024u)[tid];
            uint32_t words[4] = {v.x, v.y, v.z, v.w};
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = words[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        uint32_t d = (ww >> (b * 8)) & 255u;
                        best = min(best, (d << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_best[t & 1][warp] = best;
        __syncthreads();
        cur = int(min(s_best[t & 1][0], s_best[t & 1][1]) & 1023u);
    }
}

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
    const int layer = blockIdx.y; // 0..3 -> W1..W4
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
    if (tid == 0) dst_b[t] = raw_b[src_row];
    __syncthreads();

    uint32_t out_words[4] = {};
    #pragma unroll
    for (unsigned i = 0; i < 16; ++i) {
        const unsigned k = wire::logical(tid * 16 + i);
        out_words[i / 4] |= uint32_t(s_row[P_in ? P_in[k] : k]) << ((i % 4) * 8);
    }
    *reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t, tid * 16)) =
        make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
}

// Swizzled W5 slices for the RS-WGMMA head, un-permuting L4's output channels via P4 so L5 remains canonical.
__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
}

// Head requant (bias5 * Q_MUL pre-folded) + SHA-256 digest over the reduced L5 partials.
// Each group of 128 producers reads one digest at a time. Only the
// first kDigestUnits threads continue into the serial SHA compression chain.
constexpr int kDigestThreads = 512;
constexpr int kDigestUnits = 128;
// Digest vectorization adapted from 4d577876-d770-4578-81dd-95222ae6c7e1.
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    const uint32_t cnt = units - u0 < kDigestUnits ? units - u0 : kDigestUnits;
    const unsigned tid = threadIdx.x;
    // Each producer owns the same pair of head columns in every loop iteration.
    static_assert(kDigestThreads % 128 == 0);
    const unsigned col = ((tid >> 5) & 3) * 8 + (tid & 3) * 2;
    const unsigned row = (tid >> 2) & 7;
    const uint32_t bx = b5[col], by = b5[col + 1];
    // Reverse each pair and exchange the two halfwords to form a SHA word.
    const unsigned pair = ((row * 32 + col) / 2) ^ 1u;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0) * 128u;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        uint4 v = src[i];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[i >> 7][0]);
        y[pair] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0037));
        y[pair + 128] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0037));
    }
    __syncthreads();
    if (uint32_t(tid) < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid<true>(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    bool use_host = false;
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr;

    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t side_mid = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
    cudaStream_t aux = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t model_ready = nullptr;
    cudaEvent_t prepared[kBuffers] = {}, partials_ready[kBuffers] = {};
    bool use_cluster16 = false;
    tpow_embed_v4::CachedEmbedPanelV4Op embed_op{};
    bool has_grid_graphs = false;
    cudaGraphExec_t grid_graph[kBuffers][kBundle] = {};
    LayerDev layers[6];
    int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;      // 16 x 1024 x 1024 clipped distances
    uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
    uint8_t* w5p = nullptr;     // 16 swizzled W5 slices, 8 KiB each
    tpow_embed_v4::EmbedInput* x0[kBuffers] = {};
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* hdig[kBuffers] = {};
    cudaEvent_t done[kBuffers] = {};
} S;

__global__ void __launch_bounds__(256)
expand_model_kernel(PrgMidstate mw, PrgMidstate mb, unsigned stripes, unsigned blocks, unsigned out,
                    uint32_t offset, uint32_t* weights, uint32_t* bias, uint32_t* packed, uint32_t* cpu_bias) {
    amx::expand_block(mw, mb, blockIdx.x * blockDim.x + threadIdx.x, stripes, blocks, out,
                      offset, weights, bias, packed, cpu_bias);
}

int make_model(const SeedWords& sw, bool assist) {
    cudaStream_t st = S.stream;
    for (int l = 0; l < 6; ++l) {
        const LayerDev& layer = S.layers[l];
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const bool hidden_layer = l > 0 && l < 5;
        int8_t* w = hidden_layer ? S.raw_w + size_t(l - 1) * in * out : layer.w;
        uint32_t* b = hidden_layer ? S.raw_b + size_t(l - 1) * out : layer.b;
        const unsigned blocks = in * out / 32;
        expand_model_kernel<<<(blocks + out / 8 + 255) / 256, 256, 0, st>>>(
            tpow::make_prg_midstate(sw, tpow::stream_w(l)),
            tpow::make_prg_midstate(sw, tpow::stream_b(l)),
            in / 32, blocks, out, hidden_layer ? kOffset : 0u,
            reinterpret_cast<uint32_t*>(w), b,
            assist ? reinterpret_cast<uint32_t*>(S.device_model->w + amx::start(l)) : nullptr,
            assist ? S.device_model->b + l * amx::width : nullptr);
        CK(cudaGetLastError());
    }
    // Only the AMX copy crosses streams. Publish its independent allocation
    // before channel ordering so the transfer can overlap GPU preprocessing.
    if (assist) {
        CK(cudaEventRecord(S.model_ready, st));
        CK(cudaStreamWaitEvent(S.aux, S.model_ready, 0));
        CK(cudaMemcpyAsync(S.host_model, S.device_model, sizeof(amx::Model),
                           cudaMemcpyDeviceToHost, S.aux));
        CK(cudaEventRecord(S.host_ready, S.aux));
    }

    const dim3 distance_grid(wire::kDistanceTiles + 1, wire::kDistanceTiles / 2, 16);
    bmma_dist1024_u8<<<distance_grid, 128, 0, st>>>(S.raw_w, S.dist);
    chain1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
    CK(cudaGetLastError());
    return 0;
}

// One 202,752-row grid: embed, L1..L3, fused L4+L5 head partials into part[g * kGridUnits ...].
template<bool Full>
int specialized_grid(int buf, int g, unsigned steps=kTilesPerBlock) {
    const unsigned off = unsigned(g) * kGridUnits;
    if (S.embed_op.run(S.stream, S.x0[buf], g * kRows, steps * kRowsPerStep) != 0) return -1;
    for (int j = 0; j < 4; ++j) {
        CK(cudaEventRecord(S.input_ready, S.stream));
        CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
        CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
        const bool head = j == 3;
        int8_t* y = S.act[1 - (j & 1)];
        uint32_t* part = S.part[buf] + size_t(off) * 512u;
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
        auto mainK = S.use_cluster16 ? (head ? hidden<Full, 2, 8, true> : hidden<Full, 2, 8, false>)
                                     : (head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>);
        CK(cudaLaunchKernelEx(&cfg, mainK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint8_t*)S.w5p, part, steps));
        // Admit the middle cluster before the pairs. Join all grids before the next layer.
        CK(cudaStreamWaitEvent(S.side_mid, S.launched, 0));
        cudaLaunchAttribute mattr = attr;
        mattr.val.launchCompletionEvent.event = S.mid_launched;
        cudaLaunchConfig_t mcfg = cfg;
        mcfg.gridDim = kMidBlocks;
        mcfg.stream = S.side_mid;
        mcfg.attrs = &mattr;
        auto midK = head ? hidden<Full, 2, 4, true> : hidden<Full, 2, 4, false>;
        CK(cudaLaunchKernelEx(&mcfg, midK, S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y,
                              (const uint8_t*)S.w5p, part, steps));
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
        auto sideK = head ? hidden<Full, 1, 2, true> : hidden<Full, 1, 2, false>;
        sideK<<<kSideBlocks, 384, kSmem, S.side>>>(
            S.act[j & 1], S.layers[j + 1].w, S.layers[j + 1].b, y, S.w5p, part, steps);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.side_done, S.side));
        CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
        CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    }
    return 0;
}

int run_grid(int buf, int g, unsigned steps=kTilesPerBlock) {
    return steps==kTilesPerBlock ? specialized_grid<true>(buf,g,kTilesPerBlock)
                                  : specialized_grid<false>(buf,g,steps);
}

#if TPOW_GRID_GRAPHS
void destroy_grid_graphs() {
    for (auto& bundle : S.grid_graph) {
        for (auto& ge : bundle) {
            if (ge) cudaGraphExecDestroy(ge);
            ge = nullptr;
        }
    }
    S.has_grid_graphs = false;
}

bool capture_grid(int buf, int g) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = run_grid(buf, g) == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    auto& ge = S.grid_graph[buf][g];
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok && cudaGraphUpload(ge, S.stream) == cudaSuccess;
}

void try_capture_grid_graphs() {
    // Both the input descriptor pointer and the reduction destination are captured by
    // value. Never launch a graph against the opposite buffer's pointers.
    for (int buf = 0; buf < kBuffers; ++buf) {
        for (int g = 0; g < kBundle; ++g) {
            if (!capture_grid(buf, g)) {
                (void)cudaStreamSynchronize(S.stream);
                (void)cudaGetLastError();
                destroy_grid_graphs();
                return;
            }
        }
    }
    S.has_grid_graphs = true;
}
#endif

bool allocate_host_model() {
    if (!amx::supported()) return false;
    return cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
           cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
           cudaEventCreateWithFlags(&S.model_ready, cudaEventDisableTiming) == cudaSuccess &&
           cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
               == cudaSuccess;
}

struct HostTail {
    bool running = false;
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        return amx::join();
    }
};

int prepare_batch(const PrgMidstate& xmid, uint64_t first, unsigned valid, int buf, cudaStream_t st) {
    // The embed producer zero-fills unused rows without advancing the PRG counter.
    tpow_embed_v4::init_input<<<1, 1, 0, st>>>(
        S.x0[buf], xmid, first * 32u, valid * 32u);
    CK(cudaGetLastError());
    const unsigned padded = padded_units(valid);
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(padded) * 2048u, st));
    CK(cudaEventRecord(S.prepared[buf], st));
    return 0;
}

int run_grids(int buf, unsigned valid) {
    for (int g = 0; unsigned(g) * kGridUnits < valid; ++g) {
        const unsigned left = valid - unsigned(g) * kGridUnits;
        if (left < kGridUnits) {
            if (run_grid(buf, g, padded_units(left) / kUnitsPerStep)) return -1;
            continue;
        }
#if TPOW_GRID_GRAPHS
        // Model preparation and all grid launches are ordered on S.stream.
        if (S.has_grid_graphs) {
            CK(cudaGraphLaunch(S.grid_graph[buf][g], S.stream));
            continue;
        }
#endif
        if (run_grid(buf, g)) return -1;
    }
    return 0;
}

int digest_batch(const DigestMidstate& dmid, uint64_t first, unsigned valid, int slot, cudaStream_t st) {
    head_digest_kernel<<<(valid + kDigestUnits - 1) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
        dmid, first, valid, S.part[slot], S.layers[5].b, S.hdig[slot]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.done[slot], st));
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    const tpow_params_t& p = *params;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    CK(cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync));
    CK(cudaSetDevice(0));
    int least_prio = 0, greatest_prio = 0;
    CK(cudaDeviceGetStreamPriorityRange(&least_prio, &greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        CK(cudaMalloc(&L.w, size_t(amx::out_width(l)) * amx::in_width(l)));
        CK(cudaMalloc(&L.b, size_t(amx::out_width(l)) * sizeof(uint32_t)));
    }
    CK(cudaMalloc(&S.raw_w, size_t(4) * amx::width * amx::width));
    CK(cudaMalloc(&S.raw_b, size_t(4) * amx::width * sizeof(uint32_t)));
    CK(cudaMalloc(&S.dist,size_t(16)*1024*1024*sizeof(uint8_t)));
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
    for (int buf = 0; buf < kBuffers; ++buf) {
        CK(cudaMalloc(&S.x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
        CK(cudaMalloc(&S.part[buf], size_t(kBatchUnits) * 2048));
        CK(cudaMallocHost(&S.hdig[buf], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.done[buf], cudaEventDisableTiming | cudaEventBlockingSync));
        CK(cudaEventCreateWithFlags(&S.prepared[buf], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.partials_ready[buf], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.w5p, size_t(4096) * 32));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(hidden<false, 1, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 1, 2>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 1, 2, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 1, 2, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, 2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, 2, 4, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, 2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<false, 2, 8, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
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
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<true, 2, 8>, &probe_cfg) == cudaSuccess &&
            num_clusters >= (kMainBlocks / 16)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    // Warm up kernels and initialize padding rows with a disposable seed.
    // A failed 16-block launch falls back to the portable 8-block cluster.
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        if (S.embed_op.init(S.layers[0].w, S.layers[0].b, S.act[0], sm_count) != 0) return -1;
    }
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    const auto xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    const bool check_host = allocate_host_model();
    if (!check_host) (void)cudaGetLastError();
    if (make_model(sw, check_host)) return -1;
    if (prepare_batch(xmid, 0, kBatchUnits, 0, S.stream)) return -1;
    if (run_grids(0, kBatchUnits) != 0 || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (prepare_batch(xmid, 0, kBatchUnits, 0, S.stream) || run_grids(0, kBatchUnits)) return -1;
    }
    if (digest_batch(dmid, 0, kBatchUnits, 0, S.stream)) return -1;
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
    if (S.has_grid_graphs && (cudaGraphLaunch(S.grid_graph[0][0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
    }
#endif
    if (check_host) {
        CK(cudaEventSynchronize(S.host_ready));
        S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
    }
    if (!S.use_host) {
        if (S.model_ready) (void)cudaEventDestroy(S.model_ready);
        if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
        if (S.host_model) (void)cudaFreeHost(S.host_model);
        if (S.device_model) (void)cudaFree(S.device_model);
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit > limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    const auto xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    HostTail host;
    const bool assist=S.use_host && n_units>=4*kBatchUnits;
    if (assist) amx::begin(seed,first_unit+n_units,n_units);
    unsigned suffix=0;
    uint64_t gpu_units=n_units;
    uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    auto count = [&](uint64_t b) {
        uint64_t left = gpu_units - b * kBatchUnits;
        return left < kBatchUnits ? unsigned(left) : unsigned(kBatchUnits);
    };
    // Prepare input on aux while the model is built on the high-priority stream.
    if (prepare_batch(xmid, first_unit, count(0), 0, S.aux)) return -1;
    if (make_model(sw, assist)) return -1;

    for (uint64_t b = 0; b <= n_batches; ++b) {
        // A prepared but unlaunched last batch may shrink. Launches that
        // already own GPU output are never shortened retrospectively.
        if (host.running && b<n_batches) {
            const uint64_t left=n_units-b*kBatchUnits;
            if (left<=kBatchUnits+amx::max_units && left<=kBatchUnits+amx::completed()) {
                const unsigned done=host.finish();
                suffix=done>left ? unsigned(left) : done;
                gpu_units=n_units-suffix;
                n_batches=b+(gpu_units>b*kBatchUnits);
            }
        }
        if (b < n_batches) {
            const uint64_t first = first_unit + b * kBatchUnits;
            const int buf = int(b & 1);
            const unsigned valid = count(b);
            CK(cudaStreamWaitEvent(S.stream, S.prepared[buf], 0));
            if (run_grids(buf, valid)) return -1;
            if (assist && !b) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running=true;
            }
            CK(cudaEventRecord(S.partials_ready[buf], S.stream));
            // FIFO on aux: digest(b-1) -> prepare(b+1) -> digest(b).
            // Publish the next input BEFORE waiting on this bundle's head.
            // This also protects slot reuse without an extra host sync.
            if (b + 1 < n_batches && prepare_batch(xmid, first + kBatchUnits, count(b + 1), buf ^ 1, S.aux))
                return -1;
            CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
            if (digest_batch(dmid, first, valid, buf, S.aux)) return -1;
        }
        // Drain one iteration late. Host slot b-1 is consumed before digest b+1
        // can be submitted, including the single-bundle and short-tail cases.
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            if(host.running) amx::observe(n_units,(pb+1)*kBatchUnits,kBatchUnits,kGridUnits);
            const unsigned k = count(pb);
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
