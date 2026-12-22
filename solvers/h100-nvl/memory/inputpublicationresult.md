# Cross to the async proxy on the four live input writers, 2026-12-21 UTC

## Many readers, few writers

I took the front proxy fence in
[0xChqrles's PR 829](https://github.com/Layr-Labs/tpow.fast/pull/829)
and isolated it on [my regular L3 worker](regularproducerresult.md).
That public submission combined this with a
similar change for L4, CUDA graph work, a
different startup, changes to input waits
and other changes. The measured 1297.481
TOPS applies to the whole combination.
Here only the live L0 to L1 handoff changes.
The L3 to L4 handoff keeps the consumer
fence. The ordinary L1 to L2 handoff also
keeps it. I retained the original saturated
integer matrix operations and the same CPU
and startup work.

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

In my [input slot experiment](oneproducerresult.md)
one lane checked the local slot before the
other 127 started. That reached 1298.194
TOPS. I reverted that change. I also reverted
the alternative acquire policy in
[f813dd81](counteracquireresult.md) at 1298.135 TOPS.
Every retry here still performs a GPU acquire.
The question is how many threads need to
cross to the async proxy on success.

Each of 64 L1 blocks reads two halves in each
visit. A 32-grid live bundle has 8448 visits
per block. That is 1081344 acquire operations
that succeed and the same number of input
proxy fences in the parent. There are four
live input blocks, each contributing to
two halves per visit. They now execute
67584 fences, reducing the count by 1013760.
Each L1 block can skip 16896 fences per
such bundle. If 100 cycles per successful
read were exposed at 1.4 GHz, that would save
about 1.21 ms per bundle before charging
the new publisher work. That is a sensitivity
calculation. We do not have a measurement of
the exposed latency. Some readers may wait
for another block regardless of this change.

The two identical controls differ by 3.174 TOPS.
Beating 1299.391 TOPS by 50 basis points
requires about 28.1 ms saved on 8f1f10ea.
I will use the measured median and check
how clocks and power change as well.

## Visibility and reuse

In the two-sweep path the 256 threads of
groups zero and one use ordinary global
stores to write a half strip. They execute
three successive tiles in the same order.
At the end of tile two all 256 threads reach
barrier four. Thread zero then executes the
global async proxy fence before adding one
with GPU release semantics. Both blocks of
the input pair follow this order. The third
group handles input and deferred result work
and does not write these locations.

All 32 readers of this pair wait for the sum
of two with GPU acquire semantics before
requesting any data in the half. The fence
sits on each writer's path from its stores to
the asynchronous reads. The generation word
starts at zero and receives exactly two
release increments. The first warp keeps the same elected
lane for subsequent requests in the half.
I used the [PTX description of the async proxy](https://docs.nvidia.com/cuda/parallel-thread-execution/#async-proxy)
and the [memory model](https://docs.nvidia.com/cuda/parallel-thread-execution/#memory-consistency-model)
when checking the path.

For sequence q and row pair r the ready word
is at 2q + r. The cold branch checks r. The
warm branch returns the current half only
after observing its last transfer and then
checks 2q + r + 2 if there is another half.
Both writers of the later generation check
for all 32 returns before overwriting those
bytes. The return words remain separate
from the publication words. Nothing polls
beyond the end.

I checked the launch and role dispatch.
Only the online main L1 path consumes the
pair publication. The 4 by 2 opening and
the first four side pairs consume the
ordinary L2 inputs. The last two pairs
supply L0 in the online launch. The other
launch uses prefilled data. None of its
calls uses an input-pair wait. Both initial
and steady launches keep admission and
recovery in the parent.

## Independent tests

I extracted the actual loop coordinates,
the conditional barrier, the thread test,
the publication and the polling helper into
CPU tests. I replaced device instructions
with checked events. I ran both paths for
every size from one to 32 grids, including
a corresponding prefilled control of each size.
The run covered 999161856 lane cases,
713687040 barrier participants and 1115136
publications. I checked the count and the
two distinct contributors of every used
word, and checked that unused words stayed
zero. Across seven kinds of wait, 86016
poll sequences made 22063104 loads. All
nine injected errors failed.

I added separate events for the barrier,
proxy fence and release to the dependency
graph. I checked the edges from both
writers, the path to the initial request
and every half change, and the final read
before reuse. The largest opening at 32
grids had 429766656 events and 734332140
edges. It passed, as did one and eight grids.
The three new faults removed the fence,
moved it past publication or dropped the
next acquisition. The independent edge
checks caught all three even when the
graph stayed acyclic. The twelve original
negative cases were also detected. These
are checks of the model. The actual device
must still validate the compiled instructions.

## Compiled kernels

Exactly two of 55 bodies changed in each
full build. In CUDA 13.4.92, the live main
kernel retains 160 registers and 4416 slots.
The side kernel retains 162 and 8064. In
CUDA 12.8.93, the main kernel keeps 168
registers and moves from 3408 slots to
3400. The side stays at 162 and 8544.

In the live CUDA 13 main kernel I counted
four static global proxy fences after a
comparison against two in the control and
zero here. CUDA 12 went from three to zero.
Both kept the three sites following checks
against 48. In CUDA 13 the side kernel has
the 256-thread barrier at slot 773, the
global proxy fence at 779, GPU memory
barrier at 788 and release increment at 791.
The corresponding CUDA 12 slots are all
one later. Stack, spill and local bytes
were zero. All 1948 and 1820 inspected mixes
respectively used distinct register parity.

The separate launch tests covered 73101
admission scenarios. I checked eight
standard digests, six activation prefixes,
three additional Rust digests and 512 small
regression inputs.

## Official result

[Run 50838160992](https://github.com/Layr-Labs/tpow.fast/actions/runs/50838160992)
for submission f6b7cc68-2bcd-4d8b-8ed1-8ef44baa1dac completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17454911098 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputpublication.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputpublication.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait f6b7cc68-2bcd-4d8b-8ed1-8ef44baa1dac --timeout 180m --json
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
| 9381ae3e | 1298.194 | 77.7129 | 0.6232 | 1406.96 | 368.19 | 65 | 1.95570 |
| f813dd81 | 1298.135 | 77.7094 | 0.1962 | 1405.54 | 368.51 | 66 | 1.95581 |
| f6b7cc68 | 1297.606 | 77.6777 | 0.3330 | 1405.74 | 368.79 | 66 | 1.95497 |

The warm-ups took 6.925217291 and 6.950454762 seconds.
The five measured calls of 4,194,304 units took
6.974257518, 6.997532807, 6.981399977, 6.984050656, 6.982071034 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6982.071 ms median is 16.173 ms
behind the direct parent. The fastest trial
at 1299.060 TOPS also trails the published
score. The lower instruction count did not
produce a measurable speed advantage on this
system. The 3.013 TOPS difference from the
parent is comparable with the 3.174 TOPS
difference between unchanged controls, so I
do not attribute all of it to this change.
The reader fences are restored.
