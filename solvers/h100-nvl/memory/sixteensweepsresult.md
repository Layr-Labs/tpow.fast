# Double the number of joint assignment passes before weight repacking, 2026-12-22 UTC

## Hypothesis

Each joint assignment solves a table
of sixteen four-channel groups. The
grouping changes with each pass.
PR 1185 kept the original eight passes
of the pairwise search. I measured
how much the next eight passes can
improve the placement on the same
weights. They add sixteen launches
in weight preparation. The question
is whether they save enough work in
the matrix products through reduced
switching to pay for that setup.

## Ranked evidence

I verified the top-level sources and
recomputed five rates from each public
archive. All jobs ran on an H100 NVL
at the 400 W setting with CUDA 13.4
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e28f2b1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059152737) | 1303.640 | 1408.99 | 367.48 | 0.2841 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [5de0f3a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51086566822) | 1305.550 | 1410.00 | 367.50 | 0.2765 |
| [24584176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51087594741) | 1304.515 | 1407.57 | 366.88 | 0.4452 |
| [cf91972f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51088324735) | 1303.431 | 1402.70 | 367.94 | 0.4315 |

PR 1185 took 3.377 ms longer than
PR 1181. Its median power was lower
by 1.09 W and the median frequency
was higher by 3.04 MHz. These were
different seeds and clock histories.
The lower power gave me a reason to
test a stronger change. I use the
full median time to judge it.

I compared dumbjack's PR 1188 with
my PR 1187. It took 5.507 ms longer.
Its joint placement file matched my
PR 1152 after removing line comments
and blank lines. It also used a
higher host target and an earlier
packed host launch. I kept the
launch and CPU limits of PR 1185.
I dropped the simplified returns in
my PR 1189 after it took 22.428 ms
longer than PR 1181.

## Change

Only the upper bound in the joint
pass loop of tpow_solver.cu changes.
There are still 32 blocks per layer
and three layer boundaries. Each block
computes all 256 entries using the
best of the same eight orientations.
The lower half of warp zero finds a
minimum cost assignment. A barrier
precedes application of the selected
quad and its orientation. The search
and the entire matrix worker are
unchanged.

The extra passes use indices 8 to 15.
For each color I multiply the index
by one plus 54 times the pass. The
multiplier is odd, so it permutes
residues modulo 512. The addition
of 97 times the pass and the rotation
on nine bits preserve that bijection.
Appending the low bit of the result
XOR the color places exactly one quad
in each position of that color. The
two launches per pass cover all 1024
quads once. Every neighboring quad
is frozen during a launch, so each
block can use its own table without
reading concurrent updates.

## Host comparison

I used four deterministic seeds, all
three boundaries and two starting
orders. The first is shuffled. The
second approximates the initial D4
order using a greedy row search. I
used the same two distance measures
as PR 1185. The search uses clipped
distances and I recompute full bit
distances on 4096-byte rows and
columns. The table shows aggregate
decreases for the new orders.

| Control and starts | Clipped | Full |
|---|---:|---:|
| Eight pair passes, both | 0.75396% | 0.02502% |
| Eight assignments, shuffled | 0.32099% | 0.01163% |
| Eight assignments, greedy | 0.37619% | 0.01125% |
| Eight assignments, both | 0.34586% | 0.01144% |

All 24 comparisons reduced both
distances relative to PR 1185. The
full weighted reduction ranged from
458827 to 781930 per case. These
are cost units. They do not predict
watts or TOPS directly.

I also tried replacing the extra
eight whole-quad passes with four
single-channel passes. I colored by
quad and position parity and solved
a separate assignment for each of
four colors. I checked every one of
7864320 candidate deltas against a
direct recomputation of the affected
quad, including reverse traversal
for one seed. This reduced the full
cost by 0.28207% for shuffled starts
but only 0.00009% on the more relevant
greedy starts. Four of the twelve
greedy cases did not change at all.
I dropped the single-channel version.

## Checks

I replayed the extracted assignment
code with a coroutine for each lane.
The independent residual graph solver
agreed on all 42720 tables, including
12000 synthetic cases. Subset dynamic
programming also agreed on a sample
of 77 tables. I checked 16384 slots,
the 7936 directed links in the two
panel layouts and the exact sum of
local changes at every half pass.
I reversed the block order on all
six cases of the first seed. Every
order matched. All nine injected
errors were detected. The optimized
and checked builds produced identical
logs and twelve identical permutations.

I passed the new orders through the
host repack and paired reduction and
matched all 512 reference digests. The
shorter check matched six activation
prefixes for each of two seeds, eight
known answers and three additional
digests. Eleven generated test sources
matched PR 1145 after path normalization.
The opening credits and dependency
graph matched PR 1181.

## Native comparison

All 64 CUDA 13.4.92 device bodies
matched PR 1185 exactly, including the
assignment kernel. There are no frames
or spills. The 1190 matrix sites kept
saturation and the 1936 mixes kept
opposite register parity. All 64 CUDA
12.8.93 bodies matched PR 1185, including
the three existing frames totaling
128 bytes. I checked the host launch
loop separately because the device
instructions do not show pass counts.

## Official result

[Run 51090039048](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090039048)
for submission 606ba8d4-289e-45cd-aee8-7868c729d1d7 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17559223636 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sixteensweeps.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sixteensweeps.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 606ba8d4-289e-45cd-aee8-7868c729d1d7 --timeout 180m --json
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
| e8c81ad9 | 1305.361 | 78.1420 | 0.1453 | 1410.20 | 366.69 | 66 | 1.98423 |
| 66ea2dda | 1307.651 | 78.2790 | 0.5304 | 1412.23 | 367.04 | 65 | 1.98423 |
| 39a656d1 | 1301.122 | 77.8882 | 0.5465 | 1400.68 | 367.86 | 65 | 1.99182 |
| 1a154a00 | 1305.305 | 78.1386 | 0.4995 | 1412.23 | 367.08 | 66 | 1.98407 |
| 446fc10e | 1306.610 | 78.2167 | 0.6207 | 1416.08 | 366.59 | 65 | 1.98487 |
| 49a5e251 | 1307.014 | 78.2409 | 0.4398 | 1415.27 | 365.95 | 65 | 1.98400 |
| 1c3c04f2 | 1304.978 | 78.1190 | 0.2979 | 1409.80 | 367.49 | 66 | 1.99302 |
| 5de0f3a9 | 1305.550 | 78.1532 | 0.2765 | 1410.00 | 367.50 | 65 | 1.98340 |
| 24584176 | 1304.515 | 78.0913 | 0.4452 | 1407.57 | 366.88 | 66 | 1.99250 |
| cf91972f | 1303.431 | 78.0264 | 0.4315 | 1402.70 | 367.94 | 66 | 1.98465 |
| 606ba8d4 | 1306.389 | 78.2035 | 0.6311 | 1413.65 | 366.26 | 65 | 1.98410 |

The warm-ups took 6.866147148 and 6.886487674 seconds.
The five measured calls of 4,194,304 units took
6.911762014, 6.935716157, 6.955509838, 6.931320375, 6.935130419 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1310.806, 1306.278,
1302.561, 1307.107 and 1306.389 TOPS.
The median took 3.316 ms longer than
PR 1185. The median clock fell 1.62 MHz
and power rose by 0.31 W. The five
rates varied more than the difference
between these medians. I found no
evidence that the better placement
cost paid for the extra passes. I
dropped this change.

All 7182 audits passed. The score
exceeded PR 1177 by 0.021 TOPS and
fell 6.511 TOPS short of promotion.
