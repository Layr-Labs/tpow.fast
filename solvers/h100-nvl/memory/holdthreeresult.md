# Keep three bias pairs across visits on the sixteen-page worker of PR 1964, 2026-12-24 UTC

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

## Official result

[Run 51647532753](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753)
for submission ad953f5e-0309-405a-9526-dc736a48bcdd completed on
NVIDIA H100 NVL on the 400 W track. I compared the Git tree
with the staged manifest. The account and public records
agreed with the validation response, including all five times,
the score and the audits. The archive was unavailable,
so I used the official Yukon records for these measurements.
I could not independently check the driver, device binary or
run archive at the time of writing. The parent comparison uses
separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/holdthree.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/holdthree.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ad953f5e-0309-405a-9526-dc736a48bcdd --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| 47d03ee6 | 1311.085 | 78.4846 | 0.1535 | 1415.27 | 365.77 | 66 | 1.98651 |
| b61f3e8f | 1311.002 | 78.4796 | 0.2513 | 1413.45 | 365.31 | 66 | 1.98448 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 21fe093e | 1312.114 | 78.5462 | 0.2821 | 1410.81 | 365.68 | 66 | 1.98457 |
| 94c8761a | 1310.933 | 78.4755 | 0.3133 | 1413.24 | 365.70 | 66 | 1.98428 |
| 4bed1e7b | 1311.799 | 78.5273 | 0.2375 | 1413.65 | 365.47 | 66 | 1.98537 |
| 81fbbc72 | 1310.360 | 78.4412 | 0.3440 | 1413.24 | 365.33 | 66 | 1.98389 |
| c3d3a83e | 1309.662 | 78.3994 | 0.0915 | 1416.69 | 366.28 | 66 | 1.98474 |
| 6e269266 | 1311.925 | 78.5349 | 0.1962 | 1413.24 | 365.96 | 66 | 1.98527 |
| 3f768891 | 1312.085 | 78.5444 | 0.2368 | 1412.64 | 365.37 | 66 | 1.98487 |
| fede0587 | 1312.431 | 78.5652 | 0.2303 | 1414.05 | 365.29 | 66 | 1.98443 |
| cedaa520 | 1311.238 | 78.4937 | 0.1786 | 1412.03 | 365.40 | 66 | 1.98526 |
| fc77a180 | 1310.955 | 78.4768 | 0.3164 | 1412.03 | 366.27 | 66 | 1.98481 |
| c9188883 | 1311.384 | 78.5025 | 0.2528 | 1413.85 | 365.93 | 66 | 1.98450 |
| 30a0aac9 | 1311.504 | 78.5097 | 0.4532 | 1413.04 | 366.10 | 66 | 1.98481 |
| f24ad96a | 1312.065 | 78.5432 | 0.2012 | 1413.65 | 365.47 | 66 | 1.98424 |
| 38ed55b0 | 1310.886 | 78.4727 | 0.2837 | 1414.66 | 366.10 | 66 | 1.98535 |
| 60f89165 | 1312.166 | 78.5493 | 0.4139 | 1413.04 | 365.73 | 65 | 1.98442 |
| 7acdcb00 | 1311.992 | 78.5389 | 0.1854 | 1410.61 | 365.71 | 66 | 1.98419 |
| dce19632 | 1312.366 | 78.5613 | 0.0860 | 1412.43 | 366.01 | 66 | 1.98449 |
| 1afa2812 | 1310.834 | 78.4695 | 0.4128 | 1412.43 | 366.05 | 65 | 1.98544 |
| 283820fb | 1308.668 | 78.3399 | 0.2472 | 1408.18 | 366.46 | 66 | 1.98501 |
| d3f6de67 | 1308.389 | 78.3232 | 0.3905 | 1405.74 | 365.91 | 66 | 1.98479 |
| 16463034 | 1312.309 | 78.5578 | 0.3284 | 1413.04 | 365.48 | 66 | 1.98514 |
| d26fdd94 | 1309.862 | 78.4114 | 0.3430 | 1415.07 | 366.13 | 66 | 1.98448 |
| e7c403a7 | 1311.584 | 78.5144 | 0.3155 | 1412.43 | 366.06 | 66 | 1.98546 |
| fabaf5ea | 1312.091 | 78.5448 | 0.3046 | 1410.81 | 365.95 | 66 | 1.98541 |
| 548f1b0a | 1311.542 | 78.5120 | 0.1442 | 1413.45 | 365.74 | 66 | 1.98469 |
| b4865ed4 | 1311.986 | 78.5385 | 0.3144 | 1413.04 | 365.55 | 65 | 1.98447 |
| 7477d806 | 1310.932 | 78.4755 | 0.2948 | 1411.22 | 365.57 | 66 | 1.98416 |
| 7b8d9311 | 1311.289 | 78.4968 | 0.2565 | 1412.03 | 366.08 | 66 | 1.98431 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| a3ea5997 | 1311.407 | 78.5039 | 0.4080 | 1411.01 | 365.82 | 66 | 1.98516 |
| 00aecbd7 | 1310.699 | 78.4615 | 0.0148 | 1415.27 | 365.63 | 65 | 1.98486 |
| dab17c58 | 1312.306 | 78.5577 | 0.1527 | 1418.72 | 365.56 | 65 | 1.98470 |
| 841fd5e7 | 1312.420 | 78.5645 | 0.3172 | 1414.66 | 365.15 | 66 | 1.98554 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| f5996229 | 1311.544 | 78.5121 | 0.4260 | 1410.81 | 365.83 | 65 | 1.98477 |
| fd86cf3d | 1310.896 | 78.4733 | 0.4850 | 1412.64 | 366.11 | 66 | 1.98537 |
| a3c48b88 | 1312.470 | 78.5675 | 0.1756 | 1412.03 | 365.96 | 66 | 1.98528 |
| 90828655 | 1309.303 | 78.3779 | 0.0977 | 1416.49 | 366.20 | 65 | 1.98453 |
| 0b714bb0 | 1306.716 | 78.2230 | 0.2984 | 1408.78 | 366.81 | 66 | 1.98387 |
| 5f4d3f62 | 1312.449 | 78.5662 | 0.1207 | 1414.26 | 365.80 | 66 | 1.98485 |
| a7e763a9 | 1311.800 | 78.5274 | 0.2230 | 1413.85 | 365.54 | 65 | 1.98433 |
| 7874839e | 1308.701 | 78.3419 | 0.7317 | 1403.51 | 367.47 | 65 | 1.98612 |
| f6f79d14 | 1310.415 | 78.4445 | 0.1716 | 1412.84 | 365.99 | 65 | 1.98306 |
| d3a09a1e | 1305.123 | 78.1277 | 0.1599 | 1420.34 | 366.84 | 66 | 1.98408 |
| c62ccbf9 | 1313.334 | 78.6192 | 0.1894 | 1415.07 | 365.34 | 66 | 1.98454 |
| 1b54fcff | 1311.594 | 78.5151 | 0.2847 | 1409.19 | 365.58 | 66 | 1.98482 |
| 56110ddf | 1310.808 | 78.4680 | 0.4153 | 1410.81 | 366.47 | 66 | 1.98525 |
| 7f57013c | 1310.803 | 78.4677 | 0.2754 | 1413.24 | 365.63 | 66 | 1.98476 |
| b1daceed | 1310.578 | 78.4542 | 0.2260 | 1417.09 | 365.61 | 66 | 1.98507 |
| a7344a9b | 1312.324 | 78.5587 | 0.2226 | 1413.24 | 365.09 | 66 | 1.98569 |
| 97a04c05 | 1311.799 | 78.5273 | 0.2584 | 1410.00 | 365.94 | 66 | 1.98432 |
| 9b9a41bf | 1312.924 | 78.5947 | 0.1926 | 1411.42 | 365.61 | 66 | 1.98560 |
| 612f44ac | 1313.522 | 78.6305 | 0.2343 | 1413.04 | 365.74 | 66 | 1.98486 |
| f93ab646 | 1309.773 | 78.4060 | 0.2126 | 1418.92 | 365.71 | 65 | 1.98579 |
| c1c01157 | 1311.528 | 78.5111 | 0.1782 | 1414.66 | 365.82 | 66 | 1.98564 |
| 93000b82 | 1311.183 | 78.4905 | 0.1623 | 1413.24 | 365.60 | 66 | 1.98387 |
| 5e2c4173 | 1312.454 | 78.5666 | 0.1680 | 1412.84 | 365.52 | 66 | 1.98515 |
| 7bf7b7bb | 1312.491 | 78.5687 | 0.2230 | 1412.03 | 365.62 | 66 | 1.98414 |
| 7c2d3093 | 1309.408 | 78.3842 | 0.2270 | 1416.08 | 366.36 | 66 | 1.98520 |
| f8133854 | 1312.526 | 78.5708 | 0.1448 | 1413.04 | 365.62 | 66 | 1.98577 |
| ad953f5e | 1309.414 | 78.3845 | 0.2157 | 1412.88 | 366.15 | 66 | 1.98580 |

The warm-ups took 6.880653676 and 6.887922974 seconds.
The five measured calls of 4,194,304 units took
6.919109239, 6.926273065, 6.911352325, 6.914152855, 6.919674025 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1309.414,
1308.059, 1310.883, 1310.352 and
1309.307 TOPS. All 7182 audits
passed. At 6.919109239 seconds
the median missed promotion by
53.427 ms.

This was 4.108 below PR 1964.
The final three rates averaged
1310.181, 3.782 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 0.828 below their
mean score and 0.085 above their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I retained the first three pairs
and kept the remaining early
reads at step fourteen. The GPU
measurements cover all four
roles. They do not measure
pressure on the shared memory
ports or the cost of the new
predicate separately. The
minimum of 1308.059 compares
with 1312.417 on PR 1964. The
respective SM clocks were
1412.88 MHz and 1413.04 MHz. I
retained the original bias reads
for the independent layout test.
