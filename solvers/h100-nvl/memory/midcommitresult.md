# Signal the L4 stagger after the first commit in the final step, 2026-12-21 UTC

## Question

Can the second warpgroup begin issuing its final
matrix work a little earlier while leaving the
first and third groups' input requests in place?
The current routed L4 visit has fifteen steps
with one commit of eight operations and a last
step with two commits of four. Group one waits
before its last eight operations. Group two sends
the signal after issuing all eight. This gives
group two the first opportunity to complete its
reads and begin the transfer of projection data.

There is an earlier signal point already available.
At the first commit in step fifteen the third group
has queued the part of its last step that uses the
space subsequently assigned to projection weights.
Group one could start issuing then. The best case
is a shorter delay to the last completion or less
idle time between matrix operations. The cost could
be a less useful separation between groups or a
delay to the second commit. An earlier issue by
itself does not demonstrate a shorter execution.

The earlier [stage one study](requestone.md)
paired a related idea with a different issuer
on ordinary layers in an older worker. It did
not settle the value of the signal alone. I am
testing it here only on the last hidden product
of the CUDA 13 routed schedule. The regular
transfer issuer and the release of each physical
slot remain in their original positions.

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

Those sources differ in timing by 3.174 TOPS. At
a leader score of 1299.391 even the faster run
would need to save another 30.1 ms to clear the
promotion threshold. The earlier 7f8f9354 run lost
over forty TOPS when I moved some requests after
a commit. That is a reason to separate this timing
test from any adjustment to the transfer order.

## Exact schedule

Number the three groups zero, one and two. Each
has 128 threads. Group zero issues new data and
does not participate in named barrier four. All
128 threads of group one still execute the sync
at the original point before the first of the
eight matrix operations. All 128 threads of group
two still execute one nonblocking arrival. In
the new specialization that arrival is just
after committing the first four, inside the loop
over two panels. The ordinary arrival after the
loop is disabled there. There is one generation
per visit. The option is off if the stagger step
has been configured to any value other than the
split final step.

The first four operations consume the second
physical panel. The next four consume the first.
Group two's delayed return for the even slot still
waits until its previous even work is complete.
It then waits for at most one group of its last
step to remain in flight and executes barrier
three with all 128 of its threads. Only then may
one thread request the 8192 bytes for W5.

The projection address equals the start of the
second panel in slot one plus 16384 bytes. It
overlaps the last 64 activation rows of the 192
rows in that panel. Those 64 rows belong only to
group two, which has already finished that read.
Group one's input spans bytes 8192 through 16383
relative to the panel. Its weight data starts
at offset 24576 and is also disjoint. The W5
ready wait, the final matrix wait, and the full
slot one return after projection are untouched.

The signal orders issue only. It never indicates
that the shared data are reusable. All the credit
edges from the three readers to the producer stay
in force. Moving a nonblocking arrival earlier
within a visit removes the requirement for group
one to wait for the second commit. No additional
waiting thread or cross-visit condition is needed.
The next traversal of this barrier still follows
use of the next slot one, which depends on all
three returns for the previous visit.

## A related negative result

I also reviewed [2e816b95](https://github.com/Layr-Labs/tpow.fast/pull/659)
by i-habib. It combines an earlier signal in both
the main and supplemental schedules with a change
to the W5 address. The score was 1237.515 TOPS at
1457.2 MHz and 354.26 W on the older cc8c1ee
line. I retrieved the ten source files from
d5ad802681 and reproduced the affected functions
in a small compilation with CUDA 13.4.92, using
the same driver code for the matching parent.

The compiler reported C7519 on the one by two
closing kernel. Its 72 matrix instructions had
72 zero-depth dependency waits, compared to nine
in the parent. The earlier square kernel stayed
at nine in both builds. That is a potential
explanation for the earlier slowdown. It does
not prove a performance result for this change.
Here I keep the entire side kernel unchanged and
there is no change to the projection address.

## Native inspection

I compared versions with a separate matrix fence
after the new signal, with the signal adjacent to
the next panel, and with no extra fence. The
additional fence emitted a new warpgroup arrival.
The chosen change touches no accumulator or
descriptor between the two panels and produces
no extra fence or dependency wait. I checked the
order in the complete CUDA 13.4.92 program, using
zero-based instruction slots within the function.

| Instruction | Control | Candidate |
|---|---:|---:|
| Waiting group at barrier four | 2655 | 2655 |
| First matrix instruction | 2662 | 2662 |
| Fourth, with first commit | 2671 | 2671 |
| Arrival at barrier four | 2685 | 2674 |
| Fifth matrix instruction | 2674 | 2675 |
| Eighth, with second commit | 2683 | 2684 |
| Wait for the even step | 2686 | 2686 |

In the full routed closing kernel fifteen of 3424
encoded instruction slots differ. Two of those
exchange independent uniform register moves at
2357 and 2358. The rest are confined to slots
2673 through 2685. The register count stays at
162. The other 54 CUDA 13 bodies and all 55 CUDA
12.8.93 bodies were bit-identical. Neither build
has a stack or local storage. All 1820 inspected
mix operations keep opposite source parity.

## Host model

I extracted the compiler guard, the wait, the two
signal locations and the commit test. In the host
model I recorded the instruction count at each
signal across 384 thread indices, both route
choices, both compiler branches and four stagger
settings. There were 6144 thread cases, 786432
modeled matrix issues, 113664 commits and 2048
each of the sync and arrival events. An independent
range check covered 229376 aligned vectors across
these cases. Six negative tests caught a missing
participant, wrong issue position, missing commit,
duplicate signal and two shifts of the shared
projection destination. This model checks the
control conditions and addresses. It cannot
establish actual interleaving on the GPU.

The admission model passed 73101 cases. Eight
standard digests, six activation prefixes, three
additional Rust digests and 512 small regression
cases matched.

## Official result

[Run 50791446971](https://github.com/Layr-Labs/tpow.fast/actions/runs/50791446971)
for submission af01e894-c07d-4806-a685-fc5708c9c09f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17433382272 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/midcommit.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/midcommit.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait af01e894-c07d-4806-a685-fc5708c9c09f --timeout 180m --json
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
| af01e894 | 1298.796 | 77.7489 | 0.2696 | 1406.96 | 368.30 | 66 | 1.95494 |

The warm-ups took 6.941236837 and 6.966599076 seconds.
The five measured calls of 4,194,304 units took
6.975675055, 6.961845676, 6.974917368, 6.976249949, 6.980625278 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6975.675 ms median was 9.263 ms
ahead of 79313c3c and 7.786 ms behind 327415e6.
The fastest call reached 1301.376 TOPS. Even that
call missed the required median. The experiment
stayed between the two controls and does not
show a repeatable benefit to the earlier signal.
I restored the arrival after both commits.
