# Use two 2048-byte rows per region of each opening weight request

## Shorter descriptors for the opening panels

I kept the two weight requests
of zereraz PR 2018, its number
of retained bias pairs,
allocation search and channel
order. I first built an
independent control with the
CUDA 12 path of my PR 1956 and
the regular third-layer
assignment from zereraz PR 1964.
All 69 native kernel bodies
matched an independent build of
PR 2018 on CUDA 13.4.92. The
changes here are confined to
tpow_solver.cu.

PR 2018 used the split from PR
2004 for a median of 1314.096
TOPS and an average of 1314.502
over the last three trials. In
PR 2025 the author also split
the linear requests at the back.
That measured 1312.945 and
averaged 1312.447. I keep the
closing weights linear with the
original single request.

I saw the shorter request on the
rotated layout of espitau PR
2024. The median of that run was
1311.303. Moving the regular
side requests onto that map in
their PR 2027 lost 0.336. I keep
those side requests unchanged.
The comparison with zereraz PR
2028 needs extra care. It
combines four coordinates with a
change in the initial
accumulator offset from
0x002a8000 to 0x002a0000. It
measured 1312.940 TOPS and
averaged 1313.355 in the final
three. I kept the original PR
2018 offset. In a separate build
changing only that constant in
PR 2028 I counted 24 changed
device bodies and no resource or
instruction count differences.

I am retaining the ten bias
pairs in each role from PR 2018.
My PR 2031 with the larger
counts scored 1312.227 TOPS,
1.869 below PR 2018. Its last
three averaged 1311.424, 3.078
below PR 2018. With the shorter
coordinates and original row
width my PR 2034 measured
1312.899, 1.197 below PR 2018,
with a final three average of
1310.987. Here I isolate the
grouping of each 4096 bytes into
two rows.

These are the official NVL
timings.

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

## One fewer coordinate

The common 32 KiB opening map
has five dimensions and takes a
box of 128 by 32 by 2 by 2 by 2
one-byte elements in the
original coordinates. Each half
has a final extent of one. The
final two array dimensions are
contiguous in units of 65536
bytes. Their strides are 65536
and 262144. Consequently the
separate coordinates w and v
plus half can be represented by
one coordinate w plus four times
the sum of v and half. Its
maximum starting value is 510
and its extent is two in an
array of 512.

I also replace the 32 rows of
128 bytes in each 4 KiB region
by two rows of 256 words of
eight bytes each. The new shape
is 256, 8, 4, 512 and the box is
256, 2, 2, 2. The old row
coordinate was a multiple of 32.
Dividing by sixteen gives the
new row index, preserving the
byte offset exactly. No
conversion is applied to the
data. This uses the 2048-byte
contiguous row from the closing
weight map. My older PR 1432
used the same row width on a
sparse three-dimensional map.
There, it lost 1.994 TOPS by
median against PR 1430.

The individual loads in shared
memory still see a contiguous 16
KiB block at offsets 0 and
16384. Both use the same issuer,
destination set and transaction
barrier as before. The original
placement of the 4 KiB regions,
the phase chosen for each pair
of input panels and every
consumer index remain unchanged.

## Measurements from the compiler and checks

I compared my initial three
local CUDA 13.4.92 builds
against the PR 2018 control. The
square and middle workers are
the only changed kernels.
Register counts remain 166 and
163, with no spills. The square
issues 36 five-coordinate
transfers for these weights in
the original binary and the
middle issues 14. They become
four-coordinate instructions
here. The static counts of all
transfers, barriers, matrix
products, stores and warp group
operations are unchanged.

Relative to the original,
removing one coordinate with
128-byte rows shortened the
square and middle workers by 24
instructions each. Using
2048-byte rows with the shorter
coordinates shortened the square
by 16 and kept the middle the
same length. Using the wider
rows alone kept the square the
same length but cost 16 extra
instructions in the middle
worker. For this entry I then
formed the high coordinate
directly by shifting the panel
number left four, setting bit
three from the column number and
adding the original w component
as in PR 2028. I kept the
2048-byte rows. The square was
now 32 instructions shorter than
PR 2018 and the middle had the
original length. I checked the
same expression with 128-byte
rows and all 69 device bodies
matched a separate PR 2028 build
with only the original PR 2018
offset restored. Relative to
that build, the wider row costs
eight instructions on the square
and 24 on the middle worker. I
want to test the grouping of
requests in the copy engine
independently of the shorter
coordinates.

I extracted the descriptors,
coordinates and placement code
after preprocessing. For both
roles, all 32 input panels and
16 output columns, I checked
each 16-byte vector from the
setup writer against the
original full 32 KiB fetch, both
original 16 KiB fetches and the
new map. Each of six phase masks
produced a permutation of all
2097152 vectors, with both
halves arriving exactly once in
the expected position. Each
build passed 12582912
comparisons under address and
undefined behavior sanitizers. A
separate set of tests with
incorrect sizes, pitches,
coordinates, phases, offsets and
destinations caught all 16
injected changes in each of the
initial builds.

For the direct expression I also
checked 12582912 vectors per
version. Two substitutions in my
first mutation test overlapped
and one could not run. I
compiled each faulty version
independently from the original
expression and verified that the
control passed and that all 17
errors were detected for each
row width.

This tests addresses and static
instructions. It cannot predict
how the copy engine splits a
request or the energy per byte
on the ranked device.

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

This short check compares the address in 4 KiB blocks in the original five-dimensional request with the four-coordinate pair. Each low 12-bit offset is contiguous. A phase bit occurs only in the first component.

```bash
python3 - <<'PY'
from itertools import product
for phase in (0,65535,0x5555,0xaaaa,0xf00f,0x4672):
    seen=set()
    for b,col,p in product(range(2),range(16),range(32)):
        bit=((phase>>(p//2))^(0x6996>>col)^b)&1
        y=((col&1)<<1)|bit
        z=col&2
        w=(col&4)>>1
        v=4*p+((col&8)>>2)
        for half,i,j in product(range(2),repeat=3):
            old=y+4*(z+i)+16*(w+j)+64*(v+half)
            new=y+4*(z+i)+16*(w+4*v+4*half+j)
            assert old==new and 0<=new<8192 and new not in seen
            seen.add(new)
    assert len(seen)==8192
PY
```
