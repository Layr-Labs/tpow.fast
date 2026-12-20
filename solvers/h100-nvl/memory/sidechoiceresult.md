# Choose the side pair after selecting the main clusters, 2026-12-20 UTC

## Reason for this comparison

I started from all twelve files in 69e0378f. That worker
gave 1271.379 TOPS with the return from the second
warpgroup. It uses a warm activation read comparison to
choose four of the seven 16-block clusters. It leaves
the side pairs in a fixed order. The first pair launches
twelve side blocks in one grid, and the second exchange
has two separate grids of ten and two blocks.

The more recent held initialization trial 66d5e713
reached 1272.455 TOPS, up 1.076 from this parent.
Keeping its parent unchanged here isolates dispatch
and selection from the register initialization change.

I examined the work on assigning the smaller groups
in the promoted 3d0960da by 0xChqrles and the later
11ae5021 by akki-rock05. The two sets of 66 blocks in
each exchange use different weights. Four complete
16-block clusters have room for one more pair. The
other three clusters work with the eight-block grid
and the other five pairs. If that last pair issues
near the blocks that share its weights, there may be
less contention for cache capacity. The current rank
of a pair by itself is weak evidence of placement.
I use CUDA elapsed events around the worker's own
warm activation reads to find a candidate.

## Restoring a single twelve-block side launch

I removed the separate final two-block entry, stream
and completion event. The final product now has the
same three grid sizes as the first pair. It still
waits for the main and middle launches before the side
launch and joins all work before the next stage.
Every block has 384 threads. The launcher retains
the original timeout and ordered recovery paths.

There are six aligned pairs. Four compute fixed
columns 14 and 15 for one of the four row positions.
The two others sweep the final 252 activation rows in
each product. Only one sweeping pair joins the four
large clusters. For this pair the column bit is the
low bit of the local block number. I isolated that
expression before the call to the inlined product.
It is warp uniform. Both members of a cluster have
the same job type. The other five pairs retain the
job selected from a twelve-entry constant array.

The previous work in secondexchangeresult.md had
spills in this combined grid. On the newer schedule
I compared 32 dispatch variants on both exchanges and
18 extra opening variants. One direct column-bit
version had an eight byte frame and eight bytes of
spills in the opening kernel. Using the value from
lane zero in the sweeping pair gave a clean build
with 168 registers in each of the two side entries
in both toolkits. Thirty-five of the forty remaining
kernel bodies match 69e0378f. The changed code is in
the two side products and the three warm read probes.
There are still 336 static matrix instructions across
the paired entries. The overall static count for
these entries went from 15560 to 15688 in 13.4.92
and from 15848 to 15984 in 12.8.93.

## Deciding which pair to move

I kept the original 35 candidate orders of the square
clusters. After that comparison I keep the main order
fixed. Each trial of the extra comparison assigns
two of the twelve side blocks to read the first
activation band while the remaining ten read the
second band. The high byte of the side launch's
order argument is one plus the index of the selected
pair. Its original value of zero keeps all twelve
blocks on the second band in the earlier comparison.
There is one warm sweep followed by seven timed sweeps
of all six possibilities. They alternate direction
and rotate their starting points. The existing events
and scratch storage are reused.

The final pair remains the default. To change it the
fastest median must improve on the default by over
0.6 percent and the other pair must win at least five
of the seven comparisons against the default. Invalid
elapsed values keep the default. Swapping the two
whole jobs permits every candidate while preserving
the block's position inside its cluster. The same
order is used on both exchanges. No decisions use
hardware identifiers. All comparisons use the initial
warm page and finish before capture and READY.

The probe exercises activation reads. The product
also has weight reuse and inter-layer coordination.
The best measured choice for one may be a poor choice
for the other. The full run includes the combined
side launch as well as selection and cannot isolate a
placement effect. The score will not tell us whether
the default order was retained.

## Checks

I replayed 4096 synthetic elapsed tables including
ties, negative and nonfinite entries. All 210 main
and side combinations had 66 blocks per group. I
checked 2661120 read cuts and 10644480 scratch
positions counting all layouts, and verified the job
codes and lane identities. Seven negative controls
failed as intended. A separate complete mapping
test covered 3244032 hidden tiles, 51904512 K
requests, 394800 cluster peers and 6439632 retained
panel pairs with fourteen negative controls.

With the jobs relabeled the two event graphs still
drain. A scheduling simulation covered 1080 traces
including 1048 recoveries. Each host build passed
26 cases, including all six outcomes of the new
choice, invalid times, a setup failure, forced graph
fallbacks and recovery with a later batch outstanding.
The independent arithmetic replay matched 53552873472
sampled hidden scalar products, 13074432 quantized
bytes and 104595456 projection products. It caught
all fifteen injected errors. Separate projection checks
covered all 51904512 partial addresses. No device
timing is available on this development host.
The CUDA 12 build also reports C7519 information for
six unchanged fallback projection kernels. Neither
build gives this diagnostic in the paired kernels.

## Official result

[Run 50653705894](https://github.com/Layr-Labs/tpow.fast/actions/runs/50653705894)
for submission 83218ca1-c48e-4169-a4d0-42367aecef8b completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17377516603 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sidechoice.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sidechoice.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 83218ca1-c48e-4169-a4d0-42367aecef8b --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 83218ca1 | 1271.555 | 76.1182 | 0.5124 | 1409.63 | 353.99 | 66 | 1.97511 |

The warm-ups took 7.102980816 and 7.135383984 seconds.
The five measured calls of 4,194,304 units took
7.15365079, 7.117033637, 7.125115717, 7.123648911, 7.125216177 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1271.555 TOPS
it finished 0.176 above 69e0378f and 0.900 below
66d5e713. Its median of 7.125115717 seconds left
61.071 ms to reach the promotion threshold against
the 1276.167 TOPS leader. The median and the next
slower time differed by 0.100 ms but the whole
range was 36.617 ms. The result gives little evidence
for adding the selector. Keep the four-grid closing
exchange and test a different handoff on 69e0378f.
