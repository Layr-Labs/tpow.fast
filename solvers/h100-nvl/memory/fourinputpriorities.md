# Read all four regular inputs without explicit eviction hints

Only tpow_solver.cu differs among the fourteen implementation files of my PR 3314. I changed the two main input requests of the closing square on CUDA 13. The first uses a three dimensional map to read three 4 KiB sectors. The second uses a two dimensional map to read 12 KiB from the short ring. I left the separate requests around the fourth layer tile boundary and all weight reads alone. The opening square keeps the two input changes of PR 3314. My aim is to see if the default eviction policy works well across both halves of a bundle.

I tested each closing change alone, both together and both with the opening input changes. The closing function on CUDA 13.4 has 4680 instructions in PR 3230. Omitting the explicit unchanged hint on the third layer gives 4672 and omitting only the early eviction hint on the fourth gives 4664. Together they give 4648, keeping 168 registers with zero stack. I took the version with all four changes. I checked that the opening function matches PR 3314 and that the closing function matches my build with only the two closing changes. The other 77 functions match PR 3230 and all 79 match on CUDA 12.8.

I replayed 5271552 requests of 12 KiB per closing variant with synthetic page bits. The host checks cover 10296 visits, four row groups, sixteen panel pairs and four issuing columns. I checked both parities, the eight panel shift between visits in the short ring and the three sectors in each third layer request. The active kHomeRun is 64 pages per handle in this source. An older fallback comment next to the macro refers to smaller handles. I also replayed 3072 sectors for the two opening inputs. Optimized and sanitized host tests agree. The two combined builds rejected 40 incorrect edits to the closing helpers and calls.

The phase observation, single writers, distance setup and all 32 bias pairs remain intact. Host fixtures, cluster scheduling and prefetch replays passed. The fixed delay in every worker remains 26.5 seconds before CUDA. I had no local H100 for timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2138](https://github.com/Layr-Labs/tpow.fast/pull/2138) | espitau | 1312.762 | 1312.541 | 1413.65 | 365.33 | 0.4757 |
| [2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) | 0x471 | 1315.096 | 1313.993 | 1418.31 | 363.07 | 0.6083 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3314](https://github.com/Layr-Labs/tpow.fast/pull/3314) | 0x471 | 1325.187 | 1325.236 | 1425.61 | 362.59 | 0.1278 |
| [3316](https://github.com/Layr-Labs/tpow.fast/pull/3316) | 0x471 | 1324.904 | 1324.431 | 1425.61 | 362.67 | 0.2785 |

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
