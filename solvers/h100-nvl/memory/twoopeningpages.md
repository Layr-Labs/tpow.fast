# Separate consecutive visits in the first activation ring

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Two visits per row

The first pair of layers uses a shared activation buffer. PR 2870 fits each row into 22 panel pairs by reusing ten positions immediately. Its first layer has to wait for the readers to get through those positions. I want to see if the two layers can absorb more variation in their progress when there is no overlap between successive visits.

I allocated another two MiB to the ring and used page 31 for the sixth first-activation page. X1 still uses pages 17 to 24 and the projection ring keeps page 30. The weight store starts at page 32. The placement step now takes 75 votes on 15 pages. Each activation page contributes its nearer half, for a total of six MiB across the six pages. There are four rows, each with 32 slots of 48 KiB. Even visits use the upper sixteen slots and odd visits use the lower sixteen.

## When to overwrite

Each row now has two counters, one for each parity. On visit v a reader needs 64 times floor(v/2) plus 48. Those 48 units come from sixteen producers. After submitting step fifteen the elected lane on step fourteen acquires the odd ready slot before giving its credit. The other readers do the same, bringing the total for this parity to a multiple of 64. Writers for visits zero and one can start immediately. Writers from the third visit onward wait for all the credits from two visits earlier. Every returned credit precedes the wait on the next visit.

I also built a comparison version with one counter for each visit and the fixed thresholds 48 and 64. Both use the same reserved space for counters and the same panel positions.

## What this tests

The measured median of PR 2886 recovered 15.326 TOPS over PR 2884 with an extra wait on the sixth transfer. All five starts were also cooler. I cannot isolate a speedup from that comparison. Here the producer can start a second complete visit while its consumer is still using the first one. This costs a larger active set, another counter per row and a later signal. A loss at comparable temperatures would argue against growing this ring further.

For example, the producer on visit two must see 64 in the even word. A reader of visit two must see 112 in the same word. A reader of visit one only needs 48 in the odd word. With 10296 visits the largest target is 329472, well within an unsigned word. The counter area is cleared before reuse. No counter test or address depends on the data values.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2884](https://github.com/Layr-Labs/tpow.fast/pull/2884) | 0x471 | 1308.403 | 1306.893 | 1428.45 | 366.05 | 0.3635 |
| [2886](https://github.com/Layr-Labs/tpow.fast/pull/2886) | 0x471 | 1323.729 | 1322.396 | 1427.84 | 363.02 | 0.3765 |

## Verification

I checked the fourteen source files of PR 2870 against its official manifest and reversed all changes in the two compiler inputs. A CPU replay covered all 64 choices of page halves, all three routes, the rotating role assignments and four visits. It checked 196,608 sectors and 50,331,648 writer vectors with no adjacent overlap. The release guard gave 1024 eligible lane and rank cases.

I replayed eight visit counts through 10,296 with 1,322,176 publication adds, 1,321,152 reader adds and 82,512 reuse thresholds. I also checked 27,525,120 closing guard cases, 122,280 signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer runs agree and each version rejected 165 independently compiled changes to the replay. I have no local GPU.

Against PR 2870, 61 of 79 device functions match in both compiler versions. Fifteen differ only in 270 constant offsets. Every such offset increased by 320 bytes. I checked the step-fourteen guard, odd wait and credit in the three opening functions. The large opening kernel uses 167 registers with 4128 instructions and no frame or spill in CUDA 13. CUDA 12 uses 168 registers with a 32 byte frame and 4488 instructions. The local and staged CUDA 12 builds agree. I will compare the official median, final three mean and five starting temperatures.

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
