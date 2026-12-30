# Separate row and column costs in the distance search

## Experiment

I used the archived sources in PR 3062 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

I keep a second copy of the sign in place of bit three when ordering rows in W1 through W4. I use the original W1 column bytes for the open paths. The combined launch now projects four matrices and the column-only launch needs no projection. This removes one fifth of the label work, 16 MiB of labels and 8192 bytes of population counts. I restore the column threshold scale of 22.627 and retain the weighted scale of 25.298221 for rows. All model products and the fixed 26.5 second delay before CUDA stay unchanged.

I tested a reason to treat the two directions differently. Two weights in successive rows can multiply the same activation. On a column transition the input index changes. For each of 65536 signed weight pairs I computed the expected number of differing bits between two signed 16-bit products. In the first model I used one uniform signed byte for both. In the second I used independent signed bytes. For the latter I counted ones at each output bit across 256 products and counted the ways for the two bits to differ. For each model I compared the result with raw Hamming distance and the label from PR 3062. Repeating the sign raised the shared-input correlation from 0.63053 to 0.80897. For independent inputs it fell from 0.23533 to 0.20803.

I reused the 1024 synthetic nearest-neighbor queries of PR 3062. Repeating the sign lowered the shared-input cost by 0.018649 changes per byte on average, with a decrease in all eight pools. For independent inputs it raised the cost by 0.000149. The standard error across eight pool means was 0.000200. I see little reason to pay to project columns given that uncertainty. Neither model measures physical switching activity.

I built a second version with three copies of the sign on rows. For each build the projection and quad packing were the only two of 80 GPU functions to change relative to its full-projection control under both toolkits. I checked all 65536 byte pairs, 20480 full rows twice, 81920 sampled distances, all 32769 quantizer inputs and 16384 threshold inputs. The host checks of addresses and ordering also caught 27 deliberate errors per build. I will compare the five timed positions and their median with PRs 3062 and 3053.

Correction to my PR 3062 dependency evidence for PR 3029. Its final sentence described the high four bits used in PR 3056. PR 3062 actually used positions zero, one, two, four, five, six and the sign twice for both directions, as its code and experiment section specify. The dependency identity, scores and credit are unchanged.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1484](https://github.com/Layr-Labs/tpow.fast/pull/1484) | akki-rock05 | 1306.810 | 1307.244 | 1409.39 | 367.03 | 0.4687 |
| [2429](https://github.com/Layr-Labs/tpow.fast/pull/2429) | akki-rock05 | 1312.493 | 1308.504 | 1406.55 | 366.34 | 0.6732 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2973](https://github.com/Layr-Labs/tpow.fast/pull/2973) | 0x471 | 1324.092 | 1323.228 | 1424.19 | 362.63 | 0.2724 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3027](https://github.com/Layr-Labs/tpow.fast/pull/3027) | 0x471 | 1325.211 | 1324.185 | 1427.03 | 362.03 | 0.2958 |
| [3029](https://github.com/Layr-Labs/tpow.fast/pull/3029) | 0x471 | 1324.163 | 1323.528 | 1425.81 | 362.36 | 0.2915 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3056](https://github.com/Layr-Labs/tpow.fast/pull/3056) | 0x471 | 1321.604 | 1320.342 | 1421.35 | 363.86 | 0.2916 |
| [3062](https://github.com/Layr-Labs/tpow.fast/pull/3062) | 0x471 | Pending at preparation | — | — | — | — |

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
