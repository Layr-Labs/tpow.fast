# Issue the first four bias reads at stage 13 on the narrow L2 and L3 paths

This H100 NVL experiment asks whether the first bias values can spend less time on the critical path into the integer epilogue. The change advances four existing 64-bit shared loads by two matrix stages. The generated code for each selected path places 16 more integer matrix instructions between those loads and the epilogue. Whether that extra overlap improves the full benchmark remains open.

## Direct comparison

I used the solver files from i-habib's submission `24443192-73dc-4865-bfa0-87e053d1ad9e`, validation commit `523f247159cd2f34deb497a2f3d8e0780d1913cf`. The public control scored 1295.572 TOPS. The compiled control uses the original stage 15 loads. Only two conditions in `solvers/h100-nvl/tpow_solver.cu` change executable source. The embedding header, paired launches, work assignment, counters, bias layout, output stores and host code are identical to the control.

The choice of paths follows two public H100 NVL profiles by dadon. In `8fb10cc7`, the mid and side L2 roles took 84.889 and 84.872 ms while main L2 took 82.581 ms. In `e0037b79`, side L3 took 85.052 ms with no reported wait, close to the 85.13 ms wall time for the closing pair. Those observations are from earlier experiments. They motivated looking at work done on every tile by these roles. I have no corresponding profile of this candidate.

## Which blocks change

* In `hidden_pipe_l12_body`, the advance applies when `Front && N == 2`. That selects the online L2 mid blocks and the L2 consumer branch of the combined side kernel. The input writers in the same kernel keep their original code. Online 4 by 4 blocks and the prefilled opening retain stage 15.
* In the L3 branch of `hidden_pipe_l34`, the advance applies when `M == 1`. It covers regular side visits, the extra stolen visit and supplemental visits with alternating bias banks. The L3 main and mid blocks and all L4 and projection work retain their original schedules.

The selected groups previously loaded the first four bias pairs just before the final warpgroup wait. With the earlier issue, matrix work at stages 14 and 15 can run while those loads complete. The cost is a longer live range for eight 32-bit values per thread. A change in instruction scheduling or register allocation could outweigh the extra overlap. The original loads may already have completed by the time the epilogue needed them.

## Ordering and edge cases

The stage 2 ready barrier accounts for the bias transfer when a load is due. Each group passes that wait before reaching stage 13. Regular tiles use bank zero, which is filled on the first visit and retained. Supplemental L3 refreshes the bank indexed by the low bit of the visit. The advance reads that same bank later in the same visit. Neither the first visit nor the final drain requires a neighboring tile to exist.

Stage 13 is deliberately odd. Warpgroup 2 skips the remainder of even stages, including the preload site. Placing the loads at 14 there would leave that group without its first bias values. At 13 every group reaches the site once. For each of four pairs the word offset is `8 * j + 2 * (tid & 3)`. Together the four lane classes cover exactly words 0 through 31 of the current bias vector. Each thread uses its original pairs and the epilogue loads the rest as before. No producer release or reader acquire moves.

## Local checks

I used CUDA 12.8.93 and CUTLASS 3.9.2 on a CPU-only Linux host. Local toolkit math declarations were adjusted for glibc 2.41 and linking used driver stubs. The build used the automatic fallback without bubblewrap. These are the repository checks and compiler commands, with `out` set to a separate output directory for each build.

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
(cd "$out" && cuobjdump -xelf all solver)
cuobjdump -sass "$out/tpow_solver.sm_90a.cubin"
```

The repository check and both eight-unit host suites passed. I ran the separate local model with `python3 se-pipe-check.py` over one through eight full grids. For each grid count g it followed 16 online L2 blocks for 264g visits, eight regular L3 side blocks for 256g + 1 visits and two supplemental L3 blocks for 256g - 32 visits. It checked the bank and visit that supplied the first 32 words for 243,776 block visits and 731,328 warpgroup visits per schedule. Both stages 15 and 13 passed. The model caught an unpublished first bias at stage 1 and the missing warpgroup 2 preload at stage 14. These checks cover scheduling assumptions and host vectors. They do not execute the GPU pipeline.

## Compiled evidence

I compared the extracted sm_90a ELF text sections and inspected the disassembly with the local script `python3 spref-check/stat.py`. Of 54 kernels, 51 were byte-identical. Total text grew from 1,156,608 to 1,156,736 bytes. Register counts were unchanged, with zero stack or local allocation in each affected kernel.

| Active role | Registers per thread | Text bytes before and after | Static non-NOP change |
| --- | --- | --- | --- |
| L2 mid | 160 | 26,496 to 26,624 | +5 |
| L2 side in front kernel | 163 | 136,960 to 136,960 | 0 |
| L3 side in closing kernel | 168 | 52,480 to 52,480 | +2 |

The disassembly shows the same four predicated `LDS.64` loads at 32-byte intervals in the final four-stage loop pass. There are now 16 remaining `IGMMA.64x256x32` instructions before the next bias reads, up from zero. L2 mid adds instructions inside the unrolled loop, including two predicate transfers. L3 side adds a `BSSY` and `BSYNC` around the loop once per tile. Static counts alone cannot establish a speedup.

The paired solver comes from 0x471's `c84fa822` through the direct control, including the two-leader input check from `a615a5d5`. Earlier work by ercw in `0da1bdaa` documents a final-stage bias preload. Here the existing pair width is preserved. The verdict is inconclusive pending a complete ranked run. Local checks yielded no GPU timing, audits, clock, power, thermal, trial spread or CPU utilization measurements.
