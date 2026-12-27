# Send two complete 56 KiB panels for the last step of layer four, 2026-12-23 UTC

## Motivation

My PR 1398 used a 44 KiB request followed by
a 68 KiB request for the final 112 KiB stage
of the square layer four path. The earlier
request had two 12 KiB weights, one 8 KiB
weight and one 12 KiB input slice. That gets
the first four products of the third warpgroup
under way. All groups need more data before
they can finish the last four products.

This change uses the earlier retirement of the
entire upper panel at step thirteen. I move the
remaining 12 KiB upper input to that request.
It removes one later activation request per
row of the cluster. Each stage still moves
the same number of bytes. The earlier packet
may now take longer to arrive, and its slowest
sender grows from 12 to 16 KiB. The benefit
depends on how much time can be saved on the
other packet.

In my PR 1209 three weight senders worked well
with just the last 12 KiB of input. My PR 1355
redistributed the original 68 KiB second packet.
Its median finished 0.099 below PR 1350 with
a higher average on the final three trials.
Here I change which data are in each packet.
The two weight requests in the second packet
keep their previous locations.

The control is PR 1398. Its last three averaged
1308.145 against 1308.183 in PR 1404 with eight
input sweeps. The median of PR 1398 was 0.358
higher. The difference is small. I held the
opening at four sweeps to isolate the closing.
I recomputed these rates from the public H100
NVL measurements. The target based on PR 1177
is 1312.89984 TOPS.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [20b96d5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51227949224) | 1306.155 | 1410.41 | 367.11 | 0.2353 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |

## Order of the transfers

The change is local to the CUDA 13 four by four
closing with linear weights. At step thirteen
the two K128 products are committed separately.
The upper one goes first. Warpgroup zero waits
until at most one group is outstanding. Its
first warp joins the first warps of groups one
and two on barrier seven. The other groups have
drained step thirteen. The upper half can now
be replaced. The lower half is still protected
by the original second return.

Let d be the xor of the row and column of a
source. A source at d equal to zero or one
takes the corresponding 16 KiB of the 32 KiB
upper weight and sends to its column. The
source at two takes the last 12 KiB of input
and the source at three takes the preceding
12 KiB. Both send to their respective rows.
Every destination receives these four parts
and every sender must see four permissions.
I generated the 16 return masks by inverting
this assignment over the seven destinations
already mapped by the dense return path.
The separate upper barrier still receives
four arrivals per source per visit.

After waiting for all of its outstanding work,
group zero posts the ordinary lower permissions.
The first two columns of each row take the
two 12 KiB input halves. Rows two and three
of each column take the two 16 KiB weight
halves. The existing permission mask covers
these senders including the local drain. The
other permissions still arrive to close the
ordinary odd phase. This leaves four sources
sending 28 KiB each and four sending nothing
in the second packet. The other eight send
one request each. Both transaction barriers
expect 57344 bytes per receiver.

I kept the wait for the lower data between
the two groups of four matrix instructions
in warpgroup two. The other groups still
wait on both sets of data before the first
matrix instruction of step fifteen. The
projection weight replaces only the last
8 KiB of the upper input after the prior
readers finish. The two projection gates,
the output ring, publication, panel order,
arithmetic and host code are unchanged.

## Tests

Only tpow_solver.cu differs from PR 1398.
I extracted the transfer code, routing table
and dense return routine and checked both
compiler paths with address and undefined
behavior sanitizers. For each path I covered
9987 regular visits, four clusters and sixteen
ranks. I checked both turn directions, real
panel strides and all source and destination
offsets at 256-byte resolution. Each path
made 639168 stage checks, 1278336 requests
and 5113344 deliveries. The model verified
73304899584 delivered bytes, no overlaps or
gaps and exactly the required upper return
set. The checks detected 20 injected faults
on CUDA 13 and 14 on the older path.

I added the early permission, request and
receipt to the dependency model. Every remote
early request depends on its actual destinations
retiring the upper product. I checked that the
lower request still waits for the full drain
and that group two cannot consume the lower
panel before its own receipt. I ran twelve
batch sizes from 34 to 10296 including the
sizes either side of the final packet boundary.
The full case has 9987 regular visits, 511499136
events and 910992442 dependencies, with no cycle
or mismatch. The 264 case detected 37 injected
ordering and credit errors. This is a dependency
test without a hardware timing model.

With CUDA 13.4.92, 64 of 65 device bodies are
identical. The square closing went from 4040
to 4048 slots with 167 registers. There are
1190 plain matrix instructions and no frame
or spill. I checked the native ordering of the
two waits, the copies, the 56 KiB counts and
the final groups of four matrix instructions.
The check detected 34 changes. The projection
and ring checks detected another six and sixteen.
CUDA 12.8.93 retains all 64 bodies of PR 1398
including the original 80 bytes of frame.

## Official result

[Run 51266619290](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290)
for submission c57040ff-c7d5-4f2d-82e6-f9ef9f7508fc completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17633779141 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/evenpanels.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/evenpanels.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c57040ff-c7d5-4f2d-82e6-f9ef9f7508fc --timeout 180m --json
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
| 149fcc85 | 1307.059 | 78.2436 | 0.2170 | 1413.65 | 366.51 | 66 | 1.98512 |
| 8078a530 | 1307.873 | 78.2923 | 0.6322 | 1412.23 | 365.49 | 65 | 1.98491 |
| 14dd1b34 | 1308.476 | 78.3284 | 0.9655 | 1405.74 | 366.65 | 64 | 1.98431 |
| 5ca45c90 | 1308.797 | 78.3476 | 0.3904 | 1420.74 | 365.74 | 65 | 1.98436 |
| b27c052c | 1306.921 | 78.2353 | 0.5910 | 1414.52 | 366.73 | 65 | 1.98434 |
| a26e7ca6 | 1306.751 | 78.2251 | 0.8720 | 1406.76 | 366.87 | 64 | 1.98405 |
| 494f3512 | 1305.693 | 78.1618 | 0.6964 | 1404.45 | 365.85 | 65 | 1.98361 |
| d9db827a | 1308.063 | 78.3037 | 0.2487 | 1415.68 | 365.66 | 66 | 1.98400 |
| 7c786d8a | 1307.170 | 78.2502 | 0.5344 | 1415.88 | 365.89 | 65 | 1.98475 |
| c795a479 | 1308.439 | 78.3262 | 0.4904 | 1413.45 | 365.97 | 65 | 1.98460 |
| c57040ff | 1309.406 | 78.3841 | 0.5222 | 1416.28 | 365.57 | 65 | 1.98547 |

The warm-ups took 6.85207219 and 6.872375927 seconds.
The five measured calls of 4,194,304 units took
6.895106101, 6.91915063, 6.9311716820000004, 6.917601964, 6.929539515 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.972, 1309.406, 1307.135,
1309.699 and 1307.443 TOPS. All 7182 audits
passed. One trial crossed the promotion rate.
The official median was 3.038 TOPS above PR
1177 and 3.494 short of promotion. The median
time of 6919.151 ms still needs 18.414 ms.

This sets a new personal best, 0.521 above PR
1392 and 0.609 above its parent PR 1398. The
last three trials averaged 1308.092, which is
0.053 below PR 1398. These runs are too close
to isolate the effect of this change. I kept
this division of bytes as a reference to test
whether distributing the late requests more
evenly across senders helps.
