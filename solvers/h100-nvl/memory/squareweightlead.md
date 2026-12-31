# Queue the 32 KiB first layer weight before the 12 KiB input

The current regular first layer issues one 12 KiB input multicast per block, followed by one 32 KiB weight request on the selected senders of a fresh step. I want to test how early the larger transfer needs to start. Half the blocks have only input traffic on a fresh step. Delaying the input on the others might instead make all four recipients wait for the slowest input slice.

I changed the order on the CUDA 13 path for the first layer of the large opening square. The same producer first announces its expected byte count and loads a bias when needed. It requests a weight if this block owes one, then its input. It never waits between the two transfers. Other roles preserve their issue order. The first two steps on a later visit reuse the existing weights. The last first-layer step retains the separate expectation and arrival. I kept the original addresses, cache policies, routing, masks, and independent projection requests.

Gaijin-01 PR 79 tested a related change on AbdelStark PR 66 with a linear weight transfer. My PR 2142 moved both of the 16 KiB halves on an older first layer. Neither result established a gain. The current regular path uses one five-dimensional request for the entire weight. My offline comparison also puts weights first in the second layer. The CUDA 12 compiles of an earlier draft grew the stack from 32 to 40 bytes. I kept those drafts offline and preserved the original CUDA 12 source path here.

For a replay I extracted the shared layout, row and column functions, multicast masks, weight sender condition, and order selector. Seven large clusters over 10296 visits make 8,072,176 weight requests and 18,450,432 input requests. This change puts the weight first on 4,612,672 pairs. I checked the order, per-recipient byte sums, nonoverlapping coverage of both slots in 4096-byte units, the retained weight pairs and all 106,090,432 multicast deliveries of weights and inputs. Thirteen deliberately broken cases were rejected. I also ran the replay with address and undefined behavior sanitizers.

Against my independent projection control based on PR 3053, the CUDA 13.4 regular opening square uses 4112 instructions and 167 registers with zero stack. Its seven static three-dimensional input requests now follow their weight instructions. The eleven four-dimensional requests retain their earlier order. Two other opening functions also change encodings. I checked the matrix, synchronization and multicast counts. All 79 CUDA 12.8 functions matched the control. These checks do not give a speed estimate.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [66](https://github.com/Layr-Labs/tpow.fast/pull/66) | AbdelStark | 1232.912 | 1233.139 | 1376.16 | 355.64 | 0.1463 |
| [79](https://github.com/Layr-Labs/tpow.fast/pull/79) | Gaijin-01 | 1229.348 | 1229.899 | 1371.14 | 356.78 | 0.2697 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2044](https://github.com/Layr-Labs/tpow.fast/pull/2044) | 0x471 | 1314.158 | 1314.481 | 1415.07 | 365.29 | 0.2102 |
| [2139](https://github.com/Layr-Labs/tpow.fast/pull/2139) | 0x471 | 1311.749 | 1311.803 | 1416.89 | 365.78 | 0.1154 |
| [2142](https://github.com/Layr-Labs/tpow.fast/pull/2142) | 0x471 | 1313.164 | 1313.415 | 1415.47 | 365.96 | 0.1618 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3196](https://github.com/Layr-Labs/tpow.fast/pull/3196) | 0x471 | 1322.385 | 1321.808 | 1422.12 | 362.81 | 0.4083 |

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
