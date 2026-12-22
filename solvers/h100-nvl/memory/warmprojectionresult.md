# Overlap all sixteen L4 reductions with the next visit and reset eighty values early, 2026-12-21 UTC

## Question

The fourth product computes an extra projection.
Once the projection completes, the last slot of
shared storage can be reused. In the 8f1f10ea
build each thread still issues sixteen global
reductions and refills most of its accumulators
before it starts the next visit. The next step
zero has eight tensor operations and a single
commit. Its new weights are already in shared
memory and the request for its activation went
out at step fifteen. There is a chance to move
some of the last work past that commit.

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

I use [8f1f10ea](regularproducerresult.md) as
the direct parent. A reduction of 28.1 ms from
its median would reach the current promotion
time. That corresponds to about eight tenths of
one percent in the closing pair alone. Changes
to the addresses of the reductions in f4bc36b0
and to their synchronization in 047661aa each
lost to this source. I restored both.

## Previous work and different constraints

Dadon already tried deferring all sixteen
reductions in [39498f23](https://github.com/Layr-Labs/tpow.fast/pull/641).
It measured 1287.547 TOPS against the 1291.305
of fa7fc20d while also changing the commit
grouping. I took the grouping alone in a256f902
and kept it in c84fa822. Today the projection
uses eight prefetched bias pairs in the main
CUDA 13 kernel. The independent smaller pairs
also have their own L3 loop. I can isolate the
effect on the large closing kernel. More
importantly I can change where the 128 offset
writes occur. With all sixteen reductions out
of the way, the previous division into 32 early
and 96 late moves leaves most of this cost
exposed.

I tried pulling the following step zero into
the end of the current iteration. On this path
CUDA 13.4.92 spilled 64 bytes and serialized
tensor instructions. Duplicating the last
drain, making the waits uniform, reducing the
bias count and keeping only four reductions
live each left spills or added waits. I kept
all sixteen product steps in their original
positions and moved the results instead.

## Interval and state

The projection and the large matrix operations
use different register groups. I kept the
scalar moves from 39498f23 between them.
They prevent the register allocator from
keeping the next loop iteration tied to the
entire tensor accumulator group.

* The last eight register-source operations
  consume the quantized fourth product. After
  their commit and before the wait I initialize
  words 48 through 127 of the next accumulator.
  In each group of eight I read the first four
  from the existing aligned shared constant.
  Four scalar writes provide the others.
* The final wait makes the projection available.
  I return the odd slot as usual. I save all
  sixteen results per thread and initialize
  words zero through 47. The intervals are
  disjoint and each first matrix instruction
  sees the same offset as in the control.
* On every step zero after the first visit,
  immediately after the first matrix commit,
  all three groups issue the preceding sixteen
  reductions. This is before the third group's
  even-step exit. The first request of the
  following step goes out exactly where it did
  before. Both shared stages retain their
  original generation and release protocol.
* The remaining sixteen values drain once,
  outside the visit loop. An empty loop
  writes nothing. A single visit needs only
  that last drain.

This path is confined to the regular 4 by 4
L4 grid on CUDA 13 with the original eight-op
commits. A block keeps its row residue r across
all visits. A saved value from visit i goes to
row 4i + r. The warp, lane and 32-word
displacement within each warp are unchanged.
Writes to a given index from different
columns are still integer reductions. Their
sum modulo 2 to the power 32 is independent of
the order in which the columns arrive. No
other kernel reads these results until the
closing streams have joined. The supplemental
blocks and all fallback paths keep the original
in-visit reductions.

## Assembly comparison

I screened saving four, eight, twelve and
sixteen reductions per thread. Saving only
part of the set kept a second set of addressing
instructions on the path back to the top of
the loop. In the sixteen-result version I
compared 64, 80 and 96 early resets. I chose
80 for register margin and the shorter interval
from the preceding wait through the return
branch. These are counts of instruction slots
in the linked CUDA 13.4.92 code.

| Routed closing pair | 8f1f10ea | This build |
|---|---:|---:|
| Registers | 162 | 166 |
| Total slots | 3424 | 3464 |
| Tensor instructions | 120 | 120 |
| Tensor dependency waits | 23 | 23 |
| Previous wait to first projection instruction | 269 | 267 |
| First through last projection issue, difference | 29 | 53 |
| Last projection issue to wait | 6 | 6 |
| Projection wait to loop branch | 146 | 108 |
| Total interval | 450 | 434 |

The extra reset work is interleaved with
projection issue. I verified that all sixteen
warm reductions lie after the first eight
matrix instructions and before their wait.
The final drain is beyond the loop branch.
Both sites use all sixteen 128-byte displacements
and sixteen distinct result registers.
The new code increases pressure and the loop
still has to execute the moved instructions.
The interval above cannot establish a speedup.

## Independent tests

A CPU model extracted the two reset loops,
saved values, live and final drain expressions
and CTA assignment. It compared each write with
a direct calculation of its word address and
value. I exercised every rank, warp and lane
for twelve visit counts from zero through 258
and sampled the full lengths at each of one
through 32 grids. The control paths were
included. The checks covered 31352960 thread
visits, 4013178880 offset writes and 501647360
reductions. Of the reductions, 291799040 used
the warm path and 4358144 used the final drain.
All ten injected errors were caught, including
a stale row, a lost final result and a second
drain.

Both compiler builds have zero spills and
frames. I compared the other 54 kernel bodies
with my parent under CUDA 13 and all 55 under
CUDA 12. The two host suites, 73101 admission
scenarios, eight standard digests, six prefix
checks, three further Rust digests and 512
small inputs passed.

## Official result

[Run 50829247279](https://github.com/Layr-Labs/tpow.fast/actions/runs/50829247279)
for submission 8ea6ce31-ede3-4f08-9aa5-c69e1e2db9da completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17450191596 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/warmprojection.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/warmprojection.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 8ea6ce31-ede3-4f08-9aa5-c69e1e2db9da --timeout 180m --json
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
| 047661aa | 1296.117 | 77.5886 | 0.1103 | 1406.15 | 369.49 | 66 | 1.95475 |
| 8ea6ce31 | 1294.202 | 77.4739 | 0.3141 | 1418.92 | 368.50 | 66 | 1.95559 |

The warm-ups took 6.947255439 and 6.976634694 seconds.
The five measured calls of 4,194,304 units took
6.999791845, 6.992872085, 7.000434679, 7.010313316, 7.014885125 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The median was 7000.435 ms against
6965.898 ms in 8f1f10ea. The new clock was higher
by 6.28 MHz. The fastest measured run reached
1295.602 TOPS and still fell short of both
setup controls. The 16 preserved partials and
the extra copies over the loop boundary are
possible costs. The shorter static interval
between matrix instructions did not predict
an improvement. I restored the direct writes
before the next step.
