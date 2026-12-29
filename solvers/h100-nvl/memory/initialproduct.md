# Initialize 128 accumulators per thread with one constant integer matrix product

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Replace a sequence of register assignments

The starting word for a signed hidden product does not have to be zero. Initialization adds it to every accumulator and model preparation subtracts it from each bias. Since the final multiply and add use unsigned 32 bit arithmetic, the contributions cancel modulo 2 to the power 32. The 4096 signed terms have total magnitude at most 2 to the power 26. Even with the start, every partial sum fits in a signed word.

For each regular four by four opening square I removed the scalar writes at the end of the visit. Instead, before the first signed multiply of step zero I compute an unsigned 64 by 256 by 32 product. All 32 terms are 192 times 224. With the accumulator disabled this sets every word to 1376256, or 0x00150000. The existing bias adjustment and all other initializers use the new constant too. Every signed multiply still executes. This trades an additional tensor instruction per 128 signed instructions for a shorter epilogue.

## Shared memory and the turn

I used 512 bytes starting at byte 2304 of the opening shared storage. The barrier and table region ends by 2144 and the first active data stage begins at 3072. The first 128 threads write one aligned word each and issue the async proxy fence before the existing cluster barrier. Both inputs stay read only from then on.

I used the [PTX K-major layout](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-shared-memory-layout) without swizzling. Each constant tile has eight rows of sixteen bytes and the next sixteen bytes per row begin 128 bytes later. A zero stride to the next eight rows reuses the same tile. I masked each start to 14 bits after converting to 16 byte units. The new group follows the existing warpgroup fence. It commits before the eight ordinary multiplies and uses the same accumulator shape. No waits or release signals were removed.

I also compiled a two instruction alternative at the original 0x002a8000 value. My first attempt incorrectly doubled the smaller constant, which gives 0x002a0000. A static assertion caught that before any run. The corrected alternative uses sixteen 192 squared and sixteen 224 squared terms per product, then accumulates a second identical product. I chose the single product for the GPU test because it requires less additional tensor work.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [1301](https://github.com/Layr-Labs/tpow.fast/pull/1301) | 0xChqrles | 1305.656 | 1305.831 | 1410.81 | 366.09 | 0.2993 |
| [2061](https://github.com/Layr-Labs/tpow.fast/pull/2061) | espitau | 1307.454 | 1307.496 | 1412.47 | 369.36 | 0.2295 |
| [2278](https://github.com/Layr-Labs/tpow.fast/pull/2278) | 0x471 | 1302.384 | 1303.167 | 1399.66 | 367.60 | 0.2471 |
| [2726](https://github.com/Layr-Labs/tpow.fast/pull/2726) | akki-rock05 | 1307.149 | 1306.680 | 1403.51 | 363.64 | 0.5029 |
| [2898](https://github.com/Layr-Labs/tpow.fast/pull/2898) | 0x471 | 1292.671 | 1291.644 | 1435.14 | 367.38 | 0.4421 |

## Verification

I checked the 14 source files and recovered the parent from the three expanded copies of both builds. I replayed 786432 accumulator starts over all 16 cluster ranks and 1048657 shifted signed sums and bias combinations per candidate. I checked the address of every byte against the repeated eight-row layout and looked for duplicate or missing accumulator coordinates. The host checks also included 20380 turns and 122280 ordered dots. Four optimized and sanitizer tests passed, with 156 independent compiled faults rejected by each version.

I checked the compiled descriptors for both roles in both compilers. Removing the two address masks in my model broke 60 of 64 leading fields per build and compiler. With the masks all 64 matched. Both static unsigned sites ignore the old accumulator. The 128 ordinary signed sites remain in groups of eight. Outside the opening square, 54 of 78 functions match PR 2870 exactly and all other changes are the 2788 starting constants and 40 bias immediates.

The opening kernel falls from 4096 to 3632 instructions at 167 registers on CUDA 13 with no frame or spills. On CUDA 12 it falls from 4488 to 4024 at 168 registers with the prior 32 byte frame. The two product variant has 3640 instructions and 168 registers on CUDA 13. Both staged builds match all 79 local CUDA 12 functions.

I have no local GPU. The CPU model cannot establish the behavior or scheduling of the broadcast on hardware. I will check the official audit, median, last three trials, clocks and all five starting temperatures.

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
