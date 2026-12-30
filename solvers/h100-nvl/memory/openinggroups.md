# Let the compiler schedule across the eight opening output groups

## Experiment

I removed the seven B0 markers between A0 and A7 for the large roles in layers one and two. Each B0 emits a pmevent instruction with a compiler memory clobber. The remaining operations are in their original source order. The other roles keep the seven events. I have no event reader. I did not add any counters.

I started from PR 3053 and selected independent transfers for the projection weights, as in PR 2957. I used that setting for the local control and all test builds. It differs from PR 3053 by one definition. The proposed change from the local control consists only of removing B0 from the two schedule definitions.

## Why this may help

I compared the definitions in the first TPOW_OWN_END block of 218 scored PRs from 2909 through 3133. They all use the same four schedules that I found in PR 1928. Seven other PRs in that interval have no score. The markers give the compiler a series of boundaries. They also cost instructions and may limit how early it can pack and store the results of one group or start work on the next. The eight groups only need the dependencies on the correct bias pairs, calculation inputs, packed words, stores and next accumulator starts. The actual barrier and publication protocol stays in place.

I first tried deleting the last marker and then deleting the four markers after A0, A2, A4 and A6. Both changed the CUDA 13.4 code as intended, without stack accesses in the large opening loop. I tried all seven next. I kept an alternative that moves the check of the next tile after the final 48 accumulator initializations. The submitted version retains the check before those 48 starts.

## What I checked

I compared both active schedule strings and their lengths with the control after restoring only the missing markers. I tested data dependencies for all four roles. I followed the existing 128 output byte positions through the packing instructions and eight stores. Each store needs both calculations for its pair. The readiness check runs only when the original conditions require it. The additional observation on the twelve ranks outside column three stays in warp zero.

With CUDA 13.4 the loop drops from 1813 to 1804 instructions and the function from 4096 to 4080. The final store moves from slot 350 to 307 after the last matrix wait. The final register start moves from 410 to 402. In both builds the check of the next tile follows eight stores and 80 register starts. The function uses 167 registers and zero stack bytes. CUDA 12.8 shortens the loop from 2066 to 2057 instructions, with the same four local memory instructions in that loop as the control. The other 78 device functions match on both toolkits.

I also compiled the 4 by 4 opening kernel by itself. After verifying that its 4096 control instructions matched the full program byte for byte, I screened marker choices by assembling the intermediate code with the selected event lines removed. I used the original C++ build system on the full candidate and matched its compiled opening function against that independent screen. No intermediate code or binary is included in the solver.

The host matrix, known answers and cluster tests passed locally. The single writers and the fixed 26.5 second initialization wait in every worker are unchanged. Static order and register checks cannot measure the scheduling, frequency or throughput of the ranked card.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1830](https://github.com/Layr-Labs/tpow.fast/pull/1830) | 0x471 | 1308.256 | 1308.637 | 1411.64 | 366.65 | 0.2059 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |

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
