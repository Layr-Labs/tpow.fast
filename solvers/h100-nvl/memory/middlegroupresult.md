# Let the middle warpgroup queue four pairs of steps on the regular L3 side workers, 2026-12-22 UTC

## Hypothesis

On the four regular L3 pairs
each of the eight blocks loads
a full activation panel. The
middle warpgroup normally waits
for each step to finish before
issuing the next one. I want
to see whether keeping one
more step in flight on these
blocks reduces the wall time.
There is a competing effect.
This may delay each refill by
making the group that returns
the credit wait longer.

The older profile in e0037b79
reported 85.052 ms for the
side with zero wait, 80.587 for
the square and 81.294 for the
middle route. That was a
different build. The current
critical path may have moved.

I also checked the negative
result in 7d2d230f. That change
let the middle group run ahead
across the hidden path on an
older 1269.331 base. It gave
1241 TOPS. That implementation
used a wait for two groups. Here
I keep one group outstanding
and restrict the change to four
pairs in the body of the side
loop. The first and last four
steps keep their existing waits.

## Measurement controls

I compared the top-level source
and checked the five trial rates
for these H100 NVL runs with
CUDA 13.4, driver 595.112.07
and a 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [2a55b437](https://github.com/Layr-Labs/tpow.fast/actions/runs/51124729641) | 1305.618 | 1408.18 | 367.30 | 0.2875 |

My PR 1220 averaged 1305.959
on the last three trials with
full-height panel copies on
the narrow L3 paths. I reverted
that change and retained the
schedule of PR 1198 which gave
1307.442 on those trials. The
three-source upper weight copy
of PR 1209 gave 1307.292 in
those trials. I kept two sources
for this independent test.

## Wait and release order

The only changed file relative
to PR 1198 is tpow_solver.cu.
On CUDA 13 I use the existing
double-step path of group two
for group one too, only when
Regular equals one and the step
is in the range four to eleven.

At an even step the middle
group commits eight K32 matrix
instructions and keeps the
accumulator live. It takes the
next stage through the original
acquire path. After its next
eight matrix instructions it
commits the odd step. The
[wait for one group](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-multiply-and-accumulate-instruction-wgmma-wait-group)
completes the older step before
its shared storage is released.
The full wait and operand fences
precede the second release.
The same accumulator and matrix
instruction order are used.

Group zero still drains at each
step. The collector at barrier
six or seven requires a warp
from each group, 96 arrivals,
before it can release storage
to the two senders. Neither
the acquisition nor the next
request can skip that check.
The output publication, bias
loads, final projection and the
supplemental blocks are unchanged.

## Independent tests

I extracted the new decision and
wait path into a host trace. This
covered all thread identities in
the first visit for the regular
side on both compilers and the
two unaffected template choices
on CUDA 13. I ran each group
through the remaining 16644
visits. The trace checked 823488
steps, waits and releases, with
411744 even-step checks and
67088 new paired decisions.
All 12 negative cases failed
their assertions as intended.

I extended the event graph to
make the odd commit precede the
even credit for the new cases.
Each case checks both requesters,
both credit orders and completion.
I tested 34, 37, 263, 264, 265,
528, 1056, 2112 and 17160 launch
visits. At full size the closing
graph covered 16645 active L3
visits. Its 845041600 events and
1483168506 dependencies had no
cycle or mismatch. I checked
3207996 reuse relations and ten
new relations for each of 532640
modified pairs. The graph tests
also detected the injected faults.
I compared the coverage, dirty
buffer, walk, bias, addresses,
D4, host and credit tests with
the parent.

## Native inspection

I also built variants with a
longer side loop and more L3
routes. The former kept the
side at 4896 slots. The latter
grew the square body from 3776
to 3784 slots. I chose the
narrow test to isolate the side.

On CUDA 13.4.92, 62 of 63
bodies match PR 1198. The side
worker still has 160 registers
and 4896 slots. I checked the
native branch that skips the
even drain for groups one and
two. After the odd commit I
checked wait one, arrival six,
wait zero and arrival seven.
Counts of barrier, phase check,
matrix and transfer instructions
match the parent. There are
1190 plain matrix sites and
1936 mixes at opposite parity.
There are no frames or spills.

On CUDA 12.8.93, all 63 bodies
match PR 1198 including the
24 byte opening frame and
56 byte closing frame.

## Official result

[Run 51126575775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51126575775)
for submission 99b34878-439b-4c98-bd60-260a6a612e82 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17574264184 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlegroup.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlegroup.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 99b34878-439b-4c98-bd60-260a6a612e82 --timeout 180m --json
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
| 30727c02 | 1305.306 | 78.1386 | 0.5529 | 1414.86 | 366.93 | 65 | 1.98390 |
| b513db2b | 1305.432 | 78.1462 | 0.6379 | 1411.01 | 366.84 | 66 | 1.98441 |
| e188a0f5 | 1294.661 | 77.5014 | 0.4307 | 1421.76 | 369.07 | 66 | 1.98456 |
| c16725d6 | 1306.319 | 78.1993 | 0.3294 | 1410.00 | 367.16 | 66 | 1.98397 |
| cf493ff7 | 1305.977 | 78.1788 | 0.1555 | 1407.77 | 367.26 | 66 | 1.98388 |
| 7c4905c7 | 1305.810 | 78.1688 | 0.9298 | 1410.61 | 366.56 | 65 | 1.98425 |
| a40a5759 | 1306.103 | 78.1864 | 0.8331 | 1409.80 | 366.66 | 66 | 1.98338 |
| 4f5bf23c | 1296.917 | 77.6365 | 0.5813 | 1408.38 | 368.99 | 66 | 1.98386 |
| 2a55b437 | 1305.618 | 78.1573 | 0.2875 | 1408.18 | 367.30 | 66 | 1.98458 |
| c233fbbd | 1298.834 | 77.7512 | 0.5952 | 1406.15 | 368.69 | 66 | 1.98454 |
| 99b34878 | 1305.086 | 78.1255 | 0.5638 | 1407.77 | 367.18 | 66 | 1.98383 |

The warm-ups took 6.885632278 and 6.912168719 seconds.
The five measured calls of 4,194,304 units took
6.942054126, 6.95486789, 6.926008968, 6.935275765, 6.965188555 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.086, 1302.681,
1308.109, 1306.361 and 1300.751 TOPS.
The first warmup took 6.886 seconds.
All 7182 audits passed.

The median was 2.317 below PR 1198
and 1.282 below the promoted worker.
The last three averaged 1305.074.
The official run has no separate
timestamps for the side route.
I restored the original one-step
wait of the middle warpgroup.
