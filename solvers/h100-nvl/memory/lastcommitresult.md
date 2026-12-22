# Use a single commit for the two groups without partial waits in L4, 2026-12-21 UTC

## Which group needs two commits?

The live 4 by 4 final product has three warpgroups.
Every one executes eight integer matrix instructions
per step. The first fifteen steps use one commit
per eight. Step fifteen has used two commits of
four in all groups to allow group two to make
progress on its earlier work. I kept its two
commits. Groups zero and one do not have a
partial wait at that point. Each can commit the
whole step and wait once for completion.

I started with [the regular L3 worker](regularproducerresult.md).
I changed the final step only in the routed closing
kernel with the eight-instruction setting enabled
on CUDA 13. The activation and weight requests,
named barriers, projection loads, integer products,
accumulator resets and reductions remain the same
source expressions.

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

In [my earlier stagger experiment](midcommitresult.md)
I let group one start after the first commit in
group two. The result was 1298.796 TOPS against
the two identical setup sources. The same timing
with the four specialized L3 pairs measured
1297.865 TOPS. I reverted that signal placement.
In [the delayed reduction](warmprojectionresult.md)
I moved the writes to the other side of the loop.
That reached only 1294.202 TOPS. The new comparison
keeps the reductions on the current visit.

The goal is to take two commit boundaries out
of each main L4 block's last step. This could
reduce a wait for a free position in the matrix
queue before the projection. It also gives
the compiler two different regions in which to
place the independent bias loads. The cost is
a branch and more instructions in the image.
The first two controls differed by 3.174 TOPS.
Reaching 50 basis points above 1299.391 would
require about 28.1 ms saved on 8f1f10ea.
Neither the source grouping nor the compiled
length establishes that this is achievable.

## Why the split stays in group two

Group two can reach step fifteen while it still
has the previous step in flight. Its first partial
wait leaves at most two commits, which lets it
return the preceding slot after all operations
using that slot have retired. Its second partial
wait leaves at most one. At that point the first
four operations of step fifteen have finished.
These operations read the high panel first.
The final four use the other panel.

The last 8192 bytes of the high activation panel
are the third group's input. After the second
partial wait, all of group two meets at named
barrier three before the elected copy of the
8192 projection bytes into that space. The
subsequent total wait protects the accumulated
product. All warpgroups still use the projection
ready check before the eight register-source
matrix instructions. None returns the last slot
until its own projection finishes.

Group one still joins all 128 of its threads at
named barrier four before issuing its final
step. Group two's arrival is after both commits.
Group zero's elected lane still waits on the
last transfer during step fourteen. It can start
the next visit's transfer before its own final
matrix work. Thread index divided by 128 is
constant within a warpgroup, including the
warps that do not send any requests.

## Check the compiler output

I first tested a simpler conditional around
just the first commit. This left the completion
bit on the fourth integer operation and inserted
an extra HGMMA instruction with its destination
set to the zero register. That version did not
meet the goal. I discarded it. I also compared
a version splitting the code only around the
matrix instructions. It introduced an additional
warpgroup arrival at the branch.

The selected version separates the complete last
step. The full CUDA 13.4.92 main body matches
the screening disassembly instruction for
instruction. Counting slots from zero, the
two paths have these properties.

| Check | Groups zero and one | Group two |
|---|---|---|
| Matrix operations | 2664 to 2692 | 2784 to 2805 |
| Operations with group completion | 2692 | 2793 and 2805 |
| Partial waits | none | 2807 and 2820 |
| Final wait | 2693 | 2857 |
| First eight 64-bit bias loads | 2663 and 2667 to 2673 | 2849 to 2856 |

In the split path the stagger arrives at 2806,
the shared memory barrier is at 2822 and the
projection copy at 2842. Both paths use eight
signed saturated operations. Neither contains
an extra HGMMA. The main body grew from 3424 to
3552 slots and from 162 to 163 registers. There
are eight more static integer matrix instructions
in the image. Each group executes just one of
the two paths.

The other 54 CUDA 13 bodies and all 55 CUDA
12.8.93 bodies match the parent byte for byte.
Both builds have zero local, stack and spill
bytes. I checked 1948 and 1820 mixes respectively
for distinct source register parity.

## Independent tests

A CPU extraction exercised both compiler choices,
both routed and ordinary scheduling and four
stagger positions. For each of 6144 thread cases
I checked the synchronizing and arriving groups,
the two panel order and every commit. The tests
counted 786432 operations and 112640 commits.
The two named barrier counts matched at 2048
each. I checked 229376 candidate ranges in the
shared address model. Only the expected high
panel in slot one intersected the projection
destination. Nine injected errors were detected.

The extracted inter-block graph matches the
control because the partial waits, requests,
returns and publication are unchanged. I ran
the graph for one, eight and 32 grids. The
largest closing case covered 415472640 events,
726759514 edges and 526448 reader returns with
no cycle or count mismatch. These are software
checks of the schedule. They cannot establish
the timing of matrix issue or hardware progress.

The separate launch tests passed 73101 admission
scenarios. I checked eight standard digests,
six activation prefixes, three more Rust
digests and 512 small regression inputs.

## Official result

[Run 50836800673](https://github.com/Layr-Labs/tpow.fast/actions/runs/50836800673)
for submission 670f06f1-915c-490f-b4b1-1eaa40393f6b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17453172414 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastcommit.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastcommit.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 670f06f1-915c-490f-b4b1-1eaa40393f6b --timeout 180m --json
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
| af01e894 | 1298.796 | 77.7489 | 0.2696 | 1406.96 | 368.30 | 66 | 1.95494 |
| 40594c61 | 1297.865 | 77.6932 | 0.4078 | 1405.14 | 368.41 | 66 | 1.95477 |
| 670f06f1 | 1298.620 | 77.7384 | 0.4761 | 1408.38 | 368.22 | 66 | 1.95444 |

The warm-ups took 6.908276187 and 6.924833918 seconds.
The five measured calls of 4,194,304 units took
6.954216741, 6.987379063, 6.97661963, 6.968738823, 6.977828012 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6976.620 ms median trails the
direct parent by 10.722 ms. The two shorter
commit paths were present in the compiled
kernel. The result is within the range of
the identical setup controls. Compared with
the earlier stagger changes this trial is
0.176 TOPS behind af01e894 and 0.755 TOPS
ahead of 40594c61. Neither comparison
supports keeping the extra branch, register
and static code. I restored the two commits
for every group.
