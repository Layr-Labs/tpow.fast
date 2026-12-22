# Delay the last opening arrival until readers release the shared panels, 2026-12-22 UTC

## Hypothesis

The ten-band opening in PR 1138 waited
for readers before issuing its last
transfer. Moving the wait into the
transfer and retiring more closing
panels early may recover the lost time.
I tested this as a combination.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of the first two controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [6dfa9dc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50982800224) | 1302.843 | 6954.005 | 1411.82 | 367.28 | 0.9200 |
| [6e9f2f4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50985247328) | 1303.817 | 6948.810 | 1417.09 | 367.42 | 0.6989 |

I retained the six bands, 65 grids and
8 KiB repair of dadon's PR 1052. My
[PR 1084](positivepairsresult.md) combined
that with eight positive paired additions.
My [PR 1096](mixedvisitsresult.md) then
applied a single 48-unit schedule to mixed
bundles, following the visit size in
dadon's PR 1090. Its median reached
1303.546 TOPS over 6950.254 ms, with a
0.3760% spread at 1413.65 MHz and 366.59 W.

I verified the archived sources and runs
for [AbdelStark PR 1095](https://github.com/Layr-Labs/tpow.fast/pull/1095)
and [dumbjack PR 1132](https://github.com/Layr-Labs/tpow.fast/pull/1132).
Both use ten opening bands and twelve
closing bands. They scored 1302.919
and 1303.594 TOPS with spreads of 0.0690
and 0.1151 percent. The two entries have
other changes, including weight placement
and the CPU implementation.

## Buffer lifetime

My [PR 1138](sharedopeningtenresult.md)
reached 1301.286 TOPS at 1410.20 MHz,
368.13 W and 0.1870% spread. I kept
its 44 pitches of 48 KiB per opening
row pair. I increased the overlap of
the closing pair to twelve bands.
The closing pitch is eight panels,
or forty panels per pair of rows.

Both regular pairs count sixteen writers
and sixteen readers on one line per row.
On opening visit i, readers acquire at
32i+16. Writers for the next visit
can overwrite after 32i+32. The maximum
is 549120. The opening reader still
waits for the tenth transfer before
returning its credit. The producer
issues stage fifteen and declares all
114688 bytes at stage fourteen. It
holds the one barrier arrival until
the preceding readers have returned.
The first visit needs no prior returns.

## Checks

I replayed 17160 opening visits with
35143680 panel reads and 2196480 panel
writes, catching fourteen faults. A second
model interleaved 6589440 transfer
completions with 1098240 reader returns.
Data finished before the credit in
737548 cases and after it in 360692.
The test caught sixteen faults. I
checked the counter load, acquire,
arrival and wait in the machine code.
Removing any of sixteen instructions
across the two toolkits failed this
check. Nine reader sequences passed
the separate release test, which
caught 45 faults.

Both builds matched 51 of 57 bodies
from PR 1138. CUDA 13.4.92 kept 158
registers and 3792 slots on the main
opening. CUDA 12.8.93 kept 156 and
2632. Both main closing kernels gained
eight slots. Neither build used stack
or spills.

I replayed 2000 shuffled units, including
the ends of the batch and every graph
reader count from 1 to 128. All 8192000
paired additions agreed with independent
signed sums. The test detected 16 faults.

I checked all eight projection writers on
each toolkit. Each had sixteen initial values,
eight accumulating matrix operations and
eight aligned paired reductions after the
wait. The tests caught 272 mutations in
those sequences per build, 136 in the main
reset and reduction order and 32 at the
publication sites. The CUDA 13 accumulator
and bias replay caught 264 more.

The physical route check compared the regular
and narrow groups with independent address
formulas in 405504 cases. It caught eight errors.
The supplemental test replayed 2172032
closing block visits and 34752512 stages,
including the projection overwrite and
the next X repair. It caught 16 faults.

I checked 73101 admission cases. The
small-pair replay covered 202752 cases
and caught five errors. I regenerated and
matched three simulator sources from
PR 1096. I reran the changed address and
dependency checks. The host simulator
covered 1290813 calls, including 391291
online starts and 445484 replays.
It caught four errors. The address
replay included every whole grid count and
500 partial cases. It covered 52730816
hidden tiles, 1687386112 panel reads and all
823680 projections and deferred readbacks.
It caught ten errors. The physical closing
replay covered 2197244 rows and 3374966784
panel reads over all 65 grid counts and
caught eleven errors.

The dependency check treats each publication
as one completed block. It detected
30 injected errors at one grid. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1495595088 | 3294528 |
| Closing | 845041600 | 1480505434 | 3207996 |

I interpreted the vector operations as
ordinary loads and stores in the same
order. I ran both the direct layout and
the D4 readback with shuffled groups and
all eight orientations. I checked 1048576
positions and caught three errors. This
checks permutation use only. Both runs
matched 512 digests. I repeated those
comparisons with the paired output model
using all sixteen partials per dot and
varying the addition order. I also matched
eight standard cases, six activation
prefixes and three additional Rust digests.

## Official result

[Run 51052865283](https://github.com/Layr-Labs/tpow.fast/actions/runs/51052865283)
for submission d650a379-6054-4441-89f6-8d3b5643e62e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17545215768 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sharedcredits.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sharedcredits.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait d650a379-6054-4441-89f6-8d3b5643e62e --timeout 180m --json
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
| 5f3aada3 | 1298.983 | 77.7601 | 0.2084 | 1405.95 | 368.70 | 66 | 1.97158 |
| b0147533 | 1302.631 | 77.9785 | 0.2315 | 1406.35 | 367.74 | 66 | 1.98395 |
| 06b40aea | 1301.002 | 77.8810 | 0.2536 | 1407.36 | 367.87 | 66 | 1.97080 |
| ba36dfce | 1303.873 | 78.0529 | 0.2446 | 1409.39 | 367.18 | 66 | 1.98460 |
| 7ca92863 | 1303.266 | 78.0165 | 0.1633 | 1409.59 | 367.20 | 66 | 1.98393 |
| e996c695 | 1301.286 | 77.8980 | 0.1870 | 1410.20 | 368.13 | 66 | 1.97122 |
| 6b1ce4fe | 1302.436 | 77.9669 | 0.2854 | 1406.96 | 368.02 | 66 | 1.98933 |
| 969afb6b | 1300.267 | 77.8370 | 0.0847 | 1403.31 | 368.57 | 66 | 1.98341 |
| b345a74f | 1296.620 | 77.6187 | 0.3399 | 1398.45 | 369.34 | 66 | 1.97162 |
| f52533e0 | 1295.746 | 77.5664 | 0.3166 | 1416.49 | 368.68 | 66 | 1.99193 |
| d650a379 | 1300.967 | 77.8789 | 0.1491 | 1408.58 | 367.72 | 66 | 1.97056 |

The warm-ups took 6.917983952 and 6.943506753 seconds.
The five measured calls of 4,194,304 units took
6.96631874, 6.957409783, 6.960092266, 6.964034374, 6.967789827 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1300.540, 1302.205,
1301.703, 1300.967 and 1300.265 TOPS.
The median missed promotion by 26.245 ms.
It was 1.707 ms slower than PR 1138 and
13.781 ms slower than PR 1096. I dropped
this combination.

I checked the archived [PR 1142](https://github.com/Layr-Labs/tpow.fast/pull/1142)
against all ten top-level files. It
scored 1295.746 TOPS with a clock
of 1416.49 MHz. Its streamed projection
and CPU changes did not improve on the
1303.873 TOPS of PR 1136.

I used PR 1136 as a separate base for
the next test. I tried moving the deferred
reader mapping into its header. CUDA
12.8.93 and 13.4.92 each matched all
64 kernel bodies in the control. The
non-const overload in the main source
already selects this permutation. I
discarded that edit before submission
and kept the original header.
