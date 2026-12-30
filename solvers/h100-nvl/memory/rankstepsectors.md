# Look up the input sectors for the first two layers by rank and step

## Experiment

I started from all fourteen implementation files of PR 3053. I changed the calculation of the starting sector for the regular four by four clusters of layers one and two. The load sizes, source bytes, multicast masks, descriptor choices and destinations are the same. The two column and supplementary paths use the original formulas.

The second layer reads two regions for each panel. One block loads rows 0 through 127. Its neighbour loads the remaining 64 rows. The old address expression selects the main or tail table in the elected lane, then adds a column offset. The first layer reverses groups of steps on odd visits before applying a different column offset.

All the unknowns in these expressions are available after placement. For each rank I computed the original row and column using PipeRoute44. For each parity and step I evaluated the same transfer function with phase zero. The first layer flips the two sweep bits on odd visits. In the second layer the low column bit selects the main or tail table. Both layers include the column displacement before publishing the table. The executing block masks its physical index to four bits. The layer is a template argument. The rank, parity and step complete the lookup. The live transfer still controls whether the activation is reused or requested.

## Cost and placement

The table has 1024 entries. I tested four and two bytes per entry, with range checks before conversion. I chose two bytes. The table then occupies 2048 bytes. I first put its declaration near the original arrays. In that placement 18 of 79 device functions differed from PR 3053. Only the opening kernel had different instruction counts by opcode or resources. I moved the declaration after the existing home bits and rebuilt. Now 77 functions match exactly in both toolkits. Outside the opening square the only listing difference is in the row packing kernel. Two references to 0xa88 become 0x1288. The address moves by exactly the table size.

In CUDA 13.4 the opening square falls from 4096 to 4000 instructions and uses 167 registers with zero stack. The loops containing 80 and 48 IGMMA instructions shrink from 1813 and 1386 instructions to 1768 and 1347. In CUDA 12.8 the total falls from 4488 to 4416. The older build still uses 168 registers but needs a 40 byte stack instead of 32. More local loads and stores in the larger loop are a risk there. Even on the newer compiler a constant read must complete before the transfer can issue. Static counts alone do not measure that latency.

## Checks

I replayed the two original sector expressions on the host using all 8192 combinations of the thirteen page bits, both layer schedules, all sixteen ranks, both visit parities and all sixteen steps. I then checked the extracted lookup expressions as host C++ with all seven physical cluster prefixes. That gives 8388608 table entries and 58720256 lookups per width. The largest starting sectors were 4597 and 6771. Optimized and sanitizer tests agree. The tests detect 28 deliberate errors per width, including a half sized copy, reversed parity, a swapped tail and a wrong physical rank. I checked the two standard host cases with eight units each. I have no local H100 timing.

I kept the full signed matrix products, the original single writers, the fourth layer phase observation on twelve ranks and the same fixed 26.5 second pause for all workers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3100](https://github.com/Layr-Labs/tpow.fast/pull/3100) | 0x471 | 1320.882 | 1320.120 | 1421.76 | 363.27 | 0.3267 |
| [3102](https://github.com/Layr-Labs/tpow.fast/pull/3102) | 0x471 | 1320.462 | 1320.003 | 1422.16 | 363.07 | 0.3246 |
| [3104](https://github.com/Layr-Labs/tpow.fast/pull/3104) | 0x471 | 1321.661 | 1321.043 | 1421.35 | 363.27 | 0.1999 |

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
