# Prefetch each group of third-layer inputs from the eight middle blocks, 2026-12-21 UTC

## Motivation

The regular L3 input comes from the full layer-two
output in act0. An input visit spans 768 rows by 4096
bytes. On one row tile the same 192 by 128 panel is
read by three four-column groups, a two-column middle
group, and its two-column side pair. They share L2
within the intended placement. If the first read of a
panel misses in L2, one or more of those groups can
encounter the same delay.

The older per-role trace in e0037b79 measured 81.294 ms
on the middle group and 85.052 ms on the regular side
group in the closing pair. Those measurements apply to
an earlier build. In ab73aa92 I tried to use the first
fourteen output columns of L3 early, so the last two
could finish while L4 was already running. The gain
was within the control variation. This time I want to
bring the input of all sixteen columns into cache earlier.

The historical prefetch experiments in 7e634061 lost
roughly four percent on an earlier layout. That result
is a warning about the extra requests. The current
layout has a separate eight-block L3 group on the same
half of the device as the other readers. It processes
the same rows and has a lower weight transfer volume
per block than the side pairs. That gives a way to ask
for each region once from a small subset of the blocks,
without adding instructions to the critical L4 consumer,
the large L3 kernel or the regular side pairs.

## Measured comparison

I combined [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I matched the ten solver
sources against the archived manifests of 327415e6 and
79313c3c. The following official runs used a 400 W H100
NVL with driver 595.112.07 and CUDA 13.4.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [ab73aa92](https://github.com/Layr-Labs/tpow.fast/actions/runs/50770183504) | 1298.248 | 6978.617 | 1404.93 | 368.49 | 0.3171 |

At 1299.391 with a half percent promotion threshold, even
the faster control has to cut about 30.1 ms per measured
call. The closing work represents about half the call.
A gain of that size from this change alone would require
saving close to one percent in the closing phase. This
is a hypothesis. A hint can be ignored, duplicate a
pending demand request, or displace more useful data.

## Which addresses are requested

Only the swapped middle L3 specialization, with M=4
and N=2, emits the new instruction. The elected lane of
the first warp issues a nonblocking L2 prefetch after
the arithmetic commit on steps 0, 4, 8 and 12. It
targets the following four-step group. The last of
these sites looks into the following visit only when
that visit exists. The first four steps of visit zero
still start cold.

Each group needs eight consecutive 128-channel panels.
Four ranks cover rows 0 through 383 and four cover rows
384 through 767. Within each set, rank modulo four
selects a distinct pair of adjacent panels. A rank
requests 98304 bytes. This makes 768 KiB per group.
The odd traversal flips bits 1 through 3 of the step
number. For an aligned group of four this permutes its
interior and flips the two high bits of the group
origin. In panel units the origin therefore uses XOR
24 on odd visits. This also handles the transition
between visits. The actual demand transfers still
follow their original order with their original hints.

The address uses size_t for the full visit offset and
a bounded intra-visit offset within one 3 MiB strip.
Both addresses and lengths are multiples of sixteen as
required by the [PTX bulk prefetch instruction](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-async-bulk-prefetch).
The allocation has already received the second product
before the closing launch. No transaction barrier is
armed by a hint. There is no dependency on completion,
and the original transfer barriers, consumer credits
and activation publication order are intact.

## Preflight checks

I extracted the new address calculation into a host
test and compared its coverage to the original transfer
helper and activation layout. Across every full bundle
length from one to 32 grids I checked 4327168 requests,
17309696 input ranges and 8654848 complete panel ranges.
The largest exclusive offset was 25776095232 bytes.
The test also checked the negative role predicates and
detected six injected address, mask or length errors.
Removing this one code block restored the control source
exactly.

The launch model passed 73101 admission cases. Eight
standard digests, six activation prefixes, three further
Rust reference inputs and 512 small regression inputs
matched. The local timing and cache effects cannot be
determined from these host checks.

Only the four-by-two closing kernel differed in the
complete sm_90a image on either toolchain. CUDA 13.4.92
kept 154 registers and emitted three static UBLKPF.L2
sites across the peeled and repeated code, growing from
2200 to 2272 instruction slots. Its 23 demand copy sites,
80 IGMMA operations and eight global stores were unchanged
in count. CUDA 12.8.93 kept 158 registers and emitted
one static prefetch site in the shorter unrolled loop,
growing from 1648 to 1672 slots. All 55 device bodies
showed zero stack and zero local storage in both builds.

## Official result

[Run 50773586741](https://github.com/Layr-Labs/tpow.fast/actions/runs/50773586741)
for submission 9dda1e93-c7b8-4ff3-b8d6-8396f2050fe2 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17426635766 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middleprefetch.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middleprefetch.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9dda1e93-c7b8-4ff3-b8d6-8396f2050fe2 --timeout 180m --json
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
| 9dda1e93 | 1295.371 | 77.5439 | 0.1880 | 1400.88 | 369.65 | 66 | 1.95593 |

The warm-ups took 6.9500802969999995 and 6.973815705 seconds.
The five measured calls of 4,194,304 units took
6.996291409, 7.004562519, 6.991396186, 6.992952629, 6.994114576 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6994.115 ms median was 9.177 ms slower
than the slower of the identical controls and 26.226 ms
slower than the faster one. Even the best measured call
gave 1295.875 TOPS. The median SM clock was lower than
either control and median power was slightly higher.
The recorded counters cannot separate duplicate requests
from eviction or a difference in board conditions.
There is no evidence for keeping these early L2 hints.
I restored the ordinary demand transfers in the middle
group and kept the 48-writer counter unchanged.
