# Keep the issuer wait and return both reader credits on warp one with 160 KiB activation strides, 2026-12-22 UTC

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

## Official result

[Run 51070962486](https://github.com/Layr-Labs/tpow.fast/actions/runs/51070962486)
for submission 18a8ca08-078b-4bf0-9e83-4f2a5d971386 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17551898910 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/homeringissuer.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/homeringissuer.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 18a8ca08-078b-4bf0-9e83-4f2a5d971386 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 23c5b96f | 1296.506 | 77.6118 | 0.3543 | 1404.12 | 368.89 | 66 | 1.95492 |
| 946ae8c7 | 1303.684 | 78.0416 | 0.2267 | 1410.61 | 367.48 | 66 | 1.98544 |
| e8c81ad9 | 1305.361 | 78.1420 | 0.1453 | 1410.20 | 366.69 | 66 | 1.98423 |
| 2e3771d1 | 1303.022 | 78.0019 | 0.2254 | 1405.74 | 367.69 | 66 | 1.96173 |
| 4f8bf52c | 1304.018 | 78.0615 | 0.1693 | 1411.62 | 366.98 | 66 | 1.98312 |
| e47f4a4c | 1304.197 | 78.0723 | 0.2924 | 1408.78 | 367.34 | 66 | 1.98470 |
| dfd7905b | 1302.553 | 77.9738 | 0.1004 | 1405.54 | 367.54 | 66 | 1.96125 |
| b67f93f2 | 1303.652 | 78.0396 | 0.2678 | 1408.38 | 367.74 | 66 | 1.98426 |
| 6d30358f | 1303.420 | 78.0257 | 0.2296 | 1403.63 | 368.00 | 66 | 1.96227 |
| 38f07d2e | 1303.355 | 78.0218 | 0.2465 | 1411.42 | 366.81 | 66 | 1.98352 |
| 45379ece | 1303.178 | 78.0113 | 0.1294 | 1405.54 | 367.41 | 66 | 1.96237 |
| 18a8ca08 | 1303.113 | 78.0074 | 0.0777 | 1410.61 | 367.57 | 66 | 1.98400 |

The warm-ups took 6.905682498 and 6.935228547 seconds.
The five measured calls of 4,194,304 units took
6.950431463, 6.95022497, 6.952562346, 6.954471649, 6.955627637 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.513, 1303.551,
1303.113, 1302.755 and 1302.539 TOPS.
The spread was only 0.0777% but the
median missed promotion by 14.773 ms
and ran 11.974 ms slower than PR 1160.
PR 1162 led this change by 0.905 TOPS.
All five trials were below the PR 1160
median. The CUDA 12 build now succeeds,
but I am returning to the dense rings
of PR 1160 for scheduling experiments.

PR 1168 matched all ten top-level files
of PR 1150. I checked the archive and
the five rates. At 1303.178 TOPS it
fell within the range of the earlier
runs of the same worker.
