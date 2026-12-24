# Spread simultaneous reads of the five-page ring over four pages on PR 1945

## What might change the rate

Meganpark980320 PR 1945 crossed
the old threshold with 1313.038
TOPS. Its five rates were
1313.038, 1311.597, 1314.834,
1313.169 and 1312.504. The last
three averaged 1313.503. I used
the exact published source as
the control. I checked the 474
files against the public
manifest, the provenance, the
five measurements and 7182
audits. The new promotion mark
is 1319.60319.

The intermediate result of the
first layer has a short
lifetime. At a given step its
four groups of 192 rows request
the same channels. In the
compact layout of LotorSec PR
1921 the first 128 rows of all
four groups lie on a single page
for 19 of the 22 time slots. All
four tails share one page for 21
of the 22 slots. The remaining
cases use two pages. This order
survived in PR 1937, PR 1945 and
the source of 0xChqrles PR 1948.

My hypothesis is that a burst of
simultaneous requests with close
addresses can slow the last
arrival at the step barrier. I
put each row group on a
different page for any one step.
I also selected four different
low two bits of the 4 KiB sector
number. The earlier order used
three different values for the
first 128 rows and two for the
last 64. This is a property of
the addresses alone. It does not
imply four particular physical
cache banks or even that the
groups run in step. Extra
translations may cost more than
any improvement.

## Keep the reference simple

The leading worker had disabled
the refresh of the second weight
from PR 1937. I checked the
eleven source files of both. The
median rose 0.947 and the final
three gained 0.853. I kept that
change. PR 1948 gained 0.161
over PR 1933 after adding weight
and intermediate placement. Its
last three averaged 1312.619, up
0.323. It also retains the old
row order.

My PR 1947 changed the main
assignments at launch on PR
1903. The median fell 1.029 to
1310.896. I left those
assignments out. The current
experiment keeps the main and
side roles, the divided request
in the fourth layer and the
projection ring of the promoted
source.

## Independent comparison

PR 1951 and PR 1953 made two
changes to the closing phase on
different controls. The former
gained 0.143 and the latter lost
3.719. My PR 1956 changed only
the strip count on the promoted
worker. It scored 1313.334 TOPS,
0.296 above PR 1945. The last
three averaged 1312.964, 0.538
below the control. I used the
original split of PR 1945 here
to keep the test of address
order independent.

Each row links the public
measurements. These are separate
runs with fresh inputs. The
thresholds changed between
experiments.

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

## Address calculation

Write i as 22 times the row
group plus the slot number. The
old ordinal was four times the
slot number plus the row group.
The new ordinal is i. Both range
over exactly zero to 87.

Every pair of ordinals takes
three groups of eight sectors.
The first two groups each hold
the first 128 rows of both
panels for one ordinal. The
third group holds the last 64
rows of both ordinals in
separate halves. The second
panel starts 64 sectors after
the first. For a fixed slot,
adding 22 to the ordinal
advances either group index by
33. A page contains 32 groups.
The page number therefore
increases at each of the three
steps, and the low two bits
advance by one modulo four. This
also holds for tails, whose
extra offset is zero or sixteen
sectors.

The sector function, page bits
and the order in which the
channel pairs are read stay
unchanged. There are still eight
pages for the first input
followed by five for the
intermediate and one for the
projection. Five of the 88 slots
still need different pages for
the first 128 rows and the tail.
The same 1056 sectors hold the
data. The test claims no
reduction in transferred bytes.

## Producer and readers

I compiled the two host
mappings, sector lookups and
vector swizzle extracted from
the candidate and the reference
into a C++ test with bounds and
undefined behavior checks. I
used all 32 settings of the five
page bits. I checked that every
sector stays inside the five
pages and on the chosen half
according to the existing
address mask. The two sets of
occupied sectors had to be
identical. I also inverted the
old permutation to check each
entry individually.

I simulated both visit parities,
four row groups and all sixteen
pairs. The two visits use slot
ranges six through 21 and zero
through 15. The same ten slots
overlap. They are the first ten
reads in both directions. The
ordinal transformation cannot
create an additional alias
between visits.

I followed the 384 writers of a
pair and all eight sixteen-byte
stores per writer. I
reconstructed the two ways of
reading the panels, including
the two separate requests per
panel with four and two sectors.
The two input regions in shared
memory start 57344 bytes apart.
I checked that the weight
regions in between and after
them were untouched. For each
layout I checked 12582912
vectors against both readers.
All eighteen injected faults
were detected. They included
duplicated entries, wrong page
bits, offsets into the
neighbouring panel and a
misdirected transfer. The host
model checks address
consistency. The official run
tests the code on the GPU.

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
listing. I checked the 78204 nonempty
lines of the preprocessed CUDA
13 source, excluding line
directives and normalizing
diagnostic line numbers. The
compatibility edits changed
eighteen equivalent checks. The
remaining change is the ordinal
in the host calculation above.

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
