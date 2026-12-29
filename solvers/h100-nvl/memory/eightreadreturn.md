# Release the shared region after eight fourth-layer reads

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Where the third layer waits

The fourth layer reads 32 activation panels in 16 steps. The regular producer of those activations may begin using the alternate buffer once all the readers of the shared part have acknowledged their transfers. In PR 2870 the first twelve steps cover the shared part. During step ten with zero-based numbering, the elected thread waits ahead for the odd slot of step eleven and adds a credit. All lanes later wait on that slot for the multiply. A slow transfer can stall the elected lane at the first of these waits.

This experiment uses eight shared steps, an existing layout option in schedule.cuh. I changed the reader to acknowledge the region at step seven, after its normal wait. I removed the separate advance wait. This lets the producer reach the following output sooner if these credits were delaying the producer. The cost is a larger active area of L2. I made the prefix change in tpow_solver.cu before the header is included. I also compiled and replayed the ordinary-wait version with the previous twelve shared steps.

## Reuse argument

Each step reads two consecutive panels. On even visits their pair indices are 15 through 0 in descending order. Odd visits take each successive group of two pairs in the opposite order, starting with 1 and 0, then 3 and 2. That order comes from the same transfer function and the exclusive or with 30 on the panel index. No input or weight order changes in this test.

Each row pair uses one 48 KiB stride per panel. Two adjacent visits now start 16 panel strides apart. The first uses panel positions 0 through 31 and the second uses 16 through 47. Their intersection is 16 through 31. The even reader covers those positions in its first eight steps using local indices 16 through 31. The odd reader also covers them in eight steps, using local indices 0 through 15. The other row pair uses a disjoint 48 strides. The total live address range grows from 80 to 96 strides, 3.75 to 4.5 MiB. It stays inside the same 6 MiB allocation.

Step seven is an ordinary odd step. Its wait for the transfer has completed before the release. All preceding input copies have been observed by then, including the split step one on a retained visit. Reuse applies to the global source and the later multiplies read their shared-memory copies. The next publication still requires all sixteen acknowledgments in the row. The cumulative goals stay at 48 credits to read and 64 to reuse per visit. There is no change to the supplemental address range, the launch sizes, the last-step split, the fourth-layer counter observers or the projection.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2879](https://github.com/Layr-Labs/tpow.fast/pull/2879) | 0x471 | 1322.208 | 1321.412 | 1422.57 | 363.20 | 0.3822 |
| [2878](https://github.com/Layr-Labs/tpow.fast/pull/2878) | 0x471 | 1322.395 | 1321.319 | 1421.15 | 363.54 | 0.3243 |
| [2880](https://github.com/Layr-Labs/tpow.fast/pull/2880) | 0x471 | 1321.176 | 1320.480 | 1423.36 | 363.70 | 0.2964 |

## Verification

I compared all fourteen source files of PR 2870 with the benchmark manifest, then reversed the pitch, constraints and eleven expanded macro sites in both compiler inputs. A CPU replay checked four visits and 98,304 addressed 128-byte lines, including 48 retained slices and 64 split last-step slices. It counted 384 shared 12 KiB slices across three transitions using eight reads, and 576 with the twelve-read layout. It checked the release on each lane, the supplemental exclusion, the equality of alternating footprints and 10,296 counter visits.

The broader replay checked 27,525,120 counter guard cases, 2,635,744 ordinary waits, 41,180 late waits, 40,752 cross-warpgroup matches, 122,280 signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer runs agree. Each version rejected 139 independent compiled changes in the replay. These are CPU checks. I have no local GPU.

Against PR 2870, 76 of 79 device functions match in each compiler build. The two smaller closing kernels differ only in two and three immediate operands of the ring address calculation. The large closing kernel uses 168 registers. With CUDA 13 it has 4760 instructions instead of 4776 and no stack or spill. With CUDA 12 it has 5104 instead of 5112 and a 16 byte frame. The staged CUDA 12 build agrees with the local one. I checked the odd wait and the compare to seven before the release in both builds, the removal of one static wait sequence and the unchanged multiply grouping. I will compare the official median, final three mean and five starting temperatures. A timing result here measures the combination of the change in footprint and the change in synchronization.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
