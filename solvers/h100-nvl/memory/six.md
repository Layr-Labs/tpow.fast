# Six input producers in a four-row kernel

## Plan before changes, 2026-12-18

In [frontier.md](frontier.md) the fs kernels spilled up to
60 bytes per thread with three kinds of reader. The fm
solution used five pairs and a variable activation multicast
to avoid a third kind. It trailed the two-row reference.
In [mixed.md](mixed.md) we were able to keep three kinds
of reader by unrolling twice instead of four times and
prefetching only two bias pairs. The new comparison adds
a fourth shape, with only two readers. In the first attempt
have these two readers share a weight panel instead of an
activation panel. Use a compile-time expression for the
band offset in each consumer shape to simplify addressing.
If that fits the registers, test the effect of working in
pairs and using more ring capacity.

Each iteration under the main four clusters covers four
tiles, under the following two clusters a further two.
The last cluster's first eight readers need four steps
per band and the following two need sixteen steps per
band. The last six CTAs now run as three producer pairs.
For example, 136 main iterations with 34 and six bands on
the smaller groups keep the unchanged 160-tile side path.
If two more bands fit on these groups the side path can
finish four tiles earlier. The target is to remove 2 of
138 main iterations. This is worth about 0.35% over
the four large products if the six producers keep up.
Check every output, multicast destination and slot reuse
on the host, including a directed graph check for circular
waits before any device run.

ua0 uses the mainline first product in the test wrapper.
ua1 through ua5 use six supplemental bands, 34 paired bands
and 408 regular bands. ua1 uses a 2 by 1 narrow pair and
ua2 uses 1 by 2, with a second set of releases at cluster
ranks 8 and 9. Repeat with no bias prefetch in ua3 and ua4.
Fix the K phases to 0 and 16 for the first two regular
groups in ua5. All six versions compiled to 166 registers
in feed_first and 158 in feed_side with zero spills and
no C751 diagnostics.

Now test how much work the two narrow readers can take
off the side launch. Use seven or eight bands on this
pair. Vary the number of main ring slots, placement of the
first supplementary band, and the supplemental stride.
Also compare 135 regular iterations and 33 groups of the
extra octet, giving 8 bands on the narrow pair and a side
launch of 164 tiles. In separate copies record the
iteration start time of each CTA using the global timer
and the SM cycle counter. For each producer also measure
the duration of arithmetic after the slot wait. Recheck
the checksum on these instrumented kernels. No timestamps
in any worker or rate comparison.

### Static checks

For each distinct mapping on this path the host coverage
check uses the actual C++ functions. It also checks the
reduced slot calculations against the generic slot helper
and checks ranks 8 and 9 explicitly. Behavioral duplicates
ua3 and ua4 have the same schedules as ua1 and ua2.

```sh
g++ -std=c++17 -DQUAD=1 -O3 -Wall -Wextra check17.cpp -o check17 && ./check17
g++ -std=c++17 -O3 -Wall -Wextra dag17.cpp -o dag17 && ./dag17
```

All 15 checks passed. Each coverage test included 840
assignments, 14,192,640 tiles and 227,082,240 stages.
The dependency test used the model in mixed.md, extended
to include a separate stream of eight to sixteen column
visits per row tile on the narrow pair. Each band had
32 reader completions and each schedule advanced through
all events in all 35 orders. With six regular slots the
longest path in the dependency graph of ua8 crossed 273
events. With nine slots in ua10 this fell to 156. The
event counts ignore individual event durations.

ua6 and ua7 use seven additional bands, ua8 and ua9
use eight. ua10 and ua11 use nine and twelve main slots
respectively. ua12 and ua14 change the time of the
extra bands. ua13 gives a third slot each to the two
smaller rings as well as nine main slots. ua15 uses
nine main slots and an activation-sharing pair, with
a shorter stride between narrow bands. ua16 and ua17
are the 135-step variants with 32 or 33 supplemental
tiles respectively in the side grid. None of those
comparisons incurred spills. The independent side
kernel used 159 registers in ua6 through ua17.

The build command for each primary measurement is
the shared object command from slices.md. The up
variants carry the suffix of the matching ua version.
For each step of the diagnostic, write the cycle and time
in the scratch region above the counters. The narrow
pair and the extra octet have separate IDs, as do
the main six clusters, the last six producer blocks
and the two side paths. For the control, use eight
producer blocks and omit the narrow pair. In the table
below, clocks are taken on each SM locally and elapsed
times are relative to the first start on the main grid.
Do not compare the absolute cycle counts of different
SMs.

### Hardware and fresh control

H100 NVL at the provider default of 310 W, Xeon Platinum
8452Y, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. These and the other tests in
projection.md and six.md ran on the same board. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. The AMX assist was enabled.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 74 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q16ctl | orig | 2 | 1005.864 | 60.21 | 0.34 | 982.5 | 308.53 | 48 | 0x4 | 1.7412 | +0.000 | 0.000 |

The 512-unit control passed. All timings below are isolated,
without CPU scoring. Use fresh random values, shuffle the
order and reverse it on the next pass. The measured rates
include the arithmetic of both the embedding and layer
one. Compare the complete 830,472,192 output bytes of the
candidate and control for the same input after changing
the prior buffer contents.

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=32378 timeout -k2 40 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 ua1_0124563_8_0 ua2_0124563_8_0 ua3_0124563_8_0 ua4_0124563_8_0 ua5_0124563_8_0 ua6_0124563_8_0 ua7_0124563_8_0 ua8_0124563_8_0 ua9_0124563_8_0 ua10_0124563_8_0 ua11_0124563_8_0 ua12_0124563_8_0 ua13_0124563_8_0 ua14_0124563_8_0 ua15_0124563_8_0 ua16_0124563_8_0 ua17_0124563_8_0
VERIFY=1 RAND=32378 timeout -k2 40 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 3 0 ua0_0124563_8_0 ua5_0124563_8_0
VERIFY=1 RAND=25488 timeout -k2 43 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 ua1_0124563_8_0 ua2_0124563_8_0 ua3_0124563_8_0 ua4_0124563_8_0 ua6_0124563_8_0 ua7_0124563_8_0 ua8_0124563_8_0 ua9_0124563_8_0 ua10_0124563_8_0 ua11_0124563_8_0 ua12_0124563_8_0 ua13_0124563_8_0 ua14_0124563_8_0 ua15_0124563_8_0 ua16_0124563_8_0 ua17_0124563_8_0
VERIFY=1 RAND=32378 timeout -k2 40 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 3 0 ua0_0124563_8_0 ua1_0124563_8_0 ua2_0124563_8_0
RAND=13411 timeout -k2 42 /workspace/scope/clk17 8 10 0 up0_0124563_8_0 up1_0124563_8_0 up2_0124563_8_0 up6_0124563_8_0 up8_0124563_8_0 up9_0124563_8_0 up10_0124563_8_0 up13_0124563_8_0 up14_0124563_8_0
```

The weight test selected 0124563, fastest in 9 of 10
rounds. The initial comparison stopped on ua5 with
an illegal memory access. Under memcheck the first
reported out-of-range shared or local address was on
the 4 by 4 activation multicast at ua5.cu line 1168,
instruction offset 0x16860, lane 0 of block 96.
Memcheck reported 65 errors. Reject ua5. With phase
selection by the layout parameter, all 16 other
candidates matched ua0 on 12 fresh inputs each.
Memcheck also passed on ua0, ua1 and ua2 with the
original seed and three fresh inputs. This test
does not identify the root cause of the ua5 failure.

All nine diagnostic kernels agreed on
`426f000d3c31c9c1`. The table gives median mean cycles
per iteration and last completion time in microseconds
for each row of groups. The producer columns give
active and waiting cycles per job and the completion
time. The 16-block part of the side grid is shown with
start and completion times.

| Probe | Main | Two rows | Octet | Narrow | Work / wait | Producer finish | Side start | Side finish | Other four |
|---|---|---|---|---|---|---:|---:|---:|---|
| up0_0124563_8_0 | 50806 / 7076.8 | 50961 / 7095.7 | 50888 / 6982.9 | — | 43392 / 19072 | 7037.3 | 340.8 | 6719.9 | 49682 / 6716.5 |
| up1_0124563_8_0 | 54363 / 7086.0 | 54450 / 7095.7 | 54089 / 7100.4 | 69394 / 6439.5 | 43606 / 5780 | 7041.0 | 327.4 | 6388.7 | 49687 / 6387.8 |
| up2_0124563_8_0 | 54354 / 7252.2 | 54432 / 7261.7 | 54087 / 7266.2 | 69383 / 6594.2 | 43595 / 5793 | 7205.6 | 335.0 | 6548.2 | 49685 / 6548.3 |
| up6_0124563_8_0 | 54278 / 7370.8 | 54539 / 7404.3 | 54215 / 7408.5 | 61068 / 6877.4 | 43568 / 5708 | 7347.2 | 337.2 | 6569.8 | 49755 / 6677.4 |
| up8_0124563_8_0 | 54211 / 7253.9 | 54458 / 7287.4 | 54092 / 7291.2 | 53652 / 6810.2 | 43582 / 5477 | 7230.1 | 331.2 | 6372.7 | 49761 / 6574.6 |
| up9_0124563_8_0 | 54216 / 7262.6 | 54481 / 7295.5 | 54105 / 7300.0 | 53628 / 6817.0 | 43580 / 5490 | 7239.2 | 333.7 | 6382.7 | 49765 / 6581.8 |
| up10_0124563_8_0 | 50256 / 7494.8 | 50316 / 7513.3 | 50072 / 7516.9 | 50051 / 7080.7 | 43510 / 1752 | 7406.2 | 370.9 | 7087.0 | 49758 / 7312.5 |
| up13_0124563_8_0 | 50229 / 7502.3 | 50309 / 7516.3 | 50176 / 7539.9 | 50267 / 7114.9 | 43502 / 1715 | 7414.1 | 370.4 | 7096.4 | 49760 / 7321.5 |
| up14_0124563_8_0 | 54015 / 7038.7 | 53999 / 7077.5 | 53987 / 7043.8 | 52644 / 6511.1 | 43578 / 5345 | 7021.7 | 325.9 | 6202.3 | 49774 / 6399.0 |

With six main slots, up8 spent 5,477 cycles per job
waiting for a slot. With nine, this fell to 1,752.
The active cost barely changed. On the first four
clusters up8 needed 54,211 cycles per output and
up10 needed 50,256.

`RAND=71125 timeout -k3 69 /workspace/scope/rd11 24 16 0 ua0_0124563_8_0 ua1_0124563_8_0 ua2_0124563_8_0 ua3_0124563_8_0 ua4_0124563_8_0 ua6_0124563_8_0 ua7_0124563_8_0 ua8_0124563_8_0 ua9_0124563_8_0 ua10_0124563_8_0 ua11_0124563_8_0 ua12_0124563_8_0 ua13_0124563_8_0 ua14_0124563_8_0 ua15_0124563_8_0 ua16_0124563_8_0 ua17_0124563_8_0`

269 sensor samples for the job, median 1080.0 MHz, median 308.35 W, maximum 58.0 °C, mask 0x5. Checksum `83c09d3b03c3a125`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_0124563_8_0 | 976.52 | 58.46 | 5.19 | +0.000 | 0.000 |
| 1 | ua1_0124563_8_0 | 954.99 | 57.17 | 3.88 | -2.027 | 0.453 |
| 1 | ua2_0124563_8_0 | 964.23 | 57.72 | 5.43 | -1.062 | 0.472 |
| 1 | ua3_0124563_8_0 | 952.93 | 57.04 | 4.54 | -1.913 | 0.583 |
| 1 | ua4_0124563_8_0 | 956.89 | 57.28 | 5.32 | -1.275 | 0.275 |
| 1 | ua6_0124563_8_0 | 956.62 | 57.27 | 3.63 | -1.734 | 0.499 |
| 1 | ua7_0124563_8_0 | 954.71 | 57.15 | 4.92 | -1.569 | 0.478 |
| 1 | ua8_0124563_8_0 | 959.23 | 57.42 | 3.96 | -1.530 | 0.472 |
| 1 | ua9_0124563_8_0 | 958.05 | 57.35 | 5.26 | -1.516 | 0.596 |
| 1 | ua10_0124563_8_0 | 947.23 | 56.70 | 3.44 | -2.617 | 0.450 |
| 1 | ua11_0124563_8_0 | 936.97 | 56.09 | 4.38 | -3.619 | 0.311 |
| 1 | ua12_0124563_8_0 | 959.56 | 57.44 | 5.36 | -1.407 | 0.502 |
| 1 | ua13_0124563_8_0 | 941.39 | 56.35 | 2.68 | -3.154 | 0.422 |
| 1 | ua14_0124563_8_0 | 955.57 | 57.20 | 4.02 | -1.661 | 0.387 |
| 1 | ua15_0124563_8_0 | 948.26 | 56.77 | 3.30 | -2.458 | 0.333 |
| 1 | ua16_0124563_8_0 | 964.59 | 57.74 | 4.61 | -1.309 | 0.351 |
| 1 | ua17_0124563_8_0 | 958.80 | 57.40 | 3.55 | -1.629 | 0.398 |


No timed six-producer option beat the eight-producer
control in the mirrored comparison. The best, ua2, was
1.062% behind with a standard error of 0.472 percentage
points. Revert all six-producer changes. The timing gap
between the latest of the original main groups and
the side path in up0 motivates the experiment in
[balance.md](balance.md).

### Additional control checks

```sh
VERIFY=1 RAND=32378 timeout -k2 26 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 5 0 ua0_0124563_8_0 ua0_0123456_8_0 ua0_4560123_8_0 ua0_4506123_8_0 ua0_4056123_8_0 ua0_0456123_8_0 ua0_4501623_8_0 ua0_4051623_8_0 ua0_0451623_8_0 ua0_4015623_8_0 ua0_0415623_8_0 ua0_0145623_8_0 ua0_4501263_8_0 ua0_4051263_8_0 ua0_0451263_8_0 ua0_4015263_8_0 ua0_0415263_8_0 ua0_0145263_8_0 ua0_4012563_8_0 ua0_0412563_8_0 ua0_0142563_8_0 ua0_0124563_8_0 ua0_4501236_8_0 ua0_4051236_8_0 ua0_0451236_8_0 ua0_4015236_8_0 ua0_0415236_8_0 ua0_0145236_8_0 ua0_4012536_8_0 ua0_0412536_8_0 ua0_0142536_8_0 ua0_0124536_8_0 ua0_4012356_8_0 ua0_0412356_8_0 ua0_0142356_8_0 ua0_0124356_8_0
```

The hashes of ua0 on all 35 layouts, including a
repeat at 0124563, were `b80ccac297398bdf`. The
26-second limit expired during the subsequent five
repeats under Compute Sanitizer. No final summary
was produced, so that longer test is inconclusive.

