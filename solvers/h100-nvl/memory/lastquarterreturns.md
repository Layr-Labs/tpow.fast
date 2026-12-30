# Send one projection completion per block to the overlapping input issuer

## Experiment

I changed which blocks receive the last release in the regular fourth layer. The projection reads 8192 bytes starting at byte 16384 of the second input panel. Of the four 12288-byte requests in step one of a retained visit, only the last overlaps this range. Its issuer is column three. I send one completion to it from each of the four blocks of that row after the three warp groups have finished the projection. All 16 blocks take the same local gate as in PR 3053. Step 15 now sends 16 cluster arrivals instead of 80, including the four self arrivals. It no longer needs a separate local signal in column three.

The final four votes in a row use the counter at byte 16 in the unused bias bank. The column three issuer waits on this phase before overwriting the overlapping range. The second and third warp groups need that data in step one, so the next set of votes cannot arrive before the current phase has been observed. The final visit has no subsequent reuse. I verified the lane mapping for every rank. Each pair of adjacent ranks can share a four-bit lane index, so the table fits in a single 32-bit word.

The original counter at byte 24 of the release area still handles steps three and seven. I gave step eleven a separate counter at byte 24 in the unused bias bank. Its three or seven incoming messages and its check at step thirteen alternate parity with the visit. The original issue pattern remains for steps five and nine. These changes avoid leaving a completed phase without a successful observation on the twelve other blocks. I kept the original six activation handles, signed products, one distance writer per vector and fixed 26.5 second wait before CUDA.

I checked the addresses and ordering in all four builds of the two lane-table alternatives. I replayed both 9989 and 10296 visits per block and nine shorter lengths with a separate host program. At 9989 visits it counted 2397360 ordinary messages from the three affected steps, 159824 row messages and 39952 waits for completed rows per cluster. It rejected 28 deliberate errors per variant. A second version sent three separate votes per block with no local join for the projection. I excluded that variant because CUDA 13 introduced a local load in the closing loop. The selected kernel and its wider-table control match PR 3053 in 78 of 79 device functions under both toolkits. Under CUDA 13 the selected closing loop has four fewer static phase checks and seven fewer branches, one more instruction overall, no local loads or stores and the same 168 registers. The CUDA 12 build uses 16 stack bytes instead of eight. Neither model proves progress under every device interleaving. The comparison is the median and all five timed positions against PR 3053.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3039](https://github.com/Layr-Labs/tpow.fast/pull/3039) | 0x471 | 1324.939 | 1323.647 | 1427.64 | 362.31 | 0.3338 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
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
