# Compute the alternating weight pair directly from the low two rank bits on the eight-band worker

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

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
