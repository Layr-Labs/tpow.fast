# Check two credits together and retry the input after the stage arrival

## Evidence

In PR 1593 trajore reported that
on a second NVL the L1 writer
waited for Y1 space on 36 percent
of visits. L2 waited for L1 on
93 percent. The L1 turn took an
extra 0.9 percent of a visit.
The private timings help select
a place to work. All rates in the
table below come from the ranked
machine.

My PR 1178 paired the output
and input checks on an older
schedule. The median fell from
1305.361 in PR 1160 to 1304.803.
It required the new input before
the old visit could finish. Its
two writers also had to provide
two input credits for a chunk.

I returned to my PR 1510 with
eight input chunks, one writer
each and a measured average of
1310.327 TOPS with the identical
solver in PR 1511. I kept its
previous rule for when a stage
can finish. Only the first check
of the next input moves forward.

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

## Change

Only tpow_solver.cu changes.
This is the CUDA 13 square L1
path at step fourteen. The
existing elected lane reads
the next input flag. The lane
whose number differs in bit zero
reads the previous row counter.
They share a load instruction.
Both use GPU acquire semantics.

The pair of row groups selects
one of two words. The first
input of the next visit has
index sixteen times the next
visit plus the pair. It needs
one credit. The previous row
needs 64 times the current visit,
from 48 producing warpgroups
and 16 readers per turn. The
first visit skips the row read.
The last skips the input read.

Only the adjacent lane loops
before the warp barrier. It
does so only if the previous
row is still in use. The full
warp joins, then the elected
lane supplies the release arrival
to complete the existing stage
fifteen gate. The original byte
expectation and all transfer
waits stay in place.

On an input hit the same elected
lane still executes the global
async proxy fence. On a miss it
runs the old input loop including
the fence. It owns the following
transfer in either case. The
separate return of the old
input by warp one is unchanged.

## Comparison

I compiled four alternatives
with the two checks in the same
lane. All kept 63 of 64 kernels
identical. The version that read
both flags before inspecting
them had 4168 slots in the
opening square at 166 registers.
It still used two separate load
instructions on the hit path.

I also compiled four ways of
pairing lanes. In the selected
build one shuffle finds the
adjacent lane. The opening
square has 4160 slots at 167
registers compared with 4128 at
166 for PR 1510. The output
has no spills. It keeps 1158
plain matrix instructions and
1936 of 1936 conversion
multiplies with opposite input
parity. The other 63 kernels
match on CUDA 13.4.92.

## Checks

I extracted the paired code for
a host model with address and
undefined behavior sanitizers.
For each version I checked
2635776 warps. I varied all
32 elected positions, all four
rows and every visit through
10295 both as a last visit and
in a full bundle. I varied the
initial hits and delayed credits.
The model recorded 1317760 first
input reads and 658880 retries
after the arrival. It checked
6588800 reads of the old row.
It caught 20 injected faults
per version.

I checked the compiled path from
the byte expectation through the
old row test and the gate to
the next transfer. The initial
load at slot 3300 serves both
lanes. A failed row check goes
to the retry at 3309 before the
join at 3315. The arrival is at
3316. An input hit reaches the
fence at 3352. The retry at 3362
reaches the other fence at 3367.
The checks caught 105 single
instruction removals.

The first input model again
matched all 113246208 bytes and
caught 17 mutations. I checked
the side producer, the closing
barriers and the projection.
CUDA 12.8.93 matches all 64
kernels of the control.

## Decision

The initial read still touches
two cache lines. One load site
may save little and the extra
warp barrier costs time. Compare
the median and the last three
trials with both controls.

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
