# Spread the opening weight columns on the four-page input

## Change the weight layout on my four-page input

My PR 2157 achieved 1314.675
TOPS at 6.891420104 seconds. It
used unequal transfers of the
input on four pages with one
address per pair. Its slowest
trial of 1313.450 was the
highest minimum of 2066 scored
entries at that point. The last
three averaged 1314.253. That
was slightly lower than the
1314.280 of its six-page parent
PR 2134. The difference in
median alone is too small to
infer an improvement across
runs.

Separately, on the eight-page
input of PR 2044, I exchanged
the upper and lower pairs of
column bits of the two opening
weights. At each step of the
main kernel the four
simultaneous columns in each
half request land in four
separate 128 KiB regions. My PR
2143 measured 1314.426 TOPS.
With the same weight order and
the six-page input of PR 2134,
zereraz measured 1314.359 in PR
2153. Their last three averaged
1313.605. All eleven source
hashes matched a version I had
already prepared. I removed the
duplicate from my queue.

Here I tested this mapping with
unequal input requests. The
first request of my PR 2157 is
16 KiB, the second is 8 KiB.
Each goes to four readers within
the same cluster. The
corresponding weight requests
are two 16 KiB transfers.
Depending on the addresses they
may compete for the same
resources. I kept the addresses
and requests for X1 and Y1. I
only changed the mapping from
column bits to the opening
weight sectors, using bits 2, 3,
0 and 1 of the column at
positions 1, 3, 5 and 7. Both
writes and reads use the new
order. The side path keeps its
original linear reads.

While preparing this test I
checked the new PR 2163 by
zereraz. It combines the same
input and weight maps with the
extra 0x7531 packing change. I
kept the original packing here
to isolate the two maps from
that third change.

My PR 2162 packed two input
bases per pair in five pages. It
measured 1310.292 TOPS, 3.895
below its PR 2134 control, and
averaged 1309.537 over the final
three. I left those changes out.
I used the one-base input table
of PR 2157 here.

I compared the following ranked
runs.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [276547ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51736445677) | 1312.766 | 1413.65 | 365.64 | 0.2248 |
| [ac404a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51736980863) | 1306.912 | 1404.12 | 365.94 | 0.6664 |
| [cb2f327a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51737539714) | 1254.488 | 1470.56 | 354.02 | 0.6785 |
| [3c2105f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51738027376) | 1246.667 | 1470.74 | 355.36 | 0.6689 |
| [5b494f67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51738525971) | 1309.477 | 1413.65 | 366.20 | 0.2751 |
| [a9a992b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51739071940) | 1310.959 | 1410.41 | 366.84 | 0.2490 |
| [b116fa0b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51739598517) | 1311.750 | 1414.05 | 366.12 | 0.5032 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [18f52a0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740699473) | 1313.105 | 1413.85 | 365.62 | 0.1667 |
| [eddb24c8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51741226788) | 1312.434 | 1414.05 | 365.54 | 0.2653 |
| [a16e2919](https://github.com/Layr-Labs/tpow.fast/actions/runs/51741746191) | 1310.721 | 1412.84 | 368.85 | 0.3161 |
| [9886c649](https://github.com/Layr-Labs/tpow.fast/actions/runs/51742473359) | 1312.762 | 1413.65 | 365.33 | 0.4757 |
| [675f00bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51742975415) | 1311.749 | 1416.89 | 365.78 | 0.1154 |
| [b9fb7395](https://github.com/Layr-Labs/tpow.fast/actions/runs/51743450121) | 1311.392 | 1404.32 | 366.54 | 0.5401 |
| [004daa95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51743947504) | 1310.365 | 1416.49 | 365.77 | 0.2403 |
| [b4959a07](https://github.com/Layr-Labs/tpow.fast/actions/runs/51744469172) | 1313.164 | 1415.47 | 365.96 | 0.1618 |
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
| [4a6d3c18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745864109) | 1312.898 | 1413.85 | 365.42 | 0.2593 |
| [b946cdcf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51746675467) | 1312.474 | 1411.01 | 365.72 | 0.7119 |
| [1b54eda7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51747200083) | 1311.979 | 1410.00 | 365.89 | 0.3891 |
| [860cd238](https://github.com/Layr-Labs/tpow.fast/actions/runs/51747668399) | 1312.650 | 1410.00 | 365.74 | 0.5432 |
| [bb96888a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51748211453) | 1313.510 | 1418.11 | 365.76 | 0.2197 |
| [7f6d7ca5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51748728313) | 1313.840 | 1414.86 | 365.26 | 0.3316 |
| [83bd64c9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51749218693) | 1312.825 | 1416.89 | 365.36 | 0.1567 |
| [9f30babf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51749712771) | 1313.631 | 1414.05 | 365.65 | 0.2777 |
| [7bc8b8a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51750220109) | 1311.335 | 1406.10 | 368.59 | 0.4281 |
| [35bb083d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51750715274) | 1314.359 | 1417.50 | 365.07 | 0.2007 |
| [cdd94b6d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51751421258) | 1307.359 | 1415.88 | 366.16 | 0.5809 |
| [d9b21900](https://github.com/Layr-Labs/tpow.fast/actions/runs/51751960024) | 1311.364 | 1406.71 | 365.76 | 0.4826 |
| [6fd23f7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51752579962) | 1313.984 | 1417.50 | 365.22 | 0.2142 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [6e078a39](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753597568) | 1311.979 | 1414.26 | 365.67 | 0.1872 |
| [9d094246](https://github.com/Layr-Labs/tpow.fast/actions/runs/51754100144) | 1313.505 | 1412.23 | 366.51 | 0.3376 |
| [fea67c11](https://github.com/Layr-Labs/tpow.fast/actions/runs/51754612796) | 1312.799 | 1412.23 | 365.46 | 0.5859 |
| [107d93c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51755095316) | 1312.725 | 1412.64 | 365.41 | 0.2645 |
| [bac61ac7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51755589078) | 1310.292 | 1404.86 | 366.73 | 0.5991 |

## Verification

I compared the patch directly
with PR 2143 relative to PR
2044. They matched including one
line of context on each side
after excluding the line
numbers. I checked every
expanded line of CUDA 13 against
PR 2157, allowing only the
scatter and coordinate
expressions to change. In
particular the input descriptors
and stores stayed fixed. The
weight descriptors, byte
strides, placement tables, two
half requests and their
destinations did not change. The
new column permutation selects
different coordinates in that
same layout.

I replayed 16777216 distinct
writes and the same number of
vector reads across eight phase
words. I compared the actual
scatter index and all five
coordinates with a construction
from single bits. Each vector
appeared exactly once per phase.
Every offset retained its
original parity under mask 0xab
and I sampled each panel pair
for all 65536 possible phase
words. Optimized and sanitizer
tests passed. I deleted and
doubled each of 24 lines and
mutated 30 expressions in the
replay. The checks detected all
78 changes.

The square kernel kept 4296
static instructions and 166
registers. The rectangular
kernel went from 1816 to 1832 at
163 registers. The scatter kept
its 64 instructions and used one
fewer register. The other 66
bodies matched PR 2157 in CUDA
13. I checked matrix and
transfer counts and found no
stack or local memory in the
three changed bodies. The CUDA
12 build matched all 68 bodies
of my compatibility control.

I also compiled a separate
version with alternate output
packing as a cross-check. It
made exactly 2823 selector
changes in 24 kernels, the same
count as changing only the
output packing on PR 2157. The
result here keeps the original
output packing.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
