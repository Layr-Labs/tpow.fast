# Place three projections between the last and first products of L4

## Evidence

LotorSec PR 1638 reported that
on a separate NVL the slowest
L4 cluster lost 291 cycles per
visit on their PR 1596 and 220
on the new schedule. They
reported a 0.49 plus or minus
0.22 TOPS gain after adjusting
for temperature in 24 paired
rounds at 400 W.

I verified the ten worker files
and all five trial rates for
both. PR 1596 scored 1307.319
and PR 1638 scored 1309.925.
Those single medians differ
by more than the reported
paired gain. PR 1638 started
at 1311.462 and its last three
averaged 1309.686.

I took the L4 changes between
those entries and applied them
to my own PR 1510. That keeps
the channel order, the opening
loop, its handoffs, the eight
pages and the host schedule of
the two identical controls.
Only tpow_solver.cu changes.

My PR 1523 used an advanced
first product with a different
issuer for the second input.
Here the same lane that waits
for the next Y3 row handles
the first product's transfer
and the two parts of the
following transfer.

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
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [f0a14527](https://github.com/Layr-Labs/tpow.fast/actions/runs/51437601740) | 1310.184 | 1410.82 | 366.09 | 0.4648 |
| [80983d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438874806) | 1308.643 | 1411.82 | 366.65 | 0.3643 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [152b504a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51440938011) | 1308.895 | 1413.45 | 366.31 | 0.5050 |
| [189a8dd6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51441590812) | 1309.674 | 1411.62 | 366.12 | 0.2237 |
| [1b8d7fd7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51442205622) | 1308.310 | 1411.42 | 366.44 | 0.2868 |
| [4838c2bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51442959231) | 1303.529 | 1411.85 | 367.59 | 0.3896 |
| [39d958e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51443592378) | 1309.167 | 1411.82 | 366.44 | 0.1217 |
| [24061f9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51444236386) | 1309.909 | 1414.86 | 366.41 | 0.2165 |
| [23849ae6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51445130167) | 1306.676 | 1406.76 | 366.58 | 0.5665 |
| [618ac606](https://github.com/Layr-Labs/tpow.fast/actions/runs/51445749608) | 1309.321 | 1413.24 | 369.18 | 0.1746 |
| [67402323](https://github.com/Layr-Labs/tpow.fast/actions/runs/51446428992) | 1309.230 | 1413.04 | 366.24 | 0.2910 |
| [07818e3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51447039626) | 1309.164 | 1411.42 | 366.40 | 0.2615 |
| [834e1b0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51447882110) | 1301.477 | 1399.86 | 368.58 | 0.1541 |
| [bd2f0f28](https://github.com/Layr-Labs/tpow.fast/actions/runs/51448501606) | 1308.686 | 1411.01 | 366.61 | 0.4189 |
| [6db0c448](https://github.com/Layr-Labs/tpow.fast/actions/runs/51449194326) | 1308.181 | 1410.41 | 366.60 | 0.1089 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |
| [15d7c605](https://github.com/Layr-Labs/tpow.fast/actions/runs/51449827431) | 1307.099 | 1408.99 | 367.28 | 0.3024 |
| [40f1746f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51450447331) | 1308.587 | 1413.24 | 366.72 | 0.1392 |
| [2b35507a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51451488008) | 1307.247 | 1404.25 | 367.42 | 0.1762 |
| [6c1db16c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51452119088) | 1305.281 | 1406.35 | 367.13 | 0.1012 |
| [41862121](https://github.com/Layr-Labs/tpow.fast/actions/runs/51370769153) | 1309.768 | 1413.85 | 366.05 | 0.1621 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [d47a7e70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51452796924) | 1308.856 | 1410.20 | 368.91 | 0.2508 |
| [251a566d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51453418274) | 1309.626 | 1407.33 | 366.48 | 0.3330 |
| [a2c9d43c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51454040293) | 1307.988 | 1406.76 | 367.01 | 0.3057 |
| [c36d0d82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51454661104) | 1308.359 | 1411.01 | 366.71 | 0.2893 |
| [b4e53e82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455259833) | 1309.940 | 1415.88 | 365.90 | 0.0859 |
| [a5eca9e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455866460) | 1306.967 | 1416.49 | 366.35 | 0.2243 |
| [a2dcadf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51456503091) | 1308.877 | 1408.77 | 366.83 | 0.3667 |
| [c53c22d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51457139564) | 1310.135 | 1411.62 | 366.29 | 0.2559 |
| [8e8f13b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51457749234) | 1308.706 | 1410.61 | 366.92 | 0.1834 |
| [945eb6cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458333185) | 1309.269 | 1411.01 | 366.26 | 0.2898 |
| [0442d84d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458906703) | 1310.301 | 1411.23 | 366.57 | 0.2434 |
| [ddd32b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51459543821) | 1309.970 | 1410.20 | 366.25 | 0.2160 |
| [ba21c9a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460165255) | 1307.726 | 1412.03 | 366.53 | 0.2255 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [f050b374](https://github.com/Layr-Labs/tpow.fast/actions/runs/51461358576) | 1308.656 | 1407.95 | 369.41 | 0.2233 |
| [df583862](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462140851) | 1306.609 | 1407.77 | 366.83 | 0.5526 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |

## Change

This changes the regular L4
square on CUDA 13. The last
step has three commits after
four, six and eight multiplies.
Group one reads its low panel
first. After its sixth multiply
it waits on barrier fourteen
for group two to queue the
projection. The other groups
also commit but skip this wait.

The first step of the next
visit has commits after five
and eight multiplies. Group
two waits after the fifth for
group one to queue its previous
projection on barrier fifteen.
The first visit skips the wait
and the last projection skips
the matching announcement.
Each join covers 256 threads.

## Transfer

The second step starts on
the low panel. Its rows 96
through 191 are transferred
early by column one. This
quarter is clear of the old
projection weights in the
upper panel. It overlaps the
old low reads of group two
and part of group one.

Group two contributes once its
reads are complete. Group one
uses wait group two after its
three commits, which retires
the four low multiplies. Its
first warp joins the first
warp of group two on barrier
thirteen. One lane sends a
credit to column one of the
same row. Four such credits
free the quarter.

The transfer has a separate
12288 byte expectation at
the old shared reset vector.
The regular fourth layer gets
all its reset values without
reading that vector. The
remaining expectation is
36864 bytes on the usual
stage. Group zero waits for
the usual stage. Group one
waits for both. Group two
can start on the early quarter
and waits for the usual stage
before its second panel.

The initial visit and all
non-square groups keep their
original transfer sizes. I
kept the projection reductions
in one block with the same
eight destinations. The
ordinary release still waits
for all three projections.

## Checks

I ran the two actual transfer
helpers on the host with
recorded barrier and copy
operations, including both
panel orders, all 16 ranks
and all 9987 turns of a full
regular bundle. On each path
159792 transfers gave 639168
arrivals and 7854096384 bytes
of deliveries. CUDA 13 splits
the expectation count into
319584 entries while CUDA 12
keeps 159792. I checked the
credit routing for all 384
threads per rank. Address and
undefined behavior sanitizers
were on. The checks caught
ten and eight respective faults.

The step model took the loop
and descriptor increments from
the source. I checked 3989184
steps and 31913472 products
for two compiler choices, both
loop forms and all three
groups. It checked the commit
boundaries and waits and caught
12 injected faults. I checked
the transfer and projection
ordering in six cluster graphs
from one to eight visits. They
covered 13428 events and 8352
ordering checks. Fourteen
broken variants failed.

I also matched the first input
stores and reads over 113246208
bytes with 17 mutations detected.
The side producer and its bias
reads passed the compiled checks.

## Compiled paths

PR 1638 passed the official
benchmark but its separate
compile check failed. I limited
the scheduling change to CUDA
13 and made the dense return
assertion depend on the new
path. I added checks on the
descriptor, panel size, commit
mode, voting and projection
options. CUDA 12.8.93 matches
all 64 kernels of PR 1510.

On CUDA 13.4.92, keeping six
bias pairs in registers caused
eight bytes each of spill
stores and loads. Five pairs
give a 168 register square with
no spills. Its size increases
from 3952 to 4448 slots. All
other 63 bodies match PR 1510.
I counted 1174 plain matrix
instructions and 1936 of 1936
conversion multiplies with
opposite input parity.

I checked the compiled commits,
stage gates, descriptor steps,
two multicast paths, reduction
pairs and all 128 resets. Those
checks caught 299 instruction
omissions. I traced the five
persistent bias pairs and
the other 27 loads through
the 128 conversions. This
caught 168 omissions.

## Decision

Compare all five rates with
PRs 1510, 1511, 1523 and 1638.
The extra work can cost more
power even if it shortens the
time between groups. The
measurements on another card
are only a reason to test.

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
