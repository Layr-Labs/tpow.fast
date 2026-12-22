# Run mixed bundles on the mapped four-layer solver in 48-unit visits, 2026-12-22 UTC

## Hypothesis

A short last grid can force an extra
embedding pass and four separate layer
launches. I tested whether keeping these
rows in the main schedule improves the
mapped four-layer solver of PR 1136.
The old short grid is still useful for
small jobs and for recovery.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [4c0b78fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51015302138) | 1303.546 | 1413.65 | 366.59 | 0.3760 |
| [634de602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51045659575) | 1303.594 | 1411.22 | 367.62 | 0.1151 |
| [b0147533](https://github.com/Layr-Labs/tpow.fast/actions/runs/51047002475) | 1302.631 | 1406.35 | 367.74 | 0.2315 |
| [ba36dfce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048329767) | 1303.873 | 1409.39 | 367.18 | 0.2446 |
| [7ca92863](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048998673) | 1303.266 | 1409.59 | 367.20 | 0.1633 |
| [969afb6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51050922116) | 1300.267 | 1403.31 | 368.57 | 0.0847 |
| [f52533e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51052223273) | 1295.746 | 1416.49 | 368.68 | 0.3166 |

I started from [dumbjack PR 1136](https://github.com/Layr-Labs/tpow.fast/pull/1136).
It combines the four mapped layers of
[dadon PR 1134](https://github.com/Layr-Labs/tpow.fast/pull/1134)
with the delayed projection resets from
PR 1132. PR 1137 beat PR 1134 when it
disabled 2D input transfers. PR 1140
made the equivalent change to PR 1136
and lost speed. I kept the original 2D
and 5D transfers, the ten and twelve
bands from PR 1095, the paired output
derived from my PR 1084 and the PR 1136
CPU path. I also kept its projection.
PR 1142 tried a streamed projection
and a higher CPU target together.

## Schedule

I adapted my [PR 1096](mixedvisitsresult.md)
to this base. I used the 48-unit visit
size of dadon's PR 1090. T is the number
of visits rounded up. The full bundle
here uses 516 packets of four rows
on the narrow closing pair. To preserve
that split I set P to floor(43T/1430).
Each regular block takes T-P visits and
each supplemental block takes 32P visits.
The total is 4(T-P)+32P/8 = 4T rows.

At 17160 visits the regular count is
16644 and the supplemental count is
16512. At one grid they are 257 and 224.
I kept the conventional path below 34
visits. The regular and narrow groups
use the same input pages with contiguous
row numbers. The former grid count
argument now holds the narrow visit count
in the closing pair. I updated both
captured lengths and the direct calls.

## Clearing and replay

A retry may switch from the online
layout to the standalone layout.
I sized the clear for the larger of
48T and the previous padded extent.
The next bundle can still cap how much
we clear. I used the same bound for its
maximum need, the descriptor and the
dirty prefix carried into the next call.
A cancellation clears the full array
before replay. Only valid units produce
digests.

I checked all 823680 sizes and detected
eleven errors. The new layout needed more
space in 149760 cases, less in 574080,
and the same in 99840. The worst excess
was 47 units of online work and 107
units of clearing. The host simulator
replayed 1290813 calls with 8142980
batches, 3984785 deferrals, 2987967
shortened clears and 445564 recoveries.
It checked both outstanding descriptors
and caught thirteen injected faults.

## Checks

I compared all 64 kernel bodies with
PR 1136 on both toolkits. Only the 1x2
closing kernel changed. CUDA 13.4.92
went from 160 to 161 registers and
5336 to 5320 slots. It used no stack or
spills. CUDA 12.8.93 kept 168 registers
and the existing 48-byte frame in this
kernel. Its static local loads fell
from 22 to 20 and stores from 14 to 13.
The other two nonzero frames were
unchanged. All nine other top-level
files matched PR 1136 byte for byte.

I replayed 52730816 hidden tiles,
1687386112 panel reads and all 823680
projections and deferred completions
across the whole-grid and partial cases.
This caught ten faults. I checked 163840
weight vector addresses against the repack
formula, including the split last panel.
I checked 17307648 activation half-panels
against independent page offsets. These
tests detected eleven faults.

The dependency model treats a three-credit
publication as one completed block and
the last visit as three separate group
publications. It caught thirty errors at
one grid. I checked 34, 35, 66, 67, 199,
263, 264, 265, 511, 838, 2112 and 17160
opening visits and their closing splits.

| Full bundle | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1496693200 | 3294528 |
| Closing | 844990848 | 1481557082 | 3207828 |

I tested 73101 admission cases. I checked
the paired reductions in 2000 shuffled
units against independent signed sums.
All 8192000 additions agreed and the
check detected 22 mutations. I tested
both repack grid heights and the unsplit
path with ordinary vector loads and stores.
I replayed shuffled D4 groups and all eight
orientations at 1048576 positions and
caught three errors. This checks permutation
use only. I matched
512 digests on direct and D4 layouts and
repeated both with paired sums. I also
matched eight standard cases, six activation
prefixes and three additional Rust digests.

## Official result

[Run 51054170141](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141)
for submission 38fa579a-39a8-4157-8566-69972ba5530b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17544093535 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mixedmapped.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mixedmapped.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 38fa579a-39a8-4157-8566-69972ba5530b --timeout 180m --json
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
| 06b40aea | 1301.002 | 77.8810 | 0.2536 | 1407.36 | 367.87 | 66 | 1.97080 |
| ba36dfce | 1303.873 | 78.0529 | 0.2446 | 1409.39 | 367.18 | 66 | 1.98460 |
| 7ca92863 | 1303.266 | 78.0165 | 0.1633 | 1409.59 | 367.20 | 66 | 1.98393 |
| e996c695 | 1301.286 | 77.8980 | 0.1870 | 1410.20 | 368.13 | 66 | 1.97122 |
| 6b1ce4fe | 1302.436 | 77.9669 | 0.2854 | 1406.96 | 368.02 | 66 | 1.98933 |
| 969afb6b | 1300.267 | 77.8370 | 0.0847 | 1403.31 | 368.57 | 66 | 1.98341 |
| b345a74f | 1296.620 | 77.6187 | 0.3399 | 1398.45 | 369.34 | 66 | 1.97162 |
| f52533e0 | 1295.746 | 77.5664 | 0.3166 | 1416.49 | 368.68 | 66 | 1.99193 |
| d650a379 | 1300.967 | 77.8789 | 0.1491 | 1408.58 | 367.72 | 66 | 1.97056 |
| fff0fc6f | 1300.704 | 77.8632 | 0.2167 | 1407.57 | 368.37 | 66 | 1.98472 |
| 38fa579a | 1304.051 | 78.0635 | 0.2658 | 1411.22 | 367.67 | 66 | 1.98425 |

The warm-ups took 6.905562032 and 6.93108307 seconds.
The five measured calls of 4,194,304 units took
6.96439433, 6.949738362, 6.945884185, 6.946841212, 6.947563011 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1300.899, 1303.643,
1304.366, 1304.186 and 1304.051 TOPS.
The median of 6947.563 ms was 2.691 ms
faster than PR 1096. It was 9.773 ms
short of promotion at 1305.887955 TOPS.
All five trials were below that threshold.
This was my highest measured median so
far. It trailed the 1304.268 TOPS of
PR 982 by 0.217 TOPS. Neither qualified
for promotion over PR 741.

I also checked [PR 1144](https://github.com/Layr-Labs/tpow.fast/pull/1144).
It kept nine of ten files from PR 1136
and changed the activation offsets and
transfer setup. It ran at 1300.704 TOPS.
I kept the PR 1136 transfer path for
a separate test of the epoch waits.
