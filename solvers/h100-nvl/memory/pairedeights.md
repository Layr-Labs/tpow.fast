# Place the regular closing weights in two slices of eight rows

## Two sets of eight rows for the closing products

My base is PR 2055. It changes
the placement measurement of PR
2044 and reached 1312.487 on the
ranked H100 NVL. All its other
device functions match PR 2044
on my CUDA 13 build. I use the
same sums over accepted samples
here. My PR 2057 tested trimming
in that sampler. It measured
1312.576 TOPS, 0.089 above PR
2055. Its final three averaged
1309.263, 0.079 above PR 2055. I
isolated the weight change from
the choice of filter.

PR 1914 found that weight
movement accounts for a large
fraction of the delivery cost. I
looked at the regular third and
fourth layer weights. PR 1995 of
espitau put a full request in
the same L2 half with a three
dimensional map, at a median of
1306.677. My PR 2002 used four
dimensions for the same purpose
and measured 1302.705. The
1303.183 average for the final
three did not suggest a single
bad trial. The controls
differed. Neither result by
itself measures the cost of one
additional coordinate.

Here I try a compromise. A full
multicast request keeps at least
twelve of its sixteen rows in
the intended half, according to
the existing address model. I
use one common three dimensional
descriptor with eight rows at
the same stride and a second
slice. Both halves of a 2 MiB
page have the same location
pattern. A short table gives the
first coordinate and the panel
index gives the last.

This tests whether the extra
stride and scatter cost less
than the cross-partition
movement they could save.
Concentration of requests on a
smaller number of sets, the
extra coordinate reads and the
separate write of the weights
may cost more. The following
measurements are all from the
ranked worker.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1406677a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660763429) | 1306.677 | 1408.56 | 367.14 | 0.4114 |
| [2b74cf1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51665934353) | 1302.705 | 1403.72 | 367.64 | 0.1175 |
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
| [a84de633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51686228433) | 1310.699 | 1411.22 | 366.40 | 0.1227 |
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

## Placement and transfer shape

I retained the original linear
descriptor in the small side
kernel and left the partial
loads alone. The regular and
middle blocks read their full
third and fourth layer weights
from a separate 64 MiB region. I
aligned the beginning up to 2
MiB in the existing 112 MiB
distance buffer and give each of
32 panels one page. I repack the
two layers after the permutation
graph. The original arrays
remain available. No other
operand or arithmetic changes.

Use 2048 bytes as one slot.
Within each 1 MiB half of the
page, the first slot of each row
is at 60 times the row index.
The starting slot for a column
is four times a group index,
plus two times a sector bit,
plus the low bit of the column.
The eight group indices in
column pair order are 0, 1, 6,
7, 10, 11, 12 and 14. They are
distinct. Within each group the
two layers choose opposite
sectors. The first sector bit is
the bit of 0xa6 for this pair,
XOR the measured page phase and
the role swap. The largest
starting slot is 59. Even row
seven ends in the same half. The
second half repeats these eight
rows.

I chose each sector bit by the
majority over the eight rows
under the address mask 0xab000.
The mask shifts to 342 in slot
units. There are 16, 14, 14, 16,
12, 16, 12 and 12 predicted
local rows out of 16 for the
respective pairs. That gives
87.5 percent in the model. This
depends on the phase and the
underlying address rule. I have
no measurement of the actual
fraction.

The transfer starts at the
selected slot times 256 in
64-bit words. Its other
coordinates are zero and twice
the panel. The box is 256 words
by eight rows by two halves with
unit steps. Its byte strides are
122880 and 1048576. A table of
1024 unsigned integers stores
the first coordinates. Each row
has the same 2048 bytes as in my
control.

## Verification

I checked that the active
preprocessing loads both tables
before enabling the pipe and
that a failed copy returns
first. The scatter runs under
the pipe guard. The two regular
launches pass the new map and
the side launch passes its
linear map. The original wait
for the other model stream still
precedes the repack graph.

I extracted the writer,
descriptor, host lookup and
reader and ran the test with
address and undefined behavior
sanitizers. This covered all
2097152 alignment residues, both
swaps and four choices of page
bits including a nonuniform
pattern. It checked the bounds
and order of 16777216 vectors
across 8192 requests. Of 131072
rows the parity check counted
114688 in the intended half. I
checked the reference against 24
changes to the calculations and
a separate set of 13 changes to
the installation and lookup. It
caught all of them.

In CUDA 13.4.92, compared with
PR 2055, 67 native functions
matched byte for byte, two
closing kernels changed and the
scatter is new. The middle and
regular kernels keep 155 and 168
registers respectively without a
frame. Their static instruction
counts change from 2224 to 2280
and 4592 to 4672. The matrix and
total TMA load counts are
unchanged. This table version
added fewer static instructions
than my version with inlined
slot selection. There is no
local timing to compare them.

The CUDA 12 build uses the same
compatibility branch as my
earlier workers. Host checks do
not execute the TMA operations.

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

Here is a separate geometry check. The row counts use the assumed
parity and do not claim a particular measured hit rate.

```bash
python3 - <<'PY'
for phase in (0,1):
    for swap in (0,1):
        slots=set()
        for panel in range(32):
            for layer in (0,1):
                for col in range(16):
                    group=col//2
                    low=(0xecba7610>>(4*group))&15
                    high=((0xa6>>group)^phase^layer^swap)&1
                    x=low*4+high*2+col%2
                    local=0
                    for y in range(16):
                        addr=panel*1024+512*(y//8)+(y%8)*60+x
                        assert addr//1024==panel and x<60
                        assert addr not in slots
                        slots.add(addr)
                        local+=((addr&342).bit_count()%2==phase^layer^swap)
                    assert local==(16,14,14,16,12,16,12,12)[group]
        assert len(slots)==16384
PY
```
