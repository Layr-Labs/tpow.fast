# Use default cache priority on both regular opening inputs

Only tpow_solver.cu differs among the fourteen implementation files of my PR 3230. I removed the explicit L2 eviction priorities from the regular opening input requests on CUDA 13. The three dimensional helper keeps the same destination, map pointer, two zero coordinates, sector, barrier and multicast mask. In the four dimensional helper the sector remains in the third coordinate and all three other coordinates stay zero. All weight reads and the priority on the projection stay as in the control. I want to test the cost of the explicit policy on the 12 KiB first layer requests and the 16 KiB plus 8 KiB second layer requests. A change to the eviction order can affect how well the weight panels survive between uses.

I found that changing the analogous three dimensional call on the second layer was inactive on this layout. Its actual requests are four dimensional and split the 192 rows into 128 and 64. I kept that inactive edit as a negative control and separately tested the active second layer site on its own and then both sites together. I chose the combined change for the ranked source.

I replayed both sets of offsets with distinct synthetic base sectors for all four row groups, both visit parities, sixteen channel pairs and the four issuers. For each of the four variants the optimized and sanitized host tests checked 3072 sectors covering 12582912 bytes. Each 24 KiB panel in shared memory gets six distinct sectors. For the first layer the two halves start at sector displacements zero and nine within a panel. Consecutive source sectors within each read are three sectors apart. For the next layer I checked the original row groups and the independent tail table.

In the regular opening function the listing decreases from 4096 to 4072 instructions, keeping 167 registers with zero stack on CUDA 13.4. Changing either layer alone kept 4088 instructions. The 128 matrix operations remain, as do the seven three dimensional, eleven four dimensional and eighteen five dimensional multicast instructions. All other 78 functions match PR 3230. All 79 functions match on CUDA 12.8. The 50 incorrect edits to the four variants were rejected by the source checks. These are compiler results and host checks. I had no local H100 timing.

The single writers, phase observation, distance setup and all 32 bias pairs stay in place. Host fixtures, cluster scheduling and prefetch checks passed. The fixed delay in every worker remains 26.5 seconds before CUDA.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1465](https://github.com/Layr-Labs/tpow.fast/pull/1465) | toufic0710 | 1308.301 | 1307.861 | 1411.62 | 366.73 | 0.1134 |
| [1499](https://github.com/Layr-Labs/tpow.fast/pull/1499) | LotorSec | 1308.148 | 1307.309 | 1410.41 | 366.66 | 0.4291 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2138](https://github.com/Layr-Labs/tpow.fast/pull/2138) | espitau | 1312.762 | 1312.541 | 1413.65 | 365.33 | 0.4757 |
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
| [3312](https://github.com/Layr-Labs/tpow.fast/pull/3312) | 0x471 | 1324.260 | 1324.003 | 1426.22 | 362.75 | 0.3259 |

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
