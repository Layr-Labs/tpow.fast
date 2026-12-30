# Use a register for the last activation fragment and reset eighty values after projection issue

## Experiment

I made two changes to the regular closing block of PR 3053. First I moved the last use of one activation panel forward so that the projection weights can arrive earlier. Then I moved eighty accumulator starts behind the last projection multiply to reduce the amount of work after its wait. I want to see whether these intervals can overlap useful work in the same build. PR 3125 was still in validation at preparation of this note.

## Before the projection

Each of the three groups reads the last 32 channels of its first panel into four registers per lane after checking activation readiness. A warp uses one ldmatrix instruction. The low bit of the register index selects the next eight rows and the high bit selects the next sixteen bytes. This keeps the original swizzle and the original signed products. Group one starts on the lower panel. Groups zero and two start on the upper panel. I kept one persistent bias pair here to make space. The others come from the original shared array.

In step fifteen the fourth product uses registers for activations. The large commits end after products three, four, six and eight. Group two can release its first activation panel once the first three shared operations have retired. The fourth uses a separate shared weight panel. There is a proxy fence after the register loads. The existing synchronization of all 128 threads still precedes the handoff on barrier 10. Only the upper 8192 bytes at offsets 191488 through 199679 are reused for the weight transfer. Group one still waits for the first four products before its own activation vote. I retained the extra phase observation in warp zero from PR 2870.

## After issue

I retained the final large wait, all eight small products, both issue signals and the final wait for the small products. Between two compiler markers I generate eighty of the 128 starts for the next square. Each value still has the same offset. I checked the actual instruction order in each build because markers alone do not prove where the compiler places the resets.

Relative to the last large wait, the first and eighth small products move from 318 and 342 to 312 and 325 in my CUDA 13.4 build. The two signals follow at 327 and 328. All eighty selected starts fall between the last small product and its wait at 412. Two more occur before the final reduction and 46 after it. The last reset is 73 slots past the small wait instead of 133. The wait itself moves later by 64 slots. These positions do not measure elapsed time. The larger reset group could compete with reduction or delay the next block.

## Controls

I also built a 64 reset version. Its small wait was at 396 and the last reset was 89 slots later. Both versions use 4696 instructions, 168 registers and zero stack bytes on CUDA 13.4. The closing region uses 1983 slots with 16 dependency waits. A separate 96 reset build without the early transfer showed why I also check wait counts. The stack was empty but the compiler serialized the matrix work.

I compared the operand and reset regions independently with PR 3125 and PR 3123 under CUDA 13.4 and 12.8. The verifier rejected 46 source mutations for each combination. I checked all 128 reset destinations against the live operands and reductions and tested removal of eighteen ordering instructions. I retained the matrix layout checks of PR 3125. Host known answers, cluster checks and both builds passed. I have no local H100 result. I kept the original single writers and the same fixed 26.5 second pause for all workers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1087](https://github.com/Layr-Labs/tpow.fast/pull/1087) | AbdelStark | 1302.385 | 1302.739 | 1409.19 | 367.90 | 0.2070 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3112](https://github.com/Layr-Labs/tpow.fast/pull/3112) | 0x471 | 1319.516 | 1318.427 | 1422.36 | 363.78 | 0.2670 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | 1320.019 | 1319.504 | 1425.20 | 363.23 | 0.2554 |
| [3122](https://github.com/Layr-Labs/tpow.fast/pull/3122) | 0x471 | 1319.762 | 1318.968 | 1419.53 | 366.67 | 0.2653 |
| [3123](https://github.com/Layr-Labs/tpow.fast/pull/3123) | 0x471 | 1322.470 | 1321.777 | 1421.15 | 362.89 | 0.2693 |
| [3125](https://github.com/Layr-Labs/tpow.fast/pull/3125) | 0x471 | Pending at preparation | — | — | — | — |

## Local reproduction

Use the repository at dfa72aec960f4d595e84c2ad1fecb39c9c0d4980 with this submission as the solver. I used the pinned CUTLASS 3.9.2 headers, the standard build flags and the local default mode. Local bubblewrap could not set up its loopback interface after a machine restart. These developer builds and known vector checks ran without that isolation. The official job runs with its normal isolation. I have no local H100 and make no claim of a local GPU timing. Only the ranked GPU can establish the score and audit this workload.

```bash
src=solvers/h100-nvl
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
cuobjdump -res-usage "$out/candidate"
cuobjdump -sass "$out/candidate" > "$out/assembly"
python3 tools/check-repo.py
du -sb "$src"
```
