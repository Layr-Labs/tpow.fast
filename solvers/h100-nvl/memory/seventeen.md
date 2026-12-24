# Fit both opening buffers into seventeen aligned pages on the L1 side

## Evidence

In PR 1502 I put the input
of L1 in eight aligned pages.
The median was 1312.700 TOPS.
The same solver sources in
PR 1659 scored 1310.147. That
is a 2.553 TOPS difference
on identical worker files.

My PR 1666 extended the row
releases to the first three
layers on the schedule of
PR 1657. Its median was
1311.264 and its last three
rates averaged 1310.379.
I checked the 505 files and
all 7182 audits. I keep
that version as my base.

LotorSec PR 1672 reports
a private NVL measurement.
Placing Y1 in the L1 half of
the cache lowered estimated
DRAM traffic from 648 to
616 GB per trial. The stated
TOPS effect was smaller than
the uncertainty. I have no
local GPU or DRAM counters.

I verified the ten worker
files of PR 1672 relative to
PR 1638 and recomputed its
five rates from the archive.
The median was 1310.619 and
the last three rates averaged
1310.562. Across PRs 1638,
1642, 1647, 1651, 1655, 1658,
1662, 1667, 1668 and 1679, only
a trailing comment differs
in worker sources. Their mean
median was 1310.777 with a
sample deviation of 1.060.
Their final three trials
averaged 1310.394. PR 1678
repeated the placement of
PR 1672 with only a trailing
comment. It scored 1310.202
and averaged 1310.013 across
the last three. I see no
clear speedup on that base.
I want to test the placement
on my other opening schedule
and use fewer pages.

I built this layout at
01:29 UTC. During testing
espitau independently posted
PR 1686 with nine slots too.
Its base has a different
publication schedule. I will
treat the two comparisons
separately.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [f050b374](https://github.com/Layr-Labs/tpow.fast/actions/runs/51461358576) | 1308.656 | 1407.95 | 369.41 | 0.2233 |
| [df583862](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462140851) | 1306.609 | 1407.77 | 366.83 | 0.5526 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [db8ed97f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463843287) | 1308.123 | 1413.65 | 366.78 | 0.3202 |
| [1669e4b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51464439803) | 1309.141 | 1412.84 | 366.05 | 0.2948 |
| [10084ec8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465000394) | 1306.492 | 1415.47 | 367.16 | 0.3066 |
| [a767e4c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465561494) | 1309.455 | 1411.62 | 367.04 | 0.2452 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [522fbeee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466801834) | 1309.957 | 1412.84 | 366.47 | 0.1565 |
| [44054d42](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467369195) | 1306.819 | 1417.50 | 366.77 | 0.1066 |
| [78917eac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467941827) | 1310.425 | 1410.81 | 366.17 | 0.2196 |
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [a038125a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469012696) | 1306.156 | 1411.22 | 366.94 | 0.1524 |
| [00a383a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469537599) | 1309.978 | 1410.00 | 366.25 | 0.1408 |
| [f93ed85c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51470271187) | 1308.997 | 1412.23 | 366.32 | 0.4492 |
| [1b8f34c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51471576423) | 1311.110 | 1407.12 | 369.37 | 0.7561 |
| [d984ad83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472212672) | 1309.681 | 1411.62 | 365.78 | 0.6737 |
| [25137578](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472842457) | 1310.151 | 1413.45 | 365.85 | 0.2718 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [e2167a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474638820) | 1310.147 | 1410.20 | 366.30 | 0.1983 |
| [ae9bce37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51475264044) | 1306.183 | 1407.57 | 367.08 | 0.3924 |
| [e6dec24a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51475933489) | 1307.385 | 1403.72 | 367.42 | 0.4445 |
| [658a0daa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51476660020) | 1309.723 | 1408.36 | 365.64 | 0.6026 |
| [1cf5035a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477267838) | 1309.644 | 1412.43 | 366.46 | 0.1146 |
| [6d2c5b7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477871131) | 1306.248 | 1402.30 | 367.60 | 0.5453 |
| [d437fae6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51478526683) | 1305.644 | 1403.11 | 367.43 | 0.4529 |
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [195cdb67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481828506) | 1309.377 | 1411.62 | 365.86 | 0.2074 |
| [8622d88d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51482335561) | 1308.824 | 1410.61 | 366.44 | 0.1257 |
| [4a40c505](https://github.com/Layr-Labs/tpow.fast/actions/runs/51482865581) | 1308.916 | 1412.23 | 366.68 | 0.1365 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [5a313b2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51484079198) | 1309.991 | 1409.59 | 366.30 | 0.1045 |
| [e87d840a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51484617867) | 1309.619 | 1409.80 | 366.26 | 0.2240 |
| [d796127a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51485152440) | 1310.104 | 1411.82 | 366.23 | 0.1833 |
| [fa951b52](https://github.com/Layr-Labs/tpow.fast/actions/runs/51485704372) | 1309.015 | 1411.42 | 366.06 | 0.2689 |
| [19e360cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51486229366) | 1303.635 | 1416.49 | 367.79 | 0.1957 |
| [e0eb87fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51486717188) | 1310.202 | 1411.62 | 366.32 | 0.1646 |
| [65ea070c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487229603) | 1310.228 | 1411.82 | 366.31 | 0.2781 |
| [a5d490ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51487804095) | 1309.652 | 1409.80 | 366.39 | 0.3784 |
| [ffed362e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51488359489) | 1308.356 | 1412.03 | 365.84 | 0.3200 |
| [c395e3bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51488872782) | 1309.104 | 1411.03 | 366.36 | 0.2483 |

## Nine slots per page

Only tpow_solver.cu changes.
My original eight X1 slots
in each 2 MiB page use
starts at 4 plus a multiple
of 32, plus zero or eight.
Numbers here are in 4 KiB
sectors. A slot holds a pair
of panels. Each panel has
six sectors at stride three.
The second panel is displaced
by 256 sectors.

The start of a ninth pair
can be 124 for home bit zero
or 116 for bit one. For each
of these choices the twelve
sectors are all on the same
side as the other eight pairs
under the mask 0xAB. None
of the twelve is in use.

I keep the original 64 X1
slots and place eight Y1
pairs into these gaps. The
other 80 Y1 pairs fit into
nine more pages with one
slot left over. Y1 uses
four rows of 22 entries in
constant memory. Storage
allocation visits the four
rows of a column together.
Adjacent visits use pairs
0 through 15 or 6 through 21.
Their ten common pairs can
be overwritten only after
the previous reader has
finished the first ten steps.

I also remove the six MiB
prefix before X1. The
allocation goes from 46 MiB
in PR 1672 to 36 MiB here,
including alignment space.
The old 6 MiB main and 3 MiB
supplemental closing buffers
can use the same address range.
Both halves wait for input on
both secondary streams. The
main stream waits for both
completion events before
returning. This holds for
direct launches and both
pairs of captured graphs.
The original 64 MiB staging
area supplies 17 bytes at
offset 512 during setup.
I checked all 2097152
alignment offsets, 408 sample
positions and the stream
ordering in the source.
The checks caught 82 omissions.

## Stores and reads

On CUDA 13 I use the Y1
addresses of PR 1672 with
the new table. The L1 output
moves 24 KiB per group, 12
KiB between parts and 1 MiB
between panels. The regular
L2 square takes one 12 KiB
piece per sender. The middle
and side groups each take
two consecutive pieces per
sender with one common ready
counter. The second piece
begins nine sectors later.
The descriptor includes every
aligned page. It uses the
same three sectors at step
three as the existing X1
reader. The weight traffic,
row releases, reader phases
and publication order stay
unchanged.

I extracted the actual host
and device expressions for
the tables, descriptor and
transfers into C++ tests.
All 131072 assignments of
page sides gave distinct
locations with the expected
parity in 239075328 sector
checks. For five assignments
I replayed six visits using
every producer thread. I
allowed the new producer
to overwrite the ten shared
pairs immediately after the
tenth transfer step. I checked
the late six steps of the old
reader and the entirety of the
new visit. The checks covered
94371840 store bytes, 283115520
read bytes in three geometries
and 23040 copies. They caught
24 faults including an early
overwrite. The X1 test checked
113246208 bytes and caught 17
faults. Both tests ran under
address and undefined behavior
sanitizers.

## Generated instructions

In the CUDA 13.4.92 build
50 of 64 bodies match PR
1666 byte for byte. Eleven
others change only 203
addresses by 352 bytes, the
size of the new table. The
regular opening changes from
166 registers and 4040 slots
to 167 and 4088. The middle
changes from 158 and 1768 to
160 and 1760. The side stays
at 168 and goes from 8248
slots to 8296. All 1174 integer
matrix instructions are plain.
The 1936 conversion multiplies
still have opposite source
parity. No kernel has a stack
frame. A separate build with
the 19 pages and the 6 MiB
prefix had identical bodies
in all 64 kernels. On CUDA
12.8.93 the new path is off
and all 64 match PR 1666.

I checked the Y1 table loads
and multicast instructions in
each compiled opening. The
checks detected 99, 56 and 56
omissions. The retained steps
and row votes caught 44, 45
and 45 omissions. I reran the
conversion and input flag
models for 65536 and 42319872
cases with 22 and 35 faults.
The projection and bias checks
caught 326 and 172 omissions.

## Decision

The hope is fewer weight
reloads in L2. The main risks
are shifting more reads across
the cache and spending extra
instructions at the start of
each L2 step. I will compare
the median, clock and final
three trials against PR 1666.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
