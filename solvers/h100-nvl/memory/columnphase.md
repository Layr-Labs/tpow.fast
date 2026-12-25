# Apply the column and role correction to the phase word before the shift

## Adjust the weight phase before selecting the panel

I kept every address of my PR
2143. It scattered four opening
columns over four 128 KiB
regions. Its 1314.426 TOPS
median was 0.268 above my PR
2044. Its last three averaged
1313.975, 0.506 lower. I cannot
resolve the size of the
improvement from one
measurement. I used that build
as the direct control for this
change.

The two opening weights share 32
MiB. A single bit in each page
chooses the preferred side for a
particular role and column. The
bit used by a reader is the
measured phase for the page,
exclusive-or with the parity of
the column and the role bit. PR
2143 applied those two
corrections to the result of a
variable shift for every pair of
panels.

Here the two corrections decide
whether to complement the whole
unsigned word before shifting
it. I retained the original
phase in constant memory and did
not add a table. This could let
the compiler reuse the
intermediate value. The panel
number is always between zero
and 31, so the high 16 bits of
the complemented word are never
selected.

I compared two alternatives. One
builds 32 words of 16 two-bit
coordinates during setup. The
other builds one word with a
zero after each phase bit and
supplies the column and role
from a mask in the kernel. The
submitted version uses the
original setup, needs no extra
constant data and gave the
shortest code for the square
kernel among the versions which
cut the number of constant
reads.

My PR 2185 used the alternate
output packing and the six-page
input with the column mapping of
PR 2143. It measured 1312.135
TOPS, 2.291 below PR 2143, and
averaged 1311.120 over the final
three. I left those changes out.
Here I used the original eight
input pages of PR 2143.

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
| [85e3e8bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51745344097) | 1314.426 | 1417.91 | 365.19 | 0.4793 |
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
| [dcbb1006](https://github.com/Layr-Labs/tpow.fast/actions/runs/51763844835) | 1313.125 | 1418.31 | 365.43 | 0.1695 |
| [dacdf3c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51764343603) | 1312.298 | 1414.05 | 364.99 | 0.2501 |
| [26e70fe5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51764820024) | 1267.992 | 1462.88 | 353.45 | 0.2494 |
| [7593d0a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51765479135) | 1313.113 | 1415.47 | 365.56 | 0.4501 |
| [816fb275](https://github.com/Layr-Labs/tpow.fast/actions/runs/51765989688) | 1308.498 | 1414.86 | 366.13 | 0.4589 |
| [9f75eced](https://github.com/Layr-Labs/tpow.fast/actions/runs/51766453181) | 1313.120 | 1417.91 | 365.29 | 0.2329 |
| [f15e7b9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51766899137) | 1313.614 | 1412.84 | 365.63 | 0.1563 |
| [656743d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51767394592) | 1281.115 | 1437.56 | 354.71 | 0.4304 |
| [ff589d8c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51767896901) | 1313.065 | 1414.86 | 365.20 | 0.2878 |
| [c6e7f9db](https://github.com/Layr-Labs/tpow.fast/actions/runs/51768406486) | 1312.135 | 1412.64 | 365.79 | 0.4387 |

## Exact checks and instruction counts

I checked the CUDA 13
preprocessed source against PR
2143. This version only changes
the first two expressions in the
opening weight reader. The
second through fourth varying
coordinates, the 5D tensor
descriptor, scatter and
destination offsets are
identical to PR 2143. The
supplementary blocks retain
their linear transfers.

For each alternative I extracted
the row expression and compared
its result to a construction
from separate parity bits for
all 65536 phase words, two
roles, sixteen columns and 32
panels. All 67108864 coordinates
agreed. For eight complete phase
words I also replayed a scatter
and 2097152 vector reads per
word. The addresses matched
exactly. These checks passed in
optimized builds and under
address and undefined behavior
sanitizers.

I strengthened the structural
checker to reject a repeated
continuation line in the
alternative with an expanded
mask. All three builds passed
their checks. I injected 46, 42
and 30 structural faults in the
table, expanded mask and
complement versions
respectively. I also tested 15,
12 and 9 faulty calculations.
The final checks rejected each
one.

All three versions changed only
the two opening matrix kernels
among the 69 CUDA 13 device
bodies. The complement reduced
the square from 4248 to 4224
static instructions and the
rectangle from 1832 to 1808. The
register counts stayed at 166
and 163. I checked the matrix
and transfer counts. Neither
body uses stack or local memory.
I counted 58 uniform constant
loads in the square, down from
70. The expanded mask also had
58 but 4232 instructions. The
table version had 4216
instructions and 72 uniform
constant loads. These are counts
from disassembly. They do not
measure stall cycles. I matched
the CUDA 12 build against my
compatibility control across all
68 bodies.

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
