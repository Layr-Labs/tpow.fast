# Separating memory capacity from synchronization

2026-12-18, after the 310 W ring tests. See frontier.md for
baseline, profiling and the earlier cooperative two-layer results.

The earlier 64-CTA pipeline had to synchronize the two products
and read 32 MiB of weights. The wc32 experiment measured a
3.54% loss from the larger weight set before charging for the
synchronization. In the new diagnostic, four 32-block groups
alternate between loading new inputs and using a bounded input
region, and between writing a bounded output region and a new
destination. Each retained output has one writer. Each input and
output uses separate storage. This measures the potential benefit
of keeping half the intermediate data accesses in a ring before
including their matching barriers. Also test immediate weight reuse
by 64-block sets, per-cluster allocation and different combinations
of cache priorities. The target is 2% on two adjacent layers.
If the independent products cannot reach that, leave the original
two separate grids in place. None of the restricted-input probes is
a worker or can be used to compute a score.

## Consuming the end of one product first

Use two consecutive products with the usual three concurrent
grids. Each writer starts from the opposite end of the output
row array. Reversing the row groups twice leaves the final order
unchanged. The next product can read the most recently written
data before it is displaced by all the other rows. If about
two of every eight steps stay in L2, the measured hot input
effect could save more than one percent on the pair. Change the
grid length, weight priority at the end of the product and output
priority on the final steps. The old four-product test instead
consumed the oldest data first and used the same storage hints for
all rows. Compare hashes against the original two-product result.

## Splitting only the final 256 terms

The old p1 and p2 builds reported C7511 and pg13 split every
matrix instruction, costing 3.91% in the kernel test. CUDA 13.4.92
now permits a direct check against the ranked compiler. Keep
the three warpgroup schedule on the first 15 steps, draining the
even slot at the end of step 14. For the last step, commit by
column half so that the first 64 or 128 output channels can be
converted while the second matrix product is running. Vary where
the final wait occurs and the register fence between the two
shapes. The aim is to remove 250 of the roughly 600 cycles above
pure matrix issue per tile. Reject if there are compiler-added
waits, stack traffic or a hash difference.

A register move at the transition in lt4 made the compiler keep
asynchronous issue. The 2 by 8 kernel in the direct version lt2
contained 40 WARPGROUP.DEPBAR instructions and lt4 contained six.
The two builds are otherwise the same. In lt4 the first wait of
depth one precedes the drain by 127 static instructions, including
32 PRMT, one output store and 63 instructions in the IMAD family.
Check whether only the last group to finish step 15 needs the
split. In selected cases let group two still post both steps
before it releases slot zero, as it does in the ordinary grid.

## Three embedding groups per SM

In the first layer, eight of 112 blocks produce 3.25 bands of
384 by 4096 bytes in about 50,000 cycles. A six-block producer
would need to sustain roughly 17.5 output bytes per SM cycle for
3.31 bands, including the seed-dependent input generator. Compare
the two-consumer implementation with three groups expanding 192
rows locally, using one SHA block per thread. Split the column
dimension into N128 issues for two simultaneous sets of 64
accumulators. Compare a drain after each multiply, draining the
first half before converting the second, and a continuous
two-buffer loop. The switch between wide and narrow instructions
is absent in this experiment. Keep rotating paired row and bias
indices identical. Test 132 SMs and a small set of producers,
since the latter is closer to the first-product launch.
A repeatable 30% gain would justify a new six-producer layout.

### Before timing

The C++ check used
`g++ -std=c++17 -O3 -Wall -I "$src" reversible.cpp -o reversible && ./reversible`.
It included the short kernel's schedule, used 4, 8, 16, 32, 64
and 128 iterations, and checked all 101,376 destination and return
tiles across those six grids. It visited 98,304 weight byte
addresses for the three column cuts and assigned every byte once
in the 1,572,864-byte embedding output of a pair of three-group
blocks.

Compile with 13.4.92, using the worker, solver and two pinned
CUTLASS header directories from the standard command, plus
`--cudart shared --shared -Xcompiler -fPIC`. For the matrix
and embedding tests use
`-gencode arch=compute_90a,code=sm_90a`. The control and du tests
use the usual `-arch=sm_90a`.

* du0..35 have no spills. These use deliberately restricted
  addresses to isolate the effect of working set size. Each timing
  still includes the whole integer matrix product and quantization.
* The reversed traversal in rv0..12, rv19, rv26 and rv33 uses the
  standard epilogue and has no spills. Changing output cache hints
  on the last one to three steps spilled in all the first attempts.
  Varying unroll, the condition and bias preload did not cure it.
  Moving 96 of the offset initializers after the last store in
  rx5 left the compiler enough registers for three spill-free
  kernels, with 166, 167 and 168 registers. Use the same change
  in rz with and without the selected cache hints.
* All 16 attempts to choose a different final column split per
  warpgroup (ltx) led to C7517, C7519 or spills. Skip these.
  In the uniform variants skip la2, la3, la7, la12 and la13 for
  similar reasons. The register move in lt4 is sufficient, and
  using OR with zero in lt5 produced the same instruction counts.
  Include lt4 only.
* Skip pe3, pe5, pe6, pe8..11 and pe15..17, which had spills or
  extra compiler waits. This includes the variants that try to
  leave the high half running across the loop boundary.

### Hardware and fresh control

Runpod H100 NVL at 310 W, driver 595.112.07, Xeon Platinum
8452Y, CUDA 13.4.92, 2026-12-18. The stand-alone workers used
the usual two-step compilation of the worker and CUDA source
and the static CUDA runtime. The two unused cuBLAS libraries
were omitted from the development link. No changes were made to
hardware limits. The control is fdb2f20 with the startup wait
disabled, as in frontier.md.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 90 python3 -u /workspace/mirror.py orig`

The 512-unit check passed. The two independent control rates were
1,033.841 and 1,060.240 TOPS, median 1,047.040 (62.68% of
1,670.5, spread 2.521%), median 1027.5 MHz, 308.62 W, 41 °C
maximum, throttle mask 0x4, maximum 1.7378 cores. This host
provides AMX. Data transfer for the separate compiled libraries
used the host during part of this control. Only the original
worker ran on the GPU.

### Final-step splitting

Each short comparison below uses CUDA events around a group of
graph launches and discards two conditioning rounds. The order
is randomized and reversed in pairs. Individual rates exclude
the rest of the solver. Each table uses kernel-only median TOPS,
percentage of 1,670.5, range divided by median, relative paired
mean change and standard error as in frontier.md. There is no
worker CPU metric in kernel tests. The 200 ms sensor summaries
apply to the whole command, including setup and conditioning.

`rd 74 10 0 base lt4 la0 la1 la4 la5 la6 la8 la9 la10 la11 la14 la15 la16 la17 la18 la19`

All 17 hashes matched the control 8c7aa9b196a14b16. Median
1005 MHz, 308.52 W, maximum 52 °C and mask 0x5.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | base | 1038.69 | 62.18 | 1.93 | +0.000 | 0.000 |
| 1 | lt4 | 1036.72 | 62.06 | 2.43 | -0.112 | 0.087 |
| 1 | la0 | 1034.65 | 61.94 | 2.51 | -0.366 | 0.114 |
| 1 | la1 | 1037.30 | 62.10 | 2.27 | -0.044 | 0.051 |
| 1 | la4 | 1038.77 | 62.18 | 2.18 | -0.063 | 0.100 |
| 1 | la5 | 1035.74 | 62.00 | 2.24 | -0.243 | 0.063 |
| 1 | la6 | 1036.98 | 62.08 | 2.56 | -0.121 | 0.092 |
| 1 | la8 | 1037.54 | 62.11 | 2.29 | -0.086 | 0.072 |
| 1 | la9 | 1036.82 | 62.07 | 2.26 | -0.399 | 0.126 |
| 1 | la10 | 1038.70 | 62.18 | 2.61 | -0.147 | 0.140 |
| 1 | la11 | 1037.01 | 62.08 | 2.74 | -0.072 | 0.136 |
| 1 | la14 | 1037.01 | 62.08 | 1.71 | -0.107 | 0.089 |
| 1 | la15 | 1037.31 | 62.10 | 2.49 | -0.143 | 0.085 |
| 1 | la16 | 1037.74 | 62.12 | 1.65 | -0.087 | 0.074 |
| 1 | la17 | 1036.27 | 62.03 | 2.35 | -0.046 | 0.088 |
| 1 | la18 | 1036.60 | 62.05 | 2.72 | -0.102 | 0.134 |
| 1 | la19 | 1039.25 | 62.21 | 2.62 | -0.034 | 0.121 |

The control led by paired mean. The closest variant, la19,
converted one 64-column quarter before draining the last 192
columns. The improvement in instruction scheduling compared to
the serialized builds did not yield an advantage over the original
full-width kernel. Revert all column splits.

### Reversing the row groups

`rd2 30 8 0 rv0 rv1 rv2 rv3 rv4 rv5 rv6 rv7 rv8 rv9 rv10 rv11 rv12 rv19 rv26 rv33 rz0 rz1 rz2 rz3 rz4 rz5 rz6 rz7 rz8 rz9 rz10 rz11 rz12 rz13 rz14 rz15 rz16 rz17 rz18 rz19 rz20 rz21 rz22 rz23`

All 40 output hashes were 998c4a7c81eedd82. Median 1020 MHz
and 308.68 W, maximum 53 °C and mask 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | rv0 | 1022.39 | 61.20 | 1.53 | +0.000 | 0.000 |
| 1 | rv1 | 1017.13 | 60.89 | 1.35 | -0.314 | 0.148 |
| 1 | rv2 | 1022.56 | 61.21 | 0.66 | +0.042 | 0.168 |
| 1 | rv3 | 1022.60 | 61.22 | 1.29 | +0.076 | 0.133 |
| 1 | rv4 | 1021.55 | 61.15 | 1.30 | -0.135 | 0.069 |
| 1 | rv5 | 1020.30 | 61.08 | 0.92 | -0.165 | 0.159 |
| 1 | rv6 | 1016.82 | 60.87 | 0.56 | -0.478 | 0.146 |
| 1 | rv7 | 1020.53 | 61.09 | 0.84 | -0.105 | 0.070 |
| 1 | rv8 | 1008.23 | 60.35 | 0.86 | -1.267 | 0.167 |
| 1 | rv9 | 1011.76 | 60.57 | 1.09 | -0.941 | 0.185 |
| 1 | rv10 | 994.62 | 59.54 | 0.79 | -2.647 | 0.101 |
| 1 | rv11 | 998.90 | 59.80 | 0.84 | -2.306 | 0.121 |
| 1 | rv12 | 996.31 | 59.64 | 0.58 | -2.423 | 0.094 |
| 1 | rv19 | 1009.78 | 60.45 | 1.06 | -1.110 | 0.158 |
| 1 | rv26 | 1019.22 | 61.01 | 0.49 | -0.248 | 0.146 |
| 1 | rv33 | 1022.63 | 61.22 | 0.71 | +0.092 | 0.062 |
| 1 | rz0 | 1013.92 | 60.70 | 0.62 | -0.886 | 0.085 |
| 1 | rz1 | 1009.62 | 60.44 | 0.58 | -1.110 | 0.142 |
| 1 | rz2 | 1009.98 | 60.46 | 0.77 | -1.225 | 0.130 |
| 1 | rz3 | 1008.75 | 60.39 | 0.94 | -1.264 | 0.128 |
| 1 | rz4 | 1009.00 | 60.40 | 0.70 | -1.251 | 0.094 |
| 1 | rz5 | 1012.21 | 60.59 | 0.94 | -1.112 | 0.104 |
| 1 | rz6 | 1018.55 | 60.97 | 0.90 | -0.238 | 0.082 |
| 1 | rz7 | 1015.04 | 60.76 | 1.15 | -0.525 | 0.237 |
| 1 | rz8 | 1017.04 | 60.88 | 0.76 | -0.519 | 0.081 |
| 1 | rz9 | 1017.48 | 60.91 | 0.73 | -0.418 | 0.115 |
| 1 | rz10 | 1018.29 | 60.96 | 0.33 | -0.400 | 0.187 |
| 1 | rz11 | 1016.90 | 60.87 | 0.76 | -0.412 | 0.106 |
| 1 | rz12 | 1021.70 | 61.16 | 0.69 | +0.050 | 0.147 |
| 1 | rz13 | 1021.50 | 61.15 | 1.27 | -0.121 | 0.115 |
| 1 | rz14 | 1016.96 | 60.88 | 0.97 | -0.379 | 0.134 |
| 1 | rz15 | 1019.06 | 61.00 | 0.83 | -0.262 | 0.126 |
| 1 | rz16 | 1020.45 | 61.09 | 0.94 | -0.217 | 0.121 |
| 1 | rz17 | 1018.47 | 60.97 | 0.88 | -0.189 | 0.064 |
| 1 | rz18 | 995.77 | 59.61 | 0.80 | -2.455 | 0.171 |
| 1 | rz19 | 995.06 | 59.57 | 0.86 | -2.667 | 0.079 |
| 1 | rz20 | 995.11 | 59.57 | 0.82 | -2.596 | 0.081 |
| 1 | rz21 | 993.32 | 59.46 | 0.70 | -2.812 | 0.076 |
| 1 | rz22 | 993.16 | 59.45 | 0.43 | -2.810 | 0.151 |
| 1 | rz23 | 994.65 | 59.54 | 0.62 | -2.715 | 0.169 |

Pairs rv0/1 through rv10/11 use 128, 64, 32, 16, 8 and 4
iterations. Odd indices reverse the order. The remaining rv
variants use 4, 8, 16 or 32 steps, reverse the row groups and
restore normal weight priority on the last iteration.
In groups of six, rz uses 8, 16, 32 and 4 iterations. Each group
starts with unchanged cache policy then requests higher retention
for the last one, two or three outputs. The fifth case combines
two outputs with the final weight change, and the last case
uses normal priority on the final two outputs. Only the first
layer of the pair changes output priority.

The best paired mean was +0.092% with a 0.062 percentage point
standard error in rv33. Most shortened grids still lost throughput.
The expected advantage from reusing recent rows was insufficient.
Keep the original grid length and direction.

### Embedding results and continuity

`NPAIR=66 re 540 10 0 pe0 pe1 pe2 pe4 pe7 pe12 pe13 pe14`

`NPAIR=4 re 57 12 0 pe0 pe1 pe2 pe4 pe7 pe12 pe13 pe14`

Hash 2d320e112639bbb3 in all cases. The median for the whole
session was 1005 MHz and 223.75 W, maximum 51 °C, mask 0x4.
During the small grid the clock was stable at 1785 MHz. Each
launch embeds 202,752 rows. The peak column uses the full device
reference even in the eight-block experiment.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | pe0 | 225.54 | 13.50 | 3.12 | +0.000 | 0.000 |
| 1 | pe1 | 220.07 | 13.17 | 3.95 | -2.319 | 0.245 |
| 1 | pe2 | 230.37 | 13.79 | 2.71 | +1.917 | 0.607 |
| 1 | pe4 | 216.54 | 12.96 | 2.33 | -3.845 | 0.171 |
| 1 | pe7 | 219.44 | 13.14 | 3.60 | -2.866 | 0.262 |
| 1 | pe12 | 222.87 | 13.34 | 2.43 | -0.992 | 0.643 |
| 1 | pe13 | 222.58 | 13.32 | 4.57 | -1.918 | 0.900 |
| 1 | pe14 | 224.19 | 13.42 | 4.06 | -0.852 | 0.889 |
| 2 | pe0 | 31.60 | 1.89 | 0.11 | +0.000 | 0.000 |
| 2 | pe1 | 32.65 | 1.95 | 0.08 | +3.327 | 0.011 |
| 2 | pe2 | 27.10 | 1.62 | 0.10 | -14.232 | 0.009 |
| 2 | pe4 | 31.93 | 1.91 | 0.07 | +1.059 | 0.004 |
| 2 | pe7 | 32.23 | 1.93 | 0.04 | +2.007 | 0.006 |
| 2 | pe12 | 25.50 | 1.53 | 0.10 | -19.308 | 0.007 |
| 2 | pe13 | 32.17 | 1.93 | 0.04 | +1.810 | 0.008 |
| 2 | pe14 | 25.50 | 1.53 | 0.07 | -19.302 | 0.006 |

pe0 is the public embedding. pe1 generates both halves of X in
each block instead of copying across blocks. pe2 assigns a SHA
block to every thread and uses three multiply groups. pe4 uses
one narrow product at a time, pe7 submits two, pe12..14 overlap the
second multiply with the first conversion after the first drain.
None reached the target increase. Leave the two-group choice
unchanged.

At 1785 MHz the pe1 rate of 32.65 TOPS in eight blocks implies
17.86 bytes per SM cycle. That is close to the estimated 17.5
required for the six active producers, but assumes a continuous
input loop. In the cooperative kernel each band restarts with a
generation-only step. Move this work under the preceding band's
last computation. The first generation of the new band uses only
private shared memory, so the global slot still waits for every
consumer credit before a store. Compare the original eight blocks
and several earlier six-block schemes with this change. A saving
of two main steps could increase first-layer throughput by 1.4%.

### Capacity result

`rd 53 10 0 base du0 du1 du2 du3 du4 du5 du6 du7 du8 du9 du10 du11 du12 du13 du14 du15 du16 du17 du18 du19 du20 du21 du22 du23 du24 du25 du26 du27 du28 du29 du30 du31 du32 du33 du34 du35`

Median 945 MHz, 309.05 W, maximum 54 °C, mask 0x4. There
are 22 different hashes as expected for the deliberately changed
inputs and output locations. du0 and base both gave
8c7aa9b196a14b16. These are isolated diagnostics.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | base | 1021.24 | 61.13 | 3.12 | +0.000 | 0.000 |
| 1 | du0 | 1018.32 | 60.96 | 2.66 | -0.244 | 0.331 |
| 1 | du1 | 983.21 | 58.86 | 1.01 | -3.872 | 0.281 |
| 1 | du2 | 1047.02 | 62.68 | 2.49 | +2.470 | 0.267 |
| 1 | du3 | 1025.79 | 61.41 | 1.41 | +0.313 | 0.339 |
| 1 | du4 | 998.00 | 59.74 | 1.41 | -2.355 | 0.345 |
| 1 | du5 | 985.27 | 58.98 | 2.00 | -3.748 | 0.323 |
| 1 | du6 | 979.48 | 58.63 | 1.44 | -4.226 | 0.299 |
| 1 | du7 | 985.83 | 59.01 | 1.05 | -3.595 | 0.257 |
| 1 | du8 | 978.21 | 58.56 | 1.98 | -4.449 | 0.321 |
| 1 | du9 | 983.18 | 58.86 | 1.51 | -3.862 | 0.262 |
| 1 | du10 | 981.06 | 58.73 | 1.61 | -4.098 | 0.288 |
| 1 | du11 | 990.61 | 59.30 | 1.58 | -2.996 | 0.223 |
| 1 | du12 | 985.46 | 58.99 | 1.00 | -3.743 | 0.342 |
| 1 | du13 | 981.65 | 58.76 | 1.32 | -3.919 | 0.257 |
| 1 | du14 | 986.68 | 59.06 | 0.86 | -3.484 | 0.283 |
| 1 | du15 | 973.67 | 58.29 | 1.68 | -4.894 | 0.185 |
| 1 | du16 | 975.00 | 58.37 | 1.86 | -4.696 | 0.273 |
| 1 | du17 | 963.00 | 57.65 | 2.98 | -5.895 | 0.239 |
| 1 | du18 | 944.03 | 56.51 | 1.87 | -7.824 | 0.210 |
| 1 | du19 | 955.96 | 57.23 | 1.99 | -6.442 | 0.225 |
| 1 | du20 | 948.51 | 56.78 | 1.73 | -7.302 | 0.316 |
| 1 | du21 | 967.57 | 57.92 | 1.54 | -5.265 | 0.217 |
| 1 | du22 | 966.56 | 57.86 | 1.82 | -5.383 | 0.151 |
| 1 | du23 | 985.12 | 58.97 | 1.52 | -3.817 | 0.317 |
| 1 | du24 | 984.84 | 58.95 | 1.69 | -3.564 | 0.221 |
| 1 | du25 | 983.39 | 58.87 | 0.84 | -3.775 | 0.308 |
| 1 | du26 | 984.55 | 58.94 | 1.76 | -3.812 | 0.284 |
| 1 | du27 | 988.05 | 59.15 | 1.44 | -3.435 | 0.265 |
| 1 | du28 | 989.51 | 59.23 | 1.10 | -3.188 | 0.236 |
| 1 | du29 | 931.75 | 55.78 | 2.41 | -8.967 | 0.216 |
| 1 | du30 | 971.88 | 58.18 | 1.75 | -5.137 | 0.255 |
| 1 | du31 | 990.26 | 59.28 | 1.33 | -3.214 | 0.174 |
| 1 | du32 | 1001.15 | 59.93 | 1.11 | -2.005 | 0.299 |
| 1 | du33 | 1017.09 | 60.89 | 1.99 | -0.149 | 0.284 |
| 1 | du34 | 1004.93 | 60.16 | 1.83 | -1.586 | 0.175 |
| 1 | du35 | 995.75 | 59.61 | 1.78 | -2.668 | 0.174 |

The only sizeable gain comes from using one set of weights and
repeating addresses after a single step in du2. With the necessary
second set of weights the same layout in du4 lost 2.355% before
accounting for any producer-consumer barriers. du1 through du10
change weight count, ring depth and which side uses the short
range. du11..14 change which groups use the second set of weights,
du15..22 use different weight and activation eviction priorities,
and du23..28 rotate the starting panel by band. du29..32 change
sets every 1, 2, 4 and 8 iterations. du33..35 use an extra 4,
8 or 12 MiB. No new two-layer path is warranted from this result.

### Starting the next embedding before the turn

Each pair of producers executes three steps. Before the loop, a
separate generation step fills the first slot. Move this generation
under the last multiply of the preceding band. This saves one idle
iteration of the producer for each band after the first. If the
producer is on the critical path this could improve the first
product by about 0.5%, or permit six producers instead of eight.

`rf 62 10 0 fe0 fe12 fq7 fm10 ec0 ec1 ec2 ec3 ec4 ec5 ec6 ec7 ec8 ec9 ec10 ec11`

All 16 agreed on `bb76adadb6379860`. From 423 sensor samples the
median clock was 1,035 MHz and the median power was 308.26 W.
Maximum temperature was 54 °C and the throttle mask was 0x4.

| Test | Code | TOPS | Peak % | Spread % | Change % | SE |
|---|---|---:|---:|---:|---:|---:|
| 1 | fe0 | 971.97 | 58.18 | 0.80 | +0.000 | 0.000 |
| 1 | fe12 | 986.53 | 59.06 | 1.31 | +1.484 | 0.170 |
| 1 | fq7 | 976.77 | 58.47 | 1.26 | +0.502 | 0.161 |
| 1 | fm10 | 984.65 | 58.94 | 1.24 | +1.237 | 0.114 |
| 1 | ec0 | 985.63 | 59.00 | 0.77 | +1.400 | 0.140 |
| 1 | ec1 | 985.80 | 59.01 | 1.54 | +1.186 | 0.205 |
| 1 | ec2 | 974.22 | 58.32 | 1.04 | +0.138 | 0.122 |
| 1 | ec3 | 975.84 | 58.42 | 1.32 | +0.430 | 0.186 |
| 1 | ec4 | 982.24 | 58.80 | 1.10 | +0.991 | 0.158 |
| 1 | ec5 | 979.14 | 58.61 | 0.63 | +0.710 | 0.093 |
| 1 | ec6 | 979.91 | 58.66 | 0.87 | +0.839 | 0.117 |
| 1 | ec7 | 978.66 | 58.58 | 1.43 | +0.648 | 0.198 |
| 1 | ec8 | 979.11 | 58.61 | 0.95 | +0.865 | 0.149 |
| 1 | ec9 | 980.89 | 58.72 | 1.46 | +0.865 | 0.150 |
| 1 | ec10 | 980.82 | 58.71 | 0.87 | +0.957 | 0.134 |
| 1 | ec11 | 980.27 | 58.68 | 1.79 | +0.832 | 0.108 |

fe0 executes the original separate grids, fe12 the current
eight-producer layout. The six pairs of ec variants start with
fe12, fq7, fm5, fm8, fm10 and fm11 respectively. Even variants
compute slot parity from the band index and odd variants toggle a
bit on each iteration. None improved the mean against fe12.
Keep fe12 and its separate first step.

### Independent timing with AMX disabled

The ranked AMD processor lacks the AMX path. To measure this case
on the Xeon, disable the optional AMX helper for both workers in
development copies with the usual startup sleep removed. This
changes host code only. Check both workers with the same fresh
seed, first unit and length in each pair. Interleave orders. Also
repeat with 15 seconds of idle time and a 55 °C gate before each
solve, using cold.py. The optional helper and normal startup
interval remain available in the submitted code.

`REPS=5 UNITS=1267200 WARM=1 GATE=55 timeout -k2 114 python3 -u /workspace/mirror.py origoff entryoff`

`REPS=2 UNITS=4194304 WARM=0 GATE=55 timeout -k2 124 python3 -u /workspace/mirror.py origoff entryoff`

`REPS=4 UNITS=4194304 WARM=0 GATE=55 timeout -k2 463 python3 -u cold.py origoff entryoff`

Development binary SHA-256 values

* origoff `6e2c571e18606c01f00c07b2122b01c6dd237f3924c4a556af89d6399dd460d5`
* entryoff `b32377f49466b500fe6e6bf97b97cf3a3efee0d48a96e07f2cdb4c390b4725f1`

The change is a ratio of mean rates. For the standard error,
combine each run and the following reversed run in one pair and
take the sample deviation of these pairs' relative changes divided
by the square root of the pair count. This gives five, two and
four pairs respectively. Rates are medians, clock and power are
medians over calls, spread is the range divided by the median and
CPU and temperature use maxima.

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q4equal | entryoff | 10 | 1028.403 | 61.56 | 1.28 | 1035.0 | 308.25 | 54 | 0x4 | 0.0151 | +0.263 | 0.191 |
| q4equal | origoff | 10 | 1025.353 | 61.38 | 1.06 | 1016.2 | 308.63 | 54 | 0x4 | 0.0113 | +0.000 | 0.000 |
| q4hot | origoff | 4 | 1024.322 | 61.32 | 0.63 | 1005.0 | 308.57 | 54 | 0x4 | 0.0112 | +0.000 | 0.000 |
| q4hot | entryoff | 4 | 1028.044 | 61.54 | 0.42 | 1031.2 | 308.41 | 54 | 0x4 | 0.0114 | +0.387 | 0.231 |
| q4cold | origoff | 8 | 1051.873 | 62.97 | 0.67 | 1035.0 | 308.49 | 49 | 0x4 | 0.0116 | +0.000 | 0.000 |
| q4cold | entryoff | 8 | 1055.334 | 63.17 | 0.27 | 1065.0 | 308.41 | 47 | 0x4 | 0.0175 | +0.389 | 0.100 |


Both workers passed the 512-unit check in each comparison.
I checked the seed, first unit, count and digest of the complete
output for every measured call. They agreed for all 63,003,648
units across the 22 comparisons. In the first group entryoff
won on six of ten inputs, taking 26.621813 seconds in total
versus 26.691465 for origoff. It won all four hot calls
(35.281469 versus 35.418285 seconds) and all eight cooled calls
(68.691676 versus 68.959240 seconds). These are direct
development timings. The two full-length groups agree on an
advantage of about 0.39% on this 310 W device. The result supports
keeping the first product. It does not show a 1% improvement.
