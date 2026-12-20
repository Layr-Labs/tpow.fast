# Full worker with four-row multicast

## Plan before changes, 2026-12-18

In placement.md the three later products showed a
measurable improvement on top of b273646b. Repeat the
comparison with timing prints removed. The two full
paths now have the same compile-time switch, since
both were selected. Keep the panel assignment and
the sweep of the disposable weights. A comment records
the units of the packed fields. The file select_layout.cuh
uses one fixed table of 35 permutations, corresponding
to all ways to choose three clusters for the upper
strip. Retain the original path for partial grids.

For the next comparison add four-row groups to
the first product. Use the same assignment on all four
full products. The first six groups in the layout
compute the three regular pairs of rows. The last
contains the eight embedding blocks and the eight
readers of the additional bands. The upper octet that
supplies bands must determine its assignment by the
rank within its cluster, since it is no longer fixed at
global blocks 104 through 111. Keep the full set of
32 reader counts even for the 4 by 4 version.

The leading choice on the first input in firststrips.md
was rc1 at 0124563. Start with this version, including
the two-step loop unrolling and two prefetched bias pairs.
Expect 0.1 to 0.3% on top of the three changed products.
Keep the first product of b273646b if the full worker
or the repeated first-layer measurements do not support
the extra complexity.

## Keeping the original side code

For each executable, run `cuobjdump -sass "$f" >"$f.sha.sass"`
and compare the sequences of 64-bit instruction words for
each function. The transfer from mq16 to tq12 changed none
of the 31 instruction streams. Only feed_first and feed_side
differed in tf12. In particular, changing the first layer
loop unrolling and bias prefetch also affected the 20
independent tail blocks, where the registers fell from 158
to 154. The side has to finish at the same time as the
cooperative part. Keep the four-stage unroll and four bias
pairs on those 20 blocks in tg12 to test whether that caused
the inconsistent results in firststrips.md. Compare to the
otherwise identical tf12 and to tq12. A reduction in clock
pressure only on the main launch could be worth 0.1% over
the full worker if it costs less than that on the side.

All four development builds have no spills or C751.
The 166-register feed_first is identical between
tf12 and tg12. In tg12 only feed_first differs from
tq12. The other 30 instruction streams, including the
158-register feed_side, match individually.

For the next matched full comparison, rotate which
worker goes first and reverse the order on a second
independent set of inputs. Use 12 seconds of idle
before every timed request, plus the 55 °C starting
gate. Record the observed starting temperature.
The development workers have the same two overrides
as in placement.md. origoff is fdb2f20 and entryoff
is b273646b. Force portable clusters only for the
tq12p correctness control. All timings and frequency
measurements here are for development only.

### Coverage, dependencies and compilation

```sh
g++ -std=c++17 -Wall -Wextra -O3 -Itq12 placement.cpp -o check12 && ./check12
g++ -std=c++17 -Wall -Wextra -O3 -Itf12 -DQUAD=1 check11.cpp -o check12f && ./check12f
g++ -std=c++17 -Wall -Wextra -O3 -Itq12 ../check_ring.cpp -o check12r && ./check12r
g++ -std=c++17 -O3 -Wall -Wextra -Itg12 dag12.cpp -o dag12 && ./dag12
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "." -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -c tpow_solver.cu -o "../$n.o"
```

All four builds used identical schedule and layout selection
headers. tf12 and tg12 also used identical first product
headers. The placement check passed 584 cases and 89,161,728
transfer stages. The first-product model passed 840 cases
and 227,082,240 transfer stages. The separate check of the
unchanged first product passed 448 bands, 16,896 tiles and
128 step counts with and without projection. CUDA 12.8.93
object builds of tq12 and tg12 with unmodified startup and
AMX selection used 166 registers in feed_first. No spills
or ptxas C751. CUDA 13.4.92 was used for the development
binaries, with the same command as in placement.md.

The mixed first-layer dependency check uses an event for
each half-band produced by one block and an event for
finishing each iteration in a cluster of readers. Serialize
the tasks of each producer. A reader step depends on the
previous step in that cluster and both producer completions
for all its bands. Include both halves of all bands from
the following step as well, since the next read can be
issued before acknowledging the current one. For each
overwritten slot add dependencies from all readers of the
previous band that occupied the slot. This imposes the
conservative requirement that all the consumers of the
last half-band also be able to start the next read.
In particular, the first four groups can require four
different regular bands in total during the transition
to the next tile.

Each regular band has two sets of 16 readers or four
sets of eight, and each slow band has four visits of
eight. For every one of the 35 assignments the producer
loop starts from eight independent half-bands. Across
all assignments the model contained 65,100 events
and 373,065 distinct dependency edges. Topological
sorting exhausted the graph with maximum depth 276.
This checks for circular data dependencies under the
selected resident cooperative grid geometry. The
hardware tests still have to check the actual publication
and reads.

### Full comparison

The GPU was a 310 W NVIDIA H100 NVL with driver
595.112.13 on an EPYC 9454. All six workers, including
the original and the portable build, matched on every
byte of the 25 boundary cases including four reaching
the upper limit of 2^59. Each also passed the 512-unit
known-answer test. The cooldown applies to the long
timing cases only. All workers run the same sequence of
requests in the comparison tool, with no change to the
code path for a particular input.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 75 python3 -u /workspace/mirror.py orig
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' cmp7.py >cmp8.py
timeout -k3 80 python3 -u /workspace/scope/cmp8.py origoff entryoff tq12 tf12 tg12 tq12p
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' -e '/v,m=solve(b,seed,first,n)/i\        time.sleep(12);gate_temp=cool()' -e '/solve(bins\[0\],secrets.token_hex(32)/d' -e 's/67)):return$/67)):return t/' -e 's/m.update(tele(m));/m.update(tele(m));m[\x27gate_temp\x27]=gate_temp;/' -e '/^        cool()$/d' /workspace/mirror.py >cold.py
REPS=4 UNITS=4194304 WARM=0 GATE=55 timeout -k2 942 python3 -u cold.py origoff entryoff tq12 tf12 tg12
```

All 40 full requests completed with the same digest
for each independent input across all five workers.
That is 33,554,432 units per worker. The starting
temperature range was 48–54 °C. Means by worker were
51.25, 51.38, 51.38, 51.12, 51.38 °C in table order.
Clock and power are medians, CPU is the maximum worker
core estimate over timed requests. Speed is the median
of measured TOPS, change the ratio of sums versus the
first worker. Pair SE uses one estimate for each
forward and reverse pair, four in total.

| Job | Worker | Inputs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Change % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q12ctl | orig | 2 | 1009.071 | 60.41 | 0.41 | 990.0 | 308.67 | 52 | 0x4 | 0.0078 | +0.000 | 0.000 |
| q12c | origoff | 8 | 986.879 | 59.08 | 2.16 | 960.0 | 308.70 | 62 | 0x4 | 0.0087 | +0.000 | 0.000 |
| q12c | entryoff | 8 | 987.063 | 59.09 | 1.85 | 975.0 | 308.60 | 62 | 0x4 | 0.0087 | +0.262 | 0.055 |
| q12c | tq12 | 8 | 996.094 | 59.63 | 1.78 | 982.5 | 308.56 | 62 | 0x4 | 0.0099 | +0.882 | 0.081 |
| q12c | tf12 | 8 | 996.791 | 59.67 | 2.04 | 982.5 | 308.55 | 62 | 0x4 | 0.0088 | +0.967 | 0.023 |
| q12c | tg12 | 8 | 997.684 | 59.72 | 1.85 | 982.5 | 308.49 | 62 | 0x4 | 0.0089 | +1.049 | 0.031 |

Individual matched request ratios, with standard errors
using the eight independent seeds. The temperatures
and input order still correlate across requests.

| Worker | Reference | Wins | Mean % | SE | Range % |
|---|---|---:|---:|---:|---|
| tq12 | origoff | 8 | +0.883 | 0.084 | +0.538 to +1.269 |
| tf12 | origoff | 8 | +0.968 | 0.043 | +0.814 to +1.180 |
| tg12 | origoff | 8 | +1.050 | 0.049 | +0.776 to +1.194 |
| tg12 | entryoff | 8 | +0.785 | 0.103 | +0.429 to +1.402 |
| tg12 | tq12 | 7 | +0.165 | 0.067 | -0.074 to +0.571 |
| tg12 | tf12 | 7 | +0.081 | 0.028 | -0.078 to +0.165 |

Keep tg12 as the full-worker candidate. The improvement
over the initial source was positive on every input,
including both orders in each pair. The last change
over tq12 is much smaller. It also won seven times out
of eight against each alternative for the first layer.
Treat the 0.081% estimate against tf12 as a tie and
prefer the smaller change to the original side code.
The full runs are consistent with a benefit from the
four-row mapping in placement.md. These data come
from a different power limit than ranked scoring.
They do not establish an official promotion.

