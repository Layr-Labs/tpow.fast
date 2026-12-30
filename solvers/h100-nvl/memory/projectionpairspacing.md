# Put 24 accumulator resets between pairs of projection additions

## Experiment

I started with my PR 3053 using the independent 8 KiB projection weight transfers of PR 3022. This gives the same 79 CUDA 13.4 device functions as my local build of PR 3022. My control uses the host allocation order of PR 3053.

There are eight 64-bit additions per thread to the projection output. The original loop issues these contiguously in source and then resets the accumulators. I rebuilt jrusakie PR 3157 and PR 3167 and checked their final instructions. In PR 3167 the source puts two additions before each group of 24 resets. In my CUDA 13.4 build the scheduler put seven additions together, then a single reset and the last addition. It did the same when I applied the change to my own control.

I wanted to test whether spreading these requests out while the thread does useful work reduces the burst seen by the memory path. I used the order from PR 3167. Counting pairs in increasing order of address starting at zero, it is 0, 4, 1, 5, 2, 6, 3, 7. I put the same instruction marker already used by the kernel after refill iterations 3, 7 and 11. The markers have memory clobbers. Nothing reads an event counter. No wait was added and the register resets do the same work.

## Checks

I checked a second version with only one marker. The compiler placed 48 resets between two groups of four additions. This version uses three markers. Both CUDA 13.4 and 12.8 place exactly 24 resets in each gap between groups of two. In CUDA 13.4 the eight additions appear at instruction positions 4249, 4250, 4276, 4277, 4303, 4304, 4331 and 4333 counting from zero. The offsets are still 256 bytes times the pair number. Each source register pair starts at register 24 plus twice the corresponding pair number.

I checked that each of registers 24 through 135 is reset exactly once in the refill region, and each of the 16 words passed to the additions is read before that reset. The listing check caught 24 individual corruptions of the additions and their operands and 115 individual deletions of resets or markers per build. A separate C++ test covered 98304 sums with sixteen sources for each order and each of two placements. I checked the register lifetimes separately. The tests passed with integer overflow trapping and with address and undefined behavior checks.

Only the regular closing function changes relative to my independent control. It grows from 4664 to 4672 static instructions including padding in CUDA 13.4. CUDA 12.8 keeps 5016. Both use 168 registers. The stack frame stays at zero bytes on 13.4 and eight bytes on 12.8. I checked both sets of eight host vectors, the matrix destinations, activation and prefetch addresses, cluster handoffs and the preprocessed device edits. These are local checks without H100 timing.

I kept the additional phase observation from PR 2870 in the elected lane of warp zero. Every worker retains the fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2125](https://github.com/Layr-Labs/tpow.fast/pull/2125) | zereraz | 1310.198 | 1307.763 | 1404.12 | 365.85 | 0.7243 |
| [2778](https://github.com/Layr-Labs/tpow.fast/pull/2778) | akki-rock05 | 1309.898 | 1310.603 | 1412.03 | 362.36 | 0.1824 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3042](https://github.com/Layr-Labs/tpow.fast/pull/3042) | ymym-tymblack | 1325.389 | 1324.805 | 1426.01 | 362.20 | 0.2280 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3163](https://github.com/Layr-Labs/tpow.fast/pull/3163) | 0x471 | 1323.622 | 1323.287 | 1423.99 | 363.18 | 0.2170 |
| [3167](https://github.com/Layr-Labs/tpow.fast/pull/3167) | jrusakie | 1325.096 | 1324.548 | 1426.42 | 362.77 | 0.1896 |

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
