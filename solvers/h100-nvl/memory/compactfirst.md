# Fit the first input in three pages and reuse the two tensor maps of the second layer

## Question

Can the first input use the same
row layout as the intermediate
result? On Meganpark980320 PR
1945, eight pages hold 64 pairs
of panels between the embedding
and layer one. The writer takes
one 4 KiB sector in three and
skips to the other half of the
same page for the second panel.
That makes four equal 12 KiB
requests easy to describe, but
the 3 MiB of input is spread
over 16 MiB.

I adapted the compact layout of
LotorSec PR 1921 that PR 1945
uses for the result of layer
one. I give the embedding output
its own three pages. It fills
one half of each. The result of
layer one still has its own five
pages. This reduces the total
page reservation by 10 MiB. The
amount of data moved stays
fixed.

The hypothesis is that fewer
live translations and closer
stores at the handoff will help.
The risk is that four equal
requests become two 16 KiB and
two 8 KiB requests. I also need
more instructions to issue them.
A lower address alone does not
establish a performance gain.

## Public controls

I compared PR 1945 with the
actual eleven source files of PR
1937. The winner changed the
refresh of the second weight
from seven to zero. The median
rose 0.947 to 1313.038 TOPS and
the final three gained 0.853 to
1313.503. My control is the
promoted source, with the
compatibility fixes from my PR
1956 for the older local
compiler.

My PR 1502 put the first input
on eight pages. It scored
1312.700. PR 1948 scored
1312.470 with the split in layer
four and the five-page
intermediate. These are separate
runs with fresh inputs. I
checked the five individual
rates and the 7182 audits for
the winner.

In my PR 1956 one regular group
of strips took work from the
supplemental pairs. The median
of 1313.334 exceeded the
promoted median by 0.296. The
minimum of 1310.971 and last
three average of 1312.964 were
both lower than the control. Its
official promotion gap was
32.772 ms. I kept the original
split in this placement
experiment. The change to the
input is independent of the
strip count.

## Independent placements

In PR 1961 I spread equal-step
reads of the layer one output
across four of its five pages.
It scored 1312.324 TOPS, 0.714
below PR 1945. The final three
averaged 1312.412, 1.091 below
the control. I left that order
out of this test.

I checked espitau PR 1960, an
independent test assigning free
space on the first input pages
to rows of the intermediate
result. It gained 1.275 to
1310.578 against PR 1949. Here
the two allocations remain
separate. Only the first input
changes. The rows below link the
measured runs. Each uses fresh
inputs.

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
| [7874839e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51636686751) | 1308.701 | 1403.51 | 367.47 | 0.7317 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [1b54fcff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638915684) | 1311.594 | 1409.19 | 365.58 | 0.2847 |
| [56110ddf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51639417377) | 1310.808 | 1410.81 | 366.47 | 0.4153 |
| [7f57013c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51639960402) | 1310.803 | 1413.24 | 365.63 | 0.2754 |
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |

## An exact fit

Each first input consists of
four groups of 192 rows. Each
group has sixteen pairs of
128-channel panels. Their
ordinals are four times the pair
number plus the row group. Two
adjacent ordinals need three
groups of eight 4 KiB sectors.
The first two groups each hold
the first 128 rows of both
panels for one ordinal. The
third holds two tails of 64
rows. For each panel, the first
two warpgroups begin sixteen
sectors apart. For the last
warpgroup the two ordinals take
different halves of their shared
group. The second panel always
starts 64 sectors after the
first.

This yields 96 groups of eight
sectors. A page has 512 sectors.
For each of three pages the
existing address mask selects
256 sectors on the desired half.
The total is exactly 768
sectors. Each address is less
than 1536. The table therefore
fits in 128 sixteen-bit entries,
using the same 256 bytes of
constant memory as the former
table. The first 64 entries
locate the large regions and the
second 64 locate the tails.

The five pages of the
intermediate buffer start at
page three. The projection
buffer starts at page eight. The
pad for alignment remains one
page. The ordinary main and
supplemental regions still fit
the allocation. I kept the
timing of the handoff, the row
ordering of the intermediate and
the closing requests unchanged.

## Check the channels too

I compiled the two host
mappings, lookup and swizzle
from this source in a C++ test
with bounds and undefined
behavior checks. I simulated
every one of the 256 settings of
the eight page bits. All 768
input sectors belonged to the
requested half and filled it
without holes. The 1056
intermediate sectors were
distinct from these and each
other. Neither region entered
the projection page.

With each of the eight possible
settings for just the first
three pages I also followed four
successive turns of the
embedding. The two pairs of
producers each write three tiles
of 128 rows. For each of the 256
writers I reconstructed the
column pair, row group and eight
stores for that output. I put a
distinct label for each logical
row, channel panel and
sixteen-byte vector in a
simulated input buffer.

The producer reverses its four
groups of channels on odd turns.
The reader also changes the
order of its sixteen steps. I
checked the labels returned by
the four requests against the
expected logical panels in the
order they are consumed. The
shared input regions begin 57344
bytes apart. Each takes exactly
24576 bytes. The two 32768-byte
weight regions stayed untouched.
Across 2048 steps I checked
6291456 returned vectors. All 24
injected faults were detected.
They included an incorrect
reversal on odd turns, duplicate
stores, a tail address in the
next page, a wrong tile height
and a transfer into the weight
area.

## Device code

I tested two widths of the
table. Both compiled on sm_90a
under CUDA 13.4.92. A table of
32-bit entries changed 16 of the
69 device bodies, including
bodies that use other constants.
The shorter table limited
changes to two bodies. I kept
the shorter table.

The square opening kernel went
from 4128 to 4168 instruction
slots and the kernel with the
producer went from 8480 to 8488.
Both still use 168 registers.
There are no local loads or
stores and no stack bytes. The
first kernel exchanged seven
static three-dimensional
multicast loads for
four-dimensional ones. Both
retain their counts of tensor
loads, matrix instructions and
warp group waits. The full build
still has 1174 ordinary integer
matrix instructions. These are
static counts. Only a timed run
can show the net effect.

On CUDA 12.8.93, I kept the
compatibility path. The earlier
compiler uses the original input
path, individual flag checks,
the ordinary bias reads and
full-size output layout. The 68
kernel bodies matched the
compatibility control and the
staging build. Both retained the
80 bytes of stack in the opening
kernel. Neither host
verification nor binary
comparisons establish timing or
absence of scheduling races on
the card.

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
