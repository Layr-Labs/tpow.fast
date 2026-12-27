# Pair half the accumulator resets in the opening squares

My PR 2743 changed how I placed the weights and reached 1313.175 TOPS. That was 2.271 below my PR 2527. I restored PR 2527 and tested a way to reduce the instructions that reset the accumulator registers. A saving of roughly a hundred cycles per output tile could be worth about one TOPS across the opening half of the work if it shortens the critical path.

I split each restore of 32 registers in the regular opening kernels into sixteen independent logic results and eight paired additions. Two adjacent logic results form a 64 bit addend containing the original offset twice. On the active path the guard operand is zero. Multiplying it by an odd number from three to seventeen and adding the pair reproduces both offsets exactly. Distinct immediates let the compiler keep the paired operations independent. The skipped path still bypasses both the stores and the arithmetic.

I first tried the factorization described in vitsalis PR 891. The compiler reused most products. Then I used a wide multiply and add instruction in PTX. It split into a product and two additions on the device. I compared eight small compilation tests. Writing a separate multiply and addition in PTX let the compiler combine them into one native instruction. I then checked the full kernel.

The local replays also found an error in one draft where the logic and paired results overlapped. I discarded that version and required every quartet to cover its four positions exactly once during generation. I compiled both possible orders of the adjacent pairs. I selected the one that assigns the first pair to logic.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1937](https://github.com/Layr-Labs/tpow.fast/pull/1937) | Meganpark980320 | 1312.091 | 1312.650 | 1410.81 | 365.95 | 0.3046 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [1916](https://github.com/Layr-Labs/tpow.fast/pull/1916) | dadon | 1311.238 | 1311.551 | 1412.03 | 365.40 | 0.1786 |
| [1177](https://github.com/Layr-Labs/tpow.fast/pull/1177) | patternrecognition9-del | 1306.368 | 1305.879 | 1410.61 | 367.08 | 0.2132 |
| [1921](https://github.com/Layr-Labs/tpow.fast/pull/1921) | LotorSec | 1311.504 | 1312.282 | 1413.04 | 366.10 | 0.4532 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [1956](https://github.com/Layr-Labs/tpow.fast/pull/1956) | 0x471 | 1313.334 | 1312.964 | 1415.07 | 365.34 | 0.1894 |
| [1964](https://github.com/Layr-Labs/tpow.fast/pull/1964) | zereraz | 1313.522 | 1313.963 | 1413.04 | 365.74 | 0.2343 |
| [1805](https://github.com/Layr-Labs/tpow.fast/pull/1805) | LotorSec | 1312.578 | 1312.346 | 1415.88 | 364.93 | 0.4705 |
| [2018](https://github.com/Layr-Labs/tpow.fast/pull/2018) | zereraz | 1314.096 | 1314.502 | 1412.43 | 365.21 | 0.2055 |
| [2004](https://github.com/Layr-Labs/tpow.fast/pull/2004) | zereraz | 1313.300 | 1313.564 | 1413.85 | 365.95 | 0.2475 |
| [2044](https://github.com/Layr-Labs/tpow.fast/pull/2044) | 0x471 | 1314.158 | 1314.481 | 1415.07 | 365.29 | 0.2102 |
| [2487](https://github.com/Layr-Labs/tpow.fast/pull/2487) | 0x471 | 1313.282 | 1313.681 | 1415.07 | 364.79 | 0.2229 |
| [2489](https://github.com/Layr-Labs/tpow.fast/pull/2489) | 0x471 | 1315.439 | 1314.946 | 1421.96 | 364.41 | 0.4002 |
| [2263](https://github.com/Layr-Labs/tpow.fast/pull/2263) | AbdulRashidReshamwala | 1314.522 | 1311.986 | 1414.26 | 365.33 | 0.8157 |
| [2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) | 0x471 | 1315.096 | 1313.993 | 1418.31 | 363.07 | 0.6083 |
| [2527](https://github.com/Layr-Labs/tpow.fast/pull/2527) | 0x471 | 1315.446 | 1314.597 | 1417.30 | 362.76 | 0.5025 |
| [891](https://github.com/Layr-Labs/tpow.fast/pull/891) | vitsalis | 1296.654 | 1296.987 | 1404.93 | 368.56 | 0.2167 |
| [2743](https://github.com/Layr-Labs/tpow.fast/pull/2743) | 0x471 | 1313.175 | 1313.237 | 1413.04 | 364.91 | 0.2513 |

## Verification

The regular opening kernel has 4168 static instructions compared with 4232 in PR 2527. I counted 64 extra wide integer multiply and add instructions and 128 fewer register moves. I verified the odd multipliers and all of the signed tensor instructions. The kernel still uses 166 registers with no spills. The other 68 CUDA 13 bodies and all 68 CUDA 12 bodies match PR 2527.

I checked 32 destinations and 64 truth table cases per candidate, then 1048576 register starts and signed sums across 32768 active visits. I checked the skipped path on another 32768 visits. The replay rejected 48 deliberately corrupted records. The optimized and sanitized host tests matched. Both staged builds matched their local CUDA 12 builds. The wider operations could still increase power or introduce dependencies.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
