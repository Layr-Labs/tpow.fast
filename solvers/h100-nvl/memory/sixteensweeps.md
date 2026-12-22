# Double the number of joint assignment passes before weight repacking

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
