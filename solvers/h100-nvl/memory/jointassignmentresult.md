# Solve each joint sixteen-quad assignment on half a warp, 2026-12-22 UTC

## Hypothesis

Each hidden channel can move as long
as the same permutation is used on the
two layers that share it. The joint
search in dadon's PR 1134 has a cost
for every placement of a quad. Its
last step accepts only mutual pairs.
I tested whether solving each complete
16 by 16 table can reduce switching
enough to pay for the extra work.

## Ranked evidence

I checked the top-level source hashes
and recalculated the five rates for
each run from its public archive.
These are H100 NVL runs with the
400 W setting, CUDA 13.4 and driver
595.112.07. Each used its own seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e28f2b1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059152737) | 1303.640 | 1408.99 | 367.48 | 0.2841 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |

My PR 1152 tested directed triangles.
It gained on the host distance metrics
and finished 2.192 ms behind PR 1145.
That result left two possibilities.
The distance savings may be too small
or the model may fail to predict the
hardware effect. This test allows
any combination of disjoint cycles up
to length sixteen.

I used my PR 1181 unchanged except
for the choice of placements. My
PR 1183 took 12.448 ms longer at
the same median clock. My PR 1184
took 5.516 ms longer despite a higher
median clock. I retained
the single issuer, 516 packets,
mapped weights, 512 ns producer
retry and eight retained L3 pairs
of PR 1181.

## Selection

One block holds sixteen targets and
sixteen candidate quads. As before,
256 threads score all choices using
the best of eight orientations for each
cell. I left the orientation in the
low three bits and used only the cost
above them for the assignment.

I used a shortest augmenting path
algorithm. Lanes 0 to 15 of warp zero
each own one column. They keep its
current owner and price, the minimum
tentative distance and the incoming
edge. A masked minimum chooses the
nearest unsettled column. I prefer a
free column on ties and then the lower
index. All sixteen lanes take the
same branches around the collectives
and use the same shuffle sources.

For a matched row the current edge
minimizes cost plus price. Stepping
through a busy column subtracts that
minimum. All outgoing increments are
nonnegative. On reaching a free column
I raise each settled price by the final
distance less its own distance. This
keeps the previous matched edge tight
on every affected row and makes the
augmenting edges tight. Free columns
stay at zero. Tracing predecessors to
the new row adds exactly one match.
After sixteen roots each lane has a
distinct owner. Each owner has one
writer and the block waits before
reading the result.

The largest edge costs 125460. At
each extension an unused column at
price zero offers a direct path at
most that large. After the update
each matched row has a tight edge.
Its adjusted cost is bounded by the
cost of a previously free terminal
column whose price stays zero. Thus
prices stay between zero and 125460.
Tentative minima are bounded by twice
that limit from the first relaxation.
Shifting left five bits for tie breaks
fits comfortably below the sentinel.

As in PR 1134 the two colors alternate.
All external links from a moving quad
go to the frozen color. Blocks have
disjoint mutable quads, so they cannot
overwrite another block's inputs.
The optimum is local to the table.
I kept the same eight passes at each
of the three boundaries and the same
repacking of weights and biases.

## Tests

I ran the extracted device routine as
sixteen C++ coroutines, synchronizing
every reduction and shuffle. I checked
the mask, lane agreement, array bounds,
price limits, permutation and objective.
An independent residual graph solver
using repeated edge relaxation matched
all 27360 objectives. A third solver
using subset dynamic programming
matched 62 of those cases selected
for an additional check. The largest
number of collectives was 347.

The cases include 12000 synthetic
tables with ties, extremes and planted
moves. The remaining 15360 come from
the same four seeds and three hidden
boundaries as PR 1152. I checked 8192
slot visits and 7936 directed links
across both panel layouts. Reversing
block order for the first seed left
all six outputs unchanged. Each half
pass preserved the permutation and
reduced or maintained the total clipped
cost by exactly the predicted amount.
All nine injected errors were caught.
The optimized run reproduced the
checked run and all twelve saved
permutations byte for byte.

## Distance comparison

I compared against the same eight
passes of pair swaps, using shuffled
starts and a greedy host approximation
to the row-oriented D4 start. Full
distances count the differing bits
of two 4096-byte rows or columns.
I counted each external link once.
Both metrics improved in all 24 cases.

| Selection | Clipped decrease | Full decrease |
|---|---:|---:|
| Directed triangles in PR 1152 | 0.22095% | 0.00733% |
| Full assignment | 0.40952% | 0.01358% |

The full decrease was 0.01691% with
shuffled starts and 0.01022% with
greedy starts. Even the larger gain
is small. This proxy measures neither
board power nor throughput.

I ran the new orders through the host
repack and paired reduction and matched
512 previously verified digests. The
small test also matched six activation
prefixes per seed, eight known answers
and three additional digests. Eleven
regenerated test sources matched PR
1145 after path normalization. The
credit and opening graph checks matched
PR 1181.

## Native comparison

Only parc4_perm.cuh changed. In both
CUDA 13.4.92 and 12.8.93, 63 of 64
bodies matched PR 1181. On CUDA 13
the joint kernel fell from 904 to 872
instruction slots and rose from 56 to
58 registers. Its shared allocation
remained 3072 bytes. The entire CUDA
13 build has zero frames and spills.
All 1190 saturating matrix sites and
1936 mixes with opposite register
parity remain. Instruction counts
alone cannot measure the time spent
in the new loops.

## Official result

[Run 51085073359](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359)
for submission 49a5e251-0477-4d3b-a220-d9b996449e6b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17558154069 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/jointassignment.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/jointassignment.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 49a5e251-0477-4d3b-a220-d9b996449e6b --timeout 180m --json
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
| 72d94ea2 | 1304.071 | 78.0647 | 0.3356 | 1406.15 | 367.25 | 66 | 1.96186 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |
| af33b618 | 1305.989 | 78.1795 | 0.1883 | 1410.61 | 366.91 | 65 | 1.99183 |
| 7dc416f0 | 1303.772 | 78.0468 | 0.3611 | 1408.38 | 367.25 | 66 | 1.98400 |
| e8c81ad9 | 1305.361 | 78.1420 | 0.1453 | 1410.20 | 366.69 | 66 | 1.98423 |
| 66ea2dda | 1307.651 | 78.2790 | 0.5304 | 1412.23 | 367.04 | 65 | 1.98423 |
| 39a656d1 | 1301.122 | 77.8882 | 0.5465 | 1400.68 | 367.86 | 65 | 1.99182 |
| 1a154a00 | 1305.305 | 78.1386 | 0.4995 | 1412.23 | 367.08 | 66 | 1.98407 |
| 446fc10e | 1306.610 | 78.2167 | 0.6207 | 1416.08 | 366.59 | 65 | 1.98487 |
| 49a5e251 | 1307.014 | 78.2409 | 0.4398 | 1415.27 | 365.95 | 65 | 1.98400 |

The warm-ups took 6.870188615 and 6.894184947 seconds.
The five measured calls of 4,194,304 units took
6.911892412, 6.942340265, 6.931814595, 6.928557631, 6.9354811640000005 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1310.781, 1305.032,
1307.014, 1307.628 and 1306.323 TOPS.
The median beat PR 1177 by 0.646 TOPS
and missed promotion by 31.078 ms.
It ran 3.377 ms behind PR 1181 despite
a 3.04 MHz higher median clock and
1.09 W lower median power. The seeds
and frequency histories differ.

Solving the full local assignment
improved the host distance metric
consistently. This run does not
establish an improvement in the
wall time. I kept the original pair
selection for the next closing
register test.
