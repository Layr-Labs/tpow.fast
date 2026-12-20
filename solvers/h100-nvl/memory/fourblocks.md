# Sharing more inputs among the last four blocks, 2026-12-19 UTC

## Hypothesis before editing

The four-block kernels in [the short projection](shortcycles.md)
ran about 52 microseconds late on one 310 W NVL and 69 microseconds
late on the [700 W SXM](fastclock.md). They share the input of
each pair of CTAs but do two private weight loads per stage.
A 2 by 2 cluster would halve the global reads of weights
in the main part of both visits. Saving 450 cycles per tile
over 248 total iterations would close this gap at 1.6 GHz if
the last four blocks remain on the critical path. Larger clusters
must still launch concurrently with the 16-block independent
reader, and more multicast peers can delay retirement.

Start from sc95a. Keep its assigned 31 rows and the same two
stream launches. Compare changing either or both to a 1 by 4
cluster, then a 2 by 2 cluster. Keep the two 128-column slabs
in each transfer and retain stationary weights when possible.
A 1 by 4 cluster splits each input panel equally between two
senders. In a 2 by 2 cluster, visit rows 0 to 29 in pairs with
two columns at a time. On the final four visits all four blocks
use row 30 and different columns, so each sends both weight
panels locally. Keep the empty notifications to the old weight
peers even for these four visits. Also test 4 by 1, using groups
of four rows for the first 28 and doing the remaining three
individually, and compare the direction of the row walk. Check
every tile, panel, bias bank and retained operand as well as
device results before selecting a candidate.

## Host checks

Use the first digit for rows and the second for columns in the
cluster. The original 12 runs two clusters. The other shapes use
one cluster. Columns retain weights across rows and rows retain
inputs at a change in direction. In the 22 and 41 schedules the
last odd rows change columns on every visit and can reuse the
first two stages of input for H3, and one for H4, apart from the
first visit to a row.

I built host checks with `g++ -std=c++17 -O1 -Wall "$f" -o
"$tmp/check109" && "$tmp/check109"` using the actual Tile,
transfer, and short_run definitions for each candidate. Both
products covered the 31 by 16 tiles exactly once per version,
with sixteen different stages per visit. Bias loads stayed
on the alternate bank. The checks compared retained operands
to the corresponding previous panel, required that multicast
peers agree on requests, and matched every total byte count and
number of release arrivals. Counts are the number of skipped
weight or input stages summed across all four blocks.

| Build | H3 | H4 | Alternate direction | H3 W | H3 X | H4 W | H4 X |
|---|---:|---:|---|---:|---:|---:|---:|
| ax109a | 14 | 12 | yes | 960 | 24 | 960 | 12 |
| ax109b | 12 | 14 | yes | 960 | 24 | 960 | 12 |
| ax109c | 14 | 14 | yes | 960 | 24 | 960 | 12 |
| ax109d | 22 | 12 | yes | 896 | 80 | 960 | 12 |
| ax109e | 12 | 22 | yes | 960 | 24 | 896 | 40 |
| ax109f | 22 | 22 | yes | 896 | 80 | 896 | 40 |
| ax109g | 22 | 22 | no | 896 | 24 | 896 | 12 |
| ax109h | 41 | 41 | yes | 768 | 192 | 768 | 96 |
| ax109i | 22 | 14 | yes | 896 | 80 | 960 | 12 |
| ax109j | 14 | 22 | yes | 960 | 24 | 896 | 40 |
| ax109k | 41 | 22 | yes | 768 | 192 | 896 | 40 |
| ax109l | 22 | 41 | yes | 896 | 80 | 768 | 96 |

## Relation to the earlier four-block experiments

[The 310 W test](fourprojection.md) already measured 14 on
both, 22 on both, the two 22/12 mixtures and a forward 22.
The shorter finish with 22 on both did not improve on sc95a.
Here use them as timing controls on the 700 W board. The
higher clock had the opposite effect on the worker comparison
and increased the lag of the four blocks. The 41 schedules,
the mixtures of 22 and 14, and changing only one kernel to
14 test different ways of balancing the two streams. Do not
carry over any positive difference without a repeat.

## Compiler

The isolated CUDA 12.8.93 build using `nvcc -O3 -std=c++17
-arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v
-Xcompiler=-fPIC -shared --cudart shared` and the worker,
solver and CUTLASS v3.9.2 include paths reported no spills or
WGMMA serialization warnings. All the co_pair kernels used 158
registers. The four-block kernels used 154 to 162. The disassembly scan of
all five kernels in every build
found no suspect overwrites of live uniform registers on
divergent polling paths.

## Device checks

NVIDIA H100 80GB HBM3 at the default 700 W, driver 595.112.07, Intel Xeon
Platinum 8480C. Development tests only. Initial control from the
unmodified solver on CUDA 13.4.92, using `REPS=1 UNITS=4194304 WARM=0
GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig`. Both calls
passed. Median 1,675.706 TOPS or 84.67% of nominal peak, spread 0.280%,
1,627.5 MHz, 698.41 W, 51 °C maximum, mask 0x4, maximum 1.7373 CPU cores.
The assignment sweep `timeout -k3 62 /workspace/scope/weights8 10 6
1087537 1 48` picked 0124563 on all ten rounds.

```
VERIFY=1 DIRECT=1 RAND=1093564 timeout -k2 93 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd95 1 1 1 prhead0_0124563_8_0 sc95a_0124563_8_0 ax109a_0124563_8_0 ax109b_0124563_8_0 ax109c_0124563_8_0 ax109d_0124563_8_0 ax109e_0124563_8_0 ax109f_0124563_8_0 ax109g_0124563_8_0 ax109h_0124563_8_0 ax109i_0124563_8_0 ax109j_0124563_8_0 ax109k_0124563_8_0 ax109l_0124563_8_0
VERIFY=1 RAND=1097392 timeout -k2 109 /workspace/scope/rd95 1 1 1 $cases
```

For the grid, include prhead0 and sc95a in order 0124563, then the
twelve ax109 cases for each of the 35 assignments of three
reader groups out of seven. Encode readers as 456 in order, and
the writers in the remaining four positions as 0123 in order.
The seven digits replace 0124563 in each name above for that group.
Both the initial and next input compare all 25,952,256 bytes,
including the complete projection buffer.

The sanitizer comparison and the layout grid passed. No memory errors were
reported. The grid contained 422 entries, including the two controls.

## Graph comparisons

Include both hidden layers and all projection contributions. Exclude input
generation, earlier layers and final digest. Time captured graphs with
CUDA events, shuffle the workers and reverse on the second member of each
pair. The percentage change is the average gain on the sums in the paired
trials. SE in percentage points, nominal peak 1979 TOPS. No CPU samples.

`RAND=1098321 timeout -k3 113 /workspace/scope/rd54 18 16 1 sc95a_0124563_8_0 prhead0_0124563_8_0 ax109a_0124563_8_0 ax109b_0124563_8_0 ax109c_0124563_8_0 ax109d_0124563_8_0 ax109e_0124563_8_0 ax109f_0124563_8_0 ax109g_0124563_8_0 ax109h_0124563_8_0 ax109i_0124563_8_0 ax109j_0124563_8_0 ax109k_0124563_8_0 ax109l_0124563_8_0`

191 samples, 1605.0 MHz, 699.72 W, 60 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| prhead0_0124563_8_0 | 1668.28 | 84.30 | 4.72 | +1.472 | 0.079 |
| ax109i_0124563_8_0 | 1654.45 | 83.60 | 1.30 | +0.627 | 0.094 |
| ax109f_0124563_8_0 | 1656.31 | 83.69 | 2.54 | +0.604 | 0.131 |
| ax109g_0124563_8_0 | 1654.71 | 83.61 | 2.68 | +0.560 | 0.136 |
| ax109d_0124563_8_0 | 1651.68 | 83.46 | 3.36 | +0.514 | 0.153 |
| ax109e_0124563_8_0 | 1651.43 | 83.45 | 1.65 | +0.481 | 0.104 |
| ax109c_0124563_8_0 | 1654.66 | 83.61 | 3.23 | +0.459 | 0.114 |
| ax109j_0124563_8_0 | 1650.45 | 83.40 | 4.58 | +0.435 | 0.171 |
| ax109a_0124563_8_0 | 1652.05 | 83.48 | 3.88 | +0.395 | 0.093 |
| ax109k_0124563_8_0 | 1649.66 | 83.36 | 2.14 | +0.341 | 0.169 |
| ax109l_0124563_8_0 | 1649.95 | 83.37 | 1.09 | +0.319 | 0.098 |
| ax109b_0124563_8_0 | 1652.25 | 83.49 | 4.56 | +0.258 | 0.140 |
| ax109h_0124563_8_0 | 1645.89 | 83.17 | 5.51 | +0.016 | 0.120 |
| sc95a_0124563_8_0 | 1646.54 | 83.20 | 1.01 | +0.000 | 0.000 |

## Decision

The 22 then 14 case led the paired control by 0.627% with SE 0.094
at 700 W. Two 22 launches gained 0.604% with SE 0.131. The simpler
14 then 14 gained 0.459%, even with fewer saved reads. This differs
from the 310 W result. The order of these three by itself is weak
evidence. The independent products still gained 1.472%. The
[cycle samples](depthcycles.md) confirm that the four blocks
moved off the critical path at high clocks with either 14 or 22
on both. Follow up with [more capacity](deeperrows.md).
