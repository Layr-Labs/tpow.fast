# Prefetch the other turn in the first layer

The regular first-layer weight stream serves the middle steps on every visit. In contrast, the panel pair at each of the last two steps alternates with the panel pair retained at the start. The next request for a given turn pair is further away. I want to test the L2 cost of that longer gap. Additional hints can also increase cache pressure or delay the next required work.

I enabled only bit three of the existing TPOW_W2_REFRESH path. Despite the historical name this selects the regular first-layer 4 by 4 kernel. At each of steps 14 and 15, using zero-based step numbers, two blocks of a column send the required weight data as before. Each of the other two hints one 32 KiB weight panel for the same step on the next visit. The next panel number differs from the active one by XOR with 28. Across 16 regular columns and two steps this names 2 MiB of data per full visit. It need not generate that volume of extra memory reads.

The hint takes the same five-dimensional map and the same phase bit as the corresponding multicast. It uses the existing evict-last policy and has no shared destination or barrier credit. The mandatory transfers and the step zero and one reuse rules stay fixed. On the final visit the opposite panels still belong to the same allocation. I left the second layer and the other shapes alone.

I extracted both sets of coordinate expressions and compared every hinted point to the following mandatory load across both directions, 16 columns and 65536 possible phase words. The 8,388,608 comparisons passed. I checked the issuer and panel formulas over all 10,296 visits and covered all 262,144 lines of the paired mapping for four phase words. Ten injected faults were caught. I ran optimized and sanitized CPU tests. I checked a second version that selects one hinted panel per step and column offline.

Against my independent projection control based on PR 3053 only the regular 4 by 4 opening changes among 79 device functions on each compiler. CUDA 13.4 emits 4136 instructions and uses 167 registers with zero stack. CUDA 12.8 emits 4528 instructions with the prior 32-byte frame and 13 local instructions. I counted two static UTMAPF.L2.5D instructions and the unchanged 36 multicast loads on each compiler. I compared the integer matrix operation, global release, proxy fence and barrier counts.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2370](https://github.com/Layr-Labs/tpow.fast/pull/2370) | zereraz | 1313.182 | 1311.521 | 1410.20 | 365.69 | 0.5093 |
| [2387](https://github.com/Layr-Labs/tpow.fast/pull/2387) | akki-rock05 | 1312.440 | 1312.596 | 1411.01 | 366.61 | 0.2809 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3194](https://github.com/Layr-Labs/tpow.fast/pull/3194) | 0x471 | 1323.174 | 1322.454 | 1422.33 | 365.96 | 0.2379 |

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
