# Two fixed weight sources in each paired column, 2026-12-20 UTC

## Reason for the change

The 5da2634a result on this account reached 1266.719
TOPS. Its large paired grids use two weight sources
per column on the square grid. Which two depends on the
slot. The middle grid has four sources per column.
The correctly audited 80e9ecd7 placement trial returned
1263.735. I retained the earlier activation selector
and worked on the number of transfers and returns.

I compared the assignments in b3b59f7d and 3d0960da by
0xChqrles and a0e44d7f by AbdelStark. Two designated
rows can serve all four rows. This works even on the
narrower middle grid. It allows a rank that only sends
activations to wait for its own row alone. The older
520e8e06 experiment assigned each rank one payload,
either an activation or a weight. Here rows zero and
one send both and rows two and three send activations.
The activation requests still take exactly one slice
per rank, 12 KiB for four columns or 24 KiB for two.

## Implementation and ordering

The base is the twelve-file 5da2634a solver. Only
flow.cuh and layer_flow.cuh change. The two assigned
rows publish 32 KiB each from the adjacent panels
for their output column. Form the global and shared
addresses of the chosen half outside the visit loop.
The reduction panel then supplies the only offset.
On the first two steps after changing activation
rows, the shared weights still contain the right
values. Copy the first 128 bytes of each half again
from its own panel. Both transfers are real operands.
The rest of the two panels stay in shared memory.

This refresh has an ordering purpose. The front warp
waits for the empty counter for the previous use of
the slot before issuing to remote readers. Every
reader of a sender now receives actual data from
that sender each step. Completing the transfer and
finishing the local consumption both precede the
corresponding return. Without the refresh a receiver
in a row that never sends weights would lose this
direct dependency on the retained steps. Previous
work on alternating slots used reverse edges to
establish order. A fixed assignment with different
return counts cannot rely on that argument.

Each sending rank includes itself in its multicast mask.
The local gate already joins the three groups before
the front warp can reuse a slot. Omit the self return.
Count three row neighbors on the square grid and one
on the middle grid. Only a publishing rank also counts
three column neighbors. There is no outstanding reuse
to wake on the final step. The projection continues
to defer the return for slot one until all three groups
have finished their asynchronous reads. The ordinary
grids for short bundles or replay, the side clusters
and all intergrid handoffs are unchanged.

## Cost estimate

Per pair the square and middle grids now issue
17169908 remote returns, compared with 19660240
total returns including local ones on the old middle
grid. One square cluster issues 786432 activation
and weight transfers, up from 753680. It reads
13963360256 bytes from their global source addresses
over 2048 visits. Refreshes account for 4192256 of
those bytes. The middle cluster issues 393216 such
transfers, down from 491536. Reusing an activation
row does not apply on either of these grids.

There is a tradeoff between lower control cost and
placing more work on a subset of the blocks. I built
sixteen variants with four assignments, two address
forms and two treatments of the self return. For screening I counted each ordinary listing three
times and each listing with projection once, with
seven times the weight on the square shapes. The
chosen build had the smallest weighted static size
among those omitting the self return. The version
keeping it saved eight listing slots in each main
kernel but required an extra arrival per block per
step. On the full CUDA 13 build, static sizes for the
two square kernels decreased from 3344 and 3544 slots
to 3168 and 3344. Static size counts include code off
the hot path and do not predict the device score.

## CPU and compiler checks

* The ownership and transfer test traversed 540672
  tiles, 8650752 steps and all 35 cluster assignments.
  A separate check counted each source, each returned
  phase and its ordering dependency for 32768 steps
  per shape. It caught all six negative controls.
* Complete dependency traversals of both pairs drained
  90849792 vertices each with 164425408 and 165915502
  edges. Two deliberately cyclic cases blocked, two
  incorrect counter cases were detected, and the
  arrival-only variant drained. The scheduler test
  completed 360 traces including 350 retries. Both
  grid directions and the page boundary at visit 256 are covered.
* An arithmetic replay using addresses extracted
  from layer_flow.cuh simulated the actual transfers
  for 64 visits of each pair. The sampled rows covered
  53150220288 hidden products, 12976128 quantized bytes
  and 103809024 projection products, comparing with a
  direct full reduction over each selected row. It
  detected fifteen errors including a missing refresh
  and a refresh sent to the wrong half. I corrected
  an expected process status in the negative test
  driver and ran all fifteen faults again.
* The projection address check covered 830472192 writes
  over 101376 units. All five faults were detected.
  The two production compiler versions kept 37 of the
  41 kernels byte-identical to the parent. The seven
  exchange kernels keep all 1280 checked multiply-add
  operand pairs on opposite register banks with each
  compiler. CUDA 13 reports no C75 messages for them.
  CUDA 12 still reports two injected fences in projection.
  The seven CUDA 13 listings together went from 16224
  to 15856 instruction slots.

## Official result

[Run 50643274637](https://github.com/Layr-Labs/tpow.fast/actions/runs/50643274637)
for submission 8c9ed119-61ee-4762-97c9-af11dcdb444b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17373112521 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fixedrefresh.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fixedrefresh.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 8c9ed119-61ee-4762-97c9-af11dcdb444b --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 8c9ed119 | 1266.532 | 75.8176 | 0.3435 | 1411.13 | 354.86 | 66 | 1.97456 |

The warm-ups took 7.134270602 and 7.162078471 seconds.
The five measured calls of 4,194,304 units took
7.13415216, 7.153370795, 7.1509482349999995, 7.154470985, 7.158678049 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the change on throughput. Compared to
5da2634a the median lost 0.187 TOPS. That difference
is much smaller than the spread within either run.
The smaller listings and reduction in control traffic
have no clear benefit on their own. The measured result
leaves room to test the fixed assignment together with
a change to when the projection returns its last slot.
