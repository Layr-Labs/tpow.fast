# Carry the CPU suffix join through the last full GPU batch at 66 grids, 2026-12-23 UTC

## Reason for the change

Two 66-grid runs by 0xChqrles recorded 1.59246 and 1.59217
peak CPU cores. Both were low compared to the nearby
65-grid controls at about 1.98. Their note on PR 1366
identified the short remainder case. The host already has
a join event on the partial prefinal batch. I found that
the scheduling loop can go straight from a full batch to
the join without ever visiting the path that sets the event.

I am testing that missing case. The timing question is
whether the savings from one fewer partially populated
batch can survive once the CPU producer has the same
opportunity to finish its work. I kept the ten-pair
exchange kernel of my PR 1376 and the original ten-pair
opening. PR 1379 gave no evidence for raising the opening
count to thirteen.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [e8b691a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51234423007) | 1304.829 | 1406.96 | 367.60 | 0.2318 |
| [8f330f6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51235099117) | 1306.528 | 1408.58 | 366.87 | 0.3442 |
| [754faccf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236219872) | 1303.401 | 1408.58 | 367.48 | 0.3756 |
| [f04a260a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236888789) | 1304.391 | 1405.34 | 367.32 | 0.5044 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [acf5446e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51242162912) | 1306.177 | 1409.80 | 366.99 | 0.1797 |

All values in this table are previous official measurements.
A difference in CPU time alone does not quantify the loss.
At most the change can recover the work the CPU would
produce during that interval and move some work off the
last GPU grid. Differences in clocks and run order can
be larger than this effect.

## Where the last full batch goes

A grid is 12,672 units. A full batch now contains 836,352.
For example, 4,194,304 units leave 12,544 after five such
batches, before allowing for the CPU suffix. With 65 grids,
five batches leave 75,904. In that case the host usually
sends the safe whole grids as a partial batch and records
the existing pre_tail_l4 event. In the 66-grid case the
old loop could ask the CPU producer to stop soon after
enqueuing the last full batch. It only had to finish
draining the previous output first.

I test the remaining count at run time, after the normal
safe grid calculation. The change needs a running CPU
producer, a full current batch, a strictly positive
remainder no larger than one grid, no outstanding deferred
digest and the active split graphs. This is a general test
on the stream length. There is no change to how many units
the CPU can claim or to its budget, hardware selection,
work granularity, result format or allocation.

The full opening graph consumes no previous partial.
I use the closing graph that leaves the digest to its
caller. After that graph has launched, I record the
existing event on the same stream and launch the ordinary
digest immediately. There is no cross-stream dependency
on the CPU's answer for this digest. The buffer index,
clear width and packed prefix are those of this full
batch. The event precedes the digest. The normal
completion event still follows the digest.

The following iteration has at most a grid left. It
observes the recorded event before joining the existing CPU
workers. The completed suffix is clipped to the remaining
range, so the GPU prefix and CPU suffix meet exactly, even
when a short remainder is all covered. The loop drains
the last pending output before emitting that suffix. The
ordinary partial prefinal graph, failed admission replay,
direct launches and deferred consumption keep their
previous roles. The old condition for deferring the next
digest cannot hold here. It would require over two full
batches plus the host capacity left.

## Checks on the end of the stream

I extracted the scheduling loop and dispatch branches into
a C++ test with modeled graphs, events, slots, CPU progress
and completion. I compared the scheduled ranges against
a contiguous prefix and a clipped suffix. The event model
requires a full opening, a closing without the digest,
one record, the digest with the right padded and packed
counts, then exactly one synchronization before the join.
I checked the all-CPU remainder too. The model ran with
address and undefined behavior sanitizers.

| Grids | Cases | Full joins | Total join events |
|---:|---:|---:|---:|
| 66 | 3317374 | 240984 | 2270289 |
| 65 | 3279358 | 240966 | 2244996 |
| 55 | 2899198 | 241102 | 1990966 |
| 67 | 3355390 | 240914 | 2295692 |

All 16 deliberate errors were detected at each size,
including an early or missing record, the wrong graph
choice, wrong slot, a missed synchronization, a shifted
first unit, incorrect packed length and boundary errors
on either side of one grid. This test checks host decisions
and modeled stream order. Actual graph execution still
requires a GPU.

## Checks on the changed dimensions

Each full opening has 17,424 visits. The closing has
16,901 regular visits and 523 supplemental packets. Five
packets move to the regular path as in PR 1376. My host
dependency test covered 891,133,056 nodes in the opening
and 862,364,992 in the closing for this size. Neither graph
had a cycle or token mismatch. I also ran short and partial
lengths, with 28 deliberate scheduling errors at 264
visits. The projection ring index and value model covered
1,802,936 units and detected 22 deliberate errors under
sanitizers. It checked the ordinary and deferred reads,
the final unconverted strips and the supplemental range.

Against PR 1376, CUDA 13.4.92 changes nine of 64 native
bodies because the dimensions enter device addressing.
The active square opening stays at 164 registers and 4664
slots. The square closing stays at 168 and 3792. I found
1190 plain integer matrix instructions, no stack frames
and 1936 of 1940 checked multiply-adds with opposite input
parity. The exchange, closing bias loads, six early L4
pairs and release before the W5 request retain their
ordering. CUDA 12.8.93 retains 80 aggregate frame bytes.
The new code changes neither the operation count per unit
nor the numerical calculation.

## Official result

[Run 51243675999](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243675999)
for submission 5a93eb03-9ec9-4754-a877-e7dcfa6bbec2 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17624039311 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fulljoin.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fulljoin.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 5a93eb03-9ec9-4754-a877-e7dcfa6bbec2 --timeout 180m --json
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
| a3d57cfa | 1304.083 | 78.0654 | 0.5336 | 1404.32 | 367.36 | 65 | 1.98381 |
| 2b34ca7b | 1300.143 | 77.8296 | 0.2758 | 1416.49 | 367.42 | 66 | 1.98355 |
| 25276210 | 1306.170 | 78.1904 | 0.3035 | 1410.20 | 366.60 | 66 | 1.98385 |
| 65c310af | 1306.367 | 78.2021 | 0.4255 | 1406.35 | 366.90 | 65 | 1.98455 |
| 0d6bd38c | 1304.265 | 78.0763 | 0.6145 | 1402.70 | 367.62 | 65 | 1.98375 |
| 68bd6d2a | 1306.500 | 78.2101 | 0.4068 | 1410.00 | 367.05 | 66 | 1.98328 |
| ca621203 | 1306.658 | 78.2195 | 0.1940 | 1410.20 | 366.74 | 66 | 1.98389 |
| ef3047f0 | 1304.988 | 78.1196 | 0.4870 | 1405.54 | 367.38 | 66 | 1.98454 |
| acf5446e | 1306.177 | 78.1908 | 0.1797 | 1409.80 | 366.99 | 66 | 1.98320 |
| 7055ff16 | 1307.361 | 78.2617 | 0.4958 | 1414.66 | 366.31 | 65 | 1.98439 |
| 5a93eb03 | 1302.548 | 77.9735 | 0.5260 | 1405.14 | 367.53 | 66 | 1.98310 |

The warm-ups took 6.877487823 and 6.909850776 seconds.
The five measured calls of 4,194,304 units took
6.9329037, 6.9537675, 6.969440496, 6.95557956, 6.960750974 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.808, 1302.887,
1299.957, 1302.548 and 1301.580 TOPS.
Yukon reported zero failures in 7182
audits. The median was 3.952 below
PR 1376 and 10.352 short of promotion.

The maximum CPU use recovered from
1.59246 and 1.59217 in PRs 1366
and 1369 to 1.98310. That is consistent
with the intended overlap. It did
not make 66 grids competitive here.
The last three trials averaged 1301.362.

There is still a scheduling cost. At
this size the last two full batches
both use standalone digests. The
16,384-unit guard exceeds the 12,544
units remaining after the second
of those batches, so the first cannot
use the usual overlap with the next
opening. Keep 65 for the control.
