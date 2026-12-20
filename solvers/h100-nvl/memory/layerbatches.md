# Running the opening pair on several grids before projection, 2026-12-19 UTC

## Hypothesis before editing

The public Yukon descriptions of layer batching by benbuschmann
(c69cf1ea-423d-42bc-94fa-9a949635e36b) and 0xChqrles
(8b4068ac-2fba-435d-b8b5-a8897484e57f) prompted a test with
our paired layers. Use those descriptions as motivation only.
Our worker keeps two 16 MiB weight matrices live in the opening,
then two different matrices for the projection. The full 64 MiB
will not fit into the 60 MiB target L2. Grouping by pair across
two or four complete grids can avoid up to one half or three
quarters of those refills if they were cold, up to 48 MiB per grid.
Even with no overlap the direct traffic saving at 3.9 TB/s
would be about 13 microseconds per grid, and the extra space for
live intermediates could hurt. A larger gain of 0.1 to 0.4%
would need an improvement in the first few visits of each new
launch or lower energy across the launch. Compare to the same
worker with sequential pairs, with the older independent products
as another control.

Start with x101s and the same four grids per host bundle, one
additional 792 MiB H2 buffer per extra resident grid. Leave
embedding input, partials and digest output at the original grid
offsets. Retain the single intermediate buffer for use within a
pair. Its three streams join before each new pair begins. Keep
the first grid with weight dependencies, every partial grid
and the portable path unchanged. Try forward and reverse order
for the projection launch. Full grids still write their own
locations in order of units, irrespective of launch order.
Check graph pointers, every unit of boundary test requests,
complete worker timings and the extra device allocation.

## Host model

pa114a and b use two slots. c and d use four. In b and d
project the stored group in reverse order. The physical buffer
is indexed by grid number modulo group size, the destination
for each graph by the full grid number. Every group is a
contiguous subsequence of at most the group size. The first
grid of a request containing weight dependencies still runs in
sequence. On unavailable storage the worker keeps one grid live.

An exhaustive host model covered sizes zero to 50,688, with
and without grouping enabled, with and without weight events,
for all four variants. On 811,024 cases it checked 278,796 groups and
1,571,300 sequential or partial grids, including all 456,220
grouped transfers from H2 to projection. No slot was overwritten
before use. Each read observed the expected grid and every
case produced the exact number of units.

## Compile and resource checks

Built the four complete workers as pa114a through d with
CUDA 13.4.92, sm_90a and the same optimization and line
information flags as x101s. The four builds used up to 168
registers. No reported spills or WGMMA serialization. The
disassembly for all 50 device functions in each matched x101s.
The change is confined to host scheduling and activation
storage.

## Test protocol

Compare the four batching variants, the six [projection
variants](paireddepthworker.md), x101s from e981753c and ready43
from 309ce9e3. As recorded in [startup](startup.md), ready43 uses
CUDA 12.8.93. All other workers in this comparison use CUDA
13.4.92. The compiled solvers, trial programs and measurement
files were staged outside the submitted source. Each worker uses
the normal public protocol. A request has one seed and starts
at an arbitrary unit. Check each of the 16 output bytes per unit
in order. Rebuilds and code variants use the common
`-O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr
-Xptxas=-v` options for nvcc and the standard include paths.
Check the executable hashes again on the device host.

Development tests only. Initial control on a stock 310 W H100
NVL, driver 595.112.07, Xeon Platinum 8452Y, CUDA 13.4.92, using
`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3
-u /workspace/mirror.py orig`. Both calls passed. Median
1,000.897 TOPS, 59.92% nominal peak, 0.534% spread, median
975 MHz and 308.50 W, 45 °C maximum, mask 0x4, maximum 1.7408
cores. The CPU supports AMX here. CPU suffix lengths can differ
between workers.

## Output comparisons

```
REPLAY=1 timeout -k3 333 python3 -u /workspace/scope/bounds35.py x101s ready43 pa114a pa114b pa114c pa114d dp115a dp115b dp115c dp115d dp115e dp115f
```

Use [the boundary cases](pairedworker.md), including 47 distinct
sizes, five overlapping ranges and a 4,194,304-unit
replay. Recreate the solver for each binary. Check the public
512-unit test before entering the loop. Compare whole outputs
with alternating reference order for all sizes and check the archived digest for
the replay. In a separate local process rebuild sampled units
using the Rust Model and the original seed and index.

All 12 builds passed. The 53 comparisons covered 47 seeds,
7,939,172 units and 127,026,752 output bytes per worker. Nine
cases ended at the domain limit. All 192 distinct sampled units
across 31 seeds matched the Rust reference. The highest
observed CPU use in the full-size replay was 1.7418 cores.

## Nsight Systems

Each of the seven workers used the same randomly sampled seed
and start index over 304,128 units in one new process. After
the READY line all 4,866,048 bytes matched, SHA-256
`7912e91b24da33746df3c186d7900cec4a085bcddc36af8611fdd842bab56cec`.
Use the following per worker on Nsight Systems 2025.1.1.

```
timeout -k3 35 nsys profile --cuda-graph-trace=node --sample=none --cpuctxsw=none --trace=cuda --export=sqlite --force-overwrite=true -o "$f" /workspace/bin/"$f" <request > "$f.raw" 2> "$f.stderr"
```

All times in microseconds on the 310 W NVL. Use all full grids
of the timed request. Mean total covers the first grid start
through the last end divided by grid count. Opening and projection
show median duration for each pair including its initial and
final launches. For ready43, divide at the start of the third
product. Gap is the remaining time per grid after subtracting
the two mean durations. The next three columns give median end
times relative to their main grids. Negative means earlier.
Max retry includes the longest retry or clearing kernel.

| Worker | Grids | Mean total | Opening | Projection | Gap | Opening side | Projection side | Four | Max retry |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ready43 | 23 | 24517.42 | 12729.59 | 12284.47 | 29.72 | – | – | – | – |
| x101s | 23 | 24351.99 | 12520.85 | 12140.62 | 33.11 | 0.74 | -33.25 | -153.22 | 2.69 |
| pa114c | 23 | 24190.84 | 12378.80 | 12001.32 | 35.51 | -0.70 | -34.88 | -154.69 | 3.68 |
| pa114d | 23 | 24533.44 | 12725.00 | 12309.06 | 26.82 | -1.31 | -35.46 | -158.43 | 4.42 |
| dp115c | 23 | 23995.48 | 12371.04 | 11959.17 | 43.72 | 0.70 | -19.65 | -85.66 | 4.48 |
| dp115d | 23 | 24074.42 | 12363.90 | 11956.76 | 30.23 | 0.70 | -21.06 | -110.82 | 4.54 |
| dp115f | 23 | 24129.13 | 12380.79 | 11960.85 | 30.17 | 0.70 | -24.13 | -143.46 | 6.56 |


All four-block runs finished early. Switching to the 2 by 2
configuration in dp115c reduced the margin from 153 to 86
microseconds. The side group of 16 also finished early in
every median. This differs from the [higher-clock
measurements](fastclock.md). The opening stayed within two
microseconds of its side group. The trace confirms short
recovery launches. It cannot resolve subpercent differences
between full workers.

## Full-worker measurements

Time from the request on stdin to receipt of the complete
output, using five matched pairs on ten independent requests.
Rotate the order by one per pair and reverse it for the second trial. Require
identical digests across each trial. The controls are x101s
and ready43. All rates are medians, with spread as range divided
by median. Report the mean percent change of the sums of paired
rates with standard error in percentage points. Wins count pairs
with a positive change. GPU sample interval 200 ms. Clock and
power are medians, temperature and CPU use are maxima and mask
is the bitwise OR. No CLI leaderboard scores are inferred.

### 310 W H100 NVL

```
REPS=5 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py x101s ready43 pa114a pa114b pa114c pa114d dp115a dp115b dp115c dp115d dp115e dp115f
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q115time | x101s | 10 | 1031.282 | 61.73 | 2.955 | 1031.25 | 308.07 | 60 | 0x4 | 1.6007 | +0.000 | 0.000 | 0/5 |
| q115time | ready43 | 10 | 1012.455 | 60.61 | 2.744 | 975.00 | 308.40 | 60 | 0x4 | 1.6114 | -1.615 | 0.153 | 0/5 |
| q115time | pa114a | 10 | 1038.842 | 62.19 | 3.880 | 1061.25 | 308.14 | 60 | 0x4 | 1.6148 | +0.475 | 0.161 | 5/5 |
| q115time | pa114b | 10 | 1033.068 | 61.84 | 2.503 | 1035.00 | 308.11 | 60 | 0x4 | 1.6047 | +0.078 | 0.256 | 3/5 |
| q115time | pa114c | 10 | 1034.064 | 61.90 | 2.125 | 1035.00 | 308.55 | 60 | 0x4 | 1.5998 | +0.174 | 0.252 | 4/5 |
| q115time | pa114d | 10 | 1038.237 | 62.15 | 2.959 | 1042.50 | 308.23 | 60 | 0x4 | 1.6066 | +0.522 | 0.417 | 4/5 |
| q115time | dp115a | 10 | 1034.664 | 61.94 | 3.147 | 1031.25 | 308.07 | 60 | 0x4 | 1.6192 | +0.085 | 0.224 | 2/5 |
| q115time | dp115b | 10 | 1028.753 | 61.58 | 2.512 | 1020.00 | 308.28 | 60 | 0x4 | 1.5980 | -0.508 | 0.325 | 1/5 |
| q115time | dp115c | 10 | 1023.901 | 61.29 | 2.976 | 1027.50 | 308.21 | 60 | 0x4 | 1.6036 | -0.245 | 0.233 | 2/5 |
| q115time | dp115d | 10 | 1027.879 | 61.53 | 3.588 | 1027.50 | 308.11 | 60 | 0x4 | 1.6023 | -0.224 | 0.139 | 1/5 |
| q115time | dp115e | 10 | 1025.665 | 61.40 | 2.829 | 1023.75 | 308.25 | 60 | 0x4 | 1.6036 | -0.323 | 0.145 | 0/5 |
| q115time | dp115f | 10 | 1028.530 | 61.57 | 3.235 | 1042.50 | 307.66 | 60 | 0x4 | 1.6035 | -0.097 | 0.320 | 2/5 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q115time | dp115c | ready43 | +1.393 | 0.224 | 5/5 | +0.551 | +1.857 |
| q115time | dp115d | ready43 | +1.415 | 0.204 | 5/5 | +0.831 | +1.840 |
| q115time | dp115e | ready43 | +1.314 | 0.154 | 5/5 | +0.724 | +1.596 |
| q115time | dp115f | ready43 | +1.543 | 0.245 | 5/5 | +1.005 | +2.331 |
| q115time | dp115b | dp115e | -0.187 | 0.215 | 2/5 | -0.925 | +0.392 |
| q115time | dp115a | dp115f | +0.186 | 0.360 | 3/5 | -0.919 | +1.028 |
| q115time | dp115c | dp115d | -0.022 | 0.154 | 2/5 | -0.367 | +0.380 |
| q115time | dp115e | dp115d | -0.099 | 0.118 | 1/5 | -0.296 | +0.355 |
| q115time | dp115f | dp115d | +0.126 | 0.230 | 4/5 | -0.646 | +0.775 |
| q115time | pa114b | pa114a | -0.394 | 0.336 | 1/5 | -1.363 | +0.618 |
| q115time | pa114d | pa114c | +0.346 | 0.196 | 4/5 | -0.238 | +0.826 |
| q115time | pa114c | pa114a | -0.299 | 0.292 | 2/5 | -0.979 | +0.501 |

pa114a improved on x101s in all five pairs, on average
0.475% with SE 0.161. The larger mean for pa114d depended on
the trial order, ending at 0.522% with SE 0.417. Projection
alone on c through f did not improve on x101s. The four-block
part finished well ahead in the trace and the higher-clock
benefit did not carry over on this allocation. Additional
comparisons at high and low clock speed are warranted.

### 700 W H100 80GB

Same binaries and protocol at 700 W, Xeon Platinum 8462Y+,
driver 595.112.07. Median of two control samples
1,663.635 TOPS (84.06% peak), 0.177% spread, median 1,612.5
MHz and 698.11 W, maximum 51 °C, mask 0x4, maximum 1.7392
CPU cores. The startup, AMX and output checks are the same
as at 310 W. No change to device settings during the complete
worker comparison.

```
REPS=5 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py x101s ready43 pa114a pa114b pa114c pa114d dp115a dp115b dp115c dp115d dp115e dp115f
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q116time | x101s | 10 | 1627.515 | 82.24 | 1.353 | 1605.00 | 698.41 | 61 | 0x4 | 1.6202 | +0.000 | 0.000 | 0/5 |
| q116time | ready43 | 10 | 1647.545 | 83.25 | 0.692 | 1590.00 | 698.05 | 61 | 0x4 | 1.6135 | +1.132 | 0.142 | 5/5 |
| q116time | pa114a | 10 | 1626.519 | 82.19 | 1.397 | 1593.75 | 697.64 | 61 | 0x4 | 1.6131 | -0.258 | 0.136 | 1/5 |
| q116time | pa114b | 10 | 1623.701 | 82.05 | 1.497 | 1601.25 | 697.07 | 61 | 0x4 | 1.6102 | -0.215 | 0.128 | 2/5 |
| q116time | pa114c | 10 | 1621.683 | 81.94 | 1.291 | 1605.00 | 697.66 | 61 | 0x4 | 1.6060 | -0.427 | 0.110 | 0/5 |
| q116time | pa114d | 10 | 1626.972 | 82.21 | 1.183 | 1590.00 | 697.81 | 61 | 0x4 | 1.6106 | -0.057 | 0.083 | 2/5 |
| q116time | dp115a | 10 | 1629.995 | 82.36 | 1.079 | 1593.75 | 698.00 | 62 | 0x4 | 1.6173 | +0.047 | 0.030 | 4/5 |
| q116time | dp115b | 10 | 1629.918 | 82.36 | 1.126 | 1601.25 | 697.47 | 61 | 0x4 | 1.6115 | +0.039 | 0.179 | 3/5 |
| q116time | dp115c | 10 | 1629.610 | 82.35 | 0.751 | 1601.25 | 698.46 | 61 | 0x4 | 1.6146 | +0.033 | 0.126 | 4/5 |
| q116time | dp115d | 10 | 1633.097 | 82.52 | 1.090 | 1605.00 | 698.21 | 61 | 0x4 | 1.6075 | +0.281 | 0.102 | 4/5 |
| q116time | dp115e | 10 | 1632.970 | 82.51 | 0.868 | 1593.75 | 698.50 | 61 | 0x4 | 1.6150 | +0.203 | 0.120 | 4/5 |
| q116time | dp115f | 10 | 1628.855 | 82.31 | 0.715 | 1601.25 | 698.15 | 61 | 0x4 | 1.6174 | +0.004 | 0.087 | 2/5 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q116time | dp115c | ready43 | -1.086 | 0.138 | 0/5 | -1.413 | -0.666 |
| q116time | dp115d | ready43 | -0.841 | 0.046 | 0/5 | -0.943 | -0.719 |
| q116time | dp115e | ready43 | -0.918 | 0.066 | 0/5 | -1.096 | -0.691 |
| q116time | dp115f | ready43 | -1.115 | 0.070 | 0/5 | -1.237 | -0.863 |
| q116time | dp115b | dp115e | -0.164 | 0.079 | 0/5 | -0.472 | -0.023 |
| q116time | dp115a | dp115f | +0.043 | 0.099 | 4/5 | -0.300 | +0.319 |
| q116time | dp115c | dp115d | -0.247 | 0.136 | 2/5 | -0.678 | +0.054 |
| q116time | dp115e | dp115d | -0.077 | 0.059 | 2/5 | -0.235 | +0.045 |
| q116time | dp115f | dp115d | -0.276 | 0.034 | 0/5 | -0.333 | -0.145 |
| q116time | pa114b | pa114a | +0.044 | 0.211 | 3/5 | -0.701 | +0.530 |
| q116time | pa114d | pa114c | +0.373 | 0.133 | 5/5 | +0.102 | +0.725 |
| q116time | pa114c | pa114a | -0.168 | 0.229 | 2/5 | -0.877 | +0.431 |

## Decision

The sign changed at the higher clock. Grouping by two lost
0.258% and 0.215%, and grouping by four lost 0.427% and 0.057%.
The last uses a reverse walk. In this experiment ready43 beat
x101s in all five pairs with a gain of 1.132% and SE 0.142.
This supports testing grouping with the original independent
layers as a separate experiment. At 310 W, check whether
the smaller gain persists on the larger
bundles. No change to production code on
this evidence.
