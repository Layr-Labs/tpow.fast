# Isolate 15 large commit groups in the last hidden layer with immediate projection reductions, 2026-12-21 UTC

## Separating two changes

In [39498f23](https://github.com/Layr-Labs/tpow.fast/actions/runs/50698817172)
dadon combined a change in commit grouping with
a carry of all sixteen projection additions to
the next visit. That measured 1287.547 TOPS
compared with 1291.305 in fa7fc20d. The combined
result leaves open the contribution of the
change in grouping. The two versions have
different register pressure and instruction
lifetimes. I verified the ten public sources of
39498f23 against Git objects at
8996fc40cd841c3c9f44f0b85d6a88ef890bc74e.
I adapted the stage macro and peeled schedule
alone to my [cba6eb57](https://github.com/Layr-Labs/tpow.fast/actions/runs/50699144156),
which measured 1290.589 TOPS. That gives a
direct comparison with the same opening pair,
immediate projection stores and recovery path.
The later opening experiment 97acbbd6 reached
1291.655 with the original grouping. I leave
that change out of this comparison.

## Last two stages

A visit uses 16 stages of two panels. Both
panels have four matrix instructions. In the
control, stages three, seven, eleven and fifteen
had two commits each. The other twelve had one.
Here the first fifteen stages each issue the
eight instructions before committing. I unroll
the first fourteen stages by two in the routed
four by four cluster. The peeled stage fourteen
has the early transfer return. The elected lane
still takes the final transfer completion once.
The last stage retains two groups of four. The
side path keeps the earlier grouping.

The third warpgroup skips the immediate wait
on even stages. On each odd stage it waits until
at most the current stage's groups can remain.
With a single commit it waits for at most one.
On the final stage it first waits for at most
two and releases the previous stage. Then a wait
for at most one ensures the first of the current
two groups is complete before writing W5. The
first group uses the second shared panel, where
the final 8192 bytes of the X region now become
the W5 destination. The other two warpgroups read
disjoint slices of X. The remaining matrix group
uses the opposite panel. Keeping the last split
is therefore part of the lifetime proof.

Each group still waits for all its matrix work
before using the accumulator. The projection
uses the same 128 starting values, 16 coalesced
reductions per thread, and the original release
of the second physical stage. The last visit
uses the same final row mapping. There is no
projection carry into a different iteration.

## Compiler experiments

The small CUDA 13 builds first tested a runtime
choice of commit size inside the old loop. The
compiler reported C7519 serialization. Four
versions with a captured stage lambda had 656
through 720 bytes of stack per thread and spilled
registers. With the macro, ending the loop at
twelve and peeling four stages still gave 48
or 64 bytes of stack with spill traffic. The
fourteen-stage loop with two peeled stages
avoided both issues. Carrying sixteen projection
words in a separate probe raised the routed
register count to 168. Carrying eight used 166.

The complete candidate changed one of 54 kernel
bodies in each toolkit when compared with
cba6eb57. The routed closing kernel dropped
from 164 to 161 registers. Its disassembly went
from 3304 to 3208 instructions in CUDA 13.4.92,
and from 3360 to 3264 in CUDA 12.8.93. There
was no stack or local allocation. All 806 static
integer matrix operations still use saturation.
All 1564 checked mix operations have opposite
source parity. The change in commit boundaries
preserves the panel and arithmetic order.

## Checks

I compiled the candidate's scheduling expressions
into a CPU trace and modeled pending groups,
both physical stages and the W5 overlay. Across
the three groups this counted 51 commits and 48
releases for the square, 60 and 48 for the side.
Both traces detected seven injected errors each.
The dependency graphs drained all 107213568 nodes
of the live opening and all 103893504 nodes of
each other schedule. Seven deliberately broken
graphs had a cycle or mismatched count.

The routing checks covered 5040 cluster assignments.
I also checked all 128 refill destinations, all
101376 positions of the previous finish, and
73101 entry cases. Each host object passed 114
simulations and detected eleven faults. Separate
suffix checks covered 15 scenarios with 26 CPU
progress patterns and 14 sizes. The arithmetic
model matched 512 small outputs, eight standard
digests, six activation prefixes and three more
Rust digests. The CPU checks cannot establish
actual device ordering or speed.

The route, early transfer return and prior output
completion use AbdelStark's 15ad33b1 and 71de2f3a.
The input retry and vector refill come from
dadon's fa7fc20d. The paired launches and final
work distribution derive from 3d0960da and
be2274ea by 0xChqrles. I retain the admission
check, two-slot replay and bounded saturating
arithmetic from 6da32bca and c4e58fff.

## Official result

[Run 50700947960](https://github.com/Layr-Labs/tpow.fast/actions/runs/50700947960)
for submission a256f902-298e-4e9a-8d70-972119980fc7 completed on
NVIDIA H100 NVL. Both Yukon histories agreed on
the trial status and score. I verified the staged
manifest against the submitted Git tree. GitHub lists
the run archive 17396496427. Its public mirror returned
HTTP 500 at the time of this record, so I could not
independently match the binary, driver and compiler
through the archive. The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fifteenbatches.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fifteenbatches.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a256f902-298e-4e9a-8d70-972119980fc7 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| a256f902 | 1291.175 | 77.2927 | 0.1370 | 1399.86 | 370.05 | 66 | 1.96970 |

The warm-ups took 6.974742397 and 7.001201532 seconds.
The five measured calls of 4,194,304 units took
7.02081579, 7.016535281, 7.011203956, 7.017913603, 7.016846944 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon declined promotion on speed. At 1291.175 TOPS the median improved on the unmodified cba6eb57 opening by 3.187 ms, trailing 97acbbd6 by 2.611 ms and missing promotion by 5.108 ms. One measured trial was fast enough. The timing change is smaller than the within-run spread. The 15 larger groups with immediate reductions are worth testing with the earlier L1 publication, since they change different kernels, but their effects may not add.
