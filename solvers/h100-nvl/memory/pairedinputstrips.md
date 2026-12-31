# Reuse expired input slots to feed two matrix groups per embedding block

## Timing question

My PR 3188 measured 1023.831 TOPS with three warp leaders loading data for the group that also performed the additional matrix operations. My PR 3189 measured 1035.204 with all 128 lanes sharing the copies. Both were far behind my PR 3187 with the same six input slots and no extra work. I am testing a different division of the same additional work.

Both embedding consumers now compute 64 rows of a common 128 by 128 tile. Each block's third group handles transfers for those two consumers. The input pair has six slots. When both blocks finish four sweeps of one turn, they have consumed three slots. The other three hold the following turn. I borrow the expired 24576 bytes and add 24576 bytes after the existing scratch. The embedding weights remain resident.

## Schedule

For each complete period of 128 strips the embedding blocks handle both first and second layer work for one strip. The regular front handles a contiguous prefix. In the full batch this gives 10216 regular strips and 80 additional ones. The closing sees all 10296. I leave the inputs, deferred work, ordinary input releases, output format and scoring interface unchanged.

There are 96 additional tasks per block per period. Both peers meet after the two consumer groups finish the current input turn and the transfer group posts the next three sources. They meet again before either peer may reuse the expired slots. At the first task the elected thread also observes the two original publication flags. The two blocks write alternate 128-column outputs of the first layer before computing the second for the same row tile. I interleave two 64-row slices in adjacent 4096-byte sectors.

I use three stages. Three leaders load 8192 input bytes and two 4096-byte weight sectors per stage, with a further 512 bias bytes on step zero. Each consumer waits for the full phase, issues two K32 instructions and drains the batch. Both groups meet before releasing the slot. The loader checks the empty phases including the final three. Each task uses the slots 22, 21 and 21 times. Only the latter two carry parity between tasks. After 96 tasks every parity returns to its initial value.

## Verification

I checked every prefix length from 1 through 10296 and ran 652 deeper schedule cases. I checked 16 dependency graphs with 600624 nodes in total and rejected 29 faulty schedule and stage cases. I compared the layouts and register conversion to a separate unpacked CPU calculation of both layers over 768 rows and 4096 columns of synthetic data. All 6291456 output bytes matched. I also ran the supplied known vectors, common matrix layouts, prefetch and cluster checks.

The side function alone changes among 79 functions of each build against my independent projection control derived from PR 3053. It uses 168 registers, zero stack, 68 static integer matrix instructions and 9672 instructions on CUDA 13.4 or 10240 on CUDA 12.8. I checked the compiled transfer and consumer loops, including the two cluster meetings on both paths, and rejected 38 damaged listings on each toolkit.

I retained the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed 26.5 second wait before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2183](https://github.com/Layr-Labs/tpow.fast/pull/2183) | sean-regents | 1281.115 | 1280.269 | 1437.56 | 354.71 | 0.4304 |
| [2190](https://github.com/Layr-Labs/tpow.fast/pull/2190) | sean-regents | 1296.897 | 1297.011 | 1418.11 | 368.88 | 0.2865 |
| [2774](https://github.com/Layr-Labs/tpow.fast/pull/2774) | 0x471 | 870.927 | 871.853 | 1648.90 | 311.76 | 0.6776 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2900](https://github.com/Layr-Labs/tpow.fast/pull/2900) | 0x471 | 1266.892 | 1266.031 | 1451.06 | 353.51 | 0.5074 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3186](https://github.com/Layr-Labs/tpow.fast/pull/3186) | 0x471 | 1029.722 | 1029.131 | 1642.11 | 331.76 | 0.3914 |
| [3187](https://github.com/Layr-Labs/tpow.fast/pull/3187) | 0x471 | 1322.298 | 1322.223 | 1424.39 | 363.26 | 0.1633 |
| [3188](https://github.com/Layr-Labs/tpow.fast/pull/3188) | 0x471 | 1023.831 | 1023.653 | 1644.12 | 328.05 | 0.2133 |
| [3189](https://github.com/Layr-Labs/tpow.fast/pull/3189) | 0x471 | 1035.204 | 1035.477 | 1634.01 | 343.44 | 0.1114 |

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
