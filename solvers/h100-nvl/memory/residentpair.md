# Two 192 by 512 output slices per row of eight blocks

## Plan before changes, 2026-12-18 UTC

The ordinary full grid materializes 792 MiB
per product at the boundaries between hidden
layers. Previous [two-layer work](equalpair.md)
reduced the required capacity using a ring
but lost too much time in the handoff and
the two simultaneous weight streams.
The public note of 0xplemonade on
7d7c5874-ff8d-4654-835f-39e053b1cca0,
building on ad67ec55, describes loading
register A from peer shared memory for a
128 by 1024 output, variable-width products
and a third warpgroup for transfers. Its
three-layer alternative uses 192 by 256
tiles with three K64 slots. The idea of
peer register loads and preserving only a
portion of the next activation while the
previous one is live motivates this test.

Use three compute warpgroups, 192 by 512
outputs per block, two fixed-width passes of
256 and two K128 weight slots. The working
set is three 48 KiB activation slabs plus
64 KiB of weights and space for bias and
barriers. A cluster of sixteen covers two
192-row tiles and all 4,096 columns. The
first output goes into a free slab. The
second can reuse an input after every
remote reader finishes. Use this pair of
slabs for the next product. Each of the
112 main blocks visits 64 row pairs, so
the main grid handles 896 tiles. The
20-block side launch handles the last 160
as in the [equal split](equalpair.md).
There are no cross-grid release counters.

In the regular 4 by 4 implementation the
sender transfers on a fresh K256 stage are
12 KiB for X and 16 KiB for W. Here each
block must transfer 32 KiB of weights on
a K256 stage and load X through local and
remote shared instructions. The objective
is to recover that cost through avoiding
the intermediate write and read, and reading
the original activation just once per strip.
Test for an improvement of at least 1% on
the pair. Start with disposable full matrices
and a byte comparison to pairfour. The first
test can use prepacked input and weights for
the resident pair. Include the cost of making
the new format in the producer before any
claim about a complete worker.

Both initial variants, bm0 and bm1, had ptxas C7512
and spills in the inner loop with CUDA 13.4. The
first matrix operation in each K128 waits separately
for its peers. Avoid saving the four vectors across
the TMA issue by moving the issue earlier and
splitting the K128 step into two groups of K64.
Test both uniform and single-column K schedules.
Look for elimination of all spills and serialization
before using a GPU, with the same 1% pair target.

Splitting bm3 at K64 removes the spills but puts
a full remote latency in the middle of K128.
Compiler register lifetime reports on bm2 put
the accumulator at R24, leaving only three aligned
vectors after it. Test reducing live row and lane
offsets at inner K128 by recomputing the output
thread number after the last stage. Fold the
four passes into the same row loop and retest
with fewer held induction variables. Target
less than one percent overhead from gathering A.

The bm6..9 variations all still require the local
stack and do not restore K128. Try the WGMMA
K96 and K32 split, or starting the lifetime of
the accumulators earlier than the loop variables.
A main loop with no unrolling gives the allocator
a smaller live range, while four steps unrolled
can remove all the parity expressions. Keep the
same criterion for the full group.

The three-plus-one version bm12 has no spills.
For bm14..17 give each layer its own fixed
weight and activation offsets by unrolling the
four passes. Check a lead of one and two TMA
slots. Try shifting the WGMMA register allocation
by splitting the 256 columns into two WGMMA
instructions with independent accumulators.

The unrolled-pass and split-N versions all kept
their inner spills. Benchmark the two clean K
splits with an explicit proxy fence before each
input is overwritten. Also test the placement
of the next TMA under the first half of each
split (bm20..21). This may hide about 60 cycles
of TMA issue on the leader, aiming to recoup 1%
of the time over the full K step.

## Results on 2026-12-18 UTC

Host enumeration covered every weight byte, the
two activation phases of a 384-row strip, and
all 16,896 output tiles at each of eight K orders.
It checked that each computed byte's register
position selected the weight for the same channel.
The [four-rank multicast](residentfour.md) passed
the analogous check for three 128-row phases and
21,504 main output tiles per order.

The clean 192-row cases use K64+64 (bm18, bm20,
162 registers) or K96+32 (bm19, bm21, 166 registers).
Even numbers and odd numbers use inner unrolling
of two and four respectively. The last two move
the TMA under the first WGMMA group. The unsplit
attempts bm0..2, bm5..11 and bm13..17 required
32 to 256 bytes of spill loads and stores each.
bm4 had C7512 without spilling. The clean bm3
and bm12 supplied the two schedules used above
with an extra fence before overwriting A.

Ran the baseline first on an H100 NVL at the
standard 310 W host limit, Xeon Platinum 8452Y,
driver 595.112.07 and CUDA 13.4.92. The original
fdb2f20 worker with startup idle disabled and AMX
enabled passed its 512-unit known answer.
Two development mirror calls gave 1018.0347
and 1019.6999 TOPS. Median 1018.867, 60.99%
of reference peak, spread 0.163%, median
997.50 MHz and 308.44 W, maximum 43 °C and
1.7423 CPU cores, cap mask 0x4.

The following commands use the same local build
and driver procedure as [equalpair.md](equalpair.md),
with rd45 derived from rd36. Before CUDA event timing
it also packs the first input in each peer format
and the second weight matrix in the packed channel
order of the first output. The reference and side
blocks continue to use native inputs and weights.
For dcx and bm kernels the layout suffix applies
to the reference only. The weight transfer probe
picked 4012536 in ten out of ten repetitions.

```
g++ -std=c++17 -Wall -Wextra -O2 -I solvers/h100-nvl "$tmp/bmtest.cpp" -o "$tmp/bmtest" && "$tmp/bmtest"
g++ -std=c++17 -Wall -Wextra -O2 -I solvers/h100-nvl "$tmp/bntest.cpp" -o "$tmp/bntest" && "$tmp/bntest"
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
timeout -k3 62 /workspace/scope/weights8 10 6 45092 1 48 > data
VERIFY=1 RAND=458921 timeout -k2 33 /workspace/scope/rd45 1 4 0 pairfour_4012536_8_0 bm18_4012536_8_0 bm19_4012536_8_0 bm20_4012536_8_0 bm21_4012536_8_0 dcx1_4012536_8_0 dcx4_4012536_8_0 dcx6_4012536_8_0 dcx8_4012536_8_0 dcx9_4012536_8_0 dcx10_4012536_8_0 dcx11_4012536_8_0
VERIFY=1 RAND=457823 timeout -k2 44 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd45 1 0 0 pairfour_4012536_8_0 bm18_4012536_8_0 bm19_4012536_8_0 bm20_4012536_8_0 bm21_4012536_8_0 dcx8_4012536_8_0 dcx11_4012536_8_0 dcx4_4012536_8_0
VERIFY=1 RAND=4563 timeout -k2 34 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd45 1 0 0 pairfour_4012536_8_0 dcx1_4012536_8_0 dcx6_4012536_8_0 dcx9_4012536_8_0 dcx10_4012536_8_0
VERIFY=1 RAND=458700 timeout -k2 22 /workspace/scope/rd45 1 2 0 pairfour_4012536_8_0 beclock0_4012536_8_0 dsmclk0_4012536_8_0 dsmclk1_4012536_8_0 dsmclk2_4012536_8_0
STAMPS=1 RAND=457003 timeout -k2 30 /workspace/scope/rd45 24 6 0 beclock0_4012536_8_0 dsmclk0_4012536_8_0 dsmclk1_4012536_8_0 dsmclk2_4012536_8_0 >data
```

All eleven variants matched all 830,472,192 output
bytes on the initial set and four fresh sets. Both
memcheck runs reported zero errors. Three timing
probes and a corresponding reference each matched
on three more sets, including the initial one.

Each event spans fourteen complete pairs. These
are isolated product rates excluding other work
and without worker CPU accounting. Median, share
of peak and range over median use twelve repeats
after two discarded rounds. Change uses six
paired observations, each pooling the rates for
one random order and its reverse. SE is the sample
standard deviation divided by the square root
of six. The sensors sample at 200 ms intervals
including setup. The mask is the union.

`RAND=458911 timeout -k3 65 /workspace/scope/rd45 14 12 0 pairfour_4012536_8_0 bm18_4012536_8_0 bm19_4012536_8_0 bm20_4012536_8_0 bm21_4012536_8_0 dcx1_4012536_8_0 dcx4_4012536_8_0 dcx6_4012536_8_0 dcx8_4012536_8_0 dcx9_4012536_8_0 dcx10_4012536_8_0 dcx11_4012536_8_0`

193 samples, 1245.0 MHz, 307.38 W, 49 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_4012536_8_0 | 1038.72 | 62.18 | 5.05 | +0.000 | 0.000 |
| dcx4_4012536_8_0 | 881.74 | 52.78 | 3.76 | -15.087 | 0.550 |
| dcx8_4012536_8_0 | 880.02 | 52.68 | 4.55 | -15.170 | 0.427 |
| dcx9_4012536_8_0 | 876.07 | 52.44 | 6.37 | -15.568 | 0.791 |
| dcx11_4012536_8_0 | 875.75 | 52.42 | 5.35 | -15.634 | 0.394 |
| dcx6_4012536_8_0 | 876.48 | 52.47 | 3.53 | -15.726 | 0.402 |
| bm18_4012536_8_0 | 842.43 | 50.43 | 2.75 | -18.682 | 0.515 |
| bm20_4012536_8_0 | 829.53 | 49.66 | 5.83 | -20.097 | 0.432 |
| bm21_4012536_8_0 | 813.30 | 48.69 | 4.20 | -21.258 | 0.512 |
| dcx1_4012536_8_0 | 777.63 | 46.55 | 3.62 | -25.316 | 0.526 |
| bm19_4012536_8_0 | 767.74 | 45.96 | 4.71 | -26.242 | 0.518 |
| dcx10_4012536_8_0 | 761.55 | 45.59 | 3.27 | -26.822 | 0.371 |

## Cycle probes

Sample the first thread after each pass and keep
the same cluster barriers. The reference and
dsmclk0 (bm20) cover all 256 passes. The four-rank
probes dsmclk1 (dcx9) and dsmclk2 (dcx8) record
the last 256 out of 384 passes. Side blocks cover
both full products in every case. Median over six
timings and the groups reported by the driver.
The side uses 192 rows. Main cycles are per 256
output columns for the indicated row count.
Time spans use the GPU global timer.

| Kernel | Rows | Cycles | Arithmetic minimum | Main ms | Side ms |
|---|---:|---:|---:|---:|---:|
| beclock0 | 192 | 49861 | 49152 | 13.394 | 13.399 |
| dsmclk0 | 192 | 69068 | 49152 | 16.345 | 11.799 |
| dsmclk1 | 128 | 43429 | 32768 | 10.067 | 11.527 |
| dsmclk2 | 128 | 45016 | 32768 | 10.244 | 11.347 |

For dsmclk1 and dsmclk2, the side launch starts
about 5.0 and 5.1 ms before main sampling begins.
The final two thirds of the main grid alone
consume more than ten milliseconds. For dsmclk0
the first two 192-row passes average about 75k
cycles, compared with about 60k and 66k for the
two writing global Y. The gap is present even in
the faster passes. Changing the side allocation
alone would leave a large per-tile deficit.

Reverted both designs. Avoiding the intermediate
HBM round trip did not compensate for the extra
work on the main path, even with both input and
weight repacking excluded. The ranks with direct
A loads have high cycle costs. The timings do
not independently assign those costs to remote
loads, TMA overlap or synchronization.
