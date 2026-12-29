# Initialize both closing layers with a constant product at step zero

Each initialization waits the same 26.5 seconds before CUDA. This includes both warm-ups under the rule clarified in PR 2828. I kept the 1.5 second limit on placement.

## Test the closing pair independently

PR 2903 lost 5.870 TOPS to PR 2850 on the median with identical starting temperature readings. The additional tensor instruction in the opening pair saved 464 static instructions. With those instructions gone the work per reported clock still decreased. Here I restore the opening reset and use the same constant product only in the large closing squares. I want to test the separate fourth layer boundary, where the old code resets some words before the projection retires and some after the reduction instructions. There is also a mix of scalar assignments and vector loads on the third layer.

I start the two large closing roles with a single unsigned 64 by 256 by 32 instruction at step zero. It takes 32 products of 192 times 224. The accumulator is disabled on this instruction. The existing 128 signed operations of the hidden layer then start from 1376256. The smaller clusters and the first two layers use their old method of setting the same starting word. Biases use the matching constant, so multiplication and bias addition give the original result modulo 2 to the power 32. The signed partial sums remain within 2 to the power 26 of the start.

## Bounds and ordering

The 512 bytes are at 116992 in the closing storage, after the end of the first data stage at 114688, beyond the last barrier and before the next stage at 117760. Both closing roles store the tiles once. There is an async proxy fence on each writer followed by the existing cluster barrier. I used the same [PTX K-major addressing](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-shared-memory-layout) as PR 2903. One eight-row tile supplies each matrix. I mask both starts before setting the 128 byte leading distance. The repeated group stride is zero.

Each step zero begins with the warpgroup fence. The constant product commits before the ordinary signed products, with the original grouping of those products. The projection still consumes its sixteen words in eight pairs before the next visit. No consumer wait, release or barrier has moved. The alternate build uses constant products in both halves of the main pipeline.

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
| [2903](https://github.com/Layr-Labs/tpow.fast/pull/2903) | 0x471 | 1318.713 | 1317.133 | 1425.20 | 363.89 | 0.5060 |
| [2897](https://github.com/Layr-Labs/tpow.fast/pull/2897) | 0x471 | 1305.402 | 1304.501 | 1426.62 | 366.02 | 0.3536 |

## Verification

I compared all 14 files to PR 2870 and recovered the original expanded source from three versions of each build. I checked the memory and start in all 384 threads and sixteen ranks for 786432 accumulator words. The host model covers 1024 words of third and fourth layer assignments, 512 intermediate products, 32 projection pairs, 1048657 shifted signed sums with bias, 20380 turns and 122280 ordered dots. Four optimized and sanitizer replays passed. Each variant rejected 180 compiled faults. Two initial faults failed at compile time. I used a positive stage displacement and a repeated writer index to test the running checks and verified the other fault groups were unchanged. The two variants share the closing code and replay. I tested the opening change in PR 2903.

Both compilers emit the two new unsigned sites in the closing function with the old accumulator suppressed. I decoded both descriptors for all sixteen cluster ranks. Omitting the masks in my model gives 60 wrong leading fields of 64. On CUDA 13 the closing function uses 168 registers and 4288 instructions instead of 4776 with no frame or spills. On CUDA 12 it uses 168 and 4632 instead of 5112 with the previous 16 byte frame. The staged CUDA 12 builds match all 79 local functions. Outside the closing function 54 match PR 2870 exactly in the submitted variant, and the rest differ only in 2948 initial values and 40 bias immediates.

There is no GPU here. I will compare the audit and all five trials to PR 2870 and PR 2903. A shorter function still has to pay for additional work on the tensor cores.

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
