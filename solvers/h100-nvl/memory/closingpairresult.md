# Let L4 start its second group earlier alongside the separate L3 pair loop, 2026-12-21 UTC

## Which group finishes last?

The [separate L3 pair loop](regularproducerresult.md) in
[PR 826](https://github.com/Layr-Labs/tpow.fast/pull/826)
reached 1300.619 TOPS. That result puts its median
28.11 ms away from promotion over 1299.391. The
run was close to one of the two measurements of
the original code. Its SM frequency was also the
highest of the four measurements below. A gain of
0.372 TOPS over the faster control is too small to
establish a benefit from the loop on its own.

The profile in e0037b79 on an earlier solver
recorded 85.052 ms of work for the pairs producing
columns fourteen and fifteen. L4 took 84.291 ms
before waiting. If less time in the L3 loop moves
the constraint to L4, the four square L4 clusters
may now have a larger effect on completion time.
This is the reason to try the [earlier signal](midcommitresult.md)
from [PR 811](https://github.com/Layr-Labs/tpow.fast/pull/811)
on top of the new side loop. Both schedules
already have isolated measurements. Here only
the L4 issue signal changes from PR 826.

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
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |

The first two rows have identical solver sources.
The next two use those sources with one edited
kernel each on the ranked compiler. The difference
between the first two is 17.049 ms per trial.
I would need repeated measurements or profiling
to resolve effects smaller than that reliably.

## How the groups interact

The twelve blocks in six two-block clusters use
one immutable role per pair. Roles zero through
three produce two adjoining L3 columns each.
They follow one fixed row within each visit. The
other two pairs work on the supplemental rows.
One produces L3, the other consumes it for L4.
The split in PR 826 restricts the expanded loop
and rolling descriptors to the four regular pairs.
This retains the bias selection for the changing
columns of both supplemental roles.

All regular producers still publish completion
of the previous visit during step two. The next
four-row strip enters the same two-slot ring.
All 64 consumers still wait for all producers.
Every regular L4 block executes the final step
in two batches of four. I retained the original
order of panel addresses. The first four use
the second physical panel in slot one.

Warpgroup zero still issues the stage requests.
Group one still stops at named barrier four with
128 threads before the final step. Group two
now contributes the other 128 arrivals just
after committing the first four operations.
The nonblocking signal after the loop is
disabled for these blocks. The new timing only
applies to the square routed path under CUDA
13 or later with stagger step fifteen. The
other schedules keep their original signal.

Group two still has to wait for its preceding
even batch before returning that slot. It
then waits until at most one batch remains
and synchronizes all 128 members before a
thread starts the projection transfer. Those
8192 bytes replace the final 64 activation
rows of the second panel. Only group two
reads these rows. Group one reads the middle
64 and cannot conflict with that write even
if it issues the two panels later. The last
matrix wait and the empty-slot returns after
projection are unchanged.

## Guarding against compiler regressions

I inspected the compiler output for two poor
results with changes to the small clusters. The first,
2e816b95, combined an earlier arrival with a
different projection address. The second,
21b5c7ee, started from the 409c6ddb bias and
refill experiment. It scored 1241.089 TOPS.
In small CUDA 13.4.92 compilations both had
C7519 and 72 full waits for 72 matrix
instructions in the affected side body. Their
respective controls had nine full waits there.
Restricting the change to regular L4 avoids
changing either small cluster schedule.

I checked the full native builds by symbol,
resource usage and all encoded instructions.
I first compared both prior compilations with
the common control and required their changed
symbol sets to be disjoint. I then required the
new body at each changed symbol to match the
corresponding earlier one byte for byte.

| CUDA 13.4.92 body | Registers | Slots | Exact match |
|---|---:|---:|---|
| Closing two-block clusters | 160 | 5032 | 8f1f10ea |
| Closing square clusters | 162 | 3424 | af01e894 |
| All other 53 bodies | | | Both |

Relative to PR 826, fifteen instruction slots
changed. The arrival moves from slot 2685 to
2674. The wait for the preceding even step
stays at 2686. The L3 branch of that square
kernel keeps its timing instructions. I also
checked all 55 CUDA 12.8.93 bodies against
both controls and both earlier builds. Each
matched. Both compilers report zero stack and
local storage. The inspected mix instructions
all have opposite input register parity, 1948
on CUDA 13 and 1820 on CUDA 12.

## Independent host checks

Against PR 826 I extracted the stagger, commits
and address ranges. The model checked 6144 lane
cases, 786432 matrix operations, 113664 commits,
2048 waiting and 2048 arriving lanes and 229376
aligned vector ranges. Six injected errors failed.

Against PR 811 I extracted the role dispatch,
metadata, visit bounds, loop and descriptor
steps. I checked 8640 block assignments over
all 720 role permutations and 21569536 L3
stages for bundles of one through 32 grids.
The descriptor check covered 183840 pairs.
All ten deliberate errors were detected.

I placed the new ordering edge between the
first panels of groups two and one in the
dependency model. Both pairs passed the one-
and eight-grid tests with no mismatches or
cycles. The larger closing graph had 104045568
events and 181708378 edges. The 13 negative
checks included a reversed ordering edge.
All 73101 admission scenarios, eight standard
digests, six activation prefixes, three more
Rust digests and 512 small regression inputs
passed. The models check addressing and order.
Runtime overlap and device behavior still
require an official measurement.

## Official result

[Run 50803736889](https://github.com/Layr-Labs/tpow.fast/actions/runs/50803736889)
for submission 40594c61-456b-4f2d-9207-4e0c03058072 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17440040127 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/closingpair.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/closingpair.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 40594c61-456b-4f2d-9207-4e0c03058072 --timeout 180m --json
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
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| 40594c61 | 1297.865 | 77.6932 | 0.4078 | 1405.14 | 368.41 | 66 | 1.95477 |

The warm-ups took 6.93666061 and 6.964006807 seconds.
The five measured calls of 4,194,304 units took
6.9785006450000004, 7.006350418, 6.977791796, 6.981054604, 6.980674591 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted the earlier stagger. This combination
took 6980.675 ms, 14.777 ms longer than 8f1f10ea
and 5.000 ms longer than af01e894. All five
calls were slower than the median of 8f1f10ea.
The median clock fell 7.50 MHz relative to
8f1f10ea. The result falls between the two
controls and gives no evidence that the earlier
stagger and the shorter producer loop improve
each other. Retain the separate L3 pairs for
independent studies and restore the original
stagger after both L4 commits.
