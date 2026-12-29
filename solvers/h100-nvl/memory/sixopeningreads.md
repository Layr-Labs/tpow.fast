# Fit 26 pairs per row in the five pages of the first activation ring

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Fitting more slots into the same allocation

PR 2883 lost time despite removing a redundant wait. The elected lane might be reaching the release too late. In PR 2870 a row of the first activation ring uses 22 pairs of panels. There are four rows. Each panel holds 192 by 128 signed bytes. Together the 88 pairs use 4.125 MiB. The home half of five 2 MiB pages holds up to 5 MiB. I used the remaining capacity to separate alternating visits further without a new allocation.

The producer table assigns a pair to eight sectors for the first 128 rows and four for the remaining 64. Two adjacent pairs therefore need three groups of eight sectors each. The five pages have space for 160 groups and four rows of 26 pairs need 156. The new active area is 4.875 MiB. The same parity formula selects the home half for each sector. The table for the leading sectors and the table for the tail each grow by 16 unsigned entries.

## Credit after six ordinary reads

Even visits occupy pair positions ten through twenty-five in each row. Odd visits occupy zero through fifteen. Their intersection is ten through fifteen. Even readers start with local pair indices zero through five in order. Odd readers start with 14, 15, 12, 13, 10 and 11. Both have acquired the entire intersection once the ordinary ready wait of step five completes. This wait runs on every lane including the elected lane. The multiplies use shared copies. Only the global source can be reused after all sixteen readers return a credit. The thresholds remain 48 producer credits and 64 combined credits per visit.

Compared with the ordinary tenth-read version this changes the tables, their indexing and the step tested after the wait. I also compiled and replayed a 24-pair version that returns the credit after eight steps. The extra footprint might cost more in cache misses than an earlier credit saves. The closing layers, the supplemental layout, the number of transfers and the launch schedule are unchanged.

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
| [2881](https://github.com/Layr-Labs/tpow.fast/pull/2881) | 0x471 | 1321.924 | 1320.918 | 1423.78 | 363.15 | 0.3643 |
| [2883](https://github.com/Layr-Labs/tpow.fast/pull/2883) | 0x471 | 1306.569 | 1305.823 | 1427.84 | 366.35 | 0.2801 |

## Verification

I checked all fourteen source files of PR 2870 against its official manifest and compared the two compiler inputs to the ordinary tenth-read version. Restoring the two lookup tables, the iterator, the capacity check, the release test in sixteen expanded sites and a one-line diagnostic offset restores the parent. The CPU replay covered all 32 assignments of page labels, the addresses of writers and readers, four visits, 98,304 sectors and 25,165,824 writer vectors. Across the three transitions there were 27,648 overlaps on the six-read version and 36,864 on the eight-read version. Both views of every intersection matched the expected prefix.

The replay also checked 64 eligible lane cases, 10,296 counter visits, 27,525,120 closing guard cases, 122,280 signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer runs agree and each version rejected 147 independently compiled changes to the replay. I have no local GPU.

Against PR 2870, 61 of 79 device functions match in both compiler versions. Fifteen differ only in 270 constant offsets. I checked the increase at every site, 128 bytes here and 64 in the other build. I checked the ordinary odd wait, the step-five guard and the release in all three changed opening functions. The large opening kernel uses 167 registers with 4088 instructions instead of 4096 on CUDA 13, with no stack or spill. CUDA 12 uses 168 registers with a 32 byte frame and 4496 instructions instead of 4488. Its extra static arrival sites for barrier four are also present in the ordinary tenth-read version. All staged CUDA 12 bodies agree with the local build. I will compare the median, last three mean and five starting temperatures.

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
