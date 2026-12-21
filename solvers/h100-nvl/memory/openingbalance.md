# Shift eight groups of L2 edge columns per grid to the larger clusters

## Hypothesis

I start with my [8f1f10ea](regularproducerresult.md).
Dadon reported an older eight-grid profile in the
8fb10cc7 notes. The L2 middle and edge groups
took 84.889 and 84.872 ms respectively, the three
larger L2 clusters took 82.581 ms, and L1 took
83.385 ms. I cannot assume those times transfer
to today's source. They do suggest an experiment
that can leave the publication schedule and the
launch sizes unchanged. Move a small number of
columns from both narrow groups to the large
readers and make them consume one input twice.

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

The identical sources in the first two runs
differ by 17.049 ms. I would need to save
another 28.1 ms against my best measured
median. Roughly 0.7 ms saved per eight grids
over the whole trial would be useful. There
is no fresh device timing on the development
machine, and a queue that stalls for most of a
visit at each reassignment could cancel the gain.

## Assignment

In the two-sweep opening there are 264 groups
of four strips in each grid. L1 continues to
write one group at a time into the original two
pages. In 8fb10cc7 the work moved every 44
groups on the older opening. I use a distance
of 33 so the narrow clusters do exactly 256
visits per grid and can index them with a shift.

* The middle and side readers skip groups
  16, 49, 82 and so on. For visit i their input
  and output group is i plus floor((i+16)/32).
* On each skipped group a single large cluster
  computes its own four columns, then computes
  columns 12 through 15 on the same four rows.
  The extra visit rotates through the three
  clusters in order, even across a grid boundary.
* The first extra visit of cluster c is
  17+33c. Later ones are separated by 100
  local visits. Subtracting the number of such
  visits through the current one recovers the
  actual group. I use the same expression for
  the input address, output address and return.
* The output is stored at the regular
  3 MiB displacement per group. Only the input
  addresses wrap modulo two. The prefilled
  opening keeps its original addressing.

For 32 grids a narrow block now does 8192 visits
in place of 8448. Large blocks do 8534, 8533
and 8533 visits according to the cluster.
The total stays at 540672 output tiles. There
are no extra producer blocks or buffers.

## Panel traffic

A repeated group retains its final two pairs
of activation panels in shared memory. The
traversal direction follows the local visit
number. The next visit begins with precisely
those panels in the same slots. Both transitions
that change weight columns reload the weights.
The first extra visit reads a second 1 KiB bias
into bank one. Later visits to that column can
keep using it, since the ordinary column lives
in bank zero.

A steady narrow tile starts 384 KiB of input
reads from the two-way multicast. The middle
and edge weight requests are 224 and 896 KiB
respectively per block on average, for 944 KiB
of combined traffic averaged over both shapes.
A repeated tile in a large cluster starts
168 KiB of activation reads and 256 KiB of
weight reads on average. Its successor adds
32 KiB of weight reads. The difference is
488 KiB per moved tile, or 1952 MiB over 4096
tiles at full size, before 48 KiB of additional
bias loads. These are counts at the request
source. There is no estimate of DRAM reads
or achieved power in that number.

## Ordering

Each row still gets 48 publications and 16
returns. Even on a repeated group each block
returns one credit for each of the two visits.
On the first visit there is no need to acquire
the same input again. On a skipped group the
next input is two positions ahead. Its producer
may be waiting for this same block to give up
its page. I wait for completion of the last
transfer, return the page and only then acquire
the next one. Both operations are in the same
elected thread at step 14. The L1 writers retain
their step 13 wait and their step zero posts.

I extracted the counts, address expressions,
transfer rules, bank selection, returns and
following page tests into a CPU check. An
independent traversal enumerates groups in
order and assigns the last four columns by
group number. All sizes from one to 32 grids
passed. There were 8921088 output tiles,
285474816 panel offsets, 67584 repeated
visits, 270336 retained activation panels
and 3584 bias loads. Nine injected errors
were detected, including stale weights
in both directions and a missing wait.

I also modeled the two input sweeps, the
routed transfer dependencies, the three
groups of consumers, and the page credits
together. The event graph drained at one,
two, three, eight and 32 grids. At 32 grids
it had 433720320 nodes and 734479600 edges.
It included 540544 page reuse waits. Eight
one-grid negative tests each produced either
a cycle or a credit mismatch. In particular,
moving just the narrow wait back to step 13
left 12149556 nodes blocked.

## Compilation and independent checks

The CUDA 13.4.92 opening uses 159, 154 and
162 registers in the large, middle and side
kernels. The corresponding CUDA 12.8.93
counts are 168, 158 and 162. I saw no stack
frame, local allocation or spill. Fifty of
55 encoded bodies matched 8f1f10ea on each
compiler. In addition to the three live
kernels, register allocation or instruction
order moved in the two prefilled 4-row
shapes. The closing kernels were identical.
The CPU admission tests covered 73101 cases.
I verified eight standard and three additional
reference digests, six activation prefixes
and 512 small inputs.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
