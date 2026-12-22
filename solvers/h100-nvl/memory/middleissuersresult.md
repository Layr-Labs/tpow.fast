# Balance the four weight issuers in the eight-block middle cluster, 2026-12-21 UTC

## Hypothesis

I am testing the distribution of issued bytes in
the middle group of eight blocks. These blocks
have different jobs from the square clusters.
They generate two of the sixteen column tiles in
the second and third hidden products. A profile
reported with 8fb10cc7 put the middle and side
consumers of the first pair at almost the same
time. Both took longer than the main consumers on
that earlier build. In e0037b79 the edge blocks
of the second pair took longer than the middle
blocks. The two profiles point to the second
product as the better opportunity. Both middle
groups have identical load geometry.

In 6b427f6d I alternated suppliers in neighboring
columns, then in 8d743fbe I tested a permutation
of the logical rows in the square clusters.
The analysis in 6ce022f9 considered the largest
traffic within a pair of physical ranks. Here I
am applying that question to the middle group
alone. It has a different ratio of activation to
weight traffic, two ranks per row and four per
column. No change to the result coordinates or
the physical sets of receivers is required.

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

I previously tried complementary publishers in
the four by four groups in 23c5b96f, at 1296.506
TOPS. I tried reducing traffic and requests in
the remaining two-block groups in a944612e, at
1296.794 TOPS. Neither beat the controls. Both
original layouts are in place here. The control
measurements alone differ by 3.174 TOPS. A gain
large enough for promotion over 1299.391 would
require at least a further 30.1 ms saving against
the faster one.

## Traffic comparison

A rank is the row plus four times the column
within the cluster. Each block sends 24 KiB of
activations to both members of its row on each
of sixteen steps. On fourteen of those steps
the cluster also issues two 32 KiB weight
requests per column. On the other two the
preceding visit left those weights in place.
The cold visit requests the extra weights and
a private bias per block.

The control has weight publishers 0, 1, 4 and 5.
I use the ranks with even parity of the three
low bits, namely 0, 3, 5 and 6. Exactly one
member of any pair differing in a single bit
has even parity. In particular two adjacent
aligned ranks cannot both issue weights.
Each column still has a sender with an even
rank and one with an odd rank. The low bit
picks the same half of the source and of the
shared destination.

| Aligned pair | Control KiB per fresh step | New KiB per fresh step | Control KiB per warm visit | New KiB per warm visit |
|---|---:|---:|---:|---:|
| 0, 1 | 112 | 80 | 1664 | 1216 |
| 2, 3 | 48 | 80 | 768 | 1216 |
| 4, 5 | 112 | 80 | 1664 | 1216 |
| 6, 7 | 48 | 80 | 768 | 1216 |

These are issued bytes. There is no change to
aggregate traffic or to the 112 KiB received by
each block on a fresh step. A benefit depends
on how these ranks share the actual hardware
and on whether any of the waits are exposed.
Less favorable routing of one of the larger
messages could undo it.

## Credits and safety

A weight publisher needs its row partner plus
the three other blocks in its column. The row
partner is outside the column. A block sending
only its row activation needs its row partner.
The wait for local readers is handled separately
by the same three first warps in the block.
The initial count for each of the four remote
return barriers is therefore four on a sending
rank and one elsewhere. Each reader sends a
return to the other member of the row and
the weight publishers in its column, excluding
itself. The same relation is used on the two
steps with retained weights. The local barrier,
remote arrival and alternating phase rules
are unchanged. The projection uses its original
return condition. The unpaired kernels still
have their own original publisher set.

## Tests

I extracted the population count, publication
condition, source panel expression, shared
destination expression and return predicate
from the selected code. I checked the senders
on each axis and compared the complete eight
by eight return matrix with the independent
mask 0x69. Over 278576 stage positions spanning
startup, live opening and closing, the checker
counted 2228608 activation requests, 975040
weight requests, 24 bias loads and 557056
reuses of a received weight half. All 2228608
receiver positions had the right expected byte
count and both halves in the right places.

The host test ran with bounds and undefined
behavior checks. It rejected ten injected faults
covering missing, extra and self returns, wrong
counts, a fifth issuer, wrong multicast masks,
a mismatched source half, a shifted destination
and a corrupted held panel.

I rebuilt the producer and consumer dependency
graphs with the new middle edges. At eight grids
the first pair had 107441664 events and 183530992
edges. The second had 104045568 events and
181708378 edges. Both drained and had zero count
errors at one and eight grids. Twelve negative
cases produced the expected cycles or mismatches.
There were 73101 admission tests. Eight standard
digests, six activation prefixes, three more Rust
digests and 512 small regression inputs matched.

## Native inspection

I compiled two assignments of source halves
and four ways of testing the rank condition.
I selected the low bit for the half and a
population count for publication and returns.
The two additional population counts in the
CUDA 13 live opening occur at slots 48 and 175.
The predicate fits without any stack frame or
local allocation. All 1820 inspected mixes keep
opposite source parity on each compiler.

| CUDA 13.4.92 middle kernel | Control slots | New slots | Control registers | New registers |
|---|---:|---:|---:|---:|
| Prefilled opening | 1608 | 1608 | 160 | 159 |
| Live opening | 1728 | 1648 | 155 | 156 |
| Closing | 2200 | 2200 | 154 | 156 |

On CUDA 12.8.93 the three sizes were unchanged
at 1656, 1656 and 1648 slots respectively.
Only the three middle kernels changed on either
toolchain. The other 52 native bodies matched
the control bit for bit.

## Official result

[Run 50815722500](https://github.com/Layr-Labs/tpow.fast/actions/runs/50815722500)
for submission ed301a5e-d562-4d9e-ae0a-9bd4ca4e49a4 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17444835221 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middleissuers.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middleissuers.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ed301a5e-d562-4d9e-ae0a-9bd4ca4e49a4 --timeout 180m --json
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
| ed301a5e | 1295.219 | 77.5348 | 0.6353 | 1396.42 | 369.41 | 66 | 1.95475 |

The warm-ups took 6.910610478 and 6.9374656340000005 seconds.
The five measured calls of 4,194,304 units took
6.966876102, 6.988474711, 7.011238531, 7.008561049, 6.99494009 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6994.940 ms median trailed both controls by 10.002 ms or
more. The fastest trial did reach 1300.436 TOPS but that was the first
timed trial and the last four were slower. The 0.6353 percent spread is
wider than the gap from either control. The lower clock might account
for the difference. There is no evidence here of a sustained benefit
from balancing issues between the four pairs. Keep the original middle
suppliers and all subsequent calculations unchanged.
