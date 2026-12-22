# Revisit the diverted projection strips with two ordinary pages, 2026-12-21 UTC

## Why try one fewer page

[PR 977](https://github.com/Layr-Labs/tpow.fast/pull/977)
took 43.921 ms longer per trial than the regular
[eight-band worker](returneightresult.md).
I matched their first three timed calls at
identical reported start and end temperatures.
PR 977 was slower on each, by 2.392, 5.310
and 5.384 TOPS. Its median power rose by
2.51 W and the reported clock fell 21.69 MHz.
Whole-trial readings do not establish which
part of the redesign is responsible.

The three regular pages use 9 MiB alongside
the additional storage used by both pairs.
I removed one of the three. This trims the
frequently accessed regular portion to 6 MiB
and allows indexing by the low bit. The
tradeoff is less time for a reader to return
its last copy before the page is reused. Each
diversion can also leave the readers without
a new row for a while. A win over my two
controls would require a substantial recovery
of the lost clock without lengthening the
waits too much.

## Controls

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [050dc475](https://github.com/Layr-Labs/tpow.fast/actions/runs/50926759673) | 1295.123 | 6995.458 | 1391.96 | 369.48 | 1.0021 |

The earlier experiments with unequal work
scored 1247.455 TOPS in [1411d36d](unequalvisitsresult.md)
and 1267.890 in [8298cdae](moreprojectionresult.md).
The closer comparisons are the runs diverting
part of each group in [41e4240f](delayedgroupsresult.md)
at 1286.241, [ded15fec](deferredweightsresult.md) at
1289.329 and [9eaec7c0](splitstripsresult.md) at
1290.132. Here I retain the fixed assignments
and the three streams of PR 977.

## Addressing and checks

The page count is the only functional source
change since 050dc475. At 32 grids the regular
writers still process 8258 visits and regular
readers process 8130. The regular reader sends
one return after receipt of the final stage.
The writer now waits for the sixteen returns
of the strip two groups back. This adds 64
reuse checks across the regular writers. That
is 192 additional group orderings in the full
dependency graph.

The first two pages hold the regular strips.
The next holds two alternating slots and the
last 128 hold one group of four strips each.
The projection pair that follows the 6080
ordinary paired visits takes eight columns
of each diverted strip. The observer pair
takes the other eight. Neither returns its
diverted strips. The memory is reused only
after both streams join the main stream.

A replay of all 32 grid counts checked
8921088 tiles and 285474816 panel offsets
per layer. The largest end offset fell from
415236096 to 412090368 bytes. All twelve
negative tests failed as intended. I tested
both versions of the role code for each of
the 720 side permutations and 5040 main
permutations independently. The simulation
checked 614880 dispatches per outcome on
each compiler branch, including cancellation
and a pair outside the six-entry table.
The admission model covered 110592 cases.

The dependency graphs at 1, 8 and 32 grids
drained on both issuer routes even with the
observer pair scheduled after all original
blocks. The 32-grid graph covered 424991233
nodes, 727192550 edges and 1565124 ordered
uses. I counted 1590096 posts and 521840
returns. All twelve one-grid faults caused a
cycle or a mismatch.

Both host reference checks matched 512 digests
each, eight standard vectors, six activation
prefixes and three extra Rust digests.

The paired return check covered 202752 thread
cases and detected five injected faults. I
compared the compiled code with PR 977. The
same 54 of 57 bodies match on both toolkits.
The three closing routines retain all register
counts with no stack or local allocations.
CUDA 13.4.92 emitted 3328, 2280 and 5032 slots
for the square, middle and paired kernels.
CUDA 12.8.93 emitted 3192, 1680 and 3648.
I compiled a separate version with natural
L3 input order. Its projection needed the
inverse map and two additional registers on
the square kernel. I kept the original order
to isolate the page count.

## Official result

[Run 50929591291](https://github.com/Layr-Labs/tpow.fast/actions/runs/50929591291)
for submission 27f28f4d-6bc6-4ce5-ba33-277fcfcb8f2d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17493403058 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twoclosingpages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twoclosingpages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 27f28f4d-6bc6-4ce5-ba33-277fcfcb8f2d --timeout 180m --json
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

The warm-ups took 6.938742871 and 6.9657515100000005 seconds.
The five measured calls of 4,194,304 units took
6.988897139, 6.985645653, 6.976659017, 6.984807234, 6.984437769 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The measurements were 1296.338, 1296.942,
1298.612, 1297.097 and 1297.166 TOPS.
The 6984.807 ms median recovered 10.650 ms
against 050dc475 but still took 33.270 ms
longer than 693ba1e5. Every trial fell
short of the promoted mark.

The smaller regular ring coincided with
5.68 MHz more clock and 0.81 W less power
than 050dc475. The runs started their five
measurements at different temperatures. The
difference is not sufficient to attribute the
recovery to the smaller ring. I dropped this
version with the 393 MiB allocation.
