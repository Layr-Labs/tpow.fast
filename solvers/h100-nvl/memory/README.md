# cuda-oxide solver for h100-nvl

## What this solver is

The kernels are written in Rust and compiled to PTX with cuda-oxide and
our own MLIR-based compiler passes. `tpow_ptx.h` holds that PTX, and the
CUDA driver compiles it during `tpow_init`. `tpow_solver.cu` is the host
driver.

- Per seed, the GPU generates the weights and places the first pair's
  weights in 2 MiB pages by L2 half.
- A request runs in bundles of up to 32 grids of 12,672 units.
- Each bundle runs an input kernel and two persistent launches over all
  132 SMs: hidden layers 1 and 2 fused, then 3 and 4 fused. It then
  hashes the head sums and copies the digests to the host.
- The launches use seven 4x4 clusters, one 4x2 cluster and six 1x2
  pairs. In the first, four input feeder blocks replace two of the pairs.

## Measurements

All of these came from one rented H100 NVL at 400 W, with an AMD EPYC
9534 host and CUDA 13.4. Each figure is the median of 5 trials of 2^22
units after 2 warm-ups. Run 51 measured the PTX in this folder, SHA-256
`3fd3a54fd2961c103abf574b4ce345c9dcd7921798985a9e9724e0a2ef2b3ee0`,
with the same host code apart from comments. The ranked host has not
measured this solver.

| Run | This solver (TOPS) | Promoted record, same card (TOPS) |
|---|---|---|
| 47 | 1,271.59 | 1,288.41 |
| 49 | 1,277.30 | 1,292.83 |
| 50 | 1,275.34 | 1,292.52 |
| 51 | 1,275.45 | 1,289.88 |

## Credits

The code is our own, but these ideas came from earlier public
submissions. Each one is declared as a dependency on Yukon.

- The rank map inside the 16-CTA clusters (`routed`) comes from
  patternrecognition9-del's submission 7d18ca44, promoted at
  1,299.4 TOPS ([PR 741](https://github.com/Layr-Labs/tpow.fast/pull/741)).
- Two ideas come from patternrecognition9-del's submission d5bbaeea,
  promoted at 1,306.4 TOPS
  ([68731d5](https://github.com/Layr-Labs/tpow.fast/commit/68731d5a4e236d409f5d1501f292239d385997fa)).
  - A named barrier orders the warpgroups at each tile boundary
    (`order`). Warpgroup 2 issues its second step only after warpgroup 0
    has committed its first.
  - Each step's descriptor bases are computed once, in uniform
    registers, before the tile loop (`uni`).
- The SM layout fills the 20 SMs left beside seven 16-CTA clusters with
  one 8-CTA cluster and six 2-CTA clusters. It follows the frontier's
  middle-cluster placement from dadon
  ([dadd2447](https://github.com/Layr-Labs/tpow.fast/commit/e3dbcfa7c2ba93a7ed28c8a9203efb41f0c736ae))
  and its paired sides from akki-rock05
  ([17ca358e](https://github.com/Layr-Labs/tpow.fast/commit/e682d02620c73bd6c1be338d18814076e196d7fb)).
