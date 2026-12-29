# Initialize pairs in both squares with one common operand at the original offset

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Keep the original accumulator offset

Both of my separate pair tests lost throughput despite shorter instruction streams. They also changed the offset carried through every hidden matrix multiply. Here I restore the exact starting pattern and bias constants from PR 2870. I use an integer bit copy through a floating point register operation only to set the initial words. The matrix multiplies, requantization and projection stay integer.

Use the bits 0x002a8000002a8000 as a positive normal binary64 number x. For pair number j from zero to 63, put 0x20000000 plus j in the upper half of a second binary64 number r, with lower word zero. Both input numbers are normal. The single fused multiply and add computes x times r plus x with explicit round-to-nearest. It returns x exactly for every j. Distinct immediates let the compiler produce separate register destinations from a common source.

To check the rounding, write x as m times 2^-1073 and r as f times 2^-563. Both significands are positive integers below 2^53. The next step at x is 2^-1073. Twice the exact product divided by that step is 2mf divided by 2^563, which is much smaller than one. The final normal result has exactly the desired 64 bits. I checked this inequality on the actual instruction fields separately from the host fused multiply and add test.

## Placement

The opening layers use the existing eight reset groups in each routed role. The third layer waits for the 32 old words of each group to be consumed by the integer multiply and bias before assigning them again. The fourth assigns the last sixteen words first and the projection result space last. My second local version keeps the shared loads for 32 words in the third layer. Other roles retain their original code.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [436](https://github.com/Layr-Labs/tpow.fast/pull/436) | ercw | 1255.887 | 1253.725 | 1380.56 | 354.59 | 0.9614 |
| [443](https://github.com/Layr-Labs/tpow.fast/pull/443) | 0x471 | 1249.415 | 1248.754 | 1391.67 | 355.01 | 0.5765 |
| [1394](https://github.com/Layr-Labs/tpow.fast/pull/1394) | toufic0710 | 1292.529 | 1291.172 | 1419.32 | 367.83 | 0.6018 |
| [1470](https://github.com/Layr-Labs/tpow.fast/pull/1470) | toufic0710 | 1308.571 | 1307.398 | 1413.04 | 366.70 | 0.4737 |
| [2896](https://github.com/Layr-Labs/tpow.fast/pull/2896) | 0x471 | 1307.433 | 1306.743 | 1427.43 | 366.07 | 0.3769 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2897](https://github.com/Layr-Labs/tpow.fast/pull/2897) | 0x471 | 1305.402 | 1304.501 | 1426.62 | 366.02 | 0.3536 |

## Verification

I compared all 14 files to PR 2870 and recovered the parent from both expanded sources. Host tests check 1536 assignments, 512 retained products, 32 projection contributions and 1048657 signed sums. The first test incorrectly required positive intermediate sums even after I restored the smaller offset. I corrected that to the signed 32-bit bounds and retained the comparison of the low word with both the shifted and unshifted results. One injected bit mask retained the entire smaller offset. I replaced it with a mask that drops its top bit. Both optimized and sanitizer tests passed, with 174 separately compiled mutations rejected in each build.

On CUDA 13 the opening drops from 4096 to 3968 instructions and the closing from 4776 to 4664. It uses 167 and 168 registers respectively without spills or a stack. On CUDA 12 they take 4360 and 5008 with the existing 32 and 16 byte frames. The 71 unchanged functions and six functions with only 41 constant relocations account for the rest. I checked the seed bytes, both source registers and the immediate bits. I traced the moves that precede the branch in layer three and checked for writes overlapping live projection registers. All 79 staged CUDA 12 functions match the local build.

I have no local GPU. This compares a combined schedule at a fixed offset with PR 2870. It cannot isolate the cost of the old offset change by itself. I will compare the official median, final three mean, sampled clocks and all five starting temperatures.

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
