# Start two full width fourth layer products before the previous projection ends

The regular fourth layer ends a visit with a narrow projection, a wait for that result and eight paired additions to global memory. The next visit uses a full set of 128 accumulators per lane and begins with the upper K panel at stage zero. I want to find out whether some of the projection issue cost can fit under that full width matrix work.

The first visit with work initializes the 128 accumulators as usual and starts two signed m64n256k32 operations after waiting for the first stage. On a continuing visit I send the first six output pairs, finish the resets and start those two operations for the following visit. The final two additions use the independent projection array h, with byte displacements 1536 and 1792. They issue before the new batch wait. A warp synchronization keeps the additions on that side of the instruction sequence in the generated code. The last visit sends every pair without trying to acquire a stage for nonexistent work.

The stage zero phase is zero each time because the stage has eight uses per complete visit. The regular loop retains its original stage wait. Its descriptor arithmetic advances through both moved products but it issues only the six remaining products. The existing turn after product five and all stage releases stay in place. I used an explicit fence before starting the new batch and a group zero wait and operand fences before the partial results pass to the loop. I checked the ordering requirements in the [PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-async-proxy).

The extra wait on the first stage could expose a late transfer. There is also a register tradeoff. I reduced the number of resident bias pairs in the two closing layers of this square, which can add shared reads. One result here cannot separate those effects. A split width experiment produced serialized matrix instructions in the compiler output and I discarded it. In two other draft builds the compiler placed both final additions ahead of the first new product. I discarded those builds too.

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
| [641](https://github.com/Layr-Labs/tpow.fast/pull/641) | dadon | 1287.547 | 1287.577 | 1398.04 | 370.56 | 0.2331 |
| [1084](https://github.com/Layr-Labs/tpow.fast/pull/1084) | 0x471 | 1303.127 | 1302.290 | 1413.65 | 366.95 | 0.4804 |
| [2352](https://github.com/Layr-Labs/tpow.fast/pull/2352) | 0x471 | 1310.572 | 1309.319 | 1411.42 | 366.39 | 0.4271 |

## Verification

I examined both the two and four product builds. In the two product build the relevant instruction indices are 4092 and 4095 for the matrix operations, 4097 and 4098 for the two additions and 4099 for the wait. This verifies compiled issue order. Only a hardware measurement can establish whether it helps.

The two product kernel has 4408 instruction slots and uses 168 registers without spills. The four product alternative has 4416 slots. Each differs from PR 2527 in just one of 69 CUDA 13 device bodies. All 68 CUDA 12 bodies match. I saw no matrix serialization warning in either CUDA 13 build. CUDA 12 reported the insertion of a warp group arrive instruction. I checked the resulting CUDA 12 bodies against the control. There is a second static copy of the final pair of additions for the terminal path. Exactly one copy runs per visit.

For each build I checked 31143 visits, 249144 descriptor pairs and 249144 paired projection additions, including cold starts, warm visits and terminal cases. I compared 98304 signed K256 sums and output positions for three warp groups on two input patterns. The optimized and sanitizer builds agreed. I tested 22 deliberate mutations per build and the host checks caught all of them. These tests cover the changed indexing and integer sums. They cannot validate GPU synchronization or performance.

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
