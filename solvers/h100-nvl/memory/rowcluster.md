# Place the four layer two row groups of each panel in one 128 KiB region on PR 1964

## Question

The third layer workers reading
the same panel use four row
groups. In the layout of zereraz
PR 1964 those four start
addresses lie in different 128
KiB regions. I want to test the
effect of placing the four in
one region. Nearby reads and
writes might be cheaper to
serve. Concentrated requests
might also compete for the same
resources. This is a question
about logical addresses. I have
no measurement of the physical
mapping, cache misses or
contention on the host.

## Related measurements

I checked eleven source files
from Meganpark980320 PR 1945 and
zereraz PR 1964. The latter uses
307 packets instead of 308,
sixteen-page allocation runs
instead of 64, and warp one
instead of warp eight for
regular layer three publication.
The median rose from 1313.038 to
1313.522 and the final three
averaged 1313.963. The official
promotion mark was still 31.785
ms away.

My PR 1956 used the same packet
count. I compared the CUDA 13
worker of Meganpark980320 PR
1968 with it and with PR 1964.
With sixteen-page runs and warp
eight, PR 1968 scored 1312.454.
This is 0.880 below mine with
the longer runs and 1.068 below
PR 1964 with the other
publisher. The final three
averaged 1313.171, up 0.207
against mine and down 0.791
against PR 1964. In my PR 1966 I
tried fitting the first input in
three pages on PR 1945. That
lost 1.510 on the median and
1.558 on the final three. This
time I keep the page counts and
change the order within each
plane of a different tensor.

## Independent experiments on PR 1964

In PR 1971 zereraz applied the
row order from my PR 1961 to PR
1964. It was the only change.
The median fell 0.996 and the
last three fell 0.728. I left
that first intermediate in the
original order. In PR 1972 I
retained three bias pairs across
visits on this worker. The
median of 1309.414 was 4.108
below PR 1964. The last three
averaged 1310.181, 3.782 below
this control. I use the original
bias schedule to isolate the
layout test. Each row links to a
separate measured run with fresh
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
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [9b9a41bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642264172) | 1312.924 | 1411.42 | 365.61 | 0.1926 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [93000b82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644650560) | 1311.183 | 1413.24 | 365.60 | 0.1623 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [7bf7b7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645828025) | 1312.491 | 1412.03 | 365.62 | 0.2230 |
| [7c2d3093](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646423315) | 1309.408 | 1416.08 | 366.36 | 0.2270 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |

## Address calculation

I used the 128-byte line number
within a plane. In PR 1964 the
upper three panel bits occupy
positions eight through ten. The
two row bits occupy positions
eleven and twelve. In this
candidate the row bits occupy
eight and nine. The upper three
panel bits move to positions ten
through twelve. Both versions
use bit six for the second panel
bit and bit seven for the low
bit. The low bit therefore still
separates the paired panels by
16 KiB. I kept the parity
calculation in bit five and the
strip parity in bit thirteen.

I calculated the distance
between the first and last of
four row origins for each of the
32 panels, two strip parities
and two page parities. The
previous spans were 764 and 772
KiB in 64 cases each. Here the
spans are 92 and 100 KiB in 64
cases each. Every set of four
origins lies in four different
32 KiB regions. These spans
refer to starting addresses,
excluding the sizes of the
transfers.

## Correctness checks

I extracted the active producer
and consumer calculations from
the preprocessed source and
tested them with address and
undefined behavior sanitizers. I
checked 5152 pairs of strips
under four parity patterns. All
31653888 sector checks passed
across the 32 panels, four row
groups, two strip parities and
six planes. The producer agrees
with the readers at both
transfer sizes. I checked
bounds, parity, separation of
the paired panels and uniqueness
within the layout. I also tested
the 3072 thread vectors in a
two-panel store and the 50414144
supplemental steps over visit
counts one through 10296. All
twenty injected faults were
detected.

## Compilation checks

I compared the nonempty lines of
the CUDA 13 preprocessed worker
with PR 1964 excluding line
directives. Undoing the two
address expressions, eighteen
equivalent compile-time checks
and the offsets of 177
diagnostics restored all 78204
lines of the original.

In the CUDA 13.4.92 sm_90a
listing 63 of 69 kernel bodies
matched PR 1964 exactly. The
four by two and four by four
closing kernels each gained
eight static instruction slots.
Four other bodies changed at the
same size. Each of the six kept
its previous counts of matrix
instructions, shared loads,
tensor loads, global stores,
branches, warp group arrivals
and waits, and block barrier
syncs. Register counts for the
three opening kernels remained
165, 168 and 168. The closing
kernels still use 163, 155 and
168. All six have zero stack and
no local loads or stores. I
counted 1174 ordinary integer
matrix instructions in the
listing.

CUDA 12.8.93 retains the
previous layout. All 68 native
bodies matched my earlier
compatibility build. The opening
kernel retains 80 stack bytes.
The two host suites each passed
eight inputs. These checks cover
arithmetic and code generation.
They cannot establish GPU speed
or synchronization at runtime.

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
