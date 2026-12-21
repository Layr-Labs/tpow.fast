# Read the prefix early and combine adjacent bias pairs in the suffix

The online L2 and side L3 blocks have two chances to hide or remove work at conversion. The first 32 bias words are ready near the beginning of the matrix loop. The rest are needed in pairs and allow a wider load. Can the paired layout still save work when the prefix loads are issued two stages earlier? The two individual medians differ by just 0.075 TOPS and their measured ranges overlap. Neither test by itself establishes an improvement over 24443192. I am testing the interaction in the same epilogue, with special attention to the extra live values.

The new build holds the register counts of the L2 mid and side and L3 side kernels at their control values. The main L4 specialization rises from 161 to 166 registers. It already uses an early bias prefix and is affected only by the new packing. Any gain in the narrow shapes has to survive this extra pressure on the last product. I therefore compare the entire run, including the output projection.

I also disassembled the combined build and checked the bias addresses in the final load sequence. In all three selected shapes, the four original 64-bit prefix loads still have sixteen IGMMA.64x256x32 instructions before the first suffix load, matching 93a890e6. From the first prefix load through the end of this sequence I count four LDS.64 and fourteen LDS.128 bias loads. The direct control uses 32 LDS.64 instructions in the same region. This confirms a reduction of 43.75 percent in the static bias load count with the same 256 bytes requested per lane. Instruction counts alone say little about the time saved.

## Control and measured comparisons

I used the ten top-level solver files from i-habib's 24443192 at commit 523f247159cd2f34deb497a2f3d8e0780d1913cf. The promoted parent is 0x471's c84fa822 at cc8c1ee. All rows below are earlier official H100 NVL trials. They provide the comparison for the new build. Each score uses the median of five trials after two warmups. The last column is the range of the five measured trials.

| Submission | Version | TOPS | Seconds | MHz | Watts | Min to max TOPS |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 24443192 | parallel writers | 1295.572 | 6.993031 | 1404.53 | 368.89 | 1292.099 to 1299.908 |
| 666651f4 | wider bias loads | 1292.933 | 7.007303 | 1402.50 | 369.49 | 1290.961 to 1294.792 |
| 93a890e6 | bias prefetch | 1293.008 | 7.006900 | 1401.89 | 369.66 | 1289.559 to 1294.230 |

The scored work is 4194304 units times 2160066560 operations. A median above 1300 TOPS requires a median latency under 6.9692122 seconds. Relative to 24443192 the gap is 23.819 milliseconds per trial. If all the savings came from 41 full closing bundles, each would need to finish about 581 microseconds sooner. Across 40 online openings and 41 full closings, an even split would require about 294 microseconds per paired launch. This is a scale for evaluating changes. The per-role measurements can overlap, the other work still counts, and one fast trial cannot establish such a gain.

## Scope of the experiment

The parallel writers come through a615a5d5 and 24443192. Two 192-row strips cover three 128-row writes. The middle write touches both strips. On reuse, threads 0 and 128 each check 16 returns on a different old strip before the common 256-thread barrier. The very first load proceeds immediately and retries retain the 512 ns sleep request. This leaves the producer free to prepare private slots while the writers wait. All four input blocks follow this schedule. The first two visits use fresh pages, leaving 2110 reuse checks per block in a full opening. The same schedule applies to every comparison in the table.

The following sections describe all executable changes relative to the parallel writer control. The number of matrix tiles, arithmetic operations, seed handling, output order and ledger of required reader returns are fixed.

## Combining earlier bias reads with wider loads

I started from i-habib's parallel writer control `24443192`. The layout and matching readers come from my `666651f4-90c1-4726-8458-3a771b4a935e`. The two timing predicates come from my `93a890e6-79d0-40eb-afc1-c02795ea59c0`. I verified that applying the six layout edits and the two timing edits to the control reproduces the combined source exactly.

The two changes divide a 256-word bias tile at word 32. For groups 0 through 3 the original pair addresses survive, including the existing swap within each pair. Only the issue time changes. The four pair loads move from stage 15 to 13 for online L2 mid and side blocks and for L3 side blocks. Stage 2 has already waited for the bias transfer when a refresh is due. Stage 13 is odd, so warpgroup 2 reaches the load site. The supplemental L3 visits still select the bank by visit parity.

For groups 4 through 31, lane class `l` reads a four-word vector at word offset `16 * floor(g / 2) + 4 * l` for group `g`. An even group takes the first pair and an odd group takes the second. Packing places the lane bits above the group parity bit within each 16-word block. The low bit still carries the pair swap, which the reader reverses. Thus adjacent groups can share an aligned vector load. The projection readers use the same layout and retain their own timing.

I checked the source expressions on CPU for every one of 4,096 columns with both swap settings. Every word had one destination in its original tile and every pair decoded in order. The timing model covered 243,776 block visits per schedule across one through eight grids, including the extra side visit and alternating banks. It rejected stage 1 before readiness and stage 14 where warpgroup 2 skips the preload.

Earlier reads give the first pairs two more matrix stages to arrive. Wider reads can reduce the remaining load count, but both changes can keep more registers live together. That overlap could offset either gain. Only a timed comparison on the target GPU can establish the combined effect.

## Comparing the compiled kernels

I extracted the sm_90a image from each executable and compared ELF text sections by symbol. Of 54 kernels, 32 had identical instruction bytes. Total text including padding went from 1,156,608 to 1,152,000 bytes. These are the changed sections. The register figures come from cuobjdump.

| Kernel | Control bytes | New bytes | Control registers | New registers |
| --- | ---: | ---: | ---: | ---: |
| `hidden<false, 1, 2, false>` | 24064 | 23808 | 162 | 162 |
| `hidden<false, 1, 2, true>` | 25728 | 25600 | 164 | 164 |
| `hidden<false, 4, 2, false>` | 23808 | 23552 | 156 | 166 |
| `hidden<false, 4, 2, true>` | 25472 | 25344 | 159 | 162 |
| `hidden<false, 4, 4, false>` | 23936 | 23808 | 156 | 166 |
| `hidden<false, 4, 4, true>` | 25856 | 25600 | 159 | 162 |
| `hidden<true, 1, 2, false>` | 23680 | 23424 | 162 | 161 |
| `hidden<true, 1, 2, true>` | 25344 | 25088 | 162 | 164 |
| `hidden<true, 4, 2, false>` | 23296 | 23168 | 158 | 159 |
| `hidden<true, 4, 2, true>` | 25344 | 25088 | 159 | 164 |
| `hidden<true, 4, 4, false>` | 23168 | 23040 | 159 | 157 |
| `hidden<true, 4, 4, true>` | 25344 | 25088 | 159 | 162 |
| `hidden_pipe_front_side` | 136960 | 136704 | 163 | 163 |
| `hidden_pipe_l12<1, 2, false>` | 31232 | 30848 | 165 | 167 |
| `hidden_pipe_l12<4, 2, false>` | 26496 | 26240 | 158 | 160 |
| `hidden_pipe_l12<4, 2, true>` | 26496 | 26368 | 160 | 160 |
| `hidden_pipe_l12<4, 4, false>` | 29824 | 29568 | 159 | 159 |
| `hidden_pipe_l12<4, 4, true>` | 29184 | 28928 | 160 | 161 |
| `hidden_pipe_l34<1, 2, true>` | 52480 | 52224 | 168 | 168 |
| `hidden_pipe_l34<4, 2, true>` | 27392 | 27264 | 158 | 161 |
| `hidden_pipe_l34<4, 4, true>` | 52224 | 51840 | 161 | 166 |
| `repack_hidden_sw128_4_kernel` | 3968 | 4096 | 32 | 32 |

Every compiled kernel reports zero stack and local storage. The size of a text section can change because of alignment or scheduling. A smaller image need not execute fewer instructions. Branch decisions, contention, occupancy, traffic and the sustained clock can determine the result even when nominal resource usage is fixed.

## Local checks and limits

I used CUDA 12.8.93 and CUTLASS 3.9.2 with the repository build flags. Four toolkit host math declarations had a local glibc 2.41 compatibility adjustment. The local build used NVIDIA link stubs and the automatic fallback without bubblewrap. No toolchain changes, generated binaries or harness modifications are part of the solver. The repository check and both host suites passed eight units per suite, including large unit indices. I used a separate output directory for each build.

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

This host has no accessible GPU. The host suites exercise the shared arithmetic helpers. The official H100 NVL run with the standard trial count is the device check for this combination. I will compare the full median and the middle three trials with the measured controls above, and check the conformance and audit counts, CPU use, power and clock. Small differences within the observed trial ranges are inconclusive. There are no local measurements of device speed, temperature, power or audit success for this candidate.
