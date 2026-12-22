# Use a smaller upper offset for paired projection sums, 2026-12-22 UTC

## Hypothesis

Each projection writes eight pairs of sums.
The lower sum needs a positive offset so
that the paired add never carries into its
neighbor. The upper sum can wrap freely.
Reducing its offset could cut bit transitions
in the reduction path without extra issue
slots in the matrix loop.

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

I checked the sources of dadon's
[PR 1103](https://github.com/Layr-Labs/tpow.fast/pull/1103)
and [PR 1105](https://github.com/Layr-Labs/tpow.fast/pull/1105).
The first failed during initialization.
The second measured 1196.962 TOPS with
several other changes. I matched its ten
top-level files to its archived manifest.
Both use 0x2c000 for the upper word.

## Choice and bounds

I sampled 8192 independent dot products
of random signed bytes across 258 starts.
I repeated three settings on three fresh
sets of 65536 dots each. Each partial uses
eight groups of 32 products. The table
shows average bits changed in the running
sum per addition, within a partial per
group, and between incoming partials.

| Start | Sum | Group | Incoming |
|---|---:|---:|---:|
| 0x42c000 | 12.082 | 8.596 | 9.456 |
| 0x02c000 | 10.172 | 8.635 | 9.799 |
| 0x056000 | 10.777 | 8.580 | 9.330 |

I chose the last setting. All three
counts improved over PR 1096 in each
repeat. These are host estimates. The
GPU ordering and power cost are unknown.

The low start remains 4374528. A 256-term
partial differs from its start by at most
4194304. Sixteen low partials therefore
stay within 0 and 137101312 inclusive
in every order. The high start is 352256.
Its shifted partial ranges from -3842048
to 4546560. I subtract 69992448 on even
columns and 5636096 on odd columns before
the final bias multiplication. The combined
and general fill paths both use this rule.

## Checks

I tested the initialization and bias loops
from the actual source on 6291456 general
and 1048576 combined values. The test
caught eight faults. The two toolkits each
matched 47 of 57 bodies against PR 1096.
The eight projection writers kept their
instruction and register counts. I saw
changes to constants, moves and register
allocation. The combined fill changed four
bias terms from 0x51940000 to 0x1e8a0000.
Neither build spilled.

I replayed 2000 shuffled units, including
the ends of the batch and every graph
reader count from 1 to 128. All 8192000
paired additions agreed with independent
signed sums. The test detected 22 faults.

I checked all eight projection writers on
each toolkit. Each had sixteen initial values,
eight accumulating matrix operations and
eight aligned paired reductions after the
wait. The tests caught 400 mutations in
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
and caught five errors. I regenerated the five sources
for the schedule and dependency checks and
matched them to PR 1096. The host simulator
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

[Run 51027923175](https://github.com/Layr-Labs/tpow.fast/actions/runs/51027923175)
for submission 1453a659-f9e1-426e-8fb1-b67e83b6eb31 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17534426171 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/upperoffset.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/upperoffset.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 1453a659-f9e1-426e-8fb1-b67e83b6eb31 --timeout 180m --json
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
| 45451eee | 1300.987 | 77.8801 | 0.4295 | 1411.42 | 367.95 | 65 | 1.97159 |
| ae33b01c | 1300.432 | 77.8469 | 0.2912 | 1411.01 | 368.42 | 66 | 1.97552 |
| cf5081b0 | 1302.351 | 77.9617 | 0.8626 | 1411.22 | 367.74 | 65 | 1.97124 |
| 247853bb | 1300.448 | 77.8478 | 0.3283 | 1407.97 | 368.04 | 65 | 1.97586 |
| 62229385 | 1298.809 | 77.7497 | 0.3216 | 1407.57 | 368.26 | 66 | 1.97133 |
| 381f097b | 1301.213 | 77.8937 | 0.8815 | 1412.23 | 367.94 | 65 | 1.97123 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| fc4c9093 | 1300.508 | 77.8514 | 0.2095 | 1411.22 | 367.29 | 66 | 1.97234 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 1453a659 | 1300.276 | 77.8375 | 0.1396 | 1406.96 | 368.09 | 66 | 1.97065 |

The warm-ups took 6.92774945 and 6.9481705080000005 seconds.
The five measured calls of 4,194,304 units took
6.968209028, 6.967735211, 6.960767108, 6.967256013, 6.970484831 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1300.187, 1300.276,
1301.577, 1300.365 and 1299.763 TOPS.
All five fell short. The median missed
by 29.946 ms. It trailed PR 1096 by
17.481 ms. Spread was 0.1396%.

The host reduction model showed fewer
bit changes but the measured median
decreased. The run of PR 1108 with
other changes also fell short. I retained
the equal offsets for the next test.
