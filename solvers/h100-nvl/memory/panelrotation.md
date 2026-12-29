# Move paired activation panels 256 KiB apart with the same transfer schedule

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Find the possible spacings

The second layer writes a pair of panels that the third reads together. In my PR 2850 the distance between the corresponding words of those panels is 1 MiB. Within a panel, the two sectors written by each warpgroup are 16 KiB apart. I wanted to bring the panels closer with the same TMA descriptors, work per sender and traffic.

I searched the following constrained problem. A 2 MiB page has 512 sectors of 4 KiB. Choose either parity under the existing 0x0ab000 placement mask. Require that all 256 sectors of that parity be covered with disjoint pairs, with one constant positive sector spacing. For each spacing I took the lowest uncovered sector and paired it with the sector one spacing higher. This is forced because all lower sectors are already used. I repeated the test on the 128 lower endpoints to find a second common spacing.

The first spacing can only be 4, 16, 64 or 256 sectors. Each choice permits any of the other three as the second spacing. This result is for the fixed mask model with full coverage and regular pairs. It does not show which page or distance the hardware prefers.

## Address map

I kept 4 sectors for the first distance and took 64 sectors for the second. In the high three bits of each byte offset the old row bits were 18 and 19 and panel parity was bit 20. They are now 19, 20 and 18 respectively. The writer and reader use the same positions. I recompute bit 12 for the placement mask. My local alternative exchanges only bits 18 and 20, keeping bit 19. A separate pilot that exchanged two bits for a 64 KiB panel distance spilled a word. I excluded that implementation. A rotation at 64 KiB also compiled without spills on the closing square in a local CUDA 13 test.

A group of four prefetch steps preserves the low bit of the panel number and the row. The three original exclusive-or distances therefore still reach the next three steps, also in reverse strip order. I kept the 3,953,664 prefetch requests. I want to test the effect of this address change on concurrent stores and reads. It cannot change the amount of data delivered.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2858](https://github.com/Layr-Labs/tpow.fast/pull/2858) | 0x471 | 1322.772 | 1322.314 | 1422.36 | 362.81 | 0.3868 |
| [2866](https://github.com/Layr-Labs/tpow.fast/pull/2866) | 0x471 | 1322.952 | 1322.245 | 1424.80 | 363.01 | 0.3542 |

## Verification

I compared all 14 files to PR 2870 and recovered the parent from both expanded sources. I checked the new expressions against a rotation of the previous byte address and an independent arithmetic formula. An early pilot test compared an address before applying the placement bit with one after it. I corrected that comparison and checked the final page, parity and sector coverage directly.

Of 15814656 activation sectors under two probe labelings, the submitted layout moves 11860992. The other layout moves 7907328. I checked 63258624 writer vectors and 11860992 sectors reached through prefetch, including the direction change on odd strips. I also ran the 20380 turn, 122280 ordered dot, 27525120 guard and 10296 visit count tests. Both optimized and sanitizer tests passed, with 132 separately compiled mutations rejected in each build.

For the submitted build, 73 of 79 device functions are identical to PR 2870. The three writers and three readers keep their instruction counts and register counts in both compilers. The two main squares have 4096 and 4776 instructions on CUDA 13, with 167 and 168 registers and no stack or spills. CUDA 12 retains the 32 and 16 byte frames. The local comparison increased the opening frame from 32 to 40 bytes on CUDA 12. Both staged builds match all 79 corresponding local CUDA 12 functions.

I have no local GPU. I will compare the official median, final three mean, clocks and all five starting temperatures.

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
