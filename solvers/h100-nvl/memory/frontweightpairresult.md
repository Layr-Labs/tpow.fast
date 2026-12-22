# Share mapped weights only between the narrow L2 row pairs, 2026-12-22 UTC

## Hypothesis

A 192 by 128 activation panel costs
24 KiB to read. A 256 by 128 weight
panel costs 32 KiB. When two neighboring
blocks share the weights, the cost of
reading separate activations can be
lower than the cost of reading separate
weights. However, the last two stages
retain weights into the next tile and
the opening and closing have different
activation reuse. I isolated the opening
where that calculation is simpler.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [4c0b78fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51015302138) | 1303.546 | 1413.65 | 366.59 | 0.3760 |
| [634de602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51045659575) | 1303.594 | 1411.22 | 367.62 | 0.1151 |
| [b0147533](https://github.com/Layr-Labs/tpow.fast/actions/runs/51047002475) | 1302.631 | 1406.35 | 367.74 | 0.2315 |
| [ba36dfce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048329767) | 1303.873 | 1409.39 | 367.18 | 0.2446 |
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e2fa1894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51056398064) | 1303.157 | 1411.62 | 367.38 | 0.3598 |
| [8e6fd6d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054860635) | 1303.894 | 1407.16 | 368.07 | 0.4518 |
| [cbce0019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51055705796) | 1302.549 | 1406.96 | 368.04 | 0.4888 |
| [37379f4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51057102854) | 1303.225 | 1409.19 | 367.41 | 0.2648 |
| [0c875331](https://github.com/Layr-Labs/tpow.fast/actions/runs/51058478582) | 1304.162 | 1410.81 | 367.48 | 0.2002 |

My [PR 1145](mixedmappedresult.md) is
the direct control. Dadon's PR 1146
changed the opening and closing pairs
together in PR 1136. Its gain against
that parent was 0.021 TOPS. Dumbjack's
PR 1147 combined both pairs with the
mixed schedule and different CPU work.
PR 1149 remapped partial sums and used a
lower CPU target. PR 1151 used the same
layout with a higher target and the row
polling from my [PR 1148](exitacquireresult.md).
PR 1151 led PR 1145 by 0.111 TOPS across
different seeds. I kept the original waits,
partial sums, launch order and CPU target
to measure the opening change alone.

## Mapping

I compared the L1 and L2 bodies in
PR 1146 and PR 1147 and found them
identical. I used their four L2 pair
roles in the narrow opening kernel.
For role r below four and rank p,
column = 14 + floor(r/2) and
row = 2(r mod 2) + p. The two remaining
roles still run the embedding.
Each pair visits one column on two
adjacent rows. The new route runs with
both toolkits. The transfer helper loads
two panels and needs no repair case
because it only runs in L2.

Each CTA loads its own two activation
panels to disjoint offsets, as well as
one weight panel that goes to both ranks.
Rank zero issues the low panel and rank
one the high panel. The remote consumer
count remains one. Both ranks use the
same bias column and keep the original
two weight slots across a turn. Each
visit covers all eight row and column
combinations and returns two credits
per row in addition to the fourteen
from the larger clusters.

## Request model

I counted payload bytes requested at the
source before cache hits. With a fresh
weight, a pair requests 96 KiB of input
and 64 KiB of weights, down from 48 and
128 KiB respectively. When weights are
retained it costs 48 KiB extra. A repeat
visit with fourteen fresh stages saves
128 KiB per pair. The first visit saves
256 KiB. The unchanged bias cost is
included below.

| Full bundle, four pairs | Bytes |
|---|---:|
| Previous requests | 179936698368 |
| New requests | 170939392000 |
| Decrease | 8997306368 |
| Delivered to both ranks, combined | 233917390848 |

The decrease of 8.38 GiB is a source
count. The extra local activation reads
can also raise contention for one page.
Only measurement can show the net effect.

## Checks

I replayed 17160 visits and all 720
permutations of six roles with five
visits each. The model checked 2657280
stages and 5314560 panel positions.
It checked the retained 641248 weights,
physical offsets, paired coverage,
per-rank byte counts, bias reuse and
credits. It detected twelve mutations.

I remapped the logical readers in the
dependency model and exchanged the
weight and activation edges between
the two ranks. All 30 fault cases at
one grid were detected. Clean checks
covered 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.
The full opening drained 873238080 events
and 1496418656 edges with 3294528
ordered uses. I matched twelve generated
test inputs to PR 1145 after adjusting
the source extractor to the new branch.
The actual lane and page checks above
cover the changed code.

Only tpow_solver.cu changed. All but
one of 64 kernels matched PR 1145 on
both toolkits. The narrow opening kept
162 registers and no stack. CUDA 13.4.92
cut it from 8088 to 8072 slots. The
14 local 5D transfers became seven
multicasts. The seven bulk multicasts
became fourteen local bulk copies.
CUDA 12.8.93 went from 8552 to 8488
slots with six corresponding transfer
sites. Its three existing stack frames
stayed fixed and CUDA 13 had no frames.
The signed and unsigned INT8 matrix
instruction counts were unchanged.

## Official result

[Run 51061172209](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061172209)
for submission b62f0406-6e44-482f-bbcd-3c636a9aff30 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17547972206 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/frontweightpair.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/frontweightpair.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b62f0406-6e44-482f-bbcd-3c636a9aff30 --timeout 180m --json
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
| 38fa579a | 1304.051 | 78.0635 | 0.2658 | 1411.22 | 367.67 | 66 | 1.98425 |
| 8e6fd6d6 | 1303.894 | 78.0541 | 0.4518 | 1407.16 | 368.07 | 66 | 1.98536 |
| cbce0019 | 1302.549 | 77.9736 | 0.4888 | 1406.96 | 368.04 | 65 | 1.99155 |
| e2fa1894 | 1303.157 | 78.0100 | 0.3598 | 1411.62 | 367.38 | 66 | 1.98441 |
| 37379f4e | 1303.225 | 78.0141 | 0.2648 | 1409.19 | 367.41 | 66 | 1.98390 |
| 2c480e99 | 1303.901 | 78.0545 | 0.1360 | 1406.15 | 367.72 | 66 | 1.96189 |
| 0c875331 | 1304.162 | 78.0702 | 0.2002 | 1410.81 | 367.48 | 66 | 1.99224 |
| e28f2b1f | 1303.640 | 78.0389 | 0.2841 | 1408.99 | 367.48 | 66 | 1.98438 |
| a60f15ad | 1304.354 | 78.0816 | 0.3750 | 1410.00 | 367.64 | 66 | 1.98357 |
| a22aa9a5 | 1303.452 | 78.0276 | 0.1983 | 1406.55 | 368.07 | 65 | 1.96149 |
| b62f0406 | 1303.992 | 78.0600 | 0.0596 | 1409.39 | 367.29 | 66 | 1.98380 |

The warm-ups took 6.906659617 and 6.935666491 seconds.
The five measured calls of 4,194,304 units took
6.94715135, 6.951291676, 6.947877238, 6.948794245, 6.947757504 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1304.128, 1303.351,
1303.992, 1303.820 and 1304.014 TOPS.
The median missed promotion by 10.088 ms.
The difference from PR 1145 was just
0.314 ms slower with 1.82 MHz less
clock and 0.38 W less board power.
The small run spread does not measure
the variation across independent jobs.
I kept the PR 1145 mapping for the
next opening synchronization test.

I verified two more archives.
[Dadon’s PR 1153](https://github.com/Layr-Labs/tpow.fast/pull/1153)
combined the new pairs in the opening
and supplemental closing with the mixed
schedule. Its median reached 1304.354
TOPS, 0.362 higher than this test.
It has an explicit requirement for a
CUDA 13 compiler in that configuration.
[PR 1154](https://github.com/Layr-Labs/tpow.fast/pull/1154)
used the same ten sources as PR 1150
and measured 1303.452 TOPS, a difference
of 0.449 from that earlier run. These
differences are small enough to warrant
caution when comparing the pair layouts.
