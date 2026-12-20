# Seven tile rows on 112 blocks, 2026-12-20 UTC

## Reason to change the grouping

The 1c7edbf3 [56 plus 56 worker](bandsresult.md) lost
over 3% on the full job. The earlier attempts in
[batchpair.md](batchpair.md) alternating all groups together
needed four visits to finish seven bands of 768 rows each.
That used at least 21 MiB of short-lived intermediate output
in addition to two 16 MiB weight matrices. The two-row
experiments in [frontier.md](frontier.md) and four-row
[quarterturn.md](quarterturn.md) trial avoided inter-cluster
waits but kept changing columns and had high memory traffic.

Try an allocation that fits seven rows of tiles times 16
columns in each visit by allowing nonrectangular groups.
Each row of tiles is 192 activation rows. Preserve the
column of all 112 ranks for the entire grid. This permits
exactly two visits to each layer before changing to the
other layer. Only 10.5 MiB of main intermediate bytes are
active, even though a full extra page remains allocated to
keep the independent side rows spaced as in the other pages.
Measure on 3f595331. Discard the first-product changes from
[daebd149](middlerangeresult.md). The last 20 blocks and all
flag counters have to be included in the cost. The working
hypothesis is that the gain from lower intermediate traffic
can exceed the extra weight traffic, lower occupancy of some
multicasts, and cost of waiting for 16 publications.
A 1% improvement for this pair would matter to a full call.
There is no GPU at the CPU development site.

## Packing the seven by sixteen rectangle

The restricted search assumes three whole 4 by 4 groups
covering disjoint columns. Each of four other physical
clusters owns one of the remaining columns on four rows and
four more columns on three rows each. Each column must have
four readers in one cluster and the three complementary
readers in its other cluster. This determines all 112
output coordinates. Give each touched row at least two
columns in its cluster, since two separate X planes must
be transferred. Allow up to five touched rows in a cluster.

Minimize the total number of touched rows. As a secondary
objective penalize counts of 2, 3 or 5 in a touched row by
9, 2 and 1 respectively. The secondary term is added to
128 times the row count in the four nonsquare clusters.
Even assigning the maximum penalty of 9 to 16 touched
rows would cost at most 2192. The initial direct
search with all groups restricted to four rows did not
find a solution. CP-SAT with an allowed fifth row found
a minimum weighted cost of 2209 (17 touched rows in the
four nonsquare groups, 29 in all seven), confirming the
four-row restriction was too tight in this family. Allowing
a 2/5 split as well found the same cost within 90 seconds
but did not prove optimality with the relaxed constraints.

For each cluster fix one 24 KiB activation plane per
rank and solve for an integral KiB partition of the two
planes in each row and of the 64 KiB weights in each
column. Minimize the maximum combined bytes per rank on
a fresh visit, followed by deviations from the cluster mean
and the largest weight contribution. Per cluster this
reaches the exact average on every rank. Rank masks,
positions and offsets are constants in seven.cuh. The
solver uses no optimization library, data file or host
search at runtime.

| Number of clusters | Active rows | Active columns | X KiB | W KiB | X + W KiB per block |
|---:|---:|---:|---:|---:|---:|
| 3 | 4 | 4 | 192 | 256 | 28 |
| 3 | 4 | 5 | 192 | 320 | 32 |
| 1 | 5 | 5 | 240 | 320 | 35 |

A return goes once to the union of the X and W ranks
even where weights are retained. The union includes
the block itself once. Every stage fills 48 KiB of
X and when cold 64 KiB of W. The first stage also
loads the two KiB of scaled biases. Retain the last
two weights through the first two steps of the next
visit only when the layer remains the same. Odd
visits XOR the step number with 14 before doubling.
Each of the first 16 side blocks takes the same
column over 128 visits. The last four blocks follow four 32-row
sweeps in alternate directions. All 20 run the second
product in order on the side stream. No cross-stream
spin is needed.

## Comparison of 40 partial builds

CUDA 13.4.92, sm_90a. On the first compact 7-row
mapping, unroll four and eight needed 80 and 64 byte
frames (m2721 and m2723). Unroll one serialized the
products (m2724). Unroll two m2722 used 160 registers
and a normalized inner loop of 624 instructions per
four K256 steps. Separate the eighth side row in each
strip of eight so the physical pitch becomes a simple
multiple of 768 rows. Hoist the X and W bases on both
layers. Vary the point at which the issuer acquires the
previous token, bias startup with scalar lanes or TMA,
and one or three publications per CTA. Of 40 builds,
14 spilled, one serialized and 25 passed these filters.
m2731 retained two TMA bias requests at setup, one
publication after a block barrier and the standard
wait before the first transfer. It used 590 normalized
loop instructions and 161 registers. m2725, using two
scalar bias loads per active thread, had 592 and the
same register count. Additional instructions in other
variants can be outside the common path. These counts
support static selection. Actual performance requires timing.

On the complete toolchains m2731 used 610 and 590
normalized instructions in CUDA 12.8.93 and 13.4.92.
Both emitted 16 IGMMA, three dependency waits and two
arrival fences in the loop. Each epilogue included 128
IMAD conversions, no same-parity pairs and eight 16-byte
stores. No stack, spill or serialization. Six injected
arrival messages C7519 with CUDA 12.8.93 were in parent
hidden kernels. All 31 existing kernel bodies matched
the corresponding versions of 3f595331 on both toolchains
after normalizing the extra false template parameter.
The two additional functions were the new main and side
kernels. A separate sandbox build matched all 33.

## Coverage and controls

The address test reconstructed every activation and
weight tile, channel, bias bank and retained half. The
main transfers had 458,752 stages, 888,832 X or W
requests, 28,672 weight reuses and 3,021,372 returns.
Each of the 33,792 output tiles in both products had
exactly one owner. Including the two side sweeps there
were 540,672 stages, 7,850,557,440 bytes of X requests
and 12,759,072,768 of W. These figures are before cache
hits and exclude the biases. Fifteen injected faults
failed the controls. Both m2722 and the m2725 variant
passed the same address study.

The main order check separates the enqueue and retirement
of warpgroup instructions, both multicast operations, the
two-slot waits, final stores and CTA release operations.
Every writer of a row enters one event that the receiver
requires two visits later. This includes the return from
the last read to the next overwrite. All 10,237,696 nodes
and 20,305,372 edges in a full grid sorted without a cycle.
All six variants with a deliberate cycle failed. CUDA
launch requires cooperative occupancy for all seven
physical clusters. The dependency model does not predict
the runtime cost of those waits or establish occupancy.

A scalar store test used the extracted epilogue, with
memory stores and constant resets replaced by host
equivalents. Three independent sets of signed accumulator
values used all 14 active rows of tiles per layer. All
4,128,768 vectors matched the direct signed reference,
including first and second bias banks. The modeled
receivers assembled 43,200 actual slices and checked
all 528,482,304 bytes decoded from shared memory.
All six faults in address, bias, panel or sequence
were detected. The 512 complete dense CPU outputs, eight
test digests, six activation prefixes and three additional
Rust comparisons matched.

The ordinary path replay agreed on all 64,438,272
requests with 15 fault controls, 368,640 descriptors,
98,304 masks, 229,376 coalesced sender positions and
two graphs with four cycle controls. Stream simulation
covered 2,433,024 configurations, 7,299,072 bundles and
6,488,192 paired pages. It includes the case where
cooperation is unsupported, the capture fallback,
first-bundle overlap and all tail lengths. Sixteen
deliberately broken sequences failed this check. Both host
suites passed eight units each.

## Developer reproduction

All generator and diagnostic fixtures are in the separate
scratch checkout. CP-SAT was OR-Tools 9.15.6755 and GCC was
13.3. Only the resulting constant table and CUDA code are
part of the worker.

```bash
python3 msearch.py
tiling-env/bin/python mcp.py 3 2 5 20 mcA
tiling-env/bin/python mcp.py 2 2 5 20 mcB
cp mcA.json mbase.json
tiling-env/bin/python mload.py mbase
python3 m2721gen.py 2721 2722 2723 2724
python3 mrefine.py
for a in m{2721..2748} m{2749..2772..2};do bash mprobe.sh "$a" 13;done
python3 mscan.py single/pairm27??-13/asm
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/m2731" sm_90a "$v/v12/m2731-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/m2731-art/build.sh" rf129
python3 mbodies.py m2731
bash mcov.sh m2722 m2725 m2731
g++ -Im2731 -O3 -march=native -std=c++17 -Wall -Wextra -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all mgraph.cpp -o m2731graph
./m2731graph
bash gcheck.sh m2731
bash ugraph.sh m2731
bash mclose.sh m2731
bash mstream2.sh m2731
bash mmath.sh m2731
```

All throughput, clock, spread, power, temperature and
CPU-utilization measurements for this specific worker
await a ranked H100 run.
