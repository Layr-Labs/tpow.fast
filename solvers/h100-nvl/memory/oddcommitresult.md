# Commit the odd L4 steps before waiting to reload the even slot, 2026-12-21 UTC

## Why the odd steps

Only the elected lane of warp zero issues a new activation
or weight transfer in the L4 product. That lane shares a
warpgroup with 127 other threads executing the current
eight matrix instructions. In the control it has to wait
for permission to overwrite the previous slot before its
group can start those instructions.

The third warpgroup keeps its even slot through the next
odd commit. It retires the earlier batch with a one-batch
wait, then joins the even-slot gate. The first warpgroup
can be waiting on that gate or on the returns from other
members of its row and column. The odd matrix operation
itself only needs the odd slot. Here I give it a chance
to run while the elected lane waits for the even slot.

I screened moving the first refill, all even steps, all
interior steps, the two initial steps, the odd steps, step
fourteen and the two boundary steps in the CUDA 13.4.92
compiler. The first-step split grew the routed closing
kernel from 3424 to 3832 instruction slots. Delaying all
interior requests raised the register count from 162 to
164. I chose the odd steps because of the gate asymmetry
and the native instruction profile. I have no hardware
timing for the other choices.

## Measured controls

I compared my local merge of [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
and [d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
with the source manifests in two public benchmark archives.
All ten source files matched in both. The common ancestor
is the two-sweep opening in 1b1a026a. The merge retains
the persistent weight order, unconditional GPU acquire
on counter loads, cache hints and eight bias pairs where
the compiler and cluster support them.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |

These are official H100 NVL measurements at 400 W with
CUDA 13.4 and driver 595.112.07. Their 3.174 TOPS spread
across runs argues for treating small changes with caution.
The faster reference would need another 30.1 ms off the
median for promotion at the current 1299.391 mark. If
that were to come entirely from the second pair, it
would mean close to nine tenths of a percent of that
pair, roughly 440 cycles per visit on a 50k-cycle
schedule. The seven moves might remove part of that
gap. The risk is that a later transfer delays the next
step more than it helps the current one.

## Scope and dependencies

The only changed code is inside TPOW_L4_STAGE_INLINE in
tpow_solver.cu. On a routed cluster, for t in 1, 3, 5,
7, 9, 11, 13 the same elected lane invokes issue_l4
immediately after the matrix commit. This remains before
the next-row acquisition on step thirteen and before the
current warpgroup waits for its tensor result. On the
other steps, including the final pair, issue order is
unchanged. No projection data is moved across the back
edge. The split final step, release of the completed input,
projection weight copy and all sixteen reductions are
unchanged.

The two physical slots have separate ready barriers and
two return generations per slot. The request for t+1
still waits for the returns belonging to t-1. It cannot
overwrite the data of t, and all of the current operands
were requested on the preceding step. The instruction
order within the elected warp is still a single sequence
of requests. Ready phase, return phase, transfer masks,
byte counts and publication targets stay the same.

## Verification

I checked the source against the control, requiring that
removing the predicate and moving the call back exactly
restores the original macro. A host test using the new
predicate and the existing transfer helper traced 4293632
requests across regular and moving schedules for all grid
counts 1 through 32. Exactly 946624 followed the commit.
I checked the original issue sequence, return generation,
weight and input retention and the 13-to-14 handoff. Six
faults in issue, scope and step selection were detected.

A dependency graph adds an edge from the odd commit to
the next request, then from that request to the current
group's return. This replaces the old request-before-matrix
edge. I tested both pairs at one and eight grids. The
eight-grid closing graph has 104045568 vertices and
182626778 edges. It admits a topological ordering with
all credits accounted for. Thirteen injected faults on
the smaller graphs were caught, including a false
dependency from the next copy back to the odd multiply.
The model is a check on the intended dependencies.

The full CUDA 13.4.92 build changed only hidden_pipe_l34
on the four by four cluster. It stayed at 162 registers
and shrank from 3424 to 3384 native instruction slots.
R2UR instructions declined from 127 to 96. This is a
static count. In CUDA 12.8.93 it kept 3144 slots, rose
from 163 to 167 registers and had 114 R2UR instead of
107. In both builds I located the two multicast sites
and optional bias request after eight IGMMA instructions
and before the following dependency wait. Both builds
use zero stack and zero local storage and match the
other 54 bodies byte for byte.

Host validation also passed 73101 admission cases,
eight standard digests, six activation prefixes, three
Rust reference cases and 512 small regression inputs.

## Official result

[Run 50765578348](https://github.com/Layr-Labs/tpow.fast/actions/runs/50765578348)
for submission 7f8f9354-9b35-48e8-a90e-e073b3520764 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17422821075 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/oddcommit.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/oddcommit.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7f8f9354-9b35-48e8-a90e-e073b3520764 --timeout 180m --json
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
| 7f8f9354 | 1253.980 | 75.0662 | 0.3740 | 1448.52 | 354.17 | 66 | 1.95477 |

The warm-ups took 7.165385125 and 7.198357522 seconds.
The five measured calls of 4,194,304 units took
7.224975557, 7.245302142, 7.24417751, 7.220253302, 7.218229298 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The official service rejected 7f8f9354 for speed.
The median dropped by 43.093 TOPS even against the lower
control. It took another 240 ms per call. SM clock rose
45.2 MHz and median power fell 14.9 W against that run.
This is consistent with exposed transfer stalls despite
the reduced instruction count. Keeping the original
early issue is important. Do not apply this scheduling
change on the other layers.
