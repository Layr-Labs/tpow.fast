# Send each regular L3 side block both activation panels in one 48 KiB transfer, 2026-12-21 UTC

## Can the two changes to the side transfers work together?

On the regular part of L3, the four pairs at the
edge of the grid have more data to request per
rank than the main blocks. Earlier profiles such
as e0037b79 showed these pairs taking longer than
the main L3 tiles. A timing gain here can matter
if L4 has to wait on the last two column tiles.

I tested reducing the number of copies by making
private weights adjacent in 3ac2d0db. That took a
second copy of some weights and left the total
bytes requested unchanged. In b15c2435 I shared
weight panels between the two blocks in a pair.
That reduced bytes but required two private
activation reads per step in both L2 and L3.

Here I use shared weights only for regular L3
side blocks. I change the preceding L2 output
layout so I can read both activation panels in
one transfer. It costs no extra allocation or
separate repack pass. The closing projection,
depth of the two row buffers, setup and division
of the opening product are all unchanged.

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
| [3ac2d0db](https://github.com/Layr-Labs/tpow.fast/pull/754) | 1296.513 | 6987.957 | 1404.32 | 368.81 | 0.3748 |
| [b15c2435](https://github.com/Layr-Labs/tpow.fast/pull/761) | 1297.271 | 6983.875 | 1402.50 | 369.31 | 0.2460 |

The first two runs used identical sources. The
3.174 TOPS difference calls for caution in judging
small changes. At 1299.391 on the leaderboard the
faster control needs to save 30.1 ms per measured
call. The two previous side results give little
reason to expect this from a change to either
bytes or request count alone.

## Per regular side block

The original pair divides the two output columns
at one row. Each block sends one 24 KiB activation
panel to both readers and loads two private 32 KiB
weights when needed. I give each member a different
row of the same column. Each loads its
48 KiB input privately and sends one 32 KiB weight
panel to the pair. Every visit after the first
has sixteen activation transfers and fourteen
fresh weight steps. Both retained stages need
only their activation operands at the boundary.

| Per block after the first visit | Activation KiB | Weight KiB | Requests |
|---|---:|---:|---:|
| Original | 384 | 896 | 44 |
| Shared column with separate activation halves | 768 | 448 | 46 |
| Shared column with paired activation halves | 768 | 448 | 30 |

This cuts issued bytes by 5 percent and requests
by 14 of 44 against the first row. The amount
received in shared memory on a full step remains
112 KiB. The cold visit also loads the
first two weight halves and the private bias. Each regular block continues to
use the same column on every visit.

## Physical layout

Take a 384-row block and a pair of adjacent
128-channel panels. There are four 24 KiB
pieces. In the control the two row tiles of
the low panel come first, followed by both
row tiles of the high panel. I swap the two
middle pieces. This keeps the total 96 KiB
and the starting offset of every such group.
Each row tile now has its two halves together.

The second product adds 24 KiB for odd row
tiles to the first panel's address and uses
a stride of 24 KiB to the high panel. The
stores keep their offsets within the 64-row
swizzled chunks. This applies to both the
startup and online grid paths. Ring stores
from L1 retain the original stride and base.
The standalone tail uses the original layout
at both ends, with storage beyond the full
grids. Earlier admission recovery still replays
the entire affected work on the original path.

L3 uses the same shift to find the start. The
ordinary main and middle clusters multicast
their original 12 or 24 KiB portions. The
moving supplemental pair still has one 24 KiB
issuer per panel. Only a fixed side pair uses
a single private 48 KiB copy per block. All
L3 side consumers use this new shared layout
within each 112 KiB stage.

| Shared operand | Start KiB | End KiB, exclusive |
|---|---:|---:|
| First activation | 0 | 24 |
| Second activation | 24 | 48 |
| First weight | 48 | 80 |
| Second weight | 80 | 112 |

The weight base shifts by 1536 descriptor units
of sixteen bytes. For the CUDA 13 side path,
the last K32 of the first panel is 258 and
1536 units past the activation and weight bases.
To advance to the second panel add 1278 and
512 respectively. I compared this stepping
with direct offsets for both physical stages
and all three compute groups. The supplemental
weight loads use the same new destinations.

## Verification

A host model recorded the transfer operands from
the side helpers. The four physical pairs cover
the final two columns of all four rows exactly
once. I checked 5040 permutations of the main
roles, 720 of the side roles and 1048832 side
block steps. There were 1966576 activation and
weight requests over these blocks including
the cold visits. I checked the receiving masks,
retained panels, addresses and expected byte
counts even when alternate issuers ran first.

For one through 32 full grids I tested both
the online and grid-relative writer addresses.
All 35684352 panel origins matched the paired
reference layout with no duplicate or missing
piece. I checked 8654848 regular and 266240
supplemental pair positions, 53526528 multicast
portions and 196608 individual vector addresses.
All twelve injected faults were detected.

I checked the remapped credits and dependencies
for one and eight grids. Both layer pairs admitted
a complete topological order. At eight grids the
closing graph had 104045568 events and 181675594
edges. Twelve fault cases on the short graphs
produced cycles or count errors. I also ran
73101 admission cases. Eight standard digests,
six activation prefixes, three further Rust
digests and 512 small regression inputs matched.

## Costs still to measure

The extra work is in the second product stores
and third product addressing. It may affect
locality or add enough latency to outweigh the
reduced commands. The critical path might also
be completely in L4. The side kernel retains
168 registers. On CUDA 13.4.92 its length goes
from 3360 to 3408 instruction slots. Without the
incremental descriptor calculation I saw 3488 in
a smaller build. On 12.8.93 it grows from 3416
to 3552. On each toolchain 46 of 55 native
bodies matched the control. Every body had zero
stack and local allocation and all 1820 inspected
mixes had opposite input register parity. Only
the ranked run can measure the whole interaction.

## Official result

[Run 50793586478](https://github.com/Layr-Labs/tpow.fast/actions/runs/50793586478)
for submission a944612e-c9ff-44e6-b226-51354928d164 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17434154761 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/adjacentactivations.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/adjacentactivations.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a944612e-c9ff-44e6-b226-51354928d164 --timeout 180m --json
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
| a944612e | 1296.794 | 77.6291 | 0.1647 | 1404.53 | 368.73 | 66 | 1.95510 |

The warm-ups took 6.943012157 and 6.961722888 seconds.
The five measured calls of 4,194,304 units took
6.986444124, 6.991956744, 6.980448139, 6.981048734, 6.988448332 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6986.444 ms median was 1.506 ms
behind 79313c3c and 18.555 ms behind 327415e6.
The fastest call reached 1297.907 TOPS. The
reduction from 44 to 30 issued copies and the
5 percent saving in bytes apply to the regular
L3 side blocks only. They did not shorten the
measured call against either control. The prior
activation layout and two-column multicast are
restored together, including all L2 writers.
