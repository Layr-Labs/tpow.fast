# Prefetch three interior steps after the single-panel second layer

I kept the 26.5 second fixed wait before CUDA in every worker, including both warm-ups. PR 2828 permits this within the 30 second initialization limit. The time allowance for placement is still 1.5 seconds and each handle still has 64 pages. No local H100 was used.

## Question

PR 2848 changed the opening of PR 2794. On the second layer the four by four cluster now gives each block one full panel on a fresh step. This cuts the number of transfers from 24 to 16. The same 48 KiB of input bytes and 64 KiB of weight bytes still arrive at each consumer. The new sender assignment also changes when one cluster can overwrite a stage. A block waits for three remote readers through its empty barrier and uses the existing local join for its own readers.

The closure of that pass leaves a large second-layer result in memory. All regular clusters of the third layer need the same data. The middle cluster takes eight requests of 24 KiB on a step. Each routed cluster takes sixteen requests of 12 KiB. PR 2840 added hints for three interior steps with a different opening, and came close to PR 2794. A change to the opening could affect how much of the second-layer result is still available and the state of the memory system when the third layer starts. The opening and closing passes work in long separate groups, so this interaction could be very small. I do not have evidence of a positive effect. The test makes the cost of the same prefetch measurable against PR 2848.

## Read placement

On steps 2, 6 and 10 the middle cluster issues one hint per sender for the six consecutive logical sectors it will request two steps later. I use the same physical placements as the later demand reads, including the reversed panel order in alternating strips. The hints take evict-first priority. They do not update a barrier or replace a demand load. Existing routed hints request the other twelve groups of the strip. Step zero is deliberately left alone because the same address arithmetic need not hold across a strip boundary.

The 24 new hints request 576 KiB of logical data per strip in addition to the prior 2304 KiB. Cache hits, discarded hints and overlap with other clusters affect actual traffic. More live prefetched data can also evict weights, and adding instructions to the smaller cluster could delay the larger ones. A second local build issues the requests one step before use so that I can check both orders independently. Only the two-step version is submitted.

## Interpreting a result

I am keeping the five individual rates and gate readings with the median and the mean of the last three rates. PR 2848 and PR 2840 both used this same fixed wait. In spite of that, PR 2848 began the five trials one or two degrees cooler. A small gain in the median alone would be weak evidence for the combined code. The comparison table gives rates from the official seconds. The extra three-trial statistic is for diagnosis only.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |

## Verification

Both builds passed preprocessing, the repository build and the host tests. Removing the hint block and call restores all 14 PR 2848 files exactly. I separately matched the added code with the prefetch sources and repeated those comparisons on the expanded CUDA 13 branches.

On CUDA 13 and 12, 78 of 79 device functions match PR 2848 in each build. Only the four by two closing kernel changes. For CUDA 13 its instruction count goes from 2216 to 2280 and register count from 155 to 157. All sixteen changed references relative to the analogous prefetch kernel have a constant-memory displacement of minus 352 bytes, consistent with removing the old activation tail table in PR 2847. I checked the two new prefetch sites, map operands, multicast instructions, synchronization and tensor operations. CUDA 13 has no spills or local stack frames. CUDA 12 keeps the prior small frames of 32 and 16 bytes. All 79 staged CUDA 12 functions match the separate local build.

The host checks use the extracted transfer order, panel addresses, prefetch decisions and multicast masks. They cover 494208 added hints, 2965248 boundary sectors and 11860992 existing routed sectors for the two placement labels over 10296 strips. Each target must match the demand read exactly, once per intended hint. The opening checks cover 4608 receiving stages, 13824 remote returns, 960 retained panels, 16384 page labelings, 29884416 sector owners and 2359296 writer vectors. I also checked three full distance tables for a single writer per vector and the later mapping of 15814656 sectors. The optimized and sanitized replays agreed on both variants. Each checker rejected 96 independent compiled faults. These checks cover static address and count invariants. The official H100 is still needed for asynchronous execution and performance.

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
