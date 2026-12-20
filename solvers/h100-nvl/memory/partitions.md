# Assigning the two products to different clusters

## Motivation, 2026-12-18

The measurement for u0124563 in overlap.md changes the feasibility
of a cooperative pipeline. The earlier attempts required both
weight sets in most of the device at once. In the new test the
two independent products used separate groups of clusters.
They were 2.753% ahead of the single product on the same board,
with half the input or output storage restricted for each
product. This is prior to synchronization costs. Target a
1.5% improvement on layers 2 and 3 together. Keep the buffered
first product and final product independent of this test.

## Schedule

Use a normal 32-step first product to supply 264 row tiles.
This includes 250 inputs for the 20 side blocks of the next
operation, six to allow the consumers to start before the
producers, and eight to finish later. Next execute one
cooperative launch of 112 blocks. Clusters 0, 1, 2 and 6
execute 198 steps of layer 2, producing four row tiles per
step. Clusters 3, 4 and 5 execute 200 steps of layer 3 with
three row tiles per step. On the side, 20 blocks execute 200
steps of layer 3 with the 250 previously computed tiles.
No side block ever waits for a block from another launch.
The first two producing clusters always provide two adjacent
row tiles to the ring. The other two provide alternating
pairs of ring tiles and tiles for the final operation. The
final operation has 206 row tiles, enough for a 25-step grid.

The two layer totals in units of 192 by 4,096 are
264 + 4*198 = 1,056 and 250 + 3*200 + 206 = 1,056.
The total number of steps is 257 versus 256. This costs
one extra step if all groups progress at the same speed.

### Host validation and compiler

`g++ -std=c++17 -O2 -Wall -I "$src" teams6.cpp -o teams6 && ./teams6`

At 2026-12-18 the host enumeration covered 46 schedules
(15 ring-depth choices for each of three treatments of the
last group, plus the old cluster order). It used the real
tile, transfer and placement helpers. It checked the source
and destination of 1,554,432 output tiles, 24,870,912
transfer steps, phase, weight reuse, bias banks, activation
addresses, reader counts, publication counts and reuse
distance. A row is consumed only after all 32 blocks have
published it. Overwriting a ring slot requires 32 read
acknowledgments. A complete row is two tiles for the main
groups. The 16-block group that covers the other rows in
two iterations returns 16 acknowledgments in each.

The main question is the cost of each producer first having
to wait for all its groups to finish. pa0 publishes separately
from each warpgroup. pa3 waits for all 384 threads. pa6 signals
from each warp. These need 96, 32 and 384 publications per
band respectively. pa1 toggles the two column halves on every
visit instead of reversing order on each new band. pa2
uses a single 16-way activation multicast in the last cluster,
saving the switch of weight columns at the cost of private
weight reads. pa4 moves register resets to the end and omits
the early bias reads. pa5 uses a register move on the
iteration index and two-step unrolling. With CUDA 13.4.92,
pa2 had 132 bytes of spills and 128 bytes of reloads. Skip
it and check if rolling, unrolling or delaying the register
resets can remove those spills. pa0, pa1, pa3, pa4, pa5 and
pa6 had neither spills nor extra compiler-inserted waits.

Also compare three to eight primary ring bands and two to
four secondary bands. Excess slots may exceed cache capacity
while too few could stall one of the groups. Try normal and
high priority reads of ring data, alternate K starting panels,
posting the reader signal after the epilogue, and different
polling intervals. A gain of 0.5% for any one of these changes
would matter. Hold all the output words to the same values
as a control pair with the 12-panel rotation.

The separate rd6 test compares every 32-bit word of the
792 MiB result buffer to the reference, starting the
intermediate buffers from different values. Compare direct
launch against a single captured graph. Earlier graph
serialization could otherwise hide an improvement.

### Post after the next multiply has been issued

In the first timing sample the control pair took about 49,750
cycles per tile in the original loop. For pa4 the first
producer and consumer groups each took just over 51,100 cycles.
There is insufficient headroom if both pay for a barrier in
the epilogue. Instead, publish each 384-row band once all
threads have entered their next multiply. Insert a block
barrier after committing the first or second step, while the
tensor core is still working. All producer warps have issued
their previous global stores. The last iteration still
publishes immediately after the epilogue. Require three or
more slots on each path to avoid a circular wait. Compare
per-block and per-cluster publication. Target 500 cycles at
the turn. Also check the polling cost when the consumer is
waiting for a band to be filled.

### Test conditions and validation

H100 NVL at the provider's 310 W limit, Xeon 8452Y, driver
595.112.07, CUDA 13.4.92, sm_90a, CUTLASS v3.9.2. The reference
full worker from fdb2f20 with AMX enabled passed its 512 cases.
`REPS=1 UNITS=4194304 WARM=0 GATE=55 python3 -u /workspace/mirror.py orig`
measured 981.603 and 982.533 TOPS, median 975 MHz and 307.82 W,
maximum 47 °C, throttle mask 0x4, maximum 1.744 CPU cores.

The following isolated measurements omit CPU work. Each
rd6 run begins with a comparison against the same reference
on the entire 830,472,192 byte output. VERIFY repeats it
with the inputs and prior contents changed. The following
commands ran on the same board.

```
VERIFY=1 DIRECT=1 RAND=123 timeout -k2 45 /workspace/scope/rd6 1 3 0 pairctl pa0 pa1 pa3 pa4 pa5 pa6 pb1 pb2 pb3 pb4 pb5 pb6 pb7
VERIFY=1 RAND=473 timeout -k2 60 /workspace/scope/rd6 1 4 0 pairctl pa0 pa1 pa3 pa4 pa5 pa6 pb1 pb2 pb3 pb4 pb5 pb6 pb7
DIRECT=1 VERIFY=1 RAND=923 timeout -k2 85 compute-sanitizer --tool memcheck --launch-skip 0 --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd6 1 0 0 pairctl pa0 pb1
VERIFY=1 DIRECT=1 RAND=184 timeout -k2 80 /workspace/scope/rd6 1 3 0 pairctl pa4 pc0 pc1 pc2 pc3 pc4 pc5 pc6 pc7 pc8 pc9 pc10 pc11 pc12 pc13 pc14 pc15 pc16 pc17 pc18 pc19 pc20 pc21 pc22 pc23
VERIFY=1 DIRECT=1 RAND=912 timeout -k2 48 /workspace/scope/rd6 1 3 0 pairctl pa4 pd0 pd1 pd2 pd3 pd4 pd5 pd6 pd7 pd8 pd9 pd10 pd11 pd12 pd13 pd14 pd15
VERIFY=1 DIRECT=1 RAND=912 timeout -k2 22 /workspace/scope/rd6 1 3 0 pairctl pc0 pd0 pd1 pd2 pd3 pd6 pd7 pd8 pd9 pd10 pd11 pd12 pd13 pd14
DIRECT=1 timeout -k2 73 /workspace/scope/clk6 47 0 0 pairctl t60 t61 t62 t63 t64 t65 t66 t67
 timeout -k2 73 /workspace/scope/clk6 25 0 0 pairctl t60 t61 t62 t63 t64 t65 t66 t67
```

All 14 modules in the first two comparisons matched on
all three direct repetitions and all four captured graph
repetitions. Memcheck found zero errors. All three checks of
the next 26 modules passed. In the next group pd4 timed out
at 48 seconds after the direct comparisons passed through
pd3. A barrier on the odd stage depends on the issue warp,
which needs the even stage to be released by a warp group
that is still waiting for the barrier. Exclude pd4, pd5 and
pd15 pending a full ordering analysis. All 15 in the
remaining group matched in the three direct repetitions.

### Timing by cluster

The clk6 version samples the device clock and global timer
at each loop entry. Compare the central step intervals for
groups A main, A extra, B main, B extra and 20 side blocks.
For t60 (pa4) the mean cycles were 51116, 50724, 51113,
50563 and 49682. For t65 (pc0) the corresponding numbers
were 51261, 50574, 51203, 50408 and 49671. The side blocks
started 4.3 microseconds after the main ones in that pc0
sample. With a graph the start difference was 0.9 us and
the main consumer took 52024 cycles per step. Check graph
costs outside of this loop too, in particular on the grids
at either end.

### Isolated results

Use two warmup rounds, timed CUDA events and shuffled orders
paired with their reverse. Report median TOPS, percent of
1,670.4 TOPS, range relative to the median, mean paired
percentage change and its standard error in percentage points.
All timed runs had the same initial hash 2cd68900a2d43d9f.

The default pa0 uses 4+3 bands, a 2 by 8 supplementary
consumer with the column order reversed on the second pair
of visits, and publication per warp group. pa1 always starts
in the low half. pa3 publishes per block, pa6 per warp. pa4
drops the early bias loads and resets the accumulators after
the epilogue. pa5 uses unroll 2 with an opaque iteration
index. pb1 through pb7 test 1 by 16 and unroll 2, starting
from the pa4 epilogue. Test block, warp and warp group
publication, the opaque index, and smaller ring sizes.

`DIRECT=1 rd6 31 8 0 pairctl pa0 pa1 pa3 pa4 pa5 pa6 pb1 pb2 pb3 pb4 pb5 pb6 pb7`

305 sensor samples, median 990.0 MHz, median 308.15 W, maximum 54.0 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 982.70 | 58.83 | 1.52 | +0.000 | 0.000 |
| 1 | pa0 | 982.23 | 58.80 | 1.07 | +0.050 | 0.163 |
| 1 | pa1 | 981.15 | 58.73 | 1.42 | +0.002 | 0.132 |
| 1 | pa3 | 983.33 | 58.86 | 2.11 | +0.157 | 0.397 |
| 1 | pa4 | 981.86 | 58.78 | 1.57 | +0.142 | 0.167 |
| 1 | pa5 | 974.39 | 58.33 | 1.94 | -0.837 | 0.088 |
| 1 | pa6 | 983.89 | 58.90 | 1.25 | +0.155 | 0.064 |
| 1 | pb1 | 977.99 | 58.54 | 2.27 | -0.363 | 0.135 |
| 1 | pb2 | 977.02 | 58.49 | 1.59 | -0.361 | 0.156 |
| 1 | pb3 | 981.07 | 58.73 | 1.94 | -0.118 | 0.159 |
| 1 | pb4 | 979.42 | 58.63 | 1.29 | -0.144 | 0.180 |
| 1 | pb5 | 979.48 | 58.63 | 1.18 | -0.261 | 0.090 |
| 1 | pb6 | 979.51 | 58.64 | 1.42 | -0.007 | 0.161 |
| 1 | pb7 | 979.64 | 58.64 | 1.57 | -0.276 | 0.096 |

Starting with pa4, pc0 through pc10 test band counts
(2,2), (3,2), (3,3), (4,2), (4,4), (5,3), (5,4), (6,3),
(6,4), (6,6), (8,4). pc11 and 12 use normal and evict-last
priority for the ring. pc13 and 14 delay reader release until
after the epilogue. pc15 and 16 use 32 and 128 ns polling
delays. pc17 and 18 move the producer wait to K steps 12
and 14. pc19 moves the producing groups together. pc20-23
change the four starting panels to 12/24/0/4, 0/24/0/4,
0/0/0/0, and 12/16/0/12.

`DIRECT=1 rd6 34 10 0 pairctl pa4 pc0 pc1 pc2 pc3 pc4 pc5 pc6 pc7 pc8 pc9 pc10 pc11 pc12 pc13 pc14 pc15 pc16 pc17 pc18 pc19 pc20 pc21 pc22 pc23`

738 sensor samples, median 1005.0 MHz, median 308.12 W, maximum 57.0 °C, mask 0x5.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 979.10 | 58.61 | 2.05 | +0.000 | 0.000 |
| 1 | pa4 | 986.79 | 59.07 | 1.15 | +0.675 | 0.158 |
| 1 | pc0 | 991.89 | 59.38 | 1.56 | +1.167 | 0.092 |
| 1 | pc1 | 986.92 | 59.08 | 2.10 | +0.754 | 0.101 |
| 1 | pc2 | 990.26 | 59.28 | 2.80 | +0.855 | 0.158 |
| 1 | pc3 | 983.38 | 58.87 | 1.15 | +0.450 | 0.256 |
| 1 | pc4 | 985.83 | 59.01 | 1.32 | +0.652 | 0.110 |
| 1 | pc5 | 984.92 | 58.96 | 1.12 | +0.573 | 0.137 |
| 1 | pc6 | 984.90 | 58.96 | 1.17 | +0.603 | 0.201 |
| 1 | pc7 | 983.55 | 58.88 | 0.99 | +0.434 | 0.243 |
| 1 | pc8 | 988.81 | 59.19 | 1.18 | +0.865 | 0.141 |
| 1 | pc9 | 985.28 | 58.98 | 1.43 | +0.761 | 0.083 |
| 1 | pc10 | 982.94 | 58.84 | 1.66 | +0.535 | 0.114 |
| 1 | pc11 | 985.69 | 59.01 | 1.76 | +0.503 | 0.138 |
| 1 | pc12 | 983.10 | 58.85 | 1.71 | +0.276 | 0.102 |
| 1 | pc13 | 982.98 | 58.84 | 0.95 | +0.449 | 0.117 |
| 1 | pc14 | 983.08 | 58.85 | 1.43 | +0.410 | 0.128 |
| 1 | pc15 | 985.34 | 58.98 | 1.15 | +0.677 | 0.177 |
| 1 | pc16 | 987.57 | 59.12 | 1.68 | +0.839 | 0.123 |
| 1 | pc17 | 986.20 | 59.04 | 1.18 | +0.727 | 0.263 |
| 1 | pc18 | 983.76 | 58.89 | 1.91 | +0.656 | 0.065 |
| 1 | pc19 | 938.34 | 56.17 | 1.23 | -4.358 | 0.090 |
| 1 | pc20 | 988.67 | 59.18 | 1.79 | +0.718 | 0.179 |
| 1 | pc21 | 989.26 | 59.22 | 1.92 | +0.972 | 0.083 |
| 1 | pc22 | 988.51 | 59.17 | 1.33 | +0.903 | 0.106 |
| 1 | pc23 | 990.37 | 59.29 | 1.25 | +1.026 | 0.186 |

With graph capture instead of direct launches,

`rd6 26 7 0 pairctl pa0 pa3 pa4 pb1 pc0 pc23 pc21`

138 sensor samples, median 1050.0 MHz, median 307.63 W, maximum 50.0 °C, mask 0x5.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 979.64 | 58.64 | 1.26 | +0.000 | 0.000 |
| 1 | pa0 | 940.81 | 56.32 | 0.88 | -4.013 | 0.102 |
| 1 | pa3 | 938.48 | 56.18 | 1.27 | -4.297 | 0.099 |
| 1 | pa4 | 938.48 | 56.18 | 2.07 | -4.184 | 0.187 |
| 1 | pb1 | 936.43 | 56.06 | 1.86 | -4.722 | 0.426 |
| 1 | pc0 | 950.56 | 56.90 | 1.31 | -2.959 | 0.179 |
| 1 | pc23 | 942.58 | 56.43 | 1.70 | -3.988 | 0.097 |
| 1 | pc21 | 942.11 | 56.40 | 2.01 | -3.838 | 0.182 |

The smallest pair of rings gave the best result, +1.167%
direct and -2.959% captured. Keep this launch sequence
outside a CUDA graph in further comparisons.

### Later publication

pd0 through pd3 publish the previous step at the next
step zero with one signal per block, cluster, warp group or
warp respectively. These use four and three ring slots and
unroll two. pd6 and pd7 move the publication inside step
zero. pd8 through pd10 use unroll four, and pd11 publishes
by cluster at the end of the epilogue. pd12 and pd13 use
six and four slots. pd14 uses three each.

`DIRECT=1 rd6 34 10 0 pairctl pc0 pd0 pd1 pd2 pd3 pd6 pd7 pd8 pd9 pd10 pd11 pd12 pd13 pd14`

431 sensor samples, median 975.0 MHz, median 308.23 W, maximum 56.0 °C, mask 0x5.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 980.14 | 58.67 | 1.28 | +0.000 | 0.000 |
| 1 | pc0 | 987.74 | 59.13 | 2.07 | +0.860 | 0.126 |
| 1 | pd0 | 970.20 | 58.08 | 1.82 | -1.046 | 0.110 |
| 1 | pd1 | 967.72 | 57.93 | 1.84 | -1.204 | 0.088 |
| 1 | pd2 | 970.20 | 58.08 | 2.85 | -1.053 | 0.121 |
| 1 | pd3 | 965.23 | 57.78 | 1.84 | -1.280 | 0.138 |
| 1 | pd6 | 978.10 | 58.55 | 2.32 | -0.196 | 0.211 |
| 1 | pd7 | 977.45 | 58.51 | 1.65 | -0.377 | 0.146 |
| 1 | pd8 | 970.26 | 58.08 | 3.09 | -0.981 | 0.177 |
| 1 | pd9 | 972.96 | 58.24 | 1.90 | -0.628 | 0.086 |
| 1 | pd10 | 972.83 | 58.24 | 1.87 | -0.642 | 0.097 |
| 1 | pd11 | 976.80 | 58.47 | 2.15 | -0.367 | 0.120 |
| 1 | pd12 | 970.03 | 58.07 | 1.74 | -0.994 | 0.156 |
| 1 | pd13 | 967.05 | 57.89 | 1.88 | -1.345 | 0.119 |
| 1 | pd14 | 975.89 | 58.42 | 2.43 | -0.419 | 0.115 |

All later publications regressed against pc0. pc0 repeated
at +0.860%, SE 0.126 points, in the second direct comparison.
Keep pc0 for further work. The memory check below reported
zero errors and all 93 direct comparisons using new inputs,
weights and biases matched across all 830,472,192 output bytes.
These are development comparisons with independent input and
output arrays. The pair uses one random bias vector for both
products. Check distinct biases in the full worker too.

```
DIRECT=1 VERIFY=1 RAND=923 timeout -k2 42 compute-sanitizer --tool memcheck --launch-skip 0 --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd6 1 0 0 pairctl pc0 pc13 pc16 pc19 pc23 pd0 pd1
VERIFY=1 DIRECT=1 RAND=46934 timeout -k2 27 /workspace/scope/rd6 1 93 0 pairctl pc0 pc23
```

## Moving eight rows to the final pass, 2026-12-18

In the first group the secondary producer and consumer
both finish a little earlier than the primary ones. The
side blocks can fit 200 steps within the 198-step main
interval. Keep the 32-step start and extend the last grid to
26 steps. It can cover 214 tiles instead of 206. Send the
last four primary and four extra rows to the end of the
contiguous range instead of passing them through ring slots.
The primary consumer now runs 198 steps and the extra one
196. Including 250 rows from the independent grid, that
makes 250 + 2*198 + 196 + 214 = 1056 rows. Both main
producers do 198 steps. Aim to save one step out of 257,
about 0.39% of the two products, reducing the live range
of concurrently used ring slots to four bands by default.

Test the previous epilogue, two to six slots, reordered K
starting panels, publication per block or per warp group,
and moving the producer wait between the fifth and fourteenth
K steps. Compare against both an ordinary complete pair and
pc0 on the same board. The assigned row numbers change in
both producer streams. Check the ring credits, column groups
and all saved panels with the host model before GPU tests.

`g++ -std=c++17 -O2 -Wall -Wextra -I "$src" teams7.cpp -o teams7 && ./teams7`

All 46 schedules, 1,554,432 output tiles and 24,870,912
transfer steps passed the revised host model. Counts per
active publication band in this model are 32 writers and 32
readers, counting blocks. For release per warp group there are
three hardware signals per writer in the kernel.

### Full worker with the two paired products

Add both paired schedules to separate copies of the buffered
first product. Keep the two 792 MiB global activation buffers.
Read the first product from buffer 1 and overwrite each row
only after the whole 384-row band has been consumed by layer
2. Use buffer 0 for the intermediate results and put both
counter arrays outside the bands in use, just as on layer
1. The input of every direct output in the side grid was
consumed in the fully completed initial grid. Gate ring
writes by the full count of readers. For each of these
readers the issuing thread signals only when the last
transfer is ready. Retain the graph only for the last
product when using either schedule. Partial grids, portable
clusters, and systems without the requisite cooperative
occupancy retain the previous route. Check fresh seeds against
the separate worker before performance tests. Target an
additional 0.45-0.65% on full requests. Measure a version
without the final captured graph too.

### Independent row publication

The main consumer currently waits for both rows of a band.
A 2 by 8 cluster multicasts activations along a row only.
On each of the two visits by the supplemental consumer, the
blocks at even ranks and odd ranks likewise read disjoint
rows. Use a separate signal for each, in both the forward
and return directions. This halves the number of additions
to the same word. Compare adjacent signals, separate cache
lines, and release at block or warp group scope. Target
200 fewer producer cycles per step or about 0.3% on the
two-layer test. Also test write-back instead of streaming
stores, as a 6 MiB ring might sustain dirty data in cache
under the new placement. These tests are separate from the
earlier 384-row rings and the single-product store tests.

### Stability across GPUs

Unlike the first host, the AMD host showed a fall in the
first comparison of complete workers. Test whether the best
cluster assignment changes. Use 35 assignments spanning
every choice of 3 consumer clusters among 7, with just the
cluster order as a launch parameter, and compare every result
to the original two products. The 4.875% gain seen in u0124563
could be dependent on the physical card. A new gain of at
least 3% could account for most of the discrepancy. Any final
selection must use actual computations on ordinary disposable
data, independent of the worker inputs.

### Comparing schedules during initialization

The solver contract allows selecting kernels in tpow_init on
a disposable model. If the full range of placements exceeds
several percent, try choosing a good placement with a short
comparison at startup. Run the same 35 schedules twice, once in
each direction, then repeat the best four. Use CUDA events for
these complete pairs of products after filling the input from
a dummy first layer. Keep the order fixed for the lifetime of
the worker. Record the timings for analysis in development
builds only. Aim to recover the same host-to-host variation
as the preceding change. Check startup time and whether this
would heat the card before considering it for a submission.

### Second device

Runpod H100 NVL at the provider's 310 W limit, AMD EPYC
9454 host, driver 595.112.13, same CUDA 13.4.92, sm_90a,
CUTLASS version and development commands. Existing worker
main.o and amx.o, nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo
--expt-relaxed-constexpr -Xptxas=-v and the same include
paths. Again omit unused cuBLAS libraries from the development
link and disable the initial wait. As in study.md, for the
comparisons disable optional AMX in these copies, although
this CPU would not take that path. No hardware settings
changed. The reference orig retains AMX detection. It
measured 987.539 and 989.564 TOPS after the 512-unit check.
The median was 988.552 TOPS, 59.18% peak, spread 0.20%,
median 960 MHz, 308.94 W, 53 °C maximum, mask 0x4 and
0.0076 cores maximum.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 90 python3 -u /workspace/mirror.py orig
VERIFY=1 DIRECT=1 RAND=572 timeout -k2 32 /workspace/scope/rd6 1 4 0 pairctl pc0 pe0 pe1 pe2 pe3 pe4 pe5 pe6 pe7 pe8 pe9 pe10 pe11 pe12 pe13 pe14 pe15 pe16 pe17 pe18 pe19 pe20 pe21 pe22 pe23
VERIFY=1 DIRECT=1 RAND=839 timeout -k2 32 /workspace/scope/rd6 1 4 0 pairctl pc0 pe0 pf0 pf1 pf2 pf3 pf4 pf5 pf6 pf7 pf8 pf9 pf10 pf11 pf12 pf13 pf14 pf15 pf16 pf17 pf18 pf19
DIRECT=1 VERIFY=1 RAND=923 timeout -k2 35 compute-sanitizer --tool memcheck --launch-skip 0 --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd6 1 0 0 pairctl pe0 pe8 pe10 pe12 pf0 pf3 pf9 pf12
timeout -k3 76 python3 -u /workspace/scope/cmp7.py origoff entryoff wp60 wp70 wp70ng
REPS=4 UNITS=1267200 WARM=1 GATE=55 timeout -k2 160 python3 -u /workspace/mirror.py origoff entryoff wp60 wp70 wp70ng
```

All 44 new paired tests, 24 variants of pe and 20 of pf,
passed all four repeats for each test in addition to the
initial comparison, checking all 830,472,192 output bytes
against pairctl. All compiled with zero spills and no extra
WGMMA waits. The pe labels here refer only to this pair
test and are independent of older embedding tests. Memcheck
reported zero errors for the nine modules checked.

wp60 is the full worker with pc0, wp70 uses the shorter
schedule pe0, and wp70ng disables the remaining graph in
wp70. The core kernels used 159, 158 and 158 registers, no
spills. All five workers passed the 512-unit case and the
separate test of 25 distinct requests, 1,270,952 units per
worker, covering sizes 1 through 202,753, with four requests
ending at the upper limit of 2^59. Checked exact output bytes
during the run and separately compared each length, seed,
first unit and digest of the complete result in the logs.

The multi-worker timing command hit its 160-second time
limit during the eighth timed input. The first six completed
both forward and reverse runs. Omit the seventh full input
and the partial eighth from the timing aggregation. This is
7,603,200 units per worker, in addition to a 253,440-unit
initial run. Every comparison passed. The columns follow the
worker convention in study.md.

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q7four | entryoff | 6 | 977.108 | 58.49 | 1.16 | 960.0 | 308.87 | 65 | 0x4 | 0.0108 | +0.192 | 0.110 |
| q7four | wp60 | 6 | 941.141 | 56.34 | 1.96 | 930.0 | 308.81 | 66 | 0x4 | 0.0103 | -3.793 | 0.241 |
| q7four | wp70 | 6 | 944.892 | 56.56 | 1.64 | 930.0 | 308.86 | 66 | 0x4 | 0.0104 | -3.340 | 0.182 |
| q7four | wp70ng | 6 | 941.975 | 56.39 | 1.61 | 945.0 | 308.71 | 66 | 0x4 | 0.0103 | -3.577 | 0.083 |
| q7four | origoff | 6 | 979.488 | 58.63 | 1.19 | 945.0 | 308.99 | 65 | 0x4 | 0.0107 | +0.000 | 0.000 |

All three fixed-order schedules lost more than 3% on this
card. entryoff gained 0.192% in this test. Differences
between the two schedule lengths were small compared to
the regression.

### Shorter schedule and timing settings

pe0 starts from pc0, with eight more tiles deferred.
pe1-4 set the primary and secondary band counts to 3/2,
3/3, 4/3 and 6/4. pe5 and pe6 signal per block and per
warp. pe7 uses the early resets and bias reads. pe8-10 use
the last, second and third phase settings of pc20-23,
respectively. pe11-14 wait for readers before step 5,
8, 12 and 14. pe15 sleeps 128 ns between polls. pe16 and
pe17 use unroll two, with signal per warp group or block.
pe18 changes accumulator reset placement, pe19 preloads four
bias pairs alone. pe20-23 use the prior 257-step schedule
with 0/24/0/4 or 12/16/0/12 phase, 128 ns polling or a
per-block signal.

`DIRECT=1 rd6 30 8 0 pairctl pc0 pe0 pe1 pe2 pe3 pe4 pe5 pe6 pe7 pe8 pe9 pe10 pe11 pe12 pe13 pe14 pe15 pe16 pe17 pe18 pe19 pe20 pe21 pe22 pe23`

598 sensor samples, median 855.0 MHz, median 309.43 W, maximum 69.0 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 957.20 | 57.30 | 0.45 | +0.000 | 0.000 |
| 1 | pc0 | 888.41 | 53.18 | 1.54 | -6.919 | 0.280 |
| 1 | pe0 | 889.30 | 53.24 | 0.97 | -7.031 | 0.164 |
| 1 | pe1 | 889.08 | 53.22 | 0.75 | -7.096 | 0.158 |
| 1 | pe2 | 885.16 | 52.99 | 0.97 | -7.522 | 0.122 |
| 1 | pe3 | 887.09 | 53.10 | 2.19 | -7.100 | 0.230 |
| 1 | pe4 | 888.30 | 53.18 | 1.22 | -7.183 | 0.182 |
| 1 | pe5 | 890.45 | 53.30 | 1.37 | -6.865 | 0.165 |
| 1 | pe6 | 889.62 | 53.25 | 0.83 | -7.055 | 0.141 |
| 1 | pe7 | 888.41 | 53.18 | 1.33 | -7.099 | 0.201 |
| 1 | pe8 | 891.04 | 53.34 | 1.07 | -6.874 | 0.158 |
| 1 | pe9 | 890.04 | 53.28 | 0.65 | -6.968 | 0.134 |
| 1 | pe10 | 891.43 | 53.36 | 0.62 | -6.890 | 0.115 |
| 1 | pe11 | 887.57 | 53.13 | 1.01 | -7.224 | 0.168 |
| 1 | pe12 | 888.85 | 53.21 | 0.70 | -7.088 | 0.124 |
| 1 | pe13 | 888.83 | 53.21 | 0.97 | -7.022 | 0.166 |
| 1 | pe14 | 888.95 | 53.21 | 0.86 | -7.200 | 0.088 |
| 1 | pe15 | 890.12 | 53.28 | 1.04 | -7.036 | 0.157 |
| 1 | pe16 | 886.02 | 53.04 | 1.26 | -7.318 | 0.221 |
| 1 | pe17 | 889.74 | 53.26 | 1.06 | -7.054 | 0.179 |
| 1 | pe18 | 889.59 | 53.25 | 0.80 | -7.076 | 0.116 |
| 1 | pe19 | 890.34 | 53.30 | 1.62 | -6.952 | 0.187 |
| 1 | pe20 | 889.44 | 53.24 | 1.36 | -7.043 | 0.160 |
| 1 | pe21 | 889.62 | 53.25 | 0.45 | -7.074 | 0.067 |
| 1 | pe22 | 890.31 | 53.30 | 0.83 | -6.962 | 0.112 |
| 1 | pe23 | 891.07 | 53.34 | 0.73 | -6.932 | 0.078 |

pc0 lost 6.919% on this card, in contrast with a 0.860%
to 1.167% gain on the previous card. The peak and mean
rates of the isolated pair support the overall loss seen in
the worker comparison. None of the adjustments fixed this.
The control and the 25 paired codes all matched the same
2cd68900a2d43d9f checksum.

### Alternative publication and stores

pf0-2 separate the rows using adjacent words, a 512-word
offset and two 64-byte halves of each 128-byte sector in
the control array. pf3-5 replace the warp group publication
of those with a block signal. pf6-9 use adjacent words
with waits at 12 and 14, unroll two or a 128 ns polling
delay. pf10-11 use the first two layouts on pc0. pf12-14
use write-back stores for the whole core, producers only
or the producer output range starting from row tile 450.
pf15-16 use the first two store policies with separate
row counters. pf17-19 try the same three stores as pf12-14
on the previous schedule.

`DIRECT=1 rd6 30 8 0 pairctl pc0 pe0 pf0 pf1 pf2 pf3 pf4 pf5 pf6 pf7 pf8 pf9 pf10 pf11 pf12 pf13 pf14 pf15 pf16 pf17 pf18 pf19`

532 sensor samples, median 840.0 MHz, median 309.45 W, maximum 69.0 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 955.39 | 57.19 | 0.65 | +0.000 | 0.000 |
| 1 | pc0 | 888.27 | 53.17 | 0.72 | -6.970 | 0.109 |
| 1 | pe0 | 885.76 | 53.02 | 0.88 | -7.250 | 0.090 |
| 1 | pf0 | 886.86 | 53.09 | 0.58 | -7.102 | 0.025 |
| 1 | pf1 | 887.43 | 53.12 | 0.64 | -7.061 | 0.084 |
| 1 | pf2 | 887.07 | 53.10 | 0.47 | -7.190 | 0.073 |
| 1 | pf3 | 887.53 | 53.13 | 0.56 | -7.044 | 0.075 |
| 1 | pf4 | 888.27 | 53.17 | 0.80 | -7.021 | 0.144 |
| 1 | pf5 | 886.87 | 53.09 | 0.59 | -7.107 | 0.080 |
| 1 | pf6 | 885.80 | 53.03 | 0.80 | -7.170 | 0.049 |
| 1 | pf7 | 884.77 | 52.96 | 1.05 | -7.310 | 0.192 |
| 1 | pf8 | 885.15 | 52.99 | 0.59 | -7.332 | 0.042 |
| 1 | pf9 | 887.71 | 53.14 | 0.88 | -7.071 | 0.038 |
| 1 | pf10 | 887.93 | 53.15 | 0.48 | -7.111 | 0.079 |
| 1 | pf11 | 888.23 | 53.17 | 1.14 | -7.053 | 0.128 |
| 1 | pf12 | 882.94 | 52.85 | 0.80 | -7.611 | 0.150 |
| 1 | pf13 | 884.23 | 52.93 | 0.31 | -7.492 | 0.036 |
| 1 | pf14 | 884.62 | 52.96 | 0.67 | -7.475 | 0.094 |
| 1 | pf15 | 881.33 | 52.76 | 0.53 | -7.732 | 0.061 |
| 1 | pf16 | 885.11 | 52.98 | 0.49 | -7.368 | 0.082 |
| 1 | pf17 | 882.55 | 52.83 | 0.47 | -7.619 | 0.095 |
| 1 | pf18 | 887.01 | 53.10 | 0.42 | -7.219 | 0.092 |
| 1 | pf19 | 884.91 | 52.97 | 1.04 | -7.348 | 0.080 |

No store or signal change with this assignment improved
on the control. Comparing the block placement with the
previous host, all 32 repetitions of the diagnostic in
overlap.md for each of the four cases gave the same
cluster minima. The sample of 112 SM numbers also matched.

During the initial unscored permutation trials on this host,
the v4012536 assignment stood out. Check that specific choice
in fixed workers independent of the runtime selection test.
Keep the earlier pc0 and pe0 schedules except for this one
parameter. Expect to remove most of the loss in q7four.

### All cluster combinations

```
VERIFY=1 DIRECT=1 RAND=1189 timeout -k2 46 /workspace/scope/rd7 1 3 0 pairctl pe0 pc0 v0123456 v4560123 v4506123 v4056123 v0456123 v4501623 v4051623 v0451623 v4015623 v0415623 v0145623 v4501263 v4051263 v0451263 v4015263 v0415263 v0145263 v4012563 v0412563 v0142563 v0124563 v4501236 v4051236 v0451236 v4015236 v0415236 v0145236 v4012536 v0412536 v0142536 v0124536 v4012356 v0412356 v0142356 v0124356
timeout -k3 76 python3 -u /workspace/scope/cmp7.py origoff wp6t wp7t
```

All 38 choices matched through three repeated comparisons of
each byte (initial hash e77d8d09537c87a3). In these tests the
v prefix uses the shorter schedule in pe0. The seven digits
specify the mapping of physical clusters to logical clusters.
0 and 1 produce primary bands, 2 and 3 produce extra and
deferred bands, 4 and 5 consume primary bands and 6 consumes
extra bands. Every digit appears once. wp6t and wp7t choose an
order for the longer and shorter schedules respectively in
initialization. Both passed the public check and all 25
requests, 1,270,952 units on each worker. The two workers
initialized concurrently for these correctness checks. Their
internal timings, around 30 milliseconds for the two products,
included contention with each other. Use sequential process
initialization for the timing comparison.

`DIRECT=1 rd7 19 6 0 pairctl pe0 pc0 v0123456 v4560123 v4506123 v4056123 v0456123 v4501623 v4051623 v0451623 v4015623 v0415623 v0145623 v4501263 v4051263 v0451263 v4015263 v0415263 v0145263 v4012563 v0412563 v0142563 v0124563 v4501236 v4051236 v0451236 v4015236 v0415236 v0145236 v4012536 v0412536 v0142536 v0124536 v4012356 v0412356 v0142356 v0124356`

435 sensor samples, median 900.0 MHz, median 309.26 W, maximum 69.0 °C, mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairctl | 955.71 | 57.21 | 0.77 | +0.000 | 0.000 |
| 1 | pe0 | 892.03 | 53.40 | 0.81 | -6.776 | 0.039 |
| 1 | pc0 | 889.71 | 53.26 | 0.95 | -7.061 | 0.071 |
| 1 | v0123456 | 929.86 | 55.66 | 1.06 | -2.865 | 0.231 |
| 1 | v4560123 | 928.52 | 55.58 | 0.94 | -2.936 | 0.191 |
| 1 | v4506123 | 930.88 | 55.72 | 0.77 | -2.745 | 0.189 |
| 1 | v4056123 | 928.14 | 55.56 | 1.07 | -3.023 | 0.149 |
| 1 | v0456123 | 908.85 | 54.41 | 1.76 | -5.043 | 0.142 |
| 1 | v4501623 | 931.71 | 55.77 | 0.81 | -2.546 | 0.160 |
| 1 | v4051623 | 928.83 | 55.60 | 1.37 | -2.820 | 0.309 |
| 1 | v0451623 | 890.65 | 53.32 | 1.51 | -6.845 | 0.108 |
| 1 | v4015623 | 931.49 | 55.76 | 0.82 | -2.812 | 0.079 |
| 1 | v0415623 | 892.78 | 53.44 | 1.13 | -6.680 | 0.261 |
| 1 | v0145623 | 892.75 | 53.44 | 1.00 | -6.771 | 0.196 |
| 1 | v4501263 | 901.48 | 53.96 | 0.68 | -5.747 | 0.109 |
| 1 | v4051263 | 897.95 | 53.75 | 0.79 | -6.115 | 0.195 |
| 1 | v0451263 | 907.79 | 54.34 | 0.89 | -5.287 | 0.161 |
| 1 | v4015263 | 898.58 | 53.79 | 1.82 | -6.072 | 0.184 |
| 1 | v0415263 | 907.32 | 54.31 | 0.80 | -5.098 | 0.132 |
| 1 | v0145263 | 908.13 | 54.36 | 1.27 | -5.182 | 0.069 |
| 1 | v4012563 | 919.18 | 55.02 | 2.02 | -3.894 | 0.145 |
| 1 | v0412563 | 892.04 | 53.40 | 0.95 | -6.850 | 0.050 |
| 1 | v0142563 | 887.10 | 53.10 | 1.13 | -7.221 | 0.189 |
| 1 | v0124563 | 889.46 | 53.25 | 1.91 | -7.089 | 0.298 |
| 1 | v4501236 | 931.58 | 55.77 | 2.09 | -2.608 | 0.247 |
| 1 | v4051236 | 934.03 | 55.91 | 0.99 | -2.306 | 0.009 |
| 1 | v0451236 | 929.20 | 55.62 | 1.33 | -3.054 | 0.265 |
| 1 | v4015236 | 930.28 | 55.69 | 1.69 | -2.873 | 0.238 |
| 1 | v0415236 | 924.46 | 55.34 | 1.68 | -3.367 | 0.271 |
| 1 | v0145236 | 928.13 | 55.56 | 1.07 | -3.136 | 0.033 |
| 1 | v4012536 | 954.92 | 57.16 | 2.00 | -0.267 | 0.141 |
| 1 | v0412536 | 921.56 | 55.17 | 1.57 | -3.705 | 0.248 |
| 1 | v0142536 | 925.86 | 55.42 | 1.04 | -3.145 | 0.230 |
| 1 | v0124536 | 926.40 | 55.46 | 1.24 | -3.267 | 0.250 |
| 1 | v4012356 | 926.79 | 55.48 | 1.15 | -3.016 | 0.167 |
| 1 | v0412356 | 891.22 | 53.35 | 0.56 | -6.842 | 0.094 |
| 1 | v0142356 | 891.99 | 53.40 | 1.32 | -6.758 | 0.231 |
| 1 | v0124356 | 888.63 | 53.20 | 0.92 | -7.092 | 0.169 |

v4012536 recovered most of the loss but trailed by 0.267%
over six rounds. The earlier order v0124563 lost 7.089%.
The next best after v4012536 lost 2.306%. All codes gave the
same initial 2cd68900a2d43d9f hash. Testing only two placements
is unlikely to identify the best one.

```
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' /workspace/mirror.py >serial.py
REPS=3 UNITS=1267200 WARM=0 GATE=55 timeout -k2 176 python3 -u serial.py origoff entryoff wp6t wp7t
```

With a serial start, wp6t picked 4560123 and wp7t picked
4015623. Both missed 4012536 in the first round, when the
first two pairs ran faster than later pairs. The final choice
cannot repair a mistake in that round.

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q7t | origoff | 6 | 977.876 | 58.54 | 1.53 | 948.8 | 308.89 | 66 | 0x4 | 0.0107 | +0.000 | 0.000 |
| q7t | entryoff | 6 | 981.252 | 58.74 | 1.75 | 960.0 | 308.91 | 66 | 0x4 | 0.0108 | +0.292 | 0.132 |
| q7t | wp6t | 6 | 963.506 | 57.68 | 1.30 | 956.2 | 308.93 | 66 | 0x4 | 0.0106 | -1.525 | 0.130 |
| q7t | wp7t | 6 | 963.019 | 57.65 | 1.78 | 960.0 | 308.96 | 66 | 0x4 | 0.0107 | -1.458 | 0.160 |

All six requests (7,603,200 units per worker) had matching
results. Both adaptive workers lost on all six. This selection
process is not reliable. Reject it.

### Fixed order on the same board

```
timeout -k3 31 python3 -u /workspace/scope/cmp7.py origoff wp6v wp7v
REPS=2 UNITS=760320 WARM=0 GATE=72 timeout -k2 39 python3 -u /workspace/mirror.py origoff entryoff wp6v wp7v
```

The two fixed workers with order 4012536 each matched the
original on all 25 requests, 1,270,952 units per worker. In
the developer timing script the gate of 72 allows continuous
measurements on the hot card, without intervening cooldown.
It makes no change to the card, benchmark or worker.

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q7v | origoff | 4 | 964.636 | 57.75 | 1.10 | 915.0 | 308.67 | 69 | 0x4 | 0.0117 | +0.000 | 0.000 |
| q7v | entryoff | 4 | 969.018 | 58.01 | 2.08 | 945.0 | 308.66 | 68 | 0x4 | 0.0120 | +0.713 | 0.628 |
| q7v | wp6v | 4 | 971.172 | 58.14 | 0.91 | 963.8 | 308.50 | 68 | 0x4 | 0.0119 | +0.669 | 0.293 |
| q7v | wp7v | 4 | 972.676 | 58.23 | 0.44 | 967.5 | 308.29 | 68 | 0x4 | 0.0119 | +0.869 | 0.243 |

Over 3,041,280 units for each worker, wp7v was 0.869% faster
than origoff. It was only 0.155% ahead of entryoff by ratio
of mean rates. With two mirrored comparisons this is too
little evidence to pick it over the submitted first product.
No change to the worker in the tree. The 112-block
cooperative schedule and its row dependency proof are useful
for further tests. The selected order affects power enough
to dominate gains from either ring protocol. Revisit this
when there is an assignment that transfers across devices or
a reliable way to choose the order.

