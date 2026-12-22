# Compute the alternating weight pair directly from the low two rank bits on the eight-band worker, 2026-12-21 UTC

## Hypothesis

On each routed 4 by 4 visit all sixteen
blocks issue one 12 KiB input slice apiece.
On each fresh weight step two whole rows
also issue one 32 KiB weight panel per
block. The other two rows issue none.
Steps alternate between rows, so the load
balances over two steps. The busiest row
still issues 176 KiB per fresh step and
the lightest 48 KiB. Each row participates
in all four of its input transfers.

I want to bring the maximum per-row request
volume down to 112 KiB without additional
transfers. If a heavily loaded row delays
the next stage even by ten exposed cycles
per fresh step, removing that delay across
the large clusters might save 0.1 to 0.25
percent end to end. Changes to the number
of return edges between specific ranks
could instead give up that much. This is
a timing hypothesis only.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |
| [7a6e9332](https://github.com/Layr-Labs/tpow.fast/actions/runs/50826641927) | 1298.786 | 6975.725 | 1407.77 | 368.61 | 0.0730 |

## Why test this assignment again

In 6b427f6d I changed the issuers by
column on an earlier route. I later
separated the operand requests in
23c5b96f. The current controls retain
the four-way input split and implement
[the alternating pairs](alternateweightsresult.md).
I used my earlier assignment from
[7a6e9332](splitissuersresult.md) to
distribute the work within each step.
Its old mask lookup compiled to 48
extra slots in the opening and 16 more
in the closing. It saved 8.029 ms on
its own control but fell behind
8f1f10ea. My current control has new
middle and paired return paths and
eight shared bands in the closing.
I can now shorten both main loops
while balancing the requests.

## Changes in tpow_solver.cu

Only the two routed 4 by 4 kernels
on CUDA 13 change their supplier map.
A rank uses the exclusive OR of its
two low bits to select its active
slot. I compute it before the visit
loop and keep the result in a register.
The low bit alone selects the panel.
That bit matches the original logical
row parity for all sixteen ranks.

Slot zero has ranks 0, 3, 4, 7, 8, 11,
12 and 15. Slot one has their partners.
Each column has one issuer for either
panel, and each row has two issuers.
Every adjacent pair sends 56 KiB on
a fresh step. The row masks and column
masks are unchanged. The return set of
each reader is the union of its row
and its column intersected with 9999
or 6666 in hexadecimal. The intersection
applies only to the column. Each issuer
gets seven arrivals in its selected
slot and four in the other. The same
returns apply to retained weights, so
the first two reads of a later visit
cannot consume the return for a different
generation. The original two counters
per physical slot remain in use.

## Static and timing checks

I compared seventeen compiler variants
covering the three higher bits of each
local rank, the exclusive OR with the
low bit, direct masks, and alternatives
for staging the result. The selected
opening uses 161 registers and 4352
slots versus 159 and 4400. Closing uses
168 registers and 3264 slots versus
168 and 3272. Both native loops contain
the two selected return masks. The 55
other CUDA 13 bodies and all 57 CUDA 12
bodies match 693ba1e5 byte for byte.
Both complete builds have zero stack
and local storage, saturation on every
integer matrix instruction and opposite
parity on all 1948 and 1820 inspected
multiply pairs.

I simulated eight visits of one cluster
for 720 sets of queue, latency, notification
and epilogue parameters. The service model
assumes 128 cycles per tensor instruction.
It holds per-edge random variation fixed
while changing suppliers. Without extra
costs for unbalanced requests I get a
mean timing change of minus 0.0024 percent
in throughput terms. With an assumed 80
cycles added when both members issue W,
the modeled mean saving is 0.0774 percent.
With another 80 for a row of four issuers
it rises to 0.1785 percent. Those costs
are hypothetical. The simulation neither
measures rank placement nor models power.

## Verification

I extracted the rank map, return mask,
issuer predicate, offsets, panel assignment,
wait expression and barrier counts. In
the first test the host simulator retained
the last block ID when the weight request
was skipped. It failed at step sixteen for
rank one with the simulated ID still at
fifteen. I fixed the host loop to select
the current block on every step, asserted
the ID before the check and repeated both
version paths. Each checked 540672 arrivals,
173056 delivered panels and 692224 strip
addresses. All thirteen negative tests
were caught. The paired checks covered
202752 thread cases and five faults.

Separately I built a graph with the new
request and return edges. All fifteen
faults were detected. I checked one,
eight and 32 grids. At 32 the opening had
429361152 nodes and 734129392 edges, the
closing 415472640 nodes and 727808346
edges. Both finished without a cycle or
mismatched reuse. The shuffled panel model
is the same as the parent. I passed 73101
admission cases, two sets of 512 reference
digests, eight standard inputs, six prefixes
and three additional Rust digests, including
the check with sixteen reordered matrices.

## Official result

[Run 50906742856](https://github.com/Layr-Labs/tpow.fast/actions/runs/50906742856)
for submission eed2d028-e03f-4145-8c80-5a7aaf7b1d17 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17483048231 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowpairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowpairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait eed2d028-e03f-4145-8c80-5a7aaf7b1d17 --timeout 180m --json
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
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| d7b93141 | 1300.786 | 77.8681 | 0.4313 | 1405.74 | 367.52 | 66 | 1.95585 |
| 97257fd1 | 1300.212 | 77.8337 | 0.1066 | 1410.61 | 367.76 | 66 | 1.95463 |
| 57e9cece | 1297.395 | 77.6650 | 0.1138 | 1403.92 | 368.91 | 66 | 1.95538 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 30455fe6 | 1301.666 | 77.9207 | 0.4328 | 1413.45 | 367.69 | 66 | 1.95456 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| edd7e3dc | 1303.227 | 78.0142 | 0.7134 | 1415.27 | 366.97 | 65 | 1.95446 |
| 262ec355 | 1303.541 | 78.0330 | 0.5282 | 1412.23 | 367.12 | 65 | 1.95532 |
| 96c1e59e | 1301.104 | 77.8871 | 0.0739 | 1407.16 | 367.89 | 66 | 1.95592 |
| 50d5d8a4 | 1302.451 | 77.9677 | 0.6453 | 1411.62 | 367.13 | 64 | 1.95516 |
| 46d2683e | 1303.262 | 78.0163 | 0.4861 | 1416.08 | 367.14 | 65 | 1.94657 |
| 56c028d4 | 1301.087 | 77.8861 | 0.2571 | 1410.81 | 367.41 | 66 | 1.95436 |
| cba6058c | 1302.114 | 77.9475 | 0.2527 | 1409.80 | 367.81 | 66 | 1.95646 |
| 33172732 | 1302.304 | 77.9589 | 0.5922 | 1411.42 | 367.40 | 64 | 1.95460 |
| 6905a75e | 1301.219 | 77.8940 | 0.2711 | 1409.39 | 368.03 | 66 | 1.94609 |
| 1e1ee5e2 | 1299.375 | 77.7836 | 0.3483 | 1408.58 | 368.31 | 66 | 1.95471 |
| 32fa4c1f | 1300.774 | 77.8673 | 0.2963 | 1409.80 | 367.73 | 66 | 1.95608 |
| aee68589 | 1296.897 | 77.6352 | 0.2523 | 1403.11 | 369.01 | 66 | 1.95552 |
| eed2d028 | 1299.623 | 77.7985 | 0.2511 | 1404.73 | 368.31 | 66 | 1.95535 |

The warm-ups took 6.931243999 and 6.953857838 seconds.
The five measured calls of 4,194,304 units took
6.971232838, 6.9859540639999995, 6.968418994, 6.97043971, 6.973637388 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five timed scores were 1299.623,
1296.885, 1300.148, 1299.771 and
1299.175 TOPS. At 6971.233 ms the
median was 19.696 ms slower than
693ba1e5 and 6.265 TOPS short of
promotion. Both programs passed the
same conformance and audit checks.

The new issue pattern equalized the
per-row transfer volume. It did not
produce a throughput improvement in
this run. The new clock was 8.92 MHz
lower and median power increased by
1.34 W. I cannot isolate the rate of
transfer stalls from these data. I kept
the original alternating rows.
