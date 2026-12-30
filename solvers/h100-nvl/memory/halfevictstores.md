# Request early eviction for a fraction of second-layer writes

## Experiment

I kept the original panel width and the placement of PR 3053, with independent final projection weight requests as in PR 3022. This local control matches all 79 CUDA 13.4 functions from PR 3022. The CPU grouping still follows PR 3053.

There is a large difference between two destinations of the opening kernel. The output of layer one is a short ring. Layer two needs those values nearby. The output of layer two is a much larger array. The closing kernel reads it in another pass. Each step covers four groups of 192 rows, each 4096 bytes wide. A full visit has 10296 steps producing 30888 MiB in total. I want fewer of those writes to displace weights or the short ring from cache.

I attached a fractional L2 eviction hint to the active second layer output stores. The fraction is 0.5. This policy requests earlier eviction. It does not specify which particular line the hardware must evict. I also compiled a version requesting the full fraction 1.0. That might protect the other lines better, but can give up useful hits if the consumer catches the end of the previous pass. There is no local H100 timing.

## Why the live stores matter

I checked PR 2778 and PR 2791, which discuss distinguishing these two destinations. In this branch TPOW_OWN_END is enabled. The opening kernel calls own_epilogue, which uses own_parts. Changing an S operation in turn_parts instead leaves all 79 functions unchanged in both builds. I compiled both fractional settings in that alternative path and excluded both after finding no change in any instruction.

I placed the policy directly on the vector stores in own_parts for roles one, two and three. These are the regular square, middle and side paths of layer two. Role zero still stores into the short first-layer ring with its existing policy. I kept all input requests, weight transfers, output addresses, vector widths, values and synchronization operations intact. I left the hints in the closing kernel unchanged.

## Compiled comparison

Against my independent control, the fractional and full versions each change three of 79 functions in both toolkits. The affected CUDA 13.4 functions use 4120, 2056 and 8784 static instructions respectively for the regular square, middle and combined side function, including padding. Their register counts are 167, 160 and 168. I found no stack frames or local loads or stores in those three functions. In CUDA 12.8 the large square uses a 32-byte frame, with 13 local instructions.

I also compared the fractional and full versions to each other. In each toolkit the only changes to instruction text are twelve immediate moves, four per affected function. Each move provides the fraction used in a policy construction for the next pair of stores. I checked the first two stores using the corresponding descriptor register after each move. That covers eight store sites in each role. These counts describe the instructions in the binary. The actual change in retention has to be measured on the device.

## Other checks

I compared the 14 implementation files to the independent control and reversed the change in each preprocessed device file. I verified the two host vector suites and checked the five matrix layouts, including one writer for each of 1048576 vectors per matrix. I exercised 15814656 activation sectors, 10543104 requests and 12 handle maps. I checked 3953664 prefetch requests across six handles and the existing cluster hand-offs. The optimized and sanitized host tests agreed.

The elected lane of warp zero still performs the additional phase observation from PR 2870. All workers keep the same fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2778](https://github.com/Layr-Labs/tpow.fast/pull/2778) | akki-rock05 | 1309.898 | 1310.603 | 1412.03 | 362.36 | 0.1824 |
| [2791](https://github.com/Layr-Labs/tpow.fast/pull/2791) | 0x471 | 1313.026 | 1312.107 | 1415.68 | 364.91 | 0.3594 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2983](https://github.com/Layr-Labs/tpow.fast/pull/2983) | ymym-tymblack | 1324.602 | 1324.045 | 1424.80 | 362.29 | 0.3134 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |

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
