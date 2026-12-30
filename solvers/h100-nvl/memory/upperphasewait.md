# Move the closing phase wait into the upper activation warp

## Experiment

In the regular fourth layer, step one of every visit after the first reuses a panel of activations. Reuse skips a wait that the ordinary transfer would have performed. PR 2870 covers the twelve blocks outside column three with a check in the first warp of group zero. The remaining four use the upper activation path in group one. The first warp in that group already enters the same function on all sixteen blocks.

I moved the check up inside that function, just after the transaction announcement and before the column test. I removed the separate site in group zero. Each block still completes one successful wait on the same counter, with parity one. Only the four blocks in column three continue to the row vote and the high transfer. The low transfer in group two is unchanged. My aim is to let the first group progress while the second checks for completion, and remove one conditional path.

## Ordering

The old release uses slot one at offset 16 plus 8. The next arrival at that address is for step three. At step one the first warp in group one arrives on barrier seven along with the first warp in group two. The first warp in group zero synchronizes there before it can enter step two and issue step three. Each of the three or seven peers returning credit at step three needs a multicast for that step from this block before its own return. A row peer needs the activation and the extra column peers need a weight. The new wait therefore precedes every arrival at that address in the next phase. It only depends on credit from the previous visit.

I checked the actual row and column masks against the five active return lanes per block. My host model found the required order for all 80 replies, checked all 32 possible elections and replayed the four phases over 10296 visits per block. I tested missing dependencies, cycles and wrong parities. The controls caught all nine faults. These checks cover the altered ordering within a model of the existing protocol.

## Controls

I used the 128-byte setting, 64 pages per handle, five votes, 39 grids and four blocks per distance cluster with three shared stages. I kept one distance writer per vector, separate final weight transfers, the original embedding, a 1.5 second mapping cutoff and the same fixed 26.5 second delay before CUDA.

## Local checks

I built with CUDA 13.4 and 12.8. The eight host test units, optimized and sanitizer checks, address and cluster replays passed. The two device expansions match the control after reversing the move and adjusting diagnostic line numbers. 78 of 79 device functions match in each build.

On CUDA 13.4 the closing square grows from 4664 to 4680 static instructions at 168 registers and zero stack bytes. The fourth-layer loop shrinks from 1956 to 1942 with 72 IGMMA, four fewer branches, one fewer reconvergence pair, two fewer phase-check instructions and no local loads or stores. CUDA 12.8 uses 16 stack bytes instead of 8. Its loop has two local loads and two local stores. I have no local GPU timing. Only the ranked measurement can tell whether overlapping the wait helps.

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
