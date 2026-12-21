# Stagger the sixteen projection reductions between odd and even columns, 2026-12-21 UTC

## Why look at the order of writes

A regular row of the closing kernel spans sixteen
separate blocks of 256 hidden channels. After their
last matrix products all sixteen blocks contribute
to the same output strip. Each warp has sixteen
packed groups of partial sums to send. Consecutive
lanes within a warp add to consecutive four-byte
words. Each instruction therefore targets 128 bytes.
In the control the first projection reduction from
every column targets the same group of words for a
given row and warp. The second reductions target the
same next group and so on.

If blocks in one cluster are close in time, an
alternative order can reduce the number of additions
arriving at one address together. The sixteen global
reductions are issued in a short burst in the CUDA 13
image. I want to test the possibility that the final
part of this burst delays progress on the next visit.
An older experiment in 66dcd8a8 changed the assignment
of input rows to warpgroups. It reached 1280.254 TOPS
on a different control. I leave every input descriptor
and every output row alone. The grouping of additions
into the first and second half of a burst changes only
after the projection has completed.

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

The two control entries have the same ten sources.
Their medians differ by 3.174 TOPS. At a leader
score of 1299.391 even the faster control would
need a further 30.1 ms per measured call to clear
a half percent promotion step. The earlier projection
test da3cdffb reached 1296.649 TOPS. In that case the
first matrix operation moved forward by 101 slots,
but the last moved back by one. The control schedule
with eight initial conversions is restored here.

## Address mapping

The live L4 block has a fixed column throughout its
regular visits. The upper bits of cta_meta give this
column, with the low bit of that column selecting
the order in the routed 4 by 4 specialization.
All lanes of the block choose the same order. For
issue number i from zero through fifteen the even
columns send slot i. The odd columns send i XOR 8.
Both the source h and the destination use this slot.
The destination in words is the original warp base
plus 32 times the slot plus the lane.

XOR with eight exchanges two equal halves. It is
its own inverse on this domain. Therefore each
column contributes one value to each output word
and both paths keep the 128-byte coalescing of a
warp. The order across columns was already variable.
The additions use relaxed GPU scope integer reduction
with unsigned words, so changing the order leaves
the exact result invariant under addition modulo
two to the power 32. The original kernel completion
and later digest handoff remain in force.

A compiler constant chooses each order inside an
unrolled loop. There is no runtime indexing into an
array of partials. Resetting the next visit still
uses issue number i, independently of the selected
slot. The last matrix wait, the final shared-stage
return and the cache policy on every addition stay
where they were. Nonrouted kernels still choose the
ordinary order.

## Native inspection

I compared two-way and four-way schedules on CUDA
13.4.92. Selecting between four offsets increased
the routed image to 3768 instruction slots. Two
orders with a new lookup of the logical column used
3544. Reusing the live metadata gave 3536 versus 3424
in the control. I selected this version to limit
extra code and branches. The branch still costs
something. In particular, if the columns are far
apart in time or the reductions never stall, this
could slow the program down.

The first version compiled on CUDA 12.8.93 with a
72-byte stack frame and spill loads and stores in
the closing kernel. I discarded it and kept the
original order for that compiler. All 55 CUDA 12
bodies in the current build match the control.
CUDA 13 changed only the routed closing kernel and
kept 162 registers. Both builds have zero stack
and local storage, and all 1820 inspected conversion
multiplies retain distinct source register parity.

The small projection instructions in the new CUDA
13 code write R36 through R51. In one path the
first reduction takes R44 to byte offset 1024, then
the second half of that burst restarts at R36 and
offset zero. In the other path the first reduction
takes R36 to offset zero. I checked the disassembly
for all 32 sites. Within each path all sixteen
offsets are present and each source is paired with
the correct offset. Only one path executes per visit.

## Host model

I extracted the row and column calculation, the
two write orders and the reset loop. A host test
checked regular and fallback predicates, both
compiler branches, all sixteen columns, all four
rows per strip, all twelve warps and all 32 lanes.
It compared wrapped sums and each reset location
using zero, all-one and random input words. There
were 3145728 lane cases, 50331648 reductions and
301989888 reset words in the part after the wait.
Six injected faults in order, data, destination
and reset handling were detected. This model cannot
measure actual atomic contention or GPU timing.

The admission model passed 73101 cases. Eight standard
digests, six activation prefixes, three more Rust
reference inputs and 512 small regression inputs matched.

## Official result

[Run 50784330442](https://github.com/Layr-Labs/tpow.fast/actions/runs/50784330442)
for submission f4bc36b0-0fc0-4dd0-b9d4-65c04cdc4d1b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17430063107 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/separatewrites.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/separatewrites.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait f4bc36b0-0fc0-4dd0-b9d4-65c04cdc4d1b --timeout 180m --json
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
| f4bc36b0 | 1297.138 | 77.6497 | 0.1660 | 1403.31 | 369.21 | 66 | 1.95488 |

The warm-ups took 6.946977004 and 6.9714238250000005 seconds.
The five measured calls of 4,194,304 units took
6.990141106, 6.994127857, 6.984587104, 6.982523055, 6.982525316 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Inconclusive. The 6984.587 ms median is only
0.351 ms faster than the slower identical-source
run. The two had the same median SM clock. The
fastest measured trial reached 1297.522 TOPS.
That does not support a useful improvement in
the end-to-end rate from staggering the reduction
order. We lack direct hardware measurements of
the rate of conflicting contributions. I restored
the original order for the next measurement.
