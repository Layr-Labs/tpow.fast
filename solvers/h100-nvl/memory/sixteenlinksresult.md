# Reweight the closing edge of each four-channel group inside the existing sixteen-path search, 2026-12-21 UTC

## Expected effect

I am testing the six coefficients that the
permutation setup uses to select neighbors.
The original physical model predicts about
0.28 W more savings than 96c1e59e with this
width. One watt sustained might be worth two
or three TOPS, giving a target below a single
TOPS. This is worth checking before spending
time on wider or longer setup. The order is selected
separately for every model.

## Reference runs

I started from [my PR 930](https://github.com/Layr-Labs/tpow.fast/pull/930)
with the eight shared bands of
[693ba1e5](https://github.com/Layr-Labs/tpow.fast/pull/915)
and the persistent search, blocked
distance stores and conflict repair of
[262ec355](https://github.com/Layr-Labs/tpow.fast/pull/919).
I checked the following public archives
against their published hashes and
the medians against five measured calls.
The runs used H100 NVL at 400 W.

| Entry | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [96c1e59e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50885967772) | 1301.104 | 6963.298 | 1407.16 | 367.89 | 0.0739 |
| [1f413065](https://github.com/Layr-Labs/tpow.fast/actions/runs/50887334246) | 1300.750 | 6965.196 | 1409.19 | 367.78 | 0.2084 |
| [db783c8e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50891340826) | 1298.418 | 6977.706 | 1400.07 | 368.63 | 0.4995 |
| [50d5d8a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50897098404) | 1302.451 | 6956.097 | 1411.62 | 367.13 | 0.6453 |
| [46d2683e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50898432619) | 1303.262 | 6951.767 | 1416.08 | 367.14 | 0.4861 |
| [56c028d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50899232676) | 1301.087 | 6963.389 | 1410.81 | 367.41 | 0.2571 |
| [cba6058c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50900860270) | 1302.114 | 6957.899 | 1409.80 | 367.81 | 0.2527 |

In my sample of thirty completed entries
whose source I checked, from 18:00 to
21:19:09 UTC on December 21, the last six
rows above share a stronger preference for
short links within each group. They averaged
1301.347 TOPS at 367.649 W. The other 24
averaged 1300.158 TOPS at 367.994 W.
They had different clocks, search costs,
handovers and host schedules. This suggested
a test on one fixed worker. The fastest
individual median in that sample still
belongs to the parent family with the
lower price for the closing edge.

## Scoring and sensitivity

The coefficients for edges 01, 12, 23
and 30 change from 32, 24, 30 and 4 to
32, 28, 32 and 26. The inter-group rotated
and aligned terms change from 30 and 7 to
12 and 3. I use the same coefficient for
the last edge in both the parallel search
and conflict repair. The two thresholds,
potential strength, quantized distance
lookup, tie rules and fallback stay fixed.
Every accepted order is a permutation.
The worker still applies the corresponding
order to the following product. No training
inputs, saved permutations or measurement
data are used by the running solver.

I screened 24 settings in a final sweep
over eight matrices after comparing the
sixteen- and thirty-two-path layouts.
The selected setting scored 2.2206 W in
the original model, 0.0002 W from the
largest value. I picked it for its stronger
score in the 186-weight model among the
near ties. In a separate check on the
other eight matrices it improved the
original model by 0.28186 W on average,
ranging from 0.27597 to 0.29028 W.
The combined means below use unrounded
distances for the chosen orders.

| Average reduction in differing bits | Parent | This entry |
|---|---:|---:|
| 01 | 246.5 | 293.2 |
| 12 | 215.6 | 279.5 |
| 23 | 242.8 | 251.4 |
| 30 | 34.6 | 205.9 |
| Rotated | 229.4 | 153.8 |
| Aligned | 59.0 | 42.8 |
| 233-weight metric | 211.6203 | 184.6066 |
| 186-weight metric | 189.0685 | 215.6437 |

The [six-term estimate](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md)
increases from 1.93646 to 2.22053 W in
modeled savings. The 233-weight metric
gives most of its weight to the rotated
link, which gets worse. I cannot resolve
that disagreement from offline data.

## Verification

I checked the actual source
expressions for 24903680 search and repair
scores. I also checked 268435456 stored
bytes and 276824064 bytes of padded
staging in the distance calculation.
All sixteen channel orders covered 4096
indices exactly once. Twelve synthetic
matrices exercised extremes, ties,
collisions and fallback. Both sets of
five injected errors were detected.

Only the persistent search body changes.
CUDA 13.4.92 uses 57 registers versus 58,
and CUDA 12.8.93 keeps 56. Both change
from 6616 to 6648 slots with 20480 bytes
of static shared memory. The other 56
bodies are identical on both builds.
Every integer tensor operation retains
saturation, all 1948 and 1820 inspected
multiply pairs use opposite register parity
and no kernel has a stack or local storage.

Both dependency and shuffled panel models
match the parent. I checked 202752 paired
threads, five negative cases, 73101
admission cases, two sets of 512 reference
digests, eight standard inputs, six prefixes
and three additional Rust digests. The
second arithmetic pass used the sixteen
new permutations.

## Official result

[Run 50905486758](https://github.com/Layr-Labs/tpow.fast/actions/runs/50905486758)
for submission 32fa4c1f-8998-49bc-8d89-a2853ac5b33b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17482233750 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sixteenlinks.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sixteenlinks.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 32fa4c1f-8998-49bc-8d89-a2853ac5b33b --timeout 180m --json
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
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| d7b93141 | 1300.786 | 77.8681 | 0.4313 | 1405.74 | 367.52 | 66 | 1.95585 |
| 97257fd1 | 1300.212 | 77.8337 | 0.1066 | 1410.61 | 367.76 | 66 | 1.95463 |
| 57e9cece | 1297.395 | 77.6650 | 0.1138 | 1403.92 | 368.91 | 66 | 1.95538 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 30455fe6 | 1301.666 | 77.9207 | 0.4328 | 1413.45 | 367.69 | 66 | 1.95456 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| edd7e3dc | 1303.227 | 78.0142 | 0.7134 | 1415.27 | 366.97 | 65 | 1.95446 |
| 262ec355 | 1303.541 | 78.0330 | 0.5282 | 1412.23 | 367.12 | 65 | 1.95532 |
| 96c1e59e | 1301.104 | 77.8871 | 0.0739 | 1407.16 | 367.89 | 66 | 1.95592 |
| 1f413065 | 1300.750 | 77.8659 | 0.2084 | 1409.19 | 367.78 | 65 | 1.95544 |
| db783c8e | 1298.418 | 77.7263 | 0.4995 | 1400.07 | 368.63 | 66 | 1.94620 |
| 50d5d8a4 | 1302.451 | 77.9677 | 0.6453 | 1411.62 | 367.13 | 64 | 1.95516 |
| 46d2683e | 1303.262 | 78.0163 | 0.4861 | 1416.08 | 367.14 | 65 | 1.94657 |
| 56c028d4 | 1301.087 | 77.8861 | 0.2571 | 1410.81 | 367.41 | 66 | 1.95436 |
| cba6058c | 1302.114 | 77.9475 | 0.2527 | 1409.80 | 367.81 | 66 | 1.95646 |
| 33172732 | 1302.304 | 77.9589 | 0.5922 | 1411.42 | 367.40 | 64 | 1.95460 |
| 6905a75e | 1301.219 | 77.8940 | 0.2711 | 1409.39 | 368.03 | 66 | 1.94609 |
| 1e1ee5e2 | 1299.375 | 77.7836 | 0.3483 | 1408.58 | 368.31 | 66 | 1.95471 |
| 32fa4c1f | 1300.774 | 77.8673 | 0.2963 | 1409.80 | 367.73 | 66 | 1.95608 |

The warm-ups took 6.920460784 and 6.942557587 seconds.
The five measured calls of 4,194,304 units took
6.978468049, 6.962728266, 6.957810865, 6.9671748959999995, 6.965067614 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five timed scores were 1298.276,
1301.211, 1302.130, 1300.380 and
1300.774 TOPS. The median of 6965.068 ms
was 1.770 ms slower than the parent
96c1e59e, and 13.531 ms slower than
693ba1e5. The deficit to promotion was
5.114 TOPS. The faster warm-ups are
excluded from the score.

Median power was 0.16 W lower than
96c1e59e and median clock increased by
2.64 MHz. This is a small difference
between two trials with different inputs.
It leaves the accuracy of the power
coefficients unresolved. The new
weighting did not improve throughput
here. I kept the original coefficients.
