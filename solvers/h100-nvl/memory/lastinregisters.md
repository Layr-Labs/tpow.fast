# Read the fourth activation fragment into registers before reusing the upper panel

## Experiment

I started from all fourteen files of PR 3053. I shortened the part of step fifteen that needs the upper activation panel of group two. This change is for regular fourth layer blocks on CUDA 13. I left the projection, both issue signals and the start values in the original order. PR 3123 was still in validation at preparation of this note.

## Register operand

Each of the three groups reads the last 32 channels of its first panel with one ldmatrix instruction per warp. Groups zero and two start on the upper panel. Group one starts on the lower. The existing ready checks precede these reads. Each lane holds four words for one 64 by 256 by 32 signed operation. I used the CUTLASS register and shared form for the fourth product. The other seven still use shared operands. I retained the original accumulator order, all the bias values and the original packed weights. To fit the four new words I kept one persistent bias pair in the regular block and let the existing shared path read the rest.

I checked the register layout against the PTX ISA diagrams for ldmatrix and the 64 by N by 32 register operand. In each warp the lane divided by four chooses the row within eight. The low bit of the register number selects a second eight rows. Its high bit selects a second sixteen bytes. Each lane in a group of four holds consecutive bytes. The address uses the original 64 byte activation swizzle.

## Last use and release

The four commits end at products three, four, six and eight. Group two waits for at most three outstanding groups before releasing the previous stage and before the handoff on barrier 10. Its first three shared reads have retired. The fourth operation needs the activation only in registers. There is a proxy fence after the register loads and the existing 128 thread synchronization before the handoff and broadcast votes. The upper 8192 bytes at offsets 191488 through 199679 can then hold the projection weights. The fourth product still reads a separate weight panel. Group one waits for at most two batches before its activation vote, so its first four products have retired. I kept the final large wait, projection readiness and stage releases. The extra PR 2870 phase observation remains in warp zero.

## Evidence and risk

I tried moving all four first panel fragments into registers. With one group using those operands my CUDA 13.4 closing region grew from 16 to 77 dependency waits. With all groups it had 72, and the compiler reported insufficient registers. Both builds used the stack. I shortened the register interval to one product here. The kernel again uses 4696 instructions, 168 registers and zero stack bytes. The closing region has 1981 slots instead of 1980. It keeps 16 dependency waits. The extra load and fence could cost more than the earlier transfer saves.

I checked all 24576 source byte positions, including three group offsets, in a separate host model. Across the register choices I compared 9437184 signed partial sums and rejected 42 damaged maps. Optimized and sanitizer builds passed. I checked eleven active stage expansions with both toolkits and detected 29 source changes per build. All other 78 functions match PR 3053 in CUDA 13.4, and all 79 match in CUDA 12.8. The known answers, host matrix and cluster controls passed. These checks cannot reproduce GPU concurrency. I have no local H100 result. I retained the fixed 26.5 second pause for all workers and the original single writers.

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
| [3112](https://github.com/Layr-Labs/tpow.fast/pull/3112) | 0x471 | 1319.516 | 1318.427 | 1422.36 | 363.78 | 0.2670 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | 1320.019 | 1319.504 | 1425.20 | 363.23 | 0.2554 |
| [3122](https://github.com/Layr-Labs/tpow.fast/pull/3122) | 0x471 | 1319.762 | 1318.968 | 1419.53 | 366.67 | 0.2653 |
| [3123](https://github.com/Layr-Labs/tpow.fast/pull/3123) | 0x471 | Pending at preparation | — | — | — | — |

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
