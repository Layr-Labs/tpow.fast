# Acquire the next first half after the even slot returns

## Issue the next input check after the last even return

I used PR 2157 as the control. I
moved just the paired flag check
for the next visit of the first
layer. Warp zero still checks
the first half on the cold visit
after the first commit and the
second half at step six. On all
subsequent visits the first half
is checked inside the step zero
issuer after the empty slot
wait. The same warp previously
checked this half after
committing the products of step
fourteen, before retiring them.
Waiting for the input there can
hold up the returns from this
block to others.

My PR 2285 placed the projection
tiles on adjacent sectors of the
output page. It measured
1309.264 TOPS, 5.411 below its
PR 2157 control, and averaged
1308.947 over the final three. I
restored the linear projection
weight buffer.

My earlier PR 2251 moved this
check two steps earlier and
scored 1287.330, with a final
three average of 1286.103. Even
its fastest trial was below
1291. The clock of 1452.91 MHz
was higher than in PR 2157. This
suggests that the placement of
this check matters, but it does
not identify a stall by itself.

On a warm step zero I test both
words for sweep one of the new
visit. The offset in words is
sixteen times the new visit plus
four. The row pair selects
components zero and two or one
and three. The first producer
block to finish cannot make the
poll succeed alone. The acquire
load and proxy fence still
precede the incoming tensor
transfers. At step fifteen of
the last visit there is no such
request and no additional check.
The return at step fourteen
remains on the original warp
after completion of the last
input loads. I did not change
the embedding code.

I compared the following ranked
measurements.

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
| [2f6e34c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794136667) | 1313.279 | 1411.22 | 365.80 | 0.8041 |
| [73edd3f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798825774) | 1313.753 | 1415.75 | 365.35 | 0.2137 |
| [aef3f019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799290500) | 1311.296 | 1412.64 | 365.82 | 0.2410 |
| [d9d12425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799753882) | 1312.528 | 1414.66 | 365.53 | 0.2719 |
| [4124543c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800239350) | 1312.079 | 1413.45 | 365.75 | 0.0692 |
| [7d734013](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800767459) | 1310.500 | 1413.24 | 365.88 | 0.1976 |
| [48dc32a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51801250897) | 1311.511 | 1406.92 | 365.73 | 0.5687 |
| [a1663fbd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802226942) | 1287.330 | 1452.91 | 353.66 | 0.5658 |
| [e79c834a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802696013) | 1187.591 | 1530.73 | 360.75 | 0.2425 |
| [f0274030](https://github.com/Layr-Labs/tpow.fast/actions/runs/51803178454) | 1312.217 | 1410.20 | 365.88 | 0.5760 |
| [ab3439a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51803659785) | 1313.357 | 1410.61 | 365.29 | 0.2580 |
| [d17e9c54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804158121) | 1312.498 | 1410.21 | 369.05 | 0.2822 |
| [dc44ab6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804649917) | 1311.558 | 1412.64 | 365.83 | 0.2698 |
| [485acccc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51805167753) | 1313.513 | 1418.11 | 365.35 | 0.1622 |
| [8780179f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51805673601) | 1312.804 | 1410.41 | 365.71 | 0.2736 |
| [209961e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806168160) | 1311.109 | 1406.30 | 366.22 | 0.5802 |
| [7afad566](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806684299) | 1313.421 | 1414.86 | 365.11 | 0.2375 |
| [8bec21e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51807203282) | 1306.365 | 1415.88 | 366.97 | 0.4334 |
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [b1f4979c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868005095) | 1303.198 | 1402.50 | 367.43 | 0.5120 |
| [4e2c4e88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868763402) | 1313.452 | 1411.42 | 365.66 | 0.6152 |
| [1f1e6ae5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51871859339) | 1311.255 | 1413.24 | 365.77 | 0.4356 |
| [a506ae22](https://github.com/Layr-Labs/tpow.fast/actions/runs/51872283619) | 1306.349 | 1414.32 | 366.96 | 0.1538 |
| [ba223389](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874071291) | 1310.234 | 1415.88 | 366.18 | 0.3895 |
| [c5589305](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874484774) | 1294.501 | 1397.64 | 369.44 | 0.3381 |
| [c131afff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874949514) | 1311.015 | 1407.16 | 366.53 | 0.4034 |
| [05f49ecb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51875378801) | 1307.200 | 1424.19 | 366.67 | 0.0650 |
| [1811eb71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51875818623) | 1310.355 | 1414.86 | 365.85 | 0.2389 |
| [209f1d50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51876257305) | 1302.384 | 1399.66 | 367.60 | 0.2471 |
| [10aadca1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51876705008) | 1311.574 | 1408.56 | 366.52 | 0.4354 |
| [89cd0d24](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877136834) | 1310.540 | 1414.05 | 366.28 | 0.2834 |
| [f33dbbfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877992967) | 1313.052 | 1414.66 | 365.43 | 0.2326 |
| [16d5326b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877558686) | 1310.198 | 1409.39 | 366.42 | 0.5367 |
| [2677a112](https://github.com/Layr-Labs/tpow.fast/actions/runs/51878491103) | 1310.080 | 1407.57 | 366.68 | 0.6506 |
| [a729a50f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51878892275) | 1310.077 | 1410.81 | 366.62 | 0.2323 |
| [cfa97a94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51879310965) | 1309.264 | 1411.22 | 366.22 | 0.4134 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |

## Check the consumer and the preceding releases

I tested the move for the new
first half, for the second half,
and for both. I compared the
CUDA 13 preprocessed worker with
PR 2157 plus the stated
expressions. The test rejected
550 deletions and duplications.
Restoring a newline in the
extracted code resolved a
compiler warning in the replay.
I exercised every elected lane
with up to seven visits. Each
build checked 22020096 thread
visits, 352321536 steps, 917504
transfers and 114688 input
returns. One injected error
added three to the lookahead
bound, which was too small to
change the decision. I changed
the increment to eight.
Optimized and sanitizer tests
then detected 35 mutations in
this version and 34 in each
alternative.

I checked 41328 paired polls,
82656 words, 330624 issued steps
and 41328 released halves
including a run of 10296 visits.
I also replayed 6291456 input
vectors. I modeled a pair of
rows with 32 readers, two
embedding producers, all eight
local slots on each and the
following layer's row checks. I
fixed an initial link to visit
zero instead of the current
sweep and reversed an order that
was already implied by the
graph. The corrected model had
17025 events and 28435 edges at
sixteen visits. It satisfied
40435 required orderings and
detected 86 negative cases.
These tests do not establish
device progress.

I initially expected the same
static synchronization count. I
found one more TRYWAIT in the
CUDA 13 opening square. The
number of arrivals is unchanged.
I inspected the generated order.
The strong vector load and async
proxy fence now follow the
release at barrier six and the
wait at offset 0x38020. They
precede the reservation at
offset 0x38000. The square uses
167 registers instead of 166,
with 4288 instructions instead
of 4296. The 128 matrix
products, 54 tensor loads and
five global reductions are
unchanged. No spills appeared
and 68 other kernels matched.
Both host suites and all 68 CUDA
12 comparisons passed.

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
