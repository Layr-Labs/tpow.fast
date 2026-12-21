# Isolate the 38-grid batch on the specialized L3 producer, 2026-12-21 UTC

## Motivation

I start with my [regular L3 pair specialization](regularproducerresult.md).
I change only the steady batch from 32 to 38 grids.
[PR 834](https://github.com/Layr-Labs/tpow.fast/pull/834)
used the larger size together with different output
addresses, counter lifetimes, accumulator resets,
cluster returns and bias preloads. I checked all ten
top-level files against its archived source hashes.
The size change can be tested independently with
a much smaller edit. The short opening still takes
up to three grids. Input generation, channel order,
the CPU suffix, the dual admission checks and replay
after a failed launch are all inherited.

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

The first two controls above have identical source
and differ by 3.174 TOPS. The last two have different
solvers and are only 0.405 TOPS apart. A single
small difference in this range is inconclusive.

## Timing hypothesis

Larger batches pay the costs of starting the two
products and draining their last visits less often.
For long runs the number of these boundaries per
unit falls by 6/38. The cost of the same regular
visit in the interior should be unchanged. The
full request also has fewer interruptions to check
the admission words and retire the previous output.
To cross the current 50 basis point gate from
8f1f10ea would take about 28.1 ms. Removing two
boundaries would have to save about 14 ms apiece
if this were the sole gain. That is a demanding
target for launch and pipeline costs alone.

There are opposing costs. More mappings have to
stay live. The 36-grid b51ad594, 32-grid 8aed1948
and 80-grid 415fed47 entries measured 1296.337,
1297.481 and 1295.976 TOPS with simultaneous
changes to other parts of the worker. They do
not establish a translation-cache limit. A longer
pre-final bundle can also leave the CPU workers
idle for longer after the event at the start of
its closing pair. In the archived runs above,
8f1f10ea had a maximum of 1.95524 CPU cores
across measured trials and d39d7db9 had 1.90854.
I kept the suffix policy fixed to expose this cost.

A second [38-grid run](sharedpairsresult.md) with
the PR 834 storage and specialized L3 pairs
recorded 1296.015 TOPS and 1.90827 CPU cores
maximum. In a timing model with a completed
suffix of 11000 units, this request size and
the default opening, the pre-final bundle has
22 grids at the larger capacity versus 6 at
32. The CPU joins after its first two products.
Charging half a grid per outstanding closing
product pair predicts a difference of about
169 ms in CPU availability. Suffix progress
varies, so this is a model of timing only.

## Capacity and addressing

Each grid has 202752 rows, 12672 units and
792 MiB of activations. The large buffer has
39 grid regions including the partial-grid
workspace. It takes 30888 MiB. The in-place
partial buffer has 481536 slots of 2048 bytes,
or 940.5 MiB. Each of the two pinned digest
buffers holds 7704576 bytes. No additional copy
of the full activation store is required.

The highest complete opening uses 10032 visits.
There are four synchronization arrays of 40128
words each. The two words for grid admission start
642048 bytes past the first counter. A full
closing pair uses 9730 ordinary visits and 9664
supplemental steps, in groups of eight. Thus
4 × 9730 + 9664 / 8 = 40128. The layer 2 output
can be addressed as either 10032 sets of four
strips or 38920 ordinary strips followed by
1208 supplemental strips. All grid starts use
wide addresses. Each 192 by 128 slice stays
within one 384-row strip of the packed layout.

I extracted the row count, rounding, last grid
depth, tail detection and deferred work formulas
for a host test built with bounds and undefined
behavior sanitizers. I checked every valid length
from 1 through 481536 against the capacity of an
explicit sequence of steps. Every fourth step
adds 12 units to the normal 96. This includes
short requests that round up to a complete grid
and the case that needs scratch beyond grid 38.

For all grid counts from 1 through 38 I checked
25039872 layer 2 to layer 3 slice addresses
against an independent linear formula. I also
checked the four producers' 120384 chunks of
deferred work, covering 61636608 vector offsets
and exactly one completion per slot. The scheduling
model exercised 302016 choices of request length,
starting unit and suffix progress, including the
upper end of the 59-bit domain. I verified that
the following visit always has full length when
consuming a deferred batch.

Six deliberate faults failed the corresponding
assertions. These included one missing padded
unit, insufficient scratch, duplicated work,
32-bit address truncation, a shifted supplemental
read and an incomplete deferred batch. This model
checks address bounds and work partitioning. It
does not emulate the GPU or run host threads at
device speed.

## Code generation and progress checks

I compared every encoded instruction to 8f1f10ea
on CUDA 13.4.92 and 12.8.93. Of 55 bodies on each,
46 were byte-identical. In the other nine only
13 slots in total changed on each version. The
instructions either add the admission displacement
or load from that displacement. The value 0x84000
became 0x9cc00. All instruction counts and register
counts stayed fixed. Both builds had zero stack
and local bytes. There was no C75xx diagnostic.

I replayed both pipeline dependency graphs with
the larger counter bounds at one and eight grids.
At eight the opening had 107467008 events and
183530992 edges. The closing had 104070912
events and 181708378 edges. Both sorted without
cycles or count mismatches. I also ran twelve
negative graph checks and 73101 admission cases.

The separate CPU math checks matched eight standard
digests, six activation prefixes, three more Rust
digests and 512 small regression inputs. Only the
official run tests the full pipeline on the NVL.

## Official result

[Run 50812889267](https://github.com/Layr-Labs/tpow.fast/actions/runs/50812889267)
for submission 86447364-322b-4ab9-b255-f8074ff4e006 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17443650779 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/widerbundle.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/widerbundle.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 86447364-322b-4ab9-b255-f8074ff4e006 --timeout 180m --json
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
| d39d7db9 | 1300.214 | 77.8338 | 0.5138 | 1411.01 | 367.86 | 66 | 1.90854 |
| f162c91b | 1296.015 | 77.5825 | 0.4640 | 1397.84 | 368.92 | 66 | 1.90827 |
| 86447364 | 1297.022 | 77.6427 | 0.3657 | 1402.70 | 369.38 | 66 | 1.90832 |

The warm-ups took 6.933537396 and 6.956640722 seconds.
The five measured calls of 4,194,304 units took
6.973273406, 6.998826363, 6.985213508, 6.984386741, 6.989005581 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6985.214 ms median was 19.316 ms
slower than 8f1f10ea. Even the best measured call
gave 1299.243 TOPS. The three 38-grid results
show strikingly similar maximum CPU usage, from
1.90827 to 1.90854 cores, while 8f1f10ea used
1.95524. The longer pre-final batch is consistent
with this gap in utilization. Median clock and
power differ as well, so the scores cannot isolate
a translation cost. I restored the 32-grid capacity
on the specialized L3 producer.
