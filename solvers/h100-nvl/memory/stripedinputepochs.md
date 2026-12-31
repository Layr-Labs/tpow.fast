# Combine two embedding banks with separate input epochs and the exchanged projection layout

I combined three experiments from the same independent projection control. PR 3161 changed the input projection, PR 3168 changed the final buffer addresses and PR 3192 changed input permissions. I want to test whether moving the work in flight during a credit check changes the value of that permission protocol. The final buffer layout also affects the combined side kernel. I confirmed the three sets of fourteen local implementation files against the corresponding public commits and verified that applying both patches to PR 3192 reconstructs this version.

The new embedding uses four 128-column stripes on CUDA 13. Two 64 by 128 operations of depth 32 produce each stripe. They use distinct accumulator banks for adjacent stripes. The first pair of stripes is issued before acquiring permission to store. The first operation for each stripe discards the old value and the second adds to its result. The wait sequence is one, one, one and zero. The earlier compiler still uses the original matrix path.

Each of the two input pairs has one 128-byte row. The first two 32-bit words count publication by physical writer. Two words in the following 32-byte sector count the returns for the two halves. These are cumulative counts. The first two steps on odd turns still use the correct physical owner. The new addresses keep the original allocation and clear interval. The projection buffer exchanges the roles of bits 14 and 18 for the block and the slot. I kept the original independent 8192-byte projection weight requests and the four-block distance clusters.

I also made an offline control using both address and stripe changes without the separate counters. The two CUDA 13.4 combined side functions have 9040 instructions each, 168 registers and zero stack. In this version the first counter load is followed by a cache invalidation, a shift and a mask to form the return threshold and an unsigned comparison. A retry reuses that threshold. I traced the two branch targets, the two nonoverlapping accumulator banks and the placement of the stores after the waits and acquire. My listing test rejected 237 single-instruction changes for this version and 232 for the offline control. The regular opening has 4112 instructions and zero stack. CUDA 12.8 retains the 32-byte regular opening frame and has zero stack on the side path.

I replayed 988448 counter comparisons and 44 input schedules. For the projection buffer I checked 98304 sums of sixteen inputs per order and placement and caught 52 faulty changes. I ran optimized and sanitized CPU tests. These checks cover addressing, the issued matrix groups and the permissions. They cannot establish a timing gain.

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
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3191](https://github.com/Layr-Labs/tpow.fast/pull/3191) | jrusakie | 1325.053 | 1324.199 | 1422.97 | 362.79 | 0.2647 |
| [3192](https://github.com/Layr-Labs/tpow.fast/pull/3192) | 0x471 | 1323.125 | 1322.728 | 1425.61 | 363.16 | 0.3196 |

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
