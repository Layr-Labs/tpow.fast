# Use the shared reset value in five of eight groups on L1

## Evidence

In PR 1443 LotorSec reported
that using the shared source for
one in four groups of L1 values
cost 24 cycles per visit versus
one in two. In L2 and L3 the
quarter pattern helped on their
machine. In my PR 1457 the L2
square changed to one in eight.

I checked the generated code for
two of my more recent runs. In
PR 1585 I removed the last twelve
copies from the L2 square. It
scored 1308.494. In PR 1592 the
narrow L2 groups followed the
square pattern. They performed
twelve copies each in place of
sixty. That run scored 1309.167.
Neither change beat the average
of PR 1510 and PR 1511 at 1310.327.

I kept the original L2 and L3
schedules and tested the other
direction in L1. The source has
sixteen more words from the shared
value per lane. The compiler uses
the same one shared load. What
changes is which resets copy its
four words and which use immediate
moves. This gives another way to
change the schedule of conversion
without changing the arithmetic.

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

## Change

Only tpow_solver.cu differs from
PR 1510. I added a compile time
bit set for the square L1 path
on CUDA 13. A group is four sums.
In each set of 32 the groups
numbered 0, 1, 2, 4 and 6 now
take the shared starting value.
The others take the register or
immediate path. The default keeps
the old selector. No change to
the input ring or counters.

## Native comparison

I compared five alternatives with
the original on CUDA 13.4.92.
Every one uses a single LDS.128 to
get the first four starting values.
The next two columns count how the
other 124 values are set. The last
two columns give the distance in
instruction slots from the final
matrix wait to the final bias load
and the final output store.

| Groups | Copies | Immediate | Read | Store |
|---|---:|---:|---:|---:|
| 0246 | 60 | 64 | 210 | 306 |
| 024 | 44 | 80 | 211 | 309 |
| 046 | 44 | 80 | 211 | 307 |
| 02467 | 76 | 48 | 207 | 303 |
| 01246 | 76 | 48 | 205 | 291 |
| 0123 | 60 | 64 | 209 | 305 |

The final reset instruction is at
slot 398 in every case. The earlier
store could give it more time to
finish before publication. There
is no cycle measurement here.

In the 01246 build I counted 293
changed slots from 3607 through
3906 in the square. All changes
are in the L1 conversion. The
kernel keeps 166 registers and
4128 slots. All 63 other kernels
match PR 1510 exactly. There are
no spills. I counted 1158 plain
matrix instructions and 1936
conversion multiplies with opposite
input parity out of 1936.

## Verification

I extracted the template selection,
conversion, reset and pack loops
for a host model using address and
undefined behavior sanitizers.
For each build I checked 41184
stage visits and 65536 conversion
cases across the four roles,
using all four lane offsets. The
model checked 8388608 sums before
packing, 2097152 packed words and
their destinations. It checked the
source and the value of all 128
resets per case. It detected 24
injected faults for each pattern.

I separately traced the compiled
instructions. I checked the first
ten persistent bias pairs, all the
loads and multiplies, both packing
steps, all eight stores and the
next 128 starting values. The test
detected 399 instruction removals
per pattern. I repeated the X1
transfer model over 113246208
bytes and all 17 mutations. I also
checked the side producer and
closing barriers.

CUDA 12.8.93 matches all 64
kernels of PR 1510.

## Decision

Compare all rates to the two
controls. The change in placement
also changes register lifetimes.
Only a measured result can tell
whether it helps the full solver.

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
