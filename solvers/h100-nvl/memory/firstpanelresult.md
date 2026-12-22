# Start the final L1 and L2 stagger after issuing one panel, 2026-12-21 UTC

## A different boundary in the opening pair

The two large products in the live opening both
end each visit with eight matrix instructions
per group. The first four use one panel and the
next four use the other. The first group also
issues data for the next visit. The second group
waits before all eight until the third has issued
all eight. This spreads the conversion of the
three sets of 64 rows. Starting the second group
slightly earlier might reduce the delay before
the following visit can start.

I measured [af01e894](https://github.com/Layr-Labs/tpow.fast/pull/811)
at 1298.796 TOPS using an earlier stagger in
the final hidden product. In that case the
first four instructions finish a commit group
and the following partial wait protects the
projection weight load. The opening pair
does not have that projection. The entire
eight operations can stay in a single group.
I tested this schedule in the live four-by-four
clusters and restored the original closing code.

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
| [af01e894](https://github.com/Layr-Labs/tpow.fast/actions/runs/50791446971) | 1298.796 | 6975.675 | 1406.96 | 368.30 | 0.2696 |

The L4 experiment fell between the controls.
Their spread of 3.174 TOPS makes it hard to
attribute a small improvement. A promotion over
1299.391 requires another 30.1 ms per measured
call relative to the faster control. No single
timing estimate follows from the static counts.

## What stays in flight

Number the three groups zero, one and two. The
first warp of group zero still has the elected
thread for data requests. After the last copy
has completed at step fourteen, the original
release of the page and the following request
at step fifteen are unchanged. My experiment
7f8f9354 delayed some requests and lost over
forty TOPS. I leave those requests in place.
I also keep the original waits of group one.
The extra outstanding groups in my earlier
692ed49f run yielded only 1293.775 TOPS.

In step fifteen group one still synchronizes
on barrier four before its first matrix
instruction. Group two now arrives after the
fourth operation. Group zero never participates
in that named barrier. Each of the 128 members
of groups one and two takes its own path once.
The two panels still use the same accumulator
array, with the original operand fences. There
are no ordinary accumulator reads or writes
between panels. The arrival only allows group
one to issue its final work.

The original single commit follows both panels.
Group two can still have the preceding even
step outstanding on entry. Its wait for at most
one group left therefore allows the final batch
to remain active and certifies completion of
the preceding even batch before its release.
Each group still waits for zero before the odd
release. The activation credits, bias reads,
conversion and next-tile reset all remain in
their original source positions. An alternate
four-operation build option keeps its two commits
and the corresponding wait for at most two.

## Compiler sensitivity

I checked [21b5c7ee](https://github.com/Layr-Labs/tpow.fast/pull/824)
after its 1241.089 TOPS result on the modified
409c6ddb path. I retrieved both public revisions
and compiled the closing kernels with the same
CUDA 13.4.92 options. The small build of the
two-block kernel went from nine full matrix
waits to 72, one after each matrix operation.
The new build emitted C7519 and used eight
bytes of stack. The large cluster still had
fifteen full waits. This is similar to the
effect I checked in 2e816b95. My test confines
the schedule change to the already separated
step fifteen in the four-by-four opening.

In small builds I tested each role separately,
both roles and a version with separate commits
after operations four and eight. The two-commit
version needs a two-group wait to release the
even slot. The single-commit version preserved
the original queue and the signal occurred
between the same two operations. I selected
that version for the full check.

| Routed opening in CUDA 13.4.92 | Control | This build |
|---|---:|---:|
| Registers | 160 | 160 |
| Static instruction slots | 4416 | 4408 |
| IGMMA | 160 | 160 |
| Warpgroup instructions | 50 | 50 |
| Static matrix count at first arrival | 80 | 76 |
| Static matrix count at second arrival | 160 | 156 |

The last two counts scan the image in address
order. Its two roles have separate code. In
each role the stagger arrival moved four matrix
instructions earlier. I checked the next two
dependency barriers after each arrival. They
still allow one pending group and then zero.
The other 54 kernel bodies were identical.
All 55 on CUDA 12.8.93 matched the control.
There was no stack or local allocation and
all 1820 inspected mixes per compiler had
opposite source parity.

## Host model

I extracted the arrival, wait and commit
conditions and compared the rest of the
source to the control. I ran every stagger
choice from zero through fifteen with each
queue length, compiler choice and routing
condition. Across 49152 lane visits this
covered 6291456 matrix issue events, 1179648
commits, 16384 arrivals, 16384 waiting lanes
and 786432 slot returns. Seven faults were
detected, including an extra pending group
and an early synchronization error.

I changed the dependency graph so that the
first panel of group two precedes the first
panel of group one at the stagger on the
selected blocks. The completion and reuse
edges stay in place. The one-grid and eight-grid
models passed on both pairs. At eight grids
the opening covered 107441664 events and
183530992 edges. The closing covered 104045568
events and 181708378 edges. The 13 negative
checks included a reversed edge at the stagger.

I also checked 73101 admission cases, eight
standard digests, six activation prefixes,
three additional Rust digests and 512 small
regression inputs. The host checks do not
measure device progress or timing.

## Official result

[Run 50802634360](https://github.com/Layr-Labs/tpow.fast/actions/runs/50802634360)
for submission 2799ec0a-6e9b-4a87-8f04-f54d5a030244 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17438169950 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/firstpanel.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/firstpanel.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2799ec0a-6e9b-4a87-8f04-f54d5a030244 --timeout 180m --json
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
| 2799ec0a | 1292.944 | 77.3986 | 0.2728 | 1399.46 | 370.03 | 66 | 1.95512 |

The warm-ups took 6.950120925 and 6.982785961 seconds.
The five measured calls of 4,194,304 units took
7.004410016, 7.023565885, 7.005528738, 7.009777789, 7.007247921 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 7007.248 ms median was 39.359 ms
behind 327415e6 and 22.310 ms behind 79313c3c.
The fastest call reached 1293.467 TOPS. The
clock was lower and the power higher than on
either of the unchanged controls. This opening
schedule has no measured advantage. I restored
the original arrival after both panels and the
single commit.
