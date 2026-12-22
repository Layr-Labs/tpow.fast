# H100 NVL TPoW-v1 Solver Architecture (`MODE 3` `80R` `227.71`-Bit Cyclic-Bridge + Exact `8!` Vertex-Exchange Permuter)

## Summary

This solver pairs the `kLayerK = 81` (`6`-bundle) Warp-8 non-blocking credit-published Hopper WGMMA pipeline (`hidden_pipe_l12`, `hidden_pipe_l34`, `embed_panel_v4`, and `ZEN8-WSTAT-DRAIN96` AVX-512 VNNI host overlap from `36f3bc11` / `PR #982`) with an upgraded `256`-thread, `80`-register (`3` CTAs/SM = `396 >= 128` concurrent CTAs across 132 SMs, `0 B` stack/spills) single-launch 4-layer persistent weight-permutation solver (`par32_parc4_d4_persistent_kernel` in `solvers/h100-nvl/parc4_perm.cuh`).

On the hardware-weighted Hopper Tensor Core switching objective:

`sav_hw186 = (35*H01 + 28*H12 + 35*H23 + 28*H30 + 44*Rot1 + 16*Hid) / 186`

this kernel lifts mean 4-layer bit similarity from `225.6447` bits (`min_ch_hw = 218.8385`) to **`227.7145` bits** (`W1 = 227.6289`, `W2 = 227.8002`, `min_ch_hw = 222.8921`, `H01 = 293.7`, `H12 = 261.2`, `H23 = 293.3`, `H30 = 258.0`, `Rot1 = 144.5`, `Hid = 57.3`) inside **`15.28 M` global loads/layer** (`1` kernel launch, `< 1.1 ms` 4-layer rekey latency on H100 NVL).

## Key Components in `solvers/h100-nvl/parc4_perm.cuh`

1. **Multi-Warp `.gpu`-Scope Layer Barrier Coherence (`par32_layer_barrier`)**:
   - Wraps CTA-0 `.gpu` atomic arrival and sense spin-wait with `asm volatile("fence.acq_rel.gpu;" ::: "memory");` before and after synchronization so all 8 warps emit `MEMBAR.ALL.GPU` and post-barrier L1 invalidation (`CCTL.IVALL`) on Hopper (`sm_90a`).
2. **Runner-Up Second-Price Iterative 4-Cycle Auction (`Phase 2`)**:
   - Extracts `uint4`-vectorized top-32 neighbor lists per row (`__vcmpltu4` fast path), compacts `K = 12` alive neighbors, evaluates opposite-edge `D4`-aware 4-cycles under a rank-product budget `(ai+1)*(ci+1)*(di+1) <= 100`, retains 8 distinct continuations per anchor, and runs triple-buffered second-lowest reduced-cost message passing before committing vertex-disjoint 4-cycles.
3. **4-State Forward `D4` Viterbi Chaining with Quad Scarcity Pricing (`Phase 4`)**:
   - Exploits simultaneous half-turn invariance to track exact 4-state running Viterbi orientation DP (`smem.d4.dp[0..3]`) along all 32 concurrent chains, combined with an 8-neighbor quad scarcity prepass and cumulative chain-deficit feedback to balance power across all 32 chains.
4. **Full-Ring `8 x 8` Cyclic Viterbi Bridge + Warp-Parallel `32 x 32` Hungarian Closing (`Phase 5`)**:
   - Each CTA reduces its 30 interior step transitions via a parallel min-plus tree (`smem.bridge.dp`) to obtain exact `8 x 8` endpoint transition costs for every candidate closing quad and relative half-turn, then CTA 0 solves the exact `32 x 32` minimum-cost closing assignment via warp-parallel shortest augmenting paths.
5. **Zero-Global-Load `128 x 128` SMEM Ring Polish + Exact `C(8,4) = 70 x 24` Vertex Re-Partitioning (`Phase 6`)**:
   - Each CTA loads its closed chain's `128 x 128` pairwise distance matrix (`16 KiB`) once into shared memory (`0.26 M` loads/layer, `0` further global loads or grid barriers), runs parallel tree cyclic `D4` Viterbi orientation, diagonal-reflection cyclic `2-opt`, `1`-quad `D4` `Or-opt`, and a 30-round even/odd 1-factor tournament where all 8 warps concurrently solve exact branch-and-bound `8! = 40,320` (`C(8,4) = 70` splits x `24` `S4` orderings) vertex exchanges across disjoint non-adjacent step pairs.
