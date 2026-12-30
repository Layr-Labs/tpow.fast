# Place three activation groups at one pitch within six measured pages

## Experiment

I used the archived sources in PR 3068 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I kept the alternating owners from PR 3068. Each activation issuer now sends a complete 24 KiB panel in one request. The smaller second-layer shapes use this map too. The weight requests and the three credits from the other consumers of each panel stay the same. The change is confined to tpow_solver.cu.

The measured region now includes the unused page immediately before the weight store. It has fifteen 2 MiB pages after the side weights. I assign six to the intermediate activations, eight to the existing first input format and one to the projection ring. If three disjoint adjacent pairs have equal placement bits within each pair, each pair supplies two triples of 512 KiB windows at 1 MiB spacing. Otherwise I take two disjoint triples of pages with one page between successive members. Each triple supplies three window triples at 4 MiB spacing. Each of the six triples has space for sixteen pairs of panels. I use 88 of the 96 positions.

The first layer writes each group of 64 rows from the same origin and byte pitch that define the second-layer map. The two sectors per group are four sectors apart. The second panel starts 64 sectors after the first. I kept the original page sampling code and the same fixed wait of 26.5 seconds before CUDA in every initialization.

I extracted the layout and address calculations from both compiler expansions. I checked all 32768 bit patterns in optimized and sanitizer builds. The first choice works for 32136 patterns and the second covers the remaining 632. Across the input, intermediate and head pages I checked 66060288 sector addresses per build for overlap, bounds and parity. I compared the write and read addresses for both visits and checked that 28 deliberately broken layouts failed. A separate ledger of 10296 regular cluster visits recorded 2471056 requests instead of 3788944. The destination byte count including biases remained 280701714432.

The larger loop of the regular opening kernel went from 1864 to 1786 static instructions under CUDA 13. It uses 168 registers instead of 167, with zero stack bytes. The CUDA 12 build uses 32 stack bytes instead of 56. Both builds match 61 of the 79 device functions of PR 3068. This change can still lose if the longer activation transfers delay weight requests or the different page spacing hurts locality. I have no local GPU timing. I will compare the five trial positions, median and final three average with PR 3068 and the earlier placements.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2627](https://github.com/Layr-Labs/tpow.fast/pull/2627) | 0x471 | 1311.137 | 1311.060 | 1411.42 | 364.38 | 0.2073 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3043](https://github.com/Layr-Labs/tpow.fast/pull/3043) | 0x471 | 1324.407 | 1323.332 | 1426.22 | 362.60 | 0.3460 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3068](https://github.com/Layr-Labs/tpow.fast/pull/3068) | 0x471 | Pending at preparation | — | — | — | — |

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
