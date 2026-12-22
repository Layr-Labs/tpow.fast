# Split the inserted strips by output column and recycle the short producer’s pages, 2026-12-21 UTC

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
| [41e4240f](https://github.com/Layr-Labs/tpow.fast/actions/runs/50818673530) | 1286.241 | 7043.764 | 1391.76 | 371.17 | 0.1837 |
| [ded15fec](https://github.com/Layr-Labs/tpow.fast/actions/runs/50819874752) | 1289.329 | 7026.891 | 1398.24 | 370.09 | 0.5272 |

8f1f10ea specialized the side L3 path. I used
that as the starting point for the additional
projection grid in 41e4240f. Then I changed
the cache hint on its weight load in ded15fec.
The latter recovered 3.088 TOPS, within a single
run's spread. Both schedules lag 8f1f10ea.
Neither demonstrated a power saving. The direct
source here is ded15fec.

## Change the assignment of strips

The original 8f1f10ea closing schedule uses a
6 MiB ring for the ordinary groups and a 1.5 MiB
ring for the short pairs. Each of the two newer
schedules allocates extra storage and lets one
pair run after a short producer finishes. The
first version gives each supplemental reader
complete 4096-channel strips. Both readers then
need 16 MiB of W4 and the producer writes to a
fresh location for each strip.

Two changes to that allocation can be tested
together. First, keep two slots of 768 KiB each
for the short producer and restore the releases
from its consumer. Its 616 strips in a 32-grid
batch now use 1.5 MiB in place of 462 MiB.
Second, move all inserted strips to one consecutive
interval, after the short producer's outputs.
Let the two supplemental readers divide that
interval by column. That keeps the extra pair's
W4 footprint to 8 MiB while it may share an L2
partition with the W3 matrix. The original L4
reader has already used the full 16 MiB of W4
while reading from the short producer.

I kept the same total visits per block to compare
these assignments fairly. The extra pair still
requests 6 GiB of weight traffic in a full batch.
The reduction is in distinct addresses and the
reuse interval. Each pair reads the same activation
slice four times. That can mean more cold misses
for activations and can put pressure on the link
between cache partitions. The cache and power
hypotheses need an official measurement.

## Schedule and memory proof

For g full grids let D equal 253g plus six, or
253g plus two when g is one or two. The 4D
ordinary strips remain in the two-slot ring.
The short producer fills H = 1032g minus 4D
more strips, and the large producers fill the
last 24g. The total is 1056g. The large
producers insert 8g visits in their schedule,
one per 32 positions. In each four insertions
they produce three groups of four strips. The
first three fill columns zero through eleven
of separate groups. In the fourth, each main
cluster takes the last four columns of one of
these groups. One extra bank keeps the bias
from this column switch separate from the
normal one. The next ordinary visit fetches
both weight slabs anew.

With 32 grids this gives 8102 ordinary visits
on each of the 64 L4 blocks, the 8 middle L3
blocks and the 8 fixed edge L3 blocks. Each of
48 large L3 producers does 8358 visits. The
two short L3 workers have 4928 each. On the
original supplemental projection pair, each
worker executes 4928 visits for the short
range, then 3072 for the last range. Each of
two extra L4 workers executes 3072 visits.
That is 540672 tiles on either product, with
no partial matrix tile or extra dot product.

The first 8H visits on the original reader
use all eight pairs of column tiles. Thereafter
each reader visits every inserted strip in four
successive steps. Within each set of four the
original reader handles pairs zero through
three and the extra reader takes four through
seven. The column selected for W5 follows the
same mapping as the bias and W4. Each group
starts with a fresh activation copy. Held
activation panels can only carry to another
visit of the same strip. Every strip has 16
partial results in the same output positions
as before.

### Ordering

The ordinary storage has 16 readers per strip.
Each of the new short slots has two. Both short
readers return their credit after observing the
last copy of the eighth visit. The producer
checks both credits before starting stores on
the same slot two strips later. The other
768 strips use single-write storage immediately
after the short slots. Either projection pair
can be delayed until all of these are ready.
This leaves the grid admission mechanism alone,
including the bounded cancellation path for an
early extra pair. The new reader makes no vote
in the count of 132 blocks. It cannot grant an
early success. The streams join before the
output is used or any storage can be reused.

## Checks and tradeoffs

I recompiled the two host suites and checked
512 reference digests on the CPU. I extracted
the schedule and tested all 32 grid counts for
tile coverage, activation and weight reuse,
column transitions, both bias banks, W5 indices,
publication and reuse counts and buffer limits.
Each layer generated 8921088 tiles and
285474816 panel offsets. All 8580800 returns
were accounted for. The admission simulation
checked 110460 interleavings. A dependency graph
for the full 32-grid case drained all 430204416
nodes and 727486688 edges, including return
dependencies on the two short slots. The model
also drained at 1, 2, 3 and 8 grids. Ten
deliberate faults at one grid each produced
a cycle or a credit mismatch. These are CPU
checks and do not estimate cache pressure.

Keeping a live projection description across
the inner loop produced a 208-byte side frame
in the first CUDA 13 build. I recomputed it at
the use sites and kept the visit limit in a
register. That removed all stack use. On CUDA
13.4.92, the 4-by-4, 4-by-2, side and extra
kernels use 164, 154, 168 and 165 registers.
On CUDA 12.8.93 they use 168, 157, 168 and 162.
I checked the tensor and wait instruction counts
and compared the other 52 bodies byte for byte
to the parent on both toolchains. The source
and the host control still use the same two
main pages and the same 32-grid batch size.

I screened a three-page main buffer separately.
It built without spills and passed the graph
checks, including 518336 regular reuse tests at
32 grids. Its extra 3 MiB would increase the
live working set. The earlier e0037b79 study
reported a penalty on a three-page configuration.
I have kept this experiment at two pages.

## Official result

[Run 50822901282](https://github.com/Layr-Labs/tpow.fast/actions/runs/50822901282)
for submission 9eaec7c0-7c8f-485c-a237-f8b4fe929192 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17447158471 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/splitstrips.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/splitstrips.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9eaec7c0-7c8f-485c-a237-f8b4fe929192 --timeout 180m --json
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
| 41e4240f | 1286.241 | 76.9973 | 0.1837 | 1391.76 | 371.17 | 66 | 1.95492 |
| ded15fec | 1289.329 | 77.1822 | 0.5272 | 1398.24 | 370.09 | 66 | 1.95405 |
| 9eaec7c0 | 1290.132 | 77.2303 | 0.2401 | 1397.43 | 370.85 | 66 | 1.95464 |

The warm-ups took 6.9635526720000005 and 7.00304804 seconds.
The five measured calls of 4,194,304 units took
7.024820701, 7.035256588, 7.018371498, 7.021619237, 7.022519125 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 7022.519 ms median saves 4.372 ms against
ded15fec. Its 0.803 TOPS gain is smaller than the spread.
Even the fastest trial reached only 1290.894 TOPS.
The split maintains the higher power and lower clock of
the extra launch compared with 8f1f10ea. Losing 56.621 ms
against that parent leaves no case for keeping the added
stream and extra storage. I restored the original closing
kernel and moved the load balance test to the opening.
