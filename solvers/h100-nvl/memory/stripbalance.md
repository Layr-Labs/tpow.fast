# Move one closing strip from the supplemental pairs to the regular groups on PR 1945

## Question

I wanted a test of the load
split on the promoted worker.
One slow pair can delay all the
blocks at the end of the last
two layers. LotorSec PR 1951
reported timing just this part
on a different worker. One extra
regular strip moved the last
arrival from a supplemental pair
to the regular groups. On that
card a change to the third layer
issue order was a second,
smaller effect. I use just the
change in strip count. The
compiled device bodies and the
order of the weight requests
stay fixed.

## Reference

I fetched Meganpark980320 PR
1945 from main and compared
every one of its 474 files
against the solver manifest in
the public run. I checked the
submission commit, the binary
and report digests in the
provenance, the five individual
rates and the 7182 audits. The
median was 1313.038 TOPS with an
average of 1313.503 over trials
three through five. Against PR
1937 the only change among the
eleven source files was the
refresh of the second weight
from seven to zero. The median
gained 0.947 and the final three
gained 0.853. These are separate
runs with different inputs.

The earlier 50 basis point
cutoff was 1312.89984. This
promotion took the cutoff to
1319.60319. Trials one, three
and four of PR 1945 exceeded the
earlier cutoff. Its second trial
was the slowest. I have no
reason to infer a gain as large
as the new gap from this change
in the load split alone.

My PR 1947 selected the large
groups using a separate word on
PR 1903. It scored 1310.896,
down 1.029 on the median. The
final three averaged 1309.258,
down 2.424. I left that change
out. I kept the original main
and side placement of PR 1945,
eight pages for X1, five pages
for Y1, the split input requests
in layer four and the original
projection ring.

## Independent load balance measurements

LotorSec PR 1951 scored 1312.449
TOPS against PR 1943 at
1312.306. Changing both the
strip count and the weight issue
order in one test makes the
result hard to attribute.
Compared with that worker, PR
1945 also uses a different
placement between the first two
layers, a different refresh
policy and different requests at
the start of the second step of
layer four. The reported private
timing of the final groups
motivates the hypothesis. It
cannot establish the finishing
order here. My test uses the
unmodified PR 1945 as its
reference.

The table links the public
measurements. I included PR 1948
because the five pages and the
weight placement were used there
too. Its last three averaged
1312.619 and only one of the
five reached the current leading
median. The scores for the
earlier workers used the
thresholds in force at their
publication.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [841fd5e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631188071) | 1312.420 | 1414.66 | 365.15 | 0.3172 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [fd86cf3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633094766) | 1310.896 | 1412.64 | 366.11 | 0.4850 |
| [a3c48b88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633646359) | 1312.470 | 1412.03 | 365.96 | 0.1756 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Count every row

Each full bundle has 39 grids of
264 visits. For V visits the
original number of supplemental
packets was floor(308 V /
10296). I changed the numerator
to 307 V. The first 33 visit
counts still have zero packets
and visit 34 still has one. For
every larger input the number of
packets either stays the same or
falls by one. The regular groups
take V minus the number of
packets. Both sides still agree
on the first strip of the
remaining work.

At 10296 visits the regular
count goes from 9988 to 9989.
The supplemental count goes from
9856 to 9824 visits, since it
takes 32 to cover the four rows
of one packet. The packed prefix
at 48 units per strip goes from
479184 to 479232. The five final
regular strips still occupy five
distinct slots of the eight-slot
projection ring. The
supplemental rows retain their
ordinary positions. In a shorter
bundle of 4752 visits there are
141 packets, down from 142. This
also changes the position of the
final partial rows.

I extracted the formulas, the
assignments to the launching
kernels, the row conversions and
the consumer offsets. I tested
both versions at all 10263
lengths from 34 through 10296.
For every length the union of
the two assignments had four
rows per visit and no hole. I
checked each set of sixteen
column contributions on a
supplemental row and both ends
of each unpacked strip. I
followed reuse through the full
ring. No slot was reused while
its contents were still live in
the serial model. Each version
accounted for 212033580 rows and
the same total storage across
the cases. The new totals for
packed and remaining units were
2466318624 and 78084336.

I checked 119856 addresses of
retained transfers for the new
full regular count. Three
changes to the address test and
twelve changes to the row test
were all detected.

## Ring and tail

A second host program checked
every valid size from one to
494208 units. All sizes through
1584 units used zero packets as
before. I checked the location
of each of the 240 units
remaining in the regular ring
for larger counts, and the
transition to the natural rows.
I also checked where the stores
and the loaders place the data
and the clearing of ring and
supplemental lines for packet
counts one through 307.

In ten simulated bundles I
followed 1075347 units from
generated partials to their
readers. This included a
complete bundle, one unit less
than a complete bundle and small
cases near the transition
between the two paths. The
ordinary reader checked
137644416 vectors. I checked
63258624 more reads for a
deferred complete bundle. I
verified the numerical
conversion on the host. The
address and data test caught all
twenty faults. These tests cover
indices and values. They cannot
establish GPU timing or exclude
a scheduling race.

## Keep the active instructions fixed

The unmodified reference had
errors under the local CUDA
12.8.93 build. I used the
original nonresident bias reads,
unsplit input, fixed assignment,
individual flag checks and
uncompressed projection on the
older compiler. I scoped the
ring write and the two checks
for the split to the paths that
use them. The 68 kernel bodies
of the compatibility build
matched this submission on CUDA
12, including in staging. The
original 80 bytes of stack in
the opening kernel and a
compiler message about a warp
group arrival in the closing
kernel were present on both.

I checked the same files on
sm_90a under CUDA 13.4.92. All
69 native kernel bodies matched
those of the unmodified promoted
worker in both the intermediate
build and this entry. Both have
zero stack bytes and 1174
ordinary integer matrix
instructions in the static
listing. The packet allocation
takes place on the host. I also
compared the preprocessed
translation unit. Ignoring
source line numbers on
diagnostics, the compatibility
edits changed eighteen compile
time checks with the same
effect. The only other change
was the constant used to
calculate the number of packets.
It went from two to three in the
expression for the number of
additional strips.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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
