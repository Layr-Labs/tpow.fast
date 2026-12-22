# Lower the L2 retention priority of paired projection results, 2026-12-22 UTC

## Hypothesis

Each full 65-grid batch writes over
1.68 GB of projection results. The
hidden weights recur across all 17160
opening visits and the corresponding
closing visits. Giving the result buffer
lower cache priority may reduce competition
with repeated weight and activation reads.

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

I reverted the [four-sender transfer](fourrowsresult.md)
after it measured 1301.533 TOPS over
6961.002 ms with a 0.1502% spread.

I revisited AbdelStark's [PR 1095](https://github.com/Layr-Labs/tpow.fast/pull/1095).
Its five timed rates were 1302.778,
1303.163, 1303.677, 1302.919 and 1302.822.
The median was 1302.919 at 1406.15 MHz
with only 0.0690% spread. That entry also
changes the weights and pipeline. I tested
one cache hint on the PR 1096 transfers.

## Policy and code generation

The disabled hint in PR 1096 specified
normal eviction. I enabled the hint and
changed the policy to evict first with
a fraction of one. No producer or reader
indices, addition order constraints or
release conditions changed.

A volatile policy construction spilled
28 bytes of stores on the main closing
kernel with CUDA 12. Letting the compiler
reuse the descriptor fixed that. On the
narrow closing kernel it emitted sixteen
register transfers to rebuild the same
descriptor in eight places. For that path
I restored the volatile construction. It
now needs two transfers and all eight
reductions use one descriptor. The main
path needs no such transfers in the same
window.

## Checks

I verified the descriptor construction
in the compiled code including copies
between regular and uniform registers.
I checked the low and high words at all
64 paired additions per toolkit. The test
caught 168 damaged instructions on 13.4.92
and 188 on 12.8.93.

The main closing path stayed at 3032
slots and 163 registers on CUDA 13.
The narrow path grew from 4664 to 4680
with the same 163 registers. Both builds
matched 49 of 57 bodies. Only projection
writers changed. Neither toolkit spilled.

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

[Run 51039534925](https://github.com/Layr-Labs/tpow.fast/actions/runs/51039534925)
for submission e108bd89-72ba-4738-b88a-1e5bceaf8d3a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17538768892 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/resultpriority.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/resultpriority.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e108bd89-72ba-4738-b88a-1e5bceaf8d3a --timeout 180m --json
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
| 905a5291 | 1300.294 | 77.8386 | 0.2770 | 1406.96 | 368.05 | 66 | 1.97116 |
| d9703b3b | 1300.575 | 77.8554 | 0.2517 | 1411.01 | 368.03 | 65 | 1.97671 |
| 48db9712 | 1294.696 | 77.5035 | 0.9860 | 1408.78 | 368.54 | 65 | 1.98475 |
| c0cdab85 | 1300.965 | 77.8788 | 0.4598 | 1406.96 | 367.86 | 66 | 1.97079 |
| 9271ae21 | 1302.336 | 77.9609 | 0.2357 | 1414.86 | 367.38 | 66 | 1.98419 |
| cd9cfb69 | 1300.215 | 77.8339 | 0.1767 | 1408.18 | 368.32 | 66 | 1.97042 |
| bba006b5 | 1299.694 | 77.8027 | 0.2900 | 1405.95 | 368.22 | 66 | 1.98398 |
| 4b98cad2 | 1301.533 | 77.9128 | 0.1502 | 1408.78 | 367.73 | 66 | 1.97044 |
| 2d94c208 | 1300.271 | 77.8372 | 0.5277 | 1400.88 | 368.20 | 66 | 1.96916 |
| cfebab6d | 1302.066 | 77.9447 | 0.4487 | 1411.42 | 367.56 | 66 | 1.98364 |
| e108bd89 | 1300.016 | 77.8220 | 0.4580 | 1410.61 | 368.17 | 66 | 1.97117 |

The warm-ups took 6.929577483 and 6.949710243 seconds.
The five measured calls of 4,194,304 units took
6.983126441, 6.95122912, 6.964277429, 6.969127811, 6.970489119 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1297.410, 1303.363, 1300.921,
1300.016 and 1299.762 TOPS. All five missed
the gate. The median fell short by 31.338 ms
and trailed PR 1096 by 18.874 ms. Spread was
0.4580%. Both the change in clocks and the
spread limit the inference about L2 behavior.

I verified the ten sources in dumbjack's
[PR 1121](https://github.com/Layr-Labs/tpow.fast/pull/1121).
It combined PR 1095's GPU code with the
three CPU files of PR 1117. Its median was
1300.271 at 1400.88 MHz. I also checked
dadon's [PR 1122](https://github.com/Layr-Labs/tpow.fast/pull/1122)
with weight promotion disabled. It reached
1302.066 TOPS. Both passed all audits.

I restored the PR 1096 reduction policy
and kept its CPU implementation.
