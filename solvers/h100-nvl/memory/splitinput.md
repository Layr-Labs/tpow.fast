# Spreading extra input columns across several iterations

## Hypothesis before changes, 2026-12-18

In [six.md](six.md) each of three pairs generates
a full 384 by 4096 band, requiring 43,582 cycles
of work and 5,477 waiting in up8. A 136-step
schedule using 34 extra bands and 8 narrow bands
needs 150 jobs per pair. This puts the total work
alone at 6.54 million cycles. The 136 steps on the
other SMs take at least 6.68 million. An extra
job consumes most of an iteration at once and
the two-slot schedule leaves little leeway when
a producer falls behind.

Keep a pair on each of the three regular bands
and let the six blocks generate one additional band
together. Each pair takes 128 of the 384 rows.
For the octet's bands split the work of a producer
into four parts of two 256-wide panels per iteration,
spread across four ordinary iterations. For the last
pair of readers split into eight parts of one panel
per step on selected steps of each 16. In particular
one assignment has 136 regular iterations, 33 extra
bands, 7 narrow ones and an unchanged side launch.
Keep both supplementary inputs in distinct 8 KiB
regions of shared memory. Use the same weights and
biases for both ordinary and supplementary columns.
Issue one publication per producer on finishing the
eighth panel and wait for six on supplemental reads.
Verify that each of the 32 users of a previous
supplementary band has posted before any part of
the band can be overwritten. Test moving the next
input's initial generation under the current product
too. The target is to return to 50,000 cycles per
regular iteration, saving 1 to 2% of this product
over the eight-producer worker through the smaller
number of iterations and reduced waiting.

This tests a different cadence from the independent
precomputation in [prefill.md](prefill.md). Check
the actual generated layout and dependency graph first.
Use the work distribution and phase controls from
six.md, including the independent side path for the
last 20 blocks and its existing pair synchronization.

### Width of each embedding multiply

The first six CUDA 13.4.92 builds, vp0 through vp5,
with 256 output columns, used 168 registers and
spilled 16 to 32 bytes per thread. Skip these.
Also try 128 columns to leave more room for the
scheduler in registers. Two adjacent 128 by 64
blocks align at an 8 KiB offset in shared memory.
Each warp group converts exactly 64 outputs per
lane before moving to the other half. In the
two-block check in [study.md](study.md) the narrow
versions with two groups lost about 2% against
duplicating the generators. A 2% cost on 43,582
cycles still leaves the active work under the
budget on average. Check whether a caller with
fewer live loop variables can use 256 columns
without spills.

### Coverage and handoffs

The harness initially requested an invalid C++27
language flag. Use the corrected commands below
in each independent development directory.

```sh
g++ -std=c++17 -DQUAD=1 -O3 -Wall -Wextra check27.cpp -o check27
./check27
g++ -std=c++17 -O3 -Wall -Wextra dag27.cpp -o dag27
./dag27
python3 ../poll19.py vp{6..14}.sass vx{6,7,8,9,10,13}.sass
```

All nine vp6–14 builds had 162 registers for
feed_first, no spills, no C751 warnings and
no findings from the limited check in handoff.md.
The six separate diagnostic builds vx use the
same suffix and require 157 or 162 registers.
Use the isolated shared-library build of slices.md.

Each host test checked all 35 orders at 24
combinations of phase increments and offsets.
These included 14,192,640 tiles and 227,082,240
stages per version, as well as every publication,
128-row input, source and destination, the banks
in shared memory and the 32 returns before the
first write to a recycled band. All passed. Using
three producer nodes per iteration per block and
one reader node per group step, all nodes were
reachable in topological order. Across 35 orders
there were 122,780 nodes for vp6, vp7, vp9–11,
vp13 and vp14, 123,340 in vp8 and 122,920 in vp12.
The model waits for both the current and next
bands before crediting old reads, and performs
all producer waits before publishing even the
regular job.

vp6 has the stated 136/33/7 split and an
activation-sharing narrow pair. It generates
the next ordinary band's first inputs along
with any scheduled supplementary inputs during
the last ordinary step. The first generation of
the narrow band occurs on step one of 16, then
a single panel per producer is written on every
odd step. The input pair is unchanged until
all eight panels are complete. Variants follow.

| Module | Change |
|---|---|
| vp7 | Share weights on the narrow pair |
| vp8 | Eight narrow jobs, write on steps one through eight |
| vp9 | Read acknowledgment during step 14 |
| vp10 | Generate the first rows separately |
| vp11 | Wait for both free slots up front |
| vp12 | 34 octet jobs |
| vp13 | Seven regular slots |
| vp14 | Two panels per narrow visit on steps 1, 4, 7 and 10 |

### Separate control loop

Try a second way to make the wide conversion fit.
Split off the input warp group and let it publish
a command in a double buffer above the input
banks. Every block uses one named 384-thread
barrier per step and one to end the last step.
The two consumers now only need a command index
across the loop. The generator observes a barrier
after the last store before publishing each
completion. The consumers perform the asynchronous
proxy fence before that barrier. Try both widths
and compare time with the single-loop schedules.
This could restore the roughly 2% cost of the
narrow conversion. Retain the same reader code.

vp15 is the 256-column version. vp16 uses 128,
vp17 computes the parameters in both loops
independently, vp18 shares the weight on the
narrow pair, vp19 uses the extra narrow band of
vp8, vp20 uses the earlier credits of vp9. The
initial control loop generates the first 128-row
input before starting the first multiply. In
each iteration the two groups computing a panel
read a word identifying the current bank, rows
and columns. The third group prepares the next
word in the other slot and expands the input.
Each side visits 5 times 136 barriers and one
final barrier. The last lane-zero signal follows
this final rendezvous.

The same check27 and dag27 commands with separate
generator and consumer loops verified each of
vp15 through vp20. The graph now accounts for a
publication occurring one step after the last
piece of a band. At that barrier the generator
has already acquired the next write permission.
Check the rank of the signaling thread, phase
number on each command slot and interval of each
input. The graph again completed for all 35
orders, with 180,670 nodes in vp19 and 180,110
for each other configuration. Feed_first used
164 registers for 256 columns and 162 for 128,
all without spills, C751 warnings or findings
from the polling check.

The clock diagnostics vx15–20 also showed no spills,
C751 warnings or polling matches. No counter is used
for the separate rate tests.

### Hardware and fresh control

H100 NVL at the provider default of 310 W, Xeon Platinum
8452Y, driver 595.112.07, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. The tests in this note
and [frequency.md](frequency.md) used the same GPU. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. AMX was active on this CPU.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q27ctl | orig | 2 | 1026.618 | 61.46 | 0.22 | 1027.5 | 308.19 | 43 | 0x4 | 1.7401 | +0.000 | 0.000 |


The control passed 512 conformance digests. The order
scan chose 4012356 on all ten comparisons, at a
median of 109.5 microseconds, ahead of 0451623 by
13.86% in time relative to the selected order.
See [six.md](six.md) and [firstside.md](firstside.md)
for test and statistics conventions.

```sh
python3 ../poll19.py vp{15..20}.sass vx{15..20}.sass
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=8947 timeout -k2 36 /workspace/scope/rd11 1 10 0 ua0_4012356_8_0 ua2_4012356_8_0 ua8_4012356_8_0 vp6_4012356_8_0 vp7_4012356_8_0 vp8_4012356_8_0 vp9_4012356_8_0 vp10_4012356_8_0 vp11_4012356_8_0 vp12_4012356_8_0 vp13_4012356_8_0 vp14_4012356_8_0 vp15_4012356_8_0 vp16_4012356_8_0 vp17_4012356_8_0 vp18_4012356_8_0 vp19_4012356_8_0 vp20_4012356_8_0
VERIFY=1 RAND=7019 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 1 0 ua0_4012356_8_0 vp6_4012356_8_0 vp7_4012356_8_0 vp8_4012356_8_0 vp9_4012356_8_0 vp10_4012356_8_0 vp11_4012356_8_0 vp12_4012356_8_0 vp13_4012356_8_0 vp14_4012356_8_0 vp15_4012356_8_0 vp16_4012356_8_0 vp17_4012356_8_0 vp18_4012356_8_0 vp19_4012356_8_0 vp20_4012356_8_0
head=0
RAND=9656 timeout -k2 42 /workspace/scope/clk17 7 8 "$head" up0_4012356_8_0 up8_4012356_8_0 vx6_4012356_8_0 vx7_4012356_8_0 vx8_4012356_8_0 vx9_4012356_8_0 vx10_4012356_8_0 vx13_4012356_8_0 vx15_4012356_8_0 vx16_4012356_8_0 vx17_4012356_8_0 vx18_4012356_8_0 vx19_4012356_8_0 vx20_4012356_8_0 | awk -v head=$head '{print head,$0}' >> data
```

All 18 modules had checksum `17631d7ae3f7b130`.
Each matched the control on all 830,472,192 bytes
on each of ten fresh inputs. The separate memcheck
run with ua0 and the 15 new variants reported no
errors, checksum `b54b2316f54a16e4` and agreement
on the entire output. Clock diagnostic checksum
`a8cf5bd4ebf70856`.

Median cycles per group iteration and last completion
time in microseconds, as in six.md. For vx the producer
iteration includes both regular and supplemental work.
In vx15–20 the wait interval measures the time that
the first consumer warp spends at the first phase
barrier. It includes expansion if the input is still
being generated and excludes waits later in that
iteration. In vx6–13 the wait is at the regular
slot handoff. Compare the sum of work and wait per
iteration for these two codes. The side columns
give start and finish of the 16-block section,
then mean cycles and finish of the last four.

| Probe | Main | Two rows | Octet | Narrow | Work / wait | Producer finish | Side start / finish | Other four |
|---|---|---|---|---|---|---:|---|---|
| up0 | 50856 / 6883.0 | 50970 / 6893.7 | 50898 / 6781.9 | — | 43367 / 19151 | 6836.0 | 333.2 / 6525.7 | 49675 / 6523.1 |
| up8 | 54234 / 7205.3 | 54438 / 7236.9 | 54052 / 7241.4 | 53600 / 6768.4 | 43589 / 5445 | 7181.1 | 331.6 / 6336.1 | 49763 / 6533.0 |
| vx6 | 51112 / 6977.9 | 50924 / 6956.7 | 51139 / 6928.5 | 51036 / 6511.4 | 49904 / 1143 | 6919.7 | 338.7 / 6672.3 | 49671 / 6669.2 |
| vx7 | 51236 / 6845.8 | 50967 / 6804.9 | 51285 / 6796.8 | 51182 / 6386.7 | 49921 / 1254 | 6789.6 | 331.7 / 6524.8 | 49677 / 6521.8 |
| vx8 | 51307 / 6855.1 | 51145 / 6833.6 | 51332 / 6806.6 | 51221 / 6846.2 | 50073 / 1205 | 6798.9 | 333.6 / 6435.5 | 49768 / 6538.5 |
| vx9 | 50642 / 6767.1 | 50602 / 6761.2 | 50644 / 6717.4 | 50685 / 6328.9 | 49899 / 715 | 6709.0 | 331.4 / 6524.1 | 49679 / 6519.7 |
| vx10 | 53651 / 7160.1 | 53634 / 7156.6 | 53735 / 7110.1 | 53387 / 6661.9 | 52699 / 1002 | 7105.1 | 332.0 / 6520.3 | 49683 / 6516.8 |
| vx13 | 51199 / 6882.5 | 51134 / 6880.5 | 51181 / 6832.9 | 51052 / 6418.9 | 49984 / 1043 | 6825.4 | 335.1 / 6572.7 | 49683 / 6570.4 |
| vx15 | 50489 / 6804.5 | 50347 / 6787.7 | 50474 / 6749.2 | 50418 / 6344.7 | 43242 / 7110 | 6742.5 | 337.6 / 6590.9 | 49667 / 6590.3 |
| vx16 | 52333 / 6835.1 | 52227 / 6826.7 | 52328 / 6786.7 | 52162 / 6376.1 | 46794 / 5483 | 6779.1 | 326.9 / 6388.2 | 49677 / 6384.5 |
| vx17 | 50385 / 6724.1 | 50315 / 6715.2 | 50376 / 6671.1 | 50321 / 6278.0 | 50188 / 88 | 6664.4 | 335.4 / 6529.1 | 49674 / 6525.8 |
| vx18 | 50432 / 6975.8 | 50326 / 6948.9 | 50423 / 6920.9 | 50395 / 6515.3 | 43236 / 7067 | 6914.2 | 342.4 / 6768.6 | 49668 / 6765.7 |
| vx19 | 50515 / 6892.0 | 50243 / 6860.2 | 50492 / 6838.2 | 50453 / 6886.0 | 43365 / 6953 | 6831.1 | 340.7 / 6580.6 | 49763 / 6685.8 |
| vx20 | 50010 / 6874.1 | 49852 / 6852.2 | 49959 / 6816.9 | 49988 / 6417.5 | 43457 / 6390 | 6810.6 | 339.2 / 6726.0 | 49676 / 6726.4 |


The first four groups in up8 needed 54,234 cycles.
The new vx20 was closest to the target, at 50,010
cycles. The corresponding up0 measure was 50,856
with two more iterations in the grid. Check the
timings without instrumentation.

`RAND=24612 timeout -k3 104 /workspace/scope/rd11 28 22 0 ua0_4012356_8_0 ua2_4012356_8_0 ua8_4012356_8_0 vp6_4012356_8_0 vp7_4012356_8_0 vp8_4012356_8_0 vp9_4012356_8_0 vp10_4012356_8_0 vp11_4012356_8_0 vp12_4012356_8_0 vp13_4012356_8_0 vp14_4012356_8_0 vp15_4012356_8_0 vp16_4012356_8_0 vp17_4012356_8_0 vp18_4012356_8_0 vp19_4012356_8_0 vp20_4012356_8_0`

422 sensor samples for the job, median 1065.0 MHz, median 308.04 W, maximum 53.0 °C, mask 0x4. Checksum `a25a0a89722b6cae`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ua0_4012356_8_0 | 1006.31 | 60.24 | 2.98 | +0.000 | 0.000 |
| 1 | ua2_4012356_8_0 | 984.68 | 58.95 | 3.07 | -1.951 | 0.226 |
| 1 | ua8_4012356_8_0 | 990.94 | 59.32 | 2.82 | -1.747 | 0.263 |
| 1 | vp6_4012356_8_0 | 1001.37 | 59.94 | 2.63 | -0.558 | 0.204 |
| 1 | vp7_4012356_8_0 | 999.75 | 59.85 | 3.67 | -0.980 | 0.225 |
| 1 | vp8_4012356_8_0 | 1002.39 | 60.01 | 2.54 | -0.666 | 0.307 |
| 1 | vp9_4012356_8_0 | 1003.99 | 60.10 | 2.49 | -0.541 | 0.201 |
| 1 | vp10_4012356_8_0 | 989.16 | 59.21 | 3.13 | -1.720 | 0.194 |
| 1 | vp11_4012356_8_0 | 1006.60 | 60.26 | 2.66 | -0.239 | 0.256 |
| 1 | vp12_4012356_8_0 | 994.78 | 59.55 | 2.95 | -1.275 | 0.225 |
| 1 | vp13_4012356_8_0 | 998.96 | 59.80 | 3.03 | -1.000 | 0.204 |
| 1 | vp14_4012356_8_0 | 1003.45 | 60.07 | 2.18 | -0.593 | 0.217 |
| 1 | vp15_4012356_8_0 | 1003.28 | 60.06 | 2.65 | -0.340 | 0.203 |
| 1 | vp16_4012356_8_0 | 1001.68 | 59.96 | 2.78 | -0.776 | 0.279 |
| 1 | vp17_4012356_8_0 | 1005.09 | 60.17 | 2.54 | -0.180 | 0.207 |
| 1 | vp18_4012356_8_0 | 997.70 | 59.72 | 3.15 | -0.797 | 0.225 |
| 1 | vp19_4012356_8_0 | 1001.31 | 59.94 | 3.34 | -0.526 | 0.213 |
| 1 | vp20_4012356_8_0 | 1000.27 | 59.88 | 2.68 | -0.486 | 0.133 |

Revert all. Paired differences were negative in
all 15 cases. vp17 at -0.180%, SE 0.207, gave
the closest result. Fewer cycles on the critical
path did not suffice. The faster vx20 timing in
cycles coincided with a median effective clock
of 997.4 MHz on the four-row groups versus
1,027.8 for up0 in the diagnostic builds.
Clock rates vary during the test, so this
comparison does not isolate a cause.

