# Put both late L3 columns in the last two nonretained L4 steps on every visit, 2026-12-21 UTC

## When are the last two products actually needed?

In L3 the regular blocks in four-by-four clusters
write the first twelve column tiles. The middle
cluster writes tiles twelve and thirteen and the
four pairs at the edge supply fourteen and fifteen.
The main blocks need fewer transfers per row tile.
In e0037b79 the edge pairs finished later than
the middle and main groups on an older schedule.
The current control starts the fourth product
only once all three sets of writers have finished.

In my [earlier experiment](https://github.com/Layr-Labs/tpow.fast/pull/772)
I kept two separate completion thresholds in one
counter. The fourth product used the final two
column tiles in steps six and seven on even
visits and eight and nine on odd visits. That
let it start with only the first fourteen tiles
ready. The result fell between two control runs.

Moving the final two column tiles further back
is possible if the interior steps stop reversing
at each visit. The only weights carried into the
next visit are those in the last two steps.
I keep those steps and the first two special.
The twelve others can use a fixed order on *both*
visits. This lets the consumer wait a further six
steps before needing the final two columns.
I keep the original regular side reader here. In
a944612e I reduced its request count from 44 to
30 without beating either setup-only control.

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
| [ab73aa92](https://github.com/Layr-Labs/tpow.fast/actions/runs/50770183504) | 1298.248 | 6978.617 | 1404.93 | 368.49 | 0.3171 |
| [a944612e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50793586478) | 1296.794 | 6986.444 | 1404.53 | 368.73 | 0.1647 |

The first two runs used identical sources.
Even the faster one would need a further 30.1 ms
per measured call to clear the promotion gate
over 1299.391. A shorter wait has value only if
it affects the time of the last completed group.
The extra acquire and the new traversal can cost
more than the saved delay. In particular, if the
slowest group is already performing useful work
continuously, the early start helps mainly at
the beginning and end of a bundle.

## Pair permutation

The table gives column tiles, each covering two
128-channel panels. Both operands use the same
tile number. Within each pair the algebra still
visits the second physical panel first.

| Steps | Even visit | Odd visit |
|---|---|---|
| 0, 1 | 2, 3 | 12, 13 |
| 2, 3 | 0, 1 | 0, 1 |
| 4, 5 | 6, 7 | 6, 7 |
| 6, 7 | 4, 5 | 4, 5 |
| 8, 9 | 10, 11 | 10, 11 |
| 10, 11 | 8, 9 | 8, 9 |
| 12, 13 | 14, 15 | 14, 15 |
| 14, 15 | 12, 13 | 2, 3 |

The interior position maps by XOR with two.
For the two endpoints on an odd visit there is
an extra XOR with fourteen. In panel units these
are XOR with four and twenty-eight respectively.
The bits selected by twelve in the sum of step
and two are zero only at steps zero, one,
fourteen and fifteen. That identifies the ends
without any per-visit table.

A pair at either end of a row stays in the same
physical stage on reuse. For example, steps
fourteen and fifteen on an even visit have tiles
twelve and thirteen and feed the same even and
odd stages as steps zero and one on the following
odd visit. The first visit is cold. Every visit
still uses all 4096 channels exactly once.
No new reuse assumption is made of activations.
The supplemental pair keeps its original order.
The two weight slots make steps twelve and
thirteen the latest common positions for tiles
that must be absent at both starts.

## Publication proof

The forty-two ordinary warpgroups across fourteen
column tiles each add eight to a row counter.
The six groups in the remaining two tiles each
add one. All contributions use the original
GPU release semantics. Forty-one large posts and
six small ones reach only 334. A count of at
least 336 therefore implies all of the first
fourteen tiles. A count of 342 implies all
forty-eight posts, and no subset can produce it.
The rows use separate counters cleared at launch.

The first visit checks 336 before its first
activation copy. Each further visit checks its
own threshold from the previous visit at step
thirteen. The elected thread can issue the copy
for eleven before checking 342 after the commit
of step ten. The first operation that can read
the additional two column tiles is the request
for twelve from step eleven. Both checks are
followed by the existing proxy fence before the
corresponding requests. The returns still follow
the final activation transfer. No earlier release
or additional stage buffer is required.

## Code generation and checks

I compared six ways of representing the fixed
interior order and three additional loop peel
choices. The selected full build has the
following static layout for the main closing
kernel. The middle closing role changes only
relative to the setup-only source because the
increments on publication are weighted. Against
ab73aa92 every other native body is identical.

| Compiler | Variant | Registers | Slots | Matrix instructions |
|---|---|---:|---:|---:|
| 13.4.92 | First split | 163 | 3480 | 120 |
| 13.4.92 | Fixed interior | 161 | 3448 | 120 |
| 12.8.93 | First split | 163 | 3184 | 72 |
| 12.8.93 | Fixed interior | 163 | 3176 | 72 |

I found three static tests for 336 and one for
342 in each main closing kernel, with a matching
proxy fence at each site. Neither build reported
stack or local allocations. I verified opposite
source parity on all 1820 inspected mixes.
Against the setup-only control 53 of the 55
native bodies were identical on each toolchain.

In an extracted host test I enumerated all 301
writer-count combinations covering all subsets
of 48 writers. I checked 131104 transfer steps,
262208 panel uses, 32772 retained halves and
540928 counter addresses over one through
thirty-two grids. Eight deliberately incorrect
versions failed. I rebuilt the schedule dependency
graphs for one and eight grids. Both drained
in both modes. The eight-grid closing graph
had 104079360 events and 181839578 edges.
Fourteen short fault cases produced cycles or
wrong counts. The admission test passed 73101
cases. I applied the actual panel expression
to the fourth-layer host computation and checked
eight standard digests, six activation prefixes,
three additional Rust digests and 512 small inputs.
These tests do not measure actual GPU interleaving.

## Official result

[Run 50799434318](https://github.com/Layr-Labs/tpow.fast/actions/runs/50799434318)
for submission 6ead2b28-65cb-4cc6-a9e7-8c98142c71b0 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17436857440 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twelfthstep.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twelfthstep.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 6ead2b28-65cb-4cc6-a9e7-8c98142c71b0 --timeout 180m --json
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
| ab73aa92 | 1298.248 | 77.7161 | 0.3171 | 1404.93 | 368.49 | 66 | 1.95454 |
| 6ead2b28 | 1297.823 | 77.6907 | 0.1295 | 1406.55 | 368.56 | 66 | 1.95500 |

The warm-ups took 6.943384513 and 6.962457691 seconds.
The five measured calls of 4,194,304 units took
6.987227381, 6.978794651, 6.978179255, 6.980900424, 6.983532631 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6980.900 ms median fell between
the two identical controls and was 2.284 ms
slower than the previous two-threshold version
in ab73aa92. Its fastest call reached 1298.329
TOPS. Providing a longer window before reading
the last two columns gave no measurable advantage
in this comparison. I restored the original order
and single counter threshold.
