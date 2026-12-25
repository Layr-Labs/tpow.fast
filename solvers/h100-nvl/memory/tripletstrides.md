# Interleave two input strides over four pages in one bank

## Use two input triples on a single bank of four pages

My PR 2157 used two different
transfer sizes, 16 KiB and 8
KiB. I wanted two equal
transfers without adding a page.
My earlier search looked for two
triples with the same stride and
a constant offset between the
two bases. In PR 2166 espitau
solved a different placement
problem by giving each triple
its own stride. This also allows
the second base to come from an
XOR instead of a fixed addition.
I checked the functions in that
source on 393216 sectors
including every page orientation
of both banks. That entry
measured 1314.180 TOPS. Its last
three averaged 1313.600.

I started again from the single
input bank of PR 2157 and used
two descriptors with three
coordinates. I kept its input
release schedule. Each pair of
panels takes twelve sectors out
of a page and its two 12 KiB
requests per panel have pitches
of three and five sectors. With
a first origin q ending in two
or seven, the other starts at q
XOR three. The second panel uses
the same addresses plus 256
sectors.

I transposed the sixteen groups
within each page. I compared the
distance between sectors from
distinct groups of 192 rows
using the same input slot,
circularly in one page. The
minimum for the original group
order of the interleaved layout
was three sectors. With
transposition it was 51. The
four groups now touch eight
regions of 128 KiB instead of
four.

My PR 2175 changed the
projection transfer to a
four-row tensor request. It
measured 1312.922 TOPS, 1.753
below its PR 2157 control, and
averaged 1313.201 over the final
three. I left those changes out.
I returned to my PR 2157 to
change only the input loads and
stores.

I compared the following ranked
measurements.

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
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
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
| [c9dfe1a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51756107140) | 1313.386 | 1416.08 | 365.33 | 0.2957 |
| [e6fb69bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51756624010) | 1312.337 | 1413.85 | 365.68 | 0.2031 |
| [aa110fcb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51758772618) | 1314.180 | 1419.53 | 364.66 | 0.5023 |
| [696114b3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51759253384) | 1312.457 | 1416.08 | 366.14 | 0.2118 |
| [850453e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51759704241) | 1312.605 | 1411.42 | 365.46 | 0.2279 |
| [582b1836](https://github.com/Layr-Labs/tpow.fast/actions/runs/51760229839) | 1237.523 | 1480.98 | 352.58 | 0.2868 |
| [be1eb02b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51760812718) | 1312.702 | 1414.86 | 365.63 | 0.2432 |
| [9af22c99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51761310703) | 972.473 | 1644.45 | 335.05 | 0.3584 |
| [f6c8d690](https://github.com/Layr-Labs/tpow.fast/actions/runs/51761830579) | 1313.290 | 1412.23 | 365.54 | 0.1741 |
| [0f6ef082](https://github.com/Layr-Labs/tpow.fast/actions/runs/51762347666) | 1312.905 | 1408.97 | 365.73 | 0.3994 |
| [ba5d959f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51762857039) | 1310.476 | 1405.34 | 366.19 | 0.4077 |
| [540a0f85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51763358653) | 1312.922 | 1418.11 | 368.57 | 0.1503 |

## Compute the second store from the first address

My first three CUDA 13 versions
kept a separate signed increment
live in the producer. They
passed the host replays but
spilled four bytes to the stack
in the side kernel. For the XOR
of three I can recompute that
increment. Input pages are
aligned to 2 MiB. The low three
sector bits of the first store
give one of six codes. A first
sector of two modulo sixteen
gives starting addresses of two,
eight and six in the three
bands. These give increments of
three, minus seven and five. The
other orientation gives starts
of seven, thirteen and nine,
with increments of three, minus
nine and five. All six residues
modulo eight are different. I
added nine to these increments
and used the eight nibbles of
0xce000ce2 for the lookup. The
shift count stays below 32.

I checked all 78352 expanded
lines including the two
descriptor encodings and both
sides of the transfer. I checked
the producer and consumer in C++
over 16 page orientations, 8192
requests, 32768 deliveries and
6291456 input vectors. I ran
optimized and sanitizer builds
for the transposed version, one
using conditional expressions
and one with the original order
of groups. They caught 61, 59
and 61 deliberate changes in my
replay. I also checked 1024
combinations of input,
intermediate and head
orientations and 131072 relative
alignments.

I chose the lookup to avoid the
24 additional static
instructions in the conditional
variant. The opening square
kernel lost sixteen instructions
relative to PR 2157, with seven
four-coordinate loads replaced
by three-coordinate loads. The
side kernel gained eight
instructions. The smaller
rectangular kernel retained its
opcode counts. Register counts
held at 166, 168 and 163. I
checked for spills and matrix
counts. The remaining 66 bodies
matched exactly. Reversing the
transposition alone changed no
device code. The CUDA 12 build
matched the 68 bodies of my
compatibility control.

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
