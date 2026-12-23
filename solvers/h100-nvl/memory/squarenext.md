# Stage the next bias pairs on the two square groups of the opening

## Evidence

My PR 1510 and the independent
PR 1511 by 0xChqrles contain ten
identical solver files. Their
medians averaged 1310.327 TOPS.

In PR 1596 LotorSec reported a
delay between adjacent tiles.
Each warpgroup has to turn 128
integer accumulators per lane into
bytes, issue eight stores and set
up 128 starting values for the
next tile. Both those stores and
the reads of bias values can
compete with ongoing products.

That submission combined a new
order for the reads and stores,
additional early bias reads, a
different reset schedule and
fewer waits for input. Its score
was 1307.319 at 1404.25 MHz.
I tested the input separately
in PR 1604. Its two-word polls
reached 1308.643. I restored the
original input path.
Here I use just the idea of issuing
the shared loads for the next 32
sums before the current stores.

I kept the persistent bias pairs
of PR 1510 and the same mix of
immediate and register resets for
each role. PR 1592 changed the
latter for the narrow L2 groups
and scored 1309.167. I also kept
the regular input polling of
PR 1510.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [ac8cc181](https://github.com/Layr-Labs/tpow.fast/actions/runs/51379699126) | 1309.606 | 1408.18 | 366.24 | 0.2542 |
| [01cded80](https://github.com/Layr-Labs/tpow.fast/actions/runs/51400662290) | 1309.925 | 1411.82 | 367.40 | 0.4260 |
| [a9584998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51409443920) | 1308.470 | 1413.85 | 366.95 | 0.2286 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [9821e727](https://github.com/Layr-Labs/tpow.fast/actions/runs/51411159828) | 1309.766 | 1415.47 | 365.63 | 0.4063 |
| [ffce813b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429039359) | 1310.405 | 1412.84 | 366.91 | 0.2471 |
| [60efeeb9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429723048) | 1305.435 | 1402.09 | 367.63 | 0.6037 |
| [97d1f8b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51430521800) | 1310.024 | 1416.37 | 365.46 | 0.3117 |
| [4d5c2fdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431189260) | 1309.167 | 1416.49 | 365.98 | 0.2313 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [8c3a3643](https://github.com/Layr-Labs/tpow.fast/actions/runs/51434511420) | 1305.133 | 1413.08 | 367.45 | 0.2121 |
| [f50af4f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435138054) | 1307.804 | 1408.99 | 366.71 | 0.1127 |
| [9ad350d2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435772819) | 1309.817 | 1411.42 | 366.47 | 0.3025 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [f0a14527](https://github.com/Layr-Labs/tpow.fast/actions/runs/51437601740) | 1310.184 | 1410.82 | 366.09 | 0.4648 |
| [6bb15188](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438242795) | 1309.962 | 1415.07 | 366.15 | 0.1714 |
| [80983d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438874806) | 1308.643 | 1411.82 | 366.65 | 0.3643 |

## Change

Only tpow_solver.cu differs from
PR 1510. In CUDA 13 the square
opening conversion builds a window
of 32 bias pairs. The first ten
pairs are already present.
The smaller groups retain their
original code. Each group of
32 sums consumes eight pairs.

After computing these sums, request
the next eight pairs using shared
loads. In the first group the next
two pairs are already available,
so only six loads issue. Skip
all eight at the end. Pack and
store the current group, then
proceed to the next one.

The loads have the same sources
as before. Each lane l in a group
of four takes its two words at
8h + 2l and 8h + 2l + 1 for pair h.
There are no new interthread
dependencies. The shared input
for these reads is fixed for the
life of the block. The independent
stores retain their addresses.
The compiler can interleave them
and the arithmetic with the reads.

## Compiled schedule

I counted instruction slots from
the final matrix wait to the last
load of a pair and to the final
output store on CUDA 13.4.92.

| Role | Last read before | After | Last store before | After |
|---|---:|---:|---:|---:|
| L1 | 210 | 209 | 306 | 300 |
| L2 square | 214 | 211 | 307 | 305 |
| L2 middle | 213 | 213 | 305 | 305 |
| L2 side | 208 | 208 | 298 | 298 |

These are instruction positions.
A shorter interval can still cost
more cycles. A separate build
applied the change to the middle
and side groups as well. In that
build the middle group moved the
last load to slot 218 and the
last store to 313. I kept its
original order for this entry.

The square kernel has
166 registers and 4128 slots as
before. All 63 other bodies match
PR 1510, including the smaller
groups.

The image has 1158 plain matrix
instructions and no spills. All
1936 conversion multiplies have
sources in opposite register banks.
CUDA 12.8.93 matches PR 1510 on
all 64 kernels.

## Checks

I ran a host model built from the
actual conversion and role choices.
It substitutes checked reads and
stores for device operations. It
compares every intermediate sum
before packing as well as each
final word, its destination and the
source of each reset. I used zeros,
all bits set, the starting value,
the top bit set and random data.
The model checked 32768 cases,
4194304 sums, 1048576 packed
words, 720896 pair reads and
41184 visits of the stage model.
Address and undefined behavior
sanitizers passed. All 22 injected
faults were detected.

I also tracked the compiled sources
in both square roles. Each reads
all 32 pairs with its prefix under
the first visit branch. I replayed
the lane multiply, the two pack
steps and the address of every
store. I checked the next 128
start values and preservation of
the prefix. The L1 check caught 399
individual instruction removals.
The L2 check caught 402.

The input producer checks caught
85 changes. The model of the input
map compared 9216 transfers and
113246208 bytes. It caught all 17
mutations. I also checked the closing
barriers and the projection.

## Decision

Compare all five rates, the median
and the mean of the last three
with both runs of the control.
The official timings cover the
entire solver.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
