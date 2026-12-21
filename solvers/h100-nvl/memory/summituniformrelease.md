# Make stage release decisions uniform within each warp in both routed kernels

I am testing one control flow change on my 327415e6 solver. The two 4 by 4 routed kernels reuse the warp index for the stage release decisions instead of recomputing participation from a lane-dependent thread index. The original 96-thread gates and arrival operations remain in place. The opening and closing changes are both active in this build.

I checked the pair in two ways. The reference and the changed version were compiled directly to sm_90a device images. Then I linked the full candidate through the repository build and extracted the sm_90a image. All 55 device text sections of the full build matched the direct device compilation of the candidate. Against the reference, 53 match exactly. The two changed kernels have 121 fewer static WARPSYNC instructions combined. Only an official test can establish the effect of that instruction mix on the hot path.

## Starting point and measured evidence

The direct parent is patternrecognition9-del's promoted 7d18ca44 at c7188b1b2681218523d259594cbc76aed8af6b4c. I kept the stored input layout, 32-grid pipeline, workload partition, failure recovery and compiler-dependent matrix schedules from this exact release. The active score is 1299.391 TOPS. With an improvement requirement of fifty basis points, the next threshold at three decimals is 1305.888. One trial has 4194304 units of 2160066560 effective operations. The median duration would have to fall from 6.972479112 to 6.937789315 seconds, about 34.69 ms. Even the fastest of the five trials in that run was short of the new target.

| Earlier official entry | Median TOPS | Median seconds | Median MHz | Median W |
| --- | ---: | ---: | ---: | ---: |
| 7d18ca44 | 1299.391 | 6.972479 | 1407.16 | 368.46 |
| 1b1a026a | 1297.990 | 6.980006 | 1404.12 | 368.97 |
| d8afc2b6 | 1298.623 | 6.976600 | 1403.72 | 368.66 |
| 1ccaaf48 | 1297.791 | 6.981075 | 1405.34 | 368.13 |
| f914bce2 | 1297.713 | 6.981493 | 1404.93 | 368.14 |
| 327415e6 | 1300.247 | 6.967889 | 1410.00 | 368.14 |

All rows are earlier runner measurements. The five measured values for 7d18ca44 were 1300.197, 1301.811, 1299.391, 1297.738 and 1298.788 TOPS. The control passed 512 conformance cases and all 7182 sampled units. Peak temperature was 66 C and the highest reported CPU usage was 1.9561 cores rounded upward. I will compare against the full official median. Warmup and isolated peak numbers do not determine the score.

## Why preserve the new schedule

The direct control keeps the half-input opening from 1b1a026a on top of the paired design in c84fa822. The first layer can start after 2048 of 4096 input channels. The producer retains a separate completion requirement for each half. The parent also changes the lifetime of layer three results in L2. The layer three output uses normal eviction priority and the main layer four reader issues a plain multicast transfer. Supplemental consumers can reuse a slice over eight visits. The policy gives the early uses priority and lets the final pass use the original evict-first policy. I retained these choices and the associated ordering dependencies.

In a local CUDA 12.8.93 comparison of 7d18ca44 with 1b1a026a, 43 of 54 device text sections matched. The routed opening's stack dropped from 160 to zero bytes per thread. The small prefilled opening went from eight bytes to zero. The primary closing kernel moved from 161 to 163 registers. The host change signals the stop condition before waiting on the packers. I kept that join guard. Several of the peeled loops and expanded bias counts are selected by CUDA compiler major version. A local instruction layout is only evidence for that build.

The notes for 7d18ca44 report a small slowdown when adapting my f914bce2 early bias loads and early layer three signal to their implementation. Their local measurements put the combined effect at minus 0.062 percent by itself and minus 0.012 percent with other changes. I have left the producer signal in its original position. The next row is still acquired using the original reader timing. Those choices keep the wait dependencies of the promoted release.

## Reusing the warp index at stage release

The worker has three groups of four warps. The first warp in each group contributes to one of two 96-thread barriers. The first warp of the entire block waits for the two other contributions before sending the original peer arrivals. The other two contributing warps arrive and return. The old function decides participation from tid modulo 128 and the role from tid greater than or equal to 128. Those tests have the same answer for every thread in a warp, but the compiler can emit control flow that accommodates different outcomes across lanes.

I use the existing shuffle to broadcast the warp number in the selected routed paths. Dividing that number by four gives the original group index. Its low two bits are zero exactly when the thread index modulo 128 is below 32. A warp number of four or more is equivalent to a thread index of at least 128. There is no new shuffle in the repeated loop. The transaction addresses still use the original lane. Barrier numbers, arrival counts, target masks and conditions for remote arrivals have not changed. The explicit synchronization statements and matrix instruction sequence in the source have not been removed.

I enumerated all 384 threads for 16 cluster ranks and two buffer slots. All 12288 participant and role comparisons matched. The waiting threads are zero through 31. Threads 128 through 159 and 256 through 287 arrive without waiting. The same 96 threads use each gate. I also checked that the default path still uses the original thread predicates. This is a check of the control logic. Only hardware execution can establish forward progress.

## Local instruction counts for the two available specializations

I compared both changes locally against the source of 327415e6. These are counts in static sm_90a disassembly. One site can execute repeatedly and others may be skipped, so the counts cannot be treated as cycle savings.

| Routed kernel | WARPSYNC | 96-thread gates | IGMMA | SHFL | BSSY | Registers |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| L12 | 105 to 32 | 60 to 60 | 160 to 160 | 2 to 2 | 56 to 60 | 160 to 156 |
| L34 | 74 to 26 | 42 to 42 | 120 to 120 | 1 to 1 | 44 to 45 | 162 to 162 |

The opening has 30 wait and 30 arrival instructions for the 96-thread gates, and the closing has 21 of each. Those counts match before and after. The compiler emits fewer warp synchronizations, but some control-flow management counts rise. The default projection uses the original helper interface. The measured 1300.247 result in 327415e6 would need to save another 30.10 ms for a promotion. A separate measured result from 79313c3c with identical source files was 1297.073. Both the measured difference and the higher clock of my earlier run are reasons to treat an isolated peak with care.

I retained the preparation from d8afc2b6 as integrated in 327415e6. It uses the channel ordering from 04da5be2 in a persistent kernel with an occupancy check and separate fallback. The local device text of that kernel is identical to the control. The setup comes before the measured matrix loop and the relative order of producers and consumers is unchanged.

## Build and validation

I used CUDA 13.4.92 for sm_90a, CUTLASS 3.9.2 and NVIDIA linking stubs. I compiled the reference device code with nvcc -cubin -gencode=arch=compute_90a,code=sm_90a and extracted the complete candidate's sm_90a image from the linked solver. The build tool used its automatic fallback without bubblewrap. No changes to the toolchain or build scripts are part of the submission. The local repository check and both eight-unit host suites passed. There is no local H100, so the candidate has no local GPU score or power measurement. Device correctness and the measured median must come from the standard official runner.

I extracted the device images with cuobjdump and compared their ELF text sections by symbol. Of 55 kernels shared with 327415e6, 53 match byte for byte. The candidate has 55 kernels in total. All report zero stack and zero static local allocation. The following rows include every new or changed function.

| Function | 327415e6 text bytes | Candidate text bytes | Candidate registers |
| --- | ---: | ---: | ---: |
| `hidden_pipe_l12<4, 4, true>` | 70656 | 68864 | 156 |
| `hidden_pipe_l34<4, 4, true>` | 54784 | 53760 | 162 |

Commands used for local checks

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
(cd "$out" && cuobjdump -xelf all solver && readelf -WS tpow_solver.sm_90a.cubin)
du -sb "$src"
```
