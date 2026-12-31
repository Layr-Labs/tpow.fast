# Prefetch the next third layer input at a same-page turn

The regular third-layer requests at steps zero, four, eight and twelve prefetch the remaining three inputs of each four-step group. They leave the initial input of a strip uncovered. I want to test a hint for step zero of the next strip without changing the existing issue times or moving any mandatory request.

The alternating order gives step fourteen and the next step zero the same two panel numbers. On an even strip the next strip occupies the other half of the same 2 MiB page. The strip bit does not contribute to the page parity calculation. The required line of 128 bytes therefore changes by an exclusive OR with 8192. The CUDA 13 test uses the first of the three large third-layer clusters to request the next input. Each of its sixteen blocks requests the 12 KiB slice corresponding to its present row and column. I check the successor exists and use the cache policy from the demand request. The earlier hints keep their own low-retention policy.

At 9989 regular visits there are 4994 even-to-odd transitions. This adds 79,904 optional requests for 239,712 sectors of 4096 bytes. A separate local comparison handles odd-to-even transitions too by forming the complete successor address, including the next page selection. Neither variant adds a wait. The original multicast, weight retention, projection and counter protocol are unchanged.

For the host replay I extracted the actual address functions, rank mapping, hint predicate and new line expression. I verified the predicate at every visit up to the 10296-visit limit, both at the end of a shortened run and with a full grid group. I compared the hinted line to the next required load and independently checked each sector, including the row, column, panel parity and page bits. The same-page test covers 988,416 address cases. The full comparison covers 1,976,640. Both reject twelve deliberate errors. I reran them with address and undefined behavior sanitizers.

Only the regular closing square changes among 79 CUDA 13.4 functions against my independent projection control based on PR 3053. Its third-layer loop grows from 1984 to 1994 instructions with one extra tensor prefetch. The kernel uses 168 registers with zero stack. All CUDA 12.8 functions matched. The full successor comparison added an 8-byte stack frame with a local load and store on CUDA 13.4. I kept that version offline.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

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
| [3078](https://github.com/Layr-Labs/tpow.fast/pull/3078) | 0x471 | 1321.685 | 1320.826 | 1419.66 | 363.75 | 0.2673 |
| [3090](https://github.com/Layr-Labs/tpow.fast/pull/3090) | 0x471 | 1321.162 | 1320.728 | 1420.95 | 363.35 | 0.2672 |
| [3092](https://github.com/Layr-Labs/tpow.fast/pull/3092) | 0x471 | 1321.812 | 1320.828 | 1419.73 | 363.60 | 0.2826 |
| [3106](https://github.com/Layr-Labs/tpow.fast/pull/3106) | 0x471 | 1321.927 | 1321.128 | 1423.38 | 363.40 | 0.2525 |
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
