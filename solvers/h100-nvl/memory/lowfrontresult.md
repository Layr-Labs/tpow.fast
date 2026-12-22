# Send the last low W1 panel before the input handoff, 2026-12-22 UTC

## Hypothesis

I am testing the producer side
of the opening pair. For every
logical column, row two sends a
low weight before the rest of the
last odd slot. On L1 this gives
the 32 KiB request more time to
finish before the second warp
returns its input. The first
warp still has to publish the
result of the previous tile,
acquire both input strips and
wait for its downstream credit.

The direct control is PR 1198.
In PR 1231 I tried this separate
weight return on L2. This time
the L2 path is the original one
and the four 16-block L1 clusters
get the split. The early return
is independent of the two L1
input acquisitions and never
accesses the input.

## Timing controls

I compared the sources and
recomputed all five rates from
the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [7c3f4bd5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51131665367) | 1305.830 | 1406.15 | 367.05 | 0.3835 |
| [c945db51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51133800282) | 1303.777 | 1412.84 | 367.27 | 0.6405 |
| [27b2e3a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193) | 1305.614 | 1406.35 | 366.77 | 0.1915 |

PR 1198 has a late mean of
1307.442 against 1305.879 for
PR 1177. The latest closing map
of PR 1230 scored 1303.777 at
1412.84 MHz. I retained PR 1198's
linear closing transfers and its
earlier projection handoff.

PR 1231 scored 1305.614 at
1406.35 MHz. Its last three
trials averaged 1305.909, below
PR 1198. It tested the consumer
of Y1. Here I test whether the
producer benefits from starting
the transfer before the late
arrival and input return.

## Order at the last two requests

Only tpow_solver.cu differs.
The square L1 branch peels
steps 12 and 13 on CUDA 13.
All groups divide step 13 at
the K128 boundary. Group two
can release step 12 once at
most two sets remain. Groups
one and two must still finish
both sets before arriving at
barrier seven.

Group zero waits for the first
set to finish. Its first warp
reserves 32768 bytes on the
odd ready barrier and joins the
other two first warps. Lane five
on even ranks and lane six on
odd ranks return a credit to
row two of their own column.
I use a separate count of four
in the gap before bias storage.
The row two issuer must receive
all four votes before sending
the low weight to that column.
Its target runs from byte 24576
through 57343 in the odd slot.
All remaining matrix reads in
group zero are above this range.

Group zero returns the normal
credits only after its second
set retires. The step 15 issuer
reserves a further 81920 bytes
for the original four activation
slices plus the upper weight.
L1 has a separate arrival after
submitting step 14. The first
warp must still obtain its
previous Y1 credit when the
visit is nonzero before that
arrival can complete the phase.
The second warp still waits for
the entire phase before its
input return. Each block consumes
step 15 before it can return a
low credit on the next visit.

I checked the
[transaction count](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-tracking-async-operations)
and [group wait](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-instructions-wgmma-wait-group)
rules in the PTX ISA reference.

## Verification

I regenerated the final transfers
and the opening dependency graph.
The host test takes the actual
transfer selection, map indices
and return routes. It checks all
destinations in 256 byte segments
against the parent and compares
the source coordinates to an
independent expression. At step 15
the low W panel alternates between
30 and 2. The corresponding low
activation panel alternates between
30 and 18, since the feed swaps
halves on odd visits. All twelve
injected faults were detected.

| Full opening | Count |
|---|---:|
| Early weight requests | 274560 |
| Remaining requests | 1372800 |
| Delivered slices | 6589440 |
| Delivered bytes | 125954949120 |
| Early votes | 1098240 |

I checked the graph with 34,
37, 263, 264, 265, 528, 1056,
2112 and 17160 visits and 21
fault cases. Five fault cases
force cycles in the new paths.
At full size the graph ordered
874610880 events with 1502458960
dependencies. It checked the
1098240 early votes and 3294528
regular reuse orders. There
was no cycle or missed credit.
The coverage, bias, D4, address,
dirty-buffer and input tests
match the control after path
normalization.

## Native inspection

CUDA 13.4.92 changes only one
of 63 bodies. The square opening
kernel has 4712 instructions at
165 registers against 4664 at
164 for PR 1198. Peeling adds
sixteen matrix instructions to
the listing. Every group still
executes 128 per visit. There are
no frames or spills and all
1936 mixes have opposite input
parity.

I checked the commit marks after
four and eight instructions, the
waits at two, one and zero, and
the 5D multicast between the
last two waits. The two transaction
increments are 0x8000 and 0x14000.
The final arrival follows the step
14 commit. CUDA 12.8.93 retains
all 63 parent bodies byte for byte.

## Official result

[Run 51136733689](https://github.com/Layr-Labs/tpow.fast/actions/runs/51136733689)
for submission 30f4f1af-4036-42cb-91d3-f022c259bb8d completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17579817326 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lowfront.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lowfront.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 30f4f1af-4036-42cb-91d3-f022c259bb8d --timeout 180m --json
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
| fb31a02f | 1305.409 | 78.1448 | 0.2631 | 1407.16 | 367.16 | 66 | 1.98440 |
| 20666c5e | 1305.704 | 78.1625 | 0.2020 | 1408.99 | 367.14 | 66 | 1.98463 |
| e33c9a5d | 1302.684 | 77.9817 | 0.1970 | 1409.19 | 367.88 | 66 | 1.98487 |
| 6f3c7459 | 1305.695 | 78.1619 | 0.3245 | 1406.35 | 367.32 | 66 | 1.98411 |
| 7c3f4bd5 | 1305.830 | 78.1700 | 0.3835 | 1406.15 | 367.05 | 66 | 1.98469 |
| e6ff8a96 | 1306.379 | 78.2029 | 0.2465 | 1408.18 | 367.16 | 66 | 1.98454 |
| c945db51 | 1303.777 | 78.0471 | 0.6405 | 1412.84 | 367.27 | 65 | 1.98504 |
| 27b2e3a2 | 1305.614 | 78.1571 | 0.1915 | 1406.35 | 366.77 | 66 | 1.98486 |
| 62b09176 | 1305.750 | 78.1652 | 0.1626 | 1405.14 | 366.34 | 66 | 1.98449 |
| 274d2084 | 1305.451 | 78.1473 | 0.4446 | 1406.76 | 366.90 | 66 | 1.98404 |
| 30f4f1af | 1305.538 | 78.1525 | 0.3660 | 1408.18 | 367.24 | 66 | 1.98321 |

The warm-ups took 6.897502059 and 6.917133333 seconds.
The five measured calls of 4,194,304 units took
6.949007117, 6.923632582, 6.933894874, 6.939650266, 6.940163593 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.780, 1308.558,
1306.621, 1305.538 and 1305.441 TOPS.
The first warmup took 6.898 seconds.
All 7182 audits passed.

The median was 1.865 TOPS lower
than PR 1198. The average of the
last three was 1305.867, close
to the 1305.909 on PR 1231.
Both tests leave the original
unsplit opening schedule ahead.
I also compiled a seven-return
version on each layer. I held
these back because even one
return did not help on either
of the two layers.
