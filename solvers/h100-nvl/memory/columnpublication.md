# Publishing one column group at a time, 19 Dec UTC

The two-prefill sliding pair uses a 48-publication
counter for each 192-row tile. Every first reader
request waits for 15 columns that are not needed
yet. Try splitting publication by two, four,
eight or sixteen groups. The first and last column
clusters visited change with the XOR traversal.
A consumer needs only three, six, twelve or 24
warpgroup publications for a group. Acquire at
the start of the corresponding visits. The
backward permission is still based on all sixteen
readers reaching the same transfer. Costs include
the extra acquires, proxy fences and counter
addresses. The return must always follow the
responses for all potentially overlapping slots,
and all publications of all groups must precede
writing the result back in place. Validate the
exact dependency order, physical addresses and
the number of publishers again.

Measured trclk8 was at 52,063 producer cycles
per tile against 49,850 in the ordinary product.
Target 300 cycles of the difference from a shorter
acquire path or a smaller spread between the
time the seven clusters can begin their new
iteration. That is about 0.4% on the pair at
a fixed clock, though the power-limited clock
could respond in either direction. Start with
the unmodified publication point and L=4.
Check a single block publication against the
warpgroup case and use fresh full activations
in all timings.

The command
`g++ -std=c++17 -O3 -Wall -Wextra -I "$src" links52a.cpp -o links52a && ./links52a`
passed 280 placements covering 9,461,760 tiles,
151,388,160 stages and 43,008,000 peer checks.
For every row it also matched each publication
group of distinct columns with the visits
requiring that group, requiring each group
once before use and all 16 columns by completion.
The dependency model still requires all groups
before the first use even though the actual
kernels may proceed earlier.

tpost0..3 split publication into two, four,
eight and sixteen groups for L=4. tpost4..7
use the same order with one publishing thread
per block. tpost8..15 repeat these for L=8.
CUDA 13.4.92 compiled all sixteen without
spills or C7519, using 161 registers for
warpgroup and 159 for block publication.

## First measurements

Use the [same rental](combinedpair.md) and
placement 0145236. The 570.195.03 driver needed
a CUDA 12.8 build. For the shared modules use
`nvcc -O3 -std=c++17 -gencode arch=compute_90a,code=sm_90a -lineinfo -I "$worker" -I "$src" -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v -Xcompiler=-fPIC -shared --cudart shared "$f.cu" -L "$root/lib" -o "$tmp/bin128/$f.so"`.
All new shared modules used 160 registers with
zero handoff stack, spills or C7519. Each byte
comparison covers 830,472,192 output bytes.
See [triplecredits.md](triplecredits.md) for
table definitions. The timed scan started after
the GPU reached 62 °C or lower, but later reached
85 °C with thermal limiting. Keep only the
correctness result. Do not rank the timings.

```
VERIFY=1 RAND=526318 timeout -k2 41 /workspace/scope/rd46 1 4 0 pairfour_0145236_8_0 trio0_0145236_8_0 troll12_0145236_8_0 troll13_0145236_8_0 tpost0_0145236_8_0 tpost1_0145236_8_0 tpost2_0145236_8_0 tpost3_0145236_8_0 tpost4_0145236_8_0 tpost5_0145236_8_0 tpost6_0145236_8_0 tpost7_0145236_8_0 tpost8_0145236_8_0 tpost9_0145236_8_0 tpost10_0145236_8_0 tpost11_0145236_8_0 tpost12_0145236_8_0 tpost13_0145236_8_0 tpost14_0145236_8_0 tpost15_0145236_8_0
VERIFY=1 RAND=52712 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0145236_8_0 trio0_0145236_8_0 troll12_0145236_8_0 troll13_0145236_8_0 tpost0_0145236_8_0 tpost1_0145236_8_0 tpost2_0145236_8_0 tpost3_0145236_8_0 tpost4_0145236_8_0 tpost5_0145236_8_0 tpost6_0145236_8_0 tpost7_0145236_8_0 tpost8_0145236_8_0 tpost9_0145236_8_0 tpost10_0145236_8_0 tpost11_0145236_8_0 tpost12_0145236_8_0 tpost13_0145236_8_0 tpost14_0145236_8_0 tpost15_0145236_8_0
```

All 20 kernels agreed on the initial input,
four more inputs and another independent input
under memcheck. Memcheck reported zero errors.

`RAND=528195 timeout -k3 45 /workspace/scope/rd46 6 10 0 pairfour_0145236_8_0 trio0_0145236_8_0 troll12_0145236_8_0 troll13_0145236_8_0 tpost0_0145236_8_0 tpost1_0145236_8_0 tpost2_0145236_8_0 tpost3_0145236_8_0 tpost4_0145236_8_0 tpost5_0145236_8_0 tpost6_0145236_8_0 tpost7_0145236_8_0 tpost8_0145236_8_0 tpost9_0145236_8_0 tpost10_0145236_8_0 tpost11_0145236_8_0 tpost12_0145236_8_0 tpost13_0145236_8_0 tpost14_0145236_8_0 tpost15_0145236_8_0`

109 samples, 945.0 MHz, 304.48 W, 85 °C, mask 0x25.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| pairfour_0145236_8_0 | 938.49 | 56.18 | 11.47 | +0.000 | 0.000 |
| tpost5_0145236_8_0 | 919.70 | 55.06 | 21.11 | -0.787 | 1.242 |
| troll13_0145236_8_0 | 943.04 | 56.45 | 16.24 | -1.150 | 1.375 |
| tpost4_0145236_8_0 | 933.00 | 55.85 | 17.66 | -1.171 | 0.961 |
| tpost9_0145236_8_0 | 928.29 | 55.57 | 12.95 | -1.410 | 0.672 |
| troll12_0145236_8_0 | 921.62 | 55.17 | 10.17 | -1.503 | 0.753 |
| tpost13_0145236_8_0 | 919.47 | 55.04 | 15.11 | -1.534 | 0.795 |
| tpost8_0145236_8_0 | 909.25 | 54.43 | 15.88 | -1.694 | 0.863 |
| trio0_0145236_8_0 | 913.34 | 54.67 | 12.25 | -1.984 | 0.615 |
| tpost6_0145236_8_0 | 926.06 | 55.44 | 16.75 | -2.057 | 0.830 |
| tpost2_0145236_8_0 | 915.37 | 54.80 | 15.23 | -2.097 | 0.787 |
| tpost10_0145236_8_0 | 917.58 | 54.93 | 10.52 | -2.149 | 0.804 |
| tpost14_0145236_8_0 | 913.06 | 54.66 | 16.44 | -2.255 | 1.376 |
| tpost1_0145236_8_0 | 899.34 | 53.84 | 15.69 | -2.385 | 0.416 |
| tpost0_0145236_8_0 | 907.13 | 54.30 | 12.55 | -2.605 | 0.868 |
| tpost12_0145236_8_0 | 905.82 | 54.22 | 13.31 | -2.689 | 0.416 |
| tpost15_0145236_8_0 | 900.70 | 53.92 | 14.85 | -3.273 | 0.820 |
| tpost3_0145236_8_0 | 904.10 | 54.12 | 17.07 | -3.544 | 0.698 |
| tpost11_0145236_8_0 | 908.72 | 54.40 | 12.34 | -4.096 | 0.508 |
| tpost7_0145236_8_0 | 891.05 | 53.34 | 11.53 | -4.347 | 0.324 |

## Repeat on the second card

The [complete worker notes](combinedpair.md)
give the control, 310 W limit and driver
595.112.13. CUDA 13.4.92, sm_90a and the
flags in [triples.md](triples.md). Placement
0124563. No thermal limiting in this repeat.

```
VERIFY=1 RAND=536318 timeout -k2 41 /workspace/scope/rd46 1 4 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll12_0124563_8_0 troll13_0124563_8_0 tpost0_0124563_8_0 tpost1_0124563_8_0 tpost2_0124563_8_0 tpost3_0124563_8_0 tpost4_0124563_8_0 tpost5_0124563_8_0 tpost6_0124563_8_0 tpost7_0124563_8_0 tpost8_0124563_8_0 tpost9_0124563_8_0 tpost10_0124563_8_0 tpost11_0124563_8_0 tpost12_0124563_8_0 tpost13_0124563_8_0 tpost14_0124563_8_0 tpost15_0124563_8_0
VERIFY=1 RAND=53278 timeout -k2 48 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd46 1 0 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll12_0124563_8_0 troll13_0124563_8_0 tpost0_0124563_8_0 tpost1_0124563_8_0 tpost2_0124563_8_0 tpost3_0124563_8_0 tpost4_0124563_8_0 tpost5_0124563_8_0 tpost6_0124563_8_0 tpost7_0124563_8_0 tpost8_0124563_8_0 tpost9_0124563_8_0 tpost10_0124563_8_0 tpost11_0124563_8_0 tpost12_0124563_8_0 tpost13_0124563_8_0 tpost14_0124563_8_0 tpost15_0124563_8_0
```

All kernels matched the reference on five
full inputs and one more under memcheck.
The error count was zero.

`RAND=535295 timeout -k3 124 /workspace/scope/rd46 18 12 0 pairfour_0124563_8_0 trio0_0124563_8_0 troll12_0124563_8_0 troll13_0124563_8_0 tpost0_0124563_8_0 tpost1_0124563_8_0 tpost2_0124563_8_0 tpost3_0124563_8_0 tpost4_0124563_8_0 tpost5_0124563_8_0 tpost6_0124563_8_0 tpost7_0124563_8_0 tpost8_0124563_8_0 tpost9_0124563_8_0 tpost10_0124563_8_0 tpost11_0124563_8_0 tpost12_0124563_8_0 tpost13_0124563_8_0 tpost14_0124563_8_0 tpost15_0124563_8_0`

348 samples, 1035.0 MHz, 307.99 W, 72 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| tpost14_0124563_8_0 | 1003.17 | 60.05 | 1.45 | +2.024 | 0.218 |
| tpost5_0124563_8_0 | 1002.06 | 59.99 | 2.07 | +1.916 | 0.271 |
| tpost1_0124563_8_0 | 1001.26 | 59.94 | 2.68 | +1.877 | 0.126 |
| troll12_0124563_8_0 | 999.64 | 59.84 | 2.14 | +1.814 | 0.249 |
| tpost4_0124563_8_0 | 1002.91 | 60.04 | 1.80 | +1.798 | 0.245 |
| tpost9_0124563_8_0 | 999.87 | 59.85 | 1.66 | +1.743 | 0.355 |
| tpost12_0124563_8_0 | 1002.64 | 60.02 | 2.90 | +1.738 | 0.220 |
| tpost13_0124563_8_0 | 999.59 | 59.84 | 1.53 | +1.674 | 0.288 |
| tpost0_0124563_8_0 | 998.82 | 59.79 | 2.00 | +1.630 | 0.372 |
| tpost2_0124563_8_0 | 996.01 | 59.62 | 1.76 | +1.623 | 0.196 |
| tpost6_0124563_8_0 | 997.02 | 59.68 | 2.28 | +1.605 | 0.247 |
| tpost8_0124563_8_0 | 996.77 | 59.67 | 2.38 | +1.584 | 0.200 |
| troll13_0124563_8_0 | 998.98 | 59.80 | 2.11 | +1.569 | 0.236 |
| tpost10_0124563_8_0 | 998.95 | 59.80 | 1.60 | +1.552 | 0.292 |
| tpost7_0124563_8_0 | 993.74 | 59.49 | 1.66 | +1.246 | 0.081 |
| tpost11_0124563_8_0 | 994.68 | 59.54 | 2.51 | +1.122 | 0.261 |
| tpost15_0124563_8_0 | 992.70 | 59.43 | 2.67 | +0.958 | 0.275 |
| trio0_0124563_8_0 | 990.52 | 59.29 | 1.88 | +0.928 | 0.210 |
| tpost3_0124563_8_0 | 992.48 | 59.41 | 2.16 | +0.813 | 0.171 |
| pairfour_0124563_8_0 | 984.65 | 58.94 | 2.08 | +0.000 | 0.000 |

The winning configuration in this scan was
tpost14, with eight groups, L=8 and one
publication per block. Compared with troll12
its result is +0.207%, SE 0.198, with four of six
positive pairs. tpost5 gained 0.100%, SE 0.219
and tpost1 gained 0.066%, SE 0.317. Both won
only three pairs. Keep the simpler single
publication counter. The additional acquisitions
did not pay off reliably.
