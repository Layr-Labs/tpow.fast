# H100 NVL sustained throughput experiments

## Starting point, 2026-12-18

The public record at the start is 1,269.331 TOPS from `7bc77a09`.
The last candidate, `313e3305`, reached 1,268.338 with all 7,182
audits passing. See [the first campaign](dec18.md) for reproduction,
telemetry, correctness and the short-input changes retained here.
A 1% promotion over the record requires at least 1,282.02431 TOPS.
The 175-second startup delay stays fixed for comparisons of ranked
binaries. No hardware power settings are changed.

The new objective is a gain during the four large integer products.
A 192 by 256 output tile needs 49,152 ideal SM cycles for K=4096
at 8,192 operations per SM cycle. First measure cycle counts and the
relative completion times of the three working groups, especially at
the last stage and at the start of the next row. Counter profiling
was unavailable in the prior allocation. Device clock measurements
are confined to development builds. Timing comparisons use matched
inputs and all returned bytes are checked. The comparison binaries
set the startup delay to zero in both the control and the candidates.

## First hypotheses

* A four-deep group queue in the third warpgroup keeps two K=256
  steps in flight on even steps only. Test a complementary queue in
  the second warpgroup, starting on odd steps, with the original
  stagger at step 15. If full drains are exposed even 40 cycles per
  step, avoiding them should clear the promotion gap. Prior attempts
  paired both groups on the same step or kept a single queue deep
  across several steps. Separate gates for slots 0 and 1 still take
  exactly one first-warp arrival per group per use.
* At the row boundary, determine whether moving the last release to
  the delayed group can expose more overlap with quantization. It can
  only help if a substantial part of group zero's wait for the other
  groups is on the critical path. Measure against unchanged control.
* Use a diagnostic with random shared operands to test whether a
  translated byte representation can improve power efficiency by at
  least 1% at similar matrix throughput. Keep integer dot products
  within signed 32-bit range. Any proposed representation change in
  the solver must include the exact bias correction.

## 310 W reference and cycle diagnostics

Device for this campaign is an H100 NVL, 95,830 MiB, driver
595.112.07, 310 W, Xeon Platinum 8452Y with AMX, CUDA 12.8.93,
CUTLASS 3.9.2. The untouched `fdb2f20` worker used
`nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr`
with the worker, solver and two pinned CUTLASS include directories
and the two cuBLAS libraries. Direct worker measurements after
the public 512 digest check used
`REPS=1 UNITS=4194304 WARM=0 python3 -u /workspace/mirror.py record`.
The external driver feeds the same PARAMS line as in dec18.md,
a 202,752-unit conditioning call per mirrored pair, then two new
random seed and index pairs via RUN. Time includes all output
bytes and excludes the initial wait. Peak is 1,670.5 TOPS.
Telemetry uses 200 ms nvidia-smi and worker user plus system ticks.
The two rates were 1,034.785 and 1,048.248 TOPS, median 1,041.516
(62.35%, spread 1.293%), 1,035 MHz, 308.39 W, 40 °C maximum,
mask 0x4, 1.7378 cores maximum. AMX was active on long calls.
The earlier official result used only 0.0112 cores.

For counters the command `ncu --kernel-name regex:hidden --launch-count 1 --clock-control none`
reported `ERR_NVGPUCTRPERM`. A trace with
`nsys profile -s none --cpuctxsw=none --trace=cuda --cuda-graph-trace=node -o ns1 /workspace/bin/stock`
used the seed `14372224d9abb40f1a634e0df3794d2ecdd2482c5bdaf44fe452ac8002fc3cf4`,
index 3791192388 and 50,688 units. The median of 27 ordinary main
kernels including initialization was 5.500 ms. The concurrent
middle and side kernels had medians 5.510 and 5.509 ms. The
projection main kernel took 6.004 ms, versus 0.338 ms for the embed.

A clock sample per tile from one lane of each group gave 49,750
ordinary and 50,883 projection cycles on average in the main
clusters. The slowest group averaged 49,866 and 50,918 across all
clusters. Adding markers around step 15 and the epilogue raised
the main means to 49,852 and 50,915. The producer usually finished
last. In a separate trace with three marks per step, the lead
groups spent about a thousand cycles waiting at many steps. The
tensor units still ran very close to their limit. All bytes from the
instrumented runs agreed with the control.

The complementary queue led to C7511 and C7518, with stack traffic
in six kernels, both in a direct version and with a shared parity
condition. Reject it. `turn` transfers publication of the final
ordinary slot to group 1. In a 10-run comparison it had essentially
the same mean as the preceding candidate. Leave it out.

The synthetic matrix loop used 132 blocks of 384 threads and
224 KiB of randomized shared memory. The command
`power 4608 24 0,1376256 0,0 0,4293591040 0,0x15555555 1,2752512 2,2752512 3,0 4,1376256`
ran 4,608 dots of length 4096 per output per launch, reversing a
randomized order between pairs of rounds. All cases took
49,152.2 cycles per tile. Against the 1,306.1 TOPS median signed
saturating control, the mean paired differences were −3.18% for
a zero initializer, −0.31% for a negative offset, −0.19% for the
alternating-bit pattern, −0.46% for unsigned X, −0.73% for unsigned
W, −0.60% for two unsigned operands and −0.45% without saturation.
Short 192-dot blocks were too brief to distinguish the offsets.
Diagnostic throughput excludes all transfers, quantization and
digest work. Retain the signed saturating offset.

## Two-layer cache experiment

The earlier single-row fusion paid for private weights. Instead, keep
the two-row multicast groups and make each cluster complete the
first two layers in four visits to each pair of 192-row tiles. Use
a small area shared across successive rows of the same cluster to
replace the full-grid intermediate, with split cluster barriers
protecting the two halves. At most 10.5 MiB of main intermediate
data and 32 MiB of weights are active. The aim is to save about
1.4 GB of HBM transfers per grid and lift sustained clocks by 1%.
The key risks are losing two retained weight panels at each row turn,
synchronizing more often, and making the separate side work slower.

### Cache fusion results

The first diagnostic failed during the warm-up because a packed
weight offset used the wrong number of K panels. Correcting it to
32 panels and accounting for the low 4096 columns already in the
column address fixed it. I enumerated all 917,504 main panel
indices and the 160 by 16 side tiles. The trace confirmed the new
kernel ran rather than falling back. On the fixed 50,688-unit input,
all output bytes matched the original. The paired kernel took a
mean 11.315 ms, versus 5.483 ms for each concurrent side pass.
Clock sampling showed 51,164 cycles per paired tile versus about
49,748 in the third ordinary layer. All full-worker comparisons
below matched the 512-unit test and agreed byte for byte with the
control on every fresh call.

Use `REPS=<pairs> UNITS=<n> WARM=1 python3 -u /workspace/mirror.py <names>`.
For each row group of the table, pass all names in that group to a
single command in the given order. The driver rotates the test order
and runs it backwards on the second seed in each pair. A comparison
uses identical seeds and first indices across variants, fresh for
each call. Each pass reads exactly 16 bytes per unit. `stock` is the
unchanged original kernel. `g2` is the short-input solver from the
previous campaign. All these builds disable the initial wait. The
reported rate is the median and spread is range divided by median.
The difference column compares arithmetic means to the local control
and SE is the standard error in percentage points over reversed pairs.
Mask 0x4 throughout.

| Pairs | Units | Worker | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Diff % | SE |
|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 6 | 190080 | stock | 1065.426 | 63.78 | 9.48 | 1061 | 306.79 | 43 | 0.052 | 0 | |
| | | g2 | 1066.605 | 63.85 | 7.91 | 1095 | 307.62 | 43 | 0.051 | +0.41 | 1.15 |
| | | turn | 1065.068 | 63.76 | 10.29 | 1076 | 306.35 | 43 | 0.027 | +0.58 | 1.30 |
| 5 | 1267200 | stock | 1038.527 | 62.17 | 1.42 | 1028 | 308.64 | 52 | 1.635 | 0 | |
| | | g2 | 1042.584 | 62.41 | 1.68 | 1028 | 308.53 | 52 | 1.674 | +0.33 | 0.28 |
| | | turn | 1043.077 | 62.44 | 2.20 | 1058 | 308.34 | 52 | 1.675 | +0.34 | 0.16 |
| 4 | 1267200 | stock | 1050.520 | 62.89 | 1.97 | 1035 | 308.62 | 48 | 1.638 | 0 | |
| | | pair1 | 1019.548 | 61.03 | 3.24 | 1035 | 308.42 | 49 | 1.655 | −3.49 | 0.29 |
| | | pair2 | 1011.284 | 60.54 | 2.20 | 1020 | 308.47 | 48 | 1.661 | −3.81 | 0.15 |
| 2 | 811008 | stock | 1050.570 | 62.89 | 1.51 | 1031 | 308.22 | 49 | 1.556 | 0 | |
| | | pair3 | 1001.793 | 59.97 | 1.89 | 998 | 308.80 | 49 | 1.573 | −4.77 | 0.24 |
| | | pair4 | 1004.503 | 60.13 | 0.84 | 990 | 307.87 | 49 | 1.557 | −4.31 | 0.40 |

`pair1` uses write-back stores and waits for the preceding cluster
arrival before step 4. `pair2` uses streaming stores. `pair3` waits
before step 7 and uses normal L2 priority for X. `pair4` waits at
step 0. Revert all four.

## Isolating activation traffic and tile shape

An external kernel driver uses a random X and W, runs a graph of
three concurrent grids and times batches of graph launches with
CUDA events. The isolated kernels have no worker, host suffix or
startup wait. Results are kernel-only INT8 TOPS, with no total CPU
or harness telemetry. Speed differences use paired, reversed runs.
A device reduction hashes all output words as an experimental check.
All diagnostic substitutions stay outside the solver.

In `run 144 10 0 base hotx hotxhoty stickw stickx stickwstickx`,
restricting the input address range to two 192-row tiles gave
+5.73% and restricting the output as well gave +9.77%. Keeping
a repeated weight or input slab in shared memory also increased
the diagnostic rate. Those substitutions change the computation.
The experiment estimates the cost of data movement only. The first
short test also tried deleting stores, which let the compiler
eliminate matrix instructions. Discard those timings.

For the next layout test, use 256 rows by 192 columns on 96 blocks
of the main grid. One more working group shares each weight, with
25% fewer distinct weights per tile at the same accumulator count.
Compare different block counts in the other two grids and verify
the final checksum against a 192 by 256 control with the same
activation and weight storage. Also test 192-row to full-grid
activation strides, targeting 1% in the input and write paths.

## Output and startup experiments

The small activation working set tests suggest a possible saving
in output traffic. Try using the retired input area for two 8 KiB
bulk stores per group, per-warp 1 KiB stores or early copies of
complete planes. The target is 0.5% if the lower memory traffic
and fewer global stores recover the cost of the new barriers.
Also measure the embedding layer separately. At 338 microseconds
per grid a 15% reduction would save about 0.2% on a full call.

### Cooperative pair pipeline

A previous fusion switched layers in every cluster. Try assigning
32 blocks to each of two successive layers and running the remaining
68 normally on disjoint rows. Use a short ring buffer for intermediate
data and explicit acquire and release handoffs in a cooperative launch.
The goal is to preserve weight reuse while avoiding half the global
intermediate traffic of a pair, targeting 1% in full-worker throughput.
On this card the occupancy API reports 7 active 16-block clusters, 15
eight-block clusters and 66 two-block clusters, with or without the
cooperative launch attribute. A single 128-block cooperative launch
of eight 16-block clusters is unavailable.

## Which bits account for switching?

Test synthetic correlations on one bit at a time in each byte of a
weight. Use groups of eight rows and both repeated and alternating
values, measuring the same full matrix operations as the random
control. An unusually expensive bit could motivate a different
nearest-neighbor score. A change larger than 0.1% would be useful
in a combination. These synthetic values never enter a worker.

### Alternate tensor instruction

Compare dense INT8 with a mathematically dense representation in the
structured sparse instruction. Each physical K=64 instruction would
use exactly 32 independent terms. The metadata selects two entries
in each group of four and the unused weight entries can be zero or
repeats. This doubles the width of the B operand without reducing
the multiply count. To be useful the instruction would need a gain
well above 1% in isolation to cover the extra transfer traffic.
Check that cost first using random shared operands.

## Longer grids and the next input

Try grids of 128, 256, 384, 512 steps, reducing the number of grids
per host bundle so each invocation still emits roughly 50,688 units.
This amortizes the first and last stage and reduces graph launch
count, targeting 0.1–0.3%. Use 32-bit unsigned activation offsets and
check storage over the entire allocation. Also test requesting the
second retained activation before conversion starts, as described in
the public note for Yukon d766c60e. This might hide another 50 cycles
per tile if group zero is late at the next row.

## Isolated kernel results

The following groups use the same 310 W NVL and CUDA 12.8.93 as
the worker comparisons. Each command is from a temporary profiling
directory. The four fields before the build names are the driver,
launches per sample, measured rounds and projection flag. Compile
the kernels with the worker's device flags plus `--cudart shared
--shared -Xcompiler -fPIC`. Capture each variant in a graph before
timing, warm twice, shuffle with MT19937 seeded by 31, then reverse
each order. The drivers use random input matrices, a fixed seed
for the embedding generator, CUDA event durations and a hash of
every output word. The two-layer and four-layer drivers chain
independent weights. These are isolated rates, excluding end-to-end
preparation, digest, I/O and worker costs. There are no matching
CPU, power or temperature samples for this table.

* Groups 1–3 estimate the value of avoiding memory traffic. In
  group 2 the `x` suffix caps the number of different 192-row
  inputs. The `k` prefix changes their cache priority to normal.
  At 32 input tiles or more the advantage fell below 0.5%. The
  `y` cases try evict-first, evict-last, write-back, write-through,
  global-only and no-allocation output stores. The `w` cases change
  weight eviction to normal or first. Neither changing those hints
  nor mixing input priorities gave a repeatable advantage.
* Groups 4–5 test the 256 by 192 tile with two- and four-step
  unrolling, optional bias preload and either the third, fourth
  or both final consumer groups leading. The 96 + 32 + 4 split
  could not keep the grids running together on this allocation.
  The 96 + 24 + 12 split recovered most of the loss but still
  trailed the 192 by 256 control. The layout control is `tctl`.
* Groups 6–8 vary the activation stride in units of 192 rows,
  reorder the main cluster as 4 by 4, 8 by 2 or 1 by 16, and
  group adjacent panels of W or X. Tests with changed byte order
  use a control in the same layout or are layout timing only.
  No reliable improvement over the 2 by 8 topology.
* Groups 9–10 cover the same matrix chain with progressively
  shorter grids, changing cache policy for the four-step case.
  Shorter lifetimes cost throughput. Group 14 sends data directly
  to peer shared memory with two or three K128 stages. All output
  hashes match, but the communication overhead is substantial.
* Group 11 compares direct atomic projection, bulk W5 loads, early
  bias reads, and rescheduling some or all of the accumulator
  resets into the projection. No clear win. Group 12 splits the
  K256 loop into two to four K128 stages, varying unroll, release
  and how many groups run ahead. It lost at least 1.1%. Group 13
  rotates or reorders the 16 stages. Leave the XOR traversal intact.
* Groups 15–16 test interleaving A without a shared swizzle.
  Omit `a4` because its addresses overlap. Its correction `afour`
  is neutral. The corresponding W experiment failed at launch.
  Group 17 transfers issue duty to a different warpgroup at
  selected steps, in alternation or across the whole loop.
  Groups 18 and 20 reduce the number of senders and releases.
  The two digits give activation and weight senders, respectively.
  The 8 and 1 configuration is worth a full-worker comparison.
  Omit the group 20 preload sample that overlapped the profiling
  driver. It does not enter the control pair.
* Group 19 stages outputs through the two retired shared input
  panels. Try complete panels, earlier halves and per-warp writes,
  with and without evict-first. The first test incorrectly retained
  X at the last four-block turn. It failed the output check. Reload
  the overwritten slot at that turn to fix it. Every corrected
  test matched and was slower than direct stores.
* Group 21 uses the cooperative pipeline, with 3, 4, 5 or 8
  384-row slots, per-cluster signaling (`c`), or write-back and
  normal intermediate priority (`b`). Nsight Systems showed
  false serialization when capturing two pairs in one graph.
  Measure a single pair. Even the best result loses 2.8%.
* Groups 22–23 vary the embedding kernel. Try unsigned offsets,
  preloading biases, unrolling, global-only stores, changing the
  order of W0 slices, generating the inputs separately (`l`),
  using 64 rows or 128 columns (`n`), and splitting output over
  four or eight blocks, including duplicated pairs (`d`).
  The large unroll factors and four-consumer cases spill. The
  original 128 by 256 two-block kernel remains fastest.

The table reports median kernel TOPS, percent of 1,670.5,
range divided by median, relative paired mean change and
standard error in percentage points. All variants here are
diagnostics, reverted or awaiting worker measurements.

```text
 1  run 144 10 0 base hotx hotxhoty stickw stickx stickwstickx
 2  run 88 8 0 base hotx x8 x16 x32 x64 x128 x512 k16 k32 k2048
 3  run 96 8 0 base yef yel ywb ywt ycg yno wn wf xmix xs
 4  run 80 8 0 base tctl tall tallnp tall2 tall2np tall3 tallboth
 5  run 80 8 0 base tctl btall btall2 btall2np btallboth btall3
 6  run 96 10 0 base str1 str3 str4 str8 str16 str32 str96 str1056
 7  run 104 8 0 base str4 quad2 quad4 oct2 oct4 single2 single4
 8  run 96 10 0 base kw2 kw4 kw8 kw16 kw32 kx2 kx4 kx8 kx16 kx32
 9  runfour 20 8 0 four128 four64 four32 four16 four8 four4
10  runfour 16 8 0 four128 four4 f4ywb f4wn f4ywbwn f4ywbwf f4yel f4yelwn f4yelwf f4yefwn f4yno
11  run 90 8 1 base direct bul pre bpre bulpre mov mov32 mov64 part partpre
12  run 112 10 0 base u2 u32 u4 u4f u4d u4b
13  run 96 8 0 base p0 p2 p4 p12 p16 packed xor gray cycle late split col
14  runfour 16 6 0 four128 ds2 ds3 ds31
15  run 110 10 0 base a1 a2 a3 a4
16  run 96 10 0 base afour
17  run 97 8 0 base fast mid start both even odd alt rot last half first3 two
18  run 100 10 0 base fan21 fan22 fan41 fan42 fan81
19  run 96 8 0 base fbulk fbulkef fbulkwarp fbulkearly fbulkearlywarp fbulkearlyef
20  run 138 16 1 base fan21 fan81 pre partpre
21  runtwo 38 8 0 two128 zflow3 zflow4 zflow5 zflow8 zflowc zflowb zflowbc
22  runembed 1100 8 0 emb euns epre eun2 eun4 euat esport eshift ex1
23  runembed 940 10 0 emb elocal el64 ed64 el32 ep4 ep4d ep8d el4 en128 en128l en64 en64l
```

| Group | Build | TOPS | Peak % | Spread % | Change % | SE |
|---:|---|---:|---:|---:|---:|---:|
| 1 | base | 1039.20 | 62.21 | 1.22 | +0.000 | 0.000 |
| 1 | hotx | 1099.35 | 65.81 | 1.09 | +5.726 | 0.064 |
| 1 | hotxhoty | 1139.03 | 68.18 | 1.02 | +9.769 | 0.047 |
| 1 | stickw | 1157.53 | 69.29 | 1.24 | +11.299 | 0.075 |
| 1 | stickx | 1155.38 | 69.16 | 1.07 | +11.181 | 0.068 |
| 1 | stickwstickx | 1130.56 | 67.68 | 0.58 | +8.734 | 0.173 |
| 2 | base | 1032.98 | 61.84 | 0.99 | +0.000 | 0.000 |
| 2 | hotx | 1092.10 | 65.38 | 0.31 | +5.795 | 0.109 |
| 2 | x8 | 1077.67 | 64.51 | 0.35 | +4.441 | 0.176 |
| 2 | x16 | 1044.18 | 62.51 | 1.02 | +1.113 | 0.160 |
| 2 | x32 | 1037.87 | 62.13 | 0.70 | +0.493 | 0.086 |
| 2 | x64 | 1033.87 | 61.89 | 0.69 | +0.180 | 0.170 |
| 2 | x128 | 1032.21 | 61.79 | 0.61 | +0.086 | 0.110 |
| 2 | x512 | 1032.71 | 61.82 | 1.24 | -0.029 | 0.200 |
| 2 | k16 | 1038.72 | 62.18 | 0.65 | +0.598 | 0.179 |
| 2 | k32 | 1021.48 | 61.15 | 1.50 | -1.118 | 0.244 |
| 2 | k2048 | 1015.84 | 60.81 | 1.03 | -1.644 | 0.122 |
| 3 | base | 1044.82 | 62.55 | 1.12 | +0.000 | 0.000 |
| 3 | yef | 1043.81 | 62.48 | 1.59 | -0.017 | 0.115 |
| 3 | yel | 1026.34 | 61.44 | 2.19 | -1.702 | 0.068 |
| 3 | ywb | 1029.88 | 61.65 | 2.74 | -1.399 | 0.261 |
| 3 | ywt | 1029.61 | 61.63 | 2.05 | -1.456 | 0.085 |
| 3 | ycg | 1028.44 | 61.56 | 2.64 | -1.693 | 0.208 |
| 3 | yno | 1043.36 | 62.46 | 1.32 | -0.065 | 0.069 |
| 3 | wn | 1035.52 | 61.99 | 2.02 | -0.732 | 0.167 |
| 3 | wf | 1024.24 | 61.31 | 2.14 | -1.843 | 0.204 |
| 3 | xmix | 1037.79 | 62.12 | 1.19 | -0.718 | 0.032 |
| 3 | xs | 1036.26 | 62.03 | 1.44 | -0.796 | 0.070 |
| 4 | base | 1035.45 | 61.98 | 5.49 | +0.000 | 0.000 |
| 4 | tctl | 1031.16 | 61.73 | 5.04 | -0.651 | 0.636 |
| 4 | tall | 741.67 | 44.40 | 2.23 | -28.665 | 0.288 |
| 4 | tallnp | 744.55 | 44.57 | 1.94 | -28.478 | 0.304 |
| 4 | tall2 | 748.02 | 44.78 | 3.25 | -28.359 | 0.081 |
| 4 | tall2np | 740.04 | 44.30 | 2.78 | -28.674 | 0.386 |
| 4 | tall3 | 745.07 | 44.60 | 2.48 | -28.314 | 0.314 |
| 4 | tallboth | 744.31 | 44.56 | 3.34 | -28.487 | 0.324 |
| 5 | base | 1038.03 | 62.14 | 0.73 | +0.000 | 0.000 |
| 5 | tctl | 1033.66 | 61.88 | 1.06 | -0.241 | 0.147 |
| 5 | btall | 999.75 | 59.85 | 1.10 | -3.564 | 0.096 |
| 5 | btall2 | 997.55 | 59.72 | 1.05 | -3.868 | 0.070 |
| 5 | btall2np | 995.17 | 59.57 | 0.88 | -4.005 | 0.104 |
| 5 | btallboth | 995.51 | 59.59 | 0.74 | -4.041 | 0.055 |
| 5 | btall3 | 1011.89 | 60.57 | 1.21 | -2.341 | 0.168 |
| 6 | base | 1033.63 | 61.88 | 0.61 | +0.000 | 0.000 |
| 6 | str1 | 1032.75 | 61.82 | 0.78 | -0.117 | 0.050 |
| 6 | str3 | 1032.27 | 61.79 | 0.70 | -0.158 | 0.125 |
| 6 | str4 | 1032.29 | 61.80 | 0.81 | -0.194 | 0.106 |
| 6 | str8 | 1031.92 | 61.77 | 0.80 | -0.222 | 0.062 |
| 6 | str16 | 1033.90 | 61.89 | 0.86 | -0.081 | 0.021 |
| 6 | str32 | 1029.65 | 61.64 | 1.10 | -0.280 | 0.092 |
| 6 | str96 | 1031.04 | 61.72 | 0.40 | -0.293 | 0.091 |
| 6 | str1056 | 1032.49 | 61.81 | 0.85 | -0.205 | 0.097 |
| 7 | base | 1031.63 | 61.76 | 0.54 | +0.000 | 0.000 |
| 7 | str4 | 1031.67 | 61.76 | 0.45 | -0.003 | 0.065 |
| 7 | quad2 | 1031.76 | 61.76 | 0.79 | +0.079 | 0.064 |
| 7 | quad4 | 1030.76 | 61.70 | 0.83 | +0.011 | 0.058 |
| 7 | oct2 | 1000.99 | 59.92 | 2.89 | -3.058 | 0.316 |
| 7 | oct4 | 999.82 | 59.85 | 3.41 | -3.006 | 0.372 |
| 7 | single2 | 978.06 | 58.55 | 0.92 | -5.119 | 0.111 |
| 7 | single4 | 977.32 | 58.50 | 0.63 | -5.215 | 0.063 |
| 8 | base | 1044.50 | 62.53 | 1.11 | +0.000 | 0.000 |
| 8 | kw2 | 1044.13 | 62.50 | 1.12 | +0.003 | 0.067 |
| 8 | kw4 | 1042.21 | 62.39 | 1.08 | -0.120 | 0.082 |
| 8 | kw8 | 1045.11 | 62.56 | 1.13 | -0.047 | 0.074 |
| 8 | kw16 | 1045.17 | 62.57 | 1.64 | +0.110 | 0.091 |
| 8 | kw32 | 1044.01 | 62.50 | 1.69 | -0.013 | 0.116 |
| 8 | kx2 | 1043.57 | 62.47 | 1.39 | -0.086 | 0.088 |
| 8 | kx4 | 1042.03 | 62.38 | 1.46 | -0.308 | 0.083 |
| 8 | kx8 | 1044.37 | 62.52 | 1.75 | -0.018 | 0.135 |
| 8 | kx16 | 1045.37 | 62.58 | 1.34 | +0.115 | 0.080 |
| 8 | kx32 | 1044.38 | 62.52 | 1.55 | -0.060 | 0.092 |
| 9 | four128 | 1042.71 | 62.42 | 1.46 | +0.000 | 0.000 |
| 9 | four64 | 1040.55 | 62.29 | 1.69 | -0.067 | 0.030 |
| 9 | four32 | 1038.35 | 62.16 | 1.19 | -0.482 | 0.111 |
| 9 | four16 | 1034.01 | 61.90 | 2.19 | -0.711 | 0.106 |
| 9 | four8 | 1025.58 | 61.39 | 0.65 | -1.689 | 0.096 |
| 9 | four4 | 1010.73 | 60.50 | 1.25 | -3.137 | 0.079 |
| 10 | four128 | 1046.28 | 62.63 | 2.58 | +0.000 | 0.000 |
| 10 | four4 | 1015.81 | 60.81 | 2.26 | -2.774 | 0.202 |
| 10 | f4ywb | 1010.38 | 60.48 | 3.75 | -3.429 | 0.338 |
| 10 | f4wn | 1010.21 | 60.47 | 2.53 | -3.600 | 0.260 |
| 10 | f4ywbwn | 1001.03 | 59.92 | 2.57 | -4.085 | 0.102 |
| 10 | f4ywbwf | 828.43 | 49.59 | 2.64 | -20.792 | 0.180 |
| 10 | f4yel | 1009.94 | 60.46 | 1.75 | -3.415 | 0.313 |
| 10 | f4yelwn | 998.39 | 59.77 | 3.24 | -4.166 | 0.220 |
| 10 | f4yelwf | 802.41 | 48.03 | 3.04 | -23.176 | 0.154 |
| 10 | f4yefwn | 1010.96 | 60.52 | 3.36 | -3.349 | 0.227 |
| 10 | f4yno | 1013.74 | 60.68 | 2.51 | -3.103 | 0.192 |
| 11 | base | 1092.89 | 65.42 | 0.97 | +0.000 | 0.000 |
| 11 | direct | 1043.03 | 62.44 | 0.96 | -4.462 | 0.125 |
| 11 | bul | 1090.10 | 65.26 | 3.28 | -0.434 | 0.435 |
| 11 | pre | 1094.72 | 65.53 | 0.64 | +0.085 | 0.066 |
| 11 | bpre | 1090.79 | 65.30 | 2.41 | -0.204 | 0.241 |
| 11 | bulpre | 1088.97 | 65.19 | 2.47 | -0.411 | 0.238 |
| 11 | mov | 1090.58 | 65.28 | 1.11 | -0.159 | 0.051 |
| 11 | mov32 | 1094.60 | 65.53 | 1.03 | +0.066 | 0.066 |
| 11 | mov64 | 1091.77 | 65.36 | 1.54 | -0.055 | 0.050 |
| 11 | part | 1089.97 | 65.25 | 2.23 | -0.429 | 0.234 |
| 11 | partpre | 1090.38 | 65.27 | 2.27 | -0.430 | 0.287 |
| 12 | base | 1049.87 | 62.85 | 2.33 | +0.000 | 0.000 |
| 12 | u2 | 1036.03 | 62.02 | 1.83 | -1.294 | 0.052 |
| 12 | u32 | 1004.08 | 60.11 | 1.78 | -4.260 | 0.099 |
| 12 | u4 | 1034.63 | 61.94 | 1.89 | -1.159 | 0.098 |
| 12 | u4f | 1034.05 | 61.90 | 2.06 | -1.421 | 0.041 |
| 12 | u4d | 1035.59 | 61.99 | 1.84 | -1.242 | 0.096 |
| 12 | u4b | 1038.16 | 62.15 | 1.84 | -1.136 | 0.085 |
| 13 | base | 1035.35 | 61.98 | 0.98 | +0.000 | 0.000 |
| 13 | p0 | 1036.79 | 62.06 | 0.95 | -0.014 | 0.076 |
| 13 | p2 | 1036.96 | 62.07 | 0.62 | +0.062 | 0.095 |
| 13 | p4 | 1035.55 | 61.99 | 1.05 | -0.081 | 0.042 |
| 13 | p12 | 1036.69 | 62.06 | 0.90 | -0.021 | 0.044 |
| 13 | p16 | 1035.09 | 61.96 | 0.87 | -0.067 | 0.086 |
| 13 | packed | 1035.37 | 61.98 | 1.23 | -0.142 | 0.059 |
| 13 | xor | 1037.66 | 62.12 | 0.70 | +0.033 | 0.087 |
| 13 | gray | 1036.25 | 62.03 | 0.96 | -0.018 | 0.035 |
| 13 | cycle | 1035.76 | 62.00 | 0.72 | -0.096 | 0.097 |
| 13 | late | 1036.12 | 62.02 | 0.82 | -0.112 | 0.038 |
| 13 | split | 1034.26 | 61.91 | 1.03 | -0.337 | 0.085 |
| 13 | col | 1031.38 | 61.74 | 1.13 | -0.452 | 0.050 |
| 14 | four128 | 1054.87 | 63.15 | 1.80 | +0.000 | 0.000 |
| 14 | ds2 | 872.90 | 52.25 | 1.49 | -17.325 | 0.031 |
| 14 | ds3 | 867.87 | 51.95 | 1.70 | -17.720 | 0.120 |
| 14 | ds31 | 867.02 | 51.90 | 2.53 | -18.088 | 0.261 |
| 15 | base | 1044.21 | 62.51 | 1.32 | +0.000 | 0.000 |
| 15 | a1 | 1038.42 | 62.16 | 0.38 | -0.447 | 0.118 |
| 15 | a2 | 1039.76 | 62.24 | 0.67 | -0.330 | 0.122 |
| 15 | a3 | 1039.56 | 62.23 | 1.23 | -0.321 | 0.117 |
| 16 | base | 1057.41 | 63.30 | 2.36 | +0.000 | 0.000 |
| 16 | afour | 1053.98 | 63.09 | 2.22 | -0.027 | 0.305 |
| 17 | base | 1046.64 | 62.65 | 1.28 | +0.000 | 0.000 |
| 17 | fast | 1043.82 | 62.49 | 1.39 | -0.227 | 0.123 |
| 17 | mid | 1042.35 | 62.40 | 1.11 | -0.305 | 0.052 |
| 17 | start | 1043.85 | 62.49 | 1.01 | -0.315 | 0.160 |
| 17 | both | 1047.42 | 62.70 | 1.14 | -0.086 | 0.114 |
| 17 | even | 1033.67 | 61.88 | 1.65 | -1.213 | 0.154 |
| 17 | odd | 1038.97 | 62.20 | 1.51 | -0.685 | 0.136 |
| 17 | alt | 1044.79 | 62.54 | 0.99 | -0.158 | 0.116 |
| 17 | rot | 1035.08 | 61.96 | 1.94 | -1.097 | 0.167 |
| 17 | last | 1043.70 | 62.48 | 0.80 | -0.230 | 0.081 |
| 17 | half | 1038.47 | 62.17 | 1.84 | -0.636 | 0.132 |
| 17 | first3 | 1041.35 | 62.34 | 0.99 | -0.421 | 0.112 |
| 17 | two | 1045.10 | 62.56 | 1.21 | -0.028 | 0.125 |
| 18 | base | 1054.13 | 63.10 | 2.51 | +0.000 | 0.000 |
| 18 | fan21 | 1057.04 | 63.28 | 2.41 | +0.182 | 0.220 |
| 18 | fan22 | 1047.62 | 62.71 | 2.75 | -0.350 | 0.073 |
| 18 | fan41 | 1049.16 | 62.81 | 2.14 | -0.249 | 0.227 |
| 18 | fan42 | 1052.10 | 62.98 | 2.71 | -0.179 | 0.187 |
| 18 | fan81 | 1052.02 | 62.98 | 2.53 | -0.038 | 0.150 |
| 19 | base | 1044.09 | 62.50 | 1.11 | +0.000 | 0.000 |
| 19 | fbulk | 1031.73 | 61.76 | 1.35 | -1.192 | 0.072 |
| 19 | fbulkef | 1040.79 | 62.30 | 0.65 | -0.210 | 0.081 |
| 19 | fbulkwarp | 1024.81 | 61.35 | 1.31 | -1.776 | 0.074 |
| 19 | fbulkearly | 1028.09 | 61.54 | 1.40 | -1.410 | 0.077 |
| 19 | fbulkearlywarp | 1026.84 | 61.47 | 0.48 | -1.520 | 0.085 |
| 19 | fbulkearlyef | 1037.91 | 62.13 | 0.69 | -0.457 | 0.011 |
| 20 | base | 1083.07 | 64.84 | 1.37 | +0.000 | 0.000 |
| 20 | fan21 | 1084.93 | 64.95 | 1.70 | +0.087 | 0.040 |
| 20 | fan81 | 1084.57 | 64.92 | 1.43 | +0.135 | 0.028 |
| 20 | partpre | 1082.69 | 64.81 | 1.68 | -0.051 | 0.042 |
| 21 | two128 | 1047.17 | 62.69 | 1.11 | +0.000 | 0.000 |
| 21 | zflow3 | 1016.33 | 60.84 | 1.64 | -2.980 | 0.142 |
| 21 | zflow4 | 1017.38 | 60.90 | 2.45 | -3.105 | 0.174 |
| 21 | zflow5 | 1021.26 | 61.13 | 1.28 | -2.793 | 0.157 |
| 21 | zflow8 | 1014.41 | 60.72 | 2.76 | -3.363 | 0.099 |
| 21 | zflowc | 1010.96 | 60.52 | 1.26 | -3.336 | 0.067 |
| 21 | zflowb | 1005.95 | 60.22 | 2.21 | -4.116 | 0.259 |
| 21 | zflowbc | 1003.51 | 60.07 | 1.35 | -4.327 | 0.151 |
| 22 | emb | 229.22 | 13.72 | 1.30 | +0.000 | 0.000 |
| 22 | euns | 229.29 | 13.73 | 1.36 | +0.038 | 0.106 |
| 22 | epre | 229.00 | 13.71 | 1.27 | -0.180 | 0.047 |
| 22 | eun2 | 228.76 | 13.69 | 1.21 | -0.400 | 0.089 |
| 22 | eun4 | 148.71 | 8.90 | 0.95 | -35.189 | 0.032 |
| 22 | euat | 178.43 | 10.68 | 1.53 | -22.225 | 0.083 |
| 22 | esport | 229.50 | 13.74 | 0.77 | +0.030 | 0.026 |
| 22 | eshift | 229.14 | 13.72 | 1.94 | -0.089 | 0.111 |
| 22 | ex1 | 229.67 | 13.75 | 1.64 | -0.111 | 0.160 |
| 23 | emb | 232.11 | 13.89 | 6.83 | +0.000 | 0.000 |
| 23 | elocal | 222.16 | 13.30 | 5.72 | -3.664 | 0.487 |
| 23 | el64 | 225.62 | 13.51 | 4.86 | -2.647 | 0.712 |
| 23 | ed64 | 225.13 | 13.48 | 7.12 | -2.412 | 0.487 |
| 23 | el32 | 189.76 | 11.36 | 3.23 | -18.111 | 0.210 |
| 23 | ep4 | 177.05 | 10.60 | 2.27 | -23.309 | 0.325 |
| 23 | ep4d | 217.61 | 13.03 | 8.10 | -5.395 | 0.963 |
| 23 | ep8d | 192.19 | 11.50 | 2.93 | -16.825 | 0.207 |
| 23 | el4 | 207.29 | 12.41 | 6.57 | -10.689 | 0.804 |
| 23 | en128 | 223.46 | 13.38 | 6.98 | -3.639 | 0.531 |
| 23 | en128l | 219.54 | 13.14 | 6.94 | -5.112 | 0.551 |
| 23 | en64 | 225.95 | 13.53 | 3.87 | -2.066 | 0.584 |
| 23 | en64l | 221.67 | 13.27 | 4.64 | -4.054 | 0.476 |

## Constructing the offset with one product

The current reset needs 128 independent words per lane. There is
room for two 256-byte constant panels after the barriers. In a
diagnostic kernel, try a K-major 32-byte swizzle with a zero stride
between identical groups of eight rows. Use a single unsigned
matrix product with no accumulator input to produce exactly
`32 * 192 * 224 = 1,376,256` for every entry. This would remove
the per-register move stream, potentially worth 0.3% if group zero
can hide most of the additional 384 tensor cycles. Check the
compiler's handling of signed and unsigned instructions on the
same accumulator before considering it in a worker.

## Physical rank mapping

With two rows and eight columns in a cluster, adjacent ranks share
weights. In a separate test, place the row bit at the second, third
or fourth rank bit instead. Also rotate the rank bits of the 4 by 4
grid, preserving the logical ownership, TMA multicast masks and
release sets. Test whether links between nearby SMs save enough
power to improve throughput by 0.3%.

## Projection registers

The projection consumes the same 8 KiB of weight bytes on many
successive rows. Keep 4 KiB in each of two leading groups or 8 KiB
in the earliest group. After the first K128 slab retires at the last
step, write the registered weights into each supplier's old input
area. A shared arrival counter protects the readers. Compare against
loading the panel directly just before use. Target 0.4% on the
projection kernel, with a hard check for spills.

## Reserving L2 for weights

With evict-last already on weight transfers, compare a zero
reservation with 8 to 40 MiB context-local persistence requests,
capped at the device maximum. Apply each before measuring the
same four-layer graph and read back the effective size. The
hypothesis is a 0.3% saving if fewer weights are displaced during
output stores. Revert if there is no measurable difference.

## Address spacing

Try separating 32 KiB weight tiles and 48 KiB activation panels
by a small multiple of a cache line. If the original aligned
strides concentrate simultaneous transfers in a subset of memory
partitions, this could recover 0.3%. Pack identical bytes into
private padded input buffers before capture and leave the output
layout unchanged to check all results with the same hash.

## Split the 256-channel projection

The public note for Yukon 65a0ee92 describes overlapping the second
half of conversion with the first half of the 32-output matrix
product. Derive a split from the existing eight 32-term steps and
vary the cut, the number of accumulator moves during the second
group, and whether to stage the first bias values. Try three or
four batches too. Target 0.6% on the final layer. Commit and drain
the same matrix shape, with the original zero scale on exactly the
first instruction.

## Centering the partial sums

In the candidate kernel the offset makes nearly every partial
sum positive. Test whether placing it between other powers of two
reduces switching further. Keep the hidden products, stored bytes,
tile order and matrix dimensions identical. Subtract the difference
times the quantization constant from each pre-scaled bias before
timing. Include the 0x555555 setting from 65a0ee92, aiming for an
additional 0.1% over the 0x150000 control.

### Results from the second kernel screen

Use the same CUDA event timing and peak reference as above.
The group numbers restart here.

* Group 1 preposts step 1 before conversion in the main and
  middle grids, the main grid only, or all three grids. Every
  case lost at least 0.6%.
* Groups 2–3 compare a zero-stride 32-byte swizzle for the
  unsigned initializer, with and without a wait before the first
  ordinary multiply. The separate unsigned group compiled without
  spills and gave the correct hash, but did not improve the
  ordinary layer. Inserting a conditional instruction in the
  unrolled main loop led to compiler serialization. Reject it.
  The two `ld` variants load four offsets at a time using LDSM or
  LDS.128 from a dedicated 512-byte area. For the ordinary
  layer, `run 96 10 0 base ld0 ld1 ld2 ld3` had a driver overlap
  in the first pair. Using rounds 2 through 9, the five medians
  were 1,035.45, 1,035.88, 1,036.44, 1,036.47 and 1,038.27.
  Spread was 0.86%, 0.97%, 1.18%, 0.72% and 0.66%. Every paired
  difference was below 0.07%. The last two variants defer the
  loads until packing. Discard the overlapping projection test
  and use the fresh group 3.
* Group 4 uses the indicated rank bits as row bits. A single
  digit denotes two rows, two digits four rows. The `w` cases
  use one weight sender per column. Mapping adjacent ranks to
  different columns consistently costs about 2% in the main
  two-row cluster.
* Group 5 loads the whole W5 slice into the earliest group
  (`preg`) or splits it between two groups (`h`). The `f`
  suffix uses the reduced number of weight senders. Also
  test two-step unrolling (`u`), lazy load at step 14 (`l`)
  or 12 (`lp`) and repeating the load on each iteration
  (`n`). No spills in the complete kernels. The small gain
  in `preghf` did not carry over to the full worker.
* Groups 6–7 use one graph with different L2 set-aside requests
  in MiB. Effective values for 0, 1, 4, 8, 12, 16, 20, 24, 32
  and 40 were 0, 3.75, 7.5, 11.25, 15, 18.75, 22.5, 26.25,
  33.75 and 37.5 MiB. The default here was 11.25 MiB. The second
  comparison found no advantage to setting the reservation to
  zero. Reject the large values.
* Group 8 adds 128 times the suffix in bytes to the pitch of
  W, X or both. All output hashes matched. Test 4 and 8 KiB
  padding for X through all layers and include a 64 KiB pitch.
* Group 9 splits the eight projection steps after the indicated
  step or into the given subsequences. The default split for
  `hp4` moves 64 reset words into the second batch. The variants
  use 0, 32 or 96 words, or omit the bias preload (`n`).
  All hashes matched, with no spills. Retain the single batch.

```text
 1  run 106 10 0 base postm postmain poststd
 2  run 100 12 0 base init0 init1
 3  run 98 10 1 base init0 init1 ld0 ld1
 4  run 90 10 0 base quad2 r1 r2 r3 r12 r02 r13 r03 r23 rw1 rw2 rw3
 5  run 105 10 1 base preg pregf pregu pregh preghf reghl reghln reghlp reghlpn
 6  runlimit 24 10 0 four128_0 four128_8 four128_16 four128_20 four128_24 four128_32 four128_40
 7  runlimit 25 12 0 four128_8 four128_0 four128_1 four128_4 four128_12
 8  run 97 8 0 base pw1 pw2 pw4 pw8 pw16 pw32 pw64 px1 px2 px4 px8 px16 px32 px64 both1 both8
 9  run 104 10 1 base hp2 hp3 hp4 hp5 hp6 hp40 hp432 hp496 hp4n hp222 hp332 hp242 hp422 hp224 hp1 hp7
```

| Group | Build | TOPS | Peak % | Spread % | Change % | SE |
|---:|---|---:|---:|---:|---:|---:|
| 1 | base | 1031.73 | 61.76 | 1.17 | +0.000 | 0.000 |
| 1 | postm | 1024.37 | 61.32 | 0.58 | -0.689 | 0.157 |
| 1 | postmain | 1024.94 | 61.36 | 1.23 | -0.621 | 0.115 |
| 1 | poststd | 1026.24 | 61.43 | 0.99 | -0.602 | 0.193 |
| 2 | base | 1048.90 | 62.79 | 1.70 | +0.000 | 0.000 |
| 2 | init0 | 1047.14 | 62.68 | 2.35 | -0.100 | 0.113 |
| 2 | init1 | 1047.85 | 62.73 | 0.67 | -0.236 | 0.073 |
| 3 | base | 1085.42 | 64.98 | 1.32 | +0.000 | 0.000 |
| 3 | init0 | 1085.10 | 64.96 | 1.31 | +0.069 | 0.194 |
| 3 | init1 | 1086.64 | 65.05 | 1.37 | +0.103 | 0.266 |
| 3 | ld0 | 1084.86 | 64.94 | 1.70 | +0.018 | 0.361 |
| 3 | ld1 | 1084.42 | 64.92 | 1.42 | -0.074 | 0.275 |
| 4 | base | 1041.44 | 62.34 | 0.48 | +0.000 | 0.000 |
| 4 | quad2 | 1039.21 | 62.21 | 0.52 | -0.174 | 0.073 |
| 4 | r1 | 1019.74 | 61.04 | 0.72 | -2.037 | 0.077 |
| 4 | r2 | 1020.03 | 61.06 | 0.66 | -1.982 | 0.097 |
| 4 | r3 | 1019.02 | 61.00 | 0.39 | -2.082 | 0.052 |
| 4 | r12 | 1038.95 | 62.19 | 0.42 | -0.166 | 0.076 |
| 4 | r02 | 1038.98 | 62.20 | 0.38 | -0.170 | 0.073 |
| 4 | r13 | 1035.84 | 62.01 | 1.01 | -0.315 | 0.132 |
| 4 | r03 | 1039.50 | 62.23 | 0.55 | -0.098 | 0.082 |
| 4 | r23 | 1035.50 | 61.99 | 0.41 | -0.490 | 0.049 |
| 4 | rw1 | 1020.16 | 61.07 | 0.59 | -1.995 | 0.044 |
| 4 | rw2 | 1020.52 | 61.09 | 0.71 | -1.888 | 0.098 |
| 4 | rw3 | 1019.66 | 61.04 | 0.56 | -2.146 | 0.074 |
| 5 | base | 1079.84 | 64.64 | 1.53 | +0.000 | 0.000 |
| 5 | preg | 1080.23 | 64.67 | 1.57 | +0.047 | 0.098 |
| 5 | pregf | 1080.55 | 64.68 | 1.08 | +0.098 | 0.086 |
| 5 | pregu | 1076.61 | 64.45 | 1.32 | -0.232 | 0.048 |
| 5 | pregh | 1080.19 | 64.66 | 1.48 | +0.049 | 0.076 |
| 5 | preghf | 1081.44 | 64.74 | 1.58 | +0.136 | 0.077 |
| 5 | reghl | 1078.84 | 64.58 | 1.57 | -0.081 | 0.023 |
| 5 | reghln | 1078.92 | 64.59 | 1.08 | -0.124 | 0.080 |
| 5 | reghlp | 1080.16 | 64.66 | 1.51 | -0.009 | 0.039 |
| 5 | reghlpn | 1081.33 | 64.73 | 1.35 | +0.020 | 0.073 |
| 6 | four128_0 | 1031.68 | 61.76 | 0.69 | +0.000 | 0.000 |
| 6 | four128_8 | 1027.98 | 61.54 | 0.74 | -0.226 | 0.056 |
| 6 | four128_16 | 1028.72 | 61.58 | 1.26 | -0.218 | 0.101 |
| 6 | four128_20 | 1026.33 | 61.44 | 0.93 | -0.438 | 0.164 |
| 6 | four128_24 | 1024.49 | 61.33 | 0.98 | -0.781 | 0.140 |
| 6 | four128_32 | 1011.59 | 60.56 | 1.32 | -1.868 | 0.179 |
| 6 | four128_40 | 1004.42 | 60.13 | 0.82 | -2.466 | 0.147 |
| 7 | four128_8 | 1039.11 | 62.20 | 1.10 | +0.000 | 0.000 |
| 7 | four128_0 | 1038.58 | 62.17 | 1.31 | -0.009 | 0.126 |
| 7 | four128_1 | 1038.59 | 62.17 | 1.61 | +0.076 | 0.148 |
| 7 | four128_4 | 1036.94 | 62.07 | 2.13 | -0.110 | 0.119 |
| 7 | four128_12 | 1039.65 | 62.24 | 1.36 | +0.127 | 0.102 |
| 8 | base | 1036.97 | 62.08 | 0.30 | +0.000 | 0.000 |
| 8 | pw1 | 1038.07 | 62.14 | 0.36 | +0.091 | 0.094 |
| 8 | pw2 | 1036.68 | 62.06 | 0.47 | +0.024 | 0.085 |
| 8 | pw4 | 1039.19 | 62.21 | 0.41 | +0.125 | 0.069 |
| 8 | pw8 | 1035.88 | 62.01 | 0.48 | -0.029 | 0.056 |
| 8 | pw16 | 1037.63 | 62.11 | 0.42 | +0.051 | 0.093 |
| 8 | pw32 | 1037.72 | 62.12 | 0.47 | +0.060 | 0.057 |
| 8 | pw64 | 1039.19 | 62.21 | 0.38 | +0.158 | 0.053 |
| 8 | px1 | 1037.23 | 62.09 | 0.59 | +0.055 | 0.039 |
| 8 | px2 | 1036.80 | 62.07 | 0.56 | +0.059 | 0.044 |
| 8 | px4 | 1039.17 | 62.21 | 0.56 | +0.204 | 0.096 |
| 8 | px8 | 1037.14 | 62.09 | 0.69 | +0.093 | 0.062 |
| 8 | px16 | 1037.92 | 62.13 | 0.56 | +0.094 | 0.038 |
| 8 | px32 | 1041.83 | 62.37 | 0.56 | +0.284 | 0.113 |
| 8 | px64 | 1038.87 | 62.19 | 0.48 | +0.267 | 0.106 |
| 8 | both1 | 1034.50 | 61.93 | 0.50 | -0.137 | 0.054 |
| 8 | both8 | 1038.92 | 62.19 | 0.54 | +0.161 | 0.084 |
| 9 | base | 1079.98 | 64.65 | 0.65 | +0.000 | 0.000 |
| 9 | hp2 | 1079.24 | 64.61 | 0.52 | +0.004 | 0.097 |
| 9 | hp3 | 1077.03 | 64.47 | 0.59 | -0.245 | 0.059 |
| 9 | hp4 | 1077.65 | 64.51 | 0.62 | -0.142 | 0.073 |
| 9 | hp5 | 1078.79 | 64.58 | 0.70 | -0.140 | 0.055 |
| 9 | hp6 | 1079.53 | 64.62 | 0.68 | -0.035 | 0.092 |
| 9 | hp40 | 1078.25 | 64.55 | 0.65 | -0.135 | 0.116 |
| 9 | hp432 | 1078.99 | 64.59 | 0.54 | -0.024 | 0.130 |
| 9 | hp496 | 1077.21 | 64.48 | 0.68 | -0.185 | 0.067 |
| 9 | hp4n | 1079.74 | 64.64 | 0.41 | +0.010 | 0.077 |
| 9 | hp222 | 1079.56 | 64.62 | 0.73 | -0.057 | 0.145 |
| 9 | hp332 | 1077.75 | 64.52 | 0.57 | -0.180 | 0.093 |
| 9 | hp242 | 1077.75 | 64.52 | 0.72 | -0.196 | 0.130 |
| 9 | hp422 | 1079.42 | 64.62 | 1.01 | -0.024 | 0.143 |
| 9 | hp224 | 1074.86 | 64.34 | 0.79 | -0.394 | 0.150 |
| 9 | hp1 | 1078.28 | 64.55 | 0.61 | -0.108 | 0.054 |
| 9 | hp7 | 1077.08 | 64.48 | 0.52 | -0.144 | 0.123 |

## Paired worker checks

These use the hardware and telemetry protocol described above.
The control is the first worker in each command. Every return
buffer matched for all measured calls. All throttle masks were
0x4. The artificial pre-READY wait is omitted for each development
binary in the following comparisons.

### Startup

Use `REPS=5 UNITS=190080 PAUSE=1.25 GATE=40 python3 -u cold.py stock g2 shortinit oneinit bothinit`.
This variant of the direct driver starts a fresh process for every
call. The ready column times the PARAMS request and the first call
column times RUN through all returned bytes. These short intervals
contain few power samples, so use them only to compare initial
latency. The GPU clock and power are changing during the sample.

| Worker | Ready s | First call ms | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| stock | 0.6862 | 360.321 | 1139.500 | 68.21 | 1.03 | 1140 | 152.19 | 38 | 0.0279 | +0.000 | 0.000 |
| g2 | 0.6705 | 359.795 | 1141.165 | 68.31 | 1.41 | 1140 | 151.96 | 37 | 0.0558 | +0.357 | 0.179 |
| shortinit | 0.5543 | 359.921 | 1140.768 | 68.29 | 2.35 | 1140 | 126.97 | 37 | 0.0278 | +0.149 | 0.285 |
| oneinit | 0.5754 | 359.720 | 1141.409 | 68.33 | 1.98 | 1140 | 134.65 | 37 | 0.0554 | +0.292 | 0.206 |
| bothinit | 0.5815 | 359.232 | 1142.953 | 68.42 | 0.93 | 1140 | 126.30 | 37 | 0.0557 | +0.432 | 0.073 |

`shortinit` computes 384 dummy units with graph upload only.
`oneinit` computes one full grid with upload only. `bothinit`
executes 384 units and a graph. The last approach exercises
both kernel specializations while reducing startup work. Use
a whole four-step probe and initialize the full graph's input
and reduction buffer independently in subsequent worker tests.
The saving after READY is less than two milliseconds.

### Grid lifetime and senders

`REPS=6 UNITS=912384 WARM=2 python3 -u /workspace/mirror.py g2 len256 len384 len512 onew few`

| Worker | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| g2 | 1054.280 | 63.11 | 2.96 | 1042.5 | 308.22 | 52 | 1.5967 | +0.000 | 0.000 |
| len256 | 1056.913 | 63.27 | 3.45 | 1050 | 308.16 | 52 | 1.5824 | +0.131 | 0.271 |
| len384 | 1053.527 | 63.07 | 4.34 | 1050 | 308.72 | 52 | 1.6301 | -0.359 | 0.472 |
| len512 | 1051.237 | 62.93 | 3.10 | 1038.75 | 308.64 | 52 | 1.5802 | -0.537 | 0.354 |
| onew | 1053.841 | 63.09 | 2.64 | 1050 | 308.30 | 52 | 1.6024 | +0.105 | 0.217 |
| few | 1053.776 | 63.08 | 3.12 | 1042.5 | 308.26 | 52 | 1.5907 | +0.018 | 0.209 |

The three long grids use two, one and one grid per host bundle,
respectively. The original bundle has four. `onew` sends both W
slices from the even row. `few` additionally reduces the number
of X senders to two. The longer grids give no convincing gain.

### Interaction check

`REPS=5 UNITS=1216512 WARM=2 python3 -u /workspace/mirror.py g2 wide send wide256 send256 hold256`

| Worker | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| g2 | 1045.072 | 62.56 | 1.56 | 1035 | 308.55 | 53 | 1.6337 | +0.000 | 0.000 |
| wide | 1045.463 | 62.58 | 1.15 | 1035 | 308.64 | 53 | 1.6311 | +0.032 | 0.076 |
| send | 1045.435 | 62.58 | 1.44 | 1035 | 308.31 | 53 | 1.6429 | +0.102 | 0.058 |
| wide256 | 1044.231 | 62.51 | 1.25 | 1035 | 308.58 | 53 | 1.6342 | +0.024 | 0.172 |
| send256 | 1047.238 | 62.69 | 1.38 | 1035 | 308.51 | 53 | 1.6371 | +0.063 | 0.046 |
| hold256 | 1045.214 | 62.57 | 1.02 | 1035 | 308.49 | 53 | 1.6325 | +0.012 | 0.155 |

All variants after `g2` request no reserved portion of L2.
`send` includes the one-sender weight protocol, `256` denotes
the longer grid, and `hold` also retains W5 in two groups of
registers. Drop the cache request and the W5 register storage.
Check the sender change again independently of those two options.

### Offset and stride on four layers

The first group uses a single layer. Offset values are hexadecimal
in the following order.

```
of10      0x100000
of12      0x120000
of16      0x160000
of25      0x250000
of2a      0x2a0000
of55      0x550000
of5555    0x555555
of1555    0x155555
ofm       0x6aab00
of4       0x400000
of3       0x300000
of1a      0x1aaaaa
```

The second group uses all four hidden matrices with a 128-byte
gap per unit of the suffix between successive 384-row panels.
For example, s32 inserts 4096 bytes per 49,152-byte panel.
Each interval appeared in both input loads and output stores.
The four-layer control and all 15 other layouts produced the
same hash `d7e710b7dda1e4a6`.

```
 1  run 102 8 0 base of10 of12 of16 of25 of2a of55 of5555 of1555 ofm of4 of3 of1a
 2  runpitch 23 8 0 s0 s1 s16 s24 s32 s40 s48 s64 s80 s96 s128 s160 s192 s256 s384 s512
```

| Group | Build | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | base | 1036.65 | 62.06 | 0.60 | +0.000 | 0.000 |
| 1 | of10 | 1032.58 | 61.81 | 0.79 | -0.435 | 0.133 |
| 1 | of12 | 1034.92 | 61.95 | 1.00 | -0.135 | 0.158 |
| 1 | of16 | 1037.84 | 62.13 | 0.44 | +0.055 | 0.097 |
| 1 | of25 | 1034.82 | 61.95 | 1.01 | -0.173 | 0.103 |
| 1 | of2a | 1038.64 | 62.18 | 0.75 | +0.131 | 0.097 |
| 1 | of55 | 1036.42 | 62.04 | 0.78 | -0.065 | 0.027 |
| 1 | of5555 | 1036.83 | 62.07 | 0.70 | +0.074 | 0.165 |
| 1 | of1555 | 1038.64 | 62.18 | 0.70 | +0.126 | 0.112 |
| 1 | ofm | 1038.27 | 62.15 | 0.72 | +0.072 | 0.098 |
| 1 | of4 | 1023.13 | 61.25 | 0.53 | -1.342 | 0.111 |
| 1 | of3 | 1033.22 | 61.85 | 0.47 | -0.367 | 0.094 |
| 1 | of1a | 1038.89 | 62.19 | 0.62 | +0.151 | 0.081 |
| 2 | s0 | 1037.38 | 62.10 | 0.81 | +0.000 | 0.000 |
| 2 | s1 | 1036.60 | 62.05 | 0.78 | -0.006 | 0.135 |
| 2 | s16 | 1039.67 | 62.24 | 0.94 | +0.122 | 0.232 |
| 2 | s24 | 1037.51 | 62.11 | 0.81 | +0.001 | 0.194 |
| 2 | s32 | 1037.97 | 62.14 | 0.60 | +0.142 | 0.130 |
| 2 | s40 | 1036.50 | 62.05 | 0.71 | +0.003 | 0.142 |
| 2 | s48 | 1035.41 | 61.98 | 0.44 | -0.108 | 0.109 |
| 2 | s64 | 1038.42 | 62.16 | 0.94 | +0.111 | 0.133 |
| 2 | s80 | 1035.94 | 62.01 | 0.79 | +0.003 | 0.126 |
| 2 | s96 | 1036.32 | 62.04 | 0.73 | -0.064 | 0.154 |
| 2 | s128 | 1035.20 | 61.97 | 0.81 | -0.076 | 0.132 |
| 2 | s160 | 1037.69 | 62.12 | 0.73 | +0.095 | 0.180 |
| 2 | s192 | 1035.77 | 62.00 | 0.61 | -0.121 | 0.086 |
| 2 | s256 | 1035.69 | 62.00 | 0.93 | -0.051 | 0.147 |
| 2 | s384 | 1034.75 | 61.94 | 0.81 | -0.147 | 0.057 |
| 2 | s512 | 1037.16 | 62.09 | 0.82 | +0.060 | 0.063 |

The single-layer test points to 0x1aaaaa, but the differences
between most offsets are small relative to uncertainty. An offset
at 0x400000 loses over 1%. Stride effects shrink in the four-layer
test and the best layouts merit a worker comparison.

### Stride and weight distribution

`REPS=6 UNITS=811008 WARM=2 python3 -u /workspace/mirror.py g2 sende pad4 pad8 pad16 ps4 ps8 ps16`

| Worker | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| g2 | 1052.624 | 63.01 | 2.61 | 1035 | 308.56 | 53 | 1.5676 | +0.000 | 0.000 |
| sende | 1049.652 | 62.83 | 2.15 | 1035 | 308.62 | 53 | 1.5707 | -0.027 | 0.214 |
| pad4 | 1053.004 | 63.04 | 3.12 | 1035 | 308.77 | 53 | 1.5940 | +0.066 | 0.098 |
| pad8 | 1050.894 | 62.91 | 2.47 | 1035 | 308.11 | 53 | 1.5617 | +0.015 | 0.173 |
| pad16 | 1048.277 | 62.75 | 2.61 | 1035 | 308.45 | 53 | 1.5819 | -0.200 | 0.109 |
| ps4 | 1053.246 | 63.05 | 3.21 | 1035 | 308.38 | 53 | 1.5847 | +0.127 | 0.219 |
| ps8 | 1053.727 | 63.08 | 2.31 | 1035 | 308.65 | 53 | 1.5643 | -0.116 | 0.144 |
| ps16 | 1050.789 | 62.90 | 2.29 | 1035 | 308.86 | 53 | 1.5930 | +0.005 | 0.200 |

The names pad4, pad8 and pad16 denote padding in KiB. Prefix
ps adds a single weight sender per column in 2 by 8 clusters.
The unpadded version of the protocol is sende. Each candidate
uses the shorter startup. None of the stride changes produced
a consistent gain. Keep the compact layout.

## Operand correlation diagnostics

These measurements intentionally use artificial shared data, with
no worker or scoring claim. Commands used the same nvcc options as
the first power experiment, with offset 0x150000. The first two
commands clear bits of the row and 32-bit K indices of B and A in
the random fill. Each of the four fields occupies one byte in that
order, starting at the low end. The bits1 variant changes masked
bits within every byte of B, copying a value across eight rows
(mode 0x100) or alternating it (0x200). The sparse variant uses the
three repeated metadata nibbles 4, 8 and E, with random, zeroed or
repeated unused inputs. Cycle counts and rates use 32 independent
products per instruction in both the dense and sparse runs.
The MHz column estimates the effective cycle rate during execution.
No CPU accounting, temperature or board power samples were collected.

```
/workspace/corr 2304 10
/workspace/corr 2304 10 0,0 0,65536 0,16777216 0,131072 0,33554432 0,262144 0,67108864 0,524288 0,134217728 0,1048576 0,268435456 0,2097152 0,536870912 0,4194304 0,1073741824 0,8323072 0,2130706432
./p 6144 16 0,0 0,257 0,258 0,260 0,264 0,272 0,288 0,320 0,384 0,271 0,496 0,513 0,514 0,516 0,520 0,528 0,544 0,576 0,640
./p 5400 16 0,0 1,0 1,1 1,4 1,6 2,2 2,5 3,3
```

| Probe | Mode, mask (hex) | Cycles | MHz | TOPS | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| corr1 | 0,00000000 | 49152.3 | 1196.0 | 1293.3 | 0.000 | 0.000 |
| corr1 | 0,00000001 | 49152.3 | 1256.6 | 1358.8 | 6.714 | 2.092 |
| corr1 | 0,00000002 | 49152.3 | 1212.5 | 1311.1 | 3.451 | 1.893 |
| corr1 | 0,00000004 | 49152.3 | 1208.6 | 1306.9 | 1.966 | 0.842 |
| corr1 | 0,000000ff | 49152.3 | 1381.1 | 1493.5 | 18.588 | 1.176 |
| corr1 | 0,0000ff00 | 49152.3 | 1231.7 | 1331.9 | 4.346 | 1.187 |
| corr2 | 0,00000000 | 49152.3 | 1196.4 | 1293.7 | 0.000 | 0.000 |
| corr2 | 0,00010000 | 49152.3 | 1201.0 | 1298.7 | -0.013 | 0.490 |
| corr2 | 0,007f0000 | 49152.3 | 1196.0 | 1293.3 | 0.305 | 0.339 |
| corr2 | 0,7f000000 | 49152.3 | 1192.2 | 1289.2 | -0.504 | 0.233 |
| bits1 | 0,00000000 | 49152.2 | 1201.1 | 1298.8 | 0.000 | 0.000 |
| bits1 | 0,00000101 | 49152.2 | 1213.8 | 1312.6 | 1.342 | 0.226 |
| bits1 | 0,00000102 | 49152.2 | 1212.1 | 1310.7 | 1.087 | 0.129 |
| bits1 | 0,00000104 | 49152.2 | 1218.6 | 1317.7 | 1.428 | 0.175 |
| bits1 | 0,00000108 | 49152.2 | 1216.1 | 1315.0 | 1.290 | 0.217 |
| bits1 | 0,0000010f | 49152.2 | 1262.8 | 1365.5 | 5.232 | 0.195 |
| bits1 | 0,00000110 | 49152.2 | 1216.5 | 1315.5 | 1.344 | 0.178 |
| bits1 | 0,00000120 | 49152.2 | 1217.5 | 1316.5 | 1.514 | 0.215 |
| bits1 | 0,00000140 | 49152.2 | 1216.4 | 1315.3 | 1.364 | 0.228 |
| bits1 | 0,00000180 | 49152.2 | 1221.6 | 1320.9 | 1.986 | 0.254 |
| bits1 | 0,000001f0 | 49152.2 | 1268.5 | 1371.7 | 5.918 | 0.286 |
| bits1 | 0,00000201 | 49152.2 | 1188.4 | 1285.1 | -1.001 | 0.131 |
| bits1 | 0,00000202 | 49152.2 | 1189.5 | 1286.3 | -0.835 | 0.127 |
| bits1 | 0,00000204 | 49152.2 | 1189.8 | 1286.6 | -0.881 | 0.189 |
| bits1 | 0,00000208 | 49152.2 | 1188.3 | 1285.0 | -0.915 | 0.229 |
| bits1 | 0,00000210 | 49152.2 | 1187.1 | 1283.7 | -0.958 | 0.186 |
| bits1 | 0,00000220 | 49152.2 | 1186.8 | 1283.3 | -0.988 | 0.234 |
| bits1 | 0,00000240 | 49152.2 | 1188.2 | 1284.9 | -0.730 | 0.251 |
| bits1 | 0,00000280 | 49152.2 | 1193.6 | 1290.7 | -0.589 | 0.225 |
| sparse1 | 0,00000000 | 49152.2 | 1160.9 | 1255.3 | 0.000 | 0.000 |
| sparse1 | 1,00000000 | 55347.2 | 1139.0 | 1093.8 | -12.776 | 0.139 |
| sparse1 | 1,00000001 | 55347.2 | 1189.6 | 1142.4 | -8.851 | 0.188 |
| sparse1 | 1,00000004 | 55347.2 | 1131.7 | 1086.8 | -13.072 | 0.171 |
| sparse1 | 1,00000006 | 55347.2 | 1142.8 | 1097.5 | -12.491 | 0.152 |
| sparse1 | 2,00000002 | 55347.2 | 1189.4 | 1142.2 | -8.778 | 0.193 |
| sparse1 | 2,00000005 | 55347.2 | 1136.8 | 1091.7 | -12.809 | 0.169 |
| sparse1 | 3,00000003 | 55347.2 | 1189.9 | 1142.7 | -8.992 | 0.159 |

Copying an entire weight row has a large effect. The spread
between the low bits and the sign bit alone is much smaller.
Repeating positions along K has a weak effect. A sign-only
permutation would give up the gains from matching the remaining
seven bits. Leave the equal-weight channel distance intact.
Even with zeroes in the unselected positions, the sparse
instruction needs 12.6% more cycles for the same useful work.
Discard this representation.

## Final offset choice

`REPS=5 UNITS=1013760 WARM=2 python3 -u /workspace/mirror.py g2 sende alt15 alt1a alt2a altpre altn alt1ap`

| Worker | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| g2 | 1048.230 | 62.75 | 1.09 | 1023.75 | 308.06 | 53 | 1.6017 | +0.000 | 0.000 |
| sende | 1049.339 | 62.82 | 1.51 | 1023.75 | 308.11 | 53 | 1.6054 | +0.064 | 0.119 |
| alt15 | 1046.767 | 62.66 | 1.91 | 1027.5 | 308.08 | 53 | 1.6134 | -0.137 | 0.148 |
| alt1a | 1042.695 | 62.42 | 1.74 | 1020 | 308.50 | 53 | 1.6182 | -0.498 | 0.178 |
| alt2a | 1046.392 | 62.64 | 1.66 | 1020 | 308.20 | 53 | 1.6110 | -0.140 | 0.200 |
| altpre | 1042.960 | 62.43 | 1.73 | 1020 | 308.27 | 53 | 1.6250 | -0.383 | 0.257 |
| altn | 1043.813 | 62.49 | 1.37 | 1027.5 | 308.25 | 53 | 1.6127 | -0.456 | 0.164 |
| alt1ap | 1046.819 | 62.67 | 1.21 | 1020 | 308.19 | 53 | 1.6013 | -0.114 | 0.109 |

All eight builds matched over ten measured inputs, with a throttle
mask of 0x4. Starting from sende, the three numeric variants change
the offset to 0x155555, 0x1aaaaa and 0x2a0000. The remaining cases
all use 0x1aaaaa. The pre case changes the projection prefetch,
the n case uses the original weight senders and 1ap adds 4 KiB
padding. The advantage suggested by the isolated test for 0x1aaaaa
reversed. Reject every offset change and keep 0x150000.

The selected worker uses one sender per column for weights in the
2 by 8 cluster and the original X distribution. Every row still
issues eight X slices. Each X-only producer gets eight credits.
A weight producer gets those same eight plus one from the other
row in its own column. Thus a cluster issues 136 release arrivals
per stage instead of 144. The count is unchanged between retained
and freshly loaded stages, and no credit goes to a rank that does
not use it. The original 2 by 4 and 1 by 2 protocols still apply.
The principal main kernels used 154 registers per thread, down
from 158, with zero spills. The small mean speed difference alone
is within the noise. The measured reduction in startup work and
the smaller release count are the reasons to take this version
to the next comparisons.

## Rejected the one-sender protocol on correctness

`python3 -u edges.py stock sende alt1a alt15 alt2a altpre altn alt1ap`
checked the original and the seven candidates on 292 input ranges,
including high indices, calls around every possible step count and
the last allowed unit. All 2,790,842 digests matched for every worker,
and all 82 independent Rust samples matched. I checked the release
and receive masks separately for every supported cluster shape,
including stages that keep either operand or both.

**The subsequent large comparison failed.** The command was
`REPS=3 UNITS=4194304 WARM=0 python3 -u /workspace/mirror.py stock sende`.
Both initial pairs of buffers matched. The next comparison found
a difference at offset 1,706,880 from first unit 866,520,197,171.
The one-sender worker emitted `57a6bd3be1650489d02fd9c23e8e8e4a`.
The original worker agreed with the independent check on two hosts.

```sh
seed=d7b746b5cbfafcb29207b78d30247ad494e3a507d64f1b1710fbbe88f3b50883
./target/release/tpow-kat digests tpow-v1 "$seed" 866521904051 1
# 2f49a1c7fd4ff5bc05501312ef28ade9
```

The position is the start of tile 736 in a full grid, over two
million units from the end of the range. The CPU suffix cannot
explain it. Replaying `RUN $seed 866520197171 4194304` three
times each on stock, g2 and sende gave nine identical buffers
with SHA-256 `9aaaf6916d7af09325c877df42a5002cc2120a683f4b505376930c43181c3dd3`.
The cause of the intermittent error is unproven. Discard these
timings. **Revert the asymmetric credits and both-panel sender.**
Retain the original release dependencies, including the opposite
row on every column. Recheck the shorter warm-up independently.

## Conservative worker after the rollback

Use the original per-column split and all nine release destinations
in the main clusters. Build the disposable model once. Execute
396 units, exactly four steps including one full side pass, and
compute its digests. This is enough for the independent host
implementation's startup check. The captured graph includes its
input pointer and the reduction destination. Capture every buffer
and grid, then initialize the complete first grid separately before
the one full replay. The first request always prepares its own
input and initializes every partial sum it can touch. There is no
reuse of the disposable model or its answers across requests.

`python3 -u edges.py stock replay` matched all 292 ranges,
2,790,842 digests and 82 independent Rust checks. The fixed
4,194,304-unit input from the preceding section also matched in
two full calls to each of the two workers. For six more fresh
calls with a different seed and start per pair of buffers, run
`REPS=3 UNITS=4194304 WARM=0 python3 -u /workspace/mirror.py stock replay`.

| Worker | TOPS | Peak % | Spread % | MHz | W | °C max | CPU max | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| stock | 1036.541 | 62.05 | 0.78 | 1020 | 308.60 | 53 | 1.7390 | +0.000 | 0.000 |
| replay | 1034.595 | 61.93 | 0.82 | 1005 | 308.57 | 53 | 1.7392 | +0.065 | 0.181 |

All six full buffers matched. Every throttle mask was 0x4.
There is no resolved change in sustained throughput. A shorter
startup exercise has value on its own and preserves both the
partial and complete kernel paths. The original unconditional
175-second idle stays in the ranked build. It is omitted in both
workers above.

### Build and independent checks

```sh
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
python3 tools/check-repo.py
git diff --check
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

The host vectors, Rust KAT, repository and whitespace checks
passed. Locally the CUDA 12.8.93 build using the pinned CUTLASS
tree succeeded under bubblewrap and seccomp. This host has no
NVIDIA driver, so setup and the run reported missing nvidia-smi.
The ranked build SHA-256 is
`f8698f781d7e3d77e6c76f6c93370cb07d2c0a662de073188b7c021b46d55927`.
I checked this SHA-256 again after transferring the binary for the
following full development run. The GPU container does not permit
nested bubblewrap. The harness ran the compiled worker directly
with the standard local-gpu workload. No trial, warm-up, sample
or unit count overrides were supplied.

```sh
set -eu
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/bench
sha256sum /workspace/bin/verified
./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json --solver /workspace/bin/verified --out-dir "$out" --note 'Exact native Hamming search, 396-unit warm-up and independently initialized grid replay'
```

## Separate transfer warpgroup

The earlier b-series in campaign.md hit PTXAS C7602. The current
worker has smaller descriptor arithmetic and compact channel maps.
Test whether a fourth group can issue the two stages ahead of all
consumers. At 512 threads, the producer group would have 32 or
56 registers per lane, with the three consumers getting 160 or 152
each. Test the allocation using a uniform producer branch and one
common cluster exit. Keep every sender and all credits unchanged.
The goal is to save at least 200 cycles around a row turn without
adding stalls elsewhere. Reject spills, producer deadlocks or any
output discrepancy.

The static check rejects the full-width instruction even with
dynamic register redistribution. The diagnostic names the first
128-accumulator multiply. Compile two N128 instructions in its
place, each using 64 accumulators with the same K byte order.
Check for stack use, C7511/C7518, and the 32/160 register exchange
in SASS. With a separate issuer, one or two of the other producer
warps can also send the remote credits after receiving three local
warp arrivals. All original recipients remain mandatory.

Two half-width multiplies enable a separate test. Commit both
K panels for columns 0 through 127 before starting the other
columns. Then convert one or both completed 64-column groups
during the final 128-column product. This can only hide part of
the 512 cycles for the final half in each of the ordinary layers.
Keep the projection layer in its original panel order so that
the shared W5 staging lifetime remains valid.

## Unofficial full local-gpu result

The following measurements use the standard worker build whose
binary hash and command appear in the conservative worker section.
Each fresh process initializes in about 175.5 seconds, most of which
is the original pre-context pause. The peak fraction uses the H100
NVL reference rate of 1,670.5 TOPS. The brief 262,144-unit calls
include clock and power transitions. Compare these with other
cold-start local-gpu calls on this system only.

| Trial | Phase | Seconds | TOPS | Peak % | MHz | W | Max °C | Mask | Cores |
|---:|---|---:|---:|---:|---:|---:|---:|---|---:|
| 0 | warmup | 0.491581 | 1151.893 | 68.95 | 1501.25 | 177.51 | 33 | 0x4 | 1.4036 |
| 1 | measured | 0.495115 | 1143.670 | 68.46 | 1519.62 | 177.29 | 33 | 0x4 | 1.3532 |
| 2 | measured | 0.494608 | 1144.843 | 68.53 | 1498.75 | 178.90 | 32 | 0x4 | 1.3748 |
| 3 | measured | 0.495609 | 1142.531 | 68.39 | 1527.50 | 183.94 | 32 | 0x4 | 1.3720 |

All 512 conformance digests and 1,032 audits passed. The measured
median was 1143.670 TOPS in 0.495115 s
(68.463% of peak, 0.202% spread).
The medians of the measured clock and power means were
1519.62 MHz and 178.90 W.
Measured peak temperature was 33 °C, with up to 1.3748 CPU cores.
The full harness invocation took 890 seconds. This is a
development result on a card with a 310 W limit.

### Fourth group and split products

`pg1` through `pg9` used 512-thread blocks with three consumer
groups and a producer. I tried single and double issue warps,
different launch bounds, moving the producer to the low threads
and separating the producer's exit. C7602 still rejected the
first N256 instruction at the static register limit of 128. For
the split product in pg10, SASS contains
`USETMAXREG.TRY_ALLOC.CTAPOOL 0xa0` for consumers and
`USETMAXREG.DEALLOC.CTAPOOL 0x20` for the producer. All six
full-grid kernels have zero stack and no serialization warnings.
The two N128 weight descriptors in a 32-byte plane start 4096
bytes apart. Registers 0 through 63 and 64 through 127 of the
logical fragment receive the same channels as in the original.

* pg10 issues from one warp and uses two N128 operations per K32.
  pg11 groups K steps for the same columns within each 128-byte
  panel. The projection in pg11 spills. pg12 gives the producer
  56 registers and serializes all kernels. pg13 uses two N128
  instructions on the original three groups.
* pg14 splits even and odd issue between two producer warps.
  pg15 and pg16 use one and two issuing warps respectively and
  receive the three local completion signals on two other warps.
  Each of these handles one slot. pg17 has one issuing warp
  and one warp collecting both releases in turn.
* pg18 and pg19 split N into 192 and 64 in opposite orders.
  pg20 groups K steps within a panel. pg28 and pg29 add the
  two independent release collectors to pg18 and pg19.
* pg21 through pg24 conditionally drain on the last iteration.
  C7518 and C7511 made this unhelpful. pg25 and pg26 queue the
  even stage in all three groups or only groups 1 and 2. pg27
  drains every step.
* pg30 through pg37 drain after the entire loop. All groups
  release the previous slot after wait_group 2, or wait_group 1
  for pg32 and pg35. Starting points in order are pg15, pg16,
  pg10, pg15, pg15, pg15, pg28 and pg10. pg31, pg35 and pg37
  unroll twice. The larger unroll factors 16 and 8 in pg33 and
  pg34 spill, so skip them.
* pg38 through pg46 make two commits by column range across
  both K panels. Each trio does zero, one or two 64-column
  conversions after the first commit completes. The first and
  last trios spill. pg41 through pg43 have no spills using
  pg31 as the base. The projection still commits by K panel.

For go3, go5 and go8 the consumer of the earlier two-layer
experiment now waits for all 384 threads only on the warp
publishing the completion count. The other warps arrive at the
same named barrier without waiting. The goal was to recover
the gap between early and late groups at the epilogue.

```
 1  run 79 10 0 base pg10 pg13 pg14 pg15 pg16 pg17 pg18 pg19 pg25 pg26 pg27 pg28 pg29 pg30 pg31 pg32 pg35 pg36 pg37 pg11 pg20 pg41 pg42 pg43
 2  run 79 10 1 base pg10 pg13 pg14 pg15 pg16 pg17 pg18 pg19 pg25 pg26 pg27 pg28 pg29 pg30 pg31 pg32 pg35 pg36 pg37
 3  runtwo 36 8 0 two128 go3 go5 go8
```

| Group | Build | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | base | 1047.27 | 62.69 | 3.14 | +0.000 | 0.000 |
| 1 | pg10 | 1011.92 | 60.58 | 3.34 | -3.560 | 0.330 |
| 1 | pg13 | 1009.18 | 60.41 | 5.18 | -3.910 | 0.490 |
| 1 | pg14 | 1009.57 | 60.44 | 5.66 | -3.990 | 0.341 |
| 1 | pg15 | 999.70 | 59.84 | 5.75 | -4.852 | 0.472 |
| 1 | pg16 | 999.70 | 59.84 | 4.26 | -4.834 | 0.415 |
| 1 | pg17 | 996.58 | 59.66 | 3.17 | -4.622 | 0.321 |
| 1 | pg18 | 1007.33 | 60.30 | 4.26 | -4.210 | 0.659 |
| 1 | pg19 | 1003.30 | 60.06 | 4.13 | -3.973 | 0.410 |
| 1 | pg25 | 894.95 | 53.57 | 1.91 | -14.929 | 0.215 |
| 1 | pg26 | 1000.19 | 59.87 | 4.37 | -4.681 | 0.269 |
| 1 | pg27 | 1011.52 | 60.55 | 4.63 | -3.565 | 0.469 |
| 1 | pg28 | 996.00 | 59.62 | 5.19 | -4.958 | 0.291 |
| 1 | pg29 | 1011.59 | 60.56 | 3.97 | -4.016 | 0.168 |
| 1 | pg30 | 823.32 | 49.29 | 1.91 | -21.538 | 0.108 |
| 1 | pg31 | 821.95 | 49.20 | 2.71 | -21.732 | 0.129 |
| 1 | pg32 | 817.10 | 48.91 | 2.54 | -21.945 | 0.135 |
| 1 | pg35 | 821.24 | 49.16 | 2.14 | -21.599 | 0.163 |
| 1 | pg36 | 818.30 | 48.99 | 1.81 | -21.772 | 0.199 |
| 1 | pg37 | 817.94 | 48.96 | 1.82 | -21.933 | 0.248 |
| 1 | pg11 | 1008.68 | 60.38 | 4.12 | -3.815 | 0.217 |
| 1 | pg20 | 993.98 | 59.50 | 4.31 | -4.750 | 0.419 |
| 1 | pg41 | 820.73 | 49.13 | 1.49 | -21.938 | 0.082 |
| 1 | pg42 | 819.27 | 49.04 | 2.23 | -21.758 | 0.174 |
| 1 | pg43 | 820.79 | 49.13 | 2.20 | -21.779 | 0.268 |
| 2 | base | 1062.93 | 63.63 | 5.03 | +0.000 | 0.000 |
| 2 | pg10 | 1034.67 | 61.94 | 4.40 | -2.430 | 0.702 |
| 2 | pg13 | 1046.63 | 62.65 | 3.69 | -1.514 | 0.354 |
| 2 | pg14 | 1025.28 | 61.38 | 2.81 | -3.452 | 0.502 |
| 2 | pg15 | 1020.83 | 61.11 | 4.63 | -3.623 | 0.596 |
| 2 | pg16 | 1023.09 | 61.24 | 3.23 | -3.588 | 0.757 |
| 2 | pg17 | 1018.67 | 60.98 | 2.80 | -4.095 | 0.432 |
| 2 | pg18 | 1030.75 | 61.70 | 3.86 | -3.130 | 0.300 |
| 2 | pg19 | 1036.22 | 62.03 | 2.93 | -2.613 | 0.543 |
| 2 | pg25 | 903.58 | 54.09 | 1.17 | -14.924 | 0.452 |
| 2 | pg26 | 1031.96 | 61.78 | 3.79 | -3.276 | 0.215 |
| 2 | pg27 | 1035.41 | 61.98 | 2.55 | -2.542 | 0.555 |
| 2 | pg28 | 1016.14 | 60.83 | 3.61 | -4.255 | 0.395 |
| 2 | pg29 | 1029.37 | 61.62 | 2.55 | -3.099 | 0.764 |
| 2 | pg30 | 838.97 | 50.22 | 1.41 | -21.084 | 0.532 |
| 2 | pg31 | 836.08 | 50.05 | 1.25 | -21.300 | 0.538 |
| 2 | pg32 | 835.06 | 49.99 | 0.93 | -21.248 | 0.421 |
| 2 | pg35 | 837.97 | 50.16 | 1.22 | -21.131 | 0.537 |
| 2 | pg36 | 834.66 | 49.96 | 1.32 | -21.522 | 0.395 |
| 2 | pg37 | 836.75 | 50.09 | 1.52 | -21.246 | 0.425 |
| 3 | two128 | 1047.46 | 62.70 | 3.19 | +0.000 | 0.000 |
| 3 | go3 | 1017.92 | 60.94 | 3.19 | -2.954 | 0.217 |
| 3 | go5 | 1018.82 | 60.99 | 3.23 | -2.520 | 0.136 |
| 3 | go8 | 1015.51 | 60.79 | 2.71 | -3.274 | 0.365 |

All timed variants matched the respective control hash on the
short check. None improved the control. On ordinary layers
the split with a producer fell 3.56% behind, similar to the
3.91% loss for splitting alone. The delayed drains were much
worse. Waiting only on the publishing warp left the two-layer
pipeline at least 2.52% behind. Reverted the entire series.

## Fusing embedding with the first product

A separate experiment targets the 792 MiB activation array between
embedding and the first large product. The repeated-address tests
suggested that the input and result traffic together have enough
cost to matter. The earlier attempts at cache fusion used two
16 MiB weight matrices and paid extra barriers in the main loop.
Here the second weight set is the 256 KiB embed matrix and can stay
in shared memory on a few dedicated blocks. The target is a 5%
saving over the two separate kernels. Check the activation mapping,
producer progress, cluster launch feasibility and register pressure
before a full-worker comparison.

For a 202,752-row grid, assign 896 tiles of 192 rows to a cooperative
launch of seven 16-block clusters. Six clusters each compute half
the columns for two adjacent rows of tiles. The seventh cluster
contains eight embedding producers and eight consumers that compute
four column ranges in succession. These work on 34 extra bands.
The prior six clusters cover 3 times 138 bands of 384 rows. On the
remaining 20 SMs run the original embedding and first product on
the last 160 tiles. They have their own input and output regions.

Within the main launch four pairs of producers each write half
of a 384-row band in three iterations of 128 rows. One pair prepares
one band and each block independently regenerates its input rows.
The last eight consumers use four passes of eight CTAs per band.
All other consumers use a single pass of 32 CTAs per band. Both
paths require two producer completions before reading and 32
reader completions before overwriting an activation slot. Use
separate slot sequences for the two lifetimes so a slow pass on
one range cannot hold a slot needed by an earlier request.

I checked all 16,896 tiles with a host enumeration, including the
remaining twenty CTAs. All sixteen combinations of main slot counts
6, 7, 8, 9, 10, 12, 16, 24 and extra slot counts 2 and 3 passed.
Each slot's preceding readers, including the next iteration's
lookahead, depend on earlier producer jobs only. This is a progress
check of the indexing model. Device memory ordering and actual
launch overlap require separate checks.

### Weight residency and timing

Vary the weight footprint in a diagnostic synthetic product to estimate
the cost of touching two layers at once. With four groups of CTAs
processing overlapping sets of the same matrix, aligning or rotating
the K stage may concentrate requests in a few L2 sets. Try changing the
phase between pairs of clusters, keeping both multicast partners in
phase. Look for at least 0.3% on the three layers after the first.
Only the phase experiment preserves the full computation.

### Look ahead for the producer

Instrumentation with a device global timer showed a typical 544 ns
wait to observe a ready main band. Move that acquire into an earlier
stage of the same elected thread in warp zero, after launching its
current transfer. With two complete steps resident the next band
requires credits only from the previous step. Test whether this
recovers 0.4% of the first product. Include the two- and three-slot
supplementary rings and the earlier final-credit-only variant.

### First product results, 2026-12-18

New NVIDIA H100 NVL 94 GB allocation, 310 W, driver 595.112.13,
CUDA 12.8.93, AMD EPYC 9454. Reference fdb2f20 with the initial wait
disabled, measured before changing kernels on this allocation. Same
nvcc options and paired development driver as above. The full workers
include the host-side PRG setup and all output. Peak is the 1670.5
TOPS reference in the benchmark. These are development results.

```
REPS=1 UNITS=4194304 WARM=0 timeout 120 python3 -u /workspace/mirror.py stock
REPS=2 UNITS=126720 WARM=0 timeout -k3 45 python3 -u /workspace/mirror.py replay wa12 wa25
REPS=2 UNITS=760320 WARM=1 timeout -k3 65 python3 -u /workspace/mirror.py replay wa12
REPS=3 UNITS=760320 WARM=1 timeout -k3 80 python3 -u /workspace/mirror.py replay wanog
REPS=5 UNITS=1013760 WARM=1 timeout -k3 160 python3 -u /workspace/mirror.py replay wt12 wt25
```

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| controlc | stock | 2 | 982.489 | 58.81 | 0.49 | 960.0 | 308.84 | 56 | 0x4 | 0.0087 | +0.000 | 0.000 |
| fwcheck | replay | 4 | 1027.196 | 61.49 | 12.72 | 1102.5 | 303.32 | 54 | 0x4 | 0.0398 | +0.000 | 0.000 |
| fwcheck | wa12 | 4 | 843.173 | 50.47 | 10.69 | 1218.8 | 300.59 | 53 | 0x4 | 0.0294 | -17.458 | 2.588 |
| fwcheck | wa25 | 4 | 853.487 | 51.09 | 8.20 | 1252.5 | 304.82 | 53 | 0x4 | 0.0627 | -16.482 | 1.284 |
| fw0 | wa12 | 4 | 846.284 | 50.66 | 0.48 | 1271.2 | 306.04 | 56 | 0x4 | 0.0103 | -14.458 | 0.725 |
| fw0 | replay | 4 | 992.511 | 59.41 | 2.65 | 960.0 | 308.31 | 57 | 0x4 | 0.0121 | +0.000 | 0.000 |
| fw1 | wanog | 6 | 982.887 | 58.84 | 1.99 | 952.5 | 308.91 | 62 | 0x4 | 0.0120 | +0.242 | 0.332 |
| fw1 | replay | 6 | 976.766 | 58.47 | 1.00 | 937.5 | 309.47 | 62 | 0x4 | 0.0119 | +0.000 | 0.000 |
| fw2 | wt12 | 10 | 979.302 | 58.62 | 1.99 | 960.0 | 309.01 | 68 | 0x4 | 0.0090 | +0.377 | 0.205 |
| fw2 | wt25 | 10 | 978.258 | 58.56 | 2.34 | 960.0 | 308.83 | 68 | 0x4 | 0.0135 | +0.413 | 0.239 |
| fw2 | replay | 10 | 974.822 | 58.36 | 2.28 | 937.5 | 309.00 | 68 | 0x4 | 0.0089 | +0.000 | 0.000 |

All workers agreed byte for byte including the 512-unit startup check.
Here replay is the independently prepared grid replay described above.
For paired comparisons, rotate the first worker, reverse on the second
fresh seed, report the ratio of means and use the sample standard
deviation of pair differences divided by the square root of the
number of pairs. Temperatures were sampled every 200 ms.

* wa12 and wa25 captured the cooperative first product and the other
  three products in one CUDA graph. The subsequent streams ran in
  sequence. In one Nsight Systems trace the three parts of the
  second product started at 55.041, 60.863 and 66.665 ms. Revert.
* wanog removed the graph and restored concurrency. Inconclusive.
* wt12 and wt25 launch the cooperative part before a graph containing
  the final three products. The corresponding starts were 73.1728,
  73.1746 and 73.1755 ms. Retain the split. Both versions use six
  regular slots. wt12 uses two more for the secondary ring, wt25
  uses three. An explicit graph upload of the cooperative kernel
  crashed in the experimental driver. Only the noncooperative graph
  uses explicit upload in the solver.

```
printf "PARAMS d=4096 L=4 e=64 h=32 m=16\\nRUN 14372224d9abb40f1a634e0df3794d2ecdd2482c5bdaf44fe452ac8002fc3cf4 3791192388 101376\\n" >in
nsys profile -s none --cpuctxsw=none --trace=cuda --cuda-graph-trace=node -o ns1 /workspace/bin/wt12 <in >out
head -c 1622030 out | sha256sum
```

The same check on wa12, wanog and wt12 produced
`b35509ed05d1999ae8c96db2783c648d5157f4ef13ddf3e2720f6875b191d285`.
The CUDA event programs below omit the host and the remaining products.
The first product rate counts the 64- and 4096-term products together.
Only throughput is measured. There are no independent CPU, power or
clock samples for these isolated kernel tests. SE uses the population
standard deviation of the reversed pair differences divided by the
square root of their count.

```
 1  srunfeed 65 8 0 fe0 fe1 fe2 fe3 fe4 fe5 fe6 fe7 fe8 fe9 fe10 fe11 fe12 fe13
 2  srunfeed 67 8 0 fe0 fe12 fe14 fe15 fe16 fe17 fe18 fe19 fe20 fe21 fe22 fe23 fe24 fe25 fe26 fe27 fe28
 3  srunfeed 62 8 0 fe0 fe12 fe25 fs1 fs2 fs3 fs4 fs5 fs6 fs7 fs8 fs9 fs10 fs11
 4  srunfeed 78 10 0 fe0 fe12 fe25 fx1 fx2 fx3 fx4b fx5b fx6 fx7b fx8b fx9 fx10 fx11 fx12 fx13 fx14 fx15 fx16
 5  runwb 94 10 0 wb16 wd20 wd24 wd28 wd30 wd31 wc32 wc34 wc36 wc38 wc40 wc44 wc48
 6  runwb 105 14 0 wb16 ph24 ph6 ph14 ph12 ph30 ph0
```

| Group | Code | TOPS | Peak % | Spread % | Diff % | SE |
|---:|---|---:|---:|---:|---:|---:|
| 1 | fe0 | 939.51 | 56.24 | 3.37 | +0.000 | 0.000 |
| 1 | fe1 | 914.76 | 54.76 | 3.90 | -2.030 | 0.144 |
| 1 | fe2 | 903.14 | 54.06 | 3.63 | -3.687 | 0.320 |
| 1 | fe3 | 905.06 | 54.18 | 9.32 | -2.762 | 0.804 |
| 1 | fe4 | 911.44 | 54.56 | 3.62 | -2.327 | 0.221 |
| 1 | fe5 | 909.56 | 54.45 | 3.92 | -2.892 | 0.223 |
| 1 | fe6 | 937.99 | 56.15 | 4.29 | +0.439 | 0.289 |
| 1 | fe7 | 910.24 | 54.49 | 3.10 | -2.496 | 0.213 |
| 1 | fe8 | 897.59 | 53.73 | 4.39 | -4.331 | 0.254 |
| 1 | fe9 | 893.61 | 53.49 | 4.08 | -4.405 | 0.141 |
| 1 | fe10 | 887.88 | 53.15 | 3.58 | -4.732 | 0.260 |
| 1 | fe11 | 908.05 | 54.36 | 4.29 | -3.537 | 0.336 |
| 1 | fe12 | 943.46 | 56.48 | 4.32 | +1.283 | 0.225 |
| 1 | fe13 | 900.93 | 53.93 | 3.00 | -3.545 | 0.157 |
| 2 | fe0 | 927.76 | 55.54 | 3.73 | +0.000 | 0.000 |
| 2 | fe12 | 940.47 | 56.30 | 3.44 | +1.363 | 0.270 |
| 2 | fe14 | 567.18 | 33.95 | 1.23 | -38.808 | 0.368 |
| 2 | fe15 | 850.87 | 50.94 | 2.01 | -8.315 | 0.386 |
| 2 | fe16 | 932.69 | 55.83 | 3.43 | +0.734 | 0.438 |
| 2 | fe17 | 927.12 | 55.50 | 3.66 | -0.197 | 0.254 |
| 2 | fe18 | 946.76 | 56.68 | 5.05 | +1.798 | 0.582 |
| 2 | fe19 | 948.92 | 56.80 | 3.72 | +2.013 | 0.431 |
| 2 | fe20 | 939.06 | 56.21 | 3.64 | +1.109 | 0.222 |
| 2 | fe21 | 937.41 | 56.12 | 2.30 | +0.897 | 0.335 |
| 2 | fe22 | 929.74 | 55.66 | 3.57 | +0.500 | 0.346 |
| 2 | fe23 | 941.33 | 56.35 | 4.61 | +1.130 | 0.380 |
| 2 | fe24 | 946.58 | 56.66 | 2.67 | +1.863 | 0.527 |
| 2 | fe25 | 953.53 | 57.08 | 3.99 | +2.470 | 0.593 |
| 2 | fe26 | 946.57 | 56.66 | 4.21 | +1.633 | 0.596 |
| 2 | fe27 | 945.88 | 56.62 | 8.00 | +1.573 | 0.724 |
| 2 | fe28 | 947.04 | 56.69 | 5.07 | +1.360 | 0.432 |
| 3 | fe0 | 921.95 | 55.19 | 2.33 | +0.000 | 0.000 |
| 3 | fe12 | 938.77 | 56.20 | 2.34 | +2.016 | 0.326 |
| 3 | fe25 | 936.95 | 56.09 | 2.62 | +1.615 | 0.168 |
| 3 | fs1 | 923.15 | 55.26 | 2.39 | -0.036 | 0.192 |
| 3 | fs2 | 925.74 | 55.42 | 2.59 | +0.139 | 0.276 |
| 3 | fs3 | 917.26 | 54.91 | 2.27 | -0.600 | 0.226 |
| 3 | fs4 | 905.61 | 54.21 | 2.98 | -1.485 | 0.474 |
| 3 | fs5 | 900.59 | 53.91 | 2.49 | -2.338 | 0.217 |
| 3 | fs6 | 921.31 | 55.15 | 3.03 | -0.060 | 0.099 |
| 3 | fs7 | 924.09 | 55.32 | 2.31 | +0.542 | 0.462 |
| 3 | fs8 | 916.49 | 54.86 | 2.37 | -0.641 | 0.127 |
| 3 | fs9 | 905.70 | 54.22 | 2.18 | -1.912 | 0.101 |
| 3 | fs10 | 901.48 | 53.96 | 2.38 | -2.250 | 0.456 |
| 3 | fs11 | 890.97 | 53.34 | 1.98 | -3.189 | 0.391 |
| 4 | fe0 | 914.98 | 54.77 | 3.74 | +0.000 | 0.000 |
| 4 | fe12 | 927.08 | 55.50 | 3.08 | +1.381 | 0.075 |
| 4 | fe25 | 925.59 | 55.41 | 3.13 | +1.346 | 0.113 |
| 4 | fx1 | 928.87 | 55.60 | 3.35 | +1.202 | 0.055 |
| 4 | fx2 | 927.24 | 55.51 | 3.09 | +1.294 | 0.056 |
| 4 | fx3 | 921.71 | 55.18 | 3.09 | +0.701 | 0.153 |
| 4 | fx4b | 922.70 | 55.23 | 4.55 | +0.812 | 0.117 |
| 4 | fx5b | 920.83 | 55.12 | 4.03 | +0.832 | 0.125 |
| 4 | fx6 | 926.48 | 55.46 | 3.75 | +1.196 | 0.107 |
| 4 | fx7b | 927.68 | 55.53 | 3.74 | +1.350 | 0.078 |
| 4 | fx8b | 922.13 | 55.20 | 4.27 | +0.994 | 0.170 |
| 4 | fx9 | 929.55 | 55.65 | 3.98 | +1.301 | 0.122 |
| 4 | fx10 | 928.18 | 55.56 | 3.53 | +1.156 | 0.075 |
| 4 | fx11 | 929.71 | 55.65 | 3.13 | +1.337 | 0.070 |
| 4 | fx12 | 925.94 | 55.43 | 2.91 | +1.258 | 0.057 |
| 4 | fx13 | 921.75 | 55.18 | 4.38 | +0.785 | 0.119 |
| 4 | fx14 | 928.75 | 55.60 | 3.37 | +1.279 | 0.081 |
| 4 | fx15 | 925.12 | 55.38 | 3.53 | +1.302 | 0.102 |
| 4 | fx16 | 925.46 | 55.40 | 3.43 | +1.042 | 0.078 |
| 5 | wb16 | 956.25 | 57.24 | 1.04 | +0.000 | 0.000 |
| 5 | wd20 | 948.83 | 56.80 | 0.94 | -0.641 | 0.036 |
| 5 | wd24 | 938.54 | 56.18 | 0.57 | -1.781 | 0.068 |
| 5 | wd28 | 930.45 | 55.70 | 0.96 | -2.647 | 0.041 |
| 5 | wd30 | 927.53 | 55.52 | 1.11 | -2.970 | 0.040 |
| 5 | wd31 | 924.20 | 55.32 | 1.00 | -3.258 | 0.038 |
| 5 | wc32 | 921.47 | 55.16 | 0.91 | -3.539 | 0.044 |
| 5 | wc34 | 911.81 | 54.58 | 0.77 | -4.523 | 0.057 |
| 5 | wc36 | 906.39 | 54.26 | 0.93 | -5.110 | 0.053 |
| 5 | wc38 | 902.12 | 54.00 | 0.79 | -5.577 | 0.029 |
| 5 | wc40 | 898.33 | 53.78 | 1.17 | -6.013 | 0.022 |
| 5 | wc44 | 867.78 | 51.95 | 1.01 | -9.176 | 0.056 |
| 5 | wc48 | 848.63 | 50.80 | 0.88 | -11.232 | 0.036 |
| 6 | wb16 | 958.10 | 57.35 | 0.77 | +0.000 | 0.000 |
| 6 | ph24 | 959.20 | 57.42 | 0.86 | +0.085 | 0.055 |
| 6 | ph6 | 958.05 | 57.35 | 0.87 | +0.067 | 0.039 |
| 6 | ph14 | 958.17 | 57.36 | 0.86 | +0.101 | 0.055 |
| 6 | ph12 | 959.21 | 57.42 | 0.92 | +0.153 | 0.071 |
| 6 | ph30 | 958.97 | 57.41 | 0.93 | +0.154 | 0.043 |
| 6 | ph0 | 958.88 | 57.40 | 0.94 | +0.075 | 0.035 |

1. Separate kernels are fe0. Test nine regular slots, streaming or
   write-back stores and different TMA eviction priorities (fe1–5).
   With high priority for both reads and writes vary capacity from
   six through 24 slots (fe6–10) and batch the final credit (fe11).
   Streaming stores and evict-first reads win with six slots (fe12).
   Doubling the capacity (fe13) costs throughput.
2. Four, five, seven and eight regular slots (fe14–17) all lose.
   Changing the load and store hints (fe18–23 and fe26–28), crediting
   the final slow read only (fe24), or adding a third slow slot
   (fe25) produced no reproducible improvement over fe12.
3. Reassign a producer pair to a separate pair of consumers. Vary
   insertion point, number of slots and the credit protocol. The
   smaller producer group and extra consumer specialization brought
   spills of up to 60 bytes per thread. Revert the fs variants.
4. Vary the main length from 136 to 138 steps, the slower path from
   33 to 34 bands and the independent final stripe from 32 to 34
   rows of tiles. Also vary the K start and eviction policy. An early
   test with 33 bands failed to stop inserting slow bands after the
   last one. Fix the mapping before comparing the variants marked b.
   Every entry in group 4 starting with fx passed a separate full
   830,472,192-byte comparison with fe0 on eight different inputs.
   Keep the original division of work.
5. The diagnostic driver changes the weight addresses only. The
   suffix is the number of MiB addressed. Use the first 32 blocks
   with the original weights, then progressively replace the first
   columns elsewhere with another slab and finally a third one.
   A preliminary test selected slabs based on the wrong block bit.
   A second used an unsigned comparison with a negative cutoff for
   sizes below 32 MiB. Discard both sizing sweeps. The corrected
   series shows a cost of 3.54% at 32 MiB and 11.23% at 48 MiB.
   This helps explain why two full concurrent layers fared poorly.
6. For ph, use the number after the prefix as the phase increment in
   units of 128 channels between successive 384-row bands. In a
   first screen an unrelated checksum overlapped the fifth reverse
   pass. Exclude that comparison. On a clean rerun ph30 and ph12
   gained about 0.15%. Carry both forward to full workers.

```
sfeprof 1 0 0 feprof1 feprof2 feprof6 feprof8
sverifyfeed 8 0 0 fe0 fx1 fx2 fx3 fx4b fx5b fx6 fx7b fx8b fx9 fx10 fx11 fx12 fx13 fx14 fx15 fx16
```

### Five independent column pairs

The first six-producer test added a fourth code path to cover the
final two CTAs and spilled registers. Replace the whole 10-block
supplementary group with five identical pairs, each sharing weights
between two rows. Address the columns linearly as five times the
iteration plus the pair index. This gives 42 extra bands in 134 or
135 steps and avoids an extra specialization. The six main clusters
run 136 steps. The aim is to gain two of the prior 138 steps without
losing as much time to the extra activation transfers.

### Earlier acquire and full-worker tests

```
sverifyfeed 5 0 0 fe0 fe12 fe25 fa12_10 fa12_13 fa12_14 fa12_15 fa24_10 fa24_13 fa24_14 fa24_15 fa25_10 fa25_13 fa25_14 fa25_15
srunfeed 58 10 0 fe0 fe12 fe25 fa12_10 fa12_13 fa12_14 fa12_15 fa24_10 fa24_13 fa24_14 fa24_15 fa25_10 fa25_13 fa25_14 fa25_15
```

| Group | Code | TOPS | Peak % | Spread % | Diff % | SE |
|---:|---|---:|---:|---:|---:|---:|
| 1 | fe0 | 906.32 | 54.25 | 1.92 | +0.000 | 0.000 |
| 1 | fe12 | 923.07 | 55.26 | 3.31 | +1.768 | 0.252 |
| 1 | fe25 | 918.00 | 54.95 | 2.22 | +1.166 | 0.313 |
| 1 | fa12_10 | 881.83 | 52.79 | 1.75 | -2.915 | 0.206 |
| 1 | fa12_13 | 910.16 | 54.48 | 2.54 | +0.399 | 0.451 |
| 1 | fa12_14 | 920.01 | 55.07 | 1.77 | +1.582 | 0.295 |
| 1 | fa12_15 | 920.02 | 55.07 | 3.26 | +1.627 | 0.218 |
| 1 | fa24_10 | 876.79 | 52.49 | 1.60 | -3.196 | 0.165 |
| 1 | fa24_13 | 910.37 | 54.50 | 2.76 | +0.295 | 0.395 |
| 1 | fa24_14 | 918.13 | 54.96 | 1.84 | +1.374 | 0.239 |
| 1 | fa24_15 | 911.92 | 54.59 | 1.95 | +0.527 | 0.118 |
| 1 | fa25_10 | 874.55 | 52.35 | 1.26 | -3.440 | 0.285 |
| 1 | fa25_13 | 919.69 | 55.05 | 2.64 | +1.490 | 0.209 |
| 1 | fa25_14 | 920.44 | 55.10 | 3.26 | +1.219 | 0.350 |
| 1 | fa25_15 | 911.83 | 54.58 | 2.18 | +0.618 | 0.273 |

The last number in each fa name is the current stage at which
the issue thread acquires the next band. The first number gives
the corresponding fe configuration. All 14 test variants matched
fe0 for five complete inputs, each 830,472,192 output bytes.
None consistently beat the original wait. Discard early acquisition.

The worker now shares the embedding epilogue and hidden loop
with the ordinary launches. The compiler used 166 registers for
the cooperative kernel, zero spills and no stack. rf0 keeps the
old phase for the remaining ordinary layers. rf12 and rf30 use
increments of 12 and 30. The ring build guards against a different
activation layout and simplifies the phase calculation. Comparing
the normalized instruction listings from cuobjdump -sass against
rf12 gave 29 identical kernels out of 29, including the epilogues
and the partial-grid path. The embedding consumers use six regular
slots and two slow slots. A 384-row band takes 1.5 MiB. The input
scratch is 12 MiB for those eight slots and 120 MiB for independent
side blocks, with two arrays of 512 counters in a final 4 KiB.
The buffer for later layers is still the full size.

```
python3 -u /workspace/edges.py stock rf0 rf12 rf30
REPS=6 UNITS=1013760 WARM=1 timeout -k3 285 python3 -u /workspace/mirror.py stock rf0 rf12 rf30
python3 -u /workspace/edges.py stock ring
REPS=3 UNITS=4194304 WARM=1 timeout -k3 265 python3 -u /workspace/mirror.py stock ring
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 124 python3 -u cold.py stock ring
```

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| rfm | rf0 | 12 | 955.996 | 57.23 | 1.25 | 930.0 | 308.70 | 72 | 0x4 | 0.0132 | +0.288 | 0.101 |
| rfm | rf12 | 12 | 956.686 | 57.27 | 1.74 | 937.5 | 308.88 | 72 | 0x4 | 0.0131 | +0.493 | 0.134 |
| rfm | rf30 | 12 | 954.523 | 57.14 | 1.37 | 937.5 | 308.73 | 71 | 0x4 | 0.0132 | +0.368 | 0.110 |
| rfm | stock | 12 | 953.060 | 57.05 | 1.17 | 915.0 | 309.02 | 71 | 0x4 | 0.0088 | +0.000 | 0.000 |
| ringfull | ring | 6 | 944.121 | 56.52 | 1.07 | 930.0 | 308.86 | 73 | 0x4 | 0.0083 | +0.011 | 0.128 |
| ringfull | stock | 6 | 943.302 | 56.47 | 1.48 | 907.5 | 309.07 | 73 | 0x4 | 0.0083 | +0.000 | 0.000 |
| cpring | stock | 2 | 985.207 | 58.98 | 0.02 | 956.2 | 308.73 | 57 | 0x4 | 0.0076 | +0.000 | — |
| cpring | ring | 2 | 988.993 | 59.20 | 0.10 | 960.0 | 308.82 | 57 | 0x4 | 0.0076 | +0.384 | — |

Both edge checks compared every byte of 2,790,842 units in 292
ranges. All 82 selected digests in each run also matched the Rust
reference in separate calls to `tpow-kat digests tpow-v1`. I checked
the actual schedule helpers with a C++ host enumeration. It covered
all 448 band numbers, 16,896 output tiles, the exact 32 reads per
band, ordering of credits for each reused slot and the K panel
permutation and retained operands for all 128 step counts with
and without projection. These tests complement the device runs.

The full-length comparison on the hot GPU was inconclusive.
The cold.py version removes the pilot request and waits 15 seconds
and for at most 55 °C before each measured call. One reversed pair
gave +0.384%. A single pair gives no estimate of between-pair
variation. These comparisons do not establish promotion performance.

Try 40 supplementary bands in 128 visits of each pair. The first
six clusters now use the same set of 896 tile rows including the
supplementary work as in the six-slot reference. Compare private
loads against multicasting each 192-row activation to the subset of
pairs processing its band. For the latter, use all ten readers in
the cross-block release protocol. Refill both X panels at a row
turn because different pairs enter a band on different visits.
Look for a 1% improvement in this first product by reducing redundant
activation reads.

### Larger cooperative pair

In the two-layer experiment with a 64-block cooperative launch,
only 32 of 66 equivalent pairs transferred intermediate results
in the ring. Try a 96-block launch. Three clusters alternate the
two halves of each output band in the first product. Three more
use the intermediate for the next product. The remaining 36 blocks
follow the old sequence for the last 288 row tiles. Compare depths
two through five, alternate the order of the column halves and try
synchronizing once per band. The aim is to offset the 32 MiB weight
cost by eliminating more of the full intermediate transfers.

### Five-pair results

```
sverifyfeed 4 0 0 fe0 fe12 fq0 fq1 fq2 fq3 fq4 fq5 fq6 fq7 fq8 fq9
sverifyfeed 5 0 0 fe0 fe12 fq7 fm0 fm1 fm2 fm3 fm4 fm5 fm6 fm7 fm8 fm9 fm10 fm11
 1  srunfeed 44 8 0 fe0 fe12 fq0 fq1 fq2 fq3 fq4 fq5 fq6 fq7 fq8 fq9
 2  srunfeed 46 8 0 fe0 fe12 fq7 fm0 fm1 fm2 fm3 fm4 fm5 fm6 fm7 fm8 fm9 fm10 fm11
```

| Group | Code | TOPS | Peak % | Spread % | Diff % | SE |
|---:|---|---:|---:|---:|---:|---:|
| 1 | fe0 | 937.23 | 56.10 | 3.21 | +0.000 | 0.000 |
| 1 | fe12 | 946.71 | 56.67 | 3.63 | +1.050 | 0.404 |
| 1 | fq0 | 941.25 | 56.35 | 2.63 | +0.589 | 0.169 |
| 1 | fq1 | 943.37 | 56.47 | 1.99 | +0.696 | 0.267 |
| 1 | fq2 | 941.31 | 56.35 | 1.90 | +0.426 | 0.400 |
| 1 | fq3 | 945.65 | 56.61 | 2.77 | +0.715 | 0.133 |
| 1 | fq4 | 942.18 | 56.40 | 3.06 | +0.504 | 0.181 |
| 1 | fq5 | 943.65 | 56.49 | 2.39 | +0.791 | 0.180 |
| 1 | fq6 | 934.49 | 55.94 | 2.79 | -0.138 | 0.324 |
| 1 | fq7 | 945.21 | 56.58 | 1.16 | +0.917 | 0.235 |
| 1 | fq8 | 933.44 | 55.88 | 2.91 | -0.271 | 0.321 |
| 1 | fq9 | 926.84 | 55.48 | 2.82 | -1.054 | 0.286 |
| 2 | fe0 | 943.27 | 56.47 | 2.35 | +0.000 | 0.000 |
| 2 | fe12 | 956.11 | 57.23 | 3.03 | +1.568 | 0.315 |
| 2 | fq7 | 950.40 | 56.89 | 2.56 | +0.854 | 0.135 |
| 2 | fm0 | 948.90 | 56.80 | 2.43 | +0.630 | 0.259 |
| 2 | fm1 | 950.40 | 56.89 | 3.43 | +0.613 | 0.027 |
| 2 | fm2 | 943.99 | 56.51 | 2.58 | +0.359 | 0.203 |
| 2 | fm3 | 949.52 | 56.84 | 2.58 | +0.993 | 0.149 |
| 2 | fm4 | 945.89 | 56.62 | 4.38 | +0.524 | 0.400 |
| 2 | fm5 | 951.74 | 56.97 | 2.40 | +1.043 | 0.090 |
| 2 | fm6 | 950.43 | 56.89 | 2.15 | +0.648 | 0.172 |
| 2 | fm7 | 947.23 | 56.70 | 3.24 | +0.804 | 0.148 |
| 2 | fm8 | 951.58 | 56.96 | 2.66 | +1.068 | 0.121 |
| 2 | fm9 | 952.86 | 57.04 | 3.89 | +1.079 | 0.200 |
| 2 | fm10 | 954.47 | 57.14 | 2.51 | +1.164 | 0.215 |
| 2 | fm11 | 951.38 | 56.95 | 2.86 | +0.938 | 0.074 |

Each group matched the complete output of fe0 on the indicated
number of distinct inputs. The first varied regular length between
135 and 136, slot counts, K rotation, and the position of the
supplementary band in each group. The second tried 40 slow bands
with private activations (fm0–3) or dynamic multicast in pieces
of 24, 12 and 6 KiB (fm4–11). No additional spill traffic appeared
with the five pairs. The eight embedding CTAs and six regular slots
of fe12 remain ahead in both tests. Revert the five-pair variants.

### Larger pair results

The 96-block diagnostic had illegal activation reads in the
experimental two-layer kernel when unrolled. Compute Sanitizer
located a 6,144-byte read in the second product. Changing the
index calculation or reducing the unroll also exposed incorrect
checksums. Stop using those builds. I could reproduce the reference
checksum using one inner iteration per loop (ql1), an inline integer
move on the iteration index (qm1) or an explicit bounds check
(qm6). These checksums alone do not prove correctness. Even those
builds lost over 10%. Abandon the entire two-layer approach. None
of that code runs in the worker.

```
compute-sanitizer --tool memcheck --launch-skip 0 --show-backtrace no --print-limit 3 ./z96 1 0 0 qx1
z96 31 8 0 two128 zflow5 qm1 qm6 ql1
```

| Group | Code | TOPS | Peak % | Spread % | Diff % | SE |
|---:|---|---:|---:|---:|---:|
| 1 | two128 | 977.55 | 58.52 | 3.50 | +0.000 | 0.000 |
| 1 | zflow5 | 955.18 | 57.18 | 2.65 | -2.649 | 0.173 |
| 1 | qm1 | 880.25 | 52.69 | 4.00 | -10.146 | 0.236 |
| 1 | qm6 | 876.21 | 52.45 | 2.30 | -10.562 | 0.126 |
| 1 | ql1 | 856.19 | 51.25 | 2.53 | -12.613 | 0.253 |

In a separate trace of the final development binary, the first
product ran alongside the 20-block side launch. The next three
streams started within 2.8 microseconds of one another for the
first regular product. The output checksum on 101,376 units still
matched the fixed profile input above. A second check using the
first 12,672 units alone reproduced the corresponding prefix.

### Unofficial full local-gpu run, 2026-12-18

The build used CUDA 12.8.93, CUTLASS v3.9.2, sm_90a and the
repository's bubblewrap and seccomp build sandbox. The binary
SHA-256 was `f73c5d4b7991a212ec5574343b2f16b770dbd21b3d11b3c820d34d4d68d4b2f4`
before and after transfer. This test ran on the 310 W NVL with
driver 595.112.13. The container could not supply nested bubblewrap.
The Rust harness used the standard local-gpu configuration and
a fresh worker for every invocation. No trial arguments were
overridden. The initial 175-second delay remained in the binary.

```sh
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
python3 tools/check-repo.py
git diff --check
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/ring-sm90a
```

On the GPU host I used this command after the hash check.

```sh
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/bench
sha256sum /workspace/bin/verified
./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json --solver /workspace/bin/verified --out-dir "$out" --note 'Cooperative 384-row embedding buffers with independent 12-panel rotation and graph replay'
```

| Trial | Phase | Seconds | TOPS | Peak % | MHz | W | Max °C | Mask | Cores |
|---:|---|---:|---:|---:|---:|---:|---:|---|---:|
| 0 | warmup | 0.512365 | 1105.165 | 66.16 | 1485.00 | 186.08 | 45 | 0x4 | 0.0000 |
| 1 | measured | 0.514998 | 1099.516 | 65.82 | 1476.25 | 179.18 | 45 | 0x4 | 0.0000 |
| 2 | measured | 0.511711 | 1106.579 | 66.24 | 1481.25 | 180.96 | 43 | 0x4 | 0.0000 |
| 3 | measured | 0.513526 | 1102.667 | 66.01 | 1478.75 | 180.21 | 44 | 0x4 | 0.0000 |

All 512 public conformance units and all 1,032 independent audit
samples passed. Each trial used 262,144 units. The median was
1102.667 TOPS, 66.01% of reference peak, with a 0.641% spread.
The median SM frequency was 1478.75 MHz, median power 180.21 W,
maximum measured temperature 45 °C and maximum measured CPU usage
0.0000 cores. Development kernel comparisons ran during parts
of the workers' initial waits and ended before their timed calls.
Use the result to check the protocol and audits. The shorter
trials and starting temperatures differ from the ranked setup.

The accounting intervals were too coarse to resolve the CPU time
in these short calls. The longer full-size comparisons reached
0.0088 cores. The test scripts and measurement logs are outside
the submitted source tree.

### Runtime instrumentation and rebuild

```sh
yukon setup --track h100-nvl
yukon run --track h100-nvl
cmp -l build/ring-sm90a build/h100-nvl/solver
compute-sanitizer --tool memcheck --error-exitcode 42 --print-limit 3 --log-file report /workspace/bin/ring <in >out
```

The build host has no GPU driver. Setup and the ranked harness
stopped at the nvidia-smi check. The second sandbox build completed
with SHA-256
`7736d6c4c606afa842f83e939a8fae54591f05c51bf5eec4305a05826fce039c`.
I compared all 5,540,904 bytes of the two executables. They differed
only in the 20-byte GNU build ID and 10 bytes of the compiler's
temporary directory name preceding main.o.

The development memcheck command used the same profile input as
above with the count shortened to 12,672. Both the unmodified
kernel and the new development worker exited before READY with
status 11 under Compute Sanitizer. An empty error list on these
incomplete runs was inconclusive. In separate diagnostic builds,
disabling graphs (ringnog) or leaving graph upload to the first
launch (ringlazy) each gave a complete run with zero reported
errors and exactly 202,766 output bytes including READY. The
SHA-256 of both outputs was
`f354be91227d34167663ba1955c573a6ec89a02881c4dc76309729731b4e57fb`.
This agreed with the output outside instrumentation. The ordinary
graph upload remained enabled in the benchmarked worker.

### Additional cooled full calls

`REPS=3 UNITS=4194304 WARM=0 GATE=55 timeout -k2 345 python3 -u cold.py stock ring`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| ccfull | stock | 6 | 984.426 | 58.93 | 1.42 | 945.0 | 308.98 | 57 | 0x4 | 0.0066 | +0.000 | 0.000 |
| ccfull | ring | 6 | 985.641 | 59.00 | 0.67 | 960.0 | 308.91 | 58 | 0x4 | 0.0088 | +0.166 | 0.144 |

Combined with cpring on the same board, the four pairs gave
+0.384%, −0.058%, +0.435% and +0.121%. The ratio of mean rates
was +0.220%, with a sample standard error of 0.116 percentage
points across pairs. The new worker led in seven of the eight
individual comparisons. Every output byte matched. Retain the
buffered first product and 12-panel rotation for the 400 W test.
The size of the gain remains uncertain.

### Compiler check against the ranked toolchain

The public runner transcript from 50312936711 reports nvcc
13.4.92, build cuda_13.4.r13.4/compiler.38855100_0. The aim was
to catch register pressure that the 12.8 build might miss.
Using the corresponding NVIDIA 13.4.2 redistribution components,
I compiled the original fdb2f20 and the new solver with

```
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$PWD/worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -cubin "$src/tpow_solver.cu" -o "$d/$v.cubin"
cuobjdump -sass "$d/$v.cubin" >"$d/$v.sass"
```

All 29 entry points had zero stack, zero spill stores and zero spill
loads. The cooperative and side kernels used 166 and 158 registers
respectively. The full 2 by 8 hidden kernel used 155 registers,
or 156 with the fused projection. In the 512-thread experiments,
pg1 still failed register allocation. The N128 pg10 recompile gave
8 bytes of spill stores and 8 bytes of spill loads for the ordinary
1 by 2 case and 32 and 48 bytes respectively for the 2 by 8
projection. Keep the three-group product. These are static checks.
The measured timing and power tables above use CUDA 12.8.93.
