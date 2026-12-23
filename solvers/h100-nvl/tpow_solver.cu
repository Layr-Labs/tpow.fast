// Pipeline and setup from dadon, PR 880. Fixed peer return from 0x471.
// Adapted from akki-rock05 b0c27db4 (4730f27c098) and dadon dadd2447.
// Parent jd29i with dadon dadd2447 N ordering in parallel.
// Based on our 40c1092c-fcce-46cb-8f6f-16e1210fe09f.
// Starting point newjordan 29e99a41. Retire one 128-wide operand group before
// launching the shared W5 load. The other group stays in flight.
// Adapted from newjordan 29e99a41-ccbc-4bf0-b7ba-69a4b1938702 with 0x471 754938a1 channel permutations.
// Based on newjordan 29e99a41-ccbc-4bf0-b7ba-69a4b1938702 (eba83aab).
// Keep the dual-buffer preparation and digest protocol. A dedicated embedding
// warpgroup expands X directly into both CTAs' shared slots.
// TPoW-v1 Hopper sm_90a solver:
// - Three warpgroups per CTA. Four stationary-W strips span the main, mid and side grids.
// - Preswizzled 128-byte panels for linear TMA multicast, direct STG.E.128.CS epilogue
// - Shared W5 fragment and one 8 KiB reduction per group in the fused projection
// - Precomputed 11-round PrgMidstate & 10-round DigestMidstate + async aux-stream weight PRG overlap
// - BlockingSync (<= 0.02 CPU cores) + CUDA 12.x/13.x versioned driver entry point (cuTensorMapEncodeTiled v12000)
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>
#include <cute/arch/mma_sm90_gmma.hpp>

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <utility>
#if defined(__linux__)
#include <sys/mman.h>
#endif

#include "tpow_solver.h"
#include "amx.h"
#include "tpow_device.cuh"
#include "wire_layout.h"
#include "schedule.cuh"

#ifndef TPOW_AUX_OVERLAP
#define TPOW_AUX_OVERLAP 1
#endif
#ifndef TPOW_W0_PERM
#define TPOW_W0_PERM 4096     // 4096/2048/1024: W0 channel permutation group size (0: off); folded into W1 in_perm
#endif
#ifndef TPOW_W0_PARC4
#define TPOW_W0_PARC4 1       // 1: Dual-ParC4 global W0 quad packing (graph-captured on S.aux during W1..W4 BMMA)
#endif
#ifndef TPOW_W0_ROUNDS
#define TPOW_W0_ROUNDS 6      // Dual-ParC4 rounds for W0 (6 rounds, REF_RD=0 -> fast overlap behind W1..W4 BMMA)
#endif
#ifndef TPOW_W0_D4_SUBG
#define TPOW_W0_D4_SUBG 1024  // 1024/512: single-launch silicon-calibrated D4 chainer; 0: Par32-D4; -1: quads only
#endif
#ifndef TPOW_EMBED_V4
#define TPOW_EMBED_V4 1       // 1: 128x256x64 embed with resident W0 panels (adapted from e0cda4e7)
#endif
#ifndef TPOW_GRID_GRAPHS
#define TPOW_GRID_GRAPHS 1    // 1: per-grid CUDA graphs (embed + L1..L4/head), direct-launch fallback (from e0cda4e7)
#endif
#ifndef TPOW_HEAD_RED
#define TPOW_HEAD_RED 0       // 1: per-element red.global.add (no smem staging, no deferred release)
#endif
#ifndef TPOW_W5_PREFETCH
#define TPOW_W5_PREFETCH 1    // 1: prefetch the tile's 8 KiB W5 fragment slice into L1 during the mainloop
#endif
#ifndef TPOW_HEAD_WGMMA
#define TPOW_HEAD_WGMMA (!TPOW_HEAD_RED) // 1: head via async wgmma m64n32k32 RS (B = swizzled W5 slice bulk-copied to smem)
#endif
#ifndef TPOW_HEAD_OPT
#define TPOW_HEAD_OPT 1       // 1: 2-batch RS-WGMMA + first_bias preload + zero-spill next[128]=kOffset carry in L4+head
#endif
#ifndef TPOW_HEAD_REDG
#define TPOW_HEAD_REDG 1      // 1: 1x8 RS-WGMMA + immediate release_stage(1) + 8x paired REDG.E.ADD.EF.64; 0: UBLKRED fallback
#endif
// Wave #63 Super-Union 1-flag A/B macros:
#ifndef TPOW_BACK_NVL5D
#define TPOW_BACK_NVL5D 0     // 1: extend GH100 NVL 0x0ab000 5D TMA local-uGPU L2 placement to W3 & W4 (S.raw_w[32..64 MiB), both 32K + half 16K); 0: 1D UBLKCP W3/W4
#endif
#ifndef TPOW_NVL5D_L2P
#define TPOW_NVL5D_L2P 128    // 128: L2_128B (live proven); 64: L2_64B; 0: NONE (256 killed in PR #1119: -2.64T/+0.84W)
#endif
static_assert(TPOW_NVL5D_L2P == 0 || TPOW_NVL5D_L2P == 64 || TPOW_NVL5D_L2P == 128);
#ifndef TPOW_W0_COL_W1
#define TPOW_W0_COL_W1 1      // 1: P0 = KStep-OpenPath(D_col(W1)) (-302.4 bits/col W1 K+32, 0 N-loss, 0 ms setup on S.side); 0: W0-row fallback
#endif
#ifndef TPOW_JOINT_K
#define TPOW_JOINT_K 1        // 1: P1..P3 joint (row W_l + col W_{l+1}) K+32 exchange on W2..W4 (disjoint S.layers[2..4].w); 0: off
#endif
#ifndef TPOW_X_TMA128
#define TPOW_X_TMA128 1       // 1: 128x96 2D TMA for Main 4x4 X1..X4 multicasts; 0: 1D UBLKCP
#endif
#ifndef TPOW_X_TMA_L2P
#define TPOW_X_TMA_L2P 128    // 128: L2_128B; 64: L2_64B; 0: NONE
#endif
static_assert(TPOW_X_TMA_L2P == 0 || TPOW_X_TMA_L2P == 64 || TPOW_X_TMA_L2P == 128);
#ifndef TPOW_PREFINAL_GRAPH
#define TPOW_PREFINAL_GRAPH 1 // 1: CUDA graph capture for PreFinal (330 % K grids) + post-PreFinal-L34 +53 ms late join + repack_graph
#endif
#ifndef TPOW_LAZY_PART_ZERO
#define TPOW_LAZY_PART_ZERO 1 // 1: only zero S.part[0] up to next bundle's padded need (-1.54 GiB HBM3 writes/trial)
#endif
#ifndef TPOW_JIT_ZERO
#define TPOW_JIT_ZERO 0       // 0: direct partials (0a52f0c1: 1,311.584 TOPS / 365.49 W / 0.92912 T/MHz; frees 8 GPRs for 10 L3 bias pairs)
#endif
#ifndef TPOW_HOMED_Y2
#define TPOW_HOMED_Y2 1       // 1: K=39 fast-setup 128 MiB handle VMM-homed Y2 (7055ff16 + 4f9d842a) w/ dense fallback
#endif
#ifndef TPOW_LINEAR_BACK_2D
#define TPOW_LINEAR_BACK_2D 1 // 1: shared 2D 2048B-row TMA map for W3+W4 (e6ff8a96 + 1958a044) when !TPOW_BACK_NVL5D
#endif
#ifndef TPOW_SIDE_ROT
#define TPOW_SIDE_ROT 0u      // 0u: use 5D local-uGPU W2 TMA on front_side L2 & 2D W3 TMA on back_side L3 (matches 0a52f0c1/d5f90580/8fb7b4d1; -0.80 W vs 112u)
#endif
#ifndef TPOW_PRODUCER_NAP
#define TPOW_PRODUCER_NAP 0   // 0: spin-only y1/y3 writer waits (reverts v4 nap=1 regression; frees 1 GPR on L12 Main)
#endif
#ifndef TPOW_PART_HOME
#define TPOW_PART_HOME 0      // 0: keep S.part[0] across both L2 halves/all 12 HBM3 channels (68147a24 proved 1 lost -10 TOPS)
#endif
#ifndef TPOW_NEAR_X1
#define TPOW_NEAR_X1 1        // 1: home X1 (embed->L1) in uGPU_A near L2 (8 x 2 MiB pages, 3D strided TMA; +0.63 TOPS proven)
#endif
#ifndef TPOW_NEAR_Y1
#define TPOW_NEAR_Y1 0        // 0: keep dense Y1 (5c3d51c5 proved Y1 homing contends with W2/Y2 in uGPU_B L2)
#endif
#ifndef TPOW_L4_TILE_TURN
#define TPOW_L4_TILE_TURN 0   // 0: keep 0-spill 168R head_epilogue_wg_opt (41862121/f69f0803 showed no power-cap gain)
#endif
#if TPOW_PART_HOME && !TPOW_JIT_ZERO
#define TPOW_PART_HOME_ACTIVE 1
namespace tpow_part_home {
__constant__ uint32_t c_bits[32] = {};
__device__ __forceinline__ uint32_t* unit_ptr(uint32_t* base, uint32_t u) {
    const uint32_t slot = u >> 1u;
    const uint32_t pg = slot >> 8u;
    const uint32_t pbit = ((c_bits[pg >> 5u] >> (pg & 31u)) ^ __popc(slot & 0x55u)) & 1u;
    const uint32_t word_off = ((slot << 2u) | (pbit << 1u) | (u & 1u)) << 9u;
    return base + word_off;
}
__host__ __device__ __forceinline__ size_t clear_bytes(unsigned units) {
    return ((size_t(units) + 1ull) >> 1u) * 8192ull;
}
} // namespace tpow_part_home
#else
#define TPOW_PART_HOME_ACTIVE 0
namespace tpow_part_home {
__device__ __forceinline__ uint32_t* unit_ptr(uint32_t* base, uint32_t u) {
    return base + size_t(u) * 512u;
}
__host__ __device__ __forceinline__ size_t clear_bytes(unsigned units) {
    return size_t(units) * 2048ull;
}
} // namespace tpow_part_home
#endif
#ifndef TPOW_FRONT_Y1_PLAIN_NA
#define TPOW_FRONT_Y1_PLAIN_NA 0 // 0: keep L2::evict_first on Front L1 Y1 stores (5acd1b5c showed PlainNA lost -0.74 TOPS L3 on NVL)
#endif
#ifndef TPOW_BALANCED_H4_T15
#define TPOW_BALANCED_H4_T15 1 // 1: balanced 56+56 KiB 1-req/source L4 step-15 multicasts (c57040ff + 074f8acf)
#endif
#if TPOW_EMBED_V4
#if TPOW_HEAD_REDG
// Select the 32-bank conflict-free paired reader for DeferredDigest without modifying PR #1095 Stage-A embed_panel_v4.cuh.
// Inherits embed_panel_v4.cuh's STG.E.NA.128 single_digest and wait_parity sleep.
namespace tpow_embed_v4 {
struct DeferredDigest;
__device__ __forceinline__ void reduce_digest(DeferredDigest&, unsigned, unsigned,
                                              uint32_t (*)[132], unsigned);
}
#endif
#include "embed_panel_v4.cuh"
#if TPOW_HEAD_REDG
namespace tpow_embed_v4 {
__device__ __forceinline__ void reduce_digest(DeferredDigest& prev, unsigned run,
                                              unsigned phase, uint32_t (*sy)[132], unsigned lane) {
    static_assert(kRunUnits == 32 && kRunPeriod == 8);
    const unsigned begin = run * kRunUnits;
    const unsigned start = 4u * phase;
    uint64_t policy;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    const uint32_t packed_u = prev.input->packed_u;
    const uint32_t regular_u = prev.input->regular_u;
    if (begin + start + 4u <= packed_u) {
        const uint32_t* h8 = prev.head8 + size_t(begin + start) * 128u + lane;
        uint32_t vals[4];
        #pragma unroll
        for (unsigned j = 0; j < 4u; ++j) {
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                         : "=r"(vals[j]) : "l"(h8 + size_t(j) * 128u), "l"(policy) : "memory");
        }
        #pragma unroll
        for (unsigned j = 0; j < 4u; ++j) sy[start + j][lane] = vals[j];
    } else {
        const unsigned f = (lane & 7u) | ((lane & 24u) << 2) | ((lane & 96u) >> 2);
        const unsigned c = tpow_schedule::head_pair_col(f);
        const unsigned word = tpow_schedule::head_pair_word(f);
        const uint32_t b0 = prev.bias[c], b1 = prev.bias[c + 1];
        const uint32_t b2 = prev.bias[c + 2], b3 = prev.bias[c + 3];
        #pragma unroll
        for (unsigned j = 0; j < 4u; ++j) {
            const uint32_t gu = begin + start + j;
            if (gu < packed_u) {
                uint32_t val;
                asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                             : "=r"(val) : "l"(prev.head8 + size_t(gu) * 128u + lane), "l"(policy) : "memory");
                sy[start + j][lane] = val;
            } else {
                const uint32_t pu = (gu < regular_u) ? (gu % 192u) : gu;
                uint4* src = reinterpret_cast<uint4*>(prev.partials) + size_t(pu) * 128u + f;
                uint4 v;
                asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                             : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                             : "l"(src), "l"(policy) : "memory");
                if (regular_u == 0u) {
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                                 :: "l"(src), "r"(0u), "l"(policy) : "memory");
                }
                sy[start + j][word] = detail::pack_top(
                    v.x * kQMul + b0, v.y * kQMul + b1,
                    v.z * kQMul + b2, v.w * kQMul + b3);
            }
        }
    }
#else
    const unsigned f = (lane & 7u) | ((lane & 24u) << 2) | ((lane & 96u) >> 2);
    const unsigned c = tpow_schedule::head_pair_col(f);
    const unsigned word = tpow_schedule::head_pair_word(f);
    const uint32_t b0 = prev.bias[c], b1 = prev.bias[c + 1];
    const uint32_t b2 = prev.bias[c + 2], b3 = prev.bias[c + 3];
    // begin + start is always a multiple of 4, so pairs (0,1) and (2,3) each share one 4 KiB uGPU_A block.
    uint4* p0 = reinterpret_cast<uint4*>(tpow_part_home::unit_ptr(prev.partials, begin + start + 0u)) + f;
    uint4* p2 = reinterpret_cast<uint4*>(tpow_part_home::unit_ptr(prev.partials, begin + start + 2u)) + f;
    uint4* ptrs[4] = {p0, p0 + 128u, p2, p2 + 128u};
    uint4 readback[4];
    #pragma unroll
    for (unsigned j = 0; j < 4u; ++j) {
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(readback[j].x), "=r"(readback[j].y), "=r"(readback[j].z), "=r"(readback[j].w)
                     : "l"(ptrs[j]), "l"(policy) : "memory");
    }
    #pragma unroll
    for (unsigned j = 0; j < 4u; ++j) {
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                     :: "l"(ptrs[j]), "r"(0u), "l"(policy) : "memory");
        sy[start + j][word] = detail::pack_top(
            readback[j].x * kQMul + b0, readback[j].y * kQMul + b1,
            readback[j].z * kQMul + b2, readback[j].w * kQMul + b3);
    }
#endif
    if (phase + 1u != kRunPeriod) return;
    asm volatile("barrier.sync 8, 128;" ::: "memory");
    if (lane < kRunUnits) single_digest(prev.input, begin + lane, sy[lane], prev.result);
}
} // namespace tpow_embed_v4
#endif
#endif
#ifndef TPOW_HEAD_UBLK_OPT
#define TPOW_HEAD_UBLK_OPT 1  // 1: 1x8 RS-WGMMA + hybrid WG1/WG2 deferred UBLKRED drain + clean elected UBLKRED (0 REDG!)
#endif
#ifndef TPOW_HEAD_UBLK_DEFER
#define TPOW_HEAD_UBLK_DEFER 1 // 1: defer WG1 (after t=0 i=0) & WG2 (after t=0 i=1) wait_group.read+release_stage(1) behind t=0 IGMMA
#endif
#ifndef TPOW_W5_TMA
#define TPOW_W5_TMA 0         // 0: cool L1-resident 4x cp.async.ca W5 in sequential fallback (C751=0); 1: global 1x L2 TMA bulk 8 KiB W5
#endif
#ifndef TPOW_PUB_BRAUNI
#define TPOW_PUB_BRAUNI 1     // 1: warp-uniform bra.uni in publish_y_w8 (eliminates BSSY/BSYNC around BAR.ARV 5)
#endif
#ifndef TPOW_SIDE_2X1
#define TPOW_SIDE_2X1 0       // 1: Side<2,1> W-multicast on FrontSide L2 + Back SideReg L3 + Back Sup L3/L4
#endif
#ifndef TPOW_RED_EF
#define TPOW_RED_EF 1         // 1: L2::evict_first cache hint on coalesced REDG.E.ADD S.part reductions
#endif
#ifndef TPOW_HEAD_MOV_SPLIT
#define TPOW_HEAD_MOV_SPLIT (TPOW_HEAD_REDG ? 32 : (TPOW_HEAD_UBLK_OPT ? (TPOW_W5_TMA ? 16 : 0) : 64)) // next[128-split..127]=kOffset in Window 1; split=32 -> kSplit=96=16x6 uniform REDG pacing
#endif
#ifndef TPOW_ISSUE_DIET
#define TPOW_ISSUE_DIET 1     // 1: hoist createpolicy & mcast params, unroll X/W loops, drop dead CS2R first_bias zero-init
#endif
#ifndef TPOW_RF_BANK_SWAP
#define TPOW_RF_BANK_SWAP 1   // 1: even/odd bias pair swap in b1..b4 -> 0/128 Q_MUL IMAD RF bank conflicts
#endif
#ifndef TPOW_KOFF_DUAL
#define TPOW_KOFF_DUAL 1      // 1: 50/50 mov.b32 + lop3.b32 -> UR dual-pipe st=1 kOffset refill (REG:154/158, STACK:0)
#endif
#ifndef TPOW_QUAD_PERM
#define TPOW_QUAD_PERM 2      // 2: fast 64x64 cp.async bmma + 128T uint2 quad_fast_u8<1024>; 1: 64T quad1024_u8; 0: chain1024_u8
#endif
#ifndef TPOW_QUAD_4096
#define TPOW_QUAD_4096 1      // 1: 2x2048 (32 MiB dist_u8, -0.29 W w/ BMMA_AND + SILICON_PERM); 0: 4x1024; 2: 1x4096
#endif
#ifndef TPOW_D4_CHAIN
#define TPOW_D4_CHAIN 1       // 1: Dihedral D4 stride-8 quad chaining with 256-row tile cycle closure
#endif
#ifndef TPOW_D4_ASYM
#define TPOW_D4_ASYM 1        // 1: Asymmetric hot-pair (0-1, 2-3) 7:6 weighting in quad_fast & d4_quad_chain
#endif
#ifndef TPOW_REVERSE_REPACK
#define TPOW_REVERSE_REPACK 1 // 1: Repack W4->W1 so W1 finishes last and starts warmest in L2
#endif
#ifndef TPOW_CUDA_H2D_INPUT
#define TPOW_CUDA_H2D_INPUT 1 // 1: Copy-Engine cudaMemcpyAsync H2D EmbedInput staging (0 SM launches)
#endif
#ifndef TPOW_PART_EVICT_FIRST
#define TPOW_PART_EVICT_FIRST 1 // 1: L2::evict_first cache hint on cp.reduce.async.bulk S.part writes (REG:160/158, +0.13%)
#endif
#ifndef TPOW_Y_L1NO_EF
#define TPOW_Y_L1NO_EF 1      // 1: st.global.L1::no_allocate.L2::cache_hint (L2::evict_first 1.0) on L1..L3 Y stores
#endif
#ifndef TPOW_Y3_EN_PURE
#define TPOW_Y3_EN_PURE 0
#endif
#ifndef TPOW_SUP_L2_EN
#define TPOW_SUP_L2_EN 1      // bt-stageb Design 1: L3 Sup X3_sup plain TMA + Y3_sup EN + L4 Sup X4_sup live pol_el_h on cp<7
#endif
#ifndef TPOW_DIG_IN_GRAPH
#define TPOW_DIG_IN_GRAPH 1   // 1: capture 512T/128U head_digest + idle-warp S.part zeroing inside bundle_graph on S.stream (0 S.aux, 0 cudaMemsetAsync)
#endif
static_assert(!TPOW_PART_HOME_ACTIVE || TPOW_DIG_IN_GRAPH, "TPOW_PART_HOME requires TPOW_DIG_IN_GRAPH=1");
#ifndef TPOW_DIG_CS
#define TPOW_DIG_CS 0         // 0: L1::no_allocate.L2::evict_first in head_digest_graph_kernel (-0.11W, 2/2 ABBA); 1: .cs
#endif
#ifndef TPOW_DIG_OPT
#define TPOW_DIG_OPT 1        // 1: STG.E.NA.128 (L1::no_allocate.L2::evict_first) on 64 MiB write-only out digests + hoisted bxy_inv (L1..L4 byte-identical)
#endif
#ifndef TPOW_POL_HOIST
#define TPOW_POL_HOIST 0      // 0: keep cool per-store createpolicy in epilogue (live Yukon bisect: 1 added +1.44W/-9.8MHz)
#endif
#ifndef TPOW_H2D_MERGE
#define TPOW_H2D_MERGE 1      // 1: merge EmbedInput+DigestInput into single 96B H2D copy + hoist xmid once per tpow_run
#endif
#ifndef TPOW_SASS_DIET
#define TPOW_SASS_DIET 1      // 1: zero-reg-cost epilogue single-base dst0 + tile reuse in issue (REG:160/158, STACK:0)
#endif
#ifndef TPOW_ACT_RING9
#define TPOW_ACT_RING9 1      // 1: 9-page (K+1) contiguous activation ring (-5.8 GB VRAM & HBM3 TLB vs 16-page ping-pong)
#endif
#ifndef TPOW_D4_GUARD41
#define TPOW_D4_GUARD41 1     // 1: 4:1 hot-pair weighting in quad_fast_u8 + strict r^1 hot-pair guard in d4_quad_chain_u8
#endif
#ifndef TPOW_SHFL_DESC
#define TPOW_SHFL_DESC 1      // 1: warp-uniform __shfl_sync axq[0..3]/bwq[0..3] descriptor bases outside iter (Full=true, REG:158/160, STACK:0)
#endif
#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif
#ifndef TPOW_TMA_MASK_HOIST
#define TPOW_TMA_MASK_HOIST 1 // 1: hoist CTA-const TMA mcast masks (-64/-72 insns, -6 R2UR, -1 reg in H0/H1)
#endif
#ifndef TPOW_WGMMA_BATCH8
#define TPOW_WGMMA_BATCH8 2   // 2: 8-WGMMA commit groups in H0 (all t) + H1 (t%4!=3); 1: H0 only; 0: 4-WGMMA
#endif
#ifndef TPOW_BMMA_AND
#define TPOW_BMMA_AND 1       // 1: native BMMA.168256.AND.POPC (CALL:0, R78) + fused prg_fill_w14_popc + diag sB alias
#endif
#ifndef TPOW_SILICON_PERM
#define TPOW_SILICON_PERM 1   // 1: Silicon-measured 10:9:10:7 TMA+WGMMA quad + directed ROT1 (c->(c+1)&3) + ID D4 chain (4b/1q 2x threads)
#endif
#ifndef TPOW_FINE_TAIL
#define TPOW_FINE_TAIL 1      // 1: 1-step (96/108-unit) fine-grained short tail grid (eliminates 792-unit step cliffs; Full=true untouched)
#endif
#ifndef TPOW_MM_OVERLAP
#define TPOW_MM_OVERLAP 1     // 1: fused small PRGs + overlap 4-TPC QF/D4/repack w/ 62-TPC embed(bundle 0) + defer CPU thread spawn behind GPU launch
#endif
#ifndef TPOW_LATE_JOIN
#define TPOW_LATE_JOIN 1      // 1: defer final VNNI join until L4+head of pre-final bundle starts (+39 ms VNNI runtime, CPUmax <= 1.980)
#endif
#ifndef TPOW_PARC4
#define TPOW_PARC4 2          // 0: off; 1: G=2048 Dual-ParC4+Par16D4; 2: G=4096 BMMA128+Dual-ParC4(SYM)+Par32D4; 3: G=4096 FULL
#endif
#ifndef TPOW_PAR32_MODE
#define TPOW_PAR32_MODE 3     // 0: multi-launch Dual-ParC4; 1: persistent Par32-JG668; 2: pooled beam; 3: persistent 1-launch Dual-ParC4 (K8 rank sum <= 10, R11, ref4+7) + Par32-D4 (35,31,34,24,11,3)
#endif
#ifndef TPOW_QB8_WAVES
#define TPOW_QB8_WAVES 1      // 1: 1-wave dim3(32,4) 128 CTAs; 2: 2-wave L2-resident dim3(32,2) layers (2,3) then (0,1)
#endif
#ifndef TPOW_QB8_POT_NUM
#define TPOW_QB8_POT_NUM 64
#endif
#ifndef TPOW_QB8_W01
#define TPOW_QB8_W01 35
#endif
#ifndef TPOW_QB8_W12
#define TPOW_QB8_W12 28
#endif
#ifndef TPOW_QB8_W23
#define TPOW_QB8_W23 35
#endif
#ifndef TPOW_QB8_W30
#define TPOW_QB8_W30 28
#endif
#ifndef TPOW_QB8_WR1
#define TPOW_QB8_WR1 11
#endif
#ifndef TPOW_QB8_WID
#define TPOW_QB8_WID 4
#endif
#ifndef TPOW_DEFER_PIPE_GRAPHS
#define TPOW_DEFER_PIPE_GRAPHS 1 // 1: split CUDA graphs for deferred full bundles B1..B10 (eliminates ~250 un-graphed host API calls)
#endif
#define TPOW_PAR32_FAST668_ACTIVE (TPOW_PARC4 >= 2 && TPOW_PAR32_MODE == 1)
#define TPOW_PAR32_QB8_ACTIVE     (TPOW_PARC4 >= 2 && TPOW_PAR32_MODE == 2)
#define TPOW_PAR32_PARC4_ACTIVE   (TPOW_PARC4 >= 2 && TPOW_PAR32_MODE == 3)
#define TPOW_PAR32_PERSIST_ACTIVE (TPOW_PAR32_FAST668_ACTIVE || TPOW_PAR32_QB8_ACTIVE || TPOW_PAR32_PARC4_ACTIVE)
#ifndef TPOW_PARC4_EMB_PAIRS
#if TPOW_PAR32_PERSIST_ACTIVE
#define TPOW_PARC4_EMB_PAIRS 0  // 0: run persistent 128-CTA Par32 uncontended on S.stream before embed(0)
#elif TPOW_W0_PERM
#define TPOW_PARC4_EMB_PAIRS 66 // 66 (full device): with S.side W0 overlap, W1..W4 Dual-ParC4 starts at bmma_done so full-device embed(0) finishes earliest
#else
#define TPOW_PARC4_EMB_PAIRS 42 // 0: serial perm_graph -> embed(0); >0: overlap perm_graph on S.aux w/ embed(0) on N TPC pairs
#endif
#endif
static_assert(!TPOW_PAR32_PERSIST_ACTIVE || TPOW_PARC4_EMB_PAIRS == 0,
              "Persistent 128-CTA Par32 kernel requires TPOW_PARC4_EMB_PAIRS == 0");
#if TPOW_PARC4
#include "parc4_perm.cuh"
#endif
#ifndef TPOW_UGPU_LOCAL
#define TPOW_UGPU_LOCAL 1     // 1: die-adaptive L2 pointer-chase uGPU cluster co-location (+1.53 med / +1.46 mean / -1.41 W synergy with Main<4,4> in Yukon 2x2 factorial!)
#endif
#ifndef TPOW_MAIN_4X4
#define TPOW_MAIN_4X4 1       // 1: Main<4,4> + Mid<4,2> + Side<1,2> (-50% W L2 reads, unified 12 KiB X TMA; +2.72 TOPS / -1.30 W / +0.00224 eff on Yukon!)
#endif
#ifndef TPOW_GPR_KOFF
#define TPOW_GPR_KOFF 2       // Keep kOffset in a GPR in both hidden and head epilogues.
#endif
#ifndef TPOW_ASYM_REL
#define TPOW_ASYM_REL 1       // 1: M==4 non-W-issuer rows (r_c=2,3) wait on N row consumers only (-21.8% cluster DSMEM mbarrier arrives & wait_empty stalls; 0 extra regs)
#endif
#ifndef TPOW_UGPU_PIPE
#define TPOW_UGPU_PIPE 2      // 0: sequential 3b2bfbb; 1: split-uGPU pipelined L1||L2; 2: split-uGPU pipelined L1||L2 + L3||L4+head
#endif
#ifndef TPOW_PIPE_L34_SWAP
#define TPOW_PIPE_L34_SWAP 1  // 0: L3@uGPU_A || L4+head@uGPU_B; 1: L3@uGPU_B || L4+head@uGPU_A (+0.9 T NVL / +6.2 T SXM)
#endif
#ifndef TPOW_PIPE_W5_TMA
#define TPOW_PIPE_W5_TMA 1         // 1: 1x 8 KiB TMA bulk W5 inside hidden_pipe_l34 only (zero TMA conflict under REDG=1; sequential fallback keeps C751=0)
#endif
#ifndef TPOW_PIPE_L34_DIET
#define TPOW_PIPE_L34_DIET 1       // 1: split low/ax/bw into L3/L4 scopes + prevent ptxas hoisting cons_done/prod_done across c[128]
#endif
#ifndef TPOW_PIPE_SUP_STEAL
#define TPOW_PIPE_SUP_STEAL 1      // The regular groups take 4 final strips on prefilled L12 and 8 on L34.
#endif
#ifndef TPOW_PIPE_MOVED_ADD
#define TPOW_PIPE_MOVED_ADD 2      // extra four-row strips that the regular L3||L4 groups take from the supplemental pairs (2 clears L4_Sup12 overhang at K=39)
#endif
#ifndef TPOW_PIPE_L3_SPIN_NS
#define TPOW_PIPE_L3_SPIN_NS 0u  // >0: retry-only nanosleep.u32 on slack producers (L3 Main/Mid/SideReg cons_done + L1 Sup_uA sup_cons_done)
#endif
#ifndef TPOW_L34_BIAS_PAIRS
#define TPOW_L34_BIAS_PAIRS 10     // Routed CUDA 13 L3 bias preloads (10 fits <=168 regs, 0 stack w/ TPOW_JIT_ZERO=0 as proven in 0a52f0c1).
#endif
#ifndef TPOW_L34_ADVANCE_SS
#define TPOW_L34_ADVANCE_SS 1      // 1: advance_ss descriptor stepping in routed L3/L4 Main (mirrors Front L12)
#endif
#ifndef TPOW_L34_PEEL_L3
#define TPOW_L34_PEEL_L3 1         // 1: peel t=0..3 and t=12..15 in routed L3 Main (removes inner t==2/13/15 tests)
#endif
#ifndef TPOW_BIAS_PERSIST
#define TPOW_BIAS_PERSIST 1        // 1: persist constant M==4 first_bias pairs in regs across all 65 visits (skipping t==15 LDS.64 on iter>0)
#endif
#ifndef TPOW_L34_BSM_HOIST
#define TPOW_L34_BSM_HOIST 1       // 1: hoist bsm_lo/kBsmHi UR base for 8x head RS-WGMMA descriptors (0 extra GPRs)
#endif
#define TPOW_UGPU_PIPE_ACTIVE (TPOW_UGPU_PIPE > 0 && TPOW_UGPU_LOCAL && TPOW_MAIN_4X4 && \
                               TPOW_SIDE_TOPO == 2 && TPOW_ACT_RING9 && TPOW_BLOCK384 && \
                               TPOW_BLOCK_TILES == 2 && TPOW_TILES_PER_BLOCK == 128 && \
                               TPOW_HEAD_OPT && TPOW_HEAD_WGMMA)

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
static_assert(0 <= TPOW_HEAD_MOV_SPLIT && TPOW_HEAD_MOV_SPLIT <= 96);
static_assert(0 <= TPOW_QUAD_PERM && TPOW_QUAD_PERM <= 2);
static_assert(0 <= TPOW_QUAD_4096 && TPOW_QUAD_4096 <= 2);
static_assert(0 <= TPOW_D4_CHAIN && TPOW_D4_CHAIN <= 1);
static_assert(0 <= TPOW_D4_ASYM && TPOW_D4_ASYM <= 1);
static_assert(0 <= TPOW_REVERSE_REPACK && TPOW_REVERSE_REPACK <= 1);
static_assert(0 <= TPOW_CUDA_H2D_INPUT && TPOW_CUDA_H2D_INPUT <= 1);
static_assert(0 <= TPOW_PART_EVICT_FIRST && TPOW_PART_EVICT_FIRST <= 1);
static_assert(0 <= TPOW_DIG_IN_GRAPH && TPOW_DIG_IN_GRAPH <= 1);
static_assert(0 <= TPOW_DIG_CS && TPOW_DIG_CS <= 1);
static_assert(0 <= TPOW_DIG_OPT && TPOW_DIG_OPT <= 1);
static_assert(0 <= TPOW_POL_HOIST && TPOW_POL_HOIST <= 1);
static_assert(0 <= TPOW_H2D_MERGE && TPOW_H2D_MERGE <= 1);
static_assert(0 <= TPOW_SASS_DIET && TPOW_SASS_DIET <= 1);
static_assert(0 <= TPOW_ACT_RING9 && TPOW_ACT_RING9 <= 1);
static_assert(!TPOW_ACT_RING9 || !TPOW_CONTIG_L13);
static_assert(0 <= TPOW_D4_GUARD41 && TPOW_D4_GUARD41 <= 1);
static_assert(0 <= TPOW_SHFL_DESC && TPOW_SHFL_DESC <= 1);
static_assert(0 <= TPOW_SILICON_PERM && TPOW_SILICON_PERM <= 1);
static_assert(0 <= TPOW_PARC4 && TPOW_PARC4 <= 3);
static_assert(!TPOW_PARC4 || TPOW_BMMA_AND);
static_assert(0 <= TPOW_PARC4_EMB_PAIRS && TPOW_PARC4_EMB_PAIRS <= 66);
static_assert(0 <= TPOW_HEAD_REDG && TPOW_HEAD_REDG <= 1);
static_assert(0 <= TPOW_HEAD_UBLK_OPT && TPOW_HEAD_UBLK_OPT <= 1);
static_assert(0 <= TPOW_HEAD_UBLK_DEFER && TPOW_HEAD_UBLK_DEFER <= 1);
static_assert(0 <= TPOW_W5_TMA && TPOW_W5_TMA <= 1);
static_assert(0 <= TPOW_RED_EF && TPOW_RED_EF <= 1);
static_assert(0 <= TPOW_ISSUE_DIET && TPOW_ISSUE_DIET <= 1);
static_assert(0 <= TPOW_RF_BANK_SWAP && TPOW_RF_BANK_SWAP <= 1);
static_assert(0 <= TPOW_KOFF_DUAL && TPOW_KOFF_DUAL <= 1);
static_assert(!TPOW_HEAD_REDG || (TPOW_HEAD_OPT && TPOW_HEAD_WGMMA));
static_assert(!TPOW_HEAD_UBLK_DEFER || TPOW_HEAD_UBLK_OPT);
static_assert(0 <= TPOW_UGPU_LOCAL && TPOW_UGPU_LOCAL <= 1);
static_assert(0 <= TPOW_MAIN_4X4 && TPOW_MAIN_4X4 <= 1);
static_assert(0 <= TPOW_ASYM_REL && TPOW_ASYM_REL <= 1);
static_assert(0 <= TPOW_UGPU_PIPE && TPOW_UGPU_PIPE <= 2);
static_assert(0 <= TPOW_PIPE_L34_SWAP && TPOW_PIPE_L34_SWAP <= 1);
static_assert(0 <= TPOW_Y3_EN_PURE && TPOW_Y3_EN_PURE <= 1);
static_assert(0 <= TPOW_SUP_L2_EN && TPOW_SUP_L2_EN <= 1);

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

using namespace tpow_schedule;
constexpr int kMainM = TPOW_MAIN_4X4 ? 4 : 2;
constexpr int kMainN = TPOW_MAIN_4X4 ? 4 : 8;
constexpr int kMidM  = TPOW_MAIN_4X4 ? 4 : 2;
constexpr int kMidN  = TPOW_MAIN_4X4 ? 2 : 4;
constexpr int kSideM = TPOW_SIDE_TOPO == 0 ? 2 : 1;
constexpr int kSideN = TPOW_SIDE_TOPO == 0 ? 1 : 2;

#if TPOW_UGPU_LOCAL
__constant__ uint8_t c_ugpu_main_lcid[8] = {0, 1, 2, 3, 4, 5, 6, 7};
#endif
#if TPOW_UGPU_PIPE_ACTIVE
__constant__ uint8_t c_ugpu_side_role[8] = {0, 1, 2, 3, 4, 5, 0, 0};

struct PipeCtx {
    int8_t* act0;
    const int8_t* w1;
    const uint32_t* b1;
    const int8_t* w2;
    const uint32_t* b2;
    const int8_t* w3;
    const uint32_t* b3;
    const int8_t* w4;
    const uint32_t* b4;
    const uint32_t* b5;
    const uint2* w5p;
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    uint32_t* head8;         // [kBatchUnits * 128] packed quantized L5 outputs from L3 Main head-ring finish
#endif
    int8_t* ring_main;       // 6.0 MiB: 2 slots x 4 row-tiles (4 BLOCK384 blocks)
    int8_t* ring_sup;        // 3 MiB for input or 1.5 MiB for the supplemental pair
    int8_t* near_ring;       // 38 MiB (19 x 2 MiB aligned): pages 0..7 = uGPU_A X1, pages 8..18 = uGPU_B Y1
    uint32_t* prod_done;     // [kPipeRowStride * 4]
    uint32_t* cons_done;     // [kPipeRowStride * 4]
    uint32_t* sup_prod_done; // [kPipeSupWords]
    uint32_t* sup_cons_done; // [kPipeSupWords]
    uint32_t* y3_prod;       // [4 * kY3CounterStride]
    uint32_t* y3_sup_prod;   // [kPipeY3SupWords]
    uint32_t* y3_sup_cons;   // [kPipeY3SupWords]
};
__constant__ PipeCtx c_pipe;

constexpr unsigned kPipeMaxSteps = kLayerK * 264u;
constexpr unsigned kPipeRowStride = (kPipeMaxSteps + 31u) & ~31u; // 128B-aligned disjoint row counters
constexpr unsigned kFrontChunks = (__CUDACC_VER_MAJOR__ >= 13) ? 4u : 2u;
static_assert(kRows == 264u * 768u && TPOW_EMB_RING > 0);
constexpr size_t kPipeRingMainBytes = 4ull * 32ull * 384ull * 128ull; // 6,291,456 B (6.0 MiB)
constexpr size_t kPipeRingSupBytes  = 768ull * 4096ull;
constexpr size_t kPipeSupWords      = size_t(kPipeMaxSteps) * 16ull;  // 164,736 words at K=39 (single-writer 512-ch pairs)
constexpr size_t kPipeSyncWords =
    size_t(kPipeRowStride) * 4ull * 2ull + 2ull * kPipeSupWords;
// VMM-homed Y2 constants (K=39, TPOW_HOME_RUN=64 pages = 128 MiB/handle, 81 groups x 6 = 486 handles = 60.75 GiB).
constexpr unsigned kHomeRun     = 64u;
constexpr unsigned kHomePairs   = (kPipeMaxSteps + 1u) / 2u;
constexpr unsigned kHomeGroups  = (kHomePairs + kHomeRun - 1u) / kHomeRun;
constexpr unsigned kHomeHandles = kHomeGroups * 6u;
constexpr size_t   kHomeHandleBytes = size_t(kHomeRun) << 21; // 128 MiB
constexpr size_t   kHomeTotalBytes  = size_t(kHomeHandles) * kHomeHandleBytes;
constexpr unsigned kHomePhaseWords  = (kHomeGroups * kHomeRun + 31u) / 32u;
__constant__ uint32_t c_home_phase[kHomePhaseWords];
// Near-L2 activation ring constants (8 pages X1 on uGPU_A = 16 MiB; optional +11 pages Y1 if TPOW_NEAR_Y1).
constexpr unsigned kNearX1Pages = 8u;
constexpr unsigned kNearY1Pages = (TPOW_NEAR_Y1 != 0) ? 11u : 0u;
constexpr unsigned kNearTotalPages = kNearX1Pages + kNearY1Pages;
constexpr unsigned kNearTotalSectors = kNearTotalPages * 512u;
#if TPOW_NEAR_Y1
__device__ __constant__ uint16_t c_near_y1_sec[88];
#endif
constexpr unsigned kPipeMovedL34 =
    TPOW_PIPE_SUP_STEAL ? (((kLayerK >= 80u) ? 5u : ((kLayerK >= 64u) ? 4u : 2u)) + TPOW_PIPE_MOVED_ADD) : 0u;
static_assert(32u > 4u * kPipeMovedL34);

// PR 1096 applied a single 48-unit schedule across grid boundaries.
// Here preserve the full-bundle split of PR 1136. For T visits, move
// P packets of four rows each to the narrow pair. This gives T-P
// regular visits and 32*P supplemental visits, including partial grids.
constexpr unsigned pipe_side_packets(unsigned visits) {
    return visits * (8u * kLayerK - kPipeMovedL34) / kPipeMaxSteps;
}
static_assert(pipe_side_packets(kPipeMaxSteps) == 8u * kLayerK - kPipeMovedL34);
static_assert(4ull * pipe_side_packets(kPipeMaxSteps) <= 32ull * kLayerK);

// Admission is separate for each concurrently launched triple. Only
// pairs for which every block has started may use the cross-grid ring.
// A missed start cancels the entire pair, including late arrivals.
constexpr unsigned kPipeBlocks = kMainBlocks + kMidBlocks + kSideBlocks;
constexpr unsigned kPipeMiss = 1u << 31;
static_assert(kPipeBlocks == 132u && kPipeBlocks < kPipeMiss);
static_assert(TPOW_UGPU_PIPE == 2 && TPOW_ACT_RING9 && TPOW_DIG_IN_GRAPH);
static_assert(TPOW_GRID_GRAPHS && TPOW_MM_OVERLAP && TPOW_AUX_OVERLAP);
constexpr size_t kPipeStartWords = 2u;

__device__ __forceinline__ unsigned pipe_start_read(const unsigned* p) {
    unsigned v;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(p) : "memory");
    return v;
}

template<bool Second>
__device__ __forceinline__ bool start_pair() {
    int ready = 0;
    if (threadIdx.x == 0) {
        unsigned* p = c_pipe.prod_done + kPipeSyncWords;
        // The stream joins all three first grids before the second launch.
        if (!Second || pipe_start_read(p) == kPipeBlocks) {
            if constexpr (Second) ++p;
            unsigned v = atomicAdd(p, 1u) + 1u;
            for (unsigned i = 0; i != 65536u && v < kPipeBlocks; ++i)
                v = pipe_start_read(p);
            // If another CTA arrived first, test the updated count. The
            // last increment and a cancellation cannot both win.
            while (v < kPipeBlocks) {
                unsigned prior = atomicCAS(p, v, v | kPipeMiss);
                if (prior == v) {
                    v |= kPipeMiss;
                    break;
                }
                v = prior;
            }
            ready = v == kPipeBlocks;
        }
    }
    return __syncthreads_or(ready) != 0;
}

// Only the regular one-visit Y3 dependency admits cumulative epochs.
constexpr unsigned kY3CounterStride = 32u;
constexpr size_t kPipeY3SupWords = (size_t(kLayerK) * 32ull + 31ull) & ~31ull;
constexpr size_t kPipeY3SyncWords = size_t(kY3CounterStride) * 4ull + 2ull * kPipeY3SupWords;
static_assert(kY3Overlap && 64ull * kPipeMaxSteps < (1ull << 32));
template<bool Read>
__device__ __forceinline__ void y3_epoch_wait(const uint32_t* ptr, unsigned visit) {
    const unsigned goal = 64u * visit + (Read ? 48u : 64u);
    unsigned seen;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(seen) : "l"(ptr) : "memory");
    while (seen < goal) {
        if constexpr (!Read && TPOW_PIPE_L3_SPIN_NS > 0u) {
            asm volatile("nanosleep.u32 %0;" :: "n"(TPOW_PIPE_L3_SPIN_NS) : "memory");
        } else if constexpr (!Read && TPOW_PRODUCER_NAP && __CUDACC_VER_MAJOR__ >= 13) {
            unsigned diff = goal - seen;
            if (diff > 16u) diff = 16u;
            asm volatile("nanosleep.u32 %0;" :: "r"(diff << 5u) : "memory");
        }
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(seen) : "l"(ptr) : "memory");
    }
    if constexpr (Read) asm volatile("fence.proxy.async.global;" ::: "memory");
}
// Cumulative 10-band live Y1 epoch counter (48 producer + 16 reader credits per visit).
template<bool Read>
__device__ __forceinline__ void y1_epoch_wait(const uint32_t* ptr, unsigned visit) {
    const unsigned goal = 64u * visit + (Read ? 48u : 64u);
    unsigned seen;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(seen) : "l"(ptr) : "memory");
    while (seen < goal) {
        if constexpr (!Read && TPOW_PRODUCER_NAP && __CUDACC_VER_MAJOR__ >= 13) {
            unsigned diff = goal - seen;
            if (diff > 16u) diff = 16u;
            asm volatile("nanosleep.u32 %0;" :: "r"(diff << 5u) : "memory");
        }
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(seen) : "l"(ptr) : "memory");
    }
    if constexpr (Read) asm volatile("fence.proxy.async.global;" ::: "memory");
}

template<unsigned Target, unsigned SpinNs = 0u, bool InputPair = false>
__device__ __forceinline__ void pipe_wait_ge(const uint32_t* p) {
    unsigned val;
    if constexpr (SpinNs > 0u) {
        asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(val) : "l"(p) : "memory");
        while (val < Target) {
            asm volatile("nanosleep.u32 %0;" :: "n"(SpinNs) : "memory");
            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(val) : "l"(p) : "memory");
        }
    } else {
        do {
            asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(val) : "l"(p) : "memory");
        } while (val < Target);
    }
    // TMA reads the activation just published by ordinary global stores.
    if constexpr (Target == 6u || Target == 48u || InputPair)
        asm volatile("fence.proxy.async.global;" ::: "memory");
}
#endif

template<int M, int N>
__device__ __forceinline__ constexpr Tile tile_at_dispatch(unsigned block, unsigned it, unsigned steps = kTilesPerBlock) {
#if TPOW_MAIN_4X4 && TPOW_STATIONARY_W && TPOW_SIDE_TOPO == 2
    if constexpr (M == 4) {
        const unsigned band4 = block / 64u;
        const bool evict_x = (band4 == 0u && ((block / 16u) == 3u));
        return {8u * it + 4u * band4 + (block % 4u), (block / 4u) % 16u, band4 * 16u, 0u,
                it == 0u, it != 0u, false, evict_x};
    } else if constexpr (M == 1 && N == 2) {
        constexpr unsigned tail = kSideBlocks - 4u;
        if (block < tail) {
            return {8u * it + 4u + block / 2u, 14u + (block % 2u), 16u, 0u,
                    it == 0u, it != 0u, false, (block % 2u) != 0u};
        }
        const unsigned n = steps / 4u;
        const unsigned ph = it / n, u = it % n;
        return {8u * steps + ((ph & 1u) ? (n - 1u - u) : u), 4u * ph + block - tail, 0u, ph & 1u,
                u == 0u, u != 0u, u == 0u && it != 0u, ph == 3u};
    }
#endif
    return tile_at<M, N>(block, it, steps);
}
// Layer-batched macro-bundle: K grids processed layer-by-layer (embed -> L1 -> L2 -> L3 -> L4+head)
// so each 16 MiB W_l stays L2-resident across K grids, while L4+head streams per-sub-grid partials.
constexpr unsigned kGridUnits = kRows / 16u;
constexpr unsigned kBatchUnits = kLayerK * kGridUnits;
#if TPOW_PART_HOME_ACTIVE
constexpr unsigned kPartHomePages =
    unsigned((((size_t(kBatchUnits) + 1ull) / 2ull) * 8192ull + (2ull << 20) - 1ull) >> 21u);
constexpr size_t kPartHomeAllocBytes = size_t(kPartHomePages) << 21u;
constexpr unsigned kPartHomeWords = (kPartHomePages + 31u) / 32u;
static_assert(kPartHomeWords <= 32u && kPartHomeAllocBytes < (1ull << 31));
#endif
// Bound the startup graph's separate embedding pass as the steady bundle grows.
constexpr unsigned kLeadGrids = kLayerK < 1u ? kLayerK : 1u;
constexpr unsigned kLeadUnits = kLeadGrids * kGridUnits;
constexpr int kBuffers = TPOW_AUX_OVERLAP ? 2 : 1;
static_assert(kLayerK >= 1u && uint64_t(kBatchUnits) * 32ull < (1ull << 32));
static_assert(kMainBlocks % 16 == 0 && kMidBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers ──────────────────────────────────────────────────────

__device__ __forceinline__ void wait_empty(unsigned bar, int parity) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}

__device__ __forceinline__ uint64_t descriptor(unsigned start) {
    // K-major, 128 B swizzle, eight rows between core matrices. Offsets in units of 16 B.
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

// Shared descriptors count 16-byte units. The start field stays in
// the low word. The high word, stride and leading offset stay fixed.
__device__ __forceinline__ void advance_ss(uint64_t& a, uint64_t& b, int da, int db) {
    asm volatile("{ .reg .u32 a0, a1, b0, b1; "
                 "mov.b64 {a0, a1}, %0; mov.b64 {b0, b1}, %1; "
                 "add.u32 a0, a0, %2; add.u32 b0, b0, %3; "
                 "mov.b64 %0, {a0, a1}; mov.b64 %1, {b0, b1}; }"
                 : "+l"(a), "+l"(b) : "r"(da), "r"(db));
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

// Add a positive accumulator offset to reduce sign transitions. Bias preparation
// subtracts it before Q_MUL. The absolute dot product is bounded by 2^26.
#ifndef TPOW_KOFFSET
#define TPOW_KOFFSET 0x002a8000u
#endif
constexpr uint32_t kOffset = TPOW_KOFFSET;

// Carry-free SWAR paired 64-bit head reduction offset (adapted from 0x471 53523dd4).
// Each partial sums 256 signed int8 products (|sum| <= 2^22). Starting every accumulator
// at kHeadStart = 0x42c000u guarantees strictly positive sums with zero bit-32 carry
// across all 16 K-blocks; subtract 16*kHeadStart from b5 once during make_model.
#ifndef TPOW_HEAD_START
#define TPOW_HEAD_START 0x42c000u
#endif
#ifndef TPOW_HEAD_START_ODD
#define TPOW_HEAD_START_ODD 0x02c000u
#endif
constexpr uint32_t kHeadStart = TPOW_HEAD_REDG ? TPOW_HEAD_START : 0u;
constexpr uint32_t kHeadStartOdd = TPOW_HEAD_REDG ? TPOW_HEAD_START_ODD : 0u;
constexpr uint32_t kHeadCorrection = 16u * kHeadStart;
constexpr uint32_t kHeadCorrectionOdd = 16u * kHeadStartOdd;
constexpr uint32_t kHeadLimit = 256u * 128u * 128u;
static_assert(!TPOW_HEAD_REDG ||
              (kHeadStart >= kHeadLimit &&
               16ull * (uint64_t(kHeadStart) + kHeadLimit) < (1ull << 31)));
static_assert(kHeadCorrection + (1u << 26) < (1u << 31));
static_assert(kHeadCorrectionOdd + (1u << 26) < (1u << 31));

template<bool MemBarrier = false, bool UseGpr = false>
__device__ __forceinline__ void set_koff_one(uint32_t& a, uint32_t rkoff = 0u) {
    if constexpr (UseGpr) {
        if constexpr (MemBarrier)
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff) : "memory");
        else
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff));
    } else {
        (void)rkoff;
        if constexpr (MemBarrier)
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset) : "memory");
        else
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset));
    }
}

template<bool MemBarrier = false, bool UseGpr = false>
__device__ __forceinline__ void set_koff_pair(uint32_t& a, uint32_t& b, uint32_t rkoff = 0u) {
    if constexpr (UseGpr) {
        if constexpr (MemBarrier) {
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff) : "memory");
            asm volatile("mov.b32 %0, %1;" : "=r"(b) : "r"(rkoff) : "memory");
        } else {
            asm volatile("mov.b32 %0, %1;" : "=r"(a) : "r"(rkoff));
            asm volatile("mov.b32 %0, %1;" : "=r"(b) : "r"(rkoff));
        }
    } else {
        (void)rkoff;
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
}

template<bool Preload = false, bool WideAct = false, bool UseGprKoff = false, int BiasPairs = 4, bool YPolEN = false, int EpiRefill4 = 0, bool LateThread = false, bool HomedY2 = false, bool PlainNA = false, bool NearY1 = false>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr,
                                         uint64_t y_pol_in = 0ull, uint32_t rkoff = 0u, uint32_t koff_smem = 0u) {
    // Alternate GPR and shared refills (EpiRefill4=2), quarter (4: 8fb7b4d1), or eighth (8: e4b5f3b4 L2 best L3).
    static_assert(EpiRefill4 == 0 || ((EpiRefill4 == 2 || EpiRefill4 == 4 || EpiRefill4 == 8) && Preload));
    int tid = threadIdx.x;
    if constexpr (LateThread) asm volatile("" : "+r"(tid));
    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
#if TPOW_SASS_DIET
    int8_t* dst0 = (HomedY2 || NearY1) ? y : (Preload
        ? (y + act_offset_tile_sel<WideAct>(unsigned(col) >> 7, unsigned(row)) + unsigned(r & ~63) * 128u + wire::xvec<64>(r & 63, lane))
        : nullptr);
#endif
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = (Preload && 8 * g + j < BiasPairs) ? prefetched[8 * g + j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            const uint32_t b0_val = (Preload && TPOW_RF_BANK_SWAP) ? b.y : b.x;
            const uint32_t b1_val = (Preload && TPOW_RF_BANK_SWAP) ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b0_val;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b1_val;
                if constexpr (Preload && EpiRefill4 == 0) {
                    set_koff_pair<false, UseGprKoff>(next[a], next[a + 1], rkoff);
                } else if constexpr (Preload && (EpiRefill4 == 2 || EpiRefill4 == 4 || EpiRefill4 == 8)) {
                    if ((j & (EpiRefill4 - 1)) != 0) set_koff_pair<false, UseGprKoff>(next[a], next[a + 1], rkoff);
                }
            }
            if constexpr (Preload && (EpiRefill4 == 2 || EpiRefill4 == 4 || EpiRefill4 == 8)) {
                if ((j & (EpiRefill4 - 1)) == 0) {
                    asm volatile("ld.shared.v4.u32 {%0, %1, %2, %3}, [%4];"
                                 : "=r"(next[g * 32 + j * 4]), "=r"(next[g * 32 + j * 4 + 1]),
                                   "=r"(next[g * 32 + j * 4 + 2]), "=r"(next[g * 32 + j * 4 + 3])
                                 : "r"(koff_smem));
                }
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
#if TPOW_SASS_DIET
            int8_t* dst = HomedY2
                ? (dst0 + (g >= 2 ? 16384u : 0u) + ((g & 1) ? kHomeHandleBytes : 0ull) + unsigned(i) * 512u)
                : (NearY1
                    ? (dst0 + (g >= 2 ? (1u << 20) : 0u) + ((g & 1) ? 12288u : 0u) + unsigned(i) * 512u)
                    : (Preload
                        ? (dst0 + (g >= 2 ? kActStride : 0u) + ((g & 1) ? 4096u : 0u) + unsigned(i) * 512u)
                        : (y + act_offset((col + g * 64) / 128, r & ~63) + wire::xvec<64>(r & 63, (g % 2) * 4 + lane) + i * 512)));
#else
            int channel = col + g * 64;
            int8_t* dst = HomedY2
                ? (y + (g >= 2 ? 16384u : 0u) + ((g & 1) ? kHomeHandleBytes : 0ull) + unsigned(i) * 512u)
                : (NearY1
                    ? (y + (g >= 2 ? (1u << 20) : 0u) + ((g & 1) ? 12288u : 0u) + unsigned(i) * 512u)
                    : (y + (Preload ? act_offset_tile_sel<WideAct>(unsigned(channel)>>7,unsigned(row))+unsigned(r&~63)*128u : act_offset(channel/128,r&~63))
                        + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512));
#endif
#if TPOW_Y_L1NO_EF
            if constexpr (PlainNA) {
                asm volatile("st.global.L1::no_allocate.v4.u32 [%0], {%1,%2,%3,%4};"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
            } else {
#if TPOW_POL_HOIST
                const uint64_t ypol = y_pol_in;
#else
                uint64_t ypol;
                if constexpr (YPolEN) asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(ypol));
                else                  asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol));
#endif
                asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w), "l"(ypol) : "memory");
            }
#else
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
#endif
        }
    }
}

// K=64 embed.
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

__device__ __forceinline__ unsigned map_peer(unsigned bar, unsigned lane) {
    unsigned peer;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer) : "r"(bar), "r"(lane));
    return peer;
}

// Routing and masks from AbdelStark 15ad33b1, including the
// projection return. Retain the independent live input count from 15ad33b1.
// Logical coordinates are rank parities selected by masks 1e6a.
// A byte selector picks two bytes from four disjoint peer bitsets.
__constant__ uint16_t c_pr44_xmask[16] = {
    0x1441u, 0x2882u, 0x4114u, 0x8228u, 0x4114u, 0x8228u, 0x1441u, 0x2882u,
    0x4114u, 0x8228u, 0x1441u, 0x2882u, 0x1441u, 0x2882u, 0x4114u, 0x8228u
};
__constant__ uint16_t c_pr44_wmask[16] = {
    0xc003u, 0xc003u, 0x300cu, 0x300cu, 0x0c30u, 0x0c30u, 0x03c0u, 0x03c0u,
    0x03c0u, 0x03c0u, 0x0c30u, 0x0c30u, 0x300cu, 0x300cu, 0xc003u, 0xc003u
};
// Dense-return lane bitmasks (tid 0..6 in routed_return_rank) for L4 t15 upper/lower credits.
#if TPOW_BALANCED_H4_T15 && !TPOW_BACK_NVL5D && (__CUDACC_VER_MAJOR__ >= 13)
// Balanced 56+56 KiB 1-request-per-source (c57040ff + 074f8acf):
// Early: d<2 sends 16K upper W to col, d>=2 sends 12K upper X to row (4 credits/sender).
// Late:  d<2 sends 12K lower X to row, d>=2 sends 16K lower W to col (3 remote credits for r<2, 7 for r>=2).
__constant__ uint8_t c_h4_hi_tmask[16] = {
    0x17u, 0x17u, 0x74u, 0x74u, 0x2bu, 0x2bu, 0x69u, 0x69u,
    0x74u, 0x74u, 0x17u, 0x17u, 0x69u, 0x69u, 0x2bu, 0x2bu
};
__constant__ uint8_t c_h4_lo_tmask[16] = {
    0x68u, 0x68u, 0x7fu, 0x7fu, 0x7cu, 0x7cu, 0x76u, 0x76u,
    0x7fu, 0x7fu, 0x68u, 0x68u, 0x76u, 0x76u, 0x7cu, 0x7cu
};
#else
__constant__ uint8_t c_h4_hi_tmask[16] = {
    0x07u, 0x13u, 0x70u, 0x64u, 0x0bu, 0x23u, 0x61u, 0x68u,
    0x64u, 0x70u, 0x13u, 0x07u, 0x68u, 0x61u, 0x23u, 0x0bu
};
#endif

struct PipeRoute44 {
    __device__ __forceinline__ static unsigned row(unsigned id) {
        return (0xe44e4ee4u >> ((id & 15u) * 2u)) & 3u;
    }
    __device__ __forceinline__ static unsigned col(unsigned id) {
        return (0x0f5aa5f0u >> ((id & 15u) * 2u)) & 3u;
    }
    __device__ __forceinline__ static uint16_t x_mask(unsigned id) {
        return c_pr44_xmask[id & 15u];
    }
    __device__ __forceinline__ static uint16_t w_mask(unsigned id) {
        return c_pr44_wmask[id & 15u];
    }
};

// Alternate the two 32 KiB weight issuers in each column by slot (adapted from PR #852).
// The low row bit continues to select the panel within the stage.
constexpr bool kAlternateWeight = __CUDACC_VER_MAJOR__ >= 13;
constexpr bool kDenseReturn = kAlternateWeight && TPOW_HOIST_MAPA;

// Lanes 2, 3 and 4 always send to the other three ranks of
// the same logical row. The outside pairs cover the two halves
// of the logical column. Only the active pair sends on each slot.
__device__ __forceinline__ unsigned routed_return_rank(unsigned rank, unsigned row, unsigned tid) {
    const unsigned codes = (row & 2u) ? 0x10ca6feu : 0xfeca610u;
    return (rank & 15u) ^ ((codes >> (4u * (tid & 7u))) & 15u);
}

template<int M, int N> constexpr bool remote_only = (M == 1 && N == 2) || (M == 4 && N == 2);

template<int M, int N, bool Routed = false, bool LivePair = false, bool AltMid = false>
__device__ __forceinline__ void release_stage(unsigned empty, unsigned slot) {
    // In a 1 by 2 cluster both ranks communicate only with their
    // partner. Let thread zero send from either rank after the three
    // first warps have retired their reads of this physical slot.
    if constexpr (LivePair && __CUDACC_VER_MAJOR__ >= 13) {
        static_assert(M == 1 && N == 2 && !Routed && remote_only<M, N> && TPOW_HOIST_MAPA);
        const unsigned gate = 6 + slot;
        const unsigned peer = empty + slot * 8;
        asm volatile("{ .reg .pred leave, first, send; "
                     "setp.ge.u32 leave, %1, 32; "
                     "@leave bra.uni done_peer; "
                     "setp.lt.u32 first, %0, 32; "
                     "@first bra.uni first_peer; "
                     "barrier.arrive %2, 96; "
                     "bra.uni done_peer; "
                     "first_peer: setp.eq.u32 send, %0, 0; "
                     "barrier.sync %2, 96; "
                     "@send mbarrier.arrive.shared::cluster.b64 _, [%3]; "
                     "done_peer: }"
                     :: "r"(threadIdx.x), "r"(threadIdx.x & 127u), "r"(gate), "r"(peer) : "memory");
        return;
    }
    // Extend dadon PR784's uniform branches to regular 1x2 pairs.
    static_assert(!LivePair || (M == 1 && N == 2 && !Routed && TPOW_HOIST_MAPA));
    static_assert(!AltMid || (M == 4 && N == 2 && !Routed && !LivePair));
    int lane = threadIdx.x % 128;
    int rank = blockIdx.x % (M * N);
    constexpr bool kAsymM4 = (TPOW_ASYM_REL != 0) && (M == 4);
    if constexpr (AltMid && kAlternateWeight) {
        static_assert(kAsymM4 && TPOW_HOIST_MAPA && remote_only<M, N>);
        // Relative lanes 0..3 return to rank XOR {4,1,2,3} without materializing a mask.
        const unsigned send_mid = threadIdx.x == 0u ||
            (threadIdx.x < 4u && ((threadIdx.x ^ unsigned(rank)) & 2u) == 2u * slot);
        const unsigned gate = 6 + slot;
        const unsigned peer = empty + slot * 8;
        asm volatile("{ .reg .pred p, q, m; "
                     "setp.ge.u32 q, %1, 32; "
                     "@q bra.uni finished; "
                     "setp.lt.u32 p, %0, 32; "
                     "@p bra.uni first; "
                     "barrier.arrive %3, 96; "
                     "bra.uni finished; "
                     "first: setp.ne.u32 m, %2, 0; "
                     "barrier.sync %3, 96; "
                     "@m mbarrier.arrive.shared::cluster.b64 _, [%4]; "
                     "finished: }"
                     :: "r"(threadIdx.x), "r"(lane), "r"(send_mid), "r"(gate), "r"(peer) : "memory");
        return;
    }
    bool send;
    if constexpr (Routed && kDenseReturn) {
        static_assert(M == 4 && N == 4 && kAsymM4);
        send = unsigned(threadIdx.x) - slot * 2u < 5u;
    } else if constexpr (Routed && M == 4 && N == 4) {
        static_assert(kAsymM4);
        const unsigned mask = unsigned(PipeRoute44::x_mask(rank)) |
                              (unsigned(PipeRoute44::w_mask(rank)) & (kAlternateWeight && slot ? 0x0000c33cu : 0x00003cc3u));
        send = (mask & (1u << (lane & 31))) != 0u;
    } else {
        const bool col_need = (lane / M == rank / M) && (!kAsymM4 || ((lane & 2) == 0));
        send = lane % M == rank % M || col_need;
    }
    const unsigned gate = 6 + slot;
    const bool sender = (Routed && kDenseReturn)
        ? send : (lane < M * N && send && (!remote_only<M, N> || lane != rank));
    // The first warp in each warpgroup joins each slot independently. Both branches
    // are warp-uniform for a 1D CTA. The lane-dependent send stays predicated.
    if constexpr (__CUDACC_VER_MAJOR__ >= 13 && (LivePair || Routed || (M == 4 && N == 2)) && TPOW_HOIST_MAPA) {
        const unsigned peer = empty + slot * 8;
        asm volatile("{ .reg .pred p, q, m; "
                     "setp.ge.u32 q, %1, 32; "
                     "@q bra.uni finished; "
                     "setp.lt.u32 p, %0, 32; "
                     "@p bra.uni first; "
                     "barrier.arrive %3, 96; "
                     "bra.uni finished; "
                     "first: setp.ne.u32 m, %2, 0; "
                     "barrier.sync %3, 96; "
                     "@m mbarrier.arrive.shared::cluster.b64 _, [%4]; "
                     "finished: }"
                     :: "r"(threadIdx.x), "r"(lane), "r"(unsigned(sender)), "r"(gate), "r"(peer) : "memory");
    } else {
        if (lane >= 32) return;
        if (threadIdx.x >= 128) {
            asm volatile("barrier.arrive %0, 96;" :: "r"(gate) : "memory");
            return;
        }
        asm volatile("barrier.sync %0, 96;" :: "r"(gate) : "memory");
        if (sender) {
            unsigned peer = TPOW_HOIST_MAPA ? empty + slot * 8 : map_peer(empty + slot * 8, lane);
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer) : "memory");
        }
    }
}

// Warp-8 stage-1 release for L4 tile-turn (54ca3416): Warp 0 & Warp 4 do non-blocking barrier.arrive 7, 96
// while Warp 8 (tid 256..287) runs barrier.sync 7, 96 and sends cluster arrives on empty[3] (release + 24),
// freeing WG0 to issue next-tile step 0 wgmma immediately behind head wgmma!
__device__ __forceinline__ void release_stage_wg2_slot1(unsigned empty) {
    static_assert(TPOW_HOIST_MAPA && TPOW_ASYM_REL != 0);
    const unsigned lane = threadIdx.x & 127u;
    const unsigned rank = blockIdx.x & 15u;
    bool send;
    if constexpr (kDenseReturn) {
        send = (lane - 2u) < 5u;
    } else {
        const unsigned mask = unsigned(PipeRoute44::x_mask(rank)) |
                              (unsigned(PipeRoute44::w_mask(rank)) & (kAlternateWeight ? 0x0000c33cu : 0x00003cc3u));
        send = (lane < 16u) && ((mask & (1u << lane)) != 0u);
    }
    const unsigned peer = empty + 8u;
    asm volatile("{ .reg .pred p, q, m; "
                 "setp.ge.u32 q, %1, 32; "
                 "@q bra.uni done_w8; "
                 "setp.ge.u32 p, %0, 256; "
                 "@p bra.uni last_w8; "
                 "barrier.arrive 7, 96; "
                 "bra.uni done_w8; "
                 "last_w8: setp.ne.u32 m, %2, 0; "
                 "barrier.sync 7, 96; "
                 "@m mbarrier.arrive.shared::cluster.b64 _, [%3]; "
                 "done_w8: }"
                 :: "r"(threadIdx.x), "r"(lane), "r"(unsigned(send)), "r"(peer) : "memory");
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;  // Return indices use t mod 4 for two physical stages.
// Retained W (or X) removes a multicast edge at t=0,1. A fast peer can
// release that stage before a slow issuer has seen the t=14,15 returns.
// Alternate two empty barriers per physical stage so the phases never mix.
constexpr int kBiasOffset = kStages * (kStageBytes + 16) + 32;
constexpr int kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;   // Shared W5 slice arrival
constexpr int kSmem = kHeadBarOffset + 32;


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

// Fused L4 -> L5 head. The tile's 192x256 int8 L4 outputs never leave registers: each warp
// multiplies its 16x256 slice by W5[:, col..col+256) (pre-packed m16n8k32 B fragments,
// w5p[k32][n8][lane]) with 32 mma.m16n8k32, stages the 16x32 int32 partial (one unit) in its
// own already-consumed A rows of the last pipeline stage and adds it into part[unit] with one
// 2 KiB cp.reduce.async.bulk.add.u32 (exact mod 2^32, order-free). Partial layout per unit:
// uint4 index n8 * 32 + lane = {(g, 8n8+2t), (g, 8n8+2t+1), (g+8, 8n8+2t), (g+8, 8n8+2t+1)}.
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
            uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            const uint32_t b0_val = TPOW_RF_BANK_SWAP ? b.y : b.x;
            const uint32_t b1_val = TPOW_RF_BANK_SWAP ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b0_val;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b1_val;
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
        uint32_t* dst = part + size_t((row + warp * 16) / 16) * 512u;
#if TPOW_PART_EVICT_FIRST
        uint64_t part_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 2048, %2;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab), "l"(part_policy) : "memory");
#else
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 2048;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
#endif
    }
    __syncwarp();
}

// wgmma variant: the WG's own consumed panel-1 A rows (8 KiB) hold the tile's pre-swizzled W5
// slice (two 32x128 B SW128 K-major panels, same virtual-K order as w5p); 8 async RS wgmmas.
__device__ __forceinline__ void head_epilogue_wg(uint32_t* c, int row, int col, const uint32_t* bias,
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
            const uint32_t b0_val = TPOW_RF_BANK_SWAP ? b.y : b.x;
            const uint32_t b1_val = TPOW_RF_BANK_SWAP ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b0_val;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b1_val;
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
#if TPOW_PART_EVICT_FIRST
        uint64_t part_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab), "l"(part_policy) : "memory");
#else
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;\n"
                     "cp.async.bulk.wait_group.read 0;"
                     :: "l"(dst), "r"(slab) : "memory");
#endif
    }
    __syncwarp();
}

#if TPOW_HEAD_OPT && TPOW_HEAD_WGMMA
// Overlapped RS-WGMMA head epilogue:
// TPOW_HEAD_REDG == 1 (default):
//   1. Quantize all kc=0..7 into a[8][4] while WG1/WG0 finish t=15 (eliminates GMMA queue stall on WG2).
//   2. Skip WG2 self-wait on hbar, launch 1x8 RS-WGMMA batch, hide Window 1 (next[kSplit..127]=kOffset).
//   3. Immediately release_stage(1) after warpgroup_wait<0>() (eliminates 48 KiB SMEM staging, BAR.SYNC,
//      UBLKRED, wait_group.read 0, and cluster-peer stage-1 stall!).
//   4. Emit 16x 128B-coalesced fire-and-forget REDG.E.ADD.EF with zero-WAR Window 2 refill.
// TPOW_HEAD_REDG == 0: baseline 2x4 RS-WGMMA + SMEM-staged UBLKRED fallback.
#if TPOW_UGPU_PIPE_ACTIVE
struct FrontWeightMaps {
    CUtensorMap both;
};
#if TPOW_BACK_NVL5D
struct BackWeightMaps {
    CUtensorMap both;
    CUtensorMap half;
};
__device__ __constant__ unsigned kBackWeightPhase;
#endif
__device__ __constant__ unsigned kFrontWeightPhase;

#if TPOW_X_TMA128
constexpr unsigned kXLine = 128u;
static_assert(kXBytes == 2u * 96u * kXLine && kActStride == 384u * kXLine);
bool encode_x_tma128(CUtensorMap* out, int8_t* src, size_t bytes) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000,
                                         cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess || (bytes % kXLine) != 0u ||
        bytes / kXLine > 0x7fffffffu) return false;
    const cuuint64_t size[] = {kXLine, bytes / kXLine}, stride[] = {kXLine};
    const cuuint32_t tile[] = {kXLine, 96u}, step[] = {1u, 1u};
    constexpr CUtensorMapL2promotion l2p =
        (TPOW_X_TMA_L2P == 128) ? CU_TENSOR_MAP_L2_PROMOTION_L2_128B :
        (TPOW_X_TMA_L2P == 64)  ? CU_TENSOR_MAP_L2_PROMOTION_L2_64B :
                                  CU_TENSOR_MAP_L2_PROMOTION_NONE;
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, src, size, stride, tile, step,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  l2p, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}

__device__ __forceinline__ void load_x_half_tma(const CUtensorMap* map, unsigned line, unsigned dst,
                                                unsigned bar, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(line), "r"(bar), "h"(mask), "l"(policy) : "memory");
}
#endif

// Shared 2D wide-row (2048 B) TMA descriptor covering contiguous W3+W4 (32 MiB, e6ff8a96 + 1958a044).
bool encode_linear_back_2d(CUtensorMap* out, int8_t* w3, const int8_t* w4) {
    if (w4 != w3 + (16ull << 20)) return false;
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000,
                                         cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t dims[] = {256ull, 16384ull};
    const cuuint64_t strides[] = {2048ull};
    const cuuint32_t box[] = {256u, 16u}, elem[] = {1u, 1u};
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT64, 2, w3, dims, strides, box, elem,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}

template<bool Multicast>
__device__ __forceinline__ void load_w34_2d(const CUtensorMap* map, unsigned block_idx, unsigned dst,
                                            unsigned bar, uint16_t mask, uint64_t policy) {
    if constexpr (Multicast) {
        asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                     :: "r"(dst), "l"(map), "r"(0u), "r"(block_idx << 4u), "r"(bar), "h"(mask), "l"(policy) : "memory");
    } else {
        (void)mask;
        asm volatile("cp.async.bulk.tensor.2d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                     "[%0], [%1, {%2, %3}], [%4], %5;"
                     :: "r"(dst), "l"(map), "r"(0u), "r"(block_idx << 4u), "r"(bar), "l"(policy) : "memory");
    }
}

// 3D TMA descriptor for VMM-homed Y2: 6 x 4 KiB planes at 128 MiB stride (box_planes=3 for 4x4, 6 for 4x2/1x2).
bool encode_x_home_3d(CUtensorMap* out, int8_t* src, unsigned box_planes) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000,
                                         cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t dims[] = {128ull, uint64_t(kHomeRun) * 16384ull, uint64_t(kHomeHandles)};
    const cuuint64_t strides[] = {128ull, uint64_t(kHomeHandleBytes)};
    const cuuint32_t box[] = {128u, 32u, box_planes}, elem[] = {1u, 1u, 1u};
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 3, src, dims, strides, box, elem,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}

template<bool UseHint = true>
__device__ __forceinline__ void load_x_home_3d(const CUtensorMap* map, unsigned line, unsigned plane_z,
                                               unsigned dst, unsigned bar, uint16_t mask, uint64_t policy) {
    if constexpr (UseHint) {
        asm volatile("cp.async.bulk.tensor.3d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1, {%2, %3, %4}], [%5], %6, %7;"
                     :: "r"(dst), "l"(map), "r"(0u), "r"(line), "r"(plane_z), "r"(bar), "h"(mask), "l"(policy) : "memory");
    } else {
        (void)policy;
        asm volatile("cp.async.bulk.tensor.3d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster "
                     "[%0], [%1, {%2, %3, %4}], [%5], %6;"
                     :: "r"(dst), "l"(map), "r"(0u), "r"(line), "r"(plane_z), "r"(bar), "h"(mask) : "memory");
    }
}

// 3D strided TMA for near-L2 X1 (uGPU_A) & Y1 (uGPU_B) activation rings:
// dims {128, 32, kNearTotalSectors}, strides {128, 4096}, box {128, 32, box_z}, elemStride {1, 1, 3}.
// box_z=9 loads 3 sectors (12 KiB) at {z, z+3, z+6}; box_z=18 loads 6 sectors (24 KiB) at {z, z+3, ..., z+15}.
bool encode_x_near_3d(CUtensorMap* out, int8_t* src, unsigned box_z) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000,
                                         cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t dims[] = {128ull, 32ull, uint64_t(kNearTotalSectors)};
    const cuuint64_t strides[] = {128ull, 4096ull};
    const cuuint32_t box[] = {128u, 32u, box_z}, elem[] = {1u, 1u, 3u};
    constexpr CUtensorMapL2promotion l2p =
        (TPOW_X_TMA_L2P == 128) ? CU_TENSOR_MAP_L2_PROMOTION_L2_128B :
        (TPOW_X_TMA_L2P == 64)  ? CU_TENSOR_MAP_L2_PROMOTION_L2_64B :
                                  CU_TENSOR_MAP_L2_PROMOTION_NONE;
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 3, src, dims, strides, box, elem,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  l2p, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}

__device__ __forceinline__ void load_x_near_3d(const CUtensorMap* map, unsigned sec_z, unsigned dst,
                                               unsigned bar, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.3d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3, %4}], [%5], %6, %7;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(0u), "r"(sec_z), "r"(bar), "h"(mask), "l"(policy) : "memory");
}

// Cyclic %clock-aligned 64 KiB side-pair weight stream (f53a7201): 3 bulk copies wrapping across two 32 KiB panels.
__device__ __forceinline__ void load_side_weight_cyclic(const int8_t* wbase, unsigned panel0, unsigned col,
                                                        unsigned dst, unsigned bar, uint64_t pol_el) {
    uint32_t clk;
    asm volatile("mov.u32 %0, %%clock;" : "=r"(clk));
    const unsigned rot = (clk * TPOW_SIDE_ROT) & 65408u; // 128B-aligned in [0, 65536)
    const unsigned h0 = rot >> 15u;
    const unsigned split = rot & 32640u;
    const int8_t* s0 = wbase + ((panel0 + h0) * 4096u + col) * 128u;
    const int8_t* s1 = wbase + ((panel0 + (h0 ^ 1u)) * 4096u + col) * 128u;
    const unsigned d0 = dst + h0 * kPanelBytes + kXBytes;
    const unsigned d1 = dst + (h0 ^ 1u) * kPanelBytes + kXBytes;
    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1], %2, [%3], %4;"
                 :: "r"(d0 + split), "l"(s0 + split), "r"(32768u - split), "r"(bar), "l"(pol_el) : "memory");
    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1], 32768, [%2], %3;"
                 :: "r"(d1), "l"(s1), "r"(bar), "l"(pol_el) : "memory");
    if (split != 0u) {
        asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                     "[%0], [%1], %2, [%3], %4;"
                     :: "r"(d0), "l"(s0), "r"(split), "r"(bar), "l"(pol_el) : "memory");
    }
}
#endif

// Adapted from dadon fa7fc20d for the routed projection only.
// Use the last aligned vector of shared storage after the W5 barrier.
// The high t15 packet is a separate subset of the original 112 KiB.
// Its mbarrier is the free 8-byte word between W5 and the reset vector.
template<bool Early, bool SwapAB = true, class BackMapsT = FrontWeightMaps>
__device__ __forceinline__ void post_h4_hi(unsigned base, unsigned meta, unsigned it,
                                           uint16_t xmask, uint16_t wmask
#if TPOW_BACK_NVL5D
                                           , const BackMapsT* bweights
#endif
#if TPOW_X_TMA128
                                           , const CUtensorMap* x_ring
#endif
) {
    static_assert(TPOW_KREUSE && !TPOW_Y3_EN_PURE && kStages == 2);
    static_assert(kStageBytes == 114688u && kXBytes == 24576u && kWBytes == 32768u);
    static_assert((kHeadBarOffset & 7u) == 0u && kSmem >= kHeadBarOffset + 32u);
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    constexpr Transfer a = transfer<true>(fixed, 0u, 15u);
    constexpr Transfer b = transfer<true>(fixed, 1u, 15u);
    static_assert(a.x && a.w && !a.bias && a.bytes == kStageBytes);
    static_assert(b.x && b.w && !b.bias && b.bytes == kStageBytes);
    static_assert((a.panel ^ 30u) == 0u && (b.panel ^ 30u) == 28u);
    const unsigned ready = base + kStages * kStageBytes;
    const unsigned empty = ready + 8u * kStages;
    const unsigned fast = base + kHeadBarOffset + 8u;
    const unsigned rest = ready + 8u;
    constexpr bool kBal = (TPOW_BALANCED_H4_T15 != 0) && !TPOW_BACK_NVL5D && (__CUDACC_VER_MAJOR__ >= 13);
    constexpr unsigned slice = kXBytes / 2u;
    constexpr unsigned fast_bytes = kBal ? kPanelBytes : (kWBytes + 1u * slice);
    constexpr unsigned rest_bytes = kStageBytes - fast_bytes;
    const unsigned row = (meta >> 2u) & 3u;
    const unsigned col = PipeRoute44::col(blockIdx.x);
    const unsigned fc = (meta >> 4u) & 15u;
    const unsigned stage = base + kStageBytes;
    const unsigned panel = transfer<true>(fixed, it, 15u).panel ^ 30u;
    const unsigned d = row ^ col;
    if constexpr (Early) {
        if (kBal || d < 2u || d == 2u) wait_empty(empty + 32u, it & 1u);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(fast), "r"(fast_bytes) : "memory");
    } else {
        wait_empty(empty + 8u, 1u);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(rest), "r"(rest_bytes) : "memory");
    }
    const unsigned bar = Early ? fast : rest;
    if (kBal ? (Early ? (d >= 2u) : (d < 2u)) : (Early ? d == 2u : col < 3u)) {
        const unsigned slot = kBal ? (Early ? (5u - d) : (d ^ 1u)) : (Early ? 3u : col);
        const unsigned delta = (slot & 1u) * slice;
        const unsigned dst = stage + (slot >> 1u) * kPanelBytes + delta;
        uint64_t pol;
        asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
#if TPOW_X_TMA128
        const unsigned byte_off = y3_regular_base(row, it) + act_offset_tile(panel, row & 1u)
                                + (slot >> 1u) * kActStride + delta;
        load_x_half_tma(x_ring, byte_off / kXLine, dst, bar, xmask, pol);
#else
        const int8_t* src = c_pipe.ring_main + y3_regular_base(row, it)
                          + act_offset_tile(panel, row & 1u) + (slot >> 1u) * kActStride + delta;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst), "l"(src), "r"(bar), "h"(xmask), "l"(pol), "n"(slice) : "memory");
#endif
    }
    if (kBal ? (Early ? (d < 2u) : (d >= 2u)) : (Early ? d < 2u : (kAlternateWeight ? (row >= 2u) : (row < 2u)))) {
        constexpr unsigned span = kWBytes / 2u;
        const unsigned half_bit = Early ? d : (row & 1u);
        const unsigned dst = stage + unsigned(Early) * kPanelBytes + kXBytes + half_bit * span;
        uint64_t pol;
        asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol));
#if TPOW_BACK_NVL5D
        const unsigned wp = panel + unsigned(Early);
        const unsigned pbit = ((kBackWeightPhase >> (wp >> 1u)) ^ (0x6996u >> fc) ^ unsigned(!SwapAB)) & 1u;
        const unsigned y = ((fc & 1u) << 6u) | (pbit << 5u);
        const unsigned z = (fc & 2u);
        const unsigned w = (fc & 4u) >> 1u;
        const unsigned v = (wp << 2u) | ((fc & 8u) >> 2u) | half_bit;
        asm volatile("cp.async.bulk.tensor.5d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8, %9;"
                     :: "r"(dst), "l"(&bweights->half), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                        "r"(bar), "h"(wmask), "l"(pol) : "memory");
#else
        const auto src = c_pipe.w4 + ((panel + unsigned(Early)) * 4096u + fc * 256u) * 128u + half_bit * span;
        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1], %5, [%2], %3, %4;"
                     :: "r"(dst), "l"(src), "r"(bar), "h"(wmask), "l"(pol), "n"(span) : "memory");
#endif
    }
}

// Only sources that overwrite this receiver's retired upper panel
// get a vote. All 128 lanes have already executed wait_group 1.
__device__ __forceinline__ void return_h4_high(unsigned release) {
    static_assert(TPOW_HOIST_MAPA && TPOW_ASYM_REL);
    if (threadIdx.x >= 32u) return;
    unsigned rank;
#if defined(__CUDA_ARCH__) && __CUDA_ARCH__ >= 900
    asm("mov.u32 %0, %%cluster_ctarank;" : "=r"(rank));
#else
    rank = blockIdx.x & 15u;
#endif
    const unsigned lane = threadIdx.x & 31u;
    if constexpr (kDenseReturn) {
        const unsigned tmask = c_h4_hi_tmask[rank];
        asm volatile("barrier.sync 7, 96;" ::: "memory");
        if (lane < 7u && (tmask & (1u << lane)))
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                         :: "r"(release + 32u) : "memory");
    } else {
        const unsigned mask = (unsigned(PipeRoute44::x_mask(rank)) & 0x6060u) |
                              (unsigned(PipeRoute44::w_mask(rank)) & 0x0f0fu);
        asm volatile("barrier.sync 7, 96;" ::: "memory");
        if (threadIdx.x < 16u && (mask & (1u << lane)))
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                         :: "r"(release + 32u) : "memory");
    }
}

// The other two groups posted their full t13 receipts at BAR7.
// WG0 waits for both K128 groups before returning this second credit.
__device__ __forceinline__ void return_h4_low(unsigned release) {
    static_assert(TPOW_HOIST_MAPA && TPOW_ASYM_REL);
    if constexpr (kDenseReturn) {
#if TPOW_BALANCED_H4_T15 && !TPOW_BACK_NVL5D && (__CUDACC_VER_MAJOR__ >= 13)
        const unsigned lane = threadIdx.x;
        if (lane < 7u) {
            unsigned rank;
#if defined(__CUDA_ARCH__) && __CUDA_ARCH__ >= 900
            asm("mov.u32 %0, %%cluster_ctarank;" : "=r"(rank));
#else
            rank = blockIdx.x & 15u;
#endif
            const unsigned tmask = c_h4_lo_tmask[rank];
            if (tmask & (1u << lane))
                asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                             :: "r"(release + 8u) : "memory");
        }
#else
        if (unsigned(threadIdx.x) - 2u < 5u)
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                         :: "r"(release + 8u) : "memory");
#endif
    } else {
        const unsigned rank = blockIdx.x & 15u;
        const unsigned mask = unsigned(PipeRoute44::x_mask(rank)) |
                              (unsigned(PipeRoute44::w_mask(rank)) & (kAlternateWeight ? 0x0000c33cu : 0x00003cc3u));
        const unsigned lane = threadIdx.x & 31u;
        if (threadIdx.x < 16u && (mask & (1u << lane)))
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                         :: "r"(release + 8u) : "memory");
    }
}

// WG0's elected lane posted next t0 after the Y3 acquire and
// global async-proxy fence. BAR7 and all peer turns on empty[3] must
// retire W5 and the rest of the prior t15 packet before the new t1 X.
__device__ __forceinline__ void post_retained_h4_t1(unsigned stage, unsigned tile_row
#if TPOW_X_TMA128
                                                    , const CUtensorMap* x_ring
#endif
) {
    static_assert(TPOW_KREUSE && !TPOW_Y3_EN_PURE && kStages == 2);
    static_assert(kXBytes == 24576u && kPanelBytes == 57344u);
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    constexpr Transfer a = transfer<true>(fixed, 1u, 1u);
    constexpr Transfer b = transfer<true>(fixed, 2u, 1u);
    static_assert(a.x && !a.w && !a.bias && a.bytes == 2u * kXBytes);
    static_assert(b.x && !b.w && !b.bias && b.bytes == 2u * kXBytes);
    static_assert((a.panel ^ 30u) == 0u && (b.panel ^ 30u) == 28u);
    const unsigned ready = stage + kStageBytes;
    const unsigned empty = ready + 8u * kStages;
    const unsigned bar = ready + 8u;
    wait_empty(empty + 24u, 1u);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(2u * kXBytes) : "memory");
    const unsigned rq = tile_row & 3u;
    const unsigned it = (tile_row >> 2u) + 1u;
    const unsigned panel = transfer<true>(fixed, it, 1u).panel ^ 30u;
    const unsigned col = PipeRoute44::col(blockIdx.x);
    constexpr unsigned slice = kXBytes / 2u;
    const unsigned delta = (col & 1u) * slice;
    const unsigned dst = stage + (col >> 1u) * kPanelBytes + delta;
    const uint16_t mask = PipeRoute44::x_mask(blockIdx.x);
    uint64_t pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
#if TPOW_X_TMA128
    const unsigned byte_off = y3_regular_base(rq, it) + act_offset_tile(panel, rq & 1u)
                            + (col >> 1u) * kActStride + delta;
    load_x_half_tma(x_ring, byte_off / kXLine, dst, bar, mask, pol);
#else
    const int8_t* src = c_pipe.ring_main + y3_regular_base(rq, it)
                      + act_offset_tile(panel, rq & 1u) + (col >> 1u) * kActStride + delta;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1], %5, [%2], %3, %4;"
                 :: "r"(dst), "l"(src), "r"(bar), "h"(mask), "l"(pol), "n"(slice) : "memory");
#endif
}

static_assert(((kHeadBarOffset + 16) & 15) == 0 && kHeadBarOffset + 32 <= kSmem);
__device__ __forceinline__ void refill4(uint32_t* v, uint32_t address) {
    asm volatile("ld.shared.v4.u32 {%0, %1, %2, %3}, [%4];"
                 : "=r"(v[0]), "=r"(v[1]), "=r"(v[2]), "=r"(v[3]) : "r"(address));
}

template<int M, int N, bool UseGprKoff = false, bool UblkOpt = (TPOW_HEAD_UBLK_OPT != 0), bool W5Tma = (TPOW_W5_TMA != 0), bool Routed = false, int BiasPairs = 4, bool LivePair = false, bool JitRing = false>
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, unsigned tile_row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg,
                                                     const uint2* prefetched, uint32_t* next,
                                                     unsigned release, unsigned elected,
                                                     uint64_t part_pol_in = 0ull, uint32_t rkoff = 0u, bool have_next = false
#if TPOW_X_TMA128
                                                     , const CUtensorMap* x_ring = nullptr
#endif
) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;

    auto quant_kc = [&](int kc, uint32_t out_a[4]) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = (kc * 4 + jj < BiasPairs) ? prefetched[kc * 4 + jj]
                                                : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            const uint32_t b0_val = TPOW_RF_BANK_SWAP ? b.y : b.x;
            const uint32_t b1_val = TPOW_RF_BANK_SWAP ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b0_val;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b1_val;
            }
        }
        out_a[0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        out_a[1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        out_a[2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        out_a[3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    };

    uint32_t h[16];
    #pragma unroll
    for (int i = 0; i < 16; ++i) h[i] = (i & 1) ? kHeadStartOdd : kHeadStart;
    constexpr int kSplit = 128 - TPOW_HEAD_MOV_SPLIT;
    static_assert((kSplit & 1) == 0);

#if TPOW_HEAD_REDG
    (void)elected;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) quant_kc(kc, a[kc]);

    if (W5Tma || wg != 2) wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    uint64_t bsm_desc = (1ull << 62) | (64ull << 32) | (1ull << 16) | uint64_t(bsm >> 4);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            bsm_desc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
        if (kc < 7) bsm_desc += ((kc & 3) == 3) ? 250ull : 2ull;
    }
#endif
    cute::warpgroup_commit_batch();
    if constexpr (Routed && __CUDACC_VER_MAJOR__ < 13) {
        if (wg == 2) asm volatile("barrier.arrive 10, 256;" ::: "memory");
    }
    asm volatile("bar.warp.sync 0xffffffff;" ::: "memory");

    if constexpr (false && Routed && kSplit == 96) {
        #pragma unroll
        for (int i = kSplit; i < 128; i += 8) {
            refill4(next + i, hbar + 16);
            set_koff_pair<true, UseGprKoff>(next[i + 4], next[i + 5], rkoff);
            set_koff_pair<true, UseGprKoff>(next[i + 6], next[i + 7], rkoff);
        }
    } else {
        #pragma unroll
        for (int i = kSplit; i < 128; i += 2) {
            set_koff_pair<true, UseGprKoff>(next[i], next[i + 1], rkoff);
        }
    }

    static_assert(uint64_t(kBatchUnits) * 512u < (1ull << 32));
    const unsigned dst_row = (Routed && JitRing) ? (tile_row & 15u) : tile_row;
#if TPOW_PART_HOME_ACTIVE
    const unsigned unit_u = dst_row * 12u + unsigned(warp);
    uint32_t* dst = tpow_part_home::unit_ptr(part, unit_u) + unsigned(lane) * 2u;
#else
    const unsigned lane_word = ((threadIdx.x & ~31u) << 4) + (threadIdx.x & 31u) * 2u;
    uint32_t* dst = Routed ? part + (dst_row * 6144u + lane_word)
                           : part + (size_t(tile_row) * 12u + unsigned(warp)) * 512u + unsigned(lane) * 2u;
#endif
    if constexpr (Routed) asm volatile("" : "+l"(dst) :: "memory");
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    // Stage 1 (bsm) is completely consumed; release immediately before global REDG.E.ADD!
    release_stage<M, N, Routed, LivePair>(release + 16u, 1);

#if TPOW_RED_EF
    uint64_t red_pol;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(red_pol));
#endif
    constexpr int kPerRed = kSplit / 16;
    constexpr int kExtra = (kSplit >= 16) ? ((kSplit - 16) / 16) : 0;
    #pragma unroll
    for (int idx = 0; idx < 16; ++idx) {
        if ((idx & 1) == 0) {
            const uint32_t lo = h[idx];
            const uint64_t pair = (uint64_t(h[idx + 1]) << 32) | lo;
#if TPOW_RED_EF
            asm volatile("red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, %2;"
                         :: "l"(dst + idx * 32), "l"(pair), "l"(red_pol) : "memory");
#else
            asm volatile("red.relaxed.gpu.global.add.u64 [%0], %1;"
                         :: "l"(dst + idx * 32), "l"(pair) : "memory");
#endif
        }
        if constexpr (false && Routed && kSplit == 96) {
            if ((idx & 1) == 0) refill4(next + 4 * idx, hbar + 16);
            else {
                set_koff_pair<true, UseGprKoff>(next[4 * idx], next[4 * idx + 1], rkoff);
                set_koff_pair<true, UseGprKoff>(next[4 * idx + 2], next[4 * idx + 3], rkoff);
            }
            if ((idx & 3) == 0) refill4(next + 64 + 2 * idx, hbar + 16);
            else if ((idx & 3) >= 2) set_koff_pair<true, UseGprKoff>(next[64 + 2 * idx], next[65 + 2 * idx], rkoff);
        } else if constexpr (kSplit >= 16 && (kSplit % 16) == 0) {
            // Delay resetting next[0..15] (which alias h[0..15]) until after all 8 REDG.E.ADD.64 issue.
            const int base_e = 16 + idx * kExtra;
            #pragma unroll
            for (int j = 0; j + 1 < kExtra; j += 2) {
                set_koff_pair<true, UseGprKoff>(next[base_e + j], next[base_e + j + 1], rkoff);
            }
            if constexpr ((kExtra & 1) != 0) {
                set_koff_one<true, UseGprKoff>(next[base_e + kExtra - 1], rkoff);
            }
        } else {
            #pragma unroll
            for (int j = 0; j + 1 < kPerRed; j += 2) {
                set_koff_pair<true, UseGprKoff>(next[idx * kPerRed + j], next[idx * kPerRed + j + 1], rkoff);
            }
            if constexpr ((kPerRed & 1) != 0) {
                set_koff_one<true, UseGprKoff>(next[idx * kPerRed + kPerRed - 1], rkoff);
            }
        }
    }
    if constexpr (kSplit >= 16 && (kSplit % 16) == 0) {
        #pragma unroll
        for (int i = 0; i < 16; i += 2) {
            set_koff_pair<true, UseGprKoff>(next[i], next[i + 1], rkoff);
        }
    }
    if constexpr (Routed) {
        static_assert(M == 4 && N == 4 && W5Tma && kSplit == 96);
        if constexpr (JitRing) {
            // Join warps 1..11 after REDG before next visit's Y3 reader credit (50f7e057 ordering fix).
            if (have_next && tid >= 32) asm volatile("barrier.arrive 5, 384;" ::: "memory");
        }
        if (tid < 32 && elected && have_next)
            post_retained_h4_t1(stage, tile_row
#if TPOW_X_TMA128
                                , x_ring
#endif
            );
    }
    if constexpr (!(kSplit >= 16 && (kSplit % 16) == 0)) {
        #pragma unroll
        for (int i = 16 * kPerRed; i < kSplit; i += 2) {
            set_koff_pair<false, UseGprKoff>(next[i], next[i + 1], rkoff);
        }
    }
#else
    if constexpr (UblkOpt) {
    (void)release;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) quant_kc(kc, a[kc]);

    if (W5Tma || wg != 2) wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    uint64_t bsm_desc = (1ull << 62) | (64ull << 32) | (1ull << 16) | uint64_t(bsm >> 4);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            bsm_desc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
        if (kc < 7) bsm_desc += ((kc & 3) == 3) ? 250ull : 2ull;
    }
#endif
    cute::warpgroup_commit_batch();
    if constexpr (kSplit < 128) {
        asm volatile("bar.warp.sync 0xffffffff;" ::: "memory");
        // Window 1: hide next[kSplit..127] = kOffset behind 1x8 RS-WGMMA.
        #pragma unroll
        for (int i = kSplit; i < 128; i += 2) {
            set_koff_pair<true, UseGprKoff>(next[i], next[i + 1], rkoff);
        }
    }

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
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
    if ((tid & 127) < 32 && elected) {
        uint32_t* dst = part + (size_t(tile_row) * 12u + unsigned(warp)) * 512u;
#if TPOW_PART_EVICT_FIRST
#if TPOW_POL_HOIST
        const uint64_t part_policy = part_pol_in;
#else
        uint64_t part_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
#endif
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(part_policy) : "memory");
#else
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab) : "memory");
#endif
    }

    // Window 2: repopulate next[0..kSplit-1] = kOffset while UBLKRED drains slab.
    asm volatile("" ::: "memory");
    #pragma unroll
    for (int i = 0; i < kSplit; i += 2) {
        set_koff_pair<false, UseGprKoff>(next[i], next[i + 1], rkoff);
    }

    // With TPOW_HEAD_UBLK_DEFER=1, only WG0 waits here (so WG0 issues iter+1 t=1 TMA at top of t=0
    // with zero GMMA-queue stall); WG1 & WG2 jump straight into iter+1 t=0 and drain behind t=0 IGMMA!
    if (!TPOW_HEAD_UBLK_DEFER || wg == 0) {
        if ((tid & 127) < 32 && elected) {
            asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
        }
        __syncwarp();
    }
    } else {
    (void)release;
    (void)elected;
    uint32_t a0[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) quant_kc(kc, a0[kc]);

    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    }
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a0[kc][0], a0[kc][1], a0[kc][2], a0[kc][3], descriptor(bsm + kc * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            kc == 0 ? cute::SM90::GMMA::ScaleOut::Zero : cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    uint32_t a1[4][4];
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) quant_kc(kc + 4, a1[kc]);

    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    }
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a1[kc][0], a1[kc][1], a1[kc][2], a1[kc][3], descriptor(bsm + 4096 + kc * 32),
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
    }
#endif
    cute::warpgroup_commit_batch();

    cute::warpgroup_wait<1>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a0[kc][r]);
    }

    #pragma unroll
    for (int i = kSplit; i < 128; i += 2) {
        set_koff_pair<false, UseGprKoff>(next[i], next[i + 1], rkoff);
    }

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 4; ++kc) {
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a1[kc][r]);
    }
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
        uint32_t* dst = part + (size_t(tile_row) * 12u + unsigned(warp)) * 512u;
#if TPOW_PART_EVICT_FIRST
#if TPOW_POL_HOIST
        const uint64_t part_policy = part_pol_in;
#else
        uint64_t part_policy;
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(part_policy));
#endif
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.L2::cache_hint.add.u32 [%0], [%1], 8192, %2;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab), "l"(part_policy) : "memory");
#else
        asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;\n"
                     "cp.async.bulk.commit_group;"
                     :: "l"(dst), "r"(slab) : "memory");
#endif
    }

    #pragma unroll
    for (int i = 0; i < kSplit; i += 2) {
        set_koff_pair<false, UseGprKoff>(next[i], next[i + 1], rkoff);
    }

    if (tid % 128 == 0) {
        asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory");
    }
    __syncwarp();
    }
#endif
}

#if TPOW_HEAD_REDG && TPOW_L4_TILE_TURN && (__CUDACC_VER_MAJOR__ >= 13)
// Overlapped L4 tile-turn epilogue (54ca3416):
// 1. 64 early accumulator resets (next[64..127]) hidden inside head RS-WGMMA.
// 2. Warp-8 non-blocking stage-1 release (WG0/WG1 never stall on barrier.sync 7).
// 3. Remaining 64 resets (next[0..63]) follow immediately behind head warpgroup_wait<0>().
// 4. Returns h[0..15] into out_h[0..15] so the 8x REDG.E.ADD.64 and Warp-8 post_retained_h4_t1
//    execute inside next tile's step 0 wgmma shadow (0 loop-carried wgmma, 0 C7519, <=168 R)!
template<bool UseGprKoff, int BiasPairs>
__device__ __forceinline__ void head_epilogue_wg_turn(uint32_t* c, const uint32_t* bias,
                                                      unsigned stage, unsigned hbar, int parity,
                                                      const uint2* prefetched, uint32_t* next,
                                                      unsigned release, uint32_t rkoff,
                                                      uint32_t* out_h) {
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;
    (void)bsm;

    auto quant_kc = [&](int kc, uint32_t out_a[4]) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            uint2 b = (kc * 4 + jj < BiasPairs) ? prefetched[kc * 4 + jj]
                                                : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            const uint32_t b0_val = TPOW_RF_BANK_SWAP ? b.y : b.x;
            const uint32_t b1_val = TPOW_RF_BANK_SWAP ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b0_val;
                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b1_val;
            }
        }
        out_a[0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
        out_a[1] = pack_top(v[1][0], v[1][1], v[1][2], v[1][3]);
        out_a[2] = pack_top(v[0][4], v[0][5], v[0][6], v[0][7]);
        out_a[3] = pack_top(v[1][4], v[1][5], v[1][6], v[1][7]);
    };

    uint32_t h[16];
    #pragma unroll
    for (int i = 0; i < 16; ++i) h[i] = (i & 1) ? kHeadStartOdd : kHeadStart;

    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) quant_kc(kc, a[kc]);

    wait_stage(hbar, parity);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    cute::warpgroup_arrive();
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    uint64_t bsm_desc = (1ull << 62) | (64ull << 32) | (1ull << 16) | uint64_t(bsm >> 4);
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
#if TPOW_USE_SAT
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(
#else
        cute::SM90::GMMA::MMA_64x32x32_S32S8S8_RS_TN::fma(
#endif
            a[kc][0], a[kc][1], a[kc][2], a[kc][3],
            bsm_desc,
            h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
            h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15],
            cute::SM90::GMMA::ScaleOut::One);
        if (kc < 7) bsm_desc += ((kc & 3) == 3) ? 250ull : 2ull;
    }
#endif
    cute::warpgroup_commit_batch();
    asm volatile("bar.warp.sync 0xffffffff;" ::: "memory");

    // 64 early start-value resets hidden behind the 8 head RS-WGMMAs.
    #pragma unroll
    for (int i = 64; i < 128; i += 2) {
        set_koff_pair<true, UseGprKoff>(next[i], next[i + 1], rkoff);
    }

    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    // Non-blocking stage-1 release for WG0/WG1; Warp 8 performs cluster arrives on empty[3].
    release_stage_wg2_slot1(release + 16u);

    // Remaining 64 start-value resets immediately behind head wgmma (so step 0 of iter+1 issues at once!).
    #pragma unroll
    for (int i = 0; i < 64; i += 2) {
        set_koff_pair<true, UseGprKoff>(next[i], next[i + 1], rkoff);
    }

    #pragma unroll
    for (int i = 0; i < 16; ++i) out_h[i] = h[i];
}

__device__ __forceinline__ void emit_head_redg(const uint32_t* h, uint32_t* __restrict__ part, unsigned row) {
    const unsigned lw = ((threadIdx.x & ~31u) << 4) + (threadIdx.x & 31u) * 2u;
    uint32_t* dst = part + (row * 6144u + lw);
    asm volatile("" : "+l"(dst) :: "memory");
#if TPOW_RED_EF
    uint64_t rpol;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(rpol));
#endif
    #pragma unroll
    for (int ri = 0; ri < 16; ri += 2) {
        const uint64_t pr = (uint64_t(h[ri + 1]) << 32) | uint64_t(h[ri]);
#if TPOW_RED_EF
        asm volatile("red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, %2;"
                     :: "l"(dst + ri * 32), "l"(pr), "l"(rpol) : "memory");
#else
        asm volatile("red.relaxed.gpu.global.add.u64 [%0], %1;"
                     :: "l"(dst + ri * 32), "l"(pr) : "memory");
#endif
    }
}
#endif
#endif

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length,
       unsigned part_row_base = 0u) {
    constexpr bool kWideAct = !HEAD && (TPOW_CONTIG_L13 != 0);
    constexpr unsigned kFullSteps = kWideAct ? (kLayerK * kTilesPerBlock) : kTilesPerBlock;
    const unsigned grid_steps = Full ? kFullSteps : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)) ||
                  (M == 4 && (N == 2 || N == 4)));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr bool kAsymInit = (TPOW_ASYM_REL != 0) && (M == 4);
    const int consumers = ((kAsymInit && ((blockIdx.x & 2u) != 0u)) ? N : (M + N - 1)) - int(remote_only<M, N>);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(consumers));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + 16 + s * 8), "r"(consumers));
        }
        if constexpr (HEAD && TPOW_HEAD_WGMMA)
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
#if TPOW_UGPU_LOCAL
    const unsigned bid_const = (M * N == 16)
        ? (unsigned(c_ugpu_main_lcid[blockIdx.x >> 4]) * 16u + (blockIdx.x & 15u))
        : (blockIdx.x + ((M * N == 8 && M >= 2 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u));
#else
    const unsigned bid_const = blockIdx.x + ((M * N == 8 && M >= 2 && gridDim.x < kMainBlocks) ? kMainBlocks : 0u);
#endif
    const unsigned steps = (!Full && TPOW_FINE_TAIL && M == 1 && N == 2 && bid_const >= kSideBlocks - 4u)
                         ? (length & ~3u) : grid_steps;
#if TPOW_ISSUE_DIET
    uint64_t pol_ef = 0, pol_el = 0;
#if TPOW_POL_HOIST
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
#else
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
#endif
    const unsigned r_c = blockIdx.x % M, c_c = blockIdx.x / M % N;
    constexpr unsigned kRowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
    constexpr unsigned kPerPanel = N == 2 ? 1 : ((M == 4 && N == 4) ? 2 : 4);
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;
    const unsigned x_half_c = c_c / kPerPanel;
    const unsigned x_off_c = (c_c % kPerPanel) * kXSliceBytes;
    const unsigned x_dst_off_c = x_half_c * kPanelBytes + x_off_c;
    const unsigned x_src_off_c = x_half_c * kActStride + x_off_c;
#if TPOW_TMA_MASK_HOIST
    uint16_t x_mcast_c = (M == 2) ? (r_c ? uint16_t(kRowMask << 1) : uint16_t(kRowMask)) : uint16_t(kRowMask << r_c);
    const unsigned w_dst_off_c = (r_c & 1u) * kPanelBytes + kXBytes;
    constexpr unsigned kColMask0 = (1u << M) - 1u;
    uint16_t w_mcast_c = uint16_t(kColMask0 << ((unsigned(M) * c_c) & 15u));
    if (tid < 32 && elected) {
        asm("" : "+h"(x_mcast_c), "+h"(w_mcast_c));
    }
#else
    const uint16_t x_mcast_c = uint16_t(kRowMask << r_c);
    const unsigned w_dst_off_c = (r_c & 1u) * kPanelBytes + kXBytes;
    const uint16_t w_mcast_c = uint16_t(((1u << M) - 1u) << (unsigned(M) * c_c));
#endif
#endif
    auto issue_tile = [&](const Tile& tile, unsigned it, unsigned t) {
        const auto tx = transfer<HEAD>(tile, it, t);
        const unsigned col = tile.col * 256;
        const unsigned s = t % kStages;
        const unsigned dst = base + s * kStageBytes;
        const unsigned bar = ready + 8 * s;
        // Keep every slot's arrival/empty protocol intact even when a
        // resident operand survives. Each tile advances each parity 8 times.
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(bar), "r"(tx.bytes) : "memory");
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset + tile.bank * kBiasBytes),
                            "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
#if TPOW_ISSUE_DIET
        if (tx.x) {
            uint64_t activation = pol_ef;
            if constexpr (TPOW_X_HINT) {
                if (!tile.x_evict_first)
                    asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(activation));
            }
            const int8_t* input = x + act_offset_tile_sel<kWideAct>(tx.panel, tile.row);
            if constexpr (N == 1) {
                #pragma unroll
                for (int p = 0; p < 2; ++p) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                    "r"(bar), "l"(activation) : "memory");
                }
            } else if constexpr (2 * kPerPanel == unsigned(N)) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_dst_off_c),
                                "l"(input + x_src_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
            } else {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_off_c),
                                "l"(input + x_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + kPanelBytes + x_off_c),
                                "l"(input + kActStride + x_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(activation), "n"(kXSliceBytes) : "memory");
            }
        }
        if (tx.w) {
            if constexpr (M == 1) {
                #pragma unroll
                for (unsigned p = 0; p < 2; ++p) {
                    const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes + kXBytes), "l"(src), "r"(bar), "l"(pol_el) : "memory");
                }
            } else if constexpr (M == 2) {
                const int8_t* src = w + ((tx.panel + r_c) * 4096 + col) * 128;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 32768, [%2], %3, %4;"
                             :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar), "h"(w_mcast_c), "l"(pol_el) : "memory");
            } else {
                if (r_c < 2u) {
                    const int8_t* src = w + ((tx.panel + r_c) * 4096 + col) * 128;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst + w_dst_off_c), "l"(src), "r"(bar), "h"(w_mcast_c), "l"(pol_el) : "memory");
                }
            }
        }
#else
        const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N;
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
            const int8_t* input = x + act_offset_tile_sel<kWideAct>(tx.panel, tile.row);
            if constexpr (N == 1) {
                #pragma unroll
                for (int p = 0; p < 2; ++p) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 24576, [%2], %3;"
                                 :: "r"(dst + p * kPanelBytes), "l"(input + p * kActStride),
                                    "r"(bar), "l"(activation) : "memory");
                }
            } else {
                // A 1x2 pair shares one row: rank c sends *all* of X panel c
                // to mask 3. Larger clusters distribute eight 48-row slices.
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                constexpr unsigned perPanel = N == 2 ? 1 : 4;
                constexpr unsigned bytes = kXBytes / perPanel;
                #pragma unroll
                for (unsigned slice = c; slice < 2 * perPanel; slice += N) {
                    unsigned half = slice / perPanel, offset = (slice % perPanel) * bytes;
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dst + half * kPanelBytes + offset),
                                    "l"(input + half * kActStride + offset), "r"(bar),
                                    "h"(uint16_t(rowMask << r)), "l"(activation), "n"(bytes) : "memory");
                }
            }
        }
        if (tx.w) {
            uint64_t policy;
            asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
            #pragma unroll
            for (unsigned p = r; p < 2; p += M) {
                const int8_t* src = w + ((tx.panel + p) * 4096 + col) * 128;
                unsigned b = dst + p * kPanelBytes + kXBytes;
                if constexpr (M == 1) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3;"
                                 :: "r"(b), "l"(src), "r"(bar), "l"(policy) : "memory");
                } else {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(b), "l"(src), "r"(bar), "h"(uint16_t(((1u << M) - 1u) << (unsigned(M) * c))), "l"(policy) : "memory");
                }
            }
        }
#endif
    };
    auto issue = [&](unsigned it, unsigned t) {
        if (tid < 32 && elected && it < steps) {
            const auto tile = tile_at_dispatch<M, N>(bid_const, it, grid_steps);
            issue_tile(tile, it, t);
        }
    };
    issue(0, 0);

    constexpr bool kUseGprKoff = (!HEAD && (TPOW_GPR_KOFF == 1 || TPOW_GPR_KOFF == 2)) ||
                                 (HEAD && (TPOW_GPR_KOFF == 2 || TPOW_GPR_KOFF == 3));
    uint32_t rkoff = kOffset;
    if constexpr (kUseGprKoff) {
        asm("" : "+r"(rkoff));
    }
    // Repopulate each group of offset registers as the epilogue consumes it.
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    // Only the low descriptor word changes. Keep all offsets in 16-byte units.
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
#if TPOW_SHFL_DESC
    constexpr bool kShflDesc = Full && !(M == 4 && N == 4 && HEAD);
    uint32_t axq[4], bwq[4];
    if constexpr (kShflDesc) {
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            axq[q] = __shfl_sync(0xffffffffu, ax + unsigned((q / 2) * 256 + (q % 2) * 2), 0);
            bwq[q] = __shfl_sync(0xffffffffu, bw + wire::mma_step<TPOW_W_SWIZZLE>(q), 0);
        }
    }
#endif
    constexpr bool kHeadUblkDefer = HEAD && TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && !TPOW_HEAD_REDG &&
                                    TPOW_HEAD_UBLK_OPT && TPOW_HEAD_UBLK_DEFER;
    #pragma unroll 1
    for (unsigned iter = 0; iter < steps; ++iter) {
        const unsigned bid = bid_const;
        const auto tile = tile_at_dispatch<M, N>(bid, iter, grid_steps);
        const int row = tile.row * 192, col = tile.col * 256;
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = (HEAD && !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA)) ? kOffset : next[i];
        const auto* tile_bias = cached + tile.bank * 256;
#if TPOW_ISSUE_DIET
        uint2 first_bias[4];
#else
        uint2 first_bias[4]{};
#endif
#if TPOW_K_UNROLL == 2
        #pragma unroll 2
#else
        #pragma unroll 4
#endif
        for (unsigned t = 0; t < 16; ++t) {
            int s = t % kStages;
#if TPOW_SASS_DIET
            if (tid < 32 && elected) {
                if (t < 15) issue_tile(tile, iter, t + 1);
                else if (iter + 1 < steps) issue_tile(tile_at_dispatch<M, N>(bid, iter + 1, grid_steps), iter + 1, 0);
            }
#else
            issue(iter + (t + 1) / 16, (t + 1) % 16);
#endif
            wait_stage(ready + 8 * s, (t / kStages) & 1);
            // Give group 2 a head start on the epilogue while group 1 finishes K.
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            #pragma unroll
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            constexpr bool kBatch8En = (TPOW_WGMMA_BATCH8 == 1 && !HEAD) || (TPOW_WGMMA_BATCH8 == 2);
            const bool batch8_step = kBatch8En && (!HEAD || ((t & 3u) != 3u));
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool reversed = HEAD && TPOW_HEAD_WGMMA;
                unsigned slab = (s * kStageBytes + (i ^ int(reversed)) * kPanelBytes) / 16;
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
#if TPOW_SHFL_DESC
                    mma((2ull<<62 | 32ull<<32) | ((kShflDesc ? axq[j] : ax + unsigned((j / 2) * 256 + (j % 2) * 2)) + slab),
                        high | ((kShflDesc ? bwq[j] : bw + wire::mma_step<TPOW_W_SWIZZLE>(j)) + slab), c, true,
                        std::make_index_sequence<128>{});
#else
                    mma((2ull<<62 | 32ull<<32) | (ax + slab + (j/2)*256 + (j%2)*2), high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true,
                        std::make_index_sequence<128>{});
#endif
                }
                if (!batch8_step || i == 1) {
                    cute::warpgroup_commit_batch();
                }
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
            // WG0 issues both stages. The other groups may retire an even
            // stage once the immediately following odd stage has been submitted.
            if ((wg==2) && true) {
                if (!(t & 1)) continue;
                if (batch8_step) cute::warpgroup_wait<1>();
                else             cute::warpgroup_wait<2>();
                release_stage<M, N>(release + 8u * (t & 2u), 0);
            }
#if TPOW_HEAD_WGMMA
            if (HEAD && t == 15 && wg == 2) {
                cute::warpgroup_wait<1>();
                asm volatile("barrier.sync 3, 128;" ::: "memory");
                const auto* src5 = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u;
                const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192;
#if TPOW_W5_TMA
                if (tid == 256) {
                    const unsigned hbar = base + kHeadBarOffset;
                    uint64_t w5_pol;
                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w5_pol));
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;"
                                 :: "r"(hbar) : "memory");
                    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1], 8192, [%2], %3;"
                                 :: "r"(dst5), "l"(src5), "r"(hbar), "l"(w5_pol) : "memory");
                }
#else
                // Use the L1-prefetched projection and distribute exactly 8 KiB
                // over the 128 lanes that retired this A slab.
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
#endif
            }
#endif
            if ((!HEAD || (TPOW_HEAD_OPT && TPOW_HEAD_WGMMA)) && t == 15) {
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
            if (!HEAD || TPOW_HEAD_RED || t != 15) release_stage<M, N>(release + 8u * (t & 2u), s);
#if TPOW_W5_PREFETCH && !TPOW_W5_TMA
            if (HEAD && t == 12 && tile.load_bias) {
                const char* pf = reinterpret_cast<const char*>(w5p) + size_t(tile.col) * 8192u + (tid % 64) * 128;
                if (tid < 64) asm volatile("prefetch.global.L1 [%0];" :: "l"(pf));
            }
#endif
        }
        if constexpr (HEAD) {
            const unsigned abs_row = tile.row + part_row_base;
#if TPOW_HEAD_WGMMA
#if TPOW_HEAD_OPT
            head_epilogue_wg_opt<M, N, kUseGprKoff>(c, abs_row, tile_bias, part, base + kStageBytes,
                                                    base + kHeadBarOffset, iter & 1, wg, first_bias, next,
                                                    release, elected, pol_ef, rkoff);
#else
            head_epilogue_wg(c, int(abs_row) * 192, col, tile_bias, part, base + kStageBytes,
                             base + kHeadBarOffset, iter & 1, wg);
#endif
#else
            head_epilogue(c, int(abs_row) * 192, col, tile_bias, w5p, part, base + kStageBytes);
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
#endif
            // Only the first warp releases the stage.
            // With TPOW_HEAD_REDG release happened right after RS-WGMMA;
            // with kHeadUblkDefer, WG0 waits here (skipping final iter) while WG1/WG2 arrive behind iter+1 t=0 IGMMA.
#if !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && TPOW_HEAD_REDG)
            if constexpr (kHeadUblkDefer) {
                if (iter + 1 < steps && tid < 32) release_stage<M, N>(release + 16u, 1);
            } else {
                if (!TPOW_HEAD_RED) release_stage<M, N>(release + 16u, 1);
            }
#endif
        } else {
            epilogue<true, kWideAct, kUseGprKoff>(c, tile.row, col, tile_bias, y, first_bias, next, pol_ef, rkoff);
            if constexpr (N == 1) {
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            }
        }
    }
    if constexpr (HEAD) {
#if !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && TPOW_HEAD_REDG)
        if constexpr (kHeadUblkDefer) {
            if ((tid & 127) < 32 && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        } else {
            if ((tid & 31) == 0) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
        }
#endif
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

#if TPOW_UGPU_PIPE_ACTIVE
template<bool Front>
__device__ __forceinline__ unsigned y1_word(unsigned visit, unsigned row) {
    return Front ? row * kPipeRowStride + visit : visit * 4u + row;
}
// Warp-8 non-blocking credit publisher (barrier 5, 384 threads):
// Warps 0..7 & 9..11 (including TMA-issuer Warp 0!) issue non-blocking barrier.arrive 5, 384
// (ZERO TMA-issuer stall!). Only Warp 8 (WG2 warp 0, which skips warpgroup_wait at t=0!)
// waits on barrier 5 and emits 1x red.release +3 (-66.7% global release atomics on L1->L2 & L3->L4).
__device__ __forceinline__ void publish_y_w8(unsigned tid, uint32_t* word) {
#if TPOW_PUB_BRAUNI
    asm volatile(
        "{ .reg .pred pw, t0; "
        "setp.eq.u32 pw, %0, 8; "
        "@pw bra.uni pub_wait; "
        "barrier.arrive 5, 384; "
        "bra.uni pub_done; "
        "pub_wait: barrier.sync 5, 384; "
        "setp.eq.u32 t0, %1, 256; "
        "@t0 red.release.gpu.global.add.u32 [%2], 3; "
        "pub_done: }"
        :: "r"(tid >> 5), "r"(tid), "l"(word) : "memory");
#else
    if (tid >= 256u && tid < 288u) {
        asm volatile("barrier.sync 5, 384;" ::: "memory");
        if (tid == 256u)
            asm volatile("red.release.gpu.global.add.u32 [%0], 3;" :: "l"(word) : "memory");
    } else {
        asm volatile("barrier.arrive 5, 384;" ::: "memory");
    }
#endif
}

// Only the online opening changes publisher. Warp one waits on
// the existing block barrier, and thread 32 adds all three credits.
__device__ __forceinline__ void publish_y_w1(unsigned tid, uint32_t* word) {
    asm volatile(
        "{ .reg .pred pw, t0; "
        "setp.eq.u32 pw, %0, 1; "
        "@pw bra.uni pub_wait; "
        "barrier.arrive 5, 384; "
        "bra.uni pub_done; "
        "pub_wait: barrier.sync 5, 384; "
        "setp.eq.u32 t0, %1, 32; "
        "@t0 red.release.gpu.global.add.u32 [%2], 3; "
        "pub_done: }"
        :: "r"(tid >> 5), "r"(tid), "l"(word) : "memory");
}

__host__ __device__ constexpr unsigned supplemental_col(unsigned visit, unsigned lane) {
    const unsigned flip = (visit & 8u) ? 7u : 0u;
    return 2u * ((visit & 7u) ^ flip) + lane;
}

// Split-uGPU pipelined L1 (uGPU_A, 66 SMs, W1=16 MiB) || L2 (uGPU_B, 66 SMs, W2=16 MiB).
// Online bundles give the two supplemental pairs to W0. The remaining
// 64+64 CTAs each do one visit per 48 units across every grid boundary.
// Prefilled bundles keep the 66+66 layout. The live L1 returns each half once all of its
// last X transfers have completed. Every source reader returns a credit.
// 5D TMA descriptor for H100 NVL 60 MiB L2 home-partition mask 0x0ab000
// (free bits inside 2 MiB page: 0..11, 14, 16, 18 -> exact 32 KiB box {128,32,2,2,2}, or 16 KiB half {128,32,2,2,1}).
bool encode_nvl_weights_5d(CUtensorMap* out, int8_t* src, unsigned box4 = 2u) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status)
            != cudaSuccess || !fn || status != cudaDriverEntryPointSuccess) return false;
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t dims[] = {128, 128, 4, 4, 128};
    cuuint64_t strides[] = {128, 16384, 65536, 262144};
    cuuint32_t box[] = {128, 32, 2, 2, box4}, elem[] = {1, 1, 1, 1, 1};
    constexpr CUtensorMapL2promotion l2p =
        (TPOW_NVL5D_L2P == 128) ? CU_TENSOR_MAP_L2_PROMOTION_L2_128B :
        (TPOW_NVL5D_L2P == 64)  ? CU_TENSOR_MAP_L2_PROMOTION_L2_64B :
                                  CU_TENSOR_MAP_L2_PROMOTION_NONE;
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 5, src, dims, strides, box, elem,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  l2p, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}

// Pair two 16 MiB preswizzled weight matrices (first -> uGPU_A role=0, second -> uGPU_B role=1)
// into a 32 MiB 2 MiB-aligned destination under GH100 NVL 0x0ab000 L2 home-partition parity.
template<bool IsBack = false>
__global__ void __launch_bounds__(256)
pair_nvl_weights(const uint4* __restrict__ first, const uint4* __restrict__ second,
                 uint4* __restrict__ paired) {
    const unsigned i = blockDim.x * blockIdx.x + threadIdx.x;
    const unsigned role = i >> 20, panel = (i >> 15) & 31u, col = (i >> 11) & 15u;
    const unsigned dz = (i >> 8) & 1u, dw = (i >> 9) & 1u, dv = (i >> 10) & 1u;
#if TPOW_BACK_NVL5D
    const unsigned phase = IsBack ? kBackWeightPhase : kFrontWeightPhase;
#else
    const unsigned phase = kFrontWeightPhase;
#endif
    const unsigned pbit = ((phase >> (panel >> 1u)) ^ (0x6996u >> col) ^ role) & 1u;
    const unsigned blk4k = (((col & 1u) << 1u) | pbit)
                         | (((col & 2u) | dz) << 2u)
                         | ((((col & 4u) >> 1u) | dw) << 4u)
                         | (((panel << 2u) | ((col & 8u) >> 2u) | dv) << 6u);
    paired[(blk4k << 8u) | (i & 255u)] = (role ? second : first)[i & 0xfffffu];
}

template<int M, int N, bool Front = false, int Role = -1, bool HomedY2 = false>
__device__ __forceinline__ void hidden_pipe_l12_body(unsigned total_steps, unsigned n_grids_ring,
                                                     const FrontWeightMaps* weights
#if TPOW_X_TMA128
                                                     , const CUtensorMap* x_ring = nullptr
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                                                     , const CUtensorMap* x_near = nullptr
#endif
#endif
) {
    constexpr bool NearX1 = HomedY2 && Front && (TPOW_X_TMA128 != 0) && (TPOW_NEAR_X1 != 0);
    constexpr bool NearY1 = HomedY2 && Front && (TPOW_X_TMA128 != 0) && (TPOW_NEAR_Y1 != 0);
    static_assert((M == 4 && (N == 4 || N == 2)) || (M == 1 && N == 2));
    static_assert(Role == -1 || (((Front && M == 4 && N == 4) || (!Front && M == 1)) &&
                                 (Role == 0 || Role == 1)) ||
                                (Front && M == 1 && N == 2 && Role == 0));
    unsigned cta_meta = 0u;
    if constexpr (M == 4 && N == 4) {
        const unsigned lcid = unsigned(c_ugpu_main_lcid[blockIdx.x >> 4]);
        const unsigned is_l1 = Role >= 0 ? unsigned(Role) : unsigned(lcid < 4u);
        const unsigned fc = (is_l1 ? lcid : (lcid - 4u)) * 4u + (Front ? PipeRoute44::col(blockIdx.x) : (blockIdx.x >> 2) & 3u);
        cta_meta = is_l1 | ((Front ? PipeRoute44::row(blockIdx.x) : blockIdx.x & 3u) << 2) | (fc << 4);
    } else if constexpr (M == 4 && N == 2) {
        cta_meta = ((blockIdx.x & 3u) << 2) | ((12u + ((blockIdx.x >> 2) & 1u)) << 4);
    } else if constexpr (Front && M == 1 && Role == 0) {
        const unsigned role = unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
        cta_meta = (role << 2) | ((14u + (blockIdx.x & 1u)) << 4);
    } else {
        const unsigned role = unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
        if (role < 4u) cta_meta = (role << 2) | ((14u + (blockIdx.x & 1u)) << 4);
        else cta_meta = ((role == 5u) ? 1u : 0u) | 2u | ((blockIdx.x & 1u) << 4);
    }

    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr bool kAsymInit = (TPOW_ASYM_REL != 0) && (M == 4);
    constexpr bool kRouted = Front && M == 4 && N == 4;
    constexpr bool kLivePair = M == 1 && N == 2 && (Front || __CUDACC_VER_MAJOR__ >= 13);
    constexpr bool kAltMid = kAlternateWeight && Front && (M == 4 && N == 2);
    const unsigned row_bit = kRouted ? PipeRoute44::row(blockIdx.x) : (blockIdx.x % M);
    const int consumers = ((kAsymInit && ((row_bit & 2u) != 0u)) ? N : (M + N - 1)) - int(remote_only<M, N>);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const int count = (kAlternateWeight && kRouted)
                ? (int(row_bit >> 1u) == s ? 7 : (kDenseReturn ? 3 : 4))
                : (kAltMid ? (int(row_bit >> 1u) == s ? 4 : 1) : consumers);
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(count));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + 16 + s * 8), "r"(count));
        }
        *reinterpret_cast<uint4*>(storage + kHeadBarOffset + 16) =
            make_uint4(kOffset, kOffset, kOffset, kOffset);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned destination = (kLivePair && __CUDACC_VER_MAJOR__ >= 13)
        ? ((blockIdx.x ^ 1u) & 1u)
        : (kDenseReturn && kRouted) ? routed_return_rank(blockIdx.x, row_bit, tid)
        : (kAltMid ? ((blockIdx.x & 7u) ^ ((tid & 3u) ? (tid & 3u) : 4u)) : (tid % (M * N)));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, destination) : empty;

    constexpr unsigned kRowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
    constexpr unsigned kPerPanel = (N == 2) ? 1 : 2;
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;

    uint16_t x_mask_route = kRouted ? PipeRoute44::x_mask(blockIdx.x) : 0u;
    uint16_t w_mask_route = kRouted ? PipeRoute44::w_mask(blockIdx.x) : 0u;
    constexpr bool kStealL12 = !Front && (TPOW_PIPE_SUP_STEAL != 0);
    const unsigned my_steps = (kStealL12 && M == 1)
        ? (((cta_meta & 2u) != 0u) ? (total_steps - 32u) : (total_steps + 1u))
        : total_steps;
    auto issue_step = [&](unsigned it, unsigned t) {
        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
        const unsigned x_dst_off_c = (c_c / kPerPanel) * kPanelBytes + (c_c % kPerPanel) * kXSliceBytes;
        const unsigned x_src_off_c = (c_c / kPerPanel) * kActStride + (c_c % kPerPanel) * kXSliceBytes;
        const uint16_t x_mcast_c = (kRouted ? x_mask_route : uint16_t(kRowMask << r_c));
        const unsigned w_dst_off_c = (r_c & 1u) * kPanelBytes + kXBytes;
        const uint16_t w_mcast_c = (kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u)));
        const bool is_L1 = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u));
        const bool is_sup = (M == 1 && !(Front && Role == 0)) ? ((cta_meta & 2u) != 0u) : false;
        const unsigned rq = (cta_meta >> 2) & 3u, fc = (cta_meta >> 4) & 15u;
        unsigned col_t, bank_t, x_row_t;
        bool lb_t, rw_t, rx_t;
        const int8_t* x_base_t;
        if (is_sup) {
            const unsigned sup_idx = it >> 3, g = sup_idx >> 5, cp = it & 7u;
            col_t = supplemental_col(it, fc);
            bank_t = it & 1u;
            lb_t = true;
            rw_t = (it != 0u && cp == 0u);
            rx_t = (cp != 0u);
            x_base_t = is_L1 ? (c_pipe.act0 + size_t(g + kLeadGrids) * kGridActBytes) : c_pipe.ring_sup;
            x_row_t  = is_L1 ? (1024u + (sup_idx & 31u)) : (sup_idx & 1u);
        } else {
            col_t = fc;
            bank_t = 0u;
            lb_t = (it == 0u);
            rw_t = (it != 0u);
            rx_t = false;
            if constexpr (M == 1) {
                // M==1 non-sup is strictly SideReg_uB (L2 consumer reading ring_main).
                x_base_t = c_pipe.ring_main + (Front ? y1_page(rq, it) : 0u);
                x_row_t  = Front ? (rq & 1u) : 4u * (it & 1u) + rq;
            } else {
                const bool steal = kStealL12 && (it + 1u == total_steps);
                const unsigned g = steal ? ((total_steps >> 8) - 1u) : (it >> 8);
                const unsigned sl = it & 255u;
                if constexpr (Front) {
                    x_base_t = is_L1 ? c_pipe.ring_sup : c_pipe.ring_main + y1_page(rq, it);
                    x_row_t = is_L1 ? rq : (rq & 1u);
                } else {
                    x_base_t = is_L1 ? (c_pipe.act0 + size_t(g + kLeadGrids) * kGridActBytes) : c_pipe.ring_main;
                    x_row_t  = is_L1 ? (steal ? (1052u + rq) : (4u * sl + rq)) : (4u * (it & 1u) + rq);
                }
            }
        }
        const Tile tile = {x_row_t, col_t, 0u, bank_t, lb_t, rw_t, rx_t, true};
        const auto tx = transfer<false>(tile, it, t);
        const unsigned col = col_t * 256u, s = t % kStages, dst = base + s * kStageBytes, bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);

        // Acquire the first published strip before issuing its first TMA.
        if constexpr (Front) {
            if (is_L1 && it == 0u && t == 0u)
                pipe_wait_ge<(kFrontChunks == 4u ? 1u : 2u), 0u, true>(c_pipe.sup_prod_done + (rq >> 1));
        }
        if (!is_L1 && it == 0u && t == 0u) {
            if (is_sup) {
                pipe_wait_ge<6u>(c_pipe.sup_prod_done);
            } else {
                if constexpr (Front) y1_epoch_wait<true>(c_pipe.prod_done + kY3CounterStride * rq, 0u);
                else pipe_wait_ge<48u>(c_pipe.prod_done + y1_word<false>(0u, rq));
            }
        }

        if (Front && is_L1 && t == 15u) {
            asm volatile("mbarrier.expect_tx.shared::cta.b64 [%0], %1;"
                         :: "r"(bar), "r"(tx.bytes) : "memory");
        } else {
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(bar), "r"(tx.bytes) : "memory");
        }
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                         "[%0], [%1], %3, [%2];"
                         :: "r"(base + kBiasOffset + bank_t * kBiasBytes),
                            "l"((is_L1 ? c_pipe.b1 : c_pipe.b2) + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if (tx.x) {
            uint64_t pol_ef;
            asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
            // The feed interchanges physical K groups on odd turns (xor 24 for 4-sweep b3054aa3, xor 16 for 2-sweep).
            const unsigned xp = tx.panel ^ (Front && is_L1 && (it & 1u) ? (kFrontChunks == 4u ? 24u : 16u) : 0u);
#if TPOW_X_TMA128
            if constexpr (NearX1 && Front && (Role == 1)) {
                const unsigned sec = unsigned(tpow_embed_v4::c_near_x1_sec[rq * 16u + (xp >> 1u)])
                                   + ((c_c & 2u) << 7u) + ((c_c & 1u) ? 9u : 0u);
                load_x_near_3d(x_near, sec, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
            } else if constexpr (NearY1 && Front && (Role != 1)) {
#if TPOW_NEAR_Y1
                const unsigned pair = (xp >> 1u) + (((it & 1u) ^ 1u) * 6u);
                const unsigned sec0 = unsigned(c_near_y1_sec[rq * 22u + pair]);
                if constexpr (kRouted) {
                    const unsigned sec = sec0 + ((c_c & 2u) << 7u) + ((c_c & 1u) ? 9u : 0u);
                    load_x_near_3d(x_near, sec, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
                } else {
                    const unsigned sec = sec0 + (c_c << 8u);
                    load_x_near_3d(x_near, sec, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
                }
#endif
            } else if constexpr (kRouted) {
                const unsigned base_off = is_L1 ? unsigned(kPipeRingMainBytes) : y1_page(rq, it);
                const unsigned byte_off = base_off + act_offset_tile(xp, x_row_t) + x_src_off_c;
                load_x_half_tma(x_ring, byte_off / kXLine, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
            } else
#endif
            {
                const int8_t* input = x_base_t + act_offset_tile(xp, x_row_t);
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], %5, [%2], %3, %4;"
                             :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                "h"(x_mcast_c), "l"(pol_ef), "n"(kXSliceBytes) : "memory");
            }
        }
        if (tx.w) {
            uint64_t pol_el;
            asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
            if constexpr (Front) {
                const CUtensorMap* wm = &weights->both;
                auto load_weight = [&](unsigned panel, unsigned target) {
                    const unsigned pbit = ((kFrontWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t) ^ unsigned(!is_L1)) & 1u;
                    const unsigned y = ((col_t & 1u) << 6u) | (pbit << 5u);
                    const unsigned z = (col_t & 2u);
                    const unsigned w = (col_t & 4u) >> 1u;
                    const unsigned v = (panel << 2u) | ((col_t & 8u) >> 2u);
                    if constexpr (M == 1) {
                        asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                                     :: "r"(target), "l"(wm), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                                        "r"(bar), "l"(pol_el) : "memory");
                    } else {
                        asm volatile("cp.async.bulk.tensor.5d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                     "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8, %9;"
                                     :: "r"(target), "l"(wm), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                                        "r"(bar), "h"(w_mcast_c), "l"(pol_el) : "memory");
                    }
                };
                if constexpr (M == 1) {
                    if constexpr (TPOW_SIDE_ROT > 0u && __CUDACC_VER_MAJOR__ >= 13) {
                        load_side_weight_cyclic(c_pipe.w2, tx.panel, col, dst, bar, pol_el);
                    } else {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p)
                            load_weight(tx.panel + p, dst + p * kPanelBytes + kXBytes);
                    }
                } else if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                    load_weight(tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c),
                                dst + w_dst_off_c);
                }
            } else {
                const int8_t* mw = is_L1 ? c_pipe.w1 : c_pipe.w2;
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes + kXBytes),
                                        "l"(mw + ((tx.panel + p) * 4096 + col) * 128), "r"(bar), "l"(pol_el) : "memory");
                    }
                } else if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1], 32768, [%2], %3, %4;"
                                 :: "r"(dst + w_dst_off_c),
                                    "l"(mw + ((tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c)) * 4096 + col) * 128), "r"(bar),
                                    "h"(w_mcast_c), "l"(pol_el) : "memory");
                }
            }
        }
    };
    if (tid < 32 && elected && my_steps > 0u) issue_step(0u, 0u);

    constexpr bool kUseGprKoff = (TPOW_GPR_KOFF == 1 || TPOW_GPR_KOFF == 2);
    uint32_t rkoff = kOffset;
    if constexpr (kUseGprKoff) asm("" : "+r"(rkoff));
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

#if TPOW_BIAS_PERSIST
    constexpr bool kPeel = kRouted && __CUDACC_VER_MAJOR__ >= 13;
    constexpr bool kPeelMidSide = !kRouted && Front && (__CUDACC_VER_MAJOR__ >= 13);
    constexpr bool kAdvL12 = (kRouted || (Front && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
    // Exact 0a52f0c1 L1/L2 Main kPeel=10 persistent bias pairs (8017e240/06ad7d07 proved 11 regressed -2.5 TOPS).
    constexpr int kFirstBiasPairs = (!Front && M == 1) ? 2 : (kPeel ? 10 : (kPeelMidSide ? 8 : 4));
    constexpr bool kPersistBiasL12 = Front;
    uint2 first_bias[kFirstBiasPairs];
#endif

    constexpr bool kHomedL2 = HomedY2 && Front && (Role != 1);
    constexpr bool kNearY1Out = NearY1 && Front && (Role == 1);
    const unsigned r_in_wg_xvec = (kHomedL2 || kNearY1Out)
        ? wire::xvec<64>(((tid & 127u) / 32u) * 16u + ((tid & 31u) >> 2u), tid & 3u)
        : 0u;
    const size_t y_home_wg_base = kHomedL2
        ? (size_t(wg * 2) * kHomeHandleBytes + size_t(r_in_wg_xvec))
        : 0ull;

    #pragma unroll 1
    for (unsigned iter = 0; iter < my_steps; ++iter) {
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        int8_t* y_home_dst0 = nullptr;
        const unsigned bank_cur = (M == 1 && !(Front && Role == 0) && ((cta_meta & 2u) != 0u)) ? (iter & 1u) : 0u;
        const auto* tile_bias = cached + bank_cur * 256;
        // A live Main CTA uses a fixed bias panel throughout all visits.
        // The peeled loop spills the accumulator array with CUDA 12.
        // The lead's two-CTA clusters have a separate bias register limit.
#if !TPOW_BIAS_PERSIST
        constexpr bool kPeel = kRouted && __CUDACC_VER_MAJOR__ >= 13;
        constexpr bool kPeelMidSide = !kRouted && Front && (__CUDACC_VER_MAJOR__ >= 13);
        constexpr bool kAdvL12 = (kRouted || (Front && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
        // Exact 0a52f0c1 L1/L2 Main kPeel=10 persistent bias pairs.
        constexpr int kFirstBiasPairs = (!Front && M == 1) ? 2 : (kPeel ? 10 : (kPeelMidSide ? 8 : 4));
        constexpr bool kPersistBiasL12 = false;
        uint2 first_bias[kFirstBiasPairs];
#endif

#define TPOW_L12_STAGE_INLINE(t_) do { \
            const unsigned t = (t_); \
            int s = t % kStages; \
            if (t < 15u) { \
                if (tid < 32 && elected) issue_step(iter, t + 1u); \
                wait_stage(ready + 8 * s, (t / kStages) & 1); \
            } else { \
                if (!(tid < 32 && elected)) wait_stage(ready + 8 * s, (t / kStages) & 1); \
                if (tid < 32 && elected) { \
                    if (iter + 1u < my_steps) issue_step(iter + 1u, 0u); \
                    /* Warp one returns input. The issuer must still acquire stage 15 itself. */ \
                    if constexpr (Front) wait_stage(ready + 8 * s, (t / kStages) & 1); \
                } \
            } \
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory"); \
            for (auto& v : c) cute::warpgroup_fence_operand(v); \
            cute::warpgroup_arrive(); \
            constexpr bool kBatch8En = (TPOW_WGMMA_BATCH8 == 1 || TPOW_WGMMA_BATCH8 == 2); \
            unsigned start_slab = (s * kStageBytes) / 16u; \
            uint64_t da = (2ull << 62 | 32ull << 32) | ax; \
            uint64_t db = high | bw; \
            if constexpr (kAdvL12) { \
                advance_ss(da, db, start_slab, start_slab); \
            } \
            for (int i = 0; i < 2; ++i) { \
                unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16; \
                if constexpr (kAdvL12) { \
                    for (int j = 0; j < 4; ++j) { \
                        if (j == 0 && i == 1) { \
                            advance_ss(da, db, 3326, 2048); \
                        } else if (j == 2) { \
                            advance_ss(da, db, 254, 512); \
                        } else if (j != 0) { \
                            advance_ss(da, db, 2, 512); \
                        } \
                        mma(da, db, c, true, std::make_index_sequence<128>{}); \
                    } \
                } else { \
                    for (int j = 0; j < 4; ++j) { \
                        mma((2ull << 62 | 32ull << 32) | (ax + slab + (j / 2) * 256u + (j % 2) * 2u), \
                            high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true, \
                            std::make_index_sequence<128>{}); \
                    } \
                } \
                if (!kBatch8En || i == 1) cute::warpgroup_commit_batch(); \
            } \
            if constexpr (Front && Role != 1) { \
                if (t + 2u == kY1Prefix && tid < 32u && elected) { \
                    wait_stage(ready + 8u, ((kY1Prefix - 1u) / 2u) & 1u); \
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                 :: "l"(c_pipe.prod_done + kY3CounterStride * ((cta_meta >> 2) & 3u)) : "memory"); \
                } \
            } \
            if constexpr (!(M == 4 && N == 2)) { \
                if (t == (Front ? 0u : 2u) && iter > 0u && ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u))) { \
                    if constexpr (M == 1) { \
                        if (((iter - 1u) & 7u) == 7u) { \
                            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory"); \
                            if ((tid & 127u) == 0u) { \
                                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                             :: "l"(c_pipe.sup_prod_done + ((iter - 1u) >> 3)) : "memory"); \
                            } \
                        } \
                    } else if constexpr (Front) { \
                        publish_y_w1(tid, c_pipe.prod_done + kY3CounterStride * ((cta_meta >> 2) & 3u)); \
                    } else { \
                        asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory"); \
                        if ((tid & 127u) == 0u) { \
                            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                         :: "l"(c_pipe.prod_done + y1_word<false>(iter - 1u, (cta_meta >> 2) & 3u)) : "memory"); \
                        } \
                    } \
                } \
            } \
            if constexpr (kHomedL2) { \
                if (t == (__CUDACC_VER_MAJOR__ >= 13 ? 2u : 14u)) { \
                    const unsigned rq_h = (cta_meta >> 2u) & 3u, col_h = (cta_meta >> 4u) & 15u; \
                    const unsigned pair_h = iter >> 1u; \
                    const unsigned grp_h = pair_h >> 6u, pg_h = pair_h & 63u; \
                    const unsigned ph_h = (c_home_phase[pair_h >> 5u] >> (pair_h & 31u)) & 1u; \
                    const unsigned pbit_h = (ph_h ^ ((rq_h >> 1u) & 1u) ^ (col_h & 1u) ^ ((col_h >> 1u) & 1u) ^ ((col_h >> 3u) & 1u)) & 1u; \
                    const unsigned line_pg_h = ((iter & 1u) << 13u) | (rq_h << 11u) | ((col_h >> 1u) << 8u) | ((col_h & 1u) << 6u) | (pbit_h << 5u); \
                    y_home_dst0 = c_pipe.act0 + size_t(grp_h * 6u) * kHomeHandleBytes + y_home_wg_base \
                                + (size_t(pg_h) << 21u) + (size_t(line_pg_h) << 7u); \
                } \
            } \
            if (t == 14u && tid < 32 && elected) { \
                if constexpr (Front && Role == 1) { \
                    if (iter) y1_epoch_wait<false>(c_pipe.prod_done + kY3CounterStride * ((cta_meta >> 2) & 3u), iter - 1u); \
                    asm volatile("mbarrier.arrive.release.cta.shared::cta.b64 _, [%0];" \
                                 :: "r"(ready + 8u) : "memory"); \
                } \
            } \
            if (t == 14u && (Front ? (Role == 1 && tid - 32u < 32u) : tid < 32u) && elected) { \
                wait_stage(ready + 8u, 1u); \
                const bool is_L1_r = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u)); \
                if (!Front && !is_L1_r) { \
                    const bool is_sup_r = (M == 1) ? ((cta_meta & 2u) != 0u) : false; \
                    if (!is_sup_r) { \
                        asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                     :: "l"(c_pipe.cons_done + y1_word<false>(iter, ((cta_meta >> 2) & 3u))) : "memory"); \
                    } else if ((iter & 7u) == 7u) { \
                        asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                     :: "l"(c_pipe.sup_cons_done + (iter >> 3)) : "memory"); \
                    } \
                } \
            } \
            if constexpr (Front && M == 4 && N == 4) { \
                if ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u) && tid < 64u && elected) { \
                    const unsigned pair = (cta_meta >> 3u) & 1u; \
                    if constexpr (kFrontChunks == 4u) { \
                        if ((t & 1u) == 0u) { \
                            if (tid < 32u) { \
                                const unsigned q8 = iter * 8u + (t >> 1u) + 1u; \
                                if (q8 < my_steps * 8u) \
                                    pipe_wait_ge<1u, 0u, true>(c_pipe.sup_prod_done + 2u * q8 + pair); \
                            } else if (t == 6u || t == 14u) { \
                                if (t == 6u) wait_stage(ready + 8u, 1u); \
                                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                             :: "l"(c_pipe.sup_cons_done + 2u * (2u * iter + (t >> 3u)) + pair) : "memory"); \
                            } \
                        } \
                    } else { \
                        constexpr unsigned chunks = 2u, per = 16u / chunks; \
                        const unsigned q = iter * chunks + t / per; \
                        if ((t & (per - 1u)) == per - 2u) { \
                            if (tid >= 32u) { \
                                if (t != 14u) wait_stage(ready + 8u, 1u); \
                                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                             :: "l"(c_pipe.sup_cons_done + 2u * q + pair) : "memory"); \
                            } \
                            if (q + 1u < my_steps * chunks && tid < 32u) \
                                pipe_wait_ge<2u, 0u, true>(c_pipe.sup_prod_done + 2u * (q + 1u) + pair); \
                        } \
                    } \
                } \
            } \
            if (t == (Front ? 14u : 13u) && !(Front && Role == 1) && tid < 32u && elected) { \
                const bool is_L1_w = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u)); \
                const bool is_sup_w = (M == 1 && !(Front && Role == 0)) ? ((cta_meta & 2u) != 0u) : false; \
                const unsigned rq_w = (cta_meta >> 2) & 3u; \
                if (is_L1_w) { \
                    if constexpr (M == 1) { \
                        const unsigned sup_idx = iter >> 3; \
                        if ((iter & 7u) == 0u && sup_idx >= 2u) pipe_wait_ge<2u, TPOW_PIPE_L3_SPIN_NS>(c_pipe.sup_cons_done + (sup_idx - 2u)); \
                    } else { \
                        if (iter >= 2u) pipe_wait_ge<16u>(c_pipe.cons_done + y1_word<false>(iter - 2u, rq_w)); \
                    } \
                } else if (iter + 1u < my_steps) { \
                    if (!is_sup_w) { \
                        if constexpr (Front) y1_epoch_wait<true>(c_pipe.prod_done + kY3CounterStride * rq_w, iter + 1u); \
                        else pipe_wait_ge<48u>(c_pipe.prod_done + y1_word<false>(iter + 1u, rq_w)); \
                    } else if ((iter & 7u) == 7u) { \
                        pipe_wait_ge<6u>(c_pipe.sup_prod_done + ((iter + 1u) >> 3)); \
                    } \
                } \
            } \
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory"); \
            if (wg == 2) { \
                if (!(t & 1)) continue; \
                if constexpr (kBatch8En) cute::warpgroup_wait<1>(); \
                else                     cute::warpgroup_wait<2>(); \
                release_stage<M, N, kRouted, kLivePair, kAltMid>(release + 8u * (t & 2u), 0); \
            } \
            if (t == 15) { \
                if (!kPersistBiasL12 || iter == 0u) { \
                    for (int j = 0; j < kFirstBiasPairs; ++j) { \
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2); \
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" \
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory"); \
                    } \
                } \
            } \
            cute::warpgroup_wait<0>(); \
            for (auto& v : c) cute::warpgroup_fence_operand(v); \
            release_stage<M, N, kRouted, kLivePair, kAltMid>(release + 8u * (t & 2u), s); \
        } while (0)
        if constexpr (kPeel) {
            TPOW_L12_STAGE_INLINE(0u);
            TPOW_L12_STAGE_INLINE(1u);
            if constexpr (Role == 1) {
                #pragma unroll 2
                for (unsigned tt = 2; tt < 14u; ++tt) TPOW_L12_STAGE_INLINE(tt);
            } else {
                #pragma unroll 2
                for (unsigned tt = 2; tt < 6u; ++tt) TPOW_L12_STAGE_INLINE(tt);
                TPOW_L12_STAGE_INLINE(6u);
                TPOW_L12_STAGE_INLINE(7u);
                #pragma unroll 2
                for (unsigned tt = 8; tt < 14u; ++tt) TPOW_L12_STAGE_INLINE(tt);
            }
            TPOW_L12_STAGE_INLINE(14u);
            TPOW_L12_STAGE_INLINE(15u);
        } else if constexpr (kPeelMidSide) {
            #pragma unroll 2
            for (unsigned tt = 0; tt < 12u; ++tt) TPOW_L12_STAGE_INLINE(tt);
            TPOW_L12_STAGE_INLINE(12u);
            TPOW_L12_STAGE_INLINE(13u);
            TPOW_L12_STAGE_INLINE(14u);
            TPOW_L12_STAGE_INLINE(15u);
        } else {
            #pragma unroll 4
            for (unsigned tt = 0; tt < 16; ++tt) TPOW_L12_STAGE_INLINE(tt);
        }
#undef TPOW_L12_STAGE_INLINE

        const bool is_L1_e = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u));
        const bool is_sup_e = (M == 1 && !(Front && Role == 0)) ? ((cta_meta & 2u) != 0u) : false;
        const unsigned rq_e = (cta_meta >> 2) & 3u, fc_e = (cta_meta >> 4) & 15u;
        unsigned col_e, y_row_e;
        int8_t* y_base_e;
        if constexpr (Front) {
            // The input is external to this activation array in the online path.
            static_assert(4u % TPOW_BLOCK_TILES == 0u);
            col_e = fc_e;
            y_base_e = is_L1_e ? c_pipe.ring_main + y1_page(rq_e, iter)
                               : c_pipe.act0 + size_t(iter) * 768u * 4096u;
            y_row_e = is_L1_e ? (rq_e & 1u) : rq_e;
        } else if (is_sup_e) {
            const unsigned sup_idx = iter >> 3, g = sup_idx >> 5;
            const unsigned slot_y = g;
            col_e = supplemental_col(iter, fc_e);
            y_base_e = is_L1_e ? c_pipe.ring_sup : (c_pipe.act0 + size_t(slot_y) * kGridActBytes);
            y_row_e  = is_L1_e ? (sup_idx & 1u) : (1024u + (sup_idx & 31u));
        } else {
            const bool steal = kStealL12 && ((M == 1) ? (iter == total_steps) : (iter + 1u == total_steps));
            const unsigned g = steal ? ((total_steps >> 8) - 1u) : (iter >> 8);
            const unsigned sl = iter & 255u;
            const unsigned slot_y = g;
            col_e = fc_e;
            if constexpr (M == 1) {
                y_base_e = c_pipe.act0 + size_t(slot_y) * kGridActBytes;
                y_row_e  = steal ? (1052u + rq_e) : (4u * sl + rq_e);
            } else {
                y_base_e = is_L1_e ? c_pipe.ring_main : (c_pipe.act0 + size_t(slot_y) * kGridActBytes);
                y_row_e  = is_L1_e ? (4u * (iter & 1u) + rq_e) : (steal ? (1052u + rq_e) : (4u * sl + rq_e));
            }
        }
        uint64_t epi_pol = 0ull;
        if constexpr (TPOW_POL_HOIST) asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(epi_pol));
        constexpr bool kY1PlainNA = (TPOW_FRONT_Y1_PLAIN_NA != 0) && Front && (Role == 1);
        constexpr int kEpiRefillL12 = (Front && Role == 0 && __CUDACC_VER_MAJOR__ >= 13) ? 8 : 2;
        int8_t* y_epi_ptr = kHomedL2 ? y_home_dst0 : y_base_e;
#if TPOW_NEAR_Y1
        if constexpr (kNearY1Out) {
            const unsigned pair_y1 = col_e + (((iter & 1u) ^ 1u) * 6u);
            const unsigned sec_y1 = unsigned(c_near_y1_sec[rq_e * 22u + pair_y1]) + unsigned(wg) * 6u;
            y_epi_ptr = c_pipe.near_ring + size_t(sec_y1) * 4096ull + size_t(r_in_wg_xvec);
        }
#endif
        epilogue<true, false, kUseGprKoff, kFirstBiasPairs, false, kEpiRefillL12, false, kHomedL2, kY1PlainNA, kNearY1Out>(
            c, int(y_row_e), int(col_e) * 256, tile_bias, y_epi_ptr,
            first_bias, next, epi_pol, rkoff, base + kHeadBarOffset + 16);
    }

    if constexpr (!(M == 4 && N == 2)) {
        if ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u) && my_steps > 0u) {
            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
            if ((tid & 127u) == 0u) {
                if constexpr (M == 1) {
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                 :: "l"(c_pipe.sup_prod_done + ((my_steps - 1u) >> 3)) : "memory");
                } else {
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                 :: "l"(c_pipe.prod_done + (Front ? kY3CounterStride * ((cta_meta >> 2) & 3u) : y1_word<false>(my_steps - 1u, ((cta_meta >> 2) & 3u)))) : "memory");
                }
            }
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

template<int M, int N, bool Front = false, bool HomedY2 = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden_pipe_l12(unsigned total_steps, unsigned n_grids_ring,
                const __grid_constant__ FrontWeightMaps maps
#if TPOW_X_TMA128
                , const __grid_constant__ CUtensorMap x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                , const __grid_constant__ CUtensorMap x_near
#endif
#endif
) {
    if (!start_pair<false>()) return;
    if constexpr (Front && M == 4 && N == 4) {
        const unsigned lcid = c_ugpu_main_lcid[blockIdx.x >> 4];
        if (lcid < 4u)
            hidden_pipe_l12_body<M, N, Front, 1, HomedY2>(total_steps, n_grids_ring, &maps
#if TPOW_X_TMA128
                                                 , &x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                                                 , &x_near
#endif
#endif
            );
        else
            hidden_pipe_l12_body<M, N, Front, 0, HomedY2>(total_steps, n_grids_ring, &maps
#if TPOW_X_TMA128
                                                 , &x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                                                 , &x_near
#endif
#endif
            );
    } else if constexpr (!Front && M == 1) {
        if (c_ugpu_side_role[blockIdx.x >> 1] == 5u)
            hidden_pipe_l12_body<M, N, false, 1, false>(total_steps, n_grids_ring, &maps);
        else
            hidden_pipe_l12_body<M, N, false, 0, false>(total_steps, n_grids_ring, &maps);
    } else {
        hidden_pipe_l12_body<M, N, Front, -1, (Front && HomedY2)>(total_steps, n_grids_ring, &maps
#if TPOW_X_TMA128
                                                 , &x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                                                 , &x_near
#endif
#endif
        );
    }
}

// The two original supplemental pairs now supply L0, so L2 can keep the
// four regular pairs observed by the same 112+8+12 topology probe.
template<bool HomedY2 = false>
__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
hidden_pipe_front_side(unsigned steps, unsigned grids,
                       const tpow_embed_v4::EmbedInput* input, const __grid_constant__ CUtensorMap tmap,
                       const uint32_t* b0, tpow_embed_v4::DeferredDigest prev,
                       const __grid_constant__ FrontWeightMaps maps
#if TPOW_X_TMA128 && TPOW_NEAR_Y1
                       , const __grid_constant__ CUtensorMap x_near_24k
#endif
) {
    if (!start_pair<false>()) return;
    constexpr bool kNearX1Side = HomedY2 && (TPOW_X_TMA128 != 0) && (TPOW_NEAR_X1 != 0);
    const unsigned role = unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
    if (role < 4u) {
        hidden_pipe_l12_body<1, 2, true, -1, HomedY2>(steps, grids, &maps
#if TPOW_X_TMA128 && TPOW_NEAR_Y1
            , nullptr, &x_near_24k
#endif
        );
    } else {
        static_assert(kSmem >= tpow_embed_v4::embed_panel_v4_smem_bytes<2>() + (8 - TPOW_EMB_RING) * 8192 +
                                  tpow_embed_v4::kRunUnits * 132 * 4);
        static_assert(kBatchUnits == kLayerK * kGridUnits && (kGridUnits % tpow_embed_v4::kRunUnits) == 0u && kBuffers == 2 && TPOW_DIG_IN_GRAPH && TPOW_HEAD_REDG);
        tpow_embed_v4::embed_panel_v4_body<2, 0u, kFrontChunks, kNearX1Side>(input, &tmap, b0,
            kNearX1Side ? c_pipe.near_ring : c_pipe.ring_sup,
            int(grids * kRows), int(steps * 6u), 0, c_pipe.sup_prod_done, c_pipe.sup_cons_done,
            int(role - 4u), prev);
    }
}

#if TPOW_UGPU_PIPE >= 2
// Split-uGPU pipelined L3 || L4+head.
// Uses CTA-uniform disjoint scopes (if (is_L3) ... else ...) so L3 and L4+head share physical
// registers (REG <= 160, STACK:0) with zero inner-loop branch overhead on either uGPU.
template<int M, int N, bool SwapAB, int Regular = -1, class BackMapsT = FrontWeightMaps, bool HomedY2 = false>
__device__ __forceinline__ void hidden_pipe_l34_body(
        uint32_t* __restrict__ part, unsigned total_steps, unsigned side_steps
#if TPOW_BACK_NVL5D
        , const BackMapsT* bweights
#elif TPOW_LINEAR_BACK_2D
        , const CUtensorMap* w34_map
#endif
#if TPOW_X_TMA128
        , const CUtensorMap* x_ring, const CUtensorMap* x_pages
#endif
) {
    static_assert(Regular == -1 || (M == 1 && N == 2 && SwapAB && (Regular == 0 || Regular == 1)));
    static_assert((M == 4 && (N == 4 || N == 2)) || (M == 1 && N == 2));
    unsigned cta_meta = 0u;
    if constexpr (M == 4 && N == 4) {
        const unsigned lcid = unsigned(c_ugpu_main_lcid[blockIdx.x >> 4]);
        const bool in_uA = (lcid < 4u);
        const unsigned is_prod = (SwapAB ? !in_uA : in_uA) ? 1u : 0u;
        const unsigned fc = (in_uA ? lcid : (lcid - 4u)) * 4u + PipeRoute44::col(blockIdx.x);
        cta_meta = is_prod | (PipeRoute44::row(blockIdx.x) << 2) | (fc << 4);
    } else if constexpr (M == 4 && N == 2) {
        cta_meta = (SwapAB ? 1u : 0u) | ((blockIdx.x & 3u) << 2) | ((12u + ((blockIdx.x >> 2) & 1u)) << 4);
    } else {
        const unsigned role = unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
        const bool regular = Regular >= 0 ? Regular != 0 : role < 4u;
        if (regular) {
            cta_meta = (SwapAB ? 1u : 0u) | (role << 2) | ((14u + (blockIdx.x & 1u)) << 4);
        } else {
            const bool in_uA = (role == 5u);
            const unsigned is_prod = (SwapAB ? !in_uA : in_uA) ? 1u : 0u;
            cta_meta = is_prod | 2u | ((blockIdx.x & 1u) << 4);
        }
    }
    const bool is_L3 = (M == 4 && N == 2) ? SwapAB : ((Regular == 1) ? true : ((cta_meta & 1u) != 0u));

    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr bool kAsymInit = (TPOW_ASYM_REL != 0) && (M == 4);
    constexpr bool kRouted = M == 4 && N == 4;
    constexpr bool kJitRing = (TPOW_JIT_ZERO != 0) && (__CUDACC_VER_MAJOR__ >= 13);
    constexpr bool kLivePairL34 = (M == 1 && N == 2 && (Regular == 1 || __CUDACC_VER_MAJOR__ >= 13));
    constexpr bool kAltMid = kAlternateWeight && SwapAB && (M == 4 && N == 2);
    const unsigned row_bit = kRouted ? PipeRoute44::row(blockIdx.x) : (blockIdx.x % M);
    const int consumers = ((kAsymInit && ((row_bit & 2u) != 0u)) ? N : (M + N - 1)) - int(remote_only<M, N>);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const int count = (kAlternateWeight && kRouted)
                ? (int(row_bit >> 1u) == s ? 7 : (kDenseReturn ? 3 : 4))
                : (kAltMid ? (int(row_bit >> 1u) == s ? 4 : 1) : consumers);
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(count));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + 16 + s * 8), "r"(count));
        }
        if (!is_L3) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
            if constexpr (kRouted) {
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset + 8u));
                static_assert(kStages == 2 && kBiasOffset >= 2 * kStageBytes + 56);
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 4;" :: "r"(empty + 32u));
            }
        }
        *reinterpret_cast<uint4*>(storage + kHeadBarOffset + 16) =
            make_uint4(kOffset, kOffset, kOffset, kOffset);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    if constexpr (kJitRing && kRouted) {
        if (is_L3 && tid < 32u) cached[256u + tid] = c_pipe.b5[tid];
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned destination = (kLivePairL34 && __CUDACC_VER_MAJOR__ >= 13)
        ? ((blockIdx.x ^ 1u) & 1u)
        : (kDenseReturn && kRouted) ? routed_return_rank(blockIdx.x, row_bit, tid)
        : (kAltMid ? ((blockIdx.x & 7u) ^ ((tid & 3u) ? (tid & 3u) : 4u)) : (tid % (M * N)));
    const unsigned release = TPOW_HOIST_MAPA ? map_peer(empty, destination) : empty;

    constexpr unsigned kRowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
    constexpr unsigned kPerPanel = (N == 2) ? 1 : 2;
    constexpr unsigned kXSliceBytes = kXBytes / kPerPanel;

    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    uint16_t x_mask_route = kRouted ? PipeRoute44::x_mask(blockIdx.x) : 0u;
    uint16_t w_mask_route = kRouted ? PipeRoute44::w_mask(blockIdx.x) : 0u;
    static_assert(TPOW_BLOCK384 && TPOW_BLOCK_TILES == 2);
    // Y2 pages are contiguous, so use one global regular interval.
    const unsigned split_row = 4u * total_steps;
#if !TPOW_PIPE_L34_DIET
    const uint32_t low = (base >> 4) + (1u << 16);
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
#endif
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

    if (is_L3) {
        if constexpr (!(M == 4 && N == 2 && !SwapAB)) {
#if TPOW_PIPE_L34_DIET
            const uint32_t low = (base >> 4) + (1u << 16);
            const uint32_t ax = low + wg * (64 * 8);
            const uint32_t bw = low + 192 * 8;
#endif
            const unsigned my_steps_l3 = (M == 1)
                ? (((Regular >= 0) ? (Regular == 0) : (!SwapAB || ((cta_meta & 2u) != 0u))) ? side_steps : total_steps)
                : total_steps;
            auto issue_l3 = [&](unsigned it, unsigned t) {
                const bool is_sup = (Regular >= 0) ? (Regular == 0)
                    : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false);
                const unsigned rq = (cta_meta >> 2) & 3u, fc = (cta_meta >> 4) & 15u;
                unsigned col_t, bank_t, x_row_t;
                bool lb_t, rw_t, rx_t;
                if (is_sup) {
                    const unsigned sup_idx = it >> 3, cp = it & 7u;
                    col_t = supplemental_col(it, fc);
                    bank_t = it & 1u;
                    lb_t = true;
                    rw_t = (it != 0u && cp == 0u);
                    rx_t = (cp != 0u);
                    x_row_t = sup_idx;
                } else {
                    col_t = fc;
                    bank_t = 0u;
                    lb_t = (it == 0u);
                    rw_t = (it != 0u);
                    rx_t = false;
                    x_row_t = rq;
                }
                const Tile tile = {x_row_t, col_t, 0u, bank_t, lb_t, rw_t, rx_t, true};
                const auto tx = transfer<false>(tile, it, t);
                const unsigned col = col_t * 256u, s = t % kStages, dst = base + s * kStageBytes, bar = ready + 8 * s;
                if (it != 0 || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);
                if (!is_sup && t == 15u) {
                    asm volatile("mbarrier.expect_tx.shared::cta.b64 [%0], %1;"
                                 :: "r"(bar), "r"(tx.bytes) : "memory");
                } else {
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(bar), "r"(tx.bytes) : "memory");
                }
                if (tx.bias) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                 "[%0], [%1], %3, [%2];"
                                 :: "r"(base + kBiasOffset + bank_t * kBiasBytes),
                                    "l"(c_pipe.b3 + col), "r"(bar), "n"(kBiasBytes) : "memory");
                }
                if (tx.x) {
                    if constexpr (HomedY2) {
                        const unsigned strip_l3 = is_sup ? (total_steps + (x_row_t >> 2u)) : it;
                        const unsigned row_l3   = is_sup ? (x_row_t & 3u) : x_row_t;
                        const unsigned pair_l3  = strip_l3 >> 1u;
                        const unsigned grp_l3   = pair_l3 >> 6u;
                        const unsigned pg_l3    = pair_l3 & 63u;
                        const unsigned step_l3  = tx.panel >> 1u;
                        const unsigned ph_l3    = (c_home_phase[pair_l3 >> 5u] >> (pair_l3 & 31u)) & 1u;
                        const unsigned pbit_l3  = (ph_l3 ^ ((row_l3 >> 1u) & 1u) ^ (step_l3 & 1u) ^ ((step_l3 >> 1u) & 1u) ^ ((step_l3 >> 3u) & 1u)) & 1u;
                        const unsigned half_l3  = (M == 1) ? (blockIdx.x & 1u)
                                                           : ((kRouted ? PipeRoute44::col(blockIdx.x) : ((blockIdx.x / M) % N)) / kPerPanel);
                        const unsigned plane_l3 = kRouted ? ((PipeRoute44::col(blockIdx.x) & 1u) * 3u) : 0u;
                        const unsigned line_l3  = (pg_l3 << 14u) | ((strip_l3 & 1u) << 13u) | (row_l3 << 11u)
                                                | ((step_l3 >> 1u) << 8u) | (half_l3 << 7u) | ((step_l3 & 1u) << 6u) | (pbit_l3 << 5u);
                        const unsigned z_l3     = grp_l3 * 6u + plane_l3;
                        if constexpr (M == 1) {
                            const unsigned c_h = blockIdx.x & 1u;
                            if (TPOW_SUP_L2_EN && is_sup && ((it & 7u) != 7u)) {
                                load_x_home_3d<false>(x_pages, line_l3, z_l3, dst + c_h * kPanelBytes, bar, uint16_t(3u), 0ull);
                            } else {
                                uint64_t pol_ef;
                                asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
                                load_x_home_3d<true>(x_pages, line_l3, z_l3, dst + c_h * kPanelBytes, bar, uint16_t(3u), pol_ef);
                            }
                        } else {
                            uint64_t pol_ef;
                            asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
                            const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                                   c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                            const unsigned x_dst_off_c = (c_c / kPerPanel) * kPanelBytes + (c_c % kPerPanel) * kXSliceBytes;
                            load_x_home_3d<true>(x_pages, line_l3, z_l3, dst + x_dst_off_c, bar,
                                                 (kRouted ? x_mask_route : uint16_t(kRowMask << r_c)), pol_ef);
                        }
                    } else {
                        const int8_t* input = c_pipe.act0 + size_t((is_sup ? total_steps : it)) * 768u * 4096u + act_offset_tile(tx.panel, x_row_t);
                        if constexpr (M == 1) {
                            const unsigned c_h = blockIdx.x & 1u;
                            if (TPOW_SUP_L2_EN && is_sup && ((it & 7u) != 7u)) {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                                             "[%0], [%1], %4, [%2], %3;"
                                             :: "r"(dst + c_h * kPanelBytes), "l"(input + c_h * kActStride), "r"(bar),
                                                "h"(uint16_t(3u)), "n"(kXSliceBytes) : "memory");
                            } else {
                                uint64_t pol_ef;
                                asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], %5, [%2], %3, %4;"
                                             :: "r"(dst + c_h * kPanelBytes), "l"(input + c_h * kActStride), "r"(bar),
                                                "h"(uint16_t(3u)), "l"(pol_ef), "n"(kXSliceBytes) : "memory");
                            }
                        } else {
                            uint64_t pol_ef;
                            asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
                            const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                                   c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                            const unsigned x_dst_off_c = (c_c / kPerPanel) * kPanelBytes + (c_c % kPerPanel) * kXSliceBytes;
                            const unsigned x_src_off_c = (c_c / kPerPanel) * kActStride + (c_c % kPerPanel) * kXSliceBytes;
#if TPOW_X_TMA128
                            if constexpr (kRouted) {
                                const unsigned line = it * (768u * 4096u / kXLine)
                                                    + (act_offset_tile(tx.panel, x_row_t) + x_src_off_c) / kXLine;
                                load_x_half_tma(x_pages, line, dst + x_dst_off_c, bar, x_mask_route, pol_ef);
                            } else
#endif
                            {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], %5, [%2], %3, %4;"
                                             :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                                "h"((kRouted ? x_mask_route : uint16_t(kRowMask << r_c))), "l"(pol_ef), "n"(kXSliceBytes) : "memory");
                            }
                        }
                    }
                }
                if (tx.w) {
                    uint64_t pol_el;
                    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
#if TPOW_BACK_NVL5D
                    const CUtensorMap* wm = &bweights->both;
                    auto load_w3 = [&](unsigned panel, unsigned target, uint16_t mask) {
                        const unsigned pbit = ((kBackWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t) ^ unsigned(SwapAB)) & 1u;
                        const unsigned y = ((col_t & 1u) << 6u) | (pbit << 5u);
                        const unsigned z = (col_t & 2u);
                        const unsigned w = (col_t & 4u) >> 1u;
                        const unsigned v = (panel << 2u) | ((col_t & 8u) >> 2u);
                        if constexpr (M == 1) {
                            (void)mask;
                            asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                                         "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                                         :: "r"(target), "l"(wm), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                                            "r"(bar), "l"(pol_el) : "memory");
                        } else {
                            asm volatile("cp.async.bulk.tensor.5d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8, %9;"
                                         :: "r"(target), "l"(wm), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                                            "r"(bar), "h"(mask), "l"(pol_el) : "memory");
                        }
                    };
                    if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p)
                            load_w3(tx.panel + p, dst + p * kPanelBytes + kXBytes, 0u);
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            const uint16_t mask = kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u));
                            load_w3(tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c),
                                    dst + (r_c & 1u) * kPanelBytes + kXBytes, mask);
                        }
                    }
#else
                    if constexpr (M == 1) {
                        if constexpr (Regular == 1 && TPOW_SIDE_ROT > 0u && __CUDACC_VER_MAJOR__ >= 13) {
                            load_side_weight_cyclic(c_pipe.w3, tx.panel, col, dst, bar, pol_el);
                        } else if constexpr (TPOW_LINEAR_BACK_2D && __CUDACC_VER_MAJOR__ >= 13) {
                            #pragma unroll
                            for (unsigned p = 0; p < 2; ++p)
                                load_w34_2d<false>(w34_map, (tx.panel + p) * 16u + col_t, dst + p * kPanelBytes + kXBytes, bar, 0u, pol_el);
                        } else {
                            #pragma unroll
                            for (unsigned p = 0; p < 2; ++p) {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                             "[%0], [%1], 32768, [%2], %3;"
                                             :: "r"(dst + p * kPanelBytes + kXBytes),
                                                "l"(c_pipe.w3 + ((tx.panel + p) * 4096 + col) * 128), "r"(bar), "l"(pol_el) : "memory");
                            }
                        }
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            const unsigned wp = tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c);
                            const uint16_t mask = kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u));
                            if constexpr (TPOW_LINEAR_BACK_2D && __CUDACC_VER_MAJOR__ >= 13) {
                                load_w34_2d<true>(w34_map, wp * 16u + col_t, dst + (r_c & 1u) * kPanelBytes + kXBytes, bar, mask, pol_el);
                            } else {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], 32768, [%2], %3, %4;"
                                             :: "r"(dst + (r_c & 1u) * kPanelBytes + kXBytes),
                                                "l"(c_pipe.w3 + (wp * 4096 + col) * 128), "r"(bar),
                                                "h"(mask), "l"(pol_el) : "memory");
                            }
                        }
                    }
#endif
                }
            };
            if (tid < 32 && elected && my_steps_l3 > 0u) issue_l3(0u, 0u);

            constexpr bool kUseGprKoffH0 = (TPOW_GPR_KOFF == 1 || TPOW_GPR_KOFF == 2);
            uint32_t rkoff = kOffset;
            if constexpr (kUseGprKoffH0) asm("" : "+r"(rkoff));
            uint32_t next[128];
            #pragma unroll
            for (auto& v : next) v = kOffset;
            constexpr bool kBatch8En = (TPOW_WGMMA_BATCH8 == 1 || TPOW_WGMMA_BATCH8 == 2);

#if TPOW_BIAS_PERSIST
            static_assert(4 <= TPOW_L34_BIAS_PAIRS && TPOW_L34_BIAS_PAIRS <= 10);
            constexpr bool kPeelL3 = TPOW_L34_PEEL_L3 && (M == 4 || Regular == 1) && (__CUDACC_VER_MAJOR__ >= 13);
            constexpr bool kAdvL3 = TPOW_L34_ADVANCE_SS && (Regular == 1 || kRouted || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
            constexpr int kFirstBiasPairsL3 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? TPOW_L34_BIAS_PAIRS : 6) : 4;
            constexpr bool kPersistBiasL3 = (M == 4 || Regular == 1);
            uint2 first_bias[kFirstBiasPairsL3];
#endif

            #pragma unroll 1
            for (unsigned iter = 0; iter < my_steps_l3; ++iter) {
                uint32_t c[128];
                #pragma unroll
                for (int i = 0; i < 128; ++i) c[i] = next[i];
                const unsigned bank_cur = ((Regular >= 0) ? (Regular == 0) : (M == 1 && (!SwapAB || ((cta_meta & 2u) != 0u)))) ? (iter & 1u) : 0u;
                const auto* tile_bias = cached + bank_cur * 256;
#if !TPOW_BIAS_PERSIST
                static_assert(4 <= TPOW_L34_BIAS_PAIRS && TPOW_L34_BIAS_PAIRS <= 10);
                constexpr bool kPeelL3 = TPOW_L34_PEEL_L3 && (M == 4 || Regular == 1) && (__CUDACC_VER_MAJOR__ >= 13);
                constexpr bool kAdvL3 = TPOW_L34_ADVANCE_SS && (Regular == 1 || kRouted || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
                constexpr int kFirstBiasPairsL3 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? TPOW_L34_BIAS_PAIRS : 6) : 4;
                constexpr bool kPersistBiasL3 = false;
                uint2 first_bias[kFirstBiasPairsL3];
#endif

#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
                uint64_t hv0, hv1;
#define TPOW_L3_JIT_RING_STEP() do { \
                    if constexpr (kJitRing && kRouted) { \
                        if (t == 1u && iter >= 3u && wg == 1) { \
                            unsigned tid_h; \
                            asm volatile("mov.u32 %0, %%tid.x;" : "=r"(tid_h)); \
                            const unsigned f_h = tid_h - 128u; \
                            const unsigned g_h = (f_h & 7u) | ((f_h & 24u) << 2u) | ((f_h & 96u) >> 2u); \
                            const unsigned s_done = iter - 3u; \
                            const unsigned unit_off = (((cta_meta >> 2u) & 3u) * 12u + ((cta_meta >> 4u) & 15u)); \
                            uint4* hp = reinterpret_cast<uint4*>(part) + size_t(((s_done & 3u) * 48u + unit_off) * 128u + g_h); \
                            uint64_t pol_h; \
                            asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_h)); \
                            asm volatile( \
                                "{\n\t" \
                                ".reg .b128 r, z;\n\t" \
                                "mov.b128 z, {0, 0};\n\t" \
                                "atom.relaxed.gpu.global.exch.L2::cache_hint.b128 r, [%2], z, %3;\n\t" \
                                "mov.b128 {%0, %1}, r;\n\t" \
                                "}" \
                                : "=l"(hv0), "=l"(hv1) : "l"(hp), "l"(pol_h) : "memory"); \
                        } else if (t == 3u && iter >= 3u && wg == 1) { \
                            unsigned tid_h; \
                            asm volatile("mov.u32 %0, %%tid.x;" : "=r"(tid_h)); \
                            const unsigned f_h = tid_h - 128u; \
                            const unsigned g_h = (f_h & 7u) | ((f_h & 24u) << 2u) | ((f_h & 96u) >> 2u); \
                            const unsigned s_done = iter - 3u; \
                            const unsigned unit_off = (((cta_meta >> 2u) & 3u) * 12u + ((cta_meta >> 4u) & 15u)); \
                            const unsigned c0_h = head_pair_col(g_h); \
                            const uint32_t v0 = uint32_t(hv0), v1 = uint32_t(hv0 >> 32u); \
                            const uint32_t v2 = uint32_t(hv1), v3 = uint32_t(hv1 >> 32u); \
                            const uint32_t q = pack_top( \
                                v0 * tpow::Q_MUL + cached[256u + c0_h + 0u], \
                                v1 * tpow::Q_MUL + cached[256u + c0_h + 1u], \
                                v2 * tpow::Q_MUL + cached[256u + c0_h + 2u], \
                                v3 * tpow::Q_MUL + cached[256u + c0_h + 3u]); \
                            uint32_t* dst8 = c_pipe.head8 + size_t((s_done * 48u + unit_off) * 128u + head_pair_word(g_h)); \
                            uint64_t pol_h; \
                            asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_h)); \
                            asm volatile("st.global.L1::no_allocate.L2::cache_hint.u32 [%0], %1, %2;" \
                                         :: "l"(dst8), "r"(q), "l"(pol_h) : "memory"); \
                        } \
                    } \
                } while (0)
#else
#define TPOW_L3_JIT_RING_STEP() do {} while (0)
#endif
#define TPOW_L3_STAGE_INLINE(t_) do { \
                    const unsigned t = (t_); \
                    int s = t % kStages; \
                    if (tid < 32 && elected) { \
                        if (t < 15u) issue_l3(iter, t + 1u); \
                        else if (iter + 1u < my_steps_l3) issue_l3(iter + 1u, 0u); \
                    } \
                    wait_stage(ready + 8 * s, (t / kStages) & 1); \
                    if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory"); \
                    for (auto& v : c) cute::warpgroup_fence_operand(v); \
                    cute::warpgroup_arrive(); \
                    unsigned start_slab = (s * kStageBytes) / 16u; \
                    uint64_t da = (2ull << 62 | 32ull << 32) | ax; \
                    uint64_t db = high | bw; \
                    if constexpr (kAdvL3) { \
                        advance_ss(da, db, start_slab, start_slab); \
                    } \
                    for (int i = 0; i < 2; ++i) { \
                        unsigned slab = (s * kStageBytes + i * kPanelBytes) / 16; \
                        if constexpr (kAdvL3) { \
                            for (int j = 0; j < 4; ++j) { \
                                if (j == 0 && i == 1) { \
                                    advance_ss(da, db, 3326, 2048); \
                                } else if (j == 2) { \
                                    advance_ss(da, db, 254, 512); \
                                } else if (j != 0) { \
                                    advance_ss(da, db, 2, 512); \
                                } \
                                mma(da, db, c, true, std::make_index_sequence<128>{}); \
                            } \
                        } else { \
                            for (int j = 0; j < 4; ++j) { \
                                mma((2ull << 62 | 32ull << 32) | (ax + slab + (j / 2) * 256u + (j % 2) * 2u), \
                                    high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true, \
                                    std::make_index_sequence<128>{}); \
                            } \
                        } \
                        if (!kBatch8En || i == 1) cute::warpgroup_commit_batch(); \
                    } \
                    TPOW_L3_JIT_RING_STEP(); \
                    if (t == 0u && iter > 0u) { \
                        const bool is_sup_d = (Regular >= 0) ? (Regular == 0) : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false); \
                        if (!is_sup_d) { \
                            publish_y_w8(tid, c_pipe.y3_prod + kY3CounterStride * ((cta_meta >> 2) & 3u)); \
                        } else if (((iter - 1u) & 7u) == 7u) { \
                            asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory"); \
                            if ((tid & 127u) == 0u) { \
                                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                             :: "l"(c_pipe.y3_sup_prod + ((iter - 1u) >> 3)) : "memory"); \
                            } \
                        } \
                    } \
                    if ((t == 13u || t == 14u) && tid < 32u && elected) { \
                        const bool is_sup_w = (Regular >= 0) ? (Regular == 0) : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false); \
                        if (t == 14u && !is_sup_w) { \
                            if (iter >= 1u) y3_epoch_wait<false>(c_pipe.y3_prod + kY3CounterStride * ((cta_meta >> 2) & 3u), iter - 1u); \
                            asm volatile("mbarrier.arrive.release.cta.shared::cta.b64 _, [%0];" :: "r"(ready + 8u) : "memory"); \
                        } else if (t == 13u && is_sup_w) { \
                            const unsigned sup_idx = iter >> 3; \
                            if ((iter & 7u) == 0u && sup_idx >= 2u) pipe_wait_ge<2u, TPOW_PIPE_L3_SPIN_NS>(c_pipe.y3_sup_cons + (sup_idx - 2u)); \
                        } \
                    } \
                    if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory"); \
                    if (wg == 2) { \
                        if (!(t & 1)) continue; \
                        if constexpr (kBatch8En) cute::warpgroup_wait<1>(); \
                        else                     cute::warpgroup_wait<2>(); \
                        release_stage<M, N, kRouted, kLivePairL34, kAltMid>(release + 8u * (t & 2u), 0); \
                    } \
                    if (t == 15) { \
                        if (!kPersistBiasL3 || iter == 0u) { \
                            for (int j = 0; j < kFirstBiasPairsL3; ++j) { \
                                unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2); \
                                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" \
                                             : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory"); \
                            } \
                        } \
                    } \
                    cute::warpgroup_wait<0>(); \
                    for (auto& v : c) cute::warpgroup_fence_operand(v); \
                    release_stage<M, N, kRouted, kLivePairL34, kAltMid>(release + 8u * (t & 2u), s); \
                } while (0)
                if constexpr (kPeelL3) {
                    TPOW_L3_STAGE_INLINE(0u);
                    TPOW_L3_STAGE_INLINE(1u);
                    TPOW_L3_STAGE_INLINE(2u);
                    TPOW_L3_STAGE_INLINE(3u);
                    #pragma unroll 2
                    for (unsigned tt = 4u; tt < 12u; ++tt) TPOW_L3_STAGE_INLINE(tt);
                    TPOW_L3_STAGE_INLINE(12u);
                    TPOW_L3_STAGE_INLINE(13u);
                    TPOW_L3_STAGE_INLINE(14u);
                    TPOW_L3_STAGE_INLINE(15u);
                } else {
                    #pragma unroll 4
                    for (unsigned tt = 0u; tt < 16u; ++tt) TPOW_L3_STAGE_INLINE(tt);
                }
#undef TPOW_L3_STAGE_INLINE
#undef TPOW_L3_JIT_RING_STEP

                const bool is_sup_e = (Regular >= 0) ? (Regular == 0) : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false);
                const unsigned rq_e = (cta_meta >> 2) & 3u, fc_e = (cta_meta >> 4) & 15u;
                const unsigned col_e = is_sup_e ? supplemental_col(iter, fc_e) : fc_e;
                int8_t* y_base_e = c_pipe.ring_main + (is_sup_e ? kPipeRingMainBytes : y3_regular_base(rq_e, iter));
                const unsigned y_row_e = is_sup_e ? ((iter >> 3) & 1u) : (rq_e & 1u);
                uint64_t epi_pol3 = 0ull;
                if constexpr (TPOW_POL_HOIST) asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(epi_pol3));
                constexpr int kEpiRefillL3 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? 4 : 2;
                epilogue<true, false, kUseGprKoffH0, kFirstBiasPairsL3, (TPOW_Y3_EN_PURE != 0), kEpiRefillL3, kAltMid>(
                    c, int(y_row_e), int(col_e) * 256, tile_bias, y_base_e,
                    first_bias, next, epi_pol3, rkoff, base + kHeadBarOffset + 16);
            }

            if (my_steps_l3 > 0u) {
                const bool is_sup_f = (Regular >= 0) ? (Regular == 0) : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false);
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                if ((tid & 127u) == 0u) {
                    if (!is_sup_f) {
                        asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                     :: "l"(c_pipe.y3_prod + kY3CounterStride * ((cta_meta >> 2) & 3u)) : "memory");
                    } else {
                        asm volatile("red.release.gpu.global.add.u32 [%0], 1;"
                                     :: "l"(c_pipe.y3_sup_prod + ((my_steps_l3 - 1u) >> 3)) : "memory");
                    }
                }
            }
        }
    } else {
        if constexpr (!(M == 4 && N == 2 && SwapAB)) {
#if TPOW_PIPE_L34_DIET
            const uint32_t low = (base >> 4) + (1u << 16);
            const uint32_t ax = low + wg * (64 * 8);
            const uint32_t bw = low + 192 * 8;
#endif
            const unsigned my_steps_l4 = (M == 1)
                ? ((SwapAB || ((cta_meta & 2u) != 0u)) ? side_steps : total_steps)
                : total_steps;
            uint64_t pol_ef_h = 0ull;
            if constexpr (M == 1) {
                asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef_h));
            }
            auto issue_l4 = [&](unsigned it, unsigned t) {
                const bool is_sup = (M == 1) ? (SwapAB ? true : ((cta_meta & 2u) != 0u)) : false;
                const unsigned rq = (cta_meta >> 2) & 3u, fc = (cta_meta >> 4) & 15u;
                unsigned col_t, bank_t, x_row_t;
                bool lb_t, rw_t, rx_t;
                const int8_t* x_base_t;
                if (is_sup) {
                    const unsigned sup_idx = it >> 3, cp = it & 7u;
                    col_t = supplemental_col(it, fc);
                    bank_t = it & 1u;
                    lb_t = true;
                    rw_t = (it != 0u && cp == 0u);
                    rx_t = (cp != 0u);
                    x_base_t = c_pipe.ring_sup;
                    x_row_t = sup_idx & 1u;
                } else {
                    col_t = fc;
                    bank_t = 0u;
                    lb_t = (it == 0u);
                    rw_t = (it != 0u);
                    rx_t = false;
                    x_base_t = c_pipe.ring_main + y3_regular_base(rq, it);
                    x_row_t = rq & 1u;
                }
                const Tile tile = {x_row_t, col_t, 0u, bank_t, lb_t, rw_t, rx_t, true};
                auto tx = transfer<true>(tile, it, t);
                // Reverse both K operands in complete pairs of panels.
                tx.panel ^= 30u;
                const unsigned col = col_t * 256u, s = t % kStages, dst = base + s * kStageBytes, bar = ready + 8 * s;
                if (it != 0 || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);

                if (it == 0u && t == 0u) {
                    if (is_sup) {
                        pipe_wait_ge<6u>(c_pipe.y3_sup_prod);
                    } else {
                        y3_epoch_wait<true>(c_pipe.y3_prod + kY3CounterStride * rq, 0u);
                    }
                }

                constexpr unsigned repair_bytes = 8192u;
                static_assert(kStages == 2 && kXBytes == 3u * repair_bytes);
                const bool repair = is_sup && rx_t && t == 1u && TPOW_KREUSE;
                if (repair) tx.bytes -= 2u * kXBytes - repair_bytes;
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(bar), "r"(tx.bytes) : "memory");
                if (tx.bias) {
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                 "[%0], [%1], %3, [%2];"
                                 :: "r"(base + kBiasOffset + bank_t * kBiasBytes),
                                    "l"(c_pipe.b4 + col), "r"(bar), "n"(kBiasBytes) : "memory");
                }
                if (tx.x) {
                    const int8_t* input = x_base_t + act_offset_tile(tx.panel, x_row_t);
                    if constexpr (M == 1) {
                        const unsigned c_h = blockIdx.x & 1u;
                        uint64_t pol_x = pol_ef_h;
                        if (TPOW_SUP_L2_EN && is_sup && ((it & 7u) != 7u))
                            asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_x));
                        if (repair) {
                            if (c_h == 1u) {
                                constexpr unsigned off = kXBytes - repair_bytes;
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], %5, [%2], %3, %4;"
                                             :: "r"(dst + kPanelBytes + off), "l"(input + kActStride + off), "r"(bar),
                                                "h"(uint16_t(3u)), "l"(pol_x), "n"(repair_bytes) : "memory");
                            }
                        } else {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], %5, [%2], %3, %4;"
                                         :: "r"(dst + c_h * kPanelBytes), "l"(input + c_h * kActStride), "r"(bar),
                                            "h"(uint16_t(3u)), "l"(pol_x), "n"(kXSliceBytes) : "memory");
                        }
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        const unsigned x_dst_off_c = (c_c / kPerPanel) * kPanelBytes + (c_c % kPerPanel) * kXSliceBytes;
                        const unsigned x_src_off_c = (c_c / kPerPanel) * kActStride + (c_c % kPerPanel) * kXSliceBytes;
                        if constexpr (TPOW_Y3_EN_PURE && M == 4 && N == 4) {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster "
                                         "[%0], [%1], %4, [%2], %3;"
                                         :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                            "h"((kRouted ? x_mask_route : uint16_t(kRowMask << r_c))), "n"(kXSliceBytes) : "memory");
                        } else {
                            uint64_t pol_ef;
                            asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
#if TPOW_X_TMA128
                            if constexpr (kRouted) {
                                const unsigned byte_off = y3_regular_base(rq, it) + act_offset_tile(tx.panel, x_row_t) + x_src_off_c;
                                load_x_half_tma(x_ring, byte_off / kXLine, dst + x_dst_off_c, bar, x_mask_route, pol_ef);
                            } else
#endif
                            {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], %5, [%2], %3, %4;"
                                             :: "r"(dst + x_dst_off_c), "l"(input + x_src_off_c), "r"(bar),
                                                "h"((kRouted ? x_mask_route : uint16_t(kRowMask << r_c))), "l"(pol_ef), "n"(kXSliceBytes) : "memory");
                            }
                        }
                    }
                }
                if (tx.w) {
                    uint64_t pol_el;
                    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
#if TPOW_BACK_NVL5D
                    const CUtensorMap* wm = &bweights->both;
                    auto load_w4 = [&](unsigned panel, unsigned target, uint16_t mask) {
                        const unsigned pbit = ((kBackWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t) ^ unsigned(!SwapAB)) & 1u;
                        const unsigned y = ((col_t & 1u) << 6u) | (pbit << 5u);
                        const unsigned z = (col_t & 2u);
                        const unsigned w = (col_t & 4u) >> 1u;
                        const unsigned v = (panel << 2u) | ((col_t & 8u) >> 2u);
                        if constexpr (M == 1) {
                            (void)mask;
                            asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                                         "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                                         :: "r"(target), "l"(wm), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                                            "r"(bar), "l"(pol_el) : "memory");
                        } else {
                            asm volatile("cp.async.bulk.tensor.5d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8, %9;"
                                         :: "r"(target), "l"(wm), "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v),
                                            "r"(bar), "h"(mask), "l"(pol_el) : "memory");
                        }
                    };
                    if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p)
                            load_w4(tx.panel + p, dst + p * kPanelBytes + kXBytes, 0u);
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if (kAlternateWeight && kRouted ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            const uint16_t mask = kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u));
                            load_w4(tx.panel + (kAlternateWeight && kRouted ? (r_c & 1u) : r_c),
                                    dst + (r_c & 1u) * kPanelBytes + kXBytes, mask);
                        }
                    }
#else
                    if constexpr (M == 1) {
                        if constexpr (TPOW_LINEAR_BACK_2D && __CUDACC_VER_MAJOR__ >= 13) {
                            #pragma unroll
                            for (unsigned p = 0; p < 2; ++p)
                                load_w34_2d<false>(w34_map, 512u + (tx.panel + p) * 16u + col_t, dst + p * kPanelBytes + kXBytes, bar, 0u, pol_el);
                        } else {
                            #pragma unroll
                            for (unsigned p = 0; p < 2; ++p) {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                             "[%0], [%1], 32768, [%2], %3;"
                                             :: "r"(dst + p * kPanelBytes + kXBytes),
                                                "l"(c_pipe.w4 + ((tx.panel + p) * 4096 + col) * 128), "r"(bar), "l"(pol_el) : "memory");
                            }
                        }
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if (kAlternateWeight && kRouted ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            const unsigned wp = tx.panel + (kAlternateWeight && kRouted ? (r_c & 1u) : r_c);
                            const uint16_t mask = kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u));
                            if constexpr (TPOW_LINEAR_BACK_2D && __CUDACC_VER_MAJOR__ >= 13) {
                                load_w34_2d<true>(w34_map, 512u + wp * 16u + col_t, dst + (r_c & 1u) * kPanelBytes + kXBytes, bar, mask, pol_el);
                            } else {
                                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                             "[%0], [%1], 32768, [%2], %3, %4;"
                                             :: "r"(dst + (r_c & 1u) * kPanelBytes + kXBytes),
                                                "l"(c_pipe.w4 + (wp * 4096 + col) * 128), "r"(bar),
                                                "h"(mask), "l"(pol_el) : "memory");
                            }
                        }
                    }
#endif
                }
            };
            if (tid < 32 && elected && my_steps_l4 > 0u) issue_l4(0u, 0u);

            constexpr bool kUseGprKoffH1 = (TPOW_GPR_KOFF == 2 || TPOW_GPR_KOFF == 3);
            uint32_t rkoff = kOffset;
            if constexpr (kUseGprKoffH1) asm("" : "+r"(rkoff));
            uint32_t next[128];
            #pragma unroll
            for (auto& v : next) v = kOffset;
            constexpr bool kHeadUblkDefer = TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && !TPOW_HEAD_REDG &&
                                            TPOW_HEAD_UBLK_OPT && TPOW_HEAD_UBLK_DEFER;

#if TPOW_BIAS_PERSIST
            constexpr int kFirstBiasPairsL4 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? 6 : 6) : 4;
            constexpr bool kAdvL4 = TPOW_L34_ADVANCE_SS && (kRouted || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
            constexpr bool kPersistBiasL4 = (M == 4);
            uint2 first_bias[kFirstBiasPairsL4];
#endif
            constexpr bool kTileTurnL4 = (TPOW_L4_TILE_TURN != 0) && (TPOW_HEAD_REDG != 0) &&
                                         kRouted && !kJitRing && (TPOW_WGMMA_BATCH8 == 2) &&
                                         (TPOW_L34_ADVANCE_SS != 0) && (TPOW_W_SWIZZLE == 32) &&
                                         (__CUDACC_VER_MAJOR__ >= 13);
            uint32_t prev_h[kTileTurnL4 ? 16 : 1];

            #pragma unroll 1
            for (unsigned iter = 0; iter < my_steps_l4; ++iter) {
                uint32_t c[128];
                #pragma unroll
                for (int i = 0; i < 128; ++i) c[i] = next[i];
                const bool is_sup_c = (M == 1) ? (SwapAB ? true : ((cta_meta & 2u) != 0u)) : false;
                const unsigned bank_cur = is_sup_c ? (iter & 1u) : 0u;
                const auto* tile_bias = cached + bank_cur * 256;
#if !TPOW_BIAS_PERSIST
                constexpr int kFirstBiasPairsL4 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? 6 : 6) : 4;
                constexpr bool kAdvL4 = TPOW_L34_ADVANCE_SS && (kRouted || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
                constexpr bool kPersistBiasL4 = false;
                uint2 first_bias[kFirstBiasPairsL4];
#endif

#if TPOW_BACK_NVL5D && TPOW_X_TMA128
#define TPOW_L4_H4HI_EXTRA_ARGS , bweights, x_ring
#elif TPOW_BACK_NVL5D
#define TPOW_L4_H4HI_EXTRA_ARGS , bweights
#elif TPOW_X_TMA128
#define TPOW_L4_H4HI_EXTRA_ARGS , x_ring
#else
#define TPOW_L4_H4HI_EXTRA_ARGS
#endif
#if TPOW_X_TMA128
#define TPOW_L4_X_ARG , x_ring
#else
#define TPOW_L4_X_ARG
#endif
                // L4 stage macro and split final visit adapted from dadon 39498f23.
                // Keep all 16 projection reductions local to this visit.
#define TPOW_L4_STAGE_INLINE(C_ARR, T_VAR, BATCH8_EXPR, Phase) do { \
                    const unsigned t = (T_VAR); \
                    int s = t % kStages; \
                    if (t < 15u) { \
                        if constexpr (kRouted && (Phase) == 14u) { \
                            if (tid < 32 && elected) post_h4_hi<false, SwapAB>(base, cta_meta, iter, x_mask_route, w_mask_route \
                                TPOW_L4_H4HI_EXTRA_ARGS); \
                        } else { \
                            if (tid < 32 && elected && (!kRouted || t != 0u || iter == 0u)) issue_l4(iter, t + 1u); \
                        } \
                        wait_stage(ready + 8 * s, (t / kStages) & 1); \
                    } else { \
                        if constexpr ((Phase) == 15u) { \
                            if (!(tid < 32 && elected)) { \
                                wait_stage(base + kHeadBarOffset + 8u, iter & 1u); \
                                if (wg != 2) wait_stage(ready + 8u, 1u); \
                            } \
                        } else { \
                            if (!(tid < 32 && elected)) wait_stage(ready + 8 * s, (t / kStages) & 1); \
                        } \
                        if (tid < 32 && elected) { \
                            if (iter + 1u < my_steps_l4) issue_l4(iter + 1u, 0u); \
                        } \
                    } \
                    if constexpr ((Phase) == 14u) { \
                        static_assert(kRouted && kAdvL4 && TPOW_STAGGER_T == 15 && TPOW_WGMMA_BATCH8 == 2); \
                        if (wg == 0) asm volatile("barrier.sync 9, 256;" ::: "memory"); \
                    } \
                    if constexpr ((Phase) == 15u) { \
                        if (wg == 0) asm volatile("barrier.sync 10, 256;" ::: "memory"); \
                    } \
                    if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory"); \
                    for (auto& v : (C_ARR)) cute::warpgroup_fence_operand(v); \
                    cute::warpgroup_arrive(); \
                    const bool batch8_step = (BATCH8_EXPR); \
                    unsigned start_slab = (s * kStageBytes + kPanelBytes) / 16u; \
                    uint64_t da = (2ull << 62 | 32ull << 32) | ax; \
                    uint64_t db = high | bw; \
                    if constexpr (kAdvL4) { \
                        advance_ss(da, db, start_slab, start_slab); \
                    } \
                    for (int i = 0; i < 2; ++i) { \
                        unsigned slab = (s * kStageBytes + (i ^ 1) * kPanelBytes) / 16; \
                        if constexpr (kAdvL4) { \
                            for (int j = 0; j < 4; ++j) { \
                                if (j == 0 && i == 1) { \
                                    advance_ss(da, db, -3842, -5120); \
                                } else if (j == 2) { \
                                    advance_ss(da, db, 254, 512); \
                                } else if (j != 0) { \
                                    advance_ss(da, db, 2, 512); \
                                } \
                                mma(da, db, (C_ARR), true, std::make_index_sequence<128>{}); \
                            } \
                        } else { \
                            for (int j = 0; j < 4; ++j) { \
                                mma((2ull << 62 | 32ull << 32) | (ax + slab + (j / 2) * 256u + (j % 2) * 2u), \
                                    high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), (C_ARR), true, \
                                    std::make_index_sequence<128>{}); \
                            } \
                        } \
                        if (!batch8_step || i == 1) cute::warpgroup_commit_batch(); \
                        if constexpr ((Phase) == 15u) if (i == 0 && wg == 2) wait_stage(ready + 8u, 1u); \
                        if constexpr (kHeadUblkDefer) { \
                            if (i == 0 && t == 0 && iter > 0 && wg == 1 && (tid & 127) < 32) { \
                                if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory"); \
                                __syncwarp(); \
                                asm volatile("barrier.arrive 7, 96;" ::: "memory"); \
                            } \
                        } \
                    } \
                    if constexpr ((Phase) == 14u) { \
                        if (wg == 0) asm volatile("barrier.arrive 4, 256;" ::: "memory"); \
                    } \
                    if constexpr (kTileTurnL4 && (Phase) == 0u) { \
                        if (iter > 0u) { \
                            const unsigned prev_row = 4u * (iter - 1u) + ((cta_meta >> 2) & 3u); \
                            if (tid >= 256u && tid < 288u && elected) { \
                                post_retained_h4_t1(base + kStageBytes, prev_row \
                                    TPOW_L4_X_ARG); \
                            } \
                            emit_head_redg(prev_h, part, prev_row); \
                        } \
                    } \
                    if constexpr (kRouted && kJitRing) { \
                        if (t + 2u == kY3Prefix && tid < 32u) { \
                            if (iter > 0u) asm volatile("barrier.sync 5, 384;" ::: "memory"); \
                            if (elected) { \
                                wait_stage(ready + 8u, ((kY3Prefix - 1u) / 2u) & 1u); \
                                uint32_t* pc = c_pipe.y3_prod; \
                                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                             :: "l"(pc + kY3CounterStride * ((cta_meta >> 2) & 3u)) : "memory"); \
                            } \
                        } \
                    } else { \
                        if (t + 2u == kY3Prefix && !is_sup_c && tid < 32 && elected) { \
                            wait_stage(ready + 8u, ((kY3Prefix - 1u) / 2u) & 1u); \
                            uint32_t* pc = c_pipe.y3_prod; \
                            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                         :: "l"(pc + kY3CounterStride * ((cta_meta >> 2) & 3u)) : "memory"); \
                        } \
                    } \
                    if (t == 14u && tid < 32 && elected) { \
                        if constexpr ((Phase) == 14u) wait_stage(base + kHeadBarOffset + 8u, iter & 1u); \
                        wait_stage(ready + 8u, 1u); \
                        if (is_sup_c && (iter & 7u) == 7u) { \
                            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                         :: "l"(c_pipe.y3_sup_cons + (iter >> 3)) : "memory"); \
                        } \
                    } \
                    if (t == 14u && tid < 32u && elected && iter + 1u < my_steps_l4) { \
                        if (!is_sup_c) { \
                            const uint32_t* pp = c_pipe.y3_prod; \
                            y3_epoch_wait<true>(pp + kY3CounterStride * ((cta_meta >> 2) & 3u), iter + 1u); \
                        } else if ((iter & 7u) == 7u) { \
                            pipe_wait_ge<6u>(c_pipe.y3_sup_prod + ((iter + 1u) >> 3)); \
                        } \
                    } \
                    if (t == TPOW_STAGGER_T && wg == 2) { \
                        if constexpr ((Phase) == 15u) { \
                            if (wg == 2) asm volatile("barrier.arrive 9, 256;" ::: "memory"); \
                        } else { \
                            asm volatile("barrier.arrive 4, 256;" ::: "memory"); \
                        } \
                    } \
                    if constexpr (kHeadUblkDefer) { \
                        if (t == 0 && iter > 0 && wg == 2 && (tid & 127) < 32) { \
                            if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory"); \
                            __syncwarp(); \
                            asm volatile("barrier.arrive 7, 96;" ::: "memory"); \
                        } \
                    } \
                    bool skip_wg2 = false; \
                    if (wg == 2) { \
                        if (!(t & 1)) skip_wg2 = true; \
                        else { \
                            if (batch8_step) cute::warpgroup_wait<1>(); \
                            else             cute::warpgroup_wait<2>(); \
                            release_stage<M, N, kRouted, kLivePairL34>(release + 8u * (t & 2u), 0); \
                        } \
                    } \
                    if (!skip_wg2) { \
                        if (t == 15 && wg == 2) { \
                            cute::warpgroup_wait<1>(); \
                            asm volatile("barrier.sync 3, 128;" ::: "memory"); \
                            if constexpr (kRouted && __CUDACC_VER_MAJOR__ >= 13) { \
                                asm volatile("barrier.arrive 10, 256;" ::: "memory"); \
                            } \
                            const unsigned dst5 = base + kStageBytes + kPanelBytes + 2 * 8192; \
                            const unsigned fc_w5 = (cta_meta >> 4) & 15u; \
                            const unsigned col_w5 = is_sup_c ? supplemental_col(iter, fc_w5) : fc_w5; \
                            const char* src5; \
                            if constexpr (kRouted) { \
                                unsigned rank; \
                                asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(rank)); \
                                const unsigned lcid = unsigned(c_ugpu_main_lcid[rank >> 4]); \
                                const unsigned fc = 4u * (lcid & 3u) + PipeRoute44::col(rank); \
                                src5 = reinterpret_cast<const char*>(c_pipe.w5p) + size_t(fc) * 8192u; \
                            } else { \
                                src5 = reinterpret_cast<const char*>(c_pipe.w5p) + size_t(col_w5) * 8192u; \
                            } \
                            if constexpr (TPOW_PIPE_W5_TMA != 0) { \
                                if (tid == 256) { \
                                    const unsigned hbar = base + kHeadBarOffset; \
                                    uint64_t w5_pol; \
                                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w5_pol)); \
                                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" \
                                                 :: "r"(hbar) : "memory"); \
                                    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint " \
                                                 "[%0], [%1], 8192, [%2], %3;" \
                                                 :: "r"(dst5), "l"(src5), "r"(hbar), "l"(w5_pol) : "memory"); \
                                } \
                            } else { \
                                for (int n = 0; n < 4; ++n) { \
                                    const unsigned off = n * 2048 + (tid & 127) * 16; \
                                    asm volatile("cp.async.ca.shared.global [%0], [%1], 16;" \
                                                 :: "r"(dst5 + off), "l"(src5 + off) : "memory"); \
                                } \
                                asm volatile("cp.async.commit_group; cp.async.wait_group 0;" ::: "memory"); \
                                asm volatile("fence.proxy.async.shared::cta;" ::: "memory"); \
                                asm volatile("barrier.sync 3, 128;" ::: "memory"); \
                                if (tid == 256) \
                                    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" \
                                                 :: "r"(base + kHeadBarOffset) : "memory"); \
                            } \
                        } \
                        if (t == 15) { \
                            if (!kPersistBiasL4 || iter == 0u) { \
                                for (int j = 0; j < kFirstBiasPairsL4; ++j) { \
                                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2); \
                                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" \
                                                 : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory"); \
                                } \
                            } \
                        } \
                        if constexpr (kRouted && (Phase) == 13u) { \
                            if (wg == 0) { \
                                cute::warpgroup_wait<1>(); \
                                return_h4_high(release); \
                                if (tid < 32 && elected) post_h4_hi<true, SwapAB>(base, cta_meta, iter, x_mask_route, w_mask_route \
                                    TPOW_L4_H4HI_EXTRA_ARGS); \
                            } \
                        } \
                        cute::warpgroup_wait<0>(); \
                        for (auto& v : (C_ARR)) cute::warpgroup_fence_operand(v); \
                        if constexpr ((Phase) == 13u) { \
                            if (wg == 0) return_h4_low(release); \
                            else release_stage<M, N, kRouted, kLivePairL34>(release, 1); \
                        } else { \
                            if (t != 15) release_stage<M, N, kRouted, kLivePairL34>(release + 8u * (t & 2u), s); \
                        } \
                        if constexpr (TPOW_W5_PREFETCH != 0 && TPOW_PIPE_W5_TMA == 0) { \
                            if (t == 12 && (is_sup_c || iter == 0u) && tid < 64u) { \
                                const unsigned fc_pf = (cta_meta >> 4) & 15u; \
                                const unsigned col_pf = is_sup_c ? supplemental_col(iter, fc_pf) : fc_pf; \
                                const char* pf = reinterpret_cast<const char*>(c_pipe.w5p) + size_t(col_pf) * 8192u + tid * 128u; \
                                asm volatile("prefetch.global.L1 [%0];" :: "l"(pf)); \
                            } \
                        } \
                    } \
                } while (0)

                const unsigned part_row = is_sup_c
                    ? (split_row + (iter >> 3))
                    : (4u * iter + ((cta_meta >> 2) & 3u));
#if TPOW_HEAD_REDG && TPOW_L4_TILE_TURN && (__CUDACC_VER_MAJOR__ >= 13)
                if constexpr (kTileTurnL4) {
                    TPOW_L4_STAGE_INLINE(c, 0u, true, 0u);
                    TPOW_L4_STAGE_INLINE(c, 1u, true, 16u);
                    #pragma unroll 2
                    for (unsigned tt = 2u; tt < 12u; ++tt) {
                        TPOW_L4_STAGE_INLINE(c, tt, true, 16u);
                    }
                    TPOW_L4_STAGE_INLINE(c, 12u, true, 16u);
                    TPOW_L4_STAGE_INLINE(c, 13u, false, 13u);
                    TPOW_L4_STAGE_INLINE(c, 14u, true, 14u);
                    TPOW_L4_STAGE_INLINE(c, 15u, false, 15u);
                    head_epilogue_wg_turn<kUseGprKoffH1, kFirstBiasPairsL4>(
                        c, tile_bias, base + kStageBytes, base + kHeadBarOffset,
                        iter & 1, first_bias, next, release, rkoff, prev_h);
                } else
#endif
                {
                    if constexpr (kRouted) {
                        #pragma unroll 2
                        for (unsigned tt = 0; tt < 12u; ++tt) {
                            TPOW_L4_STAGE_INLINE(c, tt, (TPOW_WGMMA_BATCH8 == 2), 16u);
                        }
                        TPOW_L4_STAGE_INLINE(c, 12u, (TPOW_WGMMA_BATCH8 == 2), 16u);
                        TPOW_L4_STAGE_INLINE(c, 13u, false, 13u);
                        TPOW_L4_STAGE_INLINE(c, 14u, (TPOW_WGMMA_BATCH8 == 2), 14u);
                        TPOW_L4_STAGE_INLINE(c, 15u, false, 15u);
                    } else {
                        #pragma unroll 4
                        for (unsigned tt = 0; tt < 16; ++tt) {
                            TPOW_L4_STAGE_INLINE(c, tt, (TPOW_WGMMA_BATCH8 == 2) && ((tt & 3u) != 3u), 16u);
                        }
                    }
                    uint64_t epi_pol4 = 0ull;
                    if constexpr (TPOW_POL_HOIST) asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(epi_pol4));
                    head_epilogue_wg_opt<M, N, kUseGprKoffH1, (TPOW_HEAD_UBLK_OPT != 0), (TPOW_PIPE_W5_TMA != 0), kRouted, kFirstBiasPairsL4, kLivePairL34, (kRouted && kJitRing)>(
                        c, part_row, tile_bias, part, base + kStageBytes,
                        base + kHeadBarOffset, iter & 1, wg, first_bias, next,
                        release, elected, epi_pol4, rkoff, iter + 1u < my_steps_l4
#if TPOW_X_TMA128
                        , x_ring
#endif
                    );
                }
#undef TPOW_L4_STAGE_INLINE
#undef TPOW_L4_H4HI_EXTRA_ARGS
#undef TPOW_L4_X_ARG
#if !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && TPOW_HEAD_REDG)
                if constexpr (kHeadUblkDefer) {
                    if (iter + 1u < my_steps_l4 && tid < 32u) release_stage<M, N, kRouted, kLivePairL34>(release + 16u, 1);
                } else {
                    if (!TPOW_HEAD_RED) release_stage<M, N, kRouted, kLivePairL34>(release + 16u, 1);
                }
#endif
            }
#if TPOW_HEAD_REDG && TPOW_L4_TILE_TURN && (__CUDACC_VER_MAJOR__ >= 13)
            if constexpr (kTileTurnL4) {
                if (my_steps_l4 > 0u) {
                    const unsigned last_row = 4u * (my_steps_l4 - 1u) + ((cta_meta >> 2) & 3u);
                    emit_head_redg(prev_h, part, last_row);
                }
            }
#endif
#if !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && TPOW_HEAD_REDG)
            if constexpr (kHeadUblkDefer) {
                if ((tid & 127u) < 32u && elected) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
            } else {
                if ((tid & 31u) == 0u) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
            }
#endif
        }
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

template<int M, int N, bool SwapAB, bool HomedY2 = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden_pipe_l34(uint32_t* __restrict__ part, unsigned total_steps, unsigned side_steps
#if TPOW_BACK_NVL5D
                , const __grid_constant__ std::conditional_t<(M == 4 && N == 4), BackWeightMaps, FrontWeightMaps> bweights
#elif TPOW_LINEAR_BACK_2D
                , const __grid_constant__ CUtensorMap w34_map
#endif
#if TPOW_X_TMA128
                , const __grid_constant__ CUtensorMap x_ring, const __grid_constant__ CUtensorMap x_pages
#endif
) {
    if (!start_pair<true>()) return;
    if constexpr (M == 1 && SwapAB && __CUDACC_VER_MAJOR__ >= 13) {
        if (c_ugpu_side_role[blockIdx.x >> 1] < 4u)
            hidden_pipe_l34_body<M, N, SwapAB, 1, FrontWeightMaps, HomedY2>(part, total_steps, side_steps
#if TPOW_BACK_NVL5D
                                                  , &bweights
#elif TPOW_LINEAR_BACK_2D
                                                  , &w34_map
#endif
#if TPOW_X_TMA128
                                                  , &x_ring, &x_pages
#endif
            );
        else
            hidden_pipe_l34_body<M, N, SwapAB, 0, FrontWeightMaps, HomedY2>(part, total_steps, side_steps
#if TPOW_BACK_NVL5D
                                                  , &bweights
#elif TPOW_LINEAR_BACK_2D
                                                  , &w34_map
#endif
#if TPOW_X_TMA128
                                                  , &x_ring, &x_pages
#endif
            );
    } else {
        using MapsT =
#if TPOW_BACK_NVL5D
            std::conditional_t<(M == 4 && N == 4), BackWeightMaps, FrontWeightMaps>;
#else
            FrontWeightMaps;
#endif
        hidden_pipe_l34_body<M, N, SwapAB, -1, MapsT, HomedY2>(part, total_steps, side_steps
#if TPOW_BACK_NVL5D
                                           , &bweights
#elif TPOW_LINEAR_BACK_2D
                                           , &w34_map
#endif
#if TPOW_X_TMA128
                                           , &x_ring, &x_pages
#endif
        );
    }
}
#endif // TPOW_UGPU_PIPE >= 2
#endif // TPOW_UGPU_PIPE_ACTIVE

// Pack natural row-major W5[32][4096] into m16n8k32 B fragments matching head_epilogue's A
// packing: w5p[k32][n8][lane] = {W5[8n8+g][32k32 + {2t, 2t+1, 8+2t, 9+2t}],
//                                W5[8n8+g][32k32 + 16 + {2t, 2t+1, 8+2t, 9+2t}]}.
__global__ void __launch_bounds__(128) pack_w5_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4, uint2* __restrict__ w5p) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    int lane = idx & 31, n8 = (idx >> 5) & 3, k32 = idx >> 7;
    int t = lane & 3;
    const uint8_t* r = reinterpret_cast<const uint8_t*>(w5) + size_t(n8 * 8 + lane / 4) * 4096;
    uint32_t b0 = r[P4[k32 * 32 + 2 * t]] | (r[P4[k32 * 32 + 2 * t + 1]] << 8) | (r[P4[k32 * 32 + 8 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 9 + 2 * t]]) << 24);
    uint32_t b1 = r[P4[k32 * 32 + 16 + 2 * t]] | (r[P4[k32 * 32 + 17 + 2 * t]] << 8) | (r[P4[k32 * 32 + 24 + 2 * t]] << 16) | (uint32_t(r[P4[k32 * 32 + 25 + 2 * t]]) << 24);
    w5p[idx] = make_uint2(b0, b1);
}

// The following permutation, repacking kernels and model preprocessing come from
// 0x471 754938a1-adc3-40a6-beee-67c9b91812ac, with per-layer event publication.
// Ordering from dadon dadd2447-6a39-4f0b-a4e6-25a09dc3a398.
// Batch all 16 independent groups. Read canonical PRG rows directly.
// Applying a common K permutation to both operands leaves Hamming invariant.
#if TPOW_QUAD_4096 == 0 && TPOW_QUAD_PERM < 2
__global__ void __launch_bounds__(128)
bmma_dist1024_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int grp = blockIdx.z; // 4 layers x 4 independent groups
    const int g0 = grp * 1024;
    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
    int acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
    for (int p = 0; p < 32; ++p) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            int idx = tid + i * 128;
            int r = idx >> 3, c = idx & 7;
            reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(g0+row0+r)*256u+p*8+c];
            reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(g0+col0+r)*256u+p*8+c];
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
            uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
            if (r0 >= c0) { dst[size_t(r0)*1024+c0] = v0; dst[size_t(c0)*1024+r0] = v0; }
            if (r0 >= c0+1) { dst[size_t(r0)*1024+c0+1] = v1; dst[size_t(c0+1)*1024+r0] = v1; }
            if (r0+8 >= c0) { dst[size_t(r0+8)*1024+c0] = v2; dst[size_t(c0)*1024+r0+8] = v2; }
            if (r0+8 >= c0+1) { dst[size_t(r0+8)*1024+c0+1] = v3; dst[size_t(c0+1)*1024+r0+8] = v3; }
        }
    }
}
#endif

#if TPOW_QUAD_4096 == 2 && !TPOW_SILICON_PERM
// High-arithmetic-intensity 128x128 2-stage cp.async.cg binary-XOR-popc distance matrix for GSIZE=4096.
// Halves global weight reads vs 64x64 (~3.0 ms across all 4 layers). Uses dynamic SMEM (72 KiB) for CUDA 12.4+ portability.
constexpr int kBmma128Smem = 2 * 2 * 128 * 36 * sizeof(uint32_t);
__global__ void __launch_bounds__(256)
bmma_dist_128x128_4096(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8) {
    extern __shared__ __align__(16) uint32_t smem_bmma[];
    auto sA = reinterpret_cast<uint32_t (*)[128][36]>(smem_bmma);
    auto sB = reinterpret_cast<uint32_t (*)[128][36]>(smem_bmma + 2 * 128 * 36);

    const int bid = int(blockIdx.x);
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.y);
    const int g0 = grp * 4096;
    const int row0 = by * 128, col0 = bx * 128;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1; // 4 M-warps (32 rows each) x 2 N-warps (64 cols each)
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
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

    int acc[2][8][4] = {};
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
            uint32_t b0[8], b1[8];
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
                const int br = wx * 64 + nj * 8 + g;
                b0[nj] = sB[st][br][kw];
                b1[nj] = sB[st][br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[st][ar][kw], a1 = sA[st][ar + 8][kw];
                const uint32_t a2 = sA[st][ar][kw + 4], a3 = sA[st][ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 8; ++nj) {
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
    uint8_t* dst = dist_u8 + size_t(grp) * 4096u * 4096u;
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int r0 = row0 + wy * 32 + mi * 16 + g;
            const int c0 = col0 + wx * 64 + nj * 8 + t * 2;
            const uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            const uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
            if (r0 >= c0)         { dst[size_t(r0) * 4096 + c0]         = v0; dst[size_t(c0) * 4096 + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * 4096 + c0 + 1]     = v1; dst[size_t(c0 + 1) * 4096 + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * 4096 + c0]     = v2; dst[size_t(c0) * 4096 + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * 4096 + c0 + 1] = v3; dst[size_t(c0 + 1) * 4096 + r0 + 8] = v3; }
        }
    }
}
#endif

#if TPOW_QUAD_4096 > 0 || TPOW_QUAD_PERM == 2
// High-occupancy 64x64 2-stage cp.async.cg binary-popc distance matrix (36 KiB static SMEM, CALL:0, R78).
// Triangular block mapping eliminates all dead upper-triangle CTAs.
#if TPOW_BMMA_AND
__device__ __forceinline__ uint32_t w14_s0(uint32_t x) { return tpow::rotr(x, 7) ^ tpow::rotr(x, 18) ^ (x >> 3); }
__device__ __forceinline__ uint32_t w14_s1(uint32_t x) { return tpow::rotr(x, 17) ^ tpow::rotr(x, 19) ^ (x >> 10); }
struct FastW14Mid {
    uint32_t act[8], w10, w16, w17, c18, c19, c20, c21, c22, c23, c24, c25, c31, c32;
};
struct PrgMid4 {
    FastW14Mid m[4];
};
inline FastW14Mid make_fast_w14_mid(const PrgMidstate& m) {
    auto s0 = [](uint32_t x) { return tpow::rotr(x, 7) ^ tpow::rotr(x, 18) ^ (x >> 3); };
    auto s1 = [](uint32_t x) { return tpow::rotr(x, 17) ^ tpow::rotr(x, 19) ^ (x >> 10); };
    FastW14Mid f;
    for (int i = 0; i < 8; ++i) f.act[i] = m.act[i];
    f.w10 = m.w[10]; f.w16 = m.w16; f.w17 = m.w17;
    f.c18 = m.w[2] + s0(m.w[3]) + s1(m.w16);
    f.c19 = m.w[3] + s0(m.w[4]) + s1(m.w17);
    f.c20 = m.w[4] + s0(m.w[5]) + 0x80000000u;
    f.c21 = m.w[5] + s0(m.w[6]);
    f.c22 = m.w[6] + s0(m.w[7]) + 416u;
    f.c23 = m.w[7] + s0(m.w[8]) + m.w16;
    f.c24 = m.w[8] + s0(m.w[9]) + m.w17;
    f.c25 = m.w[9] + s0(m.w[10]);
    f.c31 = 416u + s0(m.w16);
    f.c32 = m.w16 + s0(m.w17);
    return f;
}
__global__ void __launch_bounds__(128)
prg_fill_w14_popc_kernel(PrgMid4 mids, int8_t* __restrict__ raw_w, uint16_t* __restrict__ row_popc) {
    __shared__ uint32_t s_pc[4];
    const unsigned layer = blockIdx.y;
    const unsigned row = blockIdx.x;
    const unsigned tid = threadIdx.x;
    const uint64_t ctr = uint64_t(row) * 128ull + tid;
    const FastW14Mid& f = mids.m[layer];
    constexpr uint32_t K[64] = TPOW_SHA256_K;
    uint32_t w[16];
    w[11] = __byte_perm(static_cast<uint32_t>(ctr), 0u, 0x0123u);
    w[12] = __byte_perm(static_cast<uint32_t>(ctr >> 32), 0u, 0x0123u);
    w[0] = f.w16; w[1] = f.w17;
    uint32_t a = f.act[0], b = f.act[1], c = f.act[2], d = f.act[3];
    uint32_t e = f.act[4], ff = f.act[5], g = f.act[6], h = f.act[7];
    auto rnd = [&](uint32_t kw) {
        uint32_t S1 = tpow::rotr(e, 6) ^ tpow::rotr(e, 11) ^ tpow::rotr(e, 25);
        uint32_t ch = (e & ff) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + kw;
        uint32_t S0 = tpow::rotr(a, 2) ^ tpow::rotr(a, 13) ^ tpow::rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        h = g; g = ff; ff = e; e = d + t1; d = c; c = b; b = a; a = t1 + S0 + mj;
    };
    rnd(K[11] + w[11]); rnd(K[12] + w[12]); rnd(K[13] + 0x80000000u); rnd(K[14]);
    rnd(K[15] + 416u); rnd(K[16] + f.w16); rnd(K[17] + f.w17);
    w[2] = f.c18 + w[11]; rnd(K[18] + w[2]);
    w[3] = f.c19 + w[12]; rnd(K[19] + w[3]);
    w[4] = f.c20 + w14_s1(w[2]); rnd(K[20] + w[4]);
    w[5] = f.c21 + w14_s1(w[3]); rnd(K[21] + w[5]);
    w[6] = f.c22 + w14_s1(w[4]); rnd(K[22] + w[6]);
    w[7] = f.c23 + w14_s1(w[5]); rnd(K[23] + w[7]);
    w[8] = f.c24 + w14_s1(w[6]); rnd(K[24] + w[8]);
    w[9] = f.c25 + w[2] + w14_s1(w[7]); rnd(K[25] + w[9]);
    w[10] = f.w10 + w14_s0(w[11]) + w[3] + w14_s1(w[8]); rnd(K[26] + w[10]);
    w[11] = w[11] + w14_s0(w[12]) + w[4] + w14_s1(w[9]); rnd(K[27] + w[11]);
    constexpr uint32_t kS0_80 = (0x80000000u >> 7) ^ (0x80000000u >> 18) ^ (0x80000000u >> 3);
    w[12] = w[12] + kS0_80 + w[5] + w14_s1(w[10]); rnd(K[28] + w[12]);
    w[13] = 0x80000000u + w[6] + w14_s1(w[11]); rnd(K[29] + w[13]);
    constexpr uint32_t kS0_416 = ((416u >> 7) | (416u << 25)) ^ ((416u >> 18) | (416u << 14)) ^ (416u >> 3);
    w[14] = kS0_416 + w[7] + w14_s1(w[12]); rnd(K[30] + w[14]);
    w[15] = f.c31 + w[8] + w14_s1(w[13]); rnd(K[31] + w[15]);
    w[0] = f.c32 + w[9] + w14_s1(w[14]); rnd(K[32] + w[0]);
    #pragma unroll
    for (int i = 33; i < 64; ++i) {
        uint32_t wi = w[i & 15] + w14_s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + w14_s1(w[(i - 2) & 15]);
        w[i & 15] = wi;
        rnd(K[i] + wi);
    }
    uint32_t o0 = 0x6a09e667u + a, o1 = 0xbb67ae85u + b, o2 = 0x3c6ef372u + c, o3 = 0xa54ff53au + d;
    uint32_t o4 = 0x510e527fu + e, o5 = 0x9b05688cu + ff, o6 = 0x1f83d9abu + g, o7 = 0x5be0cd19u + h;
    uint32_t pc = __popc(o0) + __popc(o1) + __popc(o2) + __popc(o3)
                + __popc(o4) + __popc(o5) + __popc(o6) + __popc(o7);
    uint8_t* dst = reinterpret_cast<uint8_t*>(raw_w) + (size_t(layer) * 4096u + size_t(row)) * 4096u + size_t(tid) * 32u;
    reinterpret_cast<uint4*>(dst)[0] = make_uint4(
        __byte_perm(o0, 0u, 0x0123u), __byte_perm(o1, 0u, 0x0123u),
        __byte_perm(o2, 0u, 0x0123u), __byte_perm(o3, 0u, 0x0123u));
    reinterpret_cast<uint4*>(dst)[1] = make_uint4(
        __byte_perm(o4, 0u, 0x0123u), __byte_perm(o5, 0u, 0x0123u),
        __byte_perm(o6, 0u, 0x0123u), __byte_perm(o7, 0u, 0x0123u));
    pc = __reduce_add_sync(0xffffffffu, pc);
    if ((tid & 31u) == 0u) s_pc[tid >> 5] = pc;
    __syncthreads();
    if (tid == 0u) row_popc[layer * 4096u + row] = uint16_t(s_pc[0] + s_pc[1] + s_pc[2] + s_pc[3]);
}
#endif

template<int GSIZE>
__global__ void __launch_bounds__(128)
bmma_dist_64x64_u8(const int8_t* __restrict__ packed, uint8_t* __restrict__ dist_u8
#if TPOW_BMMA_AND
                   , const uint16_t* __restrict__ row_popc
#endif
                   ) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    __shared__ __align__(16) uint32_t sA[2][64][36];
    __shared__ __align__(16) uint32_t sB[2][64][36];
#if TPOW_BMMA_AND
    __shared__ uint16_t sPopA[64];
    __shared__ uint16_t sPopB[64];
#endif

    const int bid = int(blockIdx.x);
#if TPOW_BMMA_AND
    float rsq;
    asm("rsqrt.approx.f32 %0, %1;" : "=f"(rsq) : "f"(float(8 * bid + 1)));
    int by = int((float(8 * bid + 1) * rsq - 1.0f) * 0.5f);
#else
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
#endif
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.y);
    const int g0 = grp * GSIZE;
    const int row0 = by * 64, col0 = bx * 64;

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);

    auto load_stage = [&](int p, int st) {
        const bool is_diag_ld = (by == bx);
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 128;
            const int r = idx >> 3, c = idx & 7;
            const uint32_t dstA = static_cast<uint32_t>(__cvta_generic_to_shared(&sA[st][r][c * 4]));
            const uint4* srcA = wp + size_t(g0 + row0 + r) * 256u + size_t(p * 8 + c);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstA), "l"(srcA) : "memory");
#if TPOW_BMMA_AND
            if (!is_diag_ld) {
                const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
                const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
                asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
            }
#else
            const uint32_t dstB = static_cast<uint32_t>(__cvta_generic_to_shared(&sB[st][r][c * 4]));
            const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;" :: "r"(dstB), "l"(srcB) : "memory");
#endif
#else
            reinterpret_cast<uint4*>(sA[st][r])[c] = *srcA;
            if (!is_diag_ld) {
                const uint4* srcB = wp + size_t(g0 + col0 + r) * 256u + size_t(p * 8 + c);
                reinterpret_cast<uint4*>(sB[st][r])[c] = *srcB;
            }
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
#if TPOW_BMMA_AND
                const uint32_t (*sB_st)[36] = (by == bx) ? sA[st] : sB[st];
                b0[nj] = sB_st[br][kw];
                b1[nj] = sB_st[br][kw + 4];
#else
                b0[nj] = sB[st][br][kw];
                b1[nj] = sB[st][br][kw + 4];
#endif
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
#if TPOW_BMMA_AND
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.xor.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#endif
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

#if TPOW_BMMA_AND
    if (tid < 64) {
        sPopA[tid] = row_popc[g0 + row0 + tid];
        sPopB[tid] = row_popc[g0 + col0 + tid];
    }
    __syncthreads();
#endif
    auto q8 = [](int v) -> uint8_t {
        int q = (v - 15744) >> 2;
        return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
    };
    uint8_t* dst = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int lr0 = wy * 32 + mi * 16 + g;
            const int lc0 = wx * 32 + nj * 8 + t * 2;
            const int r0 = row0 + lr0;
            const int c0 = col0 + lc0;
#if TPOW_BMMA_AND
            const int pa0 = int(sPopA[lr0]), pa8 = int(sPopA[lr0 + 8]);
            const int pb0 = int(sPopB[lc0]), pb1 = int(sPopB[lc0 + 1]);
            const uint8_t v0 = q8(pa0 + pb0 - 2 * acc[mi][nj][0]);
            const uint8_t v1 = q8(pa0 + pb1 - 2 * acc[mi][nj][1]);
            const uint8_t v2 = q8(pa8 + pb0 - 2 * acc[mi][nj][2]);
            const uint8_t v3 = q8(pa8 + pb1 - 2 * acc[mi][nj][3]);
#else
            const uint8_t v0 = q8(acc[mi][nj][0]), v1 = q8(acc[mi][nj][1]);
            const uint8_t v2 = q8(acc[mi][nj][2]), v3 = q8(acc[mi][nj][3]);
#endif
            if (r0 >= c0)         { dst[size_t(r0) * GSIZE + c0]         = v0; dst[size_t(c0) * GSIZE + r0]         = v0; }
            if (r0 >= c0 + 1)     { dst[size_t(r0) * GSIZE + c0 + 1]     = v1; dst[size_t(c0 + 1) * GSIZE + r0]     = v1; }
            if (r0 + 8 >= c0)     { dst[size_t(r0 + 8) * GSIZE + c0]     = v2; dst[size_t(c0) * GSIZE + r0 + 8]     = v2; }
            if (r0 + 8 >= c0 + 1) { dst[size_t(r0 + 8) * GSIZE + c0 + 1] = v3; dst[size_t(c0 + 1) * GSIZE + r0 + 8] = v3; }
        }
    }
}

#if TPOW_SILICON_PERM
// Silicon-calibrated 4-bytes/thread (uint32_t, 2x thread parallelism: 256/512/1024T) 4-cycle quad builder.
// Uses measured 132-SM H100 NVL TMA+WGMMA intra-quad 10:9:10:7 Watt ratios: step 3 weights hot (2->3) vs
// TMA-silent cool (3->0) at 10:7 so all 3 hot beats (0->1, 1->2, 2->3) receive -2.9 sigma edges.
template<int GSIZE, int CLUST = 1>
__global__ void __launch_bounds__(GSIZE / 4) __cluster_dims__(CLUST, 1, 1)
quad_fast_4b_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    constexpr int kThreads = GSIZE / 4;
    constexpr int kWarps = kThreads / 32;
    constexpr int kShift = (GSIZE == 1024) ? 10 : ((GSIZE == 2048) ? 11 : 12);
    constexpr uint32_t kMask = uint32_t(GSIZE - 1);
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    uint8_t used = 0u;
    const uint32_t col_base = uint32_t(tid * 4);

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int q = 0; q < GSIZE / 4; ++q) {
        const uint32_t cand = (used != 0x0fu)
            ? (col_base + uint32_t(__ffs(int(~uint32_t(used))) - 1))
            : 0xffffffffu;
        const int a = int(block_min(cand, 0) & kMask);
        if ((a >> 2) == tid) {
            perm[g0 + 4 * q + 0] = uint16_t((g0 & 4095) + a);
            used |= uint8_t(1u << (a & 3));
        }

        const uint32_t va = reinterpret_cast<const uint32_t*>(dgrp + size_t(a) * size_t(GSIZE))[tid];
        uint32_t best = 0xffffffffu;
        if (used != 0x0fu) {
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                if (!(used & (1u << b))) {
                    const uint32_t d = (va >> (b * 8)) & 255u;
                    best = min(best, (d << kShift) | (col_base + uint32_t(b)));
                }
            }
        }
        const int b_idx = int(block_min(best, 1) & kMask);
        if ((b_idx >> 2) == tid) {
            perm[g0 + 4 * q + 1] = uint16_t((g0 & 4095) + b_idx);
            used |= uint8_t(1u << (b_idx & 3));
        }

        const uint32_t vb = reinterpret_cast<const uint32_t*>(dgrp + size_t(b_idx) * size_t(GSIZE))[tid];
        best = 0xffffffffu;
        if (used != 0x0fu) {
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                if (!(used & (1u << b))) {
                    const uint32_t d = (vb >> (b * 8)) & 255u;
                    best = min(best, (d << kShift) | (col_base + uint32_t(b)));
                }
            }
        }
        const int c_idx = int(block_min(best, 0) & kMask);
        if ((c_idx >> 2) == tid) {
            perm[g0 + 4 * q + 2] = uint16_t((g0 & 4095) + c_idx);
            used |= uint8_t(1u << (c_idx & 3));
        }

        const uint32_t vc = reinterpret_cast<const uint32_t*>(dgrp + size_t(c_idx) * size_t(GSIZE))[tid];
        best = 0xffffffffu;
        if (used != 0x0fu) {
            #pragma unroll
            for (int b = 0; b < 4; ++b) {
                if (!(used & (1u << b))) {
                    const uint32_t d = 10u * ((vc >> (b * 8)) & 255u) + 7u * ((va >> (b * 8)) & 255u);
                    best = min(best, (d << kShift) | (col_base + uint32_t(b)));
                }
            }
        }
        const int d_idx = int(block_min(best, 1) & kMask);
        if ((d_idx >> 2) == tid) {
            perm[g0 + 4 * q + 3] = uint16_t((g0 & 4095) + d_idx);
            used |= uint8_t(1u << (d_idx & 3));
        }
    }
    if constexpr (CLUST > 1) {
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}

// Silicon-calibrated 1-quad/thread (256/512/1024T) dihedral D4 quad chainer:
// Optimizes Hopper wgmma.m64n256k32's true directed q -> q+2 ROT1 transition (q, c) -> (q+2, (c+1)&3)
// (9.17 W/edge -> 30) + ID transition (q, c) -> (q+2, c) (2.14 W/edge -> 7) jointly with intra-quad
// TMA+WGMMA excess weights (32.37, 29.60, 31.56, 22.68 W -> +32, +23, +30, +0) and exact forward closure.
template<int GSIZE, int CLUST = 1>
__global__ void __launch_bounds__(GSIZE / 4) __cluster_dims__(CLUST, 1, 1)
d4_quad_chain_1q_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    constexpr int kQuads = GSIZE / 4;
    constexpr int kWarps = kQuads / 32;
    constexpr int kQBits = (GSIZE == 1024) ? 8 : ((GSIZE == 2048) ? 9 : 10);
    constexpr uint32_t kQMask = uint32_t(kQuads - 1);
    __shared__ uint16_t sq[kQuads][4];
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);

    const uint16_t a0 = uint16_t(perm[g0 + 4 * tid + 0] - base_row);
    const uint16_t a1 = uint16_t(perm[g0 + 4 * tid + 1] - base_row);
    const uint16_t a2 = uint16_t(perm[g0 + 4 * tid + 2] - base_row);
    const uint16_t a3 = uint16_t(perm[g0 + 4 * tid + 3] - base_row);
    sq[tid][0] = a0; sq[tid][1] = a1; sq[tid][2] = a2; sq[tid][3] = a3;
    __syncthreads();

    const uint32_t e0 = dgrp[size_t(a0) * size_t(GSIZE) + a1];
    const uint32_t e1 = dgrp[size_t(a1) * size_t(GSIZE) + a2];
    const uint32_t e2 = dgrp[size_t(a2) * size_t(GSIZE) + a3];
    const uint32_t e3 = dgrp[size_t(a3) * size_t(GSIZE) + a0];
    const uint32_t r0 = 35u * e0 + 31u * e1 + 34u * e2 + 24u * e3;
    const uint32_t r1 = 35u * e1 + 31u * e2 + 34u * e3 + 24u * e0;
    const uint32_t r2 = 35u * e2 + 31u * e3 + 34u * e0 + 24u * e1;
    const uint32_t r3 = 35u * e3 + 31u * e0 + 34u * e1 + 24u * e2;
    const uint32_t r4 = 35u * e3 + 31u * e2 + 34u * e1 + 24u * e0;
    const uint32_t r5 = 35u * e0 + 31u * e3 + 34u * e2 + 24u * e1;
    const uint32_t r6 = 35u * e1 + 31u * e0 + 34u * e3 + 24u * e2;
    const uint32_t r7 = 35u * e2 + 31u * e1 + 34u * e0 + 24u * e3;
    const uint32_t mv = min(min(min((r0 << 3) | 0u, (r1 << 3) | 1u), min((r2 << 3) | 2u, (r3 << 3) | 3u)),
                            min(min((r4 << 3) | 4u, (r5 << 3) | 5u), min((r6 << 3) | 6u, (r7 << 3) | 7u)));
    const uint32_t mn = mv >> 3, init_ori = mv & 7u;
    const uint32_t pi0 = r0 - mn, pi1 = r1 - mn, pi2 = r2 - mn, pi3 = r3 - mn;
    const uint32_t pi4 = r4 - mn, pi5 = r5 - mn, pi6 = r6 - mn, pi7 = r7 - mn;

    bool is_used = false;
    uint16_t prev_e0 = 0, prev_e1 = 0, prev_e2 = 0, prev_e3 = 0;
    uint16_t prev_o0 = 0, prev_o1 = 0, prev_o2 = 0, prev_o3 = 0;
    uint16_t first_e0 = 0, first_e1 = 0, first_e2 = 0, first_e3 = 0;
    uint16_t first_o0 = 0, first_o1 = 0, first_o2 = 0, first_o3 = 0;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int slot = 0; slot < kQuads; ++slot) {
        const int par = slot & 1, tpos = slot & 63;
        int wq, wori;
        if (tpos < 2) {
            const uint32_t cand = (!is_used) ? ((uint32_t(tid) << 3) | init_ori) : 0xffffffffu;
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        } else {
            const bool close = (tpos >= 62);
            uint32_t best = 0xffffffffu;
            if (!is_used) {
                const uint16_t pr0 = par ? prev_o0 : prev_e0, pr1 = par ? prev_o1 : prev_e1;
                const uint16_t pr2 = par ? prev_o2 : prev_e2, pr3 = par ? prev_o3 : prev_e3;
                const uint8_t* rp0 = dgrp + size_t(pr0) * size_t(GSIZE);
                const uint8_t* rp1 = dgrp + size_t(pr1) * size_t(GSIZE);
                const uint8_t* rp2 = dgrp + size_t(pr2) * size_t(GSIZE);
                const uint8_t* rp3 = dgrp + size_t(pr3) * size_t(GSIZE);
                const uint16_t fr0 = par ? first_o0 : first_e0, fr1 = par ? first_o1 : first_e1;
                const uint16_t fr2 = par ? first_o2 : first_e2, fr3 = par ? first_o3 : first_e3;
                const uint8_t* fp0 = close ? (dgrp + size_t(fr0) * size_t(GSIZE)) : nullptr;
                const uint8_t* fp1 = close ? (dgrp + size_t(fr1) * size_t(GSIZE)) : nullptr;
                const uint8_t* fp2 = close ? (dgrp + size_t(fr2) * size_t(GSIZE)) : nullptr;
                const uint8_t* fp3 = close ? (dgrp + size_t(fr3) * size_t(GSIZE)) : nullptr;

                auto sc_of = [&](uint16_t ak, uint32_t& s0, uint32_t& s1, uint32_t& s2, uint32_t& s3) {
                    const uint32_t dr0 = rp0[ak], dr1 = rp1[ak], dr2 = rp2[ak], dr3 = rp3[ak];
                    s0 = 30u * dr3 + 7u * dr0;
                    s1 = 30u * dr0 + 7u * dr1;
                    s2 = 30u * dr1 + 7u * dr2;
                    s3 = 30u * dr2 + 7u * dr3;
                    if (close) {
                        const uint32_t df0 = fp0[ak], df1 = fp1[ak], df2 = fp2[ak], df3 = fp3[ak];
                        s0 += 30u * df1 + 7u * df0;
                        s1 += 30u * df2 + 7u * df1;
                        s2 += 30u * df3 + 7u * df2;
                        s3 += 30u * df0 + 7u * df3;
                    }
                };
                uint32_t s00, s10, s20, s30, s01, s11, s21, s31, s02, s12, s22, s32, s03, s13, s23, s33;
                sc_of(a0, s00, s10, s20, s30);
                sc_of(a1, s01, s11, s21, s31);
                sc_of(a2, s02, s12, s22, s32);
                sc_of(a3, s03, s13, s23, s33);

                const uint32_t c0 = s00 + s11 + s22 + s33 + pi0;
                const uint32_t c1 = s01 + s12 + s23 + s30 + pi1;
                const uint32_t c2 = s02 + s13 + s20 + s31 + pi2;
                const uint32_t c3 = s03 + s10 + s21 + s32 + pi3;
                const uint32_t c4 = s00 + s13 + s22 + s31 + pi4;
                const uint32_t c5 = s01 + s10 + s23 + s32 + pi5;
                const uint32_t c6 = s02 + s11 + s20 + s33 + pi6;
                const uint32_t c7 = s03 + s12 + s21 + s30 + pi7;
                const uint32_t bv = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                        min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u)));
                best = ((bv >> 3) << (kQBits + 3)) | (uint32_t(tid) << 3) | (bv & 7u);
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        }

        const int d4_step = (wori & 4) ? -1 : 1, d4_start = wori & 3;
        const uint16_t q0 = sq[wq][d4_start];
        const uint16_t q1 = sq[wq][(d4_start + d4_step) & 3];
        const uint16_t q2 = sq[wq][(d4_start + 2 * d4_step) & 3];
        const uint16_t q3 = sq[wq][(d4_start + 3 * d4_step) & 3];
        if (tid == wq) {
            is_used = true;
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
        if (par) { prev_o0 = q0; prev_o1 = q1; prev_o2 = q2; prev_o3 = q3; }
        else     { prev_e0 = q0; prev_e1 = q1; prev_e2 = q2; prev_e3 = q3; }
        if (tpos < 2) {
            if (par) { first_o0 = q0; first_o1 = q1; first_o2 = q2; first_o3 = q3; }
            else     { first_e0 = q0; first_e1 = q1; first_e2 = q2; first_e3 = q3; }
        }
    }
    if constexpr (CLUST > 1) {
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}
#else
// High-parallelism 8-bytes/thread (uint2) 4-cycle quad builder:
// GSIZE=1024 -> 128 threads (4 warps, 256 quads x 8 bytes = 6,144 scans/thread -> ~250 us).
// GSIZE=2048 -> 256 threads (8 warps, 512 quads x 8 bytes = 12,288 scans/thread).
// GSIZE=4096 -> 512 threads (16 warps, 1024 quads x 8 bytes).
template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 8)
quad_fast_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    constexpr int kThreads = GSIZE / 8;
    constexpr int kWarps = kThreads / 32;
    constexpr int kShift = (GSIZE == 1024) ? 10 : ((GSIZE == 2048) ? 11 : 12);
    constexpr uint32_t kMask = uint32_t(GSIZE - 1);
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    uint8_t used = 0u;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int q = 0; q < GSIZE / 4; ++q) {
        // 0) Lowest unused seed a (zero global memory loads).
        const uint32_t cand = (used != 0xffu)
            ? uint32_t(tid * 8 + (__ffs(int(~uint32_t(used))) - 1))
            : 0xffffffffu;
        const int a = int(block_min(cand, 0) & kMask);
        if ((a >> 3) == tid) {
            perm[g0 + 4 * q + 0] = uint16_t((g0 & 4095) + a);
            used |= uint8_t(1u << (a & 7));
        }

        // 1) Pick unused b minimizing dist(a, b); keep row a in va for step 3.
        const uint2 va = reinterpret_cast<const uint2*>(dgrp + size_t(a) * size_t(GSIZE))[tid];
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
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int b_idx = int(block_min(best, 1) & kMask);
        if ((b_idx >> 3) == tid) {
            perm[g0 + 4 * q + 1] = uint16_t((g0 & 4095) + b_idx);
            used |= uint8_t(1u << (b_idx & 7));
        }

        // 2) Pick unused c minimizing dist(b, c).
        const uint2 vb = reinterpret_cast<const uint2*>(dgrp + size_t(b_idx) * size_t(GSIZE))[tid];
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
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int c_idx = int(block_min(best, 0) & kMask);
        if ((c_idx >> 3) == tid) {
            perm[g0 + 4 * q + 2] = uint16_t((g0 & 4095) + c_idx);
            used |= uint8_t(1u << (c_idx & 7));
        }

        // 3) Pick unused d minimizing dist(c, d) + dist(d, a) reusing va in registers.
        const uint2 vc = reinterpret_cast<const uint2*>(dgrp + size_t(c_idx) * size_t(GSIZE))[tid];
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
#if TPOW_D4_GUARD41
                        // 4:1 hot-pair weighting: prioritize hot (2-3) r^1 edge 4x over cool (3-0) edge.
                        const uint32_t d = 4u * ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
#elif TPOW_D4_ASYM
                        // Hopper 4-cycle asymmetry: edges (0-1, 2-3) are +16% hotter than (1-2, 3-0).
                        const uint32_t d = 7u * ((wwc >> (b * 8)) & 255u) + 6u * ((wwa >> (b * 8)) & 255u);
#else
                        const uint32_t d = ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
#endif
                        best = min(best, (d << kShift) | (col_base + uint32_t(bit)));
                    }
                }
            }
        }
        const int d_idx = int(block_min(best, 1) & kMask);
        if ((d_idx >> 3) == tid) {
            perm[g0 + 4 * q + 3] = uint16_t((g0 & 4095) + d_idx);
            used |= uint8_t(1u << (d_idx & 7));
        }
    }
}
#if TPOW_D4_CHAIN
// Dihedral D4 Stride-8 Quad Chaining with 256-row tile cycle closure:
// Preserves 100% of intra-quad 4-cycles from quad_fast_u8 while chaining quads along Hopper
// wgmma.m64n256k32's physical stride-8 (r -> r+8) B-operand transitions across all 8 dihedral
// orientations (4 rotations x 2 reversals) of each 4-cycle.
template<int GSIZE>
__global__ void __launch_bounds__(GSIZE / 8)
d4_quad_chain_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 1024 || GSIZE == 2048 || GSIZE == 4096);
    constexpr int kQuads = GSIZE / 4;
    constexpr int kThreads = GSIZE / 8;     // 128, 256, 512 -> 2 quads per thread
    constexpr int kWarps = kThreads / 32;
    constexpr int kQBits = (GSIZE == 1024) ? 8 : ((GSIZE == 2048) ? 9 : 10);
    constexpr uint32_t kQMask = uint32_t(kQuads - 1);
    __shared__ uint16_t sq[kQuads][4];
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int grp = int(blockIdx.x), g0 = grp * GSIZE;
    const uint16_t base_row = uint16_t(g0 & 4095);
    const uint8_t* dgrp = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);

    for (int i = tid; i < GSIZE; i += kThreads) {
        sq[i >> 2][i & 3] = uint16_t(perm[g0 + i] - base_row);
    }
    __syncthreads();

#if TPOW_D4_ASYM || TPOW_D4_GUARD41
    // Precompute per-quad hot-pair asymmetry penalties for each thread's 2 owned quads:
    // Orientations {0,2,5,7} place {(0,1),(2,3)} on hot hardware pairs; {1,3,4,6} place {(1,2),(3,0)}.
    uint32_t pe0 = 0u, po0 = 0u, pe1 = 0u, po1 = 0u;
    #pragma unroll
    for (int m = 0; m < 2; ++m) {
        const int qi = tid * 2 + m;
        const uint16_t a0 = sq[qi][0], a1 = sq[qi][1], a2 = sq[qi][2], a3 = sq[qi][3];
        const uint32_t s_even = uint32_t(dgrp[size_t(a0) * size_t(GSIZE) + a1])
                              + uint32_t(dgrp[size_t(a2) * size_t(GSIZE) + a3]);
        const uint32_t s_odd  = uint32_t(dgrp[size_t(a1) * size_t(GSIZE) + a2])
                              + uint32_t(dgrp[size_t(a3) * size_t(GSIZE) + a0]);
#if TPOW_D4_GUARD41
        const uint32_t pe_v = (s_even > s_odd) ? 4096u : 0u;
        const uint32_t po_v = (s_odd > s_even) ? 4096u : 0u;
#else
        const uint32_t pe_v = (s_even > s_odd) ? (s_even - s_odd) : 0u;
        const uint32_t po_v = (s_odd > s_even) ? (s_odd - s_even) : 0u;
#endif
        if (m == 0) { pe0 = pe_v; po0 = po_v; }
        else        { pe1 = pe_v; po1 = po_v; }
    }
#endif

    uint8_t used = 0u; // 2 bits for quads (tid*2 + 0) and (tid*2 + 1)
    uint16_t prev_e0 = 0, prev_e1 = 0, prev_e2 = 0, prev_e3 = 0;
    uint16_t prev_o0 = 0, prev_o1 = 0, prev_o2 = 0, prev_o3 = 0;
    uint16_t first_e0 = 0, first_e1 = 0, first_e2 = 0, first_e3 = 0;
    uint16_t first_o0 = 0, first_o1 = 0, first_o2 = 0, first_o3 = 0;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int slot = 0; slot < kQuads; ++slot) {
        const int par = slot & 1;
        const int tpos = slot & 63;
        int wq, wori = 0;
        if (tpos < 2) {
#if TPOW_D4_ASYM || TPOW_D4_GUARD41
            uint32_t cand = 0xffffffffu;
            if (used != 3u) {
                const int m = (used & 1u) ? 1 : 0;
                const uint32_t qi = uint32_t(tid * 2 + m);
                const uint32_t pem = m ? pe1 : pe0;
                cand = (qi << 1) | (pem > 0u ? 1u : 0u);
            }
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 1) & kQMask);
            wori = int(win & 1u);
#else
            const uint32_t cand = (used != 3u)
                ? uint32_t(tid * 2 + ((used & 1u) ? 1 : 0))
                : 0xffffffffu;
            wq = int(block_min(cand, par) & kQMask);
#endif
        } else {
            const bool close = (tpos >= 62);
            const uint16_t pr0 = par ? prev_o0 : prev_e0;
            const uint16_t pr1 = par ? prev_o1 : prev_e1;
            const uint16_t pr2 = par ? prev_o2 : prev_e2;
            const uint16_t pr3 = par ? prev_o3 : prev_e3;
            const uint16_t fr0 = par ? first_o0 : first_e0;
            const uint16_t fr1 = par ? first_o1 : first_e1;
            const uint16_t fr2 = par ? first_o2 : first_e2;
            const uint16_t fr3 = par ? first_o3 : first_e3;
            const uint8_t* r0 = dgrp + size_t(pr0) * size_t(GSIZE);
            const uint8_t* r1 = dgrp + size_t(pr1) * size_t(GSIZE);
            const uint8_t* r2 = dgrp + size_t(pr2) * size_t(GSIZE);
            const uint8_t* r3 = dgrp + size_t(pr3) * size_t(GSIZE);
            const uint8_t* f0 = close ? (dgrp + size_t(fr0) * size_t(GSIZE)) : nullptr;
            const uint8_t* f1 = close ? (dgrp + size_t(fr1) * size_t(GSIZE)) : nullptr;
            const uint8_t* f2 = close ? (dgrp + size_t(fr2) * size_t(GSIZE)) : nullptr;
            const uint8_t* f3 = close ? (dgrp + size_t(fr3) * size_t(GSIZE)) : nullptr;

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
#if TPOW_D4_GUARD41
                    // Strict hot-pair guard: NEVER pick a D4 orientation that degrades r^1 hot-pair cost.
                    // Any valid orientation has stride-8 cost <= 2040 < 4096; disallowed orientations get +4096.
                    const uint32_t p_e = (m == 0) ? pe0 : pe1;
                    const uint32_t p_o = (m == 0) ? po0 : po1;
                    const uint32_t c0 = (d00 + d11 + d22 + d33) + p_e;
                    const uint32_t c1 = (d01 + d12 + d23 + d30) + p_o;
                    const uint32_t c2 = (d02 + d13 + d20 + d31) + p_e;
                    const uint32_t c3 = (d03 + d10 + d21 + d32) + p_o;
                    const uint32_t c4 = (d00 + d13 + d22 + d31) + p_o;
                    const uint32_t c5 = (d01 + d10 + d23 + d32) + p_e;
                    const uint32_t c6 = (d02 + d11 + d20 + d33) + p_o;
                    const uint32_t c7 = (d03 + d12 + d21 + d30) + p_e;
#elif TPOW_D4_ASYM
                    // Silicon-calibrated relative weight: stride-8 = 6, intra hot-vs-cool diff = 1 (7 vs 6).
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
#else
                    const uint32_t c0 = d00 + d11 + d22 + d33;
                    const uint32_t c1 = d01 + d12 + d23 + d30;
                    const uint32_t c2 = d02 + d13 + d20 + d31;
                    const uint32_t c3 = d03 + d10 + d21 + d32;
                    const uint32_t c4 = d00 + d13 + d22 + d31;
                    const uint32_t c5 = d01 + d10 + d23 + d32;
                    const uint32_t c6 = d02 + d11 + d20 + d33;
                    const uint32_t c7 = d03 + d12 + d21 + d30;
#endif
                    uint32_t bval = (c0 << 3) | 0u;
                    bval = min(bval, (c1 << 3) | 1u);
                    bval = min(bval, (c2 << 3) | 2u);
                    bval = min(bval, (c3 << 3) | 3u);
                    bval = min(bval, (c4 << 3) | 4u);
                    bval = min(bval, (c5 << 3) | 5u);
                    bval = min(bval, (c6 << 3) | 6u);
                    bval = min(bval, (c7 << 3) | 7u);
                    const uint32_t cost = bval >> 3, ori = bval & 7u;
                    best = min(best, (cost << (kQBits + 3)) | (uint32_t(qi) << 3) | ori);
                }
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        }
        const int d4_step = (wori & 4) ? -1 : 1;
        const int d4_start = wori & 3;
        const uint16_t q0 = sq[wq][d4_start];
        const uint16_t q1 = sq[wq][(d4_start + d4_step) & 3];
        const uint16_t q2 = sq[wq][(d4_start + 2 * d4_step) & 3];
        const uint16_t q3 = sq[wq][(d4_start + 3 * d4_step) & 3];
        if ((wq >> 1) == tid) {
            used |= uint8_t(1u << (wq & 1));
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
        if (par) { prev_o0 = q0; prev_o1 = q1; prev_o2 = q2; prev_o3 = q3; }
        else     { prev_e0 = q0; prev_e1 = q1; prev_e2 = q2; prev_e3 = q3; }
        if (tpos < 2) {
            if (par) { first_o0 = q0; first_o1 = q1; first_o2 = q2; first_o3 = q3; }
            else     { first_e0 = q0; first_e1 = q1; first_e2 = q2; first_e3 = q3; }
        }
    }
    if constexpr (CLUST > 1) {
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}
#endif
#endif // TPOW_SILICON_PERM
#elif TPOW_QUAD_PERM
// Greedy 4-cycle quad builder over 1024-row groups: packs aligned 4-row cycles (a, b, c, d)
// minimizing dist(a,b) + dist(b,c) + dist(c,d) + dist(d,a) to match Hopper 4-row B-operand quads.
// Uses only 3 global uint4 loads per quad (row a stays in registers for d) -> faster than chain1024_u8.
__global__ void __launch_bounds__(64)
quad1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    __shared__ uint32_t s_best[2][2];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int grp = blockIdx.x, g0 = grp * 1024;
    const uint8_t* dgrp = dist_u8 + size_t(grp) * 1024u * 1024u;
    uint16_t used = 0;
    for (int q = 0; q < 256; ++q) {
        // 0) Pick lowest unused seed a (zero global memory loads).
        uint32_t cand = (used != 0xffffu) ? uint32_t(tid * 16 + (__ffs(int(~uint32_t(used))) - 1)) : 0xffffffffu;
        cand = __reduce_min_sync(0xffffffffu, cand);
        if (lane == 0) s_best[0][warp] = cand;
        __syncthreads();
        const int a = int(min(s_best[0][0], s_best[0][1]) & 1023u);
        if ((a >> 4) == tid) {
            perm[g0 + 4 * q + 0] = uint16_t((g0 & 4095) + a);
            used |= uint16_t(1u << (a & 15));
        }

        // 1) Pick unused b minimizing dist(a, b); keep row a in va for step 3.
        const uint4 va = reinterpret_cast<const uint4*>(dgrp + size_t(a) * 1024u)[tid];
        const uint32_t wa[4] = {va.x, va.y, va.z, va.w};
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = wa[w];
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
        if (lane == 0) s_best[1][warp] = best;
        __syncthreads();
        const int b_idx = int(min(s_best[1][0], s_best[1][1]) & 1023u);
        if ((b_idx >> 4) == tid) {
            perm[g0 + 4 * q + 1] = uint16_t((g0 & 4095) + b_idx);
            used |= uint16_t(1u << (b_idx & 15));
        }

        // 2) Pick unused c minimizing dist(b, c).
        const uint4 vb = reinterpret_cast<const uint4*>(dgrp + size_t(b_idx) * 1024u)[tid];
        const uint32_t wb[4] = {vb.x, vb.y, vb.z, vb.w};
        best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t ww = wb[w];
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
        if (lane == 0) s_best[0][warp] = best;
        __syncthreads();
        const int c_idx = int(min(s_best[0][0], s_best[0][1]) & 1023u);
        if ((c_idx >> 4) == tid) {
            perm[g0 + 4 * q + 2] = uint16_t((g0 & 4095) + c_idx);
            used |= uint16_t(1u << (c_idx & 15));
        }

        // 3) Pick unused d minimizing dist(c, d) + dist(d, a) (reusing wa in registers).
        const uint4 vc = reinterpret_cast<const uint4*>(dgrp + size_t(c_idx) * 1024u)[tid];
        const uint32_t wc[4] = {vc.x, vc.y, vc.z, vc.w};
        best = 0xffffffffu;
        if (used != 0xffffu) {
            #pragma unroll
            for (int w = 0; w < 4; ++w) {
                uint32_t wwc = wc[w];
                uint32_t wwa = wa[w];
                #pragma unroll
                for (int b = 0; b < 4; ++b) {
                    int bit = w * 4 + b;
                    if (!(used & (1u << bit))) {
                        uint32_t d = ((wwc >> (b * 8)) & 255u) + ((wwa >> (b * 8)) & 255u);
                        best = min(best, (d << 10) | uint32_t(tid * 16 + bit));
                    }
                }
            }
        }
        best = __reduce_min_sync(0xffffffffu, best);
        if (lane == 0) s_best[1][warp] = best;
        __syncthreads();
        const int d_idx = int(min(s_best[1][0], s_best[1][1]) & 1023u);
        if ((d_idx >> 4) == tid) {
            perm[g0 + 4 * q + 3] = uint16_t((g0 & 4095) + d_idx);
            used |= uint16_t(1u << (d_idx & 15));
        }
    }
}
#else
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
        uint4 v = reinterpret_cast<const uint4*>(dgrp + size_t(cur) * 1024u)[tid];
        uint32_t words[4] = {v.x, v.y, v.z, v.w};
        uint32_t best = 0xffffffffu;
        if (used != 0xffffu) {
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
#endif

#if TPOW_W0_PERM && TPOW_MM_OVERLAP && TPOW_BMMA_AND && TPOW_PARC4
#define TPOW_W0_PERM_ACTIVE 1
#else
#define TPOW_W0_PERM_ACTIVE 0
#endif
#if TPOW_EMBED_V4 && TPOW_EMB_U8S8
static_assert(TPOW_W0_PERM_ACTIVE == 1, "TPOW_EMB_U8S8 requires TPOW_W0_PERM_ACTIVE == 1 (bias fold in w0_apply_perm_kernel)");
#endif

#if TPOW_W0_PERM_ACTIVE
// Binary Tensor Core (BMMA.XOR.POPC) 128x128 exact Hamming distance matrix for W0 (512 bits/row = 2 k256 steps).
// 20 KiB static SMEM, REG:112 STACK:0, ~63 us for G=4096 (528 CTAs) vs ~770 us scalar POPC.
template<int GSIZE>
__global__ void __launch_bounds__(256)
w0_dist_bmma_kernel(const int8_t* __restrict__ w0, uint8_t* __restrict__ dist_u8) {
    static_assert(GSIZE == 2048 || GSIZE == 4096);
    union W0Smem {
        struct {
            uint32_t sA[128][20];
            uint32_t sB[128][20];
        } ab;
        uint8_t sD[128][132];
    };
    __shared__ __align__(16) W0Smem sm;
    auto& sA = sm.ab.sA;
    auto& sB = sm.ab.sB;

    const int bid = int(blockIdx.x);
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
    float rsq;
    asm("rsqrt.approx.f32 %0, %1;" : "=f"(rsq) : "f"(float(8 * bid + 1)));
    int by = int((float(8 * bid + 1) * rsq - 1.0f) * 0.5f);
#else
    int by = int((sqrtf(float(8 * bid + 1)) - 1.0f) * 0.5f);
#endif
    while ((by + 1) * (by + 2) / 2 <= bid) ++by;
    while (by * (by + 1) / 2 > bid) --by;
    const int bx = bid - by * (by + 1) / 2;

    const int grp = int(blockIdx.y);
    const int g0 = grp * GSIZE;
    const int row0 = by * 128, col0 = bx * 128;
    const bool is_diag = (by == bx);

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(w0);

    #pragma unroll
    for (int i = 0; i < 2; ++i) {
        const int idx = tid + i * 256;
        const int r = idx >> 2, c = idx & 3;
        reinterpret_cast<uint4*>(&sA[r][c * 4])[0] = wp[size_t(g0 + row0 + r) * 4u + size_t(c)];
        if (!is_diag) {
            reinterpret_cast<uint4*>(&sB[r][c * 4])[0] = wp[size_t(g0 + col0 + r) * 4u + size_t(c)];
        }
    }
    __syncthreads();

    uint32_t (*pB)[20] = is_diag ? sA : sB;
    int acc[2][8][4] = {};
    #pragma unroll
    for (int k = 0; k < 2; ++k) {
        const int kw = k * 8 + t;
        uint32_t b0[8], b1[8];
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int br = wx * 64 + nj * 8 + g;
            b0[nj] = pB[br][kw];
            b1[nj] = pB[br][kw + 4];
        }
        #pragma unroll
        for (int mi = 0; mi < 2; ++mi) {
            const int ar = wy * 32 + mi * 16 + g;
            const uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw];
            const uint32_t a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
            #pragma unroll
            for (int nj = 0; nj < 8; ++nj) {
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
    auto q8 = [](int d) -> uint8_t {
        return uint8_t(d <= 128 ? 0 : (d >= 383 ? 255 : (d - 128)));
    };
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        const int lr = wy * 32 + mi * 16 + g;
        #pragma unroll
        for (int nj = 0; nj < 8; ++nj) {
            const int lc = wx * 64 + nj * 8 + t * 2;
            sm.sD[lr][lc]         = q8(acc[mi][nj][0]);
            sm.sD[lr][lc + 1]     = q8(acc[mi][nj][1]);
            sm.sD[lr + 8][lc]     = q8(acc[mi][nj][2]);
            sm.sD[lr + 8][lc + 1] = q8(acc[mi][nj][3]);
        }
    }
    __syncthreads();

    uint8_t* dst = dist_u8 + size_t(grp) * size_t(GSIZE) * size_t(GSIZE);
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        const int idx = tid + i * 256;
        const int r = idx >> 3, c4 = idx & 7;
        const uint32_t* sp = reinterpret_cast<const uint32_t*>(&sm.sD[r][c4 * 16]);
        reinterpret_cast<uint4*>(dst + size_t(row0 + r) * size_t(GSIZE))[(col0 >> 4) + c4] =
            make_uint4(sp[0], sp[1], sp[2], sp[3]);
    }
    if (!is_diag) {
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            const int idx = tid + i * 256;
            const int r_out = idx >> 3, c4 = idx & 7;
            const int sr = c4 * 16;
            uint32_t w0 = uint32_t(sm.sD[sr + 0][r_out])  | (uint32_t(sm.sD[sr + 1][r_out]) << 8)  |
                          (uint32_t(sm.sD[sr + 2][r_out]) << 16) | (uint32_t(sm.sD[sr + 3][r_out]) << 24);
            uint32_t w1 = uint32_t(sm.sD[sr + 4][r_out])  | (uint32_t(sm.sD[sr + 5][r_out]) << 8)  |
                          (uint32_t(sm.sD[sr + 6][r_out]) << 16) | (uint32_t(sm.sD[sr + 7][r_out]) << 24);
            uint32_t w2 = uint32_t(sm.sD[sr + 8][r_out])  | (uint32_t(sm.sD[sr + 9][r_out]) << 8)  |
                          (uint32_t(sm.sD[sr + 10][r_out]) << 16) | (uint32_t(sm.sD[sr + 11][r_out]) << 24);
            uint32_t w3 = uint32_t(sm.sD[sr + 12][r_out]) | (uint32_t(sm.sD[sr + 13][r_out]) << 8) |
                          (uint32_t(sm.sD[sr + 14][r_out]) << 16) | (uint32_t(sm.sD[sr + 15][r_out]) << 24);
            reinterpret_cast<uint4*>(dst + size_t(col0 + r_out) * size_t(GSIZE))[(row0 >> 4) + c4] =
                make_uint4(w0, w1, w2, w3);
        }
    }
}

#if TPOW_W0_D4_SUBG > 0
// Single-launch silicon-calibrated D4 chainer over SUB_G-row partitions of global GSIZE-matched W0 quads.
template<int GSIZE, int SUB_G>
__global__ void __launch_bounds__(SUB_G / 4)
d4_quad_chain_w0_sub(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm) {
    static_assert(GSIZE == 2048 || GSIZE == 4096);
    static_assert(SUB_G == 512 || SUB_G == 1024);
    constexpr int kQuads = SUB_G / 4;
    constexpr int kWarps = kQuads / 32;
    constexpr int kQMask = kQuads - 1;
    __shared__ uint16_t sq[kQuads][4];
    __shared__ uint32_t s_best[2][kWarps];

    const int tid = int(threadIdx.x), warp = tid >> 5, lane = tid & 31;
    const int sub = int(blockIdx.x);
    const int g0 = sub * SUB_G;
    const int parent_grp = g0 / GSIZE;
    const uint16_t base_row = uint16_t(parent_grp * GSIZE);
    const uint8_t* dgrp = dist_u8 + size_t(parent_grp) * size_t(GSIZE) * size_t(GSIZE);

    const uint16_t a0 = uint16_t(perm[g0 + 4 * tid + 0] - base_row);
    const uint16_t a1 = uint16_t(perm[g0 + 4 * tid + 1] - base_row);
    const uint16_t a2 = uint16_t(perm[g0 + 4 * tid + 2] - base_row);
    const uint16_t a3 = uint16_t(perm[g0 + 4 * tid + 3] - base_row);
    sq[tid][0] = a0; sq[tid][1] = a1; sq[tid][2] = a2; sq[tid][3] = a3;
    __syncthreads();

    const uint32_t e0 = dgrp[size_t(a0) * size_t(GSIZE) + a1];
    const uint32_t e1 = dgrp[size_t(a1) * size_t(GSIZE) + a2];
    const uint32_t e2 = dgrp[size_t(a2) * size_t(GSIZE) + a3];
    const uint32_t e3 = dgrp[size_t(a3) * size_t(GSIZE) + a0];
    const uint32_t r0 = 35u * e0 + 31u * e1 + 34u * e2 + 24u * e3;
    const uint32_t r1 = 35u * e1 + 31u * e2 + 34u * e3 + 24u * e0;
    const uint32_t r2 = 35u * e2 + 31u * e3 + 34u * e0 + 24u * e1;
    const uint32_t r3 = 35u * e3 + 31u * e0 + 34u * e1 + 24u * e2;
    const uint32_t r4 = 35u * e3 + 31u * e2 + 34u * e1 + 24u * e0;
    const uint32_t r5 = 35u * e0 + 31u * e3 + 34u * e2 + 24u * e1;
    const uint32_t r6 = 35u * e1 + 31u * e0 + 34u * e3 + 24u * e2;
    const uint32_t r7 = 35u * e2 + 31u * e1 + 34u * e0 + 24u * e3;
    const uint32_t mv = min(min(min((r0 << 3) | 0u, (r1 << 3) | 1u), min((r2 << 3) | 2u, (r3 << 3) | 3u)),
                            min(min((r4 << 3) | 4u, (r5 << 3) | 5u), min((r6 << 3) | 6u, (r7 << 3) | 7u)));
    const uint32_t mn = mv >> 3, init_ori = mv & 7u;
    const uint32_t pi0 = r0 - mn, pi1 = r1 - mn, pi2 = r2 - mn, pi3 = r3 - mn;
    const uint32_t pi4 = r4 - mn, pi5 = r5 - mn, pi6 = r6 - mn, pi7 = r7 - mn;

    bool is_used = false;
    uint16_t prev_e0 = 0, prev_e1 = 0, prev_e2 = 0, prev_e3 = 0;
    uint16_t prev_o0 = 0, prev_o1 = 0, prev_o2 = 0, prev_o3 = 0;
    uint16_t first_e0 = 0, first_e1 = 0, first_e2 = 0, first_e3 = 0;
    uint16_t first_o0 = 0, first_o1 = 0, first_o2 = 0, first_o3 = 0;

    auto block_min = [&](uint32_t v, int slot) -> uint32_t {
        v = __reduce_min_sync(0xffffffffu, v);
        if (lane == 0) s_best[slot][warp] = v;
        __syncthreads();
        const uint32_t wv = (lane < kWarps) ? s_best[slot][lane] : 0xffffffffu;
        return __reduce_min_sync(0xffffffffu, wv);
    };

    for (int slot = 0; slot < kQuads; ++slot) {
        const int par = slot & 1, tpos = slot & 63;
        int wq, wori;
        if (tpos < 2) {
            const uint32_t cand = (!is_used) ? ((uint32_t(tid) << 3) | init_ori) : 0xffffffffu;
            const uint32_t win = block_min(cand, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        } else {
            const bool close = (tpos >= 62);
            uint32_t best = 0xffffffffu;
            if (!is_used) {
                const uint16_t pr0 = par ? prev_o0 : prev_e0, pr1 = par ? prev_o1 : prev_e1;
                const uint16_t pr2 = par ? prev_o2 : prev_e2, pr3 = par ? prev_o3 : prev_e3;
                const uint8_t* rp0 = dgrp + size_t(pr0) * size_t(GSIZE);
                const uint8_t* rp1 = dgrp + size_t(pr1) * size_t(GSIZE);
                const uint8_t* rp2 = dgrp + size_t(pr2) * size_t(GSIZE);
                const uint8_t* rp3 = dgrp + size_t(pr3) * size_t(GSIZE);
                const uint16_t fr0 = par ? first_o0 : first_e0, fr1 = par ? first_o1 : first_e1;
                const uint16_t fr2 = par ? first_o2 : first_e2, fr3 = par ? first_o3 : first_e3;
                const uint8_t* fp0 = close ? (dgrp + size_t(fr0) * size_t(GSIZE)) : nullptr;
                const uint8_t* fp1 = close ? (dgrp + size_t(fr1) * size_t(GSIZE)) : nullptr;
                const uint8_t* fp2 = close ? (dgrp + size_t(fr2) * size_t(GSIZE)) : nullptr;
                const uint8_t* fp3 = close ? (dgrp + size_t(fr3) * size_t(GSIZE)) : nullptr;
                auto sc_of = [&](uint16_t ak, uint32_t& s0, uint32_t& s1, uint32_t& s2, uint32_t& s3) {
                    const uint32_t dr0 = rp0[ak], dr1 = rp1[ak], dr2 = rp2[ak], dr3 = rp3[ak];
                    s0 = 11u * dr3 + 3u * dr0; s1 = 11u * dr0 + 3u * dr1;
                    s2 = 11u * dr1 + 3u * dr2; s3 = 11u * dr2 + 3u * dr3;
                    if (close) {
                        const uint32_t df0 = fp0[ak], df1 = fp1[ak], df2 = fp2[ak], df3 = fp3[ak];
                        s0 += 11u * df1 + 3u * df0; s1 += 11u * df2 + 3u * df1;
                        s2 += 11u * df3 + 3u * df2; s3 += 11u * df0 + 3u * df3;
                    }
                };
                uint32_t s00, s10, s20, s30, s01, s11, s21, s31, s02, s12, s22, s32, s03, s13, s23, s33;
                sc_of(a0, s00, s10, s20, s30); sc_of(a1, s01, s11, s21, s31);
                sc_of(a2, s02, s12, s22, s32); sc_of(a3, s03, s13, s23, s33);
                const uint32_t c0 = s00 + s11 + s22 + s33 + pi0, c1 = s01 + s12 + s23 + s30 + pi1;
                const uint32_t c2 = s02 + s13 + s20 + s31 + pi2, c3 = s03 + s10 + s21 + s32 + pi3;
                const uint32_t c4 = s00 + s13 + s22 + s31 + pi4, c5 = s01 + s10 + s23 + s32 + pi5;
                const uint32_t c6 = s02 + s11 + s20 + s33 + pi6, c7 = s03 + s12 + s21 + s30 + pi7;
                uint32_t bval = min(min(min((c0 << 3) | 0u, (c1 << 3) | 1u), min((c2 << 3) | 2u, (c3 << 3) | 3u)),
                                    min(min((c4 << 3) | 4u, (c5 << 3) | 5u), min((c6 << 3) | 6u, (c7 << 3) | 7u)));
                best = ((bval >> 3) << 11) | (uint32_t(tid) << 3) | (bval & 7u);
            }
            const uint32_t win = block_min(best, par);
            wq = int((win >> 3) & kQMask);
            wori = int(win & 7u);
        }
        const int d4_step = (wori & 4) ? -1 : 1, d4_start = wori & 3;
        const uint16_t q0 = sq[wq][d4_start];
        const uint16_t q1 = sq[wq][(d4_start + d4_step) & 3];
        const uint16_t q2 = sq[wq][(d4_start + 2 * d4_step) & 3];
        const uint16_t q3 = sq[wq][(d4_start + 3 * d4_step) & 3];
        if (wq == tid) {
            is_used = true;
            perm[g0 + 4 * slot + 0] = uint16_t(base_row + q0);
            perm[g0 + 4 * slot + 1] = uint16_t(base_row + q1);
            perm[g0 + 4 * slot + 2] = uint16_t(base_row + q2);
            perm[g0 + 4 * slot + 3] = uint16_t(base_row + q3);
        }
        if (par) { prev_o0 = q0; prev_o1 = q1; prev_o2 = q2; prev_o3 = q3; }
        else     { prev_e0 = q0; prev_e1 = q1; prev_e2 = q2; prev_e3 = q3; }
        if (tpos < 2) {
            if (par) { first_o0 = q0; first_o1 = q1; first_o2 = q2; first_o3 = q3; }
            else     { first_e0 = q0; first_e1 = q1; first_e2 = q2; first_e3 = q3; }
        }
    }
}
#endif

// ~3 us: apply P0 out-of-place from canonical raw_w0/raw_b0 into S.layers[0].w / S.layers[0].b.
__global__ void __launch_bounds__(256)
w0_apply_perm_kernel(const int8_t* __restrict__ raw_w0, const uint32_t* __restrict__ raw_b0,
                     const uint16_t* __restrict__ perm_w0,
                     int8_t* __restrict__ dst_w0, uint32_t* __restrict__ dst_b0) {
    const int r = int(blockIdx.x) * 256 + int(threadIdx.x);
    const int src = int(perm_w0[r]);
    const uint4* s = reinterpret_cast<const uint4*>(raw_w0 + size_t(src) * 64u);
    uint4* d = reinterpret_cast<uint4*>(dst_w0 + size_t(r) * 64u);
    const uint4 v0 = s[0], v1 = s[1], v2 = s[2], v3 = s[3];
    d[0] = v0; d[1] = v1; d[2] = v2; d[3] = v3;
#if TPOW_EMBED_V4 && TPOW_EMB_U8S8
    int rsum = 0;
    rsum = __dp4a(int(v0.x), 0x01010101, rsum); rsum = __dp4a(int(v0.y), 0x01010101, rsum);
    rsum = __dp4a(int(v0.z), 0x01010101, rsum); rsum = __dp4a(int(v0.w), 0x01010101, rsum);
    rsum = __dp4a(int(v1.x), 0x01010101, rsum); rsum = __dp4a(int(v1.y), 0x01010101, rsum);
    rsum = __dp4a(int(v1.z), 0x01010101, rsum); rsum = __dp4a(int(v1.w), 0x01010101, rsum);
    rsum = __dp4a(int(v2.x), 0x01010101, rsum); rsum = __dp4a(int(v2.y), 0x01010101, rsum);
    rsum = __dp4a(int(v2.z), 0x01010101, rsum); rsum = __dp4a(int(v2.w), 0x01010101, rsum);
    rsum = __dp4a(int(v3.x), 0x01010101, rsum); rsum = __dp4a(int(v3.y), 0x01010101, rsum);
    rsum = __dp4a(int(v3.z), 0x01010101, rsum); rsum = __dp4a(int(v3.w), 0x01010101, rsum);
    dst_b0[r] = raw_b0[src] - uint32_t(rsum * 128) * tpow::Q_MUL;
#else
    dst_b0[r] = raw_b0[src];
#endif
}
#endif

// Batched 4-layer coalesced SMEM-staged repack of canonical W_l[4096][4096] into preswizzled SW128 32-panel 64-col-permuted W_l.
__global__ void __launch_bounds__(256)
repack_hidden_sw128_4_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                             const uint16_t* __restrict__ perm_all, const uint16_t* __restrict__ perm_w0,
                             int8_t* __restrict__ w1, int8_t* __restrict__ w2,
                             int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                             uint32_t* __restrict__ b1, uint32_t* __restrict__ b2,
                             uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    __shared__ __align__(16) uint8_t s_row[4096];
#if TPOW_REVERSE_REPACK
    // Grid heights 3 and 1 select W4..W2 and W1. Height 4 keeps the unsplit fallback.
    const int layer = (gridDim.y == 1u) ? 0 : (3 - int(blockIdx.y));
#else
    const int layer = int(blockIdx.y) + int(gridDim.y == 3u);
#endif
    const int t = blockIdx.x;
    const int tid = threadIdx.x;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer) * 4096u;
    const uint16_t* P_in  = (layer == 0) ? perm_w0 : (perm_all + size_t(layer - 1) * 4096u);
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));

    const int src_row = P_out[t];
    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
    {
        uint4 rv;
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(rv.x), "=r"(rv.y), "=r"(rv.z), "=r"(rv.w)
                     : "l"(reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u) + tid), "l"(ef_pol));
        reinterpret_cast<uint4*>(s_row)[tid] = rv;
    }
    if (tid == 0) dst_b[TPOW_RF_BANK_SWAP ? (t ^ 1) : t] = raw_b[src_row];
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
        const uint32_t* P_in2 = reinterpret_cast<const uint32_t*>(P_in);
        const int base_k2 = base_k >> 1;
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const uint32_t p01 = P_in2[base_k2 | ((w * 2) << 2)];
            const uint32_t p23 = P_in2[base_k2 | ((w * 2 + 1) << 2)];
            const uint32_t b0 = s_row[p01 & 0x0fffu];
            const uint32_t b1 = s_row[p01 >> 16];
            const uint32_t b2 = s_row[p23 & 0x0fffu];
            const uint32_t b3 = s_row[p23 >> 16];
            out_words[w] = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
        }
    }
    uint4* dst4 = reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t, panel * 128 + vec * 16));
    if (layer >= 2) {
        // W4/W3 are cold until L3||L4; evict_first keeps W1+W2 (32 MiB) hot in L2 entering Bundle 0.
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(dst4), "r"(out_words[0]), "r"(out_words[1]), "r"(out_words[2]), "r"(out_words[3]),
                        "l"(ef_pol) : "memory");
    } else {
        *dst4 = make_uint4(out_words[0], out_words[1], out_words[2], out_words[3]);
    }
}

// Swizzled W5 slices for the RS-WGMMA head, un-permuting L4's output channels via P4 so L5 remains canonical.
__global__ void __launch_bounds__(256)
pack_w5s_perm_kernel(const int8_t* __restrict__ w5, const uint16_t* __restrict__ P4,
                     uint8_t* __restrict__ w5s) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;   // 16 * 8192 bytes
    int tile = idx >> 13, q = (idx >> 12) & 1, phys = idx & 4095;
    int n = phys >> 7, o = ((((phys >> 4) & 7) ^ (n & 7)) << 4) | (phys & 15);
    int kc = 4 * q + (o >> 5), vk = o & 31, m = vk & 15, b = m & 3;
    int lc = (vk & 16) + 8 * (b >> 1) + 2 * (m >> 2) + (b & 1);
    int k_phys = tile * 256 + kc * 32 + lc;
    w5s[idx] = reinterpret_cast<const uint8_t*>(w5)[size_t(n) * 4096u + P4[k_phys]];
}

// Head requant (bias5 * Q_MUL pre-folded) + SHA-256 digest over the reduced L5 partials.
// Four producers per digest for the coalesced partial reads. Only the
// first kDigestUnits threads continue into the serial SHA compression chain.
// With TPOW_DIG_IN_GRAPH=1, the kernel is captured directly inside bundle_graph on S.stream
// via DigestInput (H2D staged alongside EmbedInput), and the 384 idle threads per CTA zero
// S.part[0] in parallel with SHA-256 after __syncthreads() (eliminating S.aux contention and
// all cudaMemsetAsync calls in tpow_run).
using DigestInput = tpow_embed_v4::DigestInput;
constexpr int kDigestThreads = (TPOW_DIG_IN_GRAPH && TPOW_HEAD_REDG) ? 256 : ((TPOW_AUX_OVERLAP || TPOW_DIG_IN_GRAPH) ? 512 : 64);
constexpr int kDigestUnits = (TPOW_AUX_OVERLAP || TPOW_DIG_IN_GRAPH) ? 128 : 64;
// Digest vectorization adapted from 4d577876-d770-4578-81dd-95222ae6c7e1.
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
#if TPOW_DIG_IN_GRAPH
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
// Evict-first clear of the 4-strip head-partials ring + supplemental slots (50f7e057).
__global__ void __launch_bounds__(256)
zero_part_ef_kernel(uint4* __restrict__ part, unsigned ring_vecs, unsigned sup_off_vecs, unsigned sup_vecs) {
    const unsigned idx = blockIdx.x * 256u + threadIdx.x;
    const unsigned total = ring_vecs + sup_vecs;
    if (idx >= total) return;
    uint4* dst = (idx < ring_vecs) ? (part + idx) : (part + size_t(sup_off_vecs) + size_t(idx - ring_vecs));
    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                 :: "l"(dst), "r"(0u), "l"(ef_pol) : "memory");
}
#endif

__global__ void __launch_bounds__(kDigestThreads)
head_digest_graph_kernel(const DigestInput* __restrict__ din,
                         uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                         uint8_t* __restrict__ out
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
                         , const uint32_t* __restrict__ head8 = nullptr
#endif
) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t units = din->valid_b;
    const uint32_t padded_units = din->padded_b;
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    const uint32_t packed_u = din->packed_u;
    const uint32_t regular_u = din->regular_u;
#endif
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    const uint32_t cnt = (u0 < units) ? (units - u0 < kDigestUnits ? units - u0 : kDigestUnits) : 0u;
    const uint32_t zcnt = (u0 < padded_units) ? (padded_units - u0 < kDigestUnits ? padded_units - u0 : kDigestUnits) : 0u;
    uint4* src = reinterpret_cast<uint4*>(part) + size_t(u0) * 128u;
#if !TPOW_DIG_CS
    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
#endif
#if TPOW_HEAD_REDG
    static_assert(kDigestThreads == 256);
    const uint32_t f = uint32_t(tid) & 127u;
    const uint32_t half = uint32_t(tid) >> 7;
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    if (head8 != nullptr && u0 + cnt <= packed_u) {
        const uint32_t* hsrc = head8 + size_t(u0) * 128u + f;
        uint32_t u = half;
        for (; u + 14u < cnt; u += 16u) {
            uint32_t vals[8];
            #pragma unroll
            for (uint32_t k = 0; k < 8u; ++k) {
                asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                             : "=r"(vals[k]) : "l"(hsrc + size_t(u + k * 2u) * 128u), "l"(ef_pol) : "memory");
            }
            #pragma unroll
            for (uint32_t k = 0; k < 8u; ++k) sy[u + k * 2u][f] = vals[k];
        }
        for (; u < cnt; u += 2u) {
            uint32_t val;
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                         : "=r"(val) : "l"(hsrc + size_t(u) * 128u), "l"(ef_pol) : "memory");
            sy[u][f] = val;
        }
    } else {
        const uint32_t g = (f & 7u) | ((f & 24u) << 2) | ((f & 96u) >> 2);
        const uint32_t c0 = head_pair_col(g);
        const uint32_t b0 = sb[c0], b1 = sb[c0 + 1], b2 = sb[c0 + 2], b3 = sb[c0 + 3];
        if (packed_u == 0u && regular_u == 0u) {
            uint32_t u = half;
            for (; u + 14u < cnt; u += 16u) {
                uint4 rb[8];
                #pragma unroll
                for (uint32_t k = 0; k < 8u; ++k) {
                    uint4* p = src + (u + k * 2u) * 128u + g;
                    asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                                 : "=r"(rb[k].x), "=r"(rb[k].y), "=r"(rb[k].z), "=r"(rb[k].w) : "l"(p), "l"(ef_pol) : "memory");
                }
                #pragma unroll
                for (uint32_t k = 0; k < 8u; ++k) {
                    const uint4 v = rb[k];
                    const uint32_t q = pack_top(v.x * tpow::Q_MUL + b0, v.y * tpow::Q_MUL + b1,
                                                v.z * tpow::Q_MUL + b2, v.w * tpow::Q_MUL + b3);
                    sy[u + k * 2u][head_pair_word(g)] = q;
                }
            }
            for (; u < cnt; u += 2u) {
                uint4* p = src + u * 128u + g;
                uint4 v;
                asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                             : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p), "l"(ef_pol) : "memory");
                const uint32_t q = pack_top(v.x * tpow::Q_MUL + b0, v.y * tpow::Q_MUL + b1,
                                            v.z * tpow::Q_MUL + b2, v.w * tpow::Q_MUL + b3);
                sy[u][head_pair_word(g)] = q;
            }
        } else {
            uint4* part4 = reinterpret_cast<uint4*>(part);
            for (uint32_t u = half; u < cnt; u += 2u) {
                const uint32_t gu = u0 + u;
                if (head8 != nullptr && gu < packed_u) {
                    uint32_t val;
                    asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                                 : "=r"(val) : "l"(head8 + size_t(gu) * 128u + f), "l"(ef_pol) : "memory");
                    sy[u][f] = val;
                } else {
                    const uint32_t pu = (gu < regular_u) ? (gu % 192u) : gu;
                    uint4* p = part4 + size_t(pu) * 128u + g;
                    uint4 v;
                    asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                                 : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p), "l"(ef_pol) : "memory");
                    const uint32_t q = pack_top(v.x * tpow::Q_MUL + b0, v.y * tpow::Q_MUL + b1,
                                                v.z * tpow::Q_MUL + b2, v.w * tpow::Q_MUL + b3);
                    sy[u][head_pair_word(g)] = q;
                }
            }
        }
    }
#else
    const uint32_t g = (f & 7u) | ((f & 24u) << 2) | ((f & 96u) >> 2);
    const uint32_t c0 = head_pair_col(g);
    const uint32_t b0 = sb[c0], b1 = sb[c0 + 1], b2 = sb[c0 + 2], b3 = sb[c0 + 3];
    uint32_t u = half;
    for (; u + 14u < cnt; u += 16u) {
        uint4 rb[8];
        #pragma unroll
        for (uint32_t k = 0; k < 8u; ++k) {
            uint4* p = reinterpret_cast<uint4*>(tpow_part_home::unit_ptr(part, u0 + u + k * 2u)) + g;
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                         : "=r"(rb[k].x), "=r"(rb[k].y), "=r"(rb[k].z), "=r"(rb[k].w) : "l"(p), "l"(ef_pol) : "memory");
        }
        #pragma unroll
        for (uint32_t k = 0; k < 8u; ++k) {
            const uint4 v = rb[k];
            const uint32_t q = pack_top(v.x * tpow::Q_MUL + b0, v.y * tpow::Q_MUL + b1,
                                        v.z * tpow::Q_MUL + b2, v.w * tpow::Q_MUL + b3);
            sy[u + k * 2u][head_pair_word(g)] = q;
        }
    }
    for (; u < cnt; u += 2u) {
        uint4* p = reinterpret_cast<uint4*>(tpow_part_home::unit_ptr(part, u0 + u)) + g;
        uint4 v;
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p), "l"(ef_pol) : "memory");
        const uint32_t q = pack_top(v.x * tpow::Q_MUL + b0, v.y * tpow::Q_MUL + b1,
                                    v.z * tpow::Q_MUL + b2, v.w * tpow::Q_MUL + b3);
        sy[u][head_pair_word(g)] = q;
    }
#endif
    __syncthreads();
    if (half == 0u) {
        if (f < cnt) {
            alignas(16) uint8_t dig[16];
            tpow::unit_digest_512_mid_impl<true>(din->mid, din->first + u0 + f, &sy[f][0], dig);
            const uint4 d4 = *reinterpret_cast<const uint4*>(dig);
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(reinterpret_cast<uint4*>(out) + u0 + f),
                            "r"(d4.x), "r"(d4.y), "r"(d4.z), "r"(d4.w), "l"(ef_pol) : "memory");
        }
    }
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    else if (regular_u == 0u)
#else
    else
#endif
    {
        #pragma unroll 8
        for (uint32_t zu = 0u; zu < zcnt; ++zu) {
            uint4* p = reinterpret_cast<uint4*>(tpow_part_home::unit_ptr(part, u0 + zu)) + f;
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                         :: "l"(p), "r"(0u), "l"(ef_pol) : "memory");
        }
    }
    return;
#else
#if TPOW_DIG_OPT
    static_assert(kDigestThreads % 128 == 0);
    // f = tid & 127 is loop-invariant since kDigestThreads (512) % 128 == 0.
    const uint32_t f_inv = uint32_t(tid) & 127u, ln_inv = f_inv & 31u;
    const uint32_t colx_inv = (f_inv >> 5) * 8u + (ln_inv & 3u) * 2u, g_inv = ln_inv >> 2;
    const uint2 bxy_inv = *reinterpret_cast<const uint2*>(sb + colx_inv);
    const uint32_t y_off0 = (g_inv * 32u + colx_inv) >> 1;
    const uint32_t y_off1 = ((g_inv + 8u) * 32u + colx_inv) >> 1;
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        uint4 v;
#if TPOW_DIG_CS
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i) : "memory");
#else
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i), "l"(ef_pol) : "memory");
#endif
        const uint32_t u = i >> 7;
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[y_off0] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bxy_inv.x, v.y * tpow::Q_MUL + bxy_inv.y, 0x0073));
        y[y_off1] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bxy_inv.x, v.w * tpow::Q_MUL + bxy_inv.y, 0x0073));
    }
#else
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        uint4 v;
#if TPOW_DIG_CS
        asm volatile("ld.global.cs.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i) : "memory");
#else
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(src + i), "l"(ef_pol) : "memory");
#endif
        uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
        uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
        uint32_t bx = sb[colx], by = sb[colx + 1];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[(g * 32 + colx) / 2] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
        y[((g + 8) * 32 + colx) / 2] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
    }
#endif
#endif
    __syncthreads();
    if (uint32_t(tid) < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(din->mid, din->first + u0 + tid, &sy[tid][0], dig);
#if TPOW_DIG_OPT && !TPOW_DIG_CS
        const uint4 d4 = *reinterpret_cast<const uint4*>(dig);
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(reinterpret_cast<uint4*>(out) + u0 + tid),
                        "r"(d4.x), "r"(d4.y), "r"(d4.z), "r"(d4.w), "l"(ef_pol) : "memory");
#else
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
#endif
    } else {
        const uint32_t z0 = 0u;
        const int z_tid = tid - int(cnt);
        const int z_stride = kDigestThreads - int(cnt);
        #pragma unroll 4
        for (uint32_t i = z_tid; i < zcnt * 128u; i += z_stride) {
#if TPOW_DIG_CS
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(src + i), "r"(z0), "r"(z0), "r"(z0), "r"(z0) : "memory");
#else
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(src + i), "r"(z0), "r"(z0), "r"(z0), "r"(z0), "l"(ef_pol) : "memory");
#endif
        }
    }
}
#else
__global__ void __launch_bounds__(kDigestThreads)
head_digest_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                   const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                   uint8_t* __restrict__ out) {
    extern __shared__ __align__(16) uint32_t sy[][132];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t u0 = blockIdx.x * kDigestUnits;
    const uint32_t cnt = units - u0 < kDigestUnits ? units - u0 : kDigestUnits;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0) * 128u;
#if TPOW_HEAD_REDG
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        const uint4 v = src[i];
        const uint32_t u = i >> 7, f = i & 127u;
        const uint32_t c0 = head_pair_col(f);
        const uint32_t q = pack_top(
            v.x * tpow::Q_MUL + sb[c0 + 0], v.y * tpow::Q_MUL + sb[c0 + 1],
            v.z * tpow::Q_MUL + sb[c0 + 2], v.w * tpow::Q_MUL + sb[c0 + 3]);
        sy[u][head_pair_word(f)] = q;
    }
#else
    #pragma unroll 8
    for (uint32_t i = tid; i < cnt * 128u; i += kDigestThreads) {
        uint4 v = src[i];
        uint32_t u = i >> 7, f = i & 127u, ln = f & 31u;
        uint32_t colx = (f >> 5) * 8 + (ln & 3) * 2, g = ln >> 2;
        uint32_t bx = sb[colx], by = sb[colx + 1];
        uint16_t* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[(g * 32 + colx) / 2] = uint16_t(__byte_perm(v.x * tpow::Q_MUL + bx, v.y * tpow::Q_MUL + by, 0x0073));
        y[((g + 8) * 32 + colx) / 2] = uint16_t(__byte_perm(v.z * tpow::Q_MUL + bx, v.w * tpow::Q_MUL + by, 0x0073));
    }
#endif
    __syncthreads();
    if (uint32_t(tid) < cnt) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0 + tid] = *reinterpret_cast<const uint4*>(dig);
    }
}
#endif

// Canonical linear PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    tpow::prg_block_mid(mid, first_block + blk, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint32_t v = w[j];
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            if (stream == tpow::stream_b(5)) v -= (j & 1) ? kHeadCorrectionOdd : kHeadCorrection;
            w[j] = v * tpow::Q_MUL;
        }
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

#if TPOW_MM_OVERLAP
// Fused W0 (256 KiB = 32 CTAs) + folded b0 (16 KiB = 2 CTAs) in 1 single launch (0 inter-kernel gap).
__global__ void __launch_bounds__(256)
prg_fill_w0_b0_kernel(PrgMidstate mw0, PrgMidstate mb0, uint8_t* __restrict__ w0, uint32_t* __restrict__ b0) {
    const unsigned bid = blockIdx.x, tid = threadIdx.x;
    uint32_t w[8];
    if (bid < 32u) {
        const uint64_t blk = uint64_t(bid) * 256ull + tid;
        tpow::prg_block_mid(mw0, blk, w);
        #pragma unroll
        for (auto& v : w) v = tpow::bswap32(v);
        uint8_t* dst = w0 + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else {
        const uint64_t blk = uint64_t(bid - 32u) * 256ull + tid;
        tpow::prg_block_mid(mb0, blk, w);
        #pragma unroll
        for (auto& v : w) v = tpow::bswap32(v) * tpow::Q_MUL;
        uint8_t* dst = reinterpret_cast<uint8_t*>(b0) + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    }
}

struct PrgSmallRest {
    PrgMidstate mb[4];
    PrgMidstate mw5;
    PrgMidstate mb5;
};

// Fused folded b1..b4 (8 CTAs) + W5 (16 CTAs) + folded b5 (1 CTA) in 1 single launch (eliminates 5 launch gaps).
__global__ void __launch_bounds__(256)
prg_fill_b15_w5_kernel(PrgSmallRest m, uint32_t* __restrict__ raw_b, uint8_t* __restrict__ w5, uint32_t* __restrict__ b5) {
    const unsigned bid = blockIdx.x, tid = threadIdx.x;
    uint32_t w[8];
    if (bid < 8u) {
        const unsigned l = bid >> 1;
        const uint64_t blk = uint64_t(bid & 1u) * 256ull + tid;
        tpow::prg_block_mid(m.mb[l], blk, w);
        #pragma unroll
        for (auto& v : w) v = (tpow::bswap32(v) - kOffset) * tpow::Q_MUL;
        uint8_t* dst = reinterpret_cast<uint8_t*>(raw_b + size_t(l) * 4096u) + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else if (bid < 24u) {
        const uint64_t blk = uint64_t(bid - 8u) * 256ull + tid;
        tpow::prg_block_mid(m.mw5, blk, w);
        #pragma unroll
        for (auto& v : w) v = tpow::bswap32(v);
        uint8_t* dst = w5 + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else if (tid < 4u) {
        tpow::prg_block_mid(m.mb5, tid, w);
        #pragma unroll
        for (int j = 0; j < 8; ++j)
            w[j] = (tpow::bswap32(w[j]) - ((j & 1) ? kHeadCorrectionOdd : kHeadCorrection)) * tpow::Q_MUL;
        uint8_t* dst = reinterpret_cast<uint8_t*>(b5) + tid * 32u;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    }
}

struct PrgSmallAll {
    PrgMidstate mw0;
    PrgMidstate mb0;
    PrgMidstate mb[4];
    PrgMidstate mw5;
    PrgMidstate mb5;
};

// Fused W0 (32 CTAs) + folded b0 (2 CTAs) + folded b1..b4 (8 CTAs) + W5 (16 CTAs) + folded b5 (1 CTA)
// in 1 single 59-CTA launch on S.side (eliminates serial launch gap on S.stream).
__global__ void __launch_bounds__(256)
prg_fill_small_all_kernel(PrgSmallAll m, uint8_t* __restrict__ w0, uint32_t* __restrict__ b0,
                          uint32_t* __restrict__ raw_b, uint8_t* __restrict__ w5, uint32_t* __restrict__ b5) {
    const unsigned bid = blockIdx.x, tid = threadIdx.x;
    uint32_t w[8];
    if (bid < 32u) {
        const uint64_t blk = uint64_t(bid) * 256ull + tid;
        tpow::prg_block_mid(m.mw0, blk, w);
        #pragma unroll
        for (auto& v : w) v = tpow::bswap32(v);
        uint8_t* dst = w0 + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else if (bid < 34u) {
        const uint64_t blk = uint64_t(bid - 32u) * 256ull + tid;
        tpow::prg_block_mid(m.mb0, blk, w);
        #pragma unroll
        for (auto& v : w) v = tpow::bswap32(v) * tpow::Q_MUL;
        uint8_t* dst = reinterpret_cast<uint8_t*>(b0) + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else if (bid < 42u) {
        const unsigned bidx = bid - 34u;
        const unsigned l = bidx >> 1;
        const uint64_t blk = uint64_t(bidx & 1u) * 256ull + tid;
        tpow::prg_block_mid(m.mb[l], blk, w);
        #pragma unroll
        for (auto& v : w) v = (tpow::bswap32(v) - kOffset) * tpow::Q_MUL;
        uint8_t* dst = reinterpret_cast<uint8_t*>(raw_b + size_t(l) * 4096u) + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else if (bid < 58u) {
        const uint64_t blk = uint64_t(bid - 42u) * 256ull + tid;
        tpow::prg_block_mid(m.mw5, blk, w);
        #pragma unroll
        for (auto& v : w) v = tpow::bswap32(v);
        uint8_t* dst = w5 + blk * 32ull;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    } else if (tid < 4u) {
        tpow::prg_block_mid(m.mb5, tid, w);
        #pragma unroll
        for (int j = 0; j < 8; ++j)
            w[j] = (tpow::bswap32(w[j]) - ((j & 1) ? kHeadCorrectionOdd : kHeadCorrection)) * tpow::Q_MUL;
        uint8_t* dst = reinterpret_cast<uint8_t*>(b5) + tid * 32u;
        reinterpret_cast<uint4*>(dst)[0] = make_uint4(w[0], w[1], w[2], w[3]);
        reinterpret_cast<uint4*>(dst)[1] = make_uint4(w[4], w[5], w[6], w[7]);
    }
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
    amx::Model *device_model = nullptr, *host_model = nullptr;
    cudaEvent_t host_ready = nullptr;

    tpow_params_t p{};
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
#if TPOW_SIDE_TOPO == 2
    cudaStream_t side_mid = nullptr;
    cudaEvent_t mid_launched = nullptr, mid_done = nullptr;
#endif
    cudaStream_t aux = nullptr;
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT
    cudaStream_t h2d = nullptr;
    tpow_embed_v4::EmbedInput* h_x0[kBuffers] = {};
#endif
#if TPOW_DIG_IN_GRAPH
    DigestInput* d_dig[kBuffers] = {};
    DigestInput* h_dig[kBuffers] = {};
    unsigned part_dirty_units = 0u;
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_H2D_MERGE
    struct alignas(16) BundleInput {
        tpow_embed_v4::EmbedInput emb;
        DigestInput dig;
    };
    BundleInput* d_bin[kBuffers] = {};
    BundleInput* h_bin[kBuffers] = {};
#endif
#endif
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t x0_ready[kBuffers] = {};
#if TPOW_AUX_OVERLAP
    cudaEvent_t part_zeroed[kBuffers] = {}, partials_ready[kBuffers] = {};
#endif
    bool use_cluster16 = false;
#if TPOW_UGPU_PIPE_ACTIVE
    bool use_ugpu_pipe = false;
    bool use_homed_y2 = false;
    bool use_near_xy1 = false;
    bool pipe_kernels_ready = false;
    bool homed_kernels_ready = false;
    bool near_kernels_ready = false;
    int8_t* pipe_ring = nullptr;
    void* near_ring_raw = nullptr;
    int8_t* near_ring = nullptr;
    uint32_t* pipe_sync = nullptr;
    uint32_t* pipe_y3_sync = nullptr;
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    uint32_t* head8 = nullptr;
#endif
    uint32_t* host_start[kBuffers] = {};
    uint32_t ugpu_smids[kPipeBlocks] = {};
    uint8_t ugpu_map[8] = {0, 1, 2, 3, 4, 5, 6, 7};
#endif
#if TPOW_EMBED_V4
    tpow_embed_v4::CachedEmbedPanelV4Op<2, 0u> embed_op[kBuffers]{};
#endif
    bool has_grid_graphs = false;
    cudaGraphExec_t bundle_graph[kBuffers] = {};
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
    bool has_pipe_graphs = false;
    cudaGraphExec_t pipe_l12_graph[kBuffers][2] = {};
    cudaGraphExec_t pipe_l34_graph[kBuffers][2] = {};
#if TPOW_PREFINAL_GRAPH
    static constexpr unsigned kPreGridsCfg = (kLayerK > 1u) ? (330u % kLayerK) : 0u;
    static constexpr unsigned kPreSlotsCfg = (kPreGridsCfg >= 4u) ? 4u : (kPreGridsCfg >= 1u ? kPreGridsCfg : 1u);
    bool has_prefinal_graphs = false;
    cudaGraphExec_t prefinal_l12_graph[kBuffers][kPreSlotsCfg] = {};
    cudaGraphExec_t prefinal_l34_graph[kBuffers][kPreSlotsCfg] = {};
#endif
#endif
#if TPOW_MM_OVERLAP
    bool has_bundle0_post_graph = false;
    cudaGraphExec_t bundle0_post_graph = nullptr;
    cudaEvent_t bmma_done = nullptr, model_ready = nullptr;
#endif
#if TPOW_PARC4
    tpow_parc4::Workspace* pc4_ws = nullptr;
    bool has_perm_graph = false;
#if TPOW_PAR32_PERSIST_ACTIVE
    bool par32_all4_ok = false;
    bool par32_two_ok = false;
    bool par32_one_ok = false;
    bool p1234_all4_ok = false;
    bool p1234_one_ok = false;
#endif
    cudaGraphExec_t perm_graph = nullptr;
#if TPOW_PREFINAL_GRAPH && TPOW_W0_PERM_ACTIVE
    bool has_repack_graph = false;
    cudaGraphExec_t repack_graph = nullptr;
#endif
#endif
#if TPOW_LATE_JOIN
    cudaEvent_t pre_tail_l4 = nullptr;
#endif
    LayerDev layers[6];
    int8_t* weight_store = nullptr;  // Contiguous 64 MiB backing layers[1..4].w (16 MiB W1 disjoint from 48 MiB W2..W4)
#if TPOW_UGPU_PIPE_ACTIVE
    alignas(128) FrontWeightMaps front_weights{};
#if TPOW_BACK_NVL5D
    alignas(128) BackWeightMaps back_weights{};
#elif TPOW_LINEAR_BACK_2D
    alignas(128) CUtensorMap w34_map{};
#endif
#if TPOW_X_TMA128
    alignas(128) CUtensorMap x_ring{}, x_pages{};
    alignas(128) CUtensorMap x_near_12k{}, x_near_24k{};
#endif
#if TPOW_HOMED_Y2
    alignas(128) CUtensorMap x_home3{}, x_home6{};
#endif
#endif
    int8_t* raw_w = nullptr;         // 4 x 16 MiB scratch for canonical W1..W4
    uint32_t* raw_b = nullptr;       // 4 x 16 KiB scratch for canonical folded b1..b4
    uint8_t* dist = nullptr;         // clipped Hamming distance matrix
    uint16_t* perm = nullptr;        // 4 x 8 KiB P1..P4 permutations
#if TPOW_W0_PERM_ACTIVE
    int8_t* raw_w0 = nullptr;        // 256 KiB canonical W0
    uint32_t* raw_b0 = nullptr;      // 16 KiB canonical folded b0
    uint8_t* dist_w0 = nullptr;      // W0 Hamming distance buffer
    uint16_t* perm_w0 = nullptr;     // 8 KiB P0 permutation
    tpow_parc4::Workspace* w0_pc4_ws = nullptr; // dedicated Dual-ParC4 workspace for S.side overlap
    cudaEvent_t w0_start = nullptr, w0_ready = nullptr, w1_raw_ready = nullptr, w0_perm_done = nullptr;
    uint16_t* col_popc_w1 = nullptr; // 4096 u16 column popcounts for W1^T
    bool has_w0_perm_graph = false;
    cudaGraphExec_t w0_perm_graph = nullptr;
#endif
#if TPOW_BMMA_AND
    uint16_t* row_popc = nullptr;    // 4 x 4096 row bit-popcounts for native BMMA.AND.POPC
#endif
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] (or uGPU_A-homed 2 MiB-aligned) L5 int32 partials
#if TPOW_PART_HOME_ACTIVE
    void* part_raw = nullptr;
#endif
    uint2* w5p = nullptr;            // packed W5 fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    int8_t* act[2] = {nullptr, nullptr}; // 2 x (K * kRows * 4096) contiguous BLOCK384 buffers
    uint8_t* hdig[kBuffers] = {};    // [kBatchUnits][16] full-bundle double-buffered pinned digests
    cudaEvent_t done[kBuffers] = {};
} S;

[[maybe_unused]] int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

#if TPOW_W0_PERM_ACTIVE
int launch_w0_perm_direct(cudaStream_t st) {
#if TPOW_W0_COL_W1 && (TPOW_W0_PERM == 4096) && (TPOW_PARC4 >= 2)
    // Wave #63 P0 = KStep-OpenPath(D_col(W1)): 100% non-persistent (zero cross-CTA spin barrier!),
    // disjoint S.layers[1].w (W1^T) + S.col_popc_w1 + S.dist_w0 + S.w0_pc4_ws -> -302.4 bits/col W1 K+32, 0 N-loss!
    tpow_parc4::column_rows<<<dim3(128, 1), 256, 0, st>>>(S.raw_w, S.layers[1].w, S.col_popc_w1);
    tpow_parc4::bmma_dist_128x128_and_4096<<<dim3(528, 1), 256, tpow_parc4::kBmma128AndSmem, st>>>(
        S.layers[1].w, S.dist_w0, S.col_popc_w1);
    tpow_parc4::launch_parc4_quads_only<4096, 12, 10, 5, false, 1, true>(
        S.dist_w0, S.w0_pc4_ws, S.w0_pc4_ws->q_verts, st);
    tpow_parc4::launch_p0_global_lapjv(
        S.dist_w0, S.w0_pc4_ws->q_verts, S.perm_w0,
        reinterpret_cast<uint32_t*>(S.layers[1].w), st);
#else
    constexpr int kG = TPOW_W0_PERM;
    constexpr int kGrp = 4096 / kG;
    constexpr int kNT = kG / 128;
    constexpr int kTri = kNT * (kNT + 1) / 2;
    w0_dist_bmma_kernel<kG><<<dim3(kTri, kGrp), 256, 0, st>>>(S.raw_w0, S.dist_w0);
#if TPOW_W0_PARC4
#if TPOW_W0_D4_SUBG == 0
    tpow_parc4::launch_parc4_d4_steps<kG, 12, TPOW_W0_ROUNDS, (TPOW_W0_ROUNDS >= 8 ? 5 : 0), true, 1>(
        S.dist_w0, S.w0_pc4_ws, S.perm_w0, st);
#elif TPOW_W0_D4_SUBG < 0
    tpow_parc4::launch_parc4_quads_only<kG, 12, TPOW_W0_ROUNDS, 0, true, 1>(
        S.dist_w0, S.w0_pc4_ws, S.perm_w0, st);
#else
    tpow_parc4::launch_parc4_quads_only<kG, 12, TPOW_W0_ROUNDS, 0, true, 1>(
        S.dist_w0, S.w0_pc4_ws, S.perm_w0, st);
    d4_quad_chain_w0_sub<kG, TPOW_W0_D4_SUBG><<<4096 / TPOW_W0_D4_SUBG, TPOW_W0_D4_SUBG / 4, 0, st>>>(
        S.dist_w0, S.perm_w0);
#endif
#else
    quad_fast_4b_u8<kG, 1><<<kGrp, kG / 4, 0, st>>>(S.dist_w0, S.perm_w0);
    d4_quad_chain_1q_u8<kG, 1><<<kGrp, kG / 4, 0, st>>>(S.dist_w0, S.perm_w0);
#endif
#endif
    w0_apply_perm_kernel<<<16, 256, 0, st>>>(S.raw_w0, S.raw_b0, S.perm_w0, S.layers[0].w, S.layers[0].b);
    CK(cudaGetLastError());
#if TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE
    if (S.par32_one_ok) {
        // Overlap W2..W4 column transpose + BMMA distances on S.side while S.stream runs W1..W4 BMMA + Par32 (62b09176).
        // Uses S.layers[2].w (48 MiB at S.weight_store+16 MiB), S.row_popc+4*4096, S.dist+4*16 MiB: 100% disjoint from S.stream!
        constexpr size_t kMatrix = 4096ull * 4096ull;
        int8_t* columns = S.layers[2].w;
        uint16_t* ones  = S.row_popc + 4u * 4096u;
        uint8_t* costs  = S.dist + 4ull * kMatrix;
        tpow_parc4::column_rows<<<dim3(128, 3), 256, 0, st>>>(S.raw_w + kMatrix, columns, ones);
        CK(cudaGetLastError());
        tpow_parc4::bmma_dist_128x128_and_4096<<<dim3(528, 3), 256, tpow_parc4::kBmma128AndSmem, st>>>(
            columns, costs, ones);
        CK(cudaGetLastError());
    }
#endif
    return 0;
}
#endif

int make_model_front_bmma(const SeedWords& sw, cudaStream_t st) {
#if TPOW_MM_OVERLAP && TPOW_BMMA_AND
#if TPOW_W0_PERM_ACTIVE
    // Strictly acyclic 4-event DAG:
    //   st:   record(w0_start) -> prg_fill_w14 -> record(w1_raw_ready) -> bmma_dist -> wait(w0_ready) -> perm_graph -> wait(w0_perm_done) -> repack_graph
    //   side: wait(w0_start)   -> prg_fill_small_all -> record(w0_ready) -> wait(w1_raw_ready) -> w0_perm_graph -> record(w0_perm_done)
    CK(cudaEventRecord(S.w0_start, st));
    CK(cudaStreamWaitEvent(S.side, S.w0_start, 0));
    {
        PrgSmallAll ma;
        ma.mw0 = tpow::make_prg_midstate(sw, tpow::stream_w(0));
        ma.mb0 = tpow::make_prg_midstate(sw, tpow::stream_b(0));
        for (unsigned idx = 0; idx < 4; ++idx) ma.mb[idx] = tpow::make_prg_midstate(sw, tpow::stream_b(idx + 1));
        ma.mw5 = tpow::make_prg_midstate(sw, tpow::stream_w(5));
        ma.mb5 = tpow::make_prg_midstate(sw, tpow::stream_b(5));
        prg_fill_small_all_kernel<<<59, 256, 0, S.side>>>(
            ma, reinterpret_cast<uint8_t*>(S.raw_w0), S.raw_b0,
            S.raw_b, reinterpret_cast<uint8_t*>(S.layers[5].w), S.layers[5].b);
        CK(cudaGetLastError());
    }
    CK(cudaEventRecord(S.w0_ready, S.side));
#else
    prg_fill_w0_b0_kernel<<<34, 256, 0, st>>>(
        tpow::make_prg_midstate(sw, tpow::stream_w(0)),
        tpow::make_prg_midstate(sw, tpow::stream_b(0)),
        reinterpret_cast<uint8_t*>(S.layers[0].w), S.layers[0].b);
    CK(cudaGetLastError());
#endif
    {
        PrgMid4 mids;
        for (unsigned idx = 0; idx < 4; ++idx) mids.m[idx] = make_fast_w14_mid(tpow::make_prg_midstate(sw, tpow::stream_w(idx + 1)));
        prg_fill_w14_popc_kernel<<<dim3(4096, 4), 128, 0, st>>>(mids, S.raw_w, S.row_popc);
        CK(cudaGetLastError());
    }
#if TPOW_W0_PERM_ACTIVE
#if TPOW_W0_COL_W1 && (TPOW_W0_PERM == 4096) && (TPOW_PARC4 >= 2)
    CK(cudaEventRecord(S.w1_raw_ready, st));
    CK(cudaStreamWaitEvent(S.side, S.w1_raw_ready, 0));
#endif
    if (S.has_w0_perm_graph) {
        CK(cudaGraphLaunch(S.w0_perm_graph, S.side));
    } else {
        if (launch_w0_perm_direct(S.side)) return -1;
    }
    CK(cudaEventRecord(S.w0_perm_done, S.side));
#endif
#if !TPOW_W0_PERM_ACTIVE
    {
        PrgSmallRest mr;
        for (unsigned idx = 0; idx < 4; ++idx) mr.mb[idx] = tpow::make_prg_midstate(sw, tpow::stream_b(idx + 1));
        mr.mw5 = tpow::make_prg_midstate(sw, tpow::stream_w(5));
        mr.mb5 = tpow::make_prg_midstate(sw, tpow::stream_b(5));
        prg_fill_b15_w5_kernel<<<25, 256, 0, st>>>(mr, S.raw_b, reinterpret_cast<uint8_t*>(S.layers[5].w), S.layers[5].b);
        CK(cudaGetLastError());
    }
#endif
#else
    if (prg_fill(sw, tpow::stream_w(0), 0, uint64_t(S.layers[0].out) * S.layers[0].in, S.layers[0].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(0), 0, uint64_t(S.layers[0].out) * 4,              S.layers[0].b, st)) return -1;
#if TPOW_BMMA_AND
    {
        PrgMid4 mids;
        for (unsigned idx = 0; idx < 4; ++idx) mids.m[idx] = make_fast_w14_mid(tpow::make_prg_midstate(sw, tpow::stream_w(idx + 1)));
        prg_fill_w14_popc_kernel<<<dim3(4096, 4), 128, 0, st>>>(mids, S.raw_w, S.row_popc);
        CK(cudaGetLastError());
        for (unsigned idx = 0; idx < 4; ++idx) {
            const LayerDev& L = S.layers[idx + 1];
            if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4, S.raw_b + size_t(idx) * 4096u, st)) return -1;
        }
    }
#else
    for (unsigned idx = 0; idx < 4; ++idx) {
        const LayerDev& L = S.layers[idx + 1];
        if (prg_fill(sw, tpow::stream_w(idx + 1), 0, uint64_t(L.out) * L.in, S.raw_w + size_t(idx) * 4096u * 4096u, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4,    S.raw_b + size_t(idx) * 4096u,         st)) return -1;
    }
#endif
    if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
    if (prg_fill(sw, tpow::stream_b(5), 0, uint64_t(S.layers[5].out) * 4,              S.layers[5].b, st)) return -1;
#endif

#if TPOW_PARC4 >= 2
    tpow_parc4::bmma_dist_128x128_and_4096<<<dim3(528, 4), 256, tpow_parc4::kBmma128AndSmem, st>>>(
        S.raw_w, S.dist, S.row_popc);
#elif TPOW_PARC4 == 1
    bmma_dist_64x64_u8<2048><<<dim3(528, 8), 128, 0, st>>>(S.raw_w, S.dist, S.row_popc);
#elif TPOW_QUAD_4096 == 1
#if TPOW_BMMA_AND
    bmma_dist_64x64_u8<2048><<<dim3(528, 8), 128, 0, st>>>(S.raw_w, S.dist, S.row_popc);
#else
    bmma_dist_64x64_u8<2048><<<dim3(528, 8), 128, 0, st>>>(S.raw_w, S.dist);
#endif
#elif TPOW_QUAD_4096 == 2
#if TPOW_SILICON_PERM
#if TPOW_BMMA_AND
    bmma_dist_64x64_u8<4096><<<dim3(2080, 4), 128, 0, st>>>(S.raw_w, S.dist, S.row_popc);
#else
    bmma_dist_64x64_u8<4096><<<dim3(2080, 4), 128, 0, st>>>(S.raw_w, S.dist);
#endif
#else
    bmma_dist_128x128_4096<<<dim3(528, 4), 256, kBmma128Smem, st>>>(S.raw_w, S.dist);
#endif
#elif TPOW_QUAD_PERM == 2
#if TPOW_BMMA_AND
    bmma_dist_64x64_u8<1024><<<dim3(136, 16), 128, 0, st>>>(S.raw_w, S.dist, S.row_popc);
#else
    bmma_dist_64x64_u8<1024><<<dim3(136, 16), 128, 0, st>>>(S.raw_w, S.dist);
#endif
#elif TPOW_QUAD_PERM >= 0
    bmma_dist1024_u8<<<dim3(16,16,16),128,0,st>>>(S.raw_w,S.dist);
#endif
    CK(cudaGetLastError());
    return 0;
}

#if TPOW_PARC4
int make_model_par32_direct(cudaStream_t st) {
#if TPOW_PAR32_PARC4_ACTIVE
    if (S.par32_one_ok) {
        tpow_parc4::launch_par32_parc4<35, 31, 34, 24, 11, 3, 11, 4, 7, 4, TPOW_QB8_WAVES>(
            S.dist, S.pc4_ws, S.perm, S.par32_all4_ok, S.par32_two_ok, st);
    } else {
        tpow_parc4::launch_parc4_d4_steps<4096, 12, 11, 5, true>(S.dist, S.pc4_ws, S.perm, st);
    }
#elif TPOW_PAR32_QB8_ACTIVE
    if (S.par32_one_ok) {
        tpow_parc4::launch_par32_qb8_pot<TPOW_QB8_W01, TPOW_QB8_W12, TPOW_QB8_W23, TPOW_QB8_W30, TPOW_QB8_WR1, TPOW_QB8_WID, TPOW_QB8_POT_NUM, 4, TPOW_QB8_WAVES>(
            S.dist, S.pc4_ws, S.perm, S.par32_all4_ok, S.par32_two_ok, st);
    } else {
        tpow_parc4::launch_parc4_d4_steps<4096, 12, 11, 5, true>(S.dist, S.pc4_ws, S.perm, st);
    }
#elif TPOW_PAR32_FAST668_ACTIVE
    if (S.par32_one_ok) {
        tpow_parc4::launch_par32_fast668<4>(S.dist, S.pc4_ws, S.perm, S.par32_all4_ok, st);
    } else {
        tpow_parc4::launch_parc4_d4_steps<4096, 12, 11, 5, true>(S.dist, S.pc4_ws, S.perm, st);
    }
#elif TPOW_PARC4 == 1
    tpow_parc4::launch_parc4_d4_steps<2048, 12, 11, 5, false>(S.dist, S.pc4_ws, S.perm, st);
#elif TPOW_PARC4 == 2
    tpow_parc4::launch_parc4_d4_steps<4096, 12, 11, 5, true>(S.dist, S.pc4_ws, S.perm, st);
#else
    tpow_parc4::launch_parc4_d4_steps<4096, 12, 11, 5, false>(S.dist, S.pc4_ws, S.perm, st);
#endif
    CK(cudaGetLastError());
    return 0;
}

int make_model_back_perm_direct(cudaStream_t st) {
#if TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE
    if (S.par32_one_ok) {
        constexpr size_t kMatrix = 4096ull * 4096ull;
        uint8_t* costs = S.dist + 4ull * kMatrix;
#if !TPOW_W0_PERM_ACTIVE
        int8_t* columns = S.layers[2].w;
        uint16_t* ones  = S.row_popc + 4u * 4096u;
        tpow_parc4::column_rows<<<dim3(128, 3), 256, 0, st>>>(S.raw_w + kMatrix, columns, ones);
        CK(cudaGetLastError());
        tpow_parc4::bmma_dist_128x128_and_4096<<<dim3(528, 3), 256, tpow_parc4::kBmma128AndSmem, st>>>(
            columns, costs, ones);
        CK(cudaGetLastError());
#endif
        // Global 512x512 + 256x256 4-shift xcolor exact LAPJV across ALL 4 layers (P1..P4) concurrently!
        // Reuses 4 MiB of dead scratch in S.layers[1].w before repack; 100% non-persistent & graph-capturable.
        tpow_parc4::launch_p1234_global_lapjv(
            S.dist, costs, S.perm, reinterpret_cast<uint32_t*>(S.layers[1].w), st);
        CK(cudaGetLastError());
    }
#endif
    // Single 4-layer repack (W4..W1 in reverse order so W2+W1 stay warm in L2 entering Bundle 0).
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
#if TPOW_W0_PERM_ACTIVE
        S.perm_w0,
#else
        nullptr,
#endif
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
#if TPOW_UGPU_PIPE_ACTIVE
    if (S.use_ugpu_pipe) {
        pair_nvl_weights<false><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[1].w),
            reinterpret_cast<const uint4*>(S.layers[2].w),
            reinterpret_cast<uint4*>(S.raw_w));
        CK(cudaGetLastError());
#if TPOW_BACK_NVL5D
        constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
        pair_nvl_weights<true><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[kSwap ? 4 : 3].w),
            reinterpret_cast<const uint4*>(S.layers[kSwap ? 3 : 4].w),
            reinterpret_cast<uint4*>(S.raw_w + (32ull << 20)));
        CK(cudaGetLastError());
#endif
    }
#endif
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(
        S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
}
#endif

int make_model_back_perm(cudaStream_t st, bool cluster2) {
    (void)cluster2;
#if TPOW_PARC4
#if TPOW_W0_PERM_ACTIVE
    CK(cudaStreamWaitEvent(st, S.w0_ready, 0));
#endif
    if (make_model_par32_direct(st)) return -1;
#if TPOW_W0_PERM_ACTIVE
    CK(cudaStreamWaitEvent(st, S.w0_perm_done, 0));
#endif
    if (S.has_perm_graph) {
        CK(cudaGraphLaunch(S.perm_graph, st));
    } else {
        if (make_model_back_perm_direct(st)) return -1;
    }
    return 0;
#else
#if TPOW_QUAD_4096 == 1
#if TPOW_SILICON_PERM
    if (TPOW_MM_OVERLAP && cluster2) {
        quad_fast_4b_u8<2048, 2><<<8, 512, 0, st>>>(S.dist, S.perm);
        d4_quad_chain_1q_u8<2048, 2><<<8, 512, 0, st>>>(S.dist, S.perm);
    } else {
        quad_fast_4b_u8<2048, 1><<<8, 512, 0, st>>>(S.dist, S.perm);
        d4_quad_chain_1q_u8<2048, 1><<<8, 512, 0, st>>>(S.dist, S.perm);
    }
#else
    quad_fast_u8<2048><<<8, 256, 0, st>>>(S.dist, S.perm);
#if TPOW_D4_CHAIN
    d4_quad_chain_u8<2048><<<8, 256, 0, st>>>(S.dist, S.perm);
#endif
#endif
#elif TPOW_QUAD_4096 == 2
#if TPOW_SILICON_PERM
    if (TPOW_MM_OVERLAP && cluster2) {
        quad_fast_4b_u8<4096, 2><<<4, 1024, 0, st>>>(S.dist, S.perm);
        d4_quad_chain_1q_u8<4096, 2><<<4, 1024, 0, st>>>(S.dist, S.perm);
    } else {
        quad_fast_4b_u8<4096, 1><<<4, 1024, 0, st>>>(S.dist, S.perm);
        d4_quad_chain_1q_u8<4096, 1><<<4, 1024, 0, st>>>(S.dist, S.perm);
    }
#else
    quad_fast_u8<4096><<<4, 512, 0, st>>>(S.dist, S.perm);
#if TPOW_D4_CHAIN
    d4_quad_chain_u8<4096><<<4, 512, 0, st>>>(S.dist, S.perm);
#endif
#endif
#elif TPOW_QUAD_PERM == 2
#if TPOW_SILICON_PERM
    if (TPOW_MM_OVERLAP && cluster2) {
        quad_fast_4b_u8<1024, 2><<<16, 256, 0, st>>>(S.dist, S.perm);
        d4_quad_chain_1q_u8<1024, 2><<<16, 256, 0, st>>>(S.dist, S.perm);
    } else {
        quad_fast_4b_u8<1024, 1><<<16, 256, 0, st>>>(S.dist, S.perm);
        d4_quad_chain_1q_u8<1024, 1><<<16, 256, 0, st>>>(S.dist, S.perm);
    }
#else
    quad_fast_u8<1024><<<16, 128, 0, st>>>(S.dist, S.perm);
#if TPOW_D4_CHAIN
    d4_quad_chain_u8<1024><<<16, 128, 0, st>>>(S.dist, S.perm);
#endif
#endif
#elif TPOW_QUAD_PERM == 1
    quad1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
#else
    chain1024_u8<<<16,64,0,st>>>(S.dist,S.perm);
#endif
    repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm,
#if TPOW_W0_PERM_ACTIVE
        S.perm_w0,
#else
        nullptr,
#endif
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
#if TPOW_UGPU_PIPE_ACTIVE
    if (S.use_ugpu_pipe) {
        pair_nvl_weights<false><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[1].w),
            reinterpret_cast<const uint4*>(S.layers[2].w),
            reinterpret_cast<uint4*>(S.raw_w));
        CK(cudaGetLastError());
#if TPOW_BACK_NVL5D
        constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
        pair_nvl_weights<true><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[kSwap ? 4 : 3].w),
            reinterpret_cast<const uint4*>(S.layers[kSwap ? 3 : 4].w),
            reinterpret_cast<uint4*>(S.raw_w + (32ull << 20)));
        CK(cudaGetLastError());
#endif
    }
#endif
#if TPOW_HEAD_WGMMA
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
#else
    pack_w5_kernel<<<128, 128, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, S.w5p);
#endif
    CK(cudaGetLastError());
    return 0;
#endif // TPOW_PARC4
}

int make_model(const SeedWords& sw, cudaStream_t st) {
    if (make_model_front_bmma(sw, st)) return -1;
    return make_model_back_perm(st, S.use_cluster16);
}

[[maybe_unused]] inline constexpr unsigned steps_capacity_units(unsigned s) {
    return 96u * s + 12u * (s >> 2);
}

inline unsigned grid_steps_for(unsigned valid_g) {
    if (valid_g >= kGridUnits || !TPOW_EMBED_V4) return kTilesPerBlock;
#if TPOW_FINE_TAIL
    unsigned s = (valid_g / 396u) * 4u;
    while (s < kTilesPerBlock && steps_capacity_units(s) < valid_g) ++s;
    return s ? s : 1u;
#else
    const unsigned steps = 8u * ((valid_g + 791u) / 792u);
    return steps < kTilesPerBlock ? steps : kTilesPerBlock;
#endif
}

inline unsigned grid_padded_units(unsigned valid_g) {
    const unsigned steps = grid_steps_for(valid_g);
#if TPOW_FINE_TAIL
    return steps < kTilesPerBlock ? steps_capacity_units(steps) : kGridUnits;
#else
    return steps < kTilesPerBlock ? (steps * 99u) : kGridUnits;
#endif
}

inline unsigned bundle_padded_units(unsigned valid_b) {
    const unsigned n_grids = (valid_b + kGridUnits - 1u) / kGridUnits;
    const unsigned rem_last = valid_b - (n_grids - 1u) * kGridUnits;
    return (n_grids - 1u) * kGridUnits + grid_padded_units(rem_last);
}

inline unsigned online_visits(unsigned valid_b) {
    static_assert(kGridUnits == 264u * 48u);
    return (valid_b + 47u) / 48u;
}

// The original input descriptor must work for either execution path.
// A replay can change the number of padded rows. Only clear the union,
// and always read and emit exactly valid_b digests.
inline unsigned bundle_clear_units(unsigned valid_b) {
    const unsigned fallback = bundle_padded_units(valid_b);
    const unsigned online = 48u * online_visits(valid_b);
    return online > fallback ? online : fallback;
}

template<bool Full, bool Head>
int launch_hidden_layer(const int8_t* x, int8_t* y, int layer_idx, uint32_t* part, unsigned steps,
                        unsigned part_row_base = 0u) {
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
    auto mainK = S.use_cluster16 ? hidden<Full, kMainM, kMainN, Head> : hidden<Full, kMidM, kMidN, Head>;
    CK(cudaLaunchKernelEx(&cfg, mainK, x, S.layers[layer_idx].w, S.layers[layer_idx].b, y,
                          (const uint2*)S.w5p, part, steps, part_row_base));
#if TPOW_SIDE_TOPO == 2
    // Admit 2x4 / 4x2 into GPC 7 before 6x(1x2) claims remaining pairs (prevents GPC-7 fragmentation).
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
    auto midK = hidden<Full, kMidM, kMidN, Head>;
    CK(cudaLaunchKernelEx(&mcfg, midK, x, S.layers[layer_idx].w, S.layers[layer_idx].b, y,
                          (const uint2*)S.w5p, part, steps, part_row_base));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
    hidden<Full, kSideM, kSideN, Head><<<kSideBlocks, 384, kSmem, S.side>>>(
        x, S.layers[layer_idx].w, S.layers[layer_idx].b, y, S.w5p, part, steps, part_row_base);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

#if TPOW_UGPU_PIPE_ACTIVE
template<bool Front>
int launch_pipe_l12(unsigned steps, unsigned n_grids_ring, int buf, bool consume_prev = false) {
    CK(cudaMemsetAsync(S.pipe_sync, 0, (kPipeSyncWords + kPipeStartWords) * sizeof(uint32_t), S.stream));
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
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
    if constexpr (Front) {
        auto mainK = S.use_homed_y2 ? hidden_pipe_l12<kMainM, kMainN, true, true>
                                    : hidden_pipe_l12<kMainM, kMainN, true, false>;
        CK(cudaLaunchKernelEx(&cfg, mainK, steps, n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                              , S.x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                              , (S.use_homed_y2 && S.use_near_xy1) ? S.x_near_12k : S.x_ring
#endif
#endif
        ));
    } else {
        auto mainK = hidden_pipe_l12<kMainM, kMainN, false, false>;
        CK(cudaLaunchKernelEx(&cfg, mainK, steps + (TPOW_PIPE_SUP_STEAL ? 1u : 0u), n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                              , S.x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                              , S.x_ring
#endif
#endif
        ));
    }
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
    if constexpr (Front) {
        auto midK = S.use_homed_y2 ? hidden_pipe_l12<kMidM, kMidN, true, true>
                                   : hidden_pipe_l12<kMidM, kMidN, true, false>;
        CK(cudaLaunchKernelEx(&mcfg, midK, steps, n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                              , S.x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                              , (TPOW_NEAR_Y1 && S.use_homed_y2 && S.use_near_xy1) ? S.x_near_24k : S.x_ring
#endif
#endif
        ));
    } else {
        auto midK = hidden_pipe_l12<kMidM, kMidN, false, false>;
        CK(cudaLaunchKernelEx(&mcfg, midK, steps + (TPOW_PIPE_SUP_STEAL ? 1u : 0u), n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                              , S.x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                              , S.x_ring
#endif
#endif
        ));
    }
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    if constexpr (Front) {
        const auto& e = S.embed_op[buf];
        tpow_embed_v4::DeferredDigest prev{};
        if (consume_prev)
            prev = {S.d_dig[buf ^ 1], S.part[0], S.layers[5].b, S.hdig[buf ^ 1]
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
                    , S.head8
#endif
            };
        if (S.use_homed_y2) {
            hidden_pipe_front_side<true><<<kSideBlocks, 384, kSmem, S.side>>>(
                steps, n_grids_ring, e.input, e.tmap_w0, e.b0_adj, prev, S.front_weights
#if TPOW_X_TMA128 && TPOW_NEAR_Y1
                , S.x_near_24k
#endif
            );
        } else {
            hidden_pipe_front_side<false><<<kSideBlocks, 384, kSmem, S.side>>>(
                steps, n_grids_ring, e.input, e.tmap_w0, e.b0_adj, prev, S.front_weights
#if TPOW_X_TMA128 && TPOW_NEAR_Y1
                , S.x_ring
#endif
            );
        }
    } else {
        hidden_pipe_l12<kSideM, kSideN, false, false><<<kSideBlocks, 384, kSmem, S.side>>>(steps, n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                                                                                      , S.x_ring
#if TPOW_NEAR_X1 || TPOW_NEAR_Y1
                                                                                      , S.x_ring
#endif
#endif
        );
    }
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

#if TPOW_UGPU_PIPE >= 2
int launch_pipe_l34(unsigned visits, uint32_t* part, bool homed = false) {
    constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
    const unsigned packets = pipe_side_packets(visits);
    const unsigned steps = visits - packets;
    const unsigned side_steps = 32u * packets;
    CK(cudaMemsetAsync(S.pipe_y3_sync, 0, kPipeY3SyncWords * sizeof(uint32_t), S.stream));
#if TPOW_DIG_IN_GRAPH && TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    {
        const unsigned ring_u = (steps < 4u ? steps : 4u) * 48u;
        const unsigned ring_vecs = ring_u * 128u;
        const unsigned sup_off_vecs = steps * 48u * 128u;
        const unsigned sup_vecs = packets * 48u * 128u;
        const unsigned total_vecs = ring_vecs + sup_vecs;
        if (total_vecs > 0u) {
            zero_part_ef_kernel<<<(total_vecs + 255u) / 256u, 256, 0, S.stream>>>(
                reinterpret_cast<uint4*>(part), ring_vecs, sup_off_vecs, sup_vecs);
            CK(cudaGetLastError());
        }
    }
#endif
    CK(cudaEventRecord(S.input_ready, S.stream));
    CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));
    CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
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
    auto main34 = homed ? hidden_pipe_l34<kMainM, kMainN, kSwap, true> : hidden_pipe_l34<kMainM, kMainN, kSwap, false>;
    CK(cudaLaunchKernelEx(&cfg, main34, part, steps, side_steps
#if TPOW_BACK_NVL5D
                          , S.back_weights
#elif TPOW_LINEAR_BACK_2D
                          , S.w34_map
#endif
#if TPOW_X_TMA128
                          , S.x_ring, (homed ? S.x_home3 : S.x_pages)
#endif
    ));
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
    auto mid34 = homed ? hidden_pipe_l34<kMidM, kMidN, kSwap, true> : hidden_pipe_l34<kMidM, kMidN, kSwap, false>;
    CK(cudaLaunchKernelEx(&mcfg, mid34, part, steps, side_steps
#if TPOW_BACK_NVL5D
                          , FrontWeightMaps{S.back_weights.both}
#elif TPOW_LINEAR_BACK_2D
                          , S.w34_map
#endif
#if TPOW_X_TMA128
                          , S.x_ring, (homed ? S.x_home6 : S.x_pages)
#endif
    ));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    if (homed) {
        hidden_pipe_l34<kSideM, kSideN, kSwap, true><<<kSideBlocks, 384, kSmem, S.side>>>(part, steps, side_steps
#if TPOW_BACK_NVL5D
                                                                                , FrontWeightMaps{S.back_weights.both}
#elif TPOW_LINEAR_BACK_2D
                                                                                , S.w34_map
#endif
#if TPOW_X_TMA128
                                                                                , S.x_ring, S.x_home6
#endif
        );
    } else {
        hidden_pipe_l34<kSideM, kSideN, kSwap, false><<<kSideBlocks, 384, kSmem, S.side>>>(part, steps, side_steps
#if TPOW_BACK_NVL5D
                                                                                , FrontWeightMaps{S.back_weights.both}
#elif TPOW_LINEAR_BACK_2D
                                                                                , S.w34_map
#endif
#if TPOW_X_TMA128
                                                                                , S.x_ring, S.x_pages
#endif
        );
    }
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}
#endif
#endif

// Full layer-batched bundle: embed -> L1(0..K_b-1) -> L2(0..K_b-1) -> L3(0..K_b-1) -> L4+head(0..K_b-1).
// Keeps every 16 MiB W_l hot in L2 across all K_b sub-grids with ZERO S.aux waits or host syncs mid-bundle!
int run_bundle_direct(int buf, unsigned valid_b, bool skip_embed = false, bool record_pre_tail = false,
                      bool consume_prev = false, bool defer_digest = false) {
    static_assert(kRows == kTilesPerBlock * 1584u && kTilesPerBlock % 8 == 0);
    const unsigned n_grids = (valid_b + kGridUnits - 1u) / kGridUnits;
    const unsigned rem_last = valid_b - (n_grids - 1u) * kGridUnits;
    const unsigned last_steps = grid_steps_for(rem_last);
#if TPOW_FINE_TAIL
    const unsigned total_rows = ((bundle_padded_units(valid_b) * 16u) + 127u) & ~127u;
#else
    const unsigned total_steps = (n_grids - 1u) * kTilesPerBlock + last_steps;
    const unsigned total_rows = total_steps * 1584u;
#endif

    bool front = false;
#if TPOW_UGPU_PIPE_ACTIVE
    const unsigned visits = online_visits(valid_b);
    if (S.use_ugpu_pipe && skip_embed && valid_b != kLeadUnits) return -1;
    // Keep the standalone path when a side pair would have no work.
    front = S.use_ugpu_pipe && !skip_embed && pipe_side_packets(visits) != 0u;
#endif
    if ((consume_prev || defer_digest) && (!front || valid_b != kBatchUnits)) return -1;
    if (!skip_embed && !front) {
#if TPOW_EMBED_V4
        if (S.embed_op[buf].run(S.stream, 0, int(total_rows)) != 0) return -1;
#else
        for (unsigned g = 0; g < n_grids; ++g) {
            const size_t x_off = size_t(g) * size_t(kGridUnits) * 1024ull;
            const size_t act_off = size_t(g) * kGridActBytes;
            embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
                S.x0[buf] + x_off, S.layers[0].w, S.layers[0].b, S.act[0] + act_off);
            CK(cudaGetLastError());
        }
#endif
    }

#if TPOW_ACT_RING9
#if TPOW_UGPU_PIPE_ACTIVE
    {
        if (front || (S.use_ugpu_pipe && skip_embed)) {
            if (front ? launch_pipe_l12<true>(visits, n_grids, buf, consume_prev)
                      : launch_pipe_l12<false>(256u * n_grids, n_grids, buf)) return -1;
            if (consume_prev) {
                // A failed entry leaves the previous output unfinished.
                CK(cudaMemcpyAsync(S.host_start[buf ^ 1] + 2, S.pipe_sync + kPipeSyncWords,
                                   sizeof(uint32_t), cudaMemcpyDeviceToHost, S.stream));
                CK(cudaEventRecord(S.done[buf ^ 1], S.stream));
            }
#if TPOW_DIG_IN_GRAPH
            uint32_t* part_base = S.part[0];
#else
            uint32_t* part_base = S.part[buf];
#endif
#if TPOW_UGPU_PIPE >= 2
#if TPOW_LATE_JOIN
            // Record pre_tail_l4 BEFORE launch_pipe_l34 so host locks CPU tail & queues GPU Tail ~180 ms early (0 ms bubble).
            if (record_pre_tail) CK(cudaEventRecord(S.pre_tail_l4, S.stream));
#else
            (void)record_pre_tail;
#endif
            if (launch_pipe_l34(visits, part_base, front && S.use_homed_y2)) return -1;
            CK(cudaMemcpyAsync(S.host_start[buf], S.pipe_sync + kPipeSyncWords,
                               kPipeStartWords * sizeof(uint32_t), cudaMemcpyDeviceToHost, S.stream));
#endif
#if TPOW_DIG_IN_GRAPH
            if (!defer_digest) {
                const unsigned pad_b = bundle_clear_units(valid_b);
                head_digest_graph_kernel<<<(pad_b + kDigestUnits - 1u) / kDigestUnits, kDigestThreads, kDigestSmem, S.stream>>>(
                    S.d_dig[buf], S.part[0], S.layers[5].b, S.hdig[buf]
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
                    , S.head8
#endif
                );
                CK(cudaGetLastError());
            }
#endif
            return 0;
        }
    }
#endif
#if TPOW_DIG_IN_GRAPH && TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    // A preceding pipe bundle leaves the 4-strip ring and supplemental slots non-zero.
    // Ensure S.part[0] is cleanly zeroed before any sequential fallback L4 runs.
    CK(cudaMemsetAsync(S.part[0], 0, tpow_part_home::clear_bytes(bundle_clear_units(valid_b)), S.stream));
#endif
    const unsigned ring_slots = n_grids + 1u;
    auto ring_ptr = [&](unsigned g, unsigned pass) -> int8_t* {
        const unsigned slot = (g + 4u * ring_slots - pass) % ring_slots;
        return S.act[0] + size_t(slot) * kGridActBytes;
    };
    for (unsigned j = 0; j < 3u; ++j) {
        for (unsigned g = 0; g < n_grids; ++g) {
            const unsigned steps_g = (g + 1u < n_grids) ? kTilesPerBlock : last_steps;
            const int8_t* x_g = ring_ptr(g, j);
            int8_t* y_g = ring_ptr(g, j + 1u);
            if (steps_g == kTilesPerBlock) {
                if (launch_hidden_layer<true, false>(x_g, y_g, int(j + 1u), nullptr, kTilesPerBlock)) return -1;
            } else {
                if (launch_hidden_layer<false, false>(x_g, y_g, int(j + 1u), nullptr, steps_g)) return -1;
            }
        }
    }

#if TPOW_LATE_JOIN
    if (record_pre_tail) CK(cudaEventRecord(S.pre_tail_l4, S.stream));
#else
    (void)record_pre_tail;
#endif
    for (unsigned g = 0; g < n_grids; ++g) {
        const unsigned steps_g = (g + 1u < n_grids) ? kTilesPerBlock : last_steps;
        const int8_t* x_g = ring_ptr(g, 3u);
        int8_t* y_g = ring_ptr(g, 4u);
#if TPOW_DIG_IN_GRAPH
        uint32_t* part_g = TPOW_PART_HOME_ACTIVE ? S.part[0] : (S.part[0] + size_t(g) * size_t(kGridUnits) * 512ull);
#else
        uint32_t* part_g = TPOW_PART_HOME_ACTIVE ? S.part[buf] : (S.part[buf] + size_t(g) * size_t(kGridUnits) * 512ull);
#endif
        const unsigned part_rb = TPOW_PART_HOME_ACTIVE ? (g * (kGridUnits / 12u)) : 0u;
        if (steps_g == kTilesPerBlock) {
            if (launch_hidden_layer<true, true>(x_g, y_g, 4, part_g, kTilesPerBlock, part_rb)) return -1;
        } else {
            if (launch_hidden_layer<false, true>(x_g, y_g, 4, part_g, steps_g, part_rb)) return -1;
        }
    }
#else
    for (int j = 0; j < 3; ++j) {
        const int8_t* x_base = S.act[j & 1];
        int8_t* y_base = S.act[1 - (j & 1)];
#if TPOW_CONTIG_L13
        if (total_steps == kLayerK * kTilesPerBlock) {
            if (launch_hidden_layer<true, false>(x_base, y_base, j + 1, nullptr, total_steps)) return -1;
        } else {
            if (launch_hidden_layer<false, false>(x_base, y_base, j + 1, nullptr, total_steps)) return -1;
        }
#else
        for (unsigned g = 0; g < n_grids; ++g) {
            const unsigned steps_g = (g + 1u < n_grids) ? kTilesPerBlock : last_steps;
            const size_t act_off = size_t(g) * kGridActBytes;
            if (steps_g == kTilesPerBlock) {
                if (launch_hidden_layer<true, false>(x_base + act_off, y_base + act_off, j + 1, nullptr, kTilesPerBlock)) return -1;
            } else {
                if (launch_hidden_layer<false, false>(x_base + act_off, y_base + act_off, j + 1, nullptr, steps_g)) return -1;
            }
        }
#endif
    }

    for (unsigned g = 0; g < n_grids; ++g) {
        const unsigned steps_g = (g + 1u < n_grids) ? kTilesPerBlock : last_steps;
        const size_t act_off = size_t(g) * kGridActBytes;
#if TPOW_DIG_IN_GRAPH
        uint32_t* part_g = S.part[0] + size_t(g) * size_t(kGridUnits) * 512ull;
#else
        uint32_t* part_g = S.part[buf] + size_t(g) * size_t(kGridUnits) * 512ull;
#endif
        if (steps_g == kTilesPerBlock) {
            if (launch_hidden_layer<true, true>(S.act[1] + act_off, S.act[0] + act_off, 4, part_g, kTilesPerBlock)) return -1;
        } else {
            if (launch_hidden_layer<false, true>(S.act[1] + act_off, S.act[0] + act_off, 4, part_g, steps_g)) return -1;
        }
    }
#endif
#if TPOW_DIG_IN_GRAPH
    {
        const unsigned pad_b = bundle_clear_units(valid_b);
        head_digest_graph_kernel<<<(pad_b + kDigestUnits - 1u) / kDigestUnits, kDigestThreads, kDigestSmem, S.stream>>>(
            S.d_dig[buf], S.part[0], S.layers[5].b, S.hdig[buf]
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
            ,
#if TPOW_UGPU_PIPE_ACTIVE
            S.head8
#else
            nullptr
#endif
#endif
        );
        CK(cudaGetLastError());
    }
#endif
    return 0;
}

#if TPOW_GRID_GRAPHS
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
#if TPOW_PREFINAL_GRAPH
constexpr unsigned kPreGrids = (kLayerK > 1u) ? (330u % kLayerK) : 0u;
constexpr unsigned kPreSlots = (kPreGrids >= 4u) ? 4u : kPreGrids;
constexpr unsigned kPreMinGrids = (kPreSlots >= 1u) ? (kPreGrids + 1u - kPreSlots) : 0u;
#endif
void destroy_pipe_graphs() {
    for (int b = 0; b < kBuffers; ++b) {
        for (int k = 0; k < 2; ++k) {
            if (S.pipe_l12_graph[b][k]) cudaGraphExecDestroy(S.pipe_l12_graph[b][k]);
            S.pipe_l12_graph[b][k] = nullptr;
            if (S.pipe_l34_graph[b][k]) cudaGraphExecDestroy(S.pipe_l34_graph[b][k]);
            S.pipe_l34_graph[b][k] = nullptr;
        }
#if TPOW_PREFINAL_GRAPH
        for (unsigned sl = 0u; sl < State::kPreSlotsCfg; ++sl) {
            if (S.prefinal_l12_graph[b][sl]) cudaGraphExecDestroy(S.prefinal_l12_graph[b][sl]);
            S.prefinal_l12_graph[b][sl] = nullptr;
            if (S.prefinal_l34_graph[b][sl]) cudaGraphExecDestroy(S.prefinal_l34_graph[b][sl]);
            S.prefinal_l34_graph[b][sl] = nullptr;
        }
#endif
    }
    S.has_pipe_graphs = false;
#if TPOW_PREFINAL_GRAPH
    S.has_prefinal_graphs = false;
#endif
}

int run_bundle_pipe_graphed(int buf, bool consume_prev, bool defer_digest) {
    CK(cudaGraphLaunch(S.pipe_l12_graph[buf][consume_prev ? 1 : 0], S.stream));
    if (consume_prev) CK(cudaEventRecord(S.done[buf ^ 1], S.stream));
    CK(cudaGraphLaunch(S.pipe_l34_graph[buf][defer_digest ? 1 : 0], S.stream));
    return 0;
}
#if TPOW_PREFINAL_GRAPH
int run_prefinal_pipe_graphed(int buf, unsigned slot, unsigned valid_b, bool record_pre_tail) {
    CK(cudaGraphLaunch(S.prefinal_l12_graph[buf][slot], S.stream));
#if TPOW_LATE_JOIN
    // Pre-L34 tail lock: wakes host right as PreFinal L34 starts (~180 ms before end) so GPU Tail
    // is queued with 0.00 ms bubble while CPU keeps running full 30x16 through PreFinal L34!
    if (record_pre_tail) CK(cudaEventRecord(S.pre_tail_l4, S.stream));
#else
    (void)record_pre_tail;
#endif
    CK(cudaGraphLaunch(S.prefinal_l34_graph[buf][slot], S.stream));
    const unsigned pad_pre = bundle_clear_units(valid_b);
    head_digest_graph_kernel<<<(pad_pre + kDigestUnits - 1u) / kDigestUnits,
                               kDigestThreads, kDigestSmem, S.stream>>>(
        S.d_dig[buf], S.part[0], S.layers[5].b, S.hdig[buf]
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
        , S.head8
#endif
    );
    CK(cudaGetLastError());
    return 0;
}
#endif
#endif

void destroy_grid_graphs() {
    for (auto& ge : S.bundle_graph) {
        if (ge) cudaGraphExecDestroy(ge);
        ge = nullptr;
    }
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
    destroy_pipe_graphs();
#endif
#if TPOW_MM_OVERLAP
    if (S.bundle0_post_graph) cudaGraphExecDestroy(S.bundle0_post_graph);
    S.bundle0_post_graph = nullptr;
    S.has_bundle0_post_graph = false;
#endif
    S.has_grid_graphs = false;
}

template<class Fn>
bool capture_one_graph(cudaGraphExec_t& ge, Fn&& fn) {
    cudaGraph_t graph = nullptr;
    if (cudaStreamBeginCapture(S.stream, cudaStreamCaptureModeThreadLocal) != cudaSuccess) return false;
    bool ok = fn() == 0;
    cudaError_t end = cudaStreamEndCapture(S.stream, &graph);
    ok = ok && end == cudaSuccess && graph &&
         cudaGraphInstantiate(&ge, graph, nullptr, nullptr, 0) == cudaSuccess;
    if (graph) cudaGraphDestroy(graph);
    return ok;
}

void try_capture_grid_graphs() {
    for (int buf = 0; buf < kBuffers; ++buf) {
        if (!capture_one_graph(S.bundle_graph[buf], [&]() { return run_bundle_direct(buf, kBatchUnits); })) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_grid_graphs();
            return;
        }
    }
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
    if (S.use_ugpu_pipe) {
        bool pipe_ok = true;
        const unsigned pad_full = bundle_clear_units(kBatchUnits);
        for (int buf = 0; buf < kBuffers && pipe_ok; ++buf) {
            for (int cp = 0; cp < 2 && pipe_ok; ++cp) {
                pipe_ok = capture_one_graph(S.pipe_l12_graph[buf][cp], [&]() -> int {
                    if (launch_pipe_l12<true>(kPipeMaxSteps, kLayerK, buf, cp != 0)) return -1;
                    if (cp) {
                        CK(cudaMemcpyAsync(S.host_start[buf ^ 1] + 2, S.pipe_sync + kPipeSyncWords,
                                           sizeof(uint32_t), cudaMemcpyDeviceToHost, S.stream));
                    }
                    return 0;
                });
            }
            for (int dd = 0; dd < 2 && pipe_ok; ++dd) {
                pipe_ok = capture_one_graph(S.pipe_l34_graph[buf][dd], [&]() -> int {
                    if (launch_pipe_l34(kPipeMaxSteps, S.part[0], S.use_homed_y2)) return -1;
                    CK(cudaMemcpyAsync(S.host_start[buf], S.pipe_sync + kPipeSyncWords,
                                       kPipeStartWords * sizeof(uint32_t), cudaMemcpyDeviceToHost, S.stream));
                    if (!dd) {
                        head_digest_graph_kernel<<<(pad_full + kDigestUnits - 1u) / kDigestUnits,
                                                   kDigestThreads, kDigestSmem, S.stream>>>(
                            S.d_dig[buf], S.part[0], S.layers[5].b, S.hdig[buf]
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
                            , S.head8
#endif
                        );
                        CK(cudaGetLastError());
                    }
                    return 0;
                });
            }
        }
        if (pipe_ok) {
            S.has_pipe_graphs = true;
#if TPOW_PREFINAL_GRAPH
            if constexpr (kPreSlots >= 1u && kPreGrids < kLayerK) {
                bool pre_ok = true;
                for (int buf = 0; buf < kBuffers && pre_ok; ++buf) {
                    for (unsigned sl = 0u; sl < kPreSlots && pre_ok; ++sl) {
                        const unsigned pg = kPreMinGrids + sl;
                        pre_ok = capture_one_graph(S.prefinal_l12_graph[buf][sl], [&]() -> int {
                            return launch_pipe_l12<true>(264u * pg, pg, buf, false);
                        });
                        if (pre_ok) {
                            pre_ok = capture_one_graph(S.prefinal_l34_graph[buf][sl], [&]() -> int {
                                if (launch_pipe_l34(264u * pg, S.part[0], S.use_homed_y2)) return -1;
                                CK(cudaMemcpyAsync(S.host_start[buf], S.pipe_sync + kPipeSyncWords,
                                                   kPipeStartWords * sizeof(uint32_t), cudaMemcpyDeviceToHost, S.stream));
                                return 0;
                            });
                        }
                    }
                }
                if (pre_ok) {
                    S.has_prefinal_graphs = true;
                } else {
                    (void)cudaStreamSynchronize(S.stream);
                    (void)cudaGetLastError();
                    for (int b = 0; b < kBuffers; ++b) {
                        for (unsigned sl = 0u; sl < kPreSlots; ++sl) {
                            if (S.prefinal_l12_graph[b][sl]) { cudaGraphExecDestroy(S.prefinal_l12_graph[b][sl]); S.prefinal_l12_graph[b][sl] = nullptr; }
                            if (S.prefinal_l34_graph[b][sl]) { cudaGraphExecDestroy(S.prefinal_l34_graph[b][sl]); S.prefinal_l34_graph[b][sl] = nullptr; }
                        }
                    }
                    S.has_prefinal_graphs = false;
                }
            }
#endif
        } else {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            destroy_pipe_graphs();
        }
    }
#endif
#if TPOW_MM_OVERLAP
    if (capture_one_graph(S.bundle0_post_graph, [&]() { return run_bundle_direct(0, kLeadUnits, true, false); })) {
        S.has_bundle0_post_graph = true;
    } else {
        (void)cudaStreamSynchronize(S.stream);
        (void)cudaGetLastError();
        if (S.bundle0_post_graph) cudaGraphExecDestroy(S.bundle0_post_graph);
        S.bundle0_post_graph = nullptr;
        S.has_bundle0_post_graph = false;
    }
#endif
    S.has_grid_graphs = true;
}
#endif

// Generate AMX panels on the auxiliary stream. A half warp writes 16
// neighboring output channels of one 4-byte K group. This second PRG
// pass keeps the main GPU kernels and the non-AMX path unchanged.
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
            uint32_t b=tpow::bswap32(words[i]);
            b*=tpow::Q_MUL;
            bias[counter*8+i]=b;
        }
    }
}

int prepare_host(const SeedWords& sw) {
    for (int l = 0; l < 6; ++l) {
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const unsigned blocks = in * out / 32;
        pack_amx<<<(blocks + out / 8 + 255) / 256, 256, 0, S.aux>>>(
            tpow::make_prg_midstate(sw, tpow::stream_w(l)),
            tpow::make_prg_midstate(sw, tpow::stream_b(l)),
            in / 32, blocks, out,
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
    bool locked = false;
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        locked = false;
        return amx::join();
    }
    unsigned finish_locked() {
        running = false;
        locked = false;
        return amx::finish_locked();
    }
};

int prepare_bundle_input(const SeedWords& sw, const PrgMidstate& xmid, const DigestMidstate& dmid, uint64_t first, unsigned valid_b, int ibuf,
                         cudaStream_t st, bool cross_stream, unsigned zero_units = 0xffffffffu, bool use_pipe = false) {
    const unsigned pad_zero = (zero_units == 0xffffffffu) ? bundle_clear_units(valid_b) : zero_units;
#if TPOW_UGPU_PIPE_ACTIVE && TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    uint32_t packed_u = 0u, regular_u = 0u;
    if (use_pipe) {
        const unsigned vis = online_visits(valid_b);
        const unsigned stp = vis - pipe_side_packets(vis);
        packed_u = (stp >= 4u) ? (stp - 3u) * 48u : 0u;
        regular_u = stp * 48u;
    }
#else
    (void)use_pipe;
#endif
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_DIG_IN_GRAPH && TPOW_H2D_MERGE
    (void)sw;
    S.h_bin[ibuf]->emb = {xmid, first * 32ull, valid_b * 32u};
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    S.h_bin[ibuf]->dig = {dmid, first, valid_b, pad_zero, packed_u, regular_u};
#else
    S.h_bin[ibuf]->dig = {dmid, first, valid_b, pad_zero};
#endif
    CK(cudaMemcpyAsync(S.d_bin[ibuf], S.h_bin[ibuf], sizeof(State::BundleInput),
                       cudaMemcpyHostToDevice, st));
#else
#if TPOW_EMBED_V4
#if TPOW_CUDA_H2D_INPUT
    (void)sw;
    *S.h_x0[ibuf] = {xmid, first * 32ull, valid_b * 32u};
    CK(cudaMemcpyAsync(S.x0[ibuf], S.h_x0[ibuf], sizeof(tpow_embed_v4::EmbedInput),
                       cudaMemcpyHostToDevice, st));
#else
    (void)sw;
    tpow_embed_v4::init_input<<<1, 1, 0, st>>>(
        reinterpret_cast<tpow_embed_v4::EmbedInput*>(S.x0[ibuf]),
        xmid, first * 32ull, valid_b * 32u);
    CK(cudaGetLastError());
#endif
#else
    (void)xmid;
    if (prg_fill(sw, tpow::STREAM_X, first * 32ull, uint64_t(valid_b) * 1024ull, S.x0[ibuf], st)) return -1;
#endif
#if TPOW_DIG_IN_GRAPH
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    *S.h_dig[ibuf] = {dmid, first, valid_b, pad_zero, packed_u, regular_u};
#else
    *S.h_dig[ibuf] = {dmid, first, valid_b, pad_zero};
#endif
    CK(cudaMemcpyAsync(S.d_dig[ibuf], S.h_dig[ibuf], sizeof(DigestInput),
                       cudaMemcpyHostToDevice, st));
#else
    (void)dmid; (void)pad_zero;
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
    (void)packed_u; (void)regular_u;
#endif
#endif
#endif
    if (cross_stream) {
        CK(cudaEventRecord(S.x0_ready[ibuf], st));
        CK(cudaStreamWaitEvent(S.stream, S.x0_ready[ibuf], 0));
    }
    return 0;
}

int run_bundle(int buf, unsigned valid_b, bool record_pre_tail = false) {
#if !TPOW_DIG_IN_GRAPH
#if TPOW_AUX_OVERLAP
    CK(cudaStreamWaitEvent(S.stream, S.part_zeroed[buf], 0));
#else
    CK(cudaMemsetAsync(S.part[buf], 0, size_t(bundle_clear_units(valid_b)) * 2048ull, S.stream));
#endif
#endif
#if TPOW_GRID_GRAPHS
    if (S.has_grid_graphs && valid_b == kBatchUnits && !record_pre_tail) {
        CK(cudaGraphLaunch(S.bundle_graph[buf], S.stream));
        return 0;
    }
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS && TPOW_PREFINAL_GRAPH
    if (S.has_prefinal_graphs && S.use_ugpu_pipe && kPreSlots >= 1u && (valid_b % kGridUnits) == 0u) {
        const unsigned pg = valid_b / kGridUnits;
        if (pg >= kPreMinGrids && pg <= kPreGrids) {
            return run_prefinal_pipe_graphed(buf, pg - kPreMinGrids, valid_b, record_pre_tail);
        }
    }
#endif
#endif
    return run_bundle_direct(buf, valid_b, false, record_pre_tail);
}

int digest_bundle(const DigestMidstate& dmid, uint64_t first, unsigned valid_b, int buf, cudaStream_t st) {
#if TPOW_DIG_IN_GRAPH
    (void)dmid; (void)first; (void)valid_b;
    CK(cudaEventRecord(S.done[buf], st));
#else
    head_digest_kernel<<<(valid_b + kDigestUnits - 1u) / kDigestUnits, kDigestThreads, kDigestSmem, st>>>(
        dmid, first, valid_b, S.part[buf], S.layers[5].b, S.hdig[buf]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.done[buf], st));
#endif
    return 0;
}

#if TPOW_UGPU_LOCAL
__global__ void __launch_bounds__(384) __cluster_dims__(16, 1, 1)
ugpu_topo_main16_k(uint32_t* out_smid, unsigned* bar_cnt, unsigned target) {
    extern __shared__ __align__(1024) unsigned char smem_pad[];
    if (threadIdx.x == 0) {
        smem_pad[0] = 1;
        uint32_t smid = 0;
        asm volatile("mov.u32 %0, %%smid;" : "=r"(smid));
        out_smid[blockIdx.x] = smid;
        atomicAdd(bar_cnt, 1u);
        const unsigned long long t0 = clock64();
        while (atomicAdd(bar_cnt, 0u) < target && (clock64() - t0) < 50000000ull) {}
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

__global__ void __launch_bounds__(384) __cluster_dims__(8, 1, 1)
ugpu_topo_mid8_k(uint32_t* out_smid, unsigned* bar_cnt, unsigned target) {
    extern __shared__ __align__(1024) unsigned char smem_pad[];
    if (threadIdx.x == 0) {
        smem_pad[0] = 1;
        uint32_t smid = 0;
        asm volatile("mov.u32 %0, %%smid;" : "=r"(smid));
        out_smid[kMainBlocks + blockIdx.x] = smid;
        atomicAdd(bar_cnt, 1u);
        const unsigned long long t0 = clock64();
        while (atomicAdd(bar_cnt, 0u) < target && (clock64() - t0) < 50000000ull) {}
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
ugpu_topo_side2_k(uint32_t* out_smid, unsigned* bar_cnt, unsigned target) {
    extern __shared__ __align__(1024) unsigned char smem_pad[];
    if (threadIdx.x == 0) {
        smem_pad[0] = 1;
        uint32_t smid = 0;
        asm volatile("mov.u32 %0, %%smid;" : "=r"(smid));
        out_smid[kMainBlocks + kMidBlocks + blockIdx.x] = smid;
        atomicAdd(bar_cnt, 1u);
        const unsigned long long t0 = clock64();
        while (atomicAdd(bar_cnt, 0u) < target && (clock64() - t0) < 50000000ull) {}
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

__global__ void __launch_bounds__(256)
ugpu_init_probe_k(uint32_t* __restrict__ probe_buf, uint32_t n_lines) {
    const uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n_lines) {
        // Full-period Hull-Dobell LCG modulo 2^16 (a = 25173 == 1 mod 4, c = 13849 odd):
        // single 65,536-line (8 MiB) pointer-chase cycle defeating L1/L2 stride prefetchers.
        const uint32_t next_line = (25173u * i + 13849u) & (n_lines - 1u);
        probe_buf[i * 32u] = next_line * 32u;
    }
}

__global__ void __launch_bounds__(256)
ugpu_flush_l2_k(const uint4* __restrict__ thrash_buf, size_t thrash_vec_cnt, uint32_t* sink) {
    uint32_t acc = 0;
    const size_t idx0 = size_t(blockIdx.x) * blockDim.x + threadIdx.x;
    const size_t stride = size_t(gridDim.x) * blockDim.x;
    for (size_t i = idx0; i < thrash_vec_cnt; i += stride) {
        uint4 v;
        asm volatile("ld.global.ca.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(thrash_buf + i));
        acc ^= v.x;
    }
    if (acc == 0xdeadbeefu) *sink = acc;
}

__global__ void __launch_bounds__(128, 1)
ugpu_warm_sm_k(const uint4* __restrict__ probe4, uint32_t n4, uint32_t target_sm,
               unsigned* entered_flag, uint32_t* sink) {
    extern __shared__ unsigned char force_1cta_smem[];
    if (threadIdx.x == 0) force_1cta_smem[0] = 1;
    uint32_t smid = 0;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(smid));
    if (smid != target_sm) {
        if (threadIdx.x == 0) {
            const unsigned long long t0 = clock64();
            while (atomicAdd(entered_flag, 0u) == 0u && (clock64() - t0) < 20000000ull) {}
        }
        return;
    }
    if (threadIdx.x == 0) atomicExch(entered_flag, 1u);
    __syncthreads();
    uint32_t acc = 0;
    for (uint32_t i = threadIdx.x; i < n4; i += blockDim.x) {
        uint4 v;
        asm volatile("ld.global.ca.v4.u32 {%0,%1,%2,%3}, [%4];"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(probe4 + i));
        acc ^= v.x;
    }
    if (acc == 0xdeadbeefu) *sink = acc;
}

__device__ __forceinline__ unsigned long long ugpu_globaltimer_ns() {
    unsigned long long t;
    asm volatile("mov.u64 %0, %%globaltimer;" : "=l"(t));
    return t;
}

__global__ void __launch_bounds__(32, 1)
ugpu_chase_sm_k(const uint32_t* __restrict__ probe_buf, uint32_t target_sm,
                unsigned* entered_flag, unsigned long long* out_ns, uint32_t* sink) {
    extern __shared__ unsigned char force_1cta_smem[];
    if (threadIdx.x == 0) force_1cta_smem[0] = 1;
    uint32_t smid = 0;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(smid));
    if (smid != target_sm) {
        if (threadIdx.x == 0) {
            const unsigned long long t0 = ugpu_globaltimer_ns();
            while (atomicAdd(entered_flag, 0u) == 0u && (ugpu_globaltimer_ns() - t0) < 20000000ull) {}
        }
        return;
    }
    if (threadIdx.x == 0) {
        atomicExch(entered_flag, 1u);
        uint32_t cur = 0;
        for (int k = 0; k < 32; ++k)
            asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(probe_buf + cur));
        const unsigned long long t0 = ugpu_globaltimer_ns();
        #pragma unroll 1
        for (int k = 0; k < 2048; ++k)
            asm volatile("ld.global.cg.u32 %0, [%1];" : "=r"(cur) : "l"(probe_buf + cur));
        const unsigned long long t1 = ugpu_globaltimer_ns();
        *out_ns = (t1 - t0);
        if (cur == 0xdeadbeefu) *sink = cur;
    }
}

#if TPOW_UGPU_PIPE_ACTIVE
__device__ __forceinline__ unsigned weight_latency_nvl(const unsigned* p) {
    unsigned cycles;
    asm volatile("{ .reg .b32 a,b,val; .reg .pred nz;\n"
                 "mov.u32 b, 0; mov.u32 a, %%clock;\n"
                 "ld.global.cg.u32 val, [%1]; setp.ne.u32 nz, val, 0;\n"
                 "@nz mov.u32 b, %%clock; sub.u32 %0,b,a; }"
                 : "=r"(cycles) : "l"(p) : "memory");
    return cycles;
}

// Probe 16 x 2 MiB pages of S.raw_w under H100 NVL's 60 MiB L2 hash mask 0x0ab000
// (bit12 ^ bit13 ^ bit15 ^ bit17 ^ bit19 -> pos_mask = 0x2au).
struct WeightProbeNvl { unsigned sm; int delta[16]; };
__global__ void __launch_bounds__(32, 1)
sample_weights_nvl(const unsigned* __restrict__ p, WeightProbeNvl* __restrict__ samples) {
    extern __shared__ unsigned char pad[];
    if (threadIdx.x) return;
    reinterpret_cast<volatile unsigned char*>(pad)[0] = 1;
    auto& out = samples[blockIdx.x];
    unsigned sm;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(sm));
    out.sm = sm;
    #pragma unroll 1
    for (unsigned k = 0; k < 16u; ++k) {
        const unsigned page = (k + blockIdx.x) & 15u;
        int delta = 0;
        #pragma unroll 1
        for (unsigned j = 0; j < 16u; ++j) {
            const unsigned pos = (j * 47u + 13u * blockIdx.x) & 127u;
            const unsigned* q = p + (page << 19) + (pos << 12) + (blockIdx.x & 63u) * 32u;
            const unsigned first = (blockIdx.x + j) & 1u;
            const unsigned x = weight_latency_nvl(q + (first << 11));
            const unsigned y = weight_latency_nvl(q + ((first ^ 1u) << 11));
            if (x > 0u && y > 0u && x < 2000u && y < 2000u) {
                const unsigned swap = first ^ ((blockIdx.x >> 5) & 1u) ^ (__popc(pos & 0x2au) & 1u);
                delta += swap ? (int(x) - int(y)) : (int(y) - int(x));
            }
        }
        out.delta[page] = delta;
    }
}

unsigned weight_order_nvl(const WeightProbeNvl* samples, unsigned n_samples,
                          const uint32_t* ids, const uint8_t* map) {
    int total[16]{};
    for (unsigned b = 0; b < n_samples; ++b) {
        for (unsigned r = 0; r < kMainBlocks; ++r) {
            if (ids[r] != samples[b].sm) continue;
            const int sign = map[r / 16u] < 4u ? 1 : -1;
            for (unsigned i = 0; i < 16u; ++i) total[i] += sign * samples[b].delta[i];
            break;
        }
    }
    unsigned order = 0u;
    for (unsigned i = 0; i < 16u; ++i)
        if (total[i] < 0) order |= 1u << i;
    return order;
}
#endif

// Dynamically discover GH100's split-uGPU (2 x 30 MiB L2) cluster partition in < 4 ms during tpow_init.
// Co-locates logical bands 0..1 (4 clusters) on the remote uGPU and bands 2..3 (3 clusters + Mid + Side)
// on Mid's local uGPU, eliminating cross-uGPU L2 X-bar traffic for Band 1 & Band 3 X activations and L4 UBLKREDs.
void discover_ugpu_cluster_map(int8_t* probe_arena) {
    if (!S.use_cluster16 || TPOW_SIDE_TOPO != 2 || !probe_arena) return;
    int sm_count = 0, concurrent = 0;
    if (cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0) != cudaSuccess ||
        cudaDeviceGetAttribute(&concurrent, cudaDevAttrConcurrentKernels, 0) != cudaSuccess ||
        !concurrent || sm_count < int(kMainBlocks + kMidBlocks + kSideBlocks)) {
        (void)cudaGetLastError();
        return;
    }

    if (cudaFuncSetAttribute(ugpu_topo_main16_k, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_topo_main16_k, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_topo_mid8_k, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_topo_side2_k, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_warm_sm_k, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess ||
        cudaFuncSetAttribute(ugpu_chase_sm_k, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    int occ_warm = 0, occ_chase = 0;
    if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&occ_warm, ugpu_warm_sm_k, 128, 131072) != cudaSuccess ||
        cudaOccupancyMaxActiveBlocksPerMultiprocessor(&occ_chase, ugpu_chase_sm_k, 32, 131072) != cudaSuccess ||
        occ_warm != 1 || occ_chase != 1) {
        (void)cudaGetLastError();
        return;
    }

    constexpr size_t kThrashBytes = 192ull << 20;
    constexpr uint32_t kProbeLines = 65536u;
    constexpr uint32_t kProbeWords = kProbeLines * 32u;
    auto* d_thrash = reinterpret_cast<uint4*>(probe_arena);
    auto* d_probe = reinterpret_cast<uint32_t*>(probe_arena + kThrashBytes);
    auto* scratch = reinterpret_cast<unsigned char*>(probe_arena + (208ull << 20));
    auto* d_smids = reinterpret_cast<uint32_t*>(scratch);
    auto* d_bar = reinterpret_cast<unsigned*>(scratch + 1024);
    auto* d_entered = reinterpret_cast<unsigned*>(scratch + 1028);
    auto* d_sink = reinterpret_cast<uint32_t*>(scratch + 1032);
    auto* d_cyc = reinterpret_cast<unsigned long long*>(scratch + 1040);

    constexpr unsigned kTotalCtas = kMainBlocks + kMidBlocks + kSideBlocks;
    for (int wave = 0; wave < 2; ++wave) {
        if (cudaMemsetAsync(d_bar, 0, sizeof(unsigned), S.stream) != cudaSuccess) { (void)cudaGetLastError(); return; }
        (void)cudaEventRecord(S.input_ready, S.stream);
        (void)cudaStreamWaitEvent(S.side, S.input_ready, 0);
        (void)cudaStreamWaitEvent(S.side_mid, S.input_ready, 0);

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
        if (cudaLaunchKernelEx(&cfg, ugpu_topo_main16_k, d_smids, d_bar, kTotalCtas) != cudaSuccess) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaGetLastError();
            return;
        }
        (void)cudaStreamWaitEvent(S.side_mid, S.launched, 0);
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
        if (cudaLaunchKernelEx(&mcfg, ugpu_topo_mid8_k, d_smids, d_bar, kTotalCtas) != cudaSuccess) {
            (void)cudaStreamSynchronize(S.stream);
            (void)cudaStreamSynchronize(S.side_mid);
            (void)cudaGetLastError();
            return;
        }
        (void)cudaEventRecord(S.mid_done, S.side_mid);
        (void)cudaStreamWaitEvent(S.side, S.mid_launched, 0);
        ugpu_topo_side2_k<<<kSideBlocks, 384, kSmem, S.side>>>(d_smids, d_bar, kTotalCtas);
        (void)cudaEventRecord(S.side_done, S.side);
        (void)cudaStreamWaitEvent(S.stream, S.mid_done, 0);
        (void)cudaStreamWaitEvent(S.stream, S.side_done, 0);
    }
    if (cudaStreamSynchronize(S.stream) != cudaSuccess) { (void)cudaGetLastError(); return; }

    unsigned h_bar = 0;
    uint32_t h_smids[kTotalCtas] = {};
    if (cudaMemcpy(&h_bar, d_bar, sizeof(unsigned), cudaMemcpyDeviceToHost) != cudaSuccess ||
        h_bar != kTotalCtas ||
        cudaMemcpy(h_smids, d_smids, sizeof(h_smids), cudaMemcpyDeviceToHost) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }

    // Each CTA takes a full SM. Reuse in this probe invalidates the sampled
    // placement. SM identifiers may be sparse, even on a full device.
    for (unsigned i = 0; i < kTotalCtas; ++i)
        for (unsigned j = 0; j < i; ++j)
            if (h_smids[i] == h_smids[j]) return;

    // The placement probe scans the eviction buffer and entire probe vectors.
    constexpr size_t probe_bytes = kThrashBytes + sizeof(uint32_t) * kProbeWords;
    static_assert(probe_bytes <= (208ull << 20));
    if (cudaMemsetAsync(d_thrash, 0, probe_bytes, S.stream) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    ugpu_init_probe_k<<<(kProbeLines + 255u) / 256u, 256, 0, S.stream>>>(d_probe, kProbeLines);
    const uint32_t mid_sm = h_smids[kMainBlocks];
    static_assert(kMainBlocks / 16u == 7u);
    double lat[7] = {};
    int ord[7] = {0, 1, 2, 3, 4, 5, 6};

    for (unsigned c = 0; c < 7u; ++c) {
        const uint32_t test_sm = h_smids[c * 16u];
        ugpu_flush_l2_k<<<512, 256, 0, S.stream>>>(d_thrash, kThrashBytes / sizeof(uint4), d_sink);
        (void)cudaMemsetAsync(d_entered, 0, sizeof(unsigned), S.stream);
        ugpu_warm_sm_k<<<sm_count, 128, 131072, S.stream>>>(
            reinterpret_cast<const uint4*>(d_probe), kProbeWords / 4u, mid_sm, d_entered, d_sink);
        (void)cudaMemsetAsync(d_entered, 0, sizeof(unsigned), S.stream);
        (void)cudaMemsetAsync(d_cyc, 0, sizeof(unsigned long long), S.stream);
        ugpu_chase_sm_k<<<sm_count, 32, 131072, S.stream>>>(d_probe, test_sm, d_entered, d_cyc, d_sink);
        if (cudaStreamSynchronize(S.stream) != cudaSuccess) { (void)cudaGetLastError(); return; }
        unsigned long long cyc = 0;
        if (cudaMemcpy(&cyc, d_cyc, sizeof(unsigned long long), cudaMemcpyDeviceToHost) != cudaSuccess || cyc == 0ull) {
            (void)cudaGetLastError();
            return;
        }
        lat[c] = double(cyc) / 2048.0;
    }

    for (int i = 1; i < 7; ++i) {
        int key = ord[i];
        int j = i - 1;
        while (j >= 0 && lat[ord[j]] > lat[key]) {
            ord[j + 1] = ord[j];
            --j;
        }
        ord[j + 1] = key;
    }
    if ((lat[ord[3]] - lat[ord[2]]) < 25.0) return;

    int u3[3] = {ord[0], ord[1], ord[2]};
    int u4[4] = {ord[3], ord[4], ord[5], ord[6]};
    for (int i = 0; i < 2; ++i)
        for (int j = i + 1; j < 3; ++j)
            if (u3[i] > u3[j]) { int t = u3[i]; u3[i] = u3[j]; u3[j] = t; }
    for (int i = 0; i < 3; ++i)
        for (int j = i + 1; j < 4; ++j)
            if (u4[i] > u4[j]) { int t = u4[i]; u4[i] = u4[j]; u4[j] = t; }

    uint8_t h_map[8] = {0, 1, 2, 3, 4, 5, 6, 7};
    unsigned mask = 0u;
    for (int k = 0; k < 4; ++k) { h_map[u4[k]] = uint8_t(k);     mask |= (1u << uint8_t(k)); }
    for (int k = 0; k < 3; ++k) { h_map[u3[k]] = uint8_t(4 + k); mask |= (1u << uint8_t(4 + k)); }
    if (mask != 0x7fu) return;

    if (cudaMemcpyToSymbol(c_ugpu_main_lcid, h_map, sizeof(h_map)) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
#if TPOW_UGPU_PIPE_ACTIVE
    for (unsigned i = 0; i < kTotalCtas; ++i) S.ugpu_smids[i] = h_smids[i];
    for (unsigned i = 0; i < 8u; ++i) S.ugpu_map[i] = h_map[i];
    S.use_ugpu_pipe = false;
    if (S.pipe_kernels_ready) {
        static_assert(kSideBlocks / 2u == 6u);
        double slat[6] = {};
        bool side_ok = true;
        for (unsigned s = 0; s < 6u; ++s) {
            const uint32_t test_sm = h_smids[kMainBlocks + kMidBlocks + s * 2u];
            ugpu_flush_l2_k<<<512, 256, 0, S.stream>>>(d_thrash, kThrashBytes / sizeof(uint4), d_sink);
            (void)cudaMemsetAsync(d_entered, 0, sizeof(unsigned), S.stream);
            ugpu_warm_sm_k<<<sm_count, 128, 131072, S.stream>>>(
                reinterpret_cast<const uint4*>(d_probe), kProbeWords / 4u, mid_sm, d_entered, d_sink);
            (void)cudaMemsetAsync(d_entered, 0, sizeof(unsigned), S.stream);
            (void)cudaMemsetAsync(d_cyc, 0, sizeof(unsigned long long), S.stream);
            ugpu_chase_sm_k<<<sm_count, 32, 131072, S.stream>>>(d_probe, test_sm, d_entered, d_cyc, d_sink);
            if (cudaStreamSynchronize(S.stream) != cudaSuccess) { (void)cudaGetLastError(); side_ok = false; break; }
            unsigned long long cyc = 0;
            if (cudaMemcpy(&cyc, d_cyc, sizeof(unsigned long long), cudaMemcpyDeviceToHost) != cudaSuccess || cyc == 0ull) {
                (void)cudaGetLastError();
                side_ok = false;
                break;
            }
            slat[s] = double(cyc) / 2048.0;
        }
        const double thresh = 0.5 * (lat[ord[2]] + lat[ord[3]]);
        int side_b[6], side_a[6], nb = 0, na = 0;
        if (side_ok) {
            for (int s = 0; s < 6; ++s) {
                if (slat[s] < thresh - 12.5) side_b[nb++] = s;
                else if (slat[s] > thresh + 12.5) side_a[na++] = s;
                else { side_ok = false; break; }
            }
        }
        uint8_t h_side_role[8] = {0, 1, 2, 3, 4, 5, 0, 0};
        if (side_ok && nb == 5 && na == 1) {
            for (int k = 0; k < 4; ++k) h_side_role[side_b[k]] = uint8_t(k);
            h_side_role[side_b[4]] = 4u;
            h_side_role[side_a[0]] = 5u;
            if (cudaMemcpyToSymbol(c_ugpu_side_role, h_side_role, sizeof(h_side_role)) == cudaSuccess) {
                const unsigned n_probe_sms = (unsigned(sm_count) < 256u) ? unsigned(sm_count) : 256u;
                auto* d_sample = reinterpret_cast<WeightProbeNvl*>(scratch + 4096);
                WeightProbeNvl samples[256];
                static_assert(sizeof(samples) < (1u << 20));
                if (((reinterpret_cast<uintptr_t>(S.raw_w) & ((1ull << 21) - 1ull)) != 0ull) ||
                    cudaFuncSetAttribute(sample_weights_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess ||
                    cudaMemsetAsync(S.raw_w, 0x5b, 32ull << 21, S.stream) != cudaSuccess) {
                    (void)cudaGetLastError();
                    return;
                }
                ugpu_flush_l2_k<<<512, 256, 0, S.stream>>>(d_thrash, kThrashBytes / sizeof(uint4), d_sink);
                sample_weights_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
                    reinterpret_cast<const unsigned*>(S.raw_w), d_sample);
                if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
                    cudaMemcpy(samples, d_sample, n_probe_sms * sizeof(WeightProbeNvl), cudaMemcpyDeviceToHost) != cudaSuccess) {
                    (void)cudaGetLastError();
                    return;
                }
                const unsigned front_order = weight_order_nvl(samples, n_probe_sms, h_smids, h_map) & 65535u;
                if (cudaMemcpyToSymbol(kFrontWeightPhase, &front_order, sizeof(front_order)) != cudaSuccess) {
                    (void)cudaGetLastError();
                    return;
                }
#if TPOW_BACK_NVL5D
                ugpu_flush_l2_k<<<512, 256, 0, S.stream>>>(d_thrash, kThrashBytes / sizeof(uint4), d_sink);
                sample_weights_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
                    reinterpret_cast<const unsigned*>(S.raw_w + (32ull << 20)), d_sample);
                if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
                    cudaMemcpy(samples, d_sample, n_probe_sms * sizeof(WeightProbeNvl), cudaMemcpyDeviceToHost) != cudaSuccess) {
                    (void)cudaGetLastError();
                    return;
                }
                const unsigned back_order = weight_order_nvl(samples, n_probe_sms, h_smids, h_map) & 65535u;
                if (cudaMemcpyToSymbol(kBackWeightPhase, &back_order, sizeof(back_order)) != cudaSuccess) {
                    (void)cudaGetLastError();
                    return;
                }
#endif
#if defined(TPOW_DEBUG_UGPU) && TPOW_DEBUG_UGPU
                std::fprintf(stderr, "[ugpu-w12] front_phase=0x%04x raw_w=%p\n", front_order, (void*)S.raw_w);
#endif
                S.use_ugpu_pipe = true;
            } else {
                (void)cudaGetLastError();
            }
        }
#if defined(TPOW_DEBUG_UGPU) && TPOW_DEBUG_UGPU
        std::fprintf(stderr,
                     "[ugpu-pipe] pipe=%d nb=%d na=%d thresh=%.1f side_role=[%u,%u,%u,%u,%u,%u] slat=[%.1f,%.1f,%.1f,%.1f,%.1f,%.1f]\n",
                     int(S.use_ugpu_pipe), nb, na, thresh,
                     h_side_role[0], h_side_role[1], h_side_role[2], h_side_role[3], h_side_role[4], h_side_role[5],
                     slat[0], slat[1], slat[2], slat[3], slat[4], slat[5]);
#endif
    }
#endif
#if defined(TPOW_DEBUG_UGPU) && TPOW_DEBUG_UGPU
    std::fprintf(stderr, "[ugpu] mid_sm=%u gap=%.1f cyc map=[%u,%u,%u,%u,%u,%u,%u] lat=[%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f]\n",
                 mid_sm, lat[ord[3]] - lat[ord[2]],
                 h_map[0], h_map[1], h_map[2], h_map[3], h_map[4], h_map[5], h_map[6],
                 lat[0], lat[1], lat[2], lat[3], lat[4], lat[5], lat[6]);
#endif
}

#if TPOW_UGPU_PIPE_ACTIVE && TPOW_HOMED_Y2
// Initialize 1,024 probe words (pos=0..7, first=0..1, sub=0..63) per 2 MiB page with evict-first stores.
__global__ void __launch_bounds__(256)
init_home_probe_k(uint32_t* __restrict__ base) {
    const size_t page_off = size_t(blockIdx.x) << 19u;
    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
    #pragma unroll
    for (unsigned k = 0u; k < 4u; ++k) {
        const unsigned idx = threadIdx.x + k * 256u;
        const unsigned pos = idx >> 7u;
        const unsigned first = (idx >> 6u) & 1u;
        const unsigned sub = idx & 63u;
        const unsigned off = (pos << 12u) | (first << 11u) | (sub << 5u);
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.u32 [%0], %1, %2;"
                     :: "l"(base + page_off + off), "r"(0x5b5b5b5bu), "l"(ef_pol) : "memory");
    }
}

// Probe all 2 MiB pages of the VMM Y2 arena under H100 NVL 0x0ab000 L2 partition parity.
// Pass 0 probes pos in {0..3}; Pass 1 probes disjoint pos in {4..7}.
// Accumulates signed ub_delta = ub_sign * (lat(p=1) - lat(p=0)) so ub_delta < 0 => uGPU_B home bit is 1.
__global__ void __launch_bounds__(32, 1)
sample_home_pages_nvl(const unsigned* __restrict__ base, const int* __restrict__ sm_sign,
                      unsigned n_pages, unsigned pass,
                      int* __restrict__ page_delta, unsigned* __restrict__ page_votes) {
    extern __shared__ unsigned char pad[];
    if (threadIdx.x) return;
    reinterpret_cast<volatile unsigned char*>(pad)[0] = 1;
    unsigned sm;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(sm));
    if (sm >= 256u) return;
    const int sgn = sm_sign[sm];
    if (sgn == 0) return;
    const unsigned sub = blockIdx.x & 63u;
    const unsigned pos_base = (pass & 1u) << 2u;
    const unsigned first = (blockIdx.x ^ pass) & 1u;
    #pragma unroll 1
    for (unsigned k = 0u; k < n_pages; ++k) {
        const unsigned page = (k + blockIdx.x * 257u) % n_pages;
        const unsigned pos = pos_base | ((blockIdx.x * 13u + page * 7u) & 3u);
        const unsigned* q = base + (size_t(page) << 19u) + (pos << 12u) + (sub << 5u);
        const unsigned x = weight_latency_nvl(q + (first << 11u));
        const unsigned y = weight_latency_nvl(q + ((first ^ 1u) << 11u));
        if (x > 0u && y > 0u && x < 2000u && y < 2000u) {
            const unsigned swap = first ^ ((sub >> 5u) & 1u) ^ ((pos >> 1u) & 1u);
            const int d = swap ? (int(x) - int(y)) : (int(y) - int(x));
            atomicAdd(page_delta + page, sgn * d);
            atomicAdd(page_votes + page, 1u);
        }
    }
}

// Group kHomeHandles handles (64-bit uGPU_B parity pattern each) into kHomeGroups groups of 6,
// matching identical patterns first and greedily minimizing Hamming distance on remainders.
void group_home_handles(const uint64_t* pat, unsigned n_handles,
                        unsigned (*out_groups)[6], uint32_t* out_phase_words, unsigned n_phase_words) {
    const unsigned n_groups = n_handles / 6u;
    bool used[kHomeHandles]{};
    unsigned g_idx = 0u;
    // Phase 1: exact 64-bit pattern matches.
    for (unsigned i = 0u; i < n_handles && g_idx < n_groups; ++i) {
        if (used[i]) continue;
        unsigned members[6];
        unsigned cnt = 0u;
        for (unsigned j = i; j < n_handles && cnt < 6u; ++j) {
            if (!used[j] && pat[j] == pat[i]) members[cnt++] = j;
        }
        if (cnt == 6u) {
            for (unsigned m = 0u; m < 6u; ++m) {
                used[members[m]] = true;
                out_groups[g_idx][m] = members[m];
            }
            ++g_idx;
        }
    }
    // Phase 2: greedy minimum-Hamming fallback for remaining handles.
    for (unsigned i = 0u; i < n_handles && g_idx < n_groups; ++i) {
        if (used[i]) continue;
        used[i] = true;
        out_groups[g_idx][0] = i;
        for (unsigned m = 1u; m < 6u; ++m) {
            unsigned best_j = n_handles, best_d = 65u;
            for (unsigned j = 0u; j < n_handles; ++j) {
                if (used[j]) continue;
                const unsigned d = unsigned(__builtin_popcountll(pat[j] ^ pat[i]));
                if (d < best_d) { best_d = d; best_j = j; }
            }
            used[best_j] = true;
            out_groups[g_idx][m] = best_j;
        }
        ++g_idx;
    }
    for (unsigned w = 0u; w < n_phase_words; ++w) out_phase_words[w] = 0u;
    for (unsigned g = 0u; g < n_groups; ++g) {
        for (unsigned pg = 0u; pg < kHomeRun; ++pg) {
            unsigned ones = 0u;
            for (unsigned m = 0u; m < 6u; ++m)
                ones += unsigned((pat[out_groups[g][m]] >> pg) & 1ull);
            if (ones >= 3u) {
                const unsigned bit = g * kHomeRun + pg;
                out_phase_words[bit >> 5u] |= (1u << (bit & 31u));
            }
        }
    }
}

void init_homed_y2(std::chrono::steady_clock::time_point t_init_start) {
    S.use_homed_y2 = false;
    auto elapsed_s = [&]() -> double {
        return std::chrono::duration<double>(std::chrono::steady_clock::now() - t_init_start).count();
    };
    if (elapsed_s() >= 12.0) return;

    int sm_count = 0;
    if (cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0) != cudaSuccess ||
        sm_count < int(kPipeBlocks)) {
        (void)cudaGetLastError();
        return;
    }
    if (cudaFuncSetAttribute(sample_home_pages_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    int probe_occ = 0;
    if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&probe_occ, sample_home_pages_nvl, 32, 131072) != cudaSuccess || probe_occ != 1) {
        (void)cudaGetLastError();
        return;
    }
    size_t free_b = 0, total_b = 0;
    if (cudaMemGetInfo(&free_b, &total_b) != cudaSuccess ||
        free_b < kHomeTotalBytes + (2ull << 30)) {
        (void)cudaGetLastError();
        return;
    }

    auto load_drv = [](const char* name) -> void* {
        void* fn = nullptr;
        cudaDriverEntryPointQueryResult st = cudaDriverEntryPointSymbolNotFound;
        if (cudaGetDriverEntryPointByVersion(name, &fn, 12000, cudaEnableDefault, &st) != cudaSuccess ||
            !fn || st != cudaDriverEntryPointSuccess) return nullptr;
        return fn;
    };
    auto pDevGet  = reinterpret_cast<PFN_cuDeviceGet_v2000>(load_drv("cuDeviceGet"));
    auto pDevAttr = reinterpret_cast<PFN_cuDeviceGetAttribute_v2000>(load_drv("cuDeviceGetAttribute"));
    auto pGetGran = reinterpret_cast<PFN_cuMemGetAllocationGranularity_v10020>(load_drv("cuMemGetAllocationGranularity"));
    auto pReserve = reinterpret_cast<PFN_cuMemAddressReserve_v10020>(load_drv("cuMemAddressReserve"));
    auto pCreate  = reinterpret_cast<PFN_cuMemCreate_v10020>(load_drv("cuMemCreate"));
    auto pMap     = reinterpret_cast<PFN_cuMemMap_v10020>(load_drv("cuMemMap"));
    auto pAccess  = reinterpret_cast<PFN_cuMemSetAccess_v10020>(load_drv("cuMemSetAccess"));
    auto pUnmap   = reinterpret_cast<PFN_cuMemUnmap_v10020>(load_drv("cuMemUnmap"));
    auto pRelease = reinterpret_cast<PFN_cuMemRelease_v10020>(load_drv("cuMemRelease"));
    auto pFreeVA  = reinterpret_cast<PFN_cuMemAddressFree_v10020>(load_drv("cuMemAddressFree"));
    if (!pDevGet || !pDevAttr || !pGetGran || !pReserve || !pCreate || !pMap || !pAccess || !pUnmap || !pRelease || !pFreeVA) {
        (void)cudaGetLastError();
        return;
    }
    CUdevice cu_dev = 0;
    int vmm_ok = 0;
    if (pDevGet(&cu_dev, 0) != CUDA_SUCCESS ||
        pDevAttr(&vmm_ok, CU_DEVICE_ATTRIBUTE_VIRTUAL_MEMORY_MANAGEMENT_SUPPORTED, cu_dev) != CUDA_SUCCESS ||
        !vmm_ok) {
        return;
    }

    CUmemAllocationProp prop{};
    prop.type = CU_MEM_ALLOCATION_TYPE_PINNED;
    prop.location.type = CU_MEM_LOCATION_TYPE_DEVICE;
    prop.location.id = 0;
    size_t gran = 0;
    if (pGetGran(&gran, &prop, CU_MEM_ALLOC_GRANULARITY_MINIMUM) != CUDA_SUCCESS ||
        gran == 0u || (kHomeHandleBytes % gran) != 0u || ((1ull << 21) % gran) != 0u) {
        return;
    }

    if (cudaFuncSetAttribute(sample_home_pages_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    int occ = 0;
    if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&occ, sample_home_pages_nvl, 32, 131072) != cudaSuccess || occ != 1) {
        (void)cudaGetLastError();
        return;
    }

    constexpr unsigned kHomePages = kHomeHandles * kHomeRun;
    CUdeviceptr vmm_va = 0;
    CUmemGenericAllocationHandle handles[kHomeHandles]{};
    unsigned n_created = 0u, n_mapped = 0u;
    void* probe_mem = nullptr;
    auto cleanup = [&](bool keep_vmm) {
        if (probe_mem) { (void)cudaFree(probe_mem); probe_mem = nullptr; }
        if (!keep_vmm) {
            for (unsigned i = 0u; i < n_mapped; ++i)
                (void)pUnmap(vmm_va + size_t(i) * kHomeHandleBytes, kHomeHandleBytes);
            n_mapped = 0u;
            for (unsigned i = 0u; i < n_created; ++i)
                (void)pRelease(handles[i]);
            n_created = 0u;
            if (vmm_va) { (void)pFreeVA(vmm_va, kHomeTotalBytes); vmm_va = 0; }
        }
        (void)cudaGetLastError();
    };

    if (pReserve(&vmm_va, kHomeTotalBytes, kHomeHandleBytes, 0, 0) != CUDA_SUCCESS || !vmm_va) {
        cleanup(false);
        return;
    }
    for (unsigned i = 0u; i < kHomeHandles; ++i) {
        if (((i & 15u) == 0u) && elapsed_s() >= 12.0) { cleanup(false); return; }
        if (pCreate(&handles[i], kHomeHandleBytes, &prop, 0) != CUDA_SUCCESS) { cleanup(false); return; }
        ++n_created;
    }
    for (unsigned i = 0u; i < kHomeHandles; ++i) {
        if (pMap(vmm_va + size_t(i) * kHomeHandleBytes, kHomeHandleBytes, 0, handles[i], 0) != CUDA_SUCCESS) {
            cleanup(false);
            return;
        }
        ++n_mapped;
    }
    CUmemAccessDesc access{};
    access.location.type = CU_MEM_LOCATION_TYPE_DEVICE;
    access.location.id = 0;
    access.flags = CU_MEM_ACCESS_FLAGS_PROT_READWRITE;
    if (pAccess(vmm_va, kHomeTotalBytes, &access, 1) != CUDA_SUCCESS) { cleanup(false); return; }

    const size_t probe_bytes = 256u * sizeof(int) + kHomePages * (sizeof(int) + sizeof(unsigned));
    if (cudaMalloc(&probe_mem, probe_bytes) != cudaSuccess) { cleanup(false); return; }
    int* d_sm_sign = static_cast<int*>(probe_mem);
    int* d_delta = d_sm_sign + 256;
    unsigned* d_votes = reinterpret_cast<unsigned*>(d_delta + kHomePages);

    int h_sm_sign[256]{};
    for (unsigned r = 0u; r < kMainBlocks; ++r) {
        const unsigned sm = S.ugpu_smids[r];
        if (sm < 256u) h_sm_sign[sm] = (S.ugpu_map[r / 16u] < 4u) ? -1 : 1;
    }
    for (unsigned r = kMainBlocks; r < kMainBlocks + kMidBlocks; ++r) {
        const unsigned sm = S.ugpu_smids[r];
        if (sm < 256u) h_sm_sign[sm] = 1;
    }
    if (cudaMemcpyAsync(d_sm_sign, h_sm_sign, sizeof(h_sm_sign), cudaMemcpyHostToDevice, S.stream) != cudaSuccess) {
        cleanup(false);
        return;
    }

    const unsigned n_probe_sms = (unsigned(sm_count) < 256u) ? unsigned(sm_count) : 256u;
    init_home_probe_k<<<kHomePages, 256, 0, S.stream>>>(reinterpret_cast<uint32_t*>(vmm_va));
    if (cudaGetLastError() != cudaSuccess ||
        cudaMemsetAsync(d_delta, 0, kHomePages * sizeof(int), S.stream) != cudaSuccess ||
        cudaMemsetAsync(d_votes, 0, kHomePages * sizeof(unsigned), S.stream) != cudaSuccess) {
        cleanup(false);
        return;
    }
    sample_home_pages_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
        reinterpret_cast<const unsigned*>(vmm_va), d_sm_sign, kHomePages, 0u, d_delta, d_votes);
    if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess) {
        cleanup(false);
        return;
    }

    static int h_delta[kHomePages];
    static unsigned h_votes[kHomePages];
    if (cudaMemcpy(h_delta, d_delta, kHomePages * sizeof(int), cudaMemcpyDeviceToHost) != cudaSuccess ||
        cudaMemcpy(h_votes, d_votes, kHomePages * sizeof(unsigned), cudaMemcpyDeviceToHost) != cudaSuccess) {
        cleanup(false);
        return;
    }
    for (unsigned p = 0u; p < kHomePages; ++p) {
        if (h_votes[p] < 16u) { cleanup(false); return; }
    }
    uint64_t pat[kHomeHandles]{};
    for (unsigned h = 0u; h < kHomeHandles; ++h) {
        uint64_t bits = 0ull;
        for (unsigned pg = 0u; pg < kHomeRun; ++pg) {
            if (h_delta[h * kHomeRun + pg] < 0) bits |= (1ull << pg);
        }
        pat[h] = bits;
    }

    unsigned groups[kHomeGroups][6]{};
    uint32_t h_phase[kHomePhaseWords]{};
    group_home_handles(pat, kHomeHandles, groups, h_phase, kHomePhaseWords);

    if (elapsed_s() >= 12.0) { cleanup(false); return; }
    // Remap handles into matched 6-handle groups.
    for (unsigned i = 0u; i < n_mapped; ++i) {
        if (pUnmap(vmm_va + size_t(i) * kHomeHandleBytes, kHomeHandleBytes) != CUDA_SUCCESS) {
            cleanup(false);
            return;
        }
    }
    n_mapped = 0u;
    for (unsigned g = 0u; g < kHomeGroups; ++g) {
        for (unsigned m = 0u; m < 6u; ++m) {
            const unsigned slot = g * 6u + m;
            if (pMap(vmm_va + size_t(slot) * kHomeHandleBytes, kHomeHandleBytes, 0,
                     handles[groups[g][m]], 0) != CUDA_SUCCESS) {
                cleanup(false);
                return;
            }
            ++n_mapped;
        }
    }
    if (pAccess(vmm_va, kHomeTotalBytes, &access, 1) != CUDA_SUCCESS) { cleanup(false); return; }

    // Independent second verification pass on disjoint probe lines (pos=4..7).
    if (cudaMemsetAsync(d_delta, 0, kHomePages * sizeof(int), S.stream) != cudaSuccess ||
        cudaMemsetAsync(d_votes, 0, kHomePages * sizeof(unsigned), S.stream) != cudaSuccess) {
        cleanup(false);
        return;
    }
    sample_home_pages_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
        reinterpret_cast<const unsigned*>(vmm_va), d_sm_sign, kHomePages, 1u, d_delta, d_votes);
    if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
        cudaMemcpy(h_delta, d_delta, kHomePages * sizeof(int), cudaMemcpyDeviceToHost) != cudaSuccess ||
        cudaMemcpy(h_votes, d_votes, kHomePages * sizeof(unsigned), cudaMemcpyDeviceToHost) != cudaSuccess) {
        cleanup(false);
        return;
    }
    unsigned agree = 0u;
    for (unsigned g = 0u; g < kHomeGroups; ++g) {
        for (unsigned pg = 0u; pg < kHomeRun; ++pg) {
            const unsigned bit = g * kHomeRun + pg;
            const unsigned want = (h_phase[bit >> 5u] >> (bit & 31u)) & 1u;
            for (unsigned m = 0u; m < 6u; ++m) {
                const unsigned p = (g * 6u + m) * kHomeRun + pg;
                if (h_votes[p] < 16u) { cleanup(false); return; }
                const unsigned obs = (h_delta[p] < 0) ? 1u : 0u;
                if (obs == want) ++agree;
            }
        }
    }
    if (agree * 10u < kHomePages * 9u || elapsed_s() >= 12.0) {
        cleanup(false);
        return;
    }

    int8_t* vmm_ptr = reinterpret_cast<int8_t*>(vmm_va);
    if (cudaMemcpyToSymbol(c_home_phase, h_phase, sizeof(h_phase)) != cudaSuccess ||
        !encode_x_home_3d(&S.x_home3, vmm_ptr, 3u) ||
        !encode_x_home_3d(&S.x_home6, vmm_ptr, 6u)) {
        cleanup(false);
        return;
    }
    S.act[0] = vmm_ptr;
    S.use_homed_y2 = true;
    cleanup(true);
#if defined(TPOW_DEBUG_UGPU) && TPOW_DEBUG_UGPU
    std::fprintf(stderr, "[ugpu-home] Y2 homed OK: agree=%u/%u (%.2f%%) elapsed=%.3fs\n",
                 agree, kHomePages, 100.0 * double(agree) / double(kHomePages), elapsed_s());
#endif
}
#if TPOW_X_TMA128 && (TPOW_NEAR_X1 || TPOW_NEAR_Y1)
// Probe 19 x 2 MiB pages of S.near_ring for L2 partition parity (2 independent passes).
// Pages 0..7 hold X1 homed to uGPU_A (L1 readers); pages 8..18 hold Y1 homed to uGPU_B (L2 readers).
void init_near_xy1(std::chrono::steady_clock::time_point t_init_start) {
    S.use_near_xy1 = false;
    if (!S.use_ugpu_pipe) return;
    auto elapsed_s = [&]() -> double {
        return std::chrono::duration<double>(std::chrono::steady_clock::now() - t_init_start).count();
    };
    if (elapsed_s() >= 12.0) return;

    int sm_count = 0;
    if (cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0) != cudaSuccess ||
        sm_count < int(kPipeBlocks)) {
        (void)cudaGetLastError();
        return;
    }
    if (cudaFuncSetAttribute(sample_home_pages_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    int probe_occ = 0;
    if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&probe_occ, sample_home_pages_nvl, 32, 131072) != cudaSuccess || probe_occ != 1) {
        (void)cudaGetLastError();
        return;
    }
    if (cudaMalloc(&S.near_ring_raw, (size_t(kNearTotalPages) + 1ull) << 21u) != cudaSuccess || !S.near_ring_raw) {
        (void)cudaGetLastError();
        return;
    }
    const uintptr_t p_al = (reinterpret_cast<uintptr_t>(S.near_ring_raw) + (2ull << 20) - 1ull) & ~((2ull << 20) - 1ull);
    S.near_ring = reinterpret_cast<int8_t*>(p_al);

    void* probe_mem = nullptr;
    const size_t probe_bytes = 256u * sizeof(int) + size_t(kNearTotalPages) * (sizeof(int) + sizeof(unsigned));
    if (cudaMalloc(&probe_mem, probe_bytes) != cudaSuccess || !probe_mem) {
        (void)cudaGetLastError();
        return;
    }
    int* d_sm_sign = static_cast<int*>(probe_mem);
    int* d_delta = d_sm_sign + 256;
    unsigned* d_votes = reinterpret_cast<unsigned*>(d_delta + kNearTotalPages);

    int h_sm_sign[256]{};
    for (unsigned r = 0u; r < kMainBlocks; ++r) {
        const unsigned sm = S.ugpu_smids[r];
        if (sm < 256u) h_sm_sign[sm] = (S.ugpu_map[r / 16u] < 4u) ? -1 : 1;
    }
    for (unsigned r = kMainBlocks; r < kMainBlocks + kMidBlocks; ++r) {
        const unsigned sm = S.ugpu_smids[r];
        if (sm < 256u) h_sm_sign[sm] = 1;
    }
    bool ok = cudaMemcpyAsync(d_sm_sign, h_sm_sign, sizeof(h_sm_sign), cudaMemcpyHostToDevice, S.stream) == cudaSuccess;
    const unsigned n_probe_sms = (unsigned(sm_count) < 256u) ? unsigned(sm_count) : 256u;
    int h_d0[kNearTotalPages]{}, h_d1[kNearTotalPages]{};
    unsigned h_v0[kNearTotalPages]{}, h_v1[kNearTotalPages]{};
    if (ok) {
        init_home_probe_k<<<kNearTotalPages, 256, 0, S.stream>>>(reinterpret_cast<uint32_t*>(S.near_ring));
        ok = (cudaGetLastError() == cudaSuccess);
    }
    for (unsigned pass = 0u; pass < 2u && ok; ++pass) {
        ok = cudaMemsetAsync(d_delta, 0, kNearTotalPages * sizeof(int), S.stream) == cudaSuccess &&
             cudaMemsetAsync(d_votes, 0, kNearTotalPages * sizeof(unsigned), S.stream) == cudaSuccess;
        if (!ok) break;
        sample_home_pages_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
            reinterpret_cast<const unsigned*>(S.near_ring), d_sm_sign, kNearTotalPages, pass, d_delta, d_votes);
        ok = cudaGetLastError() == cudaSuccess && cudaStreamSynchronize(S.stream) == cudaSuccess &&
             cudaMemcpy(pass == 0u ? h_d0 : h_d1, d_delta, kNearTotalPages * sizeof(int), cudaMemcpyDeviceToHost) == cudaSuccess &&
             cudaMemcpy(pass == 0u ? h_v0 : h_v1, d_votes, kNearTotalPages * sizeof(unsigned), cudaMemcpyDeviceToHost) == cudaSuccess;
    }
    (void)cudaFree(probe_mem);
    if (!ok) { (void)cudaGetLastError(); return; }

    unsigned agree = 0u;
    uint8_t p0_is_uB[kNearTotalPages]{};
    for (unsigned pg = 0u; pg < kNearTotalPages; ++pg) {
        if (h_v0[pg] < 16u || h_v1[pg] < 16u) return;
        const int s0 = (h_d0[pg] > 0) ? 1 : (h_d0[pg] < 0 ? -1 : 0);
        const int s1 = (h_d1[pg] > 0) ? 1 : (h_d1[pg] < 0 ? -1 : 0);
        if (s0 != 0 && s0 == s1) ++agree;
        p0_is_uB[pg] = ((h_d0[pg] + h_d1[pg]) > 0) ? 1u : 0u;
    }
    if (agree * 10u < kNearTotalPages * 9u) return;

    // Build X1 sector table (pages 0..7, target = uGPU_A -> sector parity 0).
    uint16_t h_x1_sec[64]{};
    for (unsigned idx = 0u; idx < 64u; ++idx) {
        const unsigned pg = idx >> 3u;
        const unsigned sidx = idx & 7u;
        const unsigned flip = (unsigned(p0_is_uB[pg]) ^ unsigned(__builtin_popcount(sidx & 5u) & 1)) & 1u;
        const unsigned off = flip ? 12u : 4u;
        h_x1_sec[idx] = uint16_t((pg << 9u) + (sidx << 5u) + off);
    }
    if (cudaMemcpyToSymbol(tpow_embed_v4::c_near_x1_sec, h_x1_sec, sizeof(h_x1_sec)) != cudaSuccess ||
        !encode_x_near_3d(&S.x_near_12k, S.near_ring, 9u)) {
        (void)cudaGetLastError();
        return;
    }
#if TPOW_NEAR_Y1
    // Build Y1 sector table (pages 8..18, target = uGPU_B -> sector parity 1).
    uint16_t h_y1_sec[88]{};
    for (unsigned idx = 0u; idx < 88u; ++idx) {
        const unsigned pg = kNearX1Pages + (idx >> 3u);
        const unsigned sidx = idx & 7u;
        const unsigned flip = (unsigned(p0_is_uB[pg]) ^ unsigned(__builtin_popcount(sidx & 5u) & 1)) & 1u;
        const unsigned off = flip ? 4u : 12u;
        h_y1_sec[idx] = uint16_t((pg << 9u) + (sidx << 5u) + off);
    }
    if (cudaMemcpyToSymbol(c_near_y1_sec, h_y1_sec, sizeof(h_y1_sec)) != cudaSuccess ||
        !encode_x_near_3d(&S.x_near_24k, S.near_ring, 18u)) {
        (void)cudaGetLastError();
        return;
    }
#endif
    S.use_near_xy1 = true;
#if defined(TPOW_DEBUG_UGPU) && TPOW_DEBUG_UGPU
    std::fprintf(stderr, "[ugpu-near-xy1] OK: agree=%u/%u elapsed=%.3fs\n",
                 agree, kNearTotalPages, elapsed_s());
#endif
}
#endif

#if TPOW_PART_HOME_ACTIVE
// Probe 2 MiB pages of S.part[0] for uGPU_A L2 partition parity (2 independent passes, >= 90% agreement).
// Packs 966 bits into tpow_part_home::c_bits so all L4 REDG.E.ADD.64 + DeferredDigest stay 100% local on uGPU_A!
void init_part_home(std::chrono::steady_clock::time_point t_init_start) {
    if (!S.use_ugpu_pipe || !S.part[0]) return;
    auto elapsed_s = [&]() -> double {
        return std::chrono::duration<double>(std::chrono::steady_clock::now() - t_init_start).count();
    };
    if (elapsed_s() >= 12.0) return;
    if ((reinterpret_cast<uintptr_t>(S.part[0]) & ((2ull << 20) - 1ull)) != 0ull) return;
    int sm_count = 0;
    if (cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0) != cudaSuccess ||
        sm_count < int(kPipeBlocks)) {
        (void)cudaGetLastError();
        return;
    }
    if (cudaFuncSetAttribute(sample_home_pages_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    int probe_occ = 0;
    if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&probe_occ, sample_home_pages_nvl, 32, 131072) != cudaSuccess || probe_occ != 1) {
        (void)cudaGetLastError();
        return;
    }
    if (cudaFuncSetAttribute(sample_home_pages_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess) {
        (void)cudaGetLastError();
        return;
    }
    int occ = 0;
    if (cudaOccupancyMaxActiveBlocksPerMultiprocessor(&occ, sample_home_pages_nvl, 32, 131072) != cudaSuccess || occ != 1) {
        (void)cudaGetLastError();
        return;
    }
    void* probe_mem = nullptr;
    const size_t probe_bytes = 256u * sizeof(int) + size_t(kPartHomePages) * (sizeof(int) + sizeof(unsigned));
    if (cudaMalloc(&probe_mem, probe_bytes) != cudaSuccess) { (void)cudaGetLastError(); return; }
    auto cleanup = [&]() {
        if (probe_mem) { (void)cudaFree(probe_mem); probe_mem = nullptr; }
        (void)cudaGetLastError();
    };
    int* d_sm_sign = static_cast<int*>(probe_mem);
    int* d_delta = d_sm_sign + 256;
    unsigned* d_votes = reinterpret_cast<unsigned*>(d_delta + kPartHomePages);
    int h_sm_sign[256]{};
    for (unsigned r = 0u; r < kMainBlocks; ++r) {
        const unsigned sm = S.ugpu_smids[r];
        if (sm < 256u) h_sm_sign[sm] = (S.ugpu_map[r / 16u] < 4u) ? -1 : 1;
    }
    for (unsigned r = kMainBlocks; r < kMainBlocks + kMidBlocks; ++r) {
        const unsigned sm = S.ugpu_smids[r];
        if (sm < 256u) h_sm_sign[sm] = 1;
    }
    if (cudaMemcpyAsync(d_sm_sign, h_sm_sign, sizeof(h_sm_sign), cudaMemcpyHostToDevice, S.stream) != cudaSuccess) {
        cleanup(); return;
    }
    const unsigned n_probe_sms = (unsigned(sm_count) < 256u) ? unsigned(sm_count) : 256u;
    init_home_probe_k<<<kPartHomePages, 256, 0, S.stream>>>(S.part[0]);
    static int h_d0[kPartHomePages], h_d1[kPartHomePages];
    static unsigned h_v0[kPartHomePages], h_v1[kPartHomePages];
    for (unsigned pass = 0u; pass < 2u; ++pass) {
        if (cudaMemsetAsync(d_delta, 0, kPartHomePages * sizeof(int), S.stream) != cudaSuccess ||
            cudaMemsetAsync(d_votes, 0, kPartHomePages * sizeof(unsigned), S.stream) != cudaSuccess) {
            cleanup(); return;
        }
        sample_home_pages_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
            reinterpret_cast<const unsigned*>(S.part[0]), d_sm_sign, kPartHomePages, pass, d_delta, d_votes);
        if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
            cudaMemcpy(pass == 0u ? h_d0 : h_d1, d_delta, kPartHomePages * sizeof(int), cudaMemcpyDeviceToHost) != cudaSuccess ||
            cudaMemcpy(pass == 0u ? h_v0 : h_v1, d_votes, kPartHomePages * sizeof(unsigned), cudaMemcpyDeviceToHost) != cudaSuccess) {
            cleanup(); return;
        }
    }
    unsigned agree = 0u;
    uint32_t h_bits[32]{};
    for (unsigned pg = 0u; pg < kPartHomePages; ++pg) {
        if (h_v0[pg] < 16u || h_v1[pg] < 16u) { cleanup(); return; }
        // h_delta > 0 <=> pbit==1 is remote to uGPU_B <=> local to uGPU_A!
        const unsigned b0 = (h_d0[pg] > 0) ? 1u : 0u;
        const unsigned b1 = (h_d1[pg] > 0) ? 1u : 0u;
        if (b0 == b1) ++agree;
        if (b0) h_bits[pg >> 5u] |= (1u << (pg & 31u));
    }
    if (agree * 10u >= kPartHomePages * 9u) {
        (void)cudaMemcpyToSymbol(tpow_part_home::c_bits, h_bits, sizeof(h_bits));
    }
    (void)cudaMemsetAsync(S.part[0], 0, kPartHomeAllocBytes, S.stream);
    cleanup();
}
#endif
#endif
#endif

static inline uint64_t host_mono_ns() {
    return uint64_t(std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count());
}

static inline cudaError_t sync_event_fast(cudaEvent_t ev, uint64_t max_spin_ns) {
    const uint64_t t0 = host_mono_ns();
    for (;;) {
        const cudaError_t q = cudaEventQuery(ev);
        if (q == cudaSuccess) return cudaSuccess;
        if (q != cudaErrorNotReady) return q;
        if (host_mono_ns() - t0 >= max_spin_ns) return cudaEventSynchronize(ev);
#if defined(__x86_64__) || defined(_M_X64)
        for (int k = 0; k < 16; ++k) asm volatile("pause" ::: "memory");
#endif
    }
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    const auto t_init_start = std::chrono::steady_clock::now();
    (void)t_init_start;
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    CK(cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync));
    CK(cudaSetDevice(0));
    int least_prio = 0, greatest_prio = 0;
    CK(cudaDeviceGetStreamPriorityRange(&least_prio, &greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.stream, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.side, cudaStreamNonBlocking, greatest_prio));
    CK(cudaStreamCreateWithPriority(&S.aux, cudaStreamNonBlocking, least_prio));
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT
    CK(cudaStreamCreateWithPriority(&S.h2d, cudaStreamNonBlocking, greatest_prio));
#endif

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        if (l >= 1 && l <= 4) {
            if (l == 1) CK(cudaMalloc(&S.weight_store, size_t(4) * 4096u * 4096u));
            L.w = S.weight_store + size_t(l - 1) * 4096u * 4096u;
        } else {
            CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        }
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
    CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
#if TPOW_PARC4 >= 2
    CK(cudaMalloc(&S.dist, size_t((TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE) ? 7 : 4) * 4096 * 4096 * sizeof(uint8_t)));
    CK(cudaMalloc(&S.pc4_ws, sizeof(tpow_parc4::Workspace)));
    CK(cudaFuncSetAttribute(tpow_parc4::bmma_dist_128x128_and_4096,
                            cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_parc4::kBmma128AndSmem));
#elif TPOW_PARC4 == 1
    CK(cudaMalloc(&S.dist, size_t(8) * 2048 * 2048 * sizeof(uint8_t)));
    CK(cudaMalloc(&S.pc4_ws, sizeof(tpow_parc4::Workspace)));
#elif TPOW_QUAD_4096 == 1
    CK(cudaMalloc(&S.dist, size_t(8) * 2048 * 2048 * sizeof(uint8_t)));
#elif TPOW_QUAD_4096 == 2
    CK(cudaMalloc(&S.dist, size_t(4) * 4096 * 4096 * sizeof(uint8_t)));
#if !TPOW_SILICON_PERM
    CK(cudaFuncSetAttribute(bmma_dist_128x128_4096, cudaFuncAttributeMaxDynamicSharedMemorySize, kBmma128Smem));
#endif
#else
    CK(cudaMalloc(&S.dist, size_t(16) * 1024 * 1024 * sizeof(uint8_t)));
#endif
    CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
#if TPOW_W0_PERM_ACTIVE
    CK(cudaMalloc(&S.raw_w0, 4096u * 64u));
    CK(cudaMalloc(&S.raw_b0, 4096u * sizeof(uint32_t)));
    CK(cudaMalloc(&S.dist_w0, size_t(4096 / TPOW_W0_PERM) * size_t(TPOW_W0_PERM) * size_t(TPOW_W0_PERM)));
    CK(cudaMalloc(&S.perm_w0, 4096u * sizeof(uint16_t)));
    CK(cudaMalloc(&S.w0_pc4_ws, sizeof(tpow_parc4::Workspace)));
    CK(cudaMalloc(&S.col_popc_w1, 4096u * sizeof(uint16_t)));
    CK(cudaEventCreateWithFlags(&S.w0_start, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.w0_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.w1_raw_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.w0_perm_done, cudaEventDisableTiming));
#endif
#if TPOW_BMMA_AND
    CK(cudaMalloc(&S.row_popc, size_t((TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE) ? 7 : 4) * 4096 * sizeof(uint16_t)));
#endif
#if TPOW_DIG_IN_GRAPH
    CK(cudaFuncSetAttribute(head_digest_graph_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
#else
    CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
#endif
    for (int buf = 0; buf < kBuffers; ++buf) {
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_DIG_IN_GRAPH && TPOW_H2D_MERGE
        CK(cudaMalloc(&S.d_bin[buf], sizeof(State::BundleInput)));
        CK(cudaMallocHost(&S.h_bin[buf], sizeof(State::BundleInput)));
        S.x0[buf] = reinterpret_cast<int8_t*>(&S.d_bin[buf]->emb);
        S.h_x0[buf] = &S.h_bin[buf]->emb;
        S.d_dig[buf] = &S.d_bin[buf]->dig;
        S.h_dig[buf] = &S.h_bin[buf]->dig;
#else
#if TPOW_EMBED_V4
        CK(cudaMalloc(&S.x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
#if TPOW_CUDA_H2D_INPUT
        CK(cudaMallocHost(&S.h_x0[buf], sizeof(tpow_embed_v4::EmbedInput)));
#endif
#else
        CK(cudaMalloc(&S.x0[buf], size_t(kBatchUnits) * 1024ull));
#endif
#if TPOW_DIG_IN_GRAPH
        CK(cudaMalloc(&S.d_dig[buf], sizeof(DigestInput)));
        CK(cudaMallocHost(&S.h_dig[buf], sizeof(DigestInput)));
#endif
#endif
        CK(cudaEventCreateWithFlags(&S.x0_ready[buf], cudaEventDisableTiming));
#if TPOW_DIG_IN_GRAPH
#if TPOW_PART_HOME_ACTIVE
        if (buf == 0) {
            CK(cudaMalloc(&S.part_raw, kPartHomeAllocBytes + (2ull << 20)));
            const uintptr_t p_al = (reinterpret_cast<uintptr_t>(S.part_raw) + (2ull << 20) - 1ull) & ~((2ull << 20) - 1ull);
            S.part[0] = reinterpret_cast<uint32_t*>(p_al);
        }
#else
        if (buf == 0) CK(cudaMalloc(&S.part[0], size_t(kBatchUnits) * 2048ull));
#endif
#else
        CK(cudaMalloc(&S.part[buf], size_t(kBatchUnits) * 2048ull));
#endif
        CK(cudaMallocHost(&S.hdig[buf], size_t(kBatchUnits) * 16ull));
        CK(cudaEventCreateWithFlags(&S.done[buf], cudaEventDisableTiming | cudaEventBlockingSync));
#if TPOW_UGPU_PIPE_ACTIVE
        CK(cudaMallocHost(&S.host_start[buf], (kPipeStartWords + 1u) * sizeof(uint32_t)));
        S.host_start[buf][0] = S.host_start[buf][1] = S.host_start[buf][2] = kPipeBlocks;
#endif
#if TPOW_AUX_OVERLAP
        CK(cudaEventCreateWithFlags(&S.part_zeroed[buf], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.partials_ready[buf], cudaEventDisableTiming));
#endif
    }
    CK(cudaMalloc(&S.w5p, size_t(128) * 4 * 32 * sizeof(uint2)));
#if !TPOW_ACT_RING9
    CK(cudaMalloc(&S.act[0], size_t(kLayerK) * kGridActBytes));
    CK(cudaMalloc(&S.act[1], size_t(kLayerK) * kGridActBytes));
#else
    S.act[0] = nullptr;
    S.act[1] = nullptr;
#endif
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamCreateWithPriority(&S.side_mid, cudaStreamNonBlocking, greatest_prio));
    CK(cudaEventCreateWithFlags(&S.mid_launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.mid_done, cudaEventDisableTiming));
#endif
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));
#if TPOW_MM_OVERLAP
    CK(cudaEventCreateWithFlags(&S.bmma_done, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.model_ready, cudaEventDisableTiming));
#endif
#if TPOW_LATE_JOIN
    CK(cudaEventCreateWithFlags(&S.pre_tail_l4, cudaEventDisableTiming | cudaEventBlockingSync));
#endif

    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM, kMidN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kMidM, kMidN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kSideM, kSideN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<false, kMidM, kMidN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<true, kMidM, kMidN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<true, kMainM, kMainN>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, kMainM, kMainN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, kMainM, kMainN, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<true, kMainM, kMainN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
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
            num_clusters >= (kMainBlocks / 16)) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif
#if TPOW_UGPU_PIPE_ACTIVE
    S.use_ugpu_pipe = false;
    S.use_homed_y2 = false;
    S.use_near_xy1 = false;
    S.pipe_kernels_ready = false;
    S.homed_kernels_ready = false;
    S.near_kernels_ready = false;
    if (S.use_cluster16) {
        if (cudaMalloc(&S.pipe_ring, kPipeRingMainBytes + kPipeRingSupBytes) == cudaSuccess &&
            cudaMalloc(&S.pipe_sync, (kPipeSyncWords + kPipeStartWords) * sizeof(uint32_t)) == cudaSuccess &&
            cudaMalloc(&S.pipe_y3_sync, kPipeY3SyncWords * sizeof(uint32_t)) == cudaSuccess
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
            && cudaMalloc(&S.head8, size_t(kBatchUnits) * 512ull) == cudaSuccess
#endif
        ) {
            bool attrs_ok =
                encode_nvl_weights_5d(&S.front_weights.both, S.raw_w, 2u) &&
#if TPOW_BACK_NVL5D
                encode_nvl_weights_5d(&S.back_weights.both, S.raw_w + (32ull << 20), 2u) &&
                encode_nvl_weights_5d(&S.back_weights.half, S.raw_w + (32ull << 20), 1u) &&
#elif TPOW_LINEAR_BACK_2D
                encode_linear_back_2d(&S.w34_map, S.layers[3].w, S.layers[4].w) &&
#endif
#if TPOW_X_TMA128
                encode_x_tma128(&S.x_ring, S.pipe_ring, kPipeRingMainBytes + kPipeRingSupBytes) &&
#endif
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, true, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMidM, kMidN, true, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_front_side<false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, false, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMidM, kMidN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kSideM, kSideN, false, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess;
            if (attrs_ok) {
                cudaLaunchConfig_t pcfg{};
                pcfg.gridDim = kMainBlocks;
                pcfg.blockDim = 384;
                pcfg.dynamicSmemBytes = kSmem;
                cudaLaunchAttribute pattr{};
                pattr.id = cudaLaunchAttributeClusterDimension;
                pattr.val.clusterDim = {16, 1, 1};
                pcfg.attrs = &pattr;
                pcfg.numAttrs = 1;
                int ncl = 0;
                attrs_ok = cudaOccupancyMaxActiveClusters(&ncl, hidden_pipe_l12<kMainM, kMainN, false, false>, &pcfg) == cudaSuccess &&
                           ncl >= (kMainBlocks / 16) &&
                           cudaOccupancyMaxActiveClusters(&ncl, hidden_pipe_l12<kMainM, kMainN, true, false>, &pcfg) == cudaSuccess &&
                           ncl >= (kMainBlocks / 16);
                if (attrs_ok) {
                    cudaLaunchConfig_t cfg_side = pcfg;
                    cudaLaunchAttribute side_attr = pattr;
                    side_attr.val.clusterDim = {2, 1, 1};
                    cfg_side.gridDim = kSideBlocks;
                    cfg_side.attrs = &side_attr;
                    attrs_ok = cudaOccupancyMaxActiveClusters(&ncl, hidden_pipe_front_side<false>, &cfg_side) == cudaSuccess &&
                               ncl >= (kSideBlocks / 2);
                }
#if TPOW_UGPU_PIPE >= 2
                constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
                if (attrs_ok) {
                    attrs_ok =
                        cudaFuncSetAttribute(hidden_pipe_l34<kMainM, kMainN, kSwap, false>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMainM, kMainN, kSwap, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMidM, kMidN, kSwap, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kSideM, kSideN, kSwap, false>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess;
                }
                if (attrs_ok) {
                    int ncl34 = 0;
                    attrs_ok = cudaOccupancyMaxActiveClusters(&ncl34, hidden_pipe_l34<kMainM, kMainN, kSwap, false>, &pcfg) == cudaSuccess &&
                               ncl34 >= (kMainBlocks / 16);
                }
#if TPOW_HOMED_Y2
                if (attrs_ok) {
                    bool homed_ok =
                        cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, true, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, true, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l12<kMidM, kMidN, true, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_front_side<true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMainM, kMainN, kSwap, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMainM, kMainN, kSwap, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMidM, kMidN, kSwap, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kSideM, kSideN, kSwap, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess;
                    if (homed_ok) {
                        int ncl_h = 0;
                        cudaLaunchConfig_t cfg_side = pcfg;
                        cudaLaunchAttribute side_attr = pattr;
                        side_attr.val.clusterDim = {2, 1, 1};
                        cfg_side.gridDim = kSideBlocks;
                        cfg_side.attrs = &side_attr;
                        homed_ok = cudaOccupancyMaxActiveClusters(&ncl_h, hidden_pipe_l12<kMainM, kMainN, true, true>, &pcfg) == cudaSuccess &&
                                   ncl_h >= (kMainBlocks / 16) &&
                                   cudaOccupancyMaxActiveClusters(&ncl_h, hidden_pipe_front_side<true>, &cfg_side) == cudaSuccess &&
                                   ncl_h >= (kSideBlocks / 2) &&
                                   cudaOccupancyMaxActiveClusters(&ncl_h, hidden_pipe_l34<kMainM, kMainN, kSwap, true>, &pcfg) == cudaSuccess &&
                                   ncl_h >= (kMainBlocks / 16);
                    }
                    S.homed_kernels_ready = homed_ok;
                    (void)cudaGetLastError();
                }
#endif
#endif
            }
            S.pipe_kernels_ready = attrs_ok;
        }
        (void)cudaGetLastError();
    }
#endif
#if TPOW_UGPU_LOCAL
    if (S.use_cluster16) {
        int8_t* tmp_probe = nullptr;
        if (cudaMalloc(&tmp_probe, 216ull << 20) == cudaSuccess && tmp_probe) {
            discover_ugpu_cluster_map(tmp_probe);
            (void)cudaFree(tmp_probe);
        } else {
            (void)cudaGetLastError();
        }
    }
#endif
#if TPOW_ACT_RING9
#if TPOW_UGPU_PIPE_ACTIVE && TPOW_HOMED_Y2
#if TPOW_PART_HOME_ACTIVE
    if (S.use_ugpu_pipe) {
        init_part_home(t_init_start);
    }
#endif
    if (S.use_ugpu_pipe && S.homed_kernels_ready) {
#if TPOW_X_TMA128 && (TPOW_NEAR_X1 || TPOW_NEAR_Y1)
        init_near_xy1(t_init_start);
        if (S.use_near_xy1) {
            init_homed_y2(t_init_start);
        }
#else
        init_homed_y2(t_init_start);
#endif
    }
#endif
    if (!S.act[0]) {
        CK(cudaMalloc(&S.act[0], size_t(kLayerK + 1u) * kGridActBytes));
    }
#endif
#if TPOW_UGPU_PIPE_ACTIVE
    if (S.use_ugpu_pipe) {
        PipeCtx h_pipe{};
        h_pipe.act0          = S.act[0];
        h_pipe.w1            = S.layers[1].w;
        h_pipe.b1            = S.layers[1].b;
        h_pipe.w2            = S.layers[2].w;
        h_pipe.b2            = S.layers[2].b;
        h_pipe.w3            = S.layers[3].w;
        h_pipe.b3            = S.layers[3].b;
        h_pipe.w4            = S.layers[4].w;
        h_pipe.b4            = S.layers[4].b;
        h_pipe.b5            = S.layers[5].b;
        h_pipe.w5p           = S.w5p;
#if TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
        h_pipe.head8         = S.head8;
#endif
        h_pipe.ring_main     = S.pipe_ring;
        h_pipe.ring_sup      = S.pipe_ring + kPipeRingMainBytes;
        h_pipe.near_ring     = S.near_ring;
        h_pipe.prod_done     = S.pipe_sync;
        h_pipe.cons_done     = S.pipe_sync + size_t(kPipeRowStride) * 4ull;
        h_pipe.sup_prod_done = S.pipe_sync + size_t(kPipeRowStride) * 8ull;
        h_pipe.sup_cons_done = h_pipe.sup_prod_done + kPipeSupWords;
        h_pipe.y3_prod       = S.pipe_y3_sync;
        h_pipe.y3_sup_prod   = S.pipe_y3_sync + size_t(kY3CounterStride) * 4ull;
        h_pipe.y3_sup_cons   = h_pipe.y3_sup_prod + kPipeY3SupWords;
        bool ctx_ok =
#if TPOW_X_TMA128
            encode_x_tma128(&S.x_pages, S.act[0], size_t(kLayerK + 1u) * kGridActBytes) &&
#endif
            cudaMemcpyToSymbol(c_pipe, &h_pipe, sizeof(h_pipe)) == cudaSuccess;
        if (!ctx_ok) {
            S.use_ugpu_pipe = false;
            S.use_homed_y2 = false;
            (void)cudaGetLastError();
        }
    }
#endif

    // Warm up kernels and produce reference digests for host-tail verification with a disposable seed.
    // A failed 16-block launch falls back to the portable 8-block cluster.
#if TPOW_EMBED_V4
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
        for (int buf = 0; buf < kBuffers; ++buf) {
            if (S.embed_op[buf].init(int(kLayerK * kRows), int(kBatchUnits * 16u), S.x0[buf], S.layers[0].w,
                                    S.layers[0].b, S.act[0], sm_count) != 0) return -1;
        }
    }
#endif
#if TPOW_PAR32_PERSIST_ACTIVE
    {
        int sm_count = 132;
        (void)cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0);
#if TPOW_PAR32_PARC4_ACTIVE
        S.par32_all4_ok = tpow_parc4::query_par32_parc4_ok<35, 31, 34, 24, 11, 3, 11, 4, 7>(sm_count, 4);
        S.par32_two_ok  = tpow_parc4::query_par32_parc4_ok<35, 31, 34, 24, 11, 3, 11, 4, 7>(sm_count, 2);
        S.par32_one_ok  = tpow_parc4::query_par32_parc4_ok<35, 31, 34, 24, 11, 3, 11, 4, 7>(sm_count, 1);
        S.p1234_all4_ok = true;
        S.p1234_one_ok  = true;
#elif TPOW_PAR32_QB8_ACTIVE
        S.par32_all4_ok = tpow_parc4::query_par32_qb8_pot_ok<TPOW_QB8_W01, TPOW_QB8_W12, TPOW_QB8_W23, TPOW_QB8_W30, TPOW_QB8_WR1, TPOW_QB8_WID, TPOW_QB8_POT_NUM>(sm_count, 4);
        S.par32_two_ok  = tpow_parc4::query_par32_qb8_pot_ok<TPOW_QB8_W01, TPOW_QB8_W12, TPOW_QB8_W23, TPOW_QB8_W30, TPOW_QB8_WR1, TPOW_QB8_WID, TPOW_QB8_POT_NUM>(sm_count, 2);
        S.par32_one_ok  = tpow_parc4::query_par32_qb8_pot_ok<TPOW_QB8_W01, TPOW_QB8_W12, TPOW_QB8_W23, TPOW_QB8_W30, TPOW_QB8_WR1, TPOW_QB8_WID, TPOW_QB8_POT_NUM>(sm_count, 1);
#else
        S.par32_all4_ok = tpow_parc4::query_par32_fast668_ok(sm_count, 4);
        S.par32_two_ok  = tpow_parc4::query_par32_fast668_ok(sm_count, 2);
        S.par32_one_ok  = tpow_parc4::query_par32_fast668_ok(sm_count, 1);
#endif
    }
#endif
    constexpr unsigned kWarmUnits = (TPOW_FAST_WARMUP && TPOW_EMBED_V4) ? 792u : kGridUnits;
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    if (prepare_bundle_input(sw, xmid, dmid, 0, kWarmUnits, 0, S.stream, false)) return -1;
    CK(cudaMemsetAsync(S.part[0], 0, tpow_part_home::clear_bytes(kBatchUnits), S.stream));
    if (run_bundle_direct(0, kWarmUnits) != 0 ||
        cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
#if TPOW_UGPU_PIPE_ACTIVE
        S.use_ugpu_pipe = false;
        S.use_homed_y2 = false;
#endif
        if (prepare_bundle_input(sw, xmid, dmid, 0, kWarmUnits, 0, S.stream, false) ||
            cudaMemsetAsync(S.part[0], 0, tpow_part_home::clear_bytes(kBatchUnits), S.stream) != cudaSuccess ||
            run_bundle_direct(0, kWarmUnits)) return -1;
    }
    if (digest_bundle(dmid, 0, kWarmUnits, 0, S.stream)) return -1;
#if TPOW_DIG_IN_GRAPH
    CK(cudaMemsetAsync(S.part[0], 0, tpow_part_home::clear_bytes(kBatchUnits), S.stream));
    S.part_dirty_units = 0u;
#endif
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_UGPU_PIPE_ACTIVE
    if (S.host_start[0][0] != kPipeBlocks || S.host_start[0][1] != kPipeBlocks) {
        S.use_ugpu_pipe = false;
        S.use_homed_y2 = false;
    }
    S.host_start[0][0] = S.host_start[0][1] = kPipeBlocks;
#endif
#if TPOW_GRID_GRAPHS
    try_capture_grid_graphs();
#if TPOW_PARC4
#if TPOW_W0_PERM_ACTIVE
    if (capture_one_graph(S.w0_perm_graph, [&]() { return launch_w0_perm_direct(S.stream); })) {
        S.has_w0_perm_graph = true;
    } else {
        (void)cudaStreamSynchronize(S.stream);
        (void)cudaGetLastError();
        if (S.w0_perm_graph) { cudaGraphExecDestroy(S.w0_perm_graph); S.w0_perm_graph = nullptr; }
        S.has_w0_perm_graph = false;
    }
#endif
    if (capture_one_graph(S.perm_graph, [&]() { return make_model_back_perm_direct(S.stream); })) {
        S.has_perm_graph = true;
    } else {
        (void)cudaStreamSynchronize(S.stream);
        (void)cudaGetLastError();
        if (S.perm_graph) { cudaGraphExecDestroy(S.perm_graph); S.perm_graph = nullptr; }
        S.has_perm_graph = false;
    }
#endif
#if TPOW_FAST_WARMUP
    CK(cudaStreamSynchronize(S.stream));
#else
    if (S.has_grid_graphs && (cudaGraphLaunch(S.bundle_graph[0], S.stream) != cudaSuccess ||
                              cudaStreamSynchronize(S.stream) != cudaSuccess)) {
        (void)cudaGetLastError();
        destroy_grid_graphs();
    }
#endif
#endif
    if (amx::supported()) {
        // The untimed dummy model checks both the packing path and the
        // two-thread arithmetic before either is trusted for a real seed.
        if (amx::uses_cpu_pack()) {
            constexpr size_t kHpAlign = 2u << 20;
            const size_t hp_bytes = (sizeof(amx::Model) + kHpAlign - 1u) & ~(kHpAlign - 1u);
            S.host_model = static_cast<amx::Model*>(std::aligned_alloc(kHpAlign, hp_bytes));
#if defined(__linux__) && defined(MADV_HUGEPAGE)
            if (S.host_model) (void)madvise(S.host_model, hp_bytes, MADV_HUGEPAGE);
#endif
            if (S.host_model) {
                S.use_host = amx::check_cpu(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host && S.host_model) {
                std::free(S.host_model);
                S.host_model = nullptr;
            }
        } else {
            if (cudaMalloc(&S.device_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaMallocHost(&S.host_model, sizeof(amx::Model)) == cudaSuccess &&
                cudaEventCreateWithFlags(&S.host_ready, cudaEventDisableTiming | cudaEventBlockingSync)
                    == cudaSuccess) {
                if (prepare_host(sw)) return -1;
                CK(cudaEventSynchronize(S.host_ready));
                S.use_host = amx::check(S.host_model, warm, S.hdig[0]);
            }
            if (!S.use_host) {
                (void)cudaGetLastError();
                if (S.host_ready) (void)cudaEventDestroy(S.host_ready);
                if (S.host_model) (void)cudaFreeHost(S.host_model);
                if (S.device_model) (void)cudaFree(S.device_model);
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
    const uint64_t t_run_start = host_mono_ns();
    (void)t_run_start;
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
    const bool clear_part = S.part_dirty_units != 0u;
    if (clear_part) {
        CK(cudaMemsetAsync(S.part[0], 0, tpow_part_home::clear_bytes(S.part_dirty_units), S.aux));
        CK(cudaEventRecord(S.part_zeroed[0], S.aux));
        S.part_dirty_units = 0u;
    }
#endif
    auto submit_front = [&](const SeedWords& seed_words) -> int {
        if (make_model_front_bmma(seed_words, S.stream)) return -1;
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
        if (clear_part) CK(cudaStreamWaitEvent(S.stream, S.part_zeroed[0], 0));
#endif
        return 0;
    };
    SeedWords sw = tpow::seed_words(seed);
    PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    HostTail host;
    const bool assist = S.use_host && n_units >= 202752ull && n_units >= 2ull * uint64_t(kGridUnits);
    const bool cpu_pack = assist && amx::uses_cpu_pack();

    constexpr unsigned kObsBatch = (kBatchUnits > 101376u)
        ? (kBatchUnits / 2u + 25344u)
        : (kBatchUnits > 50688u ? kBatchUnits : 50688u);

    struct PendingEmit {
        bool valid = false;
        int slot = 0;
        unsigned count = 0;
        uint64_t confirmed_end = 0;
        bool was_deferred = false;
    } pending;

    bool deferred = false;
    auto drain_pending = [&](int next_slot = -1, unsigned next_count = 0u, bool fast_poll = false) -> int {
        if (!pending.valid) return 0;
        if (fast_poll) CK(sync_event_fast(S.done[pending.slot], 45000000ull));
        else           CK(cudaEventSynchronize(S.done[pending.slot]));
#if TPOW_UGPU_PIPE_ACTIVE
        // A deferred finish reuses the same partial array as the next
        // projection. If admission failed, drain both outstanding slots
        // and rebuild them in order using their original descriptors.
        const uint32_t* status = S.host_start[pending.slot];
        if (status[0] != kPipeBlocks || status[1] != kPipeBlocks || status[2] != kPipeBlocks) {
            CK(cudaStreamSynchronize(S.stream));
            S.use_ugpu_pipe = false;
            S.use_homed_y2 = false;
            S.has_grid_graphs = false;
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
            S.has_pipe_graphs = false;
#if TPOW_PREFINAL_GRAPH
            S.has_prefinal_graphs = false;
#endif
#endif
            S.has_bundle0_post_graph = false;
            CK(cudaMemsetAsync(S.part[0], 0, tpow_part_home::clear_bytes(kBatchUnits), S.stream));
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
            S.part_dirty_units = kBatchUnits;
#endif
#if TPOW_DIG_IN_GRAPH && TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
            S.h_dig[pending.slot]->packed_u = 0u;
            S.h_dig[pending.slot]->regular_u = 0u;
            CK(cudaMemcpyAsync(S.d_dig[pending.slot], S.h_dig[pending.slot], sizeof(DigestInput),
                               cudaMemcpyHostToDevice, S.stream));
#endif
            if (run_bundle_direct(pending.slot, pending.count)) return -1;
            if (next_slot >= 0) {
#if TPOW_DIG_IN_GRAPH && TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13)
                S.h_dig[next_slot]->packed_u = 0u;
                S.h_dig[next_slot]->regular_u = 0u;
                CK(cudaMemcpyAsync(S.d_dig[next_slot], S.h_dig[next_slot], sizeof(DigestInput),
                                   cudaMemcpyHostToDevice, S.stream));
#endif
                if (run_bundle_direct(next_slot, next_count)) return -1;
                CK(cudaEventRecord(S.done[next_slot], S.stream));
            }
            CK(cudaStreamSynchronize(S.stream));
            deferred = false;
            for (auto* st : S.host_start) st[0] = st[1] = st[2] = kPipeBlocks;
        }
#endif
        if (host.running) {
            const uint64_t eff_done = pending.confirmed_end +
                (pending.was_deferred ? uint64_t(next_count / 2u) : 0ull);
            amx::observe(n_units, eff_done < n_units ? eff_done : n_units,
                         cpu_pack ? kBatchUnits : kObsBatch, kGridUnits);
        }
        if (emit(emit_ctx, S.hdig[pending.slot], pending.count) != 0) return -1;
        pending.valid = false;
        return 0;
    };

    unsigned suffix = 0;
    uint64_t gpu_units = n_units;
    uint64_t gpu_done_scheduled = 0;
    uint64_t bundle_idx = 0;
#if TPOW_LATE_JOIN
    bool have_pre_tail_l4 = false;
    uint64_t prefinal_units_rec = 0ull;
#endif
    bool b0_prestaged = false;
    unsigned pre_valid_b = 0u;
    (void)b0_prestaged; (void)pre_valid_b;

#if TPOW_MM_OVERLAP && TPOW_EMBED_V4 && TPOW_DIG_IN_GRAPH && TPOW_AUX_OVERLAP && TPOW_SILICON_PERM
    bool online_start = false;
#if TPOW_GRID_GRAPHS && TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DEFER_PIPE_GRAPHS
    const uint64_t host_cap = cpu_pack ? 32768ull : uint64_t(amx::max_units);
    online_start = S.use_ugpu_pipe && S.has_pipe_graphs &&
                   n_units > 2ull * kBatchUnits + host_cap;
#endif
    const bool overlap_b0 = !online_start && !S.use_homed_y2 && S.use_cluster16 &&
                            S.has_bundle0_post_graph && n_units >= uint64_t(kBatchUnits);
    if (overlap_b0) {
        // Only the startup graph reads a full standalone input in the active
        // pipe. Put it immediately after its own three output grids.
        static_assert(2u * kLeadGrids <= kLayerK + 1u);
        auto boot = S.embed_op[0];
        if (S.use_ugpu_pipe) boot.y_panel += size_t(kLeadGrids) * kGridActBytes;
        // 1. Stage Bundle 0 input on H2D Copy Engine concurrently with front-end weight PRG + BMMA!
#if TPOW_CUDA_H2D_INPUT
        if (prepare_bundle_input(sw, xmid, dmid, first_unit, kLeadUnits, 0, S.h2d, false, 0xffffffffu, S.use_ugpu_pipe)) return -1;
        CK(cudaEventRecord(S.x0_ready[0], S.h2d));
#else
        if (prepare_bundle_input(sw, xmid, dmid, first_unit, kLeadUnits, 0, S.stream, false, 0xffffffffu, S.use_ugpu_pipe)) return -1;
#endif
        if (submit_front(sw)) return -1;
        CK(cudaEventRecord(S.bmma_done, S.stream));

        // 2. Fork at bmma_done: QF + D4 (4 TPCs) + repack + pack_w5s on S.aux overlapped w/ embed(0) on S.stream!
#if TPOW_PARC4 && (TPOW_PARC4_EMB_PAIRS == 0)
        if (make_model_back_perm(S.stream, false)) return -1;
        if (assist && !cpu_pack) {
#if TPOW_PAR32_PERSIST_ACTIVE
            CK(cudaEventRecord(S.model_ready, S.stream));
            CK(cudaStreamWaitEvent(S.aux, S.model_ready, 0));
#endif
            if (prepare_host(sw)) return -1;
        }
#if TPOW_CUDA_H2D_INPUT
        CK(cudaStreamWaitEvent(S.stream, S.x0_ready[0], 0));
#endif
        if (boot.run(S.stream, 0, int(kLeadGrids * kRows)) != 0) return -1;
#else
        CK(cudaStreamWaitEvent(S.aux, S.bmma_done, 0));
        if (make_model_back_perm(S.aux, true)) return -1;
        CK(cudaEventRecord(S.model_ready, S.aux));
        if (assist && !cpu_pack && prepare_host(sw)) return -1;

#if TPOW_CUDA_H2D_INPUT
        CK(cudaStreamWaitEvent(S.stream, S.x0_ready[0], 0));
#endif
#if TPOW_PARC4
        const int emb_pairs = (TPOW_PARC4_EMB_PAIRS < S.embed_op[0].n_pairs) ? TPOW_PARC4_EMB_PAIRS : S.embed_op[0].n_pairs;
#else
        constexpr int kPermGroups = (TPOW_QUAD_4096 == 1) ? 8 : ((TPOW_QUAD_4096 == 2) ? 4 : 16);
        constexpr int kPermTpcs = kPermGroups / 2;
        const int emb_pairs = (S.embed_op[0].n_pairs > kPermTpcs + 4) ? (S.embed_op[0].n_pairs - kPermTpcs) : S.embed_op[0].n_pairs;
#endif
#if TPOW_W0_PERM_ACTIVE
        CK(cudaStreamWaitEvent(S.stream, S.w0_perm_done, 0));
#endif
        if (boot.run_pairs(S.stream, emb_pairs, 0, int(kLeadGrids * kRows)) != 0) return -1;

        CK(cudaStreamWaitEvent(S.stream, S.model_ready, 0));
#endif
        CK(cudaGraphLaunch(S.bundle0_post_graph, S.stream));
        if (digest_bundle(dmid, first_unit, kLeadUnits, 0, S.stream)) return -1;

        pending = {true, 0, kLeadUnits, uint64_t(kLeadUnits), false};
        gpu_done_scheduled = uint64_t(kLeadUnits);
        bundle_idx = 1;

        // 3. Start the optional CPU suffix while the opening graph runs.
        if (assist) {
            amx::begin(seed, first_unit + n_units, n_units);
            if (cpu_pack) {
                amx::launch_cpu(S.host_model, seed);
                host.running = true;
            } else if (gpu_done_scheduled < gpu_units) {
                CK(cudaEventSynchronize(S.host_ready));
                amx::launch(S.host_model);
                host.running = true;
            }
        }
    } else
#endif
    {
#if TPOW_AUX_OVERLAP && !TPOW_DIG_IN_GRAPH
        {
            const unsigned p0 = bundle_clear_units(n_units < kBatchUnits ? unsigned(n_units) : kBatchUnits);
            CK(cudaMemsetAsync(S.part[0], 0, size_t(p0) * 2048ull, S.aux));
            CK(cudaEventRecord(S.part_zeroed[0], S.aux));
            if (n_units > kGridUnits) {
                const uint64_t rem1 = n_units - kGridUnits;
                const unsigned p1 = bundle_clear_units(rem1 < kBatchUnits ? unsigned(rem1) : kBatchUnits);
                CK(cudaMemsetAsync(S.part[1], 0, size_t(p1) * 2048ull, S.aux));
                CK(cudaEventRecord(S.part_zeroed[1], S.aux));
            }
        }
#endif
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_AUX_OVERLAP
        // Pre-stage Bundle 0 input via Copy Engine H2D overlapped behind make_model (c6b69976).
        if (n_units > 0ull) {
            pre_valid_b = n_units < uint64_t(kBatchUnits) ? unsigned(n_units) : kBatchUnits;
            const bool pre_pipe =
#if TPOW_UGPU_PIPE_ACTIVE
                S.use_ugpu_pipe && pipe_side_packets(online_visits(pre_valid_b)) != 0u;
#else
                false;
#endif
            if (prepare_bundle_input(sw, xmid, dmid, first_unit, pre_valid_b, 0, S.h2d, false,
                                     bundle_clear_units(pre_valid_b), pre_pipe)) return -1;
            CK(cudaEventRecord(S.x0_ready[0], S.h2d));
            b0_prestaged = true;
        }
#endif
        if (submit_front(sw)) return -1;
        if (make_model_back_perm(S.stream, S.use_cluster16)) return -1;
        // Start CPU threads AFTER queuing GPU model setup so GPU never waits on pthread_create (-0.23 ms start hole).
        if (assist) {
            amx::begin(seed, first_unit + n_units, n_units);
            if (cpu_pack) {
                amx::launch_cpu(S.host_model, seed);
                host.running = true;
            } else {
#if TPOW_PAR32_PERSIST_ACTIVE && TPOW_MM_OVERLAP
                CK(cudaEventRecord(S.model_ready, S.stream));
                CK(cudaStreamWaitEvent(S.aux, S.model_ready, 0));
#endif
                if (prepare_host(sw)) return -1;
            }
        }
    }

    while (gpu_done_scheduled < gpu_units) {
        uint64_t left = gpu_units - gpu_done_scheduled;
        uint64_t want = left < uint64_t(kBatchUnits) ? left : uint64_t(kBatchUnits);
        bool rec_pre_tail = false;

        if (host.running && !host.locked) {
            const uint64_t comp = amx::completed();
            if (left <= uint64_t(kBatchUnits) + uint64_t(amx::max_units) &&
                left <= uint64_t(kBatchUnits) + comp) {
                const uint64_t reserve = comp + (cpu_pack ? 2048ull : 4096ull);
                if (left > uint64_t(kGridUnits) + reserve) {
                    // Launch all safe full grids as one layer-batched pre-final bundle so CPU
                    // keeps computing right up to the final ~1-grid tail with zero GPU bubble.
                    uint64_t safe_grids = (left - reserve - 1ull) / uint64_t(kGridUnits);
                    if (safe_grids > uint64_t(kLayerK)) safe_grids = uint64_t(kLayerK);
                    want = safe_grids * uint64_t(kGridUnits);
#if TPOW_LATE_JOIN
                    rec_pre_tail = true;
#endif
                } else {
#if TPOW_LATE_JOIN
                    const bool had_pre_tail = have_pre_tail_l4;
                    if (have_pre_tail_l4) {
                        CK(cudaEventSynchronize(S.pre_tail_l4));
                        have_pre_tail_l4 = false;
                    }
#else
                    const bool had_pre_tail = false;
#endif
                    if (cpu_pack && had_pre_tail && left > 48ull) {
                        // Non-blocking mod-48 tail lock right as PreFinal L34 begins (~180 ms before end):
                        // queues GPU Tail with 0.00 ms PreFinal-to-Tail bubble using live GPU pace!
                        const uint64_t t_now = host_mono_ns();
                        const uint64_t elapsed_gpu_ns = (t_now > t_run_start) ? (t_now - t_run_start) : 0ull;
                        const uint64_t done_eff = (gpu_done_scheduled > prefinal_units_rec / 2ull)
                            ? (gpu_done_scheduled - prefinal_units_rec / 2ull) : 0ull;
                        const uint64_t ns_per_u = (done_eff >= 65536ull && elapsed_gpu_ns > 50000000ull)
                            ? (elapsed_gpu_ns / done_eff) : 1650ull;
                        const uint64_t comp_now = amx::completed();
                        const uint64_t est_tail_u = (left > comp_now) ? (left - comp_now) : 0ull;
                        const uint64_t est_rem_ns = 700000ull + (prefinal_units_rec / 2ull + est_tail_u) * ns_per_u;
                        suffix = amx::lock_tail(left, 48u, est_rem_ns);
                        host.locked = true;
                    } else {
                        const unsigned done = host.finish();
                        suffix = done > left ? unsigned(left) : done;
                    }
                    gpu_units = n_units - suffix;
                    if (gpu_done_scheduled >= gpu_units) break;
                    left = gpu_units - gpu_done_scheduled;
                    want = left < uint64_t(kBatchUnits) ? left : uint64_t(kBatchUnits);
                }
            }
        }

        const unsigned valid_b = unsigned(want);
        const uint64_t bundle_first = first_unit + gpu_done_scheduled;
        const int buf = int(bundle_idx & 1ull) % kBuffers;

        const uint64_t host_cap_loop = cpu_pack ? 32768ull : uint64_t(amx::max_units);
        const bool defer = S.use_ugpu_pipe && !rec_pre_tail && valid_b == kBatchUnits &&
                           left > 2ull * kBatchUnits + host_cap_loop;
        const bool will_pipe =
#if TPOW_UGPU_PIPE_ACTIVE
            S.use_ugpu_pipe && pipe_side_packets(online_visits(valid_b)) != 0u;
#else
            false;
#endif
        unsigned zero_b = bundle_clear_units(valid_b);
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
        if (!defer && !(will_pipe && TPOW_JIT_ZERO && (__CUDACC_VER_MAJOR__ >= 13))) {
            const uint64_t rem_after = left - uint64_t(valid_b);
            unsigned next_need = 0u;
            if (rem_after > 0ull) {
                const unsigned next_v = unsigned(rem_after < uint64_t(kBatchUnits) ? rem_after : uint64_t(kBatchUnits));
                next_need = bundle_clear_units(next_v);
            }
            if (next_need < zero_b) zero_b = next_need;
            const unsigned pad_b = bundle_clear_units(valid_b);
            if (pad_b > zero_b && pad_b > S.part_dirty_units) S.part_dirty_units = pad_b;
        }
#endif
        // 1. Stage EmbedInput (+ DigestInput when TPOW_DIG_IN_GRAPH=1) via Copy Engine H2D (0 SM launches) or fallback stream.
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_AUX_OVERLAP
        if (b0_prestaged && bundle_idx == 0 && valid_b == pre_valid_b &&
            (!TPOW_LAZY_PART_ZERO || zero_b == bundle_clear_units(pre_valid_b))) {
            CK(cudaStreamWaitEvent(S.stream, S.x0_ready[0], 0));
            b0_prestaged = false;
        } else {
            b0_prestaged = false;
            if (prepare_bundle_input(sw, xmid, dmid, bundle_first, valid_b, buf, S.h2d, true, zero_b, will_pipe)) return -1;
        }
#else
        if (prepare_bundle_input(sw, xmid, dmid, bundle_first, valid_b, buf, S.stream, false, zero_b, will_pipe)) return -1;
#endif
        if (defer || deferred) {
#if TPOW_GRID_GRAPHS && TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
            if (S.has_pipe_graphs && S.use_ugpu_pipe && !rec_pre_tail && valid_b == kBatchUnits) {
                if (run_bundle_pipe_graphed(buf, deferred, defer)) return -1;
            } else
#endif
            if (run_bundle_direct(buf, valid_b, false, rec_pre_tail, deferred, defer)) return -1;
        } else if (run_bundle(buf, valid_b, rec_pre_tail)) return -1;
        deferred = defer;
#if TPOW_LATE_JOIN
        if (rec_pre_tail) {
            have_pre_tail_l4 = true;
            prefinal_units_rec = uint64_t(valid_b);
        }
#endif

        if (assist && !cpu_pack && bundle_idx == 0 && gpu_done_scheduled + valid_b < gpu_units) {
            CK(cudaEventSynchronize(S.host_ready));
            amx::launch(S.host_model);
            host.running = true;
        }

        const uint64_t end_b = gpu_done_scheduled + valid_b;
#if TPOW_AUX_OVERLAP
#if TPOW_DIG_IN_GRAPH
        // 3. Digest + in-place S.part zeroing already ran inside bundle_graph on S.stream (0 S.aux, 0 cudaMemsetAsync!).
        if (!deferred && digest_bundle(dmid, bundle_first, valid_b, buf, S.stream)) return -1;
#else
        // 3. Queue bundle digest + next-reuse DMA zeroing on S.aux completely hidden behind next bundle's embed..L3!
        CK(cudaEventRecord(S.partials_ready[buf], S.stream));
        CK(cudaStreamWaitEvent(S.aux, S.partials_ready[buf], 0));
        if (digest_bundle(dmid, bundle_first, valid_b, buf, S.aux)) return -1;

        if (end_b + uint64_t(kGridUnits) < gpu_units) {
            const uint64_t max_b2_rem = gpu_units - end_b - uint64_t(kGridUnits);
            const unsigned max_b2 = max_b2_rem < uint64_t(kBatchUnits) ? unsigned(max_b2_rem) : kBatchUnits;
            const unsigned next_pad = bundle_clear_units(max_b2);
            CK(cudaMemsetAsync(S.part[buf], 0, size_t(next_pad) * 2048ull, S.aux));
            CK(cudaEventRecord(S.part_zeroed[buf], S.aux));
        }
#endif

        // Drain the previous bundle, replaying both descriptors if admission failed.
        if (drain_pending(buf, valid_b)) return -1;
        pending = {true, buf, valid_b, end_b, deferred};
#else
        if (!deferred && digest_bundle(dmid, bundle_first, valid_b, buf, S.stream)) return -1;
        pending = {true, buf, valid_b, end_b, false};
        if (drain_pending()) return -1;
#endif

        gpu_done_scheduled = end_b;
        ++bundle_idx;
    }

    if (host.locked) {
        // Join CPU workers BEFORE final GPU Tail drain so CPU finish is 100% hidden behind GPU Tail
        // AND 0 CPU workers run during the final fast-poll wakeup (< 5 us vs ~0.59 ms BlockingSync!).
        const unsigned done = host.finish_locked();
        const unsigned use_done = done > suffix ? suffix : done;
        if (drain_pending(-1, 0u, true)) return -1;
        if (use_done < suffix) {
            // Exact GPU gap fallback if CPU budget stopped before locked target:
            // compute and emit missing [n_units - suffix, n_units - use_done) in exact ascending order.
            uint64_t gap_off = n_units - uint64_t(suffix);
            unsigned gap_rem = suffix - use_done;
            while (gap_rem > 0u) {
                const unsigned chunk = gap_rem < kBatchUnits ? gap_rem : kBatchUnits;
                const bool gap_pipe =
#if TPOW_UGPU_PIPE_ACTIVE
                    S.use_ugpu_pipe && pipe_side_packets(online_visits(chunk)) != 0u;
#else
                    false;
#endif
                const unsigned pad_c = bundle_clear_units(chunk);
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
                if (pad_c > S.part_dirty_units) S.part_dirty_units = pad_c;
#endif
                if (prepare_bundle_input(sw, xmid, dmid, first_unit + gap_off, chunk, 0, S.stream, false,
                                         pad_c, gap_pipe)) return -1;
                if (run_bundle_direct(0, chunk)) return -1;
                if (digest_bundle(dmid, first_unit + gap_off, chunk, 0, S.stream)) return -1;
                pending = {true, 0, chunk, gap_off + chunk, false};
                if (drain_pending()) return -1;
                gap_off += chunk;
                gap_rem -= chunk;
            }
        }
        suffix = use_done;
    } else {
        if (drain_pending()) return -1;
    }
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
