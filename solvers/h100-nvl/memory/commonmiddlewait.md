# Release even buffers at their own steps in the regular fourth layer

## Experiment

Group two normally defers its release for an even step until after committing the operations of the next odd step. In the regular fourth layer, group zero can be blocked at the release gate for the even step while it waits for group two. This delays its next request. I have all three groups use the same release path for steps 2 through 11. Group two waits for all its matrix operations from that step, then arrives on the same gate as the other groups. It no longer needs to reach the next odd input before releasing the even buffer.

The optimization trades one type of overlap for another. It can start a transfer earlier, but also drains group two before it can queue the next step. I want to test which matters more in the closing square. I left steps zero, one and 12 through 15 alone. I kept all three groups on the original schedule in the opening layers, layer three and the smaller clusters.

## Ordering

Each of the five even steps returns its own slot. The five following odd steps keep their odd return and omit the extra even one. All groups still complete their reads before returning a buffer. The gates, sender lanes, receiver maps and transfer count are unchanged. Each first warp still contributes 32 lanes to the relevant 96-thread gate. Group zero issues the next transfer before it synchronizes at that step, so the change does not make an even release depend on the following odd issue. I checked the order on a graph with 1440 events using both the routed peers and an all-peer dependency model. I also checked a separate implementation that releases the even slots after the odd input is ready. Both models caught all four cycle controls per implementation.

## Controls and checks

I reverted the side-reader advance to 112 after PR 3031. This test leaves both opening steps on the original release path and changes only the ten middle steps. I kept five votes, a 1.5 second mapping cutoff, a fixed 26.5 second wait before CUDA on every worker, 64 pages per handle, 128-byte promotion for the activation transfers, 39 grids and four blocks per distance cluster with three shared stages and one writer per vector.

I reversed the guard change in all eleven device expansions and compared the remainder to my local control. The batch replay checked 648648 group commits in 10296 visits and one return per even step from group two. All eight source mutations for this version were detected. Both sets of eight host test units and the optimized and sanitizer address, cluster and batch models passed.

CUDA 13.4 changes one of the 79 device functions. The closing square drops from 4664 to 4656 static instructions with 168 registers and no stack. Its fourth-layer loop drops from 1956 instructions to 1941, four fewer branches, one fewer static matrix wait, and 72 IGMMA as before. CUDA 12.8 uses the same eight stack bytes as the control. I have no local GPU timing.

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
| [3031](https://github.com/Layr-Labs/tpow.fast/pull/3031) | 0x471 | 1323.256 | 1323.125 | 1425.81 | 362.60 | 0.2847 |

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
