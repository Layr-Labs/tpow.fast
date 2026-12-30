# Publish the first layer after eight vector stores and before the next tile wait

## Experiment

In PR 2999 the first layer released a finished output tile while starting the next tile. On a regular four by four square the last output store precedes the wait for the next input. I moved the release into that gap. This gives the second layer a chance to start while the first layer waits. The cost is a possible delay to warp one at the boundary, and a different instruction order on the critical path. I compared a second local build with the same release immediately after the wait.

## Exact scope

The change is restricted to the square first-layer role in the opening kernel. Neither of the other opening shapes nor the closing kernel uses this new path. I kept the original ready observations and the extra slot observation of PR 2870. The regular loop publishes only when another visit follows. The existing final release still handles the last visit. I disabled the old steady release only for the role that now publishes inside the store loop.

The schedule checks at compile time that the wait occurs once, after exactly one store from each of the eight output groups. Each thread has written eight 16-byte vectors when it arrives at barrier 5. All 384 threads participate. The 11 other warps can continue after arriving. Warp one waits and lane zero of that warp releases three credits. For a row, 16 producers contribute 48 credits before the reader threshold. Sixteen reader acknowledgments complete the epoch of 64. I kept the row, phase, barrier participation and credit amounts fixed.

The control still uses one 4096-byte embedding transfer per producer group and column multicast of the final small matrix. I kept 39 grids per full batch, the 64-page handles and the same page selection. The fixed 26.5 second pre-CUDA wait, the 1.5 second mapping cutoff and the fallback are unchanged in every worker.

## Checks

I built the production path for sm_90a on CUDA 12.8 and 13.4. Each version passed eight host test vectors in both suites. For each compiler 78 of 79 device functions matched the control in their instruction bytes, disassembly and resource usage. Only the square opening kernel changed. The CUDA 13 build still uses 167 registers with no local frame. Both CUDA 12 builds use 168 registers with a 32-byte frame.

I replayed 83,748 row transitions across four rows and twelve batch lengths, including zero, one and a full batch. I checked 1,339,264 steady releases and 2,112 final credits. Fourteen separate source changes designed to break the release order or accounting were rejected. I also compared the assembly for both placements. In the static branch graph each successive store in the eight-store sequence had to pass the preceding one before the barrier. I verified the offsets, the barrier count, the selected warp, thread 32, the release fences and the add of three. Fourteen mutations of these instruction checks were detected in each build.

These are CPU and compiler checks. I have no local GPU measurement of correctness, progress or performance. The ranked run is the test of whether any overlap helps.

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
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2969](https://github.com/Layr-Labs/tpow.fast/pull/2969) | Phoenix0075 | 1324.833 | 1324.393 | 1426.62 | 362.11 | 0.2019 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |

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
