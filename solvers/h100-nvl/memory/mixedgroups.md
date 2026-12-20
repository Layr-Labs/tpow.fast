# Sharing four rows in two of the seven main clusters

## Motivation and selection, December 19, 2026 UTC

The independent 2 by 8 schedule from 84da8b30 has a small
activation request but only two readers per weight tile. In a
cold stage it asks for 6 KiB of input values and 32 KiB of weights
per block. In a 4 by 4 those numbers are 12 and 16 KiB. Earlier
4 by 4 experiments include [placement.md](placement.md), the
[slice study](slices.md), 7893d8de and eb39525b. Neither of
these last two public attempts matched 6c767729. The public
499aec60, 74450268 and 50f8aa10 also illustrate why it is
important to separate the byte count from issue and return costs.

m286 builds on [p274](headrequest.md) and its ordinary
[counterpart](requestone.md). Change two clusters in a complete
112-block main launch. Number the clusters from zero. The first
and third formerly issued columns 0 through 7 for rows 0 and 1
and then rows 2 and 3, respectively, in each strip of eight rows.
The same subset of outputs now has two square groups. One makes
columns 0 through 3 for all four rows and the other makes
columns 4 through 7. Groups one and three keep the right half
of these rows as 2 by 8 rectangles. All four use the same
reduction phase. That lets their inputs coincide when the groups
are running closely together. It does not enforce synchronization
across clusters. Everything else keeps its previous geometry.

Square groups multicast two 12 KiB slices of each activation
panel along rows and two 16 KiB slices of each weight panel down
columns. The union of the two receiver lists now has seven
ranks including the issuer. All seven have to return the slot
before the next issue. Rectangles retain the old nine. All
barriers are local to the same physical sixteen-block cluster.
The x-only refill when the weight remains resident uses the
same new row and mask.

## Counting the transfers

The host checker used the route from the solver. It verified all
2 KiB segments of the 112 KiB shared stage for exact coverage,
physical sources, bounds, bias bank and retention for each slot.
It checked that every logical output is assigned once. There
are 229,376 requests per full main launch. The delivered volume
of 24,442,421,248 bytes, including bias, stays the same.

| Layout | Activation bytes requested | Weight bytes requested | Return contacts | Payloads |
|---|---:|---:|---:|---:|
| Rectangular control | 1,409,286,144 | 6,584,008,704 | 2,064,384 | 430,416 |
| Two square groups, both directions | 1,811,939,328 | 5,643,436,032 | 1,933,312 | 430,416 |
| Two square groups, one direction | 1,811,939,328 | 5,643,436,032 | 1,736,704 | 368,944 |
| Four square groups, both directions | 2,214,592,512 | 4,702,863,360 | 1,802,240 | 430,416 |
| Four square groups, one direction | 2,214,592,512 | 4,702,863,360 | 1,409,024 | 307,472 |

The last two rows assume four square groups in the first
four. Weights cost less to read than the live activation image
if the former stay resident. The nominal saving with two square
groups is 513 MiB per full layer, excluding unchanged transfers.
The alternating one-direction assignment makes half of the blocks
idle on a retained weight step. In 13.4 it adds nine branch sites
to the main ordinary kernel relative to m286. Prefer the two-direction m286 design
over m287 until there is timing evidence in favor of concentrating
the work.

## Reuse-distance screen

The scratch model orders fourteen cluster timelines with
launch and per-step skew. It tracks the number of distinct
48 KiB activation or output packets between uses of the same
input. It assumes capacity for weights separately. This models
neither cache set hashing nor real memory traffic. I compared
a single cache and five hypothetical splits. With a 64-packet
window per half, or twice that in a unified cache, the median
extra missed payload over thirty cases was 16 MiB for two
square clusters and 197 MiB for four. Changing two clusters
without matching phases moved the median to 60 MiB. The
largest increase with two in phase was 274 MiB. At smaller
capacities or high skew this can erase the nominal benefit.
No part of this model is in the solver.

A separate test reordered the last four side blocks. n289 through
n300 use a sweep of 1, 2, 4, 8, 16 or 32 rows at a time with
and without reversing the column direction on alternate strips.
With the shortest reversed sweep, the regular side requests
for weight pairs rose from 21,552 to 22,296. Input requests
fell from 24,552 to 23,808. Shortening the sweep brought repeat
inputs closer in the model but increased total source bytes
and concentrated the new weight transfers on the last blocks.
The duration of those blocks can determine the layer time.
I kept the existing tail for m286. An early reporting counter
for received bytes in the side tester was signed and too small.
I replaced it with a 64-bit total and repeated all thirteen cases,
including the unchanged control. The address and slot assertions
covered all lengths 8 through 128 in steps of eight and both
ordinary and projection schedules.

## Commands and checks

Scratch tests, then the official repository build in a separate
checkout. Both compilers targeted sm_90a.

```sh
python3 mgen.py
g++ -std=c++17 -Im286 -O3 -Wextra -Wall -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all mtest.cpp -o checkm286
./checkm286
python3 mgraph.py
for g in 0 1; do
  g++ -std=c++17 -Im286 -O3 -Wextra -Wall -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all mgraph$g.cpp -o m286-graph$g
  ./m286-graph$g
done
g++ -std=c++17 -Wall -Wextra -Werror -O3 -Im276 mwindows.cpp -o mwindows
./mwindows 8 0 >mwindows.log
python3 mwstat.py mwindows.log
python3 ngen.py
for f in s207 n{289..300}; do
  g++ -O3 -std=c++17 -Wall -Wextra -Werror -I$f -fsanitize=bounds,undefined -fno-sanitize-recover=all tcheck2.cpp -o checkn2
  ./checkn2
done
g++ -std=c++17 -Wall -Wextra -Werror -O3 -In301 nwindows.cpp -o nwindows
./nwindows 6 0 >nwindows.log
bash embmath.sh m286
python3 ncompare.py p274 m286
TPOW_BUILD_SANDBOX=required tools/build-solver.sh solvers/h100-nvl sm_90a "$out/candidate"
```

* Both main dependency graphs were acyclic with 1,933,312
  return contacts each. The ordinary graph had 4,816,896
  nodes and 10,371,136 edges. The projection had 5,017,600
  nodes, 10,699,968 edges and 43,008 reductions. Both detected
  the deliberately circular control. The separate host tests
  matched eight standard digests, six activation prefixes,
  three extra Rust cases, and 512 reference digests.
* CUDA 12.8.93 and 13.4.92 each changed just the two expected
  device functions out of 22 relative to p274. In 13.4 the
  full ordinary and projected main functions used 166 and
  160 registers respectively, with zero stack. They retained
  six and eight tensor dependency waits. Three C7519 insertions
  in 12.8 occurred on unchanged partial functions. The compiler
  comparison using 13.4 links only the CUDA runtime. The 12.8
  sandbox rebuild and both eight-unit repository host tests
  passed, with all 22 functions matching the first 12.8 build.

**Verdict** is inconclusive. The alternating-rank and shorter
side sweeps were set aside. The mixed schedule requires a
device check. These host and build tests have no score, driver,
power, spread, CPU usage or measured clock.
