# Use 32 pages per activation handle in the 39-grid schedule

## Experiment

I tested shorter runs of activation pages with the original 39-grid schedule. My control is PR 3053 with independent 8 KiB projection weight requests. Its CUDA 13.4 functions match PR 3022, although PR 3022 also exchanges handles on the CPU. I kept the original grouping from PR 3053 and changed TPOW_HOME_RUN from 64 to 32. I also compiled and tested the alternative of 128 on the host.

A run is a single allocation handle that covers consecutive two MiB pages. The placement step estimates which half of the device is closer for each page. If multiple unrelated patterns occur in one long run, the six handles in a group can be hard to match. A shorter run can make those patterns easier to group. It also requires more allocation and mapping calls and can make the original majority estimates less reliable. PR 1545 reported a loss at 32 relative to 16 on an earlier design.

## Layout

There are 10296 steps in a full visit. Each pair of steps uses a strip from each of six handles. I round the required 5148 pairs up to a multiple of the page count per handle. The three layouts are as follows.

| Pages per handle | Groups | Handles | Pair capacity | Owned MiB |
|---:|---:|---:|---:|---:|
| 32 | 161 | 966 | 5152 | 61824 |
| 64 | 81 | 486 | 5184 | 62208 |
| 128 | 41 | 246 | 5248 | 62976 |

Every handle owns its allocation. I kept the 1.5 second setup cutoff, the second placement sample, the 90 percent acceptance condition and the existing fallback. The elected lane of warp zero still performs the phase observation from PR 2870. Every worker retains the fixed 26.5 second delay before CUDA initialization.

## Controlled comparison

I extracted the grouping code from both compiler versions and all three widths and checked that it matched. I generated 27 synthetic cases from three lengths of repeated page patterns, three numbers of pattern classes and three rates of random bit errors. I tested eight sequences per case with the same page stream for each width. For every sequence I checked that each allocation is mapped exactly once and that the placement bit for each group selects a majority, including ties. I also checked unprobed and constant inputs.

I counted the minority page votes for eight full visits to 5148 pairs and one shorter visit to 2376. The 32-page mapping had the lowest total in 15 cases including ties. Each of the other widths had the lowest count in six. The winning width depended on the pattern length. The vote counts model placement. They cannot establish actual cache traffic. The real worker samples the pages again. I ran the host test with overflow checks and again with address and undefined behavior sanitizers. The resulting tables matched exactly.

## Compilation and checks

Seven of 79 CUDA 13.4 functions change relative to the 64-page control. Their resource counts match. Three functions are shorter by 8, 16 and 8 instructions respectively, including padding. The regular opening and closing functions keep the same length. No CUDA 13.4 function has a stack frame or local allocation. The CUDA 12.8 build also changes seven functions and retains all resource counts.

I checked 15814656 activation sectors, 10543104 requests, 10296 visit counts and 12 handle maps per host case. A separate test checked 3953664 prefetch requests and 11860992 destinations. Both host test sets, the five matrix layout comparisons and the cluster hand-offs passed. There is no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1545](https://github.com/Layr-Labs/tpow.fast/pull/1545) | akki-rock05 | 1306.024 | 1304.905 | 1403.11 | 366.95 | 0.4645 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2837](https://github.com/Layr-Labs/tpow.fast/pull/2837) | akki-rock05 | 1323.411 | 1322.091 | 1421.15 | 362.82 | 0.2752 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3162](https://github.com/Layr-Labs/tpow.fast/pull/3162) | jrusakie | 1324.321 | 1323.818 | 1426.82 | 362.36 | 0.3433 |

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
