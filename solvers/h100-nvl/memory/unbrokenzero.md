# Keep the six product stop in step fifteen and issue step zero as one batch

## Experiment

I started from all fourteen implementation files of PR 3053. The regular fourth layer on CUDA 13 can issue the first eight large products of its next visit without a deliberate stop after four. I retained the original six product prefix in step fifteen. PR 3121 was still in validation at preparation of this note. I checked its compiled ordering against this version.

## What changes in step zero

In the regular kernel group one signals barrier 15 as it issues its small projection if it has another visit. In the next visit group two waits there after the fourth large product of step zero. All groups commit after four and again after eight. I removed both ends of that signal and the intermediate commit. There is still a commit after eight and the next step retains its waits. The step zero work in group two continues to retire before that group releases the input stage. The first visit gets the same single batch. It never needed to consume a signal from a predecessor.

## Why the first stop can remain

Group two issues its step fifteen projection before it signals 14. Group one waits on that after six large products of step fifteen, then finishes the other two. Group one must have passed 14 before the vote that makes part of the next activation panel writable. Group two waits for that panel in the following step one before it can send another 14. This bounds the number of unconsumed signals without the stop in step zero. The first warp in group one still waits for the first warp in group two on barrier 13 before voting.

I kept the three other signals on 9, 4 and 10, both shared panel ready checks, the final dependency waits, the broadcast and the extra PR 2870 phase observation in warp zero. The order of all eight small products is unchanged.

## Compiled alternatives

I compared no stops, either stop alone, the original pair and the pair with the first stop at four products. The original closing loop has 1980 static instructions. Removing both saves nine but delays the first projection multiply by seven slots relative to the final large wait. Removing only the first saves five. Moving it to four instead adds five. Removing just the second saves nine, keeps the first projection multiply at 318 and moves the final wait from 348 to 346. These are instruction slots. A larger batch could delay a small projection in another group. Timing has to decide.

## Checks

I verified eleven preprocessed stages with each compiler and rejected nineteen deliberate changes per build. The graph of selected dependencies through 10296 visits has 545686 events and 679525 edges. It admits a complete order and rejected twenty damaged schedules on short sequences. It assumes the existing memory transfers and reader counts. I ran known answers, host matrix and activation checks and cluster negative controls. My CUDA 13.4 closing kernel has 4680 instructions, 168 registers and zero stack bytes. All 78 other functions match PR 3053, and all 79 match in CUDA 12.8. I have no local H100 result. I kept the fixed 26.5 second pause for all workers and the original single writers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2872](https://github.com/Layr-Labs/tpow.fast/pull/2872) | 0x471 | 1321.292 | 1320.360 | 1421.35 | 363.78 | 0.3167 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3115](https://github.com/Layr-Labs/tpow.fast/pull/3115) | 0x471 | 1320.887 | 1320.013 | 1424.59 | 363.78 | 0.2471 |
| [3117](https://github.com/Layr-Labs/tpow.fast/pull/3117) | 0x471 | 1319.066 | 1318.166 | 1423.38 | 363.81 | 0.3080 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | Pending at preparation | — | — | — | — |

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
