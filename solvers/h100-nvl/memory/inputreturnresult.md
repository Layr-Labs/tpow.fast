# Return opening inputs after the last copy in each half, 2026-12-22 UTC

## Hypothesis

The elected transfer lane currently waits
for the next copy twice during the opening
and then returns the input to the producer.
I moved those returns to another warp that
already waits for both copies. This should
free the transfer lane to poll for the next
input earlier and reduce duplicate waiting.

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

I checked the ten top-level sources of
[0xChqrles PR 1097](https://github.com/Layr-Labs/tpow.fast/pull/1097)
against its archive and recomputed its
1302.374 TOPS median. The opening kernel
study there reports 14 gains in 15 local
pairs with two changes, moving the input
return and moving the Y1 publication.
PR 1096 already uses warp four for Y1.
I kept that placement.

The [PR 1100](weightspansresult.md) split
and [PR 1102](projectionturnresult.md)
handoff did not beat PR 1096. I restored
its whole weight transfers and closing
schedule for this test.

## Ordering

The producer alternates two channel halves
for a row pair. It waits for 32 reader votes
before filling the same half again. The
readers wait for two writers on each half.

In stages 6 and 14 the elected lane of warp
zero still polls the next half. It keeps
its stage 15 readiness wait in stage 14
because that lane skips it in stage 15.
Warp one takes the ordinary stage waits
in 7 and 15. Its elected lane posts the
current return after the eight matrix
operations have been issued. Those operations
read shared storage. Only the global source
is being returned. Releasing shared storage
still requires the original completion waits.

On the split build I compared returning
from warp one at 6 and 14 with returning
at 7 and 15. The former needed 3912 slots
and 110 phase checks. The latter needed
3848 and 104. I tested warps two and five
in isolated builds. All used 158 registers.

## Checks

I compiled the new branch into a host
test with independent expected positions.
I rotated the elected lane and checked
all lanes at the first and last visit
of five bundle lengths. At full size I
checked 2196480 returns and 2196416 polls.
All 68640 counters had 32 votes. Across
both roles the test ran 437452800 cases
and caught twelve injected errors.

On CUDA 13.4.92, 56 of 57 bodies matched
PR 1096. The two versions each used 3744
slots and 158 registers. There were 104
phase checks instead of 107, with the
same five global reductions. I checked
the elected lane predicate, both ready
waits, address arithmetic and publication
order in the disassembly. The test caught
54 individual instruction omissions.
CUDA 12.8.93 matched all 57 bodies.
Neither build spilled.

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
and caught five errors. The next three schedule
checks are from PR 1096. I regenerated
and matched the three simulator sources. The host simulator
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
30 injected errors at one grid, including
three cycles in the input ring. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1489005648 | 3294336 |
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

[Run 51023652926](https://github.com/Layr-Labs/tpow.fast/actions/runs/51023652926)
for submission 381f097b-0a5f-42fe-8798-c537b8937f72 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17531538587 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputreturn.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputreturn.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 381f097b-0a5f-42fe-8798-c537b8937f72 --timeout 180m --json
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
| 29a71eb5 | 1300.039 | 77.8233 | 0.3074 | 1405.54 | 368.53 | 66 | 1.95462 |
| e5603ba6 | 1300.884 | 77.8739 | 0.4948 | 1408.99 | 367.88 | 65 | 1.96764 |
| ba0bb81c | 1300.804 | 77.8691 | 0.3723 | 1405.34 | 368.29 | 66 | 1.95552 |
| 3a75b212 | 1299.911 | 77.8157 | 0.6135 | 1412.64 | 367.91 | 65 | 1.96894 |
| 35506702 | 1299.747 | 77.8059 | 0.3119 | 1408.58 | 367.97 | 65 | 1.95525 |
| 155ad081 | 1299.480 | 77.7899 | 0.8978 | 1400.68 | 368.46 | 65 | 1.95542 |
| 61cce162 | 1300.904 | 77.8751 | 0.5913 | 1406.55 | 367.92 | 63 | 1.96870 |
| ab4ecba3 | 1296.931 | 77.6373 | 0.4592 | 1408.58 | 368.65 | 66 | 1.96817 |
| 1169ef83 | 1300.468 | 77.8490 | 0.3047 | 1407.77 | 367.98 | 66 | 1.96916 |
| a1151149 | 1300.189 | 77.8324 | 0.5093 | 1406.96 | 367.86 | 66 | 1.95826 |
| 2ba7c3d1 | 1298.963 | 77.7589 | 0.1867 | 1407.36 | 368.72 | 66 | 1.96852 |
| 9353fab9 | 1296.084 | 77.5866 | 0.4271 | 1404.73 | 369.32 | 64 | 1.96845 |
| 6397afb8 | 1300.084 | 77.8260 | 0.0924 | 1407.36 | 368.51 | 66 | 1.95587 |
| cc9717b9 | 1299.464 | 77.7889 | 0.1214 | 1405.14 | 368.45 | 66 | 1.96769 |
| bab784cf | 1299.212 | 77.7739 | 0.1796 | 1404.32 | 368.50 | 66 | 1.95550 |
| 2c369035 | 1296.810 | 77.6300 | 0.3042 | 1402.30 | 369.06 | 66 | 1.96872 |
| bffb6ff0 | 1298.017 | 77.7023 | 0.3812 | 1406.96 | 367.99 | 66 | 1.96852 |
| 9377f0d6 | 1300.875 | 77.8734 | 0.3794 | 1409.59 | 368.08 | 66 | 1.96829 |
| b8fa2f79 | 1299.221 | 77.7744 | 0.3454 | 1405.95 | 368.33 | 66 | 1.96841 |
| af018aa0 | 1298.252 | 77.7164 | 0.9073 | 1400.88 | 368.40 | 65 | 1.96793 |
| 4167aee8 | 1299.807 | 77.8095 | 0.9522 | 1404.32 | 368.17 | 65 | 1.93268 |
| 2787462e | 1299.485 | 77.7902 | 0.3636 | 1408.99 | 368.20 | 66 | 1.96795 |
| a06a97cf | 1300.829 | 77.8706 | 0.1104 | 1410.20 | 367.52 | 66 | 1.96720 |
| 63c65b34 | 1288.937 | 77.1588 | 0.2928 | 1414.46 | 370.59 | 66 | 1.96944 |
| 53fc281f | 1296.959 | 77.6390 | 0.4413 | 1396.22 | 369.28 | 66 | 1.96782 |
| 9b2725f8 | 1299.806 | 77.8094 | 0.3152 | 1409.19 | 368.44 | 66 | 1.96746 |
| 3dc8f0ae | 1300.856 | 77.8723 | 0.6260 | 1411.42 | 367.75 | 66 | 1.96800 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 7de2db58 | 1294.482 | 77.4907 | 0.4034 | 1415.07 | 368.53 | 65 | 1.96826 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 64106eec | 1299.528 | 77.7928 | 0.1909 | 1408.18 | 367.94 | 63 | 1.96794 |
| d53ed64e | 1301.437 | 77.9070 | 0.1022 | 1409.80 | 367.81 | 66 | 1.96818 |
| ba8f69be | 1299.849 | 77.8119 | 0.2299 | 1406.96 | 367.96 | 66 | 1.96850 |
| 3d253b1a | 1298.203 | 77.7134 | 0.3738 | 1401.49 | 367.90 | 64 | 1.97029 |
| 0a14c478 | 1296.071 | 77.5858 | 0.2751 | 1404.93 | 369.37 | 66 | 1.95463 |
| fc442189 | 1300.667 | 77.8610 | 0.2548 | 1400.47 | 368.52 | 66 | 1.96739 |
| db1240c5 | 1300.987 | 77.8801 | 0.1032 | 1407.16 | 367.89 | 66 | 1.97061 |
| 91a103c0 | 1298.503 | 77.7314 | 0.3907 | 1402.70 | 368.92 | 66 | 1.97212 |
| 22617f4d | 1301.603 | 77.9170 | 0.6195 | 1409.59 | 368.12 | 66 | 1.95542 |
| f1d8a83b | 1299.883 | 77.8140 | 0.1581 | 1406.55 | 367.97 | 66 | 1.97135 |
| 4b7d62fb | 1300.288 | 77.8382 | 0.1236 | 1407.36 | 368.49 | 66 | 1.97172 |
| 83232e79 | 1299.503 | 77.7913 | 0.2922 | 1402.50 | 368.62 | 66 | 1.95500 |
| ca320a73 | 1300.282 | 77.8379 | 0.3173 | 1409.19 | 367.61 | 66 | 1.97100 |
| 0b1e1225 | 1298.860 | 77.7528 | 0.2459 | 1408.58 | 367.85 | 66 | 1.97086 |
| 6ed5060e | 1301.669 | 77.9209 | 0.6634 | 1409.80 | 367.99 | 65 | 1.97090 |
| bcfa9d8f | 1298.121 | 77.7085 | 0.5616 | 1404.73 | 368.95 | 66 | 1.97163 |
| 8199c34b | 1298.168 | 77.7114 | 0.5764 | 1407.97 | 368.69 | 66 | 1.97201 |
| c9e68aff | 1299.864 | 77.8129 | 0.1823 | 1401.49 | 368.69 | 66 | 1.97044 |
| 6fddebcb | 1299.512 | 77.7918 | 0.2542 | 1403.31 | 368.63 | 66 | 1.97141 |
| 4b8fa16c | 1299.983 | 77.8200 | 0.4861 | 1410.00 | 368.54 | 65 | 1.97200 |
| b260d55f | 1298.807 | 77.7496 | 0.0932 | 1404.73 | 368.47 | 66 | 1.95703 |
| 493d434d | 1300.358 | 77.8424 | 0.2278 | 1406.15 | 368.67 | 66 | 1.97158 |
| 622f32f1 | 1297.773 | 77.6877 | 0.3744 | 1403.92 | 368.77 | 66 | 1.97102 |
| dfc8b4ba | 1301.980 | 77.9395 | 0.3772 | 1410.81 | 367.82 | 66 | 1.97066 |
| fbeb3256 | 1300.187 | 77.8322 | 0.5919 | 1412.03 | 368.26 | 66 | 1.96783 |
| 651e6708 | 1299.067 | 77.7652 | 0.2898 | 1407.57 | 368.33 | 66 | 1.97090 |
| 7df34edb | 1298.926 | 77.7567 | 0.3648 | 1405.14 | 369.02 | 66 | 1.97165 |
| 66241e80 | 1299.127 | 77.7688 | 0.4129 | 1402.30 | 369.00 | 66 | 1.97103 |
| cc1e6230 | 1300.484 | 77.8500 | 0.2958 | 1404.32 | 368.32 | 66 | 1.97101 |
| 4ef05503 | 1299.831 | 77.8109 | 0.6398 | 1403.72 | 368.38 | 66 | 1.97127 |
| a678ab7b | 1300.191 | 77.8325 | 0.2167 | 1407.36 | 367.72 | 66 | 1.97067 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 465e1b6b | 1299.335 | 77.7812 | 0.1694 | 1407.57 | 368.20 | 66 | 1.98331 |
| 06f57c8c | 1301.225 | 77.8944 | 0.9232 | 1409.19 | 368.01 | 65 | 1.97094 |
| 2bb2ec78 | 1302.385 | 77.9638 | 0.2070 | 1409.19 | 367.90 | 66 | 1.96169 |
| 935a9486 | 1298.985 | 77.7603 | 0.6900 | 1404.12 | 368.56 | 66 | 1.97142 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| eedce737 | 1298.307 | 77.7197 | 0.3926 | 1398.65 | 368.55 | 66 | 1.97053 |
| 22f1a3f6 | 1303.019 | 78.0017 | 0.6862 | 1411.22 | 367.39 | 65 | 1.97136 |
| ab6529ec | 1299.916 | 77.8160 | 0.1651 | 1408.78 | 367.82 | 66 | 1.97680 |
| c526d140 | 1302.919 | 77.9958 | 0.0690 | 1406.15 | 367.78 | 66 | 1.96157 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| 8011f99d | 1302.374 | 77.9631 | 0.2682 | 1406.55 | 367.77 | 66 | 1.96794 |
| 45451eee | 1300.987 | 77.8801 | 0.4295 | 1411.42 | 367.95 | 65 | 1.97159 |
| ae33b01c | 1300.432 | 77.8469 | 0.2912 | 1411.01 | 368.42 | 66 | 1.97552 |
| cf5081b0 | 1302.351 | 77.9617 | 0.8626 | 1411.22 | 367.74 | 65 | 1.97124 |
| 247853bb | 1300.448 | 77.8478 | 0.3283 | 1407.97 | 368.04 | 65 | 1.97586 |
| 62229385 | 1298.809 | 77.7497 | 0.3216 | 1407.57 | 368.26 | 66 | 1.97133 |
| 381f097b | 1301.213 | 77.8937 | 0.8815 | 1412.23 | 367.94 | 65 | 1.97123 |

The warm-ups took 6.88094635 and 6.899030571 seconds.
The five measured calls of 4,194,304 units took
6.926202122, 6.949979167, 6.970025703, 6.987474678, 6.962713132 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1308.073, 1303.598, 1299.848,
1296.602 and 1301.213 TOPS. Only the first
cleared the threshold. The median missed
by 24.924 ms and trailed PR 1096 by
12.459 ms. The spread reached 0.8815%.

Three fewer phase checks did not lead to
a faster measured median. I restored the
opening of PR 1096. I am testing the same
idea separately on the closing path, where
only one return is involved and the
instruction count is lower.
