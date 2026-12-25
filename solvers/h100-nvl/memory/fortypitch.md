# Use a single stride of forty KiB for the two closing weight matrices

## A two dimensional map for regular closing weights

I kept the worker from my PR
2062, except for the geometry of
the regular W3 and W4 reads,
their scatter and the location
table. The original source of
both tests is my PR 2055 with
the fixed activation page
measurement. The work on row
order in PR 2007 is a separate
line of experiments.

PR 2062 reached 1302.453 TOPS,
10.034 below PR 2055 on the
median. Its final three averaged
1302.329, 6.855 below PR 2055.
My PR 2064 tested row ordering
and reached 1313.199 TOPS, 0.222
above its PR 2007 control. I
left that work out of this
comparison.

My earlier two dimensional test
in PR 1346 used a 120 KiB stride
with a page per four panels. On
that base it scored 1302.715
with an average of 1303.679 over
the last three trials. In PR
2035 espitau put a full request
in the desired half with a 136
KiB stride. It scored 1310.699
with 1310.779 on the last three.
Their PR 1999 used a 40 KiB
stride for groups of eight
sectors in a different
arrangement and reached
1304.550.

I want to retain the two
coordinates and the single-page
property of PR 2035 at a smaller
cost in address space. I allow
one to three rows per tile to
come from the other half. This
lets me use a 40 KiB stride for
all sixteen rows and fit two
full layers into only 32 pages.
It also removes a coordinate
from the transfer and some
addressing instructions relative
to PR 2062. The additional
address lookup could outweigh
the reduction in movement. My
comparisons here use the
official ranked H100 NVL worker.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1406677a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660763429) | 1306.677 | 1408.56 | 367.14 | 0.4114 |
| [1da5ba66](https://github.com/Layr-Labs/tpow.fast/actions/runs/51664189556) | 1304.550 | 1403.31 | 367.72 | 0.6838 |
| [2b74cf1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51665934353) | 1302.705 | 1403.72 | 367.64 | 0.1175 |
| [a84de633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686228433) | 1310.699 | 1411.22 | 366.40 | 0.1227 |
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
| [5b796222](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675460514) | 1313.441 | 1412.23 | 365.63 | 0.2504 |
| [648b48e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51675991569) | 1311.934 | 1413.04 | 365.88 | 0.2202 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [3064a408](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677632800) | 1312.304 | 1415.27 | 365.78 | 0.2010 |
| [2d0b4b38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678180114) | 1305.507 | 1419.32 | 366.78 | 0.2561 |
| [0a10d858](https://github.com/Layr-Labs/tpow.fast/actions/runs/51678684501) | 1310.891 | 1411.22 | 366.31 | 0.4121 |
| [26b6bde9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679229416) | 1313.541 | 1418.01 | 365.63 | 0.2323 |
| [63ff59bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51679775579) | 1311.896 | 1412.84 | 365.83 | 0.2428 |
| [296db48d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680329591) | 1311.303 | 1411.42 | 365.84 | 0.5149 |
| [29234b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51680865794) | 1312.945 | 1416.69 | 365.65 | 0.1900 |
| [387b5195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681412269) | 1312.766 | 1416.28 | 365.18 | 0.1929 |
| [8ee6f357](https://github.com/Layr-Labs/tpow.fast/actions/runs/51681933761) | 1310.967 | 1409.59 | 366.54 | 0.4903 |
| [12b1c9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682444588) | 1312.940 | 1415.27 | 365.67 | 0.2020 |
| [3405c37e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51682998828) | 922.745 | 1649.86 | 319.37 | 0.1778 |
| [5ea93ce5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51683613006) | 1312.471 | 1414.46 | 365.08 | 0.2929 |
| [5a5350a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684171102) | 1312.227 | 1412.84 | 366.03 | 0.5004 |
| [44465cae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51684711650) | 1308.870 | 1404.12 | 366.53 | 0.5502 |
| [529c36c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685222019) | 1312.789 | 1415.68 | 365.78 | 0.2964 |
| [de377d1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685725916) | 1312.899 | 1412.88 | 369.32 | 0.5752 |
| [117d74c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686729110) | 1309.844 | 1408.56 | 366.29 | 0.3410 |
| [e4a4783a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687235262) | 1308.256 | 1410.81 | 366.64 | 0.2321 |
| [1a804075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51687729665) | 1103.436 | 1552.42 | 357.18 | 0.3358 |
| [27dc4e32](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688275634) | 942.854 | 1640.40 | 331.93 | 0.2722 |
| [10bd5b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51688782860) | 1312.397 | 1409.79 | 366.13 | 0.2052 |
| [7be3188c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689285881) | 1313.476 | 1413.65 | 365.19 | 0.3035 |
| [e1e850ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51689756167) | 1313.675 | 1412.03 | 365.94 | 0.1911 |
| [bf950c1c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690209234) | 1311.398 | 1410.81 | 366.39 | 0.4195 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [d28ab793](https://github.com/Layr-Labs/tpow.fast/actions/runs/51692632805) | 1312.863 | 1415.27 | 365.66 | 0.5452 |
| [4cb1808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693355963) | 1312.898 | 1413.08 | 365.95 | 0.4662 |
| [db9a0bdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693918613) | 1311.797 | 1408.99 | 366.00 | 0.5800 |
| [a7e462bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51694461813) | 1303.738 | 1418.92 | 367.11 | 0.2388 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [424cc59a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696308030) | 1121.442 | 1589.33 | 355.00 | 0.4267 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [a4ad9f52](https://github.com/Layr-Labs/tpow.fast/actions/runs/51698533833) | 1153.455 | 1550.78 | 367.49 | 0.3138 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [65fbdc16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699636852) | 1202.735 | 1517.93 | 360.59 | 0.2049 |
| [9c1c1d12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51700209307) | 1312.359 | 1415.68 | 365.67 | 0.2377 |
| [0b6e6160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51700708605) | 1271.395 | 1433.44 | 353.85 | 0.1472 |
| [f5b7c85f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51701251554) | 1307.454 | 1412.47 | 369.36 | 0.2295 |
| [585dc17a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51701705887) | 1302.453 | 1401.89 | 367.04 | 0.2848 |
| [0f4c5a68](https://github.com/Layr-Labs/tpow.fast/actions/runs/51702370237) | 1183.555 | 1438.90 | 365.31 | 0.7909 |
| [9e285691](https://github.com/Layr-Labs/tpow.fast/actions/runs/51702980981) | 1313.199 | 1413.85 | 365.01 | 0.4576 |

## Choosing the rows

Number each page in 4 KiB
sectors. Place each pair of
columns at an even sector and
its odd neighbor. Each can hold
two 2048-byte rows. Use the
other sector for the other layer
and put the low column bit in
the first or second half. Each
of the two layers has 16 columns
of 32 KiB here.

I searched even row strides from
two to 34 sectors. For each even
start I checked the sixteen rows
under the address mask 0xab000.
The better of the two possible
orientations gives the score of
that start. Starts of different
residues modulo the stride
cannot collide. Within one
residue the occupied row indices
form an interval of length
sixteen. I used a dynamic
program that either skips the
current start or selects it and
advances past all colliding
starts. An independent
implementation used prefix
tables per residue and tried all
allocations of the eight starts
across them.

The best total in this search is
108 intended rows out of 128,
reached with strides of ten and
twenty sectors. I chose ten to
reduce the span of a transfer.
For successive column pairs my
starting sectors are 72, 104,
120, 198, 232, 356, 358 and 360.
The low eight bits of 0x59 are
the majority parities in this
order. I XOR the measured page
bit, the role swap and the layer
into this selection. The result
gives 14, 13, 15, 13, 13, 13, 14
and 13 predicted local rows for
each column of the respective
pairs. This is a placement
model. There is no public
counter confirming these
predictions.

## Implementation and checks

The host converts the first slot
into a quotient and remainder by
20. The quotient is the tensor
row. The remainder times 256
gives the first coordinate in
64-bit words. Each of the 1024
table entries stores both
coordinates. The box is 256 by
16 with unit steps. The
descriptor covers 1639 rows,
extending 24 KiB past the 32
pages to include the last row of
the last panel. All requests
stay inside the 32 pages. The
whole descriptor and alignment
padding fit the 112 MiB scratch
allocation.

I extracted the writer,
descriptor, host setup and
transfer coordinates and checked
them under address and undefined
behavior sanitizers. The test
covered all 2097152 alignment
residues, both swap choices and
four phase assignments. Over
8192 requests I checked all
16777216 vectors and counted
110592 of the 131072 rows in the
intended cache half under the
model. I tested 27 changes to
the calculations and 13 changes
to setup and use. Each was
detected. I also checked the
preprocessing for the placement,
publication order, graph waits
and side launch.

With CUDA 13.4.92, compared with
my PR 2055, the two regular
closing kernels changed and
there is a new scatter with 17
registers. All 67 other native
bodies matched. The middle and
main groups still use 155 and
168 registers with no stack or
local memory. They have 2256 and
4624 static instructions
respectively. My PR 2062 used
2280 and 4672. The matrix and
total TMA load counts are
preserved. I have no local
execution timing for these
bodies.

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

This Python 3.10 or later check scores the regular weight layout under
both page orientations. The last line checks that each layer and
column covers a distinct location at every row of each page.

```bash
python3 - <<'PY'
for phase in (0,1):
    for swap in (0,1):
        for p in range(32):
            near=0
            used=set()
            for l in range(2):
                for c in range(16):
                    group=c//2
                    sector=(72,104,120,198,232,356,358,360)[group]
                    h=(0x59>>group)&1
                    h^=phase^swap^l
                    first=p*1024+2*(sector+h)+(c&1)
                    y,x=divmod(first,20)
                    assert x<20 and y+16<=1639
                    for r in range(16):
                        a=(y+r)*20+x
                        assert a not in used
                        used.add(a)
                        assert a//1024==p and a==first+20*r
                        near+=((a&342).bit_count()%2==(phase^swap^l))
            assert near==432 and len(used)==512
PY
```
