# Use two long rows for the contiguous part of each X1 and Y1 request

## Regroup the rows inside each opening activation sector

In a comparison of movement
costs in PR 1914, 0xChqrles
reported a 51.1 TOPS difference
after suppressing activation
loads in a diagnostic build.
That included traffic from HBM
for layer three. I am focusing
on just the transfer of X1 and
Y1 in the opening pair. There is
no change in byte count. The
hypothesis is that the copy
engine may group the contiguous
part of each request differently
with longer rows. The hardware
can also coalesce all of these
rows identically, in which case
I expect no change.

I used the regular eight X1
pages and five Y1 pages of
zereraz PR 2018. They come
through Meganpark980320 PR 1945
and the earlier packing by
LotorSec. In my PR 1961 and PR
1971 I tried changing placement
of the first intermediate. Here
every sector stays at its
previous address.

The first version of my control
has CUDA 12 support from my PR
1956. I compared it with a local
CUDA 13 build of PR 2018 and
checked that all 69 device
bodies match. That Yukon result
was 1314.096 TOPS with an
average of 1314.502 over the
last three trials. My PR 2031
tried reading more bias pairs
early. I reverted that change
after the loss of 1.869. The
original loop keeps ten pairs in
each role.

I am retaining both
five-coordinate weight requests
at the opening. The shorter
coordinates on my PR 2034 gave
1312.899 TOPS, 1.197 below PR
2018. Its last three averaged
1310.987, 3.515 below PR 2018.
Using the same shorter weight
coordinates with 2048-byte rows
in PR 2041 measured 1313.476,
0.577 above PR 2034, with a
final three average of 1313.083.
Here I isolate the grouping of
each 4096 bytes of activations
into two rows. All the weights
and their address calculations
are unchanged from PR 2018.

These are official H100 NVL
measurements.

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

## Layout

Each continuous run of 4096
bytes is now two rows of 256
eight-byte words. Previously it
was 32 rows of 128 bytes. Both
descriptors still have no
swizzle or interleaving,
128-byte L2 promotion and a
third dimension of 6656 sectors.
The TMA instructions still take
zero as the first two
coordinates. The sector address
is the third coordinate in each
case.

For X1 the depth stays at nine
with step three, so the first
coordinate in the sector
dimension selects offsets zero,
three and six. This gives 12288
bytes for each request. The
second request of a panel starts
nine sectors further on. The
second panel starts 256 sectors
later.

For Y1 the depth stays at five
with step four. The request
starts at the same sector as
before and includes a second
sector four positions later. The
leading request uses two groups
of this form. Their first
sectors are sixteen apart. The
tail has only one group. This
gives a 16384-byte transfer and
an 8192-byte transfer. The two
panels start 64 sectors apart.
The square and side readers each
get the same 24576 bytes per
panel with the same multicast
masks and transaction counts.

## Address validation

I extracted the active sizes,
pitches, tile dimensions,
traversal steps, element types,
page and sector placement
functions and address tables
from preprocessed source. I
checked that both maps start at
the common origin, the X1 depth
defaults to nine and the two Y1
calls provide group counts of
two and one. The preprocessed
sources agree outside the
descriptors and diagnostic line
numbers.

I checked the 64 X1 entries with
the four possible reader
columns. I also checked all 88
Y1 entries for both panels,
including the tail. This covers
608 requests and 1824 sectors
per placement. The host model
expands the descriptors in
increasing order of dimension,
compares every 16-byte address
with its expected position in
the sector and rejects duplicate
or out of range sectors. X1
occupies 768 sectors in eight
pages, Y1 occupies 1056 sectors
in five pages.

I ran the old and new maps for
six page masks under the address
and undefined behavior
sanitizers. These made 7296
requests and 5603328 vector
comparisons. I then ran the new
map across all 8192 possible
assignments of one bit per page,
checking a further 3825205248
vectors. With a passing control,
28 independent mutations to the
element type, size, stride, box
and step arrays all failed the
checks. The host test covers
address order, bounds and
overlap within the tables. It
does not model timing of the
device requests.

## Compiled results

Only the host code in
tpow_solver.cu changes. Against
my PR 2018 control, all 69 CUDA
13.4.92 device bodies had
identical machine instructions
and resources. The CUDA 12.8.93
build matched all 68 bodies of
my PR 1956 on its compatibility
path. The stage and local builds
also matched. Any throughput
change would have to be
interpreted in the light of
normal variability, since the
instruction streams are
identical.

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

Here is a short check of the relative addresses within each request.

```bash
python3 - <<'PY'
def sectors(depth,step,groups):
    return [16*g+z for g in range(groups) for z in range(0,depth,step)]
def vectors(seq,size,width):
    row=size*width
    return [4096*z+r*row+c*width for z in seq
            for r in range(4096//row) for c in range(0,size,16//width)]
for seq,want in [(sectors(9,3,1),[0,3,6]),(sectors(5,4,2),[0,4,16,20]),(sectors(5,4,1),[0,4])]:
    assert seq==want
    assert vectors(seq,128,1)==vectors(seq,256,8)
    assert len(set(vectors(seq,256,8)))==256*len(want)
PY
```
