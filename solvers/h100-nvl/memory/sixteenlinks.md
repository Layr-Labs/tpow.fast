# Reweight the closing edge of each four-channel group inside the existing sixteen-path search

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

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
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
