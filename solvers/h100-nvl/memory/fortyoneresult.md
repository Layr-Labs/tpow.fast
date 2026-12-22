# Use 41 full grids per online batch and two extra closing visits, 2026-12-22 UTC

## Hypothesis

I tested whether a smaller address range and a
shorter final batch would offset four more
transitions between batches. A gain of 8.615 ms
over PR 982 would suffice for the current gate.
I expected a change on the order of 10 to 20 ms
based on the scale of the earlier window runs.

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [17efbef4](https://github.com/Layr-Labs/tpow.fast/pull/988) | 1300.294 | 6967.634 | 1408.18 | 367.98 | 0.5039 |

The notes for [PR 816](https://github.com/Layr-Labs/tpow.fast/pull/816)
by 0xChqrles list a local improvement of 3.32
TOPS for 41 grids. I checked the actual PR.
The submitted version used 36 grids and scored
1296.337 TOPS. That result cannot establish an
advantage for 41. My [PR 988](longerwindowresult.md)
kept a three-grid start and measured a slower
median than its own 32-grid control in PR 978.

I used [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
for its online startup and spacing of counters.
I retained the mask fallback for CUDA 12 from
[PR 991](onlineeightresult.md). From that
six-band control only TPOW_LAYER_BATCH_K
changes, from 81 to 41.

## Batch geometry

A grid covers 12672 units and occupies
830472192 activation bytes. The ring includes
one additional grid so the new size is
34879832064 bytes. One batch contains
519552 units, with 1064042496 bytes for its
projection sums.

The maximum opening length is 10824 visits
with a stride of 10848 words in the regular
counters. The closing partition rule now
moves two visits to each regular worker.
The full lengths are 10498 for the regular
workers and 10432 for the supplemental pair.
The latter cover 1304 strips. Together they
cover 4 times 10498 plus 1304, or 43296
strips, each with sixteen output tiles.

With online startup and a large enough
unassigned range, eight full batches
cover 4156416 units of a standard trial.
This leaves 37888 units before accounting
for concurrent CPU work. For a CPU count
of 2000, for example, the scheduler can
set aside 6096 units and launch two more
grids. The actual count is checked again
when joining. The reservation, join logic,
fallback startup and digest ordering are
unchanged. All sizes still use the same
scheduling rules.

## Checks

I compared all 57 CUDA 13.4.92 bodies against
PR 982. Nine differ in 31 instructions. All
differences are constants. I derived the new
constants from the counter pitch, length and
number of visits moved. Fifteen instructions
use the new row stride, thirteen use the new
admission word offset, and three use the new
closing adjustment or its complement.
Restoring each change in isolation broke the
expected counts in all 31 cases. Register
counts and instruction counts were stable.
Both the CUDA 13 and 12.8.93 builds had zero
stack and local bytes. On each I checked four
publication sites and caught sixteen altered
sequences.

The physical replay covered 881992 rows,
14117120 publications, 14111872 receipts
and 1354739712 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 41 grids.

| Pair at 41 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 550811648 | 941989136 | 2077824 |
| Closing | 532967616 | 933841050 | 2023236 |

An independent small pair model covered
202752 cases and detected five errors.
I checked 73101 admission cases.

The host simulator covered 1337997 calls,
including 486299 online starts and 465669
replays. I added cases around the seventh,
eighth and ninth batch boundaries. The
address replay first stopped on an old
five-visit expectation. I updated that
expectation and checked all grid counts
from one to 41. It covered 14547456 hidden
tiles, 465518592 panel reads and all 519552
projections and deferred readbacks in a full
batch. The two tests caught four and ten
injected errors.

The arithmetic check interpreted the vector loads
and stores as ordinary copies with the same
addresses and order. The second run exercised
the three output paths of the D4 layout with
shuffled disjoint quads and all eight orientations.
I checked 1048576 channel positions and caught
three corrupted placements. This checks how a
permutation is used. It does not simulate the
GPU auction. I matched 512 digests on both paths,
eight standard cases, six activation prefixes and
three additional Rust digests.

## Official result

[Run 50961263355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50961263355)
for submission 35fd458d-26c5-4ceb-8ee4-27dd6c17f90e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17506836349 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fortyone.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fortyone.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 35fd458d-26c5-4ceb-8ee4-27dd6c17f90e --timeout 180m --json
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
| 090716ae | 1298.450 | 77.7282 | 0.0574 | 1404.12 | 368.59 | 66 | 1.95918 |
| ab1de63c | 1300.154 | 77.8302 | 0.1171 | 1406.55 | 368.33 | 66 | 1.94586 |
| ca3caaee | 1299.732 | 77.8050 | 0.2253 | 1410.81 | 368.42 | 66 | 1.95573 |
| 8dcd70a7 | 1299.006 | 77.7615 | 0.2557 | 1403.92 | 368.81 | 66 | 1.95571 |
| 8438cf78 | 1298.969 | 77.7593 | 0.9876 | 1402.91 | 368.53 | 66 | 1.95563 |
| 07117b28 | 1301.213 | 77.8936 | 0.4064 | 1416.28 | 366.96 | 65 | 1.95542 |
| ebb4c6c6 | 1300.743 | 77.8655 | 0.4680 | 1412.23 | 367.79 | 65 | 1.95522 |
| 80326f5c | 1296.399 | 77.6055 | 0.3533 | 1402.30 | 369.64 | 66 | 1.95631 |
| 0dd4bf43 | 1296.383 | 77.6045 | 0.2755 | 1401.08 | 369.18 | 66 | 1.95536 |
| af01e894 | 1298.796 | 77.7489 | 0.2696 | 1406.96 | 368.30 | 66 | 1.95494 |
| 8afe62a6 | 1302.333 | 77.9607 | 0.5432 | 1412.23 | 367.09 | 65 | 1.95585 |
| 43d71bb1 | 1298.270 | 77.7175 | 0.2000 | 1407.57 | 368.33 | 66 | 1.94598 |
| 32fa4c1f | 1300.774 | 77.8673 | 0.2963 | 1409.80 | 367.73 | 66 | 1.95608 |
| b57beadd | 1300.729 | 77.8647 | 0.2225 | 1407.16 | 368.14 | 66 | 1.95541 |
| 4589ab0d | 1299.320 | 77.7803 | 0.4369 | 1409.80 | 367.80 | 66 | 1.95600 |
| efc9d94c | 1297.716 | 77.6843 | 0.2695 | 1404.12 | 368.63 | 66 | 1.95477 |
| c3f7c383 | 1298.865 | 77.7531 | 0.6871 | 1419.73 | 367.56 | 65 | 1.95457 |
| 2276ee67 | 1298.265 | 77.7172 | 0.5744 | 1403.92 | 368.15 | 66 | 1.95457 |
| 30873732 | 1300.502 | 77.8511 | 0.5730 | 1408.18 | 367.15 | 66 | 1.95569 |
| 2dd31164 | 1298.578 | 77.7359 | 0.2685 | 1410.41 | 368.56 | 66 | 1.95492 |
| c1185ca4 | 1298.738 | 77.7455 | 0.2455 | 1408.18 | 368.59 | 66 | 1.94555 |
| dfa54d84 | 1302.582 | 77.9756 | 0.5239 | 1412.43 | 367.26 | 65 | 1.95641 |
| 02152e48 | 1298.491 | 77.7307 | 0.2831 | 1406.15 | 368.46 | 66 | 1.95491 |
| 050dc475 | 1295.123 | 77.5290 | 1.0021 | 1391.96 | 369.48 | 65 | 1.95500 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 40c29e61 | 1296.994 | 77.6411 | 0.2209 | 1406.55 | 368.79 | 66 | 1.95597 |
| 27f28f4d | 1297.097 | 77.6473 | 0.1753 | 1397.64 | 368.67 | 66 | 1.95453 |
| d8f5b894 | 1302.284 | 77.9577 | 0.9274 | 1412.23 | 367.76 | 65 | 1.95487 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 79598ec8 | 1294.699 | 77.5037 | 0.4099 | 1406.15 | 368.81 | 66 | 1.95491 |
| ffa8b332 | 1299.418 | 77.7862 | 0.5017 | 1404.53 | 367.98 | 64 | 1.95563 |
| 81fa020d | 1301.712 | 77.9235 | 0.4173 | 1410.41 | 367.46 | 65 | 1.95497 |
| 2a7a617b | 1302.517 | 77.9717 | 0.5386 | 1408.58 | 367.67 | 63 | 1.95767 |
| 07542bf2 | 1300.129 | 77.8288 | 0.2094 | 1409.59 | 367.79 | 66 | 1.96742 |
| 17efbef4 | 1300.294 | 77.8386 | 0.5039 | 1408.18 | 367.98 | 66 | 1.96672 |
| 907ef2e9 | 1301.361 | 77.9025 | 0.7100 | 1409.59 | 366.98 | 62 | 1.95789 |
| 70ea44d8 | 1299.112 | 77.7678 | 0.4806 | 1402.91 | 368.59 | 66 | 1.96875 |
| 24756608 | 1296.053 | 77.5848 | 0.2929 | 1399.66 | 369.66 | 66 | 1.96773 |
| bcaad093 | 1301.157 | 77.8903 | 0.1945 | 1408.99 | 367.98 | 63 | 1.95835 |
| e48d78e8 | 1300.322 | 77.8403 | 0.2018 | 1409.39 | 368.21 | 66 | 1.96816 |
| f4e59ca7 | 1297.705 | 77.6836 | 0.2210 | 1405.14 | 368.89 | 66 | 1.96805 |
| c6410dba | 1299.167 | 77.7712 | 0.4502 | 1410.41 | 368.14 | 66 | 1.96790 |
| 115fe2b1 | 1300.219 | 77.8342 | 0.6007 | 1407.57 | 368.34 | 66 | 1.96808 |
| 96760418 | 1296.504 | 77.6118 | 0.1934 | 1405.34 | 369.19 | 66 | 1.96970 |
| 15c4e238 | 1300.493 | 77.8505 | 0.3071 | 1414.66 | 367.93 | 65 | 1.96932 |
| 5499de5a | 1300.095 | 77.8267 | 0.4930 | 1409.19 | 368.15 | 66 | 1.96870 |
| cff88071 | 1301.638 | 77.9190 | 0.6146 | 1410.41 | 367.75 | 65 | 1.96848 |
| 08f82aab | 1300.930 | 77.8767 | 0.2536 | 1409.19 | 368.06 | 66 | 1.96740 |
| 20856cda | 1299.015 | 77.7620 | 0.4112 | 1406.15 | 368.37 | 63 | 1.96850 |
| 870ce40b | 1302.557 | 77.9741 | 0.6586 | 1408.38 | 367.61 | 63 | 1.96822 |
| adac9a99 | 1301.027 | 77.8825 | 0.2084 | 1410.61 | 367.56 | 66 | 1.96841 |
| b7060e67 | 1296.124 | 77.5890 | 0.1471 | 1412.84 | 369.31 | 66 | 1.96915 |
| 96840cd8 | 1301.907 | 77.9352 | 0.4397 | 1419.12 | 367.46 | 65 | 1.96737 |
| 20ae9aa4 | 1300.561 | 77.8546 | 0.3091 | 1410.81 | 368.14 | 64 | 1.96834 |
| c96b9cd9 | 1301.333 | 77.9008 | 0.3518 | 1409.59 | 367.86 | 66 | 1.96794 |
| 1d4e216d | 1300.060 | 77.8246 | 0.0811 | 1406.96 | 368.42 | 66 | 1.96907 |
| 79dbc649 | 1299.059 | 77.7647 | 0.4109 | 1400.27 | 368.90 | 64 | 1.96867 |
| d2a16de4 | 1300.500 | 77.8509 | 0.1712 | 1412.23 | 367.86 | 66 | 1.96798 |
| dcba54b8 | 1301.444 | 77.9075 | 0.5691 | 1418.11 | 367.23 | 65 | 1.96895 |
| 7f792831 | 1300.226 | 77.8346 | 0.2494 | 1407.77 | 367.82 | 66 | 1.96900 |
| 6301711e | 1302.048 | 77.9436 | 0.6973 | 1413.85 | 367.59 | 65 | 1.96852 |
| 0e2ce76c | 1300.814 | 77.8697 | 0.3285 | 1407.57 | 368.25 | 66 | 1.94637 |
| 3fb7cfce | 1300.631 | 77.8588 | 0.5200 | 1409.39 | 367.79 | 65 | 1.96818 |
| faa2f2a4 | 1301.337 | 77.9011 | 0.3005 | 1410.61 | 367.60 | 66 | 1.95579 |
| 35fd458d | 1298.939 | 77.7575 | 0.2542 | 1403.51 | 368.67 | 66 | 1.98012 |

The warm-ups took 6.9294083109999995 and 6.94987978 seconds.
The five measured calls of 4,194,304 units took
6.971985777, 6.989744431, 6.974327795, 6.976679282, 6.974907007 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1299.483, 1296.181, 1299.046,
1298.609 and 1298.939 TOPS. All five missed
the gate. The median was 28.503 ms slower
than PR 982 and 23.370 ms slower than my
PR 915. The clock was 15.61 MHz lower than
PR 982.

I restored 81 grids. This trial gave no
evidence of an advantage for the smaller
window on the online worker. The separate
runs cannot identify a translation penalty
or quantify the cost of the transitions.
