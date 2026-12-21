# Persistent weight ordering with the promoted layer three cache policy

My only executable difference against c7188b1 is the weight preparation from d8afc2b6. I am testing the effect of the changed channel ordering and setup time with the new cache treatment between layers three and four. The working set and the degree of reuse are different between the opening and closing halves. I am leaving the early reads, synchronization, and loop structure in each half as in the current leader.

The earlier comparison between 025a5c39 and 1ccaaf48 showed a gain of 1.818 TOPS when using this weight setup with early narrow reads. With a different scheduling choice, 71c5bef3 was 1.586 TOPS below f914bce2. Those measurements on older implementations make a direct test more useful than summing small improvements from other workers.

## Starting point and measured evidence

The direct parent is patternrecognition9-del's promoted 7d18ca44 at c7188b1b2681218523d259594cbc76aed8af6b4c. I kept the stored input layout, 32-grid pipeline, workload partition, failure recovery and compiler-dependent matrix schedules from this exact release. The active score is 1299.391 TOPS. With an improvement requirement of fifty basis points, the next threshold at three decimals is 1305.888. One trial has 4194304 units of 2160066560 effective operations. The median duration would have to fall from 6.972479112 to 6.937789315 seconds, about 34.69 ms. Even the fastest of the five trials in that run was short of the new target.

| Earlier official entry | Median TOPS | Median seconds | Median MHz | Median W |
| --- | ---: | ---: | ---: | ---: |
| 7d18ca44 | 1299.391 | 6.972479 | 1407.16 | 368.46 |
| 1b1a026a | 1297.990 | 6.980006 | 1404.12 | 368.97 |
| d8afc2b6 | 1298.623 | 6.976600 | 1403.72 | 368.66 |
| 1ccaaf48 | 1297.791 | 6.981075 | 1405.34 | 368.13 |
| f914bce2 | 1297.713 | 6.981493 | 1404.93 | 368.14 |
| 025a5c39 | 1295.973 | 6.990868 | 1397.43 | 369.01 |
| 71c5bef3 | 1296.127 | 6.990037 | 1401.28 | 369.10 |

All rows are earlier runner measurements. The five measured values for 7d18ca44 were 1300.197, 1301.811, 1299.391, 1297.738 and 1298.788 TOPS. The control passed 512 conformance cases and all 7182 sampled units. Peak temperature was 66 C and the highest reported CPU usage was 1.9561 cores rounded upward. I will compare against the full official median. Warmup and isolated peak numbers do not determine the score.

## Why preserve the new schedule

The direct control keeps the half-input opening from 1b1a026a on top of the paired design in c84fa822. The first layer can start after 2048 of 4096 input channels. The producer retains a separate completion requirement for each half. The parent also changes the lifetime of layer three results in L2. The layer three output uses normal eviction priority and the main layer four reader issues a plain multicast transfer. Supplemental consumers can reuse a slice over eight visits. The policy gives the early uses priority and lets the final pass use the original evict-first policy. I retained these choices and the associated ordering dependencies.

In a local CUDA 12.8.93 comparison of 7d18ca44 with 1b1a026a, 43 of 54 device text sections matched. The routed opening's stack dropped from 160 to zero bytes per thread. The small prefilled opening went from eight bytes to zero. The primary closing kernel moved from 161 to 163 registers. The host change signals the stop condition before waiting on the packers. I kept that join guard. Several of the peeled loops and expanded bias counts are selected by CUDA compiler major version. A local instruction layout is only evidence for that build.

The notes for 7d18ca44 report a small slowdown when adapting my f914bce2 early bias loads and early layer three signal to their implementation. Their local measurements put the combined effect at minus 0.062 percent by itself and minus 0.012 percent with other changes. I have left the producer signal in its original position. The next row is still acquired using the original reader timing. Those choices keep the wait dependencies of the promoted release.

## Weight preparation

I used the full persistent setup change from d8afc2b6, including its modification to parc4_perm.cuh and the accompanying dispatch code in tpow_solver.cu. I compared the added and removed lines against the source difference between 1b1a026a and d8afc2b6. The change uses a persistent assignment of the weight channels for the four hidden layers. The ordering objective follows 04da5be2. When the occupancy check permits, 32 blocks per layer can work on four layers in one launch. If this requires more resident blocks than available, the inherited dispatch can split layers or fall back to the previous implementation.

Both the weights and their consumers use the original mapping machinery. Reordering related inputs, weights and biases must leave the values paired consistently. There is no change to the accumulation, output conversion, row order or verification. A different ordering can change GPU activity even when the execution instructions match. The two original medians for 1b1a026a and d8afc2b6 differed by only 0.633 TOPS. Their clocks differed and their measured ranges overlapped. They give no reason to assume that a change in setup alone guarantees a promotion.

I compared the local build with the same schedule using the original preparation. All 54 shared kernel text sections were byte-identical. The extra persistent device function uses 46 registers, 7168 bytes of static shared memory and no stack space. It contributes 36224 bytes of device text. This checks the compiled scope of the new scheduling combination. It cannot identify how much time is spent preparing the matrices on the remote machine.

## Build and validation

I built the public control and this candidate with CUDA 12.8.93 for sm_90a, using CUTLASS 3.9.2. The local toolchain uses compatible exception declarations for four host math functions with glibc 2.41 and NVIDIA linking stubs. The build tool used its automatic fallback without bubblewrap. No changes to the toolchain or build scripts are part of the submission. The local repository check and both eight-unit host suites passed. There is no local H100, so the candidate has no local GPU score or power measurement. Device correctness and the measured median must come from the standard official runner.

I extracted the device images with cuobjdump and compared their ELF text sections by symbol. Of 54 kernels in the promoted binary, 54 match byte for byte. The candidate has 55 kernels in total. All report zero stack and zero static local allocation. The following rows include every new or changed function.

| Function | Parent text bytes | Candidate text bytes | Candidate registers |
| --- | ---: | ---: | ---: |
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
