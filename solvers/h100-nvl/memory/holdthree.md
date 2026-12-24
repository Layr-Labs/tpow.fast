# Keep three bias pairs across visits on the sixteen-page worker of PR 1964

## Question

A thread in the first two layers
reads the same bias for a fixed
column. In the front kernels of
zereraz PR 1964 each thread
takes 32 pairs over the full
tile. Three roles take twelve of
those pairs at step fourteen and
the middle role takes eleven.
The visits to the column all
repeat these reads.

I kept the first three pairs for
the lifetime of those visits.
The remaining early reads still
take place at step fourteen,
with nine or eight pairs
respectively. I want fewer
shared memory operations
competing with the end of the
multiply. My risk is the six
longer lived registers per
thread, plus the test for the
first visit. A predicated
instruction can still consume an
issue slot even when it does no
memory work.

## Compare the correct sources

I checked the files of
patternrecognition9-del PR 1919
and PR 1946 against one another.
Only four settings changed.
Setting the borrow step from
fourteen to zero lets every
early pair stay live across
visits and moves the initial
load to step fifteen. The median
rose 0.160 to 1311.544 but the
last three trials fell 1.326 to
1310.349. That experiment
changed both lifetime and time
of issue.

In espitau PR 1915 the role mask
is five and the reuse prefix is
eight pairs for selected second
layer groups. Its median was
1309.482. The shorter prefix
here covers all four fixed
roles. On my earlier PR 1956 I
built local variants with four
throughout and with three,
three, four and five
respectively. The three-pair
version has the smallest total
native text of the three. That
observation alone cannot predict
performance.

My PR 1956 used one fewer
supplemental packet on the
promoted worker of
Meganpark980320 PR 1945. Its
measured median of 1313.334 was
0.296 above the control and its
final three averaged 1312.964,
down 0.538. The official
promotion mark was still 32.772
ms away. I also checked
akki-rock05 PR 1963 with more
placement passes. It scored
1312.924 with a last three
average of 1312.687.

## Move the test to the strongest control

During my local checks zereraz
PR 1964 scored 1313.522 with a
final three average of 1313.963.
It led both measures. I compared
the eleven files against PR 1945
and reproduced the complete
source by changing the closing
packet count to 307, the
allocation run to sixteen pages
and the regular layer three
publication to warp one.
Compared with my PR 1956 only
the last two settings differ on
CUDA 13. The gain on both
measures motivated this test but
one run cannot determine how
much came from either change.
The trial inputs change on every
run.

## Independent input test

In PR 1966 I reduced the
allocation for the embedding
output from eight pages to three
on the promoted worker. The
median of 1311.528 was 1.510
below PR 1945. The final three
averaged 1311.945, 1.558 below
this control. I kept the
original eight-page input to
isolate the effect of register
reuse on PR 1964. The table
links separate measured runs
with fresh inputs.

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
| [46239488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617652521) | 1309.482 | 1410.41 | 366.58 | 0.3423 |
| [f5996229](https://github.com/Layr-Labs/tpow.fast/actions/runs/51632438315) | 1311.544 | 1410.81 | 365.83 | 0.4260 |
| [7874839e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51636686751) | 1308.701 | 1403.51 | 367.47 | 0.7317 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [1b54fcff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638915684) | 1311.594 | 1409.19 | 365.58 | 0.2847 |
| [7f57013c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51639960402) | 1310.803 | 1413.24 | 365.63 | 0.2754 |
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [97a04c05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641726864) | 1311.799 | 1410.00 | 365.94 | 0.2584 |
| [9b9a41bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642264172) | 1312.924 | 1411.42 | 365.61 | 0.1926 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [f93ab646](https://github.com/Layr-Labs/tpow.fast/actions/runs/51643543720) | 1309.773 | 1418.92 | 365.71 | 0.2126 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |

## Which columns can do this

On CUDA 13 the opening four by
four groups serve the first or
the second layer. The four by
two group is in layer two. In
each of those groups the bank
number is zero. Only roles zero
through three of the side pairs
enter this multiply. They serve
columns fourteen and fifteen and
have the alternate-bank bit
clear. The other two roles run
the embedding. With this split
the supplemental path that
changes its bank cannot use the
retained values. For all four
cases the transfer at step two
on the first visit loads the
bias. The corresponding column
and bank do not change between
visits. Each launch has fresh
storage. The step loop, arrival
counts and barrier waits are
unchanged.

## Functional checks

I extracted the active early
reads and tile ending into a C++
model. I emulated the shared
reads and the vector stores at
their calculated addresses. I
checked the active reset
instructions and evaluated each
logic table with its zero input.
The reference checks each bias
pair directly from its bank, all
output vectors and each reset
word.

For each of four roles I used
768 sets of fresh bias data,
each of the four lane positions,
and seventeen visits with new
accumulators. The test covers
all 384 thread indices. For both
builds I checked 208896 cases,
1671168 vector stores and
26738688 resets under address
and undefined behavior
sanitizers. The reference read
6684672 pairs and the candidate
read 6094848. All 589824 saved
reads were at step fourteen.
These are counts in the model.

I checked 24 injected faults
including corruptions of
retained registers on the second
and third visits. I adapted the
invalid row test to the thread
coordinate used in this source.
My first version changed the old
block coordinate, which no
longer controls the reset. All
24 tests of the active inputs
produced a reference mismatch.

## Sixteen-page check

I compiled the placement
functions from the preprocessed
code and checked the producer
and consumer offsets under four
patterns of page parity. For
5152 pairs of strips the
31653888 sector checks cover
both parities of the strip, all
32 panels, four row groups and
all six planes. I checked the
3072 thread vectors in a
two-panel store separately, and
the 50414144 supplemental steps
over all possible visit counts
up to 10296. The test detected
twenty injected faults,
including a change to the
distance between handles. This
checks address calculations. It
cannot determine the physical
placement on the card.

## Build checks

I compared the nonempty lines of
the two preprocessed CUDA 13
sources excluding line
directives. Undoing the two
added lines, sixteen expanded
copies of the guard, eighteen
equivalent compile-time checks
and the line offsets of 177
diagnostics restored all 78204
lines of the parent.

On CUDA 13.4.92 for sm_90a, 66
of 69 native kernel bodies
matched PR 1964 exactly. The
square kernel has two groups of
three predicated 64-bit shared
loads. The other two changed
kernels each have one. The
offsets are the first three
pairs. The static shared load
counts are unchanged. Each of
the affected kernels also kept
its counts of matrix operations,
warp group waits, tensor loads
and branches. The middle kernel
rose from 165 to 166 registers.
The other two stayed at 168. I
found no stack or local traffic
in the three. The complete
listing has 1174 ordinary
integer matrix instructions.

On CUDA 12.8.93 all 68 native
kernel bodies matched the
earlier compatibility build. The
opening kernel retains 80 stack
bytes. This path does not use
the persistent array. Both
eight-unit host suites passed.
These checks do not model GPU
scheduling or give an H100 time.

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
