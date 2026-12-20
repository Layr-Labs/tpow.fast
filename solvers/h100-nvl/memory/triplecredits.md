# Reducing the handoff time for three-row consumers

## Predictions before changes, 2026-12-19 UTC

The 192-row tiles in [triples.md](triples.md) took
about 1,000 cycles more for the cooperative part
than the corresponding independent control.
trio0 gained 0.358% on the pair, with a paired
standard error of 0.065%. The transfer schedule
and lower intermediate storage already look
useful. Recovering another 400 cycles is worth
roughly 0.6% over both products at the same clock.

In trio0, each worker requests its next input
before finishing the last 256 terms on the current
tile. A consumer returns its input after that
request. The disassembly shows a strong global
read, invalidation and yield in the loop, then
a global proxy fence, then TMA issue before
the return signal. The return incurs a global
release fence and a reduction. Try returning
the current input before the new request.
A different warpgroup already waiting at the
last step can perform the return instead.
Also test a second wait in a single lane after
submitting the previous four or eight matrix
operations. These moves follow the method used
for the embedding in [credits.md](credits.md).
The ready parity of the odd slot must be matched
after its preceding use, and before the last
read releases. No move changes shared slot reuse.

The producing blocks currently repopulate all
128 initial accumulator words before publishing
each output. Test publishing before the reset.
Also move the overwrite check to the last safe
opportunity, after the last stage or during
the matrix work preceding it. Compare each
with the same early and late consumer signals,
without changing arithmetic, ring depth or
first and last kernel schedules. Preserve the
global acquire, release and proxy fences.
Keep all cases in development modules until
a complete worker and independent trials pass.

tcred11, returning the slot between the two
K128 commits of step 14, had a C7519 compiler
report. The other fifteen compiled without
serialization or spills. In the tcred8 disassembly
the reduction for the return is after all eight
IGMMA instructions and before the drain. Pair
this with the step-14 writer wait and the two
forward signal positions. Also try sending from
the last group, which skips the drain on step 14.
These all retain the trio0 transfer layout.

Reuse the cycle instrument of trio0 to check
the cause of changes in the stage times. Expect
instrumentation to affect timing slightly on
all variants. Keep the uninstrumented comparison
as the performance test.

## H100 NVL development comparison

The 310 W RunPod H100 NVL used driver 595.112.13
and an AMD EPYC 9454 host. I built with CUDA
13.4.92, sm_90a and the [R46 flags](triples.md).
`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`
verified the untouched control KAT and measured
1,001.878 and 1,004.255 TOPS, spread 0.237%.
Median clock 1,005 MHz, power 308.22 W, maximum
52 °C and 0.0066 CPU cores, mask 0x4.
`/workspace/scope/weights8 10 6 475623 1 48`
chose placement 0124563 in ten of ten repeats.
All comparisons here are development scores.
Pair tests report median TOPS for two matrix
products and their fraction of 1,670.5 TOPS.
Changes are means of relative differences on
matched forward/reverse rounds, with a paired
standard error in percentage points. The clock
and power numbers cover each comparison, with
the maximum temperature and OR of the cap mask.

tcred0 publishes before reset. tcred1 waits to
overwrite on step 14, tcred2 combines both.
tcred3 publishes once per block before reset.
tcred4,5,6 return after waiting for step 15 from
threads 128,256,32. tcred7 adds a wait before the
next request. tcred8..10 return from 0,128,256
after the last step-14 commit using the extra
wait. tcred12,13 follow the last commit of
step 15 from threads 0 and 128. tcred14,15
wait to overwrite after the step-15 commits and
use a block or warpgroup barrier before storing.
tcred16..19 combine the step-14 extra consumer
wait with the step-14 writer wait, once each with
and without early publication and once each with
threads 0 and 256. tcred20..23 use the step-14
extra consumer wait with respectively step-15
writer wait, early publication, block publication
with step-14 writer wait and early publication
with thread 128 for the return and step-14 writer
wait. All 23 builds kept the tile, peer and
ownership checks from trio0. Earlier permissions
do not add dependencies. Later writer waits still
precede the first output store. No compiler spills
or C7519 in the tested builds.

```
VERIFY=1 RAND=478132 timeout -k2 41 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 trio0_0124563_8_0 tcred0_0124563_8_0 tcred1_0124563_8_0 tcred2_0124563_8_0 tcred3_0124563_8_0 tcred4_0124563_8_0 tcred5_0124563_8_0 tcred6_0124563_8_0 tcred7_0124563_8_0 tcred8_0124563_8_0 tcred9_0124563_8_0 tcred10_0124563_8_0 tcred12_0124563_8_0 tcred13_0124563_8_0 tcred14_0124563_8_0 tcred15_0124563_8_0 tcred16_0124563_8_0 tcred17_0124563_8_0 tcred18_0124563_8_0 tcred19_0124563_8_0 tcred20_0124563_8_0 tcred21_0124563_8_0 tcred22_0124563_8_0 tcred23_0124563_8_0
VERIFY=1 RAND=4774 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 trio0_0124563_8_0 tcred0_0124563_8_0 tcred1_0124563_8_0 tcred2_0124563_8_0 tcred3_0124563_8_0 tcred4_0124563_8_0 tcred5_0124563_8_0 tcred6_0124563_8_0 tcred7_0124563_8_0 tcred8_0124563_8_0 tcred9_0124563_8_0 tcred10_0124563_8_0 tcred12_0124563_8_0 tcred13_0124563_8_0 tcred14_0124563_8_0 tcred15_0124563_8_0 tcred16_0124563_8_0 tcred17_0124563_8_0 tcred18_0124563_8_0 tcred19_0124563_8_0 tcred20_0124563_8_0 tcred21_0124563_8_0 tcred22_0124563_8_0 tcred23_0124563_8_0
```

`RAND=471728 timeout -k3 119 /workspace/scope/rd46 16 10 0 pairfour_0124563_8_0 trio0_0124563_8_0 tcred0_0124563_8_0 tcred1_0124563_8_0 tcred2_0124563_8_0 tcred3_0124563_8_0 tcred4_0124563_8_0 tcred5_0124563_8_0 tcred6_0124563_8_0 tcred7_0124563_8_0 tcred8_0124563_8_0 tcred9_0124563_8_0 tcred10_0124563_8_0 tcred12_0124563_8_0 tcred13_0124563_8_0 tcred14_0124563_8_0 tcred15_0124563_8_0 tcred16_0124563_8_0 tcred17_0124563_8_0 tcred18_0124563_8_0 tcred19_0124563_8_0 tcred20_0124563_8_0 tcred21_0124563_8_0 tcred22_0124563_8_0 tcred23_0124563_8_0`

324 samples, 1050.0 MHz, 307.88 W, 66 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| tcred14_0124563_8_0 | 1031.09 | 61.72 | 2.72 | +0.711 | 0.337 |
| tcred4_0124563_8_0 | 1026.83 | 61.47 | 2.69 | +0.644 | 0.560 |
| tcred3_0124563_8_0 | 1026.13 | 61.43 | 3.64 | +0.620 | 0.596 |
| tcred18_0124563_8_0 | 1022.04 | 61.18 | 3.47 | +0.479 | 0.592 |
| tcred8_0124563_8_0 | 1025.88 | 61.41 | 3.87 | +0.412 | 0.275 |
| tcred7_0124563_8_0 | 1026.36 | 61.44 | 3.31 | +0.367 | 0.492 |
| tcred22_0124563_8_0 | 1026.38 | 61.44 | 3.54 | +0.286 | 0.527 |
| tcred10_0124563_8_0 | 1022.03 | 61.18 | 2.12 | +0.275 | 0.546 |
| tcred1_0124563_8_0 | 1019.81 | 61.05 | 3.60 | +0.241 | 0.643 |
| tcred15_0124563_8_0 | 1023.41 | 61.26 | 2.21 | +0.196 | 0.475 |
| tcred2_0124563_8_0 | 1020.97 | 61.12 | 3.19 | +0.164 | 0.647 |
| tcred12_0124563_8_0 | 1023.71 | 61.28 | 4.18 | +0.138 | 0.481 |
| tcred17_0124563_8_0 | 1022.65 | 61.22 | 2.44 | +0.137 | 0.236 |
| tcred13_0124563_8_0 | 1020.47 | 61.09 | 3.46 | +0.129 | 0.497 |
| tcred21_0124563_8_0 | 1023.29 | 61.26 | 6.33 | +0.117 | 0.779 |
| trio0_0124563_8_0 | 1021.53 | 61.15 | 3.53 | +0.086 | 0.371 |
| tcred6_0124563_8_0 | 1022.83 | 61.23 | 2.49 | +0.086 | 0.255 |
| tcred19_0124563_8_0 | 1022.35 | 61.20 | 2.59 | +0.005 | 0.418 |
| pairfour_0124563_8_0 | 1021.72 | 61.16 | 3.66 | +0.000 | 0.000 |
| tcred16_0124563_8_0 | 1021.47 | 61.15 | 4.41 | -0.017 | 0.247 |
| tcred23_0124563_8_0 | 1018.73 | 60.98 | 2.71 | -0.018 | 0.625 |
| tcred5_0124563_8_0 | 1018.54 | 60.97 | 2.04 | -0.060 | 0.550 |
| tcred20_0124563_8_0 | 1018.33 | 60.96 | 3.16 | -0.084 | 0.561 |
| tcred0_0124563_8_0 | 1019.08 | 61.00 | 2.42 | -0.164 | 0.387 |
| tcred9_0124563_8_0 | 1020.21 | 61.07 | 4.24 | -0.169 | 0.130 |

Every variant matched the independent pair
on the initial input and four additional inputs,
830,472,192 bytes each. A further input under
compute-sanitizer memcheck passed on all 25
kernels with zero errors. tcred14 and tcred4
led the first pass, with large uncertainty.
See [rollingcolumns.md](rollingcolumns.md)
for the longer comparison, measurements of
the instruction schedule, and assessment.
