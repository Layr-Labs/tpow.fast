# Sharing the first and last grids across four products

## Rationale, 2026-12-18

The shortest paired schedule in partitions.md uses 198
iterations in its cooperative grid. Its main consumer obtains
392 row tiles from the ring and the extra consumer obtains
194. That is 586 out of 1,056 tiles. It also executes a
32-step grid of only the first product and a 26-step grid
of only the second. Apart from synchronization this repeats
the two weight refills for each of the four grids in a batch.

Try processing the four grids in one span of 4,224 tiles.
Start with 64 steps of the first product, producing 528
tiles. Run seven pairs of 132 steps each. The 64 producer
blocks write four tiles per step. The 48 dependent blocks
take three and the 20 independent blocks take five tiles
per four steps. Each phase uses 33 more tiles than it adds,
leaving 297 after phase seven. Those fit in 36 steps of
the second product. Use two ordinary end grids, of 32 and
4 steps, to keep the starting row of each even. The first
33 tiles from the initial grid are set aside for the 4 steps.

During each paired phase two pre-filled steps are needed
on each of the three dependent rows. Read these six rows
and the 165 independent ones in sequence starting at
33 + 171 times the phase number. Write 138 rows for future
phases starting at 528 + 138 times the phase. The first 130
iterations of the primary producer write two rows per step
into the primary ring. The first 65 even steps of the
other producer write pairs into the secondary ring. These
390 rows per phase bring the total passed through the ring
to 2,730 tiles, or 64.63%. The two batches still require
1,024 steps together. A 9.1 percentage point increase in the
share of intermediate data in the ring could save 0.4% on
the pair. Fewer changes in which products run on each
cluster could save another 0.3%.

Check every source, destination, multicast peer and reuse
decision. Model the effective address for every 128-channel
panel including the upper half of the new 3,321,888,768-byte
allocation. Verify ring slot re-use, forward and reverse
credits, and whether every ordinary row is available for
its independent reader before its phase starts. Keep
only the direct ranges, ring slots and counters live in
the intermediate buffer. Use fixed disjoint global
addresses for the column and phase coverage model.

`g++ -std=c++17 -O2 -Wall -Wextra -I "$src" teams8.cpp -o teams8 && ./teams8`

Passed 175 schedules, 23,654,400 output tiles and 378,470,400
transfer stages. The first device compilation needed a namespace
qualification on the count of steps in the last four-step grid.
Compare the same placement with 2/2, 3/2, 4/3 and 6/4 bands.
Try the previously useful phase settings and defer the slot
check. A cheaper block signal might also compensate for the
additional address calculations. The other narrow-ring tests
still need an up-to-date comparison with the same placement.

## Comparing only the weight transfers

The first choice of order from two noisy full pairs in
partitions.md was unreliable. Isolate the same input paths
without the multiply. A memory-limited transfer may separate
the orders even when frequency has not yet settled. Use the
two real 16 MiB weight sets in arithmetic order, test all
35 placements as in the direct pair, vary the number of
participants from each cluster and the column order and
include or omit the separate 20 blocks. Time by CUDA events.
If a transfer comparison takes less than 200 ms and its
winner is also the best assignment for the actual worker,
this could replace a longer trial on the disposable model.
For development only, compare the ranked list across three
sweeps and again after warm-up. Never read hardware topology
or external performance counters in a solver.

### Selecting an assignment with vector reads

Preliminary results with the TMA and load tests in weights8
selected order 0124563 on each of six runs on two adjacent
weight matrices and on all six with separate allocations.
These were for mode 48, which reads 16 bytes at a time with
ld.global.cg. Assign one column to each of 16 cluster ranks
for the test, with four complete copies of the first weights
and three plus the side blocks of the second. Recheck under
load. Use the same short test as an algorithm selection step
before warm-up on the disposable weight matrices of a worker.
The hoped-for saving on the previous host is about 1.5% on
full calls relative to the inaccurate selection in wp7t.
No device identifier, clock setting or runtime input test
is needed. Measure repeated order choice and correctness.

## Measurements

H100 NVL 310 W, Xeon Platinum 8452Y, driver 595.112.07,
CUDA 13.4.92, sm_90a and CUTLASS v3.9.2, 2026-12-18.
The same build commands, measurement procedures and tables
as in partitions.md apply. The fdb2f20 reference with the
development wait removed and AMX enabled passed its known
answers and ran at 1,043.935 and 1,061.546 TOPS. Median
1,052.741 TOPS, 63.02% of peak, 1.67% spread, median 1,035
MHz and 308.38 W, maximum 42 °C, mask 0x4, maximum 1.7411
cores. As in partitions.md, isolated comparisons use random
input matrices and exclude host and other worker costs.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 90 python3 -u /workspace/mirror.py orig
VERIFY=1 DIRECT=1 ORDER=0124563 RAND=912 timeout -k2 48 /workspace/scope/rd8 1 3 0 ref8 bund6 bund7 bn0 bn1 bn2 bn3 bn4 bn5 bn6 bn7 bn8 bn9 bn10 bn11 bn12 bn13 bn14 bn15
VERIFY=1 DIRECT=1 RAND=237 timeout -k2 45 /workspace/scope/rd7 1 2 0 pairctl pe0 pc0 v0123456 v4560123 v4506123 v4056123 v0456123 v4501623 v4051623 v0451623 v4015623 v0415623 v0145623 v4501263 v4051263 v0451263 v4015263 v0415263 v0145263 v4012563 v0412563 v0142563 v0124563 v4501236 v4051236 v0451236 v4015236 v0415236 v0145236 v4012536 v0412536 v0142536 v0124536 v4012356 v0412356 v0142356 v0124356
timeout -k3 62 /workspace/scope/weights8 6 6 913 0  > data
timeout -k3 62 /workspace/scope/weights8 6 5 12152 1  > data
VERIFY=1 DIRECT=1 ORDER=0124563 RAND=811294 timeout -k2 45 /workspace/scope/rd8 1 4 0 ref8 bund6 bund7 bn0 bn1 bn2 bn3 bn4 bn5 bn6 bn7 bn8 bn9 bn10 bn11 bn12 bn13 bn14 bn15
DIRECT=1 VERIFY=1 RAND=923 timeout -k2 44 compute-sanitizer --tool memcheck --launch-skip 0 --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd8 1 0 0 ref8 bund6 bund7 bn0 bn2 bn5 bn7 bn11
timeout -k3 62 /workspace/scope/weights8 35 6 74215 1 48 > data
```

All 19 variants of the four-grid comparison matched on the
entire result through three repeats, then four repeats with
a different random sequence. This test uses different
bias vectors for both products. The first run printed the
3,321,888,768-byte buffer length as a signed integer in the
status line. I corrected that format specifier and verified
that all memory allocations, byte counts and comparisons in
both builds were unsigned. The compute-sanitizer run reported
zero errors. The 38 assignments and controls in the older
two-product test also matched all bytes.

For the transfer comparison, mode 48 was the only one with
a consistently large separation and the same winner on
every sweep across both memory arrangements. The gap
between the lowest median and the next was 13.24% on
adjacent weights, 14.36% on separate allocations. The
first two groups tested 39 variants including the two
access paths. Mode 48 chose order 0124563 on all 12 sweeps.
Repeating just this variant 35 times chose 0124563 each
time. The sum of the median durations for the 35 orders
was 4.526 ms per sweep with a gap of 15.52%. Other tests
included early exits for one of every two or four ranks,
shifting K by cluster, one column per two ranks, optional
L2 priority and omitting the side grid. None of the other
38 tests reliably separated the same order on both
allocations. Without the side grid the two complementary
assignments are harder to distinguish.

`DIRECT=1 rd7 17 6 0 pairctl pe0 pc0 v0123456 v4560123 v4506123 v4056123 v0456123 v4501623 v4051623 v0451623 v4015623 v0415623 v0145623 v4501263 v4051263 v0451263 v4015263 v0415263 v0145263 v4012563 v0412563 v0142563 v0124563 v4501236 v4051236 v0451236 v4015236 v0415236 v0145236 v4012536 v0412536 v0142536 v0124536 v4012356 v0412356 v0142356 v0124356`

364 sensor samples, median 960.0 MHz, median 308.79 W, maximum 52.0 °C, mask 0x5.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 1026.79 | 61.47 | 2.98 | +0.000 | 0.000 |
| 1 | pe0 | 1026.14 | 61.43 | 2.18 | +0.122 | 0.225 |
| 1 | pc0 | 1030.67 | 61.70 | 2.75 | +0.616 | 0.571 |
| 1 | v0123456 | 991.45 | 59.35 | 1.88 | -3.661 | 0.244 |
| 1 | v4560123 | 974.74 | 58.35 | 2.26 | -4.794 | 0.347 |
| 1 | v4506123 | 962.27 | 57.60 | 2.76 | -6.049 | 0.457 |
| 1 | v4056123 | 957.97 | 57.35 | 2.36 | -6.393 | 0.146 |
| 1 | v0456123 | 964.32 | 57.73 | 2.16 | -5.863 | 0.811 |
| 1 | v4501623 | 959.31 | 57.43 | 2.33 | -6.242 | 0.477 |
| 1 | v4051623 | 965.20 | 57.78 | 2.44 | -5.774 | 0.201 |
| 1 | v0451623 | 962.17 | 57.60 | 1.89 | -6.134 | 0.285 |
| 1 | v4015623 | 993.33 | 59.46 | 1.29 | -3.036 | 0.382 |
| 1 | v0415623 | 1003.52 | 60.07 | 2.13 | -2.108 | 0.374 |
| 1 | v0145623 | 999.92 | 59.86 | 2.16 | -2.262 | 0.310 |
| 1 | v4501263 | 952.22 | 57.00 | 1.22 | -7.078 | 0.547 |
| 1 | v4051263 | 957.14 | 57.30 | 1.01 | -6.521 | 0.372 |
| 1 | v0451263 | 959.70 | 57.45 | 2.51 | -6.263 | 0.171 |
| 1 | v4015263 | 994.77 | 59.55 | 3.46 | -3.047 | 0.507 |
| 1 | v0415263 | 990.23 | 59.28 | 2.47 | -2.979 | 0.467 |
| 1 | v0145263 | 994.60 | 59.54 | 1.45 | -3.107 | 0.449 |
| 1 | v4012563 | 995.68 | 59.60 | 1.22 | -2.739 | 0.414 |
| 1 | v0412563 | 993.69 | 59.48 | 2.89 | -2.773 | 0.509 |
| 1 | v0142563 | 991.71 | 59.37 | 2.28 | -3.186 | 0.180 |
| 1 | v0124563 | 1030.97 | 61.72 | 2.68 | +0.825 | 0.166 |
| 1 | v4501236 | 978.03 | 58.55 | 3.41 | -4.911 | 0.570 |
| 1 | v4051236 | 974.42 | 58.33 | 2.05 | -4.893 | 0.146 |
| 1 | v0451236 | 972.60 | 58.22 | 2.31 | -4.986 | 0.473 |
| 1 | v4015236 | 962.91 | 57.64 | 1.62 | -6.140 | 0.413 |
| 1 | v0415236 | 961.54 | 57.56 | 1.43 | -6.263 | 0.233 |
| 1 | v0145236 | 964.33 | 57.73 | 1.46 | -5.735 | 0.343 |
| 1 | v4012536 | 967.40 | 57.91 | 2.22 | -5.752 | 0.278 |
| 1 | v0412536 | 973.08 | 58.25 | 4.19 | -5.148 | 0.095 |
| 1 | v0142536 | 957.81 | 57.34 | 1.66 | -6.251 | 0.444 |
| 1 | v0124536 | 990.32 | 59.28 | 1.94 | -3.397 | 0.403 |
| 1 | v4012356 | 961.28 | 57.54 | 2.22 | -5.922 | 0.066 |
| 1 | v0412356 | 964.10 | 57.71 | 1.26 | -6.010 | 0.236 |
| 1 | v0142356 | 959.44 | 57.43 | 2.50 | -6.281 | 0.280 |
| 1 | v0124356 | 990.73 | 59.31 | 0.92 | -3.455 | 0.459 |

The full pair confirmed order 0124563. Its direct timing
was 0.825% ahead of pairctl in this sample. No other order
in the scan beat the reference. All three of pc0, pe0
and v0124563 use this same assignment.

### Reducing starts and finishes

ref8 runs four ordinary pairs, bund6 and bund7 run pc0 and
pe0 four times with distinct packed bias vectors and a run
time order. bn0 runs the seven paired phases described above
with 2/2 bands. Changes relative to bn0 were

| Name | Parameters |
|---|---|
| bn0 | baseline |
| bn1 | D=3, E=2 |
| bn2 | D=4, E=3 |
| bn3 | D=6, E=4 |
| bn4 | warm=12 |
| bn5 | warm=14 |
| bn6 | sync=0 |
| bn7 | sync=2 |
| bn8 | early=128, bias=4 |
| bn9 | unroll=2 |
| bn10 | phase=0x0C00100Cu |
| bn11 | phase=0x04001800u |
| bn12 | phase=0x00000000u |
| bn13 | phase=0x0400180Cu |
| bn14 | ss=128 |
| bn15 | bias=4 |

`DIRECT=1 ORDER=0124563 rd8 8 10 0 ref8 bund6 bund7 bn0 bn1 bn2 bn3 bn4 bn5 bn6 bn7 bn8 bn9 bn10 bn11 bn12 bn13 bn14 bn15`

490 sensor samples, median 1050.0 MHz, median 308.33 W, maximum 54.0 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ref8 | 1026.13 | 61.43 | 1.64 | +0.000 | 0.000 |
| 1 | bund6 | 1035.26 | 61.97 | 2.03 | +0.704 | 0.205 |
| 1 | bund7 | 1037.57 | 62.11 | 1.47 | +0.729 | 0.214 |
| 1 | bn0 | 1036.70 | 62.06 | 1.84 | +0.778 | 0.200 |
| 1 | bn1 | 1031.46 | 61.75 | 1.15 | +0.521 | 0.114 |
| 1 | bn2 | 1031.73 | 61.76 | 1.80 | +0.535 | 0.164 |
| 1 | bn3 | 1031.79 | 61.77 | 1.83 | +0.516 | 0.142 |
| 1 | bn4 | 1033.24 | 61.85 | 1.27 | +0.659 | 0.062 |
| 1 | bn5 | 1032.44 | 61.80 | 1.49 | +0.656 | 0.115 |
| 1 | bn6 | 1034.17 | 61.91 | 1.49 | +0.711 | 0.133 |
| 1 | bn7 | 1035.14 | 61.97 | 0.88 | +0.896 | 0.040 |
| 1 | bn8 | 1033.19 | 61.85 | 1.65 | +0.693 | 0.166 |
| 1 | bn9 | 1031.36 | 61.74 | 1.07 | +0.506 | 0.049 |
| 1 | bn10 | 1033.92 | 61.89 | 1.25 | +0.765 | 0.030 |
| 1 | bn11 | 1036.62 | 62.05 | 1.68 | +1.048 | 0.135 |
| 1 | bn12 | 1034.53 | 61.93 | 1.33 | +0.744 | 0.150 |
| 1 | bn13 | 1034.10 | 61.90 | 1.95 | +0.681 | 0.052 |
| 1 | bn14 | 1033.92 | 61.89 | 1.03 | +0.723 | 0.080 |
| 1 | bn15 | 1032.51 | 61.81 | 1.85 | +0.681 | 0.102 |

`DIRECT=1 RAND=3912 ORDER=0124563 rd8 16 12 0 ref8 bund6 bund7 bn0 bn7 bn11 bn10`

417 sensor samples, median 1050.0 MHz, median 308.54 W, maximum 54.0 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | ref8 | 1028.38 | 61.56 | 0.48 | +0.000 | 0.000 |
| 1 | bund6 | 1037.27 | 62.09 | 0.27 | +0.822 | 0.025 |
| 1 | bund7 | 1034.07 | 61.90 | 0.38 | +0.544 | 0.036 |
| 1 | bn0 | 1036.58 | 62.05 | 0.39 | +0.770 | 0.020 |
| 1 | bn7 | 1037.10 | 62.08 | 0.44 | +0.794 | 0.054 |
| 1 | bn11 | 1036.69 | 62.06 | 0.26 | +0.766 | 0.045 |
| 1 | bn10 | 1036.39 | 62.04 | 0.37 | +0.787 | 0.040 |

The initial 1.048% improvement with bn11 shrank to
0.766% on the repeat. Repeating the short schedule
four times with bund6 gained 0.822% and was simpler.
Retain the per-grid approach. The changes above increased
the share of rows with bounded intermediate storage but
did not give the expected aggregate speedup.

### Worker with adaptive order

Test both of the previous schedules using mode 48. Run
a warm-up sweep and five timed sweeps, changing order
with a stride of 17 and a starting index advancing by 9.
Choose the lowest median. Use ordinary GPU events. Only
the development binaries print the predicted assignment
and the two fastest medians. Start workers one at a time
and wait for each READY. Otherwise overlapping selections
could affect the order.

wp6w uses the 257-step schedule with a longer initial
fill. wp7w uses 256 steps. Both use the direct first
product from entryoff. These comparisons remove the
pre-READY delay and AMX from all four workers, including
origoff at fdb2f20 and entryoff at b273646b. Both new
workers compiled with zero register spills and no C751
diagnostics. The paired kernel occupied 159 registers
for wp6w and 158 for wp7w.

```
set -euo pipefail
exec 9>/tmp/tpow-bench.lock; flock -x 9
ulimit -c 0
date -u
timeout -k3 40 python3 -u /workspace/scope/cmp8.py origoff entryoff wp6w wp7w
date -u
```

All four passed the known-answer test then matched all
bytes of 25 requests with 1,270,952 units per worker.
Four ranges ended at the maximum allowed bound. Both
adaptive workers chose assignment 0124563. Median time
to stage the weights was 0.1125 ms and 0.1129 ms. The
runner-up took 0.1240 ms and 0.1239 ms.

For each length use fresh inputs in paired forward and
reverse worker orders. The mean rate ratio is relative
to origoff. The standard error uses the ratios for each
forward and reverse pair taken together. See partitions.md
for the timing and sensor fields.

```
set -euo pipefail
exec 9>/tmp/tpow-bench.lock; flock -x 9
ulimit -c 0
date -u
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' /workspace/mirror.py >serial.py
REPS=4 UNITS=1267200 WARM=0 GATE=55 timeout -k2 172 python3 -u serial.py origoff entryoff wp6w wp7w
date -u
set -euo pipefail
exec 9>/tmp/tpow-bench.lock; flock -x 9
ulimit -c 0
date -u
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' /workspace/mirror.py >serial.py
REPS=2 UNITS=4194304 WARM=0 GATE=55 timeout -k2 121 python3 -u serial.py origoff entryoff wp7w
date -u
```

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q8timing | origoff | 8 | 1045.545 | 62.59 | 1.67 | 1050.0 | 308.55 | 53 | 0x4 | 0.0115 | +0.000 | 0.000 |
| q8timing | entryoff | 8 | 1043.342 | 62.46 | 2.45 | 1050.0 | 308.16 | 52 | 0x4 | 0.0116 | +0.302 | 0.320 |
| q8timing | wp6w | 8 | 1044.148 | 62.51 | 1.94 | 1080.0 | 308.18 | 52 | 0x4 | 0.0153 | +0.141 | 0.153 |
| q8timing | wp7w | 8 | 1046.678 | 62.66 | 2.71 | 1072.5 | 308.15 | 52 | 0x4 | 0.0189 | +0.281 | 0.282 |

All eight 1,267,200-unit requests agreed across workers.
Both adaptive workers selected 0124563. Median time was
0.1116/0.1242 ms and 0.1126/0.1239 ms for the top two
choices. Despite the isolated result wp6w was behind
both entryoff and wp7w in mean throughput. Take the
shorter wp7w schedule to the long test.

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q8long | origoff | 4 | 1034.869 | 61.95 | 1.09 | 1016.2 | 308.55 | 54 | 0x4 | 0.0091 | +0.000 | 0.000 |
| q8long | entryoff | 4 | 1034.927 | 61.95 | 0.72 | 1035.0 | 308.58 | 54 | 0x4 | 0.0137 | +0.264 | 0.259 |
| q8long | wp7w | 4 | 1032.520 | 61.81 | 0.81 | 1050.0 | 308.27 | 54 | 0x4 | 0.0136 | -0.005 | 0.155 |

All 16,777,216 units matched per worker. The two best
medians for the staging scan were 0.1119 and 0.1244 ms.
It again chose 0124563. This selected schedule needs
higher SM clocks to preserve the same throughput. It
keeps less intermediate data live but that saving is
small relative to the cost of the extra instructions
and synchronization. In particular the 0.8% gain in
the isolated test did not translate into a faster full
worker. Even on this card, which found the highest
isolated gain, the result was inconclusive against
origoff and slightly behind entryoff. Keep the existing
first product alone. Revisit this paired approach if
there is an independent improvement to the computation.

