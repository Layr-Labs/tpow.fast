# Release the first fourth-layer buffer between the two halves of step one

## Experiment

On the closing four by four cluster, step zero uses one shared memory stage and step one uses the other. The last warpgroup normally waits until it has posted both halves of step one before signaling that it has finished reading step zero. Yet the first warpgroup needs this signal to start step two.

I moved that release just after the first four matrix instructions of step one and the request for the low activation slices. The third warpgroup can now signal completion of the previous stage while the remaining input for the second half of step one is on its way. I kept the early release on the first visit too, where no retained transfer is needed. The cost is that the wait can delay submission of the remaining four instructions.

## Ordering

Group two commits four matrix operations. I wait for at most one outstanding group, so all earlier operations including step zero have finished. The outstanding group reads the other stage. I retain the existing arrival in the first warp, skip its original later site, then wait for the remaining input on retained visits. At the end of step one the full wait and slot one release remain. Every other stage has its original group counts and order. The early arrival cannot free a stage by itself. The first warpgroup waits for all three warps on the original gate before returning credit. The panel intervals in the two stages are disjoint.

I reversed the move in each of the eleven device expansions and compared to my local control. A host model replayed 648648 group commits in 10296 visits and checked one return per even stage per visit. I compared the actual recipients of each slot-zero return with the row and column masks. I checked first and retained visits with routed and conservative all-peer dependencies, including the alternative order in which the low request goes out after the release. All eight 288-event models had an acyclic ordering. The tests caught 24 inserted cycles, four incorrect schedules and eleven source changes for this version.

## Controls and builds

I kept five votes, the 1.5 second mapping cutoff, a fixed 26.5 second wait before CUDA on all runs, 64 pages per handle, 128-byte promotion for the activation transfers, 39 grids and four blocks per distance cluster with three shared stages and one writer per vector. The opening layers, third layer and other cluster sizes keep their schedules.

Both sets of eight host test units passed, along with optimized and sanitizer address, cluster and batch models. CUDA 13.4 changes one of the 79 device functions. The closing square still has 4664 static instructions and 168 registers with no stack. Its fourth-layer loop drops from 1956 instructions to 1955. It retains 72 IGMMA and sixteen matrix waits. On CUDA 12.8 the closing square uses 16 stack bytes instead of eight with a local load and store in the loop. I have no local GPU timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |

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
