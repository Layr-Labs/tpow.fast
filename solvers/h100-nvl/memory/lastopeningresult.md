# Finish the preceding output during the last full opening while keeping the CPU join event, 2026-12-23 UTC

## What changed after PR 1381

The peak CPU usage on my 66-grid run was back at 1.98310.
The median was still 1302.548 TOPS. Revisiting the trace
of the scheduling loop exposed a separate cost. A
16,384-unit guard causes two consecutive full batches to
launch their own final output kernels when a positive
remainder fits into a single grid. With my previous
change, the host waits on the closing event of the last
full batch. It can also use the opening of that batch
to finish the output of the one before it.

PR 1381 is the direct comparison. The first two 66-grid
runs here are earlier entries from 0xChqrles. I included
their nearby controls at 65 grids. The two versions have
different closing and side code, so these rows establish
the size of the observed variation and the CPU question.
They do not separate the timing effect of one extra
output kernel.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [e8b691a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51234423007) | 1304.829 | 1406.96 | 367.60 | 0.2318 |
| [8f330f6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51235099117) | 1306.528 | 1408.58 | 366.87 | 0.3442 |
| [754faccf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236219872) | 1303.401 | 1408.58 | 367.48 | 0.3756 |
| [f04a260a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236888789) | 1304.391 | 1405.34 | 367.32 | 0.5044 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [5a93eb03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243675999) | 1302.548 | 1405.14 | 367.53 | 0.5260 |
| [2888ee04](https://github.com/Layr-Labs/tpow.fast/actions/runs/51244166073) | 1305.452 | 1405.95 | 367.32 | 0.4479 |

## How the host decides

The normal condition for handing output to the following
full opening still applies when more than two full
batches and the host capacity remain. I added a narrower
case. It requires a running CPU producer, the split
graphs, and between one and 12,672 units left after
two full batches. The remainder must exceed the completed
CPU count plus 4096. That reserve is the one the original
scheduler used to decide which complete grids were safe
to issue.

This commits the next full opening to finish the output
of its predecessor. I keep it full even if the CPU
finishes more work while the two batches run. The same
condition held on the old long path because the remainder
exceeded the whole CPU capacity. With the new condition,
a late advance may instead require clipping the CPU
suffix. Only the very last completed units are used, so
the first CPU unit still follows the last GPU unit.
The CPU producer's admission, limits and result storage
are unchanged.

For example, with 4,194,304 total units the split is
five times 836,352 plus 12,544 before CPU coverage.
At 4300 completed units the remaining capacity of the
last grid above those completions is 8244. In that case
there is room for the reserve. At 8448 completed units
we are exactly on the boundary and keep the original
decision. The choice is made from the live stream
length and progress.

## Output order and graph selection

An opening with a previous output uses the capture
that receives the preceding input descriptor and
result slot. The opening's four embedding blocks
read the previous projection. This is the same
consumer used by the earlier full batches. The
existing capture also copies the admission word
to the preceding status block. The host records
the preceding done event after that opening.

For the last full batch, the closing capture
leaves its own output to the caller. The stream
records the event used to join the CPU producer,
then runs this full digest. The previous output
can be delivered as soon as the opening finishes.
The current slot gets its own normal completion
event after the digest. The first event and the
last refer to different buffers. The host still
checks all three admission words before delivery.
The final partial GPU batch never needs to finish
any preceding output.

I used the existing graph function with its
consume_prev argument. The partial prefinal
branch and the direct fallback retain their
original paths. No extra partial buffer, shortened
digest, special input case or skipped work is
involved. The logic that computes the number of
packed units and maps the remaining partials
stays inside the original kernels.

## Testing the overlap

I extracted the scheduling decisions, graph dispatch,
events and CPU join into a C++ host test. It checks
the flags independently against the two reserve
conditions, queues each output once and verifies
a contiguous GPU prefix followed by a clipped CPU
suffix. I exercised both parities, the boundaries
on each side of the progress test, every residue
modulo a batch, delayed completions and random
stream lengths. I also ran configurations with CPU
or graphs turned off.

| Grids | Schedules | Added overlaps | CPU progress reached or crossed the remainder |
|---|---:|---:|---:|
| 66 | 3317380 | 53934 | 71 |
| 65 | 3279364 | 53919 | 81 |
| 55 | 2899204 | 53993 | 88 |
| 67 | 3355396 | 53900 | 64 |

For each size 24 injected faults were detected,
including missing the previous event, the wrong
completion slot, losing a deferred result,
shrinking an opening already promised to a previous
output, and admitting the exact reserve boundary.

I separately extracted the pending-output drain
and modeled the two slots and graph status around
it. Of 44,928 schedules, 39,904 exercised admission
failures. The replay path recomputed 78,272 batches
in total. I checked the order, widths, completion
events and exact count at delivery. This test
rejected 14 faults in admission checks, replay,
clearing or output order. Both tests used address
and undefined behavior sanitizers. They model
stream ordering and cannot test device timing.

## Device comparison

All 64 CUDA 13.4.92 kernel bodies match PR 1381
byte for byte. All 63 CUDA 12.8.93 bodies also
match their counterparts. The full opening has
17,424 visits with the same early acquisition,
and the closing has 16,901 regular visits and
523 supplemental packets. There are no changes
to tensor maps, numerical operations, launch
dimensions or the device code for the two ways
of finishing an output. A shorter schedule only
helps if this extra work fits on the opening's
embedding blocks without slowing the other
consumers.

## Official result

[Run 51246922192](https://github.com/Layr-Labs/tpow.fast/actions/runs/51246922192)
for submission 74263dfa-bf4a-4e7c-9fec-94796555b8bd completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17626791481 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastopening.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastopening.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 74263dfa-bf4a-4e7c-9fec-94796555b8bd --timeout 180m --json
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
| ca621203 | 1306.658 | 78.2195 | 0.1940 | 1410.20 | 366.74 | 66 | 1.98389 |
| ef3047f0 | 1304.988 | 78.1196 | 0.4870 | 1405.54 | 367.38 | 66 | 1.98454 |
| acf5446e | 1306.177 | 78.1908 | 0.1797 | 1409.80 | 366.99 | 66 | 1.98320 |
| 7055ff16 | 1307.361 | 78.2617 | 0.4958 | 1414.66 | 366.31 | 65 | 1.98439 |
| 5a93eb03 | 1302.548 | 77.9735 | 0.5260 | 1405.14 | 367.53 | 66 | 1.98310 |
| 2888ee04 | 1305.452 | 78.1474 | 0.4479 | 1405.95 | 367.32 | 66 | 1.98437 |
| 4bcca277 | 1301.536 | 77.9130 | 0.2207 | 1411.22 | 367.76 | 66 | 1.98322 |
| f2ba9ffa | 1306.720 | 78.2233 | 0.2311 | 1412.84 | 366.84 | 66 | 1.98466 |
| 4bea144c | 1304.505 | 78.0907 | 0.2463 | 1412.84 | 367.40 | 66 | 1.98322 |
| 563668c5 | 1306.970 | 78.2382 | 0.2791 | 1410.81 | 366.70 | 66 | 1.98318 |
| 74263dfa | 1305.448 | 78.1472 | 0.3068 | 1411.01 | 367.15 | 66 | 1.98340 |

The warm-ups took 6.90682577 and 6.917452631 seconds.
The five measured calls of 4,194,304 units took
6.936431991, 6.957765474, 6.938403219, 6.940125883, 6.941607836 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1306.144, 1302.139,
1305.772, 1305.448 and 1305.170 TOPS.
Yukon reported zero failures in 7182 audits.
The median was 2.900 above PR 1381 at a
5.87 MHz higher sampled clock and 1.052
below PR 1376. It was 7.452 below promotion.

The last three rates averaged 1305.463
against 1301.362 for PR 1381 and 1307.124
for PR 1376. With this amount of between-run
variation the isolated contribution of the
extra opening is uncertain. I restored the
65-grid schedule for the next projection test.
