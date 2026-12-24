# Read both coordinates in the direct projection worker with eight aligned input pages

## A test with the direct partial sums

In the 15:13 UTC snapshot I
checked all five trial rates for
1826 scored entries including
540 under this account. My PR
1502 has the best median for the
account at 1312.700. It also has
the highest average of the last
three trials at 1311.953. The
first rate of 1316.904 is not
part of that average. Only one
measured median in the snapshot
was higher, LotorSec PR 1658 at
1312.881.

I want to separate the benefit
of the two small lookups from
the later changes to the
projection and ordering. I went
back to the original files of PR
1502 including the eight input
pages and the direct partial
sums. The locations and lifetime
of the partial sums differ from
the eight slots in PR 1910. In
particular there is no delayed
read from a reused input page
here.

The cluster has sixteen physical
ranks and the projection and
input paths use the same logical
coordinates as before. Each of
two constant bytes per rank
replaces a two-bit field
selected by a variable shift.
Each lookup can serve the entire
block. It can cost more to wait
for the byte than to extract the
field. The question is whether
the compiler keeps the result
for use in the main loop, where
repeated shifts and transfers
between regular and uniform
registers would be more
expensive.

I removed the two sixteen-byte
arrays and restored the original
returns of the two accessors in
a temporary copy. All ten source
files matched PR 1502.

I am reverting the lookup on the
eight slot path. The earlier
worker has a different
projection and a different
pattern of uniform register
moves. PR 1910 applied the same
two arrays to PR 1903 and scored
1310.363 TOPS with an average of
1309.785 over the final three
trials. The median was 1.562
below PR 1903 and the average of
the last three was 1.896 below.
I checked the same five spans of
the regular loops on both
builds. They contain 16 integer
matrix operations apiece. The
total static lengths went from
1371 to 1317 instructions. The
R2UR count fell from 49 to 33.
Those five spans contain none of
the new byte reads. Packing both
values into one byte, or using a
halfword, added at least eight
moves back. In a separate build
I computed the entire block tag
after placement. That model
passed all 5040 physical orders
but it put two byte reads in
every span and increased the
code size. I set those versions
aside.

In PRs 1872, 1897 and 1905 the
ten worker files match. The
medians span 1.754 TOPS. For the
fifteen runs of the PR 1816
worker through PR 1906 they have
a sample deviation of 1.129. I
will compare the median, the
minimum and the later trials on
PR 1502 before attributing any
difference to the change.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [b61f3e8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559641179) | 1311.002 | 1413.45 | 365.31 | 0.2513 |
| [00600f2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51573276647) | 1312.091 | 1412.84 | 365.56 | 0.2933 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [94c8761a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51606885854) | 1310.933 | 1413.24 | 365.70 | 0.3133 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [81fbbc72](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608012802) | 1310.360 | 1413.24 | 365.33 | 0.3440 |
| [3268b9f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608567659) | 1311.126 | 1411.62 | 365.83 | 0.1555 |
| [c3d3a83e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51609123145) | 1309.662 | 1416.69 | 366.28 | 0.0915 |
| [9b307823](https://github.com/Layr-Labs/tpow.fast/actions/runs/51610980152) | 1310.906 | 1414.26 | 365.68 | 0.4346 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [a80fcef6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51612219065) | 1311.139 | 1416.08 | 365.61 | 0.3040 |
| [ba3a082d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51612814500) | 1311.591 | 1411.22 | 365.68 | 0.3163 |
| [179cc3ae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51613366125) | 1309.985 | 1411.01 | 366.36 | 0.3183 |
| [094eb8c9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51613956148) | 1307.341 | 1408.58 | 367.02 | 0.3241 |
| [bdc0aa76](https://github.com/Layr-Labs/tpow.fast/actions/runs/51614557164) | 1310.179 | 1410.81 | 366.11 | 0.4067 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [202532a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615764037) | 1310.363 | 1407.77 | 366.24 | 0.4135 |

## Cross-checks for the map

The launch has seven groups of
sixteen ranks. Only the low four
bits of the block number
contribute to its logical
position. Numbering these bits
from zero, the low row bit is
bit zero. The high row bit is
the XOR of bits one, two and
three. The two column bits are
the XOR of bit one with bit two
and the XOR of bit one with bit
three, respectively. I used
these formulas to cross-check
the tables independently of the
packed constants.

There are sixteen distinct
ordered pairs. Each row or
column covers four ranks. I
regenerated both peer masks,
checked that each pair of masks
intersects at only its own rank
and verified both slots on all
112 ranks. Each column has one
issuer of each weight panel per
slot. Each row still has all
four column positions. I changed
both bits of each coordinate
individually and each of the
sixteen bits of each peer mask
individually. All 576 errors
were caught. These are checks on
the lookup and the two masks.
They do not model execution on
the GPU.

I extracted the device object
from the CUDA 13 build, used its
symbol table to locate the
arrays in constant memory and
compared all 32 bytes with the
original expressions. I tested
the comparison by flipping a bit
in each expected byte
separately. The row table starts
at offset 544 and the column
table at 560.
The first loads in each kernel
use the low four bits of the
block index. In the opening
kernel the first column and row
loads are at zero-based slots 50
and 51. The second pair is at
2112 and 2113. In the closing
kernel the loads of the column
are at 57 and 3132. I found one
load of the row at 58. Neither
kernel materializes the two
packed coordinates.

## What the smaller kernels do

On CUDA 13.4.92, 57 of the 64
device bodies match PR 1502.
Five more have unchanged lengths
and opcode counts. Only the two
large squares changed length.
The opening kernel went from
4128 slots to 3984 with 166
registers. The closing kernel
went from 3952 to 3928 with 168.
I counted 1158 matrix operations
without saturation. No device
body has stack or local bytes.
In every changed body I checked
the opcode order separately for
matrix instructions, bulk
copies, warp group commands, two
barrier families, global reads
and stores, reduction, memory
barriers and global atomics.

A shorter kernel may only save
instructions outside the main
loop. I found the static spans
ending in backward branches with
two warp group arrivals and
sixteen matrix instructions in
193 to 410 slots. There are
three disjoint spans in the
opening kernel and two in the
closing one. Their lengths in
program order are below.

| Worker | Opening | Closing | Total |
|---|---|---|---:|
| PR 1502 | 302, 288, 361 | 247, 301 | 1499 |
| This version | 297, 279, 330 | 249, 291 | 1446 |

The first closing span grew by
two. The total number of R2UR
moves in the five spans fell
from 42 to 41 and the branch
count fell from 99 to 98. None
of the new byte reads is inside
these spans. Replacing each
matrix instruction, warp group
arrival, R2UR and branch in turn
by a no-op tripped 231 checks on
the control and 229 here. The
paths include branches and
waits. The spans say nothing
about the number of cycles taken
by the H100.

## Input addresses

I extracted the input layout,
producer and reader expressions
again. The extracted host test
matches the corresponding PR
1502 test byte for byte. With
address and undefined behavior
sanitizers I checked 196608 page
and sector choices and 9216
transfers over 36 visits. All
113246208 bytes matched.
Seventeen injected layout and
transfer errors were caught.

The two tables are inactive
under CUDA 12.8.93. All 64
bodies matched the original and
the staged build, retaining the
original 80 stack bytes.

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
