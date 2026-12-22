# Allow directed three-way exchanges in the joint row and column search, 2026-12-22 UTC

## Hypothesis

One ordering of a hidden layer sets
both the output row order and the
next layer's input column order. The
existing search swaps two four-channel
groups if both choose each other.
Three groups can sometimes improve
together even when no pair can. I
tested whether the extra search up
front can pay for itself across all
the multiplies that reuse the weights.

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
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e2fa1894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51056398064) | 1303.157 | 1411.62 | 367.38 | 0.3598 |

I used [PR 1145](mixedmappedresult.md)
as the control. My [PR 1148](exitacquireresult.md)
ran 4.767 ms slower by median despite
a fast second timed trial. I kept the
original waits. The parent combines
the mixed visits from PR 1096 with
dumbjack's PR 1136. I kept the mapped
four layers and the joint distance table
from dadon's PR 1134, the delayed resets
of PR 1132 and the paired projection.

## Assignment

For each of three boundaries between
layers, the existing table has 16 target
rows and 16 candidate quads. Each entry
contains a cost and the best of eight
orientations. I left all entries unchanged.
A thread now evaluates its source as
a swap partner and as the next member
of each possible directed triangle.
I subtract the respective diagonal costs.

I only consider strict improvements.
I put the smallest index first in a
cycle without reversing its direction.
For a pair I repeat the lower index.
The three hexadecimal digits then give
an unambiguous 12-bit tie break. Each
edge cost is at most 255 times
(35+31+34+24+4(22+6+64)), or 125460.
Twice the largest possible improvement
on three edges is 752760. Subtracting
that positive amount from 1048576 gives
a priority that fits in 20 bits.
The all-ones sentinel cannot represent
an improving cycle.

A 16-lane XOR reduction with distances
8, 4, 2 and 1 chooses each destination's
best offer. Every thread participates.
After the block barrier every member
of an accepted cycle must have picked
its exact key. Overlapping cycles cannot
both pass. All other destinations keep
their own source. I use the orientation
from the chosen table cell in either case.

## Independence

I checked all 8192 group positions
over eight sweeps and both colors.
Each sweep is a permutation of all
1024 slots. I verified the opposite
color and the return edge for all 7936
directed links across the forward and
reversed panel layouts, including 1792
longer links. Each block reads its own
16 quads and neighbors of the other
color. No block writes another block's
source or a live neighbor in a half pass.

## Host comparison

I generated rows for four deterministic
seeds and transposed the following layers
to compute exact Hamming distances on
4096 bytes per row and per column. I
used the solver's clipped distances to
choose moves. I measured both clipped
and full distances with the same weights,
counting each undirected external link
once. I tested three layer boundaries,
a shuffled input and a row-oriented D4
input per seed. The latter is a greedy
host approximation to the initial order.

The table reports aggregate decreases
relative to mutual pair swaps in the
same 16 half passes. Both methods reduced
both costs in all 24 comparisons.

| Selection | Clipped decrease | Full decrease |
|---|---:|---:|
| Mean gain per moved quad | 0.19816% | 0.00658% |
| Total gain per accepted cycle | 0.22095% | 0.00733% |

I picked total gain. The improvement
in full distance is small. This metric
estimates switching activity and cannot
predict the board power or clock.

## Checks

I extracted the device helpers. I
independently enumerated each pair and
both directions of each triangle, checked
the half-warp winners and verified the
resulting permutations. The 12000 test
tables include uniform costs, extrema,
ties, and prescribed swaps and triangles.
Including the replayed distance tables
I checked 27360 assignments and 7004160
lane proposals. Reversing the block
order gave the same results for all six
cases on the first seed. At every half
pass the global change equaled the sum
of local changes and never increased
the clipped cost. The checks caught
nine injected faults. Optimized and
bounds-checked runs agreed.

I sent the new orders through the host
repack and paired reduction for each
selection rule and matched 512 digests
against independent references. I also
matched eight standard digests, six
activation prefixes and three additional
Rust digests for each rule. I regenerated
twelve host test sources and matched them
to PR 1145 after path normalization.

## Build

Only parc4_perm.cuh changed. In both
CUDA 12.8.93 and 13.4.92, 63 of 64
kernels matched PR 1145 byte for byte.
The joint exchange grew from 904 to
928 instruction slots and from 56 to
58 registers. The alternative mean
rule needed 936 slots. In both cases
the exchange kept three block barriers,
3072 bytes of shared memory and zero
stack. I saw the four butterfly shuffles
at offsets 8, 4, 2 and 1 in both builds.
The count of static shared loads fell
from 57 to 25. This count excludes loop
multiplicity. The three existing frames
in the CUDA 12 build stayed unchanged
and CUDA 13 had no stack use.

## Official result

[Run 51059152737](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059152737)
for submission e28f2b1f-4dc4-4beb-8cf9-d12984f2ef18 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17547996598 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/jointcycles.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/jointcycles.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e28f2b1f-4dc4-4beb-8cf9-d12984f2ef18 --timeout 180m --json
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
| f52533e0 | 1295.746 | 77.5664 | 0.3166 | 1416.49 | 368.68 | 66 | 1.99193 |
| d650a379 | 1300.967 | 77.8789 | 0.1491 | 1408.58 | 367.72 | 66 | 1.97056 |
| fff0fc6f | 1300.704 | 77.8632 | 0.2167 | 1407.57 | 368.37 | 66 | 1.98472 |
| 38fa579a | 1304.051 | 78.0635 | 0.2658 | 1411.22 | 367.67 | 66 | 1.98425 |
| 8e6fd6d6 | 1303.894 | 78.0541 | 0.4518 | 1407.16 | 368.07 | 66 | 1.98536 |
| cbce0019 | 1302.549 | 77.9736 | 0.4888 | 1406.96 | 368.04 | 65 | 1.99155 |
| e2fa1894 | 1303.157 | 78.0100 | 0.3598 | 1411.62 | 367.38 | 66 | 1.98441 |
| 37379f4e | 1303.225 | 78.0141 | 0.2648 | 1409.19 | 367.41 | 66 | 1.98390 |
| 2c480e99 | 1303.901 | 78.0545 | 0.1360 | 1406.15 | 367.72 | 66 | 1.96189 |
| 0c875331 | 1304.162 | 78.0702 | 0.2002 | 1410.81 | 367.48 | 66 | 1.99224 |
| e28f2b1f | 1303.640 | 78.0389 | 0.2841 | 1408.99 | 367.48 | 66 | 1.98438 |

The warm-ups took 6.906922125 and 6.925925289 seconds.
The five measured calls of 4,194,304 units took
6.964011105, 6.946894103, 6.944242261, 6.949755338, 6.953766709 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1300.971, 1304.176,
1304.675, 1303.640 and 1302.888 TOPS.
The median missed promotion by 11.966 ms.
It trailed PR 1145 by 2.192 ms.
The change improved both distance
estimates in all 24 host cases, but
the official median did not improve.
The clock was lower by 2.23 MHz. I
kept the simpler pair search for the
next test. I did not submit the mean
rule.

I also checked three more results against
the archived sources and trial times.
[PR 1149](https://github.com/Layr-Labs/tpow.fast/pull/1149)
reached 1303.225 TOPS with a mapped
partial buffer, while
[PR 1151](https://github.com/Layr-Labs/tpow.fast/pull/1151)
combined that mapping, polling from
my PR 1148 and a higher CPU target for
1304.162 TOPS. The extra changes prevent
attributing their difference to polling
alone. [PR 1150](https://github.com/Layr-Labs/tpow.fast/pull/1150)
used a different parent and moved two
opening notifications. It measured
1303.901 TOPS. I kept its input return
separate from my opening multicast test.
