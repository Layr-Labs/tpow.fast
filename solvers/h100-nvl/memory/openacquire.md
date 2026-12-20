# Acquiring the opening rows during matrix work, 2026-12-19 UTC

## Hypothesis before editing

The opening pair has a shorter lead between the two products
than the projection. It also has an extra acquire of the embedding
credit on every H1 row. At 1,600 MHz a 250-cycle acquire on the
critical path of each of the 256 steps can cost 40 microseconds
per 12,672 units. Try hiding the embedding acquire, the H2 acquire
or the H1 reuse check under the preceding matrix commits. Keep
the previous 384-thread publication barrier, rolling slots, first
row embedding acquire, independent launches and their recovery.
Use sc94i as the control.

The embedding signal for iteration i+1 needs the credit from
iteration i-1 and occurs before the input is reused. Keep issue 15
before the acquire on 14. For a fast row the return for H2 step i
occurs on 10 after waiting for 11, and is needed for writing H1
row i. The next H2 input requires H1 row i, signaled during step
zero of H1 iteration i+1. Therefore try H2 acquiring during 12
or 14. Keep the slow H2 acquire in place initially. For the slow
row the completion on 14 must come before a new acquire as the
last loads advance. Keep the ordering of all data transfers.
Test return acquires after the commits at 13 or 14 so they still
precede ready 15. Check for deadlock, register spills or forced
synchronization and compare complete outputs before timing.

## Schedules and dependency checks

An entry is the step after whose second matrix commit the elected
thread acquires. Original indicates the wait just before requesting
stage zero for the next input or stage 14 for the return. The fast H2
readers change their wait. The slow readers retain their original timing.

| Module | Embedding | Fast H2 input | H1 return |
|---|---:|---:|---:|
| ao107a | 14 | original | original |
| ao107b | 12 | original | original |
| ao107c | original | 14 | original |
| ao107d | original | 12 | original |
| ao107e | original | original | 13 |
| ao107f | original | original | 14 |
| ao107g | 14 | 14 | original |
| ao107h | 14 | 14 | 13 |
| ao107i | 12 | 12 | 14 |
| ao107j | original | 14 | 13 |

I topologically sorted a conservative stage model. Order all
issue, commit and end events in each group and couple the stages
at the publications and returns. Combine the rows within a
synchronized group. All ten schedules sorted all 37,120 events with 1,391
waits including embedding. The extra build ao107x forces a side miss for
block 19 at iteration four in ao107i.

CUDA 12.8.93 compiled the paired kernel with 162 to 168 registers per
thread. The compiler reported no WGMMA serialization and no spills. The
disassembly scan of all three kernels found no uniform registers live
across divergent polling paths and clobbered by a different path.

## Correction to the ordering proof

The initial sanitizer run passed, but ao107f, ao107i and ao107x all have
the unsafe ordering seen in the projected pair. I dropped them before the
grid and timing comparisons.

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
VERIFY=1 DIRECT=1 RAND=1073564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd94 1 1 0 fepr0_0124563_8_0 sc94i_0124563_8_0 ao107a_0124563_8_0 ao107b_0124563_8_0 ao107c_0124563_8_0 ao107d_0124563_8_0 ao107e_0124563_8_0 ao107f_0124563_8_0 ao107g_0124563_8_0 ao107h_0124563_8_0 ao107i_0124563_8_0 ao107j_0124563_8_0 ao107x_0124563_8_0
VERIFY=1 DIRECT=1 RAND=1073564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd94 1 2 0 fepr0_4012536_8_0 ao107a_4012536_8_0 ao107b_4012536_8_0 ao107c_4012536_8_0 ao107d_4012536_8_0 ao107e_4012536_8_0 ao107g_4012536_8_0 ao107h_4012536_8_0 ao107j_4012536_8_0
```

The second sanitizer run passed two measured repetitions with no
memory errors. For the full set of layouts I used
`VERIFY=1 RAND=1077392 timeout -k2 95 /workspace/scope/rd94 1 1 0 $cases`.
Start with fepr0 and sc94i in 4012536.
For each of the 35 choices of three reader positions in seven,
place readers 4, 5, 6 in order and fill the other positions with
0, 1, 2, 3. Include modules ao107a through e, g, h and j.
Append an underscore, the seven digits and `_8_0` to each name.
Both the warmup and the measured pass checked complete
830,472,192-byte outputs with 282 entries.
The comparison passed.

## Direct comparisons

Use the complete embedding and both early layers, excluding input
initialization, later layers and digest. Compare device event rates in
matched pairs with randomly permuted order followed by the reverse order.
Report the average percent change in the ratio of sums and its standard
error in percentage points. No CPU samples in these measurements. Peak is
the nominal 1979 TOPS.

`DIRECT=1 RAND=1078321 timeout -k3 85 /workspace/scope/rd55 18 16 0 sc94i_4012536_8_0 fepr0_4012536_8_0 ao107a_4012536_8_0 ao107b_4012536_8_0 ao107c_4012536_8_0 ao107d_4012536_8_0 ao107e_4012536_8_0 ao107g_4012536_8_0 ao107h_4012536_8_0 ao107j_4012536_8_0`

143 samples, 1605.0 MHz, 698.23 W, 65 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| fepr0_4012536_8_0 | 1620.81 | 81.90 | 3.03 | +1.026 | 0.372 |
| sc94i_4012536_8_0 | 1610.16 | 81.36 | 2.68 | +0.000 | 0.000 |
| ao107c_4012536_8_0 | 1606.76 | 81.19 | 5.05 | -0.265 | 0.179 |
| ao107g_4012536_8_0 | 1602.25 | 80.96 | 3.62 | -0.311 | 0.425 |
| ao107e_4012536_8_0 | 1601.43 | 80.92 | 3.84 | -0.384 | 0.349 |
| ao107h_4012536_8_0 | 1607.14 | 81.21 | 5.34 | -0.440 | 0.144 |
| ao107j_4012536_8_0 | 1599.59 | 80.83 | 5.37 | -0.887 | 0.361 |
| ao107a_4012536_8_0 | 1589.41 | 80.31 | 3.75 | -1.270 | 0.372 |
| ao107b_4012536_8_0 | 1584.10 | 80.05 | 4.44 | -1.544 | 0.359 |
| ao107d_4012536_8_0 | 1477.18 | 74.64 | 5.78 | -8.403 | 0.239 |

## Recovery counts and decision

For a separate count check I used the same binaries with sc94k in place of
ao107 so the diagnostic would print their counters. The grid comparisons
above check output even when counter printing is off.

```
VERIFY=1 DIRECT=1 RAND=1074142 timeout -k2 58 /workspace/scope/rd94 1 4 0 fepr0_4012536_8_0 sc94i_4012536_8_0 sc94ka_4012536_8_0 sc94kb_4012536_8_0 sc94kc_4012536_8_0 sc94kd_4012536_8_0 sc94ke_4012536_8_0 sc94kg_4012536_8_0 sc94kh_4012536_8_0 sc94kj_4012536_8_0
```

All ten workers matched at initialization and on four new inputs. All 45
observations had zero retries on both sets of readers. The most favorable
change lost 0.265% with SE 0.179. Moving the fast H2 acquire to 12 cost
8.403%. Independent products led at high clocks. Revert all changes.
