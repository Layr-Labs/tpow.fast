# Use 48 logical resets after the regular fourth layer projection on PR 1964

## Test the fourth layer independently

Starting from the eleven files
of zereraz PR 1964, I used the
range helper and truth tables of
akki-rock05 PR 1987 for the
regular fourth layer. I changed
the reset instructions for 48 of
the 96 words initialized after
the wait for the projection.
Words 96 through 127 still use
immediate values before the
wait. This run keeps the third
layer algorithm and the weight
ordering of PR 1964.

PR 1987 also changed the third
layer resets, enabled the full
wrap when assigning columns and
set the weights for distances
eight and four to zero. Its
median of 1307.012 was 6.510
below PR 1964. Its last three
averaged 1305.520, a loss of
8.443. These measurements mix
several changes. I compared the
actual files and compiled the
three reset choices on the
original ordering.

## What might improve

My goal is to reduce contention
for the arithmetic units during
the long sequence after the
eight global reductions. In the
CUDA 13 listing the original 94
final assignments use 75 IMAD
moves and 19 moves. With the new
schedule the same interval uses
46 logic instructions, 42 IMAD
moves and six moves. Two
additional logic instructions
are interleaved with the
reductions. Changing the mix
might improve issue even though
the number of assignments stays
the same.

LotorSec PR 1951 reports only
229 extra cycles per fourth
layer visit on a different
configuration. I checked the
cost of the whole projection
sequence as well as the final
moves. The sum of the low four
scheduling bits after the last
reduction through the last reset
fell from 149 to 103. From the
wait for the long products to
the last reset the corresponding
sum fell from 778 to 771. The
extra instructions between the
small matrix products can
overlap execution. These are
sums from a static listing. They
do not measure actual issue,
scoreboard stalls or the other
warp groups. A single time on
the ranking card may not resolve
a small improvement.

## Independent experiments on PR 1964

In PR 1981 I advanced eleven
arrivals in layer three and lost
1.756 at the median. My shared
reset loads in PR 1984 were
3.371 below PR 1964. In PR 1990
I assigned the seven large
closing clusters by their
observed multiprocessors and
cached the projection pointer.
The median of 1310.875 was 2.647
below PR 1964. The last three
averaged 1309.611, 4.352 below
this control. Each row
represents a measured run on the
H100 NVL at the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [841fd5e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631188071) | 1312.420 | 1414.66 | 365.15 | 0.3172 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [fd86cf3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633094766) | 1310.896 | 1412.64 | 366.11 | 0.4850 |
| [a3c48b88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633646359) | 1312.470 | 1412.03 | 365.96 | 0.1756 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |
| [7874839e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51636686751) | 1308.701 | 1403.51 | 367.47 | 0.7317 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [1b54fcff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638915684) | 1311.594 | 1409.19 | 365.58 | 0.2847 |
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [9b9a41bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642264172) | 1312.924 | 1411.42 | 365.61 | 0.1926 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [93000b82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644650560) | 1311.183 | 1413.24 | 365.60 | 0.1623 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [7bf7b7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645828025) | 1312.491 | 1412.03 | 365.62 | 0.2230 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [b6a75c3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648701137) | 1287.011 | 1402.91 | 367.06 | 0.5806 |
| [06236490](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649318930) | 1309.482 | 1420.34 | 365.68 | 0.2201 |
| [5287976e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649854769) | 1312.232 | 1409.18 | 366.87 | 0.5272 |
| [ffd8ab7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51650456823) | 1033.525 | 1635.78 | 345.92 | 0.2413 |
| [fb996409](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651070788) | 1311.801 | 1412.43 | 365.76 | 0.3420 |
| [93fcf553](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651647036) | 1256.922 | 1465.74 | 354.14 | 0.2374 |
| [44f64b73](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652201694) | 989.731 | 1640.25 | 336.17 | 0.1531 |
| [7ecc0cd0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652773507) | 1311.766 | 1411.01 | 365.99 | 0.2070 |
| [02c6891e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653354194) | 1033.987 | 1630.11 | 353.64 | 0.1208 |
| [684a729b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653918327) | 1276.796 | 1450.88 | 353.44 | 0.3056 |
| [a1bda2f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51654459874) | 1310.151 | 1413.45 | 366.62 | 0.2422 |
| [06f937d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655045332) | 1308.436 | 1413.04 | 367.05 | 0.2144 |
| [da3f838c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655566295) | 1050.573 | 1625.60 | 357.67 | 0.1020 |
| [8f7a745f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656105423) | 1307.012 | 1410.00 | 366.95 | 0.5191 |
| [9adc037a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656813210) | 1308.227 | 1409.39 | 366.21 | 0.5547 |
| [b0066672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657289789) | 1312.615 | 1412.03 | 365.98 | 0.3460 |
| [2360278f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657884813) | 1310.875 | 1412.23 | 365.73 | 0.4891 |

## Values and order

For each of 48 pairs the first
assignment is the original value
0x002a8000. The second uses a
three input logic operation. In
PTX the operands are an
arbitrary word, zero and that
value. Every table masked with
0x33 gives 0x22. For an
arbitrary first bit and either
value of the last bit the result
is the last bit. I verified the
block configuration and the
source of the zero. The regular
kernel starts with 384 threads
in one dimension so the y
coordinate is zero throughout.

The native listing puts the
immediate second and the zero
third. I checked the four
relevant bits of each actual
table for this order. The zero
comes from a read of the y
coordinate into register 47 at
slot 4185. There are no writes
to that register until the final
use at 4295, which itself writes
the reset value to register 47.
I checked that each of the 128
accumulator registers receives
one reset and that the sixteen
holding the sums are used by
their respective global
additions before being reset.
The eight additions at slots
4193 through 4202 use the
original register pairs and
offsets. The last reset is at
4296.

## Host model and fault checks

I extracted the tables, range
recursion, guards, reduction and
reset loops from the CUDA 13
preprocessed worker. A C++ model
replaced the assembly operations
with a truth table evaluator,
recorded each pair of sums and
checked for duplicate or omitted
assignments. It exercised the
routed and fallback cases for
384 thread indices with 64 row
inputs each, including zero and
the maximum unsigned word. I ran
it with address and undefined
behavior sanitizers. It checked
6291456 reset words and 393216
pairs. Each of the 48 relevant
bit positions across the twelve
source tables was tested with an
inversion.

In the device listing I
separately checked the chain
from the long products through
the five early bias pairs, all
128 integer multiply additions,
96 byte permutations and eight
small matrix products. Removing
each of 285 selected
instructions tripped the checks.
The checker includes both
instructions forming the address
of the five loads behind the
first visit branch. In the reset
and reduction sequence I removed
141 instructions one at a time
and separately flipped each
relevant truth table bit in all
48 logic operations. It detected
all 333 faults. These checks
complement the official end to
end GPU test.

## Other builds and risks

Only the square closing body
changed among 69 CUDA 13.4.92
sm_90a kernels. The size stayed
at 4592 static slots with 168
registers, zero stack and no
local loads or stores. I counted
1174 ordinary integer matrix
instructions. The minimum sum of
scheduling delays between a
later bias load and its first
use decreased from 24 to 13.
This may leave more latency
exposed. The read of the y
coordinate also introduces a
dependency.

I tried only layer three and
both layers. Their static sums
over the projection interval
were 798 and 765. I also
compiled three variations that
moved the read of the y
coordinate earlier. Their sums
were 774, 774 and 769. I kept
the original fourth layer change
alone to isolate its
contribution. Closing columns
keep their original assignments.
The CUDA 12.8.93 build retains
the previous code. All 68 bodies
matched the compatibility build,
including the 80 stack bytes in
the opening kernel.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
