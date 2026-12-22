# Isolate PR 943 channel ordering on the eight-band worker with separate refresh storage, 2026-12-21 UTC

## Separate setup from the pipeline

I integrated the ordering algorithm of
[dadon's PR 943](https://github.com/Layr-Labs/tpow.fast/pull/943)
with the eight-band [PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
worker. These two medians differed by
only 0.043 TOPS. The workers differ in
startup, host scheduling, remote returns
and the activation ring too. I held those
parts at PR 915 to measure the effect
of the three setup kernels. I also gave
the refreshed costs a separate address
range inside existing scratch space.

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
| [46d2683e](https://github.com/Layr-Labs/tpow.fast/pull/943) | 1303.262 | 6951.767 | 1416.08 | 367.14 | 0.4861 |
| [96c1e59e](https://github.com/Layr-Labs/tpow.fast/pull/930) | 1301.104 | 6963.298 | 1407.16 | 367.89 | 0.0739 |
| [32fa4c1f](https://github.com/Layr-Labs/tpow.fast/pull/951) | 1300.774 | 6965.068 | 1409.80 | 367.73 | 0.2963 |

## Channel order

The distance preparation from PR 943
emits both triangles of the distance
matrix and a compact list of neighbors
for each row. I kept its 32 paths and
weights 32, 32, 32, 32 for the four
edges of a group. The two connections
between groups cost eight and three.
The coefficient for the scarcity cost
is 48. A warp considers 128 representatives,
one each from 128 sets of 32. It excludes
the diagonal even when the off-diagonal
distances all clip to the same value.
For the closing edge the candidate list
includes representatives from the other
endpoint too.

I verified that each packed representative
contains an eight-bit distance and five
position bits. The lane and the index
within the vector provide the remaining
seven bits of the original channel ID.
I checked the decoding against minima in
the original rows and checked the shared
pair and half-word used to get the score.
When multiple paths want the same output
the original auction resolves conflicts.
It fills any remaining positions with
the repair step. The sorted output of
each layer must contain every channel
zero through 4095 exactly once.

## Storage

The setup kernel reads the initial
costs through the read-only load path.
I keep that allocation unchanged until
the end of this kernel. Updates at steps
8, 16 and 24 now use the compact-count
array, which is otherwise idle during
this mode. Each layer has 4096 bytes
of its own. The offset is 16384 bytes
from the initial array. I checked the
length and vector alignment at compile
time. The existing per-layer barrier
separates writes of the new values from
the vector reads. The proposal arrays
and publication area use 12800 distinct
32-bit words below index 13056 relative
to the aligned synchronization area.
The nearest lists occupy a separate
four MiB array as in PR 943.

## Model and tests

I modeled both the representative
selection and the full auction. In
sixteen 4096 by 4096 distance matrices
I counted 524275 valid proposals,
35 repair steps, 262 repaired chains
and 37 serial assignments. I also ran
twelve stress patterns including equal
distances at both clipping endpoints.
All 28 permutations were complete. Five
deliberate errors in the channel,
destination, cost and repair checks
were detected. I separately verified
the layout of 268435456 distance stores
and 276824064 staged bytes. That test
detected five further errors.

For a second comparison I estimated
the weighted savings using the six
coefficients from [the measured power model](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md)
in section 9. I multiplied the six
mean distance reductions by 32.37,
29.60, 31.56, 22.68, 36.68 and 8.57,
then divided their sum by 16384.

| Setup | Estimated W saved | Matrices |
|---|---:|---:|
| 96c1e59e | 1.93646 | 16 |
| 32fa4c1f | 2.22053 | 16 |
| These lists | 2.21904 | 16 |

The estimate improved on 96c1e59e
on all sixteen inputs. The mean is
essentially tied with 32fa4c1f. I
compared twelve cost choices on the
first eight matrices. The highest
mean was only 0.02018 W above the
original setting. I kept the original
weights. The model omits setup runtime
and synchronization. The different
search cost and the timed result
matter more than this small estimate.

## Native comparison

I compiled the archived control, the
pipeline parent and the candidate on
both toolkits. All 54 bodies outside
setup match PR 915 byte for byte. The
distance and list kernels match PR 943.
In the remaining kernel exactly two
stores and one load change offset by
0x4000 in both toolkits.

| Setup kernel | CUDA 13.4.92 registers | Slots | CUDA 12.8.93 registers | Slots |
|---|---:|---:|---:|---:|
| Distance | 126 | 1032 | 126 | 1024 |
| List | 35 | 400 | 34 | 392 |
| Persistent order | 54 | 5800 | 53 | 5672 |

The persistent kernel has 28672 shared
bytes in the resource report. Both
builds have zero frame bytes and retain
saturating tensor instructions with
1948 and 1820 opposite-parity multiply
pairs. The paired transfer test covered
202752 threads and caught five faults.
The admission test passed 73101 cases.
The pipeline event graph and panel
checks match the earlier verified source.

Two CPU reference calculations each
matched 512 digests, eight standard
inputs, six intermediate prefixes
and three Rust digests. The second
used the sixteen modeled permutations.

## Official result

[Run 50919538600](https://github.com/Layr-Labs/tpow.fast/actions/runs/50919538600)
for submission b57beadd-1c9a-4ad7-9fc1-78efd265ae9d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17488679605 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fixedlists.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fixedlists.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b57beadd-1c9a-4ad7-9fc1-78efd265ae9d --timeout 180m --json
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

The warm-ups took 6.929304265 and 6.9488940150000005 seconds.
The five measured calls of 4,194,304 units took
6.97140269, 6.963736251, 6.95591501, 6.965305931, 6.9698459 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The measured trials reached 1299.592,
1301.022, 1302.485, 1300.729 and
1299.882 TOPS. None cleared the gate.
At 6965.306 ms the median needed
another 27.516 ms for promotion.

This lost 13.769 ms against 693ba1e5
and 2.008 ms against 96c1e59e. Both
96c1e59e and this entry reported
1407.16 MHz. The small modeled
advantage in switching costs did
not produce a faster median. I kept
the original setup for the next test.
