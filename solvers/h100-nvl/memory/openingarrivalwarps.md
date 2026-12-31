# Move two stage barrier arrivals in the regular opening

This tests the choice of the two warps that signal a completed stage to warp zero in the regular opening square. The three 128 thread groups each have four warps. Normally the first warp of each group takes part in the return protocol. Here warp zero still waits and still contacts the five owners. I moved the two arriving warps from four and eight to five and ten. This could separate the arrival from other work on the original warps. The common aligned matrix wait remains so the size of any saving depends on how quickly the new warps can perform the arrival.

For the warp selection only, the code takes the thread ID xor the same ID shifted right by two and masks with 96. This keeps bits five and six. Both must be zero to take part. Each of the 32 lanes in a warp gets the same answer. The original thread ID still selects all sending lanes and all the destination addresses. There is one waiting warp and two arriving warps in each gate. The last group still releases even steps during the following odd step after its aligned wait. This changes neither the expected count of 96 nor the time at which storage can be reused relative to completion of its reads.

I also built a shift by three for warps zero, four and nine. Only the two bit shift is included here. The first versions increased the stack on CUDA 12.8 from 32 to 40 bytes. In my revised builds all 79 functions match the control on 12.8. The new schedule is selected on CUDA 13 and later. CUDA 13.4 changed one function, the regular opening square. It uses 166 registers instead of 167, with no stack or local operations. The 4104 static instructions include 128 integer matrix instructions and 48 barrier operations with a count of 96. The control had 4096 instructions in total.

I checked 2752512 thread actions per schedule, including all 688128 arrivals and 35840 destination signals in the replay. The model covers both slots and both turns for seven clusters. It checks the sender mask and the expected three or seven signals at every owner. Four invalid host replays were rejected per schedule and 53 altered instructions were rejected in each modified listing. Both host fixtures and the matrix, activation, prefetch and cluster models passed. No local H100 timing is available.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [848](https://github.com/Layr-Labs/tpow.fast/pull/848) | dadon | 1292.159 | 1292.890 | 1410.20 | 369.68 | 0.2002 |
| [850](https://github.com/Layr-Labs/tpow.fast/pull/850) | dadon | 1298.799 | 1298.201 | 1403.72 | 368.18 | 0.5662 |
| [1156](https://github.com/Layr-Labs/tpow.fast/pull/1156) | dadon | 1304.511 | 1304.099 | 1410.61 | 367.33 | 0.0986 |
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
| [3081](https://github.com/Layr-Labs/tpow.fast/pull/3081) | 0x471 | 1322.042 | 1320.797 | 1423.38 | 362.96 | 0.2608 |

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
