# Move three more row notifications to warp one on the PR 1160 worker

## Hypothesis

My PR 1160 moved two opening operations
off the warps responsible for TMA issue
and the early start of the next tile.
The same issue warp still returns row
credits at steps 8 and 10. Moving those
returns to the next warp can let the
issuer prepare more work. The closing
producer can likewise move the online
publication off warp eight.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [2c480e99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51057760472) | 1303.901 | 1406.15 | 367.72 | 0.1360 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [b62f0406](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061172209) | 1303.992 | 1409.39 | 367.29 | 0.0596 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [62be7ef5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51063120287) | 1304.140 | 1408.78 | 367.27 | 0.1875 |
| [946ae8c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51063824831) | 1303.684 | 1410.61 | 367.48 | 0.2267 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [2e3771d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065235866) | 1303.022 | 1405.74 | 367.69 | 0.2254 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |

## Evidence

In [PR 1160](issuerwaitresult.md) the median
was 6.940588199 seconds. One of the five
timed trials crossed the promotion
threshold. I preserved its source except
for the three operations below and a
comment. I compared the actual files
against PR 1156, where dadon also changed
activation transfers and the ring layout.
I want a measurement of the change to
warp ownership on its own.

The 4D layout in PR 1162 used a different
activation layout again and offloaded the
Y3 publication. PR 1161 has the same ten
files as PR 1150. Its median differed by
0.879 TOPS from that run, so an effect
of similar size can be difficult to
measure across separate submissions.
My PR 1163 used the extra wait with both
pairs sharing weights and measured
1304.197 TOPS. That was 1.164 below
PR 1160. I kept the PR 1160 layout
for this experiment.

## Reader returns

The elected lane in warp one now checks
the second transfer slot at step 8 on
the Y1 reader and step 10 on the regular
Y3 reader. These correspond to the final
transfers of the ten and twelve stages
allowed to overlap. The input reads have
to finish before the producer can reuse
those rows. The barrier parity, acquire,
release operation and counter address
stay fixed. The Y3 supplemental reader
still uses the previous full-row return
on the final column. The Y1 and Y3 row
groups are served by separate kernels.

For both readers warp zero still polls
for the next row at step 14. In the
opening it issues the optional next
step zero and explicitly waits for the
current step 15. I left the split last
step of the closing kernel unchanged.

## Producer publication

On Y3 the warp that waits for the
384-thread block at the first step of
the next visit moves from warp eight
to warp one. Thread 32 adds three to
the row counter after that barrier.
The other eleven warps only arrive.
The final visit still uses three
128-thread barriers and three single
credits. Each of sixteen writers posts
three credits and each of sixteen
readers returns one. For visit i the
readers wait for 64i + 48 and the next
writers wait for 64i + 64 before reuse.

## Checks

I extracted the new Y3 reader expression
and the counter goals. I checked all
lanes and all 32 possible leader offsets
on both ends of five schedule lengths
for four row indices, four columns and
both regular and supplemental roles.
I then checked every elected lane over
16644 visits and all sixteen columns.
The 267436032 cases gave 1065216 Y3
returns and the model counted 1065152
online publications plus 192 single
credits at the end. I checked all 66576
row epochs and nine mutations.

I also reran the opening lane tests
with the return at step 8 in warp one.
The 468910080 cases gave 2196480 input
returns, 1098240 Y1 returns and 1098176
lookaheads. The checks caught eighteen
mutations. Both lane tests used bounds
and undefined behavior checks.

The dependency graphs now put the online
publisher in warp group zero for both
phases. I ran eleven small schedules and
one full schedule, plus 30 faults at one
grid. The full opening drained 873238080
events and 1495594960 edges with 3294528
ordered uses. The closing drained
844990848 events and 1481557082 edges
with 3207828 ordered uses. The graph
tracks warp groups. I checked individual
lane ownership separately. These tests
cannot measure asynchronous device
execution.

I regenerated eleven other host test
sources and matched them to PR 1145
after path normalization. They cover
ordering, schedule boundaries, address
calculations and paired projection.

## Build

In CUDA 13.4.92, 58 of 64 kernels matched
PR 1160 byte for byte. The changed six
kept their register counts. The main
closing grew from 3888 to 3896 slots
and the other five retained their sizes.
There were no frames. Moving only the
Y3 publisher in a separate build left
61 bodies identical and kept the closing
at 3888 slots.

In CUDA 12.8.93, 58 bodies matched as
well. The 4 by 2 opening went from
1736 to 1728 slots and 168 to 167
registers. The main closing went from
4072 to 4080 slots and kept its 168
registers. The three prior stack frames
were unchanged.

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
