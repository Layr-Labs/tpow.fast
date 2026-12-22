# Issue the regular opening weight multicast from a second warp, 2026-12-22 UTC

## Hypothesis

Each active weight rank normally
issues a 12 KiB activation copy
and then a 32 KiB weight copy
from a single elected lane. The
five weight coordinates depend on
the panel, column and placement.
The activation uses its own pair
of coordinates. These two address
calculations can run in parallel.
The question is whether overlap
offsets the extra wait on the
empty barrier and the larger loop.

## Comparisons

I recomputed all five official
rates and checked the sources
on the H100 NVL 400 W track,
CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [27b2e3a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193) | 1305.614 | 1406.35 | 366.77 | 0.1915 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |
| [30f4f1af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51136733689) | 1305.538 | 1408.18 | 367.24 | 0.3660 |
| [cd6ac717](https://github.com/Layr-Labs/tpow.fast/actions/runs/51138221815) | 1305.678 | 1409.19 | 366.70 | 0.3300 |

PR 1198 is my direct control. Its
last three trials averaged 1307.442.
PR 1209 averaged 1307.292 on the
same comparison. I used the original
two sources on the closing layer
and the earlier release at barrier
ten from PR 1198.

In PR 1231 and PR 1234 I tried
moving one opening transfer
forward by splitting the lifetime
of a buffer. Those tests averaged
1305.909 and 1305.867 on the last
three trials. The table in PR 1236
cut the square listing by 296
instructions. It also trailed its
control with 1306.167 on the last
three. I restored the original
buffer lifetime and coordinates.

## Schedule

Only tpow_solver.cu differs.
On CUDA 13 the change applies
to the 4 by 4 opening kernel.
The set of participating ranks,
empty counts, cache hints and
transfer shapes are unchanged.

The first warp still reserves
all bytes, fetches the bias when
needed and sends the activation.
On steps two through fifteen an
elected lane in warp one handles
the weight copy. On ranks that
do not send a weight this lane
immediately returns. Steps zero
and one retain the original issuer,
including both first-strip waits
and the cross-visit lookahead.

Every weight sender belongs to
its own row and column union.
Both issuers on that rank wait
for the same seven returns with
the same parity. This includes
the local return after all three
groups are done reading. The next
use of the same empty phase needs
both copies to finish and be read.
The helper posts before its warp
consumes the preceding step. The
late return of the input from
warp one stays after that work.

Weight data may arrive before
the activation issuer announces
the bytes, as with the remote
copies in the original protocol.
The initial pending arrival keeps
the phase open in that interval.
On the final L1 step the original
issuer still adjusts the byte
count separately before its late
arrival. I checked the signed
transaction range in the
[NVIDIA PTX specification](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-contents).

## Checks

I replayed all 5040 orderings of
the six copy completions and the
regular reservation, 40320 with
the extra bias copy and 20160
with the separate final arrival
after its reservation. The largest
absolute transaction balance was
115712. Every phase completed
exactly on its last event. The
test detected twelve injected
errors in lengths and counts.

I extracted the issue conditions
and request expressions from the
source and tested the two roles
on all sixteen ranks. This covered
visits zero through 511 and visit
17159 with varied elected lanes.
The replay counted 919296 byte
announcements, 402192 helper
issues and 1321712 packets. The
recipients got 97916141568 bytes.
It detected twelve injected errors.

I extended the opening dependency
graph with each helper's seven
incoming returns and four outgoing
deliveries. I checked 34, 37,
263, 264, 265, 528, 1056, 2112
and 17160 visits and 21 negative
tests at 264. At full length the
graph has 13453440 helper issues,
886691520 events and 1630129360
dependencies. It had no cycle or
mismatched reuse. The coverage,
bias, dirty-buffer and progress
checks also matched the control.

## Native code

I screened different guards for
the second lane, including the
combination with PR 1236. The
selected guard compiles to 4872
instructions in the affected body
on CUDA 13.4.92, up from 4664.
It uses 166 registers, up from 164.
The combined coordinate table
version uses 4576 instructions
and 166 registers. I kept the
single change to isolate the test.

The other 62 device bodies match
PR 1198. All 1936 mixes retain
opposite parity. There are 1190
plain matrix instructions, no
frames and no spills. On CUDA
12.8.93 all 63 bodies match PR
1198 including its two existing
frames of 24 and 56 bytes.

## Official result

[Run 51140547948](https://github.com/Layr-Labs/tpow.fast/actions/runs/51140547948)
for submission 03b831dd-9c88-4a4a-9aee-a61bcc59f83b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17581273479 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/secondwarp.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/secondwarp.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 03b831dd-9c88-4a4a-9aee-a61bcc59f83b --timeout 180m --json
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
| 7c3f4bd5 | 1305.830 | 78.1700 | 0.3835 | 1406.15 | 367.05 | 66 | 1.98469 |
| e6ff8a96 | 1306.379 | 78.2029 | 0.2465 | 1408.18 | 367.16 | 66 | 1.98454 |
| c945db51 | 1303.777 | 78.0471 | 0.6405 | 1412.84 | 367.27 | 65 | 1.98504 |
| 27b2e3a2 | 1305.614 | 78.1571 | 0.1915 | 1406.35 | 366.77 | 66 | 1.98486 |
| 62b09176 | 1305.750 | 78.1652 | 0.1626 | 1405.14 | 366.34 | 66 | 1.98449 |
| 274d2084 | 1305.451 | 78.1473 | 0.4446 | 1406.76 | 366.90 | 66 | 1.98404 |
| 30f4f1af | 1305.538 | 78.1525 | 0.3660 | 1408.18 | 367.24 | 66 | 1.98321 |
| 3fd98e3f | 1304.621 | 78.0976 | 0.3440 | 1410.61 | 366.94 | 66 | 1.98510 |
| cd6ac717 | 1305.678 | 78.1609 | 0.3300 | 1409.19 | 366.70 | 66 | 1.98459 |
| b4601822 | 1309.636 | 78.3978 | 0.3636 | 1409.80 | 366.11 | 65 | 1.98380 |
| 03b831dd | 1304.886 | 78.1135 | 0.2084 | 1410.00 | 367.35 | 66 | 1.98393 |

The warm-ups took 6.89194308 and 6.921019849 seconds.
The five measured calls of 4,194,304 units took
6.950844577, 6.936375767, 6.9366288449999995, 6.945299185, 6.943117838 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.435, 1306.154,
1306.106, 1304.476 and 1304.886 TOPS.
All 7182 audits passed. The first
warmup lasted 6.892 seconds.

The median was 2.517 TOPS below
PR 1198 at a similar clock.
The final three averaged 1305.156,
a deficit of 2.286. This result
gives no support for paying for
the extra empty wait and the longer
instruction sequence. I reverted
the second transfer warp and held
back the combined table version.
