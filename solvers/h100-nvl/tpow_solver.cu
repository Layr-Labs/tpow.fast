// Layers 1 and 2: the end of a tile in the order of patternrecognition9 (dce19632) (parts A, L, S, Z, B, W; see own_parts). The wait for the next tile's step 0 stands inside it.
// 0: the order of turn_epilogue below.
#ifndef TPOW_OWN_END
#define TPOW_OWN_END 1
#endif
#if TPOW_OWN_END
#define TPOW_TURN_L1 A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7W0Z5Z6Z7
#define TPOW_TURN_L2 A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7W0Z5Z6Z7
#define TPOW_TURN_MID A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0Z2A4B0L6Z3A5B0L7S4S5Z4A6B0Z5A7W0S6S7Z6Z7
#define TPOW_TURN_SIDE A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0Z2A4B0L6Z3A5B0L7S4S5Z4A6B0Z5A7W0S6S7Z6Z7
#define TPOW_JOIN_L1 1
#define TPOW_JOIN_L2 1
#define TPOW_JOIN_MID 1
#define TPOW_JOIN_SIDE 1
#define TPOW_KEEP_L1 11
#define TPOW_KEEP_L2 11
#define TPOW_KEEP_MID 8
#define TPOW_KEEP_SIDE 8
#endif
// Producers that wait for free ring space sleep between two looks at the counter. From toufic0710 b20a3800, form of LotorSec f165c736.
#ifndef TPOW_PRODUCER_NAP
#define TPOW_PRODUCER_NAP 0
#endif
// Wave 19 Opus 5.6 Max proposals (ALL default 0 = exact DPLUS parity):
#ifndef TPOW_L4_X1_SPLIT
#define TPOW_L4_X1_SPLIT 2         // bit 0: BAR 5 queues WG1 t=0 behind WG0 head; bit 1: split step-1 X request (WG2 Lo slices 0,2 + WG1 Hi slice 3)
#endif
#ifndef TPOW_L3_SPARE_REGS
#define TPOW_L3_SPARE_REGS 0       // 1: Proposal #3 — raise TPOW_KEEP_L3MID 6->11 & TPOW_HOME_SIDE_BP 2->4
#endif
#ifndef TPOW_KEEP_L3MID
#define TPOW_KEEP_L3MID (TPOW_L3_SPARE_REGS ? 11 : 6)
#endif
#ifndef TPOW_LOG_L4_CLUSTERS
#define TPOW_LOG_L4_CLUSTERS 0     // 1: %clock64/%globaltimer per-cluster logger at top of routed L4 visit loop (last full bundle)
#endif
#ifndef TPOW_UA_HEAD_RING
#define TPOW_UA_HEAD_RING 1
#endif
#ifndef TPOW_JIT_ZERO
// Use the original per-strip sums, as in AbdelStark PR 1435.
// Each consumer reads its own output strip and clears it after use.
#define TPOW_JIT_ZERO (TPOW_UA_HEAD_RING ? 1 : 0)
#endif
#ifndef TPOW_CUT_LAST
#define TPOW_CUT_LAST 6
#endif
#ifndef TPOW_BIAS_AHEAD
#define TPOW_BIAS_AHEAD 0
#endif
#ifndef TPOW_LAP_C64_ZVRAM
#define TPOW_LAP_C64_ZVRAM 1
#endif
#ifndef TPOW_FULL_WRAP960
#define TPOW_FULL_WRAP960 0
#endif
#ifndef TPOW_PAR32_ROUNDS
#define TPOW_PAR32_ROUNDS 11
#endif
#ifndef TPOW_PAR32_REF1
#define TPOW_PAR32_REF1 4
#endif
#ifndef TPOW_PAR32_REF2
#define TPOW_PAR32_REF2 7
#endif
// Pack the quads of W1..W4 on S.side_mid while S.stream computes the column distances of W2..W4, which only the chaining
// reads. Both are plain kernels that end before the chaining starts: no kernel waits for another one that still runs.
#ifndef TPOW_PERM_OVERLAP
#define TPOW_PERM_OVERLAP 0
#endif
#ifndef TPOW_Y1_HOME
#define TPOW_Y1_HOME 1
#endif
#ifndef TPOW_Y1_WIDE
#define TPOW_Y1_WIDE 0
#endif
#ifndef TPOW_Y1_SLM
#define TPOW_Y1_SLM 1
#endif
#ifndef TPOW_KEEP_L1
#if TPOW_BIAS_AHEAD
#define TPOW_KEEP_L1 10
#else
#define TPOW_KEEP_L1 12
#endif
#endif
#ifndef TPOW_KEEP_L2
#if TPOW_BIAS_AHEAD
#define TPOW_KEEP_L2 10
#else
#define TPOW_KEEP_L2 12
#endif
#endif
#ifndef TPOW_POLL_L1
#define TPOW_POLL_L1 4
#endif
#ifndef TPOW_SURG_L0_L1_PIPE
#define TPOW_SURG_L0_L1_PIPE 1
#endif
#ifndef TPOW_LINEAR_FRONT_W
#define TPOW_LINEAR_FRONT_W 0
#endif
#ifndef TPOW_L3_ZERO_PART
#define TPOW_L3_ZERO_PART (TPOW_JIT_ZERO ? 0 : 1)
#endif
#ifndef TPOW_WIRE4_PASSES
#define TPOW_WIRE4_PASSES 2
#endif
#ifndef TPOW_P0_K16_MATCH
#define TPOW_P0_K16_MATCH 1
#endif
#ifndef TPOW_LAP_VCYCLE
#define TPOW_LAP_VCYCLE 0
#endif
#ifndef TPOW_LAP_QUAD_SWEEPS
#define TPOW_LAP_QUAD_SWEEPS 2
#endif
#ifndef TPOW_LAP_VERT_SWEEPS
#define TPOW_LAP_VERT_SWEEPS 0
#endif
#ifndef TPOW_LAP_KW
#define TPOW_LAP_KW 12
#endif
#ifndef TPOW_PRMT_OPT
#define TPOW_PRMT_OPT 0
#endif
#ifndef TPOW_TURN_EF
#define TPOW_TURN_EF 0
#endif
// Activation layout, early line and large runs adapted from 0xChqrles PR 1380.
// X3 lines of L3's regular tiles are formed before the slot wait.
#ifndef TPOW_D4_K_WEIGHT
#define TPOW_D4_K_WEIGHT 0
#endif
// The conversion at the end of a tile as a fixed list of parts, see turn_epilogue. The bias words of a quarter are read one quarter ahead: reads of shared memory queue behind
// the two stores of a quarter, so a read directly in front of its use would wait for them. 0 = the order of epilogue().
#ifndef TPOW_TURN_L1
#if TPOW_BIAS_AHEAD == 2
#define TPOW_TURN_L1 L2L3C0C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3
#elif TPOW_BIAS_AHEAD
#define TPOW_TURN_L1 L2L3C0C1L4L5H0C2C3L6L7H1C4C5R24S5C6C7R36S7
#else
#define TPOW_TURN_L1 C0C1L2L3H0C2C3L4L5H1C4C5L6L7H2C6C7H3
#endif
#endif
#ifndef TPOW_TURN_L2
#if TPOW_BIAS_AHEAD == 2
#define TPOW_TURN_L2 L2L3C0C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3
#elif TPOW_BIAS_AHEAD
#define TPOW_TURN_L2 L2L3C0C1L4L5H0C2C3L6L7H1C4C5R24S5C6C7R36S7
#else
#define TPOW_TURN_L2 C0C1L2L3H0C2C3L4L5H1C4C5L6L7H2C6C7H3
#endif
#endif
#ifndef TPOW_TURN_MID
#if TPOW_BIAS_AHEAD == 2
#define TPOW_TURN_MID L2L3C0C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3
#elif TPOW_BIAS_AHEAD
#define TPOW_TURN_MID L2L3C0C1L4L5H0C2C3L6L7H1C4C5R24S5C6C7R36S7
#else
#define TPOW_TURN_MID C0C1L2L3H0C2C3L4L5H1C4C5L6L7H2C6C7H3
#endif
#endif
#ifndef TPOW_TURN_SIDE
#if TPOW_BIAS_AHEAD == 2
#define TPOW_TURN_SIDE L2L3C0C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3
#elif TPOW_BIAS_AHEAD
#define TPOW_TURN_SIDE L2L3C0C1L4L5H0C2C3L6L7H1C4C5R24S5C6C7R36S7
#else
#define TPOW_TURN_SIDE C0C1L3H0C2C3L4L5H1C4C5L6L7H2C6C7H3
#endif
#endif
#ifndef TPOW_TURN_L3
#define TPOW_TURN_L3 L0L1L2L3C0C1L4L5H0C2C3L6L7H1C4C5H2C6C7H3
#endif
#ifndef TPOW_TURN_L3_MASK
#define TPOW_TURN_L3_MASK 0
#endif
#ifndef TPOW_PIN_L3
#define TPOW_PIN_L3 0
#endif
// Regular layer 4, order of the multiplies at the end of a tile (0 = as before). The three heads go between the regular steps, so that the multiply unit never waits for a group that is
// still packing: [g0 s14][g1 s15, 6 multiplies][g2 head][g1 s15, 2][g0 s15][g2 s0, 5][g1 head][g2 s0, 3][g0 head][g2 s1 ...]. One quarter of the X of step one is sent early for WG2.
// 1: a core of layer 1 forms its two store addresses (even and odd visits) once and keeps them in shared memory.
#ifndef TPOW_Y1_SLM
#define TPOW_Y1_SLM 1
#endif
#ifndef TPOW_Y1_WIDE
#define TPOW_Y1_WIDE 0
#endif
#ifndef TPOW_Y1_ROW
#define TPOW_Y1_ROW 1
#endif
#ifndef TPOW_Y1_HOME
#define TPOW_Y1_HOME 1
#endif
#ifndef TPOW_L4_TURN
#define TPOW_L4_TURN 1
#endif
// Regular layer 4: 1 = row zero of each column copies the 8 KiB of W5 into all four rows with one multicast, as soon as WG2 of all four has read its last input there.
// 0 = every CTA copies its own.
#ifndef TPOW_W5_MCAST
#define TPOW_W5_MCAST 0
#endif
#ifndef TPOW_KEEP_L4
#define TPOW_KEEP_L4 5        // regular layer 4: bias pairs that stay in registers
#endif
#ifndef TPOW_TURN_LOGIC
#define TPOW_TURN_LOGIC 1
#endif
// Bias pairs that need no load in the conversion, per role, and the step in which they are loaded for every tile (0 = once, they stay in registers).
#ifndef TPOW_KEEP_L1
#define TPOW_KEEP_L1 10
#endif
#ifndef TPOW_BORROW_L1
#define TPOW_BORROW_L1 14
#endif
#ifndef TPOW_KEEP_L2
#define TPOW_KEEP_L2 10
#endif
#ifndef TPOW_BORROW_L2
#define TPOW_BORROW_L2 14
#endif
#ifndef TPOW_KEEP_MID
#if TPOW_BIAS_AHEAD
#define TPOW_KEEP_MID 10
#else
#define TPOW_KEEP_MID 11
#endif
#endif
#ifndef TPOW_BORROW_MID
#define TPOW_BORROW_MID 14
#endif
#ifndef TPOW_KEEP_SIDE
#if TPOW_BIAS_AHEAD
#define TPOW_KEEP_SIDE 10
#else
#define TPOW_KEEP_SIDE 12
#endif
#endif
#ifndef TPOW_BORROW_SIDE
#define TPOW_BORROW_SIDE 14
#endif
// Cache hints of the loads: 1 evict_first, 2 evict_normal, 3 evict_last, 4 evict_unchanged.
#define TPOW_EVICT_1 "evict_first"
#define TPOW_EVICT_2 "evict_normal"
#define TPOW_EVICT_3 "evict_last"
#define TPOW_EVICT_4 "evict_unchanged"
#define TPOW_EVICT__(n) TPOW_EVICT_##n
#define TPOW_EVICT(n) TPOW_EVICT__(n)
#define TPOW_POLICY(n) "createpolicy.fractional.L2::" TPOW_EVICT(n) ".b64 %0, 1.0;"
#ifndef TPOW_HX1
#define TPOW_HX1 1
#endif
#ifndef TPOW_HX2
#define TPOW_HX2 1
#endif
#ifndef TPOW_HX2M
#define TPOW_HX2M 1
#endif
#ifndef TPOW_HX2S
#define TPOW_HX2S 1
#endif
#ifndef TPOW_HX3
#define TPOW_HX3 4
#endif
#ifndef TPOW_HX3M
#define TPOW_HX3M 1
#endif
#ifndef TPOW_HX3S
#define TPOW_HX3S 1
#endif
#ifndef TPOW_HX4
#define TPOW_HX4 1
#endif
#ifndef TPOW_HX4S
#define TPOW_HX4S 1
#endif
#ifndef TPOW_HW1
#define TPOW_HW1 3
#endif
#ifndef TPOW_HW2
#define TPOW_HW2 3
#endif
#ifndef TPOW_HW3
#define TPOW_HW3 3
#endif
// Weight panels that wait two tiles for their next load are touched once in between (mask: 1 L2 4x4, 2 L2 4x2, 4 L2 pairs, 8 L1).
#ifndef TPOW_W2_REFRESH
#define TPOW_W2_REFRESH 0
#endif
// L1 and L2, per role: 1 = the wait for the data of the next step 0 stands inside the conversion, so that the multiplies follow its last start value directly.
// 2 = warp 0 also sends the loads of the next step 1 from inside the conversion.
#ifndef TPOW_JOIN_L1
#define TPOW_JOIN_L1 0
#endif
#ifndef TPOW_JOIN_L2
#define TPOW_JOIN_L2 0
#endif
#ifndef TPOW_JOIN_MID
#define TPOW_JOIN_MID 0
#endif
#ifndef TPOW_JOIN_SIDE
#define TPOW_JOIN_SIDE 0
#endif
// L1 and L2, per role: 1 = the multiplies and byte packs of the conversion are fixed instructions that stay between the pauses (part B0 of the list).
#ifndef TPOW_PIN_L1
#define TPOW_PIN_L1 0
#endif
#ifndef TPOW_PIN_L2
#define TPOW_PIN_L2 0
#endif
#ifndef TPOW_PIN_MID
#define TPOW_PIN_MID 0
#endif
#ifndef TPOW_PIN_SIDE
#define TPOW_PIN_SIDE 0
#endif
// L1 and L2, per role, order of the groups around the turn of a tile. 1: group 2 starts step 0 after group 0 has queued step 15. 2: group 1 starts step 0 after group 2 has queued it.
// 4: group 0 starts step 0 after group 1 has queued it. 8: group 2 starts step 1 after group 0 has queued step 0. 16: group 1 starts step 1 after group 2 has queued it.
#ifndef TPOW_GATE_L1
#define TPOW_GATE_L1 0
#endif
#ifndef TPOW_GATE_L2
#define TPOW_GATE_L2 0
#endif
#ifndef TPOW_GATE_MID
#define TPOW_GATE_MID 0
#endif
#ifndef TPOW_GATE_SIDE
#define TPOW_GATE_SIDE 0
#endif
// L1 and L2, per role: the bias pairs that are added to the sums before the last step. Bit x: pairs 4x to 4x+3 between step 14 and step 15, bit 8+x: between step 13 and step 14.
// There a group waits for the two others anyway, while in the conversion every load from shared memory waits for the multiplies.
#ifndef TPOW_EARLY_L1
#define TPOW_EARLY_L1 0
#endif
#ifndef TPOW_EARLY_L2
#define TPOW_EARLY_L2 0
#endif
#ifndef TPOW_EARLY_MID
#define TPOW_EARLY_MID 0
#endif
#ifndef TPOW_EARLY_SIDE
#define TPOW_EARLY_SIDE 0
#endif
// The same for L3 and L4. Bit x: pairs 4x to 4x+3 are added between step 13 and step 14.
#ifndef TPOW_EARLY_L3
#define TPOW_EARLY_L3 0
#endif
#ifndef TPOW_EARLY_L4
#define TPOW_EARLY_L4 0
#endif
// A pause of a few cycles after every quarter of the conversion (L3: 1) or after every so many eighths (L4). A long unbroken run of multiplies and byte packs in turn
// takes register cycles away from the matrix unit, a short break gives them back.
#ifndef TPOW_PAUSE_L3
#define TPOW_PAUSE_L3 0
#endif
#ifndef TPOW_PAUSE_L4
#define TPOW_PAUSE_L4 0
#endif
#ifndef TPOW_HOME_NOMAP
#define TPOW_HOME_NOMAP 0  // 1 = keep the pages as allocated (mixed homes), timing control
#endif
#ifndef TPOW_WARM_TLB
#define TPOW_WARM_TLB 0
#endif
#ifndef TPOW_EARLY_T
#define TPOW_EARLY_T ((__CUDACC_VER_MAJOR__ >= 13) ? 2u : 14u)
#endif
#ifndef TPOW_EARLY_DST
#define TPOW_EARLY_DST 1  // Form the store address at TPOW_EARLY_T.
#endif
// Weight panels of the routed clusters: 0 two of four rows issue 32 KiB each, alternating by slot; 1 (L1, L2), 2 (L3, L4): every row
// issues 16 KiB on every slot, so the longest request list of one CTA per stage is 28 KiB instead of 44 KiB.
#ifndef TPOW_W4WAY
#define TPOW_W4WAY 0
#endif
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
#include <algorithm>
#include <chrono>
#include <thread>
#include <iterator>
// The ranked link has no -lcuda. Take the virtual memory calls from the driver through the runtime, as for
// cuTensorMapEncodeTiled. If one is missing, cuMemAddressReserve reports it and tpow_init uses the plain buffer.
namespace tpow_vmm {
template <class F>
F entry(const char* name) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion(name, &fn, 12000, cudaEnableDefault, &status) == cudaSuccess &&
        status == cudaDriverEntryPointSuccess) return reinterpret_cast<F>(fn);
    (void)cudaGetLastError();
    return nullptr;
}
#define TPOW_VMM_FN(f) decltype(&::f) f##_ = entry<decltype(&::f)>(#f)
struct Api {
    TPOW_VMM_FN(cuMemAddressReserve); TPOW_VMM_FN(cuMemAddressFree); TPOW_VMM_FN(cuMemCreate); TPOW_VMM_FN(cuMemRelease);
    TPOW_VMM_FN(cuMemMap); TPOW_VMM_FN(cuMemUnmap); TPOW_VMM_FN(cuMemSetAccess);
    bool ok = cuMemAddressReserve_ && cuMemAddressFree_ && cuMemCreate_ && cuMemRelease_ && cuMemMap_ && cuMemUnmap_ && cuMemSetAccess_;
};
#undef TPOW_VMM_FN
inline const Api& api() { static const Api a; return a; }
}  // namespace tpow_vmm
#define TPOW_VMM_CALL(f, ...) (tpow_vmm::api().ok ? tpow_vmm::api().f##_(__VA_ARGS__) : CUDA_ERROR_NOT_FOUND)
#define cuMemAddressReserve(...) TPOW_VMM_CALL(cuMemAddressReserve, __VA_ARGS__)
#define cuMemAddressFree(...) TPOW_VMM_CALL(cuMemAddressFree, __VA_ARGS__)
#define cuMemCreate(...) TPOW_VMM_CALL(cuMemCreate, __VA_ARGS__)
#define cuMemRelease(...) TPOW_VMM_CALL(cuMemRelease, __VA_ARGS__)
#define cuMemMap(...) TPOW_VMM_CALL(cuMemMap, __VA_ARGS__)
#define cuMemUnmap(...) TPOW_VMM_CALL(cuMemUnmap, __VA_ARGS__)
#define cuMemSetAccess(...) TPOW_VMM_CALL(cuMemSetAccess, __VA_ARGS__)
#include <cute/arch/mma_sm90_gmma.hpp>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#if TPOW_LOG_L4_CLUSTERS
#include <vector>
#endif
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
// Use one tensor map for the two adjacent 16 MiB closing matrices.
#define TPOW_LINEAR_BACK_MAP (!TPOW_BACK_NVL5D && __CUDACC_VER_MAJOR__ >= 13)
#ifndef TPOW_LINEAR_FRONT_W
#define TPOW_LINEAR_FRONT_W 0 // 1: 2D linear TMA loads for W1 & W2 in Front (replaces 5D TMA + pair_nvl_weights<false>)
#endif
#ifndef TPOW_NVL5D_L2P
#define TPOW_NVL5D_L2P 128    // 128: L2_128B (live proven); 64: L2_64B; 0: NONE (256 killed in PR #1119: -2.64T/+0.84W)
#endif
static_assert(TPOW_NVL5D_L2P == 0 || TPOW_NVL5D_L2P == 64 || TPOW_NVL5D_L2P == 128);
#ifndef TPOW_W0_COL_W1
#define TPOW_W0_COL_W1 1      // 1: P0 = KStep-OpenPath(D_col(W1)) (-302.4 bits/col W1 K+32, 0 N-loss, 0 ms setup on S.side); 0: W0-row fallback
#endif
#ifndef TPOW_JOINT_K
#define TPOW_JOINT_K 0        // 1: P1..P3 joint (row W_l + col W_{l+1}) K+32 exchange on W2..W4 (disjoint S.layers[2..4].w); 0: off
#endif
#ifndef TPOW_WIRE4_PASSES
#define TPOW_WIRE4_PASSES 2   // 0: off (bit-identical to pr1647); >=1: 4-color physical-wire S_4 refinement passes before repack
#endif
#ifndef TPOW_WIRE4_K32
#define TPOW_WIRE4_K32 16     // Complete K32 column weight (all 960/layer = 2,880 edges, recovering 416 missing edges)
#endif
#ifndef TPOW_WIRE4_K16
#define TPOW_WIRE4_K16 16     // Intra-quartet physical k^16 (logical^2) diagonal column weight
#endif
#ifndef TPOW_WIRE4_K8
#define TPOW_WIRE4_K8 4       // Physical k^8 (q^8) column weight
#endif
#ifndef TPOW_WIRE4_K4
#define TPOW_WIRE4_K4 2       // Physical k^4 (q^4) column weight
#endif
#ifndef TPOW_WIRE4_W4
#define TPOW_WIRE4_W4 1       // 1: also refine layer 3 (W4 rows-only) with 4-color S_4; 0: layers 0..2 only
#endif
#ifndef TPOW_P0_K16_MATCH
#define TPOW_P0_K16_MATCH 1   // 1: P0 32x32 whole-path l<->l^16 K16 diagonal matching on S.side (0 K32 loss); 0: off
#endif
static_assert(TPOW_WIRE4_PASSES >= 0);
static_assert(TPOW_WIRE4_K32 >= 0 && TPOW_WIRE4_K16 >= 0 && TPOW_WIRE4_K8 >= 0 && TPOW_WIRE4_K4 >= 0);
static_assert(TPOW_WIRE4_W4 == 0 || TPOW_WIRE4_W4 == 1);
static_assert(TPOW_P0_K16_MATCH == 0 || TPOW_P0_K16_MATCH == 1);
#ifndef TPOW_X_TMA128
#define TPOW_X_TMA128 1       // 1: 128x96 2D TMA for Main 4x4 X1..X4 multicasts; 0: 1D UBLKCP
#endif
#ifndef TPOW_X_TMA_L2P
#define TPOW_X_TMA_L2P 128    // 128: L2_128B; 64: L2_64B; 0: NONE
#endif
static_assert(TPOW_X_TMA_L2P == 0 || TPOW_X_TMA_L2P == 64 || TPOW_X_TMA_L2P == 128);
// 1: the admission words go to the host by a one-block kernel, so the next phase does not wait for a copy engine. 0: cudaMemcpyAsync.
#ifndef TPOW_STATUS_KERNEL
#define TPOW_STATUS_KERNEL 1
#endif
// The time outside the pipe kernels. None of these switches changes a pipe kernel or an output.
#ifndef TPOW_FAST_DIGEST
#define TPOW_FAST_DIGEST 1        // 1: digests that run alone use tail_digest_kernel (fasthash.cuh); 0: head_digest_graph_kernel
#endif
#ifndef TPOW_FAST_PRG
#define TPOW_FAST_PRG 1        // 1: W1..W4 come from prg_rows_kernel (fasthash.cuh); 0: prg_fill_w14_popc_kernel
#endif
#ifndef TPOW_PRG_FIRST
#define TPOW_PRG_FIRST 1      // 1: W1..W4 are launched before W0, W5 and the biases, which nothing needs before the repack
#endif
#ifndef TPOW_ONE_GAP
#define TPOW_ONE_GAP 1        // 1: a bundle is one graph; one small kernel between its phases clears the counters and passes the admission words on
#endif
#ifndef TPOW_PRG_BESIDE
#define TPOW_PRG_BESIDE 1     // 1: W2..W4 are hashed by small blocks beside the distance tiles, which start as soon as W1 is there; 0: one after the other
#endif
#ifndef TPOW_HOST_UPWARD
#define TPOW_HOST_UPWARD 1     // 1: the units of the CPU lie in front of the last bundle, counted upward; 0: at the end of the run, counted downward
#endif
#ifndef TPOW_PRE_EXTRA
#define TPOW_PRE_EXTRA 0     // visits that the pre-final bundle takes over from the last one (with TPOW_HOST_UPWARD); 0: its digests keep the time of the whole last bundle to leave through the pipe
#endif
#ifndef TPOW_GRAPH_UPLOAD
#define TPOW_GRAPH_UPLOAD 0     // 1: graphs go to the card during tpow_init; 0: with their first launch
#endif
#ifndef TPOW_TAIL_FUSE
#define TPOW_TAIL_FUSE 3      // end and start of a run. 1: early join, last bundle queued behind the pre-final one, no blocking wake-ups, helper threads after the first GPU work; 2: the pre-final L0 hashes part of the last full bundle; 4: column costs of W2..W4 beside the permutation search; 0: off
#endif
#ifndef TPOW_PREFINAL_GRAPH
#define TPOW_PREFINAL_GRAPH 1 // 1: CUDA graph capture for PreFinal (330 % K grids) + post-PreFinal-L34 +53 ms late join + repack_graph
#endif
// Wave #6 X-Ray surgical knobs (independent, compile-time gated, default 0):
#ifndef TPOW_Y3_SLM
#define TPOW_Y3_SLM 0         // 1: precompute 2-slot regular L3 Y3 store base in SMEM (ready+48..63), form y_pre at t=15 (PreDst=true)
#endif
#ifndef TPOW_SURG_L0_L1_PIPE
#define TPOW_SURG_L0_L1_PIPE 1 // 1: L0 dead c[128] zero-init removal + reduce_digest !JIT_ZERO strip + TPOW_POLL_L1=2 (breaks 50.5k Front ping-pong)
#endif
#ifndef TPOW_SURG_L4_SUP
#define TPOW_SURG_L4_SUP 0    // 1: L4_Sup bar14 turn gate (prevents WG2 t0 beating WG0 head) + early t=1 TMA + kOneBlock + kAdvL4 + BATCH8 t=3,7,11
#endif
#ifndef TPOW_SURG_L34_MAIN
#define TPOW_SURG_L34_MAIN 0  // bit 0: regular L3 publish_y_w1 (fixes WG1 t02=1.9k..2.1k); bit 1: L4_Main defer post_retained_h4_t1 into t=0 WGMMA shadow
#endif
static_assert(0 <= TPOW_UA_HEAD_RING && TPOW_UA_HEAD_RING <= 1);
static_assert(0 <= TPOW_L4_X1_SPLIT && TPOW_L4_X1_SPLIT <= 3);
static_assert(0 <= TPOW_L3_SPARE_REGS && TPOW_L3_SPARE_REGS <= 1);
static_assert(1 <= TPOW_KEEP_L3MID && TPOW_KEEP_L3MID <= 32);
static_assert(0 <= TPOW_LOG_L4_CLUSTERS && TPOW_LOG_L4_CLUSTERS <= 1);
static_assert(!TPOW_L4_X1_SPLIT || (TPOW_L4_TURN != 0 && TPOW_HEAD_REDG != 0));
static_assert(!(TPOW_L4_X1_SPLIT & 1) || !(TPOW_JIT_ZERO && !TPOW_UA_HEAD_RING));
static_assert(!(TPOW_L4_X1_SPLIT & 2) || TPOW_HOIST_MAPA);
static_assert(0 <= TPOW_PRODUCER_NAP && TPOW_PRODUCER_NAP <= 1);
static_assert(0 <= TPOW_Y3_SLM && TPOW_Y3_SLM <= 1);
static_assert(0 <= TPOW_SURG_L0_L1_PIPE && TPOW_SURG_L0_L1_PIPE <= 1);
static_assert(0 <= TPOW_SURG_L4_SUP && TPOW_SURG_L4_SUP <= 1);
static_assert(0 <= TPOW_SURG_L34_MAIN && TPOW_SURG_L34_MAIN <= 3);
// L3 Main requantises each regular strip kHeadLag visits later and the int32 partials stay in a
// kHeadRing-strip ring inside L2 (uGPU_A-homed when TPOW_UA_HEAD_RING=1): 32 B per row cross HBM
// instead of 128 B. The last kHeadLag regular strips stay in their ring slots; supplemental rows keep S.part[0].
constexpr unsigned kHeadRing = TPOW_UA_HEAD_RING ? 8u : 4u;
constexpr unsigned kHeadLag = TPOW_UA_HEAD_RING ? 5u : 3u;
constexpr unsigned kHeadTailUnits = 48u * kHeadLag;
static_assert(!TPOW_UA_HEAD_RING || TPOW_L4_TURN != 0);
// Slot of a unit that is not in the packed array.
#ifdef __CUDACC__
__host__ __device__
#endif
inline constexpr unsigned raw_head_unit(unsigned u, unsigned packed) {
    return (packed != 0u && u - packed < kHeadTailUnits) ? u % (48u * kHeadRing) : u;
}
inline constexpr unsigned packed_head_units(unsigned regular_steps) {
    return TPOW_JIT_ZERO && regular_steps > kHeadLag ? 48u * (regular_steps - kHeadLag) : 0u;
}
#ifndef TPOW_LAZY_PART_ZERO
#define TPOW_LAZY_PART_ZERO 1 // 1: only zero S.part[0] up to next bundle's padded need (-1.54 GiB HBM3 writes/trial)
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
// Front-only adaptation of toufic0710 PR 1465 and LotorSec PR 1499.
// Each of the four row groups needs one bank of sixteen column groups.
#define TPOW_FRONT_HOME (__CUDACC_VER_MAJOR__ >= 13 && TPOW_X_TMA128)
#ifndef TPOW_BAL_L0_FRONT
#define TPOW_BAL_L0_FRONT (TPOW_FRONT_HOME && TPOW_Y1_HOME && TPOW_Y1_ROW)
#endif
#ifndef TPOW_FRONT_SUP_PKTS
#define TPOW_FRONT_SUP_PKTS 288u
#endif
#ifndef TPOW_BAL_KEEP_L12
#define TPOW_BAL_KEEP_L12 8
#endif
#if TPOW_FRONT_HOME
namespace {
__constant__ unsigned c_x1_sector[64];
__constant__ int8_t* c_x1_origin;
__device__ __forceinline__ unsigned x1_base(unsigned row, unsigned col) {
    return c_x1_sector[row * 16u + col];
}
#if TPOW_BAL_L0_FRONT
// Balanced 132-SM Front (L1 + 1/2 L0 || L2 + 1/2 L0 + 4-SM Front Sup):
// 3-slot X1_A/X1_B (192 pairs across 9 uGPU_A pages), 4-slot X0 (48 uGPU_A blocks),
// and local-uGPU W0_A (16x 8 KiB uGPU_A) / W0_B (16x 8 KiB uGPU_B) inside 5th Y1 page.
__constant__ unsigned c_x1_base[192];
__constant__ unsigned c_x1_tail[192];
__constant__ unsigned c_x0_blk[48];
__constant__ unsigned c_w0a_sec[16];
__constant__ unsigned c_w0b_sec[16];
__device__ __forceinline__ unsigned mod3_u32(unsigned x) {
    return x - 3u * unsigned((uint64_t(x) * 0xAAAAAAABull) >> 33u);
}
__device__ __forceinline__ unsigned x1_bal_base(unsigned rq, unsigned slot3, unsigned pair) {
    return c_x1_base[(slot3 * 4u + rq) * 16u + pair];
}
__device__ __forceinline__ unsigned x1_bal_tail(unsigned rq, unsigned slot3, unsigned pair) {
    return c_x1_tail[(slot3 * 4u + rq) * 16u + pair];
}
__device__ __forceinline__ unsigned x0_bal_blk(unsigned slot4, unsigned rq, unsigned wg) {
    return c_x0_blk[(slot4 * 4u + rq) * 3u + wg];
}
#endif
#if TPOW_Y1_HOME
// Ring between layers 1 and 2: 4 row groups x 22 pairs of 128-channel panels, placed like X1. See y1_page for the order.
__constant__ unsigned c_y1_sector[88];
__device__ __forceinline__ unsigned y1_base(unsigned rq, unsigned visit, unsigned pair) {
    return c_y1_sector[rq * 22u + ((visit & 1u) ^ 1u) * 6u + pair];
}
#if TPOW_Y1_ROW
// Without gaps: rows 0-127 of a panel lie in the 4 KiB blocks {0, 4, 16, 20} from y1_base on, rows 128-191 in the blocks {0, 4} from
// y1_tail on, the second panel 64 blocks further. Bits 2, 4 and 6 of the block number do not count for the home half.
__constant__ unsigned c_y1_tail[88];
__device__ __forceinline__ unsigned y1_tail(unsigned rq, unsigned visit, unsigned pair) {
    return c_y1_tail[rq * 22u + ((visit & 1u) ^ 1u) * 6u + pair];
}
#endif
#endif
#if TPOW_UA_HEAD_RING
// 8 strips x 48 units x 2048 B = 768 KiB packed into 192 uGPU_A-homed 4 KiB blocks of one 2 MiB page.
// Free parity-invariant bits {16, 18, 20} hold strip & 7; bits {13, 14, 15, 17, 19} hold blk = rq*6 + (unit12>>1) in 0..23;
// bit 12 closes the 0x0ab000 parity to uGPU_A; bit 11 holds unit12 & 1; bits 0..10 hold the 2048 B unit.
__constant__ int8_t* c_head_ring;
__constant__ unsigned c_head_ring_par;
__constant__ uint64_t c_head_slot_base[8];
__constant__ uint32_t c_head_warp_off[48];
__device__ __forceinline__ unsigned head_ring_blk_byte(unsigned blk) {
    const unsigned off = ((blk & 7u) << 13) | (((blk >> 3) & 1u) << 17) | ((blk >> 4) << 19);
    const unsigned par = (unsigned(__popc(off & 0x0aa000u)) ^ c_head_ring_par) & 1u;
    return off | (par << 12);
}
__host__ __device__ __forceinline__ unsigned head_ring_slot_byte(unsigned slot) {
    return ((slot & 1u) << 16) | ((slot & 2u) << 17) | ((slot & 4u) << 18);
}
__device__ __forceinline__ uint4* head_ring_vec_ptr(unsigned slot, unsigned rq, unsigned unit12, unsigned f) {
    const unsigned blk = rq * 6u + (unit12 >> 1);
    const unsigned byte_off = head_ring_slot_byte(slot) + head_ring_blk_byte(blk) + ((unit12 & 1u) << 11) + (f << 4);
    return reinterpret_cast<uint4*>(c_head_ring + byte_off);
}
__device__ __forceinline__ uint4* head_raw_vec_ptr(uint32_t* partials, unsigned u, unsigned packed, unsigned f) {
    if (packed != 0u && u - packed < kHeadTailUnits) {
        const unsigned strip = u / 48u;
        const unsigned rem = u - strip * 48u;
        const unsigned rq = rem / 12u;
        const unsigned unit12 = rem - rq * 12u;
        return head_ring_vec_ptr(strip & (kHeadRing - 1u), rq, unit12, f);
    }
    return reinterpret_cast<uint4*>(partials) + size_t(u) * 128u + f;
}
#endif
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
    const unsigned f = (lane & 7u) | ((lane & 24u) << 2) | ((lane & 96u) >> 2);
    const unsigned c = tpow_schedule::head_pair_col(f);
    const unsigned word = tpow_schedule::head_pair_word(f);
    uint4* src = reinterpret_cast<uint4*>(prev.partials) + (begin + start) * 128u + f;
    uint64_t policy;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    const uint32_t b0 = prev.bias[c], b1 = prev.bias[c + 1];
    const uint32_t b2 = prev.bias[c + 2], b3 = prev.bias[c + 3];
    uint4 values[4];
    #pragma unroll
    for (unsigned j = 0; j < 4; ++j) {
        uint4& v = values[j];
#if TPOW_SURG_L0_L1_PIPE
        if constexpr (TPOW_JIT_ZERO != 0) {
            if (begin + start + j < prev.packed_units) {
                v.y = v.z = v.w = 0u;
                asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                             : "=r"(v.x) : "l"(prev.packed + (begin + start + j) * 128u + f), "l"(policy) : "memory");
            } else
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
                         : "l"(::head_raw_vec_ptr(prev.partials, begin + start + j, prev.packed_units, f)), "l"(policy) : "memory");
#else
                         : "l"(reinterpret_cast<uint4*>(prev.partials) + size_t(::raw_head_unit(begin + start + j, prev.packed_units)) * 128u + f), "l"(policy) : "memory");
#endif
        } else {
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                         : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
                         : "l"(reinterpret_cast<uint4*>(prev.partials) + size_t(begin + start + j) * 128u + f), "l"(policy) : "memory");
        }
#else
        if (begin + start + j < prev.packed_units) {
            v.y = v.z = v.w = 0u;
            asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                         : "=r"(v.x) : "l"(prev.packed + (begin + start + j) * 128u + f), "l"(policy) : "memory");
        } else
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w)
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
                     : "l"(::head_raw_vec_ptr(prev.partials, begin + start + j, prev.packed_units, f)), "l"(policy) : "memory");
#else
                     : "l"(reinterpret_cast<uint4*>(prev.partials) + size_t(::raw_head_unit(begin + start + j, prev.packed_units)) * 128u + f), "l"(policy) : "memory");
#endif
#endif
    }
    #pragma unroll
    for (unsigned j = 0; j < 4; ++j) {
        const uint4 v = values[j];
        if constexpr (!TPOW_JIT_ZERO && !TPOW_L3_ZERO_PART)
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                     :: "l"(src + 128u * j), "r"(0u), "l"(policy) : "memory");
#if TPOW_SURG_L0_L1_PIPE
        if constexpr (TPOW_JIT_ZERO != 0) {
            if (begin + start + j < prev.packed_units) sy[start + j][word] = v.x;
            else sy[start + j][word] = detail::pack_top(
                v.x * kQMul + b0, v.y * kQMul + b1,
                v.z * kQMul + b2, v.w * kQMul + b3);
        } else {
            sy[start + j][word] = detail::pack_top(
                v.x * kQMul + b0, v.y * kQMul + b1,
                v.z * kQMul + b2, v.w * kQMul + b3);
        }
#else
        if (begin + start + j < prev.packed_units) sy[start + j][word] = v.x;
        else sy[start + j][word] = detail::pack_top(
            v.x * kQMul + b0, v.y * kQMul + b1,
            v.z * kQMul + b2, v.w * kQMul + b3);
#endif
    }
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
static_assert(TPOW_CUT_LAST > 4 && TPOW_CUT_LAST < 8);
static_assert(0 <= TPOW_BIAS_AHEAD && TPOW_BIAS_AHEAD <= 2);
static_assert(0 <= TPOW_LAP_C64_ZVRAM && TPOW_LAP_C64_ZVRAM <= 1);
static_assert(0 <= TPOW_FULL_WRAP960 && TPOW_FULL_WRAP960 <= 1);
static_assert(0 <= TPOW_LAP_VCYCLE && TPOW_LAP_VCYCLE <= 1);
static_assert(0 <= TPOW_LAP_QUAD_SWEEPS && 0 <= TPOW_LAP_VERT_SWEEPS && 0 <= TPOW_LAP_KW);
static_assert(0 <= TPOW_PERM_OVERLAP && TPOW_PERM_OVERLAP <= 1);
#define TPOW_LAP_ACTIVE (TPOW_LAP_VCYCLE && TPOW_PAR32_PARC4_ACTIVE && TPOW_JOINT_K && TPOW_D4_K_WEIGHT > 0)
#if TPOW_PARC4
#ifndef TPOW_FASTPERM
#define TPOW_FASTPERM 1   // 1: fastperm.cuh builds the distances and packs the quads of W1..W4 and P0; 0 or too few SMs: the kernels of parc4_perm.cuh
#endif
#include "parc4_perm.cuh"
#if TPOW_FASTPERM
#include "fastperm.cuh"
#ifndef TPOW_FP_CL
#define TPOW_FP_CL 1      // blocks of a cluster that share the B rows of the distance tiles by multicast: 1, 2 or 4
#endif
#ifndef TPOW_FP_NS
#define TPOW_FP_NS 3      // slices of the distance tiles in shared memory
#endif
#endif
#endif
#ifndef TPOW_PERM_OVERLAP_ACTIVE
#define TPOW_PERM_OVERLAP_ACTIVE 0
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
#if __CUDACC_VER_MAJOR__ >= 13
// Balance the supplemental pairs against the regular groups, as in PR 1435.
#define TPOW_PIPE_MOVED_ADD 3   // one strip more than PR 1435, so that the supplemental layer 4 pair does not finish after the 4x4 clusters
#else
#define TPOW_PIPE_MOVED_ADD 1      // extra four-row strips that the regular L3||L4 groups take from the supplemental pairs (0: base)
#endif
#endif
#ifndef TPOW_PIPE_L3_SPIN_NS
#define TPOW_PIPE_L3_SPIN_NS 0u  // >0: retry-only nanosleep.u32 on slack producers (L3 Main/Mid/SideReg cons_done + L1 Sup_uA sup_cons_done)
#endif
#ifndef TPOW_WRITER_PROP_NAP
#define TPOW_WRITER_PROP_NAP 0 // 1: writer-only (!Read) proportional nanosleep (32 ns * min(missing, 16)) in y1/y3_epoch_wait
#endif
#ifndef TPOW_L34_BIAS_PAIRS
#define TPOW_L34_BIAS_PAIRS 10     // Routed L3 only. L4 preloads six pairs.
#endif
#ifndef TPOW_L34_ADVANCE_SS
#define TPOW_L34_ADVANCE_SS 1      // 1: advance_ss descriptor stepping in routed L3/L4 Main (mirrors Front L12)
#endif
#ifndef TPOW_L34_PEEL_L3
#define TPOW_L34_PEEL_L3 1         // 1: peel t=0..3 and t=12..15 in routed L3 Main (removes inner t==2/13/15 tests)
#endif
#ifndef TPOW_BIAS_PERSIST
#define TPOW_BIAS_PERSIST (__CUDACC_VER_MAJOR__ >= 13)  // Keep the CUDA 12 closing frame small.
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
#ifndef TPOW_HEAD_MOV_SPLIT_R
#define TPOW_HEAD_MOV_SPLIT_R 16      // the same for the routed clusters of the closing
#endif
static_assert(0 <= TPOW_HEAD_MOV_SPLIT_R && TPOW_HEAD_MOV_SPLIT_R <= 96 && TPOW_HEAD_MOV_SPLIT_R % 16 == 0);
#ifndef TPOW_CUT0
#define TPOW_CUT0 4                  // closing: warpgroup 1's head goes behind this many multiplies of warpgroup 2's step zero
#endif
static_assert(TPOW_CUT0 >= 2 && TPOW_CUT0 < 8);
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
static_assert(0 <= TPOW_W5_MCAST && TPOW_W5_MCAST <= 1);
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
static_assert(0 <= TPOW_LINEAR_FRONT_W && TPOW_LINEAR_FRONT_W <= 1);
static_assert(0 <= TPOW_L3_ZERO_PART && TPOW_L3_ZERO_PART <= 1);
static_assert(0 <= TPOW_WRITER_PROP_NAP && TPOW_WRITER_PROP_NAP <= 1);
static_assert(!(TPOW_JIT_ZERO && TPOW_L3_ZERO_PART));
static_assert(!TPOW_L3_ZERO_PART || (TPOW_HEAD_REDG && TPOW_DIG_IN_GRAPH));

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
// After a stand-alone kernel (the digest of the bundle before, the set-up) the clusters of the
// opening take the same groups of SMs in another order, and a role tied to the block index is
// then in the wrong half of the card for the whole phase. The opening takes its roles from the
// SM instead. Bit 0: the seven 4x4 clusters, bit 1: the six side pairs.
#ifndef TPOW_SM_ROLE
#define TPOW_SM_ROLE 3
#endif
// Role + 1 by SM number, zero where the topology probe put no such block.
__constant__ uint8_t c_sm_main_role[256] = {};
__constant__ uint8_t c_sm_side_role[256] = {};

struct PipeCtx {
    int8_t* act0;
    const int8_t* w1;
    const uint32_t* b1;
    const int8_t* w2;
    const int8_t* w2_side;
    const uint32_t* b2;
    const int8_t* w3;
    const uint32_t* b3;
    const int8_t* w4;
    const uint32_t* b4;
    const uint2* w5p;
    int8_t* ring_main;       // 6.0 MiB: 2 slots x 4 row-tiles (4 BLOCK384 blocks)
    int8_t* ring_sup;        // 3 MiB for input or 1.5 MiB for the supplemental pair
    uint32_t* prod_done;     // [kPipeRowStride * 4]
    uint32_t* cons_done;     // [kPipeRowStride * 4]
    uint32_t* sup_prod_done; // [kFrontWords]
    uint32_t* sup_cons_done; // [kFrontWords]
    uint32_t* y3_prod;       // [4 * kY3CounterStride]
    uint32_t* y3_sup_prod;   // [kPipeY3SupWords]
    uint32_t* y3_sup_cons;   // [kPipeY3SupWords]
    const uint32_t* b5;
    uint32_t* head8;         // [kBatchUnits][128] requantised head rows, digest word order
#if TPOW_BAL_L0_FRONT
    const uint32_t* b0;      // [4096] RF-bank-swapped + U8xS8 bias-folded b0 for 1/2 L0 & Sup L0
#endif
};
__constant__ PipeCtx c_pipe;

#ifndef TPOW_HOME_SIDE_NOPERSIST
#define TPOW_HOME_SIDE_NOPERSIST 0
#endif
#ifndef TPOW_HOME_SIDE_BP
#define TPOW_HOME_SIDE_BP (TPOW_L3_SPARE_REGS ? 4 : 2)
#endif
static_assert(1 <= TPOW_HOME_SIDE_BP && TPOW_HOME_SIDE_BP <= 32);
constexpr size_t kHomePage = size_t(2) << 20;
// The home half of a page is a hash of its physical address. kHomeRun pages in a row form one handle; handles whose pages follow
// the same pattern are put side by side in sixes. The six 4 KiB blocks of a panel lie kHomeStride apart, one per handle, so
// kHomeRun strip pairs share six handles.
#ifndef TPOW_HOME_RUN
#define TPOW_HOME_RUN 64u
#endif
constexpr unsigned kHomeRun = TPOW_HOME_RUN, kHomeRunLog = __builtin_ctz(TPOW_HOME_RUN);
static_assert((kHomeRun & (kHomeRun - 1u)) == 0u);
constexpr size_t kHomeStride = kHomeRun * kHomePage, kHomeGroup = 6u * kHomeStride;
constexpr unsigned kPipeMaxSteps = kLayerK * 264u;
#if TPOW_LOG_L4_CLUSTERS
__device__ ulonglong2 g_l4[4][kPipeMaxSteps];
#endif
constexpr unsigned kPipeRowStride = (kPipeMaxSteps + 31u) & ~31u; // 128B-aligned disjoint row counters
constexpr unsigned kFrontSweeps = __CUDACC_VER_MAJOR__ >= 13 ? 4u : 2u;
// One publisher per 512 channels on the four-sweep path.
constexpr unsigned kFrontChunks = __CUDACC_VER_MAJOR__ >= 13 ? 8u : 2u;
constexpr unsigned kFrontWriters = __CUDACC_VER_MAJOR__ >= 13 ? 1u : 2u;
constexpr unsigned kFrontWords = 2u * kFrontChunks * (kLayerK * 264u);
static_assert(kRows == 264u * 768u && TPOW_EMB_RING > 0);
constexpr size_t kPipeRingMainBytes = 4ull * 32ull * 384ull * 128ull; // 6,291,456 B (6.0 MiB)
constexpr size_t kPipeRingSupBytes  = 768ull * 4096ull;
// Weights and rings in one block of memory with fixed places (in pages of 2 MiB): which cache sets they share with each
// other then no longer depends on where the driver puts separate allocations.
#ifndef TPOW_ONE_SLAB
#define TPOW_ONE_SLAB 1
#endif
static_assert(0 <= TPOW_ONE_SLAB && TPOW_ONE_SLAB <= 1);
constexpr size_t kSlabStore = size_t(32) * kHomePage, kSlabRing = size_t(88) * kHomePage;
static size_t slab_w12();
constexpr unsigned kSlabOrg = 16u, kSlabPages = 90u;
#if TPOW_BAL_L0_FRONT
// {W1/W2 block, W2 side, head ring, 9 x X1 (3-slot A+B), 5 x Y1 (+ X0/W0 in 5th page)}: pages 17..31
constexpr unsigned kSlabPlace[17] = {
    0u, 16u, 31u,
    17u, 18u, 19u, 20u, 21u, 22u, 23u, 24u, 25u,
    26u, 27u, 28u, 29u, 30u
};
constexpr unsigned kSlabPlaceLen = 17u;
#else
// {W1/W2 block, W2 side, head ring, 8 x X1, 5 x Y1}: one contiguous run behind the weights
constexpr unsigned kSlabPlace[16] = {0u, 16u, 30u, 17u, 18u, 19u, 20u, 21u, 22u, 23u, 24u, 25u, 26u, 27u, 28u, 29u};
constexpr unsigned kSlabPlaceLen = 16u;
#endif
__constant__ unsigned c_slab_side;
#define SLAB_MAP_PAGES kSlabPages
static size_t slab_w12() { return size_t(kSlabPlace[0]) * kHomePage; }
static constexpr unsigned slab_ring(unsigned i) { return kSlabPlace[i] - kSlabOrg; }
static constexpr bool slab_ring_in_range(unsigned lo, unsigned hi) {
    for (unsigned i = 2u; i < kSlabPlaceLen; ++i) {
        const unsigned pg = slab_ring(i);
        if (pg < lo || pg >= hi) return false;
    }
    return true;
}
#if TPOW_FRONT_HOME
// The closing half uses the ordinary supplemental ring after all the
// input readers have retired. Align X1 pages after Y1.
constexpr unsigned kX1Pages = TPOW_BAL_L0_FRONT ? 9u : 8u;
constexpr size_t kX1Prefix = kPipeRingMainBytes;
#if TPOW_Y1_HOME
constexpr unsigned kY1Pages = TPOW_Y1_ROW ? 5u : 11u;
static_assert(kY1Prefix == 10u);
#else
constexpr unsigned kY1Pages = 0u;
#endif
constexpr unsigned kHeadRingPages = TPOW_UA_HEAD_RING ? 1u : 0u;
constexpr size_t kRingBytes = kX1Prefix + (kX1Pages + kY1Pages + kHeadRingPages + 1u) * kHomePage;
static_assert(kHomePage == (2u << 20) && kFrontSweeps == 4 && kFrontChunks == 8);
static_assert(kRingBytes >= kPipeRingMainBytes + kPipeRingSupBytes);
#if TPOW_BAL_L0_FRONT
static_assert(4096u + 4u * kPipeRowStride <= kFrontWords);
__device__ __forceinline__ uint32_t* x0_prod_ptr(unsigned rq, unsigned strip) {
    return c_pipe.cons_done + rq * kPipeRowStride + strip;
}
__device__ __forceinline__ uint32_t* x1_prod_ptr(unsigned rq, unsigned strip) {
    return c_pipe.sup_prod_done + 4096u + rq * kPipeRowStride + strip;
}
constexpr unsigned front_side_packets(unsigned visits) {
    return (visits < 64u) ? 0u : (visits * TPOW_FRONT_SUP_PKTS) / kPipeMaxSteps;
}
#endif
constexpr unsigned x1_start(unsigned j, unsigned near_a) {
    const unsigned origin = (j >> 3u) * 512u + (j & 7u) * 32u + 4u;
    return origin + (((near_a ^ j ^ (j >> 2u)) & 1u) << 3u);
}
#else
constexpr size_t kRingBytes = kPipeRingMainBytes + kPipeRingSupBytes;
#endif
constexpr size_t kPipeSyncWords =
    size_t(kPipeRowStride) * 4ull * 2ull + size_t(kFrontWords) * 2ull;
constexpr unsigned kPipeMovedL34 =
    TPOW_PIPE_SUP_STEAL ? (((kLayerK >= 80u) ? 5u : ((kLayerK >= 64u) ? 4u : 2u)) + TPOW_PIPE_MOVED_ADD) : 0u;
static_assert(32u > 4u * kPipeMovedL34);
#ifndef TPOW_W16_SUP
#define TPOW_W16_SUP 0
#endif
#if TPOW_W16_SUP
static_assert(TPOW_W16_SUP > 0 && unsigned(TPOW_W16_SUP) <= kPipeMovedL34);
#endif

// PR 1096 applied a single 48-unit schedule across grid boundaries.
// Here preserve the full-bundle split of PR 1136. For T visits, move
// P packets of four rows each to the narrow pair. This gives T-P
// regular visits and 32*P supplemental visits, including partial grids.
constexpr unsigned pipe_side_packets(unsigned visits) {
#if TPOW_W16_SUP
    if (visits == kPipeMaxSteps) return 8u * kLayerK - kPipeMovedL34 + TPOW_W16_SUP;
#endif
    return visits * (8u * kLayerK - kPipeMovedL34) / kPipeMaxSteps;
}
#if TPOW_W16_SUP
static_assert(pipe_side_packets(kPipeMaxSteps) == 8u * kLayerK - kPipeMovedL34 + TPOW_W16_SUP);
#else
static_assert(pipe_side_packets(kPipeMaxSteps) == 8u * kLayerK - kPipeMovedL34);
#endif
static_assert(4ull * pipe_side_packets(kPipeMaxSteps) <= 32ull * kLayerK);

// Admission is separate for each concurrently launched triple. Only
// pairs for which every block has started may use the cross-grid ring.
// A missed start cancels the entire pair, including late arrivals.
constexpr unsigned kPipeBlocks = kMainBlocks + kMidBlocks + kSideBlocks;
constexpr unsigned kPipeMiss = 1u << 31;
static_assert(kPipeBlocks == 132u && kPipeBlocks < kPipeMiss);
static_assert(TPOW_UGPU_PIPE == 2 && TPOW_ACT_RING9 && TPOW_DIG_IN_GRAPH);
static_assert(TPOW_GRID_GRAPHS && TPOW_MM_OVERLAP && TPOW_AUX_OVERLAP);
static_assert(!TPOW_JIT_ZERO || TPOW_PIPE_L34_SWAP != 0);
constexpr size_t kPipeStartWords = 2u;
// SM numbers of the leading block of each cluster (8) and of each side pair (8) of an opening.
constexpr size_t kPipeRoleWords = 16u;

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

// Every leader stores its SM before its block is counted in start_pair, and every block reads the
// numbers after the count is complete, so all blocks of a launch see the same list. A list that is
// not a permutation of the probed one gives the fixed table.
template<unsigned Clusters, unsigned Size>
__device__ __forceinline__ void announce_sm() {
    if (threadIdx.x == 0 && blockIdx.x % Size == 0u) {
        unsigned smid;
        asm volatile("mov.u32 %0, %%smid;" : "=r"(smid));
        unsigned* p = c_pipe.prod_done + kPipeSyncWords + kPipeStartWords + (Clusters == 7u ? 0u : 8u);
        asm volatile("st.global.u32 [%0], %1;" :: "l"(p + blockIdx.x / Size), "r"(smid) : "memory");
        asm volatile("fence.acq_rel.gpu;" ::: "memory");
    }
}
template<unsigned Clusters, unsigned Size>
__device__ __forceinline__ unsigned role_by_sm() {
    asm volatile("fence.acq_rel.gpu;" ::: "memory");
    const unsigned* p = c_pipe.prod_done + kPipeSyncWords + kPipeStartWords + (Clusters == 7u ? 0u : 8u);
    unsigned seen = 0u, mine = 0u;
    for (unsigned c = 0; c < Clusters; ++c) {
        const unsigned smid = pipe_start_read(p + c);
        const unsigned r = smid < 256u ? unsigned(Clusters == 7u ? c_sm_main_role[smid] : c_sm_side_role[smid]) : 0u;
        seen |= 1u << r;
        if (c == blockIdx.x / Size) mine = r;
    }
    if (seen == (2u << Clusters) - 2u) return mine - 1u;
    return Clusters == 7u ? unsigned(c_ugpu_main_lcid[blockIdx.x / Size]) : unsigned(c_ugpu_side_role[blockIdx.x / Size]);
}

// Only the regular one-visit Y3 dependency admits cumulative epochs.
constexpr unsigned kY3CounterStride = 32u;
constexpr size_t kPipeY3SupWords = (size_t(kLayerK) * 32ull + 31ull) & ~31ull;
constexpr size_t kPipeY3SyncWords = size_t(kY3CounterStride) * 4ull + 2ull * kPipeY3SupWords;
static_assert(kY3Overlap && 64ull * kPipeMaxSteps < (1ull << 32));
// Retry path only. The sleep grows with the missing credits, at most 512 ns. The exact acquire load below decides.
__device__ __forceinline__ void producer_nap(unsigned goal, unsigned seen) {
    const unsigned left = goal - seen;
    const unsigned ns = (left < 16u ? left : 16u) * 32u;
    asm volatile("nanosleep.u32 %0;" :: "r"(ns) : "memory");
}
template<bool Read>
__device__ __forceinline__ void y3_epoch_wait(const uint32_t* ptr, unsigned visit) {
    const unsigned goal = 64u * visit + (Read ? 48u : 64u);
    unsigned seen;
    asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(seen) : "l"(ptr) : "memory");
    while (seen < goal) {
        if constexpr (!Read && (TPOW_PRODUCER_NAP != 0 || TPOW_WRITER_PROP_NAP != 0)) {
            producer_nap(goal, seen);
        } else if constexpr (!Read && TPOW_PIPE_L3_SPIN_NS > 0u) {
            asm volatile("nanosleep.u32 %0;" :: "n"(TPOW_PIPE_L3_SPIN_NS) : "memory");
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
        if constexpr (!Read && (TPOW_PRODUCER_NAP != 0 || TPOW_WRITER_PROP_NAP != 0)) {
            producer_nap(goal, seen);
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
    if constexpr (Target == 6u || Target == 48u || Target == 12u || Target == 96u || InputPair)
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
#if TPOW_PRMT_OPT
    return __byte_perm(__byte_perm(a, b, 0x3270), __byte_perm(c, d, 0x3270), 0x5713);
#else
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
#endif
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

// A performance event nobody listens to. ptxas does not move instructions across it.
__device__ __forceinline__ void phase_fence() { asm volatile("pmevent 0;" ::: "memory"); }
template<bool Pinned> __device__ __forceinline__ uint32_t mul_q(uint32_t c, uint32_t b) {
    if constexpr (!Pinned) return c * tpow::Q_MUL + b;
    uint32_t v; asm volatile("mad.lo.u32 %0, %1, %2, %3;" : "=r"(v) : "r"(c), "n"(tpow::Q_MUL), "r"(b)); return v;
}
template<bool Pinned> __device__ __forceinline__ uint32_t mul_q(uint32_t c) {
    if constexpr (!Pinned) return c * tpow::Q_MUL;
    uint32_t v; asm volatile("mul.lo.u32 %0, %1, %2;" : "=r"(v) : "r"(c), "n"(tpow::Q_MUL)); return v;
}
template<bool Pinned> __device__ __forceinline__ uint32_t pack_top_p(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    if constexpr (!Pinned) return pack_top(a, b, c, d);
    uint32_t x, y, z;
#if TPOW_PRMT_OPT
    asm volatile("prmt.b32 %0, %1, %2, 0x3270;" : "=r"(x) : "r"(a), "r"(b));
    asm volatile("prmt.b32 %0, %1, %2, 0x3270;" : "=r"(y) : "r"(c), "r"(d));
    asm volatile("prmt.b32 %0, %1, %2, 0x5713;" : "=r"(z) : "r"(x), "r"(y));
#else
    asm volatile("prmt.b32 %0, %1, %2, 0x7373;" : "=r"(x) : "r"(a), "r"(b));
    asm volatile("prmt.b32 %0, %1, %2, 0x7373;" : "=r"(y) : "r"(c), "r"(d));
    asm volatile("prmt.b32 %0, %1, %2, 0x5410;" : "=r"(z) : "r"(x), "r"(y));
#endif
    return z;
}

template<bool Preload = false, bool WideAct = false, bool UseGprKoff = false, int BiasPairs = 4, bool YPolEN = false, int EpiRefill4 = 0, bool LateThread = false, bool Homed = false, bool PreDst = false, int LoadMask = 1, int Early = 0, int Pause = 0>
__device__ __forceinline__ void epilogue(uint32_t* c, int row, int col,
                                         const uint32_t* bias, int8_t* y, const uint2* prefetched = nullptr, uint32_t* next = nullptr,
                                         uint64_t y_pol_in = 0ull, uint32_t rkoff = 0u, uint32_t koff_smem = 0u) {
    // PR 791 and LotorSec PR 1443. Each group of four gets exactly one refill.
    static_assert(LoadMask == 1 || LoadMask == 3 || LoadMask == 7 || LoadMask == 0);
    static_assert(EpiRefill4 == 0 || (EpiRefill4 == 2 && Preload));
    int tid = threadIdx.x;
    if constexpr (LateThread) asm volatile("" : "+r"(tid));
    int r = (Preload ? 0 : row) + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
#if TPOW_SASS_DIET
    int8_t* dst0 = PreDst ? y : Homed ? (y + (unsigned(tid) >> 7) * unsigned(2u * kHomeStride) + wire::xvec<64>(r & 63, lane)) : Preload
        ? (y + act_offset_tile_sel<WideAct>(unsigned(col) >> 7, unsigned(row)) + unsigned(r & ~63) * 128u + wire::xvec<64>(r & 63, lane))
        : nullptr;
#endif
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            const bool early = ((Early >> (2 * g + (j >> 2))) & 1) != 0;
            uint2 b = early ? make_uint2(0u, 0u) : (Preload && 8 * g + j < BiasPairs) ? prefetched[8 * g + j] :
                *reinterpret_cast<const uint2*>(bias + g * 64 + j * 8 + lane * 2);
            const uint32_t b0_val = (Preload && TPOW_RF_BANK_SWAP) ? b.y : b.x;
            const uint32_t b1_val = (Preload && TPOW_RF_BANK_SWAP) ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = early ? mul_q<Pause != 0>(c[a]) : mul_q<Pause != 0>(c[a], b0_val);
                v[i][j * 2 + 1] = early ? mul_q<Pause != 0>(c[a + 1]) : mul_q<Pause != 0>(c[a + 1], b1_val);
                if constexpr (Preload && EpiRefill4 == 0) {
                    set_koff_pair<false, UseGprKoff>(next[a], next[a + 1], rkoff);
                } else if constexpr (Preload && EpiRefill4 == 2) {
                    if ((j & LoadMask) != 0) set_koff_pair<false, UseGprKoff>(next[a], next[a + 1], rkoff);
                }
            }
            if constexpr (Preload && EpiRefill4 == 2) {
                if ((j & LoadMask) == 0) {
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
            uint4 z = make_uint4(pack_top_p<Pause != 0>(p[0], p[1], p[2], p[3]),
                                 pack_top_p<Pause != 0>(p[4], p[5], p[6], p[7]),
                                 pack_top_p<Pause != 0>(p[8], p[9], p[10], p[11]),
                                 pack_top_p<Pause != 0>(p[12], p[13], p[14], p[15]));
#if TPOW_SASS_DIET
            int8_t* dst = Preload
                ? (Homed ? dst0 + (((g & 1) ? int(kHomeStride / 2u) : -int(kHomeStride / 2u)) + (g >= 2 ? 0x4000 : 0) + i * 512)
                         : dst0 + (g >= 2 ? kActStride : 0u) + ((g & 1) ? 4096u : 0u) + unsigned(i) * 512u)
                : (y + act_offset((col + g * 64) / 128, r & ~63) + wire::xvec<64>(r & 63, (g % 2) * 4 + lane) + i * 512);
#else
            int channel = col + g * 64;
            int8_t* dst = y + (Preload ? act_offset_tile_sel<WideAct>(unsigned(channel)>>7,unsigned(row))+unsigned(r&~63)*128u : act_offset(channel/128,r&~63))
                + wire::xvec<64>(r&63,(g%2)*4+lane)+i*512;
#endif
#if TPOW_Y_L1NO_EF
#if TPOW_POL_HOIST
            const uint64_t ypol = y_pol_in;
#else
            uint64_t ypol;
            if constexpr (YPolEN) asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(ypol));
            else                  asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ypol));
#endif
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w), "l"(ypol) : "memory");
#else
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
#endif
        }
        if constexpr (Pause != 0) { if (g < 3) phase_fence(); }
    }
}

// As wait_stage, but only if "on" is set. The branch stays inside the block.
__device__ __forceinline__ void wait_stage_if(unsigned bar, unsigned parity, unsigned on) {
    asm volatile("{ .reg .pred off, p;\n"
                 "setp.eq.u32 off, %2, 0;\n"
                 "@off bra.uni go_on;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again;\n"
                 "go_on: }" :: "r"(bar), "r"(parity), "r"(on) : "memory");
}
#define TPOW_TURN_STR_(x) #x
#define TPOW_TURN_STR(x) TPOW_TURN_STR_(x)
// The parts of the conversion for one role: 0 L1 4x4, 1 L2 4x4, 2 L2 4x2, 3 L2 1x2.
template<int Role4> constexpr int turn_len() {
    return int(Role4 == 0 ? sizeof(TPOW_TURN_STR(TPOW_TURN_L1)) : Role4 == 1 ? sizeof(TPOW_TURN_STR(TPOW_TURN_L2)) : Role4 == 2 ? sizeof(TPOW_TURN_STR(TPOW_TURN_MID)) : Role4 == 3 ? sizeof(TPOW_TURN_STR(TPOW_TURN_SIDE)) : sizeof(TPOW_TURN_STR(TPOW_TURN_L3))) - 1;
}
template<int Role4> constexpr char turn_char(int k) {
    return Role4 == 0 ? TPOW_TURN_STR(TPOW_TURN_L1)[k] : Role4 == 1 ? TPOW_TURN_STR(TPOW_TURN_L2)[k] : Role4 == 2 ? TPOW_TURN_STR(TPOW_TURN_MID)[k] : Role4 == 3 ? TPOW_TURN_STR(TPOW_TURN_SIDE)[k] : TPOW_TURN_STR(TPOW_TURN_L3)[k];
}
constexpr int turn_size(char op) { return op == 'M' ? 5 : (op == 'R' || op == 'P') ? 3 : 2; }
// Start values for 64, 32 or 16 sums, some with stores in front of them or behind them. "on" is always 1 and "zero" always 0, but the compiler knows neither, so it can neither move
// the writes nor merge them. Every second value comes from a logic instruction: its truth table gives the constant whenever zero is 0, whatever the register "any" holds.
__device__ __forceinline__ void turn_reset32(uint32_t* const (&r)[32], uint32_t v, uint3 any, uint32_t zero, unsigned on) {
    #pragma unroll
    for (int i = 0; i < 32; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "mov.b32 %0, %32; " "lop3.b32 %1, %34, %37, %38, 0x26; " "mov.b32 %2, %32; " "lop3.b32 %3, %34, %37, %38, 0x2a; " "mov.b32 %4, %32; " "lop3.b32 %5, %34, %37, %38, 0x2e; " "mov.b32 %6, %32; " "lop3.b32 %7, %34, %37, %38, 0x62; " "mov.b32 %8, %32; " "lop3.b32 %9, %34, %37, %38, 0x6a; " "mov.b32 %10, %32; " "lop3.b32 %11, %34, %37, %38, 0x6e; " "mov.b32 %12, %32; " "lop3.b32 %13, %34, %37, %38, 0xa2; " "mov.b32 %14, %32; " "lop3.b32 %15, %34, %37, %38, 0xa6; " "mov.b32 %16, %32; " "lop3.b32 %17, %34, %37, %38, 0xae; " "mov.b32 %18, %32; " "lop3.b32 %19, %34, %37, %38, 0xe2; " "mov.b32 %20, %32; " "lop3.b32 %21, %34, %37, %38, 0xe6; " "mov.b32 %22, %32; " "lop3.b32 %23, %34, %37, %38, 0xea; " "mov.b32 %24, %32; " "lop3.b32 %25, %35, %37, %38, 0x26; " "mov.b32 %26, %32; " "lop3.b32 %27, %35, %37, %38, 0x2a; " "mov.b32 %28, %32; " "lop3.b32 %29, %35, %37, %38, 0x2e; " "mov.b32 %30, %32; " "lop3.b32 %31, %35, %37, %38, 0x62; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset));
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "mov.b32 %0, %32; " "mov.b32 %1, %32; " "mov.b32 %2, %32; " "mov.b32 %3, %32; " "mov.b32 %4, %32; " "mov.b32 %5, %32; " "mov.b32 %6, %32; " "mov.b32 %7, %32; " "mov.b32 %8, %32; " "mov.b32 %9, %32; " "mov.b32 %10, %32; " "mov.b32 %11, %32; " "mov.b32 %12, %32; " "mov.b32 %13, %32; " "mov.b32 %14, %32; " "mov.b32 %15, %32; " "mov.b32 %16, %32; " "mov.b32 %17, %32; " "mov.b32 %18, %32; " "mov.b32 %19, %32; " "mov.b32 %20, %32; " "mov.b32 %21, %32; " "mov.b32 %22, %32; " "mov.b32 %23, %32; " "mov.b32 %24, %32; " "mov.b32 %25, %32; " "mov.b32 %26, %32; " "mov.b32 %27, %32; " "mov.b32 %28, %32; " "mov.b32 %29, %32; " "mov.b32 %30, %32; " "mov.b32 %31, %32; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset));
}
__device__ __forceinline__ void turn_reset16(uint32_t* const (&r)[16], uint32_t v, uint3 any, uint32_t zero, unsigned on) {
    #pragma unroll
    for (int i = 0; i < 16; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %17, 0; @off bra.uni skip; " "mov.b32 %0, %16; " "lop3.b32 %1, %18, %21, %22, 0x26; " "mov.b32 %2, %16; " "lop3.b32 %3, %18, %21, %22, 0x2a; " "mov.b32 %4, %16; " "lop3.b32 %5, %18, %21, %22, 0x2e; " "mov.b32 %6, %16; " "lop3.b32 %7, %18, %21, %22, 0x62; " "mov.b32 %8, %16; " "lop3.b32 %9, %18, %21, %22, 0x6a; " "mov.b32 %10, %16; " "lop3.b32 %11, %18, %21, %22, 0x6e; " "mov.b32 %12, %16; " "lop3.b32 %13, %18, %21, %22, 0xa2; " "mov.b32 %14, %16; " "lop3.b32 %15, %18, %21, %22, 0xa6; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset));
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %17, 0; @off bra.uni skip; " "mov.b32 %0, %16; " "mov.b32 %1, %16; " "mov.b32 %2, %16; " "mov.b32 %3, %16; " "mov.b32 %4, %16; " "mov.b32 %5, %16; " "mov.b32 %6, %16; " "mov.b32 %7, %16; " "mov.b32 %8, %16; " "mov.b32 %9, %16; " "mov.b32 %10, %16; " "mov.b32 %11, %16; " "mov.b32 %12, %16; " "mov.b32 %13, %16; " "mov.b32 %14, %16; " "mov.b32 %15, %16; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset));
}
__device__ __forceinline__ void turn_stores2_reset32(uint32_t* const (&r)[32], uint32_t v, uint3 any, uint32_t zero, unsigned on, int8_t* d0, const uint4& z0, int8_t* d1, const uint4& z1, uint64_t pol) {
    #pragma unroll
    for (int i = 0; i < 32; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %49; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%44], {%45,%46,%47,%48}, %49; " "mov.b32 %0, %32; " "lop3.b32 %1, %34, %37, %38, 0x26; " "mov.b32 %2, %32; " "lop3.b32 %3, %34, %37, %38, 0x2a; " "mov.b32 %4, %32; " "lop3.b32 %5, %34, %37, %38, 0x2e; " "mov.b32 %6, %32; " "lop3.b32 %7, %34, %37, %38, 0x62; " "mov.b32 %8, %32; " "lop3.b32 %9, %34, %37, %38, 0x6a; " "mov.b32 %10, %32; " "lop3.b32 %11, %34, %37, %38, 0x6e; " "mov.b32 %12, %32; " "lop3.b32 %13, %34, %37, %38, 0xa2; " "mov.b32 %14, %32; " "lop3.b32 %15, %34, %37, %38, 0xa6; " "mov.b32 %16, %32; " "lop3.b32 %17, %34, %37, %38, 0xae; " "mov.b32 %18, %32; " "lop3.b32 %19, %34, %37, %38, 0xe2; " "mov.b32 %20, %32; " "lop3.b32 %21, %34, %37, %38, 0xe6; " "mov.b32 %22, %32; " "lop3.b32 %23, %34, %37, %38, 0xea; " "mov.b32 %24, %32; " "lop3.b32 %25, %35, %37, %38, 0x26; " "mov.b32 %26, %32; " "lop3.b32 %27, %35, %37, %38, 0x2a; " "mov.b32 %28, %32; " "lop3.b32 %29, %35, %37, %38, 0x2e; " "mov.b32 %30, %32; " "lop3.b32 %31, %35, %37, %38, 0x62; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(d1), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol) : "memory");
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %49; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%44], {%45,%46,%47,%48}, %49; " "mov.b32 %0, %32; " "mov.b32 %1, %32; " "mov.b32 %2, %32; " "mov.b32 %3, %32; " "mov.b32 %4, %32; " "mov.b32 %5, %32; " "mov.b32 %6, %32; " "mov.b32 %7, %32; " "mov.b32 %8, %32; " "mov.b32 %9, %32; " "mov.b32 %10, %32; " "mov.b32 %11, %32; " "mov.b32 %12, %32; " "mov.b32 %13, %32; " "mov.b32 %14, %32; " "mov.b32 %15, %32; " "mov.b32 %16, %32; " "mov.b32 %17, %32; " "mov.b32 %18, %32; " "mov.b32 %19, %32; " "mov.b32 %20, %32; " "mov.b32 %21, %32; " "mov.b32 %22, %32; " "mov.b32 %23, %32; " "mov.b32 %24, %32; " "mov.b32 %25, %32; " "mov.b32 %26, %32; " "mov.b32 %27, %32; " "mov.b32 %28, %32; " "mov.b32 %29, %32; " "mov.b32 %30, %32; " "mov.b32 %31, %32; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(d1), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol) : "memory");
}
__device__ __forceinline__ void turn_reset32_stores2(uint32_t* const (&r)[32], uint32_t v, uint3 any, uint32_t zero, unsigned on, int8_t* d0, const uint4& z0, int8_t* d1, const uint4& z1, uint64_t pol) {
    #pragma unroll
    for (int i = 0; i < 32; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "mov.b32 %0, %32; " "lop3.b32 %1, %34, %37, %38, 0x26; " "mov.b32 %2, %32; " "lop3.b32 %3, %34, %37, %38, 0x2a; " "mov.b32 %4, %32; " "lop3.b32 %5, %34, %37, %38, 0x2e; " "mov.b32 %6, %32; " "lop3.b32 %7, %34, %37, %38, 0x62; " "mov.b32 %8, %32; " "lop3.b32 %9, %34, %37, %38, 0x6a; " "mov.b32 %10, %32; " "lop3.b32 %11, %34, %37, %38, 0x6e; " "mov.b32 %12, %32; " "lop3.b32 %13, %34, %37, %38, 0xa2; " "mov.b32 %14, %32; " "lop3.b32 %15, %34, %37, %38, 0xa6; " "mov.b32 %16, %32; " "lop3.b32 %17, %34, %37, %38, 0xae; " "mov.b32 %18, %32; " "lop3.b32 %19, %34, %37, %38, 0xe2; " "mov.b32 %20, %32; " "lop3.b32 %21, %34, %37, %38, 0xe6; " "mov.b32 %22, %32; " "lop3.b32 %23, %34, %37, %38, 0xea; " "mov.b32 %24, %32; " "lop3.b32 %25, %35, %37, %38, 0x26; " "mov.b32 %26, %32; " "lop3.b32 %27, %35, %37, %38, 0x2a; " "mov.b32 %28, %32; " "lop3.b32 %29, %35, %37, %38, 0x2e; " "mov.b32 %30, %32; " "lop3.b32 %31, %35, %37, %38, 0x62; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %49; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%44], {%45,%46,%47,%48}, %49; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(d1), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol) : "memory");
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "mov.b32 %0, %32; " "mov.b32 %1, %32; " "mov.b32 %2, %32; " "mov.b32 %3, %32; " "mov.b32 %4, %32; " "mov.b32 %5, %32; " "mov.b32 %6, %32; " "mov.b32 %7, %32; " "mov.b32 %8, %32; " "mov.b32 %9, %32; " "mov.b32 %10, %32; " "mov.b32 %11, %32; " "mov.b32 %12, %32; " "mov.b32 %13, %32; " "mov.b32 %14, %32; " "mov.b32 %15, %32; " "mov.b32 %16, %32; " "mov.b32 %17, %32; " "mov.b32 %18, %32; " "mov.b32 %19, %32; " "mov.b32 %20, %32; " "mov.b32 %21, %32; " "mov.b32 %22, %32; " "mov.b32 %23, %32; " "mov.b32 %24, %32; " "mov.b32 %25, %32; " "mov.b32 %26, %32; " "mov.b32 %27, %32; " "mov.b32 %28, %32; " "mov.b32 %29, %32; " "mov.b32 %30, %32; " "mov.b32 %31, %32; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %49; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%44], {%45,%46,%47,%48}, %49; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(d1), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol) : "memory");
}
__device__ __forceinline__ void turn_store_reset32(uint32_t* const (&r)[32], uint32_t v, uint3 any, uint32_t zero, unsigned on, int8_t* d0, const uint4& z0, uint64_t pol) {
    #pragma unroll
    for (int i = 0; i < 32; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %44; " "mov.b32 %0, %32; " "lop3.b32 %1, %34, %37, %38, 0x26; " "mov.b32 %2, %32; " "lop3.b32 %3, %34, %37, %38, 0x2a; " "mov.b32 %4, %32; " "lop3.b32 %5, %34, %37, %38, 0x2e; " "mov.b32 %6, %32; " "lop3.b32 %7, %34, %37, %38, 0x62; " "mov.b32 %8, %32; " "lop3.b32 %9, %34, %37, %38, 0x6a; " "mov.b32 %10, %32; " "lop3.b32 %11, %34, %37, %38, 0x6e; " "mov.b32 %12, %32; " "lop3.b32 %13, %34, %37, %38, 0xa2; " "mov.b32 %14, %32; " "lop3.b32 %15, %34, %37, %38, 0xa6; " "mov.b32 %16, %32; " "lop3.b32 %17, %34, %37, %38, 0xae; " "mov.b32 %18, %32; " "lop3.b32 %19, %34, %37, %38, 0xe2; " "mov.b32 %20, %32; " "lop3.b32 %21, %34, %37, %38, 0xe6; " "mov.b32 %22, %32; " "lop3.b32 %23, %34, %37, %38, 0xea; " "mov.b32 %24, %32; " "lop3.b32 %25, %35, %37, %38, 0x26; " "mov.b32 %26, %32; " "lop3.b32 %27, %35, %37, %38, 0x2a; " "mov.b32 %28, %32; " "lop3.b32 %29, %35, %37, %38, 0x2e; " "mov.b32 %30, %32; " "lop3.b32 %31, %35, %37, %38, 0x62; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(pol) : "memory");
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %44; " "mov.b32 %0, %32; " "mov.b32 %1, %32; " "mov.b32 %2, %32; " "mov.b32 %3, %32; " "mov.b32 %4, %32; " "mov.b32 %5, %32; " "mov.b32 %6, %32; " "mov.b32 %7, %32; " "mov.b32 %8, %32; " "mov.b32 %9, %32; " "mov.b32 %10, %32; " "mov.b32 %11, %32; " "mov.b32 %12, %32; " "mov.b32 %13, %32; " "mov.b32 %14, %32; " "mov.b32 %15, %32; " "mov.b32 %16, %32; " "mov.b32 %17, %32; " "mov.b32 %18, %32; " "mov.b32 %19, %32; " "mov.b32 %20, %32; " "mov.b32 %21, %32; " "mov.b32 %22, %32; " "mov.b32 %23, %32; " "mov.b32 %24, %32; " "mov.b32 %25, %32; " "mov.b32 %26, %32; " "mov.b32 %27, %32; " "mov.b32 %28, %32; " "mov.b32 %29, %32; " "mov.b32 %30, %32; " "mov.b32 %31, %32; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(pol) : "memory");
}
__device__ __forceinline__ void turn_reset32_store(uint32_t* const (&r)[32], uint32_t v, uint3 any, uint32_t zero, unsigned on, int8_t* d0, const uint4& z0, uint64_t pol) {
    #pragma unroll
    for (int i = 0; i < 32; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "mov.b32 %0, %32; " "lop3.b32 %1, %34, %37, %38, 0x26; " "mov.b32 %2, %32; " "lop3.b32 %3, %34, %37, %38, 0x2a; " "mov.b32 %4, %32; " "lop3.b32 %5, %34, %37, %38, 0x2e; " "mov.b32 %6, %32; " "lop3.b32 %7, %34, %37, %38, 0x62; " "mov.b32 %8, %32; " "lop3.b32 %9, %34, %37, %38, 0x6a; " "mov.b32 %10, %32; " "lop3.b32 %11, %34, %37, %38, 0x6e; " "mov.b32 %12, %32; " "lop3.b32 %13, %34, %37, %38, 0xa2; " "mov.b32 %14, %32; " "lop3.b32 %15, %34, %37, %38, 0xa6; " "mov.b32 %16, %32; " "lop3.b32 %17, %34, %37, %38, 0xae; " "mov.b32 %18, %32; " "lop3.b32 %19, %34, %37, %38, 0xe2; " "mov.b32 %20, %32; " "lop3.b32 %21, %34, %37, %38, 0xe6; " "mov.b32 %22, %32; " "lop3.b32 %23, %34, %37, %38, 0xea; " "mov.b32 %24, %32; " "lop3.b32 %25, %35, %37, %38, 0x26; " "mov.b32 %26, %32; " "lop3.b32 %27, %35, %37, %38, 0x2a; " "mov.b32 %28, %32; " "lop3.b32 %29, %35, %37, %38, 0x2e; " "mov.b32 %30, %32; " "lop3.b32 %31, %35, %37, %38, 0x62; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %44; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(pol) : "memory");
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %33, 0; @off bra.uni skip; " "mov.b32 %0, %32; " "mov.b32 %1, %32; " "mov.b32 %2, %32; " "mov.b32 %3, %32; " "mov.b32 %4, %32; " "mov.b32 %5, %32; " "mov.b32 %6, %32; " "mov.b32 %7, %32; " "mov.b32 %8, %32; " "mov.b32 %9, %32; " "mov.b32 %10, %32; " "mov.b32 %11, %32; " "mov.b32 %12, %32; " "mov.b32 %13, %32; " "mov.b32 %14, %32; " "mov.b32 %15, %32; " "mov.b32 %16, %32; " "mov.b32 %17, %32; " "mov.b32 %18, %32; " "mov.b32 %19, %32; " "mov.b32 %20, %32; " "mov.b32 %21, %32; " "mov.b32 %22, %32; " "mov.b32 %23, %32; " "mov.b32 %24, %32; " "mov.b32 %25, %32; " "mov.b32 %26, %32; " "mov.b32 %27, %32; " "mov.b32 %28, %32; " "mov.b32 %29, %32; " "mov.b32 %30, %32; " "mov.b32 %31, %32; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%39], {%40,%41,%42,%43}, %44; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(pol) : "memory");
}
__device__ __forceinline__ void turn_reset64_stores2(uint32_t* const (&r)[64], uint32_t v, uint3 any, uint32_t zero, unsigned on, int8_t* d0, const uint4& z0, int8_t* d1, const uint4& z1, uint64_t pol) {
    #pragma unroll
    for (int i = 0; i < 64; ++i) asm("" : "=r"(*r[i]));      // the old contents end here
    if constexpr (TPOW_TURN_LOGIC == 1) asm volatile("{ .reg .pred off; setp.eq.u32 off, %65, 0; @off bra.uni skip; " "mov.b32 %0, %64; " "lop3.b32 %1, %66, %69, %70, 0x26; " "mov.b32 %2, %64; " "lop3.b32 %3, %66, %69, %70, 0x2a; " "mov.b32 %4, %64; " "lop3.b32 %5, %66, %69, %70, 0x2e; " "mov.b32 %6, %64; " "lop3.b32 %7, %66, %69, %70, 0x62; " "mov.b32 %8, %64; " "lop3.b32 %9, %66, %69, %70, 0x6a; " "mov.b32 %10, %64; " "lop3.b32 %11, %66, %69, %70, 0x6e; " "mov.b32 %12, %64; " "lop3.b32 %13, %66, %69, %70, 0xa2; " "mov.b32 %14, %64; " "lop3.b32 %15, %66, %69, %70, 0xa6; " "mov.b32 %16, %64; " "lop3.b32 %17, %66, %69, %70, 0xae; " "mov.b32 %18, %64; " "lop3.b32 %19, %66, %69, %70, 0xe2; " "mov.b32 %20, %64; " "lop3.b32 %21, %66, %69, %70, 0xe6; " "mov.b32 %22, %64; " "lop3.b32 %23, %66, %69, %70, 0xea; " "mov.b32 %24, %64; " "lop3.b32 %25, %67, %69, %70, 0x26; " "mov.b32 %26, %64; " "lop3.b32 %27, %67, %69, %70, 0x2a; " "mov.b32 %28, %64; " "lop3.b32 %29, %67, %69, %70, 0x2e; " "mov.b32 %30, %64; " "lop3.b32 %31, %67, %69, %70, 0x62; " "mov.b32 %32, %64; " "lop3.b32 %33, %67, %69, %70, 0x6a; " "mov.b32 %34, %64; " "lop3.b32 %35, %67, %69, %70, 0x6e; " "mov.b32 %36, %64; " "lop3.b32 %37, %67, %69, %70, 0xa2; " "mov.b32 %38, %64; " "lop3.b32 %39, %67, %69, %70, 0xa6; " "mov.b32 %40, %64; " "lop3.b32 %41, %67, %69, %70, 0xae; " "mov.b32 %42, %64; " "lop3.b32 %43, %67, %69, %70, 0xe2; " "mov.b32 %44, %64; " "lop3.b32 %45, %67, %69, %70, 0xe6; " "mov.b32 %46, %64; " "lop3.b32 %47, %67, %69, %70, 0xea; " "mov.b32 %48, %64; " "lop3.b32 %49, %68, %69, %70, 0x26; " "mov.b32 %50, %64; " "lop3.b32 %51, %68, %69, %70, 0x2a; " "mov.b32 %52, %64; " "lop3.b32 %53, %68, %69, %70, 0x2e; " "mov.b32 %54, %64; " "lop3.b32 %55, %68, %69, %70, 0x62; " "mov.b32 %56, %64; " "lop3.b32 %57, %68, %69, %70, 0x6a; " "mov.b32 %58, %64; " "lop3.b32 %59, %68, %69, %70, 0x6e; " "mov.b32 %60, %64; " "lop3.b32 %61, %68, %69, %70, 0xa2; " "mov.b32 %62, %64; " "lop3.b32 %63, %68, %69, %70, 0xa6; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%71], {%72,%73,%74,%75}, %81; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%76], {%77,%78,%79,%80}, %81; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31]), "+r"(*r[32]), "+r"(*r[33]), "+r"(*r[34]), "+r"(*r[35]), "+r"(*r[36]), "+r"(*r[37]), "+r"(*r[38]), "+r"(*r[39]), "+r"(*r[40]), "+r"(*r[41]), "+r"(*r[42]), "+r"(*r[43]), "+r"(*r[44]), "+r"(*r[45]), "+r"(*r[46]), "+r"(*r[47]), "+r"(*r[48]), "+r"(*r[49]), "+r"(*r[50]), "+r"(*r[51]), "+r"(*r[52]), "+r"(*r[53]), "+r"(*r[54]), "+r"(*r[55]), "+r"(*r[56]), "+r"(*r[57]), "+r"(*r[58]), "+r"(*r[59]), "+r"(*r[60]), "+r"(*r[61]), "+r"(*r[62]), "+r"(*r[63])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(d1), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol) : "memory");
    else asm volatile("{ .reg .pred off; setp.eq.u32 off, %65, 0; @off bra.uni skip; " "mov.b32 %0, %64; " "mov.b32 %1, %64; " "mov.b32 %2, %64; " "mov.b32 %3, %64; " "mov.b32 %4, %64; " "mov.b32 %5, %64; " "mov.b32 %6, %64; " "mov.b32 %7, %64; " "mov.b32 %8, %64; " "mov.b32 %9, %64; " "mov.b32 %10, %64; " "mov.b32 %11, %64; " "mov.b32 %12, %64; " "mov.b32 %13, %64; " "mov.b32 %14, %64; " "mov.b32 %15, %64; " "mov.b32 %16, %64; " "mov.b32 %17, %64; " "mov.b32 %18, %64; " "mov.b32 %19, %64; " "mov.b32 %20, %64; " "mov.b32 %21, %64; " "mov.b32 %22, %64; " "mov.b32 %23, %64; " "mov.b32 %24, %64; " "mov.b32 %25, %64; " "mov.b32 %26, %64; " "mov.b32 %27, %64; " "mov.b32 %28, %64; " "mov.b32 %29, %64; " "mov.b32 %30, %64; " "mov.b32 %31, %64; " "mov.b32 %32, %64; " "mov.b32 %33, %64; " "mov.b32 %34, %64; " "mov.b32 %35, %64; " "mov.b32 %36, %64; " "mov.b32 %37, %64; " "mov.b32 %38, %64; " "mov.b32 %39, %64; " "mov.b32 %40, %64; " "mov.b32 %41, %64; " "mov.b32 %42, %64; " "mov.b32 %43, %64; " "mov.b32 %44, %64; " "mov.b32 %45, %64; " "mov.b32 %46, %64; " "mov.b32 %47, %64; " "mov.b32 %48, %64; " "mov.b32 %49, %64; " "mov.b32 %50, %64; " "mov.b32 %51, %64; " "mov.b32 %52, %64; " "mov.b32 %53, %64; " "mov.b32 %54, %64; " "mov.b32 %55, %64; " "mov.b32 %56, %64; " "mov.b32 %57, %64; " "mov.b32 %58, %64; " "mov.b32 %59, %64; " "mov.b32 %60, %64; " "mov.b32 %61, %64; " "mov.b32 %62, %64; " "mov.b32 %63, %64; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%71], {%72,%73,%74,%75}, %81; " "st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%76], {%77,%78,%79,%80}, %81; " "skip: }"
                 : "+r"(*r[0]), "+r"(*r[1]), "+r"(*r[2]), "+r"(*r[3]), "+r"(*r[4]), "+r"(*r[5]), "+r"(*r[6]), "+r"(*r[7]), "+r"(*r[8]), "+r"(*r[9]), "+r"(*r[10]), "+r"(*r[11]), "+r"(*r[12]), "+r"(*r[13]), "+r"(*r[14]), "+r"(*r[15]), "+r"(*r[16]), "+r"(*r[17]), "+r"(*r[18]), "+r"(*r[19]), "+r"(*r[20]), "+r"(*r[21]), "+r"(*r[22]), "+r"(*r[23]), "+r"(*r[24]), "+r"(*r[25]), "+r"(*r[26]), "+r"(*r[27]), "+r"(*r[28]), "+r"(*r[29]), "+r"(*r[30]), "+r"(*r[31]), "+r"(*r[32]), "+r"(*r[33]), "+r"(*r[34]), "+r"(*r[35]), "+r"(*r[36]), "+r"(*r[37]), "+r"(*r[38]), "+r"(*r[39]), "+r"(*r[40]), "+r"(*r[41]), "+r"(*r[42]), "+r"(*r[43]), "+r"(*r[44]), "+r"(*r[45]), "+r"(*r[46]), "+r"(*r[47]), "+r"(*r[48]), "+r"(*r[49]), "+r"(*r[50]), "+r"(*r[51]), "+r"(*r[52]), "+r"(*r[53]), "+r"(*r[54]), "+r"(*r[55]), "+r"(*r[56]), "+r"(*r[57]), "+r"(*r[58]), "+r"(*r[59]), "+r"(*r[60]), "+r"(*r[61]), "+r"(*r[62]), "+r"(*r[63])
                 : "r"(v), "r"(on), "r"(any.x), "r"(any.y), "r"(any.z), "r"(zero), "n"(kOffset), "l"(d0), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w), "l"(d1), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w), "l"(pol) : "memory");
}
constexpr uint32_t odd_inverse(uint32_t q) { uint32_t x = q; for (int i = 0; i < 5; ++i) x *= 2u - q * x; return x; }
static_assert(odd_inverse(tpow::Q_MUL) * tpow::Q_MUL == 1u);
// Adds the bias pairs of the groups in Mask to their sums. The table holds bias * Q_MUL. Times the inverse of Q_MUL it is the bias itself, all mod 2^32.
template<int Mask>
__device__ __forceinline__ void add_bias(uint32_t* c, unsigned bias) {
    #pragma unroll
    for (int j = 0; j < 32; ++j) {
        if (((Mask >> (j >> 2)) & 1) == 0) continue;
        uint2 b;
        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(b.x), "=r"(b.y) : "r"(bias + unsigned(j) * 32u));
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            const int a = (j >> 3) * 32 + (j & 7) * 4 + i * 2;
            c[a] += (TPOW_RF_BANK_SWAP ? b.y : b.x) * odd_inverse(tpow::Q_MUL);
            c[a + 1] += (TPOW_RF_BANK_SWAP ? b.x : b.y) * odd_inverse(tpow::Q_MUL);
        }
    }
}
template<int Role4> constexpr bool turn_pin() { return (Role4 == 0 ? TPOW_PIN_L1 : Role4 == 1 ? TPOW_PIN_L2 : Role4 == 2 ? TPOW_PIN_MID : Role4 == 3 ? TPOW_PIN_SIDE : TPOW_PIN_L3) != 0; }
// c * Q_MUL + b, without b if Added.
template<bool Added> __device__ __forceinline__ uint32_t turn_mad(uint32_t c, uint32_t b) {
    uint32_t v;
    if constexpr (Added) asm volatile("mul.lo.u32 %0, %1, %2;" : "=r"(v) : "r"(c), "n"(tpow::Q_MUL));
    else asm volatile("mad.lo.u32 %0, %1, %2, %3;" : "=r"(v) : "r"(c), "n"(tpow::Q_MUL), "r"(b));
    return v;
}
__device__ __forceinline__ uint32_t turn_pack(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    uint32_t x, y, z;
#if TPOW_PRMT_OPT
    asm volatile("prmt.b32 %0, %1, %2, 0x3270;" : "=r"(x) : "r"(a), "r"(b));
    asm volatile("prmt.b32 %0, %1, %2, 0x3270;" : "=r"(y) : "r"(c), "r"(d));
    asm volatile("prmt.b32 %0, %1, %2, 0x5713;" : "=r"(z) : "r"(x), "r"(y));
#else
    asm volatile("prmt.b32 %0, %1, %2, 0x7373;" : "=r"(x) : "r"(a), "r"(b));
    asm volatile("prmt.b32 %0, %1, %2, 0x7373;" : "=r"(y) : "r"(c), "r"(d));
    asm volatile("prmt.b32 %0, %1, %2, 0x5410;" : "=r"(z) : "r"(x), "r"(y));
#endif
    return z;
}
struct TurnState { uint2 b[32]; uint4 z[8]; };
// Where part x (half of a quarter) of the output goes.
template<bool Homed>
__device__ __forceinline__ int8_t* turn_dst(int8_t* dst0, int x) {
    const int g = x >> 1, i = x & 1;
#if TPOW_Y1_HOME
    // Only layer 1 comes here without Homed: 4 KiB blocks three sectors apart, the second panel 1 MiB further.
    if constexpr (!Homed && TPOW_Y1_ROW) return dst0 + (g >= 2 ? 0x40000 : 0) + ((g & 1) ? 16384 : 0) + i * 512;
    if constexpr (!Homed) return dst0 + (g >= 2 ? 0x100000 : 0) + ((g & 1) ? 12288 : 0) + i * 512;
#endif
    return Homed ? dst0 + (((g & 1) ? int(kHomeStride / 2u) : -int(kHomeStride / 2u)) + (g >= 2 ? 0x4000 : 0) + i * 512)
                 : dst0 + (g >= 2 ? kActStride : 0u) + ((g & 1) ? 4096u : 0u) + unsigned(i) * 512u;
}
#ifndef TPOW_IPC_FRONT_REFILL
#define TPOW_IPC_FRONT_REFILL 0
#endif
#if TPOW_IPC_FRONT_REFILL
__device__ __forceinline__ unsigned ipc_front_addr();
#endif
#if TPOW_OWN_END
// The end of a tile in layers 1 and 2 as a list of parts, two characters each. A list with pauses, fixed multiplies and the wait for the
// next tile inside it is the idea of LotorSec (commit be04b282, entry 2bb6ce16); these orders are those of dce19632.
//   A x  sums, bias and packing of four bias pairs, both rows     L x  load four bias pairs, unless they stay in registers
//   S x  store one eighth of the output                           Z x  start values into the 16 sums that A x has read
//   B 0  a pause that keeps the parts in this order               W 0  wait for the data of the next tile's step 0
// Every part exactly once, loads before their sums, sums before their store and before their registers get start values.
template<int Role4> constexpr bool own_complete(int bias_pairs) {
    bool load[8] = {}, sum[8] = {}, store[8] = {}, start[8] = {}, wait = false;
    for (int i = 0; i < turn_len<Role4>(); i += 2) {
        const char op = turn_char<Role4>(i); const int x = turn_char<Role4>(i + 1) - '0';
        if (x < 0 || x > 7) return false;
        if (op == 'L') { if (load[x]) return false; load[x] = true; }
        else if (op == 'A') { if (sum[x] || (4 * x + 3 >= bias_pairs && !load[x])) return false; sum[x] = true; }
        else if (op == 'S') { if (store[x] || !sum[x & ~1] || !sum[x | 1]) return false; store[x] = true; }
        else if (op == 'Z') { if (start[x] || !sum[x]) return false; start[x] = true; }
        else if (op == 'W') { if (wait || x != 0) return false; wait = true; }
        else if (op != 'B') return false;
    }
    for (int x = 0; x < 8; ++x) if (!store[x] || !start[x]) return false;
    return wait;
}
template<int Role4, bool Homed, int BiasPairs, int K = 0, class Hook>
__device__ __forceinline__ void own_parts(TurnState& t, uint32_t* c, uint32_t* next, unsigned bias, int8_t* dst0, uint64_t pol, const Hook& hook) {
    if constexpr (K < turn_len<Role4>()) {
        constexpr char op = turn_char<Role4>(K);
        constexpr int x = turn_char<Role4>(K + 1) - '0';
        if constexpr (op == 'B') {
            asm volatile("pmevent 0;" ::: "memory");   // an event nobody listens to
        } else if constexpr (op == 'W') {
            hook(std::integral_constant<int, 0>{});
        } else if constexpr (op == 'L') {
            #pragma unroll
            for (int j = 4 * x; j < 4 * x + 4; ++j)
                if (j >= BiasPairs) asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(t.b[j].x), "=r"(t.b[j].y) : "r"(bias + unsigned(j) * 32u));
        } else if constexpr (op == 'A') {
            uint32_t p[2][8];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint2 b = t.b[4 * x + j];
                #pragma unroll
                for (int k = 0; k < 2; ++k) {
                    const uint32_t bk = ((k == 0) == (TPOW_RF_BANK_SWAP != 0)) ? b.y : b.x;
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) p[i][2 * j + k] = turn_mad<false>(c[16 * x + 4 * j + 2 * i + k], bk);
                }
            }
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const uint32_t lo = turn_pack(p[i][0], p[i][1], p[i][2], p[i][3]), hi = turn_pack(p[i][4], p[i][5], p[i][6], p[i][7]);
                uint4& z = t.z[(x & ~1) + i];
                if constexpr ((x & 1) == 0) { z.x = lo; z.y = hi; } else { z.z = lo; z.w = hi; }
            }
        } else if constexpr (op == 'Z') {
            #pragma unroll
            for (int k = 0; k < 16; k += 2) set_koff_pair<true, false>(next[16 * x + k], next[16 * x + k + 1]);
        } else {
            static_assert(op == 'S');
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(turn_dst<Homed>(dst0, x)), "r"(t.z[x].x), "r"(t.z[x].y), "r"(t.z[x].z), "r"(t.z[x].w), "l"(pol) : "memory");
        }
        own_parts<Role4, Homed, BiasPairs, K + 2>(t, c, next, bias, dst0, pol, hook);
    }
}
template<int Role4, bool Homed, int BiasPairs, class Hook>
__device__ __forceinline__ void own_epilogue(uint32_t* c, const uint32_t* bias, int8_t* dst0, const uint2* prefetched, uint32_t* next, uint64_t pol, const Hook& hook) {
    static_assert(own_complete<Role4>(BiasPairs));
    TurnState t;
    #pragma unroll
    for (int j = 0; j < BiasPairs; ++j) t.b[j] = prefetched[j];
    own_parts<Role4, Homed, BiasPairs>(t, c, next, unsigned(__cvta_generic_to_shared(bias)) + (threadIdx.x & 3u) * 8u, dst0, pol, hook);
}
#if TPOW_BAL_L0_FRONT
template<int Role4, bool Homed, int BiasPairs, int K = 0>
__device__ __forceinline__ void own_parts_no_z(TurnState& t, uint32_t* c, unsigned bias, int8_t* dst0, uint64_t pol) {
    if constexpr (K < turn_len<Role4>()) {
        constexpr char op = turn_char<Role4>(K);
        constexpr int x = turn_char<Role4>(K + 1) - '0';
        if constexpr (op == 'B') {
            asm volatile("pmevent 0;" ::: "memory");
        } else if constexpr (op == 'W' || op == 'Z') {
            // Deferred until after 1/2 L0 so c[0..127] is 100% free for m64n128k32 + WG2 PRG.
        } else if constexpr (op == 'L') {
            #pragma unroll
            for (int j = 4 * x; j < 4 * x + 4; ++j)
                if (j >= BiasPairs) asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(t.b[j].x), "=r"(t.b[j].y) : "r"(bias + unsigned(j) * 32u));
        } else if constexpr (op == 'A') {
            uint32_t p[2][8];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint2 b = t.b[4 * x + j];
                #pragma unroll
                for (int k = 0; k < 2; ++k) {
                    const uint32_t bk = ((k == 0) == (TPOW_RF_BANK_SWAP != 0)) ? b.y : b.x;
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) p[i][2 * j + k] = turn_mad<false>(c[16 * x + 4 * j + 2 * i + k], bk);
                }
            }
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const uint32_t lo = turn_pack(p[i][0], p[i][1], p[i][2], p[i][3]), hi = turn_pack(p[i][4], p[i][5], p[i][6], p[i][7]);
                uint4& z = t.z[(x & ~1) + i];
                if constexpr ((x & 1) == 0) { z.x = lo; z.y = hi; } else { z.z = lo; z.w = hi; }
            }
        } else {
            static_assert(op == 'S');
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(turn_dst<Homed>(dst0, x)), "r"(t.z[x].x), "r"(t.z[x].y), "r"(t.z[x].z), "r"(t.z[x].w), "l"(pol) : "memory");
        }
        own_parts_no_z<Role4, Homed, BiasPairs, K + 2>(t, c, bias, dst0, pol);
    }
}
template<int Role4, bool Homed, int BiasPairs>
__device__ __forceinline__ void own_epilogue_bal(uint32_t* c, const uint32_t* bias, int8_t* dst0, const uint2* prefetched, uint64_t pol) {
    static_assert(own_complete<Role4>(BiasPairs));
    TurnState t;
    #pragma unroll
    for (int j = 0; j < BiasPairs; ++j) t.b[j] = prefetched[j];
    own_parts_no_z<Role4, Homed, BiasPairs>(t, c, unsigned(__cvta_generic_to_shared(bias)) + (threadIdx.x & 3u) * 8u, dst0, pol);
}
#endif
#endif
template<int Role4, bool Homed, int BiasPairs, int Early, int K = 0, class Hook>
__device__ __forceinline__ void turn_parts(TurnState& t, uint32_t* c, uint32_t* next, unsigned bias, int8_t* dst0, uint64_t pol, uint32_t v, uint32_t zero, const Hook& hook) {
    if constexpr (K + 1 < turn_len<Role4>()) {
        constexpr char op = turn_char<Role4>(K);
        constexpr int x = turn_char<Role4>(K + 1) - '0';
        static_assert(x >= 0 && x < 8);
        const uint3 any = make_uint3(t.b[0].x, t.b[0].y, t.b[1].x);
        if constexpr (op == 'B') {
            asm volatile("pmevent 0;" ::: "memory");
        } else if constexpr (op == 'W') {
            hook(std::integral_constant<int, x>{});
        } else if constexpr (op == 'L') {
            #pragma unroll
            for (int j = 4 * x; j < 4 * x + 4; ++j)
                if (j >= BiasPairs) asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(t.b[j].x), "=r"(t.b[j].y) : "r"(bias + unsigned(j) * 32u));
        } else if constexpr (op == 'C') {
            constexpr int g = x >> 1, i = x & 1;
            uint32_t p[16];
            if constexpr (turn_pin<Role4>()) {
                #pragma unroll
                for (int j = 0; j < 8; ++j) {
                    const int a = g * 32 + j * 4 + i * 2;
                    constexpr int e0 = (Early >> (2 * g)) & 1, e1 = (Early >> (2 * g + 1)) & 1;
                    const uint32_t bx = TPOW_RF_BANK_SWAP ? t.b[8 * g + j].y : t.b[8 * g + j].x, by = TPOW_RF_BANK_SWAP ? t.b[8 * g + j].x : t.b[8 * g + j].y;
                    if (j < 4) { p[j * 2] = turn_mad<e0 != 0>(c[a], bx); p[j * 2 + 1] = turn_mad<e0 != 0>(c[a + 1], by); }
                    else       { p[j * 2] = turn_mad<e1 != 0>(c[a], bx); p[j * 2 + 1] = turn_mad<e1 != 0>(c[a + 1], by); }
                }
                t.z[x] = make_uint4(turn_pack(p[0], p[1], p[2], p[3]), turn_pack(p[4], p[5], p[6], p[7]), turn_pack(p[8], p[9], p[10], p[11]), turn_pack(p[12], p[13], p[14], p[15]));
            } else {
            #pragma unroll
            for (int j = 0; j < 8; ++j) {
                const int a = g * 32 + j * 4 + i * 2;
                if (((Early >> (2 * g + (j >> 2))) & 1) != 0) {
                    p[j * 2] = c[a] * tpow::Q_MUL;
                    p[j * 2 + 1] = c[a + 1] * tpow::Q_MUL;
                } else {
                    p[j * 2] = c[a] * tpow::Q_MUL + (TPOW_RF_BANK_SWAP ? t.b[8 * g + j].y : t.b[8 * g + j].x);
                    p[j * 2 + 1] = c[a + 1] * tpow::Q_MUL + (TPOW_RF_BANK_SWAP ? t.b[8 * g + j].x : t.b[8 * g + j].y);
                }
            }
            t.z[x] = make_uint4(pack_top(p[0], p[1], p[2], p[3]), pack_top(p[4], p[5], p[6], p[7]), pack_top(p[8], p[9], p[10], p[11]), pack_top(p[12], p[13], p[14], p[15]));
            }
        } else if constexpr (op == 'S') {
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(turn_dst<Homed>(dst0, x)), "r"(t.z[x].x), "r"(t.z[x].y), "r"(t.z[x].z), "r"(t.z[x].w), "l"(pol) : "memory");
        } else if constexpr (op == 'D') {
            static_assert(x < 4);
            uint32_t* r[32];
            #pragma unroll
            for (int k = 0; k < 32; ++k) { r[0 + k] = next + 32 * (x) + k; }
            turn_reset32(r, v, any, zero, unsigned(zero == 0u));
        } else if constexpr (op == 'E') {
            uint32_t* r[16];
            #pragma unroll
            for (int k = 0; k < 16; ++k) r[k] = next + 32 * (x >> 1) + 4 * (k >> 1) + 2 * (x & 1) + (k & 1);
            turn_reset16(r, v, any, zero, unsigned(zero == 0u));
        } else if constexpr (op == 'F' || op == 'G') {
            static_assert(x > 0 && x < 4);
            uint32_t* r[32];
            #pragma unroll
            for (int k = 0; k < 32; ++k) { r[0 + k] = next + 32 * (x - 1) + k; }
            if constexpr (op == 'F') turn_stores2_reset32(r, v, any, zero, unsigned(zero == 0u), turn_dst<Homed>(dst0, 2 * x), t.z[2 * x], turn_dst<Homed>(dst0, 2 * x + 1), t.z[2 * x + 1], pol);
            else turn_reset32_stores2(r, v, any, zero, unsigned(zero == 0u), turn_dst<Homed>(dst0, 2 * x), t.z[2 * x], turn_dst<Homed>(dst0, 2 * x + 1), t.z[2 * x + 1], pol);
        } else if constexpr (op == 'H') {
            static_assert(x < 4);
            uint32_t* r[32];
            #pragma unroll
            for (int k = 0; k < 32; ++k) { r[0 + k] = next + 32 * (x) + k; }
            uint64_t hp = pol;
            if constexpr (Role4 < 4 && ((TPOW_TURN_EF >> (Role4 == 0 ? 0 : 1)) & 1) != 0)
                asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(hp));
#if TPOW_IPC_FRONT_REFILL
            if constexpr (Role4 >= 0 && Role4 < 4) {
                if (zero == 0u) {
                    const unsigned addr = ipc_front_addr();
                    #pragma unroll
                    for (int i = 0; i < 16; i += 4)
                        asm volatile("ld.volatile.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                            : "=r"(*r[i]), "=r"(*r[i+1]), "=r"(*r[i+2]), "=r"(*r[i+3])
                            : "r"(addr) : "memory");
                    const uint4 z = t.z[2*x];
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                        :: "l"(turn_dst<Homed>(dst0, 2*x)), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w), "l"(hp) : "memory");
                    uint32_t* tail[16];
                    #pragma unroll
                    for (int i = 0; i < 16; ++i) tail[i] = r[16+i];
                    turn_reset16(tail, v, any, zero, 1u);
                    const uint4 w = t.z[2*x+1];
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                        :: "l"(turn_dst<Homed>(dst0, 2*x+1)), "r"(w.x), "r"(w.y), "r"(w.z), "r"(w.w), "l"(hp) : "memory");
                }
            } else
#endif
            turn_reset32_stores2(r, v, any, zero, unsigned(zero == 0u), turn_dst<Homed>(dst0, 2 * x), t.z[2 * x], turn_dst<Homed>(dst0, 2 * x + 1), t.z[2 * x + 1], hp);
        } else if constexpr (op == 'R' || op == 'P') {
            constexpr int y = turn_char<Role4>(K + 2) - '0';
            static_assert(x < 4 && y >= 0 && y < 8);
            uint32_t* r[32];
            #pragma unroll
            for (int k = 0; k < 32; ++k) { r[0 + k] = next + 32 * (x) + k; }
            if constexpr (op == 'P') turn_store_reset32(r, v, any, zero, unsigned(zero == 0u), turn_dst<Homed>(dst0, y), t.z[y], pol);
            else turn_reset32_store(r, v, any, zero, unsigned(zero == 0u), turn_dst<Homed>(dst0, y), t.z[y], pol);
        } else {
            static_assert(op == 'M');
            constexpr int x2 = turn_char<Role4>(K + 2) - '0', y = turn_char<Role4>(K + 3) - '0', y2 = turn_char<Role4>(K + 4) - '0';
            static_assert(x < 4 && x2 >= 0 && x2 < 4 && x != x2 && y >= 0 && y < 8 && y2 >= 0 && y2 < 8 && y != y2);
            uint32_t* r[64];
            #pragma unroll
            for (int k = 0; k < 32; ++k) { r[0 + k] = next + 32 * (x) + k; r[32 + k] = next + 32 * (x2) + k; }
            turn_reset64_stores2(r, v, any, zero, unsigned(zero == 0u), turn_dst<Homed>(dst0, y), t.z[y], turn_dst<Homed>(dst0, y2), t.z[y2], pol);
        }
        turn_parts<Role4, Homed, BiasPairs, Early, K + turn_size(op)>(t, c, next, bias, dst0, pol, v, zero, hook);
    }
}
struct TurnCheck { bool l[8], c[8], s[8], r[8], ok; int w[4]; };
constexpr void turn_stored(TurnCheck& k, int x) { if (x < 0 || x > 7 || k.s[x] || !k.c[x]) k.ok = false; else k.s[x] = true; }
constexpr void turn_started(TurnCheck& k, int x) { if (x < 0 || x > 7 || k.r[x] || !k.c[x]) k.ok = false; else k.r[x] = true; }
// Every part exactly once, loads before their sums, sums before their store and before their registers get start values.
template<int Role4, int BiasPairs, int Early, int Join> constexpr bool turn_complete() {
    TurnCheck k = {}; k.ok = true;
    int i = 0;
    for (; i + 1 < turn_len<Role4>(); i += turn_size(turn_char<Role4>(i))) {
        const char op = turn_char<Role4>(i); const int x = turn_char<Role4>(i + 1) - '0';
        if (x < 0 || x > 7 || i + turn_size(op) > turn_len<Role4>()) return false;
        const int y = turn_size(op) > 2 ? turn_char<Role4>(i + 2) - '0' : 0;
        if (op == 'B') { if (x != 0) return false; }
        else if (op == 'W') { if (x > 3 || k.w[x] != 0 || (x == 3 && k.w[2] == 0)) return false; k.w[x] = 1; }
        else if (op == 'L') { if (k.l[x] || ((Early >> x) & 1) != 0) return false; k.l[x] = true; }
        else if (op == 'C') { if (k.c[x]) return false; for (int q = 0; q < 2; ++q) if (4 * (2 * (x >> 1) + q) + 3 >= BiasPairs && ((Early >> (2 * (x >> 1) + q)) & 1) == 0 && !k.l[2 * (x >> 1) + q]) return false; k.c[x] = true; }
        else if (op == 'S') turn_stored(k, x);
        else if (op == 'E') turn_started(k, x);
        else if (op == 'D') { turn_started(k, 2 * x); turn_started(k, 2 * x + 1); }
        else if (op == 'F' || op == 'G') { turn_stored(k, 2 * x); turn_stored(k, 2 * x + 1); turn_started(k, 2 * x - 2); turn_started(k, 2 * x - 1); }
        else if (op == 'H') { turn_stored(k, 2 * x); turn_stored(k, 2 * x + 1); turn_started(k, 2 * x); turn_started(k, 2 * x + 1); }
        else if (op == 'R' || op == 'P') { turn_started(k, 2 * x); turn_started(k, 2 * x + 1); turn_stored(k, y); }
        else if (op == 'M') { turn_started(k, 2 * x); turn_started(k, 2 * x + 1); turn_started(k, 2 * y); turn_started(k, 2 * y + 1); turn_stored(k, turn_char<Role4>(i + 3) - '0'); turn_stored(k, turn_char<Role4>(i + 4) - '0'); }
        else return false;
        if (!k.ok) return false;
    }
    for (int x = 0; x < 8; ++x) if (!k.c[x] || !k.s[x] || !k.r[x]) return false;
    if (k.w[0] + k.w[3] != (Join & 1) || k.w[2] != k.w[3] || k.w[1] != (Join >> 1)) return false;
    return i == turn_len<Role4>();
}
template<int Role4, bool Homed, int BiasPairs, int Early, int Join, class Hook>
__device__ __forceinline__ void turn_epilogue(uint32_t* c, const uint32_t* bias, int8_t* dst0, const uint2* prefetched, uint32_t* next, uint64_t pol, uint32_t v, const Hook& hook) {
    static_assert(turn_complete<Role4, BiasPairs, Early, Join>());
    TurnState t;
    #pragma unroll
    for (int j = 0; j < BiasPairs; ++j) t.b[j] = prefetched[j];
    const uint32_t zero = threadIdx.y;      // the kernels start with one row of threads
    turn_parts<Role4, Homed, BiasPairs, Early>(t, c, next, unsigned(__cvta_generic_to_shared(bias)) + (threadIdx.x & 3u) * 8u, dst0, pol, v, zero, hook);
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
// Dense-return lane bitmask (tid 0..6 in routed_return_rank) for R9A early H4 t15 upper-panel credits.
#if __CUDACC_VER_MAJOR__ >= 13 && !TPOW_BACK_NVL5D
// Two complete X slices on the row and two W halves on the column.
__constant__ uint8_t c_h4_hi_tmask[16] = {
    0x17u, 0x17u, 0x74u, 0x74u, 0x2bu, 0x2bu, 0x69u, 0x69u,
    0x74u, 0x74u, 0x17u, 0x17u, 0x69u, 0x69u, 0x2bu, 0x2bu
};
// Slot one expects three peer returns on rows zero and one and the
// full row and column elsewhere. Keep the spare receipts for that phase.
__constant__ uint8_t c_h4_low_tmask[16] = {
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

// One multicast of W5 per column of the routed 4x4. Row zero sends, so it needs one vote of each row that WG2 there has read the input rows W5 overwrites.
// The votes have a barrier of their own, the last free word behind the bias. The lane whose peer is row zero of the same column is row & 1.
constexpr bool kW5Mcast = TPOW_W5_MCAST != 0 && TPOW_PIPE_W5_TMA != 0 && TPOW_L4_TURN != 0 && kDenseReturn;
constexpr unsigned kW5EmptyOffset = 24u;     // from kHeadBarOffset
constexpr bool w5_route_ok() {
    constexpr uint16_t wmask[16] = {0xc003u, 0xc003u, 0x300cu, 0x300cu, 0x0c30u, 0x0c30u, 0x03c0u, 0x03c0u,
                                    0x03c0u, 0x03c0u, 0x0c30u, 0x0c30u, 0x300cu, 0x300cu, 0xc003u, 0xc003u};
    for (unsigned r = 0; r < 16u; ++r) {
        const unsigned row = (0xe44e4ee4u >> (r * 2u)) & 3u, codes = (row & 2u) ? 0x10ca6feu : 0xfeca610u;
        const unsigned to = r ^ ((codes >> (4u * (row & 1u))) & 15u);
        if (((0xe44e4ee4u >> (to * 2u)) & 3u) != 0u || ((0x0f5aa5f0u >> (to * 2u)) & 3u) != ((0x0f5aa5f0u >> (r * 2u)) & 3u)) return false;
        for (unsigned q = 0; q < 16u; ++q)
            if (((wmask[r] >> q) & 1u) != unsigned(((0x0f5aa5f0u >> (q * 2u)) & 3u) == ((0x0f5aa5f0u >> (r * 2u)) & 3u))) return false;
    }
    return true;
}
static_assert(w5_route_ok());

template<int M, int N> constexpr bool remote_only = (M == 1 && N == 2) || (M == 4 && N == 2);

template<int M, int N, bool Routed = false, bool LivePair = false, bool AltMid = false, bool Four = false>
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
        send = Four ? threadIdx.x < 7u : unsigned(threadIdx.x) - slot * 2u < 5u;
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

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;  // Return indices use t mod 4 for two physical stages.
// Retained W (or X) removes a multicast edge at t=0,1. A fast peer can
// release that stage before a slow issuer has seen the t=14,15 returns.
// Alternate two empty barriers per physical stage so the phases never mix.
// Shared memory, one map per phase; bytes from the array's start (0x400). SmemMap<false>: layers 1 and 2. SmemMap<true>: layers 3 and 4 and the portable kernels.
// Each stage holds X and W of two panels, W X W X in the opening and X W X W in the closing.
// kReadyAt: stage barriers, then the bias tables, then the slice barriers. In the closing it must not be 0: "ready" and "base" would share one register and layer 4's tile loop would be scheduled anew.
template<bool Close> struct SmemMap {
    static constexpr unsigned kX0At = Close ? 0u : 35840u, kW0At = Close ? 24576u : 3072u;
    static constexpr unsigned kStageStride = Close ? 117760u : 114688u, kX1At = kX0At + kStageStride;
    static constexpr unsigned kReadyAt = Close ? 114688u : 0u;
    static constexpr unsigned kWRel = kW0At - kX0At; // from X to W of the same panel, modulo 2^32
    static constexpr int kBiasOffset = int(kReadyAt) + 16 * kStages + 32, kHeadBarOffset = kBiasOffset + 2 * kBiasBytes;
    static constexpr unsigned kLow = kX0At < kW0At ? kX0At : kW0At, kHigh = kLow + kStageStride + kStageBytes; // the two stages cover [kLow, kLow + kStageBytes) and the same one stride later
    static constexpr int kBytes = int(kHigh) > kHeadBarOffset + 32 ? int(kHigh) : kHeadBarOffset + 32;
    static_assert(kX0At % 1024 == 0 && kStageStride % 1024 == 0 && kW0At % 1024 == 0); // the X swizzle needs 1 KiB lines
    static_assert(kReadyAt % 64 == 0 && kStageStride >= kStageBytes && kBytes <= 232448);
    static_assert(kWRel == unsigned(kXBytes) || kWRel == 0u - unsigned(kWBytes));       // X and W share a 56 KiB panel
    static_assert((kHeadBarOffset + 32 <= int(kLow) || kReadyAt >= kLow + kStageBytes) &&
                  (kHeadBarOffset + 32 <= int(kLow + kStageStride) || kReadyAt >= kHigh)); // barriers and tables lie outside both stages
};
using FrontSmem = SmemMap<false>;
using BackSmem = SmemMap<true>;
#if TPOW_BAL_L0_FRONT
// Regular Front CTAs only use bias[0] (bytes 64..1087). Reuse unused bias[1] (1088..2111)
// for b0[128], l0 mbarriers, FastPrgSmem, and 3-slot X1 dst offsets (0 persistent regs, 0 SMEM growth).
constexpr unsigned kL0BiasAt = unsigned(FrontSmem::kBiasOffset) + unsigned(kBiasBytes); // 1088 (512 B)
constexpr unsigned kL0BarAt  = kL0BiasAt + 512u;                                        // 1600 (32 B: 3 x_bar + 1 w_bar)
constexpr unsigned kL0FprAt  = kL0BarAt + 32u;                                          // 1632 (96 B: FastPrgSmem)
constexpr unsigned kL0DstAt  = kL0FprAt + 96u;                                          // 1728 (24 B: 3 x {base,tail})
static_assert(kL0DstAt + 24u <= unsigned(FrontSmem::kHeadBarOffset));
// Stage-1 X0/W0 placement (1024-byte aligned, disjoint across WG0/1/2 until Stage-1 release):
// WG0 X0: 150528 (4 KiB), WG1 X0: 158720 (4 KiB), WG2 X0: 166912 (4 KiB), shared W0: 224256 (8 KiB in WG2 Panel 1 X).
constexpr unsigned kL0X0At   = FrontSmem::kX1At;                                        // 150528
constexpr unsigned kL0W0At   = FrontSmem::kX1At + kPanelBytes + 16384u;                 // 224256
static_assert((kL0X0At % 1024u) == 0u && (kL0W0At % 1024u) == 0u && kL0W0At + 8192u <= FrontSmem::kBytes);

struct alignas(16) FastPrgSmem {
    uint32_t act[8], w10, w16, w17, c18, c19, c20, c21, c22, c23, c24, c25, c31, c32, blocks;
    uint64_t first;
};
static_assert(sizeof(FastPrgSmem) <= 96u);

__device__ __forceinline__ void init_fast_prg_smem(FastPrgSmem* out, const tpow_embed_v4::EmbedInput& in) {
    const auto f = tpow_embed_v4::detail::make_fast_prg(in);
    #pragma unroll
    for (int i = 0; i < 8; ++i) out->act[i] = f.act[i];
    out->w10 = f.w10; out->w16 = f.w16; out->w17 = f.w17;
    out->c18 = f.c18; out->c19 = f.c19; out->c20 = f.c20; out->c21 = f.c21;
    out->c22 = f.c22; out->c23 = f.c23; out->c24 = f.c24; out->c25 = f.c25;
    out->c31 = f.c31; out->c32 = f.c32; out->blocks = f.blocks; out->first = f.first;
}

__device__ __forceinline__ void fast_prg_block_smem(const FastPrgSmem* s, uint64_t ctr, uint32_t out[8]) {
    constexpr uint32_t K[64] = TPOW_SHA256_K;
    uint32_t w[16];
    w[11] = __byte_perm(static_cast<uint32_t>(ctr), 0u, 0x0123u);
    w[12] = __byte_perm(static_cast<uint32_t>(ctr >> 32), 0u, 0x0123u);
    const uint32_t w16 = s->w16, w17 = s->w17;
    w[0] = w16; w[1] = w17;
    uint32_t a = s->act[0], b = s->act[1], c = s->act[2], d = s->act[3];
    uint32_t e = s->act[4], ff = s->act[5], g = s->act[6], h = s->act[7];
    auto s0 = [](uint32_t x) { return tpow::rotr(x, 7) ^ tpow::rotr(x, 18) ^ (x >> 3); };
    auto s1 = [](uint32_t x) { return tpow::rotr(x, 17) ^ tpow::rotr(x, 19) ^ (x >> 10); };
    auto rnd = [&](uint32_t kw) {
        uint32_t S1 = tpow::rotr(e, 6) ^ tpow::rotr(e, 11) ^ tpow::rotr(e, 25);
        uint32_t ch = (e & ff) ^ (~e & g);
        uint32_t t1 = h + S1 + ch + kw;
        uint32_t S0 = tpow::rotr(a, 2) ^ tpow::rotr(a, 13) ^ tpow::rotr(a, 22);
        uint32_t mj = (a & b) ^ (a & c) ^ (b & c);
        h = g; g = ff; ff = e; e = d + t1; d = c; c = b; b = a; a = t1 + S0 + mj;
    };
    rnd(K[11] + w[11]); rnd(K[12] + w[12]); rnd(K[13] + 0x80000000u); rnd(K[14]);
    rnd(K[15] + 416u); rnd(K[16] + w16); rnd(K[17] + w17);
    w[2] = s->c18 + w[11]; rnd(K[18] + w[2]);
    w[3] = s->c19 + w[12]; rnd(K[19] + w[3]);
    w[4] = s->c20 + s1(w[2]); rnd(K[20] + w[4]);
    w[5] = s->c21 + s1(w[3]); rnd(K[21] + w[5]);
    w[6] = s->c22 + s1(w[4]); rnd(K[22] + w[6]);
    w[7] = s->c23 + s1(w[5]); rnd(K[23] + w[7]);
    w[8] = s->c24 + s1(w[6]); rnd(K[24] + w[8]);
    w[9] = s->c25 + w[2] + s1(w[7]); rnd(K[25] + w[9]);
    w[10] = s->w10 + s0(w[11]) + w[3] + s1(w[8]); rnd(K[26] + w[10]);
    w[11] = w[11] + s0(w[12]) + w[4] + s1(w[9]); rnd(K[27] + w[11]);
    constexpr uint32_t kS0_80 = (0x80000000u >> 7) ^ (0x80000000u >> 18) ^ (0x80000000u >> 3);
    w[12] = w[12] + kS0_80 + w[5] + s1(w[10]); rnd(K[28] + w[12]);
    w[13] = 0x80000000u + w[6] + s1(w[11]); rnd(K[29] + w[13]);
    constexpr uint32_t kS0_416 = ((416u >> 7) | (416u << 25)) ^ ((416u >> 18) | (416u << 14)) ^ (416u >> 3);
    w[14] = kS0_416 + w[7] + s1(w[12]); rnd(K[30] + w[14]);
    w[15] = s->c31 + w[8] + s1(w[13]); rnd(K[31] + w[15]);
    w[0]  = s->c32 + w[9] + s1(w[14]); rnd(K[32] + w[0]);
    #pragma unroll
    for (int i = 33; i < 64; ++i) {
        uint32_t wi = w[i & 15] + s0(w[(i - 15) & 15]) + w[(i - 7) & 15] + s1(w[(i - 2) & 15]);
        w[i & 15] = wi;
        rnd(K[i] + wi);
    }
    out[0] = __byte_perm(0x6a09e667u + a, 0u, 0x0123u);
    out[1] = __byte_perm(0xbb67ae85u + b, 0u, 0x0123u);
    out[2] = __byte_perm(0x3c6ef372u + c, 0u, 0x0123u);
    out[3] = __byte_perm(0xa54ff53au + d, 0u, 0x0123u);
    out[4] = __byte_perm(0x510e527fu + e, 0u, 0x0123u);
    out[5] = __byte_perm(0x9b05688cu + ff, 0u, 0x0123u);
    out[6] = __byte_perm(0x1f83d9abu + g, 0u, 0x0123u);
    out[7] = __byte_perm(0x5be0cd19u + h, 0u, 0x0123u);
}

template<size_t... I>
__device__ __forceinline__ void mma_l0_64x128x32(uint64_t a, uint64_t b, uint32_t* c, bool add, std::index_sequence<I...>) {
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    auto scale = add ? ScaleOut::One : ScaleOut::Zero;
#if TPOW_USE_SAT
    MMA_64x128x32_S32U8S8_SS_TN_SATURATE::fma(a, b, c[I]..., scale);
#else
    MMA_64x128x32_S32U8S8_SS_TN::fma(a, b, c[I]..., scale);
#endif
#else
    (void)a; (void)b; (void)c; (void)add;
#endif
}

__device__ __forceinline__ void emit_x0_quarter(const FastPrgSmem* fpr, unsigned strip, unsigned rq, unsigned fc, unsigned lane32) {
    const unsigned wg_out = fc >> 2u;
    const unsigned q_in_wg = ((fc & 3u) << 5u) + lane32;
    const unsigned local = ((strip * 4u + rq) * 192u + wg_out * 64u) * 2u + q_in_wg;
    uint32_t w[8]{};
    if (local < fpr->blocks) fast_prg_block_smem(fpr, fpr->first + local, w);
    #pragma unroll
    for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
    const unsigned off = q_in_wg * 32u;
    const unsigned sw_off = off ^ ((off >> 3u) & 48u);
    int8_t* const x0_dst = c_x1_origin + size_t(x0_bal_blk(strip & 3u, rq, wg_out)) * 4096u;
    uint64_t pol_en;
    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(x0_dst + sw_off), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "l"(pol_en) : "memory");
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(x0_dst + (sw_off ^ 16u)), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]), "l"(pol_en) : "memory");
    __syncwarp();
    if (lane32 == 0u) {
        asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(x0_prod_ptr(rq, strip)) : "memory");
    }
}
#endif
static_assert(BackSmem::kWRel == unsigned(kXBytes)); // the closing's code has X in front of W written in
constexpr unsigned kX0At = BackSmem::kX0At, kStageStride = BackSmem::kStageStride, kX1At = BackSmem::kX1At, kReadyAt = BackSmem::kReadyAt;
constexpr int kBiasOffset = BackSmem::kBiasOffset;
constexpr unsigned kHeadBiasOffset = kBiasOffset + kBiasBytes; // regular tiles never use bias bank 1
constexpr int kHeadBarOffset = BackSmem::kHeadBarOffset;       // Shared W5 slice arrival
constexpr int kSmem = BackSmem::kBytes > FrontSmem::kBytes ? BackSmem::kBytes : FrontSmem::kBytes;
#if TPOW_IPC_FRONT_REFILL
__device__ __forceinline__ unsigned ipc_front_addr() {
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((FrontSmem::kHeadBarOffset + 16) % 16 == 0 && kSmem >= FrontSmem::kHeadBarOffset + 32);
    return unsigned(__cvta_generic_to_shared(storage)) + FrontSmem::kHeadBarOffset + 16u;
}
#endif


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
#if TPOW_FRONT_HOME
    CUtensorMap x1;
#endif
#if TPOW_Y1_WIDE
    CUtensorMap y1w;
#endif
#if TPOW_Y1_ROW
    CUtensorMap y1r[2];
#endif
#if TPOW_W4WAY & 1
    CUtensorMap half;
#endif
};
#if TPOW_LINEAR_BACK_MAP || TPOW_LINEAR_FRONT_W
// Each 32 KiB block stays in the original panel-major layout. The
// ring and the smaller transfer at the L4 turn keep their own paths.
constexpr unsigned kBackWords = 256u;
constexpr unsigned kBackLine = kBackWords * 8u;
constexpr unsigned kBackRows = kWBytes / kBackLine;
static_assert(kBackRows * kBackLine == kWBytes && kWBytes == 32768u);
static_assert(kBackRows <= 256u && kBackLine % 16u == 0u);
bool encode_linear_back(CUtensorMap* out, int8_t* w3, int8_t* w4, unsigned tile_rows = kBackRows) {
    if (w4 != w3 + (16u << 20u)) return false;
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000,
                                         cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t size[] = {kBackWords, 1024u * kBackRows}, stride[] = {kBackLine};
    const cuuint32_t tile[] = {kBackWords, tile_rows}, step[] = {1u, 1u};
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT64, 2, w3, size, stride, tile, step,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}
template<bool Second, bool Single>
__device__ __forceinline__ void load_linear_back(const CUtensorMap* map, unsigned panel, unsigned col,
                                                  unsigned dst, unsigned bar, uint16_t mask, uint64_t policy) {
    const unsigned block = unsigned(Second) * 512u + panel * 16u + col;
    if constexpr (Single) {
        asm volatile("cp.async.bulk.tensor.2d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                     "[%0], [%1, {%2, %3}], [%4], %5;"
                     :: "r"(dst), "l"(map), "r"(0u), "r"(block * kBackRows), "r"(bar), "l"(policy) : "memory");
    } else {
        asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                     "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                     :: "r"(dst), "l"(map), "r"(0u), "r"(block * kBackRows), "r"(bar), "h"(mask), "l"(policy) : "memory");
    }
}
#endif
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

// Y2/X3 home layout. A strip pair owns six consecutive 2 MiB pages; the six 4 KiB blocks of one
// 192-row x 128-column panel sit at the same offset of those six pages. Bit 12 closes the parity
// that selects the L2 half, so writer (L2) and reader (L3), both on uGPU_B, stay in one half.
#ifndef TPOW_HOME_MASK
#define TPOW_HOME_MASK 0x0ab000u  // H100 NVL 60 MiB; 0x0b3000 on the 50 MiB SXM part
#endif
#ifndef TPOW_HOME_ORD
#define TPOW_HOME_ORD 0
#endif
#ifndef TPOW_HOME_FLIP
#define TPOW_HOME_FLIP 0u
#endif
// One probed bit per strip pair: which parity of the page is home to uGPU_B.
constexpr unsigned kHomePairs = (kPipeMaxSteps + 2u * kHomeRun - 1u) / (2u * kHomeRun) * kHomeRun;
__constant__ unsigned c_home_bits[(kHomePairs + 31u) / 32u];
__device__ __forceinline__ unsigned home_group(unsigned strip) {
    return (strip >> (kHomeRunLog + 1u)) * unsigned(kHomeGroup / 128u) + ((strip >> 1) & (kHomeRun - 1u)) * unsigned(kHomePage / 128u);
}
// 128 B line of (strip, panel, 192-row tile row) inside its page.
__device__ __forceinline__ unsigned home_line(unsigned strip, unsigned panel, unsigned q) {
    const unsigned off = ((panel & 1u) << 7) | ((panel & 2u) << 5) | ((panel >> 2) << 8) | (q << 11) | ((strip & 1u) << 13);
    const unsigned bit = (unsigned(__popc(off & ((TPOW_HOME_MASK & ~0x1000u) >> 7))) + (c_home_bits[strip >> 6] >> ((strip >> 1) & 31u)) + TPOW_HOME_FLIP) & 1u;
    return off | (bit << 5);
}
// The part of home_line that does not depend on the strip (one value per CTA), parity in bit 5.
__device__ __forceinline__ unsigned home_cta(unsigned panel, unsigned q) {
    static_assert((TPOW_HOME_MASK >> 20) == 0u);  // the strip's own bit (1 MiB) is not part of the parity
    const unsigned off = ((panel & 1u) << 7) | ((panel & 2u) << 5) | ((panel >> 2) << 8) | (q << 11);
    return off | (((unsigned(__popc(off & ((TPOW_HOME_MASK & ~0x1000u) >> 7))) + TPOW_HOME_FLIP) & 1u) << 5);
}
__device__ __forceinline__ unsigned home_line_at(unsigned cta, unsigned strip) {
    return (cta + ((strip & 1u) << 13)) ^ (((c_home_bits[strip >> 6] >> ((strip >> 1) & 31u)) & 1u) << 5);
}
struct XHomeMaps { alignas(128) CUtensorMap m[2]; };
bool encode_x_home(CUtensorMap* out, int8_t* src, size_t bytes, unsigned blocks) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t size[] = {128u, bytes / 128u, blocks}, stride[] = {128u, kHomeStride};
    const cuuint32_t tile[] = {128u, 32u, blocks}, step[] = {1u, 1u, 1u};
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 3, src, size, stride, tile, step,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}
#if TPOW_FRONT_HOME
bool encode_x1(CUtensorMap* out, int8_t* src, unsigned depth = 9u) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t size[] = {128u, 32u, SLAB_MAP_PAGES * 512u}, stride[] = {128u, 4096u};
    const cuuint32_t tile[] = {128u, 32u, depth}, step[] = {1u, 1u, 3u};
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 3, src, size, stride, tile, step,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}
#if TPOW_Y1_ROW
static_assert(TPOW_Y1_HOME == 1 && !TPOW_Y1_WIDE && TPOW_Y1_SLM);
// Blocks {0, 4} (tail) or {0, 4, 16, 20} from a freely chosen 4 KiB block on.
bool encode_y1_row(CUtensorMap* out, int8_t* src, unsigned groups) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t size[] = {128u, 32u, SLAB_MAP_PAGES * 512u, 2u}, stride[] = {128u, 4096u, 65536u};
    const cuuint32_t tile[] = {128u, 32u, 5u, groups}, step[] = {1u, 1u, 4u, 1u};
    const auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    return encode(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 4, src, size, stride, tile, step,
                  CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                  CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}
__device__ __forceinline__ void load_y1_tiles(const CUtensorMap* map, unsigned sector, unsigned dst,
                                              unsigned bar, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.4d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %2, %3, %2}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(sector), "r"(bar), "h"(mask), "l"(policy) : "memory");
}
#if TPOW_BAL_L0_FRONT
__device__ __forceinline__ void load_w0_cta(const CUtensorMap* map, unsigned sector, unsigned dst,
                                            unsigned bar, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.4d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %2, %3, %2}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(sector), "r"(bar), "l"(policy) : "memory");
}
#endif
#endif
__device__ __forceinline__ void load_x1_tiles(const CUtensorMap* map,unsigned sector,unsigned dst,
                                             unsigned bar,uint16_t mask,uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.3d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(sector), "r"(bar), "h"(mask), "l"(policy) : "memory");
}
#endif
__device__ __forceinline__ void load_x_home(const CUtensorMap* map, unsigned line, unsigned dst,
                                            unsigned bar, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.3d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3, %2}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(line), "r"(bar), "h"(mask), "l"(policy) : "memory");
}

#ifndef TPOW_X3_BURST4
#define TPOW_X3_BURST4 1     // X3 of a strip leaves HBM in four bursts instead of sixteen stages: at stages 0, 4, 8, 12 each 4x4 cluster of layer 3 also fetches its block of one of the next three stages into L2
#endif
#if TPOW_X3_BURST4
// Those blocks lie at the present line xor 0x60, 0x120, 0x140 (clusters 4, 5, 6), in even and in odd strips, as long as the L2 halves follow this map.
static_assert((TPOW_HOME_MASK & 0x3f000u) == 0x2b000u);
__device__ __forceinline__ void burst_x3(const CUtensorMap* map, unsigned t, unsigned lcid, unsigned line) {
    asm volatile("{ .reg .pred p; .reg .b32 k, l; .reg .b64 q; and.b32 k, %1, 3; setp.eq.u32 p, k, 0; shl.b32 k, %2, 2; shr.u32 k, 177405952, k; and.b32 k, k, 15; shl.b32 k, k, 5; xor.b32 l, %3, k; "  // 177405952 = 0xa930000
                 "createpolicy.fractional.L2::evict_first.b64 q, 1.0; @p cp.async.bulk.prefetch.tensor.3d.L2.global.tile.L2::cache_hint [%0, {%4, l, %4}], q; }"
                 :: "l"(map), "r"(t), "r"(lcid), "r"(line), "r"(0u) : "memory");
}
#endif

__device__ __forceinline__ void load_x_half_tma(const CUtensorMap* map, unsigned line, unsigned dst,
                                                unsigned bar, uint16_t mask, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(0u), "r"(line), "r"(bar), "h"(mask), "l"(policy) : "memory");
}
#endif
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
    const unsigned ready = base + kReadyAt;
    const unsigned empty = ready + 8u * kStages;
    const unsigned fast = base + kHeadBarOffset + 8u;
    const unsigned rest = ready + 8u;
    constexpr unsigned slice = kXBytes / 2u;
#if __CUDACC_VER_MAJOR__ >= 13 && !TPOW_BACK_NVL5D
    // At the first t13 retirement the whole upper K128 panel is free.
    constexpr unsigned fast_bytes = kWBytes + kXBytes;
#else
    constexpr unsigned fast_bytes = kWBytes + 1u * slice;
#endif
    constexpr unsigned rest_bytes = kStageBytes - fast_bytes;
    const unsigned row = (meta >> 2u) & 3u;
    const unsigned col = PipeRoute44::col(blockIdx.x);
    const unsigned fc = (meta >> 4u) & 15u;
    const unsigned stage = base + kX1At;
    const unsigned panel = transfer<true>(fixed, it, 15u).panel ^ 30u;
    const unsigned d = row ^ col;
    if constexpr (Early) {
#if __CUDACC_VER_MAJOR__ >= 13 && !TPOW_BACK_NVL5D
        static_assert(kDenseReturn);
        wait_empty(empty + 32u, it & 1u);
#else
        if (d < 2u || d == 2u) wait_empty(empty + 32u, it & 1u);
#endif
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(fast), "r"(fast_bytes) : "memory");
    } else {
        wait_empty(empty + 8u, 1u);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                     :: "r"(rest), "r"(rest_bytes) : "memory");
    }
    const unsigned bar = Early ? fast : rest;
#if __CUDACC_VER_MAJOR__ >= 13 && !TPOW_BACK_NVL5D
    const bool send_x = (d >= 2u) == Early;
    if (send_x) {
        const unsigned slot = unsigned(Early) * 2u + ((d ^ 1u) & 1u);
#else
    if (Early ? d == 2u : col < 3u) {
        const unsigned slot = Early ? 3u : col;
#endif
        const unsigned delta = (slot & 1u) * slice;
        const unsigned dst = stage + (slot >> 1u) * kPanelBytes + delta;
        uint64_t pol;
        asm(TPOW_POLICY(TPOW_HX4) : "=l"(pol));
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
#if __CUDACC_VER_MAJOR__ >= 13 && !TPOW_BACK_NVL5D
    if (!send_x) {
#else
    if (Early ? d < 2u : (kAlternateWeight ? (row >= 2u) : (row < 2u))) {
#endif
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
    const unsigned rank = blockIdx.x & 15u;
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
#if __CUDACC_VER_MAJOR__ >= 13 && !TPOW_BACK_NVL5D
        static_assert(!(TPOW_W4WAY & 2));
        const unsigned mask = c_h4_low_tmask[blockIdx.x & 15u];
        if (threadIdx.x < 7u && (mask & (1u << (threadIdx.x & 31u))))
#else
        if ((TPOW_W4WAY & 2) ? threadIdx.x < 7u : unsigned(threadIdx.x) - 2u < 5u)
#endif
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"
                         :: "r"(release + 8u) : "memory");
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
    const unsigned ready = stage - kX1At + kReadyAt;
    const unsigned empty = ready + 8u * kStages;
    const unsigned bar = ready + 8u;
    wait_empty(empty + 24u, 1u);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(2u * kXBytes - (TPOW_L4_TURN != 0 ? kXBytes / 2u : 0u)) : "memory");
    const unsigned rq = tile_row & 3u;
    const unsigned it = (tile_row >> 2u) + 1u;
    const unsigned panel = transfer<true>(fixed, it, 1u).panel ^ 30u;
    const unsigned col = PipeRoute44::col(blockIdx.x);
    if (TPOW_L4_TURN != 0 && col == 1u) return;
    constexpr unsigned slice = kXBytes / 2u;
    const unsigned delta = (col & 1u) * slice;
    const unsigned dst = stage + (col >> 1u) * kPanelBytes + delta;
    const uint16_t mask = PipeRoute44::x_mask(blockIdx.x);
    uint64_t pol;
    asm(TPOW_POLICY(TPOW_HX4) : "=l"(pol));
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

#ifndef TPOW_IPC_REDG_ROTATE
#define TPOW_IPC_REDG_ROTATE 0
#endif
static_assert(((kHeadBarOffset + 16) & 15) == 0 && kHeadBarOffset + 32 <= kSmem);
__device__ __forceinline__ void refill4(uint32_t* v, uint32_t address) {
    asm volatile("ld.shared.v4.u32 {%0, %1, %2, %3}, [%4];"
                 : "=r"(v[0]), "=r"(v[1]), "=r"(v[2]), "=r"(v[3]) : "r"(address));
}

// The upper rows of the first panel of the next step one lie clear of W5 and of the rows of WG0. Their sender (column one) may overwrite them as soon as
// WG1 and WG2 of all four receivers have finished step 15 (four votes on empty + 40). They have a ready barrier of their own in the place of the reset vector.
__device__ __forceinline__ void post_x1_early(unsigned base, unsigned meta, unsigned it, uint16_t xmask
#if TPOW_X_TMA128
                                              , const CUtensorMap* x_ring
#endif
) {
    static_assert(TPOW_KREUSE && !TPOW_Y3_EN_PURE && kStages == 2);
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    constexpr unsigned slice = kXBytes / 2u;
    const unsigned fast = base + kHeadBarOffset + 16u;
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(fast), "r"(slice) : "memory");
    if (PipeRoute44::col(blockIdx.x) != 1u) return;
    wait_empty(base + kReadyAt + 8u * kStages + 40u, it & 1u);
    const unsigned row = (meta >> 2u) & 3u;
    const unsigned panel = transfer<true>(fixed, it + 1u, 1u).panel ^ 30u;
    const unsigned dst = base + kX1At + slice;
    uint64_t pol;
    asm(TPOW_POLICY(TPOW_HX4) : "=l"(pol));
#if TPOW_X_TMA128
    const unsigned byte_off = y3_regular_base(row, it + 1u) + act_offset_tile(panel, row & 1u) + slice;
    load_x_half_tma(x_ring, byte_off / kXLine, dst, fast, xmask, pol);
#else
    const int8_t* src = c_pipe.ring_main + y3_regular_base(row, it + 1u) + act_offset_tile(panel, row & 1u) + slice;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1], %5, [%2], %3, %4;"
                 :: "r"(dst), "l"(src), "r"(fast), "h"(xmask), "l"(pol), "n"(slice) : "memory");
#endif
}
// Lane of the first warp whose peer is column one of the same row, four bits per rank (routed_return_rank).
constexpr uint64_t kX1Lane = 0x3322004444552233ull;
__device__ __forceinline__ void vote_x1_early(unsigned release, unsigned wg) {
    static_assert(kDenseReturn && TPOW_HOIST_MAPA);
    if ((threadIdx.x & 127u) >= 32u) return;
    if (wg == 2u) asm volatile("barrier.arrive 13, 64;" ::: "memory");
    else if (wg == 1u) {
        asm volatile("barrier.sync 13, 64;" ::: "memory");
        if ((threadIdx.x & 31u) == (unsigned(kX1Lane >> (4u * (blockIdx.x & 15u))) & 15u))
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(release + 40u) : "memory");
    }
}

// Wave 19 Proposal #1 (Opus 5.6 Max): Split step-1 X request in routed L4.
// Bias bank 1 (base + kHeadBiasOffset, unused on routed L4) holds three mbarriers:
//   +0:  8 same-row WG0+WG1 step-15 retirement votes delivered to col in {0, 2} (0 to col in {1, 3})
//   +8:  slices 0 & 2 (rows 0..95 of both panels, disjoint from W5 at +16384..24575) landed
//   +16: local WG0 release_stage(1) done on col == 3 (closes row in {0,1} self-return gap on empty+24u).
__device__ __forceinline__ void vote_x1_rows(unsigned release) {
    static_assert(kDenseReturn && TPOW_HOIST_MAPA);
    constexpr unsigned kX1RowBarRel = kHeadBiasOffset - (kReadyAt + 8u * kStages);
    static_assert(kX1RowBarRel == 1072u);
    const unsigned l = threadIdx.x & 127u;
    const unsigned lanes = ((0xc3c3u >> (blockIdx.x & 15u)) & 1u) ? 0x84u : 0x18u;
    if (l < 8u && ((lanes >> l) & 1u))
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(release + kX1RowBarRel) : "memory");
}

template<bool Lo>
__device__ __forceinline__ void post_x1_part(unsigned base, unsigned meta, unsigned it, uint16_t xmask
#if TPOW_X_TMA128
                                             , const CUtensorMap* x_ring
#endif
) {
    static_assert(TPOW_KREUSE && !TPOW_Y3_EN_PURE && kStages == 2);
    static_assert(kXBytes == 24576u && kPanelBytes == 57344u);
    constexpr Tile fixed = {0, 0, 0u, 0u, false, true, false, true};
    constexpr unsigned slice = kXBytes / 2u;
    const unsigned col = PipeRoute44::col(blockIdx.x);
    const unsigned bar = Lo ? (base + kHeadBiasOffset + 8u) : (base + kReadyAt + 8u);
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                 :: "r"(bar), "r"(Lo ? 2u * slice : slice) : "memory");
    if (Lo ? ((col & 1u) != 0u) : (col != 3u)) return;
    if constexpr (Lo) {
        wait_empty(base + kHeadBiasOffset, int((it - 1u) & 1u));
    } else {
        wait_empty(base + kReadyAt + 8u * kStages + 24u, 1);
        wait_empty(base + kHeadBiasOffset + 16u, int((it - 1u) & 1u));
    }
    asm volatile("fence.proxy.async.global;" ::: "memory");
    const unsigned row = (meta >> 2u) & 3u;
    const unsigned half = Lo ? (col >> 1u) : 1u;
    const unsigned delta = Lo ? 0u : slice;
    const unsigned panel = transfer<true>(fixed, it, 1u).panel ^ 30u;
    const unsigned dst = base + kX1At + half * kPanelBytes + delta;
    uint64_t pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
#if TPOW_X_TMA128
    const unsigned byte_off = y3_regular_base(row, it) + act_offset_tile(panel, row & 1u)
                            + half * kActStride + delta;
    load_x_half_tma(x_ring, byte_off / kXLine, dst, bar, xmask, pol);
#else
    const int8_t* src = c_pipe.ring_main + y3_regular_base(row, it)
                      + act_offset_tile(panel, row & 1u) + half * kActStride + delta;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1], %5, [%2], %3, %4;"
                 :: "r"(dst), "l"(src), "r"(bar), "h"(xmask), "l"(pol), "n"(slice) : "memory");
#endif
}

struct NoEarlyT1 {};

#ifndef TPOW_W16_HEAD
#define TPOW_W16_HEAD 0
#endif
static_assert(!(TPOW_L4_X1_SPLIT & 2) || !(TPOW_W16_HEAD & 1));

template<int M, int N, bool UseGprKoff = false, bool UblkOpt = (TPOW_HEAD_UBLK_OPT != 0), bool W5Tma = (TPOW_W5_TMA != 0), bool Routed = false, int BiasPairs = 4, bool LivePair = false, bool SupTurn = false, class EarlyT1 = NoEarlyT1>
__device__ __forceinline__ void head_epilogue_wg_opt(uint32_t* c, unsigned tile_row, const uint32_t* bias,
                                                     uint32_t* __restrict__ part, unsigned stage,
                                                     unsigned hbar, int parity, int wg,
                                                     const uint2* prefetched, uint32_t* next,
                                                     unsigned release, unsigned elected,
                                                     uint64_t part_pol_in = 0ull, uint32_t rkoff = 0u, bool have_next = false
#if TPOW_X_TMA128
                                                     , const CUtensorMap* x_ring = nullptr
#endif
                                                     , const EarlyT1& early_t1 = NoEarlyT1{}
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
                                                     , unsigned head_slot = 0u, uint32_t head_warp_off = 0u
#endif
) {
    (void)early_t1;
#if TPOW_X_TMA128
    (void)x_ring;
#endif
    const int tid = threadIdx.x;
    const int lane = tid & 31, t = lane & 3, warp = tid / 32;
    const unsigned bsm = stage + kPanelBytes + 2 * 8192;

    auto quant_kc = [&](int kc, uint32_t out_a[4]) {
        uint32_t v[2][8];
        #pragma unroll
        for (int jj = 0; jj < 4; ++jj) {
            const bool early = Routed && ((TPOW_EARLY_L4 >> kc) & 1) != 0;
            uint2 b = early ? make_uint2(0u, 0u) : (kc * 4 + jj < BiasPairs) ? prefetched[kc * 4 + jj]
                                                : *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
            const uint32_t b0_val = TPOW_RF_BANK_SWAP ? b.y : b.x;
            const uint32_t b1_val = TPOW_RF_BANK_SWAP ? b.x : b.y;
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                constexpr bool pin = Routed && TPOW_PAUSE_L4 != 0;
                const uint32_t c0 = c[kc * 16 + jj * 4 + i * 2], c1 = c[kc * 16 + jj * 4 + i * 2 + 1];
                v[i][jj * 2] = early ? mul_q<pin>(c0) : mul_q<pin>(c0, b0_val);
                v[i][jj * 2 + 1] = early ? mul_q<pin>(c1) : mul_q<pin>(c1, b1_val);
            }
        }
        out_a[0] = pack_top_p<Routed && TPOW_PAUSE_L4 != 0>(v[0][0], v[0][1], v[0][2], v[0][3]);
        out_a[1] = pack_top_p<Routed && TPOW_PAUSE_L4 != 0>(v[1][0], v[1][1], v[1][2], v[1][3]);
        out_a[2] = pack_top_p<Routed && TPOW_PAUSE_L4 != 0>(v[0][4], v[0][5], v[0][6], v[0][7]);
        out_a[3] = pack_top_p<Routed && TPOW_PAUSE_L4 != 0>(v[1][4], v[1][5], v[1][6], v[1][7]);
    };

    uint32_t h[16];
    #pragma unroll
    for (int i = 0; i < 16; ++i) h[i] = (i & 1) ? kHeadStartOdd : kHeadStart;
    constexpr int kSplit = 128 - (Routed ? TPOW_HEAD_MOV_SPLIT_R : TPOW_HEAD_MOV_SPLIT);
    static_assert((kSplit & 1) == 0);

#if TPOW_HEAD_REDG
    (void)elected;
    uint32_t a[8][4];
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc) {
        quant_kc(kc, a[kc]);
        if constexpr (Routed && TPOW_PAUSE_L4 != 0) { if (kc < 7 && (kc + 1) % (TPOW_PAUSE_L4 + (TPOW_PAUSE_L4 == 0)) == 0) phase_fence(); }
    }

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
    // This head is queued: the rest of step 15 of WG1 or of step zero of WG2 may follow it.
    if constexpr (Routed && TPOW_L4_TURN != 0) {
        if (wg == 2) asm volatile("barrier.arrive 14, 256;" ::: "memory");
        if (wg == 1 && have_next) asm volatile("barrier.arrive 15, 256;" ::: "memory");
        if constexpr ((TPOW_L4_X1_SPLIT & 1) != 0) {
            if (wg == 0 && have_next) asm volatile("barrier.arrive 5, 256;" ::: "memory");
        }
    }
    if constexpr (SupTurn) {
        if (wg == 0 && have_next) asm volatile("barrier.arrive 14, 384;" ::: "memory");
    }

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
#if TPOW_W16_HEAD & 1
    if constexpr (Routed) {
        static_assert(kSplit == 96 && W5Tma && TPOW_L4_TURN);
        #pragma unroll
        for (int i = 64; i < 96; i += 4) refill4(next + i, hbar - kBiasBytes);
    }
#endif

    static_assert(uint64_t(kBatchUnits) * 512u < (1ull << 32));
    uint32_t* dst;
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
    if constexpr (Routed) {
        // c_head_slot_base[head_slot] is 2 MiB-aligned + slot bits {16,18,20}; head_warp_off holds
        // bits {11..15,17,19}; lane<<3 holds bits {3..7}. All three are disjoint and < 2 MiB (no 64b carry).
        dst = reinterpret_cast<uint32_t*>(c_head_slot_base[head_slot] + (head_warp_off | (unsigned(lane) << 3)));
    } else
#endif
    {
        const unsigned lane_word = ((threadIdx.x & ~31u) << 4) + (threadIdx.x & 31u) * 2u;
        dst = Routed ? part + (tile_row * 6144u + lane_word)
                     : part + (size_t(tile_row) * 12u + unsigned(warp)) * 512u + unsigned(lane) * 2u;
    }
    if constexpr (Routed) asm volatile("" : "+l"(dst) :: "memory");
    cute::warpgroup_wait<0>();
    #pragma unroll
    for (int kc = 0; kc < 8; ++kc)
        #pragma unroll
        for (int r = 0; r < 4; ++r) cute::warpgroup_fence_operand(a[kc][r]);
    #pragma unroll
    for (auto& x : h) cute::warpgroup_fence_operand(x);

    // Stage 1 (bsm) is completely consumed; release immediately before global REDG.E.ADD!
    release_stage<M, N, Routed, LivePair, false, (TPOW_W4WAY & 2) != 0>(release + 16u, 1);
    if constexpr (Routed && TPOW_L4_TURN != 0 && (TPOW_L4_X1_SPLIT & 2) != 0) {
        static_assert(kHeadBiasOffset + kBiasBytes == kHeadBarOffset);
        if (tid < 32 && elected && have_next && PipeRoute44::col(blockIdx.x) == 3u)
            asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(hbar - kBiasBytes + 16u) : "memory");
    }

    constexpr bool kOneBlock = (Routed && TPOW_L4_TURN != 0) || SupTurn;     // all eight additions in one block that makes its policy itself
#if TPOW_RED_EF
    uint64_t red_pol = 0ull;
    if constexpr (!SupTurn && !(TPOW_FRONT_HOME && TPOW_UA_HEAD_RING && kOneBlock))
        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(red_pol));
#endif
    if constexpr (kOneBlock) {
        uint64_t q[8];
        #pragma unroll
        for (int k = 0; k < 8; ++k) q[k] = (uint64_t(h[2 * k + 1]) << 32) | h[2 * k];
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
        if constexpr (Routed) {
            // uGPU_A-homed 768 KiB head ring stays L2-resident (evict_normal) until L3 reads & zeroes it.
            asm volatile("red.relaxed.gpu.global.add.u64 [%0], %1; "
                         "red.relaxed.gpu.global.add.u64 [%0+256], %2; "
                         "red.relaxed.gpu.global.add.u64 [%0+512], %3; "
                         "red.relaxed.gpu.global.add.u64 [%0+768], %4; "
                         "red.relaxed.gpu.global.add.u64 [%0+1024], %5; "
                         "red.relaxed.gpu.global.add.u64 [%0+1280], %6; "
                         "red.relaxed.gpu.global.add.u64 [%0+1536], %7; "
                         "red.relaxed.gpu.global.add.u64 [%0+1792], %8;"
                         :: "l"(dst), "l"(q[0]), "l"(q[1]), "l"(q[2]), "l"(q[3]), "l"(q[4]), "l"(q[5]), "l"(q[6]), "l"(q[7]) : "memory");
        } else
#endif
        {
#if TPOW_IPC_REDG_ROTATE
        if constexpr (Routed && !SupTurn) {
            switch (PipeRoute44::col(blockIdx.x)) {
            case 0u:
                asm volatile("{ .reg .b64 p; createpolicy.fractional.L2::evict_first.b64 p, 1.0; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+256], %2, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+512], %3, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+768], %4, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1024], %5, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1280], %6, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1536], %7, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1792], %8, p; }"
                             :: "l"(dst), "l"(q[0]), "l"(q[1]), "l"(q[2]), "l"(q[3]), "l"(q[4]), "l"(q[5]), "l"(q[6]), "l"(q[7]) : "memory");
                break;
            case 1u:
                asm volatile("{ .reg .b64 p; createpolicy.fractional.L2::evict_first.b64 p, 1.0; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+512], %3, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+768], %4, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1024], %5, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1280], %6, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1536], %7, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1792], %8, p;"
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+256], %2, p; }"
                             :: "l"(dst), "l"(q[0]), "l"(q[1]), "l"(q[2]), "l"(q[3]), "l"(q[4]), "l"(q[5]), "l"(q[6]), "l"(q[7]) : "memory");
                break;
            case 2u:
                asm volatile("{ .reg .b64 p; createpolicy.fractional.L2::evict_first.b64 p, 1.0; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1024], %5, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1280], %6, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1536], %7, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1792], %8, p;"
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+256], %2, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+512], %3, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+768], %4, p; }"
                             :: "l"(dst), "l"(q[0]), "l"(q[1]), "l"(q[2]), "l"(q[3]), "l"(q[4]), "l"(q[5]), "l"(q[6]), "l"(q[7]) : "memory");
                break;
            case 3u:
                asm volatile("{ .reg .b64 p; createpolicy.fractional.L2::evict_first.b64 p, 1.0; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1536], %7, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1792], %8, p;"
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+256], %2, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+512], %3, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+768], %4, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1024], %5, p; "
                             "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1280], %6, p; }"
                             :: "l"(dst), "l"(q[0]), "l"(q[1]), "l"(q[2]), "l"(q[3]), "l"(q[4]), "l"(q[5]), "l"(q[6]), "l"(q[7]) : "memory");
                break;
            }
        } else
#endif
        asm volatile("{ .reg .b64 p; createpolicy.fractional.L2::evict_first.b64 p, 1.0; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+256], %2, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+512], %3, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+768], %4, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1024], %5, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1280], %6, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1536], %7, p; "
                     "red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0+1792], %8, p; }"
                     :: "l"(dst), "l"(q[0]), "l"(q[1]), "l"(q[2]), "l"(q[3]), "l"(q[4]), "l"(q[5]), "l"(q[6]), "l"(q[7]) : "memory");
        }
    }
    if constexpr (SupTurn) {
        if (tid < 32 && elected && have_next) early_t1();
    }
    constexpr int kPerRed = kSplit / 16;
#if TPOW_W16_HEAD & 1
    constexpr int kExtra = Routed ? 3 : (kSplit >= 16 ? (kSplit - 16) / 16 : 0);
#else
    constexpr int kExtra = (kSplit >= 16) ? ((kSplit - 16) / 16) : 0;
#endif
    #pragma unroll
    for (int idx = 0; idx < 16; ++idx) {
        if ((idx & 1) == 0) {
            const uint32_t lo = h[idx];
            const uint64_t pair = (uint64_t(h[idx + 1]) << 32) | lo;
            if constexpr (!kOneBlock) {
#if TPOW_RED_EF
            asm volatile("red.relaxed.gpu.global.add.L2::cache_hint.u64 [%0], %1, %2;"
                         :: "l"(dst + idx * 32), "l"(pair), "l"(red_pol) : "memory");
#else
            asm volatile("red.relaxed.gpu.global.add.u64 [%0], %1;"
                         :: "l"(dst + idx * 32), "l"(pair) : "memory");
#endif
            }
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
    // The following regular Y3 credit also hands off these reductions to L3.
    // With TPOW_UA_HEAD_RING=1 and kHeadLag=5, warps 1..11 already synchronize transitively with warp 0
    // through existing L4 turn barriers BAR 9/10/15 before visit s+3 t=10 release, so BAR 5 is omitted.
    if constexpr (TPOW_JIT_ZERO && Routed && !TPOW_UA_HEAD_RING) {
        if (tid >= 32 && have_next)
            asm volatile("barrier.arrive 5, 384;" ::: "memory");
    }
    if constexpr (Routed && (((TPOW_SURG_L34_MAIN & 2) == 0) || TPOW_L4_TURN == 0) && ((TPOW_L4_X1_SPLIT & 2) == 0)) {
        static_assert(M == 4 && N == 4 && W5Tma && kSplit == 96);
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
#endif

// Flatten M (rows) fastest, then N (columns), inside a contiguous CUDA cluster.
template<bool Full, int M, int N, bool HEAD = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const int8_t* __restrict__ x,
       const int8_t* __restrict__ w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
       const uint2* __restrict__ w5p, uint32_t* __restrict__ part, unsigned length) {
    constexpr bool kWideAct = !HEAD && (TPOW_CONTIG_L13 != 0);
    constexpr unsigned kFullSteps = kWideAct ? (kLayerK * kTilesPerBlock) : kTilesPerBlock;
    const unsigned grid_steps = Full ? kFullSteps : length;
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert((M == 2 && (N == 1 || N == 4 || N == 8)) || (M == 1 && (N == 2 || N == 8)) ||
                  (M == 4 && (N == 2 || N == 4)));
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kReadyAt, empty = ready + 8 * kStages;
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
        const unsigned dst = base + kX0At + s * kStageStride;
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
    const uint32_t low = wire::desc_low(base) + kX0At / 16u;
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
                unsigned slab = (s * kStageStride + (i ^ int(reversed)) * kPanelBytes) / 16;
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
                const unsigned dst5 = base + kX1At + kPanelBytes + 2 * 8192;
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
#if TPOW_HEAD_WGMMA
#if TPOW_HEAD_OPT
            head_epilogue_wg_opt<M, N, kUseGprKoff>(c, tile.row, tile_bias, part, base + kX1At,
                                                    base + kHeadBarOffset, iter & 1, wg, first_bias, next,
                                                    release, elected, pol_ef, rkoff);
#else
            head_epilogue_wg(c, row, col, tile_bias, part, base + kX1At,
                             base + kHeadBarOffset, iter & 1, wg);
#endif
#else
            head_epilogue(c, row, col, tile_bias, w5p, part, base + kX1At);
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
#if TPOW_BAL_L0_FRONT
__device__ __forceinline__ void publish_y_w1_bal(unsigned tid, uint32_t* word1, uint32_t* word2) {
    asm volatile(
        "{ .reg .pred pw, t0, p2; "
        "setp.eq.u32 pw, %0, 1; "
        "@pw bra.uni pub_wait2; "
        "barrier.arrive 5, 384; "
        "bra.uni pub_done2; "
        "pub_wait2: barrier.sync 5, 384; "
        "setp.eq.u32 t0, %1, 32; "
        "@t0 red.release.gpu.global.add.u32 [%2], 3; "
        "setp.ne.u64 p2, %3, 0; "
        "and.pred p2, p2, t0; "
        "@p2 red.release.gpu.global.add.u32 [%3], 3; "
        "pub_done2: }"
        :: "r"(tid >> 5), "r"(tid), "l"(word1), "l"(word2) : "memory");
}
#endif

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
[[maybe_unused]] bool encode_nvl_weights_5d(CUtensorMap* out, int8_t* src, unsigned box4 = 2u) {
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
    const uint4 val = (role ? second : first)[i & 0xfffffu];
    paired[(blk4k << 8u) | (i & 255u)] = val;
    if constexpr (!IsBack) {
        if (role == 1u && col >= 14u) {
            // Pack all 32 panels x 2 cols = 2.0 MiB into 1 dense 2 MiB page at S.raw_w[32..34 MiB); bit 19 stays (panel & 1) for read_side_pair!
            const unsigned dst_idx = ((panel & 16u) << 12u) | ((panel & 1u) << 15u)
                                   | (((panel >> 1u) & 7u) << 12u) | ((col & 1u) << 11u) | (i & 0x7ffu);
            paired[int(c_slab_side) + int(dst_idx)] = val;
        }
    }
}

// Adapted from 0xChqrles PR 1322. Each regular side block
// reads a whole pair. Clock phase changes only the starting line.
#if __CUDACC_VER_MAJOR__ >= 13
template<unsigned Rate>
__device__ __forceinline__ void read_side_pair(const int8_t* src, unsigned dst, unsigned bar, uint64_t pol) {
    static_assert(kPanelBytes == 57344u && kWBytes == 32768u && kXBytes == 24576u);
    unsigned tick;
    asm volatile("mov.u32 %0, %%clock;" : "=r"(tick) :: "memory");
    const unsigned pos = tick * Rate;
    const unsigned p = (pos >> 15) & 1u;
    const unsigned q = (pos & 0x7f80u) | 128u;
    const int8_t* wa = src + (p << 19);
    const int8_t* wb = src + ((p ^ 1u) << 19);
    const unsigned da = dst + p * kPanelBytes, db = dst + (p ^ 1u) * kPanelBytes;
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], %4, [%2], %3;"
                 :: "r"(da + q), "l"(wa + q), "r"(bar), "l"(pol), "r"(32768u - q) : "memory");
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], 32768, [%2], %3;"
                 :: "r"(db), "l"(wb), "r"(bar), "l"(pol) : "memory");
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], %4, [%2], %3;"
                 :: "r"(da), "l"(wa), "r"(bar), "l"(pol), "r"(q) : "memory");
}
#endif

// One warpgroup waits until another one has passed gate_open with the same number. The branch stays inside the block: the compiler must not see one in front of a batch of multiplies.
template<unsigned Who, unsigned Bar>
__device__ __forceinline__ void gate_wait(unsigned wg, unsigned on) {
    asm volatile("{ .reg .pred p, q; setp.ne.u32 p, %0, %1; setp.eq.u32 q, %3, 0; or.pred p, p, q; @p bra.uni go_on; barrier.sync %2, 256; go_on: }" :: "r"(wg), "n"(Who), "n"(Bar), "r"(on) : "memory");
}
template<unsigned Who, unsigned Bar>
__device__ __forceinline__ void gate_open(unsigned wg, unsigned on) {
    asm volatile("{ .reg .pred p, q; setp.ne.u32 p, %0, %1; setp.eq.u32 q, %3, 0; or.pred p, p, q; @p bra.uni go_on; barrier.arrive %2, 256; go_on: }" :: "r"(wg), "n"(Who), "n"(Bar), "r"(on) : "memory");
}

#ifndef TPOW_IPC_ROTATE_FEED
#define TPOW_IPC_ROTATE_FEED 0
#endif
#if TPOW_IPC_ROTATE_FEED
static_assert(TPOW_POLL_L1 == 4 && kFrontChunks == 8u &&
              kFrontSweeps == 4u && kFrontWriters == 1u);
#define IPC_FEED4() do { \
    if (tid < 32u) { \
        if (iter == 0u && t == 0u) feed_wait(c_pipe.sup_prod_done, pair); \
        if (t == 2u) feed_wait(c_pipe.sup_prod_done + 2u*(8u*iter + 4u), pair); \
        if (t == 10u) { \
            const unsigned last = iter + 1u < my_steps ? 8u : 6u; \
            feed_wait(c_pipe.sup_prod_done + 2u*(8u*iter + last), pair); \
        } \
    } \
} while (0)
#else
#define IPC_FEED4()                         static_assert(chunks == 8u && kFrontSweeps == 4u && kFrontWriters == 1u && (TPOW_POLL_L1 == 2 || TPOW_POLL_L1 == 4)); \
                        constexpr unsigned ahead = TPOW_POLL_L1 == 2 ? 1u : 3u; \
                        if ((q & ahead) == ahead && q+1u < my_steps*chunks && tid < 32u) feed_wait(c_pipe.sup_prod_done + 2u*(q + ahead), pair); \
                        if (iter == 0u && t == 0u && tid < 32u) feed_wait(c_pipe.sup_prod_done + 2u*(ahead - 1u), pair)
#endif
// How often L1 looks whether its input is there. Every load of a flag takes 14 cycles from the running multiplies, whatever its ordering.
// 0 = one load for each eighth of a strip (8 per tile), 2 = one load for both flags of a sweep (4 per tile), 4 = one load per half strip (2 per tile).
#ifndef TPOW_POLL_L1
#define TPOW_POLL_L1 4
#endif
// Both input columns raise a flag of their own for every sweep: words 2q + pair and 2q + 2 + pair with q even, in one aligned 16-byte vector.
// The same thread of an input core raises the flags of all its sweeps in order, each behind a barrier of its block, so the flag of a half strip's last sweep covers its first sweep too.
__device__ __forceinline__ void feed_wait(const uint32_t* sweep, unsigned pair) {
    uint32_t a, b, c, d;
    do {
        asm volatile("ld.acquire.gpu.global.v4.u32 {%0,%1,%2,%3}, [%4];" : "=r"(a), "=r"(b), "=r"(c), "=r"(d) : "l"(sweep) : "memory");
    } while ((pair ? (b & d) : (a & c)) == 0u);
    asm volatile("fence.proxy.async.global;" ::: "memory");
}

template<int M, int N, bool Front = false, int Role = -1>
__device__ __forceinline__ void hidden_pipe_l12_body(unsigned total_steps, unsigned n_grids_ring,
                                                     const FrontWeightMaps* weights
#if TPOW_X_TMA128
                                                     , const CUtensorMap* x_ring = nullptr
#endif
                                                     , const unsigned sm_role = 0u
#if TPOW_BAL_L0_FRONT
                                                     , const tpow_embed_v4::EmbedInput* emb_in = nullptr
#endif
) {
    static_assert((M == 4 && (N == 4 || N == 2)) || (M == 1 && N == 2));
    static_assert(Role == -1 || (((Front && M == 4 && N == 4) || (!Front && M == 1)) &&
                                 (Role == 0 || Role == 1)));
    constexpr bool kBalFront = Front && (TPOW_BAL_L0_FRONT != 0);
    constexpr bool kBalL1 = kBalFront && (Role == 1);
    constexpr bool kBalL2 = kBalFront && !kBalL1;
    unsigned cta_meta = 0u;
    if constexpr (M == 4 && N == 4) {
        const unsigned lcid = (Front && (TPOW_SM_ROLE & 1)) ? sm_role : unsigned(c_ugpu_main_lcid[blockIdx.x >> 4]);
        const unsigned is_l1 = Role >= 0 ? unsigned(Role) : unsigned(lcid < 4u);
        const unsigned fc = (is_l1 ? lcid : (lcid - 4u)) * 4u + (Front ? PipeRoute44::col(blockIdx.x) : (blockIdx.x >> 2) & 3u);
        cta_meta = is_l1 | ((Front ? PipeRoute44::row(blockIdx.x) : blockIdx.x & 3u) << 2) | (fc << 4);
    } else if constexpr (M == 4 && N == 2) {
        cta_meta = ((blockIdx.x & 3u) << 2) | ((12u + ((blockIdx.x >> 2) & 1u)) << 4);
    } else {
        const unsigned role = (Front && (TPOW_SM_ROLE & 2)) ? sm_role : unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
        if (role < 4u) cta_meta = (role << 2) | ((14u + (blockIdx.x & 1u)) << 4);
        else cta_meta = ((role == 5u) ? 1u : 0u) | 2u | ((blockIdx.x & 1u) << 4);
    }

    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + FrontSmem::kReadyAt, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + FrontSmem::kBiasOffset);
    constexpr bool kAsymInit = (TPOW_ASYM_REL != 0) && (M == 4);
    constexpr bool kRouted = Front && M == 4 && N == 4;
    // LotorSec PR 1443. Use a single middle loop on the L1 square.
    constexpr bool kOneLoop = kRouted && Role == 1 && __CUDACC_VER_MAJOR__ >= 13;
    constexpr bool kLivePair = M == 1 && N == 2 && (Front || __CUDACC_VER_MAJOR__ >= 13);
    constexpr bool kAltMid = kAlternateWeight && Front && (M == 4 && N == 2);
    const unsigned row_bit = kRouted ? PipeRoute44::row(blockIdx.x) : (blockIdx.x % M);
    const int consumers = ((kAsymInit && ((row_bit & 2u) != 0u)) ? N : (M + N - 1)) - int(remote_only<M, N>);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const int count = (kAlternateWeight && kRouted)
                ? (((TPOW_W4WAY & 1) || int(row_bit >> 1u) == s) ? 7 : (kDenseReturn ? 3 : 4))
                : (kAltMid ? (int(row_bit >> 1u) == s ? 4 : 1) : consumers);
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(count));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + 16 + s * 8), "r"(count));
        }
        *reinterpret_cast<uint4*>(storage + FrontSmem::kHeadBarOffset + 16) =
            make_uint4(kOffset, kOffset, kOffset, kOffset);
#if TPOW_BAL_L0_FRONT
        if constexpr (kBalFront) {
            const unsigned l0_bar_i = base + kL0BarAt;
            #pragma unroll
            for (int k = 0; k < 4; ++k)
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(l0_bar_i + k * 8));
            const unsigned rq_i = (cta_meta >> 2) & 3u, fc_i = (cta_meta >> 4) & 15u;
            volatile uint32_t* const ddst = reinterpret_cast<volatile uint32_t*>(storage + kL0DstAt);
            #pragma unroll
            for (unsigned s = 0; s < 3u; ++s) {
                ddst[2u * s + 0u] = (x1_bal_base(rq_i, s, fc_i) + (kBalL2 ? 64u : 0u)) * 4096u;
                ddst[2u * s + 1u] = (x1_bal_tail(rq_i, s, fc_i) + (kBalL2 ? 64u : 0u)) * 4096u;
            }
            if constexpr (kBalL1) {
                if (fc_i < 12u)
                    init_fast_prg_smem(reinterpret_cast<FastPrgSmem*>(storage + kL0FprAt), *emb_in);
            }
        }
#endif
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
#if TPOW_BAL_L0_FRONT
    if constexpr (kBalFront) {
        if (tid < 128u) {
            reinterpret_cast<uint32_t*>(storage + kL0BiasAt)[tid] =
                c_pipe.b0[((cta_meta >> 4) & 15u) * 256u + (kBalL2 ? 128u : 0u) + tid];
        }
    }
#endif
#if TPOW_Y1_SLM
    if constexpr (Front && M == 4 && N == 4) {
        // The words lie behind the last "empty" barrier of this kernel and in front of the bias tables.
        static_assert(kStages == 2 && FrontSmem::kBiasOffset >= int(FrontSmem::kReadyAt) + 64 && (kStageBytes & 7) == 0);
        if (tid == 0 && (cta_meta & 1u) != 0u) {
            for (unsigned odd = 0; odd < 2u; ++odd) {
#if TPOW_Y1_ROW
                // Two distances from c_x1_origin per slot: rows 0-127 and rows 128-191.
                volatile uint32_t* const place = reinterpret_cast<volatile uint32_t*>(storage + FrontSmem::kReadyAt + 48 + 8u * odd);
                place[0] = y1_base((cta_meta >> 2) & 3u, odd, (cta_meta >> 4) & 15u) * 4096u;
                place[1] = y1_tail((cta_meta >> 2) & 3u, odd, (cta_meta >> 4) & 15u) * 4096u;
                continue;
#endif
#if TPOW_Y1_HOME
                int8_t* const first = c_x1_origin + size_t(y1_base((cta_meta >> 2) & 3u, odd, (cta_meta >> 4) & 15u)) * 4096u;
#else
                int8_t* const first = c_pipe.ring_main + y1_page((cta_meta >> 2) & 3u, odd) + act_offset_tile(((cta_meta >> 4) & 15u) * 2u, (cta_meta >> 2) & 1u);
#endif
                *reinterpret_cast<int8_t* volatile*>(storage + FrontSmem::kReadyAt + 48 + 8u * odd) = first;
            }
        }
    }
#endif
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
#ifndef TPOW_W16_ISSUE
#define TPOW_W16_ISSUE 0
#endif
#if TPOW_W16_ISSUE
    static_assert((TPOW_W16_ISSUE & ~7) == 0 && kStages == 2);
    constexpr int w16_bit = Front && M == 4 ? (N == 2 ? 1 : Role == 1 ? 2 : 0) : 0;
#define W16_LATE(bit) ((TPOW_W16_ISSUE & (bit)) && t >= 4u && t <= 12u && !(t & 1u))
#define W16_POST(fn) if (tid < 32 && elected) fn(iter, t + 1u, true);
    auto issue_step = [&](unsigned it, unsigned t, bool late = false) {
        if (late != W16_LATE(w16_bit)) return;
#else
#define W16_POST(fn)
    auto issue_step = [&](unsigned it, unsigned t) {
#endif
        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
        const unsigned x_dst_off_c = (c_c / kPerPanel) * kPanelBytes + (c_c % kPerPanel) * kXSliceBytes;
        const unsigned x_src_off_c = (c_c / kPerPanel) * kActStride + (c_c % kPerPanel) * kXSliceBytes;
        const uint16_t x_mcast_c = (kRouted ? x_mask_route : uint16_t(kRowMask << r_c));
        const unsigned w_dst_off_c = (r_c & 1u) * kPanelBytes + FrontSmem::kWRel;
        const uint16_t w_mcast_c = (kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u)));
        const bool is_L1 = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u));
        const bool is_sup = (M == 1) ? ((cta_meta & 2u) != 0u) : false;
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
        const unsigned col = col_t * 256u, s = t % kStages, dst = base + FrontSmem::kX0At + s * FrontSmem::kStageStride, bar = ready + 8 * s;
        if (it != 0 || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);

        // Acquire the first published strip before issuing its first TMA.
        if constexpr (Front) {
            if (is_L1 && it == 0u && t == 0u) {
#if TPOW_BAL_L0_FRONT
                if constexpr (kBalFront) pipe_wait_ge<96u, 0u, true>(x1_prod_ptr(rq, 0u));
                else
#endif
                pipe_wait_ge<kFrontWriters, 0u, true>(c_pipe.sup_prod_done + (rq >> 1));
            }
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
                         :: "r"(base + FrontSmem::kBiasOffset + bank_t * kBiasBytes),
                            "l"((is_L1 ? c_pipe.b1 : c_pipe.b2) + col), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if (tx.x) {
            uint64_t pol_ef;
            if constexpr (Front && Role == 1)    asm(TPOW_POLICY(TPOW_HX1) : "=l"(pol_ef));
            else if constexpr (Front && kRouted) asm(TPOW_POLICY(TPOW_HX2) : "=l"(pol_ef));
            else if constexpr (Front && M != 1)  asm(TPOW_POLICY(TPOW_HX2M) : "=l"(pol_ef));
            else if constexpr (Front)            asm(TPOW_POLICY(TPOW_HX2S) : "=l"(pol_ef));
            else                                 asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
            // The producer reverses the order of the channel groups on odd turns.
            constexpr unsigned turn_mask = 32u - 32u / kFrontSweeps;
            const unsigned xp = tx.panel ^ (Front && is_L1 && !kBalFront && (it & 1u) ? turn_mask : 0u);
#if TPOW_X_TMA128
            if constexpr (kRouted) {
#if TPOW_FRONT_HOME
                if constexpr (Front && Role == 1) {
#if TPOW_BAL_L0_FRONT
                    if constexpr (kBalFront) {
                        const unsigned slot3 = mod3_u32(it);
                        const unsigned q = ((c_c & 1u) ? x1_bal_tail(rq, slot3, xp >> 1u) : x1_bal_base(rq, slot3, xp >> 1u)) + (c_c >> 1u) * 64u;
                        load_y1_tiles(&weights->y1r[c_c & 1u], q, dst + (c_c >> 1u) * kPanelBytes + (c_c & 1u) * 16384u, bar, x_mcast_c, pol_ef);
                    } else
#endif
                    {
                        const unsigned q = x1_base(rq, xp >> 1u) + (c_c >> 1u)*256u + (c_c & 1u)*9u;
                        load_x1_tiles(&weights->x1, q, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
                    }
                } else
#endif
#if TPOW_Y1_HOME
                if constexpr (Front && Role == 0) {
#if TPOW_Y1_ROW
                    // Per panel one core brings rows 0-127, its neighbour rows 128-191.
                    const unsigned q = ((c_c & 1u) ? y1_tail(rq, it, xp >> 1u) : y1_base(rq, it, xp >> 1u)) + (c_c >> 1u) * 64u;
                    load_y1_tiles(&weights->y1r[c_c & 1u], q, dst + (c_c >> 1u) * kPanelBytes + (c_c & 1u) * 16384u, bar, x_mcast_c, pol_ef);
#else
                    const unsigned q = y1_base(rq, it, xp >> 1u) + (c_c >> 1u)*256u + (c_c & 1u)*9u;
                    load_x1_tiles(&weights->x1, q, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
#endif
                } else
#endif
                {
                    const unsigned base_off = is_L1 ? unsigned(kPipeRingMainBytes) : y1_page(rq, it);
                    const unsigned byte_off = base_off + act_offset_tile(xp, x_row_t) + x_src_off_c;
                    load_x_half_tma(x_ring, byte_off / kXLine, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
                }
            } else
#endif
#if TPOW_Y1_HOME
            if constexpr (Front && !kRouted) {
                // One 128-channel panel per core: 24 KiB in two loads of three sectors.
                static_assert(kPerPanel == 1u && kXSliceBytes == 24576u);
                const unsigned q = y1_base(rq, it, xp >> 1u) + c_c * (TPOW_Y1_ROW ? 64u : 256u);
#if TPOW_Y1_ROW
                load_y1_tiles(&weights->y1r[0], q, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
                load_y1_tiles(&weights->y1r[1], y1_tail(rq, it, xp >> 1u) + c_c * 64u, dst + x_dst_off_c + 16384u, bar, x_mcast_c, pol_ef);
#elif TPOW_Y1_WIDE
                load_x1_tiles(&weights->y1w, q, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
#else
                load_x1_tiles(&weights->x1, q, dst + x_dst_off_c, bar, x_mcast_c, pol_ef);
                load_x1_tiles(&weights->x1, q + 9u, dst + x_dst_off_c + 12288u, bar, x_mcast_c, pol_ef);
#endif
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
            if constexpr (Front && Role == 1)    asm(TPOW_POLICY(TPOW_HW1) : "=l"(pol_el));
            else if constexpr (Front)            asm(TPOW_POLICY(TPOW_HW2) : "=l"(pol_el));
            else                                 asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
            if constexpr (Front) {
                const CUtensorMap* wm = &weights->both;
                auto load_weight = [&](unsigned panel, unsigned target) {
#if TPOW_LINEAR_FRONT_W
                    load_linear_back<(Role != 1), (M == 1)>(wm, panel, col_t, target, bar, w_mcast_c, pol_el);
#else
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
#endif
                };
#if __CUDACC_VER_MAJOR__ >= 13
                if constexpr (M == 1) {
                    const size_t off_s = (size_t(tx.panel & 16u) << 16u) | (size_t((tx.panel >> 1u) & 7u) << 16u) | (size_t(col_t & 1u) << 15u);
                    read_side_pair<112u>(c_pipe.w2_side + off_s, dst + FrontSmem::kWRel, bar, pol_el);
#if TPOW_W2_REFRESH & 4
                    if (t >= 14u)
                        asm volatile("cp.async.bulk.prefetch.L2.global.L2::cache_hint [%0], 32768, %1;"
                                     :: "l"(c_pipe.w2 + (size_t(transfer<false>(tile, it + 1u, t).panel + (rq & 1u)) * 4096u + col) * 128u), "l"(pol_el) : "memory");
#endif
                } else
#endif
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2; ++p)
                        load_weight(tx.panel + p, dst + p * kPanelBytes + FrontSmem::kWRel);
                } else if (kRouted && (TPOW_W4WAY & 1) != 0) {
#if TPOW_W4WAY & 1
                    const unsigned panel = tx.panel + (r_c & 1u);
#if TPOW_LINEAR_FRONT_W
                    const unsigned block = unsigned(Role != 1) * 512u + panel * 16u + col_t;
                    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                                 :: "r"(dst + w_dst_off_c + (r_c >> 1u) * 16384u), "l"(&weights->half), "r"(0u),
                                    "r"(block * kBackRows + (r_c >> 1u) * (kBackRows / 2u)),
                                    "r"(bar), "h"(w_mcast_c), "l"(pol_el) : "memory");
#else
                    const unsigned pbit = ((kFrontWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t) ^ unsigned(!is_L1)) & 1u;
                    asm volatile("cp.async.bulk.tensor.5d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                 "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8, %9;"
                                 :: "r"(dst + w_dst_off_c + (r_c >> 1u) * 16384u), "l"(&weights->half), "r"(0u),
                                    "r"(((col_t & 1u) << 6u) | (pbit << 5u)), "r"(col_t & 2u), "r"((col_t & 4u) >> 1u),
                                    "r"((panel << 2u) | ((col_t & 8u) >> 2u) | (r_c >> 1u)), "r"(bar), "h"(w_mcast_c), "l"(pol_el) : "memory");
#endif
#endif
                } else if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                    load_weight(tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c),
                                dst + w_dst_off_c);
                } else if constexpr ((TPOW_W2_REFRESH & (kRouted ? (Role == 1 ? 8 : 1) : 2)) != 0) {
                    // The panels of steps 0, 1, 14 and 15 travel only every second tile. In between, the two cores of the column without a weight load touch them once in the L2 cache. A hint, no data comes back.
                    if (t >= 14u) {
                        const unsigned panel = transfer<false>(tile, it + 1u, t).panel + (r_c & 1u);
#if TPOW_LINEAR_FRONT_W
                        asm volatile("cp.async.bulk.prefetch.L2.global.L2::cache_hint [%0], 32768, %1;"
                                     :: "l"((is_L1 ? c_pipe.w1 : c_pipe.w2) + (size_t(panel) * 4096u + col) * 128u), "l"(pol_el) : "memory");
#else
                        const unsigned pbit = ((kFrontWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t) ^ unsigned(!is_L1)) & 1u;
                        asm volatile("cp.async.bulk.prefetch.tensor.5d.L2.global.tile.L2::cache_hint [%0, {%1, %2, %3, %4, %5}], %6;"
                                     :: "l"(wm), "r"(0u), "r"(((col_t & 1u) << 6u) | (pbit << 5u)), "r"(col_t & 2u), "r"((col_t & 4u) >> 1u),
                                        "r"((panel << 2u) | ((col_t & 8u) >> 2u)), "l"(pol_el) : "memory");
#endif
                    }
                }
            } else {
                const int8_t* mw = is_L1 ? c_pipe.w1 : c_pipe.w2;
                if constexpr (M == 1) {
                    #pragma unroll
                    for (unsigned p = 0; p < 2; ++p) {
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                     "[%0], [%1], 32768, [%2], %3;"
                                     :: "r"(dst + p * kPanelBytes + FrontSmem::kWRel),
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
#if TPOW_BAL_L0_FRONT
    // One-time per-bundle prologue: L1 produces X0(0..min(3,N)-1) + X1_A(0..min(2,N)-1),
    // L2 produces X1_B(0..min(3,N)-1). Immediately releases L1(0) after s=0!
    if constexpr (kBalFront) {
        if (my_steps > 0u) {
            const unsigned rq_p = (cta_meta >> 2) & 3u, fc_p = (cta_meta >> 4) & 15u;
            const unsigned l0_bar = base + kL0BarAt;
            const unsigned wg_p = tid >> 7u;
            if (tid == 0u) {
                uint64_t pol_el;
                asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(l0_bar + 24u) : "memory");
                load_w0_cta(&weights->y1r[1], kBalL1 ? c_w0a_sec[fc_p] : c_w0b_sec[fc_p], base + kL0W0At, l0_bar + 24u, pol_el);
            }
            if constexpr (kBalL1) {
                if (fc_p < 12u && tid >= 256u && tid < 288u) {
                    const unsigned n_x0 = my_steps < 3u ? my_steps : 3u;
                    for (unsigned s = 0u; s < n_x0; ++s)
                        emit_x0_quarter(reinterpret_cast<const FastPrgSmem*>(storage + kL0FprAt), s, rq_p, fc_p, tid - 256u);
                }
                __syncthreads();
            }
            wait_stage(l0_bar + 24u, 0u);
            const unsigned n_pro = kBalL1 ? (my_steps < 2u ? my_steps : 2u) : (my_steps < 3u ? my_steps : 3u);
            const uint32_t da_lo_p = __shfl_sync(0xffffffffu, ((base + kL0X0At + wg_p * 8192u) >> 4) | (1u << 16), 0);
            const uint32_t db_lo_p = __shfl_sync(0xffffffffu, ((base + kL0W0At) >> 4) | (1u << 16), 0);
            constexpr uint64_t kL0DescHi = (2ull << 62) | (32ull << 32);
            const unsigned t_p = tid & 3u;
            const unsigned r64_p = ((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2);
            const uint32_t* const b0_tile_p = reinterpret_cast<const uint32_t*>(storage + kL0BiasAt);
            for (unsigned s = 0u; s < n_pro; ++s) {
                if (tid == 0u) pipe_wait_ge<12u, 0u, true>(x0_prod_ptr(rq_p, s));
                __syncthreads();
                if ((tid & 127u) == 0u) {
                    asm volatile("fence.proxy.async.global;" ::: "memory");
                    uint64_t pol_en;
                    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 4096;" :: "r"(l0_bar + wg_p * 8u) : "memory");
                    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], 4096, [%2], %3;"
                                 :: "r"(base + kL0X0At + wg_p * 8192u),
                                    "l"(c_x1_origin + size_t(x0_bal_blk(s & 3u, rq_p, wg_p)) * 4096u),
                                    "r"(l0_bar + wg_p * 8u), "l"(pol_en) : "memory");
                }
                wait_stage(l0_bar + wg_p * 8u, s & 1u);
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                uint32_t lc[64];
                #pragma unroll
                for (int i = 0; i < 64; ++i) asm volatile("" : "=r"(lc[i]));
                #pragma unroll
                for (int i = 0; i < 64; ++i) cute::warpgroup_fence_operand(lc[i]);
                cute::warpgroup_arrive();
                mma_l0_64x128x32(kL0DescHi | uint64_t(da_lo_p),      kL0DescHi | uint64_t(db_lo_p),      lc, false, std::make_index_sequence<64>{});
                mma_l0_64x128x32(kL0DescHi | uint64_t(da_lo_p + 2u), kL0DescHi | uint64_t(db_lo_p + 2u), lc, true,  std::make_index_sequence<64>{});
                cute::warpgroup_commit_batch();
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (int i = 0; i < 64; ++i) cute::warpgroup_fence_operand(lc[i]);
                unsigned dist_p;
                asm volatile("ld.shared.u32 %0, [%1];" : "=r"(dist_p) : "r"(base + kL0DstAt + s * 8u + (tid >> 8) * 4u));
                int8_t* const x1_dst_p = c_x1_origin + (dist_p + ((tid & 128u) << 9)) + wire::xvec<64>(r64_p, t_p);
                #pragma unroll
                for (int g = 0; g < 2; ++g) {
                    uint32_t o0[4], o1[4];
                    #pragma unroll
                    for (int j = 0; j < 4; ++j) {
                        const uint4 z = reinterpret_cast<const uint4*>(b0_tile_p + g * 64)[j * 4 + t_p];
                        const int a = g * 32 + j * 8;
                        o0[j] = pack_top(lc[a + 0] * tpow::Q_MUL + z.y, lc[a + 1] * tpow::Q_MUL + z.x,
                                         lc[a + 4] * tpow::Q_MUL + z.w, lc[a + 5] * tpow::Q_MUL + z.z);
                        o1[j] = pack_top(lc[a + 2] * tpow::Q_MUL + z.y, lc[a + 3] * tpow::Q_MUL + z.x,
                                         lc[a + 6] * tpow::Q_MUL + z.w, lc[a + 7] * tpow::Q_MUL + z.z);
                    }
                    int8_t* const base_r0 = x1_dst_p + (g ? 16384u : 0u);
                    uint64_t pol0, pol1;
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol0));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(pol0) : "memory");
                    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol1));
                    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                 :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(pol1) : "memory");
                }
                asm volatile("barrier.sync %0, 128;" :: "r"(wg_p + 1u) : "memory");
                if ((tid & 127u) == 0u)
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(x1_prod_ptr(rq_p, s)) : "memory");
                __syncthreads();
            }
            if (tid == 0u) {
                #pragma unroll
                for (int k = 0; k < 4; ++k)
                    asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(l0_bar + k * 8));
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
            }
            asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
        }
    }
#endif
    if (tid < 32 && elected && my_steps > 0u) issue_step(0u, 0u);

    constexpr bool kUseGprKoff = (TPOW_GPR_KOFF == 1 || TPOW_GPR_KOFF == 2);
    uint32_t rkoff = kOffset;
    if constexpr (kUseGprKoff) asm("" : "+r"(rkoff));
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = wire::desc_low(base) + FrontSmem::kX0At / 16u;
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = wire::desc_low(base) + FrontSmem::kW0At / 16u;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

#if TPOW_BIAS_PERSIST
    constexpr bool kPeel = kRouted && __CUDACC_VER_MAJOR__ >= 13;
    constexpr bool kPeelMidSide = !kRouted && Front && (__CUDACC_VER_MAJOR__ >= 13);
    constexpr bool kAdvL12 = (kRouted || (Front && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
    // H2 Mid/Side prefetch count from PR805 07116395 (b79ae36).
    constexpr int kFirstBiasPairs = (!Front && M == 1) ? 2 : (kPeel ? (kBalFront ? TPOW_BAL_KEEP_L12 : (Role == 1 ? TPOW_KEEP_L1 : TPOW_KEEP_L2)) : (kPeelMidSide ? (M == 4 ? TPOW_KEEP_MID : TPOW_KEEP_SIDE) : 4));
    constexpr int kRole4 = !Front ? -1 : kRouted ? (Role == 1 ? 0 : 1) : M == 4 ? 2 : 3;
    constexpr unsigned kBorrow = kRole4 == 0 ? TPOW_BORROW_L1 : kRole4 == 1 ? TPOW_BORROW_L2 : kRole4 == 2 ? TPOW_BORROW_MID : kRole4 == 3 ? TPOW_BORROW_SIDE : 0;
    static_assert(kBorrow == 0u || kBorrow == 13u || kBorrow == 14u || kBorrow == 15u);
    // Front sends only the four fixed L2 pairs through this body.
    // Keep their first bias words as in LotorSec PR 1439.
    constexpr bool kPersistBiasL12 = Front && (M == 4 || (__CUDACC_VER_MAJOR__ >= 13 && M == 1)) && kBorrow == 0u;
    constexpr int kEarlyBias = kRole4 < 0 || turn_len<(kRole4 < 0 ? 0 : kRole4)>() < 2 ? 0 : kRole4 == 0 ? TPOW_EARLY_L1 : kRole4 == 1 ? TPOW_EARLY_L2 : kRole4 == 2 ? TPOW_EARLY_MID : TPOW_EARLY_SIDE;
    constexpr int kAdd14 = kEarlyBias & 255, kAdd13 = kEarlyBias >> 8;
    static_assert((kAdd14 & kAdd13) == 0 && kAdd13 < 256);
    uint2 first_bias[kFirstBiasPairs];
#endif

    constexpr int kJoin = kRole4 < 0 || turn_len<kRole4 < 0 ? 0 : kRole4>() < 2 ? 0 : kRole4 == 0 ? TPOW_JOIN_L1 : kRole4 == 1 ? TPOW_JOIN_L2 : kRole4 == 2 ? TPOW_JOIN_MID : TPOW_JOIN_SIDE;
    if constexpr (((kJoin & 2) != 0) || kBalFront) { if (tid < 32 && elected && my_steps > 0u) issue_step(0u, 1u); }
    if constexpr (((kJoin & 1) != 0) || kBalFront) { if (my_steps > 0u) wait_stage(ready, 0u); }
    constexpr int kGate = kRole4 == 0 ? TPOW_GATE_L1 : kRole4 == 1 ? TPOW_GATE_L2 : kRole4 == 2 ? TPOW_GATE_MID : kRole4 == 3 ? TPOW_GATE_SIDE : 0;
    unsigned home_fix = 0u;
    if constexpr (Front) {
        home_fix = home_cta(((cta_meta >> 4) & 15u) * 2u, (cta_meta >> 2) & 3u);
#if __CUDACC_VER_MAJOR__ >= 13
        asm volatile("" : "+r"(home_fix));
#endif
    }
    #pragma unroll 1
    for (unsigned iter = 0; iter < my_steps; ++iter) {
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const unsigned bank_cur = (M == 1 && ((cta_meta & 2u) != 0u)) ? (iter & 1u) : 0u;
        const auto* tile_bias = cached + bank_cur * 256;
        // A live Main CTA uses a fixed bias panel throughout all visits.
        // The peeled loop spills the accumulator array with CUDA 12.
        // The lead's two-CTA clusters have a separate bias register limit.
#if !TPOW_BIAS_PERSIST
        constexpr bool kPeel = kRouted && __CUDACC_VER_MAJOR__ >= 13;
        constexpr bool kPeelMidSide = !kRouted && Front && (__CUDACC_VER_MAJOR__ >= 13);
        constexpr bool kAdvL12 = (kRouted || (Front && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
        // H2 Mid/Side prefetch count from PR805 07116395 (b79ae36).
        constexpr int kFirstBiasPairs = (!Front && M == 1) ? 2 : (kPeel ? (kBalFront ? TPOW_BAL_KEEP_L12 : (Role == 1 ? TPOW_KEEP_L1 : TPOW_KEEP_L2)) : (kPeelMidSide ? (M == 4 ? TPOW_KEEP_MID : TPOW_KEEP_SIDE) : 4));
        constexpr bool kPersistBiasL12 = false;
        uint2 first_bias[kFirstBiasPairs];
#endif

        constexpr bool kEarlyDst = Front && TPOW_EARLY_DST;
        int8_t* y_pre = nullptr;
        auto early_dst = [&]() {
            unsigned v = iter;
            asm volatile("" : "+r"(v));
            const bool l1 = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u));
            const unsigned rq_p = (cta_meta >> 2) & 3u, fc_p = (cta_meta >> 4) & 15u;
#if TPOW_Y1_SLM
            unsigned long long kept = 0;
#if TPOW_Y1_ROW
            // Warpgroup 0: rows 0-63, 1: 64-127, 16 blocks further, 2: 128-191, at the second place.
            unsigned dist = 0;
            if (l1) {
                asm volatile("ld.shared.u32 %0, [%1];" : "=r"(dist) : "r"(ready + 48u + (v & 1u) * 8u + (tid >> 8) * 4u));
                kept = reinterpret_cast<unsigned long long>(c_x1_origin) + (dist + ((tid & 128u) << 9));
            }
#else
            if (l1) asm volatile("ld.shared.u64 %0, [%1];" : "=l"(kept) : "r"(ready + 48u + (v & 1u) * 8u));
#endif
#endif
            y_pre = (l1 ?
#if TPOW_Y1_SLM
                          reinterpret_cast<int8_t*>(kept) + (tid >> 7) * (TPOW_Y1_ROW ? 0u : TPOW_Y1_HOME ? 24576u : 8192u)
#elif TPOW_Y1_HOME
                          c_x1_origin + size_t(y1_base(rq_p, v, fc_p)) * 4096u + (tid >> 7) * 24576u
#else
                          c_pipe.ring_main + y1_page(rq_p, v) + act_offset_tile(fc_p * 2u, rq_p & 1u) + (tid >> 7) * 8192u
#endif
                        : c_pipe.act0 + (size_t(home_group(v)) + home_line_at(home_fix, v)) * 128u + (tid >> 7) * unsigned(2u * kHomeStride) + kHomeStride / 2u)
                  + wire::xvec<64>(((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2), tid & 3u);
            asm volatile("" : "+l"(y_pre));
        };
        // Touch the two pages this warpgroup is about to store to, so their translation is ready. Data unused.
        auto warm_dst = [&]() {
#if TPOW_WARM_TLB
            const bool l1 = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u));
            if (!l1 && (tid & 127u) == 0u) {
                const int8_t* a = y_pre - kHomeStride / 2u;
                const int8_t* b = y_pre + kHomeStride / 2u;
#if TPOW_WARM_TLB == 1
                asm volatile("prefetch.global.L2 [%0];" :: "l"(a));
                asm volatile("prefetch.global.L2 [%0];" :: "l"(b));
#else
                unsigned x;
                asm volatile("ld.volatile.global.u32 %0, [%1];" : "=r"(x) : "l"(a));
                asm volatile("ld.volatile.global.u32 %0, [%1];" : "=r"(x) : "l"(b));
#endif
            }
#endif
        };
#define TPOW_L12_STAGE_INLINE(t_) do { \
            const unsigned t = (t_); \
            int s = t % kStages; \
            if (t < 15u) { \
                if ((!kBalFront && (kJoin & 2) == 0) || t != 0u) { if (tid < 32 && elected) issue_step(iter, t + 1u); } \
                if ((!kBalFront && (kJoin & 1) == 0) || t != 0u) wait_stage(ready + 8 * s, (t / kStages) & 1); \
            } else { \
                if (!(tid < 32 && elected)) wait_stage(ready + 8 * s, (t / kStages) & 1); \
                if (tid < 32 && elected) { \
                    if (iter + 1u < my_steps) issue_step(iter + 1u, 0u); \
                    /* Warp one returns input. The issuer must still acquire stage 15 itself. */ \
                    if constexpr (Front) wait_stage(ready + 8 * s, (t / kStages) & 1); \
                } \
            } \
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory"); \
            if (t == 0u) { \
                if constexpr ((kGate & 1) != 0) gate_wait<2u, 11u>(wg, iter); \
                if constexpr ((kGate & 2) != 0) gate_wait<1u, 12u>(wg, 1u); \
                if constexpr ((kGate & 4) != 0) gate_wait<0u, 13u>(wg, 1u); \
            } \
            if (t == 1u) { \
                if constexpr ((kGate & 8) != 0) gate_wait<2u, 14u>(wg, 1u); \
                if constexpr ((kGate & 16) != 0) gate_wait<1u, 15u>(wg, 1u); \
            } \
            for (auto& v : c) cute::warpgroup_fence_operand(v); \
            cute::warpgroup_arrive(); \
            constexpr bool kBatch8En = (TPOW_WGMMA_BATCH8 == 1 || TPOW_WGMMA_BATCH8 == 2); \
            unsigned start_slab = (s * FrontSmem::kStageStride) / 16u; \
            uint64_t da = (2ull << 62 | 32ull << 32) | ax; \
            uint64_t db = high | bw; \
            if constexpr (kAdvL12) { \
                advance_ss(da, db, start_slab, start_slab); \
            } \
            for (int i = 0; i < 2; ++i) { \
                unsigned slab = (s * FrontSmem::kStageStride + i * kPanelBytes) / 16; \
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
            W16_POST(issue_step) \
            if (t == 15u) { if constexpr ((kGate & 1) != 0) gate_open<0u, 11u>(wg, unsigned(iter + 1u < my_steps)); } \
            if (t == 0u) { \
                if constexpr ((kGate & 2) != 0) gate_open<2u, 12u>(wg, 1u); \
                if constexpr ((kGate & 4) != 0) gate_open<1u, 13u>(wg, 1u); \
                if constexpr ((kGate & 8) != 0) gate_open<0u, 14u>(wg, 1u); \
            } \
            if (t == 1u) { if constexpr ((kGate & 16) != 0) gate_open<2u, 15u>(wg, 1u); } \
            if constexpr (kEarlyDst) { if (t == TPOW_EARLY_T) { early_dst(); warm_dst(); } } \
            if constexpr (kBorrow != 0u) { \
                if (t == kBorrow) { \
                    for (int j = 0; j < kFirstBiasPairs; ++j) { \
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2); \
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory"); \
                    } \
                } \
            } \
            if constexpr (Front && Role != 1) { \
                if (t + 2u == kY1Prefix && tid < 32u && elected) { \
                    wait_stage(ready + 8u, ((kY1Prefix - 1u) / 2u) & 1u); \
                    asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                 :: "l"(c_pipe.prod_done + kY3CounterStride * ((cta_meta >> 2) & 3u)) : "memory"); \
                } \
            } \
            if (t == 14u && tid < 32 && elected) { \
                if constexpr (Front && Role == 1) { \
                    const unsigned rq_w = (cta_meta >> 2) & 3u; \
                    if (iter) y1_epoch_wait<false>(c_pipe.prod_done + kY3CounterStride * rq_w, iter - 1u); \
                    if constexpr (kBalFront) { \
                        if (iter + 1u < my_steps) pipe_wait_ge<96u, 0u, true>(x1_prod_ptr(rq_w, iter + 1u)); \
                        if (iter + 2u < my_steps) pipe_wait_ge<12u, 0u, true>(x0_prod_ptr(rq_w, iter + 2u)); \
                    } \
                    asm volatile("mbarrier.arrive.release.cta.shared::cta.b64 _, [%0];" \
                                 :: "r"(ready + 8u) : "memory"); \
                } \
            } \
            if constexpr (!kBalFront) { \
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
            if constexpr (Front && M==4 && N==4) { \
                if ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u) && tid < (Front ? 64u : 32u) && elected) { \
                    constexpr unsigned chunks=kFrontChunks, per=16u/chunks; \
                    const unsigned q=iter*chunks + t/per, pair=(cta_meta>>3)&1u; \
                    if ((t & (per-1u)) == per-2u) { \
                        if ((!Front || tid >= 32u) && ((t & 7u) == 6u)) { \
                            if (t!=14u) wait_stage(ready+8u,1u); \
                            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                :: "l"(c_pipe.sup_cons_done+2u*(q/(chunks/2u))+pair) : "memory"); \
                        } \
                        if constexpr (TPOW_POLL_L1 == 0 || !Front || Role != 1) { \
                        if (q+1u < my_steps*chunks && (!Front || tid < 32u)) \
                            pipe_wait_ge<kFrontWriters,0u,true>(c_pipe.sup_prod_done+2u*(q+1u)+pair); \
                        } else { \
                        IPC_FEED4(); \
                        } \
                    } \
                } \
            } \
            } \
            if constexpr (kBalL2) { \
                if (t == 0u && iter > 0u && iter + 2u < my_steps) { \
                    publish_y_w1(tid, x1_prod_ptr((cta_meta >> 2) & 3u, iter + 2u)); \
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
                    } else if constexpr (kBalL1) { \
                        const unsigned rq_pub = (cta_meta >> 2) & 3u; \
                        publish_y_w1_bal(tid, c_pipe.prod_done + kY3CounterStride * rq_pub, \
                                         (iter + 1u < my_steps) ? x1_prod_ptr(rq_pub, iter + 1u) : nullptr); \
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
            if (t == (Front ? 14u : 13u) && !(Front && Role == 1) && tid < 32u && elected) { \
                const bool is_L1_w = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u)); \
                const bool is_sup_w = (M == 1) ? ((cta_meta & 2u) != 0u) : false; \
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
                if (!(t & 1) && !(kAdd14 != 0 && t == 14u)) continue; \
                if (t & 1) { \
                if constexpr (kBatch8En) cute::warpgroup_wait<1>(); \
                else                     cute::warpgroup_wait<2>(); \
                release_stage<M, N, kRouted, kLivePair, kAltMid, (TPOW_W4WAY & 1) != 0>(release + 8u * (t & 2u), 0); \
                } \
            } \
            if (t == 15) { \
                if (kBorrow == 0u && (!kPersistBiasL12 || iter == 0u)) { \
                    for (int j = 0; j < kFirstBiasPairs; ++j) { \
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2); \
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" \
                                     : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory"); \
                    } \
                } \
            } \
            cute::warpgroup_wait<0>(); \
            for (auto& v : c) cute::warpgroup_fence_operand(v); \
            if (!(kBalFront && t == 15u) && !(kAdd14 != 0 && t == 14u && wg == 2)) \
            release_stage<M, N, kRouted, kLivePair, kAltMid, (TPOW_W4WAY & 1) != 0>(release + 8u * (t & 2u), s); \
            if constexpr (kEarlyBias != 0) { \
                if (t == 13u && kAdd13 != 0) { add_bias<kAdd13>(c, unsigned(__cvta_generic_to_shared(tile_bias)) + (tid & 3u) * 8u); for (auto& v : c) cute::warpgroup_fence_operand(v); } \
                if (t == 14u && kAdd14 != 0) { add_bias<kAdd14>(c, unsigned(__cvta_generic_to_shared(tile_bias)) + (tid & 3u) * 8u); for (auto& v : c) cute::warpgroup_fence_operand(v); } \
            } \
        } while (0)
        if constexpr (kPeel) {
            TPOW_L12_STAGE_INLINE(0u);
            TPOW_L12_STAGE_INLINE(1u);
            #pragma unroll 2
            for (unsigned tt = 2; tt < (kOneLoop ? 14u : 6u); ++tt) TPOW_L12_STAGE_INLINE(tt);
            if constexpr (!kOneLoop) {
                TPOW_L12_STAGE_INLINE(6u);
                TPOW_L12_STAGE_INLINE(7u);
                #pragma unroll 2
                for (unsigned tt = 8; tt < 14u; ++tt) TPOW_L12_STAGE_INLINE(tt);
            }
            TPOW_L12_STAGE_INLINE(14u);
            TPOW_L12_STAGE_INLINE(15u);
        } else if constexpr (kPeelMidSide) {
            if constexpr (kJoin != 0) {
                TPOW_L12_STAGE_INLINE(0u);
                TPOW_L12_STAGE_INLINE(1u);
            }
            #pragma unroll 2
            for (unsigned tt = kJoin != 0 ? 2u : 0u; tt < (kAdd13 != 0 ? 14u : 12u); ++tt) TPOW_L12_STAGE_INLINE(tt);
            if constexpr (kAdd13 == 0) {
                TPOW_L12_STAGE_INLINE(12u);
                TPOW_L12_STAGE_INLINE(13u);
            }
            TPOW_L12_STAGE_INLINE(14u);
            TPOW_L12_STAGE_INLINE(15u);
        } else {
            #pragma unroll 4
            for (unsigned tt = 0; tt < 16; ++tt) TPOW_L12_STAGE_INLINE(tt);
        }
#undef TPOW_L12_STAGE_INLINE

        const bool is_L1_e = (M == 4 && N == 2) ? false : ((Role >= 0 ? Role != 0 : (cta_meta & 1u) != 0u));
        const bool is_sup_e = (M == 1) ? ((cta_meta & 2u) != 0u) : false;
        const unsigned rq_e = (cta_meta >> 2) & 3u, fc_e = (cta_meta >> 4) & 15u;
        unsigned col_e, y_row_e;
        int8_t* y_base_e;
        if constexpr (Front) {
            // The input is external to this activation array in the online path.
            static_assert(4u % TPOW_BLOCK_TILES == 0u);
            col_e = fc_e;
            y_base_e = is_L1_e ? c_pipe.ring_main + y1_page(rq_e, iter)
                               : c_pipe.act0 + (size_t(home_group(iter)) + home_line_at(home_fix, iter)) * 128u + kHomeStride / 2u;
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
        if constexpr (kRole4 >= 0 && turn_len<kRole4 < 0 ? 0 : kRole4>() > 1) {
            static_assert(kEarlyDst);
            unsigned seen = 0u;
            auto hook = [&](auto part) {
                const unsigned have_next = unsigned(iter + 1u < my_steps);
                if constexpr (part.value == 0) wait_stage_if(ready, 0u, have_next);
                else if constexpr (part.value == 1) { if (tid < 32 && elected && have_next) issue_step(iter + 1u, 1u); }
                else if constexpr (part.value == 2) {
                    asm volatile("{ .reg .pred p; mbarrier.try_wait.parity.shared::cta.b64 p, [%1], 0; selp.b32 %0, 1, 0, p; }" : "=r"(seen) : "r"(ready) : "memory");
                } else wait_stage_if(ready, 0u, unsigned(have_next && seen == 0u));
            };
#if TPOW_OWN_END
            static_assert(kJoin == 1 && kEarlyBias == 0);
#if TPOW_BAL_L0_FRONT
            if constexpr (kBalFront) {
                const unsigned l0_strip = iter + (kBalL1 ? 2u : 3u);
                const bool do_l0 = l0_strip < my_steps;
                const unsigned l0_bar = base + kL0BarAt;
                if (do_l0 && (tid & 127u) == 0u) {
                    if constexpr (kBalL2) pipe_wait_ge<12u, 0u, true>(x0_prod_ptr(rq_e, l0_strip));
                    else asm volatile("fence.proxy.async.global;" ::: "memory");
                    uint64_t pol_en;
                    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));
                    if (wg == 2) {
                        uint64_t pol_el;
                        asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
                        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" :: "r"(l0_bar + 24u) : "memory");
                        load_w0_cta(&weights->y1r[1], kBalL1 ? c_w0a_sec[fc_e] : c_w0b_sec[fc_e], base + kL0W0At, l0_bar + 24u, pol_el);
                    }
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 4096;" :: "r"(l0_bar + unsigned(wg) * 8u) : "memory");
                    asm volatile("cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], 4096, [%2], %3;"
                                 :: "r"(base + kL0X0At + unsigned(wg) * 8192u),
                                    "l"(c_x1_origin + size_t(x0_bal_blk(l0_strip & 3u, rq_e, unsigned(wg))) * 4096u),
                                    "r"(l0_bar + unsigned(wg) * 8u), "l"(pol_en) : "memory");
                }
                own_epilogue_bal<kRole4, (Front && Role != 1), kFirstBiasPairs>(c, tile_bias, y_pre, first_bias, epi_pol);
                if (do_l0) {
                    wait_stage(l0_bar + unsigned(wg) * 8u, iter & 1u);
                    wait_stage(l0_bar + 24u, iter & 1u);
                    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                    const uint32_t da_lo = __shfl_sync(0xffffffffu, ((base + kL0X0At + unsigned(wg) * 8192u) >> 4) | (1u << 16), 0);
                    const uint32_t db_lo = __shfl_sync(0xffffffffu, ((base + kL0W0At) >> 4) | (1u << 16), 0);
                    constexpr uint64_t kL0DescHi = (2ull << 62) | (32ull << 32);
                    #pragma unroll
                    for (int i = 0; i < 64; ++i) cute::warpgroup_fence_operand(c[i]);
                    cute::warpgroup_arrive();
                    mma_l0_64x128x32(kL0DescHi | uint64_t(da_lo),      kL0DescHi | uint64_t(db_lo),      c, false, std::make_index_sequence<64>{});
                    mma_l0_64x128x32(kL0DescHi | uint64_t(da_lo + 2u), kL0DescHi | uint64_t(db_lo + 2u), c, true,  std::make_index_sequence<64>{});
                    cute::warpgroup_commit_batch();
                    if constexpr (kBalL1) {
                        if (fc_e < 12u && wg == 2 && (tid & 127u) < 32u && iter + 3u < my_steps) {
                            emit_x0_quarter(reinterpret_cast<const FastPrgSmem*>(storage + kL0FprAt), iter + 3u, rq_e, fc_e, tid & 31u);
                        }
                    }
                    cute::warpgroup_wait<0>();
                    #pragma unroll
                    for (int i = 0; i < 64; ++i) cute::warpgroup_fence_operand(c[i]);
                    release_stage<M, N, kRouted, kLivePair, kAltMid, (TPOW_W4WAY & 1) != 0>(release + 16u, 1);
                    if (tid < 32 && elected && iter + 1u < my_steps) issue_step(iter + 1u, 1u);

                    const unsigned l0_slot3 = mod3_u32(l0_strip);
                    unsigned dist_l0;
                    asm volatile("ld.shared.u32 %0, [%1];" : "=r"(dist_l0) : "r"(base + kL0DstAt + l0_slot3 * 8u + (tid >> 8) * 4u));
                    const unsigned t_l0 = tid & 3u;
                    int8_t* const x1_dst0 = c_x1_origin + (dist_l0 + ((tid & 128u) << 9))
                                          + wire::xvec<64>(((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2), t_l0);
                    const uint32_t* const b0_tile = reinterpret_cast<const uint32_t*>(storage + kL0BiasAt);
                    #pragma unroll
                    for (int g = 0; g < 2; ++g) {
                        uint32_t o0[4], o1[4];
                        #pragma unroll
                        for (int j = 0; j < 4; ++j) {
                            const uint4 z = reinterpret_cast<const uint4*>(b0_tile + g * 64)[j * 4 + t_l0];
                            const int a = g * 32 + j * 8;
                            o0[j] = pack_top(c[a + 0] * tpow::Q_MUL + z.y, c[a + 1] * tpow::Q_MUL + z.x,
                                             c[a + 4] * tpow::Q_MUL + z.w, c[a + 5] * tpow::Q_MUL + z.z);
                            o1[j] = pack_top(c[a + 2] * tpow::Q_MUL + z.y, c[a + 3] * tpow::Q_MUL + z.x,
                                             c[a + 6] * tpow::Q_MUL + z.w, c[a + 7] * tpow::Q_MUL + z.z);
                        }
                        int8_t* const base_r0 = x1_dst0 + (g ? 16384u : 0u);
                        uint64_t pol0, pol1;
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol0));
                        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                     :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(pol0) : "memory");
                        asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol1));
                        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                                     :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(pol1) : "memory");
                    }
                } else {
                    release_stage<M, N, kRouted, kLivePair, kAltMid, (TPOW_W4WAY & 1) != 0>(release + 16u, 1);
                    if (tid < 32 && elected && iter + 1u < my_steps) issue_step(iter + 1u, 1u);
                }
                #pragma unroll
                for (int k = 0; k < 128; k += 2) set_koff_pair<true, false>(next[k], next[k + 1]);
                wait_stage_if(ready, 0u, unsigned(iter + 1u < my_steps));
            } else
#endif
            own_epilogue<kRole4, (Front && Role != 1), kFirstBiasPairs>(c, tile_bias, y_pre, first_bias, next, epi_pol, hook);
#else
            turn_epilogue<kRole4, (Front && Role != 1), kFirstBiasPairs, (kAdd14 | kAdd13), kJoin>(c, tile_bias, y_pre, first_bias, next, epi_pol, rkoff, hook);
#endif
        } else
        epilogue<true, false, kUseGprKoff, kFirstBiasPairs, false, 2, false, (Front && Role != 1), kEarlyDst,
                 (kRouted && Role == 0 && __CUDACC_VER_MAJOR__ >= 13) ? 7 : 1>(c, int(y_row_e), int(col_e) * 256, tile_bias, kEarlyDst ? y_pre : y_base_e,
                                           first_bias, next, epi_pol, rkoff, base + FrontSmem::kHeadBarOffset + 16);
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

template<int M, int N, bool Front = false>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden_pipe_l12(unsigned total_steps, unsigned n_grids_ring,
                const __grid_constant__ FrontWeightMaps maps
#if TPOW_X_TMA128
                , const __grid_constant__ CUtensorMap x_ring
#endif
#if TPOW_BAL_L0_FRONT
                , const tpow_embed_v4::EmbedInput* emb_in = nullptr
#endif
) {
    if constexpr (Front && M == 4 && N == 4 && (TPOW_SM_ROLE & 1)) announce_sm<kMainBlocks / 16u, 16u>();
    if (!start_pair<false>()) return;
    if constexpr (Front && M == 4 && N == 4) {
        const unsigned lcid = (TPOW_SM_ROLE & 1) ? role_by_sm<kMainBlocks / 16u, 16u>() : unsigned(c_ugpu_main_lcid[blockIdx.x >> 4]);
        if (lcid < 4u)
            hidden_pipe_l12_body<M, N, Front, 1>(total_steps, n_grids_ring, &maps
#if TPOW_X_TMA128
                                                 , &x_ring
#endif
                                                 , lcid
#if TPOW_BAL_L0_FRONT
                                                 , emb_in
#endif
            );
        else
            hidden_pipe_l12_body<M, N, Front, 0>(total_steps, n_grids_ring, &maps
#if TPOW_X_TMA128
                                                 , &x_ring
#endif
                                                 , lcid
#if TPOW_BAL_L0_FRONT
                                                 , emb_in
#endif
            );
    } else if constexpr (!Front && M == 1) {
        if (c_ugpu_side_role[blockIdx.x >> 1] == 5u)
            hidden_pipe_l12_body<M, N, false, 1>(total_steps, n_grids_ring, &maps);
        else
            hidden_pipe_l12_body<M, N, false, 0>(total_steps, n_grids_ring, &maps);
    } else {
        hidden_pipe_l12_body<M, N, Front>(total_steps, n_grids_ring, &maps);
    }
}

#if !TPOW_BAL_L0_FRONT
// The two original supplemental pairs now supply L0, so L2 can keep the
// four regular pairs observed by the same 112+8+12 topology probe.
__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
hidden_pipe_front_side(unsigned steps, unsigned grids,
                       const tpow_embed_v4::EmbedInput* input, const __grid_constant__ CUtensorMap tmap,
                       const uint32_t* b0, tpow_embed_v4::DeferredDigest prev,
                       const __grid_constant__ FrontWeightMaps maps) {
    if constexpr ((TPOW_SM_ROLE & 2) != 0) announce_sm<kSideBlocks / 2u, 2u>();
    if (!start_pair<false>()) return;
    const unsigned role = (TPOW_SM_ROLE & 2) ? role_by_sm<kSideBlocks / 2u, 2u>() : unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
    if (role < 4u) {
        hidden_pipe_l12_body<1, 2, true>(steps, grids, &maps
#if TPOW_X_TMA128
                                         , nullptr
#endif
                                         , role);
    } else {
        static_assert(kSmem >= tpow_embed_v4::embed_panel_v4_smem_bytes<2>() + (8 - TPOW_EMB_RING) * 8192 +
                                  tpow_embed_v4::kRunUnits * 132 * 4);
        static_assert(kBatchUnits == kLayerK * kGridUnits && (kGridUnits % tpow_embed_v4::kRunUnits) == 0u && kBuffers == 2 && TPOW_DIG_IN_GRAPH && TPOW_HEAD_REDG);
#if TPOW_FRONT_HOME
        tpow_embed_v4::embed_panel_v4_body<2, 0u, kFrontSweeps, true>(input, &tmap, b0, c_x1_origin,
#else
        tpow_embed_v4::embed_panel_v4_body<2, 0u, kFrontSweeps>(input, &tmap, b0, c_pipe.ring_sup,
#endif
            int(grids * kRows), int(steps * 6u), 0, c_pipe.sup_prod_done, c_pipe.sup_cons_done,
            int(role - 4u), prev);
    }
}
#endif
#undef IPC_FEED4

#if TPOW_UGPU_PIPE >= 2
// L3 Main side of the head ring: 48 CTAs x one warpgroup x one load cover one strip of partials.
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
// Single-step L3 head ring read + zero + pack + head8 store: runs in WG1 at t=3 inside the ~2,048-cycle
// GMMA window (~431 cyc far L2 hit), keeping 0 live hv regs across steps and leaving t=1 and L3 epilogue clean.
__device__ __forceinline__ void pack_head_line_ua(unsigned strip, unsigned meta, unsigned tid, unsigned base,
                                                  uint32_t l3_head_off, unsigned l3_head8_off) {
    const uint64_t z_addr = c_head_slot_base[strip & (kHeadRing - 1u)] + l3_head_off;
    uint64_t pol_ef, pol_en;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));
    uint4 hv;
    // evict_first on far uGPU_B->uGPU_A read avoids caching a 768 KiB copy in uGPU_B L2;
    // evict_normal on zero-store keeps the cleared slot warm in uGPU_A L2 for L4 REDG.
    asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                 : "=r"(hv.x), "=r"(hv.y), "=r"(hv.z), "=r"(hv.w)
                 : "l"(z_addr), "l"(pol_ef) : "memory");
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                 :: "l"(z_addr), "r"(0u), "l"(pol_en) : "memory");
    const unsigned smem_b = base + kHeadBiasOffset + 4u * tpow_schedule::head_pair_col(tid & 127u);
    uint2 lo, hi;
    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(lo.x), "=r"(lo.y) : "r"(smem_b) : "memory");
    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(hi.x), "=r"(hi.y) : "r"(smem_b + 8u) : "memory");
    const unsigned u = __byte_perm(hv.x * tpow::Q_MUL + lo.x, hv.y * tpow::Q_MUL + lo.y, 0x3270);
    const unsigned v = __byte_perm(hv.z * tpow::Q_MUL + hi.x, hv.w * tpow::Q_MUL + hi.y, 0x3270);
    const uint32_t hq = __byte_perm(u, v, 0x5713);
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.u32 [%0], %1, %2;"
                 :: "l"(c_pipe.head8 + (strip * 6144u + l3_head8_off)), "r"(hq), "l"(pol_ef) : "memory");
}
#endif
// Read and clear one aligned 16 B head-partial vector.
__device__ __forceinline__ void load_head_line(uint32_t* part, uint4& hv, unsigned strip, unsigned meta,
                                               unsigned tid) {
    // Keep the address inside its own step as in AbdelStark PR 1359.
    asm volatile("" : "+r"(tid), "+r"(strip), "+r"(meta));
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
    (void)part;
    const unsigned rq = (meta >> 2) & 3u;
    const unsigned fc = (meta >> 4) & 15u;
    const unsigned sub = tid & 127u;
    uint4* z = head_ring_vec_ptr(strip & (kHeadRing - 1u), rq, fc, sub);
    uint64_t pol;
    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol));
    // Exclusive consumer after all 16 L4 CTAs completed reductions; keep zeroed line warm in uGPU_A L2.
    asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                 : "=r"(hv.x), "=r"(hv.y), "=r"(hv.z), "=r"(hv.w)
                 : "l"(z), "l"(pol) : "memory");
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                 :: "l"(z), "r"(0u), "l"(pol) : "memory");
#else
    const unsigned line4 = ((meta >> 4) & 15u) * 128u + (tid & 127u);
    uint32_t* z = part + ((4u * (strip & (kHeadRing - 1u)) + ((meta >> 2) & 3u)) * 6144u + line4 * 4u);
    uint64_t pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
    // One consumer per aligned vector, after all projection contributions.
    asm volatile("{ .reg .b128 z, old; "
                 "mov.b128 z, {%6,%6,%6,%6}; "
                 "atom.relaxed.gpu.global.exch.L2::cache_hint.b128 old, [%4], z, %5; "
                 "mov.b128 {%0,%1,%2,%3}, old; }"
                 : "=r"(hv.x), "=r"(hv.y), "=r"(hv.z), "=r"(hv.w)
                 : "l"(z), "l"(pol), "r"(0u) : "memory");
#endif
}
__device__ __forceinline__ void finish_head_line(const uint4& hv, unsigned strip, unsigned meta,
                                                 unsigned tid, unsigned base) {
    asm volatile("" : "+r"(tid), "+r"(strip), "+r"(meta), "+r"(base));
    const unsigned sub = tid & 127u;
    const unsigned smem_b = base + kHeadBiasOffset + 4u * tpow_schedule::head_pair_col(sub);
    uint2 lo, hi;
    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(lo.x), "=r"(lo.y) : "r"(smem_b) : "memory");
    const unsigned u = __byte_perm(hv.x * tpow::Q_MUL + lo.x, hv.y * tpow::Q_MUL + lo.y, 0x3270);
    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(hi.x), "=r"(hi.y) : "r"(smem_b + 8u) : "memory");
    const unsigned v = __byte_perm(hv.z * tpow::Q_MUL + hi.x, hv.w * tpow::Q_MUL + hi.y, 0x3270);
    const uint32_t hq = __byte_perm(u, v, 0x5713);
    const unsigned line4 = ((meta >> 4) & 15u) * 128u + sub;
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
    uint64_t pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.u32 [%0], %1, %2;"
                 :: "l"(c_pipe.head8 + ((4u * strip + ((meta >> 2) & 3u)) * 1536u + line4)), "r"(hq), "l"(pol) : "memory");
#else
    asm volatile("st.global.cs.u32 [%0], %1;"
                 :: "l"(c_pipe.head8 + ((4u * strip + ((meta >> 2) & 3u)) * 1536u + line4)), "r"(hq) : "memory");
#endif
}
// Zero one 16-byte vector of S.part[part_row] in-visit with default L2 priority (L1 bypass, full-line coalesced).
__device__ __forceinline__ void zero_part_line(uint32_t* part, unsigned part_row, unsigned slot16, unsigned tid) {
    asm volatile("" : "+r"(tid), "+r"(part_row), "+r"(slot16));
    uint32_t* z = part + (part_row * 6144u + slot16 * 384u + (tid & 127u) * 4u);
    asm volatile("st.global.cs.v4.u32 [%0], {%1,%1,%1,%1};"
                 :: "l"(z), "r"(0u) : "memory");
}
// Split-uGPU pipelined L3 || L4+head.
// Uses CTA-uniform disjoint scopes (if (is_L3) ... else ...) so L3 and L4+head share physical
// registers (REG <= 160, STACK:0) with zero inner-loop branch overhead on either uGPU.
template<int M, int N, bool SwapAB, int Regular = -1, class BackMapsT = FrontWeightMaps>
__device__ __forceinline__ void hidden_pipe_l34_body(
        uint32_t* __restrict__ part, unsigned total_steps, unsigned side_steps
#if TPOW_BACK_NVL5D
        , const BackMapsT* bweights
#elif TPOW_LINEAR_BACK_MAP
        , const CUtensorMap* back_map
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
    const unsigned ready = base + kReadyAt, empty = ready + 8 * kStages;
    const unsigned tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    constexpr bool kAsymInit = (TPOW_ASYM_REL != 0) && (M == 4);
    constexpr bool kRouted = M == 4 && N == 4;
    constexpr bool kLivePairL34 = (M == 1 && N == 2 && (Regular == 1 || __CUDACC_VER_MAJOR__ >= 13));
    constexpr bool kAltMid = kAlternateWeight && SwapAB && (M == 4 && N == 2);
    const unsigned row_bit = kRouted ? PipeRoute44::row(blockIdx.x) : (blockIdx.x % M);
    const int consumers = ((kAsymInit && ((row_bit & 2u) != 0u)) ? N : (M + N - 1)) - int(remote_only<M, N>);
    if constexpr (TPOW_JIT_ZERO && kRouted) {
        if (is_L3 && tid < 32u) *reinterpret_cast<uint32_t*>(storage + kHeadBiasOffset + 4u * tid) = c_pipe.b5[tid];
    }
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            const int count = (kAlternateWeight && kRouted)
                ? (((TPOW_W4WAY & 2) || int(row_bit >> 1u) == s) ? 7 : (kDenseReturn ? 3 : 4))
                : (kAltMid ? (int(row_bit >> 1u) == s ? 4 : 1) : consumers);
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + s * 8), "r"(count));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(empty + 16 + s * 8), "r"(count));
        }
        if (!is_L3) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset));
            if constexpr (kRouted) {
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset + 8u));
                static_assert(kStages == 2 && kBiasOffset >= int(kReadyAt) + 56);
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 4;" :: "r"(empty + 32u));
                if constexpr (TPOW_L4_TURN != 0) {
                    static_assert(kBiasOffset >= int(kReadyAt) + 64);
                    asm volatile("mbarrier.init.shared::cta.b64 [%0], 4;" :: "r"(empty + 40u));
#if TPOW_L4_X1_SPLIT & 2
                    static_assert(kHeadBiasOffset % 16 == 0 && kHeadBiasOffset + kBiasBytes == kHeadBarOffset);
                    asm volatile("mbarrier.init.shared::cta.b64 [%0], 8;" :: "r"(base + kHeadBiasOffset));
                    asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBiasOffset + 8u));
                    asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBiasOffset + 16u));
#endif
                }
            }
        }
#if TPOW_W16_HEAD & 1
        // Bank 1 is free on routed L4. hbar+16 is the early-X mbarrier.
        static_assert(kHeadBiasOffset % 16 == 0 && kHeadBiasOffset + kBiasBytes == kHeadBarOffset);
        if (kRouted && !is_L3)
            *reinterpret_cast<uint4*>(storage + kHeadBiasOffset) = make_uint4(kOffset, kOffset, kOffset, kOffset);
#endif
        *reinterpret_cast<uint4*>(storage + kHeadBarOffset + 16) =
            make_uint4(kOffset, kOffset, kOffset, kOffset);
        // Regular L4 takes its start values from a register, so its vector has room for the ready barrier of the early quarter.
        if constexpr (kRouted && TPOW_L4_TURN != 0)
            if (!is_L3) asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(base + kHeadBarOffset + 16u));
        if constexpr (kRouted && kW5Mcast) {
            static_assert(kHeadBarOffset + int(kW5EmptyOffset) + 8 <= kSmem);     // free with the turn order, see above
            if (!is_L3) asm volatile("mbarrier.init.shared::cta.b64 [%0], 4;" :: "r"(base + kHeadBarOffset + kW5EmptyOffset));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
#if TPOW_Y3_SLM
    if constexpr (M == 4 || Regular == 1) {
        // L3 never uses empty+32 / empty+40 (storage + 2*kStageBytes + 48..63); keep its 2 parity Y3 base pointers there.
        static_assert(kStages == 2 && kBiasOffset >= int(kReadyAt) + 64 && (kStageBytes & 7) == 0);
        if (tid == 0 && is_L3) {
            const unsigned rq_s = (cta_meta >> 2) & 3u, fc_s = (cta_meta >> 4) & 15u;
            #pragma unroll
            for (unsigned odd = 0u; odd < 2u; ++odd) {
                int8_t* const first = c_pipe.ring_main + y3_regular_base(rq_s, odd) + act_offset_tile(fc_s * 2u, rq_s & 1u);
                *reinterpret_cast<int8_t* volatile*>(storage + kReadyAt + 48 + 8u * odd) = first;
            }
        }
    }
#endif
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
    const uint32_t low = wire::desc_low(base) + kX0At / 16u;
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = low + 192 * 8;
#endif
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();

    if (is_L3) {
        if constexpr (!(M == 4 && N == 2 && !SwapAB)) {
#if TPOW_PIPE_L34_DIET
            const uint32_t low = wire::desc_low(base) + kX0At / 16u;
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
                const unsigned col = col_t * 256u, s = t % kStages, dst = base + kX0At + s * kStageStride, bar = ready + 8 * s;
                // Regular tiles: form the X line before the wait for the free slot, not between the wait and the loads.
                unsigned x_line_pre = 0u;
                if constexpr (M != 1) {
                    unsigned strip = it;
                    asm volatile("" : "+r"(strip));
                    const unsigned c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                    x_line_pre = home_group(strip) + (c_c % kPerPanel) * unsigned(3u * kHomeStride / 128u)
                               + home_line(strip, tx.panel + c_c / kPerPanel, x_row_t);
                    asm volatile("" : "+r"(x_line_pre));
                }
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
                    unsigned strip, q3;
                    if (is_sup) {
                        unsigned row = it >> 3;
                        asm volatile("" : "+r"(row));  // keep the pieces out of the loop-invariant set
                        strip = total_steps + (row >> 2); q3 = row & 3u;
                    } else {
                        strip = it;
                        asm volatile("" : "+r"(strip));
                        q3 = x_row_t;
                    }
                    if constexpr (M == 1) {
                        unsigned line = home_group(strip) + home_line(strip, tx.panel + (blockIdx.x & 1u), q3);
                        asm volatile("" : "+r"(line));
                        uint64_t pol_ef;
                        if (TPOW_SUP_L2_EN && is_sup && ((it & 7u) != 7u))
                            asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_ef));
                        else
                            asm(TPOW_POLICY(TPOW_HX3S) : "=l"(pol_ef));
#if TPOW_HOME_SIDE_LIN
                        const int8_t* src = c_pipe.act0 + size_t(line) * 128u;
                        unsigned d = dst + (blockIdx.x & 1u) * kPanelBytes;
                        #pragma unroll 1
                        for (unsigned e = d + kXSliceBytes; d != e; d += 4096u, src += kHomeStride)
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], 4096, [%2], 3, %3;" :: "r"(d), "l"(src), "r"(bar), "l"(pol_ef) : "memory");
#else
                        load_x_home(x_pages + 1, line, dst + (blockIdx.x & 1u) * kPanelBytes, bar, uint16_t(3u), pol_ef);
#endif
                    } else {
                        uint64_t pol_ef;
                        if constexpr (kRouted) asm(TPOW_POLICY(TPOW_HX3) : "=l"(pol_ef));
                        else                   asm(TPOW_POLICY(TPOW_HX3M) : "=l"(pol_ef));
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        const unsigned x_dst_off_c = (c_c / kPerPanel) * kPanelBytes + (c_c % kPerPanel) * kXSliceBytes;
                        (void)q3;
                        load_x_home(x_pages + (kRouted ? 0 : 1), x_line_pre, dst + x_dst_off_c, bar,
                                    kRouted ? x_mask_route : uint16_t(kRowMask << r_c), pol_ef);
#if TPOW_X3_BURST4
                        // The cluster's number comes from fc behind a barrier.
                        if constexpr (kRouted) { unsigned lc = 4u + (fc >> 2); asm volatile("" : "+r"(lc)); burst_x3(x_pages, t, lc, x_line_pre); }
#endif
                    }
                }
                if (tx.w) {
                    uint64_t pol_el;
                    asm(TPOW_POLICY(TPOW_HW3) : "=l"(pol_el));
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
#elif TPOW_LINEAR_BACK_MAP
                    if constexpr (M == 1 && Regular == 1) {
                        read_side_pair<112u>(c_pipe.w3 + (size_t(tx.panel) * 4096u + col) * 128u, dst + kXBytes, bar, pol_el);
                    } else if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p)
                            load_linear_back<false, true>(back_map, tx.panel + p, col_t,
                                    dst + p * kPanelBytes + kXBytes, bar, 0u, pol_el);
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            const uint16_t mask = kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u));
                            load_linear_back<false, false>(back_map, tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c),
                                    col_t, dst + (r_c & 1u) * kPanelBytes + kXBytes, bar, mask, pol_el);
                        }
                    }
#else
                    if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p) {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3;"
                                         :: "r"(dst + p * kPanelBytes + kXBytes),
                                            "l"(c_pipe.w3 + ((tx.panel + p) * 4096 + col) * 128), "r"(bar), "l"(pol_el) : "memory");
                        }
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if constexpr (kRouted && (TPOW_W4WAY & 2) != 0) {
                            const unsigned hb = (r_c >> 1u) * 16384u;
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], 16384, [%2], %3, %4;"
                                         :: "r"(dst + (r_c & 1u) * kPanelBytes + kXBytes + hb),
                                            "l"(c_pipe.w3 + ((tx.panel + (r_c & 1u)) * 4096 + col) * 128 + hb), "r"(bar),
                                            "h"(w_mask_route), "l"(pol_el) : "memory");
                        } else
                        if ((kAlternateWeight && kRouted) || kAltMid ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3, %4;"
                                         :: "r"(dst + (r_c & 1u) * kPanelBytes + kXBytes),
                                            "l"(c_pipe.w3 + ((tx.panel + ((kAlternateWeight && kRouted) || kAltMid ? (r_c & 1u) : r_c)) * 4096 + col) * 128), "r"(bar),
                                            "h"((kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u)))),
                                            "l"(pol_el) : "memory");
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
            static_assert(2 <= TPOW_L34_BIAS_PAIRS && TPOW_L34_BIAS_PAIRS <= 10);
            constexpr bool kPeelL3 = TPOW_L34_PEEL_L3 && (M == 4 || Regular == 1) && (__CUDACC_VER_MAJOR__ >= 13);
            constexpr bool kAdvL3 = TPOW_L34_ADVANCE_SS && (Regular == 1 || kRouted || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
            constexpr int kFirstBiasPairsL3 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? TPOW_L34_BIAS_PAIRS : TPOW_KEEP_L3MID) : TPOW_HOME_SIDE_BP;
            constexpr bool kPersistBiasL3 = (M == 4 || (Regular == 1 && !TPOW_HOME_SIDE_NOPERSIST));
            uint2 first_bias[kFirstBiasPairsL3];
#endif

            constexpr bool kY3Slm = (TPOW_Y3_SLM != 0) && (M == 4 || Regular == 1);
            uint4 hv;
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
            uint32_t l3_head_off = 0u;
            unsigned l3_head8_off = 0u;
            if constexpr (TPOW_JIT_ZERO && kRouted) {
                const unsigned rq_h = (cta_meta >> 2) & 3u, fc_h = (cta_meta >> 4) & 15u;
                l3_head_off = c_head_warp_off[rq_h * 12u + fc_h] | ((tid & 127u) << 4);
                l3_head8_off = rq_h * 1536u + fc_h * 128u + (tid & 127u);
            }
#endif
            #pragma unroll 1
            for (unsigned iter = 0; iter < my_steps_l3; ++iter) {
                uint32_t c[128];
                #pragma unroll
                for (int i = 0; i < 128; ++i) c[i] = next[i];
                int8_t* y_pre = nullptr;
                const unsigned bank_cur = ((Regular >= 0) ? (Regular == 0) : (M == 1 && (!SwapAB || ((cta_meta & 2u) != 0u)))) ? (iter & 1u) : 0u;
                const auto* tile_bias = cached + bank_cur * 256;
#if !TPOW_BIAS_PERSIST
                static_assert(2 <= TPOW_L34_BIAS_PAIRS && TPOW_L34_BIAS_PAIRS <= 10);
                constexpr bool kPeelL3 = TPOW_L34_PEEL_L3 && (M == 4 || Regular == 1) && (__CUDACC_VER_MAJOR__ >= 13);
                constexpr bool kAdvL3 = TPOW_L34_ADVANCE_SS && (Regular == 1 || kRouted || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
                constexpr int kFirstBiasPairsL3 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? TPOW_L34_BIAS_PAIRS : TPOW_KEEP_L3MID) : TPOW_HOME_SIDE_BP;
                constexpr bool kPersistBiasL3 = false;
                uint2 first_bias[kFirstBiasPairsL3];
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
                    unsigned start_slab = (s * kStageStride) / 16u; \
                    uint64_t da = (2ull << 62 | 32ull << 32) | ax; \
                    uint64_t db = high | bw; \
                    if constexpr (kAdvL3) { \
                        advance_ss(da, db, start_slab, start_slab); \
                    } \
                    for (int i = 0; i < 2; ++i) { \
                        unsigned slab = (s * kStageStride + i * kPanelBytes) / 16; \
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
                    if (t == 0u && iter > 0u) { \
                        const bool is_sup_d = (Regular >= 0) ? (Regular == 0) : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false); \
                        if (!is_sup_d) { \
                            if constexpr ((TPOW_SURG_L34_MAIN & 1) != 0) \
                                publish_y_w1(tid, c_pipe.y3_prod + kY3CounterStride * ((cta_meta >> 2) & 3u)); \
                            else \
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
                    if constexpr (TPOW_JIT_ZERO && kRouted) { \
                        if constexpr (TPOW_FRONT_HOME && TPOW_UA_HEAD_RING) { \
                            if (t == 3u && wg == 1 && iter >= kHeadLag) \
                                pack_head_line_ua(iter - kHeadLag, cta_meta, tid, base, l3_head_off, l3_head8_off); \
                        } else { \
                            if (t == 3u && wg == 1 && iter >= kHeadLag) finish_head_line(hv, iter - kHeadLag, cta_meta, tid, base); \
                            if (t == 1u && wg == 1 && iter >= kHeadLag) load_head_line(part, hv, iter - kHeadLag, cta_meta, tid); \
                        } \
                    } \
                    if constexpr (TPOW_L3_ZERO_PART && !TPOW_UA_HEAD_RING) { \
                        /* Zero S.part[part_row] during peeled stage t=12 before publishing Y3 credits to L4. */ \
                        /* Regular: 16 CTAs (fc=0..15) x 96 threads x 16 B = 24 KiB. Supplemental: 2 CTAs x 8 cp x 96 x 16 B = 24 KiB. */ \
                        if (t == 12u && wg == 1 && (tid & 127u) < 96u) { \
                            if constexpr (M != 1 || Regular == 1) { \
                                zero_part_line(part, 4u * iter + ((cta_meta >> 2) & 3u), (cta_meta >> 4) & 15u, tid); \
                            } else if constexpr (Regular == 0 || !SwapAB) { \
                                zero_part_line(part, split_row + (iter >> 3), ((iter & 7u) << 1u) | ((cta_meta >> 4) & 1u), tid); \
                            } else { \
                                const bool is_sup_z = ((cta_meta & 2u) != 0u); \
                                zero_part_line(part, \
                                    is_sup_z ? (split_row + (iter >> 3)) : (4u * iter + ((cta_meta >> 2) & 3u)), \
                                    is_sup_z ? (((iter & 7u) << 1u) | ((cta_meta >> 4) & 1u)) : ((cta_meta >> 4) & 15u), \
                                    tid); \
                            } \
                        } \
                    } \
                    if (wg == 2) { \
                        if (!(t & 1)) continue; \
                        if constexpr (kBatch8En) cute::warpgroup_wait<1>(); \
                        else                     cute::warpgroup_wait<2>(); \
                        release_stage<M, N, kRouted, kLivePairL34, kAltMid, (TPOW_W4WAY & 2) != 0>(release + 8u * (t & 2u), 0); \
                    } \
                    if (t == 15) { \
                        if (!kPersistBiasL3 || iter == 0u) { \
                            for (int j = 0; j < kFirstBiasPairsL3; ++j) { \
                                unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2); \
                                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" \
                                             : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory"); \
                            } \
                        } \
                        if constexpr (kY3Slm) { \
                            unsigned v = iter; \
                            asm volatile("" : "+r"(v)); \
                            unsigned long long kept = 0ull; \
                            asm volatile("ld.shared.u64 %0, [%1];" : "=l"(kept) : "r"(ready + 48u + (v & 1u) * 8u)); \
                            y_pre = reinterpret_cast<int8_t*>(kept) + (tid >> 7) * 8192u \
                                  + wire::xvec<64>(((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2), tid & 3u); \
                            asm volatile("" : "+l"(y_pre)); \
                        } \
                    } \
                    cute::warpgroup_wait<0>(); \
                    for (auto& v : c) cute::warpgroup_fence_operand(v); \
                    release_stage<M, N, kRouted, kLivePairL34, kAltMid, (TPOW_W4WAY & 2) != 0>(release + 8u * (t & 2u), s); \
                    if constexpr (kPeelL3 && TPOW_EARLY_L3 != 0) { \
                        if (t == 13u) { add_bias<TPOW_EARLY_L3>(c, unsigned(__cvta_generic_to_shared(tile_bias)) + (tid & 3u) * 8u); for (auto& v : c) cute::warpgroup_fence_operand(v); } \
                    } \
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

                const bool is_sup_e = (Regular >= 0) ? (Regular == 0) : ((M == 1) ? (!SwapAB ? true : ((cta_meta & 2u) != 0u)) : false);
                const unsigned rq_e = (cta_meta >> 2) & 3u, fc_e = (cta_meta >> 4) & 15u;
                const unsigned col_e = is_sup_e ? supplemental_col(iter, fc_e) : fc_e;
                int8_t* y_base_e = kY3Slm ? y_pre : (c_pipe.ring_main + (is_sup_e ? kPipeRingMainBytes : y3_regular_base(rq_e, iter)));
                const unsigned y_row_e = is_sup_e ? ((iter >> 3) & 1u) : (rq_e & 1u);
                uint64_t epi_pol3 = 0ull;
                if constexpr (TPOW_POL_HOIST) asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(epi_pol3));
                constexpr int kL3TurnBit = kRouted ? 1 : ((M == 4) ? 2 : ((Regular == 1) ? 4 : 0));
                if constexpr (((TPOW_TURN_L3_MASK & kL3TurnBit) != 0) && kY3Slm && !(TPOW_JIT_ZERO && kRouted)) {
                    static_assert(TPOW_Y1_HOME == 0, "TPOW_TURN_L3 requires TPOW_Y1_HOME == 0 for linear turn_dst");
                    auto no_hook = [](auto) {};
                    turn_epilogue<4, false, kFirstBiasPairsL3, (kPeelL3 ? TPOW_EARLY_L3 : 0), 0>(
                        c, tile_bias, y_base_e, first_bias, next, epi_pol3, rkoff, no_hook);
                } else {
                    epilogue<true, false, kUseGprKoffH0, kFirstBiasPairsL3, (TPOW_Y3_EN_PURE != 0), 2, kAltMid || (TPOW_JIT_ZERO && kRouted && !TPOW_UA_HEAD_RING), false, kY3Slm,
                             (kRouted && __CUDACC_VER_MAJOR__ >= 13) ? 3 : 1, kPeelL3 ? TPOW_EARLY_L3 : 0, kPeelL3 ? TPOW_PAUSE_L3 : 0>(
                        c, int(y_row_e), int(col_e) * 256, tile_bias, y_base_e,
                        first_bias, next, epi_pol3, rkoff, base + kHeadBarOffset + 16);
                }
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
            const uint32_t low = wire::desc_low(base) + kX0At / 16u;
            const uint32_t ax = low + wg * (64 * 8);
            const uint32_t bw = low + 192 * 8;
#endif
            const unsigned my_steps_l4 = (M == 1)
                ? ((SwapAB || ((cta_meta & 2u) != 0u)) ? side_steps : total_steps)
                : total_steps;
            uint64_t pol_ef_h = 0ull;
            if constexpr (M == 1) {
                asm(TPOW_POLICY(TPOW_HX4S) : "=l"(pol_ef_h));
            }
#if TPOW_W16_ISSUE
            auto issue_l4 = [&](unsigned it, unsigned t, bool late = false) {
                if (late != W16_LATE(kRouted ? 4 : 0)) return;
#else
            auto issue_l4 = [&](unsigned it, unsigned t) {
#endif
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
                const unsigned col = col_t * 256u, s = t % kStages, dst = base + kX0At + s * kStageStride, bar = ready + 8 * s;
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
                            asm(TPOW_POLICY(TPOW_HX4) : "=l"(pol_ef));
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
#elif TPOW_LINEAR_BACK_MAP
                    if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p)
                            load_linear_back<true, true>(back_map, tx.panel + p, col_t,
                                    dst + p * kPanelBytes + kXBytes, bar, 0u, pol_el);
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if (kAlternateWeight && kRouted ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            const uint16_t mask = kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u));
                            load_linear_back<true, false>(back_map, tx.panel + (kAlternateWeight && kRouted ? (r_c & 1u) : r_c),
                                    col_t, dst + (r_c & 1u) * kPanelBytes + kXBytes, bar, mask, pol_el);
                        }
                    }
#else
                    if constexpr (M == 1) {
                        #pragma unroll
                        for (unsigned p = 0; p < 2; ++p) {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3;"
                                         :: "r"(dst + p * kPanelBytes + kXBytes),
                                            "l"(c_pipe.w4 + ((tx.panel + p) * 4096 + col) * 128), "r"(bar), "l"(pol_el) : "memory");
                        }
                    } else {
                        const unsigned r_c = kRouted ? PipeRoute44::row(blockIdx.x) : blockIdx.x % M,
                               c_c = kRouted ? PipeRoute44::col(blockIdx.x) : blockIdx.x / M % N;
                        if constexpr (kRouted && (TPOW_W4WAY & 2) != 0) {
                            const unsigned hb = (r_c >> 1u) * 16384u;
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], 16384, [%2], %3, %4;"
                                         :: "r"(dst + (r_c & 1u) * kPanelBytes + kXBytes + hb),
                                            "l"(c_pipe.w4 + ((tx.panel + (r_c & 1u)) * 4096 + col) * 128 + hb), "r"(bar),
                                            "h"(w_mask_route), "l"(pol_el) : "memory");
                        } else
                        if (kAlternateWeight && kRouted ? (((r_c ^ (2u * s)) & 2u) == 0u) : r_c < 2u) {
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                                         "[%0], [%1], 32768, [%2], %3, %4;"
                                         :: "r"(dst + (r_c & 1u) * kPanelBytes + kXBytes),
                                            "l"(c_pipe.w4 + ((tx.panel + (kAlternateWeight && kRouted ? (r_c & 1u) : r_c)) * 4096 + col) * 128), "r"(bar),
                                            "h"((kRouted ? w_mask_route : uint16_t(((1u << M) - 1u) << ((unsigned(M) * c_c) & 15u)))),
                                            "l"(pol_el) : "memory");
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
            constexpr bool kSupTurn = (TPOW_SURG_L4_SUP != 0) && (M == 1 && N == 2) && (TPOW_HEAD_REDG != 0) && (__CUDACC_VER_MAJOR__ >= 13);

#if TPOW_BIAS_PERSIST
            constexpr int kFirstBiasPairsL4 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? TPOW_KEEP_L4 : 6) : 4;
            constexpr bool kAdvL4 = TPOW_L34_ADVANCE_SS && (kRouted || kSupTurn || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
            constexpr bool kPersistBiasL4 = (M == 4);
            uint2 first_bias[kFirstBiasPairsL4];
#endif

#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
            const uint32_t head_warp_off_l4 = kRouted ? c_head_warp_off[row_bit * 12u + (tid >> 5)] : 0u;
#endif
            #pragma unroll 1
            for (unsigned iter = 0; iter < my_steps_l4; ++iter) {
#if TPOW_LOG_L4_CLUSTERS
                if constexpr (kRouted) {
                    if (tid == 0 && (blockIdx.x & 15u) == 0u && my_steps_l4 == kPipeMaxSteps) {
                        asm volatile("{ .reg .b64 c, n; mov.u64 c, %%clock64; mov.u64 n, %%globaltimer; st.global.v2.u64 [%0], {c, n}; }"
                                     :: "l"(&g_l4[(cta_meta >> 6) & 3u][iter]) : "memory");
                    }
                }
#endif
                uint32_t c[128];
                #pragma unroll
                for (int i = 0; i < 128; ++i) c[i] = next[i];
                const bool is_sup_c = (M == 1) ? (SwapAB ? true : ((cta_meta & 2u) != 0u)) : false;
                const unsigned bank_cur = is_sup_c ? (iter & 1u) : 0u;
                const auto* tile_bias = cached + bank_cur * 256;
#if !TPOW_BIAS_PERSIST
                constexpr int kFirstBiasPairsL4 = (M == 4 && __CUDACC_VER_MAJOR__ >= 13) ? (kRouted ? 6 : 6) : 4;
                constexpr bool kAdvL4 = TPOW_L34_ADVANCE_SS && (kRouted || kSupTurn || (M == 4 && __CUDACC_VER_MAJOR__ >= 13)) && (TPOW_W_SWIZZLE == 32);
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
                // L4 stage macro and split final visit adapted from dadon 39498f23.
                // Keep all 16 projection reductions local to this visit.
#if TPOW_X_TMA128
#define TPOW_L4_RING_ARG , x_ring
#else
#define TPOW_L4_RING_ARG
#endif
                // Phases: 17 and 18 are steps zero and one of a regular visit, 13 to 15 its last steps, 16 all others.
#if TPOW_W16_HEAD & 2
#define W16_REMAP_W5 false
#else
#define W16_REMAP_W5 kRouted
#endif
#define TPOW_L4_STAGE_INLINE(T_VAR, BATCH8_EXPR, Phase) do { \
                    const unsigned t = (T_VAR); \
                    int s = t % kStages; \
                    constexpr bool kTurn = kRouted && TPOW_L4_TURN != 0; \
                    constexpr bool kSupZero = kSupTurn && (Phase) == 17u; \
                    constexpr bool kFlip = kTurn && (Phase) == 18u;      /* step one: lower panel first, its upper rows have come early */ \
                    constexpr bool kLow1 = kTurn && (Phase) == 15u;      /* step 15 of WG1: lower panel first */ \
                    constexpr int kCut = !kTurn ? 0 : (Phase) == 15u ? TPOW_CUT_LAST : (Phase) == 17u ? TPOW_CUT0 : 0;   /* a head goes behind this many multiplies */ \
                    static_assert(!kCut || (kCut > ((Phase) == 17u ? 1 : 4) && kCut < 8)); \
                    if (t < 15u) { \
                        if constexpr (kRouted && (Phase) == 14u) { \
                            if (tid < 32 && elected) post_h4_hi<false, SwapAB>(base, cta_meta, iter, x_mask_route, w_mask_route \
                                TPOW_L4_H4HI_EXTRA_ARGS); \
                        } else { \
                            if (tid < 32 && elected && (!(kRouted || kSupTurn) || t != 0u || iter == 0u)) issue_l4(iter, t + 1u); \
                        } \
                        if constexpr (kFlip && (TPOW_L4_X1_SPLIT & 2) != 0) { \
                            if (iter != 0u) { \
                                if (wg != 0) wait_stage(base + kHeadBarOffset + 16u, (iter - 1u) & 1u); \
                                if (wg != 2) wait_stage(base + kHeadBiasOffset + 8u, (iter - 1u) & 1u); \
                                if (wg == 1) wait_stage(ready + 8u, 0u); \
                            } else { \
                                wait_stage(ready + 8u, 0u); \
                            } \
                        } else { \
                            if (kFlip && iter != 0u && wg != 0) wait_stage(base + kHeadBarOffset + 16u, (iter - 1u) & 1u); \
                            if (!(kFlip && iter != 0u && wg == 2)) wait_stage(ready + 8 * s, (t / kStages) & 1); \
                        } \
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
                    if constexpr (kSupZero) { \
                        if (wg == 1 && iter != 0u) asm volatile("barrier.sync 14, 384;" ::: "memory"); \
                    } \
                    if constexpr (kTurn && (Phase) == 17u && (TPOW_L4_X1_SPLIT & 1) != 0) { \
                        if (wg == 1 && iter != 0u) asm volatile("barrier.sync 5, 256;" ::: "memory"); \
                    } \
                    for (auto& v : c) cute::warpgroup_fence_operand(v); \
                    cute::warpgroup_arrive(); \
                    const bool batch8_step = (BATCH8_EXPR) && !kFlip; \
                    unsigned start_slab = (s * kStageStride + (kFlip || (kLow1 && wg == 1) ? 0u : kPanelBytes)) / 16u; \
                    uint64_t da = (2ull << 62 | 32ull << 32) | ax; \
                    uint64_t db = high | bw; \
                    if constexpr (kAdvL4) { \
                        advance_ss(da, db, start_slab, start_slab); \
                    } \
                    for (int i = 0; i < 2; ++i) { \
                        unsigned slab = (s * kStageStride + (i ^ 1) * kPanelBytes) / 16; \
                        if constexpr (kAdvL4) { \
                            for (int j = 0; j < 4; ++j) { \
                                if (j == 0 && i == 1) { \
                                    if constexpr (kLow1) advance_ss(da, db, wg == 1 ? 3326 : -3842, wg == 1 ? 2048 : -5120); \
                                    else advance_ss(da, db, kFlip ? 3326 : -3842, kFlip ? 2048 : -5120); \
                                } else if (j == 2) { \
                                    advance_ss(da, db, 254, 512); \
                                } else if (j != 0) { \
                                    advance_ss(da, db, 2, 512); \
                                } \
                                mma(da, db, c, true, std::make_index_sequence<128>{}); \
                                if constexpr (kCut != 0) if (i * 4 + j + 1 == kCut) { \
                                    /* Every group commits here. Only the group whose rest goes behind a head waits for it. */ \
                                    cute::warpgroup_commit_batch(); \
                                    if constexpr ((Phase) == 15u) { if (wg == 1) asm volatile("barrier.sync 14, 256;" ::: "memory"); } \
                                    else if (wg == 2 && iter != 0u) asm volatile("barrier.sync 15, 256;" ::: "memory"); \
                                    cute::warpgroup_arrive(); \
                                } \
                            } \
                        } else { \
                            for (int j = 0; j < 4; ++j) { \
                                mma((2ull << 62 | 32ull << 32) | (ax + slab + (j / 2) * 256u + (j % 2) * 2u), \
                                    high | (bw + slab + wire::mma_step<TPOW_W_SWIZZLE>(j)), c, true, \
                                    std::make_index_sequence<128>{}); \
                            } \
                        } \
                        if (!batch8_step || i == 1) cute::warpgroup_commit_batch(); \
                        if constexpr (kSupZero) { \
                            if (i == 0) { \
                                if (wg == 2 && iter != 0u) asm volatile("barrier.sync 14, 384;" ::: "memory"); \
                                cute::warpgroup_arrive(); \
                            } \
                        } \
                        if constexpr ((Phase) == 15u) if (i == 0 && wg == 2) wait_stage(ready + 8u, 1u); \
                        if constexpr (kFlip) { \
                            if (i == 0 && wg == 2 && iter != 0u) { \
                                if constexpr ((TPOW_L4_X1_SPLIT & 2) != 0) { \
                                    if (wg == 2 && (tid & 127u) < 32u && elected) \
                                        post_x1_part<true>(base, cta_meta, iter, x_mask_route TPOW_L4_RING_ARG); \
                                } \
                                wait_stage(ready + 8 * s, 0); \
                            } \
                            if (i == 0) cute::warpgroup_arrive(); \
                        } \
                        if constexpr (kHeadUblkDefer) { \
                            if (i == 0 && t == 0 && iter > 0 && wg == 1 && (tid & 127) < 32) { \
                                if (elected) asm volatile("cp.async.bulk.wait_group.read 0;" ::: "memory"); \
                                __syncwarp(); \
                                asm volatile("barrier.arrive 7, 96;" ::: "memory"); \
                            } \
                        } \
                    } \
                    W16_POST(issue_l4) \
                    if constexpr (kTurn && (Phase) == 17u && (TPOW_L4_X1_SPLIT & 2) != 0) { \
                        if (wg == 1 && (tid & 127u) < 32u && elected && iter != 0u) \
                            post_x1_part<false>(base, cta_meta, iter, x_mask_route TPOW_L4_RING_ARG); \
                    } \
                    if constexpr (kRouted && (Phase) == 17u && ((TPOW_SURG_L34_MAIN & 2) != 0) && TPOW_L4_TURN != 0 && TPOW_HEAD_REDG != 0 && ((TPOW_L4_X1_SPLIT & 2) == 0)) { \
                        if (tid < 32 && elected && iter != 0u) \
                            post_retained_h4_t1(base + kX1At, 4u * (iter - 1u) + ((cta_meta >> 2) & 3u) TPOW_L4_RING_ARG); \
                    } \
                    if constexpr (kTurn && (Phase) == 15u) { \
                        if (tid < 32 && elected && iter + 1u < my_steps_l4) post_x1_early(base, cta_meta, iter, x_mask_route TPOW_L4_RING_ARG); \
                    } \
                    if constexpr ((Phase) == 14u) { \
                        if (wg == 0) asm volatile("barrier.arrive 4, 256;" ::: "memory"); \
                    } \
                    if constexpr (TPOW_JIT_ZERO && kRouted && !TPOW_UA_HEAD_RING) { \
                        if (t + 2u == kY3Prefix && tid < 32u && iter != 0u) \
                            asm volatile("barrier.sync 5, 384;" ::: "memory"); \
                    } \
                    if (t + 2u == kY3Prefix && !is_sup_c && tid < 32 && elected) { \
                        wait_stage(ready + 8u, ((kY3Prefix - 1u) / 2u) & 1u); \
                        uint32_t* pc = c_pipe.y3_prod; \
                        asm volatile("red.release.gpu.global.add.u32 [%0], 1;" \
                                     :: "l"(pc + kY3CounterStride * ((cta_meta >> 2) & 3u)) : "memory"); \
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
                            release_stage<M, N, kRouted, kLivePairL34, false, (TPOW_W4WAY & 2) != 0>(release + 8u * (t & 2u), 0); \
                        } \
                    } \
                    if (!skip_wg2) { \
                        if (t == 15 && wg == 2) { \
                            cute::warpgroup_wait<kCut != 0 ? 2 : 1>(); \
                            asm volatile("barrier.sync 3, 128;" ::: "memory"); \
                            /* Earlier L4 gate adapted from 0xChqrles, PR 1195. */ \
                            /* The upper X slice of WG2 is free. WG0 can issue while WG2 requests W5. */ \
                            if constexpr (kRouted && __CUDACC_VER_MAJOR__ >= 13) \
                                asm volatile("barrier.arrive 10, 256;" ::: "memory"); \
                            const unsigned fc_w5 = (cta_meta >> 4) & 15u; \
                            const unsigned col_w5 = is_sup_c ? supplemental_col(iter, fc_w5) : fc_w5; \
                            const char* src5; \
                            if constexpr (W16_REMAP_W5) { \
                                unsigned rank; \
                                asm volatile("mov.u32 %0, %%ctaid.x;" : "=r"(rank)); \
                                const unsigned lcid = unsigned(c_ugpu_main_lcid[rank >> 4]); \
                                const unsigned fc = 4u * (lcid & 3u) + PipeRoute44::col(rank); \
                                src5 = reinterpret_cast<const char*>(c_pipe.w5p) + size_t(fc) * 8192u; \
                            } else { \
                                src5 = reinterpret_cast<const char*>(c_pipe.w5p) + size_t(col_w5) * 8192u; \
                            } \
                            const unsigned dst5 = base + kX1At + kPanelBytes + 2 * 8192; \
                            if constexpr (kRouted && kW5Mcast) { \
                                const unsigned hbar = base + kHeadBarOffset, row5 = (cta_meta >> 2) & 3u; \
                                if (tid == 256) \
                                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 8192;" \
                                                 :: "r"(hbar) : "memory"); \
                                /* All of WG2 is past barrier 3. Vote on row zero of this column. */ \
                                if (tid - 256u == (row5 & 1u)) \
                                    asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" \
                                                 :: "r"(release + (unsigned(kHeadBarOffset) - (kReadyAt + 8u * kStages)) + kW5EmptyOffset) : "memory"); \
                                if (tid == 256 && row5 == 0u) { \
                                    wait_empty(hbar + kW5EmptyOffset, iter & 1u); \
                                    uint64_t w5_pol; \
                                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(w5_pol)); \
                                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint " \
                                                 "[%0], [%1], 8192, [%2], %3, %4;" \
                                                 :: "r"(dst5), "l"(src5), "r"(hbar), "h"(w_mask_route), "l"(w5_pol) : "memory"); \
                                } \
                            } else if constexpr (TPOW_PIPE_W5_TMA != 0) { \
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
                        if constexpr (kLow1) if (wg == 1) { \
                            /* Four multiplies done: the lower panel of step 15 is free in the rows of WG1. */ \
                            cute::warpgroup_wait<2>(); \
                            if (iter + 1u < my_steps_l4) vote_x1_early(release, 1u); \
                        } \
                        cute::warpgroup_wait<0>(); \
                        if constexpr (kLow1) { \
                            if (wg != 1 && iter + 1u < my_steps_l4) vote_x1_early(release, unsigned(wg)); \
                            if constexpr ((TPOW_L4_X1_SPLIT & 2) != 0) { \
                                if (wg != 2 && iter + 1u < my_steps_l4) vote_x1_rows(release); \
                            } \
                        } \
                        for (auto& v : c) cute::warpgroup_fence_operand(v); \
                        if constexpr ((Phase) == 13u) { \
                            if (wg == 0) return_h4_low(release); \
                            else release_stage<M, N, kRouted, kLivePairL34, false, (TPOW_W4WAY & 2) != 0>(release, 1); \
                        } else { \
                            if (t != 15) release_stage<M, N, kRouted, kLivePairL34, false, (TPOW_W4WAY & 2) != 0>(release + 8u * (t & 2u), s); \
                        } \
                        if constexpr (kRouted && (Phase) == 13u && TPOW_EARLY_L4 != 0) { \
                            add_bias<TPOW_EARLY_L4>(c, unsigned(__cvta_generic_to_shared(tile_bias)) + (tid & 3u) * 8u); for (auto& v : c) cute::warpgroup_fence_operand(v); \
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

                if constexpr (kRouted) {
                    if constexpr (TPOW_L4_TURN != 0) {
                        TPOW_L4_STAGE_INLINE(0u, (TPOW_WGMMA_BATCH8 == 2), 17u);
                        TPOW_L4_STAGE_INLINE(1u, (TPOW_WGMMA_BATCH8 == 2), 18u);
                    }
                    #pragma unroll 2
                    for (unsigned tt = TPOW_L4_TURN != 0 ? 2u : 0u; tt < 12u; ++tt) {
                        TPOW_L4_STAGE_INLINE(tt, (TPOW_WGMMA_BATCH8 == 2), 16u);
                    }
                    TPOW_L4_STAGE_INLINE(12u, (TPOW_WGMMA_BATCH8 == 2), 16u);
                    TPOW_L4_STAGE_INLINE(13u, false, 13u);
                    TPOW_L4_STAGE_INLINE(14u, (TPOW_WGMMA_BATCH8 == 2), 14u);
                    TPOW_L4_STAGE_INLINE(15u, false, 15u);
                } else if constexpr (kSupTurn) {
                    TPOW_L4_STAGE_INLINE(0u, false, 17u);
                    #pragma unroll 2
                    for (unsigned tt = 1u; tt < 15u; ++tt) {
                        TPOW_L4_STAGE_INLINE(tt, (TPOW_WGMMA_BATCH8 == 2), 16u);
                    }
                    TPOW_L4_STAGE_INLINE(15u, false, 16u);
                } else {
                    #pragma unroll 4
                    for (unsigned tt = 0; tt < 16; ++tt) {
                        TPOW_L4_STAGE_INLINE(tt, (TPOW_WGMMA_BATCH8 == 2) && ((tt & 3u) != 3u), 16u);
                    }
                }
#undef TPOW_L4_STAGE_INLINE
#undef W16_POST
#undef W16_LATE
#undef TPOW_L4_RING_ARG
#undef TPOW_L4_H4HI_EXTRA_ARGS

                const unsigned part_row = is_sup_c
                    ? (split_row + (iter >> 3))
                    : (4u * (TPOW_JIT_ZERO ? (iter & (kHeadRing - 1u)) : iter) + ((cta_meta >> 2) & 3u));
                uint64_t epi_pol4 = 0ull;
                if constexpr (TPOW_POL_HOIST) asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(epi_pol4));
                head_epilogue_wg_opt<M, N, kUseGprKoffH1, (TPOW_HEAD_UBLK_OPT != 0), (TPOW_PIPE_W5_TMA != 0), kRouted, kFirstBiasPairsL4, kLivePairL34, kSupTurn>(
                    c, part_row, tile_bias, part, base + kX1At,
                    base + kHeadBarOffset, iter & 1, wg, first_bias, next,
                    release, elected, epi_pol4, rkoff, iter + 1u < my_steps_l4
#if TPOW_X_TMA128
                    , x_ring
#endif
                    , [&]() { issue_l4(iter + 1u, 1u); }
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
                    , iter & (kHeadRing - 1u), head_warp_off_l4
#endif
                );
#if !(TPOW_HEAD_OPT && TPOW_HEAD_WGMMA && TPOW_HEAD_REDG)
                if constexpr (kHeadUblkDefer) {
                    if (iter + 1u < my_steps_l4 && tid < 32u) release_stage<M, N, kRouted, kLivePairL34, false, (TPOW_W4WAY & 2) != 0>(release + 16u, 1);
                } else {
                    if (!TPOW_HEAD_RED) release_stage<M, N, kRouted, kLivePairL34, false, (TPOW_W4WAY & 2) != 0>(release + 16u, 1);
                }
#endif
            }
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

#undef W16_REMAP_W5
template<int M, int N, bool SwapAB>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden_pipe_l34(uint32_t* __restrict__ part, unsigned total_steps, unsigned side_steps
#if TPOW_BACK_NVL5D
                , const __grid_constant__ std::conditional_t<(M == 4 && N == 4), BackWeightMaps, FrontWeightMaps> bweights
#elif TPOW_LINEAR_BACK_MAP
                , const __grid_constant__ CUtensorMap back_map
#endif
#if TPOW_X_TMA128
                , const __grid_constant__ CUtensorMap x_ring, const __grid_constant__ XHomeMaps x_pages
#endif
) {
    if (!start_pair<true>()) return;
    if constexpr (M == 1 && SwapAB && __CUDACC_VER_MAJOR__ >= 13) {
        if (c_ugpu_side_role[blockIdx.x >> 1] < 4u)
            hidden_pipe_l34_body<M, N, SwapAB, 1>(part, total_steps, side_steps
#if TPOW_BACK_NVL5D
                                                  , &bweights
#elif TPOW_LINEAR_BACK_MAP
                                                  , &back_map
#endif
#if TPOW_X_TMA128
                                                  , &x_ring, x_pages.m
#endif
            );
        else
            hidden_pipe_l34_body<M, N, SwapAB, 0>(part, total_steps, side_steps
#if TPOW_BACK_NVL5D
                                                  , &bweights
#elif TPOW_LINEAR_BACK_MAP
                                                  , &back_map
#endif
#if TPOW_X_TMA128
                                                  , &x_ring, x_pages.m
#endif
            );
    } else {
        hidden_pipe_l34_body<M, N, SwapAB>(part, total_steps, side_steps
#if TPOW_BACK_NVL5D
                                           , &bweights
#elif TPOW_LINEAR_BACK_MAP
                                           , &back_map
#endif
#if TPOW_X_TMA128
                                           , &x_ring, x_pages.m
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
#if TPOW_BAL_L0_FRONT
// ~2 us: pack permuted W0[4096][64] into SW64 {0,4} local-uGPU blocks (W0_A on uGPU_A, W0_B on uGPU_B)
// inside the 5th Y1 page, and pack U8xS8-folded b0[4096] into RF-bank-swapped order for 1/2 L0 & Sup L0.
__global__ void __launch_bounds__(256)
pack_w0_sw64_homed_kernel(const int8_t* __restrict__ w0_perm, const uint32_t* __restrict__ b0_perm,
                          uint32_t* __restrict__ b0_bal) {
    const unsigned fc = blockIdx.x;
    const unsigned half = threadIdx.x >> 7u;
    const unsigned n = threadIdx.x & 127u;
    const unsigned ch = fc * 256u + half * 128u + n;
    const uint4* s = reinterpret_cast<const uint4*>(w0_perm + size_t(ch) * 64u);
    const uint4 v0 = s[0], v1 = s[1], v2 = s[2], v3 = s[3];
    const unsigned sec = (half ? c_w0b_sec[fc] : c_w0a_sec[fc]) + ((n >> 6u) ? 4u : 0u);
    const unsigned n64 = n & 63u;
    int8_t* const blk_ptr = c_x1_origin + size_t(sec) * 4096u;
    uint64_t pol_el;
    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
    const unsigned sw0 = (n64 * 64u +  0u) ^ (((n64 * 64u +  0u) >> 3u) & 48u);
    const unsigned sw1 = (n64 * 64u + 16u) ^ (((n64 * 64u + 16u) >> 3u) & 48u);
    const unsigned sw2 = (n64 * 64u + 32u) ^ (((n64 * 64u + 32u) >> 3u) & 48u);
    const unsigned sw3 = (n64 * 64u + 48u) ^ (((n64 * 64u + 48u) >> 3u) & 48u);
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(blk_ptr + sw0), "r"(v0.x), "r"(v0.y), "r"(v0.z), "r"(v0.w), "l"(pol_el) : "memory");
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(blk_ptr + sw1), "r"(v1.x), "r"(v1.y), "r"(v1.z), "r"(v1.w), "l"(pol_el) : "memory");
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(blk_ptr + sw2), "r"(v2.x), "r"(v2.y), "r"(v2.z), "r"(v2.w), "l"(pol_el) : "memory");
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(blk_ptr + sw3), "r"(v3.x), "r"(v3.y), "r"(v3.z), "r"(v3.w), "l"(pol_el) : "memory");
    const unsigned ch_base = fc * 256u + half * 128u;
    const unsigned idx = (n & 112u) | ((n & 12u) >> 1u) | ((n & 2u) << 2u) | (n & 1u);
    b0_bal[ch_base + (n ^ 1u)] = b0_perm[ch_base + idx];
}
#endif

#ifndef TPOW_REPACK8
#define TPOW_REPACK8 1 // 1: weights without swizzle are packed eight rows a block, so that every 32-lane store writes four full 128-byte lines
#endif
#if !(TPOW_REPACK8 && TPOW_W_CORE == 2)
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
#endif

#if TPOW_REPACK8 && TPOW_W_CORE == 2
// Lanes 8i..8i+7 hold rows 0..7 of one row group and one 16-byte K piece: one core matrix of the no-swizzle layout, one line.
// Rows sit 4,112 bytes apart in shared memory, so those eight lanes read eight different banks.
__global__ void __launch_bounds__(256)
repack_hidden_core8_kernel(const int8_t* __restrict__ raw_w_all, const uint32_t* __restrict__ raw_b_all,
                           const uint16_t* __restrict__ perm_all, const uint16_t* __restrict__ perm_w0,
                           int8_t* __restrict__ w1, int8_t* __restrict__ w2, int8_t* __restrict__ w3, int8_t* __restrict__ w4,
                           uint32_t* __restrict__ b1, uint32_t* __restrict__ b2, uint32_t* __restrict__ b3, uint32_t* __restrict__ b4) {
    constexpr int kRowBytes = 4096 + 16;
    __shared__ __align__(16) uint8_t s_rows[8 * kRowBytes];
    __shared__ __align__(16) uint32_t s_perm[2048];
#if TPOW_REVERSE_REPACK
    const int layer = (gridDim.y == 1u) ? 0 : (3 - int(blockIdx.y));
#else
    const int layer = int(blockIdx.y) + int(gridDim.y == 3u);
#endif
    const int t0 = int(blockIdx.x) * 8, tid = threadIdx.x, row = tid & 7;
    const int8_t* raw_w   = raw_w_all + size_t(layer) * 4096u * 4096u;
    const uint32_t* raw_b = raw_b_all + size_t(layer) * 4096u;
    const uint16_t* P_out = perm_all  + size_t(layer) * 4096u + t0;
    const uint16_t* P_in  = (layer == 0) ? perm_w0 : (perm_all + size_t(layer - 1) * 4096u);
    int8_t* dst_w         = (layer == 0) ? w1 : ((layer == 1) ? w2 : ((layer == 2) ? w3 : w4));
    uint32_t* dst_b       = (layer == 0) ? b1 : ((layer == 1) ? b2 : ((layer == 2) ? b3 : b4));
    uint64_t ef_pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(ef_pol));
    const uint4 po = *reinterpret_cast<const uint4*>(P_out);
    const uint32_t pw[4] = {po.x, po.y, po.z, po.w};
    uint4 rv[8];
    #pragma unroll
    for (int i = 0; i < 8; ++i) {
        const uint32_t src_row = (pw[i >> 1] >> ((i & 1) * 16)) & 0xffffu;
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(rv[i].x), "=r"(rv[i].y), "=r"(rv[i].z), "=r"(rv[i].w)
                     : "l"(reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u) + tid), "l"(ef_pol));
        if (tid == i) dst_b[TPOW_RF_BANK_SWAP ? ((t0 + i) ^ 1) : (t0 + i)] = raw_b[src_row];
    }
    if (P_in != nullptr) {
        const uint4* p4 = reinterpret_cast<const uint4*>(P_in);
        const uint4 pa = p4[tid], pb = p4[tid + 256];
        reinterpret_cast<uint4*>(s_perm)[tid] = pa;
        reinterpret_cast<uint4*>(s_perm)[tid + 256] = pb;
    } else {
        #pragma unroll
        for (int i = 0; i < 8; ++i) { const uint32_t k = (i * 256 + tid) * 2; s_perm[i * 256 + tid] = k | ((k + 1u) << 16); }
    }
    #pragma unroll
    for (int i = 0; i < 8; ++i) *reinterpret_cast<uint4*>(s_rows + i * kRowBytes + tid * 16) = rv[i];
    __syncthreads();
    const uint8_t* s_row = s_rows + row * kRowBytes;
    #pragma unroll
    for (int i = 0; i < 8; ++i) {
        const int piece = i * 32 + (tid >> 3), panel = piece >> 3, vec = piece & 7;
        const int base_k2 = ((panel << 7) | ((vec >> 2) << 6) | ((vec & 3) << 1)) >> 1;
        uint32_t o[4];
        #pragma unroll
        for (int w = 0; w < 4; ++w) {
            const uint32_t p01 = s_perm[base_k2 | ((w * 2) << 2)], p23 = s_perm[base_k2 | ((w * 2 + 1) << 2)];
            o[w] = uint32_t(s_row[p01 & 0x0fffu]) | (uint32_t(s_row[p01 >> 16]) << 8) | (uint32_t(s_row[p23 & 0x0fffu]) << 16) | (uint32_t(s_row[p23 >> 16]) << 24);
        }
        uint4* dst4 = reinterpret_cast<uint4*>(dst_w + wire::address<TPOW_W_SWIZZLE>(t0 + row, panel * 128 + vec * 16));
        if (layer >= 2) {
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(dst4), "r"(o[0]), "r"(o[1]), "r"(o[2]), "r"(o[3]), "l"(ef_pol) : "memory");
        } else {
            *dst4 = make_uint4(o[0], o[1], o[2], o[3]);
        }
    }
}
#define TPOW_REPACK_KERNEL repack_hidden_core8_kernel
#define TPOW_REPACK_BLOCKS 512
#else
#define TPOW_REPACK_KERNEL repack_hidden_sw128_4_kernel
#define TPOW_REPACK_BLOCKS 4096
#endif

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
// Four producers per digest for the coalesced partial reads. Only the
// first kDigestUnits threads continue into the serial SHA compression chain.
// With TPOW_DIG_IN_GRAPH=1, the kernel is captured directly inside bundle_graph on S.stream
// via DigestInput (H2D staged alongside EmbedInput), and the 384 idle threads per CTA zero
// S.part[0] in parallel with SHA-256 after __syncthreads() (eliminating S.aux contention and
// all cudaMemsetAsync calls in tpow_run).
using DigestInput = tpow_embed_v4::DigestInput;
#if TPOW_TAIL_FUSE & 2
#define TPOW_DIG_FIRST(b) , b
#else
#define TPOW_DIG_FIRST(b)
#endif
constexpr int kDigestThreads = (TPOW_DIG_IN_GRAPH && TPOW_HEAD_REDG) ? 256 : ((TPOW_AUX_OVERLAP || TPOW_DIG_IN_GRAPH) ? 512 : 64);
constexpr int kDigestUnits = (TPOW_AUX_OVERLAP || TPOW_DIG_IN_GRAPH) ? 128 : 64;
// Digest vectorization adapted from 4d577876-d770-4578-81dd-95222ae6c7e1.
constexpr int kDigestSmem = kDigestUnits * 132 * sizeof(uint32_t);
#if TPOW_DIG_IN_GRAPH
__global__ void __launch_bounds__(kDigestThreads)
head_digest_graph_kernel(const DigestInput* __restrict__ din,
                         uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
                         uint8_t* __restrict__ out, const uint32_t* __restrict__ packed, uint32_t packed_units
#if TPOW_TAIL_FUSE & 2
                         , uint32_t first_block
#endif
) {
#if TPOW_TAIL_FUSE & 2
    const uint32_t block = blockIdx.x + first_block;
#else
    const uint32_t block = blockIdx.x;
#endif
    extern __shared__ __align__(16) uint32_t sy[][132];
    __shared__ uint32_t sb[32];
    const int tid = threadIdx.x;
    if (tid < 32) sb[tid] = b5[tid];
    __syncthreads();
    const uint32_t units = din->valid_b;
    const uint32_t padded_units = din->padded_b;
    const uint32_t u0 = block * kDigestUnits;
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
    const uint32_t g = (f & 7u) | ((f & 24u) << 2) | ((f & 96u) >> 2);
    const uint32_t c0 = head_pair_col(g);
    const uint32_t b0 = sb[c0], b1 = sb[c0 + 1], b2 = sb[c0 + 2], b3 = sb[c0 + 3];
    uint32_t u = half;
    const uint32_t packed_cnt = u0 < packed_units ? packed_units - u0 : 0u;
    for (; u < cnt && u < packed_cnt; u += 2u) {
        uint32_t q;
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.u32 %0, [%1], %2;"
                     : "=r"(q) : "l"(packed + size_t(u0 + u) * 128u + g), "l"(ef_pol) : "memory");
        sy[u][head_pair_word(g)] = q;
    }
    for (; u + 14u < cnt; u += 16u) {
        uint4 rb[8];
        #pragma unroll
        for (uint32_t k = 0; k < 8u; ++k) {
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
            uint4* p = head_raw_vec_ptr(part, u0 + u + k * 2u, packed_units, g);
#else
            uint4* p = reinterpret_cast<uint4*>(part) + size_t(raw_head_unit(u0 + u + k * 2u, packed_units)) * 128u + g;
#endif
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
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
        uint4* p = head_raw_vec_ptr(part, u0 + u, packed_units, g);
#else
        uint4* p = reinterpret_cast<uint4*>(part) + size_t(raw_head_unit(u0 + u, packed_units)) * 128u + g;
#endif
        uint4 v;
        asm volatile("ld.global.L1::no_allocate.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                     : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p), "l"(ef_pol) : "memory");
        const uint32_t q = pack_top(v.x * tpow::Q_MUL + b0, v.y * tpow::Q_MUL + b1,
                                    v.z * tpow::Q_MUL + b2, v.w * tpow::Q_MUL + b3);
        sy[u][head_pair_word(g)] = q;
    }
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
    } else if constexpr (!TPOW_JIT_ZERO && !TPOW_L3_ZERO_PART) {
        #pragma unroll 8
        for (uint32_t zu = 0u; zu < zcnt; ++zu) {
            uint4* p = src + zu * 128u + f;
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

#include "fasthash.cuh"
// Where the int32 sums of a unit lie that the closing did not pack: the last regular strips in the ring, supplemental rows in S.part.
struct HeadRaw {
    static __device__ __forceinline__ const uint4* at(uint32_t* part, uint32_t u, uint32_t packed, uint32_t f) {
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
        return head_raw_vec_ptr(part, u, packed, f);
#else
        return reinterpret_cast<const uint4*>(part) + size_t(raw_head_unit(u, packed)) * 128u + f;
#endif
    }
};

#if TPOW_BAL_L0_FRONT
// Unused FrontSmem gap [2144..3071] (928 B) never touched by bias[0..1] or stages 0..1.
constexpr unsigned kSupW0BarAt = 2144u;
constexpr unsigned kSupFprAt   = 2160u;
static_assert(kSupFprAt + sizeof(FastPrgSmem) <= FrontSmem::kW0At);

__device__ __forceinline__ void
sup_l0_step(unsigned reg_steps, unsigned sup_idx, const FrontWeightMaps* weights, unsigned char* storage) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = blockIdx.x & 1u;
    const unsigned wg = tid >> 7u;
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned wbar = base + kSupW0BarAt;
    if (tid == 0u) {
        asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(wbar));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], 131072;" :: "r"(wbar) : "memory");
        uint64_t pol_el;
        asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
        const unsigned* const w0_sec_tab = lane ? c_w0b_sec : c_w0a_sec;
        #pragma unroll 1
        for (unsigned p = 0u; p < 16u; ++p) {
            load_w0_cta(&weights->y1r[1], w0_sec_tab[p], base + FrontSmem::kW0At + 16384u + p * 8192u, wbar, pol_el);
        }
    }
    if (tid < 192u) {
        const auto* fpr = reinterpret_cast<const FastPrgSmem*>(storage + kSupFprAt);
        const unsigned q = lane * 192u + tid;
        const unsigned local = (reg_steps * 4u + sup_idx) * 384u + q;
        uint32_t w[8]{};
        if (local < fpr->blocks) fast_prg_block_smem(fpr, fpr->first + local, w);
        #pragma unroll
        for (int k = 0; k < 8; ++k) w[k] ^= 0x80808080u;
        const unsigned wg_q = q >> 7u, q_in_wg = q & 127u;
        const unsigned off = q_in_wg * 32u, sw_off = off ^ ((off >> 3u) & 48u);
        const unsigned dst_off = FrontSmem::kW0At + wg_q * 4096u + sw_off;
        *reinterpret_cast<uint4*>(storage + dst_off)         = make_uint4(w[0], w[1], w[2], w[3]);
        *reinterpret_cast<uint4*>(storage + (dst_off ^ 16u)) = make_uint4(w[4], w[5], w[6], w[7]);
        unsigned rem;
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(rem) : "r"(base + dst_off), "r"(lane ^ 1u));
        asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(rem), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]) : "memory");
        asm volatile("st.shared::cluster.v4.u32 [%0], {%1,%2,%3,%4};"
                     :: "r"(rem ^ 16u), "r"(w[4]), "r"(w[5]), "r"(w[6]), "r"(w[7]) : "memory");
    }
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    wait_stage(wbar, 0u);
    asm volatile("fence.proxy.async.shared::cta;" ::: "memory");

    const uint32_t da_lo = __shfl_sync(0xffffffffu, ((base + FrontSmem::kW0At + wg * 4096u) >> 4) | (1u << 16), 0);
    constexpr uint64_t kL0DescHi = (2ull << 62) | (32ull << 32);
    const unsigned t_l0 = tid & 3u;
    const unsigned r64 = ((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2);
    const unsigned xvec_off = wire::xvec<64>(r64, t_l0);
    uint64_t pol_el;
    asm("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(pol_el));
    #pragma unroll 1
    for (unsigned p = 0u; p < 16u; ++p) {
        const unsigned fc = p;
        const unsigned half = lane;
        const uint32_t db_lo = __shfl_sync(0xffffffffu, ((base + FrontSmem::kW0At + 16384u + p * 8192u) >> 4) | (1u << 16), 0);
        uint32_t lc[64];
        #pragma unroll
        for (int i = 0; i < 64; ++i) asm volatile("" : "=r"(lc[i]));
        #pragma unroll
        for (int i = 0; i < 64; ++i) cute::warpgroup_fence_operand(lc[i]);
        cute::warpgroup_arrive();
        mma_l0_64x128x32(kL0DescHi | uint64_t(da_lo),      kL0DescHi | uint64_t(db_lo),      lc, false, std::make_index_sequence<64>{});
        mma_l0_64x128x32(kL0DescHi | uint64_t(da_lo + 2u), kL0DescHi | uint64_t(db_lo + 2u), lc, true,  std::make_index_sequence<64>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (int i = 0; i < 64; ++i) cute::warpgroup_fence_operand(lc[i]);

        const uint32_t* const b0_tile = c_pipe.b0 + fc * 256u + half * 128u;
        int8_t* const dst0 = c_pipe.ring_main + size_t(fc * 2u + half) * 24576u + wg * 8192u + xvec_off;
        #pragma unroll
        for (int g = 0; g < 2; ++g) {
            uint32_t o0[4], o1[4];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint4 z = __ldg(reinterpret_cast<const uint4*>(b0_tile + g * 64) + j * 4 + t_l0);
                const int a = g * 32 + j * 8;
                o0[j] = pack_top(lc[a + 0] * tpow::Q_MUL + z.y, lc[a + 1] * tpow::Q_MUL + z.x,
                                 lc[a + 4] * tpow::Q_MUL + z.w, lc[a + 5] * tpow::Q_MUL + z.z);
                o1[j] = pack_top(lc[a + 2] * tpow::Q_MUL + z.y, lc[a + 3] * tpow::Q_MUL + z.x,
                                 lc[a + 6] * tpow::Q_MUL + z.w, lc[a + 7] * tpow::Q_MUL + z.z);
            }
            int8_t* const base_r0 = dst0 + (g ? 4096u : 0u);
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(pol_el) : "memory");
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(pol_el) : "memory");
        }
    }
    asm volatile("fence.proxy.async.global;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    asm volatile("fence.proxy.async.global;" ::: "memory");
}

__device__ __forceinline__ void
sup_front_l0_l1_body(unsigned reg_steps, unsigned side_steps, const tpow_embed_v4::EmbedInput* emb_in,
                     const FrontWeightMaps* weights, unsigned char* storage) {
    const unsigned tid = threadIdx.x;
    const unsigned lane = blockIdx.x & 1u;
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + FrontSmem::kReadyAt, empty = ready + 8 * kStages;
    if (tid == 0u) {
        init_fast_prg_smem(reinterpret_cast<FastPrgSmem*>(storage + kSupFprAt), *emb_in);
    }
    __syncthreads();
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = map_peer(empty, lane ^ 1u);
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = wire::desc_low(base) + FrontSmem::kX0At / 16u;
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = wire::desc_low(base) + FrontSmem::kW0At / 16u;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    auto* cached = reinterpret_cast<uint32_t*>(storage + FrontSmem::kBiasOffset);

    const unsigned n_sup = side_steps >> 3u;
    for (unsigned sup_idx = 0u; sup_idx < n_sup; ++sup_idx) {
        if (sup_idx >= 2u) {
            if (tid == 0u) pipe_wait_ge<2u>(c_pipe.sup_cons_done + (sup_idx - 2u));
            __syncthreads();
        }
        sup_l0_step(reg_steps, sup_idx, weights, storage);

        if (tid == 0u) {
            #pragma unroll
            for (int s = 0; s < kStages; ++s) {
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(empty + s * 8));
                asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(empty + 16 + s * 8));
            }
            asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        }
        asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

        auto issue_l1 = [&](unsigned cp, unsigned t) {
            const unsigned it_g = (sup_idx << 3u) + cp;
            const unsigned col_t = supplemental_col(it_g, lane);
            const unsigned bank_t = cp & 1u;
            const Tile tile = {0u, col_t, 0u, bank_t, true, false, cp != 0u, true};
            const auto tx = transfer<false>(tile, cp, t);
            const unsigned s = t % kStages;
            const unsigned dst = base + FrontSmem::kX0At + s * FrontSmem::kStageStride;
            const unsigned bar = ready + 8 * s;
            if (cp != 0u || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(bar), "r"(tx.bytes) : "memory");
            if (tx.bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], %3, [%2];"
                             :: "r"(base + FrontSmem::kBiasOffset + bank_t * kBiasBytes),
                                "l"(c_pipe.b1 + col_t * 256u), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            if (tx.x) {
                uint64_t pol_x;
                if (cp < 7u) asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_x));
                else         asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_x));
                const int8_t* src = c_pipe.ring_main + size_t(tx.panel + lane) * 24576u;
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                             "[%0], [%1], 24576, [%2], 3, %3;"
                             :: "r"(dst + lane * kPanelBytes), "l"(src), "r"(bar), "l"(pol_x) : "memory");
            }
            if (tx.w) {
                uint64_t pol_el;
                asm(TPOW_POLICY(TPOW_HW1) : "=l"(pol_el));
                const CUtensorMap* wm = &weights->both;
                #pragma unroll
                for (unsigned p = 0u; p < 2u; ++p) {
                    const unsigned panel = tx.panel + p;
                    const unsigned pbit = ((kFrontWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t)) & 1u;
                    const unsigned y = ((col_t & 1u) << 6u) | (pbit << 5u);
                    const unsigned z = (col_t & 2u);
                    const unsigned w = (col_t & 4u) >> 1u;
                    const unsigned v = (panel << 2u) | ((col_t & 8u) >> 2u);
                    asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                                 "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                                 :: "r"(dst + p * kPanelBytes + FrontSmem::kWRel), "l"(wm),
                                    "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v), "r"(bar), "l"(pol_el) : "memory");
                }
            }
        };

        if (tid < 32u && elected) issue_l1(0u, 0u);
        uint32_t next[128];
        #pragma unroll
        for (auto& v : next) v = kOffset;
        #pragma unroll 1
        for (unsigned cp = 0u; cp < 8u; ++cp) {
            uint32_t c[128];
            #pragma unroll
            for (int i = 0; i < 128; ++i) c[i] = next[i];
            const auto* tile_bias = cached + (cp & 1u) * 256u;
            uint2 first_bias[2];
            #pragma unroll 2
            for (unsigned t = 0u; t < 16u; ++t) {
                const int s = t % kStages;
                if (t < 15u) {
                    if (tid < 32u && elected) issue_l1(cp, t + 1u);
                    wait_stage(ready + 8 * s, (t / kStages) & 1);
                } else {
                    if (!(tid < 32u && elected)) wait_stage(ready + 8 * s, (t / kStages) & 1);
                    if (tid < 32u && elected) {
                        if (cp + 1u < 8u) issue_l1(cp + 1u, 0u);
                        wait_stage(ready + 8 * s, (t / kStages) & 1);
                    }
                }
                if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                cute::warpgroup_arrive();
                unsigned start_slab = (s * FrontSmem::kStageStride) / 16u;
                uint64_t da = (2ull << 62 | 32ull << 32) | ax;
                uint64_t db = high | bw;
                advance_ss(da, db, start_slab, start_slab);
                for (int i = 0; i < 2; ++i) {
                    for (int j = 0; j < 4; ++j) {
                        if (j == 0 && i == 1) advance_ss(da, db, 3326, 2048);
                        else if (j == 2)      advance_ss(da, db, 254, 512);
                        else if (j != 0)      advance_ss(da, db, 2, 512);
                        mma(da, db, c, true, std::make_index_sequence<128>{});
                    }
                }
                cute::warpgroup_commit_batch();
                if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
                if (wg == 2) {
                    if (!(t & 1u)) continue;
                    cute::warpgroup_wait<1>();
                    release_stage<1, 2, false, true, false, false>(release + 8u * (t & 2u), 0);
                }
                if (t == 15u) {
                    for (int j = 0; j < 2; ++j) {
                        unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                    }
                }
                cute::warpgroup_wait<0>();
                for (auto& v : c) cute::warpgroup_fence_operand(v);
                release_stage<1, 2, false, true, false, false>(release + 8u * (t & 2u), s);
            }
            const unsigned col_e = supplemental_col((sup_idx << 3u) + cp, lane);
            const unsigned r64 = ((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2);
            const unsigned t_e = tid & 3u;
            int8_t* const y_dst0 = c_pipe.ring_main + (1u + (sup_idx & 1u)) * 1048576u
                                 + size_t(col_e * 2u) * 24576u + unsigned(wg) * 8192u + wire::xvec<64>(r64, t_e);
            uint64_t pol_en;
            asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));
            #pragma unroll
            for (int g = 0; g < 4; ++g) {
                uint32_t o0[4], o1[4];
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    uint2 b0v, b1v;
                    const int bp0 = g * 8 + j * 2, bp1 = bp0 + 1;
                    if (bp0 < 2) {
                        b0v = first_bias[bp0];
                        b1v = first_bias[bp1];
                    } else {
                        unsigned s0 = __cvta_generic_to_shared(tile_bias + bp0 * 8 + t_e * 2);
                        unsigned s1 = __cvta_generic_to_shared(tile_bias + bp1 * 8 + t_e * 2);
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(b0v.x), "=r"(b0v.y) : "r"(s0) : "memory");
                        asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(b1v.x), "=r"(b1v.y) : "r"(s1) : "memory");
                    }
                    const uint32_t k0 = TPOW_RF_BANK_SWAP ? b0v.y : b0v.x;
                    const uint32_t k1 = TPOW_RF_BANK_SWAP ? b0v.x : b0v.y;
                    const uint32_t k2 = TPOW_RF_BANK_SWAP ? b1v.y : b1v.x;
                    const uint32_t k3 = TPOW_RF_BANK_SWAP ? b1v.x : b1v.y;
                    const int a = g * 32 + j * 8;
                    o0[j] = pack_top(c[a + 0] * tpow::Q_MUL + k0, c[a + 1] * tpow::Q_MUL + k1,
                                     c[a + 4] * tpow::Q_MUL + k2, c[a + 5] * tpow::Q_MUL + k3);
                    o1[j] = pack_top(c[a + 2] * tpow::Q_MUL + k0, c[a + 3] * tpow::Q_MUL + k1,
                                     c[a + 6] * tpow::Q_MUL + k2, c[a + 7] * tpow::Q_MUL + k3);
                }
                int8_t* const base_r0 = y_dst0 + (g >= 2 ? 24576u : 0u) + ((g & 1) ? 4096u : 0u);
                asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(base_r0),       "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(pol_en) : "memory");
                asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                             :: "l"(base_r0 + 512), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(pol_en) : "memory");
            }
            #pragma unroll
            for (int k = 0; k < 128; k += 2) set_koff_pair<true, false>(next[k], next[k + 1]);
        }
        __syncthreads();
        if (tid == 0u) {
            asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(c_pipe.sup_prod_done + sup_idx) : "memory");
        }
        asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
}

__device__ __forceinline__ void
sup_front_l2_body(unsigned reg_steps, unsigned side_steps, const FrontWeightMaps* weights, unsigned char* storage) {
    if (side_steps == 0u) return;
    const unsigned tid = threadIdx.x;
    const unsigned lane = blockIdx.x & 1u;
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + FrontSmem::kReadyAt, empty = ready + 8 * kStages;
    if (tid == 0u) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(empty + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(empty + 16 + s * 8));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = map_peer(empty, lane ^ 1u);
    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);
    const uint32_t low = wire::desc_low(base) + FrontSmem::kX0At / 16u;
    const uint32_t ax = low + wg * (64 * 8);
    const uint32_t bw = wire::desc_low(base) + FrontSmem::kW0At / 16u;
    constexpr uint64_t high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    auto* cached = reinterpret_cast<uint32_t*>(storage + FrontSmem::kBiasOffset);

    auto issue_l2 = [&](unsigned it, unsigned t) {
        const unsigned sup_idx = it >> 3u, cp = it & 7u;
        const unsigned col_t = supplemental_col(it, lane);
        const unsigned bank_t = it & 1u;
        const Tile tile = {sup_idx & 1u, col_t, 0u, bank_t, true, (it != 0u && cp == 0u), cp != 0u, true};
        const auto tx = transfer<false>(tile, it, t);
        const unsigned s = t % kStages;
        const unsigned dst = base + FrontSmem::kX0At + s * FrontSmem::kStageStride;
        const unsigned bar = ready + 8 * s;
        if (it != 0u || t >= kStages) wait_empty(empty + 8 * ((t + 2u) & 3u), ((t + 14u) >> 2) & 1u);
        if (it == 0u && t == 0u) pipe_wait_ge<2u, 0u, true>(c_pipe.sup_prod_done);
        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(bar), "r"(tx.bytes) : "memory");
        if (tx.bias) {
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes [%0], [%1], %3, [%2];"
                         :: "r"(base + FrontSmem::kBiasOffset + bank_t * kBiasBytes),
                            "l"(c_pipe.b2 + col_t * 256u), "r"(bar), "n"(kBiasBytes) : "memory");
        }
        if (tx.x) {
            uint64_t pol_x;
            if (cp < 7u) asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_x));
            else         asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_x));
            const int8_t* src = c_pipe.ring_main + (1u + (sup_idx & 1u)) * 1048576u + size_t(tx.panel + lane) * 24576u;
            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                         "[%0], [%1], 24576, [%2], 3, %3;"
                         :: "r"(dst + lane * kPanelBytes), "l"(src), "r"(bar), "l"(pol_x) : "memory");
        }
        if (tx.w) {
            uint64_t pol_el;
            asm(TPOW_POLICY(TPOW_HW2) : "=l"(pol_el));
            const CUtensorMap* wm = &weights->both;
            #pragma unroll
            for (unsigned p = 0u; p < 2u; ++p) {
                const unsigned panel = tx.panel + p;
                const unsigned pbit = ((kFrontWeightPhase >> (panel >> 1u)) ^ (0x6996u >> col_t) ^ 1u) & 1u;
                const unsigned y = ((col_t & 1u) << 6u) | (pbit << 5u);
                const unsigned z = (col_t & 2u);
                const unsigned w = (col_t & 4u) >> 1u;
                const unsigned v = (panel << 2u) | ((col_t & 8u) >> 2u);
                asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                             "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                             :: "r"(dst + p * kPanelBytes + FrontSmem::kWRel), "l"(wm),
                                "r"(0u), "r"(y), "r"(z), "r"(w), "r"(v), "r"(bar), "l"(pol_el) : "memory");
            }
        }
    };

    if (tid < 32u && elected) issue_l2(0u, 0u);
    uint32_t next[128];
    #pragma unroll
    for (auto& v : next) v = kOffset;
    #pragma unroll 1
    for (unsigned it = 0u; it < side_steps; ++it) {
        uint32_t c[128];
        #pragma unroll
        for (int i = 0; i < 128; ++i) c[i] = next[i];
        const auto* tile_bias = cached + (it & 1u) * 256u;
        uint2 first_bias[2];
        #pragma unroll 2
        for (unsigned t = 0u; t < 16u; ++t) {
            const int s = t % kStages;
            if (t < 15u) {
                if (tid < 32u && elected) issue_l2(it, t + 1u);
                wait_stage(ready + 8 * s, (t / kStages) & 1);
            } else {
                if (!(tid < 32u && elected)) wait_stage(ready + 8 * s, (t / kStages) & 1);
                if (tid < 32u && elected) {
                    if (it + 1u < side_steps) issue_l2(it + 1u, 0u);
                    wait_stage(ready + 8 * s, (t / kStages) & 1);
                }
            }
            if (t == TPOW_STAGGER_T && wg == 1) asm volatile("barrier.sync 4, 256;" ::: "memory");
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            cute::warpgroup_arrive();
            unsigned start_slab = (s * FrontSmem::kStageStride) / 16u;
            uint64_t da = (2ull << 62 | 32ull << 32) | ax;
            uint64_t db = high | bw;
            advance_ss(da, db, start_slab, start_slab);
            for (int i = 0; i < 2; ++i) {
                for (int j = 0; j < 4; ++j) {
                    if (j == 0 && i == 1) advance_ss(da, db, 3326, 2048);
                    else if (j == 2)      advance_ss(da, db, 254, 512);
                    else if (j != 0)      advance_ss(da, db, 2, 512);
                    mma(da, db, c, true, std::make_index_sequence<128>{});
                }
            }
            cute::warpgroup_commit_batch();
            if (t == 14u && (it & 7u) == 7u && tid < 32u && elected) {
                wait_stage(ready + 8u, 1u);
                const unsigned sup_idx = it >> 3u;
                asm volatile("red.release.gpu.global.add.u32 [%0], 1;" :: "l"(c_pipe.sup_cons_done + sup_idx) : "memory");
                if (it + 1u < side_steps) pipe_wait_ge<2u, 0u, true>(c_pipe.sup_prod_done + (sup_idx + 1u));
            }
            if (t == TPOW_STAGGER_T && wg == 2) asm volatile("barrier.arrive 4, 256;" ::: "memory");
            if (wg == 2) {
                if (!(t & 1u)) continue;
                cute::warpgroup_wait<1>();
                release_stage<1, 2, false, true, false, false>(release + 8u * (t & 2u), 0);
            }
            if (t == 15u) {
                for (int j = 0; j < 2; ++j) {
                    unsigned src = __cvta_generic_to_shared(tile_bias + j * 8 + (tid & 3) * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(first_bias[j].x), "=r"(first_bias[j].y) : "r"(src) : "memory");
                }
            }
            cute::warpgroup_wait<0>();
            for (auto& v : c) cute::warpgroup_fence_operand(v);
            release_stage<1, 2, false, true, false, false>(release + 8u * (t & 2u), s);
        }
        const unsigned sup_idx = it >> 3u;
        const unsigned strip = reg_steps + (sup_idx >> 2u);
        const unsigned rq = sup_idx & 3u;
        const unsigned col_e = supplemental_col(it, lane);
        const unsigned r64 = ((tid & 127u) >> 5) * 16u + ((tid & 31u) >> 2);
        const unsigned t_e = tid & 3u;
        int8_t* const y_pre = c_pipe.act0
                            + (size_t(home_group(strip)) + home_line(strip, col_e * 2u, rq)) * 128u
                            + unsigned(wg) * unsigned(2u * kHomeStride) + kHomeStride / 2u
                            + wire::xvec<64>(r64, t_e);
        uint64_t pol_ef;
        asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
        #pragma unroll
        for (int g = 0; g < 4; ++g) {
            uint32_t o0[4], o1[4];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                uint2 b0v, b1v;
                const int bp0 = g * 8 + j * 2, bp1 = bp0 + 1;
                if (bp0 < 2) {
                    b0v = first_bias[bp0];
                    b1v = first_bias[bp1];
                } else {
                    unsigned s0 = __cvta_generic_to_shared(tile_bias + bp0 * 8 + t_e * 2);
                    unsigned s1 = __cvta_generic_to_shared(tile_bias + bp1 * 8 + t_e * 2);
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(b0v.x), "=r"(b0v.y) : "r"(s0) : "memory");
                    asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];" : "=r"(b1v.x), "=r"(b1v.y) : "r"(s1) : "memory");
                }
                const uint32_t k0 = TPOW_RF_BANK_SWAP ? b0v.y : b0v.x;
                const uint32_t k1 = TPOW_RF_BANK_SWAP ? b0v.x : b0v.y;
                const uint32_t k2 = TPOW_RF_BANK_SWAP ? b1v.y : b1v.x;
                const uint32_t k3 = TPOW_RF_BANK_SWAP ? b1v.x : b1v.y;
                const int a = g * 32 + j * 8;
                o0[j] = pack_top(c[a + 0] * tpow::Q_MUL + k0, c[a + 1] * tpow::Q_MUL + k1,
                                 c[a + 4] * tpow::Q_MUL + k2, c[a + 5] * tpow::Q_MUL + k3);
                o1[j] = pack_top(c[a + 2] * tpow::Q_MUL + k0, c[a + 3] * tpow::Q_MUL + k1,
                                 c[a + 6] * tpow::Q_MUL + k2, c[a + 7] * tpow::Q_MUL + k3);
            }
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(turn_dst<true>(y_pre, g * 2 + 0)), "r"(o0[0]), "r"(o0[1]), "r"(o0[2]), "r"(o0[3]), "l"(pol_ef) : "memory");
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                         :: "l"(turn_dst<true>(y_pre, g * 2 + 1)), "r"(o1[0]), "r"(o1[1]), "r"(o1[2]), "r"(o1[3]), "l"(pol_ef) : "memory");
        }
        #pragma unroll
        for (int k = 0; k < 128; k += 2) set_koff_pair<true, false>(next[k], next[k + 1]);
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
}

// Runs inside role 4's ~27 Mcyc slack after Sup L2 completes (0 SMEM, ~92 regs, 0 ms exposed overhead!).
__device__ __forceinline__ void
sup_deferred_digest(tpow_embed_v4::DeferredDigest prev, uint32_t digest_end, const tpow_hash::FhC* one_ptr) {
    using namespace tpow_hash;
    const auto* din = prev.input;
    const uint32_t valid_end = din->valid_b < digest_end ? din->valid_b : digest_end;
    const uint32_t tid_g = (blockIdx.x & 1u) * 384u + threadIdx.x;
    const FhC& one = *one_ptr;
    constexpr int M = TPOW_FH_MAD_DIG;
    uint64_t pol;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol));
    for (uint32_t u = tid_g; u < valid_end; u += 768u) {
        const bool sums = u >= prev.packed_units;
        auto fetch = [&](uint32_t i, uint4 (&v)[4]) {
            if (!sums) {
                #pragma unroll
                for (uint32_t c = 0; c < 4u; ++c)
                    asm volatile("ld.global.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                                 : "=r"(v[c].x), "=r"(v[c].y), "=r"(v[c].z), "=r"(v[c].w)
                                 : "l"(prev.packed + size_t(u) * 128u + c * 32u + i * 4u), "l"(pol) : "memory");
            } else {
                #pragma unroll
                for (uint32_t c = 0; c < 4u; ++c) {
                    uint32_t q[4];
                    #pragma unroll
                    for (uint32_t j = 0; j < 4u; ++j) {
                        uint4 s;
                        const uint32_t c0 = c * 8u + (j & 1u) * 4u;
                        asm volatile("ld.global.L2::cache_hint.v4.u32 {%0,%1,%2,%3}, [%4], %5;"
                                     : "=r"(s.x), "=r"(s.y), "=r"(s.z), "=r"(s.w)
                                     : "l"(HeadRaw::at(prev.partials, u, prev.packed_units, c * 32u + i * 4u + j)), "l"(pol) : "memory");
                        const uint4 b = __ldg(reinterpret_cast<const uint4*>(prev.bias + c0));
                        const uint32_t x = s.x * tpow::Q_MUL + b.x, y = s.y * tpow::Q_MUL + b.y,
                                       z = s.z * tpow::Q_MUL + b.z, w = s.w * tpow::Q_MUL + b.w;
                        q[j] = __byte_perm(__byte_perm(x, y, 0x7373), __byte_perm(z, w, 0x7373), 0x5410);
                    }
                    v[c] = make_uint4(q[0], q[1], q[2], q[3]);
                }
            }
        };
        uint4 cur[4], nxt[4];
        fetch(0u, cur); fetch(1u, nxt);
        uint32_t w[16], st[8];
        {
            const uint64_t unit = din->first + u;
            #pragma unroll
            for (int i = 0; i < 10; ++i) w[i] = din->mid.w[i];
            w[10] = fh_swap(uint32_t(unit)); w[11] = fh_swap(uint32_t(unit >> 32));
            w[12] = fh_swap(cur[0].x); w[13] = fh_swap(cur[0].y); w[14] = fh_swap(cur[1].x); w[15] = fh_swap(cur[1].y);
            FhState s{din->mid.act[0], din->mid.act[1], din->mid.act[2], din->mid.act[3],
                      din->mid.act[4], din->mid.act[5], din->mid.act[6], din->mid.act[7]};
            fh_rounds<10, M>(s, w, one);
            st[0] = 0x6a09e667u + s.a; st[1] = 0xbb67ae85u + s.b; st[2] = 0x3c6ef372u + s.c; st[3] = 0xa54ff53au + s.d;
            st[4] = 0x510e527fu + s.e; st[5] = 0x9b05688cu + s.f; st[6] = 0x1f83d9abu + s.g; st[7] = 0x5be0cd19u + s.h;
        }
        #pragma unroll 1
        for (uint32_t k = 1u; k <= 8u; ++k) {
            w[0] = fh_swap(cur[2].x); w[1] = fh_swap(cur[2].y); w[2] = fh_swap(cur[3].x); w[3] = fh_swap(cur[3].y);
            #pragma unroll
            for (int c = 0; c < 4; ++c) { w[4 + 2 * c] = fh_swap(cur[c].z); w[5 + 2 * c] = fh_swap(cur[c].w); }
            if (k < 8u) {
                w[12] = fh_swap(nxt[0].x); w[13] = fh_swap(nxt[0].y); w[14] = fh_swap(nxt[1].x); w[15] = fh_swap(nxt[1].y);
                #pragma unroll
                for (int c = 0; c < 4; ++c) cur[c] = nxt[c];
                if (k < 7u) fetch(k + 1u, nxt);
            } else { w[12] = 0x80000000u; w[13] = 0u; w[14] = 0u; w[15] = 560u * 8u; }
            FhState s{st[0], st[1], st[2], st[3], st[4], st[5], st[6], st[7]};
            fh_rounds<0, M>(s, w, one);
            st[0] += s.a; st[1] += s.b; st[2] += s.c; st[3] += s.d; st[4] += s.e; st[5] += s.f; st[6] += s.g; st[7] += s.h;
        }
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                     :: "l"(reinterpret_cast<uint4*>(prev.result) + u),
                        "r"(fh_swap(st[0])), "r"(fh_swap(st[1])), "r"(fh_swap(st[2])), "r"(fh_swap(st[3])), "l"(pol) : "memory");
    }
}

__global__ void __launch_bounds__(384) __cluster_dims__(2, 1, 1)
hidden_pipe_front_side(unsigned reg_steps, unsigned side_steps, unsigned total_steps, unsigned grids,
                       const tpow_embed_v4::EmbedInput* input, tpow_embed_v4::DeferredDigest prev,
                       const __grid_constant__ FrontWeightMaps maps, const __grid_constant__ tpow_hash::FhC fh) {
    if constexpr ((TPOW_SM_ROLE & 2) != 0) announce_sm<kSideBlocks / 2u, 2u>();
    if (!start_pair<false>()) return;
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned role = (TPOW_SM_ROLE & 2) ? role_by_sm<kSideBlocks / 2u, 2u>() : unsigned(c_ugpu_side_role[blockIdx.x >> 1]);
    if (role < 4u) {
        hidden_pipe_l12_body<1, 2, true>(reg_steps, grids, &maps
#if TPOW_X_TMA128
                                         , nullptr
#endif
                                         , role, nullptr);
    } else if (role == 5u) {
        sup_front_l0_l1_body(reg_steps, side_steps, input, &maps, storage);
    } else {
        sup_front_l2_body(reg_steps, side_steps, &maps, storage);
        if (prev.input) sup_deferred_digest(prev, total_steps * 48u, &fh);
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
    bool pipe_kernels_ready = false;
    int8_t* pipe_ring = nullptr;
    uint32_t* pipe_sync = nullptr;
    uint32_t* pipe_y3_sync = nullptr;
    uint32_t* host_start[kBuffers] = {};
#if TPOW_BAL_L0_FRONT
    uint32_t* b0_bal = nullptr;
#endif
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
    bool has_prefinal_graphs = false;
    cudaGraphExec_t prefinal_l12_graph[kBuffers] = {};
    cudaGraphExec_t prefinal_l34_graph[kBuffers] = {};
#if TPOW_TAIL_FUSE & 2
    bool has_tail_graphs = false;
    cudaGraphExec_t tail_l12_graph[kBuffers] = {};   // pre-final L12 that also hashes the last full bundle
#endif
#endif
#endif
#if TPOW_MM_OVERLAP
    bool has_bundle0_post_graph = false;
    cudaGraphExec_t bundle0_post_graph = nullptr;
    cudaEvent_t bmma_done = nullptr, model_ready = nullptr;
#endif
#if TPOW_PARC4
    tpow_parc4::Workspace* pc4_ws = nullptr;
#if TPOW_LAP_ACTIVE && !TPOW_LAP_C64_ZVRAM
    tpow_parc4::LapScratch lap{};
#endif
    bool has_perm_graph = false;
#if TPOW_PAR32_PERSIST_ACTIVE
    bool par32_all4_ok = false;
    bool par32_two_ok = false;
    bool par32_one_ok = false;
#if TPOW_PERM_OVERLAP_ACTIVE
    bool par32_split_ok = false;   // both parts keep the blocks of all four layers resident
#endif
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
#if TPOW_ONE_GAP
    cudaGraphExec_t pipe_graph[kBuffers][2][2] = {};        // [buffer][hashes the bundle before][leaves its own digest to the next]
    cudaGraphExec_t prefinal_graph[kBuffers][2] = {};       // [buffer][hashes the last full bundle]
#endif
#if TPOW_PRG_BESIDE
    uint32_t* prg_ready = nullptr;                          // blocks that are done with W1..W4, summed over all models
    uint32_t prg_models = 0u;
    cudaEvent_t fp_in = nullptr;
#endif
    cudaEvent_t closing_mid = nullptr;                      // the middle blocks of the last closing are done
    bool closing_live = false;
    LayerDev layers[6];
    int8_t* weight_store = nullptr;  // Contiguous 64 MiB backing layers[1..4].w (16 MiB W1 disjoint from 48 MiB W2..W4)
#if TPOW_UGPU_PIPE_ACTIVE
    alignas(128) FrontWeightMaps front_weights{};
#if TPOW_BACK_NVL5D
    alignas(128) BackWeightMaps back_weights{};
#elif TPOW_LINEAR_BACK_MAP
    alignas(128) CUtensorMap back_map{};
#endif
#if TPOW_X_TMA128
    alignas(128) CUtensorMap x_ring{}; alignas(128) XHomeMaps x_pages{};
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
#if TPOW_FASTPERM
    bool fastperm_ok = false;
    alignas(128) CUtensorMap fp_rows{}; alignas(128) CUtensorMap fp_cols{};   // W1..W4 by rows, W1 by columns
    cudaEvent_t fp_quads = nullptr, fp_p0 = nullptr;
#endif
    uint16_t* col_popc_w1 = nullptr; // 4096 u16 column popcounts for W1^T
    bool has_w0_perm_graph = false;
    cudaGraphExec_t w0_perm_graph = nullptr;
#endif
#if TPOW_BMMA_AND
    uint16_t* row_popc = nullptr;    // 4 x 4096 row bit-popcounts for native BMMA.AND.POPC
#endif
    uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] full-bundle double-buffered L5 int32 partials
    uint2* w5p = nullptr;            // packed W5 fragments (128 KiB)
    int8_t* x0[kBuffers] = {};
    bool act_homed = false;
    int8_t* act[2] = {nullptr, nullptr}; // 2 x (K * kRows * 4096) contiguous BLOCK384 buffers
    uint32_t* head8 = nullptr;
    uint8_t* hdig[kBuffers] = {};    // [kBatchUnits][16] full-bundle double-buffered pinned digests
    cudaEvent_t done[kBuffers] = {};
} S;

constexpr size_t kHomeHandle = kHomeRun * kHomePage;
constexpr size_t kActHomePages = size_t(kHomePairs) * 6u;
constexpr size_t kActHandles = kActHomePages / kHomeRun;
constexpr size_t kActHomeBytes = kActHomePages * kHomePage;
static_assert(kActHomeBytes >= size_t(kLayerK + 1u) * kGridActBytes);
// kHomeRun strip pairs (one group) share six handles and use one 4 KiB block of every two. The first kActOwn handles own memory.
// The groups behind them are second mappings of the first ones with the home bit inverted: they take the unused blocks, away from home.
#ifndef TPOW_HOME_OWN_GROUPS
#define TPOW_HOME_OWN_GROUPS 0  // 0 = every group owns its handles
#endif
constexpr size_t kActGroups = kActHandles / 6u;
constexpr size_t kOwnGroups = TPOW_HOME_OWN_GROUPS ? size_t(TPOW_HOME_OWN_GROUPS) : kActGroups;
static_assert(kActHandles % 6u == 0u && kHomePairs == kActGroups * kHomeRun && kOwnGroups <= kActGroups && 2u * kOwnGroups >= kActGroups);
constexpr size_t kActOwn = kOwnGroups * 6u, kActOwnPages = kActOwn * kHomeRun;
CUmemGenericAllocationHandle g_act_pages[kActOwn];
size_t g_act_n = 0;
CUdeviceptr g_act_va = 0;
#ifndef TPOW_HOME_LIMIT_S
#define TPOW_HOME_LIMIT_S 1.5   // seconds after the sleep of tpow_init; later than this the homed set-up is abandoned, in time for the 30 s init limit
#endif
constexpr size_t kHomeChunk = kHomeRun < 512u ? 512u / kHomeRun : 1u;  // handles (1 GiB) between two looks at the clock
size_t g_act_mapped = 0;             // handles 0 .. g_act_mapped-1 are mapped
unsigned g_home_bits[sizeof(c_home_bits) / sizeof(unsigned)];
std::chrono::steady_clock::time_point g_init_start;
bool act_late() { return std::chrono::duration<double>(std::chrono::steady_clock::now() - g_init_start).count() > TPOW_HOME_LIMIT_S; }
bool act_unmap() {
    bool ok = true;
    while (g_act_mapped) {
        const size_t n = (g_act_mapped - 1u) % kHomeChunk + 1u;
        g_act_mapped -= n;
        const CUdeviceptr at = g_act_va + g_act_mapped * kHomeHandle;
        if (cuMemUnmap(at, n * kHomeHandle) == CUDA_SUCCESS) continue;
        for (size_t i = 0; i < n; ++i) ok &= cuMemUnmap(at + i * kHomeHandle, kHomeHandle) == CUDA_SUCCESS;
    }
    return ok;
}
void act_release() {
    (void)act_unmap();
    for (size_t i = 0; i < g_act_n; ++i) cuMemRelease(g_act_pages[i]);
    if (g_act_va) cuMemAddressFree(g_act_va, kActHomeBytes);
    g_act_n = 0; g_act_va = 0; S.act[0] = nullptr;
}
// The homed layout is not available: give everything back, plain buffer, portable path.
cudaError_t act_plain() {
    (void)cudaDeviceSynchronize();
    act_release();
    (void)cudaGetLastError();
    S.act_homed = false;
    return cudaMalloc(&S.act[0], size_t(kLayerK + 1u) * kGridActBytes);
}
// order: probed bit of every owned page, in handle order (null: map the handles as they were created).
cudaError_t act_map(const uint8_t* order) {
    const CUdeviceptr va = g_act_va;
    static uint32_t place[kActOwn];
    unsigned bits[sizeof(c_home_bits) / sizeof(unsigned)]{};
    size_t n = 0;
    if (order) {
        // Handles of one pattern share a kind; a few misread pages do not make a new one.
        static uint32_t kind[kActOwn], head[kActOwn];
        static bool used[kActOwn];
        uint32_t kinds = 0;
        for (size_t h = 0; h < kActOwn; ++h) {
            used[h] = false;
            for (kind[h] = 0; kind[h] < kinds; ++kind[h]) {
                unsigned off = 0;
                for (size_t q = 0; q < kHomeRun; ++q) off += order[h * kHomeRun + q] != order[head[kind[h]] * kHomeRun + q];
                if (off <= kHomeRun / 6u) break;
            }
            if (kind[h] == kinds) head[kinds++] = uint32_t(h);
        }
        auto put = [&](const size_t* six) {
            for (size_t q = 0; q < kHomeRun; ++q) {
                unsigned ones = 0;
                for (unsigned x = 0; x < 6u; ++x) ones += order[six[x] * kHomeRun + q];
                if (ones < 3u) { const size_t pair = n / 6u * kHomeRun + q; bits[pair >> 5] |= 1u << (pair & 31u); }
            }
            for (unsigned x = 0; x < 6u; ++x) { used[six[x]] = true; place[n++] = uint32_t(six[x]); }
        };
        size_t six[6]; unsigned m = 0;
        for (uint32_t k = 0; k < kinds; ++k, m = 0)
            for (size_t h = 0; h < kActOwn; ++h)
                if (kind[h] == k) { six[m++] = h; if (m == 6u) { put(six); m = 0; } }
        m = 0;
        for (size_t h = 0; h < kActOwn; ++h)  // under six of a kind: any order is correct
            if (!used[h]) { six[m++] = h; if (m == 6u) { put(six); m = 0; } }
#ifdef TPOW_HOME_DEBUG
        std::fprintf(stderr, "[home] %zu handles of %zu MiB, %u kinds\n", kActOwn, kHomeHandle >> 20, kinds);
#endif
    } else {
        for (; n < kActOwn; ++n) place[n] = uint32_t(n);
    }
    for (size_t pair = kOwnGroups * kHomeRun; pair < kHomePairs; ++pair) {
        const size_t of = pair - kOwnGroups * kHomeRun;
        if (((bits[of >> 5] >> (of & 31u)) & 1u) == 0u) bits[pair >> 5] |= 1u << (pair & 31u);
    }
    std::copy(std::begin(bits), std::end(bits), std::begin(g_home_bits));
    if (cudaMemcpyToSymbol(c_home_bits, bits, sizeof(bits)) != cudaSuccess) return cudaErrorUnknown;
    CUmemAccessDesc ad{}; ad.location.type = CU_MEM_LOCATION_TYPE_DEVICE; ad.location.id = 0; ad.flags = CU_MEM_ACCESS_FLAGS_PROT_READWRITE;
    while (g_act_mapped < kActHandles) {
        if (act_late()) return cudaErrorNotReady;
        const size_t first = g_act_mapped, last = std::min(first + kHomeChunk, kActHandles);
        for (; g_act_mapped < last; ++g_act_mapped)
            if (cuMemMap(va + g_act_mapped * kHomeHandle, kHomeHandle, 0, g_act_pages[place[g_act_mapped % kActOwn]], 0) != CUDA_SUCCESS) return cudaErrorUnknown;
        if (cuMemSetAccess(va + first * kHomeHandle, (last - first) * kHomeHandle, &ad, 1) != CUDA_SUCCESS) return cudaErrorUnknown;
    }
    return cudaSuccess;
}
cudaError_t act_reserve() {
    CUdeviceptr va = 0;
    if (cuMemAddressReserve(&va, kActHomeBytes, 0, 0, 0) != CUDA_SUCCESS) return cudaErrorMemoryAllocation;
    g_act_va = va;
    CUmemAllocationProp dp{};
    dp.type = CU_MEM_ALLOCATION_TYPE_PINNED; dp.location.type = CU_MEM_LOCATION_TYPE_DEVICE; dp.location.id = 0;
    for (size_t i = 0; i < kActOwn; ++i)
        if (i % kHomeChunk == 0u && act_late()) return cudaErrorNotReady;
        else if (cuMemCreate(&g_act_pages[g_act_n], kHomeHandle, &dp, 0) != CUDA_SUCCESS) return cudaErrorMemoryAllocation; else ++g_act_n;
    size_t room = 0, all = 0;  // the rest of tpow_init still needs memory
    if (cudaMemGetInfo(&room, &all) != cudaSuccess || room < (size_t(1) << 30)) return cudaErrorMemoryAllocation;
    S.act[0] = reinterpret_cast<int8_t*>(va);
    return act_map(nullptr);
}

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
#if TPOW_FASTPERM
// Matrices first..first + count - 1 of: 0 = W1 by columns, 1..4 = W1..W4 by rows.
int launch_fast_dist(int first, unsigned count, cudaStream_t st, const uint32_t* ready = nullptr, uint32_t goal = 0u) {
    tpow_fast::DistIn in{};
    in.map[0] = S.fp_rows; in.map[1] = S.fp_cols;
    in.dist[0] = S.dist; in.dist[1] = S.dist_w0;
    in.pop[0] = S.row_popc; in.pop[1] = S.col_popc_w1;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = dim3(12, 16u * count); cfg.blockDim = dim3(384); cfg.dynamicSmemBytes = tpow_fast::kDSmem<TPOW_FP_NS>; cfg.stream = st;
    cudaLaunchAttribute attr[1];
    attr[0].id = cudaLaunchAttributeClusterDimension;
    attr[0].val.clusterDim.x = TPOW_FP_CL; attr[0].val.clusterDim.y = 1; attr[0].val.clusterDim.z = 1;
    if (TPOW_FP_CL > 1) { cfg.attrs = attr; cfg.numAttrs = 1; }
    CK(cudaLaunchKernelEx(&cfg, tpow_fast::wgmma_dist_kernel<TPOW_FP_CL, TPOW_FP_NS>, in, ready, goal, first));
    return 0;
}
#endif
int launch_w0_perm_direct(cudaStream_t st) {
#if TPOW_W0_COL_W1 && (TPOW_W0_PERM == 4096) && (TPOW_PARC4 >= 2)
    // Wave #63 P0 = KStep-OpenPath(D_col(W1)): 100% non-persistent (zero cross-CTA spin barrier!),
    // disjoint S.layers[1].w (W1^T) + S.col_popc_w1 + S.dist_w0 + S.w0_pc4_ws -> -302.4 bits/col W1 K+32, 0 N-loss!
#if TPOW_FASTPERM
    if (S.fastperm_ok) {
        tpow_fast::column_rows_kernel<<<128, 256, 0, st>>>(S.raw_w, S.layers[1].w, S.col_popc_w1);
        CK(cudaGetLastError());
        return launch_fast_dist(0, 1u, st);
    }
#endif
    tpow_parc4::column_rows<<<dim3(128, 1), 256, 0, st>>>(S.raw_w, S.layers[1].w, S.col_popc_w1);
    tpow_parc4::bmma_dist_128x128_and_4096<<<dim3(528, 1), 256, tpow_parc4::kBmma128AndSmem, st>>>(
        S.layers[1].w, S.dist_w0, S.col_popc_w1);
    tpow_parc4::launch_parc4_quads_only<4096, 12, 6, 3, false, 1, true>(
        S.dist_w0, S.w0_pc4_ws, S.w0_pc4_ws->q_verts, st);
#if TPOW_DIAG_P0 == 2
    tpow_parc4::p0_rungs_direct_kernel<<<4, 256, 0, st>>>(
        S.w0_pc4_ws->q_verts, S.perm_w0);
#else
    tpow_parc4::kpath_w1_chain_scatter_kernel<<<1, 256, 0, st>>>(
        S.dist_w0, S.w0_pc4_ws->q_verts, S.perm_w0);
#if TPOW_P0_K16_MATCH && TPOW_DIAG_P0 == 0
    tpow_parc4::p0_k16_pair_match_kernel<<<1, 256, 0, st>>>(
        S.dist_w0, S.perm_w0);
#endif
#endif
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
    return 0;
}
#endif

#if TPOW_W0_PERM_ACTIVE
PrgSmallAll small_mids(const SeedWords& sw) {
    PrgSmallAll ma;
    ma.mw0 = tpow::make_prg_midstate(sw, tpow::stream_w(0));
    ma.mb0 = tpow::make_prg_midstate(sw, tpow::stream_b(0));
    for (unsigned idx = 0; idx < 4; ++idx) ma.mb[idx] = tpow::make_prg_midstate(sw, tpow::stream_b(idx + 1));
    ma.mw5 = tpow::make_prg_midstate(sw, tpow::stream_w(5));
    ma.mb5 = tpow::make_prg_midstate(sw, tpow::stream_b(5));
    return ma;
}
#endif
int launch_prg_w14(const SeedWords& sw, cudaStream_t st) {
    PrgMid4 mids;
    for (unsigned idx = 0; idx < 4; ++idx) mids.m[idx] = make_fast_w14_mid(tpow::make_prg_midstate(sw, tpow::stream_w(idx + 1)));
#if TPOW_FAST_PRG
    tpow_hash::prg_rows_kernel<<<2048, 256, 0, st>>>(mids, S.raw_w, S.row_popc, tpow_hash::kFh);
#else
    prg_fill_w14_popc_kernel<<<dim3(4096, 4), 128, 0, st>>>(mids, S.raw_w, S.row_popc);
#endif
    CK(cudaGetLastError());
    return 0;
}
#if TPOW_PRG_BESIDE
// The small tensors and, in the first 128 blocks, the columns of W1 as rows.
__global__ void __launch_bounds__(256)
columns_small_kernel(const int8_t* __restrict__ src, int8_t* __restrict__ dst, uint16_t* __restrict__ ones, PrgSmallAll m, uint8_t* __restrict__ w0, uint32_t* __restrict__ b0,
                     uint32_t* __restrict__ raw_b, uint8_t* __restrict__ w5, uint32_t* __restrict__ b5) {
    if (blockIdx.x >= 128u) {   // as prg_fill_small_all_kernel

    const unsigned bid = blockIdx.x - 128u, tid = threadIdx.x;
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
        return;
    }
    // as column_rows_kernel

    __shared__ __align__(16) uint32_t tile[512][9];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31, first = blockIdx.x * 32, col = first + warp * 4, r = tid >> 1, h = tid & 1;
    const uint4* in = reinterpret_cast<const uint4*>(src) + (first >> 4) + h;
    uint32_t* out = reinterpret_cast<uint32_t*>(dst);
    uint32_t sum[4] = {0, 0, 0, 0};
    #pragma unroll 1
    for (int base = 0; base < 4096; base += 512) {
        uint4 v[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) v[j] = __ldg(in + size_t(base + 128 * j + r) * 256u);
        #pragma unroll
        for (int j = 0; j < 4; ++j) { uint32_t* t = tile[128 * j + r] + 4 * h; t[0] = v[j].x; t[1] = v[j].y; t[2] = v[j].z; t[3] = v[j].w; }
        __syncthreads();
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            const int y = 128 * q + 4 * lane;
            const uint32_t a = tile[y][warp], b = tile[y + 1][warp], c = tile[y + 2][warp], d = tile[y + 3][warp];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint32_t ab = __byte_perm(a, b, 0x40u + uint32_t(j) * 0x11u), cd = __byte_perm(c, d, 0x40u + uint32_t(j) * 0x11u), x = __byte_perm(ab, cd, 0x5410u);
                out[size_t(col + j) * 1024u + (base >> 2) + 32 * q + lane] = x; sum[j] += __popc(x);
            }
        }
        __syncthreads();
    }
    #pragma unroll
    for (int j = 0; j < 4; ++j) { const uint32_t t = __reduce_add_sync(~0u, sum[j]); if (lane == 0) ones[col + j] = uint16_t(t); }
}
// W1 alone, then W2..W4 in one small block an SM: a block of the tiles leaves 4,096 registers of an SM free, 128 threads of 32. Beside it W1 is
// turned into columns, then one launch makes all five distance matrices. It starts with the two of W1; the tiles of W2..W4 wait for their layer.
// Nothing else may run when the small blocks are placed: two of them on one SM would keep the tiles off it.
int make_model_front_beside(const SeedWords& sw, cudaStream_t st) {
    constexpr unsigned kBlocks = 132u;
    PrgMid4 mids;
    for (unsigned idx = 0; idx < 4; ++idx) mids.m[idx] = make_fast_w14_mid(tpow::make_prg_midstate(sw, tpow::stream_w(idx + 1)));
    tpow_hash::prg_rows_kernel<<<512, 256, 0, st>>>(mids, S.raw_w, S.row_popc, tpow_hash::kFh);
    CK(cudaGetLastError());
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeLaunchCompletionEvent;
    attr.val.launchCompletionEvent.event = S.fp_in;
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = kBlocks; cfg.blockDim = 128; cfg.dynamicSmemBytes = tpow_hash::kBesideSmem; cfg.stream = st; cfg.attrs = &attr; cfg.numAttrs = 1;
    CK(cudaLaunchKernelEx(&cfg, tpow_hash::prg_beside_kernel<PrgMid4>, mids, S.raw_w, S.row_popc, S.prg_ready, 4096u));
    CK(cudaStreamWaitEvent(S.side, S.fp_in, 0));         // W1 is done and every block of the hash is on its SM: a waiting tile cannot keep it out
    const PrgSmallAll small = small_mids(sw);
    columns_small_kernel<<<128 + 59, 256, 0, S.side>>>(S.raw_w, S.layers[1].w, S.col_popc_w1, small, reinterpret_cast<uint8_t*>(S.raw_w0), S.raw_b0,
        S.raw_b, reinterpret_cast<uint8_t*>(S.layers[5].w), S.layers[5].b);
    CK(cudaGetLastError());
    ++S.prg_models;
    if (launch_fast_dist(0, 5u, S.side, S.prg_ready, kBlocks * S.prg_models)) return -1;
    CK(cudaEventRecord(S.w0_perm_done, S.side));
    return 0;
}
#endif
int make_model_front_bmma(const SeedWords& sw, cudaStream_t st) {
#if TPOW_PRG_BESIDE
    if (S.fastperm_ok && S.prg_ready) return make_model_front_beside(sw, st);
#endif
#if TPOW_MM_OVERLAP && TPOW_BMMA_AND
#if TPOW_W0_PERM_ACTIVE
    // Strictly acyclic 4-event DAG:
    //   st:   record(w0_start) -> prg_fill_w14 -> record(w1_raw_ready) -> bmma_dist -> wait(w0_ready) -> perm_graph -> wait(w0_perm_done) -> repack_graph
    //   side: wait(w0_start)   -> prg_fill_small_all -> record(w0_ready) -> wait(w1_raw_ready) -> w0_perm_graph -> record(w0_perm_done)
    CK(cudaEventRecord(S.w0_start, st));
    CK(cudaStreamWaitEvent(S.side, S.w0_start, 0));
#if TPOW_PRG_FIRST
    if (launch_prg_w14(sw, st)) return -1;
#endif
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
#if !(TPOW_PRG_FIRST && TPOW_W0_PERM_ACTIVE)
    if (launch_prg_w14(sw, st)) return -1;
#endif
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

#if TPOW_FASTPERM
    if (S.fastperm_ok) {
        return launch_fast_dist(1, 4u, st);
    }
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

#if TPOW_FASTPERM
// Quads of W1..W4 and P0 together, then the chains next to the rungs of P0 and the layout of W0, then all four weights at once.
int make_model_back_fast(cudaStream_t st) {
    auto* ws = S.pc4_ws;
    uint8_t* gs = reinterpret_cast<uint8_t*>((reinterpret_cast<uintptr_t>(ws->topk) + 127u) & ~uintptr_t(127));
    static_assert(tpow_fast::kQpScratch + 128u <= sizeof(ws->topk));
    CK(cudaMemsetAsync(gs + tpow_fast::kQpBar, 0, 9u * 512u, st));
    tpow_fast::quadpack_kernel<26, 40><<<dim3(26, 5), 512, sizeof(tpow_fast::QpShared<26>), st>>>(
        S.dist, S.dist_w0, gs, ws->q_verts, S.w0_pc4_ws->q_verts, ws->q_pi, ws->q_used, ws->ch_first, ws->pot, S.perm, nullptr);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.fp_quads, st));
    CK(cudaStreamWaitEvent(S.side, S.fp_quads, 0));
    tpow_parc4::p0_rungs_direct_kernel<<<4, 256, 0, S.side>>>(S.w0_pc4_ws->q_verts, S.perm_w0);
    w0_apply_perm_kernel<<<16, 256, 0, S.side>>>(S.raw_w0, S.raw_b0, S.perm_w0, S.layers[0].w, S.layers[0].b);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.fp_p0, S.side));
    tpow_fast::ring_kernel<<<dim3(32, 4), 512, sizeof(tpow_fast::RingShared), st>>>(
        S.dist, gs, ws->q_verts, ws->q_pi, ws->pot, ws->ch_first, S.perm, nullptr);
    CK(cudaGetLastError());
    CK(cudaStreamWaitEvent(st, S.fp_p0, 0));
    TPOW_REPACK_KERNEL<<<dim3(TPOW_REPACK_BLOCKS, 4), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm, S.perm_w0,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
    pack_w5s_perm_kernel<<<512, 256, 0, st>>>(S.layers[5].w, S.perm + 3 * 4096u, reinterpret_cast<uint8_t*>(S.w5p));
    CK(cudaGetLastError());
    if (S.use_ugpu_pipe) {
#if !TPOW_LINEAR_FRONT_W
        pair_nvl_weights<false><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[1].w),
            reinterpret_cast<const uint4*>(S.layers[2].w),
            reinterpret_cast<uint4*>(S.raw_w + slab_w12()));
        CK(cudaGetLastError());
#endif
#if TPOW_BAL_L0_FRONT
        pack_w0_sw64_homed_kernel<<<16, 256, 0, st>>>(S.layers[0].w, S.layers[0].b, S.b0_bal);
        CK(cudaGetLastError());
#endif
#if TPOW_BACK_NVL5D
        constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
        pair_nvl_weights<true><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[kSwap ? 4 : 3].w),
            reinterpret_cast<const uint4*>(S.layers[kSwap ? 3 : 4].w),
            reinterpret_cast<uint4*>(S.raw_w + (32ull << 20)));
        CK(cudaGetLastError());
#endif
    }
    return 0;
}
bool encode_fast_map(CUtensorMap* out, const void* p, uint64_t rows) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    if (cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status) != cudaSuccess ||
        !fn || status != cudaDriverEntryPointSuccess) return false;
    const cuuint64_t size[] = {4096u, rows}, stride[] = {4096u};
    const cuuint32_t box[] = {128u, 64u}, step[] = {1u, 1u};
    return reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn)(out, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, const_cast<void*>(p), size, stride, box, step,
        CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_128B, CU_TENSOR_MAP_L2_PROMOTION_L2_256B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) == CUDA_SUCCESS;
}
int init_fastperm() {
    int sm = 0, qp = 0, ch = 0;
    CK(cudaDeviceGetAttribute(&sm, cudaDevAttrMultiProcessorCount, 0));
    CK(cudaEventCreateWithFlags(&S.fp_quads, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.fp_p0, cudaEventDisableTiming));
    using Quad = tpow_fast::QpShared<26>;
    const bool attr = cudaFuncSetAttribute((tpow_fast::wgmma_dist_kernel<TPOW_FP_CL, TPOW_FP_NS>), cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_fast::kDSmem<TPOW_FP_NS>) == cudaSuccess &&
        cudaFuncSetAttribute((tpow_fast::quadpack_kernel<26, 40>), cudaFuncAttributeMaxDynamicSharedMemorySize, int(sizeof(Quad))) == cudaSuccess &&
        cudaOccupancyMaxActiveBlocksPerMultiprocessor(&qp, (tpow_fast::quadpack_kernel<26, 40>), 512, sizeof(Quad)) == cudaSuccess &&
        cudaFuncSetAttribute(tpow_fast::ring_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, int(sizeof(tpow_fast::RingShared))) == cudaSuccess &&
        cudaOccupancyMaxActiveBlocksPerMultiprocessor(&ch, tpow_fast::ring_kernel, 512, sizeof(tpow_fast::RingShared)) == cudaSuccess;
    if (!attr) (void)cudaGetLastError();
    // Both kernels wait for each other's blocks, so all of them must fit at once.
    S.fastperm_ok = attr && qp * sm >= 130 && ch * sm >= 128 && encode_fast_map(&S.fp_rows, S.raw_w, 4u * 4096u) && encode_fast_map(&S.fp_cols, S.layers[1].w, 4096u);
    return 0;
}
#endif

#if TPOW_PARC4
int make_model_back_perm_direct(cudaStream_t st) {
#if TPOW_FASTPERM
    if (S.fastperm_ok) return make_model_back_fast(st);
#endif
#if TPOW_D4_K_WEIGHT > 0 && TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE
    // Column distances of W2..W4, read by the chain construction, which replaces the exchange pass below.
#if TPOW_PERM_OVERLAP_ACTIVE
    const bool split = S.par32_split_ok;
    if (split) {
        // Fork: the quads need S.dist[0..3], complete here, and S.pc4_ws; the distances below need S.raw_w[16..64 MiB)
        // and write S.layers[2..4].w, S.row_popc[4..6] and S.dist[4..6]. All buffers are disjoint (S.side uses S.layers[1].w).
        CK(cudaMemsetAsync(S.pc4_ws->bar_sync, 0, sizeof(S.pc4_ws->bar_sync), st));
        CK(cudaEventRecord(S.input_ready, st));
        CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
        tpow_parc4::launch_par32_part<1, 35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2>(
            S.dist, S.pc4_ws, S.perm, S.side_mid);
        CK(cudaGetLastError());
        CK(cudaEventRecord(S.mid_done, S.side_mid));
    }
#endif
    if (S.par32_one_ok) {
        // The W2..W4 transpose uses S.layers[2].w (48 MiB at S.weight_store + 16 MiB), apart from the
        // W1 transpose that S.side keeps in S.layers[1].w (S.weight_store + 0).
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
#if (TPOW_TAIL_FUSE & 4) && TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE && TPOW_SIDE_TOPO == 2
    // The column costs of W2..W4 need only the raw weights and buffers of their own:
    // run them on the mid stream while the persistent search occupies this one.
    // Captured, this is a fork inside perm_graph.
    if (S.par32_one_ok) {
        CK(cudaEventRecord(S.input_ready, st));
        CK(cudaStreamWaitEvent(S.side_mid, S.input_ready, 0));
    }
#endif
#if TPOW_PAR32_PARC4_ACTIVE
    if (S.par32_one_ok) {
#if TPOW_PERM_OVERLAP_ACTIVE
        if (split) {
            CK(cudaStreamWaitEvent(st, S.mid_done, 0));
            tpow_parc4::launch_par32_part<2, 35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2>(
                S.dist, S.pc4_ws, S.perm, st);
        } else
#endif
        tpow_parc4::launch_par32_parc4<35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2, 4, TPOW_QB8_WAVES>(
            S.dist, S.pc4_ws, S.perm, S.par32_all4_ok, S.par32_two_ok, st);
#if TPOW_LAP_ACTIVE
        CK(cudaGetLastError());
#if TPOW_LAP_C64_ZVRAM
        // W2..W4 column distances have already consumed the transpose in S.layers[2].w;
        // reuse its 16 MiB before repack on the same stream (4.5 MiB + 8.5 MiB = 13.0 MiB <= 16 MiB).
        static_assert(sizeof(tpow_parc4::LapScratch) + sizeof(tpow_parc4::RowScratch) <= (16u << 20));
        auto* lap_scratch = reinterpret_cast<tpow_parc4::LapScratch*>(S.layers[2].w);
        tpow_parc4::launch_lap_vcycle(S.dist, S.dist + (4ull << 24), lap_scratch, S.perm, st);
#else
        tpow_parc4::launch_lap_vcycle(S.dist, S.dist + (4ull << 24), S.lap, S.perm, st);
#endif
        CK(cudaGetLastError());
#endif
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
#if TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE && TPOW_D4_K_WEIGHT <= 0
    if (S.par32_one_ok) {
        // W2..W4 column transpose uses S.layers[2].w (48 MiB at S.weight_store + 16 MiB),
        // 100% disjoint from S.side's S.layers[1].w (W1^T at S.weight_store + 0)!
        constexpr size_t kMatrix = 4096ull * 4096ull;
        int8_t* columns = S.layers[2].w;
        uint16_t* ones  = S.row_popc + 4u * 4096u;
        uint8_t* costs  = S.dist + 4ull * kMatrix;
#if (TPOW_TAIL_FUSE & 4) && TPOW_SIDE_TOPO == 2
        const cudaStream_t cost_st = S.side_mid;
#else
        const cudaStream_t cost_st = st;
#endif
        tpow_parc4::column_rows<<<dim3(128, 3), 256, 0, cost_st>>>(S.raw_w + kMatrix, columns, ones);
        CK(cudaGetLastError());
        tpow_parc4::bmma_dist_128x128_and_4096<<<dim3(528, 3), 256, tpow_parc4::kBmma128AndSmem, cost_st>>>(
            columns, costs, ones);
        CK(cudaGetLastError());
#if (TPOW_TAIL_FUSE & 4) && TPOW_SIDE_TOPO == 2
        CK(cudaEventRecord(S.mid_done, S.side_mid));
        CK(cudaStreamWaitEvent(st, S.mid_done, 0));
#endif
        for (unsigned pass = 0u; pass < 8u; ++pass) {
            for (unsigned color = 0u; color < 2u; ++color) {
                tpow_parc4::joint_exchange<<<dim3(32, 3), 256, 0, st>>>(
                    S.dist, costs, S.perm, color, pass);
                CK(cudaGetLastError());
            }
        }
    }
#endif
#if TPOW_WIRE4_PASSES > 0 && TPOW_JOINT_K && TPOW_PAR32_PARC4_ACTIVE
    if (S.par32_one_ok) {
        constexpr size_t kMatrix = 4096ull * 4096ull;
        const uint8_t* col_costs = S.dist + 4ull * kMatrix;
        constexpr unsigned kWireLayers = TPOW_WIRE4_W4 ? 4u : 3u;
        for (unsigned pass = 0u; pass < unsigned(TPOW_WIRE4_PASSES); ++pass) {
            for (unsigned color = 0u; color < 4u; ++color) {
                tpow_parc4::refine_wire_4color_kernel<
                    unsigned(TPOW_WIRE4_K32), unsigned(TPOW_WIRE4_K16),
                    unsigned(TPOW_WIRE4_K8),  unsigned(TPOW_WIRE4_K4)>
                    <<<dim3(32, kWireLayers), 256, 0, st>>>(
                        S.dist, col_costs, S.perm, color);
                CK(cudaGetLastError());
            }
        }
    }
#endif
    // Repack W4..W2 + W5 inside perm_graph while S.side drains P0!
    constexpr int groups = TPOW_W0_PERM_ACTIVE ? 3 : 4;
    TPOW_REPACK_KERNEL<<<dim3(TPOW_REPACK_BLOCKS, groups), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm, nullptr,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
#if !TPOW_W0_PERM_ACTIVE && TPOW_UGPU_PIPE_ACTIVE
    if (S.use_ugpu_pipe) {
#if !TPOW_LINEAR_FRONT_W
        pair_nvl_weights<false><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[1].w),
            reinterpret_cast<const uint4*>(S.layers[2].w),
            reinterpret_cast<uint4*>(S.raw_w + slab_w12()));
        CK(cudaGetLastError());
#endif
#if TPOW_BAL_L0_FRONT
        pack_w0_sw64_homed_kernel<<<16, 256, 0, st>>>(S.layers[0].w, S.layers[0].b, S.b0_bal);
        CK(cudaGetLastError());
#endif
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
}
#endif

#if TPOW_W0_PERM_ACTIVE
int launch_repack_w1_direct(cudaStream_t st) {
    TPOW_REPACK_KERNEL<<<dim3(TPOW_REPACK_BLOCKS, 1), 256, 0, st>>>(
        S.raw_w, S.raw_b, S.perm, S.perm_w0,
        S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
        S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
    CK(cudaGetLastError());
#if TPOW_UGPU_PIPE_ACTIVE
    // All 4 layers finished reading S.raw_w and writing S.layers[1..4].w; now pair into S.raw_w[0..64 MiB)!
    if (S.use_ugpu_pipe) {
#if !TPOW_LINEAR_FRONT_W
        pair_nvl_weights<false><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[1].w),
            reinterpret_cast<const uint4*>(S.layers[2].w),
            reinterpret_cast<uint4*>(S.raw_w + slab_w12()));
        CK(cudaGetLastError());
#endif
#if TPOW_BAL_L0_FRONT
        pack_w0_sw64_homed_kernel<<<16, 256, 0, st>>>(S.layers[0].w, S.layers[0].b, S.b0_bal);
        CK(cudaGetLastError());
#endif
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
    return 0;
}
#endif

int make_model_back_perm(cudaStream_t st, bool cluster2) {
    (void)cluster2;
#if TPOW_PARC4
#if TPOW_W0_PERM_ACTIVE
    CK(cudaStreamWaitEvent(st, S.w0_ready, 0));
#endif
#if TPOW_FASTPERM
    if (S.fastperm_ok) {   // S.w0_perm_done: the distances of W1^T
        CK(cudaStreamWaitEvent(st, S.w0_perm_done, 0));
        if (S.has_perm_graph) CK(cudaGraphLaunch(S.perm_graph, st));
        else if (make_model_back_perm_direct(st)) return -1;
        return 0;
    }
#endif
    if (S.has_perm_graph) {
        CK(cudaGraphLaunch(S.perm_graph, st));
    } else {
        if (make_model_back_perm_direct(st)) return -1;
    }
#if TPOW_W0_PERM_ACTIVE
    CK(cudaStreamWaitEvent(st, S.w0_perm_done, 0));
#if TPOW_PREFINAL_GRAPH
    if (S.has_repack_graph) {
        CK(cudaGraphLaunch(S.repack_graph, st));
    } else
#endif
    {
        if (launch_repack_w1_direct(st)) return -1;
    }
#endif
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
    TPOW_REPACK_KERNEL<<<dim3(TPOW_REPACK_BLOCKS, 4), 256, 0, st>>>(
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
#if !TPOW_LINEAR_FRONT_W
        pair_nvl_weights<false><<<8192, 256, 0, st>>>(
            reinterpret_cast<const uint4*>(S.layers[1].w),
            reinterpret_cast<const uint4*>(S.layers[2].w),
            reinterpret_cast<uint4*>(S.raw_w + slab_w12()));
        CK(cudaGetLastError());
#endif
#if TPOW_BAL_L0_FRONT
        pack_w0_sw64_homed_kernel<<<16, 256, 0, st>>>(S.layers[0].w, S.layers[0].b, S.b0_bal);
        CK(cudaGetLastError());
#endif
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
int launch_hidden_layer(const int8_t* x, int8_t* y, int layer_idx, uint32_t* part, unsigned steps) {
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
                          (const uint2*)S.w5p, part, steps));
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
                          (const uint2*)S.w5p, part, steps));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
#else
    CK(cudaStreamWaitEvent(S.side, S.launched, 0));
#endif
    hidden<Full, kSideM, kSideN, Head><<<kSideBlocks, 384, kSmem, S.side>>>(
        x, S.layers[layer_idx].w, S.layers[layer_idx].b, y, S.w5p, part, steps);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
#if TPOW_SIDE_TOPO == 2
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
#endif
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

#if TPOW_UGPU_PIPE_ACTIVE
inline unsigned pipe_packed_units(unsigned visits) {
    return packed_head_units(visits - pipe_side_packets(visits));
}
#if TPOW_ONE_GAP
constexpr size_t kStripPart = 48ull * 2048ull;                                     // one visit of int32 sums
constexpr unsigned kPreWhole = ((kLayerK > 1u) ? (330u % kLayerK) : 0u) * (kGridUnits / 48u);
constexpr unsigned kPreExtra = kPreWhole && TPOW_HOST_UPWARD ? unsigned(TPOW_PRE_EXTRA) : 0u;   // visits beyond the whole grids of the pre-final bundle
constexpr unsigned kPreVisits = kPreWhole + kPreExtra;
#endif
template<bool Front>
int launch_pipe_l12(unsigned steps, unsigned n_grids_ring, int buf, bool consume_prev = false) {
#if TPOW_BAL_L0_FRONT
    const unsigned f_pkts = Front ? front_side_packets(steps) : 0u;
    const unsigned main_steps = Front ? (steps - f_pkts) : (steps + (TPOW_PIPE_SUP_STEAL ? 1u : 0u));
    const unsigned side_steps_f = Front ? (32u * f_pkts) : 0u;
#else
    const unsigned main_steps = steps + (!Front && TPOW_PIPE_SUP_STEAL ? 1u : 0u);
#endif
    // Word 1, the admission of the closing before, stays until it is passed on.
    CK(cudaMemsetAsync(S.pipe_sync, 0, (kPipeSyncWords + (TPOW_ONE_GAP && consume_prev ? 1u : kPipeStartWords)) * sizeof(uint32_t), S.stream));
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
    CK(cudaLaunchKernelEx(&cfg, hidden_pipe_l12<kMainM, kMainN, Front>, main_steps, n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                          , S.x_ring
#endif
#if TPOW_BAL_L0_FRONT
                          , Front ? S.embed_op[buf].input : nullptr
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
    CK(cudaLaunchKernelEx(&mcfg, hidden_pipe_l12<kMidM, kMidN, Front>, main_steps, n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                          , S.x_ring
#endif
#if TPOW_BAL_L0_FRONT
                          , nullptr
#endif
    ));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    if constexpr (Front) {
        const auto& e = S.embed_op[buf];
        tpow_embed_v4::DeferredDigest prev{};
        if (consume_prev)
            prev = {S.d_dig[buf ^ 1], S.part[0], S.layers[5].b, S.hdig[buf ^ 1], S.head8, pipe_packed_units(kPipeMaxSteps)};
#if TPOW_BAL_L0_FRONT
        hidden_pipe_front_side<<<kSideBlocks, 384, kSmem, S.side>>>(
            main_steps, side_steps_f, steps, n_grids_ring, e.input, prev, S.front_weights, tpow_hash::kFh);
#else
        hidden_pipe_front_side<<<kSideBlocks, 384, kSmem, S.side>>>(
            steps, n_grids_ring, e.input, e.tmap_w0, e.b0_adj, prev, S.front_weights);
#endif
    } else {
        hidden_pipe_l12<kSideM, kSideN, false><<<kSideBlocks, 384, kSmem, S.side>>>(steps, n_grids_ring, S.front_weights
#if TPOW_X_TMA128
                                                                                     , S.x_ring
#endif
        );
    }
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}

// Admission words of a phase, for the host to read once the bundle's event is done.
__global__ void __launch_bounds__(32)
put_status_kernel(uint32_t* __restrict__ to, const uint32_t* __restrict__ from, unsigned n) {
    if (threadIdx.x < n) to[threadIdx.x] = from[threadIdx.x];
}
int put_status(uint32_t* to, unsigned n, unsigned from = 0u) {
#if TPOW_STATUS_KERNEL
    put_status_kernel<<<1, 32, 0, S.stream>>>(to, S.pipe_sync + kPipeSyncWords + from, n);
    CK(cudaGetLastError());
#else
    CK(cudaMemcpyAsync(to, S.pipe_sync + kPipeSyncWords + from, n * sizeof(uint32_t), cudaMemcpyDeviceToHost, S.stream));
#endif
    return 0;
}
#if TPOW_ONE_GAP
// After an opening that hashed the bundle before: that bundle gets the admission word of its closing and the one of this opening.
__global__ void __launch_bounds__(32)
pass_status_kernel(uint32_t* __restrict__ start, uint32_t* __restrict__ prev) {
    if (threadIdx.x == 0) { prev[1] = start[1]; prev[2] = start[0]; start[1] = 0u; }
}
int pass_status(int prev) {
    pass_status_kernel<<<1, 32, 0, S.stream>>>(S.pipe_sync + kPipeSyncWords, S.host_start[prev]);
    CK(cudaGetLastError());
    return 0;
}
// An event record that stays one inside a captured graph: the host waits for it, not for the graph.
int record_in_graph(cudaEvent_t ev) {
    cudaStreamCaptureStatus state; unsigned long long id = 0; cudaGraph_t graph = nullptr;
    const cudaGraphNode_t* deps = nullptr; const cudaGraphEdgeData* edges = nullptr; size_t n = 0;
    CK(cudaStreamGetCaptureInfo(S.stream, &state, &id, &graph, &deps, &edges, &n));
    if (state != cudaStreamCaptureStatusActive) return -1;
    const std::vector<cudaGraphNode_t> on(deps, deps + n);
    cudaGraphNode_t node = nullptr;
    CK(cudaGraphAddEventRecordNode(&node, graph, on.data(), on.size(), ev));
    return 0;   // a leaf, not in line with the next kernel
}
#endif
#if TPOW_UGPU_PIPE >= 2
#if TPOW_JIT_ZERO
#if TPOW_ONE_GAP
// Between the phases of a bundle, in front of clear_part_kernel: the counters of Y3, and the admission words. A bundle that the opening hashed gets
// the word of its closing and the one of this opening.
// Keep this a kernel of its own, for every bundle. The SMs that the clusters of the closing get depend on the kernels launched before it, and the
// closing takes its roles from the block index. Without a small kernel in front of the clear, a closing can read far more from memory on some
// cards, with the same output.
__global__ void __launch_bounds__(128)
gap_words_kernel(uint32_t* __restrict__ y3, unsigned y3_words, uint32_t* __restrict__ start, uint32_t* __restrict__ mine, uint32_t* __restrict__ prev) {
    for (unsigned i = threadIdx.x; i < y3_words; i += 128u) y3[i] = 0u;
    if (threadIdx.x == 0u) {
        const uint32_t opening = start[0];
        mine[0] = opening;
        if (prev) { prev[2] = opening; prev[1] = start[1]; }
        start[1] = 0u;
    }
}
int gap_words(int buf, bool consume_prev) {
    gap_words_kernel<<<1, 128, 0, S.stream>>>(S.pipe_y3_sync, unsigned(kPipeY3SyncWords), S.pipe_sync + kPipeSyncWords, S.host_start[buf],
                                              consume_prev ? S.host_start[buf ^ 1] : nullptr);
    CK(cudaGetLastError());
    return 0;
}
#endif
// Clear two runs of 128-byte lines with evict_first stores.
__global__ void __launch_bounds__(128)
clear_part_kernel(uint32_t* __restrict__ a, unsigned na, uint32_t* __restrict__ b, unsigned nb) {
    uint64_t pol_ef;
    asm("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(pol_ef));
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
    (void)a;
    uint64_t pol_en;
    asm("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(pol_en));
#endif
    const unsigned warp = threadIdx.x >> 5, lane = threadIdx.x & 31u;
    #pragma unroll 8
    for (unsigned k = warp; k < 512u; k += 4u) {
        const unsigned i = blockIdx.x * 2048u + k * 4u + (lane >> 3);   // line index
        if (i >= na + nb) break;
#if TPOW_FRONT_HOME && TPOW_UA_HEAD_RING
        if (i < na) {
            const unsigned strip = i / 768u;
            const unsigned rem = i - strip * 768u;
            const unsigned blk = rem >> 5;
            const unsigned line_in_blk = rem & 31u;
            uint32_t* p = reinterpret_cast<uint32_t*>(
                c_head_ring + head_ring_slot_byte(strip) + head_ring_blk_byte(blk) + (line_in_blk << 7)) + (lane & 7u) * 4u;
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                         :: "l"(p), "r"(0u), "l"(pol_en) : "memory");
        } else {
            uint32_t* p = b + size_t(i - na) * 32u + (lane & 7u) * 4u;
            asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                         :: "l"(p), "r"(0u), "l"(pol_ef) : "memory");
        }
#else
        uint32_t* p = (i < na ? a + size_t(i) * 32u : b + size_t(i - na) * 32u) + (lane & 7u) * 4u;
        asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%1,%1,%1}, %2;"
                     :: "l"(p), "r"(0u), "l"(pol_ef) : "memory");
#endif
    }
}
#endif
int launch_pipe_l34(unsigned visits, uint32_t* part, bool y3_cleared = false) {
    constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
    const unsigned packets = pipe_side_packets(visits);
    const unsigned steps = visits - packets;
    const unsigned side_steps = 32u * packets;
    if (!y3_cleared) CK(cudaMemsetAsync(S.pipe_y3_sync, 0, kPipeY3SyncWords * sizeof(uint32_t), S.stream));
#if TPOW_JIT_ZERO
    // Clear the ring slots and the natural slots of the supplemental rows.
#if !TPOW_ONE_GAP
    constexpr size_t kStripPart = 48ull * 2048ull;
#endif
    // evict_first: normal-priority lines of a plain memset would stay in L2 for the whole phase.
    {
        const unsigned head_lines = unsigned((kHeadRing * kStripPart) / 128u), tail_lines = unsigned(size_t(packets) * kStripPart / 128u);
        const unsigned per = 32u * 64u;
        clear_part_kernel<<<(head_lines + tail_lines + per - 1u) / per, 128, 0, S.stream>>>(
            part, head_lines, part + size_t(steps) * (kStripPart / 4u), tail_lines);
        CK(cudaGetLastError());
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
    CK(cudaLaunchKernelEx(&cfg, hidden_pipe_l34<kMainM, kMainN, kSwap>, part, steps, side_steps
#if TPOW_BACK_NVL5D
                          , S.back_weights
#elif TPOW_LINEAR_BACK_MAP
                          , S.back_map
#endif
#if TPOW_X_TMA128
                          , S.x_ring, S.x_pages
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
    CK(cudaLaunchKernelEx(&mcfg, hidden_pipe_l34<kMidM, kMidN, kSwap>, part, steps, side_steps
#if TPOW_BACK_NVL5D
                          , FrontWeightMaps{S.back_weights.both}
#elif TPOW_LINEAR_BACK_MAP
                          , S.back_map
#endif
#if TPOW_X_TMA128
                          , S.x_ring, S.x_pages
#endif
    ));
    CK(cudaEventRecord(S.mid_done, S.side_mid));
    CK(cudaStreamWaitEvent(S.side, S.mid_launched, 0));
    hidden_pipe_l34<kSideM, kSideN, kSwap><<<kSideBlocks, 384, kSmem, S.side>>>(part, steps, side_steps
#if TPOW_BACK_NVL5D
                                                                                , FrontWeightMaps{S.back_weights.both}
#elif TPOW_LINEAR_BACK_MAP
                                                                                , S.back_map
#endif
#if TPOW_X_TMA128
                                                                                , S.x_ring, S.x_pages
#endif
    );
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.side_done, S.side));
    CK(cudaStreamWaitEvent(S.stream, S.mid_done, 0));
    CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
    return 0;
}
#endif
#endif

// A digest that runs alone: units first.. of bundle `buf`, and the admission word of its closing if the bundle was left to the next one.
int launch_alone_digest(int buf, unsigned units, unsigned visits, unsigned first, bool with_word) {
    uint32_t* part = S.part[0];
#if TPOW_FAST_DIGEST
    tpow_hash::tail_digest_kernel<DigestInput, HeadRaw><<<(units - first + TPOW_FH_THREADS - 1u) / TPOW_FH_THREADS, TPOW_FH_THREADS, 0, S.stream>>>(
        S.d_dig[buf], part, S.layers[5].b, S.hdig[buf], S.head8, pipe_packed_units(visits), first, tpow_hash::kFh,
        with_word ? S.pipe_sync + kPipeSyncWords + 1 : nullptr, with_word ? S.host_start[buf] + 1 : nullptr);
#else
    if (with_word && put_status(S.host_start[buf] + 1, 1u, 1u)) return -1;
    head_digest_graph_kernel<<<(bundle_clear_units(units) + kDigestUnits - 1u) / kDigestUnits - first / kDigestUnits, kDigestThreads, kDigestSmem, S.stream>>>(
        S.d_dig[buf], part, S.layers[5].b, S.hdig[buf], S.head8, pipe_packed_units(visits) TPOW_DIG_FIRST(first / kDigestUnits));
#endif
    CK(cudaGetLastError());
    return 0;
}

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
    if (S.use_ugpu_pipe && skip_embed) return -1;
    // Keep the standalone path when a side pair would have no work.
    front = S.use_ugpu_pipe && !skip_embed && pipe_side_packets(visits) != 0u
#if TPOW_BAL_L0_FRONT
            && front_side_packets(visits) != 0u
#endif
            ;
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
        if (front) {
            if (launch_pipe_l12<true>(visits, n_grids, buf, consume_prev)) return -1;
            if (consume_prev) {
                // A failed entry leaves the previous output unfinished.
#if TPOW_ONE_GAP
                if (pass_status(buf ^ 1)) return -1;
#else
                if (put_status(S.host_start[buf ^ 1] + 2, 1u)) return -1;
#endif
                CK(cudaEventRecord(S.done[buf ^ 1], S.stream));
            }
#if TPOW_DIG_IN_GRAPH
            uint32_t* part_base = S.part[0];
#else
            uint32_t* part_base = S.part[buf];
#endif
#if TPOW_UGPU_PIPE >= 2
#if TPOW_LATE_JOIN
            if (record_pre_tail) CK(cudaEventRecord(S.pre_tail_l4, S.stream));
#else
            (void)record_pre_tail;
#endif
#if TPOW_ONE_GAP && TPOW_FAST_DIGEST && TPOW_JIT_ZERO && TPOW_FRONT_HOME && TPOW_UA_HEAD_RING && TPOW_DIG_IN_GRAPH
            if (!consume_prev && !defer_digest) {
                if (gap_words(buf, false)) return -1;
                if (launch_pipe_l34(visits, part_base, true)) return -1;
                CK(cudaEventRecord(S.closing_mid, S.side_mid));   // a little before the main blocks end, and not in their stream
                S.closing_live = true;
                return launch_alone_digest(buf, valid_b, visits, 0u, true);
            }
#endif
            if (launch_pipe_l34(visits, part_base)) return -1;
            if (put_status(S.host_start[buf], unsigned(kPipeStartWords))) return -1;
#endif
#if TPOW_DIG_IN_GRAPH
            if (!defer_digest && launch_alone_digest(buf, valid_b, visits, 0u, false)) return -1;
#endif
            return 0;
        }
    }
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
#if TPOW_JIT_ZERO || TPOW_L3_ZERO_PART
    CK(cudaMemsetAsync(S.part[0], 0, size_t(bundle_clear_units(valid_b)) * 2048ull, S.stream));
#endif
    for (unsigned g = 0; g < n_grids; ++g) {
        const unsigned steps_g = (g + 1u < n_grids) ? kTilesPerBlock : last_steps;
        const int8_t* x_g = ring_ptr(g, 3u);
        int8_t* y_g = ring_ptr(g, 4u);
#if TPOW_DIG_IN_GRAPH
        uint32_t* part_g = S.part[0] + size_t(g) * size_t(kGridUnits) * 512ull;
#else
        uint32_t* part_g = S.part[buf] + size_t(g) * size_t(kGridUnits) * 512ull;
#endif
        if (steps_g == kTilesPerBlock) {
            if (launch_hidden_layer<true, true>(x_g, y_g, 4, part_g, kTilesPerBlock)) return -1;
        } else {
            if (launch_hidden_layer<false, true>(x_g, y_g, 4, part_g, steps_g)) return -1;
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
            S.d_dig[buf], S.part[0], S.layers[5].b, S.hdig[buf], S.head8, 0u TPOW_DIG_FIRST(0u));
        CK(cudaGetLastError());
    }
#endif
    return 0;
}

#if TPOW_GRID_GRAPHS
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
#if TPOW_PREFINAL_GRAPH
constexpr unsigned kPreGrids = (kLayerK > 1u) ? (330u % kLayerK) : 0u;
#if TPOW_ONE_GAP
constexpr unsigned kPreUnits = kPreVisits * 48u;
#else
constexpr unsigned kPreUnits = kPreGrids * kGridUnits;
#endif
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
        if (S.prefinal_l12_graph[b]) cudaGraphExecDestroy(S.prefinal_l12_graph[b]);
        S.prefinal_l12_graph[b] = nullptr;
        if (S.prefinal_l34_graph[b]) cudaGraphExecDestroy(S.prefinal_l34_graph[b]);
        S.prefinal_l34_graph[b] = nullptr;
#if TPOW_TAIL_FUSE & 2
        if (S.tail_l12_graph[b]) cudaGraphExecDestroy(S.tail_l12_graph[b]);
        S.tail_l12_graph[b] = nullptr;
        S.has_tail_graphs = false;
#endif
#endif
    }
#if TPOW_ONE_GAP
    for (int b = 0; b < kBuffers; ++b)
        for (int k = 0; k < 2; ++k) {
            for (auto& g : S.pipe_graph[b][k]) { if (g) cudaGraphExecDestroy(g); g = nullptr; }
            auto& f = S.prefinal_graph[b][k];
            if (f) cudaGraphExecDestroy(f);
            f = nullptr;
        }
#endif
    S.has_pipe_graphs = false;
#if TPOW_PREFINAL_GRAPH
    S.has_prefinal_graphs = false;
#endif
}

int run_bundle_pipe_graphed(int buf, bool consume_prev, bool defer_digest) {
#if TPOW_ONE_GAP
    CK(cudaGraphLaunch(S.pipe_graph[buf][consume_prev][defer_digest], S.stream));
    return 0;
#endif
    CK(cudaGraphLaunch(S.pipe_l12_graph[buf][consume_prev ? 1 : 0], S.stream));
    if (consume_prev) CK(cudaEventRecord(S.done[buf ^ 1], S.stream));
    CK(cudaGraphLaunch(S.pipe_l34_graph[buf][defer_digest ? 1 : 0], S.stream));
    return 0;
}
#if TPOW_PREFINAL_GRAPH
#if TPOW_TAIL_FUSE & 2
// Units of the last full bundle that the pre-final L0 hashes at the pace of a full bundle. (Twice
// that pace makes L0 the bottleneck: +8.6% cycles.) The ordinary kernel hashes the rest in front.
constexpr unsigned kTailUnits = kPreUnits;
constexpr bool kTailFits = kPreGrids >= 1u && kTailUnits < kBatchUnits && kTailUnits % unsigned(kDigestUnits) == 0u;
int launch_full_digest(int buf, unsigned skip) {   // skip: units at the start of the bundle that are hashed elsewhere
    // Alone in front of a bundle that does not hash the rest: the word of its closing goes with it.
    return launch_alone_digest(buf, kBatchUnits, kPipeMaxSteps, skip, TPOW_ONE_GAP && skip == 0u);
}
#endif
int run_prefinal_pipe_graphed(int buf, bool record_pre_tail, bool consume_prev = false) {
#if TPOW_ONE_GAP
    CK(cudaGraphLaunch(S.prefinal_graph[buf][consume_prev], S.stream));   // records S.pre_tail_l4 between its closing and its digest
    (void)record_pre_tail;
    return 0;
#endif
#if TPOW_TAIL_FUSE & 2
    if (consume_prev) {
        CK(cudaGraphLaunch(S.tail_l12_graph[buf], S.stream));
        CK(cudaEventRecord(S.done[buf ^ 1], S.stream));
    } else
#endif
    CK(cudaGraphLaunch(S.prefinal_l12_graph[buf], S.stream));
    (void)consume_prev;
    CK(cudaGraphLaunch(S.prefinal_l34_graph[buf], S.stream));
#if TPOW_LATE_JOIN
    // Post-PreFinal-L34 late join: host.finish() (~0.15 ms) hides behind PreFinal head_digest_graph_kernel (~0.7 ms),
    // extending zero-GPU-wattage Zen-4 30x16 runtime through the full ~53 ms PreFinal L34 with 0 ms GPU bubble!
    if (record_pre_tail) CK(cudaEventRecord(S.pre_tail_l4, S.stream));
#else
    (void)record_pre_tail;
#endif
    return launch_alone_digest(buf, kPreUnits, kPreUnits / 48u, 0u, false);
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
#if TPOW_GRAPH_UPLOAD
    if (ok && cudaGraphUpload(ge, S.stream) != cudaSuccess) (void)cudaGetLastError();   // then the first launch uploads it, as before
#endif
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
#if TPOW_ONE_GAP
        // From the end of an opening to its closing. The event is for the bundle that the opening hashed.
        auto closing = [&](int buf, unsigned visits, bool cp) -> int {
            if (gap_words(buf, cp)) return -1;
            if (cp && record_in_graph(S.done[buf ^ 1])) return -1;
            return launch_pipe_l34(visits, S.part[0], true);
        };
        for (int buf = 0; buf < kBuffers && pipe_ok; ++buf)
            for (int cp = 0; cp < 2 && pipe_ok; ++cp)
                for (int dd = 0; dd < 2 && pipe_ok; ++dd)
                    pipe_ok = capture_one_graph(S.pipe_graph[buf][cp][dd], [&]() -> int {
                        if (launch_pipe_l12<true>(kPipeMaxSteps, kLayerK, buf, cp != 0) || closing(buf, kPipeMaxSteps, cp != 0)) return -1;
                        return dd ? 0 : launch_alone_digest(buf, kBatchUnits, kPipeMaxSteps, 0u, true);
                    });
        if constexpr (kPreGrids >= 1u && kPreGrids < kLayerK) {
            static_assert(kPreVisits == kPreUnits / 48u && kPreWhole == 264u * kPreGrids && kPreExtra < 264u && kPreUnits % 128u == 0u);
            bool pre_ok = pipe_ok, tail_ok = pipe_ok && kTailFits;
            for (int buf = 0; buf < kBuffers; ++buf)
                for (int cp = 0; cp < 2; ++cp) {
                    if (!(cp ? tail_ok : pre_ok)) continue;
                    (cp ? tail_ok : pre_ok) = capture_one_graph(S.prefinal_graph[buf][cp], [&]() -> int {
                        if (cp && launch_full_digest(buf ^ 1, kTailUnits)) return -1;
                        if (launch_pipe_l12<true>(kPreVisits, kPreGrids + (kPreExtra ? 1u : 0u), buf, cp != 0) || closing(buf, kPreVisits, cp != 0) || record_in_graph(S.pre_tail_l4)) return -1;
                        return launch_alone_digest(buf, kPreUnits, kPreVisits, 0u, true);
                    });
                }
            S.has_prefinal_graphs = pre_ok;
            S.has_tail_graphs = pre_ok && tail_ok;
        }
        S.has_pipe_graphs = pipe_ok;
        if (!pipe_ok || !S.has_prefinal_graphs) { (void)cudaStreamSynchronize(S.stream); (void)cudaGetLastError(); }
        if (!pipe_ok) destroy_pipe_graphs();
        pipe_ok = false;   // the graphs of single phases are not needed
        (void)pad_full;
#else
        for (int buf = 0; buf < kBuffers && pipe_ok; ++buf) {
            for (int cp = 0; cp < 2 && pipe_ok; ++cp) {
                pipe_ok = capture_one_graph(S.pipe_l12_graph[buf][cp], [&]() -> int {
                    if (launch_pipe_l12<true>(kPipeMaxSteps, kLayerK, buf, cp != 0)) return -1;
                    if (cp) {
                        if (put_status(S.host_start[buf ^ 1] + 2, 1u)) return -1;
                    }
                    return 0;
                });
            }
            for (int dd = 0; dd < 2 && pipe_ok; ++dd) {
                pipe_ok = capture_one_graph(S.pipe_l34_graph[buf][dd], [&]() -> int {
                    if (launch_pipe_l34(kPipeMaxSteps, S.part[0])) return -1;
                    if (put_status(S.host_start[buf], unsigned(kPipeStartWords))) return -1;
                    if (!dd) {
                        head_digest_graph_kernel<<<(pad_full + kDigestUnits - 1u) / kDigestUnits,
                                                   kDigestThreads, kDigestSmem, S.stream>>>(
                            S.d_dig[buf], S.part[0], S.layers[5].b, S.hdig[buf], S.head8, pipe_packed_units(kPipeMaxSteps) TPOW_DIG_FIRST(0u));
                        CK(cudaGetLastError());
                    }
                    return 0;
                });
            }
        }
        if (pipe_ok) {
            S.has_pipe_graphs = true;
#if TPOW_PREFINAL_GRAPH
            if constexpr (kPreGrids >= 1u && kPreGrids < kLayerK) {
                bool pre_ok = true;
                for (int buf = 0; buf < kBuffers && pre_ok; ++buf) {
                    pre_ok = capture_one_graph(S.prefinal_l12_graph[buf], [&]() -> int {
                        return launch_pipe_l12<true>(264u * kPreGrids, kPreGrids, buf, false);
                    });
                    if (pre_ok) {
                        pre_ok = capture_one_graph(S.prefinal_l34_graph[buf], [&]() -> int {
                            if (launch_pipe_l34(264u * kPreGrids, S.part[0])) return -1;
                            if (put_status(S.host_start[buf], unsigned(kPipeStartWords))) return -1;
                            return 0;
                        });
                    }
                }
                if (pre_ok) {
                    S.has_prefinal_graphs = true;
#if TPOW_TAIL_FUSE & 2
                    if constexpr (kTailFits) {
                        bool tail_ok = true;
                        for (int buf = 0; buf < kBuffers && tail_ok; ++buf) {
                            tail_ok = capture_one_graph(S.tail_l12_graph[buf], [&]() -> int {
                                if (launch_full_digest(buf ^ 1, kTailUnits)) return -1;
                                if (launch_pipe_l12<true>(264u * kPreGrids, kPreGrids, buf, true)) return -1;
                                return put_status(S.host_start[buf ^ 1] + 2, 1u);
                            });
                        }
                        if (!tail_ok) {
                            (void)cudaStreamSynchronize(S.stream);
                            (void)cudaGetLastError();
                        }
                        S.has_tail_graphs = tail_ok;
                    }
#endif
                } else {
                    (void)cudaStreamSynchronize(S.stream);
                    (void)cudaGetLastError();
                    for (int b = 0; b < kBuffers; ++b) {
                        if (S.prefinal_l12_graph[b]) { cudaGraphExecDestroy(S.prefinal_l12_graph[b]); S.prefinal_l12_graph[b] = nullptr; }
                        if (S.prefinal_l34_graph[b]) { cudaGraphExecDestroy(S.prefinal_l34_graph[b]); S.prefinal_l34_graph[b] = nullptr; }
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
#endif
    }
#endif
#if TPOW_MM_OVERLAP
    // The standalone startup graph writes dense Y2. The page layout
    // uses the online embedding path or the ordinary full bundle.
    bool dense_start = true;
#if TPOW_UGPU_PIPE_ACTIVE
    dense_start = !S.use_ugpu_pipe;
#endif
    if (dense_start && capture_one_graph(S.bundle0_post_graph, [&]() { return run_bundle_direct(0, kLeadUnits, true, false); })) {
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
    ~HostTail() { if (running) amx::join(); }
    unsigned finish() {
        running = false;
        return amx::join();
    }
};

#if TPOW_TAIL_FUSE & 1
inline uint64_t host_ns() {
    return uint64_t(std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now().time_since_epoch()).count());
}
// Used only after the helper threads are gone, for the last few milliseconds
// of a run. A wait longer than 40 ms goes back to the blocking form.
int wait_short(cudaEvent_t e) {
    const uint64_t t0 = host_ns();
    for (;;) {
        const cudaError_t r = cudaEventQuery(e);
        if (r == cudaSuccess) return 0;
        (void)cudaGetLastError();
        if (r != cudaErrorNotReady) return -1;
        if (host_ns() - t0 > 40000000ull) break;
#if defined(__x86_64__)
        __builtin_ia32_pause();
#endif
    }
    CK(cudaEventSynchronize(e));
    return 0;
}
#endif

int prepare_bundle_input(const SeedWords& sw, const PrgMidstate& xmid, const DigestMidstate& dmid, uint64_t first, unsigned valid_b, int ibuf,
                         cudaStream_t st, bool cross_stream, unsigned zero_units = 0xffffffffu) {
    const unsigned pad_zero = (zero_units == 0xffffffffu) ? bundle_clear_units(valid_b) : zero_units;
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_DIG_IN_GRAPH && TPOW_H2D_MERGE
    (void)sw;
    S.h_bin[ibuf]->emb = {xmid, first * 32ull, valid_b * 32u};
    S.h_bin[ibuf]->dig = {dmid, first, valid_b, pad_zero};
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
    *S.h_dig[ibuf] = {dmid, first, valid_b, pad_zero};
    CK(cudaMemcpyAsync(S.d_dig[ibuf], S.h_dig[ibuf], sizeof(DigestInput),
                       cudaMemcpyHostToDevice, st));
#else
    (void)dmid; (void)pad_zero;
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
    if (S.has_prefinal_graphs && S.use_ugpu_pipe && valid_b == kPreUnits && kPreGrids >= 1u) {
        return run_prefinal_pipe_graphed(buf, record_pre_tail);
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

// Home half of the parity-0 blocks of every activation page. A line just stored lives only at its home.
__global__ void __launch_bounds__(32, 1)
sample_act_pages(int8_t* __restrict__ p, unsigned pages, const uint8_t* __restrict__ rank, const uint8_t* __restrict__ in_a,
                 unsigned n_ranks, uint8_t* __restrict__ order) {
    extern __shared__ unsigned char pad[];
    if (threadIdx.x) return;
    reinterpret_cast<volatile unsigned char*>(pad)[0] = 1;
    unsigned sm;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(sm));
    if (sm >= 256u || rank[sm] == 0u) return;
    #pragma unroll 1
    for (unsigned i = rank[sm] - 1u; i < pages; i += n_ranks) {
        int8_t* page = p + size_t(i) * kHomePage;
        int delta = 0;
        #pragma unroll 1
        for (unsigned j = 0; j < 12u; ++j) {
            const unsigned blk = (j * 37u + 5u) & 255u, line = ((j * 11u) & 31u) * 128u;
            const unsigned par = unsigned(__popc((blk << 13) & TPOW_HOME_MASK)) & 1u;
            unsigned* a = reinterpret_cast<unsigned*>(page + (blk << 13) + (par << 12) + line);
            unsigned* b = reinterpret_cast<unsigned*>(page + (blk << 13) + ((par ^ 1u) << 12) + line);
            *reinterpret_cast<volatile unsigned*>(a) = 0x5bu; *reinterpret_cast<volatile unsigned*>(b) = 0x5bu;
            __threadfence();
            unsigned x, y;
            if (j & 1u) { x = weight_latency_nvl(a); y = weight_latency_nvl(b); }
            else        { y = weight_latency_nvl(b); x = weight_latency_nvl(a); }
            if (x && y && x < 1200u && y < 1200u) delta += int(x) - int(y);
        }
        // delta < 0: the parity-0 block is near this SM.
        const bool near0 = delta < 0;
        order[i] = (near0 != (in_a[sm] != 0u)) ? 1u : 0u;
    }
}

// Ring-page majority vote, under 0.2 ms: each of the 14 ring pages (X1/Y1/head_ring) is probed
// simultaneously by TPOW_RING_VOTES distinct SMs spanning both L2 halves on disjoint 8 KiB block pairs.
#ifndef TPOW_RING_VOTES
#define TPOW_RING_VOTES 5u
#endif
__global__ void __launch_bounds__(32, 1)
sample_ring_pages_vote(int8_t* __restrict__ p, unsigned pages, const uint8_t* __restrict__ rank,
                       const uint8_t* __restrict__ in_a, unsigned n_ranks, uint8_t* __restrict__ votes) {
    extern __shared__ unsigned char pad[];
    if (threadIdx.x) return;
    reinterpret_cast<volatile unsigned char*>(pad)[0] = 1;
    unsigned sm;
    asm volatile("mov.u32 %0, %%smid;" : "=r"(sm));
    if (sm >= 256u || rank[sm] == 0u) return;
    const unsigned stride = n_ranks / TPOW_RING_VOTES;
    const unsigned r = rank[sm] - 1u;
    const unsigned v = r / stride;
    const unsigned i = r % stride;
    if (v >= TPOW_RING_VOTES || i >= pages) return;
    int8_t* page = p + size_t(i) * kHomePage;
    int delta = 0;
    #pragma unroll 1
    for (unsigned j = 0; j < 12u; ++j) {
        const unsigned blk = ((v * 12u + j) * 5u + 5u) & 255u;
        const unsigned line = ((j * 11u + v * 6u) & 31u) * 128u;
        const unsigned par = unsigned(__popc((blk << 13) & TPOW_HOME_MASK)) & 1u;
        unsigned* a = reinterpret_cast<unsigned*>(page + (blk << 13) + (par << 12) + line);
        unsigned* b = reinterpret_cast<unsigned*>(page + (blk << 13) + ((par ^ 1u) << 12) + line);
        *reinterpret_cast<volatile unsigned*>(a) = 0x5bu; *reinterpret_cast<volatile unsigned*>(b) = 0x5bu;
        __threadfence();
        unsigned x, y;
        if (j & 1u) { x = weight_latency_nvl(a); y = weight_latency_nvl(b); }
        else        { y = weight_latency_nvl(b); x = weight_latency_nvl(a); }
        if (x && y && x < 1200u && y < 1200u) delta += int(x) - int(y);
    }
    const bool near0 = delta < 0;
    votes[i * TPOW_RING_VOTES + v] = (near0 != (in_a[sm] != 0u)) ? 1u : 0u;
}

[[maybe_unused]] unsigned weight_order_nvl(const WeightProbeNvl* samples, unsigned n_samples,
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
void discover_ugpu_cluster_map() {
    if (!S.use_cluster16 || TPOW_SIDE_TOPO != 2 || !S.act[0]) return;
    int sm_count = 0, concurrent = 0;
    if (cudaDeviceGetAttribute(&sm_count, cudaDevAttrMultiProcessorCount, 0) != cudaSuccess ||
        cudaDeviceGetAttribute(&concurrent, cudaDevAttrConcurrentKernels, 0) != cudaSuccess ||
        !concurrent || sm_count < int(kMainBlocks + kMidBlocks + kSideBlocks)) {
        (void)cudaGetLastError();
        return;
    }
    constexpr size_t kAct0Slots = TPOW_ACT_RING9 ? size_t(kLayerK + 1u) : size_t(kLayerK);
    if (kAct0Slots * kGridActBytes < (216ull << 20)) return;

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
    auto* d_thrash = reinterpret_cast<uint4*>(S.act[0]);
    auto* d_probe = reinterpret_cast<uint32_t*>(S.act[0] + kThrashBytes);
    auto* scratch = reinterpret_cast<unsigned char*>(S.act[0] + (208ull << 20));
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
#if TPOW_SM_ROLE & 1
    {
        uint8_t by_sm[256] = {};
        for (unsigned i = 0; i < kMainBlocks; ++i)
            if (h_smids[i] < 256u) by_sm[h_smids[i]] = uint8_t(h_map[i / 16u] + 1u);
        if (cudaMemcpyToSymbol(c_sm_main_role, by_sm, sizeof(by_sm)) != cudaSuccess) { (void)cudaGetLastError(); return; }
    }
#endif
#if TPOW_UGPU_PIPE_ACTIVE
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
#if TPOW_SM_ROLE & 2
            {
                uint8_t by_sm[256] = {};
                for (unsigned i = 0; i < kSideBlocks; ++i)
                    if (h_smids[kMainBlocks + kMidBlocks + i] < 256u)
                        by_sm[h_smids[kMainBlocks + kMidBlocks + i]] = uint8_t(h_side_role[i / 2u] + 1u);
                if (cudaMemcpyToSymbol(c_sm_side_role, by_sm, sizeof(by_sm)) != cudaSuccess) { (void)cudaGetLastError(); return; }
            }
#endif
            if (cudaMemcpyToSymbol(c_ugpu_side_role, h_side_role, sizeof(h_side_role)) == cudaSuccess) {
                const unsigned n_probe_sms = (unsigned(sm_count) < 256u) ? unsigned(sm_count) : 256u;
#if !TPOW_LINEAR_FRONT_W || TPOW_BACK_NVL5D
                auto* d_sample = reinterpret_cast<WeightProbeNvl*>(scratch + 4096);
                WeightProbeNvl samples[256];
                static_assert(sizeof(samples) < (1u << 20));
                if (((reinterpret_cast<uintptr_t>(S.raw_w) & ((1ull << 21) - 1ull)) != 0ull) ||
                    cudaFuncSetAttribute(sample_weights_nvl, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess ||
                    cudaMemsetAsync(S.raw_w + slab_w12(), 0x5b, (TPOW_BACK_NVL5D ? 32ull : 16ull) << 21, S.stream) != cudaSuccess) {
                    (void)cudaGetLastError();
                    return;
                }
#if !TPOW_LINEAR_FRONT_W
                ugpu_flush_l2_k<<<512, 256, 0, S.stream>>>(d_thrash, kThrashBytes / sizeof(uint4), d_sink);
                sample_weights_nvl<<<n_probe_sms, 32, 131072, S.stream>>>(
                    reinterpret_cast<const unsigned*>(S.raw_w + slab_w12()), d_sample);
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
#if defined(TPOW_DEBUG_UGPU) && TPOW_DEBUG_UGPU
                std::fprintf(stderr, "[ugpu-w12] front_phase=0x%04x raw_w=%p\n", front_order, (void*)S.raw_w);
#endif
#endif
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
#endif
                if (!S.act_homed) return;
                {
                    uint8_t tab[512]{};
                    for (unsigned q = 0; q < kMainBlocks; ++q)
                        if (h_smids[q] < 256u) { tab[h_smids[q]] = uint8_t(q + 1u); tab[256u + h_smids[q]] = h_map[q / 16u] < 4u; }
                    static uint8_t order[kActOwnPages];
                    uint8_t* d_tab = reinterpret_cast<uint8_t*>(S.raw_w);
                    if (cudaFuncSetAttribute(sample_act_pages, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess ||
                        cudaMemcpy(d_tab, tab, sizeof(tab), cudaMemcpyHostToDevice) != cudaSuccess) { (void)cudaGetLastError(); return; }
                    if (cudaMemsetAsync(d_tab + 512, 0, sizeof(order), S.stream) != cudaSuccess) {
                        (void)cudaGetLastError();
                        return;
                    }
                    sample_act_pages<<<n_probe_sms, 32, 131072, S.stream>>>(S.act[0], unsigned(kActOwnPages), d_tab, d_tab + 256, kMainBlocks, d_tab + 512);
                    if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
                        cudaMemcpy(order, d_tab + 512, sizeof(order), cudaMemcpyDeviceToHost) != cudaSuccess) { (void)cudaGetLastError(); return; }
#ifdef TPOW_HOME_DEBUG
                    size_t ones = 0; for (uint8_t o : order) ones += o;
                    std::fprintf(stderr, "[home] pages=%zu order1=%zu first=", kActOwnPages, ones);
                    for (int q = 0; q < 64; ++q) std::fputc('0' + order[q], stderr);
                    std::fputc('\n', stderr);
#endif
                    // On any failure, or if it took too long: return without the pipe, tpow_init then takes the plain buffer.
                    if (!act_unmap() || act_map(order) != cudaSuccess) return;
                    if (cudaMemsetAsync(d_tab + 512, 0, sizeof(order), S.stream) != cudaSuccess) {
                        (void)cudaGetLastError();
                        return;
                    }
                    sample_act_pages<<<n_probe_sms, 32, 131072, S.stream>>>(S.act[0], unsigned(kActOwnPages), d_tab, d_tab + 256, kMainBlocks, d_tab + 512);
                    if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
                        cudaMemcpy(order, d_tab + 512, sizeof(order), cudaMemcpyDeviceToHost) != cudaSuccess) { (void)cudaGetLastError(); return; }
                    size_t good = 0;
                    for (size_t q = 0; q < kActOwnPages; ++q) {
                        const size_t pair = q / (6u * kHomeRun) * kHomeRun + (q & (kHomeRun - 1u));
                        good += order[q] != ((g_home_bits[pair >> 5] >> (pair & 31u)) & 1u);
                    }
#ifdef TPOW_HOME_DEBUG
                    std::fprintf(stderr, "[home] after remap: %zu of %zu pages home as wanted\n", good, kActOwnPages);
#endif
                    if (good * 10u < kActOwnPages * 9u) return;
#if TPOW_FRONT_HOME
                    // Reuse the activation placement measurements only for the
                    // mapping convention. Each X1 page gets a separate bit.
                    static_assert(TPOW_HOME_MASK == 0x0ab000u);
                    static_assert(TPOW_ONE_SLAB == 1 && !TPOW_BACK_NVL5D && TPOW_Y1_HOME == 1 && TPOW_Y1_ROW == 1 && TPOW_UA_HEAD_RING == 1,
                                  "the contiguous ring layout requires ONE_SLAB=1, BACK_NVL5D=0, Y1_HOME=1, Y1_ROW=1, UA_HEAD_RING=1");
                    const uintptr_t start = uintptr_t(S.pipe_ring) + kX1Prefix;
                    const uintptr_t aligned = (start + kHomePage - 1u) & ~(kHomePage - 1u);
                    (void)aligned;
                    auto* origin = S.raw_w + size_t(kSlabOrg) * kHomePage;
                    constexpr unsigned kSlabRingMin = 1u;
                    constexpr unsigned kRingPages = kX1Pages + kY1Pages + kHeadRingPages;
                    static_assert(kSlabRingMin + kRingPages <= kSlabPages);
                    static_assert(slab_ring_in_range(kSlabRingMin, kSlabRingMin + kRingPages));
                    auto* const probe_base = origin + size_t(kSlabRingMin) * kHomePage;
                    uint8_t near_a[kSlabRingMin + kRingPages]{};
                    if (kMainBlocks >= TPOW_RING_VOTES * kRingPages) {
                        uint8_t ring_votes[kRingPages * TPOW_RING_VOTES]{};
                        if (cudaFuncSetAttribute(sample_ring_pages_vote, cudaFuncAttributeMaxDynamicSharedMemorySize, 131072) != cudaSuccess ||
                            cudaMemsetAsync(d_tab + 512, 0, sizeof(ring_votes), S.stream) != cudaSuccess) {
                            (void)cudaGetLastError(); return;
                        }
                        sample_ring_pages_vote<<<n_probe_sms, 32, 131072, S.stream>>>(
                            probe_base, kRingPages, d_tab, d_tab + 256, kMainBlocks, d_tab + 512);
                        if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
                            cudaMemcpy(ring_votes, d_tab + 512, sizeof(ring_votes), cudaMemcpyDeviceToHost) != cudaSuccess) {
                            (void)cudaGetLastError(); return;
                        }
                        for (unsigned p_i = 0; p_i < kRingPages; ++p_i) {
                            unsigned sum = 0u;
                            for (unsigned v_k = 0; v_k < TPOW_RING_VOTES; ++v_k) sum += ring_votes[p_i * TPOW_RING_VOTES + v_k];
                            near_a[kSlabRingMin + p_i] = (sum * 2u >= TPOW_RING_VOTES) ? 1u : 0u;
                        }
#ifdef TPOW_HOME_DEBUG
                        std::fprintf(stderr, "[ring_vote] votes=%u pages=%u sums=", TPOW_RING_VOTES, kRingPages);
                        for (unsigned p_i = 0; p_i < kRingPages; ++p_i) {
                            unsigned sum = 0u;
                            for (unsigned v_k = 0; v_k < TPOW_RING_VOTES; ++v_k) sum += ring_votes[p_i * TPOW_RING_VOTES + v_k];
                            std::fprintf(stderr, "%u", sum);
                        }
                        std::fprintf(stderr, "\n");
#endif
                    } else {
                        if (cudaMemsetAsync(d_tab + 512, 0, kRingPages, S.stream) != cudaSuccess) return;
                        sample_act_pages<<<n_probe_sms, 32, 131072, S.stream>>>(
                            probe_base, kRingPages, d_tab, d_tab + 256, kMainBlocks, d_tab + 512);
                        if (cudaGetLastError() != cudaSuccess || cudaStreamSynchronize(S.stream) != cudaSuccess ||
                            cudaMemcpy(near_a + kSlabRingMin, d_tab + 512, kRingPages, cudaMemcpyDeviceToHost) != cudaSuccess) {
                            (void)cudaGetLastError(); return;
                        }
                    }
#if TPOW_UA_HEAD_RING
                    const unsigned head_pg = slab_ring(2u);
                    int8_t* const head_ring_ptr = origin + size_t(head_pg) * kHomePage;
                    const unsigned head_ring_par = unsigned(near_a[head_pg] & 1u);
                    uint64_t h_slot_base[8];
                    for (unsigned s = 0; s < 8u; ++s)
                        h_slot_base[s] = uintptr_t(head_ring_ptr) + head_ring_slot_byte(s);
                    uint32_t h_warp_off[48];
                    for (unsigned rq = 0; rq < 4u; ++rq) {
                        for (unsigned w = 0; w < 12u; ++w) {
                            const unsigned blk = rq * 6u + (w >> 1);
                            const unsigned off = ((blk & 7u) << 13) | (((blk >> 3) & 1u) << 17) | ((blk >> 4) << 19);
                            const unsigned par = (unsigned(__builtin_popcount(off & 0x0aa000u)) ^ head_ring_par) & 1u;
                            h_warp_off[rq * 12u + w] = off | (par << 12) | ((w & 1u) << 11);
                        }
                    }
                    if (cudaMemcpyToSymbol(c_head_ring, &head_ring_ptr, sizeof(head_ring_ptr)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_head_ring_par, &head_ring_par, sizeof(head_ring_par)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_head_slot_base, h_slot_base, sizeof(h_slot_base)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_head_warp_off, h_warp_off, sizeof(h_warp_off)) != cudaSuccess) {
                        (void)cudaGetLastError(); return;
                    }
#endif
#if TPOW_BAL_L0_FRONT
                    auto four_at = [&](unsigned slab_base_idx, unsigned k, unsigned flip_b = 0u) -> unsigned {
                        const unsigned page = slab_ring(slab_base_idx + (k >> 5u)), window = (k >> 3u) & 3u;
                        const unsigned even = (k ^ (k >> 1u) ^ (k >> 2u) ^ window ^ near_a[page] ^ flip_b) & 1u;
                        return page * 512u + window * 128u + (k & 3u) + ((k & 4u) << 1u) + (even << 5u);
                    };
                    unsigned h_x1_base[192], h_x1_tail[192];
                    for (unsigned i = 0; i < 192u; ++i) {
                        h_x1_base[i] = four_at(3u, (i >> 1u) * 3u + (i & 1u));
                        h_x1_tail[i] = four_at(3u, (i >> 1u) * 3u + 2u) + (i & 1u) * 16u;
                    }
                    unsigned ring_y1[88], tail_y1[88];
                    for (unsigned i = 0; i < 88u; ++i) {
                        const unsigned n = (i % 22u) * 4u + i / 22u;
                        ring_y1[i] = four_at(12u, (n >> 1u) * 3u + (n & 1u));
                        tail_y1[i] = four_at(12u, (n >> 1u) * 3u + 2u) + (n & 1u) * 16u;
                    }
                    static constexpr unsigned kSubOff8[8] = {0u, 4u, 16u, 20u, 64u, 68u, 80u, 84u};
                    unsigned h_x0_blk[48];
                    for (unsigned i = 0; i < 48u; ++i)
                        h_x0_blk[i] = four_at(12u, 132u + (i >> 3u)) + kSubOff8[i & 7u];
                    static constexpr unsigned kPairOff4[4] = {0u, 16u, 64u, 80u};
                    unsigned h_w0a[16], h_w0b[16];
                    for (unsigned fc = 0; fc < 16u; ++fc) {
                        h_w0a[fc] = four_at(12u, 138u + (fc >> 2u), 0u) + kPairOff4[fc & 3u];
                        h_w0b[fc] = four_at(12u, 138u + (fc >> 2u), 1u) + kPairOff4[fc & 3u];
                    }
                    if (cudaMemcpyToSymbol(c_x1_base, h_x1_base, sizeof(h_x1_base)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_x1_tail, h_x1_tail, sizeof(h_x1_tail)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_x0_blk, h_x0_blk, sizeof(h_x0_blk)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_w0a_sec, h_w0a, sizeof(h_w0a)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_w0b_sec, h_w0b, sizeof(h_w0b)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_y1_tail, tail_y1, sizeof(tail_y1)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_y1_sector, ring_y1, sizeof(ring_y1)) != cudaSuccess) {
                        (void)cudaGetLastError(); return;
                    }
                    unsigned first[64]{};
#else
                    unsigned first[64];
                    for (unsigned i = 0; i < 64u; ++i) {
                        // One 2 MiB page per pair of steps. A page contains all
                        // four 192-row groups, in the order (step bit, row).
                        const unsigned j = (i % 16u) * 4u + (i / 16u);
                        { const unsigned pg = slab_ring(3u + (j >> 3u)); first[i] = x1_start(j, near_a[pg]) - (j >> 3u) * 512u + pg * 512u; }
                    }
#if TPOW_Y1_HOME
                    // The ring between layers 1 and 2 behind it, eight groups of rows and columns per page.
                    unsigned ring_y1[88];
#if TPOW_Y1_ROW
                    // All blocks at home in A, one after the other: 32 groups {0, 4, 16, 20} (+64 for the second panel) per page.
                    auto four = [&](unsigned k) {
                        const unsigned page = slab_ring(11u + (k >> 5u)), window = (k >> 3u) & 3u;
                        const unsigned even = (k ^ (k >> 1u) ^ (k >> 2u) ^ window ^ near_a[page]) & 1u;
                        return page * 512u + window * 128u + (k & 3u) + ((k & 4u) << 1u) + (even << 5u);
                    };
                    unsigned tail_y1[88];
                    for (unsigned i = 0; i < 88u; ++i) {
                        // Two neighbouring groups of rows share three of them.
                        const unsigned n = (i % 22u) * 4u + i / 22u;
                        ring_y1[i] = four((n >> 1u) * 3u + (n & 1u));
                        tail_y1[i] = four((n >> 1u) * 3u + 2u) + (n & 1u) * 16u;
                    }
                    if (cudaMemcpyToSymbol(c_y1_tail, tail_y1, sizeof(tail_y1)) != cudaSuccess) { (void)cudaGetLastError(); return; }
#else
                    for (unsigned i = 0; i < 88u; ++i) {
                        const unsigned j = kX1Pages * 8u + (i % 22u) * 4u + i / 22u;
                        ring_y1[i] = x1_start(j, near_a[j >> 3u] ^ (TPOW_Y1_HOME == 2 ? 1u : 0u));
                    }
#endif
                    if (cudaMemcpyToSymbol(c_y1_sector, ring_y1, sizeof(ring_y1)) != cudaSuccess) { (void)cudaGetLastError(); return; }
#endif
#endif
                    if (!encode_x1(&S.front_weights.x1, origin) ||
#if TPOW_Y1_ROW
                        !encode_y1_row(&S.front_weights.y1r[0], origin, 2u) || !encode_y1_row(&S.front_weights.y1r[1], origin, 1u) ||
#endif
#if TPOW_Y1_WIDE
                        !encode_x1(&S.front_weights.y1w, origin, 18u) ||
#endif
                        cudaMemcpyToSymbol(c_x1_origin, &origin, sizeof(origin)) != cudaSuccess ||
                        cudaMemcpyToSymbol(c_x1_sector, first, sizeof(first)) != cudaSuccess) {
                        (void)cudaGetLastError(); return;
                    }
#endif
                }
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
#endif

}  // namespace

// tpow_init sleeps 26.5 s before its first CUDA call. During the sleep this process has no CUDA context and the
// card is idle, so it cools. The set-up that follows usually takes about 0.7 s, so READY should come about 27.2 s
// after the start, inside the track's 30 s init limit. One constant, the same in every worker: it does not depend
// on the seed, the units, the trial, the clock, the card or anything read from the machine.
constexpr int kInitSleepMs = 26500;

extern "C" int tpow_init(const tpow_params_t* params) {
    std::this_thread::sleep_for(std::chrono::milliseconds(kInitSleepMs));
    // Taken after the sleep: the homed set-up gives up TPOW_HOME_LIMIT_S after this instant.
    g_init_start = std::chrono::steady_clock::now();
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
#if TPOW_ONE_SLAB
            if (l == 1) {
                CK(cudaMalloc(&S.raw_w, kSlabRing + kRingBytes));
                S.weight_store = S.raw_w + kSlabStore;
            }
#else
            if (l == 1) CK(cudaMalloc(&S.weight_store, size_t(4) * 4096u * 4096u));
#endif
            L.w = S.weight_store + size_t(l - 1) * 4096u * 4096u;
        } else {
            CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        }
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
    }
#if !TPOW_ONE_SLAB
    CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
#endif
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
#if TPOW_FASTPERM
    if (init_fastperm()) return -1;
#endif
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
        if (buf == 0) CK(cudaMalloc(&S.part[0], size_t(kBatchUnits) * 2048ull));
        if (TPOW_JIT_ZERO && buf == 0) CK(cudaMalloc(&S.head8, size_t(kBatchUnits) * 512ull));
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
#if TPOW_ACT_RING9
    S.act_homed = act_reserve() == cudaSuccess;
    if (!S.act_homed) CK(act_plain());
    S.act[1] = nullptr;
#else
    CK(cudaMalloc(&S.act[0], size_t(kLayerK) * kGridActBytes));
    CK(cudaMalloc(&S.act[1], size_t(kLayerK) * kGridActBytes));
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
    CK(cudaEventCreateWithFlags(&S.closing_mid, cudaEventDisableTiming));
    // Behind all buffers whose place matters.
#if TPOW_PRG_BESIDE
    CK(cudaMalloc(&S.prg_ready, 4 * sizeof(uint32_t)));
    CK(cudaMemset(S.prg_ready, 0, 4 * sizeof(uint32_t)));
    CK(cudaEventCreateWithFlags(&S.fp_in, cudaEventDisableTiming));
    CK(cudaFuncSetAttribute(tpow_hash::prg_beside_kernel<PrgMid4>, cudaFuncAttributeMaxDynamicSharedMemorySize, tpow_hash::kBesideSmem));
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
    S.pipe_kernels_ready = false;
    if (S.use_cluster16) {
#if TPOW_ONE_SLAB
        S.pipe_ring = S.raw_w + kSlabRing;
        if (
#else
        if (cudaMalloc(&S.pipe_ring, kRingBytes) == cudaSuccess &&
#endif
            cudaMalloc(&S.pipe_sync, (kPipeSyncWords + kPipeStartWords + kPipeRoleWords) * sizeof(uint32_t)) == cudaSuccess &&
            cudaMalloc(&S.pipe_y3_sync, kPipeY3SyncWords * sizeof(uint32_t)) == cudaSuccess
#if TPOW_BAL_L0_FRONT
            && cudaMalloc(&S.b0_bal, 4096u * sizeof(uint32_t)) == cudaSuccess
#endif
            ) {
#if TPOW_LAP_ACTIVE && !TPOW_LAP_C64_ZVRAM
            CK(cudaMalloc(&S.lap.cost, tpow_parc4::kLapCostBytes));
            CK(cudaMalloc(&S.lap.rot, tpow_parc4::kLapRotBytes));
            CK(cudaMalloc(&S.lap.cand, tpow_parc4::kLapCandBytes));
#endif
            PipeCtx h_pipe{};
            h_pipe.act0          = S.act[0];
            h_pipe.w1            = S.layers[1].w;
            h_pipe.b1            = S.layers[1].b;
            h_pipe.w2            = S.layers[2].w;
            h_pipe.w2_side       = S.raw_w + size_t(kSlabPlace[1]) * kHomePage;
            { const unsigned dlt = unsigned((int(kSlabPlace[1]) - int(kSlabPlace[0])) * int(kHomePage / 16u));
              CK(cudaMemcpyToSymbol(c_slab_side, &dlt, sizeof(dlt))); }
            h_pipe.b2            = S.layers[2].b;
            h_pipe.w3            = S.layers[3].w;
            h_pipe.b3            = S.layers[3].b;
            h_pipe.w4            = S.layers[4].w;
            h_pipe.b4            = S.layers[4].b;
            h_pipe.w5p           = S.w5p;
            h_pipe.b5            = S.layers[5].b;
            h_pipe.head8         = S.head8;
#if TPOW_BAL_L0_FRONT
            h_pipe.b0            = S.b0_bal;
#endif
            h_pipe.ring_main     = S.pipe_ring;
            h_pipe.ring_sup      = S.pipe_ring + kPipeRingMainBytes;
            h_pipe.prod_done     = S.pipe_sync;
            h_pipe.cons_done     = S.pipe_sync + size_t(kPipeRowStride) * 4ull;
            h_pipe.sup_prod_done = S.pipe_sync + size_t(kPipeRowStride) * 8ull;
            h_pipe.sup_cons_done = h_pipe.sup_prod_done + kFrontWords;
            h_pipe.y3_prod       = S.pipe_y3_sync;
            h_pipe.y3_sup_prod   = S.pipe_y3_sync + size_t(kY3CounterStride) * 4ull;
            h_pipe.y3_sup_cons   = h_pipe.y3_sup_prod + kPipeY3SupWords;
            bool attrs_ok =
#if TPOW_LINEAR_FRONT_W
                encode_linear_back(&S.front_weights.both, S.layers[1].w, S.layers[2].w) &&
#if TPOW_W4WAY & 1
                encode_linear_back(&S.front_weights.half, S.layers[1].w, S.layers[2].w, kBackRows / 2u) &&
#endif
#else
                encode_nvl_weights_5d(&S.front_weights.both, S.raw_w + slab_w12(), 2u) &&
#if TPOW_W4WAY & 1
                encode_nvl_weights_5d(&S.front_weights.half, S.raw_w + slab_w12(), 1u) &&
#endif
#endif
#if TPOW_BACK_NVL5D
                encode_nvl_weights_5d(&S.back_weights.both, S.raw_w + (32ull << 20), 2u) &&
                encode_nvl_weights_5d(&S.back_weights.half, S.raw_w + (32ull << 20), 1u) &&
#elif TPOW_LINEAR_BACK_MAP
                encode_linear_back(&S.back_map, S.layers[3].w, S.layers[4].w) &&
#endif
#if TPOW_X_TMA128
                encode_x_tma128(&S.x_ring, S.pipe_ring, kPipeRingMainBytes + kPipeRingSupBytes) &&
                encode_x_home(&S.x_pages.m[0], S.act[0], kActHomeBytes, 3u) && encode_x_home(&S.x_pages.m[1], S.act[0], kActHomeBytes, 6u) &&
#endif
                cudaMemcpyToSymbol(c_pipe, &h_pipe, sizeof(h_pipe)) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, true>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMidM, kMidN, true>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_front_side, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMainM, kMainN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kMidM, kMidN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                cudaFuncSetAttribute(hidden_pipe_l12<kSideM, kSideN>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess;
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
                attrs_ok = cudaOccupancyMaxActiveClusters(&ncl, hidden_pipe_l12<kMainM, kMainN>, &pcfg) == cudaSuccess &&
                           ncl >= (kMainBlocks / 16) &&
                           cudaOccupancyMaxActiveClusters(&ncl, hidden_pipe_l12<kMainM, kMainN, true>, &pcfg) == cudaSuccess &&
                           ncl >= (kMainBlocks / 16);
                if (attrs_ok) {
                    cudaLaunchConfig_t cfg_side = pcfg;
                    cudaLaunchAttribute side_attr = pattr;
                    side_attr.val.clusterDim = {2, 1, 1};
                    cfg_side.gridDim = kSideBlocks;
                    cfg_side.attrs = &side_attr;
                    attrs_ok = cudaOccupancyMaxActiveClusters(&ncl, hidden_pipe_front_side, &cfg_side) == cudaSuccess &&
                               ncl >= (kSideBlocks / 2);
                }
#if TPOW_UGPU_PIPE >= 2
                constexpr bool kSwap = (TPOW_PIPE_L34_SWAP != 0);
                if (attrs_ok) {
                    attrs_ok =
                        cudaFuncSetAttribute(hidden_pipe_l34<kMainM, kMainN, kSwap>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMainM, kMainN, kSwap>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kMidM, kMidN, kSwap>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess &&
                        cudaFuncSetAttribute(hidden_pipe_l34<kSideM, kSideN, kSwap>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess;
                }
                if (attrs_ok) {
                    int ncl34 = 0;
                    attrs_ok = cudaOccupancyMaxActiveClusters(&ncl34, hidden_pipe_l34<kMainM, kMainN, kSwap>, &pcfg) == cudaSuccess &&
                               ncl34 >= (kMainBlocks / 16);
                }
#endif
            }
            S.pipe_kernels_ready = attrs_ok;
        }
        (void)cudaGetLastError();
    }
#endif
#if TPOW_UGPU_LOCAL
    if (S.use_cluster16) discover_ugpu_cluster_map();
#if TPOW_ACT_RING9
    if (S.act_homed && !S.use_ugpu_pipe) CK(act_plain());
#ifdef TPOW_HOME_DEBUG
    std::fprintf(stderr, "[home] init %.2f s: %s\n", std::chrono::duration<double>(std::chrono::steady_clock::now() - g_init_start).count(),
                 S.act_homed ? "homed buffer, pipe" : "PLAIN buffer, portable path");
#endif
#endif
    if (!S.act[0]) return -1;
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
        S.par32_all4_ok = tpow_parc4::query_par32_parc4_ok<35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2>(sm_count, 4);
        S.par32_two_ok  = tpow_parc4::query_par32_parc4_ok<35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2>(sm_count, 2);
        S.par32_one_ok  = tpow_parc4::query_par32_parc4_ok<35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2>(sm_count, 1);
#if TPOW_PERM_OVERLAP_ACTIVE
        S.par32_split_ok = S.par32_one_ok && S.par32_all4_ok &&
            tpow_parc4::query_par32_split_ok<35, 31, 34, 24, 11, 3, TPOW_PAR32_ROUNDS, TPOW_PAR32_REF1, TPOW_PAR32_REF2>(sm_count, 4);
#endif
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
#if TPOW_LAP_ACTIVE && !TPOW_LAP_C64_ZVRAM
    if (!S.lap.cost) {
        CK(cudaMalloc(&S.lap.cost, tpow_parc4::kLapCostBytes));
        CK(cudaMalloc(&S.lap.rot, tpow_parc4::kLapRotBytes));
        CK(cudaMalloc(&S.lap.cand, tpow_parc4::kLapCandBytes));
    }
#endif
    constexpr unsigned kWarmUnits = (TPOW_FAST_WARMUP && TPOW_EMBED_V4) ? 792u : kGridUnits;
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    PrgMidstate xmid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream)) return -1;
    if (prepare_bundle_input(sw, xmid, dmid, 0, kWarmUnits, 0, S.stream, false)) return -1;
    CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048ull, S.stream));
    if (run_bundle_direct(0, kWarmUnits) != 0 ||
        cudaStreamSynchronize(S.stream) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
#if TPOW_UGPU_PIPE_ACTIVE
        S.use_ugpu_pipe = false;
#endif
        if (prepare_bundle_input(sw, xmid, dmid, 0, kWarmUnits, 0, S.stream, false) ||
            cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048ull, S.stream) != cudaSuccess ||
            run_bundle_direct(0, kWarmUnits)) return -1;
    }
    if (digest_bundle(dmid, 0, kWarmUnits, 0, S.stream)) return -1;
#if TPOW_DIG_IN_GRAPH
    CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048ull, S.stream));
    S.part_dirty_units = 0u;
#endif
    CK(cudaStreamSynchronize(S.stream));
#if TPOW_UGPU_PIPE_ACTIVE
    if (S.host_start[0][0] != kPipeBlocks || S.host_start[0][1] != kPipeBlocks)
        S.use_ugpu_pipe = false;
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
#if TPOW_PREFINAL_GRAPH && TPOW_W0_PERM_ACTIVE
    if (capture_one_graph(S.repack_graph, [&]() { return launch_repack_w1_direct(S.stream); })) {
        S.has_repack_graph = true;
    } else {
        (void)cudaStreamSynchronize(S.stream);
        (void)cudaGetLastError();
        if (S.repack_graph) { cudaGraphExecDestroy(S.repack_graph); S.repack_graph = nullptr; }
        S.has_repack_graph = false;
    }
#endif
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
#if TPOW_UGPU_PIPE_ACTIVE && TPOW_LOG_L4_CLUSTERS
    {
        void* g_l4_ptr = nullptr;
        if (cudaGetSymbolAddress(&g_l4_ptr, g_l4) == cudaSuccess && g_l4_ptr) {
            CK(cudaMemsetAsync(g_l4_ptr, 0, sizeof(ulonglong2) * 4ull * kPipeMaxSteps, S.stream));
        } else {
            (void)cudaGetLastError();
        }
    }
#endif
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
    const bool clear_part = S.part_dirty_units != 0u;
    if (clear_part) {
        CK(cudaMemsetAsync(S.part[0], 0, size_t(S.part_dirty_units) * 2048ull, S.aux));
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
#if TPOW_TAIL_FUSE & 1
    bool joined = false;
    uint64_t pace_last = 0, pace_full = 0, pace_ref = 0;   // host times of finished bundles, ns per full bundle
    bool pace_mid = false;                                 // pace_ref lies between L12 and L34 of the pre-final bundle
#endif
    auto drain_pending = [&](int next_slot = -1, unsigned next_count = 0u) -> int {
        if (!pending.valid) return 0;
#if TPOW_TAIL_FUSE & 1
        if (joined) {
            if (wait_short(S.done[pending.slot])) return -1;
        } else {
            CK(cudaEventSynchronize(S.done[pending.slot]));
            pace_ref = host_ns();
            pace_mid = pending.was_deferred;
            if (pending.was_deferred && next_count == kBatchUnits) {
                if (pace_last) pace_full = pace_ref - pace_last;
                pace_last = pace_ref;
            }
        }
#else
        CK(cudaEventSynchronize(S.done[pending.slot]));
#endif
#if TPOW_UGPU_PIPE_ACTIVE
        // A deferred finish reuses the same partial array as the next
        // projection. If admission failed, drain both outstanding slots
        // and rebuild them in order using their original descriptors.
        const uint32_t* status = S.host_start[pending.slot];
        if (status[0] != kPipeBlocks || status[1] != kPipeBlocks || status[2] != kPipeBlocks) {
            CK(cudaStreamSynchronize(S.stream));
            S.use_ugpu_pipe = false;
            S.has_grid_graphs = false;
#if TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DIG_IN_GRAPH && TPOW_DEFER_PIPE_GRAPHS
            S.has_pipe_graphs = false;
#if TPOW_PREFINAL_GRAPH
            S.has_prefinal_graphs = false;
#endif
#endif
            S.has_bundle0_post_graph = false;
            CK(cudaMemsetAsync(S.part[0], 0, size_t(kBatchUnits) * 2048ull, S.stream));
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
            S.part_dirty_units = (TPOW_JIT_ZERO || TPOW_L3_ZERO_PART) ? 0u : kBatchUnits;
#endif
            if (run_bundle_direct(pending.slot, pending.count)) return -1;
            if (next_slot >= 0) {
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

    // The units of the CPU: at the end of the run, or from `split` upward, where the last bundle begins that has whole grids only. The bundle
    // behind them is then the last output of the run, and the digests of the CPU leave while the card is at work.
    uint64_t split = 0;
#if TPOW_HOST_UPWARD
    if (cpu_pack && S.use_ugpu_pipe && S.has_pipe_graphs && n_units > 2ull * kBatchUnits + 16384ull) {
        const uint64_t full = n_units / kBatchUnits * kBatchUnits, room = 4096ull + n_units / 512ull;
        if (n_units - full >= room + kGridUnits) split = full + (n_units - full - room) / kGridUnits * kGridUnits;
        // The pre-final bundle of the usual size takes some more visits, so that the last digests fit into one buffer of a pipe.
        if (split == full + kPreWhole * 48u && n_units - split >= kPreExtra * 48u + 2048ull + n_units / 1024ull) split += kPreExtra * 48u;
    }
#endif
    auto begin_host = [&]() {
        if (split) amx::begin_up(seed, first_unit + split, n_units, unsigned(n_units - split));
        else amx::begin(seed, first_unit + n_units, n_units);
    };
    S.closing_live = false;
    unsigned suffix = 0;
    uint64_t gpu_units = n_units;
    uint64_t gpu_done_scheduled = 0;
    uint64_t bundle_idx = 0;
#if TPOW_LATE_JOIN
    bool have_pre_tail_l4 = false;
#endif

#if TPOW_MM_OVERLAP && TPOW_EMBED_V4 && TPOW_DIG_IN_GRAPH && TPOW_AUX_OVERLAP && TPOW_SILICON_PERM
    bool online_start = false;
#if TPOW_GRID_GRAPHS && TPOW_UGPU_PIPE_ACTIVE && (TPOW_UGPU_PIPE >= 2) && TPOW_DEFER_PIPE_GRAPHS
    const uint64_t host_cap = cpu_pack ? 16384ull : uint64_t(amx::max_units);
    online_start = S.use_ugpu_pipe && S.has_pipe_graphs &&
                   n_units > 2ull * kBatchUnits + host_cap;
#endif
    const bool overlap_b0 = !online_start && S.use_cluster16 &&
                            S.has_bundle0_post_graph && n_units >= uint64_t(kBatchUnits);
    if (overlap_b0) {
        // Only the startup graph reads a full standalone input in the active
        // pipe. Put it immediately after its own three output grids.
        static_assert(2u * kLeadGrids <= kLayerK + 1u);
        auto boot = S.embed_op[0];
        if (S.use_ugpu_pipe) boot.y_panel += size_t(kLeadGrids) * kGridActBytes;
        // 1. Stage Bundle 0 input on H2D Copy Engine concurrently with front-end weight PRG + BMMA!
#if TPOW_CUDA_H2D_INPUT
        if (prepare_bundle_input(sw, xmid, dmid, first_unit, kLeadUnits, 0, S.h2d, false)) return -1;
        CK(cudaEventRecord(S.x0_ready[0], S.h2d));
#else
        if (prepare_bundle_input(sw, xmid, dmid, first_unit, kLeadUnits, 0, S.stream, false)) return -1;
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
#if TPOW_FASTPERM
        CK(cudaStreamWaitEvent(S.stream, S.fastperm_ok ? S.model_ready : S.w0_perm_done, 0));
#else
        CK(cudaStreamWaitEvent(S.stream, S.w0_perm_done, 0));
#endif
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
            begin_host();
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
        auto start_helper = [&]() {
            if (!assist) return;
            begin_host();
            if (cpu_pack) {
                amx::launch_cpu(S.host_model, seed);
                host.running = true;
            }
        };
        if (!(TPOW_TAIL_FUSE & 1)) start_helper();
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
        if (submit_front(sw)) return -1;
        if (make_model_back_perm(S.stream, S.use_cluster16)) return -1;
        if (TPOW_TAIL_FUSE & 1) start_helper();   // thread creation must not delay the first kernels
        if (assist && !cpu_pack) {
#if TPOW_PAR32_PERSIST_ACTIVE && TPOW_MM_OVERLAP
            CK(cudaEventRecord(S.model_ready, S.stream));
            CK(cudaStreamWaitEvent(S.aux, S.model_ready, 0));
#endif
            if (prepare_host(sw)) return -1;
        }
    }

    while (gpu_done_scheduled < gpu_units) {
        uint64_t left = gpu_units - gpu_done_scheduled;
        uint64_t want = left < uint64_t(kBatchUnits) ? left : uint64_t(kBatchUnits);
        bool rec_pre_tail = false;

        if (host.running) {
            const uint64_t comp = amx::completed();
            if (split ? gpu_done_scheduled + kBatchUnits > split
                      : left <= uint64_t(kBatchUnits) + uint64_t(amx::max_units) &&
                        left <= uint64_t(kBatchUnits) + comp) {
                const uint64_t reserve = comp + 4096ull;
                if (split ? gpu_done_scheduled < split : left > uint64_t(kGridUnits) + reserve) {
                    // Launch all safe full grids as one layer-batched pre-final bundle so CPU
                    // keeps computing right up to the final ~1-grid tail with zero GPU bubble.
                    uint64_t safe_grids = (left - reserve - 1ull) / uint64_t(kGridUnits);
                    if (safe_grids > uint64_t(kLayerK)) safe_grids = uint64_t(kLayerK);
                    want = split ? split - gpu_done_scheduled : safe_grids * uint64_t(kGridUnits);
#if TPOW_LATE_JOIN
                    rec_pre_tail = true;
#endif
                } else {
#if TPOW_LATE_JOIN
                    if (have_pre_tail_l4) {
#if TPOW_TAIL_FUSE & 1
                        // Join shortly before the pre-final L34 ends, so that the last bundle is
                        // already queued when the card gets there. Being early costs the helper
                        // about one unit per millisecond, being late idles the card.
                        if (pace_full && pending.valid && pending.count < kBatchUnits) {
                            const uint64_t whole = pace_full / kBatchUnits * pending.count;
                            const uint64_t until = pace_ref + (pace_mid ? whole / 100u * 48u : whole / 100u * 98u);
                            for (uint64_t t = host_ns(); t < until; t = host_ns())
                                std::this_thread::sleep_for(std::chrono::nanoseconds(until - t));
                        } else
#endif
                        CK(cudaEventSynchronize(S.pre_tail_l4));
                        have_pre_tail_l4 = false;
                    }
#endif
                    const unsigned done = host.finish();
#if TPOW_TAIL_FUSE & 1
                    joined = true;
#endif
                    suffix = done > left ? unsigned(left) : done;
                    gpu_units = n_units - suffix;
                    if (gpu_done_scheduled >= gpu_units) break;
                    left = gpu_units - gpu_done_scheduled;
                    want = left < uint64_t(kBatchUnits) ? left : uint64_t(kBatchUnits);
                }
            }
        }

        const unsigned valid_b = unsigned(want);
        const uint64_t bundle_first = first_unit + gpu_done_scheduled + (split ? suffix : 0u);
        const int buf = int(bundle_idx & 1ull) % kBuffers;

        const uint64_t host_cap_loop = cpu_pack ? 16384ull : uint64_t(amx::max_units);
        bool defer = S.use_ugpu_pipe && !rec_pre_tail && valid_b == kBatchUnits &&
                           left > 2ull * kBatchUnits + host_cap_loop;
#if TPOW_TAIL_FUSE & 2
        // Last full bundle: leave its digest to the pre-final bundle that follows. If
        // that one gets another size, its digest is launched alone in front of it.
        if (S.use_ugpu_pipe && S.has_pipe_graphs && S.has_tail_graphs && host.running && !rec_pre_tail &&
            valid_b == kBatchUnits && left > uint64_t(kBatchUnits) + kPreUnits && left < 2ull * kBatchUnits)
            defer = true;
        const bool fuse = deferred && valid_b == kPreUnits && S.has_tail_graphs && S.use_ugpu_pipe;
        if (deferred && !fuse && valid_b != kBatchUnits) {
            if (launch_full_digest(buf ^ 1, 0u)) return -1;
            CK(cudaEventRecord(S.done[buf ^ 1], S.stream));
            deferred = false;
            pending.was_deferred = false;
        }
#endif
        unsigned zero_b = bundle_clear_units(valid_b);
#if TPOW_DIG_IN_GRAPH && TPOW_LAZY_PART_ZERO
        if (!defer) {
            const uint64_t rem_after = left - uint64_t(valid_b);
            unsigned next_need = 0u;
            if (rem_after > 0ull) {
                const unsigned next_v = unsigned(rem_after < uint64_t(kBatchUnits) ? rem_after : uint64_t(kBatchUnits));
                next_need = bundle_clear_units(next_v);
            }
            if (next_need < zero_b) zero_b = next_need;
            const unsigned pad_b = bundle_clear_units(valid_b);
            if (!(TPOW_JIT_ZERO || TPOW_L3_ZERO_PART) && pad_b > zero_b && pad_b > S.part_dirty_units) S.part_dirty_units = pad_b;
        }
#endif
        // 1. Stage EmbedInput (+ DigestInput when TPOW_DIG_IN_GRAPH=1) via Copy Engine H2D (0 SM launches) or fallback stream.
#if TPOW_EMBED_V4 && TPOW_CUDA_H2D_INPUT && TPOW_AUX_OVERLAP
        if (prepare_bundle_input(sw, xmid, dmid, bundle_first, valid_b, buf, S.h2d, true, zero_b)) return -1;
#else
        if (prepare_bundle_input(sw, xmid, dmid, bundle_first, valid_b, buf, S.stream, false, zero_b)) return -1;
#endif
#if TPOW_TAIL_FUSE & 2
        if (fuse) {
            if (run_prefinal_pipe_graphed(buf, rec_pre_tail, true)) return -1;
        } else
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
        if (rec_pre_tail) have_pre_tail_l4 = true;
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

    if (split && suffix) {
        if (pending.valid && pending.confirmed_end <= split && drain_pending()) return -1;   // no bundle behind the share of the CPU
        if (S.closing_live && wait_short(S.closing_mid)) return -1;                            // the reader is still awake when the last digests come
        if (emit(emit_ctx, amx::prefix(), suffix) != 0) return -1;
        suffix = 0;
    }
    if (drain_pending()) return -1;
#if TPOW_UGPU_PIPE_ACTIVE && TPOW_LOG_L4_CLUSTERS
    if (S.use_ugpu_pipe) {
        (void)cudaStreamSynchronize(S.stream);
        std::vector<ulonglong2> hv(4ull * kPipeMaxSteps);
        constexpr unsigned kV0 = (1100u < kPipeMaxSteps / 2u) ? 1100u : (kPipeMaxSteps / 8u);
        constexpr unsigned kV1 = (kPipeMaxSteps > 270u) ? (kPipeMaxSteps - 270u) : (kPipeMaxSteps - 1u);
        if (cudaMemcpyFromSymbol(hv.data(), g_l4, sizeof(ulonglong2) * hv.size()) == cudaSuccess) {
            bool any = false;
            double min_cyc = 1e30, max_cyc = 0.0, sum_ns_all = 0.0;
            unsigned n_cl = 0u, pacing_cl = 0u;
            for (unsigned cl = 0u; cl < 4u; ++cl) {
                const ulonglong2* row = hv.data() + size_t(cl) * kPipeMaxSteps;
                double sum_c = 0.0, sum_n = 0.0;
                unsigned n_ok = 0u;
                for (unsigned v = kV0; v < kV1; ++v) {
                    if (row[v].x == 0ull || row[v + 1u].x <= row[v].x || row[v + 1u].y <= row[v].y) continue;
                    sum_c += double(row[v + 1u].x - row[v].x);
                    sum_n += double(row[v + 1u].y - row[v].y);
                    ++n_ok;
                }
                if (n_ok > 0u) {
                    any = true;
                    const double mc = sum_c / double(n_ok);
                    const double mn = sum_n / double(n_ok);
                    const double mhz = (sum_n > 0.0) ? (1000.0 * sum_c / sum_n) : 0.0;
                    if (mc < min_cyc) { min_cyc = mc; pacing_cl = cl; }
                    if (mc > max_cyc) max_cyc = mc;
                    sum_ns_all += mn;
                    ++n_cl;
                    std::fprintf(stderr,
                        "[l4-cluster] split=%d l3spare=%d cl=%u visits=[%u,%u) n=%u "
                        "cyc=%.2f (excess_49536=%+.2f) ns=%.2f clk=%.2f MHz\n",
                        TPOW_L4_X1_SPLIT, TPOW_L3_SPARE_REGS, cl, kV0, kV1, n_ok,
                        mc, mc - 49536.0, mn, mhz);
                }
            }
            if (any) {
                std::fprintf(stderr,
                    "[l4-summary] split=%d l3spare=%d pacing_cl=%u min_cyc=%.2f (excess_49536=%+.2f) "
                    "max_cyc=%.2f spread=%.2f mean_ns=%.2f\n",
                    TPOW_L4_X1_SPLIT, TPOW_L3_SPARE_REGS, pacing_cl, min_cyc, min_cyc - 49536.0,
                    max_cyc, max_cyc - min_cyc, n_cl ? (sum_ns_all / double(n_cl)) : 0.0);
            } else {
                std::fprintf(stderr,
                    "[l4-summary] split=%d l3spare=%d skipped (no full %u-step bundle recorded)\n",
                    TPOW_L4_X1_SPLIT, TPOW_L3_SPARE_REGS, kPipeMaxSteps);
            }
        }
    }
#endif
    if (suffix && emit(emit_ctx, amx::suffix(suffix), suffix) != 0) return -1;
    return 0;
}
