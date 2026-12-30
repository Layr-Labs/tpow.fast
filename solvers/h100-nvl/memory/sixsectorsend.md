# Issue one six-sector activation per owner in the regular first layer

## Experiment

PR 3070 combined the two requests for an activation panel in the second layer. In the first layer each block still read three 4 KiB sectors of an input panel. Some of these blocks also issued a weight transfer. I assign a single complete panel to each rank on a full step in both layers. The original weights, input representation and six-page intermediate activation layout stay unchanged.

The parity of the two low bits of the physical rank selects which member of each adjacent pair issues the weight. The other member issues a 24 KiB activation. These roles switch with the buffer slot. I increased the first input map depth from nine to eighteen with a stride of three. It now fetches sectors zero, three, six, nine, twelve and fifteen relative to the selected base. The other panel begins 256 sectors further into the page. I kept the original panel order on odd and even visits.

Each first-layer rank now returns three remote credits after the local join, one for each other owner of the data it consumed. Both weight owners per column still hear from all three other readers. Retained weight owners continue to collect their credits. Across 10296 visits per regular first-layer cluster the number of activation and weight requests falls from 3788944 to 2471056 and the number of cluster returns falls from 13178880 to 7907328. The total including bias credits at the receivers stays at 280701714432 bytes.

I checked the active paths in both CUDA 12 and 13 expansions. A host test compared the original and new source sector, destination offset and receiver on 1572864 deliveries for 256 input page-bit patterns, both visit parities and all sixteen steps. The message ledger agreed under optimization and sanitizers and caught 24 intentional errors for each of two builds. The second build applied the same first layer change to PR 3053 without the six-page intermediate layout. These tests do not establish device progress.

Only the regular opening kernel changed among the 79 device functions in both builds relative to their controls. Under CUDA 13 the selected kernel stays at 4048 instructions while the register count falls from 168 to 167 with zero stack bytes. Under CUDA 12 the kernel grows from 4432 to 4440 instructions and keeps its 32 stack bytes. The two longer requests per row may cost more than the four shorter ones. I will compare the median and all five timed positions with PR 3070 and the earlier one-panel assignment of PR 2852.

The fixed wait before CUDA is 26.5 seconds in every initialization and the page sampling budget is unchanged. I have no local GPU timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2627](https://github.com/Layr-Labs/tpow.fast/pull/2627) | 0x471 | 1311.137 | 1311.060 | 1411.42 | 364.38 | 0.2073 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2852](https://github.com/Layr-Labs/tpow.fast/pull/2852) | 0x471 | 1323.883 | 1322.599 | 1423.38 | 363.03 | 0.3392 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3043](https://github.com/Layr-Labs/tpow.fast/pull/3043) | 0x471 | 1324.407 | 1323.332 | 1426.22 | 362.60 | 0.3460 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3068](https://github.com/Layr-Labs/tpow.fast/pull/3068) | 0x471 | 1321.676 | 1320.964 | 1424.59 | 363.30 | 0.2096 |
| [3070](https://github.com/Layr-Labs/tpow.fast/pull/3070) | 0x471 | 1322.112 | 1321.319 | 1421.55 | 363.43 | 0.2165 |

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
