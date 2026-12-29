# Pair the accumulator writes around the final projection

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Initialize the next tile during the closing projection

The routed closing square has two different handoffs. The third layer has to store a full activation tile. The fourth feeds a much smaller projection and then eight 64-bit additions. I kept the original third layer assignments. I changed the fourth layer only in the 4 by 4 route. The aim is to see if the floating point unit can reduce the time that the next tile waits for accumulator registers.

Immediately after committing the projection I assign the last sixteen words, numbers 112 through 127. The source for the projection and its sixteen result words still have to survive to their last read. After the eight contributions in the one-block path I assign words 16 through 111 in groups of sixteen, then the first sixteen. Static checks in that branch require the one-block path and the split at 112. Other routes still use their original instructions. My second local version changes only the middle 96 words.

## Exact register contents

I changed the starting offset from 0x002a8000 to 0x042a8000, adding exactly 2^26. This changes a bit above the lower part of the word. Two copies of the new word give 0x042a8000042a8000. This is a positive, normal binary64 number with biased exponent 66. The high word of the addend is 0x00200000 plus the pair index times 4096. Its low word is zero. For indices zero to 63 every addend is positive and normal with biased exponent 2.

The gap in exponents is 64. One step to the next number at the seed is 2^(66 - 1023 - 52). Even twice the largest addend is smaller than that step. The explicit round-to-nearest addition therefore returns exactly the seed in all 64 cases. I checked the exponent bound separately from a host replay of the additions. I also checked the actual immediate fields and the eight seed bytes loaded from the constant section in the compiled device images.

## Bias correction

The larger offset is common to all four hidden matrices. A signed 4096-term dot product has magnitude at most 2^26, so the new start and every intermediate sum fit in signed 32 bits. The existing bias preparation subtracts the starting offset before multiplication. For a sum D, offset O, bias B and multiplier M, the low word of (D + O) times M plus (B minus O) times M equals the low word of (D + B) times M. This holds even when the low word wraps. The projection uses its original separate starts. The timing comparison includes the changed offset as well as the new assignments.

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

## Verification

I compared all 14 files to PR 2870 and recovered the parent from both expanded sources. I exercised four closing roles with the output and reset arrays sharing the same storage. I checked the order and values of 32 projection contributions and all 512 reset words. I compared 1048657 shifted signed sums with the old and unshifted results. I also retained the 20380 turn, 122280 ordered dot, 27525120 guard and 15814656 activation sector tests. Optimized and sanitizer tests passed for both builds. Each rejected 150 separately compiled faults in the extracted tests.

In CUDA 13 the submitted closing square falls from 4776 to 4712 instructions with 168 registers, no stack or spills. In CUDA 12 it falls from 5112 to 5056 with 168 registers and the existing 16-byte frame. In both, eight of the 64 additions are before the projection wait and 50 follow the last reduction. I checked that no early destination overlaps projection inputs or outputs, and that each reduction reads its result before reuse. Among the 78 other functions, 52 are identical. In the rest I checked every changed instruction against the offset, the corresponding change in the bias constant, or the twelve-byte constant memory relocation. The local and staged CUDA 12 builds agree across all 79 device functions.

I have no local GPU. This checks arithmetic and machine code. A shorter kernel could still have a longer chain of dependencies. I will compare the official median, final three mean, clocks and all five starting temperatures.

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
