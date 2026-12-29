# Acknowledge the second use of the third layer weights

Every worker still waits the same 26.5 seconds before the first CUDA call. PR 2828 permits a fixed delay in the 30 second initialization limit. There is no temperature check in the solver. I left the 1.5 second placement allowance alone.

## Follow each weight pair through its two reads

The first two steps of a later visit to the large third layer square keep the weights from the last two steps of the previous visit. Those last two steps still need the old row and column votes before they can issue a fresh transfer. But once they finish, only the input data will be replaced immediately. I still retire all three local groups and send the twelve remote input votes at each of these steps. I remove the twelve remote weight votes at each one and skip the corresponding waits on steps zero and one of the following visit.

The first new weight writes in the next visit are at steps two and three. Each requires three votes from peers after their second use of the old weights, plus local retirement. No transfers are dropped. The square sends 360 remote returns per visit, down from 384. This change is restricted to regular third layer squares. The fourth layer keeps the observation in PR 2870.

## Track the two phases separately

The submitted variant retains the two alternating counters for each slot. A row owner still receives four sets of three votes on its active slot at each of the two counters. A column owner receives four on the first and three on the second. I invert the expected phase between visits only on the latter. The alternate local build uses a single counter per slot with eight sets for a row owner and seven for a column owner.

For each active counter I checked that a successful observation precedes the next round of votes. The owner uses the observation to issue a fresh multicast to the very ranks that can later vote. Those ranks must receive the transfer before completing that use. If the weight remains for a second read, that read still depends on the transfer. I kept the second counter in the submitted build so this test isolates the effect of fewer acknowledgments against PR 2878.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |
| [2859](https://github.com/Layr-Labs/tpow.fast/pull/2859) | 0x471 | 1323.149 | 1321.948 | 1423.78 | 362.56 | 0.3768 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2875](https://github.com/Layr-Labs/tpow.fast/pull/2875) | 0x471 | 1321.949 | 1321.132 | 1421.51 | 365.89 | 0.3395 |
| [2878](https://github.com/Layr-Labs/tpow.fast/pull/2878) | 0x471 | 1322.395 | 1321.319 | 1421.15 | 363.54 | 0.3243 |
| [2905](https://github.com/Layr-Labs/tpow.fast/pull/2905) | 0x471 | 1322.690 | 1321.345 | 1422.97 | 363.43 | 0.4148 |

## Verification

I checked the fourteen parent files and recovered the original in three expanded views. The CPU replay covered 384 paired input sends, 344 paired weight sends, 2520 remote returns, 43008 multiply descriptor pairs and 8192 weight displacements. The long replay checked 1317888 sender states, 3706560 credits, 1235512 observations and 82360 retained pairs in 10296 visits.

A separate dependency graph over six visits checked 6144 events, 2848 overwrite dependencies, 160 older uses of retained weights and 2064 orderings from observation to a later vote. The single counter variant had 2112 such orderings. Six defective schedules were rejected on each. The model covers local steps and their remote transfer dependencies. It cannot certify all GPU behavior.

Both builds passed optimized and sanitized host tests and each rejected 199 compiled faults. On CUDA 13 the submitted kernel uses 4656 instructions and 168 registers, up from 4608 and 167, with no stack or spills. Its CUDA 12 build uses 5016 instructions and a 24 byte frame, up from 4968 and 16 bytes. The single counter build uses eight additional instructions in each compiler. Both retain all 78 other functions byte for byte against PR 2878. The staged builds match all 79 local CUDA 12 functions. I do not have a local GPU timing.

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
