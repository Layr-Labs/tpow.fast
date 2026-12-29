# Read a pair of panels 16 KiB apart with 64 KiB between their sectors

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Find the possible spacings

The second layer writes a pair of panels that the third reads together. In my PR 2850 the distance between the corresponding words of those panels is 1 MiB. Within a panel, the two sectors written by each warpgroup are 16 KiB apart. I wanted to bring the panels closer while preserving the TMA box shapes, work per sender and traffic.

I searched the following constrained problem. A 2 MiB page has 512 sectors of 4 KiB. Choose either parity under the existing 0x0ab000 placement mask. Require that all 256 sectors of that parity be covered with disjoint pairs, with one constant positive sector spacing. For each spacing I took the lowest uncovered sector and paired it with the sector one spacing higher. This is forced because all lower sectors are already used. I repeated the test on the 128 lower endpoints to find a second common spacing.

The first spacing can only be 4, 16, 64 or 256 sectors. Each choice permits any of the other three as the second spacing. This result is for the fixed mask model with full coverage and regular pairs. It does not show which page or distance the hardware prefers.

## Two small distances

The two shortest legal distances are 16 and 64 KiB. I tried both assignments. The submitted version uses 16 KiB between panels and 64 KiB between the two sectors in each group. This brings a pair of corresponding activation panels 64 times closer than in PR 2850. It also widens the stride within each group by a factor of four. I retained the original six handles per pair of strips and the original number of probes. This test is about the distribution of concurrent accesses to a page. It does not reduce bytes transferred.

Panel parity moves from bit 20 of the byte address to bit 14. The sector selector moves from 14 to 16. Bits 16 through 19 move up one place. I recompute bit 12 with the same measured label and placement mask. In the local comparison the panels are 64 KiB apart and sectors stay 16 KiB apart. Both retain bits 13 and 15 for the step within a block of four, so the existing prefetch offsets still work. I changed the sector pitch on all three input descriptors through the same constant that controls the writes.

I selected the submitted order because the shared page offset calculation compiled to a shorter large closing kernel, and because this is the first of my recent tests to move the sector selector itself. Instruction count is a weak predictor of measured performance.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2899](https://github.com/Layr-Labs/tpow.fast/pull/2899) | 0x471 | 1323.088 | 1322.240 | 1423.18 | 363.08 | 0.3531 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2858](https://github.com/Layr-Labs/tpow.fast/pull/2858) | 0x471 | 1322.772 | 1322.314 | 1422.36 | 362.81 | 0.3868 |
| [2866](https://github.com/Layr-Labs/tpow.fast/pull/2866) | 0x471 | 1322.952 | 1322.245 | 1424.80 | 363.01 | 0.3542 |

## Verification

I checked the 14 source files and restored the parent in three expanded copies per candidate. I compared the new addresses against both an arithmetic model and a bit permutation of the old offsets, including the previous 16 KiB sector distance in the parent. Under the two page labelings the submitted order moves 15320448 of 15814656 sectors. The alternate moves 14826240. I checked the complete page coverage, all 63258624 writer vectors and 11860992 prefetched sectors in the replay. The 20380 turns and 122280 ordered dots also passed.

The first version of one injected error cleared the low panel bit on the writer. Writers pass even panel indices there so that edit changed nothing. I forced the bit on and reran the affected group. I compared all 138 edits with the original list, with that one change alone. The tests rejected all 138 separately compiled faults in each candidate. Four optimized and sanitizer runs passed.

Against PR 2870 the same 73 of 79 device functions match under CUDA 12 and 13. I checked the instruction counts for both main kernels and matched the types and counts of the tracked matrix, global load and store, transfer and barrier operations. CUDA 13 retains 4096 instructions in the opening and changes 4776 to 4768 in the closing. The other layout had 4792. All three builds of the opening use 167 registers on CUDA 13 and the closing uses 168. Neither layout has a CUDA 13 frame or spills. CUDA 12 retains the 32 and 16 byte frames. The staged versions match their corresponding CUDA 12 builds across all 79 functions.

I have no local GPU. I will compare the official medians, final three means, clocks and the readings at all five starts.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
