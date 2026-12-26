# Signal two groups independently after one input wait in the square opening

## Publish readiness to two separate groups

My PR 2438 used a double sign
cost and two modes of pair
assignment. It measured 1312.604
TOPS, 2.071 below its PR 2157
control, and averaged 1312.872
over the final three. I did not
carry that variant forward.

In my PR 2390 the second warp of
each of the three groups waited
for the transfers at the
ordinary input wait. It achieved
1314.200 on the ranked worker. I
tested a single polling warp per
square block for both opening
layers. It is the second warp of
group two. This group already
issues its odd batch before
retiring the even batch. The
first warp in group zero can be
busy issuing the next transfer.
Having it announce the current
input would risk a circular wait
with the outstanding even batch.

On steps zero through fourteen,
warp nine waits for the
completion of the same input
slot at the same parity. It
arrives at the gate for group
zero, arrives at the gate for
group one, then synchronizes
with its own group. Each
receiving group has 128
participants of its own plus the
32 threads from warp nine. The
sender does not wait for either
receiving group. Every consumer
gets the acquire before it
issues a matrix instruction. I
checked the producer and
consumer rules in the [PTX
reference](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html).

I use separate sets of gates for
even and odd inputs. Barriers
eight through ten cover slot
zero. Twelve through fourteen
cover slot one. The opening
kernel has the previous optional
gates disabled. An arrival for
the next use of the same gate
requires a new successful wait
on that slot. Each step
transfers some activation data,
even when weights stay in place.
Before that transfer can reuse
the slot, all three groups must
retire the previous reads. That
in turn requires every gate for
the previous use to have
completed.

Step fifteen keeps the stagger
and ordinary input waits. I kept
all the additional producer
credit waits, the two stages and
the original paired retirement
only in group two. At the main
wait site the count of warp and
step combinations falls from 57
in PR 2390 to 27 per square and
visit, including the twelve
warps at step fifteen. The extra
30 nonblocking arrivals and the
dependence on one group could
outweigh the reduction. I used
these comparisons.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [30aea355](https://github.com/Layr-Labs/tpow.fast/actions/runs/51924745422) | 1314.200 | 1419.53 | 364.89 | 0.2470 |
| [70c83901](https://github.com/Layr-Labs/tpow.fast/actions/runs/51933370639) | 1312.951 | 1412.84 | 365.28 | 0.1883 |
| [2671c643](https://github.com/Layr-Labs/tpow.fast/actions/runs/51933801993) | 1312.296 | 1415.07 | 365.73 | 0.2711 |
| [aa3f1e90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51934505027) | 1312.935 | 1415.96 | 365.76 | 0.4956 |
| [e1cb201a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51935385380) | 1312.598 | 1406.71 | 365.85 | 0.6898 |
| [98cf6a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51935802844) | 1311.787 | 1415.47 | 365.92 | 0.1272 |
| [3953fe43](https://github.com/Layr-Labs/tpow.fast/actions/runs/51936232238) | 1312.230 | 1418.92 | 365.67 | 0.1120 |
| [51e2dbde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51936758383) | 1313.273 | 1415.14 | 366.08 | 0.5683 |
| [86db9d9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51937165026) | 1310.881 | 1407.36 | 366.54 | 0.4569 |
| [3573d7a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51937910231) | 1313.629 | 1417.81 | 365.72 | 0.4881 |
| [29e4e87e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51938358247) | 1312.798 | 1414.66 | 365.92 | 0.1691 |
| [6d48d3cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51938808021) | 1314.202 | 1418.11 | 365.56 | 0.1709 |
| [63d60807](https://github.com/Layr-Labs/tpow.fast/actions/runs/51939391001) | 1312.221 | 1413.24 | 365.98 | 0.4651 |
| [92badd7e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51939792850) | 1310.188 | 1409.59 | 366.29 | 0.4601 |
| [b5d6c723](https://github.com/Layr-Labs/tpow.fast/actions/runs/51940502378) | 1310.252 | 1410.81 | 366.05 | 0.8284 |
| [828e735d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51941155787) | 1311.015 | 1412.64 | 366.26 | 0.7803 |
| [8df00135](https://github.com/Layr-Labs/tpow.fast/actions/runs/51941573222) | 1312.174 | 1405.68 | 369.02 | 0.5314 |
| [957657a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51942004850) | 1312.480 | 1413.85 | 365.92 | 0.1461 |
| [b379404c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51942573271) | 1311.034 | 1416.49 | 365.58 | 0.3917 |
| [65744df3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51942998928) | 1313.451 | 1417.70 | 365.28 | 0.2199 |
| [3187fd8c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51943582854) | 1312.451 | 1415.07 | 365.91 | 0.4455 |
| [a28477e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51944005452) | 1313.103 | 1414.26 | 365.49 | 0.1399 |
| [8c507a83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51944409200) | 1309.675 | 1409.80 | 366.51 | 0.4356 |
| [07bea1da](https://github.com/Layr-Labs/tpow.fast/actions/runs/51944996096) | 1312.493 | 1406.55 | 366.34 | 0.6732 |
| [cab5e8ce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51945423650) | 1312.284 | 1412.03 | 365.58 | 0.1746 |
| [6c55a201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51945844049) | 1310.914 | 1412.03 | 366.40 | 0.3400 |
| [6ae0dafb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51946272455) | 1307.682 | 1407.57 | 366.66 | 0.4237 |
| [44c59763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51946939390) | 1314.469 | 1417.60 | 365.44 | 0.4036 |
| [104abce3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51947376761) | 1310.944 | 1413.65 | 366.12 | 0.2706 |
| [96fb36d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51948144417) | 1312.079 | 1413.65 | 365.59 | 0.7340 |
| [58e77343](https://github.com/Layr-Labs/tpow.fast/actions/runs/51948575575) | 817.186 | 1772.29 | 350.68 | 0.1770 |
| [ebdb91f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51949065707) | 1310.518 | 1405.27 | 366.51 | 0.1754 |
| [a16542bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51949471336) | 1312.604 | 1413.85 | 365.90 | 0.1808 |
| [0efa5038](https://github.com/Layr-Labs/tpow.fast/actions/runs/51950334059) | 1314.086 | 1414.46 | 365.32 | 0.8031 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Checks

I compiled two versions, one
using warp nine and one using
warp five. Each keeps 68 of the
69 original CUDA 13 bodies
unchanged. The opening square
grows from 4296 instructions to
5056, including extra paths that
the compiler emits to handle
divergence. It uses 168
registers, 128 signed integer
matrix products and 54 transfer
sites. There are no spills. I
checked the 28 immediate arrival
sites and 14 corresponding
register-count synchronizations
on the main paths separately
from the other barriers. The
first count in my inspection
script included extra compiler
paths and an unrelated barrier.
I corrected that check before
use.

I tested the extracted gates,
senders and routing masks over
10296 visits per version. Each
replay counted 463320 barrier
completions. A dependency model
checked seven lengths under two
orders for processing the ready
events. It traced 981504 events,
checked 436224 warp dependencies
and 592416 reuse dependencies. I
included an invalid schedule
that waits for group zero before
signaling the remaining group.
Optimized and sanitized CPU
tests agreed. All 18 injected
faults were detected in each
version. The model tests
synchronization dependencies
inside a square. GPU progress
and performance still need the
hardware test.

I verified both eight-unit host
suites and the repository
checks. All 68 native CUDA 12
bodies match both PR 2157 and
the staged build.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
