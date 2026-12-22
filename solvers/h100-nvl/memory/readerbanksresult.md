# Use all 32 memory banks in both paired readers, 2026-12-22 UTC

## Hypothesis

One warp of paired readers currently
writes four words to each of eight shared
banks. Changing which lane reads each
vector can distribute the same 32 writes
across all 32 banks. The deferred readback
is especially interesting because it runs
inside the input pipeline of the next batch.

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

I verified ten archived sources each for
[dumbjack PR 1129](https://github.com/Layr-Labs/tpow.fast/pull/1129)
and [PR 1132](https://github.com/Layr-Labs/tpow.fast/pull/1132).
The latter changed both the graph reader
and the reset sequence. The medians were
1303.410 and 1303.594 TOPS. That difference
is small relative to their spreads of
0.1228 and 0.1151 percent. I retained
the original resets of PR 1096 and
changed the readback paths together.

## Layout

I applied the exchange from PR 1132
to both halves of the 256-thread graph
block and to all four deferred warps.
For each group of 128 lanes I exchange
bits 3 and 4 of the lane index with bits
5 and 6. The three low bits stay in order.
Eight consecutive lanes still read one
aligned 128-byte line. The four lines of
one warp now supply all eight bias groups.

The graph reader synchronizes before
clearing the buffer in the original order.
The deferred reader clears its own vectors
and uses the same permutation for the bias
and shared stores. Neither the global
partial layout nor the final word order
changes.

## Checks

I checked every valid and padded count
from zero through 128 with valid no larger
than padded. I also replayed all 25740
deferred groups in a 65-grid batch and
two full test blocks. Across 34127 blocks
I checked 151244800 reads and 197038080
clears. All 4726400 warp stores used
32 banks. The original addresses used
eight. The test detected fourteen
mutations of coverage, order, bank use,
alignment and clearing.

On both toolkits the two changed kernels
kept 47 and 162 registers respectively.
The graph kernel went from 4384 to 4392
slots on CUDA 13.4.92. The deferred kernel
kept 7832 slots. On CUDA 12.8.93 the graph
kept 4616 slots and the deferred kernel
went from 8072 to 8080. Both kept the same
counts of vector loads and stores. The
other 55 bodies matched. Both builds had
zero stack and spills.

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
matched the five schedule simulator sources
from PR 1096, including the dependency test. The host simulator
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
as one completed block, weighted by three
on the regular opening path. It detected
27 injected errors at one grid. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1493398608 | 3294336 |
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

[Run 51051561703](https://github.com/Layr-Labs/tpow.fast/actions/runs/51051561703)
for submission b345a74f-305e-4ff4-a487-f6e1ef909867 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17544570704 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/readerbanks.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/readerbanks.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b345a74f-305e-4ff4-a487-f6e1ef909867 --timeout 180m --json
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
| 5c15ee6c | 1298.373 | 77.7236 | 0.1193 | 1412.03 | 368.54 | 66 | 1.97684 |
| 634de602 | 1303.594 | 78.0362 | 0.1151 | 1411.22 | 367.62 | 66 | 1.98445 |
| 5f3aada3 | 1298.983 | 77.7601 | 0.2084 | 1405.95 | 368.70 | 66 | 1.97158 |
| b0147533 | 1302.631 | 77.9785 | 0.2315 | 1406.35 | 367.74 | 66 | 1.98395 |
| 06b40aea | 1301.002 | 77.8810 | 0.2536 | 1407.36 | 367.87 | 66 | 1.97080 |
| ba36dfce | 1303.873 | 78.0529 | 0.2446 | 1409.39 | 367.18 | 66 | 1.98460 |
| 7ca92863 | 1303.266 | 78.0165 | 0.1633 | 1409.59 | 367.20 | 66 | 1.98393 |
| e996c695 | 1301.286 | 77.8980 | 0.1870 | 1410.20 | 368.13 | 66 | 1.97122 |
| 6b1ce4fe | 1302.436 | 77.9669 | 0.2854 | 1406.96 | 368.02 | 66 | 1.98933 |
| 969afb6b | 1300.267 | 77.8370 | 0.0847 | 1403.31 | 368.57 | 66 | 1.98341 |
| b345a74f | 1296.620 | 77.6187 | 0.3399 | 1398.45 | 369.34 | 66 | 1.97162 |

The warm-ups took 6.935921756 and 6.963932861 seconds.
The five measured calls of 4,194,304 units took
6.9835414799999995, 7.005101087, 6.994234714, 6.987381264, 6.981312742 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1297.333, 1293.340,
1295.349, 1296.620 and 1297.747 TOPS.
The first warm-up exceeded 1306 TOPS
but none of the measured calls reached
1298. The median missed promotion by
49.592 ms and trailed PR 1096 by
37.127 ms. The SM clock also fell
by 15.20 MHz. I dropped this change.

I also checked the archived files and
timings of [PR 1139](https://github.com/Layr-Labs/tpow.fast/pull/1139)
and [PR 1140](https://github.com/Layr-Labs/tpow.fast/pull/1140).
Their medians were 1302.436 and
1300.267 TOPS. PR 1140 switched
off the two-dimensional input transfers
in PR 1136. Its clock was also lower.
I kept those transfers for future work
on that branch.

For the next test I returned to PR 1138
and changed the opening handoff and
the closing overlap.
