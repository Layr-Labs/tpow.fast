# Two copies of the first input half and one return for a whole visit

## Experiment

I started from my PR 3053 using the independent projection requests of PR 3022. My PR 3176 moved both input returns to ordinary observations and lost 13.474 TOPS against PR 3022. I kept the original early observation at step 14. Steps count from zero.

A 192 by 128 panel occupies six 4096 byte sectors. The control spaces those sectors by three and uses two transfers of three sectors each. The new input layout preserves those transfers but starts the second triple 64 sectors after the first. The six offsets are 0, 3, 6, 64, 67 and 70. This leaves 12 usable origins for each orientation of the same memory page. I enumerated all legal starts, retained disjoint sets and checked both halves of each page. The second panel still starts 1 MiB later.

I used eight ordinary slots and four extra slots per page. The first half occupies the extra slots on odd visits. The second half uses the same slots every time. This gives three halves in the same eight pages and changes the active footprint from 3 to 4.5 MiB. I packed the two sector numbers into one word for each of the 64 table entries. The page bound fits in 16 bits and the second half has equal low and high values.

## Order and reuse

The second warp now sends just one return, at step 14 after observing the step 15 transfer. The two regions read in that visit are both complete by then. I leave the public readiness flags and the two publications per sweep unchanged.

The publisher starts its first half without waiting for a return. On visit one it uses the alternate storage. On each later visit it reuses the storage of two visits ago. It already acquired that visit's permission before writing the intervening second half. Each producer group passes through that acquire and barrier before it reaches the next first half. Before writing the second half on this visit it acquires all 32 votes on the preceding visit's second counter. There is no test of the unused first counter.

This leaves room for the first layer to observe publication of the next first half during step 14. It cuts the number of input reader returns from 128 to 64 per regular visit over the two row pairs. It also removes one wait from each embedding block on visits after the first.

The first layer and the embedding use the same lookup table. I checked every transfer against the destination of the original store, with the same offsets inside each sector. The host replay uses the shipping schedule and vector offset function. It enumerates both visit directions and all 256 combinations of the eight page orientations. Each visit covers 768 sectors of 256 vectors apiece. The physical replay rejected ten injected errors. A dependency model checks up to seven visits with two row pairs and 32 readers per pair, including the first and last visit. It rejected seven ordering or ownership errors.

## Compiled result

PR 3180 was still validating at preparation. Its version of this address calculation uses the separated triples with the original two input halves. I use the same calculation with three halves and one return. I kept the loop over two 256-column panels. A prior unrolled version caused a serialization warning and I withheld it.

Two of the 79 functions change from the independent projection control on either toolkit. With CUDA 13.4 the opening square grows from 4096 to 4112 instructions and the embedding function from 8760 to 8784. Both have 168 registers and zero stack. With CUDA 12.8 the counts grow from 4488 to 4496 and 9328 to 9344. The embedding uses no stack there either.

I checked the known vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I reversed the active edits on each toolkit to recover the control source. The projection and the supplemental phase observation before step three from PR 2870 are unchanged. All workers keep the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2078](https://github.com/Layr-Labs/tpow.fast/pull/2078) | espitau | 1314.287 | 1312.678 | 1414.05 | 364.96 | 0.5390 |
| [2467](https://github.com/Layr-Labs/tpow.fast/pull/2467) | akki-rock05 | 1313.608 | 1313.577 | 1419.32 | 365.64 | 0.4653 |
| [2545](https://github.com/Layr-Labs/tpow.fast/pull/2545) | 0x471 | 1311.770 | 1311.944 | 1411.62 | 365.38 | 0.2922 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3176](https://github.com/Layr-Labs/tpow.fast/pull/3176) | 0x471 | 1310.814 | 1310.368 | 1428.85 | 365.91 | 0.2514 |
| [3180](https://github.com/Layr-Labs/tpow.fast/pull/3180) | 0x471 | Pending at preparation | — | — | — | — |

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
