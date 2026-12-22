# Keep the issuer wait and return both reader credits on warp one with 160 KiB activation strides

## Hypothesis

PR 1162 maps each activation panel to
the half of L2 used by its readers.
A reader of a regular half panel needs
just one 4D TMA issue. An issuer can
also get started on the next visit
while another warp waits to release
credit for this row. I tested this
combination with an explicit final
wait on the elected issuing lane.

## Comparison

I checked the ten top-level solver
files for the dense and earlier mapped
layouts, and all eleven for PR 1162.
I recomputed each median from the five
timed trials. The H100 NVL runs below
used the 400 W setting with CUDA 13.4
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [38f07d2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51069590073) | 1303.355 | 1411.42 | 366.81 | 0.2465 |

I used dadon's PR 1162 as my base.
It measured 0.493 TOPS below PR 1156.
This difference alone is too small
to pick a layout. In my PR 1160 the
issuer wait went with two changes to
the warp doing the notifications.
Extending the same pattern to three
more operations lost 1.709 TOPS in
PR 1165 on the dense layout. PR 1167
used this wait with the two regular
maps and scored 1303.355 TOPS, so I
want to check the single-transfer path
for the regular pairs.

## Waits and credits

I left the two warp one publications
and the warp one input return in place.
The two readers now also return credit
from the elected lane of warp one at
steps 8 and 10. They acquire completion
of steps 9 and 11 before doing so. The
regular rows may overlap only the ten
or twelve steps just retired.

In the online opening only the L1
return needs the early step 15 acquire.
The elected issuer of either layer
now acquires step 15 after the optional
next step zero. The prefilled opening
keeps the early wait in warp zero.
The Y3 split last transaction and the
per-group final publications retain
their existing ordering.

## Storage

The aligned buffer has 32 MiB starting
at a 2 MiB boundary. A phase value from
that allocation controls the predicted
home of each 4 KiB block. The same
value determines both reader and writer
addresses even if the prediction misses.

The online input occupies slabs 6 to 21.
For pair p at visit i the Y1 slab is
p plus six on even visits and p on odd
visits. The input and Y1 select opposite
homes. Y3 uses p plus four on odd visits
and p otherwise. All three use a 4D
tensor map with the 160 KiB stride on
the plane axis. A panel spans six 4 KiB
planes. One rank of a 4 by 4 group loads
three. The two panels in one pair begin
16 KiB apart. The four rows of the pair
fit into a 1 MiB slab.

The supplemental Y3 rows occupy the
remaining 12 MiB in the closing. A 5D
map with an 80 KiB stride gathers two
triples of planes. The last 8 KiB that
can be overwritten by projection uses
a second, smaller box starting at the
second plane of the second triple.

## Host checks

I compared the producer addresses to
the global addresses implied by each
descriptor in shared memory order.
Across seven masks I checked 6594560
vector addresses, 24864 separate blocks
and 896 supplemental repairs. I checked
6144 embedding cases and 15728640 role
and row cases over all 65536 masks.
The scheduling test covered 2163456
slot visits including 1485224 overlaps.
Each overlap fell within the previous
reader's released prefix. All sixteen
injected faults were detected.

I checked 163840 weight vectors and
4260864 half-panel addresses across
66576 closing rows. I checked 52730816
projection tiles, 1687386112 reads and
823680 partial and cleared outputs.
The two tests caught eight and ten
mutations respectively.

I compared the generated sources for
fourteen checks with prior tests,
including both narrow pairs and the
dependency graph. The graph drained
3294528 ordered uses in the opening and
3201636 in the closing. I checked both
warp one reader predicates. There were
468910080 opening cases and 267436032
closing cases, including 1098240 Y1
and 1065216 Y3 reader returns. All
eighteen opening and nine closing
mutations were detected. These tests
do not time real barrier arrivals.

## Build

Only tpow_solver.cu differs from PR 1162.
Its original compiler guard excluded
CUDA 12. Both compilers now specialize
the regular and supplemental sides
separately. This keeps the distinct
maps on the correct paths. CUDA 12
keeps the earlier peer return.

On CUDA 13.4.92, compared with a control
that only adapts the version checks,
57 of 64 kernels matched byte for byte.
The main opening retained 4752 slots
and fell from 162 to 160 registers.
Mid went from 1752 to 1744 slots and
the side from 8072 to 8064. The main
closing retained 3888 slots and 165
registers. All 1174 static integer
matrix sites had signed saturation.
There were no frames.

In CUDA 12.8.93, separating the first
and last four steps in the regular
narrow L3 loop grew the combined
narrow kernel from 4768 to 5672 slots.
It cut the frame from 184 to 16 bytes
and static stack instructions from 129
to twelve. The sum of frames fell from
208 to 40 bytes. This compiler change
leaves all 64 CUDA 13 bodies identical
to the build before the loop change.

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
