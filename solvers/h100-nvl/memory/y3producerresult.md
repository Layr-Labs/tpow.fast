# Place regular Y3 near its writers and use one tensor request per quarter, 2026-12-23 UTC

## Question

PR 1162 placed activations near readers.
For the regular Y3 ring I want to test
the opposite choice. On the swapped
closing schedule, group B writes Y3 and
group A consumes it. I put those stores
on B's side of L2 using the existing
16-page latency probe. This is a single
change to the storage path in PR 1198.
I kept its weight paths, early release
before W5, bias retention, opening
layers and supplemental strips.

## Evidence and limits

I recalculated five rated trials per
row on the 400 W H100 NVL with driver
595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [b399f29a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51209379380) | 1292.041 | 1413.24 | 369.50 | 0.6265 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |

The older reader placements of dadon
in PRs 1156 and 1162 also changed other
parts of the pipeline. Their last three
means were 1304.099 and 1304.010. My
input-only PR 1173 averaged 1304.234.
None of those tests isolates stores
in the current L3 schedule.

The [relay store tests in PR 1301](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/swarm_2026-12-22/relay_stores.md)
by 0xChqrles found different power
for near and far stores on SXM at
equal traffic. TMA reads hitting L2
showed little difference on that
test. Those measurements concern
a different board. The NVL tests
there concerned Y2 and the three-way
split for reads was expensive. I
use one request for every 12 KiB
quarter on the regular path. Any
extra latency on reads or overhead
of the addressing could still cost
more than the placement saves.

The direct control is PR 1198. Its
last three trials averaged 1307.442.
PR 1326 mixed a side weight rotation
with a different last upper panel.
I removed both for this test. I
also avoided the change in W
retention measured in PR 1327.
PR 1329 with the exchange averaged
1306.386 on its last three trials.
I kept the original projection.

## Physical layout

I align a 32 MiB view inside a single
allocation. The old 9 MiB remains
available at the start. The regular
Y3 array starts at 12 MiB. I use
twenty 1 MiB slabs. In a visit the
slab is the output column in units
of 256 channels plus four for odd
visits. This leaves twelve slabs
shared by neighboring visits. These
are the first twelve reads in each
visit's existing K order. The read
credits and final publication are
unchanged.

Each slab contains two groups of six
4 KiB planes per row tile. The four
row offsets in 4 KiB units are
0, 3, 9 and 10. A phase bit from
the page probe toggles their low
bit. I add four for the second
128-channel panel. Successive planes
add forty. These steps preserve
parity under the NVL mask 0x0ab000
at all used offsets. I invert the
page choice for group B. An incorrect
placement prediction still gives the
same addresses to both ends of a
transfer.

The producer writes the original
16-byte vectors into those planes.
The coordinates of a read are zero,
32 times the selected offset, either
zero or three for the starting plane,
and the slab number. Each box covers
128 by 32 by 3 bytes. The regular
loads, the step-one lookahead and
both paths through the final split
use the same descriptor. The existing
multicast destinations, completion
barriers and shared byte offsets are
unchanged.

## Checks

I ran the extracted host calculations
with address and undefined behavior
sanitizers for all 1024 combinations
of the ten page bits. I checked 8192
row visits, 1572864 plane locations
and 50331648 tensor lines. Every
location had the requested parity.
All 589824 overlaps fell inside the
twelve-step prefix. The highest
exclusive end was 33390592 bytes of
33554432. The 3072 vectors in one
output tile covered every 16-byte
slot exactly once with the SW64
permutation. The tests caught all
thirteen injected errors.

The schedule, dirty buffer, coverage,
address, bias and credit checks agree
with the parent apart from the two
new address expressions. I checked
the gate on 45 schedules with 51
faults. The separate return test
ordered 45056 events and caught five
faults. I checked the order around
W5 in the generated instructions
and caught six more errors.

## Generated code

CUDA 13.4.92 has 63 bodies and no
spills or frames. Of these, 49 match
PR 1198 byte for byte. Eleven differ
only in 180 relocated references to
constant data. The other three are
the closing kernels. The square,
middle and side retain respectively
3776, 2136 and 4896 instruction
slots and 168, 155 and 160 registers.
I counted 1190 plain matrix
instructions and opposite source
parity for all 1936 mixes. CUDA
12.8.93 matches all 63 bodies of
PR 1198 including its two frames.

## Official result

[Run 51213302326](https://github.com/Layr-Labs/tpow.fast/actions/runs/51213302326)
for submission 46c2e300-1b40-4051-9df7-6bb717626d5a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17611049548 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/y3producer.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/y3producer.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 46c2e300-1b40-4051-9df7-6bb717626d5a --timeout 180m --json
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
| 895c06a6 | 1306.056 | 78.1835 | 0.3379 | 1409.19 | 367.28 | 66 | 1.98471 |
| 5892f6c5 | 1302.822 | 77.9900 | 1.0502 | 1408.18 | 367.63 | 65 | 1.98470 |
| 58b42680 | 1179.996 | 70.6373 | 0.4966 | 1532.35 | 359.93 | 66 | 1.98449 |
| 50287e7d | 1305.551 | 78.1533 | 0.4709 | 1410.00 | 366.70 | 66 | 1.98416 |
| 637486ea | 1306.634 | 78.2182 | 0.3080 | 1410.41 | 366.27 | 66 | 1.98447 |
| b399f29a | 1292.041 | 77.3446 | 0.6265 | 1413.24 | 369.50 | 65 | 1.98386 |
| 30aa5e18 | 1307.035 | 78.2422 | 0.5252 | 1413.65 | 366.04 | 65 | 1.98438 |
| a4c7aa61 | 1306.482 | 78.2091 | 0.3055 | 1410.00 | 367.23 | 65 | 1.98424 |
| 93db592c | 1303.695 | 78.0422 | 0.2725 | 1405.95 | 367.41 | 66 | 1.98432 |
| 99bf584b | 1305.458 | 78.1477 | 0.5267 | 1406.96 | 366.93 | 66 | 1.98449 |
| 46c2e300 | 1304.355 | 78.0817 | 0.8763 | 1408.18 | 366.31 | 65 | 1.98473 |

The warm-ups took 6.874288332 and 6.896120066 seconds.
The five measured calls of 4,194,304 units took
6.9195544909999995, 6.940798833, 6.963159636, 6.980491109, 6.945942556 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1309.329, 1305.322,
1301.130, 1297.899 and 1304.355 TOPS.
All 7182 audits passed. The median
was 2.013 below the promoted entry
and 3.048 below PR 1198. It missed
promotion by 8.545 TOPS.

The final three averaged 1301.128.
The fourth trial had the lowest mean
clock, about 1391 MHz. The fifth
returned to 1410 MHz and remained
below the control. The lower clock
complicates the comparison. I found
no evidence in this run to keep
the new Y3 addresses. I restored
the dense ring in the next test.
