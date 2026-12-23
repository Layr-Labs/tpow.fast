# Balance the late L4 multicast on the existing three and seven receipts, 2026-12-23 UTC

## Motivation

PR 1209 split the upper W4 packet
across three senders. The late
packet in the same step still has
some sources posting 28 KiB and
others posting nothing. I want to
reduce the wait for the slowest
source by redistributing the late
copies. The savings depend on how
much of that wait is exposed after
the upper deliveries and reduction.

## Evidence

I rechecked these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |

PR 1348 averaged 1307.511 over
the last three rates and PR 1350
averaged 1304.779. Their medians
were only 0.104 apart. I use PR
1350 as the direct control and
keep the W5 issuer and the 2 KiB
tensor rows for the regular steps.

## Late transfers

Change only the last lower packet
and the directions of its receipts
on the CUDA 13 square closing path.
The earlier 44 KiB of the 112 KiB
step still has the same 12 KiB
of X and 12, 12 and 8 KiB of W.

Each of the sixteen destinations
needs the remaining 68 KiB. That
is 24 KiB of the lower activation,
the first 12 KiB of the other
activation and all 32 KiB of the
lower weight. All requests use
four destinations. For the first
two rows let the two columns whose
upper column bit equals the row
send only activations. One sends
the first 18 KiB. Its neighbor
sends the last 6 KiB and the
separate 12 KiB. The complementary
pair on the row sends weights.
This puts one 18 KiB weight source
on each of the four columns.

On each of the other two rows the
first three sources each multicast
12 KiB of activation. All four
columns send the next 7 KiB of W
from row two and the final 7 KiB
from row three. The weight intervals
begin at 0, 18 and 25 KiB.

| Row | Column 0 | Column 1 | Column 2 | Column 3 |
|---|---:|---:|---:|---:|
| 0 | 18 | 18 | 18 | 18 |
| 1 | 18 | 18 | 18 | 18 |
| 2 | 19 | 19 | 19 | 7 |
| 3 | 19 | 19 | 19 | 7 |

Those are KiB sent before fanout.
The old maximum was 28. There are
now 24 late requests per cluster
instead of 20. Both use 272 KiB
of source data. The cache hints
and transaction counts in bytes
are the same.

## Return order

The first two rows still require
three remote receipts. Use only
the other members of the selected
row or column for each sender.
The local user is ordered by the
warpgroup drain and the prior
join. The bottom two rows still
take seven receipts from the union
of their own row and column. The
table gives one bit for each of
the seven existing lane routes
from a recipient to a sender.

There are six conservative signals.
The two column-three sources on
the bottom rows each get three
remote row signals despite posting
only W. This keeps the count and
the phase identical across visits.
My first checker rejected that
redundancy. I traced it to exactly
those six pairs and changed the
test to require that set, rejecting
every other excess or missing vote.
The CUDA code was unchanged.

## Tests

I ran the actual request and vote
expressions on the host under
address and undefined behavior
sanitizers. On CUDA 13 this covered
66580 clusters, 5326400 votes,
1065280 receiver packets and
2663200 upper and lower requests
with 10652800 deliveries. The
checked byte total was 122174832640
on both compiler paths. All 22
deliberate faults were caught.
The return ordering test covered
90112 events over 512 visits and
caught twelve faults. I rechecked
45 gate schedules and 30720 checks
for overlapping use, with 51
negative cases, and compared the
map, bias, side stream and upper
transfer code against the parent.

## Compilers

The square closing body grows
from 3696 to 3736 instruction slots
on CUDA 13.4.92. It still uses
168 registers. There are no spills
or frames. I checked the gate and
drain order and six changes to the
assembly. Of the 63 device bodies,
59 are byte identical. Three more
differ only in 25 references to
constant storage displaced by the
16-byte table. There are still 1190
plain matrix instructions and 1936
mixes with opposite source parity.
CUDA 12.8.93 retains all 63 bodies
of the parent exactly.

## Official result

[Run 51227949224](https://github.com/Layr-Labs/tpow.fast/actions/runs/51227949224)
for submission 20b96d5f-289a-43f0-8ca6-c7331ee76c8b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17617664420 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lowerturn.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lowerturn.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 20b96d5f-289a-43f0-8ca6-c7331ee76c8b --timeout 180m --json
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
| 7165b0fc | 1306.225 | 78.1937 | 0.5411 | 1407.77 | 367.37 | 66 | 1.98378 |
| e94f16c4 | 1302.715 | 77.9835 | 0.5231 | 1405.14 | 367.62 | 66 | 1.98453 |
| 0518d611 | 1306.398 | 78.2040 | 0.3382 | 1410.00 | 366.80 | 66 | 1.98380 |
| 1958a044 | 1306.358 | 78.2016 | 0.2662 | 1409.59 | 366.71 | 66 | 1.98430 |
| e1263f66 | 1306.485 | 78.2092 | 0.3039 | 1409.80 | 366.85 | 66 | 1.98376 |
| defb9f75 | 1306.254 | 78.1954 | 0.6095 | 1410.00 | 366.69 | 65 | 1.98427 |
| a3830716 | 1306.382 | 78.2031 | 0.3260 | 1409.80 | 366.72 | 66 | 1.98368 |
| f34d22b5 | 1306.716 | 78.2231 | 0.3652 | 1410.41 | 366.40 | 65 | 1.98416 |
| cacdbe0a | 1305.569 | 78.1544 | 0.8008 | 1412.43 | 365.99 | 65 | 1.82554 |
| 26b7d1e5 | 1306.361 | 78.2018 | 0.3202 | 1411.22 | 366.80 | 65 | 1.98419 |
| 20b96d5f | 1306.155 | 78.1895 | 0.2353 | 1410.41 | 367.11 | 66 | 1.98375 |

The warm-ups took 6.885921897 and 6.915753707 seconds.
The five measured calls of 4,194,304 units took
6.944744272, 6.9293479, 6.928423044, 6.936372212, 6.936698003 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1304.580, 1307.479,
1307.653, 1306.155 and 1306.093 TOPS.
All 7182 audits passed. The median
was 0.213 below PR 1177, 0.099
below PR 1350 and 6.745 short of
promotion. The final three averaged
1306.634, between the 1304.779
of PR 1350 and 1307.511 of PR 1348.

The lower peak sender load did
not produce a median gain. The
difference fits inside the observed
variation. I dropped the extra
lower requests, the new return
table and the W5 issuer change
from PR 1350 and went back to
PR 1348 for the next experiment.
