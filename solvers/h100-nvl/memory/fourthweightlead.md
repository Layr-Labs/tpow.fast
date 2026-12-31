# Issue the fourth layer weight before the regular row input

The regular fourth layer uses one 12 KiB input multicast per block. For each fresh step, eight of the sixteen blocks also owe a 32 KiB weight. The last step of each visit overlaps work for the output projection. I want to test the benefit of starting the larger request earlier throughout the layer. The risk is that all four readers of an input slice then have to wait for the block issuing both requests.

I changed the order of the two calls on the CUDA 13 regular square of the fourth layer. Each producer still waits for the slot, announces the total transaction bytes and sends a bias on the original step. On a fresh step the chosen senders now request their weights first. The other senders need only the input. The first two steps after each turn still reuse the weights. The third layer keeps its input first. In an offline comparison I changed both layers. The small clusters keep the original issue order. I kept the independent final projection requests.

Gaijin-01 PR 79 tested a related change over AbdelStark PR 66. My PR 2139 checked a third layer with a single weight load. My PR 2142 changed two first layer weight loads. None showed a gain against its earlier reference. This comparison tests the fourth layer with the current reversed panel sequence, alternating pair of senders and single two-dimensional weight request.

I extracted the row and column functions, multicast masks, weight sender test and shared layout for a CPU replay. At 39 grids the schedule subtracts 307 side packets from 10296 visits and gives the side workers 32 steps per packet. For each of the 9989 remaining regular visits I checked all sixteen steps on the seven regular clusters. They request 17,900,288 input slices and 7,831,488 weight panels. This change puts the weight first on 4,475,136 pairs. I checked the order, per-recipient byte sums, nonoverlapping coverage of both slots in 4096-byte units, the retained weight pairs and all 102,927,104 input and weight deliveries. The replay rejected thirteen broken cases. I repeated it with address and undefined behavior sanitizers.

Against my independent projection control based on PR 3053, only the regular closing square changed in CUDA 13.4. It has 4728 instructions, 168 registers and zero stack. I traced the coordinate arithmetic to distinguish the two-dimensional requests for 128-byte input lines and 2048-byte weight lines. The static listing retains eleven third-layer input sites and eleven weight sites. The fourth layer has thirteen input sites and eight weight sites. I checked that the matrix and synchronization counts stayed fixed. All 79 CUDA 12.8 functions matched my control. These are checks on emitted code. I have no local H100 timing.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization.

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
