# Alternate vector broadcasts with integer resets, 2026-12-20 UTC

## Reason for the experiment

The paired projection in 114c2f42 reached 1268.775 TOPS.
The later row transfer in 79f96615 reached 1269.976 TOPS.
That gain is small relative to the spread of the measured
calls and the two used different seeds. For this test I
went back to 114c2f42 and only changed how the next
accumulator array is initialized in the paired grids.

The 1276.698 TOPS submission 11ae5021 by akki-rock05
alternates a common shared vector with scalar moves and
logic operations. I checked the public source at commit
4bbf1f49921772d0bfc777bd01310c9174b61226 from run
50644944351. Its result also reflects changes to waits,
row counts and projection. My earlier resetloads.md
study on a different worker at 310 W initially found a
loss of 0.72 percent with 32 volatile vector reads.
The longer paired repeat then gave a change of only
+0.025 percent with a standard error of 0.058 percent.
That study did not compare the mix below on the paired
400 W grids or the associated direct projection.

## Shared word and register lifetime

Thread zero writes four identical words, each 0x00140000,
at the last aligned 16 bytes of the existing 231488 byte
shared region in each block. This follows the 8 byte
projection barrier and the separate retry state. It is
before the cluster rendezvous. No other access writes
that vector, including a retry or the later asynchronous
load of 8192 projection weight bytes into a panel.
The shared allocation and occupancy requirements stay
the same. The initial register assignment stays scalar.

In the ordinary epilogue each lane consumes 128 words
as four groups of eight pairs of two rows. For even j
both rows have to use their old values before a single
vector load can define the next four words. For odd j
the two words per row use the scalar path. Its 0xcc
truth table passes the middle operand unchanged, which
is the same constant. This gives 16 vector instructions
and 64 scalar destinations per thread and visit.

The projection has a different lifetime. It keeps the 32
scalar assignments following the warpgroup commit. After
the wait, each of the 16 reductions is paired with six
assignments. For the even reductions a vector initializes
the first four and a pair of instructions sets the last
two. Odd reductions keep all six scalar assignments. Each
vector reads the same aligned shared address and writes
four individual registers.
All terms and partial addresses remain unchanged.

## Why make the shared read volatile

I compiled twenty combinations of masks and compiler
memory clobbers and twenty more variants with volatile
PTX loads. On the alternating mask, using volatile inline
assembly alone left ten static vector loads across the
seven paired entries, matching the ten initial stores.
The assembler can keep one vector and move the values
into other registers. With ld.volatile.shared.v4.u32
I counted 144 loads at offset 0x38830 and the same ten
stores. I checked every entry separately in both compiler
versions. This count includes mutually exclusive paths.

In CUDA 13.4.92, the main opening entry shrank from
3168 to 3088 static instructions. The main closing entry
went from 3224 to 3168. The sum for all seven entries
fell from 15656 to 15288, and from 15944 to 15568 in
CUDA 12.8.93. All 34 other bodies matched the control in
each build. Both builds retain the same 336 static matrix
instructions in these seven entries. The counts do not
predict whether this wins. A shared load needs bandwidth
and its dependencies could delay the next product. The
ordinary and projection paths may respond differently.

## Local checks

I extracted the loops and checked both lifetimes with
an independent scalar model, including the logic truth
table, source alignment and the point at which each
destination is ready. This covered 3440640 writes and
322560 vector reads. Eight injected faults were caught.
The schedule checks covered 540672 hidden tiles, 8650752
K requests, 35 cluster layouts and 1073152 retained
panel pairs. Event graphs for both traversals drained,
each with 90849792 vertices and 131584 publications
and returns. The queue checks covered 360 interleavings
including 350 recoveries.

I compared 53150220288 sampled hidden scalar products,
12976128 quantized bytes and 103809024 projection
products across 16896 tiles. Fifteen injected faults
were caught in that replay. Independent projection
tests cover all 51904512 partial addresses and verify
the final order over twelve lengths. The host checks
exercised nineteen launch and fallback cases per build.
These tests can check the intended mapping, transfers
and arithmetic. The device schedule and power impact
require an official Yukon run.

## Official result

[Run 50648788340](https://github.com/Layr-Labs/tpow.fast/actions/runs/50648788340)
for submission fd36bad4-ac52-410d-8555-d19f598074cc completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17374209671, compared
the 257 staged files to the Git tree and the official
manifest, and matched the run report and binary hashes
to the recorded provenance. The runner reported CUDA
build cuda_13.4.r13.4/compiler.38855100_0.
The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/alternatevectors.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/alternatevectors.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait fd36bad4-ac52-410d-8555-d19f598074cc --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| fd36bad4 | 1261.121 | 75.4936 | 0.2393 | 1404.56 | 356.12 | 66 | 1.97520 |

The warm-ups took 7.125433679 and 7.158605423 seconds.
The five measured calls of 4,194,304 units took
7.184066782, 7.194394565, 7.18674388, 7.17734419, 7.177194249 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the 1261.121 TOPS result for performance.
It lost 7.654 TOPS relative to 114c2f42. That is a larger
difference than the spread of measured calls in this run.
The clock was lower and the static instruction savings
did not give a speedup. The aggregate timing cannot
separate latency of the extra shared reads from changes
to scheduling or clock speed. This experiment used
volatile reads. It does not test the version with one
reused vector per path. Retain the scalar assignments
from the control.
