# Distributing the last twenty blocks with four-row clusters

## Rationale, 2026-12-18

The regular 4 by 4 groups read one 12 KiB slice of input
and one 16 KiB slice of weights for an ordinary stage, with
weights retained through two of sixteen stages between
tiles. Of the 20 other blocks, eight perform a 2 by 4
multicast at about 12 + 32 KiB per stage and twelve use
1 by 2 with 24 + 64 KiB. As the main launch becomes more
efficient, one of these two smaller launches could become
the limiting one. Measure cycles on the actual schedule
before changing the worker. Compare the old 2 by 4 / 1 by 2
tail after the placement.md changes with the two following
changes in isolation and together. Switch the middle octet
from a 2 by 4 group to a 4 by 2 group. Its eight tiles now
cover two of the four remaining 256-channel columns on
all four rows. Switch some or all of the twelve other blocks
to 2 by 1 groups. This creates 48 + 32 KiB reads shared
over the two readers of those weights. Try keeping the
original extra four blocks as 1 by 2 pairs with four visits
to each supplemental row as a control.

For two-row side clusters the extra four blocks always move
in row pairs, eight visits for columns 0 and 1 through 14
and 15. Use the same alternating K order and the full set
of release destinations. No assumption of cooperation
across launches. Each of the 128 iterations completes
one 192 by 256 output tile per block. The eight middle and
first eight side blocks each have a fixed 256-channel
column for every tile. Preserve the same output layout
and all 35 choices of main placement. There should be
enough headroom to save 0.3% on the three layers together
at the same clock, or another 0.2% by shifting traffic
away from the weights. This is a new set of comparisons
because the last 16 positions were split across only
two adjacent rows with a 2 by 8 main cluster. All current
tests are with the new 4 by 4 main groups.

### Controlling the order of the four remaining columns

Build sx0 from the new full-worker source, sx1 with
the same geometry and rewritten coordinates. Switch
the eight middle blocks to 4 by 2 on sx3 and sx4. On
sx2 and sx4 switch all side blocks to 2 by 1. In sx5
and sx6 keep the last four side blocks at 1 by 2.
In sx7 and sx8 use 2 by 1 only on the last four.

The earlier 2 by 1 kernel retains a warpgroup barrier
after the output conversion. The full workers directly
store to distinct global positions, so no caller reads
those writes until after the final kernel joins. The
existing barriers that release the shared staging
slots stay in place. Compare removing that extra barrier
on the two uniform 2 by 1 choices. Also test which
of rows 4–5 and 6–7 or columns 12–13 and 14–15 the
middle group supplies, since these have unequal
distances to the neighbors reading the same panels.
Any advantage from the simpler addressing or from
a different logical assignment above 0.3% is of
interest.

Clock diagnostics are separate binaries with a sample
at the beginning of each tile, one thread in each of
three groups of 128, in all 132 blocks. Use the existing
unused projection argument on an ordinary layer or the
unused output activation argument on a projection.
Every sample has a unique address. Check the original
output reduction in both cases. Read elapsed cycles
as unsigned differences of 32-bit clocks from step 2
to 126. Do not compare timestamps across SMs. Verify
that the extra stores and counters do not induce spills
and time only the uninstrumented kernels for TOPS.

### Verification before timing

```sh
g++ -std=c++17 -Wall -Wextra -O3 -DMID="$mid" -DSIDE="$side" -DTAIL="$tail" -I"$n" tail13.cpp -o check13"$n"
./check13"$n"
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin134/$f.so"
cuobjdump -sass "$f.so" > "$f.sass"
nvcc -arch=sm_90a -O3 -std=c++17 -lineinfo -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -ldl clk13.cu -L "$root/lib" -o "$tmp/bin134/clk13"
```

Compiler CUDA 13.4.92, sm_90a, CUTLASS v3.9.2.
Each case covers all 35 placements with and without
projection, 1,182,720 tiles, 18,923,520 transfer stages
and 7,598,080 reader checks. All 15 passed. Checked
the exact 16-column coverage per row, agreement on
activation rows and weight columns between senders
and receivers, coverage of contiguous source ranges,
masks and byte counts, parity and reuse of retained
data, and the two bias slots.

| Test | Middle rows | First 8 side rows per pair | Last 4 rows per pair | Other change |
|---|---:|---:|---:|---|
| sx0 | 2 | 1 | 1 | Source of tq12 |
| sx1 | 2 | 1 | 1 | Coordinate control |
| sx2 | 2 | 2 | 2 | |
| sx3 | 4 | 1 | 1 | |
| sx4 | 4 | 2 | 2 | |
| sx5 | 2 | 2 | 1 | |
| sx6 | 4 | 2 | 1 | |
| sx7 | 2 | 1 | 2 | |
| sx8 | 4 | 1 | 2 | |
| sx9 | 2 | 2 | 2 | Remove old post-store barrier |
| sx10 | 4 | 2 | 2 | Remove old post-store barrier |
| sx11 | 4 | 1 | 1 | Exchange middle and side columns |
| sx12 | 4 | 2 | 2 | Exchange middle and side columns |
| sx13 | 2 | 1 | 1 | Exchange middle and side rows |
| sx14 | 2 | 2 | 2 | Exchange middle and side rows |

Every build used 155/157 registers for the main kernels.
No C751 or spills including the five instrumented builds
with sc in place of sx. Each of the latter had one
clock read per kernel in disassembly. Comparing sx0 with
the complete tq12 binary, the main and middle instruction
streams matched exactly. The standalone side kernels
have different instruction scheduling and register choice.
A 1 by 2 projection kernel used 154 registers in both
builds. Isolated timing thus provides a screening test.

### Results on the same board as mixed.md

Untouched baseline q12ctl. All tests are development
comparisons on an NVIDIA H100 NVL at 310 W, driver
595.112.13, EPYC 9454. Layout 0124563 won the
disposable weight read in 10 of 10 passes, with a
median of 110.0 microseconds. The runner-up was
4051236 with a 12.65% longer median time.

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 7493 1 48 > data
VERIFY=1 RAND=4560 timeout -k2 38 /workspace/scope/rd9 1 3 0 sx0_0124563_8_0 sx1_0124563_8_0 sx2_0124563_8_0 sx3_0124563_8_0 sx4_0124563_8_0 sx5_0124563_8_0 sx6_0124563_8_0 sx7_0124563_8_0 sx8_0124563_8_0 sx9_0124563_8_0 sx10_0124563_8_0 sx11_0124563_8_0 sx12_0124563_8_0 sx13_0124563_8_0 sx14_0124563_8_0 sc0_0124563_8_0 sc2_0124563_8_0 sc3_0124563_8_0 sc4_0124563_8_0 sc10_0124563_8_0 sx1_0124563_0_0 sx1_0124563_2_0 sx1_0124563_4_0 sx1_0124563_6_0 sx1_0124563_10_0 sx1_0124563_12_0 sx1_0124563_14_0 sx2_0124563_0_0 sx2_0124563_2_0 sx2_0124563_4_0 sx2_0124563_6_0 sx2_0124563_10_0 sx2_0124563_12_0 sx2_0124563_14_0 sx3_0124563_0_0 sx3_0124563_2_0 sx3_0124563_4_0 sx3_0124563_6_0 sx3_0124563_10_0 sx3_0124563_12_0 sx3_0124563_14_0 sx4_0124563_0_0 sx4_0124563_2_0 sx4_0124563_4_0 sx4_0124563_6_0 sx4_0124563_10_0 sx4_0124563_12_0 sx4_0124563_14_0 sx10_0124563_0_0 sx10_0124563_2_0 sx10_0124563_4_0 sx10_0124563_6_0 sx10_0124563_10_0 sx10_0124563_12_0 sx10_0124563_14_0
VERIFY=1 RAND=8953 timeout -k2 38 /workspace/scope/rd9 1 3 1 sx0_0124563_8_0 sx1_0124563_8_0 sx2_0124563_8_0 sx3_0124563_8_0 sx4_0124563_8_0 sx5_0124563_8_0 sx6_0124563_8_0 sx7_0124563_8_0 sx8_0124563_8_0 sx9_0124563_8_0 sx10_0124563_8_0 sx11_0124563_8_0 sx12_0124563_8_0 sx13_0124563_8_0 sx14_0124563_8_0 sc0_0124563_8_0 sc2_0124563_8_0 sc3_0124563_8_0 sc4_0124563_8_0 sc10_0124563_8_0 sx1_0124563_0_0 sx1_0124563_2_0 sx1_0124563_4_0 sx1_0124563_6_0 sx1_0124563_10_0 sx1_0124563_12_0 sx1_0124563_14_0 sx2_0124563_0_0 sx2_0124563_2_0 sx2_0124563_4_0 sx2_0124563_6_0 sx2_0124563_10_0 sx2_0124563_12_0 sx2_0124563_14_0 sx3_0124563_0_0 sx3_0124563_2_0 sx3_0124563_4_0 sx3_0124563_6_0 sx3_0124563_10_0 sx3_0124563_12_0 sx3_0124563_14_0 sx4_0124563_0_0 sx4_0124563_2_0 sx4_0124563_4_0 sx4_0124563_6_0 sx4_0124563_10_0 sx4_0124563_12_0 sx4_0124563_14_0 sx10_0124563_0_0 sx10_0124563_2_0 sx10_0124563_4_0 sx10_0124563_6_0 sx10_0124563_10_0 sx10_0124563_12_0 sx10_0124563_14_0
for head in 0 1;do
RAND=9925 timeout -k2 30 /workspace/scope/clk13 8 10 "$head" sc0_0124563_8_0 sc2_0124563_8_0 sc3_0124563_8_0 sc4_0124563_8_0 sc10_0124563_8_0 | awk -v head=$head '{print head,$0}' >> data
done
```

All 54 comparisons against sx0 passed on each of
three fresh inputs for a normal product and another
three inputs for the output projection. Each comparison
checked all 830,472,192 or 25,952,256 bytes respectively.
The phase variants exercise different initial positions
in the ring of K panels. The five binaries with cycle
counts also produced identical checksums on both tests.

For each type of block the columns give the mean and
maximum cycles per tile across the sampled warpgroups.
Take the median of each statistic over the ten samples. The projected case is
1. The headers give the first block of each group.

| Projection | Test | Main 0 | Middle 112 | Side 120 | Tail 128 |
|---|---|---:|---:|---:|---:|
| 0 | sc0_0124563_8_0 | 49669 / 49724 | 49690 / 49695 | 49763 / 49767 | 49800 / 49804 |
| 0 | sc10_0124563_8_0 | 49658 / 49681 | 49695 / 49697 | 49844 / 49855 | 49998 / 50001 |
| 0 | sc2_0124563_8_0 | 49663 / 49681 | 49674 / 49677 | 50044 / 50056 | 50077 / 50081 |
| 0 | sc3_0124563_8_0 | 49672 / 49734 | 49764 / 49767 | 49790 / 49798 | 49812 / 49816 |
| 0 | sc4_0124563_8_0 | 49661 / 49684 | 49717 / 49721 | 50054 / 50066 | 50072 / 50078 |
| 1 | sc0_0124563_8_0 | 50862 / 50996 | 50878 / 50880 | 50900 / 50916 | 50957 / 50981 |
| 1 | sc10_0124563_8_0 | 50804 / 50817 | 50822 / 50825 | 50826 / 50830 | 50835 / 50842 |
| 1 | sc2_0124563_8_0 | 50813 / 50838 | 50807 / 50809 | 50821 / 50823 | 50842 / 50853 |
| 1 | sc3_0124563_8_0 | 50830 / 50924 | 50873 / 50876 | 50895 / 50915 | 50935 / 50957 |
| 1 | sc4_0124563_8_0 | 50805 / 50817 | 50822 / 50826 | 50825 / 50829 | 50834 / 50842 |

The observed slowest set was the last four blocks.
For sc0 the difference from the main mean was 131
cycles, 0.26% of a tile. The two-row pair on these
four blocks enlarged that gap to 414 cycles in sc2.
On a projection the difference between the last groups
and the main group fell below 0.05% for the two-row
pairs. These clocks alone give no evidence of a large
gain from moving work around.

### Uninstrumented isolated products

Each test uses ten rounds after two for conditioning,
27 repetitions per rate, shuffled pairs of rounds with
the second order reversed. SE in percentage points uses
the five pairs. The scores count the hidden product with
the optional projection. No host worker, no audited
outputs or CPU accounting as part of this timing.
All fifteen pre-timing checksums agreed within each test.

`RAND=817 timeout -k3 50 /workspace/scope/rd9 27 10 0 sx0_0124563_8_0 sx1_0124563_8_0 sx2_0124563_8_0 sx3_0124563_8_0 sx4_0124563_8_0 sx5_0124563_8_0 sx6_0124563_8_0 sx7_0124563_8_0 sx8_0124563_8_0 sx9_0124563_8_0 sx10_0124563_8_0 sx11_0124563_8_0 sx12_0124563_8_0 sx13_0124563_8_0 sx14_0124563_8_0`

341 sensor samples for the job, median 960.0 MHz, median 308.77 W, maximum 71.0 °C, mask 0x4. Checksum `f3ac062f8740b299`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 973.82 | 58.30 | 3.28 | +0.000 | 0.000 |
| 1 | sx1_0124563_8_0 | 974.17 | 58.32 | 3.28 | +0.123 | 0.446 |
| 1 | sx2_0124563_8_0 | 968.63 | 57.98 | 3.29 | -0.588 | 0.302 |
| 1 | sx3_0124563_8_0 | 975.39 | 58.39 | 3.96 | +0.228 | 0.283 |
| 1 | sx4_0124563_8_0 | 965.01 | 57.77 | 1.65 | -1.169 | 0.266 |
| 1 | sx5_0124563_8_0 | 978.99 | 58.60 | 2.75 | +0.383 | 0.179 |
| 1 | sx6_0124563_8_0 | 976.65 | 58.46 | 2.70 | +0.448 | 0.102 |
| 1 | sx7_0124563_8_0 | 966.76 | 57.87 | 2.51 | -0.702 | 0.240 |
| 1 | sx8_0124563_8_0 | 969.33 | 58.03 | 3.28 | -0.548 | 0.397 |
| 1 | sx9_0124563_8_0 | 965.02 | 57.77 | 3.31 | -0.648 | 0.353 |
| 1 | sx10_0124563_8_0 | 971.57 | 58.16 | 3.27 | -0.564 | 0.272 |
| 1 | sx11_0124563_8_0 | 976.23 | 58.44 | 4.41 | +0.281 | 0.261 |
| 1 | sx12_0124563_8_0 | 967.27 | 57.90 | 3.86 | -0.418 | 0.287 |
| 1 | sx13_0124563_8_0 | 972.94 | 58.24 | 3.31 | +0.050 | 0.385 |
| 1 | sx14_0124563_8_0 | 969.06 | 58.01 | 3.27 | -0.238 | 0.282 |

`RAND=817 timeout -k3 50 /workspace/scope/rd9 27 10 1 sx0_0124563_8_0 sx1_0124563_8_0 sx2_0124563_8_0 sx3_0124563_8_0 sx4_0124563_8_0 sx5_0124563_8_0 sx6_0124563_8_0 sx7_0124563_8_0 sx8_0124563_8_0 sx9_0124563_8_0 sx10_0124563_8_0 sx11_0124563_8_0 sx12_0124563_8_0 sx13_0124563_8_0 sx14_0124563_8_0`

341 sensor samples for the job, median 960.0 MHz, median 308.77 W, maximum 71.0 °C, mask 0x4. Checksum `8badd4c717ebf297`.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | sx0_0124563_8_0 | 1003.60 | 60.08 | 3.83 | +0.000 | 0.000 |
| 1 | sx1_0124563_8_0 | 1002.38 | 60.00 | 2.16 | -0.277 | 0.272 |
| 1 | sx2_0124563_8_0 | 994.40 | 59.53 | 2.58 | -1.084 | 0.389 |
| 1 | sx3_0124563_8_0 | 1002.78 | 60.03 | 2.27 | -0.513 | 0.388 |
| 1 | sx4_0124563_8_0 | 1001.69 | 59.96 | 2.51 | -0.655 | 0.334 |
| 1 | sx5_0124563_8_0 | 1001.03 | 59.92 | 1.61 | -0.498 | 0.290 |
| 1 | sx6_0124563_8_0 | 999.36 | 59.82 | 2.62 | -0.433 | 0.162 |
| 1 | sx7_0124563_8_0 | 1000.22 | 59.88 | 1.48 | -0.490 | 0.248 |
| 1 | sx8_0124563_8_0 | 999.11 | 59.81 | 2.81 | -0.760 | 0.221 |
| 1 | sx9_0124563_8_0 | 1003.92 | 60.10 | 1.58 | -0.299 | 0.224 |
| 1 | sx10_0124563_8_0 | 1004.84 | 60.15 | 1.16 | -0.131 | 0.344 |
| 1 | sx11_0124563_8_0 | 1004.45 | 60.13 | 2.67 | -0.436 | 0.382 |
| 1 | sx12_0124563_8_0 | 1002.24 | 60.00 | 1.95 | -0.502 | 0.402 |
| 1 | sx13_0124563_8_0 | 1003.04 | 60.04 | 1.41 | -0.209 | 0.249 |
| 1 | sx14_0124563_8_0 | 1002.01 | 59.98 | 2.57 | -0.278 | 0.402 |


The sx6 arrangement improved the ordinary product by
0.448% with a paired SE of 0.102 points. The projection
fell by 0.433% with SE 0.162 points. sx5 gave similar
results. Retain the original layout for the projection.
The sx6 change on two ordinary layers is a candidate for
a repeat against sx0 with the full compiler layout.
Revert all other variants. The uniform switch to two-row
pairs costs speed on both products, including after
removing a barrier. These isolated results cannot
establish an improvement in the full worker.

