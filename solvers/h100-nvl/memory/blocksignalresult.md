# Sharing one readiness signal across three warpgroups, 2026-12-20 UTC

## Reason for the change

The reference is the two-pair worker ba884d06 on this account.
It reached 1264.139 TOPS with an official median of 7.166912439
seconds. That is above the earlier first-pair result bedcf080
by 1.645 TOPS and within the measured spread of both runs.
The median SM clock rose by 9.75 MHz. At the same time the
median of trial mean clock multiplied by elapsed seconds rose
from approximately 10051 to 10091 million cycles. This is a
coarse estimate covering the whole trial. It led me to look
again at the counter traffic on the paired path.

The public 3d0960da entry by 0xChqrles reached 1276.167 TOPS
using two groups of 66 blocks, short rings for the two pairs,
a role exchange in the second pair and delayed per-warpgroup
signals. Our ba884d06 worker uses those ideas with our own
alternating weight publication, placement sweep, disjoint banks,
bounded waits, separated projection tail and ordered recovery.
This experiment tests a different granularity for the readiness
signal. The separate activation cache priority test in 3011990a
reached 1260.807 TOPS. This experiment retains the cache
policies of ba884d06.

## One release increment per producing block

Each producing block owns 192 rows and 256 output columns for
an ordinary visit. The three 128-thread warpgroups each finish
64 of those rows and store their exact quantized activation
bytes. In the parent, each group publishes independently at
step 2 of the next visit, with a special final publication
on exit. A reader needs all three groups of every column.

Here each producer uses named barrier 5 with 384 participants.
The first warp waits on that barrier. The other eleven warps
arrive without waiting. After that rendezvous, thread zero
can release the whole block's contribution with a single
device-scope atomic add. The rendezvous occurs during step 1
of the next visit, after submission of the tensor work and
before waiting for the result. The grid still publishes the
last row explicitly after the loop. Each supplemental producer
signals only after its eight visits have filled all the columns
it owns.

A reader now waits for 16 publications on a regular row or
two on a supplemental row. Those are the only thresholds that
change. Return counts remain 16 and two respectively. Over
the 2048 visits of a complete pair there are 131584 publisher
increments instead of 394752. Across two pairs that removes
526336 release increments per eligible bundle. That is an
operation count. The nominal reduction can be offset by the
cost of rendezvous across the block.

The release is after the barrier and all the previous activation
stores. The acquire observes the full count before a proxy fence
and the asynchronous global reads. The two counter arrays still
use fresh positions per logical row. The subsequent overwriter
waits for all returns before publishing the decision through
the final ready arrival. There is no rollover inside a launch.
The two pairs reuse the arrays only after joining all grids
of the first pair.

There is one other source simplification. The isolated projection
pair receives the two constant role bits and the low column bit
directly. The only possible ranks are 130 and 131, so this is the
same mapping as the generic job function. The replay compares
both expressions. The change removes the need to keep the other
side roles live in that kernel.

## A barrier placement that fails

I tested full waits and split arrivals at several positions.
The dependency model rejected a full 384-thread wait during
an odd step. Warp zero can need the next even-slot transfer
before issuing the current matrix group. To retire the previous
even slot, warpgroup two must get past its current odd group
and return that slot. A full wait placed in front of this
return can require warp zero to have reached the same point.
The result is a cycle. I excluded those schedules. In the
submitted schedule warpgroup two only arrives, leaving it
free to perform that return. The lead warp waits for the
remaining arrivals. The next use of barrier 5 is a full
visit or more away and depends on further transfers by
the lead warp.

An earlier split-arrival version published on step 2. Its
CUDA 13 compile was clean but the complete CUDA 12 build used
an eight-byte frame for the first pair's side kernel. Moving
the publication to step 1 was spill-free in both compilers.
Disassembly for both showed a nonblocking arrival and a
waiting instruction with the intended 384 participants,
including the final publication. No device timing was
available for the discarded variants.

## Exactness and progress

The ordinary path, CPU suffix, input model, projection
reduction, output mapping and digest implementation are
unchanged. The full-bundle paired path still uses independent
source and output storage. Launch completion events do not
guarantee concurrent execution. A failed counter wait diverts
reads to initialized scratch or stores to a disjoint drain,
marks the pending slot and allows the grid to finish its
ordinary local barriers. The emitting thread checks that
slot only after the stream completes. It reruns a failed
bundle through the ordinary path from the same input slot
and disables further pairing before emitting. A queued
second slot retains its own retry check.

* Both toolchains reproduced all 34 original device bodies from
  ba884d06. The paired kernels have no local stack and no spills.
  The isolated two-block kernel dropped from 167 registers to
  156 on CUDA 13. The original 1536 multiply and add source pairs
  and all 1280 paired source pairs passed the register-parity
  check. CUDA 12 inserts warpgroup fences on the two paired
  projection paths, as in the parent. CUDA 13 does not report
  those extra fences.
* The ownership checker evaluated all 540672 tiles, 8650752 K
  steps, both orientations and the 35 whole-cluster permutations.
  It detected twelve injected errors. The two dependency graphs
  each drained 90849792 vertices. The first pair had 166522824
  edges and the second 168012918 after including the 3584
  [supplemental projection reloads](projectionedges.md).
  Counts agreed for all rows.
  Removing a publication, duplicating a return or publishing after
  the reuse check was detected. A second model of uneven block
  progress completed 360 traces with 47374992 actor steps and
  350 deliberately forced retry cases. It caught five faults.
* I expanded the numerical sample to the first and last sixteen
  visits of every page. For each of 67584 tiles the CPU model
  followed the packed addresses, shared fragments, bias banks
  and slot retention for three rows and compared the values
  against independent row-major products. Across the four
  hidden products it checked 212600881152 signed products and
  51904512 quantized bytes. It also checked 101376 projection
  results. All thirteen fault cases were detected. A separate
  synthetic scatter test covered every one of the 830472192
  projection contributions in an entire bundle.
* In the CPU stand-in for the CUDA runtime, the host code built
  with each compiler passed nineteen scenarios with 5005715
  logical units each. Both simultaneous pending retries,
  allocation and graph failures and the upper range boundary
  were covered. These tests check arguments, event ordering
  and replay logic independently of device execution.

## Official result

[Run 50634822170](https://github.com/Layr-Labs/tpow.fast/actions/runs/50634822170)
for submission 5da2634a-cab8-46f0-b919-867e494be491 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17369313677 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/blocksignal.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/blocksignal.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 5da2634a-cab8-46f0-b919-867e494be491 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 5da2634a | 1266.719 | 75.8287 | 0.4406 | 1412.44 | 354.51 | 65 | 1.97503 |

The warm-ups took 7.089368399 and 7.112869664 seconds.
The five measured calls of 4,194,304 units took
7.129017516, 7.16046686, 7.152316007, 7.142103777, 7.15266187 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the result because it did not beat 1276.167
TOPS. The run missed the 1282.547835 TOPS promotion threshold
by 88.271 ms. The difference from ba884d06 was 2.580 TOPS,
about 0.20 percent. It was smaller than the spread of either
run. The clock median rose from 1408.3125 to 1412.4375 MHz.
The corresponding estimate of millions of cycles from the
median of the products of duration and mean sampled clock
was 10112.4, compared with 10091.4 for ba884d06 and 10031.4
for 3d0960da. Those estimates include host time and sampling
error. The smaller number of release increments did not
clearly reduce elapsed cycles. Test the consumer's issue order
separately before combining changes.
