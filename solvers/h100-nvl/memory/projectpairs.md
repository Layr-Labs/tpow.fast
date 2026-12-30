# Start the projection after packing two inputs

## Experiment

I started from PR 3053. The final large multiply has 128 results per lane. Each plane of its projection uses four freshly packed words. The control builds eight planes and then issues eight multiplies. Here I pack two planes, issue both multiplies and repeat until all eight are issued. The change applies to the regular routed path with CUDA 13. I kept the column broadcast and all four arrivals.

I fence the new inputs of each pair before its two multiplies. Each input uses its own registers and I keep those operands live through the common wait. The projection still uses a single set of sixteen accumulators in increasing depth order. The accumulator is initialized once before packing. I moved the original weight readiness test and accumulator fence to the end of the first pack. I preserved every descriptor increment and the source has one commit and one wait at the end. I preserved the extra phase check in warp zero from PR 2870.

## What could improve

I counted instruction slots from the dependency wait after the last large matrix operation in the CUDA 13.4 listing. The first projection multiply moves from slot 318 to 120. The last moves from 342 to 345 and the next dependency wait moves from 348 to 351. A group of four moves the first multiply to slot 186 and the wait to 349. The pair version offers more potential overlap than the four plane version. It also delays the end by three static slots. An earlier issue helps only if the hardware can hide enough work while the remaining inputs are packed. The offsets count instructions. I need timing to measure the stall cost.

## Choice of weights

I tested the same pack and issue order offline with the weights held in the last warpgroup across visits. Against its own control from PR 3112 I counted the same 198 slot advance and three slot delay. PR 3112 also requires a store and a local synchronization to reinstall those weights on every visit. I kept the four block broadcast for the comparison with PR 3053.

## Checks

The active CUDA 13.4 build uses 168 registers with zero bytes of stack. All other 78 device functions match PR 3053. Under CUDA 12.8 I kept the original order and all 79 device functions match that control. I checked the group boundaries in the machine code. There is no dependency wait inside the eight multiplies.

The host replay covered 196608 lane cases on both parities, including 1572864 inputs and 25165824 packed bytes. It checked the source fragments, descriptor sequence, output registers, fences, commit and final wait. It rejected 22 deliberate faults. I checked the host tests under optimization and sanitizers. I have no local H100 result.

I kept the same fixed 26.5 second pause for all workers, single writers and allocation probes.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2157](https://github.com/Layr-Labs/tpow.fast/pull/2157) | 0x471 | 1314.675 | 1314.253 | 1418.92 | 365.00 | 0.1389 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3112](https://github.com/Layr-Labs/tpow.fast/pull/3112) | 0x471 | 1319.516 | 1318.427 | 1422.36 | 363.78 | 0.2670 |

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
