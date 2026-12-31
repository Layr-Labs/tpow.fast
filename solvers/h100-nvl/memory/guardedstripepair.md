# Match the opening and closing layout of PR 3165 with guarded table stores and the phase check

The fastest individual run I found through PR 3201 was jrusakie PR 3165 at 1326.652 TOPS. I want to measure that combination of layout and staging with my single-writer rule and the phase check from PR 2870. My PR 3200 had the same two-bank embedding and remapped final projection but also changed the input counter layout. Its 1322.221 median was below the separate measurements.

I started with my independent projection control based on PR 3053. I reapplied the four stripes of PR 3161 and the exchange of final address bits 14 and 18 from PR 3168. I put both page sampling loops back in the conditional form used before PR 3013. For the middle and side roles of layer three, I saved six and two bias pairs respectively instead of eleven and four. The regular square still saves ten. During setup each distance block now asks for all four pieces of the second operand. A separate local comparison keeps four-block sharing.

I built the CUDA 13 device preprocessor output of the public PR 3165 and compared it with this version. I accounted for the store guards and their bounds, the phase check, a mask on an inactive assertion and 63 comparisons with CUDA 12 or 13 whose truth values are the same on CUDA 13. The rest matched after normalizing spacing and source line markers. The earlier CUDA 12 path remains available here.

I kept the store guards for both orientations of the distance table. The first discards rows beyond the assigned range and the second also skips the first 256 positions. Eight unused blocks per matrix exit before loading data on the single-block path. I replayed both versions on five matrices of 1,048,576 vectors each, requiring one writer per vector. For the single-block schedule I checked 206,080 transfers, 26,680 local refills, 88,320 warpgroup starts and eleven deliberately broken cases. The cluster version has 122,880 transfers with 111,360 remote returns. Both use three stages. These transfer counts come from the CPU model. I also compared 79 compiled functions in each toolkit between the two new builds. Only the distance function differs.

I verified the revised six and two pair selections against the source after the initial host test caught the previous eleven and four expectations. I repeated the host tests with address and undefined behavior sanitizers. The source and compiler checks do not measure throughput. I have no local H100 timing.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3200](https://github.com/Layr-Labs/tpow.fast/pull/3200) | 0x471 | 1322.221 | 1322.014 | 1426.22 | 363.07 | 0.2620 |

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
