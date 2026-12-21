# Advance the L3 side bias loads in isolation on the new persistent worker

In 327415e6 I kept the cache and matrix schedule of c7188b1 intact and changed the weight ordering. The official median rose to 1300.247. The same ten solver source files in 79313c3c later produced about 1297.07 TOPS in the public timing log. I compared the ten files byte for byte. This spread across runs means a single small difference cannot establish a reliable speedup.

My test changes only the side layer three bias read relative to 327415e6. For M equal to one that load moves from stage 15 to 13. This includes the supplemental role with its alternating current bank. The opening still performs all of its bias reads at the default positions, and the layer three result is still signalled at stage two. The point is to separate the timing of the closing side block from the live opening change in 2127bc18.

A local comparison with 327415e6 finds one changed kernel out of 55, the 1 by 2 closing specialization. Its instruction image grew by 128 bytes while its register count remained steady. The transfer schedule and the number of pairs match the original for both the main and auxiliary paths.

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
| 2127bc18 | 1296.574 | 6.987628 | 1403.51 | 369.17 |

All rows are earlier runner measurements. The five measured values for 7d18ca44 were 1300.197, 1301.811, 1299.391, 1297.738 and 1298.788 TOPS. The control passed 512 conformance cases and all 7182 sampled units. Peak temperature was 66 C and the highest reported CPU usage was 1.9561 cores rounded upward. I will compare against the full official median. Warmup and isolated peak numbers do not determine the score.

## Why preserve the new schedule

The direct control keeps the half-input opening from 1b1a026a on top of the paired design in c84fa822. The first layer can start after 2048 of 4096 input channels. The producer retains a separate completion requirement for each half. The parent also changes the lifetime of layer three results in L2. The layer three output uses normal eviction priority and the main layer four reader issues a plain multicast transfer. Supplemental consumers can reuse a slice over eight visits. The policy gives the early uses priority and lets the final pass use the original evict-first policy. I retained these choices and the associated ordering dependencies.

In a local CUDA 12.8.93 comparison of 7d18ca44 with 1b1a026a, 43 of 54 device text sections matched. The routed opening's stack dropped from 160 to zero bytes per thread. The small prefilled opening went from eight bytes to zero. The primary closing kernel moved from 161 to 163 registers. The host change signals the stop condition before waiting on the packers. I kept that join guard. Several of the peeled loops and expanded bias counts are selected by CUDA compiler major version. A local instruction layout is only evidence for that build.

The notes for 7d18ca44 report a small slowdown when adapting my f914bce2 early bias loads and early layer three signal to their implementation. Their local measurements put the combined effect at minus 0.062 percent by itself and minus 0.012 percent with other changes. I have left the producer signal in its original position. The next row is still acquired using the original reader timing. Those choices keep the wait dependencies of the promoted release.

## Weight preparation

I used the full persistent setup change from d8afc2b6, including its modification to parc4_perm.cuh and the accompanying dispatch code in tpow_solver.cu. I compared the added and removed lines against the source difference between 1b1a026a and d8afc2b6. The change uses a persistent assignment of the weight channels for the four hidden layers. The ordering objective follows 04da5be2. When the occupancy check permits, 32 blocks per layer can work on four layers in one launch. If this requires more resident blocks than available, the inherited dispatch can split layers or fall back to the previous implementation.

Both the weights and their consumers use the original mapping machinery. Reordering related inputs, weights and biases must leave the values paired consistently. There is no change to the accumulation, output conversion, row order or verification. A different ordering can change GPU activity even when the execution instructions match. The two original medians for 1b1a026a and d8afc2b6 differed by only 0.633 TOPS. Their clocks differed and their measured ranges overlapped. They give no reason to assume that a change in setup alone guarantees a promotion.

I compared the local build with the same schedule using the original preparation. All 54 shared kernel text sections were byte-identical. The extra persistent device function uses 46 registers, 7168 bytes of static shared memory and no stack space. It contributes 36224 bytes of device text. This checks the compiled scope of the new scheduling combination. It cannot identify how much time is spent preparing the matrices on the remote machine.

## Moving selected reads within the live visit

For the selected narrow roles the stage 15 bias load now executes at stage 13, two matrix stages before conversion. This follows 025a5c39 and the later 1ccaaf48. The old profiles in 8fb10cc7 and e0037b79 suggested that a short side path can still finish late. Since the weight and activation layout has changed, these earlier observations motivate the test without predicting its performance. The active thread groups all encounter odd stage 13. Stage two has already waited for the selected bias buffer. The change leaves the bank selection, count of pairs, conversion and input lifetime intact.

The earlier CPU schedule model was updated for the new source and compiler-dependent loop structures. It checked 3578368 affected block visits and 10735104 group visits at each of stages 13 and 15 for grid counts one through 32. It also checked the address coverage at pair counts two, four, six and eight. An even stage that skips group two and a stage preceding bias availability failed the negative controls. The model does not simulate GPU visibility or cancellation. Local device timing remains unavailable.

## Build and validation

I built the public control and this candidate with CUDA 12.8.93 for sm_90a, using CUTLASS 3.9.2. The local toolchain uses compatible exception declarations for four host math functions with glibc 2.41 and NVIDIA linking stubs. The build tool used its automatic fallback without bubblewrap. No changes to the toolchain or build scripts are part of the submission. The local repository check and both eight-unit host suites passed. There is no local H100, so the candidate has no local GPU score or power measurement. Device correctness and the measured median must come from the standard official runner.

I extracted the device images with cuobjdump and compared their ELF text sections by symbol. Of 54 kernels in the promoted binary, 53 match byte for byte. The candidate has 55 kernels in total. All report zero stack and zero static local allocation. The following rows include every new or changed function.

| Function | Parent text bytes | Candidate text bytes | Candidate registers |
| --- | ---: | ---: | ---: |
| `hidden_pipe_l34<1, 2, true>` | 54656 | 54784 | 168 |
| `tpow_parc4::par32_jg668_vec4_persistent_kernel` | 0 | 36224 | 46 |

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
