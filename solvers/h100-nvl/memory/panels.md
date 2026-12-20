# Matrix instruction width and exact products

## Rationale, 2026-12-18

The event measurements in frontier.md gave about 49,750
cycles per tile against a tensor instruction floor of 49,152.
Only 1.2% remains even if transfer setup and requantization
are free, at the same frequency. Previous power measurements
found a large advantage on repeated B rows, a smaller one on
repeating B across K and very little corresponding change for
A. Try issuing different N widths over the **entire** tile
at identical K and with the ordinary starting accumulators.
This changes which operands feed adjacent tensor instructions,
including whether some operands repeat. In the earlier study
only the last K256 step was split for epilogue overlap. Using
smaller instructions throughout could improve the steady
state if repeated A lowers the power cost or if shorter
queue entries help an earlier warp group start on time.
We need about 1% at the same arithmetic count. Check in
isolation before changing the loaded kernel.

Reuse the shared operand diagnostic in frontier.md with
power9. One block per SM, three 128-thread warpgroups,
64 by 256 output per group, 4096-term products, S8 by S8
with saturation, 1,376,256 initial accumulator. All cases
use identical generated operands. For the six widths
256, 128, 64, 32, 16 and 8, test consecutive K32 first
and then grouping four K steps for each N block first.
No extra sums or reduced precision. A 32 by 8 panel
starts on a 256 byte swizzle boundary. Within a panel
of 32 K bytes the eight-channel subtiles advance by
8 times 32 bytes. Make each candidate return all
accumulator words and compare against the control before
timing. Reject spills or compiler serialization. Measure
with the random control and its existing correlation tests
kept separate from any worker or worker throughput claim.

The shared diagnostic compiled with 166 registers for
widths 16 to 256 and 168 for width 8. In disassembly,
there are 8 to 256 IGMMA instructions per unrolled K256,
one warpgroup wait and no spills or extra compiler
synchronization. In the loaded kernel keep one commit
per 128 K terms. Try N128 at two and four K256 steps of
unrolling, then N64 and N32 at two, with both orderings.
This checks for effects from the different request cadence
at the same block size even if the operation time alone
does not improve. Target 0.3% lower time per hidden
product. Include the fused final product.

### Pairing the readers of each activation

The k cases in overlap.md controlled the choice of column
sets, always assigning columns within each set in numeric
order. Those tests omitted an important case. Two clusters
read the same input strip when the main grid uses 2 by
8 clusters. Which two clusters are paired is independent
of their relative column order. A fourth strip is shared
with the remaining 20 blocks. There are 7 times 5 times
3, or 105, unordered pairings of eight readers. The
middle and side launches are counted together as the
eighth reader.

Use p5 as a control, then isolate the activation pairing
in cp5. With an order of 0124563 predicted in the weight
test on one board, the cooperative cluster sets are
{0,1,2,6} and {3,4,5} plus the remaining blocks.
Applying this same order to the ordinary product puts
the two readers of every strip together in one set. In
the unmodified kernel two of four strips are split.
For a 4 by 4 placement, each set can own a full four
rows of tiles and need no activation from the other set.
Test all 35 such assignments. These two patterns can
save a portion of the duplicate reads of 792 MiB per
grid if the second reader sees the first one's cache
lines. Target 1% in the ordinary product, then try
the projection, and separate the K phases if useful.
The earlier 4 by 4 case for one assignment was neutral.
The new selector and the 7-cluster placement measurement
make a broader comparison possible. Preserve the same
two senders for every weight slab, or four for 4 by 4.
Reordering leaves every local rank and multicast mask
alone.

Compare all outputs on distinct inputs, including the
32-bit reduction values after the projection. Skip ni1
as one ordinary main kernel had four bytes of spill
stores and reloads. ni0 is N128 in K order with four
K256 steps unrolled. ni2..7 use two steps of unrolling,
two versions each of N128, N64 and N32. Even indices
change N at every instruction and odd ones change K
at every instruction. They use 156/155 registers on
the main/final main grid, respectively, versus 168
for ni0. The number of waits per unrolled K step is
unchanged.

### Implementation and test conditions

`g++ -O3 -std=c++17 -Wall -Wextra orders9.cpp -o orders9 && ./orders9 <orders9.in`

Host model checked both 2 by 8 and 4 by 4, every assignment
above plus the new K choices on orders 0124563 and 4012536,
with and without projection. It passed 240 assignments,
8,110,080 output tiles and 129,761,280 stages. It checks row
and column coverage, multicast peer source identities and
byte counts, both bias banks, activation bounds and both
retained operands, including the final projection overwriting
the second slot.

H100 NVL at 310 W, AMD EPYC 9454, driver 595.112.13,
CUDA 13.4.92, sm_90a and CUTLASS v3.9.2, 2026-12-18.
Use the compile procedure from study.md and the paired
and isolated measurement definitions from partitions.md.
The fdb2f20 worker with startup delay removed passed the
512-unit test. The next two calls gave 992.884 and
1,002.314 TOPS, median 997.599, 59.72% of peak, 0.95%
spread, median 990 MHz and 308.50 W, maximum 52 °C,
mask 0x4, maximum 0.0066 host cores.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 72 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 16 6 91333 1 48 > data
timeout -k3 86 /workspace/scope/power9 3584 12  > data
```

As a prediction before timing, the weight proxy in bundles.md
returned 0124563 on all 16 sweeps. Median 109.6 microseconds,
13.47% separation from 4051236. The differing predictions on
the individual boards cannot be inferred from host CPU models.

### Diagnostic results

In power9, two sets of 6,488,064 result words agreed for
all eleven instruction sequences. Cases 0 through 5 advance N
first, the remainder cover the four K32 instructions in a
single N range first. The clock field is a device-cycle count
divided by elapsed time. No board telemetry or CPU usage was
measured during this isolated experiment. Changes compare each
pair of shuffled and reversed rates against #0. SE uses sample
standard deviation. Substantial differences in duration between
cases can bias successive clocks.

| Case | N | Cycles | MHz | TOPS | Peak % | Spread % | Change % | SE |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | 256 | 49152.2 | 1207.00 | 1305.17 | 78.13 | 10.23 | +0.000 | 0.000 |
| 1 | 128 | 49152.2 | 1196.49 | 1293.82 | 77.45 | 12.40 | -0.684 | 2.185 |
| 2 | 64 | 49319.3 | 1177.95 | 1269.45 | 75.99 | 11.61 | -2.979 | 1.309 |
| 3 | 32 | 73753.2 | 1311.57 | 945.17 | 56.58 | 9.13 | -27.089 | 1.135 |
| 4 | 16 | 122880.3 | 1475.49 | 638.21 | 38.20 | 9.43 | -51.129 | 0.471 |
| 5 | 8 | 221186.3 | 1555.41 | 373.76 | 22.37 | 3.13 | -71.172 | 0.367 |
| 6 | 128 | 49152.2 | 1188.38 | 1285.05 | 76.93 | 9.17 | -1.718 | 0.967 |
| 7 | 64 | 49294.3 | 1207.86 | 1302.33 | 77.96 | 10.38 | -1.723 | 0.636 |
| 8 | 32 | 73808.2 | 1273.66 | 917.16 | 54.90 | 9.27 | -29.176 | 0.636 |
| 9 | 16 | 122921.5 | 1474.01 | 637.35 | 38.15 | 6.92 | -51.028 | 0.668 |
| 10 | 8 | 221210.5 | 1562.05 | 375.31 | 22.47 | 3.50 | -71.159 | 0.329 |

Only width 128 equalled the original 49,152 cycles. At
width 32 the cycle count rose by about 50%. Widths below
64 are unsuitable here. No repeatable performance increase
for N128 was visible in the diagnostic.

For verification set `V` to the following names in order.

```
V="p5 ni0 ni2 ni3 ni4 ni5 ni6 ni7 mx0_0123456 mx0_0123465 mx0_0123645 mx0_0124356 mx0_0124365 mx0_0126345 mx0_0124536 mx0_0124635 mx0_0126435 mx0_0124563 mx0_0124653 mx0_0126453 mx0_0162345 mx0_0162435 mx0_0162453 mx0_0213456 mx0_0213465 mx0_0213645 mx0_0214356 mx0_0214365 mx0_0216345 mx0_0214536 mx0_0214635 mx0_0216435 mx0_0214563 mx0_0214653 mx0_0216453 mx0_0612345 mx0_0612435 mx0_0612453 mx0_0231456 mx0_0231465 mx0_0231645 mx0_0241356 mx0_0241365 mx0_0261345 mx0_0241536 mx0_0241635 mx0_0261435 mx0_0241563 mx0_0241653 mx0_0261453 mx0_0621345 mx0_0621435 mx0_0621453 mx0_0234156 mx0_0234165 mx0_0236145 mx0_0243156 mx0_0243165 mx0_0263145 mx0_0245136 mx0_0246135 mx0_0264135 mx0_0245163 mx0_0246153 mx0_0264153 mx0_0623145 mx0_0624135 mx0_0624153 mx0_0234516 mx0_0234615 mx0_0236415 mx0_0243516 mx0_0243615 mx0_0263415 mx0_0245316 mx0_0246315 mx0_0264315 mx0_0245613 mx0_0246513 mx0_0264513 mx0_0623415 mx0_0624315 mx0_0624513 mx0_0234561 mx0_0234651 mx0_0236451 mx0_0243561 mx0_0243651 mx0_0263451 mx0_0245361 mx0_0246351 mx0_0264351 mx0_0245631 mx0_0246531 mx0_0264531 mx0_0623451 mx0_0624351 mx0_0624531 mx0_6012345 mx0_6012435 mx0_6012453 mx0_6021345 mx0_6021435 mx0_6021453 mx0_6023145 mx0_6024135 mx0_6024153 mx0_6023415 mx0_6024315 mx0_6024513 mx0_6023451 mx0_6024351 mx0_6024531 mx1_0123456 mx1_4560123 mx1_4506123 mx1_4056123 mx1_0456123 mx1_4501623 mx1_4051623 mx1_0451623 mx1_4015623 mx1_0415623 mx1_0145623 mx1_4501263 mx1_4051263 mx1_0451263 mx1_4015263 mx1_0415263 mx1_0145263 mx1_4012563 mx1_0412563 mx1_0142563 mx1_0124563 mx1_4501236 mx1_4051236 mx1_0451236 mx1_4015236 mx1_0415236 mx1_0145236 mx1_4012536 mx1_0412536 mx1_0142536 mx1_0124536 mx1_4012356 mx1_0412356 mx1_0142356 mx1_0124356 mx2_0124563_0_0 mx2_0124563_1_0 mx2_0124563_2_0 mx2_0124563_4_0 mx2_0124563_6_0 mx2_0124563_8_0 mx2_0124563_10_0 mx2_0124563_12_0 mx2_0124563_14_0 mx2_0124563_15_0 mx2_0124563_6_1 mx2_0124563_6_2 mx2_0124563_6_4 mx2_0124563_6_8 mx2_0124563_6_12 mx2_0124563_0_2 mx2_0124563_2_1 mx2_0124563_4_1 mx2_0124563_8_4 mx2_0124563_12_6 mx3_0124563_0_0 mx3_0124563_1_0 mx3_0124563_2_0 mx3_0124563_4_0 mx3_0124563_6_0 mx3_0124563_8_0 mx3_0124563_10_0 mx3_0124563_12_0 mx3_0124563_14_0 mx3_0124563_15_0 mx3_0124563_6_1 mx3_0124563_6_2 mx3_0124563_6_4 mx3_0124563_6_8 mx3_0124563_6_12 mx3_0124563_0_2 mx3_0124563_2_1 mx3_0124563_4_1 mx3_0124563_8_4 mx3_0124563_12_6 mx4_0124563_0_0 mx4_0124563_6_0 mx4_0124563_8_0 mx4_0124563_6_1 mx4_0124563_4_2 mx5_0124563_0_0 mx5_0124563_6_0 mx5_0124563_8_0 mx5_0124563_6_1 mx5_0124563_4_2"
VERIFY=1 RAND=823 timeout -k2 55 /workspace/scope/rd9 1 3 0 $V
VERIFY=1 RAND=345 timeout -k2 55 /workspace/scope/rd9 1 3 1 $V
```

All 197 candidates matched on all 830,472,192 output bytes
of each of three fresh inputs without projection, and
25,952,256 bytes each on three more with projection.
This verifies every 32-bit partial sum before the final
bias and digest. The initial hashes, separate from the
three comparisons, were bf4e818caf72c55b and bd92a4562f9660a3.

### All pairings of readers in 2 by 8

mx0 uses a runtime mapping in the same full grid as p5.
mx1 uses a 4 by 4 grid instead. Digits map cluster index
to logical group in each variant. In mx2 and mx3 the last
two parameters give the increment between row bands and
between readers of the same band respectively, in units of
two K panels. mx4 and mx5 repeat these cases with normal
L2 priority for activations. mx0 and mx1 are the cases
without configurable increments. All six compiled without
spills or C751 diagnostics.

The timing tables use isolated rd9 kernel rates, fresh
data for each job and two warm-up runs on that data.
The harness shuffles, then reverses the order. The
reported comparison is the mean of the differences in
each mirrored pair relative to p5. SE uses the population
standard deviation of the observed differences divided by
the square root of the number of pairs.

`RAND=349 rd9 12 6 0 p5 mx0_0123456 mx0_0123465 mx0_0123645 mx0_0124356 mx0_0124365 mx0_0126345 mx0_0124536 mx0_0124635 mx0_0126435 mx0_0124563 mx0_0124653 mx0_0126453 mx0_0162345 mx0_0162435 mx0_0162453 mx0_0213456 mx0_0213465 mx0_0213645 mx0_0214356 mx0_0214365 mx0_0216345 mx0_0214536 mx0_0214635 mx0_0216435 mx0_0214563 mx0_0214653 mx0_0216453 mx0_0612345 mx0_0612435 mx0_0612453 mx0_0231456 mx0_0231465 mx0_0231645 mx0_0241356 mx0_0241365 mx0_0261345 mx0_0241536 mx0_0241635 mx0_0261435 mx0_0241563 mx0_0241653 mx0_0261453 mx0_0621345 mx0_0621435 mx0_0621453 mx0_0234156 mx0_0234165 mx0_0236145 mx0_0243156 mx0_0243165 mx0_0263145 mx0_0245136 mx0_0246135 mx0_0264135 mx0_0245163 mx0_0246153 mx0_0264153 mx0_0623145 mx0_0624135 mx0_0624153 mx0_0234516 mx0_0234615 mx0_0236415 mx0_0243516 mx0_0243615 mx0_0263415 mx0_0245316 mx0_0246315 mx0_0264315 mx0_0245613 mx0_0246513 mx0_0264513 mx0_0623415 mx0_0624315 mx0_0624513 mx0_0234561 mx0_0234651 mx0_0236451 mx0_0243561 mx0_0243651 mx0_0263451 mx0_0245361 mx0_0246351 mx0_0264351 mx0_0245631 mx0_0246531 mx0_0264531 mx0_0623451 mx0_0624351 mx0_0624531 mx0_6012345 mx0_6012435 mx0_6012453 mx0_6021345 mx0_6021435 mx0_6021453 mx0_6023145 mx0_6024135 mx0_6024153 mx0_6023415 mx0_6024315 mx0_6024513 mx0_6023451 mx0_6024351 mx0_6024531`

366 sensor samples across the job, median 930.0 MHz, median 309.1 W, maximum 69.0 °C, mask 0x4. The common check value was `fa7c31d1db07c901`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 964.56 | 57.74 | 3.30 | +0.000 | 0.000 |
| 1 | mx0_0123456 | 970.92 | 58.12 | 3.05 | +0.234 | 0.325 |
| 1 | mx0_0123465 | 957.63 | 57.33 | 3.33 | -0.498 | 0.213 |
| 1 | mx0_0123645 | 967.42 | 57.91 | 3.30 | -0.182 | 0.562 |
| 1 | mx0_0124356 | 975.58 | 58.40 | 2.79 | +0.764 | 0.422 |
| 1 | mx0_0124365 | 967.71 | 57.93 | 2.09 | +0.334 | 0.237 |
| 1 | mx0_0126345 | 971.03 | 58.13 | 3.28 | +0.150 | 0.203 |
| 1 | mx0_0124536 | 965.60 | 57.80 | 3.31 | +0.046 | 0.365 |
| 1 | mx0_0124635 | 957.37 | 57.31 | 3.33 | -0.581 | 0.139 |
| 1 | mx0_0126435 | 948.33 | 56.77 | 3.34 | -0.827 | 0.789 |
| 1 | mx0_0124563 | 968.34 | 57.97 | 3.29 | +0.163 | 0.145 |
| 1 | mx0_0124653 | 967.05 | 57.89 | 2.82 | +0.150 | 0.196 |
| 1 | mx0_0126453 | 961.22 | 57.54 | 3.32 | -0.072 | 0.498 |
| 1 | mx0_0162345 | 970.66 | 58.11 | 3.28 | -0.041 | 0.481 |
| 1 | mx0_0162435 | 957.46 | 57.32 | 3.34 | -0.599 | 0.288 |
| 1 | mx0_0162453 | 965.36 | 57.79 | 3.29 | -0.091 | 0.076 |
| 1 | mx0_0213456 | 957.91 | 57.34 | 3.21 | -0.384 | 0.583 |
| 1 | mx0_0213465 | 956.21 | 57.24 | 3.34 | -0.508 | 0.532 |
| 1 | mx0_0213645 | 959.81 | 57.46 | 2.85 | -0.378 | 0.461 |
| 1 | mx0_0214356 | 954.49 | 57.14 | 3.33 | -0.576 | 0.175 |
| 1 | mx0_0214365 | 962.58 | 57.62 | 3.29 | -0.332 | 0.597 |
| 1 | mx0_0216345 | 975.04 | 58.37 | 2.13 | +0.634 | 0.331 |
| 1 | mx0_0214536 | 965.88 | 57.82 | 2.76 | +0.022 | 0.625 |
| 1 | mx0_0214635 | 966.64 | 57.87 | 3.29 | -0.067 | 0.185 |
| 1 | mx0_0216435 | 960.89 | 57.52 | 3.30 | -0.154 | 0.544 |
| 1 | mx0_0214563 | 960.63 | 57.51 | 3.33 | -0.381 | 0.085 |
| 1 | mx0_0214653 | 944.80 | 56.56 | 4.52 | -1.527 | 0.487 |
| 1 | mx0_0216453 | 969.33 | 58.03 | 3.31 | +0.098 | 0.274 |
| 1 | mx0_0612345 | 963.84 | 57.70 | 3.31 | -0.312 | 0.234 |
| 1 | mx0_0612435 | 956.34 | 57.25 | 3.32 | -0.586 | 0.388 |
| 1 | mx0_0612453 | 955.95 | 57.23 | 3.34 | -0.560 | 0.410 |
| 1 | mx0_0231456 | 972.03 | 58.19 | 3.28 | +0.474 | 0.424 |
| 1 | mx0_0231465 | 959.09 | 57.41 | 3.30 | -0.504 | 0.260 |
| 1 | mx0_0231645 | 967.33 | 57.91 | 2.10 | +0.288 | 0.513 |
| 1 | mx0_0241356 | 964.75 | 57.75 | 3.28 | -0.172 | 0.313 |
| 1 | mx0_0241365 | 970.90 | 58.12 | 3.28 | +0.362 | 0.298 |
| 1 | mx0_0261345 | 955.20 | 57.18 | 3.33 | -0.658 | 0.214 |
| 1 | mx0_0241536 | 960.00 | 57.47 | 3.34 | -0.415 | 0.497 |
| 1 | mx0_0241635 | 953.27 | 57.06 | 3.32 | -0.863 | 0.544 |
| 1 | mx0_0261435 | 961.01 | 57.53 | 3.31 | -0.312 | 0.340 |
| 1 | mx0_0241563 | 959.85 | 57.46 | 3.29 | -0.389 | 0.553 |
| 1 | mx0_0241653 | 964.24 | 57.72 | 3.04 | -0.060 | 0.306 |
| 1 | mx0_0261453 | 966.32 | 57.85 | 1.88 | +0.303 | 0.114 |
| 1 | mx0_0621345 | 955.99 | 57.23 | 3.29 | -0.560 | 0.734 |
| 1 | mx0_0621435 | 965.32 | 57.79 | 3.29 | -0.184 | 0.530 |
| 1 | mx0_0621453 | 965.44 | 57.79 | 2.68 | +0.082 | 0.471 |
| 1 | mx0_0234156 | 964.64 | 57.75 | 2.69 | -0.031 | 0.067 |
| 1 | mx0_0234165 | 962.61 | 57.62 | 3.31 | -0.335 | 0.101 |
| 1 | mx0_0236145 | 956.74 | 57.27 | 3.32 | -0.518 | 0.319 |
| 1 | mx0_0243156 | 958.49 | 57.38 | 3.29 | -0.636 | 0.321 |
| 1 | mx0_0243165 | 963.45 | 57.67 | 3.31 | -0.290 | 0.089 |
| 1 | mx0_0263145 | 970.93 | 58.12 | 3.27 | +0.214 | 0.447 |
| 1 | mx0_0245136 | 956.45 | 57.26 | 3.32 | -0.455 | 0.549 |
| 1 | mx0_0246135 | 953.37 | 57.07 | 3.34 | -0.810 | 0.098 |
| 1 | mx0_0264135 | 959.55 | 57.44 | 3.34 | -0.437 | 0.091 |
| 1 | mx0_0245163 | 964.68 | 57.75 | 2.39 | +0.069 | 0.483 |
| 1 | mx0_0246153 | 975.38 | 58.39 | 3.27 | +0.487 | 0.460 |
| 1 | mx0_0264153 | 962.94 | 57.64 | 3.31 | -0.205 | 0.217 |
| 1 | mx0_0623145 | 963.89 | 57.70 | 3.25 | -0.177 | 0.197 |
| 1 | mx0_0624135 | 967.24 | 57.90 | 1.83 | +0.370 | 0.344 |
| 1 | mx0_0624153 | 965.57 | 57.80 | 3.29 | -0.145 | 0.438 |
| 1 | mx0_0234516 | 970.21 | 58.08 | 3.31 | +0.213 | 0.320 |
| 1 | mx0_0234615 | 964.51 | 57.74 | 3.53 | -0.287 | 0.283 |
| 1 | mx0_0236415 | 958.91 | 57.40 | 3.32 | -0.312 | 0.196 |
| 1 | mx0_0243516 | 964.23 | 57.72 | 3.30 | -0.157 | 0.747 |
| 1 | mx0_0243615 | 965.51 | 57.80 | 3.32 | -0.229 | 0.158 |
| 1 | mx0_0263415 | 958.22 | 57.36 | 3.24 | -0.542 | 0.248 |
| 1 | mx0_0245316 | 953.40 | 57.07 | 3.33 | -0.939 | 0.347 |
| 1 | mx0_0246315 | 953.45 | 57.08 | 3.36 | -0.537 | 0.232 |
| 1 | mx0_0264315 | 969.05 | 58.01 | 1.93 | +0.488 | 0.247 |
| 1 | mx0_0245613 | 960.85 | 57.52 | 2.69 | -0.253 | 0.150 |
| 1 | mx0_0246513 | 975.41 | 58.39 | 3.27 | +0.663 | 0.358 |
| 1 | mx0_0264513 | 974.02 | 58.31 | 3.10 | +0.429 | 0.615 |
| 1 | mx0_0623415 | 957.22 | 57.30 | 3.33 | -0.563 | 0.228 |
| 1 | mx0_0624315 | 960.82 | 57.52 | 3.95 | -0.410 | 0.472 |
| 1 | mx0_0624513 | 973.43 | 58.27 | 1.50 | +0.708 | 0.248 |
| 1 | mx0_0234561 | 970.19 | 58.08 | 2.41 | +0.436 | 0.434 |
| 1 | mx0_0234651 | 967.32 | 57.91 | 3.31 | -0.072 | 0.637 |
| 1 | mx0_0236451 | 975.53 | 58.40 | 1.14 | +0.944 | 0.085 |
| 1 | mx0_0243561 | 975.45 | 58.39 | 1.53 | +0.879 | 0.207 |
| 1 | mx0_0243651 | 964.82 | 57.76 | 3.31 | -0.050 | 0.624 |
| 1 | mx0_0263451 | 968.61 | 57.98 | 2.33 | +0.204 | 0.232 |
| 1 | mx0_0245361 | 965.88 | 57.82 | 3.28 | -0.253 | 0.626 |
| 1 | mx0_0246351 | 975.38 | 58.39 | 3.27 | +0.361 | 0.306 |
| 1 | mx0_0264351 | 960.42 | 57.49 | 3.32 | -0.536 | 0.416 |
| 1 | mx0_0245631 | 964.84 | 57.76 | 3.32 | -0.133 | 0.465 |
| 1 | mx0_0246531 | 963.41 | 57.67 | 3.31 | -0.302 | 0.601 |
| 1 | mx0_0264531 | 956.36 | 57.25 | 3.31 | -0.543 | 0.149 |
| 1 | mx0_0623451 | 970.50 | 58.10 | 2.30 | +0.490 | 0.377 |
| 1 | mx0_0624351 | 966.59 | 57.86 | 3.29 | -0.124 | 0.758 |
| 1 | mx0_0624531 | 954.47 | 57.14 | 3.32 | -0.577 | 0.281 |
| 1 | mx0_6012345 | 959.89 | 57.46 | 3.07 | -0.181 | 0.170 |
| 1 | mx0_6012435 | 973.56 | 58.28 | 2.35 | +0.506 | 0.228 |
| 1 | mx0_6012453 | 962.98 | 57.65 | 3.30 | -0.188 | 0.447 |
| 1 | mx0_6021345 | 964.77 | 57.75 | 1.82 | +0.126 | 0.199 |
| 1 | mx0_6021435 | 958.15 | 57.36 | 3.32 | -0.611 | 0.172 |
| 1 | mx0_6021453 | 960.20 | 57.48 | 3.29 | -0.337 | 0.412 |
| 1 | mx0_6023145 | 965.83 | 57.82 | 3.30 | -0.068 | 0.725 |
| 1 | mx0_6024135 | 952.79 | 57.04 | 3.35 | -0.805 | 0.180 |
| 1 | mx0_6024153 | 952.31 | 57.01 | 3.35 | -0.752 | 0.095 |
| 1 | mx0_6023415 | 967.90 | 57.94 | 2.51 | +0.314 | 0.126 |
| 1 | mx0_6024315 | 958.89 | 57.40 | 3.31 | -0.628 | 0.496 |
| 1 | mx0_6024513 | 943.75 | 56.50 | 3.37 | -1.520 | 0.393 |
| 1 | mx0_6023451 | 948.78 | 56.80 | 1.85 | -1.310 | 0.359 |
| 1 | mx0_6024351 | 963.01 | 57.65 | 3.29 | -0.438 | 0.467 |
| 1 | mx0_6024531 | 956.42 | 57.25 | 3.34 | -0.658 | 0.076 |

Count a strip as split if its two readers are in different
sets predicted by the transfer test. Across pairings with
zero, two and four splits the mean rates were 963.47,
962.20 and 960.85 TOPS (9, 72 and 24 assignments). The
average difference between the extremes was only 0.27%.
In particular 0124563 gave +0.163%, while 0236451 led at
+0.944%. Both have zero splits. The latter was selected
out of 105 trials. It requires a separate confirmation.

### Assigning sets of four, 4 by 4

`RAND=6501 rd9 24 8 0 p5 mx1_0123456 mx1_4560123 mx1_4506123 mx1_4056123 mx1_0456123 mx1_4501623 mx1_4051623 mx1_0451623 mx1_4015623 mx1_0415623 mx1_0145623 mx1_4501263 mx1_4051263 mx1_0451263 mx1_4015263 mx1_0415263 mx1_0145263 mx1_4012563 mx1_0412563 mx1_0142563 mx1_0124563 mx1_4501236 mx1_4051236 mx1_0451236 mx1_4015236 mx1_0415236 mx1_0145236 mx1_4012536 mx1_0412536 mx1_0142536 mx1_0124536 mx1_4012356 mx1_0412356 mx1_0142356 mx1_0124356`

310 sensor samples across the job, median 915.0 MHz, median 309.03 W, maximum 70.0 °C, mask 0x4. The common check value was `667f9fb70a6312d1`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 951.59 | 56.96 | 1.71 | +0.000 | 0.000 |
| 1 | mx1_0123456 | 956.15 | 57.24 | 3.78 | +0.521 | 0.317 |
| 1 | mx1_4560123 | 952.65 | 57.03 | 2.93 | +0.129 | 0.198 |
| 1 | mx1_4506123 | 959.12 | 57.42 | 2.87 | +0.763 | 0.336 |
| 1 | mx1_4056123 | 958.67 | 57.39 | 2.39 | +0.978 | 0.254 |
| 1 | mx1_0456123 | 951.38 | 56.95 | 2.90 | +0.351 | 0.207 |
| 1 | mx1_4501623 | 954.34 | 57.13 | 3.76 | +0.588 | 0.340 |
| 1 | mx1_4051623 | 955.98 | 57.23 | 2.60 | +0.481 | 0.219 |
| 1 | mx1_0451623 | 955.73 | 57.21 | 3.22 | +0.805 | 0.159 |
| 1 | mx1_4015623 | 958.77 | 57.39 | 2.73 | +1.040 | 0.410 |
| 1 | mx1_0415623 | 960.04 | 57.47 | 1.80 | +0.950 | 0.183 |
| 1 | mx1_0145623 | 959.77 | 57.45 | 3.12 | +0.984 | 0.236 |
| 1 | mx1_4501263 | 956.44 | 57.25 | 2.15 | +0.502 | 0.133 |
| 1 | mx1_4051263 | 954.04 | 57.11 | 4.56 | +0.393 | 0.237 |
| 1 | mx1_0451263 | 962.40 | 57.61 | 3.32 | +1.268 | 0.439 |
| 1 | mx1_4015263 | 957.86 | 57.34 | 2.59 | +0.736 | 0.167 |
| 1 | mx1_0415263 | 964.75 | 57.75 | 3.62 | +1.371 | 0.542 |
| 1 | mx1_0145263 | 956.36 | 57.25 | 2.16 | +0.991 | 0.389 |
| 1 | mx1_4012563 | 960.34 | 57.49 | 2.92 | +0.919 | 0.405 |
| 1 | mx1_0412563 | 956.69 | 57.27 | 3.17 | +0.710 | 0.049 |
| 1 | mx1_0142563 | 955.41 | 57.19 | 2.62 | +0.404 | 0.244 |
| 1 | mx1_0124563 | 958.74 | 57.39 | 2.59 | +1.110 | 0.307 |
| 1 | mx1_4501236 | 951.26 | 56.94 | 3.63 | +0.401 | 0.210 |
| 1 | mx1_4051236 | 957.19 | 57.30 | 3.13 | +0.350 | 0.236 |
| 1 | mx1_0451236 | 960.99 | 57.53 | 3.50 | +1.301 | 0.439 |
| 1 | mx1_4015236 | 961.44 | 57.55 | 2.36 | +1.307 | 0.344 |
| 1 | mx1_0415236 | 955.92 | 57.22 | 2.07 | +0.402 | 0.295 |
| 1 | mx1_0145236 | 955.47 | 57.20 | 3.01 | +0.672 | 0.285 |
| 1 | mx1_4012536 | 959.02 | 57.41 | 2.29 | +0.622 | 0.140 |
| 1 | mx1_0412536 | 952.90 | 57.04 | 2.38 | +0.208 | 0.207 |
| 1 | mx1_0142536 | 961.72 | 57.57 | 1.74 | +1.188 | 0.287 |
| 1 | mx1_0124536 | 959.95 | 57.46 | 4.05 | +0.746 | 0.546 |
| 1 | mx1_4012356 | 954.78 | 57.16 | 2.31 | +0.578 | 0.363 |
| 1 | mx1_0412356 | 957.68 | 57.33 | 1.80 | +0.837 | 0.233 |
| 1 | mx1_0142356 | 958.73 | 57.39 | 2.38 | +0.749 | 0.326 |
| 1 | mx1_0124356 | 958.61 | 57.38 | 3.33 | +0.792 | 0.622 |

The 0124563 assignment placed all four readers of the first
strips on the predicted four clusters, for a mean rate of
961.65 TOPS. Assigning one, two or three of those four
elsewhere gave 959.15, 957.80 and 956.28, respectively
(12, 18 and 4 cases). The control was slower than in the
previous comparison. This group measured a 1.110% gain for
0124563 and 1.371% for 0415263. All 35 were ahead of p5 on
the point estimate. Check these choices with longer timings
together with the 2 by 8 results, using the same control and
a fresh set of data matrices.

### Instruction width in the hidden kernels

`rd9 36 10 0 p5 ni0 ni2 ni3 ni4 ni5 ni6 ni7`

267 sensor samples across the job, median 1020.0 MHz, median 308.42 W, maximum 71.0 °C, mask 0x4. The common check value was `8c7aa9b196a14b16`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 984.46 | 58.93 | 7.25 | +0.000 | 0.000 |
| 1 | ni0 | 936.31 | 56.05 | 9.21 | -4.880 | 1.148 |
| 1 | ni2 | 938.73 | 56.19 | 11.38 | -2.831 | 1.212 |
| 1 | ni3 | 936.83 | 56.08 | 8.65 | -3.566 | 0.193 |
| 1 | ni4 | 907.94 | 54.35 | 10.09 | -7.386 | 1.197 |
| 1 | ni5 | 900.96 | 53.93 | 11.25 | -7.539 | 1.723 |
| 1 | ni6 | 765.53 | 45.83 | 4.23 | -21.251 | 0.820 |
| 1 | ni7 | 780.20 | 46.70 | 5.08 | -20.067 | 0.916 |

`rd9 36 10 1 p5 ni0 ni2 ni3 ni4 ni5 ni6 ni7`

267 sensor samples across the job, median 1020.0 MHz, median 308.42 W, maximum 71.0 °C, mask 0x4. The common check value was `52b7e7a1a97bf344`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 1025.79 | 61.41 | 9.96 | +0.000 | 0.000 |
| 1 | ni0 | 972.88 | 58.24 | 9.06 | -5.233 | 1.125 |
| 1 | ni2 | 974.43 | 58.33 | 12.95 | -3.377 | 1.632 |
| 1 | ni3 | 985.04 | 58.97 | 12.51 | -3.565 | 0.214 |
| 1 | ni4 | 945.61 | 56.61 | 9.19 | -8.224 | 1.284 |
| 1 | ni5 | 925.54 | 55.40 | 13.01 | -8.389 | 1.982 |
| 1 | ni6 | 767.99 | 45.97 | 4.13 | -24.585 | 1.085 |
| 1 | ni7 | 776.60 | 46.49 | 3.36 | -23.289 | 1.099 |

The two tables cover the ordinary hidden layer and the
last hidden layer with the projection respectively.
Both were timed in one job so they share the telemetry.
The clock and spread changed substantially across widths.
Even the two-step N128 version with only 1,224 instructions
in the main ordinary kernel lost 2.831% in this test
(1,496 instructions in p5). The other N128 order lost
3.566%. Keep the original N256 in the worker.

### Holding placement fixed and changing K order

`RAND=93 rd9 19 8 0 p5 mx0_0124563 mx1_0124563 mx2_0124563_0_0 mx2_0124563_1_0 mx2_0124563_2_0 mx2_0124563_4_0 mx2_0124563_6_0 mx2_0124563_8_0 mx2_0124563_10_0 mx2_0124563_12_0 mx2_0124563_14_0 mx2_0124563_15_0 mx2_0124563_6_1 mx2_0124563_6_2 mx2_0124563_6_4 mx2_0124563_6_8 mx2_0124563_6_12 mx2_0124563_0_2 mx2_0124563_2_1 mx2_0124563_4_1 mx2_0124563_8_4 mx2_0124563_12_6 mx3_0124563_0_0 mx3_0124563_1_0 mx3_0124563_2_0 mx3_0124563_4_0 mx3_0124563_6_0 mx3_0124563_8_0 mx3_0124563_10_0 mx3_0124563_12_0 mx3_0124563_14_0 mx3_0124563_15_0 mx3_0124563_6_1 mx3_0124563_6_2 mx3_0124563_6_4 mx3_0124563_6_8 mx3_0124563_6_12 mx3_0124563_0_2 mx3_0124563_2_1 mx3_0124563_4_1 mx3_0124563_8_4 mx3_0124563_12_6 mx4_0124563_0_0 mx4_0124563_6_0 mx4_0124563_8_0 mx4_0124563_6_1 mx4_0124563_4_2 mx5_0124563_0_0 mx5_0124563_6_0 mx5_0124563_8_0 mx5_0124563_6_1 mx5_0124563_4_2`

362 sensor samples across the job, median 915.0 MHz, median 308.93 W, maximum 71.0 °C, mask 0x4. The common check value was `8bec7d4558fabd90`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 956.35 | 57.25 | 2.66 | +0.000 | 0.000 |
| 1 | mx0_0124563 | 953.27 | 57.06 | 3.86 | -0.253 | 0.375 |
| 1 | mx1_0124563 | 959.87 | 57.46 | 2.50 | +0.595 | 0.379 |
| 1 | mx2_0124563_0_0 | 961.56 | 57.56 | 3.25 | +0.468 | 0.154 |
| 1 | mx2_0124563_1_0 | 962.04 | 57.59 | 3.31 | +0.528 | 0.528 |
| 1 | mx2_0124563_2_0 | 952.21 | 57.00 | 3.35 | +0.292 | 0.244 |
| 1 | mx2_0124563_4_0 | 958.34 | 57.37 | 2.16 | +0.786 | 0.239 |
| 1 | mx2_0124563_6_0 | 955.96 | 57.23 | 2.19 | -0.017 | 0.085 |
| 1 | mx2_0124563_8_0 | 955.28 | 57.19 | 1.99 | -0.160 | 0.151 |
| 1 | mx2_0124563_10_0 | 962.30 | 57.61 | 3.40 | +0.484 | 0.297 |
| 1 | mx2_0124563_12_0 | 958.39 | 57.37 | 2.15 | +0.257 | 0.326 |
| 1 | mx2_0124563_14_0 | 956.43 | 57.25 | 2.72 | +0.114 | 0.344 |
| 1 | mx2_0124563_15_0 | 960.73 | 57.51 | 3.82 | +0.367 | 0.389 |
| 1 | mx2_0124563_6_1 | 959.47 | 57.44 | 3.28 | +0.474 | 0.448 |
| 1 | mx2_0124563_6_2 | 962.42 | 57.61 | 3.99 | +0.631 | 0.418 |
| 1 | mx2_0124563_6_4 | 962.46 | 57.62 | 5.25 | +0.707 | 0.504 |
| 1 | mx2_0124563_6_8 | 954.13 | 57.12 | 2.96 | +0.159 | 0.557 |
| 1 | mx2_0124563_6_12 | 965.98 | 57.83 | 2.38 | +0.982 | 0.409 |
| 1 | mx2_0124563_0_2 | 950.71 | 56.91 | 2.48 | -0.460 | 0.104 |
| 1 | mx2_0124563_2_1 | 957.47 | 57.32 | 3.57 | +0.327 | 0.220 |
| 1 | mx2_0124563_4_1 | 956.46 | 57.26 | 1.91 | +0.062 | 0.345 |
| 1 | mx2_0124563_8_4 | 964.27 | 57.72 | 2.79 | +0.502 | 0.185 |
| 1 | mx2_0124563_12_6 | 958.11 | 57.35 | 1.07 | +0.328 | 0.206 |
| 1 | mx3_0124563_0_0 | 965.51 | 57.80 | 2.79 | +0.826 | 0.250 |
| 1 | mx3_0124563_1_0 | 965.47 | 57.80 | 3.64 | +0.956 | 0.212 |
| 1 | mx3_0124563_2_0 | 962.16 | 57.60 | 3.33 | +0.525 | 0.620 |
| 1 | mx3_0124563_4_0 | 963.55 | 57.68 | 3.56 | +0.565 | 0.196 |
| 1 | mx3_0124563_6_0 | 966.84 | 57.88 | 2.27 | +1.085 | 0.421 |
| 1 | mx3_0124563_8_0 | 975.03 | 58.37 | 2.97 | +1.701 | 0.346 |
| 1 | mx3_0124563_10_0 | 962.61 | 57.62 | 3.25 | +0.567 | 0.244 |
| 1 | mx3_0124563_12_0 | 966.78 | 57.87 | 1.36 | +1.156 | 0.276 |
| 1 | mx3_0124563_14_0 | 963.21 | 57.66 | 1.92 | +0.719 | 0.508 |
| 1 | mx3_0124563_15_0 | 961.53 | 57.56 | 2.54 | +0.784 | 0.342 |
| 1 | mx3_0124563_6_1 | 963.44 | 57.67 | 3.04 | +0.658 | 0.403 |
| 1 | mx3_0124563_6_2 | 956.73 | 57.27 | 2.20 | +0.083 | 0.354 |
| 1 | mx3_0124563_6_4 | 954.14 | 57.12 | 3.09 | +0.173 | 0.271 |
| 1 | mx3_0124563_6_8 | 962.31 | 57.61 | 2.02 | +0.418 | 0.316 |
| 1 | mx3_0124563_6_12 | 953.09 | 57.05 | 2.65 | -0.144 | 0.298 |
| 1 | mx3_0124563_0_2 | 955.57 | 57.20 | 1.92 | -0.070 | 0.282 |
| 1 | mx3_0124563_2_1 | 962.16 | 57.60 | 3.11 | +0.519 | 0.354 |
| 1 | mx3_0124563_4_1 | 965.29 | 57.78 | 3.47 | +1.052 | 0.344 |
| 1 | mx3_0124563_8_4 | 953.92 | 57.10 | 2.47 | -0.052 | 0.053 |
| 1 | mx3_0124563_12_6 | 962.99 | 57.65 | 2.35 | +0.812 | 0.192 |
| 1 | mx4_0124563_0_0 | 944.75 | 56.55 | 2.53 | -1.098 | 0.523 |
| 1 | mx4_0124563_6_0 | 956.08 | 57.23 | 1.92 | +0.100 | 0.328 |
| 1 | mx4_0124563_8_0 | 952.79 | 57.04 | 2.05 | -0.478 | 0.195 |
| 1 | mx4_0124563_6_1 | 953.69 | 57.09 | 3.05 | -0.476 | 0.351 |
| 1 | mx4_0124563_4_2 | 949.72 | 56.85 | 1.81 | -0.578 | 0.348 |
| 1 | mx5_0124563_0_0 | 950.22 | 56.88 | 1.64 | -0.681 | 0.269 |
| 1 | mx5_0124563_6_0 | 953.15 | 57.06 | 1.43 | -0.461 | 0.186 |
| 1 | mx5_0124563_8_0 | 949.93 | 56.87 | 1.87 | -0.648 | 0.501 |
| 1 | mx5_0124563_6_1 | 946.64 | 56.67 | 4.13 | -0.834 | 0.301 |
| 1 | mx5_0124563_4_2 | 938.14 | 56.16 | 1.83 | -1.508 | 0.273 |

The highest mean difference was +1.701% for mx3_0124563_8_0.
The main 4 by 4 and middle 2 by 4 groups start on the same
panels as mx1_0124563. They differ in the first eight blocks
of the 1 by 2 launch, which now start at panel 16 instead of
24. Choosing the order at runtime also changes the arithmetic
in the setup. Normal activation priority lost throughput in
the equivalent case mx5_0124563_8_0.

`VERIFY=1 RAND=4202 timeout -k2 60 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd9 1 1 0 p5 mx0_0124563 mx1_0124563 ni0 ni2 ni4`

The memory checker reported zero errors and all outputs
matched on the additional input. For the repeat use 69
launches per sample over 14 rounds. Include the exploratory
leaders 0236451 for 2 by 8 and 0415263 for 4 by 4. For
both geometries include the predicted 0124563 assignment
and the two leading K settings from the first six rounds
of the previous test. Use the same order choices and
fresh randomly generated matrices for both ordinary and
projection tests.

### Repeat on ordinary and projection products

`RAND=310071 rd9 69 14 0 p5 mx0_0236451 mx0_0124563 mx1_0415263 mx1_0124563 mx1_0123456 mx2_0124563_6_4 mx3_0124563_8_0`

625 sensor samples across the job, median 930.0 MHz, median 308.95 W, maximum 71.0 °C, mask 0x4. The common check value was `63533ba8af98443d`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 948.23 | 56.76 | 2.38 | +0.000 | 0.000 |
| 1 | mx0_0236451 | 950.29 | 56.89 | 1.87 | +0.072 | 0.178 |
| 1 | mx0_0124563 | 951.42 | 56.95 | 2.05 | +0.256 | 0.125 |
| 1 | mx1_0415263 | 949.15 | 56.82 | 2.02 | +0.041 | 0.089 |
| 1 | mx1_0124563 | 954.28 | 57.13 | 1.63 | +0.349 | 0.099 |
| 1 | mx1_0123456 | 949.53 | 56.84 | 1.69 | -0.133 | 0.132 |
| 1 | mx2_0124563_6_4 | 949.94 | 56.87 | 2.43 | +0.135 | 0.117 |
| 1 | mx3_0124563_8_0 | 955.01 | 57.17 | 2.15 | +0.766 | 0.117 |

`RAND=310071 rd9 69 14 1 p5 mx0_0236451 mx0_0124563 mx1_0415263 mx1_0124563 mx1_0123456 mx2_0124563_6_4 mx3_0124563_8_0`

625 sensor samples across the job, median 930.0 MHz, median 308.95 W, maximum 71.0 °C, mask 0x4. The common check value was `ce198148e31f171f`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | p5 | 991.44 | 59.35 | 1.04 | +0.000 | 0.000 |
| 1 | mx0_0236451 | 997.99 | 59.74 | 1.29 | +0.589 | 0.078 |
| 1 | mx0_0124563 | 996.04 | 59.63 | 0.81 | +0.496 | 0.121 |
| 1 | mx1_0415263 | 985.54 | 59.00 | 1.81 | -0.595 | 0.088 |
| 1 | mx1_0124563 | 991.84 | 59.37 | 0.85 | +0.117 | 0.166 |
| 1 | mx1_0123456 | 985.62 | 59.00 | 1.21 | -0.503 | 0.067 |
| 1 | mx2_0124563_6_4 | 981.97 | 58.78 | 1.54 | -1.034 | 0.111 |
| 1 | mx3_0124563_8_0 | 998.07 | 59.75 | 1.39 | +0.787 | 0.109 |

The effects for the exploratory pairings 0236451 and
0415263 both fell below 0.1% for the ordinary product on
this repeat. The configured 4 by 4 placement 0124563
with aligned panel orders was first on both products,
+0.766% on the ordinary layer and +0.787% with projection.
Next compare it in the full worker with the buffered first
product. These isolated rates are insufficient to establish
an improvement in total worker time. The 310 W limit and
the difference in sustained temperature also make this a
poor predictor of an absolute ranked rate.

