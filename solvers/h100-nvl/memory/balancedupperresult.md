# Balance the four early multicast copies on the final L4 step, 2026-12-22 UTC

## Hypothesis

On the last L4 step, the third
warpgroup can submit its upper
matrix instructions when the
first four packets have arrived.
They carry all 32768 bytes of the
upper weight and at least the last
8192 bytes of the upper activation.

My PR 1209 distributed the weight
among three sources but keeping
the 12288 byte activation packet
set a floor on the largest command.
My PR 1208 shortened the activation
but retained 16384 byte weights.
This test changes both sizes at
once, using exactly the senders
and return table from PR 1209.

With three weights the largest
must be at least 10923 bytes. At
256 byte granularity, 11008 is
the minimum. If the longest packet
is on the critical path and the
source gets 32 bytes per cycle,
1280 fewer bytes would be worth
40 cycles per visit, about 0.47 ms
across 16645 visits at 1410 MHz.
The larger second request and
address calculations could erase
that saving. This is an estimate.

## Controls

I compared the top-level sources
and verified the five trial rates
on the H100 NVL at the 400 W
setting with CUDA 13.4 and driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [aa5bf298](https://github.com/Layr-Labs/tpow.fast/actions/runs/51110405788) | 1306.850 | 1408.58 | 366.94 | 0.1082 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [99b34878](https://github.com/Layr-Labs/tpow.fast/actions/runs/51126575775) | 1305.086 | 1407.77 | 367.18 | 0.5638 |

PR 1209 reached 1307.587 TOPS.
Its last three trials averaged
1307.292 compared with 1307.442
for PR 1198 and 1306.550 for
PR 1208. Those differences are
too small to settle the ordering.
I retained the early release of
PR 1198 in all three test builds.

My PR 1222 changed the middle
group's waits on the L3 side.
The last three averaged 1305.074.
I restored the original waits.

## Transfer schedule

Only tpow_solver.cu differs from
PR 1209. The change is specific to
the square closing clusters on
CUDA 13. Define d as the XOR of
the logical row and column. The
table gives byte ranges within
the upper X or W panel, exclusive
of the end.

| d | Array | Begin | End | Bytes |
|---:|---|---:|---:|---:|
| 0 | W | 0 | 11008 | 11008 |
| 1 | W | 11008 | 22016 | 11008 |
| 2 | X | 13824 | 24576 | 10752 |
| 3 | W | 22016 | 32768 | 10752 |

The first barrier expects 43520
bytes and the second expects
71168. The second includes the
first 13824 bytes of upper X and
all of lower X and W. The two
lower X halves keep their tensor
copies. The upper X ranges use
linear multicast with the original
early eviction hint. The weights
use the original late eviction.

Every row and column contains
each value of d exactly once.
X has four readers in its row.
Every W request has four readers
in its column. The corresponding
four return votes remain necessary
before the first send. The senders
wait for all those votes on their
own empty barriers, after posting
their votes to other senders.

The upper activation range used
by WG2 begins at 16384, inside the
early part. The other groups need
the later bytes and still take both
acquires. WG2 also takes the second
acquire before submitting its lower
half. The alias for W5 is unchanged.

## Independent tests

I compared the extracted request
body to an independent host model.
I checked the addresses, masks,
alignments, return roles and wait
phases on every visit in all four
clusters of sixteen blocks. Every
receiver checked all 448 intervals
of 256 bytes for overlaps, holes,
wrong sources or wrong barriers.
I checked the additional constraint
on the last 8192 activation bytes
and the exact per-rank lengths.

| Measure | CUDA 12 path | CUDA 13 path |
|---|---:|---:|
| Receiver visits | 1065280 | 1065280 |
| Requests | 2130560 | 2396880 |
| Destinations | 8522240 | 9587520 |
| Bytes received | 122174832640 | 122174832640 |

The separate handshake model
ordered all 45056 events over
256 visits, with 64 early and
80 remaining reverse edges per
cluster. The transfer model caught
18 injected faults per compiler
configuration. The handshake
model detected another five. I
ran those tests for all three
variants. I also compared the
coverage, dirty buffer, host,
walk, credit, address, D4, bias
and graph checks. I normalized
the separately tested high return
table in the bias and graph tests.

## Native inspection

I also built variants with an
8192 byte activation and the same
weights, and a 10240 byte activation
with weights of 11264, 11264 and
10240. The former pushes another
2560 bytes onto the later transfer.
The latter increases the longest
early request by 256 bytes.

On CUDA 13.4.92 each option has
3784 slots and 168 registers on
the square closing body. Relative
to PR 1198 this adds eight slots,
replaces one 2D copy site with
two linear sites and preserves the
phase check, matrix, barrier and
reduction counts. I verified the
43520 and 71168 byte constants,
gate nine and ten releases, W5
request and return join. The other
62 bodies match. There are no
frames or spills. All 1190 plain
matrix instructions and all 1936
mixes at opposite register parity
remain.

On CUDA 12.8.93, all 63 bodies
match PR 1198 including the same
24 byte opening frame and 56 byte
closing frame.

## Official result

[Run 51128648491](https://github.com/Layr-Labs/tpow.fast/actions/runs/51128648491)
for submission fb31a02f-6e44-49ce-8221-4b2daa8521c9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17576058547 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/balancedupper.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/balancedupper.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait fb31a02f-6e44-49ce-8221-4b2daa8521c9 --timeout 180m --json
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
| e188a0f5 | 1294.661 | 77.5014 | 0.4307 | 1421.76 | 369.07 | 66 | 1.98456 |
| c16725d6 | 1306.319 | 78.1993 | 0.3294 | 1410.00 | 367.16 | 66 | 1.98397 |
| cf493ff7 | 1305.977 | 78.1788 | 0.1555 | 1407.77 | 367.26 | 66 | 1.98388 |
| 7c4905c7 | 1305.810 | 78.1688 | 0.9298 | 1410.61 | 366.56 | 65 | 1.98425 |
| a40a5759 | 1306.103 | 78.1864 | 0.8331 | 1409.80 | 366.66 | 66 | 1.98338 |
| 4f5bf23c | 1296.917 | 77.6365 | 0.5813 | 1408.38 | 368.99 | 66 | 1.98386 |
| 2a55b437 | 1305.618 | 78.1573 | 0.2875 | 1408.18 | 367.30 | 66 | 1.98458 |
| c233fbbd | 1298.834 | 77.7512 | 0.5952 | 1406.15 | 368.69 | 66 | 1.98454 |
| 99b34878 | 1305.086 | 78.1255 | 0.5638 | 1407.77 | 367.18 | 66 | 1.98383 |
| 81ce870d | 1302.347 | 77.9615 | 0.6333 | 1409.80 | 367.32 | 65 | 1.95537 |
| fb31a02f | 1305.409 | 78.1448 | 0.2631 | 1407.16 | 367.16 | 66 | 1.98440 |

The warm-ups took 6.894464162 and 6.9105025730000005 seconds.
The five measured calls of 4,194,304 units took
6.940332719, 6.952781101, 6.934500421, 6.939128268, 6.940421799 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.409, 1303.072,
1306.507, 1305.636 and 1305.393 TOPS.
The first warmup took 6.894 seconds.
All 7182 audits passed.

The largest early packet decreased
by 1280 bytes. The median fell by
2.178 TOPS from PR 1209. The last
three trials averaged 1305.845
against 1307.292 in PR 1209.
There is no sign of a net benefit
from minimizing packet length.
I restored the PR 1198 transfers.
