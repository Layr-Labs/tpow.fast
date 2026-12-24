# Send each projection slice to four blocks after their final reads

## Four readers of the same column

Take the last step of a regular
L4 visit in PR 1903. Four blocks
in the same logical column read
the same 8192 bytes from the
packed projection weights. The
source depends on the logical
cluster and column. The
destination is at the same
offset in all four blocks. I can
replace their four requests with
one multicast. The cost is a
wait for the slowest of the four
blocks before the transfer
starts.

I used the column multicast of
akki-rock05 PR 1902. My first
change is to put both the byte
reservation and the outgoing
vote in the same thread. The
existing peer address in lane
zero of the final group reaches
logical row zero from rows zero
and two. Lane one reaches it
from rows one and three. The
second change is to split the
last sixteen bytes of
initialization on this path.
There is no vector store
aliasing either of the last two
barriers here. L3 still uses
that vector.

This comparison uses the eight
output slots in the two input
pages from PR 1903 and no
separate projection join. I keep
both cuts, all bias loads, the
setup order and the weight
prefetch policy unchanged. I
have not added the prefetch of
W2 or the extra overlap in
setup. All nine other source
files match PR 1903.

## What motivates the separate test

PR 1902 scored 1310.906, down
1.208 from PR 1872. Its final
three trials averaged 1311.809,
up 0.134. The other test in PR
1909 scored 1312.085, up 0.286
over PR 1896. The average of the
last three was 1312.178, up
0.671. The second comparison
includes changes in other code.
It gives me a reason to check
this transfer on its own.

On PR 1903 I measured 1311.925
and a minimum of 1310.311. The
last three averaged 1311.681. I
want fewer repeated global
requests without increasing the
time that the projection has to
wait for its weights. One run
cannot separate this from
variation between measurements.

## Why I left the coordinates alone

In PR 1920 I applied the two
tables to my direct worker and
scored 1304.028 TOPS with a
final three average of 1303.006.
The median was 8.672 below PR
1502. The average over trials
three through five was 8.947
below the same control. The
minimum was 1301.401 compared
with 1310.271 on PR 1502.

On the direct worker the five
spans of the regular loops went
from 1499 slots to 1446. The
number of R2UR moves there only
changed from 42 to 41. On PR
1910 with the two pages the
count went from 49 to 33 and the
median fell by 1.562 TOPS. The
static savings alone do not tell
us how much work is hidden by
the matrix pipe. The version
here starts from PR 1903. I have
kept the packed coordinates.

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
| [c686627c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51616371576) | 1308.155 | 1406.96 | 366.40 | 0.4765 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [46239488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617652521) | 1309.482 | 1410.41 | 366.58 | 0.3423 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [fc77a180](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618773322) | 1310.955 | 1412.03 | 366.27 | 0.3164 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [0a7968dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620047457) | 1304.028 | 1403.31 | 367.82 | 0.5415 |

## Reservations and overwrite order

There is one counter with an
initial count of four at byte
offset 231512 in each regular L4
block. Only the copy in logical
row zero receives votes. It
follows the existing receive
barrier at 231488, the
independent early slice barrier
at 231504 and the other word at
231496. The launch still uses
the original amount of shared
memory.

At step fifteen the third warp
group waits for the relevant
matrix reads. All 128 threads
join at barrier three. One
thread then reserves 8192 bytes
at its own receive barrier
before sending one arrival to
row zero. That thread belongs to
the group that just freed the
shared destination. Row zero
waits on the low bit of the
visit index. It issues the copy
to the column mask only when all
four votes have arrived. Each
local projection must see
completion of its own transfer.
There is a vote on the last
visit too.

I tracked both parts of the
split multiply, all three
projection readers, the retained
row and the early and ordinary
activation requests in a graph
for sixteen ranks. My first test
required the completion at every
other rank before the local
receive barrier could be reused.
That was too strong. A rank can
reuse its own barrier after its
own receive and reads. The next
multicast needs all four
reservations. I corrected the
test and left the code
unchanged.

I checked the following order
across consecutive visits. The
old local completion precedes
the next local reservation. The
previous issue precedes any new
vote. All four previous
completions and all twelve
previous projection reads
precede the new issue. The four
new reservations and votes
precede it as well. Each
destination waits before its
current projection.

The first seven lengths were 1,
2, 3, 4, 5, 8 and 17. I also
tested 6, 7, 9, 13, 16, 24, 31,
32, 33, 49, 65 and 97. The two
sets covered 328540 events,
602016 edges and 583360 checks.
The model caught 33 injected
errors including a missing
destination, a vote sent to the
wrong rank, a missing
prerequisite and a dependency
cycle. I also removed each of 39
source markers and exchanged
each adjacent pair in a copy of
the test input. The order check
failed on all 77. These tests
are evidence for the
dependencies in the model. They
cannot establish GPU progress.

## Routing

I extracted the sixteen halfword
masks from the device constant
section at offset 736. I
compared the 32 bytes with the
original table. I evaluated the
lane predicates and peer offsets
for all 6144 threads in a
cluster and checked the four
receivers of each copy. I
enumerated all 5040 permutations
of the seven regular cluster
positions. The four L4 positions
in each order use 16 requests
for 64 receivers per visit, for
a total of 80640 requests and
322560 deliveries. The requested
bytes per full visit go from
524288 to 131072. The HBM
traffic depends on the caches.
The host route test also caught
146 errors.

## Device listing

On CUDA 13.4.92, 68 of the 69
device bodies match PR 1903. The
last square kernel grows from
4488 to 4504 slots and still
uses 168 registers. There are
152 integer matrix instructions
there and 1174 across all
bodies, all without saturation.
There are no stack or local
bytes. The opcode order matches
separately for the matrix
instructions, ordinary barriers,
warp group commands, global
loads and stores, tensor map
loads and reductions. Of the
five bulk copies only the last
changes kind. There are four
additional synchronization
instructions including the two
checks for the new counter.

In the listing I checked the
local join at zero-based slot
3628, reservation at 3636,
remote arrival at 3641, phase
checks at 3650 and 4481 and
multicast at 3668. I followed
the receive check at 3881 to the
projection at 3992. I compared
the saved listing at 82 reviewed
slots and tested the check with
82 single no-op substitutions.

## Input and output checks

I reran the two-page tests from
PR 1903 on the new sources. They
cover 49152 sectors for 256 page
arrangements and 9216 transfers
over 113246208 bytes. The
lifetime test checks 137644416
final words and 63258624
deferred ones, 196608 paired
addresses and 98304 vector
addresses. I checked every one
of the 10263 strip sizes in the
partition test. A separate join
model for the delayed reads
checked 133208 order constraints
over fourteen lengths. I also
reran the check of the addresses
used by the retained row.

The CUDA 12 build leaves the new
path inactive. All 64 bodies
match PR 1903 with the original
80 stack bytes and 886 integer
matrix instructions without
saturation.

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
