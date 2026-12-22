# Refill the low W2 panel during the last part of step thirteen, 2026-12-22 UTC

## Hypothesis

The row that sends both an
activation and a 32 KiB weight can
be late issuing the final weight
of an L2 tile. I give the first
weight in each column a separate
start. The activations, the other
weight and the next visit keep
their existing order.

I adapted the early return in
square L4 to the opening pair.
L2 reads the low panel first.
The early copy is a full 32 KiB
five-dimensional multicast.
It uses the original weight map
and the existing ready barrier.
The 4 by 2 and 1 by 2 clusters
retain their original schedule.

## Timing controls

I compared the source and recomputed
all five rates for each of these
H100 NVL runs at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [6f3c7459](https://github.com/Layr-Labs/tpow.fast/actions/runs/51130913502) | 1305.695 | 1406.35 | 367.32 | 0.3245 |
| [7c3f4bd5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51131665367) | 1305.830 | 1406.15 | 367.05 | 0.3835 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |

I used PR 1198. Its last three
trials averaged 1307.442 against
1305.879 for PR 1177 and 1307.292
for PR 1209. In PR 1228 the extra
strip cost 1.573 TOPS against
this control. PRs 1227 and 1229
averaged 1305.654 and 1306.416
over their last three trials.
I kept the five-strip split, the
plain matrix instructions and
the original closing transfers.

## Handoff

Only tpow_solver.cu differs.
The change applies to the L2
branch in each of three square
clusters on CUDA 13. Each group
commits two sets of four matrix
instructions at step 13. Group
two waits until at most those
two sets remain before it releases
step 12. Groups one and two still
drain the entire step before
arriving at barrier seven.

Group zero waits for the first
set. Its first warp reserves
32768 bytes on the already
acquired odd slot. It joins the
other two first warps at barrier
seven. Exactly one lane votes for
row two of its column. Lane five
covers even block ranks and lane
six covers odd ranks. The peer
map is unchanged. The new count
of four sits 32 bytes past empty,
in the gap before the bias.

Only row two waits for these four
votes. Its elected lane can then
overwrite the low weight in the
odd slot. The low weight starts
24576 bytes into that slot and
ends before byte 57344. All
work on this interval is complete.
The pending set in group zero
reads only the upper panel.

After the final wait the usual
five lanes in group zero return
the regular credits without a
second join. The normal step 15
arrival now expects 81920 bytes,
covering four activation slices
of 12288 bytes and the upper
weight of 32768 bytes. It omits
the low weight request.

The early reservation is before
the vote on each of the four
receivers. Even if the first
copy finishes before the late
arrival, the pending arrival count
keeps the phase open. Every
receiver must acquire step 15
before sending the next visit's
early vote. Both visits preserve
the odd-slot reuse at step one.

I checked the relevant operations
in the NVIDIA PTX ISA reference
on [transaction tracking](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-tracking-async-operations)
and [group waits](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-instructions-wgmma-wait-group).

## Host verification

I extracted the final issue path
and the return mapping into host
tests. The replay compares the
source coordinates against both
the parent and an independent
calculation. It checks every
destination in 256 byte segments,
the expected transactions, parity
and exact vote routes.

| Full opening | Count |
|---|---:|
| Early weight requests | 205920 |
| Remaining requests | 1029600 |
| Delivered slices | 4942080 |
| Delivered bytes | 94466211840 |
| Early votes | 823680 |
| Injected faults detected | 12 |

I added the early join and copy
to the opening progress graph,
including the dependency from
each of four local joins and the
edge into all four recipients.
At 17160 visits the graph ordered
874267680 events and 1500742960
edges, including 823680 credit
paths, with no cycle or missed
credit. I also checked 34, 37,
263, 264, 265, 528, 1056 and
2112 visits. The 21 negative
cases include five cycles specific
to this schedule. The other
coverage, address, bias, D4,
input and dirty-buffer tests
match the control after path
normalization.

## Native inspection

I built a second version that
requested the split for group zero
alone. Its square opening kernel
used 166 registers with two extra
warpgroup arrivals in the static
instruction listing. Splitting
all three groups avoids the
conditional commit and uses the
parent's 164 registers.

CUDA 13.4.92 changes one of the
63 native bodies. The opening
kernel grows from 4664 to 4752
instructions. Peeling steps 12
and 13 adds sixteen static matrix
instructions. Every visit still
executes 128 per group. I checked
the two commit marks, the waits
at two, one and zero, the early
transfer between the last two,
and both reservation amounts.
There are no frames or spills.
All 1936 mixes retain opposite
input parity.

CUDA 12.8.93 keeps the original
schedule with all 63 bodies
identical to PR 1198.

## Official result

[Run 51134508193](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193)
for submission 27b2e3a2-c5fa-4cf3-be34-d6f4047efac9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17579392241 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lowweight.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lowweight.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 27b2e3a2-c5fa-4cf3-be34-d6f4047efac9 --timeout 180m --json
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
| c233fbbd | 1298.834 | 77.7512 | 0.5952 | 1406.15 | 368.69 | 66 | 1.98454 |
| 99b34878 | 1305.086 | 78.1255 | 0.5638 | 1407.77 | 367.18 | 66 | 1.98383 |
| 81ce870d | 1302.347 | 77.9615 | 0.6333 | 1409.80 | 367.32 | 65 | 1.95537 |
| fb31a02f | 1305.409 | 78.1448 | 0.2631 | 1407.16 | 367.16 | 66 | 1.98440 |
| 20666c5e | 1305.704 | 78.1625 | 0.2020 | 1408.99 | 367.14 | 66 | 1.98463 |
| e33c9a5d | 1302.684 | 77.9817 | 0.1970 | 1409.19 | 367.88 | 66 | 1.98487 |
| 6f3c7459 | 1305.695 | 78.1619 | 0.3245 | 1406.35 | 367.32 | 66 | 1.98411 |
| 7c3f4bd5 | 1305.830 | 78.1700 | 0.3835 | 1406.15 | 367.05 | 66 | 1.98469 |
| e6ff8a96 | 1306.379 | 78.2029 | 0.2465 | 1408.18 | 367.16 | 66 | 1.98454 |
| c945db51 | 1303.777 | 78.0471 | 0.6405 | 1412.84 | 367.27 | 65 | 1.98504 |
| 27b2e3a2 | 1305.614 | 78.1571 | 0.1915 | 1406.35 | 366.77 | 66 | 1.98486 |

The warm-ups took 6.895308538 and 6.916782127 seconds.
The five measured calls of 4,194,304 units took
6.929262035, 6.940132143, 6.931255069, 6.939245344, 6.942541201 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.495, 1305.447,
1307.119, 1305.614 and 1304.994 TOPS.
The first warmup took 6.895 seconds
and all 7182 audits passed.

The median was 1.789 TOPS lower
than PR 1198. The clock was
3.24 MHz lower and the spread
was 0.1915 percent. The average
of the final three was 1305.909.
The earlier copy did not yield
a measured gain on this run.
I restored the L2 schedule.
