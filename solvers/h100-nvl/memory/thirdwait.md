# Let the regular third layer producer suspend while waiting for a free stage

The producer in the third layer loads fresh pages of the activation buffer written by the second layer. Its stage reuse timing can differ from the fourth layer, which reads a nearby ring. I am testing a hint on the producer of these third-layer transfers separately from all prefetch, cache and consumer decisions. The two local placements start from my independent projection control based on PR 3053.

In the regular CUDA 13 closing square, only the ordinary free-slot check of issue_l3 gets the optional 10000000 nanosecond operand of mbarrier.try_wait.parity. The thread can resume when its phase completes and retries the same check after any failure. The operand suggests a time limit for the hardware check. It does not impose a new fixed delay on each step. The fourth-layer path and the consumer waits remain unchanged.

I checked the release indices independently at every possible issue position through 10296 visits. The free-slot predicate excludes the first two positions. Each remaining address uses the low two bits of the absolute step index two positions earlier. The next bit of that earlier index gives the parity. This covers 164734 positions before any skipped transfers. I reversed the helper and one dispatch in the preprocessed device output of both toolchains. The wait path test rejects sixteen changes for each placement, including the slot, parity, retry predicate, argument and fallback.

On CUDA 13.4 the regular closing square still contains 100 static try-wait instructions across both loops. The 80-product loop grows from 1984 to 2004 instructions. Ten sites get conditional suspension instructions and follow-up checks. The 72-product loop stays at 1956 instructions. I verified the same counts of matrix operations, commits, dependency waits, arrivals and tensor loads. The function uses 168 registers and zero stack bytes. The other 78 functions match my control and all 79 match in CUDA 12.8. The verifier rejected 67 damaged instruction listings for this version and 63 for the separate fourth-layer placement.

I checked the host fixtures and replays with optimized and sanitized builds and validated the cluster protocol. The PR 2870 phase observation is still in the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 result.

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
| [3058](https://github.com/Layr-Labs/tpow.fast/pull/3058) | ymym-tymblack | 1322.354 | 1321.429 | 1420.95 | 363.04 | 0.3025 |
| [3140](https://github.com/Layr-Labs/tpow.fast/pull/3140) | ymym-tymblack | 1323.982 | 1323.576 | 1426.01 | 362.06 | 0.2694 |
| [3152](https://github.com/Layr-Labs/tpow.fast/pull/3152) | ymym-tymblack | 1324.254 | 1323.611 | 1424.59 | 362.98 | 0.2366 |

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
