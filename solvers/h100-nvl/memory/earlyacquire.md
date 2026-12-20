# Acquiring the next row during the current product, 2026-12-19 UTC

## Hypothesis before editing

The 700 W comparison showed a clock-dependent loss on both paired layers.
Even the faster cooperative projection groups use over 51,000 cycles
to do 49,152 cycles of tensor work per iteration. A polling load,
a proxy fence and a conditional branch early in the stage cost
roughly 200 to 500 cycles when the warp issuing the transfer has to
acquire first. The peer sends the credit from the previous product,
so try hiding a cold acquire under the current 3,072 cycles of
asynchronous work instead. Recovering 200 cycles over 248 iterations
at 1.6 GHz saves 31 microseconds per projected pair of 12,672 units.
The four independent blocks might limit the gain. Start with the
cooperative part of the projected pair, holding the order and data
transfers fixed. The previous issue timing trials used a different
middle pair and moved the transfer itself or waited immediately
before the following stage.

Keep the same elected lane. For H4 try the acquire after both
matrix commits at step 14, 13 or 12 instead of the start of step 15.
Only acquire for a next iteration in the ring. For H3 try the
return acquire after commits at 13, 12 or 14 instead of the start
of step 13. Keep all return signals at step 10 after waiting on
11 and all publications at step zero of the next row or at exit.
In H3 the acquired return must still precede the local arrival on
ready 15, observed by every writer before it writes the epilogue.
In H4 the elected thread must acquire before accessing the next
row. Check progress, compiler scheduling and exact output including
forced recovery before interpreting timings. Start from sc95a.

## Schedules and dependency checks

An entry is the step after whose second matrix commit the elected
thread acquires. Original indicates the wait just before requesting
stage zero for the next input or stage 14 for the return. H4 reads the
rolling rows. H3 writes them.

| Module | H4 input | H3 return |
|---|---:|---:|
| ac106a | 14 | original |
| ac106b | 13 | original |
| ac106c | 12 | original |
| ac106d | original | 13 |
| ac106e | original | 12 |
| ac106f | original | 14 |
| ac106g | 14 | 13 |
| ac106h | 14 | 14 |
| ac106i | 12 | 12 |

I topologically sorted a conservative stage model. Order all
issue, commit and end events in each group and couple the stages
at the publications and returns. Combine the rows within a
synchronized group. Each of the nine schedules sorted all 23,808 events
with 491 cross-group waits. The extra build ac106x forces a side miss for
block 13 at iteration two in ac106i.

CUDA 12.8.93 compiled the paired kernel with 157 or 159 registers per
thread. The compiler reported no WGMMA serialization and no spills. The
disassembly scan of all five kernels found no uniform registers live
across divergent polling paths and clobbered by a different path.

## Correction to the ordering proof

ac106f failed the complete output comparison on the first input in the
sanitizer run. There were 638,654 mismatches starting at group 7,823,360.
Neither ac106f nor ac106h can advance.

The model checks progress. It overlooked a visibility condition.
The request for stage 15 occurs at the **beginning** of 14,
so a check after the matrix commits at 14 is too late. In that case
other warpgroups can reach the stores without observing the return.
A wait after the commits at 13 still comes before the local ready
arrival for stage 15 and before that stage's ready wait by all
writers. The upper bound for a return acquire under matrix work
is 13. For the input the upper bound is 14 as its next request
occurs at the beginning of 15.

## Control and verification

NVIDIA H100 80GB HBM3 at the default 700 W, driver 595.112.07,
Intel Xeon Platinum 8480+, CUDA 12.8.93, CUTLASS v3.9.2.
Development runs only, no clock changes. The unmodified control
uses CUDA 13.4.92. Two complete runs at 4,194,304 units, with
host output included. Median 1,667.658 TOPS, 84.27% of nominal
peak, 0.121% spread, 1,642.5 MHz, 697.70 W, maximum 58 °C,
mask 0x4, maximum 1.7384 CPU cores. The assignment sweep chose
4012536 in all ten passes at setting 48.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 1067537 1 48
VERIFY=1 DIRECT=1 RAND=1063564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd95 1 1 1 prhead0_0124563_8_0 sc95a_0124563_8_0 ac106a_0124563_8_0 ac106b_0124563_8_0 ac106c_0124563_8_0 ac106d_0124563_8_0 ac106e_0124563_8_0 ac106f_0124563_8_0 ac106g_0124563_8_0 ac106h_0124563_8_0 ac106i_0124563_8_0 ac106x_0124563_8_0
VERIFY=1 DIRECT=1 RAND=1063564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd95 1 2 1 prhead0_4012536_8_0 sc95a_4012536_8_0 ac106a_4012536_8_0 ac106b_4012536_8_0 ac106c_4012536_8_0 ac106d_4012536_8_0 ac106e_4012536_8_0 ac106g_4012536_8_0 ac106i_4012536_8_0 ac106x_4012536_8_0
```

The second sanitizer run passed two measured repetitions with no
memory errors. For the full set of layouts I used
`VERIFY=1 RAND=1067392 timeout -k2 106 /workspace/scope/rd95 1 1 1 $cases`.
Start with prhead0 and sc95a in 4012536.
For each of the 35 choices of three reader positions in seven,
place readers 4, 5, 6 in order and fill the other positions with
0, 1, 2, 3. Include modules ac106a through e, g, i and x.
Append an underscore, the seven digits and `_8_0` to each name.
Both the warmup and the measured pass checked complete
25,952,256-byte outputs with 282 entries.
The comparison passed.

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1068321 timeout -k3 78 /workspace/scope/rd54 18 16 1 sc95a_4012536_8_0 prhead0_4012536_8_0 ac106a_4012536_8_0 ac106b_4012536_8_0 ac106c_4012536_8_0 ac106d_4012536_8_0 ac106e_4012536_8_0 ac106g_4012536_8_0 ac106i_4012536_8_0`

127 samples, 1635.0 MHz, 698.17 W, 64 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_4012536_8_0 | 1666.72 | 84.22 | 6.23 | +1.317 | 0.696 |
| ac106d_4012536_8_0 | 1641.66 | 82.95 | 2.59 | +0.128 | 0.349 |
| ac106g_4012536_8_0 | 1646.76 | 83.21 | 7.54 | +0.125 | 0.419 |
| sc95a_4012536_8_0 | 1647.94 | 83.27 | 6.16 | +0.000 | 0.000 |
| ac106a_4012536_8_0 | 1637.91 | 82.76 | 3.07 | -0.499 | 0.613 |
| ac106e_4012536_8_0 | 1624.40 | 82.08 | 8.70 | -1.536 | 0.625 |
| ac106b_4012536_8_0 | 1577.90 | 79.73 | 3.19 | -3.947 | 0.379 |
| ac106c_4012536_8_0 | 1519.39 | 76.78 | 7.28 | -7.583 | 0.135 |
| ac106i_4012536_8_0 | 1497.00 | 75.64 | 4.53 | -8.704 | 0.474 |

## Recovery counts and decision

For a separate count check I used the same binaries with sc95k in place of
ac106 so the diagnostic would print their counters. The grid comparisons
above check output even when counter printing is off.

```
VERIFY=1 RAND=1064142 timeout -k2 58 /workspace/scope/rd95 1 4 1 prhead0_4012536_8_0 sc95a_4012536_8_0 sc95ka_4012536_8_0 sc95kb_4012536_8_0 sc95kc_4012536_8_0 sc95kd_4012536_8_0 sc95ke_4012536_8_0 sc95kg_4012536_8_0 sc95ki_4012536_8_0 sc95kx_4012536_8_0
```

All ten workers matched at initialization and on four new inputs. Counters
showed zero retries throughout for ordinary builds and 246 on each
forced-miss run. Acquiring at 12 and 13 cost 7.583% and 3.947%. The
strongest of the valid changes, the return after both commits on 13,
gained 0.128% with SE 0.349. Independent products led at high clocks.
Revert all changes.
