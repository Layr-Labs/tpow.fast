# Share the last 512 L4 strips between two projection pairs, 2026-12-21 UTC

## Hypothesis

Each L4 tile includes projection and reduction work
after the hidden matrix product. If the projection
side usually finishes last, it may help to give the
regular writers more tiles and the regular readers
fewer. Losses are possible if the two costs are
already close, the extra pair starts too late, or
the wider working set costs more than the saved
time. This is a new test of work distribution.

## Comparison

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
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |

I started from 693ba1e5. I also reviewed the earlier
runs [1411d36d](unequalvisitsresult.md) at 1247.455,
[8298cdae](moreprojectionresult.md) at 1267.890,
[41e4240f](delayedgroupsresult.md) at 1286.241,
[ded15fec](deferredweightsresult.md) at 1289.329 and
[9eaec7c0](splitstripsresult.md) at 1290.132 TOPS.
Those results caution against lengthening L3 too
much, moving weight columns on regular workers or
adding another stream. The new design keeps the
column assignments, uses the original three streams
and limits the change to 64 visits either way for
the regular workers at 32 grids.

## Work and lifetime

For g grids the regular readers receive 254g + 2
groups of four strips. The regular writers take an
additional 4g such groups, one every 64 iterations
during the first 256g visits. Each group uses its
own page outside the regular ring. All 64 regular
writers keep their respective weight columns. The
remaining 24g − 8 strips go through two alternating
slots, eight steps per strip, as before.

| Role at 32 grids | Blocks | Visits per block |
|---|---:|---:|
| Regular L3 | 64 | 8258 |
| Paired L3 | 2 | 6080 |
| Regular L4 | 64 | 8130 |
| Paired L4 | 2 | 6080 + 2048 |
| Additional L4 | 2 | 2048 |

Each layer still handles 540672 tiles. The two
projection pairs divide the 512 diverted strips
by column, four visits per pair per strip. The
first takes columns 0 through 7 and the second
takes 8 through 15. Each uses the corresponding
projection weights and writes the original
output rows. No publisher waits for either
pair to return a diverted strip.

Three full pages rotate on the ordinary path.
The last copy receipt at step 14 precedes
each reader's release, and the next writer
waits for all sixteen returns before signalling
its final stage. Per-strip publication counts
are 48, or six for the alternating slots. The
two pairs can consume the diverted strips in
either order. The peak allocation for the
exchange rises from 9 to 396 MiB. Both streams
join the main stream before reuse.

The last two blocks on the side stream observe
the 132 original admissions without adding votes.
If an early launch prevents admission, the
bounded cancellation and existing replay still
apply. The two additional blocks have no entry in
the six-role table. They select their function
before indexing that table.

## Checks

I compiled the role dispatch for both toolkit
branches on the CPU. I checked all 720 side
permutations and all 5040 main permutations
independently, including both success and
cancellation. Each version handled 614880 cases
per outcome. The admission model covered 110592
cases. The paired return check covered 202752
thread cases and detected five injected faults.

With bounds and undefined behavior checks, the
layout replay across all 32 grid counts covered
8921088 tiles per layer and 285474816 panel
positions per layer. It checked the different
reader and writer orders, addresses, retained
panels, both bias banks and projection columns.
It detected twelve injected errors.

The closing dependency model forces the second
projection pair to start after every original
block has finished. The graphs for 1, 8 and 32
grids drained with the expected publication and
return counts on both issuer routes. At 32 grids
the graph has 424991233 nodes and 727192422
edges and checks 1564932 ordered uses. All
twelve one-grid faults caused a count failure
or a cycle. These CPU models cannot establish
actual scheduling or cache costs on H100.

I discarded versions that combined production
and projection inside the same block because
the compiler reserved stack space. The submitted
version keeps the two functions on distinct
blocks. The three changed kernel bodies have no
local or stack bytes on either compiler. The
other 54 match PR 915 byte for byte.

| Compiler | Registers for 4×4, 4×2, 1×2 | Instruction slots in the same order |
|---|---|---|
| CUDA 13.4.92 | 165, 154, 163 | 3328, 2240, 5040 |
| CUDA 12.8.93 | 168, 160, 168 | 3200, 1680, 3648 |

Both CPU reference runs matched 512 digests,
eight standard inputs, six intermediate prefixes
and three additional Rust digests.

## Official result

[Run 50926759673](https://github.com/Layr-Labs/tpow.fast/actions/runs/50926759673)
for submission 050dc475-a57c-4772-99b3-e1d4d19d04ce completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17492935372 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/queuedstrips.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/queuedstrips.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 050dc475-a57c-4772-99b3-e1d4d19d04ce --timeout 180m --json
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

The warm-ups took 6.909806418 and 6.932216467 seconds.
The five measured calls of 4,194,304 units took
6.943882272, 6.979977077, 6.995457639, 7.013644948, 7.01277438 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five trials scored 1304.742, 1297.995,
1295.123, 1291.764 and 1291.925 TOPS.
The 6995.458 ms median took 43.921 ms longer
than 693ba1e5. The fastest trial fell short of
the 1305.887955 TOPS gate by 1.146 TOPS.

I compared the first three trials with PR 915.
Both runs started those trials at 42, 46 and
50 °C and ended them at 55, 59 and 62 °C.
The corresponding deficits were 2.392, 5.310
and 5.384 TOPS. The full median clock fell
21.69 MHz and power rose 2.51 W. Those are
whole-trial samples. They cannot isolate the
cost of the delayed pair, address arithmetic,
three ordinary pages or the 387 MiB of
additional allocation. I returned to the
smaller eight-band implementation.
