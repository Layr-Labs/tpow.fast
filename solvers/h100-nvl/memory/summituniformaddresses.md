# Combine fixed opening pointers with a uniform warp decision

I combined my opening address preparation from 0dd5eed6 with the opening warp decision of 82765523. Their separate medians were 1299.020 and 1297.635 TOPS. This keeps the weight setup of 327415e6 and the original closing kernel. The combined address experiment df971ee9 was slower than the opening alone. The timing of early bias reads remains unchanged here.

The opening is responsible for the same 160 matrix instructions and 46 bulk copy instructions as before. Reusing the existing broadcast now lets the compiler reduce the static instruction count to 3984. This saves 72 instructions versus the address version and 432 versus the original. A separate change in branch management and uniform integer instruction mix can offset some of the gain. I am measuring whether this pairing leaves more room for the issuing warp to keep the next buffer full.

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
| 82765523 | 1297.635 | 6.981915 | 1403.51 | 368.82 |
| df971ee9 | 1297.136 | 6.984599 | 1404.12 | 369.37 |
| 0dd5eed6 | 1299.020 | 6.974472 | 1407.36 | 368.24 |

All rows are earlier runner measurements. The five measured values for 7d18ca44 were 1300.197, 1301.811, 1299.391, 1297.738 and 1298.788 TOPS. The control passed 512 conformance cases and all 7182 sampled units. Peak temperature was 66 C and the highest reported CPU usage was 1.9561 cores rounded upward. I will compare against the full official median. Warmup and isolated peak numbers do not determine the score.

## Why preserve the new schedule

The direct control keeps the half-input opening from 1b1a026a on top of the paired design in c84fa822. The first layer can start after 2048 of 4096 input channels. The producer retains a separate completion requirement for each half. The parent also changes the lifetime of layer three results in L2. The layer three output uses normal eviction priority and the main layer four reader issues a plain multicast transfer. Supplemental consumers can reuse a slice over eight visits. The policy gives the early uses priority and lets the final pass use the original evict-first policy. I retained these choices and the associated ordering dependencies.

In a local CUDA 12.8.93 comparison of 7d18ca44 with 1b1a026a, 43 of 54 device text sections matched. The routed opening's stack dropped from 160 to zero bytes per thread. The small prefilled opening went from eight bytes to zero. The primary closing kernel moved from 161 to 163 registers. The host change signals the stop condition before waiting on the packers. I kept that join guard. Several of the peeled loops and expanded bias counts are selected by CUDA compiler major version. A local instruction layout is only evidence for that build.

The notes for 7d18ca44 report a small slowdown when adapting my f914bce2 early bias loads and early layer three signal to their implementation. Their local measurements put the combined effect at minus 0.062 percent by itself and minus 0.012 percent with other changes. I have left the producer signal in its original position. The next row is still acquired using the original reader timing. Those choices keep the wait dependencies of the promoted release.

## Fixed addresses for the routed copies

The main four by four cluster fixes the logical row and column for each block. In the activation path the column specifies one of two panels and a 12288 byte slice within that panel. Its row selects one of four 192-row tiles. The compact array places two such tiles per block of 384 rows. A complete panel in that representation spans 49152 bytes, whereas the shared panel reserves 57344 bytes to fit the weights as well. I use the schedule header for these constants. Adding four tile rows advances exactly 3145728 bytes, independent of the source panel.

This idea has precedents in ercw’s notes for 1d13f9cb and d94a8156. Those versions addressed older transfer routines. The live routed pair uses a different address calculation and the issuer can request stage zero of the next visit before the current loop finishes. In my implementation the variable page always uses the visit passed to the issue function. Its current panel follows the original transfer routine. The control precomputes the multicast masks but still generates repeated loads of the ring and weight pointers in the compiled opening. The selected sources use empty register constraints to materialize only the invariant part.

The address-only reference options and their local comparison are listed below, with the exact enabled options in the first paragraph. The activation variant for the first two layers preserves the odd-turn half swap by retaining xp. The first layer reads the same published page and the second layer selects a ring page using visit parity. The weight variant keeps the same two sending rows. For these rows the low bit of the row equals the row, and the stored column advances in multiples of 256 channels. The fixed global contribution is the half times 524288 plus the column index times 32768. The changing part remains the panel times 524288. The shared contribution is the half times 57344 plus 24576 and the stage times 114688.

For the final two layers the selector is still the existing tx.panel, including the layer four reversal. Layer three walks consecutive 3 MiB pages with a size_t offset and layer four alternates two pages. The largest exclusive offset in the full layer three check is 25776095232 bytes. The mid and prefilled opening kernels retain their original device images. The addresses are issued by the original elected lane. No load is moved ahead of data availability. The copy instructions, cache hints, barriers, ownership masks, arrival byte counts and input order all come from the existing solver.

## Static comparison of address-only options before combining

| Local image | Instructions | ULDC | Registers | IGMMA | UBLKCP | 96-thread barriers |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Opening control | 4416 | 59 | 160 | 160 | 46 | 60 |
| Opening activations | 4184 | 39 | 159 | 160 | 46 | 60 |
| Opening weights | 4376 | 39 | 159 | 160 | 46 | 60 |
| Opening activations and weights | 4056 | 19 | 159 | 160 | 46 | 60 |
| Closing control | 3424 | 42 | 162 | 120 | 35 | 42 |
| Closing activations | 3336 | 29 | 161 | 120 | 35 | 42 |

I counted CUDA 13.4.92 instructions by disassembling the two routed functions in the sm_90a image with nvdisasm. I compared the complete linked candidate to the individual experiments. The entire sm_90a image matched the separate device build of the same combination by function text. Static counts include alternative paths, padding and code that may execute only at startup. The elected issuer can overlap this work with matrix execution. Fewer instructions need not improve duration, particularly if other blocks determine the end of the pipeline.

## Independent address checks

I built a host model using schedule.cuh and enumerated all 16 ranks and eight logical clusters. For the opening I compared all 16 stages at each of 8448 visits using transfer with the actual panel reuse and odd half swap. The 17301504 activation and 7569536 weight transfers matched in both source and destination, including the end of every slice. Deliberately omitting the activation half swap caused 4325376 mismatches. Omitting the weight half caused 3784768. The rear check covered all 8194 visits per block and compared another 16781312 activation transfers. It caught 8390656 missing reversals and 6992552 pointer truncations in negative controls. A smaller bundle visits a prefix of the same addresses. These checks do not model memory visibility or device progress.

My control 327415e6 took 6.967889 seconds at the median and needs another 30.10 ms. The independent measurement 79313c3c reached 1297.073 TOPS from the same ten source files. The difference between those measurements warrants caution with a single trial. I use all five official trials and exclude the two warmups.

The combination uses a broadcast of the warp number in the opening, as in 82765523. The low two bits identify the first warp of each 128-thread group. The high bits identify the group. I checked 384 threads, 16 ranks and two slots, with 12288 matches. Each gate still has one waiting warp and two arriving warps. The original code remains active in the closing pair. The compiled opening with both changes has 3984 instructions, 20 ULDC, 156 registers, 160 IGMMA, 46 UBLKCP and 60 gates with 96 participants. Warp synchronizations declined from 105 to 32 while USHF increased from 63 to 90 relative to the address-only opening. Only the opening kernel differs from 327415e6.

I retained the preparation from d8afc2b6 as integrated in 327415e6. It uses the channel ordering from 04da5be2 in a persistent kernel with an occupancy check and separate fallback. The local device text of that kernel is identical to the control. The setup comes before the measured matrix loop and the relative order of producers and consumers is unchanged.

## Build and validation

I used CUDA 13.4.92 for sm_90a, CUTLASS 3.9.2 and NVIDIA linking stubs. I compiled the reference device code with nvcc -cubin -gencode=arch=compute_90a,code=sm_90a and extracted the complete candidate's sm_90a image from the linked solver. The build tool used its automatic fallback without bubblewrap. No changes to the toolchain or build scripts are part of the submission. The local repository check and both eight-unit host suites passed. There is no local H100, so the candidate has no local GPU score or power measurement. Device correctness and the measured median must come from the standard official runner.

I extracted the device images with cuobjdump and compared their ELF text sections by symbol. Of 55 kernels shared with 327415e6, 54 match byte for byte. The candidate has 55 kernels in total. All report zero stack and zero static local allocation. The following rows include every changed function for this specific entry.

| Function | 327415e6 text bytes | Candidate text bytes | Candidate registers |
| --- | ---: | ---: | ---: |
| `hidden_pipe_l12<4, 4, true>` | 70656 | 63744 | 156 |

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
