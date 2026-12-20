# Two consecutive products with four-row clusters

## Hypothesis before changes, 2026-12-18

The benefit of limiting intermediate storage in
[partitions.md](partitions.md) was small. Independent
experiments since then found a reliable way to choose
the physical assignment in [bundles.md](bundles.md)
and an improvement with four rows in
[mixed.md](mixed.md). Try both techniques on the
two dependent grids. Keep the 256 nominal steps
including 32 for opening, 198 main and 26 closing.
The opening and closing passes on the full panels
should also use four rows when possible. The aim
is to keep 580 of 1,056 row tiles in small rings
and save 0.6% over two full four-row products by
reducing reuse distances.

As in pe0, use four clusters of the 112-block
cooperative part for the producers. At iteration i
they all read four rows, carrying out four adjacent
column tiles per cluster. Ranks of the three remaining
clusters each read their four rows for four steps,
visiting the four groups of columns. A change of
columns allows retention of an activation pair.
Alternate visits in reverse horizontal order to
keep the weights at a change of rows. This updates
the older rotation of two steps on a two-row group.
Use ordinary release credits for the shared slots.
For the inter-block gates, signal once for a group
of four columns of one row per block or per warp
group. Count 16 blocks per row in each direction,
including four visits of four blocks by the consumer.
Test other publication granularities separately.

The opening 32 steps fill rows 0 through 263 with
the complete first product. Of those, the 20 side
blocks of the main grid read 250, the three consumer
clusters each read four, and two are for closing.
The four producing clusters use the following 198
iterations. In each of 48 periods of four steps,
publish one four-row band to each consumer and
one band of four to the final pass. Publish a
last band to the first consumer, then five more
bands for closing. This gives 145 bands for the
rings and 53 for the last pass. Use ring row
numbers 476 through 1,055 inclusive for the
original data and destinations. Use just the first
3D bands of the same range for D physical slots
of each ring. The final pass covers 214 row tiles
starting at 262. Each side launch works only on
data ready before the cooperative launch. The
first consumer does 200 steps, the two others
196. All cross-block waits occur within a single
cooperative launch and each signal is identified
by the logical band and row before reuse.

Check the full addressing, peer masks, credit counts
and liveness on a host model before measuring.
Compare against two unchanged full products with
the same physical assignment. Use distinct bias
vectors. Also include a version with the previous
two-row consumers to measure the cost of the new
group assignment.

### First check

`g++ -std=c++17 -O3 -Wall -Wextra -Itg12 links23.cpp -o check23 && ./check23`

The first build caught a mistake in the assertion
for the end of the last pass. Its rows end at 476,
the start of the data going to the rings. Corrected
that assertion and rebuilt. The address formulas
did not change. The nine distinct schedules in
the 18 variants passed for all 35 orders. This
covers 315 cases, 10,644,480 output tiles of both
layers, 170,311,680 transfer stages and 66,835,440
checks of peers. All 580 ring rows had 16 producer
blocks and 16 visits by consuming blocks. The
first and second layers each assigned all 16
columns of every row exactly once. Every stage
was checked for agreement on physical source,
bias bank and any retained data.

To bound waits, combine all producers into a single
node per iteration. A producer depends on its
predecessor and, when overwriting a slot, on the
last read of the previous occupant. A consumer
depends on its predecessor and, at the end of
the previous iteration, the writer of the next
band it will consume. This is conservative because
enough of the cluster may be ready for a transfer
even before the entire producer group has finished.
The graph was acyclic in all cases. Every thread
in each 16-block group has the same number of
iterations. Only the returning of global credits
and the interpretation of a slot change. Shared
stage reuse has the same seven peers as in the
single four-row kernel.

The default vk0 uses two slots per group, publication
per warp group, and checks for overwrite permission
at step 2. A consumer numbered j within its set of
three starts at column group j and K panel 6j.
Changes relative to that version are as follows.

| Code | Difference |
|---|---|
| vk1, vk2 | Publish per block or per warp |
| vk3 | Unroll two |
| vk4 | Reset registers after quantization |
| vk5–7 | Three, four or six slots per group |
| vk8, vk9 | Move the overwrite check to step 12 or 14 |
| vk10, vk11 | Start at panel zero or 12j |
| vk12, vk13 | Start at column group zero with panel 6j or zero |
| vk14 | Traverse in increasing order without retaining weights |
| vk15 | Reconverge the polling warp |
| vk16 | A 96 ns pause per poll |
| vk17 | Use write-back output stores |

### Device builds

A source review found that the first development
wrapper left the intermediate pointer at its default
null value. Made that argument mandatory, supplied
the scratch allocation and rebuilt as vk0 through
vk17. Only these corrected versions enter device
comparisons. CUDA 13.4.92, sm_90a, shared-object
command from [slices.md](slices.md). No C751 or
spill diagnostics. The cooperative kernels use
156–160 registers. The limited uniform-register
check in handoff.md, applied to co_pair, found no
overlap. The control pairfour is two consecutive
ordinary products of sx0. The comparison pairtwo
is pe0 from partitions.md, using the selected order
and distinct biases from the four-grid test.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --cudart shared rd23.cu -L "$root/lib" -ldl -o "$tmp/bin134/rd23"
python3 ../poll23.py pairtwo.sass vj*.sass vk*.sass
```

The rd23 driver uses the pair comparison in
partitions.md with an additional 4,096 random biases,
one 4,096-element array per product, and the same
layout parsing as rd9. All addresses for a layer
are independent of these bias values. DIRECT avoids
capturing the cooperative launch, as in pe0.

### Device comparison

Hardware and reference worker in
[firstside.md](firstside.md). These are isolated
measurements covering the two 4,096 by 4,096
hidden matrices with 202,752 input rows. CPU work
and other layers are excluded.

```sh
VERIFY=1 DIRECT=1 RAND=86342 timeout -k2 44 /workspace/scope/rd23 1 8 0 pairfour_0124563_8_0 pairtwo_0124563_8_0 vk0_0124563_8_0 vk1_0124563_8_0 vk2_0124563_8_0 vk3_0124563_8_0 vk4_0124563_8_0 vk5_0124563_8_0 vk6_0124563_8_0 vk7_0124563_8_0 vk8_0124563_8_0 vk9_0124563_8_0 vk10_0124563_8_0 vk11_0124563_8_0 vk12_0124563_8_0 vk13_0124563_8_0 vk14_0124563_8_0 vk15_0124563_8_0 vk16_0124563_8_0 vk17_0124563_8_0
```

Both controls and all 18 variants produced the
same initial checksum `e5dcea791b819a63`. Every
byte of the final result agreed for the initial
input and eight more with randomized prior buffer
contents, 830,472,192 bytes each. Changes use
pairfour as the reference. Each shuffled round
is followed by one in the reverse order.

`DIRECT=1 RAND=11892 timeout -k3 126 /workspace/scope/rd23 16 14 0 pairfour_0124563_8_0 pairtwo_0124563_8_0 vk0_0124563_8_0 vk1_0124563_8_0 vk2_0124563_8_0 vk3_0124563_8_0 vk4_0124563_8_0 vk5_0124563_8_0 vk6_0124563_8_0 vk7_0124563_8_0 vk8_0124563_8_0 vk9_0124563_8_0 vk10_0124563_8_0 vk11_0124563_8_0 vk12_0124563_8_0 vk13_0124563_8_0 vk14_0124563_8_0 vk15_0124563_8_0 vk16_0124563_8_0 vk17_0124563_8_0`

363 sensor samples for the job, median 960.0 MHz, median 308.89 W, maximum 64.0 °C, mask 0x4. Checksum `6ed967ae56fd30b2`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pairfour_0124563_8_0 | 990.39 | 59.29 | 1.08 | +0.000 | 0.000 |
| 1 | pairtwo_0124563_8_0 | 984.74 | 58.95 | 1.24 | -0.772 | 0.169 |
| 1 | vk0_0124563_8_0 | 971.14 | 58.13 | 1.27 | -2.109 | 0.110 |
| 1 | vk1_0124563_8_0 | 970.51 | 58.10 | 1.12 | -2.212 | 0.102 |
| 1 | vk2_0124563_8_0 | 971.01 | 58.13 | 1.29 | -2.137 | 0.105 |
| 1 | vk3_0124563_8_0 | 966.91 | 57.88 | 1.47 | -2.515 | 0.068 |
| 1 | vk4_0124563_8_0 | 971.20 | 58.14 | 0.66 | -2.023 | 0.145 |
| 1 | vk5_0124563_8_0 | 967.63 | 57.92 | 1.14 | -2.238 | 0.083 |
| 1 | vk6_0124563_8_0 | 971.14 | 58.13 | 0.56 | -2.101 | 0.113 |
| 1 | vk7_0124563_8_0 | 968.20 | 57.96 | 0.86 | -2.268 | 0.131 |
| 1 | vk8_0124563_8_0 | 968.92 | 58.00 | 0.73 | -2.274 | 0.144 |
| 1 | vk9_0124563_8_0 | 969.70 | 58.05 | 0.96 | -2.161 | 0.092 |
| 1 | vk10_0124563_8_0 | 971.30 | 58.14 | 0.93 | -2.091 | 0.120 |
| 1 | vk11_0124563_8_0 | 971.18 | 58.14 | 0.52 | -2.086 | 0.113 |
| 1 | vk12_0124563_8_0 | 970.34 | 58.09 | 1.37 | -2.122 | 0.110 |
| 1 | vk13_0124563_8_0 | 970.98 | 58.13 | 1.85 | -2.135 | 0.164 |
| 1 | vk14_0124563_8_0 | 966.79 | 57.87 | 1.15 | -2.633 | 0.166 |
| 1 | vk15_0124563_8_0 | 969.44 | 58.03 | 1.35 | -2.160 | 0.132 |
| 1 | vk16_0124563_8_0 | 971.08 | 58.13 | 0.81 | -2.019 | 0.125 |
| 1 | vk17_0124563_8_0 | 954.91 | 57.16 | 1.45 | -3.759 | 0.137 |

Revert the four-row consumer design. No new
implementation reached the older two-row pair,
which itself lost 0.772% to the control. The closest
was vk16 at -2.019%, SE 0.125. Moving to write-back
stores widened the gap in vk17. The smaller number
of unique weight bytes per stage did not justify
turning the column sets or adding the new waits.

The [additional device checks](innerorder.md) on
pairfour, pairtwo and vk0–4 passed memcheck. Each
complete result matched the reference in that test.

