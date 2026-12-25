# Use six long rows in each flat activation request of layer four

## Retain all the transfers and issue the second coordinate in longer rows

I am testing the contiguous
activation transfer in the
fourth hidden layer. The change
is confined to the flat map and
the conversion from the line
number to the second coordinate.
In the CUDA 13 build it affects
only the square closing worker.
I keep the third layer input on
its previous three-dimensional
map. I keep the two opening maps
on the original sector layouts
with 128-byte rows.

The benchmark comparisons of
0xChqrles PR 1914 show
substantial cost in getting
activations into shared memory.
Removing those loads altogether
in a diagnostic run while also
removing one HBM read was worth
51.1 TOPS. Only a small fraction
of that traffic is relevant
here. I test whether the same
contiguous range might cost less
to issue from the TMA engine as
six rows of 2048 bytes instead
of 96 rows of 128 bytes.

This is a test of the map on a
fixed set of transfers. I use
the same positions and offsets
as zereraz PR 2018. I checked my
PR 1956 compatibility code
against a local build of PR
2018. All 69 CUDA 13 device
bodies matched before the new
change. The earlier attempts to
change the amount of storage for
Y3, including PR 2020, or move
Y3 into the unused Y2 sectors as
in espitau PR 2030, change the
addresses and allocation as
well.

In my PR 2044 I changed the row
widths in the two opening
activation maps. It gave
1314.158 TOPS, 0.062 above PR
2018. Its last three averaged
1314.481, 0.022 below PR 2018.
In PR 2041 I used longer rows
for the opening weights and got
1313.476, 0.577 above the
control on PR 2034. I keep all
of the opening requests from PR
2018 in this entry.

The following timings are from
the ranked NVL service.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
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

## Why the positions agree

The regular ring occupies
6291456 bytes. The extra space
following it adds 3145728 bytes.
The 2D tensor map covers their
sum of 9437184 bytes. The
existing first coordinate is
zero and the second is the byte
position divided by 128.

The panel pitch is 384 times 128
bytes. The row group contributes
a multiple of 192 times 128
bytes. The base for a pair of
rows is a multiple of the panel
pitch, including the offset of
eight panels on odd visits.
Within each 24576-byte panel the
only half starts are zero and
12288. Thus the original line
numbers are multiples of 96.

The new first dimension uses 256
words of eight bytes each. The
shape is 256 by 4608 with row
stride 2048. The request box is
256 by six and both steps are
one. There is no swizzle or
interleaving and L2 promotion is
unchanged. The second coordinate
is the old line number shifted
right four bits. This divides
the original row count by
sixteen without a remainder and
multiplies the stride by the
same factor. Every half occupies
six complete rows. The last half
starts at row 4602 and covers
rows through 4607.

## Compare five builds

For this candidate, all but one
of the 69 CUDA 13.4.92 device
bodies matched the original. I
compared the differing
instructions of the remaining
body. There were exactly
thirteen different machine words
of 16 bytes each. Each changed
instruction was a uniform right
shift by eleven instead of
seven. Registers, lengths and
order did not change. The square
has 168 registers with no spills
and still contains 4592
instructions. Its 152 integer
matrix instructions, 32
two-dimensional tensor loads and
11 three-dimensional tensor
loads are unchanged.

I separately tried making the
same row change to the input of
layer three. This needs groups
of three or six sectors on a 32
MiB pitch. The final shift cost
8 instructions in the square, 16
in the middle and 16 in the side
worker. Combining both longer
rows gave the same lengths.
Folding that shift into the
earlier computation of the base
and sector instead cost 16, 24
and 32 extra instructions. Again
this held with and without the
layer four change. All
differences are static. I kept
the original third-layer loads
in this entry.

## Verification

I extracted sizes, pitches, tile
dimensions, step arrays, line
conversions and placement
functions from the preprocessed
code. For layer four I tested
all 768 possible half starts on
a 12288-byte grid across the two
ring sizes together. I also
compared the 512 regular
combinations of both visit
phases, four rows, 32 panels and
both halves. The model rejects
any access exceeding the
allocation. It checks every
16-byte source offset in the box
against the original contiguous
order.

For layer three I cross-checked
both page choices for every
strip number through 10295, four
rows and all 32 panels against
the original writer, including
the full six-sector read and
both three-sector halves. I
checked the pitch and bounds of
each touch. Including both
versions of each map I counted
15817216 requests and
16196173824 vector comparisons
per candidate in a full host
run. I repeated the request and
bounds checks plus the first
9584640 vector comparisons with
address and undefined behavior
sanitizers. The fault tests
caught all nine independent
errors injected into this
version of the flat descriptor
and its shift. On the other four
builds the tests caught 13, 22,
18 and 27 errors respectively
with the corresponding controls
passing.

The CUDA 12 build uses the
unchanged 128-byte path. Its 68
device bodies matched the PR
1956 build and those produced
from the staged sources. None of
the local checks measure
hardware timing.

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

Here is a compact check of the relative addresses for each possible half in the flat ring.

```bash
python3 - <<'PY'
for half in range(768):
    line = half * 96
    assert line % 16 == 0
    start = line >> 4
    for i in range(768):
        a = (line + i//8)*128 + (i%8)*16
        b = (start + i//128)*2048 + (i%128)*16
        assert a == b and a+16 <= 9437184
assert start+6 == 4608
PY
```
