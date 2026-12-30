# Stagger regular third-layer prefetches within groups of four steps

## Experiment

I tested the issue time of the prefetches from layer two to layer three. I used the main four-by-four clusters of PR 3053. A step needs two panels for each of four row groups. These cover 192 KiB by logical address. All three regular clusters read the same activation panels. A separate set of optional prefetch instructions brings in the three interior steps of each group of four. The control issues all three on the first step of that group. The first step itself has no such prefetch.

I keep the existing three prefetch responsibilities. Cluster four covers the second step, cluster five the third and cluster six the fourth. I now ask each of them to prefetch exactly one step ahead. For a group starting at step zero, cluster four issues at zero as before, five at one and six at two. This repeats for all four groups. With clusters aligned, the peak number of extra requests per logical step across the three clusters falls from 48 to 16. The synchronized count is a model. The real clusters may run at different times.

## Address check

The request must be relative to the current panel at its new issuing step. I form the predicate by testing the low two bits of the step exclusive or the logical cluster number. For the new issuer steps zero, one and two, the sector offsets to combine with the corresponding current sector by exclusive or are three, ten and three. These constants also work in reverse visit order. I kept the original 128 MiB pitch, three-sector tensor map and prefetch policy. The mandatory activation loads, weight loads, data publication, barrier counts and order of all multiply operations are unchanged.

I compared the old and new implementations in both preprocessed device sources. Only the prefetch instruction sequence and source line metadata change. My CPU replay reads the predicate and arithmetic from the emitted PTX strings and checks them against an independent target for every group, cluster, row, column and visit. It also checks against the old expression at the old issue step. Two complementary selections of the page bits cover both phases of every strip pair. The comparison covered 3953664 prefetch requests and 11860992 sector addresses at the full visit count. I checked for omissions, duplicates and out-of-range addresses. The optimized build and the address and undefined behavior sanitizer build agree. For each of two schedules the replay caught 26 deliberate faults, including changes to each of the twelve active lookup bits.

## Tradeoff

I also built a schedule with two prefetches on the first step and one on the third. The one-per-step version had fewer static instructions of the two, so I chose it here. The regular closing kernel under CUDA 13 grew from 4696 to 4840 static instructions, including eleven prefetch sites instead of five. Both builds use 168 registers and have zero stack in this kernel. Under CUDA 12 the count goes from 5040 to 5200 and the stack grows from eight to 24 bytes. All 78 other functions match PR 3053 in each local compiler. The larger code is a risk, even though the number of enabled prefetches stays the same.

Moving a request later might give the memory system a steadier rate or it might expose more latency. The data volume is the same. I kept the fixed 26.5 second wait in every worker, including warmup workers. There is no temperature logic. The host checks pass for both configurations. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3051](https://github.com/Layr-Labs/tpow.fast/pull/3051) | 0x471 | 1323.689 | 1323.402 | 1426.22 | 363.11 | 0.2442 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3072](https://github.com/Layr-Labs/tpow.fast/pull/3072) | 0x471 | 1322.314 | 1321.537 | 1424.59 | 362.64 | 0.3628 |
| [3074](https://github.com/Layr-Labs/tpow.fast/pull/3074) | 0x471 | 1321.397 | 1320.993 | 1421.55 | 363.09 | 0.3429 |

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
