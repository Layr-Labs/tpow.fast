# Release each issue barrier before the final large matrix wait

## Experiment

I started from all fourteen files of PR 3053. I moved two signals to the part of the last large matrix step that still has work in flight. They control the order in which the groups can issue more large operations. I kept the weight, accumulator and stage release dependencies in place. PR 3119 was still in validation at preparation of this note. I compared its generated code before choosing the placements here.

## Who is allowed to continue

Group two commits the first four, then two, then two large operations of step fifteen. Waiting until at most two batches remain retires its first four. The existing group synchronization follows. At this point the last 8192 bytes of the upper panel can be reused by the projection broadcast. I kept the original signal at barrier 10 and placed the arrival at 14 just after it. Group one passes barrier 14 after its sixth large operation. This lets it finish its last two without waiting for group two to issue the projection.

After its early activation vote group one signals 15 only if a successor exists. All lanes in each warp first execute a warp synchronization in this step. Group two waits on 15 after four products of the following step zero. Group one must have passed 14 before arriving at 15. Group two must have passed that 15 before it arrives on the next 14. This bounds the number of outstanding generations even on a long sequence. The last visit requires one final 14 and no further 15. The extra PR 2870 phase observation remains in warp zero.

## Compiled schedule

I counted static instruction slots relative to the final large matrix dependency wait. In CUDA 13.4 the arrivals move from 344 and 345 to 75 and 4 slots before the wait. The first projection multiply moves from 318 to 323, the eighth from 342 to 340 and the projection wait from 348 to 342. A version with the second signal inside the vote condition instead reaches that wait at 344. Without the new warp synchronization I measured 4720 instructions in the kernel. This build retains the original 4696 instructions, 168 registers and zero stack bytes. The earlier releases could fill a gap or increase contention on the tensor units. The offsets alone cannot distinguish those outcomes.

## Checks

I checked eleven preprocessed stage expansions with both toolkits, reversing the expected edits and rejecting sixteen deliberately changed versions per build. I modeled the original, joint and separated signals for one visit, short sequences and a full 10296 visits. The long order has 545682 events and 638339 edges. The model rejected seventeen broken schedules per placement. It checks the signal dependencies and assumes the original transfers and readers. It does not simulate all lanes. I also ran host checks and known answers. The other 78 functions match PR 3053 in CUDA 13.4 and all 79 match in CUDA 12.8. I have no local H100 result. I kept the fixed 26.5 second pause for all workers and the original single writers.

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
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | Pending at preparation | — | — | — | — |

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
