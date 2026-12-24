# Send the remaining activation slices from two warp groups after a local join

## Where the opening of a visit waits

PR 1903 retains the weights of
the last two steps in the square
L4 kernel. At the end of one
visit the first warp group sends
one quarter of the next step-one
input early. After its
projection and reductions that
same group posts the other three
quarters. It can get stuck
waiting for other blocks before
it can move into step zero.

I adapted the split in dadon PR
1916. The third group has enough
of the input to start step one.
After its first four multiplies
it can post the two quarters for
rows zero through 95 of both
panels. The second group posts
the last quarter from the end of
step zero. I want the first
group to keep issuing multiplies
while this happens.

I kept the row returns from PR
1903. They signal only the three
other blocks in the row. The
last quarter overlaps the bytes
of the previous projection. In
column three I need the local
projection read as well. In PR
1916 the local handoff used
another shared counter. I used
the first warps of two groups
and a named barrier for that
handoff. The first warp arrives
after the earlier three-group
join. The second warp waits
before its elected thread
reserves the last quarter. Only
column three does this and only
between two visits. The use of
barrier five to publish results
from L3 is in a different block.
There is no competing user of
five on this path.

## Controls

In the report for PR 1916 the
six private pairs favored the
split by 0.628 TOPS on average.
Its official median was
1311.238, below the 1312.114 of
PR 1872. Its last three averaged
1311.551 against 1311.675. A
single official run cannot
resolve a difference of this
size.

I built both the third counter
and the two-warp handoff on PR
1903. In the compiled handoff I
see two fewer phase checks, one
fewer counter initialization and
one fewer arrival on a counter.
There is an additional named
barrier arrival and wait. I kept
all three consumer waits for the
second group. Removing the early
wait saved one static check in
another build, but that relies
on ordering through the
reservation of a different
transfer.

The reference for this
experiment is my PR 1903. The
projection still uses four
independent weight requests. The
cuts at six and five, the two
pages, the order of the four
conversions and the bias counts
are unchanged.

## Independent changes

PR 1930 shared the projection
requests on this same worker. I
measured 1308.668 TOPS and an
average of 1308.283 in the last
three trials. The median was
3.257 below PR 1903. The average
over trials three through five
was 3.399 below the same
control. The minimum was
1307.292 compared with 1310.311
on PR 1903.

The projection requests came to
131072 bytes per full visit
instead of 524288. All earlier
reads in a column must retire
before the transfer, and a late
block can slow three others. The
difference in the measured time
includes both the extra
coordination and any gain from
the reduced requests. I have no
counter for the bytes that
reached HBM. To measure the
split separately I started again
from the original schedule. I
also compiled both changes
together and set that build
aside for now.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [b61f3e8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559641179) | 1311.002 | 1413.45 | 365.31 | 0.2513 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [94c8761a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51606885854) | 1310.933 | 1413.24 | 365.70 | 0.3133 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [81fbbc72](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608012802) | 1310.360 | 1413.24 | 365.33 | 0.3440 |
| [c3d3a83e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51609123145) | 1309.662 | 1416.69 | 366.28 | 0.0915 |
| [9b307823](https://github.com/Layr-Labs/tpow.fast/actions/runs/51610980152) | 1310.906 | 1414.26 | 365.68 | 0.4346 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [ba3a082d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51612814500) | 1311.591 | 1411.22 | 365.68 | 0.3163 |
| [179cc3ae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51613366125) | 1309.985 | 1411.01 | 366.36 | 0.3183 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [202532a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615764037) | 1310.363 | 1407.77 | 366.24 | 0.4135 |
| [c686627c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51616371576) | 1308.155 | 1406.96 | 366.40 | 0.4765 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [46239488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617652521) | 1309.482 | 1410.41 | 366.58 | 0.3423 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [fc77a180](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618773322) | 1310.955 | 1412.03 | 366.27 | 0.3164 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [0a7968dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620047457) | 1304.028 | 1403.31 | 367.82 | 0.5415 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [f24ad96a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51621236131) | 1312.065 | 1413.65 | 365.47 | 0.2012 |
| [38ed55b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51621996409) | 1310.886 | 1414.66 | 366.10 | 0.2837 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [1afa2812](https://github.com/Layr-Labs/tpow.fast/actions/runs/51624525743) | 1310.834 | 1412.43 | 366.05 | 0.4128 |
| [283820fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51625052190) | 1308.668 | 1408.18 | 366.46 | 0.2472 |

## Addresses and phases

Each input quarter is 12288
bytes. The two slices sent by
the third group begin at 114688
and 172032, with a separation of
57344. Each ends before the
projection weights at 188416.
The last slice begins at 184320,
covering those weights through
byte 196607. It must see all
four blocks finish reading
before it can overwrite them.

I extracted the source panel,
row and byte expressions,
including the panel reversal,
and checked 119844 pairs of
global and shared addresses with
sanitizers. This covered every
transition over 9988 regular
visits, four rows and three
slices. I injected six address
errors. The test rejected all
six.

The lower two requests use two
counters at 0x38440 and 0x38448.
The first collects eight votes.
The second expects 24576 bytes.
Both use the parity of the
preceding visit. The last
quarter still reuses the
ordinary receive barrier at
0x38008. It expects 12288 bytes.
The previous visit had eight
uses of the same receive
barrier. The ready parity for
the new step one is zero. At
visit zero all groups use the
original ready test.

The two counters are in an
unused bias bank in regular L4.
I extracted the regular bank
choices and transfer flags and
checked 10227712 steps for four
rows and sixteen columns over
9988 visits. The 64 bias uploads
all land in bank zero on step
two of the opening visit. The
test detects four changes to the
flags or bank. The L3 branch
still uses bank one for its
bias.

## Who sends each vote

Each of the first two warp
groups posts two votes after
completing the step fifteen
reads. The destinations are
columns zero and two of the same
logical row. For each of the 16
ranks I tracked all 384 threads.
I counted 64 new votes, 48
returns for the ordinary row, 16
votes for the early quarter and
64 deliveries. I also checked
the counts of three and seven
for the weighted returns. For
the last quarter the sender must
see the row returns and its own
local join.

I initially expected any change
to a lane selector to break
routing. Of 98 mutations 80
changed the behavior and were
detected. Sixteen changed only
the fourth lane bit, which the
peer mapping masks off. Two
exchanged lanes five and seven
at ranks four and five, where
both reach the same block. I
checked every destination in all
eighteen equivalent cases. The
submitted constants are
unchanged.

## Dependencies

I modeled all sixteen ranks over
lengths 1, 2, 3, 4, 5, 8, 17, 32
and 49. This covered 93360
events and 178736 edges. I
checked 106016 ordering and
reachability conditions. For the
upper quarter I required a path
from every projection read in
every block of its row. For the
lower two quarters only the
readers in groups zero and one
have to be done. The early
quarter must see the first part
of group one and the last part
of group two. The next step zero
must also see its own even-stage
join.

Of 43 graph changes 42 failed.
Omitting the direct wait for the
early quarter in the second
group left a path via the third
group's wait and its reservation
for the lower data. This is the
reason I built the separate
version mentioned above. The
code here keeps both direct
waits. The source checks include
the local arrival and wait, the
remote votes, the reservation
sizes and the first and last
visit guards. I removed the 235
markers one at a time and
verified that each removal
failed. The graph checks order
in a model. Only execution can
reveal progress or performance
on the device.

I reran the two-page tests from
PR 1903. The checks covered
49152 sectors, 9216 transfers
over 113246208 bytes and 10263
strip sizes. The final and
deferred reader checks covered
137644416 and 63258624 words
respectively. The delayed reader
join passed 133208 checks and
detected 16 timing faults and
three routing faults.

## Device listing

On CUDA 13.4.92 only the regular
closing square changed among 69
device bodies. It retained 168
registers and 152 integer matrix
instructions. There are 1174
matrix operations without
saturation across all bodies.
None has a stack or local bytes.
The original, the version with a
third counter and this one have
4488, 4560 and 4568 instruction
slots respectively in the
changed kernel.

I checked the local arrival at
slot 4165 after the join at
4127. At the start of the next
visit the matching wait at 2598
precedes both the elected thread
branch and the reservation at
2601. The row check is at 2616
and the upper request at 2630.
For the lower request the
reservation, phase check and
multicast are at 2769, 2773 and
2801. The four first-panel
matrix operations are at 2749,
2752, 2755 and 2758. I checked
74 reviewed slots in the saved
listing and detected all 74
no-op substitutions.

Both local and staged CUDA
12.8.93 builds retained all 64
device bodies from PR 1903 with
886 ordinary integer matrix
instructions and the original 80
stack bytes.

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
